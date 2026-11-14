"use client";

import { useTranslations } from "next-intl";
import { ShieldCheck } from "lucide-react";
import { acceptConfidentiality } from "@/lib/services/rrhh";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

/**
 * Lo que RRHH muestra cuando no puede dar los datos: el módulo apagado, sin
 * permiso o, para el personal, el acuerdo de confidencialidad sin aceptar
 * (LOPDP art. 47.10). Aceptarlo deja huella y abre la pantalla.
 */
export default function RrhhNotice({
  error,
  message,
}: {
  error: string;
  /** El mensaje del servidor (por ejemplo «Esa nómina no existe»): se muestra tal cual. */
  message?: string | null;
}) {
  const t = useTranslations("admin.hr");
  const { busy, run } = useRpcRunner();
  if (error !== "confidentiality_required") {
    const known = error === "module_disabled" || error === "forbidden";
    return (
      <p className="rounded-2xl border border-ojo-line/70 p-4 text-sm text-ojo-cream/70">
        {known ? t(`errors.${error}`) : (message ?? t("errors.other"))}
      </p>
    );
  }
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4 max-w-2xl"
      data-testid="confidentiality"
    >
      <h2 className="font-display text-xl text-ojo-cream flex items-center gap-2">
        <ShieldCheck className="w-5 h-5 text-ojo-gold" /> {t("confidentiality.title")}
      </h2>
      <p className="text-sm text-ojo-cream/80">{t("confidentiality.p1")}</p>
      <p className="text-sm text-ojo-cream/80">{t("confidentiality.p2")}</p>
      <p className="text-sm text-ojo-cream/80">{t("confidentiality.p3")}</p>
      <button
        type="button"
        disabled={busy}
        onClick={() => void run(acceptConfidentiality(), t("confidentiality.accepted"))}
        className="h-10 rounded-full bg-ojo-gold px-5 text-sm font-medium text-ojo-black hover:bg-ojo-gold-soft disabled:opacity-50"
      >
        {t("confidentiality.accept")}
      </button>
    </section>
  );
}
