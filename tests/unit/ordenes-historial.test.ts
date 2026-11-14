import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  ACTIVE_OR,
  applyOrdersCursor,
  applyOrdersFilter,
  formatOrdersCursor,
  isFromPreviousDay,
  KITCHEN_OPEN,
  orderHref,
  ORDERS_DAY_CHANGE_HOUR,
  ORDERS_DAY_CHANGE_LABEL,
  ORDERS_FILTERS,
  ORDERS_PAGE_SIZE,
  parseOrdersCursor,
  toOrdersPage,
  VISIBLE_TODAY_FIELD,
  type FilterableOrdersQuery,
} from "@/lib/admin-orders-pure";
import {
  HISTORY_CUSTOMER_MAX,
  hasHistoryFilters,
  historyDateBounds,
  historyHref,
  itemsSummary,
  parseCustomerQuery,
  parseOrderHistoryFilters,
  type OrderHistoryFilters,
} from "@/lib/order-history-pure";
import {
  GERENCIA_SECTIONS,
  gerenciaHome,
  gerenciaTabOpens,
} from "@/lib/gerencia-sections";
import {
  canOpen,
  panelHome,
  sectionOf,
  type PanelAccess,
} from "@/lib/panel-sections-pure";

/** D107.2: sin filtros, todo el historial; el valor que esperan las pruebas. */
const EMPTY_HISTORY_FILTERS: OrderHistoryFilters = {
  from: null,
  to: null,
  status: "todas",
  type: null,
  customer: null,
  before: null,
};

/**
 * Fila 2.3 del plan de la fase 2: Órdenes muestra lo de hoy (día de Quito),
 * lo abierto y las reservas que vienen; el historial está en Gerencia →
 * Órdenes con `orders.history`. Aquí, lo puro: el día de Quito, los filtros
 * de la dirección, el cursor de las páginas, la pestaña como filtro de
 * PostgREST y quién entra.
 */
const MIGRATION = "supabase/migrations/20261015080000_ordenes_hoy_e_historial.sql";
const ID_A = "5b249d91-0cab-4b41-b361-55a1e55ec125";
const ID_B = "22f75ad0-329b-468a-9b89-33c42c214c5c";

/** Anota las llamadas de una consulta de mentira (como la de supabase-js). */
class FakeQuery implements FilterableOrdersQuery<FakeQuery> {
  calls: string[] = [];
  filter(column: string, operator: string, value: unknown) {
    this.calls.push(`${column}=${operator}.${String(value)}`);
    return this;
  }
  or(filters: string) {
    this.calls.push(`or=(${filters})`);
    return this;
  }
}

describe("Órdenes de hoy: el día de Quito (2.3)", () => {
  it("un pedido es de un día anterior si se creó antes de las 00:00 de Quito", () => {
    // 2026-10-15 en Quito empieza a las 05:00 UTC (UTC-5, sin horario de verano).
    expect(isFromPreviousDay("2026-10-15T04:59:59Z", "2026-10-15")).toBe(true);
    expect(isFromPreviousDay("2026-10-15T05:00:00Z", "2026-10-15")).toBe(false);
    expect(isFromPreviousDay("2026-10-16T04:59:59.999Z", "2026-10-15")).toBe(false);
    expect(isFromPreviousDay("2026-10-14T12:00:00-05:00", "2026-10-15")).toBe(true);
    expect(isFromPreviousDay("no es una fecha", "2026-10-15")).toBe(false);
  });

  it("el rango del historial va de las 00:00 de Quito del primero a las 00:00 del día siguiente al último", () => {
    expect(historyDateBounds("2026-10-15", "2026-10-15")).toEqual({
      gte: "2026-10-15T05:00:00.000Z",
      lt: "2026-10-16T05:00:00.000Z",
    });
    expect(historyDateBounds(null, "2026-10-31").lt).toBe("2026-11-01T05:00:00.000Z");
    expect(historyDateBounds(null, "2026-12-31").lt).toBe("2027-01-01T05:00:00.000Z");
    expect(historyDateBounds(null, "2028-02-28").lt).toBe("2028-02-29T05:00:00.000Z");
    expect(historyDateBounds("2026-01-01", null)).toEqual({
      gte: "2026-01-01T05:00:00.000Z",
      lt: null,
    });
    expect(historyDateBounds(null, null)).toEqual({ gte: null, lt: null });
  });

  it("el día de Órdenes cambia a la misma hora en la pantalla y en la base", () => {
    const sql = readFileSync(join(process.cwd(), MIGRATION), "utf8");
    expect(ORDERS_DAY_CHANGE_LABEL).toBe("06:00");
    expect(sql).toContain(`'${ORDERS_DAY_CHANGE_HOUR} hours'::pg_catalog.interval`);
    // La regla usa ese día en sus tres brazos con fecha.
    expect(sql.match(/public\.orders_day_start\(pg_catalog\.now\(\)\)/g)).toHaveLength(3);
  });
});

describe("El cursor de las páginas: hora e id (revisión de 2.3)", () => {
  const at = "2026-10-11T21:30:00+00:00";

  it("lee la hora con su id, o solo la hora (direcciones de antes), y nada más", () => {
    expect(parseOrdersCursor(`${at}_${ID_A}`)).toEqual({ at, id: ID_A });
    expect(parseOrdersCursor(`${at}_${ID_A.toUpperCase()}`)).toEqual({ at, id: ID_A });
    expect(parseOrdersCursor(at)).toEqual({ at, id: null });
    for (const bad of [
      `${at}_`,
      `${at}_no-es-un-id`,
      `${at}_${ID_A}_${ID_B}`,
      `ayer_${ID_A}`,
      `${at},id.gt.0`,
      "2026-10-11T21:30:00",
      "",
      null,
      undefined,
    ])
      expect(parseOrdersCursor(bad), String(bad)).toBeNull();
  });

  it("se escribe y se vuelve a leer igual", () => {
    for (const cursor of [
      { at, id: ID_A },
      { at, id: null },
    ])
      expect(parseOrdersCursor(formatOrdersCursor(cursor))).toEqual(cursor);
  });

  it("sigue después del cursor: más viejo, o la misma hora con un id menor", () => {
    expect(applyOrdersCursor(new FakeQuery(), { at, id: ID_A }).calls).toEqual([
      `or=(created_at.lt."${at}",and(created_at.eq."${at}",id.lt.${ID_A}))`,
    ]);
    expect(applyOrdersCursor(new FakeQuery(), { at, id: null }).calls).toEqual([
      `created_at=lt.${at}`,
    ]);
    expect(applyOrdersCursor(new FakeQuery(), null).calls).toEqual([]);
  });

  it("pide una fila de más: si llega, hay otra página y el cursor es la última que se muestra", () => {
    const rows = Array.from({ length: ORDERS_PAGE_SIZE + 1 }, (_, i) => ({
      id: i === ORDERS_PAGE_SIZE - 1 ? ID_A : ID_B,
      created_at: at,
    }));
    const full = toOrdersPage(rows);
    expect(full.rows).toHaveLength(ORDERS_PAGE_SIZE);
    expect(full.nextCursor).toEqual({ at, id: ID_A });
    // Justo una página: no hay «Ver más» (antes salía una página vacía).
    expect(toOrdersPage(rows.slice(0, ORDERS_PAGE_SIZE)).nextCursor).toBeNull();
    expect(toOrdersPage([]).nextCursor).toBeNull();
  });

  it("un pedido de cualquier día se abre en Órdenes por su id", () => {
    expect(orderHref(ID_A)).toBe(`/admin/ordenes?pedido=${ID_A}`);
  });
});

describe("Gerencia → Órdenes: filtros de la dirección (S11)", () => {
  it("lee los filtros buenos y los normaliza", () => {
    expect(
      parseOrderHistoryFilters({
        desde: "2026-10-01",
        hasta: "2026-10-15",
        estado: "pagadas",
        tipo: "reserva",
        cliente: "  Ana   María ",
        antes: `2026-10-11T23:10:15.123+00:00_${ID_A}`,
      })
    ).toEqual({
      from: "2026-10-01",
      to: "2026-10-15",
      status: "pagadas",
      type: "reserva",
      customer: "Ana María",
      before: { at: "2026-10-11T23:10:15.123+00:00", id: ID_A },
    });
  });

  it("ignora lo raro: fechas imposibles, pestañas, tipos y cursores que no existen, valores repetidos", () => {
    expect(
      parseOrderHistoryFilters({
        desde: "2026-13-45",
        hasta: "ayer",
        estado: "todas;drop table orders",
        tipo: "delivery",
        cliente: "%%__**",
        antes: "2026-10-11T23:10:15Z,id.gt.0",
      })
    ).toEqual(EMPTY_HISTORY_FILTERS);
    expect(parseOrderHistoryFilters({ estado: ["pagadas", "canceladas"] }).status).toBe(
      "todas"
    );
    expect(parseOrderHistoryFilters({})).toEqual(EMPTY_HISTORY_FILTERS);
  });

  it("un rango al revés se ignora entero; un solo extremo vale", () => {
    const f = parseOrderHistoryFilters({ desde: "2026-10-15", hasta: "2026-10-01" });
    expect([f.from, f.to]).toEqual([null, null]);
    expect(parseOrderHistoryFilters({ hasta: "2026-10-01" }).to).toBe("2026-10-01");
  });

  it("el nombre sale sin comodines de LIKE ni de PostgREST y con su tope", () => {
    expect(parseCustomerQuery("50% off_x*y\\z")).toBe("50 off x y z");
    expect(parseCustomerQuery("   ")).toBeNull();
    expect(parseCustomerQuery(null)).toBeNull();
    expect(parseCustomerQuery("a".repeat(HISTORY_CUSTOMER_MAX + 20))).toHaveLength(
      HISTORY_CUSTOMER_MAX
    );
  });

  it("la dirección omite lo que está por defecto y vuelve a leerse igual", () => {
    expect(historyHref(EMPTY_HISTORY_FILTERS)).toBe("/admin/gerencia/ordenes");
    const filters = {
      from: "2026-10-01",
      to: "2026-10-15",
      status: "canceladas" as const,
      type: "domicilio" as const,
      customer: "José Pérez",
      before: { at: "2026-10-11T23:10:15Z", id: ID_A },
    };
    const href = historyHref(filters);
    expect(href).toBe(
      `/admin/gerencia/ordenes?desde=2026-10-01&hasta=2026-10-15&estado=canceladas&tipo=domicilio&cliente=Jos%C3%A9+P%C3%A9rez&antes=2026-10-11T23%3A10%3A15Z_${ID_A}`
    );
    const params = Object.fromEntries(new URL(href, "http://x").searchParams);
    expect(parseOrderHistoryFilters(params)).toEqual(filters);
    expect(hasHistoryFilters(EMPTY_HISTORY_FILTERS)).toBe(false);
    expect(
      hasHistoryFilters({
        ...EMPTY_HISTORY_FILTERS,
        before: { at: "2026-10-11T23:10:15Z", id: ID_A },
      })
    ).toBe(false);
    expect(hasHistoryFilters({ ...EMPTY_HISTORY_FILTERS, status: "pagadas" })).toBe(true);
  });

  it("los platos de una fila se resumen en una línea", () => {
    expect(
      itemsSummary([
        {
          name: "Lomo",
          variant_label: "Doble",
          quantity: 2,
          modifiers_label: "sin cebolla",
        },
        { name: "Coca-Cola", variant_label: null, quantity: 1, modifiers_label: null },
      ])
    ).toBe("2 × Lomo (Doble) [sin cebolla] · 1 × Coca-Cola");
    expect(itemsSummary(undefined)).toBe("");
  });
});

describe("La pestaña como filtro de PostgREST, la misma en Órdenes y el historial", () => {
  const callsOf = (filter: (typeof ORDERS_FILTERS)[number]) =>
    applyOrdersFilter(new FakeQuery(), filter).calls;

  it("cada pestaña filtra lo suyo; «todas» no filtra", () => {
    expect(callsOf("nuevas")).toEqual(["status=eq.nueva"]);
    expect(callsOf("camino")).toEqual(["status=in.(motorizado,retirada)"]);
    expect(callsOf("sin_pagar")).toEqual([
      "payment_status=neq.pagada",
      "status=neq.cancelada",
    ]);
    expect(callsOf("pagadas")).toEqual(["payment_status=eq.pagada"]);
    expect(callsOf("canceladas")).toEqual(["status=eq.cancelada"]);
    expect(callsOf("activas")).toEqual([
      "status=neq.cancelada",
      "or=(status.in.(nueva,preparando,motorizado,retirada),payment_status.neq.pagada)",
    ]);
    expect(callsOf("todas")).toEqual([]);
    for (const tab of ORDERS_FILTERS) expect(() => callsOf(tab)).not.toThrow();
  });

  it("«abierta» es lo mismo en la pantalla y en la regla de la base", () => {
    const sql = readFileSync(join(process.cwd(), MIGRATION), "utf8");
    // La función que usan las policies y la columna calculada de Órdenes.
    expect(sql).toContain(`function public.${VISIBLE_TODAY_FIELD}(o public.orders)`);
    expect(sql).toContain(`'{${KITCHEN_OPEN.join(",")}}'::public.order_status[]`);
    expect(sql).toMatch(/payment_status operator\(pg_catalog\.<>\) 'pagada'/);
    expect(ACTIVE_OR).toBe(
      `status.in.(${KITCHEN_OPEN.join(",")}),payment_status.neq.pagada`
    );
    // Y el índice de las abiertas tiene el mismo predicado.
    expect(sql).toContain(`status in ('${KITCHEN_OPEN.join("', '")}')`);
  });
});

describe("Quién entra a Gerencia y quién ve el historial (2.3)", () => {
  const management = sectionOf("/admin/gerencia")!;
  const ordersTab = GERENCIA_SECTIONS.find((s) => s.slug === "ordenes")!;
  const only = (...permissions: string[]): PanelAccess => ({ admin: false, permissions });

  it("todo permiso de una pestaña de Gerencia abre Gerencia", () => {
    for (const tab of GERENCIA_SECTIONS)
      for (const key of tab.permissions ?? [])
        expect(canOpen(only(key), management), `${tab.key}: ${key}`).toBe(true);
  });

  it("quien ve a los clientes entra a Gerencia → Clientes", () => {
    for (const access of [
      only("customers.view"),
      only("customers.view", "customers.export"),
    ]) {
      expect(panelHome(access)).toBe("/admin/gerencia");
      expect(gerenciaHome(access)).toBe("/admin/gerencia/clientes");
    }
  });

  it("customers.export solo no abre Gerencia ni Clientes (la base no le lista nada)", () => {
    const exportOnly = only("customers.export");
    const customersTab = GERENCIA_SECTIONS.find((s) => s.slug === "clientes")!;
    expect(canOpen(exportOnly, management)).toBe(false);
    expect(gerenciaTabOpens(exportOnly, customersTab)).toBe(false);
    expect(gerenciaHome(exportOnly)).toBeNull();
    expect(panelHome(exportOnly)).toBeNull();
  });

  it("el historial lo abre orders.history; Caja y Empleado no lo ven", () => {
    expect(gerenciaTabOpens({ admin: true, permissions: [] }, ordersTab)).toBe(true);
    expect(gerenciaTabOpens(only("orders.view", "orders.history"), ordersTab)).toBe(true);
    expect(gerenciaHome(only("orders.history"))).toBe("/admin/gerencia/ordenes");
    const cashier = only(
      "orders.view",
      "orders.create",
      "orders.update_status",
      "payments.confirm",
      "cash.operate"
    );
    expect(gerenciaTabOpens(cashier, ordersTab)).toBe(false);
    expect(gerenciaTabOpens(only("orders.view"), ordersTab)).toBe(false);
    expect(canOpen(only("orders.view"), management)).toBe(false);
  });
});
