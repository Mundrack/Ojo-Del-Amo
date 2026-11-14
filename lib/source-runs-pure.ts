import type { SourceRun } from "@/lib/competition-pure";

/**
 * Marketing → Competencia → Fuentes oficiales (D110; revisión visual del
 * 3-nov, hallazgo 56): la nota de una corrida que salió bien se muestra con
 * sus números en un texto del panel, con su plural («1 cuenta, 2
 * publicaciones»), en vez de la nota que arma `sources-collect`
 * («1 cuentas»). De la nota quedan solo «(simulado)» y lo que agregó después
 * del resumen (las cuentas que fallaron). Una corrida fallida o sin clave
 * sigue mostrando su nota tal cual.
 */
const SEPARATOR = " · ";
const SIMULATED = "(simulado)";
/** El resumen que arma `sources-collect/index.ts`: «N cuentas, M publicaciones (…)». */
const SUMMARY = /^\d+ cuentas?, \d+ publicaci/;

export interface SourceRunSummary {
  simulated: boolean;
  accounts: number;
  posts: number;
  inserted: number;
  updated: number;
  /** Lo que la nota dice además del resumen (p. ej. las cuentas que fallaron). */
  extra: string[];
}

/** El resumen de una corrida que salió bien, o null si se muestra su nota tal cual. */
export function sourceRunSummary(run: SourceRun): SourceRunSummary | null {
  if (run.status !== "ok") return null;
  const parts = (run.note ?? "").split(SEPARATOR).filter(Boolean);
  return {
    simulated: parts.includes(SIMULATED),
    accounts: run.competitors,
    posts: run.fetched,
    inserted: run.inserted,
    updated: run.updated,
    extra: parts.filter((p) => p !== SIMULATED && !SUMMARY.test(p)),
  };
}
