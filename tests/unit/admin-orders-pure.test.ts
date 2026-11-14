import { describe, expect, it } from "vitest";
import {
  KITCHEN_OPEN,
  parseOrdersCursor,
  parseOrdersFilter,
  sortByKitchenPriority,
} from "@/lib/admin-orders-pure";
import { FAILED_ORDERS_KPIS, parseOrdersKpis } from "@/lib/orders-kpis-pure";
import { latestFunctionBody } from "./migraciones";

describe("Panel → Órdenes: pestaña, cursor y orden (H33)", () => {
  it("la pestaña desconocida o vacía es «activas»", () => {
    expect(parseOrdersFilter(undefined)).toBe("activas");
    expect(parseOrdersFilter("sin_pagar")).toBe("sin_pagar");
    expect(parseOrdersFilter("todas;drop table orders")).toBe("activas");
  });

  it("el cursor solo acepta una hora con zona, como la manda PostgREST", () => {
    // Desde la revisión de 2.3 lleva también el id (ordenes-historial.test.ts);
    // una dirección de antes, solo con la hora, sigue valiendo.
    expect(parseOrdersCursor("2026-10-11T23:10:15.123456+00:00")).toEqual({
      at: "2026-10-11T23:10:15.123456+00:00",
      id: null,
    });
    expect(parseOrdersCursor("2026-10-11T23:10:15Z")).toEqual({
      at: "2026-10-11T23:10:15Z",
      id: null,
    });
    expect(parseOrdersCursor("2026-10-11")).toBeNull();
    expect(parseOrdersCursor("2026-13-45T99:99:99Z")).toBeNull();
    expect(parseOrdersCursor("2026-10-11T23:10:15Z,id.gt.0")).toBeNull();
    expect(parseOrdersCursor(undefined)).toBeNull();
  });

  it("las activas salen primero por preparar y después en camino", () => {
    const sorted = sortByKitchenPriority([
      { id: 1, status: "motorizado" },
      { id: 2, status: "entregado" },
      { id: 3, status: "nueva" },
      { id: 4, status: "preparando" },
      { id: 5, status: "retirada" },
    ]);
    expect(sorted.map((o) => o.id)).toEqual([3, 4, 1, 5, 2]);
  });
});

describe("La cabecera de Órdenes en la base (D50, F-260)", () => {
  it("«Activas» y «Sin pagar» de orders_kpis son las pestañas de la pantalla", () => {
    const body = latestFunctionBody("orders_kpis");
    expect(body).toContain(`'{${KITCHEN_OPEN.join(",")}}'::public.order_status[]`);
    expect(body).toContain("o.payment_status <> 'pagada'");
  });

  it("«Ventas de hoy» usa la misma regla que Finanzas (order_net_sale)", () => {
    expect(latestFunctionBody("orders_kpis")).toContain("sum(public.order_net_sale(o))");
    expect(latestFunctionBody("daily_points")).toContain("sum(public.order_net_sale(x))");
    expect(latestFunctionBody("order_net_sale")).toContain("o.total - o.service_charge");
  });
});

describe("La cabecera de Órdenes en la pantalla (D50, F-260)", () => {
  const owner = {
    ok: true,
    day: "2026-10-28",
    active: 3,
    unpaid: 2,
    paid_count_today: 37,
    sales_today: 134.35,
    collected_today: 933.5,
    service_collected_today: 0,
  };

  it("lee la respuesta de orders_kpis del dueño", () => {
    expect(parseOrdersKpis(owner)).toEqual({
      active: 3,
      unpaid: 2,
      paidCountToday: 37,
      salesToday: 134.35,
      collectedToday: 933.5,
      degraded: false,
    });
  });

  it("sin Finanzas la base no da el dinero: null, y no es un fallo", () => {
    const kpis = parseOrdersKpis({ ...owner, sales_today: null, collected_today: null });
    expect(kpis.salesToday).toBeNull();
    expect(kpis.collectedToday).toBeNull();
    expect(kpis.paidCountToday).toBe(37);
    expect(kpis.degraded).toBe(false);
  });

  it("{ok: false} o una forma desconocida dejan degraded (C5, C11)", () => {
    const forbidden = { ok: false, error: "forbidden", message: "No tienes permiso." };
    for (const reply of [
      forbidden,
      null,
      "ok",
      { ...owner, ok: undefined },
      { ...owner, active: "3" },
      { ...owner, unpaid: -1 },
      { ...owner, paid_count_today: 1.5 },
      { ...owner, sales_today: "134.35" },
      { ...owner, collected_today: undefined },
    ])
      expect(parseOrdersKpis(reply), JSON.stringify(reply)).toEqual(FAILED_ORDERS_KPIS);
    expect(FAILED_ORDERS_KPIS.degraded).toBe(true);
    expect(FAILED_ORDERS_KPIS.salesToday).toBeNull();
  });
});
