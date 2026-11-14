import type { ScheduleKind } from "@/lib/automations-pure";

/**
 * Configuración → Automatizaciones (fila 2.5): las filas que devuelve
 * `list_automations`, saneadas, agrupadas y con lo que el dueño puede hacer
 * con cada una; y las tres automatizaciones que viven fuera de la base (solo
 * informativas). Puro: lo usan la página, la pantalla y las pruebas.
 */

/** Tipo de tarea del catálogo; `other` es una tarea de pg_cron fuera del catálogo. */
export type AutomationCategory = "legal" | "negocio" | "marketing" | "other";

/** El orden de los grupos en la pantalla. */
const CATEGORY_ORDER: readonly AutomationCategory[] = [
  "legal",
  "negocio",
  "marketing",
  "other",
];

const KINDS: readonly ScheduleKind[] = ["daily", "weekly", "monthly", "fixed"];

/** La última corrida de una tarea (cron.job_run_details). */
export interface LastRun {
  /** `succeeded`, `failed` o un estado intermedio de pg_cron (`running`…). */
  status: string;
  startTime: string | null;
  endTime: string | null;
  /** El mensaje de la base, recortado a 300 caracteres. */
  message: string | null;
}

/** Algo que la tarea no pudo hacer (F-16b, `automation_notices`). */
export interface AutomationNotice {
  at: string;
  message: string;
}

/** Una tarea tal como la muestra el panel. */
export interface Automation {
  jobname: string;
  /** Título en español de la base (si messages no tiene uno). */
  title: string;
  description: string | null;
  category: AutomationCategory;
  pausable: boolean;
  scheduleKind: ScheduleKind;
  /** false si la tarea del catálogo no está programada en esta base. */
  exists: boolean;
  /** Horario de pg_cron, en UTC. */
  schedule: string | null;
  active: boolean;
  lastRun: LastRun | null;
  /** F-16b: lo que no pudo hacer en los últimos 7 días (las 5 más nuevas) y cuántas fueron. */
  notices: AutomationNotice[];
  noticesTotal: number;
}

const text = (v: unknown): string | null => (typeof v === "string" ? v : null);

function parseNotices(v: unknown): AutomationNotice[] {
  if (!Array.isArray(v)) return [];
  return v.flatMap((n): AutomationNotice[] => {
    if (!n || typeof n !== "object") return [];
    const r = n as Record<string, unknown>;
    const at = text(r.at);
    const message = text(r.message);
    return at && message ? [{ at, message }] : [];
  });
}

function parseLastRun(v: unknown): LastRun | null {
  if (!v || typeof v !== "object") return null;
  const r = v as Record<string, unknown>;
  const status = text(r.status);
  if (!status) return null;
  return {
    status,
    startTime: text(r.start_time),
    endTime: text(r.end_time),
    message: text(r.message),
  };
}

/**
 * Las filas de `list_automations` (entrada externa, regla S11): una fila sin
 * nombre, sin categoría o sin tipo conocidos se descarta; lo opcional que no
 * tiene forma queda en null.
 */
export function parseAutomations(data: unknown): Automation[] {
  if (!Array.isArray(data)) return [];
  return data.flatMap((v): Automation[] => {
    if (!v || typeof v !== "object") return [];
    const r = v as Record<string, unknown>;
    const jobname = text(r.jobname);
    const category = text(r.category) as AutomationCategory | null;
    const kind = text(r.schedule_kind) as ScheduleKind | null;
    if (!jobname || !category || !CATEGORY_ORDER.includes(category)) return [];
    if (!kind || !KINDS.includes(kind)) return [];
    return [
      {
        jobname,
        title: text(r.title) ?? jobname,
        description: text(r.description),
        category,
        pausable: r.pausable === true,
        scheduleKind: kind,
        exists: r.exists === true,
        schedule: text(r.schedule),
        active: r.active === true,
        lastRun: parseLastRun(r.last_run),
        notices: parseNotices(r.notices),
        noticesTotal: typeof r.notices_total === "number" ? r.notices_total : 0,
      },
    ];
  });
}

/** Las filas por grupo, en el orden de la pantalla y sin grupos vacíos. */
export function groupByCategory(
  rows: readonly Automation[]
): { category: AutomationCategory; rows: Automation[] }[] {
  return CATEGORY_ORDER.map((category) => ({
    category,
    rows: rows.filter((r) => r.category === category),
  })).filter((g) => g.rows.length > 0);
}

/** true si el dueño puede pausarla: activa, programada y no legal. */
export function canPause(a: Automation): boolean {
  return a.exists && a.active && a.pausable;
}

/** true si está pausada (cualquiera, también una legal pausada a mano por SQL). */
export function canResume(a: Automation): boolean {
  return a.exists && !a.active && a.category !== "other";
}

/** true si se le puede cambiar la hora (no es fija ni está fuera del catálogo). */
export function canReschedule(a: Automation): boolean {
  return a.exists && a.scheduleKind !== "fixed" && a.category !== "other";
}

/** Cómo le fue la última vez, para el ícono: bien, falló, en curso o nunca corrió. */
export function runOutcome(run: LastRun | null): "ok" | "failed" | "running" | "none" {
  if (!run) return "none";
  if (run.status === "succeeded") return "ok";
  if (run.status === "failed") return "failed";
  return "running";
}

/** Una automatización fuera de la base: solo se muestra (se cambia donde vive). */
export interface ExternalAutomation {
  /** Clave de `admin.config.automations.external.*`. */
  key: "github_backup" | "laptop_backup" | "legal_watch";
  /** Dónde vive (para el texto «Corre en…»). */
  where: "github" | "laptop";
}

/** Las tres de hoy (docs/08): el respaldo de GitHub, el de la laptop y el vigilante. */
export const EXTERNAL_AUTOMATIONS: readonly ExternalAutomation[] = [
  { key: "github_backup", where: "github" },
  { key: "laptop_backup", where: "laptop" },
  { key: "legal_watch", where: "github" },
];

/**
 * Día en que vuelven los minutos de GitHub (la cuenta quedó sin minutos el
 * 13-oct-2026; docs/08, «Respaldo nocturno de la base»). Hasta entonces los
 * trabajos de GitHub fallan y el respaldo corre en la laptop.
 */
export const GITHUB_MINUTES_BACK = "2026-11-01";

/** true mientras GitHub no tenga minutos (antes de `GITHUB_MINUTES_BACK`, hora de Quito). */
export function githubPaused(now: Date): boolean {
  return now.getTime() < new Date(`${GITHUB_MINUTES_BACK}T00:00:00-05:00`).getTime();
}
