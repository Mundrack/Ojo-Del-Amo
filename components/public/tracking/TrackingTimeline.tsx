"use client";

import { useTranslations } from "next-intl";
import { Bike, Check, ChefHat, ShoppingBag, UtensilsCrossed } from "lucide-react";
import { timeline, type StepKey } from "@/lib/tracking-steps-pure";
import { cn } from "@/lib/utils";

const STEP_ICON: Record<StepKey, typeof Check> = {
  received: Check,
  preparing: ChefHat,
  on_the_way: Bike,
  delivered: Check,
  ready_for_pickup: ShoppingBag,
  at_your_table: UtensilsCrossed,
};

/** Línea de tiempo del pedido: hecho en verde, el paso actual en dorado. */
export default function TrackingTimeline({
  orderType,
  status,
}: {
  orderType: string;
  status: string;
}) {
  const t = useTranslations("tracking");
  const steps = timeline(orderType, status);
  return (
    <div className="flex items-start">
      {steps.map((s, i) => {
        const Icon = STEP_ICON[s.key];
        const last = i === steps.length - 1;
        return (
          <div
            key={s.key}
            aria-current={s.current ? "step" : undefined}
            className={cn("flex items-start", !last && "flex-1")}
          >
            <div className="flex flex-col items-center w-16 md:w-20 flex-none">
              <div
                className={cn(
                  "w-11 h-11 md:w-12 md:h-12 rounded-full grid place-items-center border-2 transition-colors",
                  s.finished || s.done
                    ? "bg-ojo-ok/15 border-ojo-ok/60 text-ojo-ok"
                    : s.current
                      ? "bg-ojo-gold/15 border-ojo-gold text-ojo-gold animate-pulse"
                      : "border-ojo-line text-ojo-muted"
                )}
              >
                <Icon className="w-5 h-5" />
              </div>
              <p
                className={cn(
                  "mt-2 text-[11px] md:text-xs text-center leading-tight",
                  s.done || s.current ? "text-ojo-cream" : "text-ojo-muted"
                )}
              >
                {t(`steps.${s.key}`)}
              </p>
            </div>
            {!last && (
              <div
                className={cn(
                  "flex-1 h-0.5 mt-[22px] md:mt-6 rounded-full",
                  s.done ? "bg-ojo-ok/50" : "bg-ojo-line"
                )}
              />
            )}
          </div>
        );
      })}
    </div>
  );
}
