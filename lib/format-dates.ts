/**
 * Cómo se escriben las fechas en la pantalla (D109): el día, el mes, la hora y
 * los nombres de los días y los meses, en el idioma del panel y en hora de
 * Ecuador. Se separó de `lib/format.ts` al integrar el lote 4, cuando pasaba
 * de 300 líneas; el `Intl` lo sigue armando `dateFormat` de allá, así que la
 * guarda de D109 no cambia. `lib/utils.ts` los reexporta. Puro: lo usan el
 * servidor, el navegador y las pruebas.
 */
import { dateFormat } from "@/lib/format";
import { DAY_MS } from "@/lib/time-pure";

/** El mediodía de Ecuador de un día `YYYY-MM-DD`: el día no se corre con la zona. */
function ecNoon(key: string) {
  return new Date(`${key.slice(0, 10)}T12:00:00-05:00`);
}

/** Un día `YYYY-MM-DD` suelto: una fecha de calendario, no un instante. */
const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

/** Un domingo cualquiera (4 de enero de 2026): de él salen los nombres de los días. */
const A_SUNDAY = "2026-01-04";

/** Un año cualquiera, para el nombre de un mes suelto. */
const A_YEAR = "2026";

/** Fecha + hora en zona Ecuador, en el idioma pedido: «28 oct 2026, 11:25». */
export function formatDate(iso: string, locale: string) {
  if (!iso) return "";
  return dateFormat(locale, {
    day: "2-digit",
    month: "short",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(new Date(iso));
}

/**
 * Día y mes cortos, en hora de Ecuador: «28 oct». CLDR de es-EC los une con
 * un guion («28-oct»); el panel los separa con un espacio, como `formatDate`
 * y `formatDateKey` (D109). Un día `YYYY-MM-DD` suelto es ese día de Ecuador
 * (D110): `new Date("2026-11-04")` es la medianoche UTC, que en Quito todavía
 * es el 3 («Sugerencia para el miércoles 03-nov»).
 */
export function formatShortDate(
  iso: string | number | Date | null | undefined,
  locale: string
) {
  if (iso == null || iso === "") return "";
  try {
    const day = typeof iso === "string" && DATE_KEY.test(iso);
    const d = iso instanceof Date ? iso : day ? ecNoon(String(iso)) : new Date(iso);
    if (Number.isNaN(d.getTime())) return "";
    return dateFormat(locale, { day: "2-digit", month: "short" })
      .formatToParts(d)
      .map((p) => (p.type === "literal" && p.value.trim() === "-" ? " " : p.value))
      .join("");
  } catch {
    return "";
  }
}

/**
 * Día `YYYY-MM-DD` de Ecuador con el día de la semana: «sábado, 16 de
 * agosto» o, con `"short"`, «sáb, 16 ago» (una fila de tabla).
 */
export function formatDayKey(
  key: string,
  locale: string,
  style: "long" | "short" = "long"
) {
  const d = ecNoon(key);
  if (Number.isNaN(d.getTime())) return key;
  return dateFormat(locale, {
    weekday: style,
    day: style === "long" ? "numeric" : "2-digit",
    month: style,
  }).format(d);
}

/** Día `YYYY-MM-DD` sin hora (una fecha de calendario): «12 oct 2026». */
export function formatDateKey(key: string, locale: string) {
  const d = ecNoon(key);
  if (Number.isNaN(d.getTime())) return key;
  return dateFormat(locale, { day: "2-digit", month: "short", year: "numeric" }).format(
    d
  );
}

/**
 * Día `YYYY-MM-DD` escrito largo y con el año: «9 de octubre de 2026». La
 * versión de las páginas legales (hallazgo 100 de la revisión del 3-nov): el
 * identificador ISO se sigue guardando como consentimiento; esto es solo lo
 * que lee el cliente.
 */
export function formatLongDateKey(key: string, locale: string) {
  const d = ecNoon(key);
  if (Number.isNaN(d.getTime())) return key;
  return dateFormat(locale, { day: "numeric", month: "long", year: "numeric" }).format(d);
}

/**
 * Mes `YYYY-MM` (o el de un día `YYYY-MM-DD`) escrito para leer: «jun 2026»
 * o, con `"long"`, «junio de 2026». La clave sigue en la URL y en los CSV.
 * Los meses con su año salen todos de aquí (D109): la nómina, los periodos
 * contables y Activos, en minúscula como cualquier mes en español.
 */
export function formatMonthKey(
  key: string,
  locale: string,
  month: "short" | "long" = "short"
) {
  const d = ecNoon(`${key.slice(0, 7)}-01`);
  if (Number.isNaN(d.getTime())) return key;
  return dateFormat(locale, { month, year: "numeric" }).format(d);
}

/** El nombre de un mes (1 a 12), sin el año: «marzo», «March». */
export function formatMonthName(month: number, locale: string) {
  const d = ecNoon(`${A_YEAR}-${String(month).padStart(2, "0")}-01`);
  return Number.isNaN(d.getTime()) ? "" : dateFormat(locale, { month: "long" }).format(d);
}

/** El nombre de un día de la semana (0 = domingo): «lunes» o, corto, «lun». */
export function formatWeekdayName(
  weekday: number,
  locale: string,
  style: "long" | "short" = "long"
) {
  const d = new Date(ecNoon(A_SUNDAY).getTime() + weekday * DAY_MS);
  return dateFormat(locale, { weekday: style }).format(d);
}

/**
 * D126: los días de un plato con el nombre del idioma, unidos como se dicen:
 * «sábado y domingo», «Saturday and Sunday» (0 = domingo; van en el orden
 * que llegan).
 */
export function formatWeekdayList(days: readonly number[], locale: string) {
  const names = days.map((d) => formatWeekdayName(d, locale));
  return new Intl.ListFormat(locale, { style: "long", type: "conjunction" }).format(
    names
  );
}

/** Día de la semana, fecha y hora de Ecuador, cortos: «vie, 23 oct, 13:00» (una reserva). */
export function formatDayMoment(iso: string, locale: string) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return dateFormat(locale, {
    weekday: "short",
    day: "numeric",
    month: "short",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(d);
}

/** Hora de 24 h, en hora de Ecuador. */
export function formatTime(iso: string, locale: string) {
  if (!iso) return "";
  return dateFormat(locale, { hour: "2-digit", minute: "2-digit", hour12: false }).format(
    new Date(iso)
  );
}
