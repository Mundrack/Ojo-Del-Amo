import type {
  MenuItem,
  MenuVariant,
  OrderType,
  PaymentMethod,
  PaymentOptions,
} from "@/lib/types";
import { modifiersPrice, type CartModifier } from "@/lib/customization-pure";
import type { DeliveryQuote } from "@/lib/delivery-fee-pure";
import { DEFAULT_PAYMENT_OPTIONS } from "@/lib/payment-options-pure";

/**
 * Reglas puras del flujo de pedido (H13a, docs/21): los datos de cada tipo
 * de pedido, qué forma de pago vale y el selector de plato. Sin React ni
 * Supabase: las usan los hooks del pedido (`useOrderDetails`), el pedido
 * guiado y los componentes. Cuándo se puede seguir lo deciden
 * `guided-order-pure.ts` (la web) y `panel-order-pure.ts` (el panel); los
 * validadores del checkout de antes se borraron con D107. La validación de
 * verdad vive en `create_order` (docs/03); esto solo evita un viaje inútil.
 */
/** La forma de pago del flujo; «tarjeta_en_linea» (3b) viaja como «tarjeta» con online_payment. */
export type FlowPayment = Exclude<PaymentMethod, "pendiente"> | "tarjeta_en_linea";

/** La forma de pago que guarda la base: la tarjeta en línea (3b) es «tarjeta». */
export function paymentMethodOf(
  payment: FlowPayment
): Exclude<PaymentMethod, "pendiente"> {
  return payment === "tarjeta_en_linea" ? "tarjeta" : payment;
}

/** Ubicación de entrega marcada en el mapa (H15b); la base la redondea y la valida. */
// Alias y no interfaz: así encaja en el `Json` de las RPC de Supabase.
export type DeliveryLocation = {
  lat: number;
  lng: number;
  source: "gps" | "pin" | "search";
  accuracy_m?: number;
};

export interface OrderDetails {
  orderType: OrderType;
  address: string;
  reference: string;
  /** Valor de `<input type="datetime-local">` en hora de Ecuador. */
  reservationAt: string;
  peopleCount: number;
  tableNumber: number | null;
  payment: FlowPayment;
  notes: string;
  /** Alergias: dato de salud aparte de las notas, solo con autorización expresa. */
  allergyNotes: string;
  healthConsent: boolean;
  /** Pin del mapa (solo domicilio y con `module_mapa`); opcional. */
  location: DeliveryLocation | null;
  /** Tarifa que la base cotizó para ese pin (DR22); solo se muestra, la cobra `create_order`. */
  deliveryQuote: DeliveryQuote | null;
  /** Solo el panel: tarifa de envío escrita a mano (vacío = la de la distancia). */
  manualDeliveryFee: string;
  /** 6.1: el local elegido (null = el principal, como hasta hoy). */
  branchId: string | null;
}

export const DEFAULT_PEOPLE = 2;
export const MIN_PEOPLE = 1;
/** Tope de personas de una reserva: el mismo de la base (`orders_people_range` y `create_order`). */
export const MAX_PEOPLE = 50;
export const TABLES = 9;
/** Tope de mesas de un local: el mismo de la base (`branches.table_count` y `orders_table_range`). */
export const MAX_TABLES = 200;
/** La forma por defecto y el respaldo: vale en todo tipo de pedido mientras haya cuenta guardada (D82). */
const DEFAULT_PAYMENT: FlowPayment = "transferencia";
/** Orden en que la web muestra las formas de pago (el mismo en todos los tipos). */
const PAYMENT_ORDER: FlowPayment[] = [
  "efectivo",
  "transferencia",
  "tarjeta",
  "tarjeta_en_linea",
];

/** Datos iniciales del pedido para un tipo, con la hora de reserva y el pago por defecto. */
export function initialDetails(
  orderType: OrderType,
  reservationAt: string,
  payment: FlowPayment = DEFAULT_PAYMENT
): OrderDetails {
  return {
    orderType,
    address: "",
    reference: "",
    reservationAt,
    peopleCount: DEFAULT_PEOPLE,
    tableNumber: null,
    payment,
    notes: "",
    allergyNotes: "",
    healthConsent: false,
    location: null,
    deliveryQuote: null,
    manualDeliveryFee: "",
    branchId: null,
  };
}

/**
 * Formas de pago que la web ofrece al público para un tipo de pedido (1.7),
 * en el orden en que se muestran: efectivo en la mesa siempre; tarjeta en el
 * local (datáfono) para la mesa y para llevar si `card_on_site`; efectivo al
 * retirar o contra entrega solo si el dueño los encendió; transferencia en
 * todos, desde D82 solo con la cuenta guardada (`transfer`); la reserva,
 * solo transferencia. Es un espejo de la regla de `create_order` (docs/03,
 * sección 1b-quater): la que manda es la base, esto solo evita ofrecer lo que
 * la base va a rechazar con `payment_not_allowed`. Puede quedar vacía (sin
 * cuenta, a domicilio sin contra entrega ni tarjeta en línea, y la reserva).
 */
export function allowedPayments(
  orderType: OrderType,
  options: PaymentOptions
): FlowPayment[] {
  const offered: Record<FlowPayment, boolean> = {
    efectivo:
      orderType === "restaurante" ||
      (orderType === "para_llevar" && options.cash_on_pickup) ||
      (orderType === "domicilio" && options.cash_on_delivery),
    // D82 (F-349): sin la clave (una base anterior) vale.
    transferencia: options.transfer !== false,
    tarjeta:
      (orderType === "restaurante" || orderType === "para_llevar") &&
      options.card_on_site,
    // 3b: la tarjeta en línea, en domicilio y para llevar, con las claves de PayPhone.
    tarjeta_en_linea:
      (orderType === "domicilio" || orderType === "para_llevar") &&
      options.card_online === true,
  };
  return PAYMENT_ORDER.filter((p) => offered[p]);
}

/**
 * La forma de pago elegida si la web la ofrece para ese tipo y esas opciones;
 * si no (cambió el tipo o el dueño apagó una opción), transferencia si se
 * ofrece y, desde D82 (sin cuenta guardada no se ofrece), la primera que se
 * ofrezca. Si no se ofrece ninguna queda transferencia: el paso de pago no
 * deja seguir (`payment_unavailable`) y la base la rechazaría. Sin opciones
 * usa las de fábrica.
 */
export function paymentFor(
  orderType: OrderType,
  payment: FlowPayment,
  options: PaymentOptions = DEFAULT_PAYMENT_OPTIONS
): FlowPayment {
  const offered = allowedPayments(orderType, options);
  if (offered.includes(payment)) return payment;
  if (offered.includes(DEFAULT_PAYMENT)) return DEFAULT_PAYMENT;
  return offered[0] ?? DEFAULT_PAYMENT;
}

/** Personas de una reserva dentro del rango que acepta la base (1 a `MAX_PEOPLE`). */
export function clampPeople(n: number): number {
  return Math.min(MAX_PEOPLE, Math.max(MIN_PEOPLE, n));
}

/** El plato que pide `?item=` en la dirección, por nombre (entrada externa: solo se compara). */
export function findWantedItem<T extends { name: string }>(
  items: T[],
  wanted: string | null
): T | null {
  if (!wanted) return null;
  let name = wanted;
  try {
    name = decodeURIComponent(wanted);
  } catch {
    return null;
  }
  const lower = name.toLowerCase();
  return items.find((i) => i.name.toLowerCase() === lower) ?? null;
}

// ------------------------------------------------------------- selector de plato
/** Prefijo de los ids de la carta de respaldo (`menu-fallback.ts`): no existen en la base. */
const LOCAL_ID_PREFIX = "local-";

/** Precio unitario que ve la persona: variante (o precio fijo) más el combo. El servidor lo recalcula. */
export function pickerUnitPrice(
  item: Pick<MenuItem, "price" | "combo_extra_price">,
  variant: MenuVariant | null,
  combo: boolean,
  modifiers: CartModifier[] = []
): number {
  const base = variant ? variant.price : (item.price ?? 0);
  const extra = combo && item.combo_extra_price ? item.combo_extra_price : 0;
  return base + extra + modifiersPrice(modifiers);
}

/** La línea que entra al carrito desde el selector; con id del respaldo, sin id de base. */
export function pickerCartLine(
  item: Pick<MenuItem, "id" | "name" | "price" | "combo_extra_price">,
  variant: MenuVariant | null,
  combo: boolean,
  quantity: number,
  notes: string,
  modifiers: CartModifier[] = []
) {
  return {
    menu_item_id: item.id.startsWith(LOCAL_ID_PREFIX) ? null : item.id,
    name: item.name,
    variant_label: variant?.label ?? null,
    // B7.4: la etiqueta puede estar traducida; la base resuelve la opción por su clave.
    variant_key: variant?.key ?? null,
    unit_price: variant ? variant.price : (item.price ?? 0),
    combo_extra_price: item.combo_extra_price ?? 0,
    combo,
    quantity,
    notes: notes.trim() || null,
    modifiers,
  };
}
