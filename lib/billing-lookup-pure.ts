import type { ChargeBilling } from "@/lib/billing-rule-pure";
import { isValidCedulaOrRuc } from "@/lib/validation";

/**
 * Los datos del comprador por su cédula en «Cobrar» (pedido del dueño del
 * 28-oct): al completar una cédula o un RUC válidos, la base
 * (`billing_buyer_lookup`, migración 20261028019000) devuelve el nombre, el
 * correo y la dirección de la última venta cobrada con factura de ese
 * comprador. Aquí solo lo que decide el panel: cuándo preguntar y qué campos
 * llenar. Quién puede preguntar, de dónde salen los datos y qué nunca vuelve
 * (lo anonimizado, lo de otro negocio) lo decide la base.
 */

/** Los campos que la consulta puede llenar. */
export type BuyerField = "name" | "email" | "address";

/** Lo que devuelve la base cuando encuentra al comprador. */
export interface BuyerData {
  name: string;
  email: string;
  address: string;
}

/** Los campos que la caja ya escribió en este cuadro: esos no se tocan. */
export type TouchedFields = Partial<Record<BuyerField, boolean>>;

const BUYER_FIELDS: readonly BuyerField[] = ["name", "email", "address"];

/** Solo los dígitos de lo que se escribió en el campo de la cédula o el RUC. */
export function buyerIdDigits(raw: string): string {
  return raw.replace(/\D/g, "");
}

/**
 * Si vale la pena preguntar: una cédula (10 dígitos, con su verificador) o un
 * RUC (13) completos y válidos, nunca los de consumidor final. Con menos
 * dígitos no se pregunta: la base solo busca la identificación exacta.
 */
export function shouldLookup(raw: string): boolean {
  return isValidCedulaOrRuc(buyerIdDigits(raw));
}

function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * La respuesta de `billing_buyer_lookup` ya con `ok: true`: los datos si
 * encontró al comprador con nombre, o null (no encontrado o sin forma).
 */
export function parseBuyerLookup(raw: unknown): BuyerData | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  if (r.ok !== true || r.found !== true) return null;
  const name = text(r.name);
  if (!name) return null;
  return { name, email: text(r.email), address: text(r.address) };
}

/**
 * Junta lo encontrado con lo que hay en el cuadro sin pisar lo que escribió
 * la caja: se llena un campo vacío o uno que la caja no tocó en este cuadro
 * (el nombre que trae el pedido para la factura o lo que llenó una consulta
 * anterior). Lo encontrado vacío no borra nada. `filled` dice qué campos
 * cambiaron, para avisar solo si hubo algo.
 */
export function mergeBuyerData(
  current: ChargeBilling,
  found: BuyerData,
  touched: TouchedFields
): { billing: ChargeBilling; filled: BuyerField[] } {
  const billing = { ...current };
  const filled: BuyerField[] = [];
  for (const field of BUYER_FIELDS) {
    const value = found[field];
    if (!value || value === current[field]) continue;
    if (current[field].trim() && touched[field]) continue;
    billing[field] = value;
    filled.push(field);
  }
  return { billing, filled };
}
