import { Suspense } from "react";
import type { Metadata } from "next";
import { getLocale, getTranslations } from "next-intl/server";
import { loadMenuResult } from "@/lib/menu-loader";
import GuidedOrder from "@/components/public/guided/GuidedOrder";
import { pageMetadata } from "@/lib/seo";

// Canonical sin parámetros: `/pedido?item=…` y `/pedido?tipo=…` son la misma página.
export async function generateMetadata(): Promise<Metadata> {
  const [t, seo, locale] = await Promise.all([
    getTranslations("order"),
    getTranslations("seo"),
    getLocale(),
  ]);
  return pageMetadata({
    title: t("meta_title"),
    description: t("meta_description"),
    path: "/pedido",
    locale,
    imageAlt: seo("og_image_alt"),
  });
}

/**
 * El pedido guiado (6.1, docs/42): una decisión por pantalla. Recibe toda la
 * carta, también los especiales para reservas: el flujo los muestra solo en
 * una reserva grande y `create_order` vuelve a aplicar la regla.
 */
export default async function PedidoPage() {
  const { items, degraded } = await loadMenuResult(await getLocale());
  return (
    <Suspense fallback={null}>
      <GuidedOrder items={items} degraded={degraded} />
    </Suspense>
  );
}
