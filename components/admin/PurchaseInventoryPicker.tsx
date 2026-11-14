"use client";

import { useMemo } from "react";
import { useTranslations } from "next-intl";
import { Boxes, Search } from "lucide-react";
import FieldMessage from "@/components/admin/FieldMessage";
import type { FieldNote } from "@/lib/field-errors-pure";
import type { FieldProps } from "@/lib/use-field-errors";
import { cn } from "@/lib/utils";
import type { InventoryItem } from "@/lib/types";

/** Máximo de ítems que se listan a la vez en el buscador. */
const MAX_RESULTS = 30;

/**
 * Buscador de ítems del inventario dentro de «Nueva compra» (H05, sale de
 * PurchaseForm al partirlo). Elegir un ítem fija su nombre y su unidad; si
 * se escribe uno nuevo, el servidor lo crea al guardar.
 */
export default function PurchaseInventoryPicker({
  query,
  onQueryChange,
  inventory,
  loading,
  selectedId,
  onPick,
  disabled,
  field,
  message,
}: {
  query: string;
  onQueryChange: (value: string) => void;
  inventory: InventoryItem[];
  loading: boolean;
  selectedId: string | null;
  onPick: (item: InventoryItem) => void;
  /** Compra del hogar: no se elige del inventario del restaurante. */
  disabled: boolean;
  /** El aviso del campo del producto (B9.4): marca, enlace y foco de `useFieldErrors`. */
  field?: FieldProps;
  message?: FieldNote | null;
}) {
  const t = useTranslations("admin.purchases");

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return inventory.slice(0, MAX_RESULTS);
    return inventory
      .filter(
        (p) =>
          p.name.toLowerCase().includes(q) || (p.category ?? "").toLowerCase().includes(q)
      )
      .slice(0, MAX_RESULTS);
  }, [inventory, query]);

  return (
    <div>
      <p className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-2 flex items-center gap-1.5">
        <Boxes className="w-3 h-3" aria-hidden />
        {disabled ? t("product_household") : t("product")}
      </p>
      <div className="relative">
        <Search className="absolute left-4 top-1/2 -translate-y-1/2 w-4 h-4 text-ojo-muted" />
        <input
          {...field}
          value={query}
          onChange={(e) => onQueryChange(e.target.value)}
          placeholder={disabled ? t("product_household_placeholder") : t("search")}
          aria-label={disabled ? t("product_household") : t("product")}
          className="input pl-11"
        />
      </div>
      <FieldMessage message={message ?? null} />
      {!disabled && (
        <div className="mt-3 max-h-52 overflow-y-auto rounded-xl border border-ojo-line/60 p-2 space-y-1">
          {loading ? (
            <p className="text-xs text-ojo-cream/65 text-center py-4">{t("loading")}</p>
          ) : filtered.length === 0 ? (
            <p className="text-xs text-ojo-cream/70 text-center py-4">{t("no_match")}</p>
          ) : (
            filtered.map((p) => (
              <button
                key={p.id}
                type="button"
                onClick={() => onPick(p)}
                aria-pressed={selectedId === p.id}
                className={cn(
                  "w-full text-left flex items-center justify-between gap-2 p-2 rounded-lg text-sm transition-all",
                  selectedId === p.id
                    ? "bg-ojo-gold/15 text-ojo-cream border border-ojo-gold/50"
                    : "text-ojo-cream/80 hover:bg-ojo-graphite/60 border border-transparent"
                )}
              >
                <span className="truncate">{p.name}</span>
                <span className="text-xs text-ojo-muted flex-none">
                  {p.category ?? "—"} · {p.quantity} {p.unit}
                </span>
              </button>
            ))
          )}
        </div>
      )}
    </div>
  );
}
