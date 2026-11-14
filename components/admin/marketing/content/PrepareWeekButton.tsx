"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, Sparkles } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { prepareWeekNow, type WeekRunResult } from "@/lib/services/content";
import { useConfirm } from "@/lib/use-confirm";

/**
 * «Preparar la semana ahora» (H23b): el dueño adelanta el lote que corre
 * solo los lunes. Si la semana ya está lista, se vuelve a preparar solo con
 * confirmación (se reemplazan las propuestas sin decidir y se gasta otra
 * vez). La respuesta y los mensajes vienen de la Edge Function `ai-weekly`.
 */
export default function PrepareWeekButton({ hasWeek }: { hasWeek: boolean }) {
  const t = useTranslations("admin.content");
  const router = useRouter();
  const ask = useConfirm();
  const [busy, setBusy] = useState(false);

  function report(r: WeekRunResult) {
    if (r.skipped) return toast.message(t("prepare_skipped"));
    if (r.status === "fallido") toast.error(t("prepare_failed", { note: r.note ?? "" }));
    // F-03: sin publicaciones no es un fallo.
    else if (r.status === "sin_datos") toast.message(t("prepare_no_data"));
    else
      toast.success(
        t("prepared", { proposals: r.proposals ?? 0, purchases: r.purchases ?? 0 })
      );
    if (r.mail) {
      if (r.mail.sent > 0) toast.message(t("mail_sent"));
      else toast.error(t("mail_failed", { reason: r.mail.reason ?? "" }));
    }
  }

  async function prepare() {
    if (
      hasWeek &&
      !(await ask({ message: t("prepare_confirm"), okLabel: t("prepare_again") }))
    )
      return;
    setBusy(true);
    const { result, error } = await prepareWeekNow(hasWeek);
    setBusy(false);
    // Un pedido que falla pudo gastar (el resumen pagado que no se guardó):
    // la línea del gasto de la semana se vuelve a leer igual.
    if (error || !result?.ok) router.refresh();
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) {
      toast.error(result?.message ?? t("failed"));
      if (result?.error === "no_key") toast.message(t("no_key_hint"));
      return;
    }
    report(result);
    if (result.week_start)
      router.push(`/admin/marketing/contenido?semana=${result.week_start}`);
    router.refresh();
  }

  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="text-xs text-ojo-cream/70">{t("auto_hint")}</p>
      <button
        type="button"
        onClick={() => void prepare()}
        disabled={busy}
        className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/60 px-4 py-2 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
        data-testid="prepare-week"
      >
        {busy ? (
          <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
        ) : (
          <Sparkles className="w-4 h-4" aria-hidden />
        )}
        {hasWeek ? t("prepare_again") : t("prepare")}
      </button>
    </div>
  );
}
