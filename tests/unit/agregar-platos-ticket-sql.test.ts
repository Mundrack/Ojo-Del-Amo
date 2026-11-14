import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * F-247 (docs/41, pedido del dueño del 28-oct): un ticket guardado sin
 * cobrar admite más platos y se cobra una sola vez. La migración
 * 20261028021000 suma `order_items_blocker` (interna), `order_accepts_items`
 * (la columna calculada de la tarjeta) y `append_order_items`, y copia la
 * `create_order` de F-18 con tres cambios: en modo agregar acepta también una
 * orden que no es de una reserva (solo del personal y si la regla no la
 * frena), en ese modo no toma de `p_order` el estado ni el cobro y (F-248)
 * una línea con alergias deja la fecha del permiso de salud. Copia también
 * `confirm_payment` con `expected_total` (F-249). Esta prueba no necesita
 * base: lee las migraciones. Lo que hace la base lo prueba
 * `scripts/sql/verificar-agregar-platos-ticket.sql`.
 */
const NEW = "20261028021000_agregar_platos_al_ticket.sql";
const F18 = "20261028017000_semilla_r37_fuera.sql";
/** La versión de `confirm_payment` que reemplaza F-249. */
const CONFIRM_BEFORE = "20261027080000_pedidos_del_negocio.sql";
/**
 * La acción de la bitácora. El contrato de F-247 decía `order.items_added`;
 * la revisión del 28-oct la pasó a `orders.*`, como las demás acciones de
 * los pedidos, porque `audit_action_area` pone el prefijo `order` en el área
 * del dueño y quien ve la bitácora de Órdenes no la veía.
 */
const AUDIT_ACTION = "orders.items_added";
/** El mensaje de la cuenta de una reserva, que no cambia (6.1 B). */
const ACCOUNT_MESSAGE =
  "A esta cuenta ya no se le pueden agregar platos: está cobrada o cancelada.";

/**
 * Lo único que cambia en `create_order`: el código de antes y el de ahora
 * (sin contar los comentarios), en el orden en que aparecen.
 */
const CHANGES: [before: string, after: string][] = [
  ["v_claim jsonb; begin", "v_claim jsonb; v_blocker text; begin"],
  [
    `if not found or v_append.reservation_account_id is null
       or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then`,
    `if found and v_append.reservation_account_id is null then
      if not v_is_admin then
        return jsonb_build_object('ok', false, 'error', 'forbidden',
          'message', 'Solo el personal agrega platos.');
      end if;
      v_blocker := public.order_items_blocker(v_append);
      if v_blocker is not null then
        return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_blocker);
      end if;
    elsif not found or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then`,
  ],
  [
    "if v_is_admin and v_res_account is null then",
    "if v_is_admin and v_res_account is null and v_append_id is null then",
  ],
  // F-248: lo agregado con alergias deja la fecha del permiso de salud.
  [
    `status = case when status = 'entregado' then 'preparando'::public.order_status else status end
     where id = v_append_id;`,
    `status = case when status = 'entregado' then 'preparando'::public.order_status else status end,
           health_consent_at = coalesce(health_consent_at, case when v_line_allergens then now() end)
     where id = v_append_id;`,
  ],
];

/**
 * Lo único que cambia en `confirm_payment` (F-249): dos variables y, después
 * de mirar que el pedido siga sin cobrar, el total que vio quien cobra.
 */
const CONFIRM_CHANGES: [before: string, after: string][] = [
  [
    "v_pending_msg text; begin",
    "v_pending_msg text; v_expected numeric; v_due numeric; begin",
  ],
  [
    `else 'Este pedido ya está cobrado: cambió en otra pantalla.' end);
  end if;`,
    `else 'Este pedido ya está cobrado: cambió en otra pantalla.' end);
  end if;
  if coalesce(jsonb_typeof(p->'expected_total'), 'null') <> 'null' then
    v_expected := public.try_numeric(p->>'expected_total');
    if v_expected is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El total del cobro no tiene el formato esperado.');
    end if;
    v_due := v_order.total;
    if round(v_expected, 2) <> v_due then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El total cambió mientras cobrabas: ahora suma '
          || case when v_due = trunc(v_due) then trunc(v_due)::text
                  else replace(to_char(v_due, 'FM999999990.00'), '.', ',') end
          || ' USD. Revísalo y vuelve a cobrar.');
    end if;
  end if;`,
  ],
];

/** Los motivos de `order_items_blocker`, en el orden del contrato (a … h). */
const BLOCKER_MESSAGES = [
  "Esta orden está cancelada: ya no se le agregan platos.",
  "Esta orden ya está cobrada: lo nuevo va en otra orden.",
  "Es la cuenta de una reserva: agrega los platos desde la reserva.",
  "Solo se agregan platos a una orden en mesa o para llevar.",
  "Esta orden ya salió de la cocina: lo nuevo va en otra orden.",
  "Esta orden se paga con tarjeta en línea: lo nuevo va en otra orden.",
  "Esta orden espera o ya tiene su comprobante de transferencia: lo nuevo va en otra orden.",
  "Esta orden ya no se puede cambiar.",
];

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

describe("create_order v27 (migración 20261028021000): el ticket en modo agregar", () => {
  it("la versión nueva reemplaza a la de F-18 y la vigente viene de ella", () => {
    const [signature, ...others] = functionHistory(events, "create_order");
    expect(others).toHaveLength(0);
    // D74 (29-oct, F-257 y F-261): la migración 20261029300000 copia esta v27
    // con dos cambios (lo prueba cobro-total-que-vio-la-caja-sql.test.ts), y
    // D81 y D82 (docs/09, migración 20261029345000) la vuelven a crear con los
    // suyos (lo cuida web-terminos-y-transferencia-sql.test.ts): la vigente ya
    // no está en F-247, pero sigue siendo de aquí en adelante y conserva lo de
    // F-247 (las pruebas de abajo la leen con latestFunctionBody).
    expect(signature.definition?.file && signature.definition.file >= NEW).toBe(true);
    const before = migrationFiles.filter(
      (f) =>
        f < NEW &&
        migrationText(f).includes("create or replace function public.create_order(")
    );
    expect(before.at(-1)).toBe(F18);
  });

  it("el cuerpo nuevo es el de F-18 con los cambios de F-247 y F-248, y nada más", () => {
    let previous = code(bodyIn(F18, "create_order"));
    for (const [before, after] of CHANGES) {
      const snippet = code(before);
      expect(previous.split(snippet).length - 1, snippet).toBe(1);
      previous = previous.replace(snippet, () => code(after));
    }
    expect(code(bodyIn(NEW, "create_order"))).toBe(previous);
  });

  it("la cuenta de una reserva conserva su camino y su mensaje", () => {
    const body = code(latestFunctionBody("create_order"));
    expect(body.split(ACCOUNT_MESSAGE).length - 1).toBe(1);
    const branch = body.indexOf(
      "elsif not found or v_append.status = 'cancelada' or v_append.payment_status <> 'pendiente' then"
    );
    expect(branch).toBeGreaterThan(0);
    expect(body.indexOf(ACCOUNT_MESSAGE)).toBeGreaterThan(branch);
    // La orden se bloquea antes de mirar la regla, y la regla va antes que
    // los insumos (la orden primero, después el inventario por id).
    const lock = body.indexOf(
      "select * into v_append from public.orders where id = v_append_id for update;"
    );
    const rule = body.indexOf("v_blocker := public.order_items_blocker(v_append);");
    const stock = body.indexOf(
      "perform 1 from public.inventory_items where id = any(v_ids) order by id for update;"
    );
    expect(lock).toBeGreaterThan(0);
    expect(rule).toBeGreaterThan(lock);
    expect(stock).toBeGreaterThan(rule);
  });

  it("no suma códigos de error (cada uno ya tiene su texto en errors.create_order)", () => {
    expect(codesIn(bodyIn(NEW, "create_order"))).toEqual(
      codesIn(bodyIn(F18, "create_order"))
    );
  });

  it("los permisos siguen iguales y el comentario suma F-247 sin perder F-18", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.create_order(jsonb, jsonb) from public;"
    );
    expect(sql).toContain(
      "grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;"
    );
    const [createOrder] = functionHistory(events, "create_order");
    const comment = createOrder.extras.findLast((e) => e.kind === "comment");
    // D74: la v28 vuelve a escribir el comentario con sus frases y estas; y
    // D81 y D82 (docs/09): la migración 20261029345000 lo vuelve a escribir
    // con las suyas. El vigente ya no está en NEW, pero conserva las de F-18,
    // F-247 y F-248.
    expect(sql).toContain("Desde F-248, al agregar una línea con alergias");
    expect(comment?.file && comment.file >= NEW).toBe(true);
    expect(comment?.text).toContain("Desde F-18 no hay excepción para la semilla.");
    expect(comment?.text).toContain("Desde F-247 (28-oct), con ojo.append_order");
    expect(comment?.text).toContain("Desde F-248, al agregar una línea con alergias");
  });
});

describe("confirm_payment v5 (F-249): no cobra un total que nadie vio", () => {
  it("la versión vigente es la nueva y reemplaza a la de 20261027080000", () => {
    const [signature, ...others] = functionHistory(events, "confirm_payment");
    expect(others).toHaveLength(0);
    // D75 (29-oct, F-262): la migración 20261029300000 copia esta v5 con
    // expected_due (lo prueba cobro-total-que-vio-la-caja-sql.test.ts).
    expect(signature.definition?.file && signature.definition.file >= NEW).toBe(true);
    const before = migrationFiles.filter(
      (f) =>
        f < NEW &&
        migrationText(f).includes("create or replace function public.confirm_payment(")
    );
    expect(before.at(-1)).toBe(CONFIRM_BEFORE);
  });

  it("el cuerpo nuevo es el de antes con expected_total, y nada más", () => {
    let previous = code(bodyIn(CONFIRM_BEFORE, "confirm_payment"));
    for (const [before, after] of CONFIRM_CHANGES) {
      const snippet = code(before);
      expect(previous.split(snippet).length - 1, snippet).toBe(1);
      previous = previous.replace(snippet, () => code(after));
    }
    expect(code(bodyIn(NEW, "confirm_payment"))).toBe(previous);
    // El total se mira con la fila ya bloqueada y antes de marcarla cobrada.
    const body = code(latestFunctionBody("confirm_payment"));
    const lock = body.indexOf(
      "select * into v_order from public.orders where id = v_id for update;"
    );
    const check = body.indexOf("if round(v_expected, 2) <> v_due then");
    const paid = body.indexOf("public.order_mark_paid(v_id, v_method, null)");
    expect(lock).toBeGreaterThan(0);
    expect(check).toBeGreaterThan(lock);
    expect(paid).toBeGreaterThan(check);
  });

  it("los permisos siguen iguales y el comentario suma F-249", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.confirm_payment(jsonb) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.confirm_payment(jsonb) to authenticated;"
    );
    const [confirm] = functionHistory(events, "confirm_payment");
    const comment = confirm.extras.findLast((e) => e.kind === "comment");
    // D75: la v6 vuelve a escribir el comentario con estas frases y la suya.
    expect(sql).toContain("Desde F-249 (28-oct), con expected_total");
    expect(comment?.file && comment.file >= NEW).toBe(true);
    expect(comment?.text).toContain("reservation_payment_pending");
    expect(comment?.text).toContain("Desde F-249 (28-oct), con expected_total");
  });
});

describe("las funciones nuevas de F-247", () => {
  it("permisos: la regla es interna; la columna y la RPC, solo authenticated", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.order_items_blocker(public.orders) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.order_items_blocker/);
    expect(sql).toContain(
      "revoke all on function public.order_accepts_items(public.orders) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.order_accepts_items(public.orders) to authenticated;"
    );
    expect(sql).toContain(
      "revoke all on function public.append_order_items(jsonb) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.append_order_items(jsonb) to authenticated;"
    );
    for (const name of [
      "order_items_blocker",
      "order_accepts_items",
      "append_order_items",
    ]) {
      expect(latestFunctionBody(name), name).toMatch(
        /\bsecurity definer\s+set search_path = public\s+as \$\$/
      );
    }
  });

  it("order_items_blocker da los ocho motivos en el orden del contrato", () => {
    const body = latestFunctionBody("order_items_blocker");
    let last = -1;
    for (const message of BLOCKER_MESSAGES) {
      const at = body.indexOf(`'${message}'`);
      expect(at, message).toBeGreaterThan(last);
      last = at;
    }
    expect(body).toContain("o.payment_status is distinct from 'pendiente'");
    expect(body).toContain(
      "o.order_type = 'restaurante' and o.status in ('nueva', 'preparando', 'entregado')"
    );
    expect(body).toContain(
      "o.order_type = 'para_llevar' and o.status in ('nueva', 'preparando')"
    );
    expect(body).toContain(
      "o.payment_receipt_url is not null or o.receipt_deadline_at is not null"
    );
  });

  it("order_accepts_items: la regla, quién mira y de qué negocio es", () => {
    const body = latestFunctionBody("order_accepts_items");
    expect(body).toContain("when public.order_items_blocker(o) is not null then false");
    expect(body).toContain(
      "public.is_admin() or coalesce(public.has_permission('orders.create', o.branch_id), false)"
    );
    expect(body).toContain("else public.order_in_my_tenant(o.id)");
  });

  it("append_order_items revisa en el orden del contrato y bloquea la orden antes de la regla", () => {
    const body = code(latestFunctionBody("append_order_items"));
    const steps = [
      "if not (public.is_admin() or public.has_permission('orders.create')) then",
      "'message', 'Elige al menos un plato.'",
      "if v_id is null or not public.order_in_my_tenant(v_id) then",
      "'message', 'No tienes permiso para registrar pedidos en esa sucursal.'",
      "select * into v_order from public.orders where id = v_id for update;",
      "v_block := public.order_items_blocker(v_order);",
      "v_r := public.create_order(v_p, p->'items');",
    ];
    let last = -1;
    for (const step of steps) {
      const at = body.indexOf(code(step));
      expect(at, step).toBeGreaterThan(last);
      last = at;
    }
  });

  it("append_order_items pasa por create_order en modo agregar y no escribe por su cuenta", () => {
    const body = latestFunctionBody("append_order_items");
    const on = body.indexOf(
      "perform set_config('ojo.append_order', v_order.id::text, true);"
    );
    const call = body.indexOf("v_r := public.create_order(v_p, p->'items');");
    const off = body.indexOf("perform set_config('ojo.append_order', '', true);");
    expect(on).toBeGreaterThan(0);
    expect(call).toBeGreaterThan(on);
    expect(off).toBeGreaterThan(call);
    // p_order sale de la misma orden; nada del estado ni del cobro.
    expect(body).toContain("'order_type', v_order.order_type");
    expect(body).toContain("'branch_id', v_order.branch_id");
    expect(body).not.toMatch(/'status'|'payment_status'|'client_ref'/);
    // Los precios, el stock y las líneas los escribe solo create_order.
    expect(body).not.toMatch(
      /insert into public\.(orders|order_items)|update public\.orders|inventory_apply/
    );
    expect(body).toContain("return v_r;");
  });

  it("la bitácora lleva solo cuentas y montos, y solo si create_order respondió ok", () => {
    const body = code(latestFunctionBody("append_order_items"));
    const audit = body.slice(body.indexOf(`perform public.log_audit('${AUDIT_ACTION}'`));
    const detail = audit.slice(0, audit.indexOf(";"));
    expect(detail).toContain(
      code(`jsonb_build_object('items', v_r->'items', 'added', v_r->'added',
                         'previous_total', v_order.total, 'total', v_r->'total')`)
    );
    expect(detail).not.toMatch(/customer_|billing_|table_number/);
    expect(body).toContain(
      code(`if coalesce(v_r->>'ok', 'false') = 'true' then
        perform public.log_audit('${AUDIT_ACTION}', 'order', v_order.id::text,`)
    );
  });

  it("la acción cae en el área de Órdenes de la bitácora, no solo en la del dueño", () => {
    // audit_action_area reparte por lo que va antes del primer punto.
    const [prefix] = AUDIT_ACTION.split(".");
    expect(latestFunctionBody("audit_action_area")).toContain(
      `when '${prefix}' then 'orders'`
    );
  });
});
