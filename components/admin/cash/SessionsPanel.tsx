"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { cn, formatDate, formatMoney } from "@/lib/utils";
import { closeCashSession, reviewCashSession } from "@/lib/services/cash";
import type { CashSessionRow } from "@/lib/cash-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { usePersonText } from "@/components/admin/cash/use-person-text";

const FIELD =
  "w-full h-9 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Turnos de los últimos 60 días (G05). Quien ve las finanzas revisa las
 * diferencias (las que pasan el umbral, obligatorio); quien supervisa la
 * caja puede cerrar a la fuerza un turno ajeno que quedó abierto, con
 * confirmación (G02b); revisar no pregunta.
 */
export default function SessionsPanel({ sessions }: { sessions: CashSessionRow[] }) {
  const t = useTranslations("admin.management.cash");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [open, setOpen] = useState<string | null>(null);
  // Revisión visual del 3-nov: la cuenta que abrió el turno ya no existe.
  const personText = usePersonText();

  async function submit(s: CashSessionRow, d: FormData) {
    const note = String(d.get("note") ?? "");
    const forcing = s.status === "open";
    if (
      forcing &&
      !(await ask({
        message: t("confirm_force_close"),
        danger: true,
        okLabel: t("force_close"),
      }))
    )
      return;
    const action = forcing
      ? closeCashSession({
          session_id: s.id,
          counted: Number(d.get("counted") ?? 0),
          note,
        })
      : reviewCashSession({ session_id: s.id, note });
    const r = await run(action, forcing ? undefined : t("review_saved"));
    if (!r) return;
    setOpen(null);
    // D93 (F-259): el cierre forzado dice cuántos pedidos sin cobrar pasan al
    // turno siguiente (`open_tabs`, de la base).
    if (forcing) {
      const tabs = (r as { open_tabs?: number }).open_tabs ?? 0;
      toast.success(tabs ? t("force_closed_tabs", { count: tabs }) : t("force_closed"));
    }
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="cash-sessions"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("sessions_title")}</h2>
      {sessions.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("sessions_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {sessions.map((s) => {
            const pending = s.needs_review && !s.reviewed_at;
            return (
              <li key={s.id} className="py-3 space-y-2" data-session={s.id}>
                <div className="flex flex-wrap items-start gap-3">
                  <div className="flex-1 min-w-0 text-ojo-cream/85">
                    {s.branch_name} · {s.register_name} ·{" "}
                    {personText({ person: s.opened_by })}
                    <span className="block text-xs text-ojo-cream/65">
                      {formatDate(s.opened_at, locale)}
                      {s.forced && ` · ${t("forced")}`}
                      {s.float_gap
                        ? ` · ${t("float_gap_note", { amount: formatMoney(s.float_gap, locale) })}`
                        : ""}
                    </span>
                  </div>
                  {s.status === "open" ? (
                    <span className="text-xs text-ojo-gold">{t("status_open")}</span>
                  ) : (
                    s.difference !== null && (
                      <span
                        className={cn(
                          "tabular-nums text-right text-xs",
                          pending ? "text-ojo-ember" : "text-ojo-cream/70"
                        )}
                      >
                        {t("result", {
                          expected: formatMoney(s.expected_cash, locale),
                          counted: formatMoney(s.counted_cash, locale),
                          difference: formatMoney(s.difference, locale),
                        })}
                        <span className="block">
                          {s.reviewed_at
                            ? t("reviewed")
                            : pending
                              ? t("needs_review")
                              : ""}
                        </span>
                      </span>
                    )
                  )}
                  {((s.status === "open" && !s.mine) || pending) && (
                    <button
                      type="button"
                      onClick={() => setOpen(open === s.id ? null : s.id)}
                      className="rounded-full border border-ojo-line px-3 py-1 text-xs text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
                    >
                      {s.status === "open" ? t("force_close") : t("review")}
                    </button>
                  )}
                </div>
                {open === s.id && (
                  <form
                    className="grid gap-2 sm:grid-cols-4"
                    onSubmit={(ev) => {
                      ev.preventDefault();
                      void submit(s, new FormData(ev.currentTarget));
                    }}
                  >
                    {s.status === "open" && (
                      <input
                        name="counted"
                        type="number"
                        min={0}
                        step="0.01"
                        required
                        placeholder={t("counted")}
                        aria-label={t("counted")}
                        className={FIELD}
                      />
                    )}
                    <input
                      name="note"
                      required
                      minLength={3}
                      maxLength={500}
                      placeholder={t("note")}
                      aria-label={t("note")}
                      className={cn(
                        FIELD,
                        s.status === "open" ? "sm:col-span-2" : "sm:col-span-3"
                      )}
                    />
                    <button
                      type="submit"
                      disabled={busy}
                      className="h-9 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
                    >
                      {t("save")}
                    </button>
                  </form>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
