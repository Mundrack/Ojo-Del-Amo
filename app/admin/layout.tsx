import type { Metadata } from "next";
import { NextIntlClientProvider } from "next-intl";
import { getLocale, getMessages, getTranslations } from "next-intl/server";
import { BRAND } from "@/lib/brand";

/**
 * Metadata propia del panel (H02): no hereda el título ni la descripción de la
 * portada y, desde B7.6, sale en el idioma del panel. El `noindex` es una capa
 * extra: la cabecera `X-Robots-Tag` de next.config.ts ya lo deja fuera de
 * Google, y lo que lo protege de verdad es la sesión de admin.
 */
export async function generateMetadata(): Promise<Metadata> {
  const t = await getTranslations("admin.meta");
  const title = t("title", { brand: BRAND.name });
  return {
    title,
    description: t("description", { brand: BRAND.name }),
    robots: { index: false, follow: false },
    openGraph: { title },
  };
}

/**
 * H33 (mensajes por página): el layout raíz manda al navegador los textos sin
 * los del panel; aquí el panel los recibe enteros (el proveedor de adentro
 * reemplaza al de afuera, también al entrar al panel desde la web).
 */
export default async function AdminLayout({ children }: { children: React.ReactNode }) {
  const [locale, messages] = await Promise.all([getLocale(), getMessages()]);
  return (
    <NextIntlClientProvider locale={locale} messages={messages}>
      {children}
    </NextIntlClientProvider>
  );
}
