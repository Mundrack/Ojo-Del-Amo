"use client";

import { useTranslations } from "next-intl";
import { Minus, Plus } from "lucide-react";
import { clampPeople, MAX_PEOPLE, MIN_PEOPLE } from "@/lib/order-flow-pure";
import { reservationInputBounds } from "@/lib/reservation-window-pure";
import type { OrderDetails } from "@/lib/order-flow-pure";
import type { SetDetail } from "@/lib/order-flow/use-order-details";
import { cn } from "@/lib/utils";
import GuidedField, { FIELD_CLASS } from "./GuidedField";

/** Atajos de personas: los grupos más comunes, sin apretar «+» veinte veces. */
const QUICK_PEOPLE = [2, 4, 6, 10, 20, 30] as const;

/**
 * Paso de la reserva (6.1): el día y la hora dentro de la ventana de la web
 * (1.7: entre 60 minutos y 90 días desde ahora; la base vuelve a revisar) y
 * cuántas personas vienen, con atajos. Si hay especiales para reservas, avisa
 * desde cuántas personas salen (6.1). Desde D123, si la hora cae fuera del
 * horario del local, lo dice debajo (`closedNote`; la base la rechaza).
 */
export default function StepReservation({
  details,
  set,
  specialsMin,
  bounds = reservationInputBounds(),
  closedNote = null,
}: {
  details: OrderDetails;
  set: SetDetail;
  /** Desde cuántas personas salen los especiales; null si no hay especiales. */
  specialsMin: number | null;
  /** 6.1 C: la ventana de la fecha; el panel reserva también para dentro de un rato. */
  bounds?: { min: string; max: string };
  /** D123: por qué esa hora está fuera del horario, o null. */
  closedNote?: string | null;
}) {
  const t = useTranslations("guided.reservation");
  const people = details.peopleCount;
  const stepButton =
    "grid h-14 w-14 place-items-center rounded-2xl bg-ojo-graphite text-ojo-cream transition active:scale-95 disabled:opacity-40";
  return (
    <div className="space-y-6">
      <GuidedField label={t("date")} field="reservation_at">
        <input
          type="datetime-local"
          value={details.reservationAt}
          min={bounds.min}
          max={bounds.max}
          onChange={(e) => set("reservationAt", e.target.value)}
          className={FIELD_CLASS}
          data-testid="guided-reservation-at"
        />
      </GuidedField>
      {closedNote && (
        <p
          role="status"
          className="-mt-3 text-sm text-ojo-warn"
          data-testid="guided-reservation-closed"
        >
          {closedNote}
        </p>
      )}

      <div>
        <p className="mb-1.5 text-sm font-medium text-ojo-cream">{t("people")}</p>
        <div className="flex items-center justify-between rounded-2xl border border-ojo-line bg-ojo-charcoal p-2">
          <button
            type="button"
            onClick={() => set("peopleCount", clampPeople(people - 1))}
            disabled={people <= MIN_PEOPLE}
            aria-label={t("fewer")}
            className={stepButton}
          >
            <Minus className="h-6 w-6" aria-hidden />
          </button>
          <output
            className="font-display text-4xl tabular-nums text-ojo-cream"
            aria-live="polite"
            data-testid="guided-people"
          >
            {people}
          </output>
          <button
            type="button"
            onClick={() => set("peopleCount", clampPeople(people + 1))}
            disabled={people >= MAX_PEOPLE}
            aria-label={t("more")}
            className={stepButton}
          >
            <Plus className="h-6 w-6" aria-hidden />
          </button>
        </div>
        <div className="mt-3 flex flex-wrap gap-2">
          {QUICK_PEOPLE.map((n) => (
            <button
              key={n}
              type="button"
              onClick={() => set("peopleCount", n)}
              aria-pressed={people === n}
              className={cn(
                "min-h-11 min-w-14 rounded-full border px-4 text-base tabular-nums transition active:scale-95",
                people === n
                  ? "border-ojo-gold bg-ojo-gold text-ojo-black"
                  : "border-ojo-line text-ojo-cream hover:border-ojo-gold/60"
              )}
            >
              {n}
            </button>
          ))}
        </div>
        {specialsMin !== null && (
          <p
            className={cn(
              "mt-3 text-sm",
              people >= specialsMin ? "text-ojo-gold" : "text-ojo-cream/70"
            )}
          >
            {t("specials_hint", { count: specialsMin })}
          </p>
        )}
      </div>
    </div>
  );
}
