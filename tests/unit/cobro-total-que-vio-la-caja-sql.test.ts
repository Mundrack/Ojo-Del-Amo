import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D74 y D75 (29-oct; F-257, F-261, F-262): la migración 20261029300000 suma
 * `quote_service_charge` y copia `create_order` v27 y `confirm_payment` v5
 * (las de 20261028021000) con sus cambios y nada más. Esta prueba no necesita
 * base: lee las migraciones. Lo que hacen en la base lo prueban
 * `scripts/sql/verificar-agregar-platos-ticket.sql` §10–§12 y
 * `scripts/sql/verificar-reservas.sql` §17.
 */
const NEW = "20261029300000_cobro_con_el_total_que_vio_la_caja.sql";
const BEFORE = "20261028021000_agregar_platos_al_ticket.sql";

/** El mensaje de F-249, el mismo para «Nueva orden» (F-257). */
const TOTAL_CHANGED = `'El total cambió mientras cobrabas: ahora suma '
          || case when v_sum = trunc(v_sum) then trunc(v_sum)::text
                  else replace(to_char(v_sum, 'FM999999990.00'), '.', ',') end
          || ' USD. Revísalo y vuelve a cobrar.'`;

/** Lo único que cambia en `create_order` (sin contar comentarios), en orden. */
const CHANGES: [before: string, after: string][] = [
  [
    "v_blocker text; begin",
    "v_blocker text; v_expected numeric; v_sum numeric(12,2); begin",
  ],
  [
    "v_service := public.order_lines_service(v_branch, coalesce(v_append.order_type::text, v_order_type), v_lines);",
    `if v_append_id is not null then
    v_service := public.order_lines_service(v_branch, coalesce(v_append.order_type::text, v_order_type),
                   (select coalesce(jsonb_agg(jsonb_build_object('menu_item_id', oi.menu_item_id,
                                                                 'quantity', oi.quantity,
                                                                 'subtotal', oi.subtotal)), '[]'::jsonb)
                      from public.order_items oi where oi.order_id = v_append_id) || v_lines)
                 - v_append.service_charge;
  else
    v_service := public.order_lines_service(v_branch, v_order_type, v_lines);
  end if;
  if v_is_admin and v_append_id is null and v_res_account is null and v_pay_status = 'pagada'
     and coalesce(jsonb_typeof(p_order->'expected_total'), 'null') <> 'null' then
    v_expected := public.try_numeric(p_order->>'expected_total');
    if v_expected is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El total del cobro no tiene el formato esperado.');
    end if;
    v_sum := v_total + v_fee + v_service;
    if round(v_expected, 2) <> v_sum then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', ${TOTAL_CHANGED});
    end if;
  end if;`,
  ],
];

/** Lo único que cambia en `confirm_payment`: dos variables y `expected_due`. */
const CONFIRM_CHANGES: [before: string, after: string][] = [
  [
    "v_expected numeric; v_due numeric; begin",
    "v_expected numeric; v_due numeric; v_expected_due numeric; v_due_now numeric; begin",
  ],
  [
    `|| ' USD. Revísalo y vuelve a cobrar.');
    end if;
  end if;
  v_method := coalesce(nullif(p->>'payment_method', ''), v_order.payment_method::text);`,
    `|| ' USD. Revísalo y vuelve a cobrar.');
    end if;
  end if;
  if coalesce(jsonb_typeof(p->'expected_due'), 'null') <> 'null' then
    v_expected_due := public.try_numeric(p->>'expected_due');
    if v_expected_due is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Lo que falta cobrar no tiene el formato esperado.');
    end if;
    v_due_now := v_order.total - public.order_advance_applied(v_id);
    if round(v_expected_due, 2) <> v_due_now then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Lo que falta cobrar cambió mientras cobrabas: ahora falta '
          || case when v_due_now = trunc(v_due_now) then trunc(v_due_now)::text
                  else replace(to_char(v_due_now, 'FM999999990.00'), '.', ',') end
          || ' USD. Revísalo y vuelve a cobrar.');
    end if;
  end if;
  v_method := coalesce(nullif(p->>'payment_method', ''), v_order.payment_method::text);`,
  ],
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

/** El cuerpo de antes con los cambios aplicados (cada «antes» aparece una vez). */
function applied(body: string, changes: [string, string][]): string {
  let out = code(body);
  for (const [before, after] of changes) {
    const snippet = code(before);
    expect(out.split(snippet).length - 1, snippet).toBe(1);
    out = out.replace(snippet, () => code(after));
  }
  return out;
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

/** La migración que define la versión vigente y la anterior de una función. */
function lastTwo(name: string): [string | undefined, string | undefined] {
  const defining = migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
  return [defining.at(-1), defining.at(-2)];
}

/**
 * D84 (integración del lote 1): la migración de D81 y D82 vuelve a definir
 * `create_order` después de esta y se arma sobre la v28 (lo cuida
 * web-terminos-y-transferencia-sql.test.ts); aquí queda el lugar de la v28.
 */
const NEXT = "20261029345000_web_terminos_vigentes_y_transferencia_con_cuenta.sql";

/** Las migraciones que definen una función, en orden. */
function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

describe("create_order v28 (D74): el total que vio la caja y el servicio de todas las líneas", () => {
  it("va justo después de la v27 y antes de la de D81 y D82, y la vigente viene de ahí (D84)", () => {
    const chain = definitions("create_order");
    const at = chain.indexOf(NEW);
    expect(at).toBeGreaterThan(0);
    expect(chain.slice(at - 1, at + 2)).toEqual([BEFORE, NEW, NEXT]);
    const [signature, ...others] = functionHistory(events, "create_order");
    expect(others).toHaveLength(0);
    expect(signature.definition?.file && signature.definition.file >= NEW).toBe(true);
  });

  it("es la v27 con F-261 y F-257, y nada más", () => {
    expect(code(bodyIn(NEW, "create_order"))).toBe(
      applied(bodyIn(BEFORE, "create_order"), CHANGES)
    );
  });

  it("no suma códigos de error (cada uno ya tiene su texto en errors.create_order)", () => {
    expect(codesIn(bodyIn(NEW, "create_order"))).toEqual(
      codesIn(bodyIn(BEFORE, "create_order"))
    );
  });

  it("compara después de calcular el total y antes de reservar stock o escribir", () => {
    const body = latestFunctionBody("create_order");
    const total = body.indexOf("'invalid_total'");
    const check = body.indexOf("if round(v_expected, 2) <> v_sum then");
    const stock = body.indexOf("================= 4) Reserva de stock");
    const write = body.indexOf("================= 5) Escritura");
    expect(total).toBeGreaterThan(0);
    expect(check).toBeGreaterThan(total);
    expect(stock).toBeGreaterThan(check);
    expect(write).toBeGreaterThan(stock);
    // Solo el pedido que el panel registra cobrado; ni la web ni el modo agregar.
    expect(body).toContain(
      "if v_is_admin and v_append_id is null and v_res_account is null and v_pay_status = 'pagada'"
    );
  });

  it("los permisos siguen iguales y el comentario suma F-257 y F-261 sin perder lo anterior", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.create_order(jsonb, jsonb) from public;"
    );
    expect(sql).toContain(
      "grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;"
    );
    const [createOrder] = functionHistory(events, "create_order");
    const comment = createOrder.extras.findLast((e) => e.kind === "comment");
    // D84: la migración de D81 y D82 vuelve a escribir el comentario; el
    // vigente conserva estas frases.
    expect(comment?.file && comment.file >= NEW).toBe(true);
    for (const phrase of [
      "Única vía pública para crear pedidos.",
      "Desde F-18 no hay excepción para la semilla.",
      "Desde F-247 (28-oct), con ojo.append_order",
      "Desde F-248, al agregar una línea con alergias",
      "Desde F-257 (29-oct, D74)",
      "Desde F-261 (D74), en modo agregar",
    ])
      expect(comment?.text, phrase).toContain(phrase);
  });
});

describe("confirm_payment v6 (D75): lo que faltaba cobrar", () => {
  it("la vigente es la de la migración nueva, y la anterior es la v5", () => {
    expect(lastTwo("confirm_payment")).toEqual([NEW, BEFORE]);
  });

  it("es la v5 con expected_due, y nada más", () => {
    expect(code(bodyIn(NEW, "confirm_payment"))).toBe(
      applied(bodyIn(BEFORE, "confirm_payment"), CONFIRM_CHANGES)
    );
    expect(codesIn(bodyIn(NEW, "confirm_payment"))).toEqual(
      codesIn(bodyIn(BEFORE, "confirm_payment"))
    );
  });

  it("compara con la reserva y el pedido bloqueados y antes de marcarlo cobrado", () => {
    const body = code(latestFunctionBody("confirm_payment"));
    const reservation = body.indexOf("for update of r;");
    const lock = body.indexOf(
      "select * into v_order from public.orders where id = v_id for update;"
    );
    const check = body.indexOf(
      "v_due_now := v_order.total - public.order_advance_applied(v_id);"
    );
    const paid = body.indexOf("public.order_mark_paid(v_id, v_method, null)");
    expect(reservation).toBeGreaterThan(0);
    expect(lock).toBeGreaterThan(reservation);
    expect(check).toBeGreaterThan(lock);
    expect(paid).toBeGreaterThan(check);
  });

  it("los permisos siguen iguales y el comentario suma F-262", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.confirm_payment(jsonb) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.confirm_payment(jsonb) to authenticated;"
    );
    const [confirm] = functionHistory(events, "confirm_payment");
    const comment = confirm.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain("reservation_payment_pending");
    expect(comment?.text).toContain("Desde F-249 (28-oct), con expected_total");
    expect(comment?.text).toContain("Desde F-262 (29-oct, D75), con expected_due");
  });
});

describe("quote_service_charge (D74): el servicio con la regla de create_order", () => {
  const body = latestFunctionBody("quote_service_charge");

  it("SECURITY DEFINER, sin EXECUTE para public ni anon, y solo authenticated", () => {
    expect(body).toMatch(
      /\bstable\s+security definer\s+set search_path = public\s+as \$\$/
    );
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.quote_service_charge(text, jsonb, uuid) from public, anon;"
    );
    expect(sql).toContain(
      "grant execute on function public.quote_service_charge(text, jsonb, uuid) to authenticated;"
    );
  });

  it("el personal de la sucursal, la misma sucursal de create_order y su regla del servicio", () => {
    const steps = [
      "if auth.uid() is null or not (public.is_admin() or public.has_permission('orders.create')) then",
      "v_branch := coalesce(p_branch, public.default_branch_id());",
      "if not public.is_admin() and not public.has_permission('orders.create', v_branch) then",
      "'service_charge', public.order_lines_service(v_branch, p_order_type, v_lines)",
    ].map(code);
    const flat = code(body);
    let last = -1;
    for (const step of steps) {
      const at = flat.indexOf(step);
      expect(at, step).toBeGreaterThan(last);
      last = at;
    }
    // No escribe nada: solo lee y calcula.
    expect(body).not.toMatch(/\b(insert into|update public\.|delete from)\b/);
  });

  it("solo códigos de create_order, que ya tienen su texto en errors.create_order", () => {
    const createOrder = codesIn(latestFunctionBody("create_order"));
    for (const c of codesIn(body)) expect(createOrder, c).toContain(c);
  });
});
