"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, ShieldCheck, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { formatDate } from "@/lib/utils";
import { useConfirm } from "@/lib/use-confirm";
import type { QueuedReceipt } from "@/lib/retention-pure";
import { deleteQueuedReceipts, runRetentionNow } from "@/lib/services/retention";

/**
 * Acciones de la política de conservación (docs/02 · Conservación). Supabase
 * no deja borrar objetos de Storage desde SQL, así que la cola la procesa el
 * admin desde aquí con la API; la anonimización la hace `anonymize_old_orders`.
 * Las dos acciones piden confirmación con el cuadro del panel (G02b). Desde
 * B7.6 todos sus textos están en messages (`admin.data`).
 */
/** Cuántos comprobantes de la cola se listan antes de «y N más». */
const LISTED = 20;
export default function DataRetentionPanel({
  queue,
  eligibleContact,
  contactDays,
  billingYears,
}: {
  queue: QueuedReceipt[];
  eligibleContact: number;
  /** Plazos vigentes, leídos de app_settings (Configuración → Datos, H07). */
  contactDays: number;
  billingYears: number;
}) {
  const t = useTranslations("admin.data");
  // D110: el motivo con su texto («descartado por el cliente», no «orphan»).
  const receiptReason = (reason: string) =>
    t.has(`receipt_reasons.${reason}`) ? t(`receipt_reasons.${reason}`) : reason;
  const locale = useLocale();
  const ask = useConfirm();
  const router = useRouter();
  const [busy, setBusy] = useState<"receipts" | "retention" | null>(null);

  async function deleteReceipts() {
    if (queue.length === 0) return;
    const message = t("receipts_confirm", { n: queue.length });
    if (!(await ask({ message, danger: true }))) return;
    setBusy("receipts");
    const { removed, failedAt, error } = await deleteQueuedReceipts(queue);
    setBusy(null);
    if (failedAt === "storage") {
      return toast.error(friendlyError(error, t("receipts_failed")));
    }
    if (failedAt === "queue") return toast.error(friendlyError(error));
    toast.success(t("receipts_removed", { count: removed }));
    router.refresh();
  }

  async function runRetention() {
    const confirmed = await ask({
      message: t("retention_confirm", { contactDays, billingYears }),
      danger: true,
      okLabel: t("retention_ok"),
    });
    if (!confirmed) return;
    setBusy("retention");
    // Sin argumentos: los plazos los decide la base (app_settings), no el navegador.
    const { result, error } = await runRetentionNow();
    setBusy(null);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) return toast.error(result?.message ?? t("retention_failed"));
    toast.success(
      t("retention_done", {
        contact: result.contact_anonymized ?? 0,
        reservations: result.reservations_anonymized ?? 0,
        billing: result.billing_anonymized ?? 0,
        receipts: result.receipts_queued ?? 0,
      })
    );
    router.refresh();
  }

  return (
    // min-w-0 en cada tarjeta y la ruta partida (break-all): una ruta larga sin
    // espacios no estira la columna más allá de la pantalla del celular.
    <div className="grid gap-4 md:grid-cols-2">
      <section className="card-elevated rounded-3xl p-5 md:p-6 min-w-0">
        <h2 className="font-display text-xl text-ojo-cream">{t("receipts_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("receipts_hint")}</p>
        <p className="mt-4 font-display text-3xl gradient-text-gold">{queue.length}</p>
        {queue.length > 0 && (
          <ul className="mt-3 max-h-40 overflow-y-auto text-[11px] text-ojo-cream/70 space-y-1">
            {queue.slice(0, LISTED).map((q) => (
              <li key={q.id} className="break-all">
                {q.path} · {receiptReason(q.reason)} ·{" "}
                {formatDate(q.requested_at, locale)}
              </li>
            ))}
            {queue.length > LISTED && (
              <li>{t("receipts_more", { count: queue.length - LISTED })}</li>
            )}
          </ul>
        )}
        <button
          onClick={deleteReceipts}
          disabled={busy !== null || queue.length === 0}
          className="mt-4 inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium disabled:opacity-50"
        >
          {busy === "receipts" ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Trash2 className="w-4 h-4" />
          )}
          {t("receipts_delete")}
        </button>
      </section>

      <section className="card-elevated rounded-3xl p-5 md:p-6 min-w-0">
        <h2 className="font-display text-xl text-ojo-cream">{t("policy_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">
          {t("policy_hint", { contactDays, billingYears })}
        </p>
        <p className="mt-4 font-display text-3xl gradient-text-gold">{eligibleContact}</p>
        <p className="text-xs text-ojo-cream/70">{t("policy_eligible")}</p>
        <button
          onClick={runRetention}
          disabled={busy !== null}
          className="mt-4 inline-flex items-center gap-2 rounded-full border border-ojo-line hover:border-ojo-gold px-5 py-2.5 text-sm text-ojo-cream/85 disabled:opacity-50"
        >
          {busy === "retention" ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <ShieldCheck className="w-4 h-4" />
          )}
          {t("policy_apply")}
        </button>
      </section>
    </div>
  );
}
