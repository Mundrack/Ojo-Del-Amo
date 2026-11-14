import { toSearchParams, type MarketingFilters } from "@/lib/marketing-pure";
import type { ZoneMetric, ZoneProperties } from "@/lib/zones-pure";

/**
 * Marketing → Sectores (mapa por sectores, 2026-10-15): lo que la página
 * decide sin React ni servidor, para probarlo. Qué filtros usa el mapa (sin
 * la persona ni el sector, docs/31), los activos como chips con la dirección
 * que quita cada uno, el aviso cuando el mapa no tiene qué pintar (en vez de
 * un mapa mudo) y el detalle de un sector con la regla k: nunca cifras de un
 * sector sin k pedidos de k clientes distintos.
 */
export type ChipKey =
  "range" | "metric" | "item" | "category" | "weekday" | "hours" | "type" | "channel";

type RemovableChip = Exclude<ChipKey, "range" | "metric">;

/**
 * Filtros de la dirección que el mapa no usa (la base los rechaza): con la
 * persona diría en qué sector vive alguien, y con el sector los totales
 * serían los de un solo sector, aunque no llegue a k.
 */
export type IgnoredOnMap = "person" | "zone";

export interface FilterChip {
  key: ChipKey;
  /** El valor tal como viaja (un id, una clave); el componente lo traduce o lo busca. */
  value: string;
  /** El segundo valor: el «hasta» del rango y de las horas. */
  until?: string;
  /** La dirección sin este filtro; null en el rango y la métrica, que no se quitan. */
  removeHref: string | null;
}

/** Qué campos de los filtros borra quitar cada chip. */
const CHIP_FIELDS: Record<RemovableChip, (keyof MarketingFilters)[]> = {
  item: ["menuItemId"],
  category: ["category"],
  weekday: ["weekday"],
  hours: ["hourFrom", "hourTo"],
  type: ["orderType"],
  channel: ["channel"],
};
const CHIP_ORDER = Object.keys(CHIP_FIELDS) as RemovableChip[];

function chipValue(key: RemovableChip, f: MarketingFilters): [string, string?] | null {
  switch (key) {
    case "item":
      return f.menuItemId ? [f.menuItemId] : null;
    case "category":
      return f.category ? [f.category] : null;
    case "weekday":
      return f.weekday === undefined ? null : [String(f.weekday)];
    case "hours":
      return f.hourFrom === undefined || f.hourTo === undefined
        ? null
        : [String(f.hourFrom), String(f.hourTo)];
    case "type":
      return f.orderType ? [f.orderType] : null;
    case "channel":
      return f.channel ? [f.channel] : null;
  }
}

function without(
  f: MarketingFilters,
  fields: (keyof MarketingFilters)[]
): MarketingFilters {
  const out = { ...f };
  for (const field of fields) delete out[field];
  return out;
}

/** Los filtros que usa el mapa: todos menos la persona y el sector. */
export function mapFilters(f: MarketingFilters): MarketingFilters {
  return without(f, ["person", "zone"]);
}

/** Los filtros de la dirección que el mapa deja de lado, para decirlo en la página. */
export function ignoredOnMap(f: MarketingFilters): IgnoredOnMap[] {
  const out: IgnoredOnMap[] = [];
  if (f.person) out.push("person");
  if (f.zone) out.push("zone");
  return out;
}

/** La dirección de Sectores con los filtros del mapa y esta métrica. */
export function sectorsHref(
  path: string,
  f: MarketingFilters,
  metric: ZoneMetric
): string {
  const params = toSearchParams(mapFilters(f));
  params.set("metric", metric);
  return `${path}?${params.toString()}`;
}

/**
 * Los filtros del mapa como chips, en el orden de la barra: primero el
 * rango, después cada filtro con la dirección que lo quita (y deja los demás
 * y la métrica), al final la métrica que colorea el mapa.
 */
export function sectorChips(
  path: string,
  f: MarketingFilters,
  metric: ZoneMetric
): FilterChip[] {
  const chips: FilterChip[] = [
    { key: "range", value: f.from, until: f.to, removeHref: null },
  ];
  for (const key of CHIP_ORDER) {
    const value = chipValue(key, f);
    if (!value) continue;
    chips.push({
      key,
      value: value[0],
      until: value[1],
      removeHref: sectorsHref(path, without(f, CHIP_FIELDS[key]), metric),
    });
  }
  chips.push({ key: "metric", value: metric, removeHref: null });
  return chips;
}

/** true si el mapa tiene algún filtro además del rango (lo que limpia «Quitar filtros»). */
export function hasSectorFilters(f: MarketingFilters): boolean {
  return CHIP_ORDER.some((key) => chipValue(key, f) !== null);
}

/** «Quitar filtros»: el mismo rango y la misma métrica, sin nada más. */
export function clearSectorFiltersHref(
  path: string,
  f: MarketingFilters,
  metric: ZoneMetric
): string {
  return sectorsHref(path, { from: f.from, to: f.to }, metric);
}

// ------------------------------------------------------------------- el aviso
export type SectorsNoticeKind =
  | "module_off"
  | "type_excluded"
  | "filtered_empty"
  | "no_delivery"
  | "no_location"
  | "all_hidden";

export interface SectorsNotice {
  kind: SectorsNoticeKind;
  /** false: no hay nada que pintar y el aviso va en lugar del mapa. */
  showMap: boolean;
  /** Domicilios del rango con los filtros, con o sin ubicación. */
  deliveries: number;
}

export interface SectorsNoticeInput {
  /** `module_mapa`: sin él los clientes no pueden marcar su ubicación. */
  moduleOn: boolean;
  /** Los filtros del mapa (`mapFilters`). */
  filters: MarketingFilters;
  /** `delivery_orders` de `mkt_sales_by_zone`. */
  deliveryOrders: number;
  /** `totals.zones_shown`: sectores con cifras. */
  zonesShown: number;
  /** `hidden`: sectores con pedidos que no llegan a k pedidos de k clientes. */
  hiddenZones: number;
}

/** Un filtro que achica los domicilios (el tipo «a domicilio» no deja fuera ninguno). */
function narrows(f: MarketingFilters): boolean {
  return CHIP_ORDER.some((key) => key !== "type" && chipValue(key, f) !== null);
}

/**
 * Qué decirle al dueño cuando el mapa no muestra cifras, en este orden: hay
 * sectores con cifras (solo se avisa si el mapa de entregas está apagado,
 * porque ya no suma pedidos); hay domicilios con ubicación, pero ningún
 * sector llega a k; el tipo de pedido deja fuera los domicilios; no hay
 * domicilios con estos filtros (la culpa es de los filtros solo si no queda
 * ninguno); no hubo domicilios; o los hubo, pero sin ubicación (con el mapa
 * de entregas apagado, eso es lo que se dice). null: no hace falta aviso.
 */
export function sectorsNotice(input: SectorsNoticeInput): SectorsNotice | null {
  const { moduleOn, filters: f, zonesShown, hiddenZones } = input;
  const deliveries = input.deliveryOrders;
  if (zonesShown > 0)
    return moduleOn ? null : { kind: "module_off", showMap: true, deliveries };
  const notice = (kind: SectorsNoticeKind): SectorsNotice => ({
    kind,
    showMap: false,
    deliveries,
  });
  if (hiddenZones > 0) return notice("all_hidden");
  if (f.orderType && f.orderType !== "domicilio") return notice("type_excluded");
  if (deliveries === 0) {
    if (narrows(f)) return notice("filtered_empty");
    return notice(moduleOn ? "no_delivery" : "module_off");
  }
  // Hay domicilios que cumplen los filtros: lo que falta es la ubicación.
  return notice(moduleOn ? "no_location" : "module_off");
}

// ----------------------------------------------------------------- el detalle
/** Los clientes del programa en el detalle de un sector. */
export type CustomersView =
  /** El programa de clientes frecuentes está apagado: no se separa a nadie. */
  | { state: "off" }
  /** Algún grupo tiene entre 1 y k − 1 personas (o no hay k entre los dos). */
  | { state: "hidden" }
  | { state: "split"; frequent: number; occasional: number };

export type ZoneDetailView =
  | { name: string; shown: false }
  | {
      name: string;
      shown: true;
      orders: number;
      revenue: number;
      avgTicket: number;
      topItem: { item: string; units: number } | null;
      otherItems: { item: string; units: number }[];
      customers: CustomersView;
      peakHour: number | null;
      deliveryMinutes: number | null;
      driverCost: number;
      deliveryFee: number;
    };

/**
 * El reparto de los clientes del programa, también aquí aunque la base ya
 * lo filtra: cada grupo con 0 o con k o más, y entre los dos al menos k.
 */
export function customersView(
  p: ZoneProperties,
  k: number,
  programOn: boolean
): CustomersView {
  if (!programOn) return { state: "off" };
  const frequent = p.customers_frequent;
  const occasional = p.customers_occasional;
  const safe = (n: number) => n === 0 || n >= k;
  if (
    frequent === null ||
    occasional === null ||
    frequent + occasional < k ||
    !safe(frequent) ||
    !safe(occasional)
  )
    return { state: "hidden" };
  return { state: "split", frequent, occasional };
}

/**
 * El detalle de un sector con la regla k, también aquí aunque la base ya la
 * aplica: sin `shown` (k pedidos de k clientes distintos) o con menos de k
 * pedidos no hay cifras.
 */
export function zoneDetail(
  p: ZoneProperties,
  k: number,
  programOn: boolean
): ZoneDetailView {
  if (!p.shown || p.orders === null || p.orders < k)
    return { name: p.name, shown: false };
  const [topItem = null, ...otherItems] = p.top_items;
  return {
    name: p.name,
    shown: true,
    orders: p.orders,
    revenue: Number(p.revenue ?? 0),
    avgTicket: Number(p.avg_ticket ?? 0),
    topItem,
    otherItems,
    customers: customersView(p, k, programOn),
    peakHour: p.peak_hour,
    deliveryMinutes: p.delivery_minutes,
    driverCost: Number(p.driver_cost ?? 0),
    deliveryFee: Number(p.delivery_fee ?? 0),
  };
}
