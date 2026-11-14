"use client";

import { useTranslations } from "next-intl";
import { MapPin } from "lucide-react";
import type { GuidedBranch } from "@/lib/guided-config-pure";
import { cn } from "@/lib/utils";

/**
 * Elegir el local (6.1, docs/42): solo aparece cuando hay más de un local que
 * recibe pedidos de la web. `create_order` vuelve a revisar que esté abierto.
 * Desde D116 también lo usa «Nueva orden» del panel, con su propio título
 * (`label`) y las sucursales donde la sesión registra pedidos.
 */
export default function BranchPicker({
  branches,
  value,
  onChange,
  label,
}: {
  branches: GuidedBranch[];
  value: string | null;
  onChange: (id: string) => void;
  /** El título; sin él, el de la web. */
  label?: string;
}) {
  const t = useTranslations("guided.branch");
  if (branches.length < 2) return null;
  return (
    <fieldset className="mb-6">
      <legend className="mb-3 text-sm text-ojo-cream/80">{label ?? t("pick")}</legend>
      <div className="grid gap-2.5 sm:grid-cols-2">
        {branches.map((b) => (
          <button
            key={b.id}
            type="button"
            onClick={() => onChange(b.id)}
            aria-pressed={value === b.id}
            data-testid="guided-branch"
            className={cn(
              "flex min-h-16 items-start gap-3 rounded-2xl border p-3 text-left transition active:scale-95",
              value === b.id
                ? "border-ojo-gold bg-ojo-gold/10"
                : "border-ojo-line bg-ojo-charcoal hover:border-ojo-gold/60"
            )}
          >
            <MapPin className="mt-0.5 h-5 w-5 flex-none text-ojo-gold" aria-hidden />
            <span className="min-w-0">
              <span className="block font-semibold text-ojo-cream [overflow-wrap:anywhere]">
                {b.name}
              </span>
              {b.address && (
                <span className="mt-0.5 block text-sm text-ojo-cream/70 [overflow-wrap:anywhere]">
                  {b.address}
                </span>
              )}
            </span>
          </button>
        ))}
      </div>
    </fieldset>
  );
}
