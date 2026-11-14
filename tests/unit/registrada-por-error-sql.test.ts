import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D61 y D62 (F-253, F-254; decisiones del dueño del 29-oct, 22:15, y del
 * 30-oct, 08:50): la orden y el plato registrados por error vuelven al
 * inventario sin merma, y con la cocina empezada solo el dueño lo autoriza;
 * sin cobrar, el plato que salió y el cliente no se queda sale de la cuenta
 * como merma. La migración 20261029230000 vuelve a crear cinco funciones con
 * cambios chicos y suma `remove_unpaid_item`. Esta prueba no necesita base:
 * lee las migraciones y comprueba que cada función nueva es la anterior con
 * sus cambios, y nada más. Lo que hace la base lo prueba
 * `scripts/sql/verificar-registrada-por-error.sql`.
 */
const NEW = "20261029230000_registrada_por_error.sql";
/** El motivo nuevo de anular y de quitar un plato (el mismo código de «cancel»). */
const ENTRY_ERROR = "entry_error";
/** «Salió otro plato» (el código de «remake»), también al quitar un plato (D62). */
const WRONG_DISH = "wrong_dish";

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

/** El mensaje de R1 de antes y el de ahora (void_order y request_refund). */
const R1_BEFORE =
  "'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante o el pedido está duplicado.'";
const R1_AFTER =
  "'El cliente ya pagó y la cocina empezó: no se devuelve el dinero (regla del negocio). Solo se devuelve si la falla es del restaurante, el pedido está duplicado o se registró por error.'";

/** Cada función que la migración vuelve a crear: la versión de antes y lo único que cambia. */
const REDEFINED: Record<string, { before: string; changes: [string, string][] }> = {
  order_void_waste: {
    before: "20261016047000_devolucion_en_dos_pasos.sql",
    changes: [
      [
        "if v > 0 then v_r := public.inventory_apply(k::uuid, 'devolucion', v,",
        `if v > 0 then
      if p_code is not distinct from 'entry_error' then
        v_r := public.inventory_apply(k::uuid, 'devolucion', v, null, p_order.id, null,
                                      'Pedido registrado por error', now());
        continue;
      end if;
      v_r := public.inventory_apply(k::uuid, 'devolucion', v,`,
      ],
    ],
  },
  order_remove_item: {
    before: "20261027450000_servicio_en_mesa.sql",
    changes: [
      [
        "v_started boolean := public.order_kitchen_started(p_order);",
        "v_started boolean := public.order_kitchen_started(p_order) and p_req.reason_code is distinct from 'entry_error';",
      ],
      [
        "v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null, 'Plato quitado', now());",
        `v_r := public.inventory_apply(k::uuid, 'devolucion', v_take, null, p_order.id, null,
           case when p_req.reason_code = 'entry_error' then 'Plato registrado por error'
                else 'Plato quitado' end, now());`,
      ],
      [
        "p_req.quantity, 0, p_req.amount, p_req.id, p_req.reason_code, p_req.note, auth.uid(), 'aplicado', now(), v_share);",
        `p_req.quantity, 0, case when p_req.id is null then 0 else p_req.amount end, p_req.id, p_req.reason_code,
          p_req.note, auth.uid(), 'aplicado', now(),
          case when p_req.id is null then 0 else v_share end);`,
      ],
      [
        "left(format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount) || coalesce(': ' || p_req.note, ''), 300),",
        `left(case when p_req.id is null
                    then format('Quitado %s× %s (sin cobrar)', p_req.quantity, v_line.name)
                    else format('Quitado %s× %s (devolución de %s)', p_req.quantity, v_line.name, p_req.amount) end
               || coalesce(': ' || p_req.note, ''), 300),`,
      ],
    ],
  },
  void_order: {
    before: "20261027160000_cobro_al_registrar.sql",
    changes: [
      [
        `if not public.order_reason_ok('void', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;`,
        `if not public.order_reason_ok('void', v_code, v_note) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige el motivo de la lista; con «Otro motivo», escribe una nota de 3 a 300 caracteres.');
  end if;
  if v_code = 'entry_error' and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Una orden registrada por error la anula solo el dueño: sus ingredientes vuelven al inventario sin merma.');
  end if;`,
      ],
      [
        "if v_code in ('restaurant_error', 'duplicate') then",
        "if v_code in ('restaurant_error', 'duplicate', 'entry_error') then",
      ],
      [R1_BEFORE, R1_AFTER],
    ],
  },
  request_refund: {
    before: "20261017030000_reservas_por_cuentas.sql",
    changes: [
      [
        "if v_code is null or v_code not in ('restaurant_error', 'duplicate') then",
        "if v_code is null or v_code not in ('restaurant_error', 'duplicate', 'entry_error') then",
      ],
      [R1_BEFORE, R1_AFTER],
    ],
  },
  decide_refund: {
    before: "20261027460000_servicio_al_aprobar_quitar.sql",
    changes: [
      [
        "if not public.is_admin() then if v_self then",
        `if not public.is_admin() then
    if v_approve and v_req.reason_code = 'entry_error' and public.order_kitchen_started(v_order) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'Una devolución por «Error al registrar el pedido» con la cocina empezada la autoriza solo el dueño.');
    end if;
    if v_self then`,
      ],
    ],
  },
};

/**
 * D100 (F-256), con la regla de D83: corregir la forma de pago de un cobro
 * vuelve a definir `decide_refund` después de esta migración, sobre esta
 * v7, y su prueba (`corregir-cobro-sql.test.ts`) fija la vigente. Aquí queda
 * el lugar de la v7 en la cadena y que el comentario vigente siga nombrando
 * D61.
 */
const NEXT: Record<string, string> = {
  decide_refund: "20261030150000_corregir_el_cobro_con_factura.sql",
  // D117 (4-nov, stock por sucursal; regla de D83): la devolución y la merma
  // en la sucursal del pedido, sobre estas v; stock-por-sucursal-sql.test.ts
  // fija la vigente.
  order_void_waste: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
  order_remove_item: "20261104120000_stock_por_sucursal_saldos_y_consumos.sql",
};

/** Los permisos con que la migración deja cada función (los de antes, sin cambios). */
const PRIVILEGES: Record<string, { signature: string; api: boolean }> = {
  order_void_waste: { signature: "public.orders, text", api: false },
  order_remove_item: { signature: "public.orders, public.refund_requests", api: false },
  void_order: { signature: "jsonb", api: true },
  request_refund: { signature: "jsonb", api: true },
  decide_refund: { signature: "jsonb", api: true },
  remove_unpaid_item: { signature: "jsonb", api: true },
};

/** Las filas de la siembra de motivos de una migración (`('acción', 'código', orden, nota)`). */
function seededRows(file: string): string[] {
  const sql = migrationText(file);
  const start = sql.lastIndexOf("insert into public.order_action_reasons");
  const block = sql.slice(start, sql.indexOf("on conflict", start));
  return [...block.matchAll(/\('[a-z]+', '[a-z_]+', \d+, (?:true|false)\)/g)].map(
    (m) => m[0]
  );
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("D61 · la migración 20261029230000 cambia solo lo que dice", () => {
  for (const [name, { before, changes }] of Object.entries(REDEFINED)) {
    it(`${name}: la vigente es la nueva y reemplaza a la de ${before}`, () => {
      const [signature, ...others] = functionHistory(events, name);
      expect(others).toHaveLength(0);
      // D100 (regla de D83): si otra migración la vuelve a definir después,
      // esta fija su lugar en la cadena: justo antes de la siguiente.
      if (NEXT[name]) {
        const later = migrationFiles.filter(
          (f) =>
            f > NEW &&
            migrationText(f).includes(`create or replace function public.${name}(`)
        );
        expect(later[0]).toBe(NEXT[name]);
        expect(
          signature.definition?.file && signature.definition.file >= NEXT[name]
        ).toBe(true);
      } else expect(signature.definition?.file).toBe(NEW);
      const previous = migrationFiles.filter(
        (f) =>
          f < NEW &&
          migrationText(f).includes(`create or replace function public.${name}(`)
      );
      expect(previous.at(-1)).toBe(before);
    });

    it(`${name}: es la de antes con sus ${changes.length} cambio(s), y nada más`, () => {
      let expected = code(bodyIn(before, name));
      for (const [from, to] of changes) {
        const snippet = code(from);
        expect(expected.split(snippet).length - 1, snippet).toBe(1);
        expected = expected.replace(snippet, () => code(to));
      }
      expect(code(bodyIn(NEW, name))).toBe(expected);
    });
  }

  it("ninguna suma códigos de error (el forbidden nuevo ya lo devolvían)", () => {
    for (const [name, { before }] of Object.entries(REDEFINED)) {
      expect(codesIn(bodyIn(NEW, name)), name).toEqual(codesIn(bodyIn(before, name)));
    }
  });

  it("los permisos quedan como estaban: las internas sin EXECUTE; las RPC, solo authenticated", () => {
    const sql = migrationText(NEW);
    for (const [name, { signature, api }] of Object.entries(PRIVILEGES)) {
      expect(sql, name).toContain(
        `revoke all on function public.${name}(${signature}) from public, anon, authenticated;`
      );
      const grant = `grant execute on function public.${name}(${signature}) to authenticated;`;
      if (api) expect(sql, name).toContain(grant);
      else expect(sql, name).not.toContain(grant);
      expect(latestFunctionBody(name), name).toMatch(
        /\bsecurity definer\s+set search_path = public\s+as \$\$/
      );
    }
  });

  it("cada función deja su comentario nuevo, que nombra la decisión", () => {
    for (const name of Object.keys(PRIVILEGES)) {
      const [fn] = functionHistory(events, name);
      const comment = fn.extras.findLast((e) => e.kind === "comment");
      // D100 (regla de D83): la migración siguiente reescribe el comentario y
      // el vigente conserva D61.
      if (NEXT[name]) expect(comment?.file, name).toBe(NEXT[name]);
      else expect(comment?.file, name).toBe(NEW);
      expect(comment?.text, name).toMatch(name === "remove_unpaid_item" ? /D62/ : /D61/);
    }
  });

  it("la siembra de motivos es la anterior más el error de registro (anular y quitar) y «Salió otro plato» (quitar)", () => {
    const previous = migrationFiles
      .filter(
        (f) =>
          f < NEW && migrationText(f).includes("insert into public.order_action_reasons")
      )
      .at(-1);
    expect(previous).toBe("20261024035000_decisiones_del_flujo.sql");
    const before = seededRows(previous as string);
    const now = seededRows(NEW);
    expect(now).toHaveLength(before.length + 3);
    expect(now.filter((row) => !before.includes(row))).toEqual([
      `('void', '${ENTRY_ERROR}', 5, false)`,
      `('removal', '${ENTRY_ERROR}', 4, false)`,
      `('removal', '${WRONG_DISH}', 5, false)`,
    ]);
    expect(before.filter((row) => !now.includes(row))).toEqual([]);
  });
});

describe("D62 · remove_unpaid_item", () => {
  const body = code(latestFunctionBody("remove_unpaid_item"));

  it("es nueva: solo la define esta migración", () => {
    const [signature, ...others] = functionHistory(events, "remove_unpaid_item");
    expect(others).toHaveLength(0);
    expect(signature.definition?.file).toBe(NEW);
    expect(
      migrationFiles.filter((f) =>
        migrationText(f).includes("create or replace function public.remove_unpaid_item(")
      )
    ).toEqual([NEW]);
  });

  it("revisa en orden: el personal y la forma antes de castear; la orden antes del permiso que depende de ella, de la línea y de la contraseña", () => {
    const steps = [
      "if auth.uid() is null then",
      "if not exists (select 1 from public.profiles where id = auth.uid() and role in ('admin', 'personal')) then",
      "if p is null or jsonb_typeof(p) <> 'object' then",
      "if v_id is null or not public.order_in_my_tenant(v_id) then",
      `if v_code is null or v_code not in ('${ENTRY_ERROR}', '${WRONG_DISH}')
         or not public.order_reason_ok('removal', v_code, v_note) then`,
      "select * into v_order from public.orders where id = v_id for update;",
      // Con la cocina empezada, el error de registro (sin merma) solo el dueño;
      // lo demás, el dueño o quien anula (R35).
      `if v_code = '${ENTRY_ERROR}' and public.order_kitchen_started(v_order) and not public.is_admin() then`,
      "if not public.is_admin() and not public.has_permission('orders.adjust', v_order.branch_id) then",
      "if v_order.payment_status <> 'pendiente' then",
      "v_blocker := public.order_items_blocker(v_order);",
      `if v_code = '${WRONG_DISH}' and not public.order_kitchen_started(v_order) then`,
      "select * into v_line from public.order_items where id = v_line_id and order_id = v_id for update;",
      "if v_left < 1 then",
      "if not public.recent_password_auth() then",
      "v_removed := public.order_remove_item(v_order, v_req);",
      "perform public.log_audit('orders.item_removed_unpaid', 'order', v_id::text,",
    ];
    let last = -1;
    for (const step of steps) {
      const at = body.indexOf(code(step));
      expect(at, step).toBeGreaterThan(last);
      last = at;
    }
  });

  it("valida antes de castear y arma lo pedido sin guardarlo (sin solicitud ni dinero)", () => {
    expect(body).toContain("v_id := public.try_uuid(p->>'order_id');");
    expect(body).toContain("v_line_id := public.try_uuid(p->>'item_id');");
    expect(body).toContain("v_qty := public.try_int(p->>'quantity');");
    expect(body).toContain("v_req public.refund_requests%rowtype;");
    expect(body).not.toMatch(/insert into public\.refund_requests/);
    expect(body).not.toMatch(/order_refund_execute/);
    expect(codesIn(latestFunctionBody("remove_unpaid_item"))).toEqual([
      "forbidden",
      "invalid_input",
      "invalid_state",
      "not_found",
    ]);
    expect(body).toContain("return public.password_reauth_required();");
  });

  it("su acción de la bitácora tiene texto en el panel y dice el motivo y si hubo merma", () => {
    expect(AUDIT_ACTIONS as readonly string[]).toContain("orders.item_removed_unpaid");
    expect(body).toContain("'reason_code', v_code, 'reason', v_note, 'waste', v_waste,");
    expect(body).toContain("v_waste := coalesce((v_removed->>'waste')::boolean, false);");
  });
});
