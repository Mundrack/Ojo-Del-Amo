import { describe, expect, it } from "vitest";
import type { MarketingFilters } from "@/lib/marketing-pure";
import {
  clearSectorFiltersHref,
  customersView,
  hasSectorFilters,
  ignoredOnMap,
  mapFilters,
  sectorChips,
  sectorsHref,
  sectorsNotice,
  zoneDetail,
  type SectorsNoticeInput,
} from "@/lib/sectors-pure";
import type { ZoneProperties } from "@/lib/zones-pure";

/**
 * Mapa por sectores (2026-10-15): qué filtros usa el mapa (sin la persona ni
 * el sector, docs/31), los activos como chips, el aviso cuando el mapa no
 * tiene qué pintar y el detalle de un sector con la regla k: nunca cifras sin
 * k pedidos de k clientes, y los clientes del programa solo separados si cada
 * grupo tiene 0 o al menos k.
 */
const PATH = "/admin/marketing/sectores";
const RANGE: MarketingFilters = { from: "2026-07-01", to: "2026-09-30" };
const ITEM = "11111111-2222-4333-8444-555555555555";
const ZONE = "99999999-8888-4777-8666-555555555555";
const PERSON = "p:aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee";
const K = 3;

const query = (href: string | null) => new URLSearchParams(href?.split("?")[1] ?? "");

describe("Sectores · el mapa no se filtra por persona ni por sector", () => {
  const withBoth: MarketingFilters = { ...RANGE, weekday: 2, person: PERSON, zone: ZONE };

  it("los filtros del mapa dejan fuera la persona y el sector, y nada más", () => {
    expect(mapFilters(withBoth)).toEqual({ ...RANGE, weekday: 2 });
    expect(withBoth.person).toBe(PERSON);
  });

  it("dice qué filtros de la dirección deja de lado", () => {
    expect(ignoredOnMap(withBoth)).toEqual(["person", "zone"]);
    expect(ignoredOnMap({ ...RANGE, zone: ZONE })).toEqual(["zone"]);
    expect(ignoredOnMap(RANGE)).toEqual([]);
  });

  it("los enlaces de Sectores nunca llevan la persona ni el sector", () => {
    const href = query(sectorsHref(PATH, withBoth, "orders"));
    expect(href.get("person")).toBeNull();
    expect(href.get("zone")).toBeNull();
    expect(href.get("weekday")).toBe("2");
    expect(href.get("metric")).toBe("orders");
  });
});

describe("Sectores · los filtros a la vista", () => {
  const full: MarketingFilters = {
    ...RANGE,
    menuItemId: ITEM,
    category: "parrilla",
    weekday: 5,
    hourFrom: 18,
    hourTo: 22,
    orderType: "domicilio",
    channel: "web",
    person: PERSON,
    zone: ZONE,
  };

  it("pone el rango primero, la métrica al final y un chip por filtro del mapa", () => {
    const chips = sectorChips(PATH, full, "orders");
    expect(chips.map((c) => c.key)).toEqual([
      "range",
      "item",
      "category",
      "weekday",
      "hours",
      "type",
      "channel",
      "metric",
    ]);
    expect(chips[0]).toMatchObject({ value: "2026-07-01", until: "2026-09-30" });
    expect(chips.find((c) => c.key === "hours")).toMatchObject({
      value: "18",
      until: "22",
    });
    // El rango y la métrica no se quitan; lo demás sí.
    expect(chips.filter((c) => c.removeHref === null).map((c) => c.key)).toEqual([
      "range",
      "metric",
    ]);
    expect(sectorChips(PATH, RANGE, "revenue").map((c) => c.key)).toEqual([
      "range",
      "metric",
    ]);
  });

  it("quitar un chip deja los demás filtros del mapa, el rango y la métrica", () => {
    const chips = sectorChips(PATH, full, "orders");
    const withoutItem = query(chips.find((c) => c.key === "item")!.removeHref);
    expect(withoutItem.get("item")).toBeNull();
    expect(withoutItem.get("weekday")).toBe("5");
    expect(withoutItem.get("metric")).toBe("orders");
    expect(withoutItem.get("from")).toBe("2026-07-01");
    expect(withoutItem.get("person")).toBeNull();
    // Las horas van juntas: se quitan las dos.
    const withoutHours = query(chips.find((c) => c.key === "hours")!.removeHref);
    expect(withoutHours.get("hour_from")).toBeNull();
    expect(withoutHours.get("hour_to")).toBeNull();
    expect(withoutHours.get("channel")).toBe("web");
    expect(withoutHours.get("item")).toBe(ITEM);
  });

  it("«Quitar filtros» deja el rango y la métrica, y solo aparece con filtros del mapa", () => {
    const clear = query(clearSectorFiltersHref(PATH, full, "avg_ticket"));
    expect([...clear.keys()].sort()).toEqual(["from", "metric", "to"]);
    expect(clear.get("metric")).toBe("avg_ticket");
    expect(hasSectorFilters(full)).toBe(true);
    expect(hasSectorFilters(RANGE)).toBe(false);
    // La persona y el sector no filtran el mapa: no cuentan.
    expect(hasSectorFilters({ ...RANGE, zone: ZONE, person: PERSON })).toBe(false);
  });
});

describe("Sectores · el aviso en vez de un mapa mudo", () => {
  const input = (over: Partial<SectorsNoticeInput>): SectorsNoticeInput => ({
    moduleOn: true,
    filters: RANGE,
    deliveryOrders: 0,
    zonesShown: 0,
    hiddenZones: 0,
    ...over,
  });

  it("con sectores con cifras no hace falta aviso, salvo una nota si el mapa de entregas está apagado", () => {
    expect(sectorsNotice(input({ zonesShown: 2, deliveryOrders: 9 }))).toBeNull();
    expect(
      sectorsNotice(input({ moduleOn: false, zonesShown: 2, deliveryOrders: 9 }))
    ).toMatchObject({ kind: "module_off", showMap: true });
  });

  it("hay domicilios con ubicación, pero ningún sector llega a k: lo dice sin dar la cifra", () => {
    const notice = sectorsNotice(input({ hiddenZones: 1, deliveryOrders: 5 }));
    expect(notice).toEqual({ kind: "all_hidden", showMap: false, deliveries: 5 });
  });

  it("el tipo de pedido que deja fuera los domicilios", () => {
    expect(
      sectorsNotice(input({ filters: { ...RANGE, orderType: "para_llevar" } }))?.kind
    ).toBe("type_excluded");
  });

  it("culpa a los filtros solo si con ellos no queda ningún domicilio", () => {
    const weekday = { ...RANGE, weekday: 2 };
    expect(sectorsNotice(input({ filters: weekday }))?.kind).toBe("filtered_empty");
    // Hay domicilios que cumplen el filtro, sin pin: la causa es la ubicación.
    expect(sectorsNotice(input({ filters: weekday, deliveryOrders: 40 }))).toMatchObject({
      kind: "no_location",
      deliveries: 40,
    });
    // Y con el mapa de entregas apagado, eso es lo que se dice (con su enlace).
    expect(
      sectorsNotice(input({ filters: weekday, deliveryOrders: 40, moduleOn: false }))
        ?.kind
    ).toBe("module_off");
    expect(
      sectorsNotice(
        input({ filters: { ...RANGE, menuItemId: ITEM }, deliveryOrders: 120 })
      )?.kind
    ).toBe("no_location");
  });

  it("el mapa de entregas apagado, domicilios sin pin o ningún domicilio", () => {
    expect(sectorsNotice(input({ moduleOn: false, deliveryOrders: 326 }))).toMatchObject({
      kind: "module_off",
      showMap: false,
      deliveries: 326,
    });
    // Lo que pasó en producción con la semilla: domicilios sin pin.
    expect(sectorsNotice(input({ deliveryOrders: 326 }))).toMatchObject({
      kind: "no_location",
      deliveries: 326,
    });
    expect(sectorsNotice(input({}))?.kind).toBe("no_delivery");
    expect(sectorsNotice(input({ moduleOn: false }))?.kind).toBe("module_off");
  });

  it("el tipo «a domicilio» no cuenta como un filtro que vacía el mapa", () => {
    const domicilio = { ...RANGE, orderType: "domicilio" as const };
    expect(sectorsNotice(input({ filters: domicilio }))?.kind).toBe("no_delivery");
    expect(sectorsNotice(input({ filters: domicilio, deliveryOrders: 12 }))?.kind).toBe(
      "no_location"
    );
  });
});

describe("Sectores · el detalle de un sector con la regla k", () => {
  const props = (over: Partial<ZoneProperties>): ZoneProperties => ({
    zone_id: "z",
    name: "Carcelén",
    kind: "urbana",
    shown: true,
    orders: 12,
    revenue: 240,
    avg_ticket: 20,
    delivery_minutes: 35,
    driver_cost: 18,
    delivery_fee: 12,
    peak_hour: 20,
    top_items: [
      { item: "Big Smash", units: 9 },
      { item: "Oveja Negra", units: 5 },
    ],
    customers_frequent: 3,
    customers_occasional: 4,
    ...over,
  });

  it("da pedidos, ventas, ticket, plato más pedido y los clientes del programa", () => {
    const view = zoneDetail(props({}), K, true);
    expect(view).toMatchObject({
      name: "Carcelén",
      shown: true,
      orders: 12,
      revenue: 240,
      avgTicket: 20,
      topItem: { item: "Big Smash", units: 9 },
      otherItems: [{ item: "Oveja Negra", units: 5 }],
      customers: { state: "split", frequent: 3, occasional: 4 },
      peakHour: 20,
    });
  });

  it("sin `shown` (k pedidos de k clientes) o con menos de k pedidos no da ninguna cifra", () => {
    expect(zoneDetail(props({ orders: 2 }), K, true)).toEqual({
      name: "Carcelén",
      shown: false,
    });
    expect(zoneDetail(props({ shown: false }), K, true)).toEqual({
      name: "Carcelén",
      shown: false,
    });
    expect(zoneDetail(props({ orders: null }), K, true).shown).toBe(false);
  });

  it("con el programa apagado no separa a nadie, aunque lleguen cifras", () => {
    expect(customersView(props({}), K, false)).toEqual({ state: "off" });
    const view = zoneDetail(props({}), K, false);
    expect(view.shown && view.customers).toEqual({ state: "off" });
  });

  it("separa solo si cada grupo tiene 0 o al menos k, y entre los dos llegan a k", () => {
    const view = (frequent: number | null, occasional: number | null) =>
      customersView(
        props({ customers_frequent: frequent, customers_occasional: occasional }),
        K,
        true
      );
    expect(view(0, 3)).toEqual({ state: "split", frequent: 0, occasional: 3 });
    expect(view(3, 0)).toEqual({ state: "split", frequent: 3, occasional: 0 });
    // Un grupo de 1 o 2 personas no se muestra, aunque el otro sea grande.
    expect(view(1, 9)).toEqual({ state: "hidden" });
    expect(view(9, 2)).toEqual({ state: "hidden" });
    // Ninguno o ninguno conocido: igual que pocos, para no distinguirlos.
    expect(view(0, 0)).toEqual({ state: "hidden" });
    expect(view(null, null)).toEqual({ state: "hidden" });
  });

  it("sin platos, el plato más pedido queda vacío", () => {
    const view = zoneDetail(props({ top_items: [] }), K, true);
    expect(view.shown && view.topItem).toBeNull();
    expect(view.shown && view.otherItems).toEqual([]);
  });
});
