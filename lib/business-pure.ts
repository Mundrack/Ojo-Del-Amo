import {
  BUSINESS,
  BILLING_RETENTION_YEARS,
  CONTACT_RETENTION_DAYS,
  PRIVACY_VERSION,
} from "@/lib/legal";
import type { Weekday } from "@/lib/business-hours";

/**
 * Datos públicos del negocio (H07, docs/21). Módulo puro: la forma que
 * devuelve `get_public_business_profile()` y el respaldo mínimo de
 * `lib/legal.ts` cuando la base no responde (DR43: el nombre comercial y el
 * WhatsApp; la dirección, los teléfonos, el horario y las redes faltan y la
 * web los omite). Sin Supabase ni DOM: se prueba.
 */
export interface BusinessHour {
  /** 0 = domingo … 6 = sábado, como `Date.getDay()`. */
  weekday: number;
  opens: string | null;
  closes: string | null;
  closed: boolean;
}

export interface BusinessData {
  tradeName: string;
  legalName: string | null;
  ruc: string | null;
  /** Cada parte puede faltar (DR43): la web muestra solo lo que hay. */
  address: {
    line1: string | null;
    neighborhood: string | null;
    city: string | null;
    region: string | null;
    country: string | null;
    countryCode: string | null;
  };
  phones: string[];
  whatsapp: string | null;
  privacyEmail: string | null;
  foundedYear: number | null;
  socials: { facebook: string | null; instagram: string | null };
  location: { lat: number; lng: number } | null;
  hoursConfirmed: boolean;
  hours: BusinessHour[];
  retention: { contactDays: number; billingYears: number };
  privacyVersion: string;
}

const WEEKDAY_NAMES: Weekday[] = [
  "Sunday",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
];

/**
 * Respaldo cuando la RPC no existe o falla (DR43, «mínimo fijo»): el nombre
 * comercial y el WhatsApp. Sin horario, dirección, teléfonos ni redes: un dato
 * fijo en el código se desactualiza y es peor que no mostrarlo.
 */
export function fallbackBusiness(): BusinessData {
  return {
    tradeName: BUSINESS.name,
    legalName: null,
    ruc: null,
    address: {
      line1: null,
      neighborhood: null,
      city: null,
      region: null,
      country: null,
      countryCode: null,
    },
    phones: [],
    whatsapp: BUSINESS.whatsapp,
    privacyEmail: null,
    foundedYear: null,
    socials: { facebook: null, instagram: null },
    location: null,
    hoursConfirmed: false,
    hours: [],
    retention: {
      contactDays: CONTACT_RETENTION_DAYS,
      billingYears: BILLING_RETENTION_YEARS,
    },
    privacyVersion: PRIVACY_VERSION,
  };
}

type Raw = Record<string, unknown>;
const str = (v: unknown): string | null => (typeof v === "string" && v.trim() ? v : null);
const num = (v: unknown): number | null => {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : null;
};

/**
 * Convierte lo que devuelve `get_public_business_profile()` en `BusinessData`.
 * Lo que falte o venga mal formado cae al respaldo campo por campo: la web
 * nunca muestra un `undefined`.
 */
export function parseBusiness(raw: unknown): BusinessData {
  const fb = fallbackBusiness();
  if (!raw || typeof raw !== "object") return fb;
  const r = raw as Raw;
  const address = (r.address ?? {}) as Raw;
  const socials = (r.socials ?? {}) as Raw;
  const location = r.location as Raw | null | undefined;
  const retention = (r.retention ?? {}) as Raw;
  const phones = Array.isArray(r.phones)
    ? r.phones.filter((p) => typeof p === "string")
    : [];
  const hours = Array.isArray(r.hours)
    ? (r.hours as Raw[])
        .map((h) => ({
          weekday: num(h.weekday) ?? -1,
          opens: str(h.opens),
          closes: str(h.closes),
          closed: h.closed === true,
        }))
        .filter((h) => h.weekday >= 0 && h.weekday <= 6)
        .sort((a, b) => a.weekday - b.weekday)
    : [];
  const lat = location ? num(location.lat) : null;
  const lng = location ? num(location.lng) : null;
  return {
    tradeName: str(r.trade_name) ?? fb.tradeName,
    legalName: str(r.legal_name),
    ruc: str(r.ruc),
    address: {
      line1: str(address.line1) ?? fb.address.line1,
      neighborhood: str(address.neighborhood),
      city: str(address.city) ?? fb.address.city,
      region: str(address.region),
      country: str(address.country) ?? fb.address.country,
      countryCode: str(address.country_code) ?? fb.address.countryCode,
    },
    phones: phones.length > 0 ? (phones as string[]) : fb.phones,
    whatsapp: str(r.whatsapp),
    privacyEmail: str(r.privacy_email),
    foundedYear: num(r.founded_year),
    socials: { facebook: str(socials.facebook), instagram: str(socials.instagram) },
    location: lat !== null && lng !== null ? { lat, lng } : null,
    hoursConfirmed: r.hours_confirmed === true,
    hours: hours.length === 7 ? hours : fb.hours,
    retention: {
      contactDays: num(retention.contact_days) ?? fb.retention.contactDays,
      billingYears: num(retention.billing_years) ?? fb.retention.billingYears,
    },
    privacyVersion: str(r.privacy_version) ?? fb.privacyVersion,
  };
}

/** Días abiertos agrupados por horario igual, en orden de semana empezando en lunes. */
export function groupHours(
  hours: BusinessHour[]
): { days: Weekday[]; opens: string; closes: string }[] {
  const order = [1, 2, 3, 4, 5, 6, 0];
  const groups: { days: Weekday[]; opens: string; closes: string }[] = [];
  // Un día cerrado corta la racha: «martes a miércoles» y «viernes a domingo».
  let open = false;
  for (const weekday of order) {
    const h = hours.find((x) => x.weekday === weekday);
    if (!h || h.closed || !h.opens || !h.closes) {
      open = false;
      continue;
    }
    const last = groups[groups.length - 1];
    if (open && last && last.opens === h.opens && last.closes === h.closes) {
      last.days.push(WEEKDAY_NAMES[weekday]);
    } else {
      groups.push({ days: [WEEKDAY_NAMES[weekday]], opens: h.opens, closes: h.closes });
    }
    open = true;
  }
  return groups;
}

/** Teléfono: de 7 a 15 dígitos (misma regla que `update_business_profile`). */
export function isValidBusinessPhone(value: string): boolean {
  const digits = value.replace(/[^0-9]/g, "");
  return value.trim().length <= 30 && digits.length >= 7 && digits.length <= 15;
}

const TIME_RE = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;

/** Qué hora de un día abierto falta o no sirve (primero la de apertura), para marcarla (B9.4). */
export function invalidHourPart(h: BusinessHour): "opens" | "closes" | null {
  if (h.closed) return null;
  if (!h.opens || !TIME_RE.test(h.opens)) return "opens";
  if (!h.closes || !TIME_RE.test(h.closes)) return "closes";
  return null;
}
