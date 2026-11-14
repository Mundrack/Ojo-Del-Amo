/**
 * D107.2: gemelos de la facturación electrónica, escritos aparte para
 * comprobar lo que manda la base. La clave de acceso y los montos los arma
 * `prepare_invoice`; la app no los calcula. Estaban en `lib/sri-pure.ts`
 * (último commit con ellos: `68c0a3bd`) y solo los usaba `sri.test.ts`.
 * No es una suite: lo importan las pruebas.
 */

/** Pesos del módulo 11 de la clave de acceso, de derecha a izquierda. */
const WEIGHTS = [2, 3, 4, 5, 6, 7] as const;
const MOD = 11;

/**
 * Dígito verificador de la clave de acceso (docs/22 §3.3), gemelo de
 * `sri_access_key_check_digit`: 11 → 0 y 10 → 1. No es el de `ruc_mod11_ok`.
 */
export function accessKeyCheckDigit(digits: string): number {
  if (!/^[0-9]{1,48}$/.test(digits)) throw new Error("Se esperaban de 1 a 48 dígitos");
  let sum = 0;
  [...digits].reverse().forEach((d, i) => {
    sum += Number(d) * WEIGHTS[i % WEIGHTS.length];
  });
  const rest = MOD - (sum % MOD);
  return rest === MOD ? 0 : rest === MOD - 1 ? 1 : rest;
}

/** true si la clave de 49 dígitos trae bien su dígito verificador. */
export function isValidAccessKey(key: string): boolean {
  return (
    /^[0-9]{49}$/.test(key) && accessKeyCheckDigit(key.slice(0, 48)) === Number(key[48])
  );
}

/** Una línea con precio de carta (IVA incluido), como la calcula la base. */
export interface InvoiceLineInput {
  quantity: number;
  /** Lo que se cobró por la línea, con IVA (cantidad × precio de carta). */
  grossTotal: number;
  /** Porcentaje de IVA de la línea (15, 8, 0…). */
  rate: number;
}

const round = (value: number, decimals: number) => {
  const f = 10 ** decimals;
  return Math.round((value + Number.EPSILON) * f) / f;
};

/**
 * Montos de la factura (docs/22 §3.9, DR26): precio sin IVA con 6
 * decimales, base e IVA por línea a 2 decimales, y los totales como suma
 * exacta de las líneas. Gemelo del cálculo de `prepare_invoice`.
 */
export function invoiceAmounts(lines: readonly InvoiceLineInput[]): {
  lines: { unitPrice: number; base: number; tax: number }[];
  subtotal: number;
  tax: number;
  total: number;
} {
  const out = lines.map((l) => {
    const qty = Math.max(l.quantity, 1);
    const unitPrice = round(l.grossTotal / qty / (1 + l.rate / 100), 6);
    const base = round(qty * unitPrice, 2);
    return { unitPrice, base, tax: round((base * l.rate) / 100, 2) };
  });
  const subtotal = round(
    out.reduce((s, l) => s + l.base, 0),
    2
  );
  const tax = round(
    out.reduce((s, l) => s + l.tax, 0),
    2
  );
  return { lines: out, subtotal, tax, total: round(subtotal + tax, 2) };
}
