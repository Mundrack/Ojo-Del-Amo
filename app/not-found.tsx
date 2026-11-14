import Link from "next/link";
import { getTranslations } from "next-intl/server";

/**
 * Página 404 en el idioma del visitante (H02). Antes salía la de Next.js, en
 * inglés. Next ya le agrega `noindex`; los enlaces devuelven al inicio y a la
 * carta, con los mismos estilos de botón de la web.
 */
export default async function NotFound() {
  const t = await getTranslations("not_found");
  return (
    <main className="relative z-[2] min-h-screen grid place-items-center px-5 py-24 text-center">
      <div className="max-w-xl">
        <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
        <h1 className="mt-6 font-display text-4xl md:text-6xl text-ojo-cream leading-[1.05]">
          {t("title")}
        </h1>
        <p className="mt-6 text-lg text-ojo-cream/70">{t("text")}</p>
        <div className="mt-10 flex flex-wrap justify-center gap-4">
          <Link
            href="/"
            className="inline-flex items-center rounded-full bg-ojo-gold text-ojo-black px-8 py-4 font-medium hover:bg-ojo-gold-soft transition-all"
          >
            {t("cta_home")}
          </Link>
          <Link
            href="/menu"
            className="inline-flex items-center rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream px-8 py-4 transition-all hover:bg-ojo-gold/5"
          >
            {t("cta_menu")}
          </Link>
        </div>
      </div>
    </main>
  );
}
