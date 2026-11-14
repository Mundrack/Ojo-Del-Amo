/**
 * Los feriados uno por uno (D125, Configuración → Negocio): lo que da
 * `holiday_hours_list` leído con cuidado (regla C11) y lo que se manda a
 * `save_holiday_hours`. La regla la aplica la base (`branch_hours_state`);
 * esto solo ayuda a la pantalla. Sin Supabase ni DOM: se prueba.
 */

/** Qué pasa un feriado: como los demás (closed_on_holidays), abrimos o cerramos. */
export type HolidayMode = "default" | "open" | "closed";

export const HOLIDAY_MODES: readonly HolidayMode[] = ["default", "open", "closed"];

/** El horario de ese día de la semana (lo que rige si no se decide nada). */
export interface WeekdayHours {
  opens: string | null;
  closes: string | null;
  closed: boolean;
}

/** Un feriado de los próximos 12 meses, con su decisión. */
export interface HolidayHours {
  /** `YYYY-MM-DD`. */
  day: string;
  /** 0 = domingo. */
  weekday: number;
  /** Del calendario nacional (si no, del cantón de alguna sucursal). */
  national: boolean;
  mode: HolidayMode;
  /** Abierto: sus horas `HH:MM`; si no, vacías. */
  opens: string;
  closes: string;
  note: string;
  /** Lo que pasa ese día con lo decidido: cerrado o no. */
  closed: boolean;
  regular: WeekdayHours;
}

export interface HolidayHoursList {
  /** «Cerrar en los feriados»: lo que pasa en los que no tienen decisión. */
  defaultClosed: boolean;
  /** El primer día sin el calendario de feriados cargado, o null. */
  calendarMissingFrom: string | null;
  holidays: HolidayHours[];
}

const HHMM = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

type Raw = Record<string, unknown>;

const hhmm = (v: unknown): string | null =>
  typeof v === "string" && HHMM.test(v) ? v : null;
const dayOrNull = (v: unknown): string | null =>
  typeof v === "string" && DAY.test(v) ? v : null;

function parseRow(raw: unknown): HolidayHours | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Raw;
  const day = dayOrNull(r.day);
  const mode = HOLIDAY_MODES.find((m) => m === r.mode);
  const weekday = typeof r.weekday === "number" ? r.weekday : NaN;
  if (!day || !mode || !Number.isInteger(weekday) || weekday < 0 || weekday > 6)
    return null;
  const reg = (r.regular && typeof r.regular === "object" ? r.regular : {}) as Raw;
  return {
    day,
    weekday,
    national: r.national === true,
    mode,
    opens: hhmm(r.opens) ?? "",
    closes: hhmm(r.closes) ?? "",
    note: typeof r.note === "string" ? r.note : "",
    closed: r.closed === true,
    regular: {
      opens: hhmm(reg.opens),
      closes: hhmm(reg.closes),
      closed: reg.closed === true,
    },
  };
}

/**
 * La respuesta de `holiday_hours_list`, o null si no trae `ok` o no tiene
 * forma (la página lo muestra como un error de carga, nunca como «sin
 * feriados»). Un feriado que no se entiende se descarta.
 *
 * @param raw lo que devolvió la RPC
 */
export function parseHolidayHours(raw: unknown): HolidayHoursList | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Raw;
  if (r.ok !== true || !Array.isArray(r.holidays)) return null;
  return {
    defaultClosed: r.default_closed === true,
    calendarMissingFrom: dayOrNull(r.calendar_missing_from),
    holidays: r.holidays.map(parseRow).filter((h): h is HolidayHours => h !== null),
  };
}

/** Lo que se edita de un feriado en la pantalla. */
export interface HolidayDraft {
  mode: HolidayMode;
  opens: string;
  closes: string;
}

/**
 * El espejo de la validación de `save_holiday_hours` (la base la repite):
 * «abrimos» necesita las dos horas `HH:MM`. Un cierre igual o anterior a la
 * apertura es del día siguiente, como en el horario de la semana.
 *
 * @returns el campo que falta (`opens` o `closes`) o null si se puede guardar
 */
export function holidayDraftError(draft: HolidayDraft): "opens" | "closes" | null {
  if (draft.mode !== "open") return null;
  if (!HHMM.test(draft.opens)) return "opens";
  if (!HHMM.test(draft.closes)) return "closes";
  return null;
}

/**
 * Los datos para `save_holiday_hours`: las horas solo si se abre.
 *
 * @param day el feriado, `YYYY-MM-DD`
 */
export function holidayPayload(
  day: string,
  draft: HolidayDraft
): { day: string; mode: HolidayMode; opens?: string; closes?: string } {
  return draft.mode === "open"
    ? { day, mode: "open", opens: draft.opens, closes: draft.closes }
    : { day, mode: draft.mode };
}

/**
 * Lo que pasa ese día con la decisión que se está editando: cerrado, o el
 * horario con que se atiende (el propio si se abre; si no, el de ese día de
 * la semana).
 *
 * @param defaultClosed «Cerrar en los feriados»
 */
export function holidayOutcome(
  holiday: HolidayHours,
  draft: HolidayDraft,
  defaultClosed: boolean
): { closed: true } | { closed: false; opens: string; closes: string } {
  if (draft.mode === "closed") return { closed: true };
  if (draft.mode === "open")
    return { closed: false, opens: draft.opens, closes: draft.closes };
  const { regular } = holiday;
  if (defaultClosed || regular.closed || !regular.opens || !regular.closes)
    return { closed: true };
  return { closed: false, opens: regular.opens, closes: regular.closes };
}
