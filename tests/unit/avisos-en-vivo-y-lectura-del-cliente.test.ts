import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D76 (29-oct; F-270, F-275): la migración 20261029305000 suma dos internas
 * que reescriben la orden sin cambiar valores (`orders_touch` y
 * `reservation_touch_orders`), copia `mark_driver_paid`,
 * `register_reservation_payment`, `verify_reservation_payment` y
 * `attach_order_receipt` con el toque y nada más, y deja lo interno del
 * pedido (`order_adjustments`, `order_delivery`, `order_item_modifiers`) para
 * el dueño y el personal. Esta prueba no necesita base: lee las migraciones y
 * `lib/my-account.ts`. Lo que hacen en la base lo prueban
 * `scripts/sql/verificar-reservas.sql` §18 y
 * `scripts/sql/verificar-ordenes-historial.sql` §4.
 *
 * D94 (3-nov, F-268): la migración 20261030105000 vuelve a definir
 * `mark_driver_paid` (la v4 es esta v3 con su bitácora, y la cuida
 * `domicilio-no-vuelve.test.ts`). Con la regla de D83 y D84, para ella esta
 * prueba fija el lugar de su v3 en la cadena (entre la v2 y la v4) y que el
 * comentario que dejó siga en el vigente; lo demás no cambia.
 */
const NEW = "20261029305000_avisos_en_vivo_y_lectura_del_cliente.sql";

/**
 * Cada copia: la migración de la versión anterior y su único cambio. Con
 * `next`, una migración posterior la vuelve a definir (D94).
 */
const COPIES: {
  name: string;
  signature: string;
  before: string;
  change: [before: string, after: string];
  next?: string;
}[] = [
  {
    name: "mark_driver_paid",
    signature: "uuid, boolean",
    before: "20261027080000_pedidos_del_negocio.sql",
    next: "20261030105000_domicilio_no_vuelve_a_la_cocina.sql",
    // La orden antes que la entrega: el orden de candados del cambio de estado.
    change: [
      "update public.order_delivery set driver_paid_at",
      "perform public.orders_touch(array[p_order_id]); update public.order_delivery set driver_paid_at",
    ],
  },
  {
    name: "register_reservation_payment",
    signature: "jsonb",
    before: "20261017030000_reservas_por_cuentas.sql",
    change: [
      "perform public.reservation_apply_advance(v_res.id);",
      "perform public.reservation_apply_advance(v_res.id); perform public.reservation_touch_orders(v_res.id);",
    ],
  },
  {
    name: "verify_reservation_payment",
    signature: "jsonb",
    before: "20261017030000_reservas_por_cuentas.sql",
    change: [
      "perform public.reservation_apply_advance(v_res.id);",
      "perform public.reservation_apply_advance(v_res.id); perform public.reservation_touch_orders(v_res.id);",
    ],
  },
  {
    name: "attach_order_receipt",
    signature: "jsonb",
    before: "20261028010000_comprobante_al_crear.sql",
    change: [
      "'plan', v_res.advance_plan, 'order_id', v_id)); return jsonb_build_object('ok', true, 'reservation_id'",
      "'plan', v_res.advance_plan, 'order_id', v_id)); perform public.reservation_touch_orders(v_res.id); return jsonb_build_object('ok', true, 'reservation_id'",
    ],
  },
];

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`). */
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

/** Los permisos de una función en una migración: sus `revoke` y `grant`, en orden. */
function grantsIn(file: string, name: string, signature: string): string[] {
  const head = `function public.${name}(${signature})`;
  return migrationText(file)
    .split("\n")
    .filter((l) => /^(revoke|grant) /.test(l) && l.includes(head));
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

/** La migración que define cada versión de una función, de la primera a la última. */
function definedIn(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

describe("las cuatro funciones con el toque (D76, F-270)", () => {
  for (const copy of COPIES) {
    describe(copy.name, () => {
      it("la vigente es la de la migración nueva (o va antes de la de D94), y la anterior es la que se copió", () => {
        const files = definedIn(copy.name);
        const [signature, ...others] = functionHistory(events, copy.name);
        expect(others).toHaveLength(0);
        if (copy.next) {
          // D94: la v3 va justo después de la que copió y antes de la v4 (D83).
          const at = files.indexOf(NEW);
          expect(files.slice(at - 1, at + 2)).toEqual([copy.before, NEW, copy.next]);
          expect(signature.definition?.file).toBe(copy.next);
          return;
        }
        expect(files.at(-1)).toBe(NEW);
        expect(files.at(-2)).toBe(copy.before);
        expect(signature.definition?.file).toBe(NEW);
      });

      it("es la anterior con el toque, y nada más", () => {
        const previous = code(bodyIn(copy.before, copy.name));
        const [before, after] = copy.change.map(code);
        expect(previous.split(before).length - 1, before).toBe(1);
        expect(code(bodyIn(NEW, copy.name))).toBe(previous.replace(before, () => after));
      });

      it("los permisos siguen iguales y el comentario suma D76", () => {
        expect(grantsIn(NEW, copy.name, copy.signature)).toEqual(
          grantsIn(copy.before, copy.name, copy.signature)
        );
        const [fn] = functionHistory(events, copy.name);
        const comment = fn.extras.findLast((e) => e.kind === "comment");
        // D94: el comentario vigente es el de la v4, que conserva el de D76.
        expect(comment?.file).toBe(copy.next ?? NEW);
        expect(comment?.text).toContain("Desde F-270 (29-oct, D76)");
        if (copy.next) {
          const own = events.find(
            (e) =>
              e.kind === "comment" && e.file === NEW && e.name === `public.${copy.name}`
          );
          expect(own?.text).toContain("Desde F-270 (29-oct, D76)");
        }
      });
    });
  }

  it("los comentarios de antes siguen enteros", () => {
    const [register] = functionHistory(events, "register_reservation_payment");
    expect(register.extras.findLast((e) => e.kind === "comment")?.text).toContain(
      "6.1 B: el personal con payments.confirm registra un pago de la reserva hecho en el local"
    );
    const [verify] = functionHistory(events, "verify_reservation_payment");
    expect(verify.extras.findLast((e) => e.kind === "comment")?.text).toContain(
      "6.1 B: el personal con payments.confirm verifica (se reparte en los platos) o rechaza"
    );
    const [attach] = functionHistory(events, "attach_order_receipt");
    expect(attach.extras.findLast((e) => e.kind === "comment")?.text).toContain(
      "6.4 (B6.1, Q-B6.9): liga la captura de una transferencia subida después."
    );
  });

  it("mark_driver_paid toca la orden después de mirar el negocio y antes de la entrega", () => {
    const body = code(latestFunctionBody("mark_driver_paid"));
    const tenant = body.indexOf("if not public.order_in_my_tenant(p_order_id) then");
    const touch = body.indexOf("perform public.orders_touch(array[p_order_id]);");
    const delivery = body.indexOf("update public.order_delivery");
    expect(tenant).toBeGreaterThan(0);
    expect(touch).toBeGreaterThan(tenant);
    expect(delivery).toBeGreaterThan(touch);
  });

  it("attach_order_receipt toca solo en la rama de reservas (el pedido ya escribe orders)", () => {
    const body = code(latestFunctionBody("attach_order_receipt"));
    expect(
      body.split("perform public.reservation_touch_orders(v_res.id);").length - 1
    ).toBe(1);
    const branch = body.indexOf("if v_order.reservation_account_id is not null then");
    const touch = body.indexOf("perform public.reservation_touch_orders(v_res.id);");
    const orderBranch = body.indexOf(
      "update public.orders set payment_receipt_url = v_url where id = v_id;"
    );
    expect(branch).toBeGreaterThan(0);
    expect(touch).toBeGreaterThan(branch);
    expect(orderBranch).toBeGreaterThan(touch);
  });
});

describe("las internas del toque (D76, F-270)", () => {
  it("orders_touch reescribe la fila sin cambiar valores y nadie la llama por la API", () => {
    const body = latestFunctionBody("orders_touch");
    expect(body).toMatch(/\bsecurity definer\s+set search_path = public\s+as \$\$/);
    expect(code(body)).toContain(
      "update public.orders set state_changed_at = state_changed_at where id = any(coalesce(p_ids, '{}'::uuid[]));"
    );
    // Solo ese UPDATE: ningún otro valor ni otra tabla.
    expect(code(body).match(/\bupdate\b/g)).toHaveLength(1);
    expect(code(body)).not.toMatch(/\b(insert into|delete from)\b/);
    expect(grantsIn(NEW, "orders_touch", "uuid[]")).toEqual([
      "revoke all on function public.orders_touch(uuid[]) from public, anon, authenticated;",
    ]);
  });

  it("reservation_touch_orders toca los pedidos de las cuentas de su reserva y es interna", () => {
    const body = code(latestFunctionBody("reservation_touch_orders"));
    expect(body).toContain("perform public.orders_touch(array(");
    expect(body).toContain(
      "join public.reservation_accounts a on a.id = o.reservation_account_id"
    );
    expect(body).toContain("where a.reservation_id = p_reservation");
    expect(grantsIn(NEW, "reservation_touch_orders", "uuid")).toEqual([
      "revoke all on function public.reservation_touch_orders(uuid) from public, anon, authenticated;",
    ]);
  });
});

describe("lo interno del pedido, solo para el dueño y el personal (D76, F-275)", () => {
  const sql = code(migrationText(NEW));

  /** El texto de la policy que crea la migración, hasta su punto y coma. */
  function policy(name: string, table: string): string {
    const head = `create policy ${name} on public.${table}`;
    const start = sql.indexOf(head);
    expect(start, head).toBeGreaterThan(0);
    expect(sql.indexOf(`drop policy if exists ${name} on public.${table};`)).toBeLessThan(
      start
    );
    return sql.slice(start, sql.indexOf(";", start));
  }

  it("los ajustes y los cambios de los platos siguen la regla de order_events", () => {
    for (const text of [
      policy("order_adjustments_select", "order_adjustments"),
      policy("order_item_modifiers_read", "order_item_modifiers"),
    ]) {
      expect(text).toContain("for select to authenticated");
      expect(text).toContain("(select public.is_admin())");
      expect(text).toContain(
        "o.branch_id = any((select public.permission_branches('orders.view'))::uuid[])"
      );
      expect(text).toContain("public.order_visible_without_history(o)");
      // Ni el titular del pedido ni «quien lea el pedido».
      expect(text).not.toContain("customer_id");
    }
  });

  it("el dueño lee los ajustes de su negocio: order_adjustments tiene tenant_id (F-127)", () => {
    // La misma regla que verificar-policies-del-negocio.sql §1 mira en la base.
    expect(policy("order_adjustments_select", "order_adjustments")).toContain(
      "((select public.is_admin()) and tenant_id = (select public.current_tenant_id()))"
    );
  });

  it("la entrega ya no la lee el titular del pedido", () => {
    expect(sql).toContain(
      "drop policy if exists order_delivery_owner_select on public.order_delivery;"
    );
    expect(sql).not.toContain("create policy order_delivery_owner_select");
  });

  it("«Mis pedidos» pide columnas, no `*`, y trae las de la captura que falta", () => {
    const source = readFileSync("lib/my-account.ts", "utf8");
    const start = source.indexOf("export async function loadMyOrders(");
    const body = source.slice(start, source.indexOf("\n}\n", start));
    const select = /\.select\(\s*"([^"]+)"/.exec(body)?.[1] ?? "";
    expect(select).not.toBe("");
    expect(select).not.toContain("*");
    for (const column of [
      "payment_receipt_url",
      "receipt_deadline_at",
      "reservation_account_id",
      "items:order_items(",
      "invoices:electronic_invoices(",
    ])
      expect(select, column).toContain(column);
  });
});
