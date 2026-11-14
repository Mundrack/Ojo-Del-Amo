/**
 * Marketing → Contenido: lo que vio la IA y lo que se le mandó (D85; F-343).
 * Los patrones de la semana (`weekly_briefs.evidence`, que la IA escribe en
 * el resumen y antes no se mostraban) y la copia de cada corrida
 * (`ai_run_io`: lo enviado y lo recibido, 180 días). La lista de las
 * corridas sale con la página; el contenido de cada copia se lee al abrirla
 * (puede pasar de 100 KB). Puro: lo usan la página, el informe imprimible y
 * las pruebas.
 */

/** Un patrón de la semana: qué se repite, en qué publicaciones y por qué funciona. */
export interface WeekPattern {
  pattern: string;
  evidence: string[];
  why_it_works: string;
}

/** Los patrones guardados, sin los que no tienen la forma esperada. */
export function parsePatterns(value: unknown): WeekPattern[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap((item) => {
    const p = item as Partial<WeekPattern> | null;
    return p &&
      typeof p.pattern === "string" &&
      p.pattern.trim() &&
      typeof p.why_it_works === "string" &&
      Array.isArray(p.evidence)
      ? [
          {
            pattern: p.pattern,
            evidence: p.evidence.filter((e): e is string => typeof e === "string"),
            why_it_works: p.why_it_works,
          },
        ]
      : [];
  });
}

/** Una corrida de la semana como la lee el panel (`ai_runs`). */
export interface RunRow {
  id: string;
  step: string;
  model: string | null;
  status: string;
  cost_usd: number | string;
  created_at: string;
}

/** Una copia como la lista el panel (`ai_run_io`, sin su contenido). */
export interface RunIoRow {
  run_id: string;
  expires_at: string;
}

/** Una corrida con copia, lista para mostrar. */
export interface IoEntry {
  runId: string;
  step: string;
  model: string | null;
  status: string;
  cost: number;
  /** Cuándo se hizo la llamada. */
  when: string;
  /** Hasta cuándo se conserva la copia (180 días). */
  expiresAt: string;
}

/** Las corridas de la semana que tienen copia, en el orden en que pasaron; una copia sin su corrida no se muestra. */
export function ioEntries(runs: readonly RunRow[], rows: readonly RunIoRow[]): IoEntry[] {
  const byId = new Map(runs.map((r) => [r.id, r]));
  return rows
    .flatMap((row) => {
      const run = byId.get(row.run_id);
      return run
        ? [
            {
              runId: row.run_id,
              step: run.step,
              model: run.model,
              status: run.status,
              cost: Number(run.cost_usd),
              when: run.created_at,
              expiresAt: row.expires_at,
            },
          ]
        : [];
    })
    .sort((a, b) => Date.parse(a.when) - Date.parse(b.when));
}

/** El contenido de una copia, para leerlo. */
export interface IoCopy {
  /** El prompt tal como se mandó (o lo enviado entero, si no trae prompt). */
  sent: string;
  /** Cómo se llamó: el modelo, el esfuerzo, el tope de tokens, la herramienta y el largo del sistema. */
  settings: Record<string, unknown>;
  /** Lo que volvió: los argumentos de la herramienta o, si no hubo, la respuesta entera. */
  received: unknown;
}

const asObject = (v: unknown): Record<string, unknown> | null =>
  v !== null && typeof v === "object" && !Array.isArray(v)
    ? (v as Record<string, unknown>)
    : null;

/** Lo que se mandó y lo que volvió en una copia de `ai_run_io`, como lo muestra el panel. */
export function ioCopy(payloadJson: unknown, responseJson: unknown): IoCopy {
  const { prompt, ...settings } = asObject(payloadJson) ?? {};
  const response = asObject(responseJson);
  return {
    sent:
      typeof prompt === "string" ? prompt : JSON.stringify(payloadJson ?? null, null, 2),
    settings,
    received: response && "input" in response ? response.input : response,
  };
}
