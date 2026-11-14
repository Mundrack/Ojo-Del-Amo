"use client";

import { useTranslations } from "next-intl";
import {
  Bike,
  CalendarDays,
  ShoppingBag,
  UtensilsCrossed,
  type LucideIcon,
} from "lucide-react";
import type { OrderType } from "@/lib/types";
import { cn } from "@/lib/utils";

const TYPES: readonly { type: OrderType; Icon: LucideIcon }[] = [
  { type: "restaurante", Icon: UtensilsCrossed },
  { type: "para_llevar", Icon: ShoppingBag },
  { type: "domicilio", Icon: Bike },
  { type: "reserva", Icon: CalendarDays },
];

/**
 * Paso 1 (6.1): cuatro botones grandes, uno por tipo. Elegir ya avanza.
 * `unavailable` (D82, F-349): los tipos que la web no puede cobrar (sin
 * cuenta para transferir) salen apagados y dicen por qué.
 */
export default function StepType({
  value,
  onChoose,
  unavailable = [],
}: {
  value: OrderType | null;
  onChoose: (type: OrderType) => void;
  unavailable?: readonly OrderType[];
}) {
  const t = useTranslations("guided.types");
  return (
    <div className="grid gap-3 sm:grid-cols-2">
      {TYPES.map(({ type, Icon }) => {
        const off = unavailable.includes(type);
        return (
          <button
            key={type}
            type="button"
            onClick={() => onChoose(type)}
            disabled={off}
            aria-pressed={value === type}
            data-testid={`guided-type-${type}`}
            className={cn(
              "flex min-h-24 w-full min-w-0 items-center gap-4 rounded-3xl border p-4 text-left transition active:scale-[0.99] sm:p-5",
              value === type
                ? "border-ojo-gold bg-ojo-gold/10"
                : "border-ojo-line bg-ojo-charcoal hover:border-ojo-gold/60",
              off &&
                "cursor-not-allowed opacity-60 hover:border-ojo-line active:scale-100"
            )}
          >
            <span className="grid h-14 w-14 flex-none place-items-center rounded-2xl bg-ojo-gold/10 text-ojo-gold">
              <Icon className="h-7 w-7" aria-hidden />
            </span>
            <span className="min-w-0">
              <span className="block text-lg font-semibold text-ojo-cream [overflow-wrap:anywhere] sm:text-xl">
                {t(`${type}.title`)}
              </span>
              {off ? (
                <span
                  className="mt-0.5 block text-sm text-ojo-cream/70 [overflow-wrap:anywhere]"
                  data-testid="guided-type-unavailable"
                >
                  {t("unavailable")}
                </span>
              ) : (
                <span className="mt-0.5 block text-sm text-ojo-cream/70 [overflow-wrap:anywhere]">
                  {t(`${type}.hint`)}
                </span>
              )}
            </span>
          </button>
        );
      })}
    </div>
  );
}
