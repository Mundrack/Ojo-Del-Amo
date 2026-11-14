import type { Metadata } from "next";
import { getLocale, getTranslations } from "next-intl/server";
import { loadMenuResult } from "@/lib/menu-loader";
import { regularMenu } from "@/lib/menu-catalog";
import MenuBrowser from "@/components/public/MenuBrowser";
import MenuHoursBanner from "@/components/public/MenuHoursBanner";
import { pageMetadata } from "@/lib/seo";

export async function generateMetadata(): Promise<Metadata> {
  const [t, seo, locale] = await Promise.all([
    getTranslations("menu"),
    getTranslations("seo"),
    getLocale(),
  ]);
  return pageMetadata({
    title: t("meta_title"),
    description: t("meta_description"),
    path: "/menu",
    locale,
    imageAlt: seo("og_image_alt"),
  });
}

export default async function MenuPage() {
  const locale = await getLocale();
  const [{ items, degraded }, t, to] = await Promise.all([
    loadMenuResult(locale),
    getTranslations("menu"),
    getTranslations("order"),
  ]);
  return (
    <div className="pt-28 md:pt-36 pb-24">
      <header className="mx-auto max-w-4xl px-5 md:px-8 text-center">
        <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
        <h1 className="mt-5 font-display text-5xl md:text-7xl text-ojo-cream leading-[1.02]">
          {t("title_1")} <span className="gradient-text-gold">{t("title_2")}</span>
        </h1>
        <p className="mt-6 text-lg text-ojo-cream/70 max-w-2xl mx-auto">{t("intro")}</p>
        {/* D123: fuera del horario, la carta lo dice (la base no recibe el pedido). */}
        <MenuHoursBanner className="mt-6 text-left" />
      </header>
      {degraded && (
        <p
          role="alert"
          className="mx-auto mt-8 max-w-4xl px-5 md:px-8 text-sm text-ojo-ember"
        >
          {to("degraded_notice")}
        </p>
      )}
      {items.length === 0 && !degraded ? (
        <p className="mx-auto mt-12 max-w-4xl px-5 md:px-8 text-center text-ojo-cream/70">
          {t("empty")}
        </p>
      ) : (
        <MenuBrowser items={regularMenu(items)} />
      )}
    </div>
  );
}
