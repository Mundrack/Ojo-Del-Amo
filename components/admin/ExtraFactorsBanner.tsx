import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { AlertTriangle } from "lucide-react";

/** Dónde se ven y se quitan las apps (MfaEnrollCard). */
const SECURITY_HREF = "/admin/configuracion/seguridad";

/**
 * Aviso en todas las pantallas del panel cuando la cuenta tiene más de una
 * app autenticadora verificada (revisión de 2.5). El panel registra una
 * sola; una segunda es lo que haría un intruso con una sesión robada para
 * dejarla envejecer las 24 horas que pide la reautenticación fuerte y, al
 * quitar la del dueño, usarla. Así no pasa en silencio. Componente de
 * servidor: el layout le pasa cuántas hay.
 */
export default async function ExtraFactorsBanner({ count }: { count: number }) {
  if (count <= 1) return null;
  const t = await getTranslations("admin.mfa_extra");
  return (
    <p
      role="alert"
      data-testid="mfa-extra-banner"
      className="mb-6 flex flex-wrap items-center gap-2 rounded-2xl border border-ojo-warn/50 p-3 text-sm text-ojo-warn print:hidden"
    >
      <AlertTriangle className="w-4 h-4 flex-none" aria-hidden />
      <span className="flex-1 min-w-0">{t("banner", { count })}</span>
      <Link href={SECURITY_HREF} className="underline hover:text-ojo-gold">
        {t("go")}
      </Link>
    </p>
  );
}
