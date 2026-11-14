import type { AssetEvent } from "@/lib/assets-pure";
import { formatMonthKey } from "@/lib/utils";

/**
 * Activos fijos (G15a): las reglas puras del panel. La vista previa de la
 * depreciación calcula como `asset_schedule` en la base (línea recta al
 * centavo, lo deducible hasta el tope); la base vuelve a calcular y manda.
 */
const CENTS = 100;
const MONTHS = 12;
const PCT = 100;

/** Lo que el formulario muestra antes de guardar; la base calcula igual (`asset_schedule`). */
export interface DepreciationPreview {
  /** Primer mes que se deprecia (AAAA-MM-01). */
  first_period: string;
  /** Al mes, en libros. */
  book_monthly: number;
  /** Al mes, deducible (hasta el tope). */
  deductible_monthly: number;
  /** Meses de vida contable y los que faltan de la vida fiscal para recuperar el exceso. */
  life_months: number;
  recovery_months: number;
  /** Diferencia temporaria al mes (exceso sobre el tope). */
  temporary_monthly: number;
}

/** El primer mes que se deprecia: el mismo si quedó disponible el día 1; si no, el siguiente. */
export function firstPeriod(availableOn: string): string {
  const [y, m, d] = availableOn.split("-").map(Number);
  if (d === 1) return `${availableOn.slice(0, 7)}-01`;
  const next = new Date(Date.UTC(y, m, 1));
  return `${next.getUTCFullYear()}-${String(next.getUTCMonth() + 1).padStart(2, "0")}-01`;
}

/**
 * La vista previa del calendario: línea recta sobre costo − residual, al
 * centavo; lo deducible hasta el tope anual del SRI sobre el costo sin el
 * revalúo. Devuelve null si falta algo o el bien no se deprecia (terreno).
 */
export function depreciationPreview(input: {
  cost: number;
  residual: number;
  revaluation: number;
  lifeMonths: number | null;
  capPct: number;
  availableOn: string;
  vehicleBlocked?: boolean;
}): DepreciationPreview | null {
  const { cost, residual, revaluation, lifeMonths, capPct, availableOn } = input;
  if (!lifeMonths || lifeMonths < 1 || !(cost > 0) || residual >= cost || !availableOn)
    return null;
  const toCents = (n: number) => Math.round(n * CENTS);
  const base = toCents(cost) - toCents(residual);
  const perm = Math.min(toCents(revaluation), base);
  const book = Math.round(base / lifeMonths);
  const permMonthly = Math.round(perm / lifeMonths);
  const eligible = book - permMonthly;
  const cap =
    capPct <= 0 || input.vehicleBlocked
      ? 0
      : Math.round(((toCents(cost) - toCents(revaluation)) * capPct) / PCT / MONTHS);
  const deductible = Math.max(Math.min(eligible, cap), 0);
  const temporary = input.vehicleBlocked ? 0 : eligible - deductible;
  const recovery =
    temporary > 0 && capPct > 0
      ? Math.max(Math.ceil((MONTHS * PCT) / capPct) - lifeMonths, 1)
      : 0;
  return {
    first_period: firstPeriod(availableOn),
    book_monthly: book / CENTS,
    deductible_monthly: deductible / CENTS,
    life_months: lifeMonths,
    recovery_months: recovery,
    temporary_monthly: temporary / CENTS,
  };
}

/**
 * «enero de 2025» a partir de AAAA-MM-01 (o AAAA-MM), en el idioma del panel:
 * el mes largo de `formatMonthKey` (D109: un solo formateador de meses; antes
 * armaba el suyo con el código del idioma y no con su etiqueta).
 */
export function formatMonth(period: string, locale: string): string {
  return formatMonthKey(period, locale, "long");
}

/** Un resumen legible de un evento del bien para la pantalla (sin datos personales). */
export function assetEventSummary(e: AssetEvent): string {
  const d = e.details;
  const text = (k: string) => (typeof d[k] === "string" ? (d[k] as string) : null);
  switch (e.event) {
    case "updated":
      return Array.isArray(d.fields) ? (d.fields as string[]).join(", ") : "";
    case "disposed":
      return [text("kind"), text("disposed_on")].filter(Boolean).join(" · ");
    case "counted":
      return text("condition") ?? "";
    default:
      return "";
  }
}
