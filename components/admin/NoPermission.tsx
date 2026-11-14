import { getTranslations } from "next-intl/server";
import { Lock } from "lucide-react";

/** Pantalla de «sin permiso» del panel (G03): la base igual negaría los datos. */
export default async function NoPermission() {
  const t = await getTranslations("admin.no_permission");
  return (
    <div
      className="card-elevated rounded-3xl p-10 text-center max-w-lg mx-auto"
      data-testid="no-permission"
    >
      <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
        <Lock className="w-6 h-6" aria-hidden />
      </div>
      <h1 className="mt-5 font-display text-2xl text-ojo-cream">{t("title")}</h1>
      <p className="mt-3 text-sm text-ojo-cream/70">{t("body")}</p>
    </div>
  );
}
