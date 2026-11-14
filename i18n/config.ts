/**
 * Idiomas de la interfaz (docs/20). Español es la fuente. Agregar un idioma
 * es añadirlo aquí (código, nombre nativo y etiqueta BCP 47), darle una ruta
 * en `lib/translate/pairs.ts` y correr `npm run i18n:add -- <código>`, que
 * crea `messages/<código>.json` con la traducción automática (H10);
 * `npm run i18n:check` exige que esta lista y los archivos coincidan. El
 * japonés espera un modelo abierto usable (ver `pairs.ts`).
 */
export const LOCALES = ["es", "en", "fr", "it", "de", "pt", "zh"] as const;
export type Locale = (typeof LOCALES)[number];

export const DEFAULT_LOCALE: Locale = "es";
export const LOCALE_COOKIE = "NEXT_LOCALE";
const LOCALE_COOKIE_MAX_AGE_SECONDS = 60 * 60 * 24 * 365;

/** Nombre nativo de cada idioma: así se reconoce aunque no se entienda el actual. */
export const LOCALE_NAMES: Record<Locale, string> = {
  es: "Español",
  en: "English",
  fr: "Français",
  it: "Italiano",
  de: "Deutsch",
  pt: "Português",
  zh: "中文",
};

/**
 * Etiqueta BCP 47 de cada idioma: va en `<html lang>`, en `Content-Language`
 * y en `Intl` (números y fechas). El chino se declara simplificado
 * (`zh-Hans`) para que el navegador elija los glifos correctos; el
 * portugués, de Brasil, el más cercano a quienes visitan el Ecuador.
 */
export const LOCALE_TAGS: Record<Locale, string> = {
  es: "es-EC",
  en: "en-US",
  fr: "fr-FR",
  it: "it-IT",
  de: "de-DE",
  pt: "pt-BR",
  zh: "zh-Hans",
};

/**
 * Idiomas cuyos textos escribió o revisó una persona. Los demás salen de la
 * traducción automática de H10: las páginas legales lo avisan y prevalece
 * el español.
 */
export const HUMAN_LOCALES: readonly Locale[] = ["es", "en"];

/** Zona horaria del negocio para formatear fechas en cualquier idioma. */
export const TIME_ZONE = "America/Guayaquil";

export function isLocale(value: unknown): value is Locale {
  return typeof value === "string" && (LOCALES as readonly string[]).includes(value);
}

/**
 * Idiomas completos del panel (F-23 de docs/41). En francés, italiano,
 * alemán, portugués y chino el panel todavía tiene unas 2.900 frases que son
 * copias del inglés (fila 8.1). Mientras tanto, el panel solo ofrece estos
 * idiomas, y si la cookie trae otro, se sirve en español. La web pública
 * sigue en los 7 idiomas.
 */
export const PANEL_LOCALES: readonly Locale[] = ["es", "en"];

/** Cabecera con la que `proxy.ts` le dice a i18n/request.ts si sirve el panel. */
export const AREA_HEADER = "x-ojo-area";

export function isPanelPath(pathname: string): boolean {
  return pathname === "/admin" || pathname.startsWith("/admin/");
}

/**
 * Idioma que se sirve: el de la cookie o, si no hay, español (D22). En el
 * panel, solo uno de `PANEL_LOCALES`.
 */
export function servedLocale(cookie: string | undefined, panel: boolean): Locale {
  const locale = isLocale(cookie) ? cookie : DEFAULT_LOCALE;
  return panel && !PANEL_LOCALES.includes(locale) ? DEFAULT_LOCALE : locale;
}

/** Etiqueta BCP 47 del idioma, o la del español si no es un idioma soportado. */
export function localeTag(locale: string): string {
  return isLocale(locale) ? LOCALE_TAGS[locale] : LOCALE_TAGS[DEFAULT_LOCALE];
}

export const localeCookieOptions = {
  path: "/",
  maxAge: LOCALE_COOKIE_MAX_AGE_SECONDS,
  sameSite: "lax" as const,
};

/**
 * Primer idioma soportado entre las preferencias del navegador
 * (`navigator.languages`, p. ej. `["en-US", "en"]`), o `null`. Solo sirve para
 * **sugerir** el idioma en el navegador (H03): el servidor nunca lo usa para
 * elegir (D22), así Google siempre recibe español en la misma URL.
 */
export function suggestLocale(preferred: readonly string[]): Locale | null {
  for (const tag of preferred) {
    const base = tag.trim().toLowerCase().split("-")[0];
    if (isLocale(base)) return base;
  }
  return null;
}
