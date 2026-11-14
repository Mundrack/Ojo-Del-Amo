import { getTranslations } from "next-intl/server";
import { buildRestaurantJsonLd, serializeJsonLd } from "@/lib/seo";
import { getBusiness } from "@/lib/business";

/**
 * Ficha del restaurante para Google (schema.org `Restaurant`, H02). Es un
 * bloque de datos, no un script: el navegador no lo ejecuta y la CSP no lo
 * bloquea. Solo lleva datos verificados (ver `buildRestaurantJsonLd`).
 */
export default async function RestaurantJsonLd() {
  const [t, business] = await Promise.all([getTranslations("seo"), getBusiness()]);
  const data = buildRestaurantJsonLd({
    description: t("home_description"),
    cuisines: t.raw("cuisines") as string[],
    business,
  });
  return (
    <script
      type="application/ld+json"
      dangerouslySetInnerHTML={{ __html: serializeJsonLd(data) }}
    />
  );
}
