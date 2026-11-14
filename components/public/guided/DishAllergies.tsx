"use client";

import { useTranslations } from "next-intl";
import { ShieldAlert } from "lucide-react";
import { ALLERGEN_LABELS } from "@/lib/allergens";
import type { Allergen } from "@/lib/types";
import { cn } from "@/lib/utils";

const ALLERGENS = Object.keys(ALLERGEN_LABELS) as Allergen[];

/**
 * Las alergias de este plato (6.5, docs/42): «¿Este plato es para alguien con
 * alergia?» abre las 12; lo marcado resalta los ingredientes que la tienen y
 * la cocina lo ve en este plato. Es un dato de salud: va con la autorización
 * expresa (una por pedido), como `allergy_notes`; la casilla dice el plazo
 * real de Configuración → Datos (`retentionDays`, F-338).
 */
export default function DishAllergies({
  open,
  onOpen,
  marked,
  onToggle,
  consent,
  onConsent,
  fromAccount = false,
  retentionDays,
}: {
  open: boolean;
  onOpen: (v: boolean) => void;
  marked: Allergen[];
  onToggle: (a: Allergen) => void;
  consent: boolean;
  onConsent: (v: boolean) => void;
  /** 6.5 (B6.3): lo marcado vino de las alergias guardadas en la cuenta. */
  fromAccount?: boolean;
  /** F-338: los días de `contact_retention_days` (`get_guided_config`). */
  retentionDays: number;
}) {
  const t = useTranslations("guided.dish");
  const ta = useTranslations("allergens");
  return (
    <section className="mt-6">
      <h3 className="text-xs font-semibold uppercase tracking-[0.18em] text-ojo-muted">
        {t("allergies")}
      </h3>
      <button
        type="button"
        onClick={() => onOpen(!open)}
        aria-expanded={open}
        data-testid="guided-allergy-toggle"
        className={cn(
          "mt-3 flex w-full items-center gap-3 rounded-2xl border p-4 text-left transition",
          open
            ? "border-ojo-warn bg-ojo-warn/10"
            : "border-ojo-line hover:border-ojo-warn/60"
        )}
      >
        <ShieldAlert className="h-6 w-6 flex-none text-ojo-warn" aria-hidden />
        <span className="min-w-0">
          <span className="block font-semibold text-ojo-cream">
            {t("allergy_question")}
          </span>
          <span className="block text-sm text-ojo-cream/70">{t("allergy_hint")}</span>
        </span>
      </button>
      {open && (
        <div className="mt-3">
          {fromAccount && (
            <p
              className="mb-2 text-xs text-ojo-cream/70"
              data-testid="guided-allergy-from-account"
            >
              {t("allergy_from_account")}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            {ALLERGENS.map((a) => (
              <button
                key={a}
                type="button"
                onClick={() => onToggle(a)}
                aria-pressed={marked.includes(a)}
                className={cn(
                  "min-h-11 rounded-full border px-4 text-sm transition active:scale-95",
                  marked.includes(a)
                    ? "border-ojo-warn bg-ojo-warn text-ojo-black"
                    : "border-ojo-line text-ojo-cream hover:border-ojo-warn/60"
                )}
              >
                {ta(a)}
              </button>
            ))}
          </div>
          <label className="mt-4 flex items-start gap-3 text-sm text-ojo-cream/80">
            <input
              type="checkbox"
              checked={consent}
              onChange={(e) => onConsent(e.target.checked)}
              className="mt-0.5 h-5 w-5 flex-none accent-ojo-gold"
              data-testid="guided-health-consent"
            />
            <span>{t("allergy_consent", { days: retentionDays })}</span>
          </label>
        </div>
      )}
    </section>
  );
}
