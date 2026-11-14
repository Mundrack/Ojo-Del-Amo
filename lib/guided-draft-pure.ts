import type { OrderType } from "@/lib/types";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import {
  MAX_PEOPLE,
  MAX_TABLES,
  MIN_PEOPLE,
  type DeliveryLocation,
  type FlowPayment,
  type OrderDetails,
} from "@/lib/order-flow-pure";
import { stepsFor, type GuidedStep } from "@/lib/guided-order-pure";
import { parsePlan, type ReservationPlan } from "@/lib/guided-reservation-pure";
import { parseUuid, PHONE_MAX_LENGTH } from "@/lib/validation";

/**
 * El borrador del pedido guiado (6.3, docs/42): lo que se guarda en el
 * teléfono para que el pedido no se pierda al recargar (el tipo, el paso, los
 * datos del tipo, quién pide y las cuentas de la reserva; nunca la factura) y
 * su lectura defensiva.
 */
const DRAFT_VERSION = 1;
const HOUR_MS = 60 * 60 * 1000;
/** Un borrador más viejo se descarta: la mesa o la hora de la reserva ya no valen. */
export const DRAFT_TTL_MS = 12 * HOUR_MS;
const MAX_TEXT = 300;
const MAX_NOTES = 500;
const MAX_NAME = 120;
const MAX_DATETIME = 20;
const ORDER_TYPES: readonly OrderType[] = [
  "restaurante",
  "para_llevar",
  "domicilio",
  "reserva",
];
const PAYMENTS: readonly FlowPayment[] = [
  "efectivo",
  "transferencia",
  "tarjeta",
  "tarjeta_en_linea",
];
const LOCATION_SOURCES: readonly DeliveryLocation["source"][] = ["gps", "pin", "search"];

type DraftDetails = Pick<
  OrderDetails,
  | "address"
  | "reference"
  | "reservationAt"
  | "peopleCount"
  | "tableNumber"
  | "payment"
  | "notes"
  | "allergyNotes"
  | "healthConsent"
  | "location"
  | "branchId"
>;

/** Lo que se guarda: el tipo, el paso, los datos del tipo y quién pide. Nunca la factura. */
export interface GuidedDraft {
  v: typeof DRAFT_VERSION;
  savedAt: number;
  orderType: OrderType | null;
  step: GuidedStep;
  details: DraftDetails;
  name: string;
  phone: string;
  /** 6.1 B: las cuentas de la reserva y el anticipo elegido. */
  plan: ReservationPlan;
}

/** El borrador de este momento, listo para guardar (sin los datos de la factura). */
export function makeDraft(
  orderType: OrderType | null,
  step: GuidedStep,
  d: OrderDetails,
  form: Pick<CheckoutForm, "name" | "phone">,
  plan: ReservationPlan,
  now: number
): GuidedDraft {
  return {
    v: DRAFT_VERSION,
    savedAt: now,
    orderType,
    step,
    details: {
      address: d.address,
      reference: d.reference,
      reservationAt: d.reservationAt,
      peopleCount: d.peopleCount,
      tableNumber: d.tableNumber,
      payment: d.payment,
      notes: d.notes,
      allergyNotes: d.allergyNotes,
      healthConsent: d.healthConsent,
      location: d.location,
      branchId: d.branchId,
    },
    name: form.name,
    phone: form.phone,
    plan,
  };
}

const text = (v: unknown, max: number): string =>
  typeof v === "string" ? v.slice(0, max) : "";

function parseLocation(raw: unknown): DeliveryLocation | null {
  if (!raw || typeof raw !== "object") return null;
  const x = raw as Record<string, unknown>;
  const lat = Number(x.lat);
  const lng = Number(x.lng);
  const source = LOCATION_SOURCES.find((s) => s === x.source);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || !source) return null;
  const accuracy = Number(x.accuracy_m);
  return Number.isFinite(accuracy)
    ? { lat, lng, source, accuracy_m: accuracy }
    : { lat, lng, source };
}

function parseDetails(raw: unknown): DraftDetails | null {
  if (!raw || typeof raw !== "object") return null;
  const x = raw as Record<string, unknown>;
  const people = Number(x.peopleCount);
  const table = Number(x.tableNumber);
  return {
    address: text(x.address, MAX_TEXT),
    reference: text(x.reference, MAX_TEXT),
    reservationAt: text(x.reservationAt, MAX_DATETIME),
    peopleCount:
      Number.isInteger(people) && people >= MIN_PEOPLE && people <= MAX_PEOPLE
        ? people
        : MIN_PEOPLE,
    // El tope del local se revisa en el paso de la mesa; aquí, el de la base.
    tableNumber:
      Number.isInteger(table) && table >= 1 && table <= MAX_TABLES ? table : null,
    payment: PAYMENTS.find((p) => p === x.payment) ?? "transferencia",
    notes: text(x.notes, MAX_NOTES),
    allergyNotes: text(x.allergyNotes, MAX_TEXT),
    healthConsent: x.healthConsent === true,
    location: parseLocation(x.location),
    branchId: typeof x.branchId === "string" ? parseUuid(x.branchId) : null,
  };
}

/**
 * Lee el borrador guardado (entrada NO confiable, regla S11): solo vale con la
 * forma esperada, dentro de los topes y de menos de `DRAFT_TTL_MS`.
 */
export function parseDraft(raw: unknown, now: number): GuidedDraft | null {
  if (!raw || typeof raw !== "object") return null;
  const x = raw as Record<string, unknown>;
  if (x.v !== DRAFT_VERSION) return null;
  const savedAt = Number(x.savedAt);
  if (!Number.isFinite(savedAt) || savedAt > now || now - savedAt > DRAFT_TTL_MS)
    return null;
  const orderType = ORDER_TYPES.find((t) => t === x.orderType) ?? null;
  const step = stepsFor(orderType).find((s) => s === x.step);
  const details = parseDetails(x.details);
  if (!step || !details) return null;
  return {
    v: DRAFT_VERSION,
    savedAt,
    orderType,
    step,
    details,
    name: text(x.name, MAX_NAME),
    phone: text(x.phone, PHONE_MAX_LENGTH),
    plan: parsePlan(x.plan),
  };
}
