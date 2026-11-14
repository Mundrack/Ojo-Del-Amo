"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Calculator, Loader2, Plus } from "lucide-react";
import { toast } from "sonner";
import { cn, formatMoney, formatTime } from "@/lib/utils";
import { registerCashMovement, submitCashCount } from "@/lib/services/cash";
import { MANUAL_MOVEMENT_KINDS, signedAmount, type OpenShift } from "@/lib/cash-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const STATE_TONE = {
  ok: "",
  pending: "text-ojo-gold",
  rejected: "line-through opacity-60",
};

/**
 * El turno abierto (G05): movimientos de efectivo con motivo y el conteo
 * ciego. El esperado no se muestra; si el primer conteo no cuadra, se
 * vuelve a contar sin saber por cuánto, y al segundo se cierra.
 */
export default function ShiftView({
  shift,
  approvalThreshold,
}: {
  shift: OpenShift;
  approvalThreshold: number;
}) {
  const t = useTranslations("admin.management.cash");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const [result, setResult] = useState<string | null>(null);

  async function count(form: HTMLFormElement) {
    const counted = Number(new FormData(form).get("counted") ?? 0);
    const r = (await run(submitCashCount({ counted }))) as {
      closed?: boolean;
      open_tabs?: number;
    } | null;
    if (!r) return;
    form.reset();
    if (!r.closed) return setResult(t("count_again"));
    // Al cerrar, esta vista desaparece con el refresco: el aviso va en un toast.
    // Conteo ciego (G05b): el cajero no ve la diferencia; la ve quien revisa.
    // D93 (F-259): los pedidos sin cobrar pasan al turno siguiente; la base
    // dice cuántos (`open_tabs`).
    toast.success(
      r.open_tabs ? t("closed_blind_tabs", { count: r.open_tabs }) : t("closed_blind"),
      { duration: 10_000 }
    );
  }

  return (
    <div className="space-y-5" data-testid="open-shift-view">
      <p className="text-sm text-ojo-cream/80">
        {t("shift_summary", {
          register: `${shift.branch_name} · ${shift.register_name}`,
          time: formatTime(shift.opened_at, locale),
          float: formatMoney(shift.opening_float, locale),
          orders: shift.cash_orders,
        })}
      </p>
      {shift.movements.length > 0 && (
        <ul className="text-sm divide-y divide-ojo-line/60">
          {shift.movements.map((m) => (
            <li key={m.id} className={cn("py-2 flex gap-3", STATE_TONE[m.state])}>
              <span className="tabular-nums w-24">
                {formatMoney(signedAmount(m), locale)}
              </span>
              <span className="flex-1">
                {t(`kinds.${m.kind}`)} · {m.reason}
              </span>
              {m.state !== "ok" && (
                <span className="text-xs">{t(`states.${m.state}`)}</span>
              )}
            </li>
          ))}
        </ul>
      )}
      <form
        className="grid gap-3 sm:grid-cols-4"
        onSubmit={(ev) => {
          ev.preventDefault();
          const form = ev.currentTarget;
          const d = new FormData(form);
          void run(
            registerCashMovement({
              kind: String(d.get("kind") ?? "in"),
              amount: Number(d.get("amount") ?? 0),
              reason: String(d.get("reason") ?? ""),
            }),
            t("movement_saved")
          ).then((r) => r && form.reset());
        }}
      >
        <select name="kind" aria-label={t("kind")} className={FIELD}>
          {MANUAL_MOVEMENT_KINDS.map((k) => (
            <option key={k} value={k}>
              {t(`kinds.${k}`)}
            </option>
          ))}
        </select>
        <input
          name="amount"
          type="number"
          min={0.01}
          step="0.01"
          required
          placeholder={t("amount")}
          aria-label={t("amount")}
          className={FIELD}
        />
        <input
          name="reason"
          required
          minLength={3}
          maxLength={200}
          placeholder={t("reason")}
          aria-label={t("reason")}
          className={FIELD}
        />
        <button
          type="submit"
          disabled={busy}
          className="inline-flex items-center justify-center gap-2 h-10 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
        >
          <Plus className="w-3.5 h-3.5" /> {t("add_movement")}
        </button>
        <p className="sm:col-span-4 text-xs text-ojo-cream/65">
          {t("approval_hint", { amount: formatMoney(approvalThreshold, locale) })}
        </p>
      </form>
      <form
        className="grid gap-3 sm:grid-cols-3 border-t border-ojo-line/60 pt-4"
        data-testid="blind-count"
        onSubmit={(ev) => {
          ev.preventDefault();
          void count(ev.currentTarget);
        }}
      >
        <p className="sm:col-span-3 text-xs text-ojo-cream/70">{t("count_hint")}</p>
        {/* D93 (F-259): ya no impiden contar; el aviso dice que pasan al turno siguiente. */}
        {shift.open_tabs > 0 && (
          <p className="sm:col-span-3 text-xs text-ojo-gold" data-testid="open-tabs-note">
            {t("open_tabs", { count: shift.open_tabs })}
          </p>
        )}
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
        <button
          type="submit"
          disabled={busy}
          className="sm:col-span-2 inline-flex items-center justify-center gap-2 h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
        >
          {busy ? (
            <Loader2 className="w-4 h-4 animate-spin" />
          ) : (
            <Calculator className="w-4 h-4" />
          )}
          {t(shift.attempts > 0 ? "count_second" : "count")}
        </button>
        {result && (
          <p
            className="sm:col-span-3 text-sm text-ojo-gold"
            role="status"
            data-testid="count-result"
          >
            {result}
          </p>
        )}
      </form>
    </div>
  );
}
