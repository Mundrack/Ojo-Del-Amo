import { getTranslations } from "next-intl/server";
import { AlertTriangle } from "lucide-react";

/** La base no respondió o rechazó la consulta: se dice, no se muestran ceros (C11). */
export default async function MarketingDegraded({ message }: { message?: string }) {
  const t = await getTranslations("admin.marketing");
  return (
    <p
      role="alert"
      data-testid="marketing-degraded"
      className="flex items-start gap-2 rounded-2xl border border-ojo-warn/40 bg-ojo-warn/10 px-4 py-3 text-sm text-ojo-cream"
    >
      <AlertTriangle className="mt-0.5 w-4 h-4 flex-none text-ojo-warn" aria-hidden />
      <span>{message ? t("degraded_message", { message }) : t("degraded")}</span>
    </p>
  );
}
