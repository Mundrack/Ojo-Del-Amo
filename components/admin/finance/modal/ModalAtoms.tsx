"use client";

import { useLocale, useTranslations } from "next-intl";
import {
  ArrowLeftRight,
  Banknote,
  Calendar,
  CreditCard,
  ShoppingBag,
  Store,
  Truck,
  type LucideIcon,
} from "lucide-react";
import { cn, formatMoney } from "@/lib/utils";
import type { ExpenseShare, GroupBy } from "@/lib/finance-modal-pure";

/** Piezas compartidas por los dos modales de Finanzas (H31a). */
const TYPE_ICON: Partial<Record<string, LucideIcon>> = {
  restaurante: Store,
  para_llevar: ShoppingBag,
  domicilio: Truck,
  reserva: Calendar,
};
const PAY_ICON: Partial<Record<string, LucideIcon>> = {
  efectivo: Banknote,
  tarjeta: CreditCard,
  transferencia: ArrowLeftRight,
};

type EnumGroup = "type" | "payment" | "payment_status" | "status" | "frequency" | "per";

/** Nombre traducido de un valor de la base (tipo, pago, estado…); si falta, el valor crudo. */
export function useEnumLabel(): (group: EnumGroup, value: string) => string {
  const t = useTranslations("admin.finance.modal");
  return (group, value) => {
    const key = `${group}.${value}`;
    return t.has(key) ? t(key) : value;
  };
}

export function GroupIcon({ by, value }: { by: GroupBy; value: string }) {
  const Icon = (by === "type" ? TYPE_ICON[value] : PAY_ICON[value]) ?? Banknote;
  return <Icon className="w-4 h-4 text-ojo-gold flex-none" aria-hidden />;
}

export function Metric({
  label,
  value,
  tone,
  active,
}: {
  label: string;
  value: number;
  tone: "pos" | "neg";
  active?: boolean;
}) {
  const locale = useLocale();
  return (
    <div
      className={cn(
        "rounded-2xl border p-3",
        active ? "border-ojo-gold bg-ojo-gold/5" : "border-ojo-line"
      )}
    >
      <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">{label}</p>
      <p
        className={cn(
          "mt-1 font-display text-xl tabular-nums",
          tone === "pos" ? "gradient-text-gold" : "text-ojo-ember"
        )}
      >
        {formatMoney(value, locale)}
      </p>
    </div>
  );
}

const GROUPS: GroupBy[] = ["type", "payment"];

/** «Por tipo» / «Por pago»: cambia cómo se agrupan los pedidos. */
export function GroupChips({
  value,
  onChange,
}: {
  value: GroupBy;
  onChange: (next: GroupBy) => void;
}) {
  const t = useTranslations("admin.finance.modal");
  return (
    <div role="group" aria-label={t("group_by")} className="flex gap-1 flex-none">
      {GROUPS.map((by) => (
        <button
          key={by}
          type="button"
          aria-pressed={value === by}
          onClick={() => onChange(by)}
          className={cn(
            "px-3 py-1.5 rounded-full text-[11px] border transition-all",
            value === by
              ? "bg-ojo-gold text-ojo-black border-ojo-gold"
              : "border-ojo-line text-ojo-cream/70 hover:border-ojo-gold"
          )}
        >
          {by === "type" ? t("by_type") : t("by_payment")}
        </button>
      ))}
    </div>
  );
}

/** Cabecera de una caja de gastos: nombre y total. */
export function BoxHeader({ label, amount }: { label: string; amount: number }) {
  const locale = useLocale();
  return (
    <div className="p-3 flex items-center justify-between bg-ojo-graphite/40">
      <span className="text-sm text-ojo-cream">{label}</span>
      <span className="font-display text-base text-ojo-cream tabular-nums">
        {formatMoney(amount, locale)}
      </span>
    </div>
  );
}

/** Gastos recurrentes con su regla (día de pago fijo o prorrateo) y lo que suman. */
export function RecurringList({
  items,
  empty,
}: {
  items: ExpenseShare[];
  empty: string;
}) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  const label = useEnumLabel();
  if (items.length === 0) return <p className="p-3 text-xs text-ojo-cream/65">{empty}</p>;
  return (
    <ul className="divide-y divide-ojo-line/50">
      {items.map(({ expense: e, amount }) => {
        const frequency = label("frequency", e.frequency);
        const rule =
          e.frequency === "unico"
            ? frequency
            : e.bill_day != null
              ? t("bill_day", { frequency, day: e.bill_day })
              : t("prorated", {
                  frequency,
                  amount: formatMoney(e.amount, locale),
                  per: label("per", e.frequency),
                });
        return (
          <li
            key={e.id}
            className="px-3 py-2 flex items-start justify-between text-xs gap-3"
          >
            <div className="min-w-0 flex-1">
              <p className="text-ojo-cream truncate">{e.name}</p>
              <p className="text-ojo-muted">{rule}</p>
            </div>
            <span className="text-ojo-cream tabular-nums flex-none">
              {formatMoney(amount, locale)}
            </span>
          </li>
        );
      })}
    </ul>
  );
}
