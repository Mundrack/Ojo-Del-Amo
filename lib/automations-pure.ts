/**
 * Automatizaciones (fila 2.5 del plan de la fase 2): la lógica pura de
 * Configuración → Automatizaciones. pg_cron guarda cada horario en UTC; el
 * dueño lo ve y lo cambia en hora de Quito (UTC − 5 todo el año, sin horario
 * de verano). La base vuelve a validar todo (`automation_schedule_ok` y
 * `set_automation`, migración 20261015100000): esto es para mostrar y para
 * armar el pedido, no para decidir.
 */
import { DAY_MS } from "@/lib/time-pure";

/** Qué forma de horario admite una tarea (el catálogo de la base). */
export type ScheduleKind = "daily" | "weekly" | "monthly" | "fixed";

/** Los tipos con horario editable. */
export type EditableKind = Exclude<ScheduleKind, "fixed">;

/**
 * Horas que Quito va detrás de UTC (Ecuador continental). La base usa la
 * misma cifra (`c_quito_offset_hours` de `automation_schedule_ok`) y
 * tests/unit/automatizaciones.test.ts las compara.
 */
export const QUITO_OFFSET_HOURS = 5;
/** Día más alto de un horario mensual: todos los meses lo tienen, febrero incluido. */
export const MONTHLY_MAX_DAY = 28;
const HOURS_PER_DAY = 24;
const MINUTES_PER_HOUR = 60;
const DAYS_PER_WEEK = 7;
const MS_PER_MINUTE = 60_000;
const MS_PER_HOUR = 3_600_000;
/** Cuántos días se buscan hacia adelante para una corrida semanal. */
const WEEK_SEARCH_DAYS = 8;

/**
 * Las mismas expresiones que `automation_schedule_ok` en la base (números sin
 * ceros a la izquierda; nada de listas, rangos, pasos ni nombres).
 * tests/unit/automatizaciones.test.ts compara el texto con el de la migración.
 */
export const CRON_PATTERNS: Readonly<Record<EditableKind, RegExp>> = {
  daily: /^([0-9]|[1-5][0-9]) ([0-9]|1[0-9]|2[0-3]) \* \* \*$/,
  weekly: /^([0-9]|[1-5][0-9]) ([0-9]|1[0-9]|2[0-3]) \* \* [0-6]$/,
  monthly: /^([0-9]|[1-5][0-9]) ([0-9]|1[0-9]|2[0-3]) ([1-9]|1[0-9]|2[0-8]) \* \*$/,
};

/** Un horario fijo de «cada N minutos» (`*\/N * * * *`), como sri-dispatch. */
const EVERY_N_MINUTES = /^\*\/([1-9][0-9]?) \* \* \* \*$/;

/** Un horario en hora de Quito: el día solo cuando el tipo lo pide. */
export interface QuitoSchedule {
  kind: EditableKind;
  /** 0–23. */
  hour: number;
  /** 0–59. */
  minute: number;
  /** 0 = domingo … 6 = sábado (solo weekly). */
  weekday?: number;
  /** 1–28 (solo monthly). */
  day?: number;
}

/** Cron en UTC listo para `set_automation`, o por qué no se pudo armar. */
export type CronResult =
  { ok: true; cron: string } | { ok: false; reason: "out_of_range" | "day_overflow" };

function fields(cron: string): number[] {
  return cron.split(" ").map((part) => Number(part));
}

/** true si el texto es un entero dentro del rango (para lo que llega de un formulario). */
function inRange(value: number | undefined, min: number, max: number): value is number {
  return (
    typeof value === "number" && Number.isInteger(value) && value >= min && value <= max
  );
}

/**
 * El horario de pg_cron (UTC) en hora de Quito. Devuelve null si no tiene la
 * forma de su tipo, si es fijo o si un mensual cae en el día anterior al 1
 * (la base tampoco lo acepta): la pantalla muestra entonces el cron tal cual.
 */
export function cronToQuito(
  kind: ScheduleKind,
  cron: string | null
): QuitoSchedule | null {
  if (!cron || kind === "fixed" || !CRON_PATTERNS[kind].test(cron)) return null;
  const [minute, utcHour, third, , fifth] = fields(cron);
  const back = utcHour < QUITO_OFFSET_HOURS ? 1 : 0;
  const hour = (utcHour - QUITO_OFFSET_HOURS + HOURS_PER_DAY) % HOURS_PER_DAY;
  if (kind === "daily") return { kind, hour, minute };
  if (kind === "weekly") {
    return {
      kind,
      hour,
      minute,
      weekday: (fifth - back + DAYS_PER_WEEK) % DAYS_PER_WEEK,
    };
  }
  const day = third - back;
  return day >= 1 ? { kind, hour, minute, day } : null;
}

/**
 * Una hora de Quito como cron en UTC, con la forma que acepta la base. Un
 * mensual del día 28 después de las 19:00 de Quito ya es el 29 en UTC (no
 * todos los meses lo tienen): eso es `day_overflow`.
 */
export function quitoToCron(s: QuitoSchedule): CronResult {
  if (
    !inRange(s.hour, 0, HOURS_PER_DAY - 1) ||
    !inRange(s.minute, 0, MINUTES_PER_HOUR - 1) ||
    (s.kind === "weekly" && !inRange(s.weekday, 0, DAYS_PER_WEEK - 1)) ||
    (s.kind === "monthly" && !inRange(s.day, 1, MONTHLY_MAX_DAY))
  ) {
    return { ok: false, reason: "out_of_range" };
  }
  const shifted = s.hour + QUITO_OFFSET_HOURS;
  const carry = shifted >= HOURS_PER_DAY ? 1 : 0;
  const utcHour = shifted % HOURS_PER_DAY;
  let cron: string;
  if (s.kind === "daily") {
    cron = `${s.minute} ${utcHour} * * *`;
  } else if (s.kind === "weekly") {
    cron = `${s.minute} ${utcHour} * * ${((s.weekday ?? 0) + carry) % DAYS_PER_WEEK}`;
  } else {
    const utcDay = (s.day ?? 1) + carry;
    if (utcDay > MONTHLY_MAX_DAY) return { ok: false, reason: "day_overflow" };
    cron = `${s.minute} ${utcHour} ${utcDay} * *`;
  }
  return CRON_PATTERNS[s.kind].test(cron)
    ? { ok: true, cron }
    : { ok: false, reason: "out_of_range" };
}

/** Cada cuántos minutos corre un horario fijo (`*\/5 * * * *` → 5), o null. */
export function everyMinutes(cron: string | null): number | null {
  const match = cron ? EVERY_N_MINUTES.exec(cron) : null;
  return match ? Number(match[1]) : null;
}

function utcAt(base: Date, dayOffset: number, hour: number, minute: number): Date {
  return new Date(
    Date.UTC(
      base.getUTCFullYear(),
      base.getUTCMonth(),
      base.getUTCDate() + dayOffset,
      hour,
      minute
    )
  );
}

/**
 * La próxima corrida (estrictamente después de `now`) de un horario de pg_cron
 * en UTC, o null si no tiene una forma conocida. No sabe si la tarea está
 * pausada: eso lo decide quien llama.
 */
export function nextRun(kind: ScheduleKind, cron: string | null, now: Date): Date | null {
  if (!cron) return null;
  if (kind === "fixed") {
    const every = everyMinutes(cron);
    if (!every) return null;
    // `*/N` corre en los minutos 0, N, 2N… de cada hora.
    let t = Math.floor(now.getTime() / MS_PER_MINUTE) * MS_PER_MINUTE + MS_PER_MINUTE;
    while (new Date(t).getUTCMinutes() % every !== 0) t += MS_PER_MINUTE;
    return new Date(t);
  }
  if (!CRON_PATTERNS[kind].test(cron)) return null;
  const [minute, hour, third, , fifth] = fields(cron);
  if (kind === "daily") {
    const today = utcAt(now, 0, hour, minute);
    return today > now ? today : utcAt(now, 1, hour, minute);
  }
  if (kind === "weekly") {
    for (let d = 0; d < WEEK_SEARCH_DAYS; d++) {
      const candidate = utcAt(now, d, hour, minute);
      if (candidate.getUTCDay() === fifth && candidate > now) return candidate;
    }
    return null;
  }
  const thisMonth = new Date(
    Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), third, hour, minute)
  );
  return thisMonth > now
    ? thisMonth
    : new Date(
        Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, third, hour, minute)
      );
}

/** Día `AAAA-MM-DD` en Quito de un instante (sin depender de la zona del equipo). */
function quitoDayKey(d: Date): string {
  return new Date(d.getTime() - QUITO_OFFSET_HOURS * MS_PER_HOUR)
    .toISOString()
    .slice(0, 10);
}

/** Si la próxima corrida es hoy, mañana o más adelante, en el calendario de Quito. */
export function relativeDay(next: Date, now: Date): "today" | "tomorrow" | "later" {
  const today = quitoDayKey(now);
  const target = quitoDayKey(next);
  if (target === today) return "today";
  const tomorrow = quitoDayKey(new Date(now.getTime() + DAY_MS));
  return target === tomorrow ? "tomorrow" : "later";
}

/** Nombre corto del día de la semana para los mensajes (`{weekday, select, …}`). */
export const WEEKDAY_KEYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] as const;

/** Hora con la que arranca el editor si el horario de hoy no se puede leer: la madrugada. */
const DEFAULT_HOUR = 3;
/** Lunes, el día de las tareas semanales de hoy (docs/08). */
const DEFAULT_WEEKDAY = 1;

/** Un horario de partida para el editor cuando el de pg_cron no tiene la forma de su tipo. */
export function defaultSchedule(kind: EditableKind): QuitoSchedule {
  if (kind === "weekly")
    return { kind, hour: DEFAULT_HOUR, minute: 0, weekday: DEFAULT_WEEKDAY };
  if (kind === "monthly") return { kind, hour: DEFAULT_HOUR, minute: 0, day: 1 };
  return { kind, hour: DEFAULT_HOUR, minute: 0 };
}

/** «04:15»: la hora de un horario de Quito con dos dígitos. */
export function clockLabel(s: Pick<QuitoSchedule, "hour" | "minute">): string {
  return `${String(s.hour).padStart(2, "0")}:${String(s.minute).padStart(2, "0")}`;
}

/** Lee «HH:MM» de un `<input type="time">`; null si no tiene esa forma. */
export function parseClock(value: string): { hour: number; minute: number } | null {
  const match = /^([01][0-9]|2[0-3]):([0-5][0-9])$/.exec(value);
  return match ? { hour: Number(match[1]), minute: Number(match[2]) } : null;
}
