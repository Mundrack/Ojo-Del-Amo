import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { Compass } from "lucide-react";

/**
 * 404 del panel (DR38, H06d): una ruta de /admin que no existe se queda
 * dentro del panel, con el menú lateral, y ofrece volver al inicio del panel.
 * La dispara el catch-all `[...rest]/page.tsx` con `notFound()`.
 */
export default async function PanelNotFound() {
  const t = await getTranslations("admin.not_found");
  return (
    <div className="card-elevated rounded-3xl p-10 text-center max-w-lg mx-auto">
      <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
        <Compass className="w-6 h-6" aria-hidden />
      </div>
      <p className="mt-5 text-xs tracking-[0.4em] uppercase text-ojo-gold">
        {t("kicker")}
      </p>
      <h1 className="mt-3 font-display text-3xl text-ojo-cream">{t("title")}</h1>
      <p className="mt-3 text-sm text-ojo-cream/70">{t("text")}</p>
      <Link
        href="/admin"
        className="mt-6 inline-flex rounded-full bg-ojo-gold text-ojo-black px-6 py-3 font-medium hover:bg-ojo-gold-soft"
      >
        {t("cta_home")}
      </Link>
    </div>
  );
}
