import type { Metadata } from "next";
import { getLocale, getTranslations } from "next-intl/server";
import LegalDocument from "@/components/public/LegalDocument";
import { pageMetadata } from "@/lib/seo";

export async function generateMetadata(): Promise<Metadata> {
  const [t, seo, locale] = await Promise.all([
    getTranslations("legal.privacy"),
    getTranslations("seo"),
    getLocale(),
  ]);
  return pageMetadata({
    title: t("meta_title"),
    description: t("meta_description"),
    path: "/privacidad",
    locale,
    imageAlt: seo("og_image_alt"),
  });
}

/** Aviso de privacidad (LOPDP): el texto vive en messages/*.json. */
export default function PrivacidadPage() {
  return (
    <div className="pt-28 md:pt-36 pb-24">
      <LegalDocument kind="privacy" />
    </div>
  );
}
