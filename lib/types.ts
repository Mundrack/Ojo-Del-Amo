import type { CreateOrderError } from "./create-order-errors";
import type { MenuComponent } from "@/lib/customization-pure";
import type { MenuItemModel } from "@/lib/viewer-pure";
export type { MenuComponent, MenuItemModel };
export type Category =
  | "especiales_reserva"
  | "especialidades"
  | "tradicion"
  | "parrilla"
  | "entradas"
  | "hamburguesas_cordero"
  | "hamburguesas_res"
  | "hamburguesas_pollo"
  | "menu_infantil"
  | "extras"
  | "porciones"
  | "bebidas"
  | "cocteles"
  | "cervezas"
  | "micheladas";

/** Alérgenos declarables por plato. Coincide con el enum `allergen` de la base. */
export type Allergen =
  | "gluten"
  | "lacteos"
  | "huevo"
  | "frutos_secos"
  | "mani"
  | "soya"
  | "pescado"
  | "mariscos"
  | "sesamo"
  | "apio"
  | "mostaza"
  | "sulfitos"
  // D129: la piña y el ajo (migración 20261105130000).
  | "pina"
  | "ajo";

import type { MenuItemTranslation, MenuTranslations } from "./menu-i18n";
import type { MenuItemTranslationMeta } from "./menu-i18n";
export type { MenuItemTranslation, MenuTranslations };

export interface MenuItem extends MenuItemTranslationMeta {
  id: string;
  name: string;
  category: Category;
  description: string | null;
  price: number | null;
  variants: MenuVariant[] | null;
  combo_extra_price: number | null;
  combo_description: string | null;
  weight_grams: number | null;
  availability_note: string | null;
  image_url: string | null;
  target_batch: number | null;
  is_active: boolean;
  /** Bebida alcohólica: la web pide confirmar mayoría de edad antes de agregarla. */
  is_alcohol: boolean;
  /** Alérgenos declarados (tabla `menu_item_allergens`); vacío si no se cargaron. */
  allergens?: Allergen[];
  /** Traducciones por idioma; vacío o ausente = solo español. */
  translations?: MenuTranslations | null;
  /** H28: ingredientes personalizables (`menu_item_components`); ausente si no se cargaron. */
  components?: MenuComponent[];
  /** H29: el modelo 3D (`menu_item_models`), si lo hay. */
  model?: MenuItemModel | null;
  /** 6.1: un especial para reservas que también sale en la carta normal. */
  also_regular?: boolean;
  /** B7.1 (Q-B7.3): «nombre común»: el nombre también se traduce (Limonada → Lemonade). */
  translate_name?: boolean;
  /** 6.1: de su categoría (`menu_categories.is_addon`): sale en «Agrégale». */
  is_addon?: boolean;
  /** 6.1: de su categoría (`menu_categories.reservation_only`): solo en reservas grandes. */
  reservation_only?: boolean;
  /** 6.1: título de las opciones (variantes); vacío = «Tamaño». */
  variant_title?: string | null;
  /** D126: los días en que se vende (0 = domingo); null o ausente = todos. */
  available_weekdays?: number[] | null;
  sort_order: number;
  created_at: string;
  /** R6b: archivado (no se borra); null si está en la carta o en el panel. */
  archived_at?: string | null;
}

export interface Recipe {
  id?: string;
  menu_item_id: string;
  inventory_item_id: string;
  quantity_needed: number;
}

export interface MenuVariant {
  key: string;
  label: string;
  price: number;
}

export interface InventoryItem {
  id: string;
  name: string;
  unit: string;
  quantity: number;
  min_quantity: number | null;
  category: string | null;
  updated_at: string;
  /** D128: la unidad en que se compra (el paquete) y cuánto trae, o null. */
  purchase_unit?: string | null;
  purchase_factor?: number | null;
}

export interface OrderItem {
  id?: string;
  order_id?: string;
  menu_item_id: string | null;
  name: string;
  variant_label: string | null;
  quantity: number;
  unit_price: number;
  subtotal: number;
  combo: boolean;
  notes: string | null;
  /** H28: «sin lechuga · + huevo», tal como lo guardó la base. */
  modifiers_label?: string | null;
  /** P5: «cortesia» es un plato regalado (a 0, no se factura); P6a: «quitada», quitado entero con devolución. */
  line_kind?: "normal" | "cortesia" | "quitada";
  /** 6.1: lo de «Agrégale» apunta a su plato del mismo pedido. */
  parent_item_id?: string | null;
  /** 6.1: las alergias de quien come este plato (dato de salud, con permiso). */
  allergens?: Allergen[] | null;
}

/** P5: un plato rehecho o una cortesía (`order_adjustments`), como lo lee la tarjeta. */
export interface OrderAdjustment {
  id: string;
  order_item_id: string | null;
  kind: "remake" | "courtesy" | "removal";
  quantity: number;
  reason_code: string;
  status: "pendiente" | "entregado" | "cancelado" | "aplicado";
  created_at: string;
}

/**
 * Estado de cocina/logística, independiente del pago. Coincide con el enum
 * `order_status` de la base (sin valores legacy desde el esquema 2026-10).
 */
export type OrderStatus =
  "nueva" | "preparando" | "motorizado" | "retirada" | "entregado" | "cancelada";

/** Estado del pago — independiente del estado de cocina. */
export type PaymentStatus = "pendiente" | "pagada" | "reembolsada";

export type OrderType = "restaurante" | "domicilio" | "reserva" | "para_llevar";

/** Formas de pedir que ofrece la web (la portada muestra la cifra calculada). */
export const ORDER_TYPES: OrderType[] = [
  "restaurante",
  "para_llevar",
  "domicilio",
  "reserva",
];

export type PaymentMethod = "efectivo" | "tarjeta" | "transferencia" | "pendiente";

export interface Order {
  id: string;
  /** G02: la sucursal del pedido; D117: de su stock sale lo que se agrega. */
  branch_id?: string | null;
  customer_name: string;
  customer_phone: string | null;
  customer_id: string | null;
  order_type: OrderType;
  status: OrderStatus;
  payment_status: PaymentStatus | null;
  payment_method: PaymentMethod | null;
  /** 3b: el cliente paga con tarjeta en línea (PayPhone); lo confirma PayPhone, no la caja. */
  online_payment?: boolean;
  subtotal: number;
  total: number;
  notes: string | null;
  reservation_at: string | null;
  address: string | null;
  delivery_reference: string | null;
  delivery_distance_km: number | null;
  delivery_fee: number | null;
  delivery_fee_source: "tarifa" | "manual" | null;
  /** F-136: el servicio en el local (restaurante y reserva), ya sumado en el total. */
  service_charge?: number;
  people_count: number | null;
  /** Mesa 1-9 para órdenes tipo restaurante */
  table_number: number | null;
  paid_at: string | null;
  billing_type: BillingType | null;
  billing_name: string | null;
  billing_id: string | null;
  billing_email: string | null;
  billing_address: string | null;
  /** Verificación de pago (transferencia) */
  payment_verified_at: string | null;
  payment_receipt_url: string | null;
  /** 6.4: hasta cuándo el cliente puede subir la captura de su transferencia (solo la web). */
  receipt_deadline_at: string | null;
  /** Consentimiento informado (LOPDP): versión de la política aceptada y cuándo. NULL en pedidos del admin. */
  consent_version: string | null;
  consent_at: string | null;
  /** Alergias para cocina: dato de salud, solo con `health_consent_at`. */
  allergy_notes: string | null;
  health_consent_at: string | null;
  /** Cuándo la política de conservación retiró los datos de contacto. */
  anonymized_at: string | null;
  /** 3.5 (P4): cancelado antes de la preparación o anulado después, con su motivo. */
  cancel_kind: "cancel" | "void" | null;
  cancel_reason_code: string | null;
  /** B6.6 (R1): pagado y nunca retirado; se cerró entregado como «No retirado». */
  not_picked_up_at?: string | null;
  /** D95 (F-267): la revisión de los platos, que la tarjeta manda al cambiar el estado. */
  items_revision: number;
  created_at: string;
  items?: OrderItem[];
  /** P5: lo rehecho y las cortesías del pedido. */
  adjustments?: OrderAdjustment[] | null;
  /** 6.1 B: la cuenta de su reserva (el pedido de una cuenta), si lo es. */
  reservation_account?: { name: string; reservation_id: string } | null;
}

export type BillingType = "consumidor_final" | "factura";

/**
 * Contrato común de las RPC que devuelven datos en vez de lanzar
 * (decisión D6): `{ok:true, …}` o `{ok:false, error, message}`. El cliente
 * revisa `error` del transporte **y** `ok` del resultado.
 */
export type RpcResult<T extends object = Record<string, unknown>> =
  ({ ok: true } & T) | { ok: false; error: string; message: string };

export type { CreateOrderError };

/**
 * Respuesta de la RPC `create_order`, la única vía por la que el público crea
 * pedidos: el servidor recalcula los precios desde `menu_items`, fuerza el
 * estado inicial y reserva el stock dentro de una transacción. El cliente solo
 * interpreta el resultado — nunca decide cuánto cuesta ni si está pagado.
 */
export type CreateOrderResult =
  | { ok: true; order_id: string; total: number; items: number }
  | {
      ok: false;
      error: CreateOrderError;
      /** Mensaje ya redactado para mostrarle al cliente. */
      message: string;
      /** Solo en `out_of_stock`: qué plato se agotó y por qué. */
      item?: string;
      ingredient?: string;
      available?: number;
      needed?: number;
    };

/**
 * Datos para pagar por transferencia, tal como los devuelve la RPC
 * `get_payment_settings`. `holder_id` llega `null` cuando el dueño decidió
 * no mostrar la cédula del titular.
 */
export interface PaymentSettings {
  bank: string;
  account_type: string;
  account_number: string;
  holder_name: string;
  holder_id: string | null;
  email: string | null;
}

/** Formas de pago que el dueño enciende para la web (1.7), de `get_payment_options` (docs/03). */
export interface PaymentOptions {
  /** Tarjeta con el datáfono del local, para comer en la mesa y para llevar. */
  card_on_site: boolean;
  /** Efectivo al retirar un pedido para llevar. */
  cash_on_pickup: boolean;
  /** Efectivo contra entrega en un domicilio. */
  cash_on_delivery: boolean;
  /** 3b: tarjeta en línea (PayPhone) en domicilio y para llevar; solo con las claves guardadas. */
  card_online?: boolean;
  /** D82: hay cuenta guardada para transferir (sin la clave, vale); el efectivo en la mesa, siempre. */
  transfer?: boolean;
}

export type { Expense, ExpenseFrequency, ExpenseScope, Purchase } from "./expense-types";
