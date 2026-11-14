import { type BusinessData, fallbackBusiness, groupHours } from "@/lib/business-pure";
import { isLocale, type Locale } from "@/i18n/config";
import type { Metadata, MetadataRoute } from "next";
import { PRIVACY_VERSION } from "@/lib/legal";
import { absoluteUrl, SITE_URL } from "@/lib/site";

/**
 * Reglas de SEO de la web pública (H02, docs/21). Módulo puro: la metadata
 * de cada página, el sitemap, el robots.txt y los datos estructurados salen
 * de aquí, así se prueban sin levantar Next.
 */

/**
 * Imagen para compartir (1200×630). Desde el 4-nov-2026 es el logo oficial
 * completo, en su versión oscura (docs/07); antes era una foto de Wikimedia
 * Commons. Se cambia por una foto real del local cuando el dueño la mande.
 */
export const OG_IMAGE = { url: "/og-default.jpg", width: 1200, height: 630 } as const;

/**
 * Google toma la imagen de la ficha `Restaurant` como foto oficial del
 * negocio. La de compartir es el logo, que no muestra el restaurante, así que
 * solo entra al JSON-LD cuando el dueño mande una foto real del local. Para
 * compartir en redes sí se usa desde ya.
 */
export const SHARE_IMAGE_APPROVED = false;

/** Código de Open Graph (`ll_CC`) de cada idioma de `LOCALES` (H10). */
const OG_LOCALES: Record<Locale, string> = {
  es: "es_EC",
  en: "en_US",
  fr: "fr_FR",
  it: "it_IT",
  de: "de_DE",
  pt: "pt_BR",
  zh: "zh_CN",
};

/** Código de Open Graph del idioma servido (`es` → `es_EC`). */
export function ogLocale(locale: string): string {
  return isLocale(locale) ? OG_LOCALES[locale] : OG_LOCALES.es;
}

interface PageSeo {
  title: string;
  description: string;
  /** Ruta canónica, sin parámetros (`/pedido`, nunca `/pedido?item=…`). */
  path: string;
  locale: string;
  imageAlt: string;
}

/**
 * Metadata de una página pública que sí debe aparecer en Google. El
 * `openGraph` de una página reemplaza completo al del layout, por eso cada
 * página lleva aquí su URL, su imagen y su idioma.
 */
export function pageMetadata({
  title,
  description,
  path,
  locale,
  imageAlt,
}: PageSeo): Metadata {
  return {
    title,
    description,
    alternates: { canonical: path },
    openGraph: {
      type: "website",
      siteName: fallbackBusiness().tradeName,
      url: path,
      title,
      description,
      locale: ogLocale(locale),
      images: [{ ...OG_IMAGE, alt: imageAlt }],
    },
    twitter: {
      card: "summary_large_image",
      title,
      description,
      images: [OG_IMAGE.url],
    },
  };
}

/**
 * Metadata de una página que no debe salir en Google: la cuenta, la
 * autenticación y el seguimiento de un pedido (sus datos son de una persona).
 */
export function privateMetadata(title: string, { follow = true } = {}): Metadata {
  return { title, robots: { index: false, follow } };
}

/**
 * Páginas que se le piden a Google. Quedan fuera, a propósito, el seguimiento
 * `/pedido/[id]`, la cuenta, la autenticación y el panel.
 */
export const SITEMAP_ROUTES = [
  "/",
  "/menu",
  "/pedido",
  "/privacidad",
  "/terminos",
] as const;

/**
 * Sitemap con URLs absolutas. `lastModified` solo va donde la fecha es real
 * y sigue lo que se ve: los textos legales (fecha de su versión). La carta no
 * lleva fecha porque `menu_items.updated_at` también cambia con datos que no
 * se publican (objetivos de producción) y no cambia al ocultar un plato ni al
 * editar sus alérgenos; Google descarta un `lastmod` que no es confiable.
 */
export function buildSitemap(): MetadataRoute.Sitemap {
  const legalVersionDate = new Date(`${PRIVACY_VERSION}T00:00:00-05:00`);
  const lastModified: Partial<Record<(typeof SITEMAP_ROUTES)[number], Date>> = {
    "/privacidad": legalVersionDate,
    "/terminos": legalVersionDate,
  };
  return SITEMAP_ROUTES.map((path) => {
    const date = lastModified[path];
    return date
      ? { url: absoluteUrl(path), lastModified: date }
      : { url: absoluteUrl(path) };
  });
}

/**
 * robots.txt: todo el contenido público se puede rastrear. El panel no se
 * bloquea aquí porque un `Disallow` le impediría a Google leer su `noindex`
 * (va en la cabecera `X-Robots-Tag`, next.config.ts); además no es una
 * medida de seguridad: el panel ya exige sesión de admin.
 */
export function buildRobots(): MetadataRoute.Robots {
  return {
    rules: [{ userAgent: "*", allow: "/" }],
    sitemap: absoluteUrl("/sitemap.xml"),
  };
}

interface RestaurantSeo {
  description: string;
  cuisines: string[];
  /** Datos del negocio (H07); sin él, el respaldo de lib/legal.ts. */
  business?: BusinessData;
}

/**
 * Datos estructurados `Restaurant` (schema.org) solo con datos verificados
 * y visibles en la web. Lo que el dueño no ha confirmado (horario oficial,
 * foto del local, coordenadas, rango de precios, logo, razón social) no se
 * publica.
 */
export function buildRestaurantJsonLd({
  description,
  cuisines,
  business = fallbackBusiness(),
}: RestaurantSeo) {
  const sameAs = Object.values(business.socials).filter((u): u is string => !!u);
  const { line1, city, region, countryCode } = business.address;
  const phone = business.phones[0];
  return {
    "@context": "https://schema.org",
    "@type": "Restaurant",
    "@id": `${SITE_URL}/#restaurant`,
    name: business.tradeName,
    url: absoluteUrl("/"),
    description,
    ...(SHARE_IMAGE_APPROVED ? { image: absoluteUrl(OG_IMAGE.url) } : {}),
    ...(phone ? { telephone: phone } : {}),
    // DR43: sin dirección de la base (o si no respondió) no se publica una vieja.
    ...(line1 && city
      ? {
          address: {
            "@type": "PostalAddress",
            streetAddress: line1,
            addressLocality: city,
            ...(region ? { addressRegion: region } : {}),
            ...(countryCode ? { addressCountry: countryCode } : {}),
          },
        }
      : {}),
    ...(business.location
      ? {
          geo: {
            "@type": "GeoCoordinates",
            latitude: business.location.lat,
            longitude: business.location.lng,
          },
        }
      : {}),
    servesCuisine: cuisines,
    hasMenu: absoluteUrl("/menu"),
    acceptsReservations: true,
    ...(sameAs.length > 0 ? { sameAs } : {}),
    ...(business.legalName ? { legalName: business.legalName } : {}),
    ...(business.foundedYear ? { foundingDate: String(business.foundedYear) } : {}),
    // El horario solo se publica cuando el dueño lo confirma (docs/00 E1).
    ...(business.hoursConfirmed
      ? {
          openingHoursSpecification: groupHours(business.hours).map((h) => ({
            "@type": "OpeningHoursSpecification",
            dayOfWeek: [...h.days],
            opens: h.opens,
            closes: h.closes,
          })),
        }
      : {}),
  };
}

/** JSON listo para `<script type="application/ld+json">`, sin poder cerrar la etiqueta. */
export function serializeJsonLd(data: unknown): string {
  return JSON.stringify(data).replace(/</g, "\\u003c");
}
