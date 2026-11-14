"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { AlertTriangle } from "lucide-react";
import { cn, formatDate, formatMoney } from "@/lib/utils";
import { reviewCashAlert } from "@/lib/services/cash";
import type { CashAlert } from "@/lib/cash-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { usePersonText } from "@/components/admin/cash/use-person-text";

const FIELD =
  "h-9 min-w-0 flex-1 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Las alertas de caja (G05b): una persona llegó a N anulaciones en efectivo
 * o a N cierres con faltante en D días. Quien ve las finanzas la revisa con
 * una nota; nadie revisa la suya, salvo el dueño (lo decide la base).
 */
export default function CashAlertsPanel({ alerts }: { alerts: CashAlert[] }) {
  const t = useTranslations("admin.management.cash");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const [open, setOpen] = useState<string | null>(null);
  const pending = alerts.filter((a) => !a.reviewed_at).length;
  // Revisión visual del 3-nov: la persona de la alerta puede no tener ya cuenta.
  const personText = usePersonText();

  return (
    <section
      className={cn(
        "card-elevated rounded-3xl p-5 md:p-6 space-y-3",
        pending > 0 && "border border-ojo-ember/60"
      )}
      data-testid="cash-alerts"
    >
      <h2 className="font-display text-xl text-ojo-cream flex items-center gap-2">
        {pending > 0 && <AlertTriangle className="w-5 h-5 text-ojo-ember" />}
        {t("alerts_title")}
      </h2>
      <p className="text-xs text-ojo-cream/70">{t("alerts_hint")}</p>
      {alerts.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("alerts_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {alerts.map((a) => (
            <li key={a.id} className="py-3 space-y-2" data-alert={a.kind}>
              <p className={a.reviewed_at ? "text-ojo-cream/70" : "text-ojo-ember"}>
                {t(`alert_${a.kind}`, {
                  person: personText(a),
                  events: a.events,
                  days: a.window_days,
                  amount: formatMoney(a.amount, locale),
                })}
                <span className="block text-xs text-ojo-cream/65">
                  {a.last_at && t("alert_last", { date: formatDate(a.last_at, locale) })}
                  {a.reviewed_at &&
                    ` · ${t("alert_reviewed", { date: formatDate(a.reviewed_at, locale) })}`}
                  {a.review_note && ` · ${a.review_note}`}
                </span>
              </p>
              {!a.reviewed_at &&
                (open === a.id ? (
                  <form
                    className="flex flex-wrap gap-2"
                    onSubmit={(ev) => {
                      ev.preventDefault();
                      const note = String(
                        new FormData(ev.currentTarget).get("note") ?? ""
                      );
                      void run(
                        reviewCashAlert({ alert_id: a.id, note }),
                        t("alert_saved")
                      ).then((r) => r && setOpen(null));
                    }}
                  >
                    <input
                      name="note"
                      required
                      minLength={3}
                      maxLength={500}
                      placeholder={t("alert_note")}
                      aria-label={t("alert_note")}
                      className={FIELD}
                    />
                    <button
                      type="submit"
                      disabled={busy}
                      className="rounded-full border border-ojo-gold/50 px-3 py-1.5 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
                    >
                      {t("alert_review")}
                    </button>
                  </form>
                ) : (
                  <button
                    type="button"
                    onClick={() => setOpen(a.id)}
                    className="text-xs text-ojo-gold hover:underline"
                  >
                    {t("alert_review")}
                  </button>
                ))}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
