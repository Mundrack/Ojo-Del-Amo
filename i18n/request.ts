import { getRequestConfig } from "next-intl/server";
import { cookies, headers } from "next/headers";
import { AREA_HEADER, LOCALE_COOKIE, servedLocale, TIME_ZONE } from "@/i18n/config";

/**
 * Configuración de next-intl «sin prefijo de ruta» (docs/20). El idioma sale
 * de la cookie NEXT_LOCALE que escribe el botón de idioma y, si no hay
 * cookie, es español. Desde H02 (docs/21, decisión D22 de docs/09) el
 * servidor ya no mira el `Accept-Language`: así Google y las herramientas de
 * SEO siempre reciben la misma URL en español, y la sugerencia de idioma pasa
 * al navegador (H03).
 *
 * El panel solo se sirve en sus idiomas completos (`PANEL_LOCALES`). La
 * cabecera de área la pone `proxy.ts` en cada página.
 */
export default getRequestConfig(async () => {
  const [cookieStore, headerList] = await Promise.all([cookies(), headers()]);
  const locale = servedLocale(
    cookieStore.get(LOCALE_COOKIE)?.value,
    headerList.get(AREA_HEADER) === "panel"
  );

  return {
    locale,
    timeZone: TIME_ZONE,
    messages: (await import(`../messages/${locale}.json`)).default,
  };
});
