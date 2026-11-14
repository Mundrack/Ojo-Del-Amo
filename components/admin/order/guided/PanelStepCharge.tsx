"use client";

import { useLocale, useTranslations } from "next-intl";
import { ArrowLeftRight, Banknote, CreditCard } from "lucide-react";
import type { PanelOrderState } from "@/lib/order-flow/use-panel-order";
import {
  staffAdvanceAmount,
  staffAdvanceOf,
  type StaffAdvance,
  type StaffMethod,
} from "@/lib/panel-order-pure";
import { cn, formatMoney } from "@/lib/utils";

const METHODS: { key: StaffMethod; Icon: React.ComponentType<{ className?: string }> }[] =
  [
    { key: "efectivo", Icon: Banknote },
    { key: "tarjeta", Icon: CreditCard },
    { key: "transferencia", Icon: ArrowLeftRight },
  ];
const ADVANCES: readonly StaffAdvance[] = ["total", "mitad", "ninguno"];

const tile = (on: boolean) =>
  cn(
    "flex min-h-14 w-full min-w-0 items-center gap-3 rounded-2xl border p-3 text-left text-sm transition active:scale-[0.99]",
    on
      ? "border-ojo-gold bg-ojo-gold/10 text-ojo-cream"
      : "border-ojo-line bg-ojo-charcoal text-ojo-cream/80 hover:border-ojo-gold/60"
  );

/** Las tres formas de pago del local, como fichas. */
function MethodTiles({
  value,
  onChange,
}: {
  value: StaffMethod | null;
  onChange: (m: StaffMethod) => void;
}) {
  const t = useTranslations("admin.guided_order");
  return (
    <div className="grid grid-cols-3 gap-2">
      {METHODS.map(({ key, Icon }) => (
        <button
          key={key}
          type="button"
          onClick={() => onChange(key)}
          aria-pressed={value === key}
          className={cn(tile(value === key), "flex-col justify-center text-center")}
          data-testid={`panel-order-method-${key}`}
        >
          <Icon className="h-5 w-5 flex-none text-ojo-gold" aria-hidden />
          <span className="[overflow-wrap:anywhere]">{t(`methods.${key}`)}</span>
        </button>
      ))}
    </div>
  );
}

/**
 * El cobro de «Nueva orden» (6.1, parte C). Una orden: con qué pagará (si se
 * guarda sin cobrar, va a la cocina y se cobra después) o se cobra ahora con
 * el cuadro «Cobrar» (los botones van abajo). Una reserva por teléfono: el
 * anticipo (todo, la mitad o todavía nada), si ya se pagó y cómo; la base lo
 * calcula y lo registra en «Pagos de la reserva».
 */
export default function PanelStepCharge({ g }: { g: PanelOrderState }) {
  const t = useTranslations("admin.guided_order");
  const locale = useLocale();
  const { details, set } = g.order;
  if (g.orderType !== "reserva") {
    const method = details.payment === "tarjeta_en_linea" ? "tarjeta" : details.payment;
    return (
      <div className="space-y-4">
        <p className="text-sm font-medium text-ojo-cream">{t("will_pay")}</p>
        <MethodTiles value={method} onChange={(m) => set("payment", m)} />
        <p className="text-sm text-ojo-cream/70">{t("charge_hint")}</p>
      </div>
    );
  }
  const advance = staffAdvanceOf(g.advance, g.lines);
  const choices = g.lines.length === 0 ? (["ninguno"] as const) : ADVANCES;
  return (
    <div className="space-y-5">
      <p className="text-sm font-medium text-ojo-cream">{t("advance_title")}</p>
      <div className="grid gap-2 sm:grid-cols-3">
        {choices.map((a) => (
          <button
            key={a}
            type="button"
            onClick={() => g.setAdvance(a)}
            aria-pressed={advance === a}
            className={cn(tile(advance === a), "flex-col items-start justify-center")}
            data-testid={`panel-order-advance-${a}`}
          >
            <span className="font-semibold [overflow-wrap:anywhere]">
              {t(`advance.${a}`)}
            </span>
            {a !== "ninguno" && (
              <span className="text-xs tabular-nums text-ojo-cream/70">
                {t("advance_amount", {
                  amount: formatMoney(staffAdvanceAmount(g.total, a), locale),
                })}
              </span>
            )}
          </button>
        ))}
      </div>
      {advance !== "ninguno" && (
        <>
          <p className="text-sm font-medium text-ojo-cream">{t("paid_now")}</p>
          <div className="grid gap-2 sm:grid-cols-2">
            {[true, false].map((paid) => (
              <button
                key={String(paid)}
                type="button"
                onClick={() => g.setPayment((p) => ({ ...p, paidNow: paid }))}
                aria-pressed={g.payment.paidNow === paid}
                className={tile(g.payment.paidNow === paid)}
                data-testid={`panel-order-paid-${paid ? "yes" : "no"}`}
              >
                {t(paid ? "paid_now_yes" : "paid_now_no")}
              </button>
            ))}
          </div>
          {g.payment.paidNow && (
            <MethodTiles
              value={g.payment.method}
              onChange={(m) => g.setPayment((p) => ({ ...p, method: m }))}
            />
          )}
        </>
      )}
      <p className="text-sm text-ojo-cream/70">{t("reservation_hint")}</p>
    </div>
  );
}
