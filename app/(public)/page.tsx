import type { Metadata } from "next";
import { getLocale, getTranslations } from "next-intl/server";
import Hero from "@/components/public/Hero";
import Philosophy from "@/components/public/Philosophy";
import Specialties from "@/components/public/Specialties";
import Categories from "@/components/public/Categories";
import Story from "@/components/public/Story";
import CtaOrder from "@/components/public/CtaOrder";
import RestaurantJsonLd from "@/components/seo/RestaurantJsonLd";
import { pageMetadata } from "@/lib/seo";
import { loadMenu } from "@/lib/menu-loader";
import { getBusiness } from "@/lib/business";

export async function generateMetadata(): Promise<Metadata> {
  const [t, locale] = await Promise.all([getTranslations("seo"), getLocale()]);
  return pageMetadata({
    title: t("home_title"),
    description: t("home_description"),
    path: "/",
    locale,
    imageAlt: t("og_image_alt"),
  });
}

export default async function HomePage() {
  // La portada muestra los precios reales de la carta (clean-code-1).
  const [items, business] = await Promise.all([
    loadMenu(await getLocale()),
    getBusiness(),
  ]);
  return (
    <>
      <RestaurantJsonLd />
      <Hero foundedYear={business.foundedYear} />
      <Philosophy />
      <Specialties items={items} />
      <Categories />
      <Story />
      <CtaOrder />
    </>
  );
}
