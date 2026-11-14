import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { canReopenToKitchen } from "@/lib/reopen-pure";
import type { OrderStatus } from "@/lib/types";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D94 (3-nov; F-268, respuesta 6 del dueño del 30-oct): un domicilio que ya
 * salió no vuelve a la cocina y un viaje registrado no se pisa. La migración
 * 20261030105000 copia `reopen_order` (con el rechazo del domicilio),
 * `dispatch_order` (sin pisar el viaje y con su bitácora) y
 * `mark_driver_paid` (con su bitácora), y nada más; la tarjeta no ofrece el
 * botón (`lib/reopen-pure.ts`). Lo que hacen en la base lo prueban
 * `scripts/sql/verificar-domicilio-no-vuelve.sql` y
 * `verificar-decisiones-del-flujo.sql` §1.
 */
const NEW = "20261030105000_domicilio_no_vuelve_a_la_cocina.sql";
const V2 = "20261027080000_pedidos_del_negocio.sql";
const PAID_V3 = "20261029305000_avisos_en_vivo_y_lectura_del_cliente.sql";

describe("la tarjeta ofrece «Volver a la cocina» (D94)", () => {
  const order = (order_type: string, status: OrderStatus, not_picked_up_at?: string) => ({
    order_type,
    status,
    not_picked_up_at: not_picked_up_at ?? null,
  });

  it("en lo entregado o listo de la mesa, para llevar y la reserva", () => {
    expect(canReopenToKitchen(order("restaurante", "entregado"))).toBe(true);
    expect(canReopenToKitchen(order("para_llevar", "retirada"))).toBe(true);
    expect(canReopenToKitchen(order("para_llevar", "entregado"))).toBe(true);
    expect(canReopenToKitchen(order("reserva", "entregado"))).toBe(true);
  });

  it("no en un domicilio que ya salió («En camino» o entregado)", () => {
    expect(canReopenToKitchen(order("domicilio", "motorizado"))).toBe(false);
    expect(canReopenToKitchen(order("domicilio", "entregado"))).toBe(false);
    // Un domicilio que no salió (un estado que la cocina no da) sí, como la base.
    expect(canReopenToKitchen(order("domicilio", "retirada"))).toBe(true);
  });

  it("no en lo que sigue en la cocina, lo cancelado ni un «No retirado»", () => {
    for (const status of ["nueva", "preparando", "cancelada"] as OrderStatus[])
      expect(canReopenToKitchen(order("restaurante", status)), status).toBe(false);
    expect(
      canReopenToKitchen(order("para_llevar", "entregado", "2026-11-03T12:00:00Z"))
    ).toBe(false);
  });

  it("la tarjeta usa esa regla y ya no tiene su propia lista", () => {
    const source = readFileSync(
      "components/admin/order-card/OrderCardActions.tsx",
      "utf8"
    );
    expect(source).toContain('import { canReopenToKitchen } from "@/lib/reopen-pure";');
    expect(source).toContain("canReopenToKitchen(order)");
    expect(source).not.toContain("REOPENABLE");
  });
});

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

/** La versión anterior con los reemplazos (cada uno una vez), en código normalizado. */
function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(out.split(code(from)).length - 1, from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

/** Los permisos de una función en una migración: sus `revoke` y `grant`, en orden. */
function grantsIn(file: string, name: string, signature: string): string[] {
  const head = `function public.${name}(${signature})`;
  return migrationText(file)
    .split("\n")
    .filter((l) => /^(revoke|grant) /.test(l) && l.includes(head));
}

/** Las migraciones que definen la función, en orden. */
function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

/** Cada copia: su versión anterior, su firma y sus cambios exactos. */
const COPIES: {
  name: string;
  signature: string;
  before: string;
  changes: [string, string][];
}[] = [
  {
    name: "reopen_order",
    signature: "jsonb",
    before: V2,
    changes: [
      [
        "'message', 'Solo vuelve a la cocina un pedido entregado, listo para retirar o en camino.'); end if;",
        `'message', 'Solo vuelve a la cocina un pedido entregado, listo para retirar o en camino.'); end if;
         if v_order.order_type = 'domicilio' and v_order.status in ('motorizado', 'entregado') then
           return jsonb_build_object('ok', false, 'error', 'invalid_state',
             'message', 'Este domicilio ya salió con el motorizado: no vuelve a la cocina. Lo que falte o salió mal va en una orden nueva.');
         end if;`,
      ],
    ],
  },
  {
    name: "dispatch_order",
    signature: "uuid, uuid, numeric",
    before: V2,
    changes: [
      ["v_driver record; begin", "v_driver record; v_trip record; begin"],
      [
        "'message', 'Solo se despachan pedidos a domicilio.'); end if;",
        `'message', 'Solo se despachan pedidos a domicilio.'); end if;
         select d.dispatched_at, dr.alias into v_trip
           from public.order_delivery d left join public.delivery_drivers dr on dr.id = d.driver_id
          where d.order_id = p_order_id and d.dispatched_at is not null;
         if found then
           return jsonb_build_object('ok', false, 'error', 'invalid_state',
             'message', 'Este domicilio ya salió' || coalesce(' con «' || v_trip.alias || '»', '')
               || ': el viaje registrado (motorizado, costo, entrega y pago) no se cambia.');
         end if;`,
      ],
      [
        "insert into public.order_delivery (order_id, driver_id, driver_cost, dispatched_at)",
        "insert into public.order_delivery as d (order_id, driver_id, driver_cost, dispatched_at)",
      ],
      [
        "driver_paid_at = null; update public.orders set status = 'motorizado' where id = p_order_id;",
        `driver_paid_at = null
          where d.dispatched_at is null;
         if not found then
           raise exception 'dispatch_order: el viaje de este pedido ya estaba registrado.' using errcode = 'P0001';
         end if;
         update public.orders set status = 'motorizado' where id = p_order_id;
         perform public.log_audit('orders.dispatched', 'order', p_order_id::text,
           jsonb_build_object('driver_id', p_driver_id, 'driver_cost', round(p_driver_cost, 2)));`,
      ],
    ],
  },
  {
    name: "mark_driver_paid",
    signature: "uuid, boolean",
    before: PAID_V3,
    changes: [
      [
        "end if; return jsonb_build_object('ok', true, 'order_id', p_order_id, 'paid', p_paid);",
        `end if;
         perform public.log_audit(case when p_paid then 'orders.driver_paid' else 'orders.driver_unpaid' end,
           'order', p_order_id::text, jsonb_build_object('paid', p_paid));
         return jsonb_build_object('ok', true, 'order_id', p_order_id, 'paid', p_paid);`,
      ],
    ],
  },
];

describe("las tres funciones de D94 son las anteriores con su cambio, y nada más", () => {
  for (const copy of COPIES) {
    describe(copy.name, () => {
      it("la vigente es la de la migración nueva, y la anterior es la que se copió", () => {
        expect(definitions(copy.name).slice(-2)).toEqual([copy.before, NEW]);
        expect(code(latestFunctionBody(copy.name))).toBe(code(bodyIn(NEW, copy.name)));
        const [signature, ...others] = functionHistory(events, copy.name);
        expect(others).toHaveLength(0);
        expect(signature.definition?.file).toBe(NEW);
      });

      it("es la anterior con su cambio, y nada más", () => {
        expect(code(bodyIn(NEW, copy.name))).toBe(
          apply(bodyIn(copy.before, copy.name), copy.changes)
        );
      });

      it("los permisos siguen iguales y el comentario dice D94", () => {
        expect(grantsIn(NEW, copy.name, copy.signature)).toEqual(
          grantsIn(copy.before, copy.name, copy.signature)
        );
        const [fn] = functionHistory(events, copy.name);
        const comment = fn.extras.findLast((e) => e.kind === "comment");
        expect(comment?.file).toBe(NEW);
        expect(comment?.text).toContain("Desde D94 (F-268)");
      });
    });
  }

  it("los comentarios de antes siguen enteros", () => {
    const comment = (name: string) =>
      functionHistory(events, name)[0].extras.findLast((e) => e.kind === "comment")?.text;
    expect(comment("reopen_order")).toContain(
      "F-46 (B6.6): vuelve a la cocina un pedido entregado, listo para retirar o en camino"
    );
    expect(comment("mark_driver_paid")).toContain(
      "Desde F-270 (29-oct, D76) reescribe sin cambiar valores la orden que toca (orders_touch)"
    );
  });

  it("mark_driver_paid sigue tocando la orden después de mirar el negocio y antes de la entrega", () => {
    const body = code(latestFunctionBody("mark_driver_paid"));
    const tenant = body.indexOf("if not public.order_in_my_tenant(p_order_id) then");
    const touch = body.indexOf("perform public.orders_touch(array[p_order_id]);");
    const delivery = body.indexOf("update public.order_delivery");
    const audit = body.indexOf("perform public.log_audit(");
    expect(tenant).toBeGreaterThan(0);
    expect(touch).toBeGreaterThan(tenant);
    expect(delivery).toBeGreaterThan(touch);
    expect(audit).toBeGreaterThan(delivery);
  });

  it("la bitácora del despacho no guarda el alias del motorizado (DR20: se borra a los 30 días)", () => {
    const body = code(latestFunctionBody("dispatch_order"));
    const call = body.slice(body.indexOf("perform public.log_audit('orders.dispatched'"));
    expect(call.slice(0, call.indexOf(";"))).not.toContain("alias");
  });
});

describe("las acciones nuevas tienen su texto en la bitácora (D94)", () => {
  it("orders.dispatched, orders.driver_paid y orders.driver_unpaid", () => {
    for (const action of [
      "orders.dispatched",
      "orders.driver_paid",
      "orders.driver_unpaid",
    ])
      expect(AUDIT_ACTIONS as readonly string[], action).toContain(action);
  });
});
