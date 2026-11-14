"use client";

import { useTranslations } from "next-intl";
import { Minus, Plus, User, Users } from "lucide-react";
import {
  MAX_ACCOUNT_NAME,
  MAX_ACCOUNTS,
  MIN_SPLIT_ACCOUNTS,
  resizeAccounts,
  type ReservationPlan,
} from "@/lib/guided-reservation-pure";
import { cn } from "@/lib/utils";
import GuidedField, { FIELD_CLASS } from "./GuidedField";

/**
 * Paso de las cuentas de la reserva (6.1, parte B, docs/42): una cuenta o
 * separadas; si son separadas, cuántas (de 2 a 8) y el nombre de cada una.
 * La primera se llena con el nombre del titular.
 */
export default function StepAccounts({
  plan,
  onChange,
  holder,
}: {
  plan: ReservationPlan;
  onChange: (plan: ReservationPlan) => void;
  holder: string;
}) {
  const t = useTranslations("guided.accounts");
  const count = plan.accounts.length;
  const tile = (on: boolean) =>
    cn(
      "flex min-h-20 w-full min-w-0 items-center gap-4 rounded-3xl border p-4 text-left transition active:scale-[0.99]",
      on
        ? "border-ojo-gold bg-ojo-gold/10"
        : "border-ojo-line bg-ojo-charcoal hover:border-ojo-gold/60"
    );
  const round =
    "grid h-12 w-12 place-items-center rounded-2xl bg-ojo-graphite text-ojo-cream transition active:scale-95 disabled:opacity-40";

  function split() {
    if (plan.split) return;
    const sized = resizeAccounts(plan, Math.max(count, MIN_SPLIT_ACCOUNTS));
    const accounts = sized.accounts.map((n, i) => (i === 0 && !n.trim() ? holder : n));
    onChange({ ...sized, split: true, accounts });
  }

  function rename(i: number, name: string) {
    onChange({ ...plan, accounts: plan.accounts.map((n, j) => (j === i ? name : n)) });
  }

  return (
    <div className="space-y-5">
      <div className="grid gap-3 sm:grid-cols-2">
        <button
          type="button"
          onClick={() => onChange({ ...plan, split: false, active: 0 })}
          aria-pressed={!plan.split}
          data-testid="guided-accounts-one"
          className={tile(!plan.split)}
        >
          <User className="h-7 w-7 flex-none text-ojo-gold" aria-hidden />
          <span className="min-w-0">
            <span className="block text-lg font-semibold text-ojo-cream">{t("one")}</span>
            <span className="block text-sm text-ojo-cream/70 [overflow-wrap:anywhere]">
              {t("one_hint", { name: holder || "—" })}
            </span>
          </span>
        </button>
        <button
          type="button"
          onClick={split}
          aria-pressed={plan.split}
          data-testid="guided-accounts-split"
          className={tile(plan.split)}
        >
          <Users className="h-7 w-7 flex-none text-ojo-gold" aria-hidden />
          <span className="min-w-0">
            <span className="block text-lg font-semibold text-ojo-cream">
              {t("split")}
            </span>
            <span className="block text-sm text-ojo-cream/70 [overflow-wrap:anywhere]">
              {t("split_hint")}
            </span>
          </span>
        </button>
      </div>

      {plan.split && (
        <>
          <div>
            <p className="mb-1.5 text-sm font-medium text-ojo-cream">{t("how_many")}</p>
            <div className="flex items-center justify-between rounded-2xl border border-ojo-line bg-ojo-charcoal p-2">
              <button
                type="button"
                onClick={() => onChange(resizeAccounts(plan, count - 1))}
                disabled={count <= MIN_SPLIT_ACCOUNTS}
                aria-label={t("fewer")}
                className={round}
              >
                <Minus className="h-6 w-6" aria-hidden />
              </button>
              <output
                className="font-display text-3xl tabular-nums text-ojo-cream"
                aria-live="polite"
                data-testid="guided-accounts-count"
              >
                {count}
              </output>
              <button
                type="button"
                onClick={() => onChange(resizeAccounts(plan, count + 1))}
                disabled={count >= MAX_ACCOUNTS}
                aria-label={t("more")}
                className={round}
              >
                <Plus className="h-6 w-6" aria-hidden />
              </button>
            </div>
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            {plan.accounts.map((name, i) => (
              <GuidedField key={i} label={t("name_n", { n: i + 1 })}>
                <input
                  value={name}
                  onChange={(e) => rename(i, e.target.value)}
                  maxLength={MAX_ACCOUNT_NAME}
                  placeholder={t("name_placeholder")}
                  className={FIELD_CLASS}
                  data-testid="guided-account-name"
                />
              </GuidedField>
            ))}
          </div>
        </>
      )}
    </div>
  );
}
