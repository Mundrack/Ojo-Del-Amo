"use client";

import { useTranslations } from "next-intl";
import { TABLES } from "@/lib/order-flow-pure";
import { cn } from "@/lib/utils";

/**
 * Paso de la mesa (6.1): un botón grande por mesa, tantas como tiene el local
 * (`branches.table_count`, docs/42); la base vuelve a revisar el número.
 */
export default function StepTable({
  value,
  onChange,
  count = TABLES,
}: {
  value: number | null;
  onChange: (table: number) => void;
  count?: number;
}) {
  const t = useTranslations("guided.table");
  return (
    <div>
      <p className="mb-3 text-sm text-ojo-cream/80">{t("pick")}</p>
      <div className="grid grid-cols-3 gap-2.5 sm:grid-cols-4 md:grid-cols-5">
        {Array.from({ length: count }, (_, i) => i + 1).map((n) => (
          <button
            key={n}
            type="button"
            onClick={() => onChange(n)}
            aria-pressed={value === n}
            aria-label={t("table_n", { n })}
            data-testid={`guided-table-${n}`}
            className={cn(
              "h-16 rounded-2xl border text-2xl font-semibold tabular-nums transition active:scale-95 sm:h-20",
              value === n
                ? "border-ojo-gold bg-ojo-gold text-ojo-black"
                : "border-ojo-line bg-ojo-charcoal text-ojo-cream hover:border-ojo-gold/60"
            )}
          >
            {n}
          </button>
        ))}
      </div>
    </div>
  );
}
