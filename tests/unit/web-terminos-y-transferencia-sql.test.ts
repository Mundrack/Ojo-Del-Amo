import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D81 (F-339) y D82 (F-349), docs/09 y docs/41, revisión E5 del 29-oct. La
 * migración 20261029345000 copia las versiones vigentes de cuatro funciones
 * con cambios mínimos: `create_order` y `guard_profile` aceptan solo la
 * versión vigente de la política (`<>` en lugar de `<`);
 * `get_payment_options` dice si hay cuenta para transferir (`transfer`), y
 * `create_order` y `create_reservation` rechazan la transferencia del
 * público sin ella. Esta prueba no necesita base: lee las migraciones y cuida
 * que no cambie nada más. Lo que hace la base lo prueban
 * `verificar-pedido-guiado.sql` §8 y §9 y verify:schema (el perfil, §8).
 */
const NEW = "20261029345000_web_terminos_vigentes_y_transferencia_con_cuenta.sql";
/** La versión que reemplaza cada función (la vigente antes de NEW). */
const BEFORE = {
  // D84 (integración del lote 1): la v28 de D74 (20261029300000) va antes que
  // esta, así que create_order se arma sobre ella y no sobre la v27.
  create_order: "20261029300000_cobro_con_el_total_que_vio_la_caja.sql",
  create_reservation: "20261028010000_comprobante_al_crear.sql",
  guard_profile: "20261010090000_h06b_auditoria2_endurecimiento.sql",
  get_payment_options: "20261027470000_servicio_aviso_en_la_web.sql",
} as const;
type Name = keyof typeof BEFORE;

const FUTURE_MESSAGE =
  "La versión de los términos que aceptaste no es la vigente. Recarga la página y vuelve a aceptarlos.";
const RESERVATION_MESSAGE =
  "Por ahora no recibimos reservas por la web: falta la cuenta para el anticipo. Escríbenos por WhatsApp.";
const TRANSFER_MESSAGE =
  "Por ahora no recibimos transferencias por la web: elige otra forma de pago o escríbenos por WhatsApp.";

/** Lo único que cambia en cada función: el código de antes y el de ahora, sin comentarios. */
const CHANGES: Record<Name, [before: string, after: string][]> = {
  create_order: [
    // D81: una versión que no se publicó tampoco vale; el mensaje dice cuál pasó.
    [
      `if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent < v_policy then
        return jsonb_build_object('ok', false, 'error', 'consent_outdated',
          'message', 'La política de privacidad cambió. Vuelve a aceptarla para continuar.');`,
      `if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent <> v_policy then
        return jsonb_build_object('ok', false, 'error', 'consent_outdated',
          'message', case when v_consent < v_policy
                          then 'La política de privacidad cambió. Vuelve a aceptarla para continuar.'
                          else '${FUTURE_MESSAGE}' end);`,
    ],
    // D82: la transferencia del público, solo con la cuenta guardada.
    [
      "v_pay_opts := public.get_payment_options();",
      `v_pay_opts := public.get_payment_options();
       if v_payment = 'transferencia' and (v_pay_opts->>'transfer') is distinct from 'true' then
         return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
           'message', case when v_order_type = 'reserva'
                           then '${RESERVATION_MESSAGE}'
                           else '${TRANSFER_MESSAGE}' end);
       end if;`,
    ],
  ],
  create_reservation: [
    [
      `'message', 'Las reservas se pagan por transferencia.');
      end if;`,
      `'message', 'Las reservas se pagan por transferencia.');
      end if;
      if (public.get_payment_options()->>'transfer') is distinct from 'true' then
        return jsonb_build_object('ok', false, 'error', 'payment_not_allowed',
          'message', '${RESERVATION_MESSAGE}');
      end if;`,
    ],
  ],
  guard_profile: [
    [
      "and new.consent_version < v_policy then",
      "and new.consent_version <> v_policy then",
    ],
  ],
  get_payment_options: [
    [
      "'service_charge_pct', public.service_charge_pct(public.default_branch_id()))",
      "'service_charge_pct', public.service_charge_pct(public.default_branch_id()), 'transfer', ps.id is not null)",
    ],
  ],
};

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`, como `latestFunctionBody`). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end < 0 ? undefined : end);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** Los códigos de error que devuelve un cuerpo (`'error', 'codigo'`). */
function codesIn(sql: string): string[] {
  return [
    ...new Set([...sql.matchAll(/'error',\s*'([a-z_]+)'/g)].map((m) => m[1])),
  ].sort();
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);
const NAMES = Object.keys(BEFORE) as Name[];

describe("D81 y D82 (migración 20261029345000): cuatro funciones con cambios mínimos", () => {
  it("cada una reemplaza a su versión vigente anterior, y la vigente viene de NEW o después", () => {
    for (const name of NAMES) {
      const before = migrationFiles.filter(
        (f) =>
          f < NEW &&
          migrationText(f).includes(`create or replace function public.${name}(`)
      );
      expect(before.at(-1), name).toBe(BEFORE[name]);
      const [signature, ...others] = functionHistory(events, name);
      expect(others, name).toHaveLength(0);
      expect(signature.definition?.file && signature.definition.file >= NEW, name).toBe(
        true
      );
    }
  });

  it("cada cuerpo nuevo es el de antes con sus cambios, y nada más", () => {
    for (const name of NAMES) {
      let previous = code(bodyIn(BEFORE[name], name));
      for (const [before, after] of CHANGES[name]) {
        const snippet = code(before);
        expect(previous.split(snippet).length - 1, `${name}: ${snippet}`).toBe(1);
        previous = previous.replace(snippet, () => code(after));
      }
      expect(code(bodyIn(NEW, name)), name).toBe(previous);
    }
  });

  it("no suman códigos de error: consent_outdated y payment_not_allowed ya tienen su texto", () => {
    for (const name of ["create_order", "create_reservation"] as const) {
      expect(codesIn(bodyIn(NEW, name)), name).toEqual(
        codesIn(bodyIn(BEFORE[name], name))
      );
    }
  });

  it("D82 va antes de escribir: después de leer las formas de pago y antes del stock o del alta", () => {
    const order = code(latestFunctionBody("create_order"));
    const options = order.indexOf("v_pay_opts := public.get_payment_options();");
    const reject = order.indexOf(
      "if v_payment = 'transferencia' and (v_pay_opts->>'transfer') is distinct from 'true' then"
    );
    const stock = order.indexOf(
      "perform 1 from public.inventory_items where id = any(v_ids) order by id for update;"
    );
    expect(options).toBeGreaterThan(0);
    expect(reject).toBeGreaterThan(options);
    expect(stock).toBeGreaterThan(reject);
    // Solo el público: el bloque de las formas de pago del público lo envuelve.
    const publicBlock = order.indexOf(
      "if not v_is_admin and v_res_account is null then v_pay_opts"
    );
    expect(publicBlock).toBeGreaterThan(0);
    expect(publicBlock).toBeLessThan(reject);

    const reservation = code(latestFunctionBody("create_reservation"));
    const check = reservation.indexOf(RESERVATION_MESSAGE);
    expect(check).toBeGreaterThan(reservation.indexOf("if not v_is_admin then"));
    expect(check).toBeLessThan(reservation.indexOf("insert into public.reservations"));
  });

  it("los permisos siguen iguales y los comentarios suman D81 y D82 sin perder lo anterior", () => {
    const sql = migrationText(NEW);
    for (const statement of [
      "revoke all on function public.get_payment_options() from public;",
      "grant execute on function public.get_payment_options() to anon, authenticated;",
      "revoke all on function public.create_order(jsonb, jsonb) from public;",
      "grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;",
      "revoke all on function public.create_reservation(jsonb, jsonb) from public;",
      "grant execute on function public.create_reservation(jsonb, jsonb) to anon, authenticated;",
      "revoke all on function public.guard_profile() from public, anon, authenticated;",
    ])
      expect(sql).toContain(statement);
    expect(sql).not.toMatch(/grant execute on function public\.guard_profile/);
    for (const name of NAMES) {
      expect(latestFunctionBody(name), name).toMatch(
        /\bsecurity definer\s+set search_path = public\s+as \$/
      );
    }
    const commentOf = (name: Name) =>
      functionHistory(events, name)[0].extras.findLast((e) => e.kind === "comment");
    const order = commentOf("create_order");
    // D117 (4-nov): create_order v30 reescribe el comentario y conserva lo de aquí.
    expect(order?.file && order.file >= NEW).toBe(true);
    expect(order?.text).toContain("Desde F-18 no hay excepción para la semilla.");
    expect(order?.text).toContain("Desde F-247 (28-oct), con ojo.append_order");
    expect(order?.text).toContain("Desde D81 (29-oct, F-339)");
    expect(order?.text).toContain("Desde D82 (29-oct, F-349)");
    expect(commentOf("create_reservation")?.text).toContain("Desde D82 (29-oct, F-349)");
    expect(commentOf("get_payment_options")?.text).toContain(
      "D82 (29-oct, F-349): transfer"
    );
    expect(commentOf("guard_profile")?.text).toContain("Desde D81 (29-oct, F-339)");
  });
});
