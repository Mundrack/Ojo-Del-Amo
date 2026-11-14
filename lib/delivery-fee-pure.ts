/**
 * Tarifa de envío por distancia (DR22, docs/03). La regla vive en la base:
 * `delivery_fee_quote` la calcula dentro de `create_order` y nadie más la
 * fija. Este módulo solo la muestra: lee la cotización que devuelve el mapa
 * del checkout, arma el total que ve el cliente antes de confirmar y prepara
 * los tramos del formulario de Configuración → Envíos con las mismas reglas
 * que `delivery_fee_tiers_error` (espejo de la regla B12, probado en
 * `tests/unit/tarifa-envio.test.ts`).
 */
import type { OrderType } from "@/lib/types";

/** Un tramo: hasta `upToM` metros en línea recta desde el local, cuesta `fee`. */
export interface FeeTier {
  upToM: number;
  fee: number;
}

/** Más allá del último tramo: se acuerda por WhatsApp o no se entrega. */
export type BeyondMode = "whatsapp" | "reject";

export const MAX_FEE_TIERS = 20;
export const MAX_TIER_METERS = 50_000;
export const MAX_FEE = 100;
const METERS_PER_KM = 1000;
const CENTS = 100;

/** Lo que dice la base de un pin: tarifa, fuera de los tramos o sin tarifa. */
export type DeliveryQuote =
  | { status: "quoted"; fee: number; distanceM: number | null }
  | { status: "beyond"; mode: BeyondMode; distanceM: number | null }
  | { status: "off" };

const round2 = (n: number) => Math.round(n * CENTS) / CENTS;

/** Cotización de la respuesta de `delivery_zone_for`; null si no trae una. */
export function quoteFromZone(r: {
  fee_status?: string | null;
  fee?: number | string | null;
  fee_mode?: string | null;
  distance_km?: number | string | null;
}): DeliveryQuote | null {
  const km = Number(r.distance_km);
  const distanceM =
    r.distance_km == null || !Number.isFinite(km) ? null : Math.round(km * METERS_PER_KM);
  if (r.fee_status === "quoted") {
    const fee = Number(r.fee);
    return Number.isFinite(fee) && fee >= 0
      ? { status: "quoted", fee: round2(fee), distanceM }
      : null;
  }
  if (r.fee_status === "beyond")
    return {
      status: "beyond",
      mode: r.fee_mode === "reject" ? "reject" : "whatsapp",
      distanceM,
    };
  if (r.fee_status === "off" || r.fee_status === "no_distance") return { status: "off" };
  return null;
}

/** La tarifa que se va a cobrar: solo a domicilio, con pin y cotizada. */
export function deliveryFeeFor(d: {
  orderType: OrderType;
  location: unknown;
  deliveryQuote: DeliveryQuote | null;
}): number | null {
  if (d.orderType !== "domicilio" || !d.location || d.deliveryQuote?.status !== "quoted")
    return null;
  return d.deliveryQuote.fee;
}

/** F-337: el aviso del envío en el paso «Dirección» (lo elige `deliveryFeeNote`). */
export type DeliveryFeeNote = "quoted" | "pending" | "whatsapp" | null;

/**
 * F-337: qué dice el paso «Dirección» del envío, lo mismo que va a hacer
 * `create_order`: la tarifa cotizada («quoted»); que se calcula por la
 * distancia y se suma, mientras el mapa espera el pin («pending»); o que se
 * acuerda por WhatsApp, el texto de «Tu pedido» («whatsapp»): con el mapa
 * apagado la base ignora la ubicación y no cobra envío, y tampoco cobra sin
 * tramos («off») ni más allá del último en modo WhatsApp. null: fuera de la
 * zona con «no se entrega», que ya lo dice el mapa y no deja seguir.
 */
export function deliveryFeeNote(
  mapEnabled: boolean,
  quote: DeliveryQuote | null
): DeliveryFeeNote {
  if (!mapEnabled) return "whatsapp";
  if (quote === null) return "pending";
  if (quote.status === "quoted") return "quoted";
  if (quote.status === "beyond" && quote.mode === "reject") return null;
  return "whatsapp";
}

/** Si el pin quedó fuera de la zona y el local no entrega ahí. */
export function deliveryRejected(d: {
  orderType: OrderType;
  location: unknown;
  deliveryQuote: DeliveryQuote | null;
}): boolean {
  return (
    d.orderType === "domicilio" &&
    !!d.location &&
    d.deliveryQuote?.status === "beyond" &&
    d.deliveryQuote.mode === "reject"
  );
}

/**
 * Tarifa que escribe el admin en un pedido del panel: vacío = ninguna (manda
 * la distancia o WhatsApp); «invalid» si no es un monto de 0 a 100 con dos
 * decimales. La base vuelve a validarla.
 */
export function parseManualFee(value: string): number | null | "invalid" {
  const text = value.trim().replace(",", ".");
  if (text === "") return null;
  const fee = Number(text);
  return Number.isFinite(fee) && fee >= 0 && fee <= MAX_FEE && round2(fee) === fee
    ? fee
    : "invalid";
}

/** La tarifa que verá el admin: la que escribió a mano o la cotizada por distancia. */
export function adminDeliveryFee(d: {
  orderType: OrderType;
  location: unknown;
  deliveryQuote: DeliveryQuote | null;
  manualDeliveryFee: string;
}): number | null {
  if (d.orderType !== "domicilio") return null;
  const manual = parseManualFee(d.manualDeliveryFee);
  return typeof manual === "number" ? manual : deliveryFeeFor(d);
}

/** Total a pagar: los platos más el envío, si hay tarifa. */
export function orderTotal(itemsTotal: number, fee: number | null): number {
  return round2(itemsTotal + (fee ?? 0));
}

/** Tramos guardados en `app_settings` → formulario; lo que no sirve se descarta. */
export function tiersFromSetting(value: unknown): FeeTier[] {
  if (!Array.isArray(value)) return [];
  return value
    .map((t) => ({
      upToM: Number((t as { up_to_m?: unknown })?.up_to_m),
      fee: Number((t as { fee?: unknown })?.fee),
    }))
    .filter((t) => Number.isFinite(t.upToM) && Number.isFinite(t.fee));
}

/** Formulario → el JSON que valida y guarda `set_app_setting`. */
export function tiersToSetting(
  tiers: readonly FeeTier[]
): { up_to_m: number; fee: number }[] {
  return tiers.map((t) => ({ up_to_m: t.upToM, fee: t.fee }));
}

/** Qué pasa más allá del último tramo según `app_settings` (por defecto, WhatsApp). */
export function beyondFromSetting(value: unknown): BeyondMode {
  return value === "reject" ? "reject" : "whatsapp";
}

export type TiersError = "too_many" | "meters" | "order" | "fee";

/** El primer problema de la lista de tramos, o null (mismas reglas que la base). */
export function tiersError(tiers: readonly FeeTier[]): TiersError | null {
  if (tiers.length > MAX_FEE_TIERS) return "too_many";
  let previous = 0;
  for (const t of tiers) {
    if (!Number.isInteger(t.upToM) || t.upToM < 1 || t.upToM > MAX_TIER_METERS)
      return "meters";
    if (t.upToM <= previous) return "order";
    if (!(t.fee >= 0 && t.fee <= MAX_FEE) || round2(t.fee) !== t.fee) return "fee";
    previous = t.upToM;
  }
  return null;
}
