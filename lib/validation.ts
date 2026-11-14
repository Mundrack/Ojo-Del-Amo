/**
 * Validación compartida con la base de datos: la misma regla corre en el
 * navegador (aviso inmediato) y en Postgres (`is_valid_cedula` y
 * `is_valid_billing_id`), así nadie la salta.
 *
 * - Cédula: 10 dígitos; provincia 01-24, 30 (exterior) o 50; tercer dígito
 *   de 0 a 6; dígito verificador por módulo 10 (pesos 2,1,2,1…; si un
 *   producto pasa de 9 se le resta 9; la suma debe ser múltiplo de 10).
 *   Regla alineada con python-stdnum (`stdnum.ec.ci`).
 * - RUC: 13 dígitos y establecimiento (los tres últimos) distinto de 000.
 *   **No se rechaza por algoritmo:** el SRI dice que los RUC de sociedades y
 *   de extranjeros sin cédula «no tienen una validación con un algoritmo
 *   específico» y que «ningún establecimiento está autorizado a desconocer
 *   la validez del RUC» (docs/22 §2.4; migración 20261009200000).
 *   `rucPassesCheckDigit` conserva la verificación habitual (python-stdnum,
 *   `stdnum.ec.ruc`) solo para avisar de un posible error de tipeo.
 * - Ni la cédula ni el RUC de una factura con datos pueden ser las
 *   identificaciones de consumidor final del SRI (13 y 10 nueves): no son de
 *   ningún comprador (revisión de P2 de 3.3; la misma regla de
 *   `is_valid_billing_id`). Sigue sin validarse la provincia ni el algoritmo
 *   del RUC (D23).
 * - Teléfono: de 7 a 15 dígitos, sin contar espacios ni signos, y como mucho
 *   30 caracteres en total; `create_order` exige lo mismo desde H06b
 *   (`invalid_input`), así que el checkout lo revisa antes del pago (1.7).
 */
import { ORDER_TYPES, type OrderType } from "./types.ts";
import { DAY_MS } from "./time-pure.ts";

const CEDULA_RE = /^[0-9]{10}$/;
const RUC_RE = /^[0-9]{13}$/;
const RUC_NO_ESTABLISHMENT = "000";
/**
 * Las identificaciones de consumidor final del SRI (docs/22 §2.4): la factura
 * a consumidor final lleva 9999999999999 y ninguna es de un comprador, así
 * que no valen como cédula ni RUC de una factura con datos.
 */
export const FINAL_CONSUMER_IDS: readonly string[] = ["9999999999999", "9999999999"];
const PROVINCE_MIN = 1;
const PROVINCE_MAX = 24;
const EXTRA_PROVINCES = [30, 50];
const CEDULA_MAX_THIRD_DIGIT = 6;
const NATURAL_MAX_THIRD_DIGIT = 5;
const PUBLIC_THIRD_DIGIT = 6;
const PRIVATE_THIRD_DIGIT = 9;
const PUBLIC_WEIGHTS = [3, 2, 7, 6, 5, 4, 3, 2, 1];
const PRIVATE_WEIGHTS = [4, 3, 2, 7, 6, 5, 4, 3, 2, 1];
const MOD10 = 10;
const MOD11 = 11;

const PHONE_MIN_DIGITS = 7;
const PHONE_MAX_DIGITS = 15;
/** Largo máximo del texto del teléfono: el mismo tope de `create_order`. */
export const PHONE_MAX_LENGTH = 30;

function onlyDigits(value: string): string {
  return value.replace(/[^0-9]/g, "");
}

function digitAt(value: string, index: number): number {
  return Number(value.charAt(index));
}

function validProvince(value: string): boolean {
  const province = Number(value.slice(0, 2));
  return (
    (province >= PROVINCE_MIN && province <= PROVINCE_MAX) ||
    EXTRA_PROVINCES.includes(province)
  );
}

/** Suma del módulo 10 de la cédula (pesos 2,1,2,1…; productos mayores que 9 restan 9). */
function cedulaSum(digits: string): number {
  let sum = 0;
  for (let i = 0; i < digits.length; i++) {
    let d = digitAt(digits, i) * (i % 2 === 0 ? 2 : 1);
    if (d > 9) d -= 9;
    sum += d;
  }
  return sum;
}

/** Cédula ecuatoriana válida: provincia, tercer dígito y módulo 10. */
export function isValidCedula(value: string): boolean {
  const v = value.trim();
  if (!CEDULA_RE.test(v) || !validProvince(v)) return false;
  if (digitAt(v, 2) > CEDULA_MAX_THIRD_DIGIT) return false;
  return cedulaSum(v) % MOD10 === 0;
}

/** RUC con formato válido: 13 dígitos, establecimiento distinto de 000 y no el de consumidor final. */
export function isValidRuc(value: string): boolean {
  const v = value.trim();
  return (
    RUC_RE.test(v) &&
    v.slice(10) !== RUC_NO_ESTABLISHMENT &&
    !FINAL_CONSUMER_IDS.includes(v)
  );
}

function weightedMod11(value: string, weights: number[]): boolean {
  let sum = 0;
  for (let i = 0; i < weights.length; i++) sum += digitAt(value, i) * weights[i];
  return sum % MOD11 === 0;
}

function isNaturalRuc(v: string): boolean {
  return v.slice(10) !== RUC_NO_ESTABLISHMENT && isValidCedula(v.slice(0, 10));
}

function isPublicRuc(v: string): boolean {
  return v.slice(9) !== "0000" && weightedMod11(v, PUBLIC_WEIGHTS);
}

function isPrivateRuc(v: string): boolean {
  return v.slice(10) !== RUC_NO_ESTABLISHMENT && weightedMod11(v, PRIVATE_WEIGHTS);
}

/**
 * Verificación habitual del RUC (python-stdnum): natural, entidad pública o
 * sociedad privada. Solo sirve para **avisar** de un posible error de tipeo;
 * un RUC que no la pasa puede ser válido y no se rechaza.
 */
export function rucPassesCheckDigit(value: string): boolean {
  const v = value.trim();
  if (!isValidRuc(v) || !validProvince(v)) return false;
  const third = digitAt(v, 2);
  if (third <= NATURAL_MAX_THIRD_DIGIT) return isNaturalRuc(v);
  if (third === PUBLIC_THIRD_DIGIT) return isPublicRuc(v) || isNaturalRuc(v);
  if (third === PRIVATE_THIRD_DIGIT) return isPublicRuc(v) || isPrivateRuc(v);
  return false;
}

/**
 * Cédula (10 dígitos, con su dígito verificador) o RUC (13 dígitos, por
 * formato) de una factura con datos; nunca una identificación de consumidor
 * final.
 */
export function isValidCedulaOrRuc(value: string): boolean {
  const v = value.trim();
  if (FINAL_CONSUMER_IDS.includes(v)) return false;
  if (CEDULA_RE.test(v)) return isValidCedula(v);
  return isValidRuc(v);
}

/** Teléfono con una cantidad razonable de dígitos (7 a 15) y no más de `PHONE_MAX_LENGTH` caracteres. */
export function isValidPhone(value: string): boolean {
  const digits = onlyDigits(value);
  return (
    value.trim().length <= PHONE_MAX_LENGTH &&
    digits.length >= PHONE_MIN_DIGITS &&
    digits.length <= PHONE_MAX_DIGITS
  );
}

/** Mínimo de caracteres de una contraseña (Fase 1); Supabase aplica el mismo valor en el dashboard. */
export const MIN_PASSWORD_LENGTH = 10;

/*
 * Entradas externas (regla S11 de docs/00, H06d): parámetros de ruta y de
 * búsqueda y lo que se lee de `localStorage` pasan por una de estas funciones
 * antes de usarse. Devuelven `null` (o el valor por defecto), nunca lanzan.
 */
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE_KEY_RE = /^\d{4}-\d{2}-\d{2}$/;
/** Rango máximo de días que acepta una consulta de finanzas por URL. */
export const MAX_RANGE_DAYS = 400;

/** uuid en minúsculas, como lo guarda Postgres, o `null` si no tiene esa forma. */
export function parseUuid(value: string | null | undefined): string | null {
  const v = (value ?? "").trim();
  return UUID_RE.test(v) ? v.toLowerCase() : null;
}

/** Clave de día `YYYY-MM-DD` que además exista en el calendario (no `2026-13-45`). */
export function parseDateKey(value: string | null | undefined): string | null {
  const v = (value ?? "").trim();
  if (!DATE_KEY_RE.test(v)) return null;
  const [y, m, d] = v.split("-").map(Number);
  const date = new Date(Date.UTC(y, m - 1, d));
  const roundTrip =
    date.getUTCFullYear() === y &&
    date.getUTCMonth() === m - 1 &&
    date.getUTCDate() === d;
  return roundTrip ? v : null;
}

/**
 * Rango de días válido (`desde <= hasta`, ambos reales, como máximo
 * `MAX_RANGE_DAYS` días) o `null` si cualquiera de las dos cosas falla.
 */
export function parseDateRange(
  from: string | null | undefined,
  to: string | null | undefined,
  maxDays: number = MAX_RANGE_DAYS
): { from: string; to: string; days: number } | null {
  const f = parseDateKey(from);
  const t = parseDateKey(to);
  if (!f || !t || f > t) return null;
  const days = Math.round((Date.parse(t) - Date.parse(f)) / DAY_MS) + 1;
  return days <= maxDays ? { from: f, to: t, days } : null;
}

/**
 * `?tipo=` del pedido guiado: uno de los tipos reales o null. D112: un tipo
 * que no existe no salta la elección del tipo (antes caía a «restaurante» y
 * el pedido arrancaba en la mesa).
 */
export function parseKnownOrderType(value: string | null | undefined): OrderType | null {
  return (ORDER_TYPES as string[]).includes(value ?? "") ? (value as OrderType) : null;
}

/** `?tipo=` de un filtro: uno de los tipos reales o el de la casa (rutas-errores-9). */
export function parseOrderType(value: string | null | undefined): OrderType {
  return parseKnownOrderType(value) ?? "restaurante";
}
