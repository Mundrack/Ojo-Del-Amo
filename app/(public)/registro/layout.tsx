import type { Metadata } from "next";
import { getTranslations } from "next-intl/server";
import { privateMetadata } from "@/lib/seo";

/**
 * La página es de cliente y no puede exportar metadata: este layout de
 * servidor le pone su título y la deja fuera de Google (H02, docs/21).
 */
export async function generateMetadata(): Promise<Metadata> {
  const t = await getTranslations("auth.register");
  return privateMetadata(t("meta_title"));
}

export default function Layout({ children }: { children: React.ReactNode }) {
  return children;
}
