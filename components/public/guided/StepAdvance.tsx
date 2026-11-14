"use client";

import { useTranslations } from "next-intl";
import { ShieldCheck } from "lucide-react";
import { advanceAmount, type AdvancePlan } from "@/lib/guided-reservation-pure";
import { useMoney } from "@/lib/i18n/use-format";
import { cn } from "@/lib/utils";

const PLANS: readonly AdvancePlan[] = ["total", "mitad"];

/**
 * El anticipo de la reserva (6.1, parte B, docs/42): paga solo el titular, en
 * un solo pago, todo o la mitad de lo pedido, por transferencia. Lo pagado
 * queda en cada plato; en el local cada cuenta paga lo que le falta. El monto
 * de verdad lo fija `create_reservation`.
 */
export default function StepAdvance({
  advance,
  onChange,
  total,
  holder,
  split,
}: {
  advance: AdvancePlan;
  onChange: (advance: AdvancePlan) => void;
  total: number;
  holder: string;
  split: boolean;
}) {
  const t = useTranslations("guided.advance");
  const money = useMoney();
  return (
    <div className="space-y-5">
      <p className="text-base text-ojo-cream/80 [overflow-wrap:anywhere]">
        {t("sum", { total: money(total), name: holder || "—" })}
      </p>
      <div className="grid gap-3 sm:grid-cols-2">
        {PLANS.map((plan) => (
          <button
            key={plan}
            type="button"
            onClick={() => onChange(plan)}
            aria-pressed={advance === plan}
            data-testid={`guided-advance-${plan}`}
            className={cn(
              "flex min-h-20 w-full min-w-0 flex-col justify-center rounded-3xl border p-4 text-left transition active:scale-[0.99]",
              advance === plan
                ? "border-ojo-gold bg-ojo-gold/10"
                : "border-ojo-line bg-ojo-charcoal hover:border-ojo-gold/60"
            )}
          >
            <span className="block text-lg font-semibold text-ojo-cream">
              {t(plan === "total" ? "total" : "half")}
            </span>
            <span className="mt-0.5 block text-sm text-ojo-cream/70 [overflow-wrap:anywhere]">
              {t(plan === "total" ? "total_hint" : "half_hint", {
                amount: money(advanceAmount(total, plan)),
              })}
            </span>
          </button>
        ))}
      </div>
      <p className="flex items-start gap-2 text-sm text-ojo-cream/80">
        <ShieldCheck className="mt-0.5 h-4 w-4 flex-none text-ojo-ok" aria-hidden />
        <span>{t("method")}</span>
      </p>
      <p className="text-sm text-ojo-cream/70">{t("on_site")}</p>
      <p className="rounded-2xl border border-ojo-line p-4 text-sm text-ojo-cream/75">
        {t(split ? "where_split" : "where_one")}
      </p>
    </div>
  );
}
