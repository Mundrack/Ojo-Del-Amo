"use client";

import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { AlertTriangle, Archive, ArchiveRestore, PackageX } from "lucide-react";
import { friendlyError } from "@/lib/errors";
import {
  effectiveMinimum,
  itemValue,
  stockLevel,
  type StockItem,
} from "@/lib/inventory-pure";
import { archiveInventoryItem } from "@/lib/services/inventory";
import { useConfirm } from "@/lib/use-confirm";
import { cn, formatMoney, formatQuantity } from "@/lib/utils";
import { inventoryCategoryLabel } from "@/lib/inventory-categories-pure";
import { LEVEL_STYLE } from "./level-styles";
import type { InventoryBranch } from "@/lib/inventory-branches-pure";
import MinimumEditor from "./MinimumEditor";
import PurchaseUnitEditor from "./PurchaseUnitEditor";
import QuantityEditor from "./QuantityEditor";
import TransferEditor from "./TransferEditor";

/**
 * Tarjeta de un insumo (H31b): nivel de alerta según cantidad / mínimo
 * efectivo (el mayor entre el manual y el de las recetas), cantidad editable,
 * alerta manual y botón para eliminarlo. Sin `canManage` (DR34: quien solo ve
 * el inventario) muestra lo mismo sin los botones que cambian algo; la base
 * los rechazaría igual. Desde D117, con dos o más sucursales, la cantidad y
 * el ajuste son de la sucursal que se ve (`branch`) y aparece «Trasladar»
 * si hay a dónde (`targets`).
 */
export default function InventoryRow({
  item,
  computedMin = 0,
  canManage = true,
  branch = null,
  targets = [],
}: {
  item: StockItem;
  /** Mínimo calculado desde recetas + objetivos de producción. */
  computedMin?: number;
  /** El dueño o quien lleva el inventario (`inventory.manage`). */
  canManage?: boolean;
  /** D117: la sucursal que se ve (null con una sola). */
  branch?: InventoryBranch | null;
  /** D117: las sucursales de la misma empresa a las que se puede trasladar. */
  targets?: InventoryBranch[];
}) {
  const t = useTranslations("admin.inventory.row");
  const tc = useTranslations("admin.inventory.categories");
  const locale = useLocale();
  const router = useRouter();
  const ask = useConfirm();
  const avgCost = Number(item.avg_cost ?? 0);
  const manualMin = item.min_quantity != null ? Number(item.min_quantity) : null;
  const minimum = effectiveMinimum(manualMin, computedMin);
  const level = stockLevel(Number(item.quantity ?? 0), minimum);
  const style = LEVEL_STYLE[level];
  const fromTargets = computedMin > 0 && (manualMin ?? 0) < computedMin;

  // R6b: un insumo no se borra (se perdería su historial); se archiva.
  async function archive(archived: boolean) {
    if (
      archived &&
      !(await ask({ message: t("confirm_archive", { name: item.name }), danger: true }))
    )
      return;
    const { error } = await archiveInventoryItem(item.id, archived);
    if (error) {
      toast.error(friendlyError(error));
      return;
    }
    toast.success(t(archived ? "archived_done" : "restored_done"));
    router.refresh();
  }

  if (item.archived_at)
    return (
      <div className="flex items-center justify-between gap-3 rounded-2xl border border-ojo-line/50 p-3 text-sm text-ojo-cream/70">
        <span className="truncate">{item.name}</span>
        {canManage && (
          <button
            onClick={() => void archive(false)}
            className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1 text-xs hover:border-ojo-gold hover:text-ojo-gold"
          >
            <ArchiveRestore className="w-3.5 h-3.5" aria-hidden />
            {t("restore")}
          </button>
        )}
      </div>
    );

  return (
    <div
      className={cn(
        "p-4 rounded-2xl border transition-colors",
        style.border,
        style.pulse && "animate-inventory-alert"
      )}
    >
      <div className="flex items-center justify-between gap-3">
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-2 flex-wrap">
            <p className="text-ojo-cream truncate">{item.name}</p>
            {style.badge && (
              <span
                className={cn(
                  "inline-flex items-center gap-1 text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border font-medium",
                  style.badge
                )}
              >
                {level === "empty" ? (
                  <PackageX className="w-3 h-3" aria-hidden />
                ) : (
                  <AlertTriangle className="w-3 h-3" aria-hidden />
                )}
                {t(`levels.${level}`)}
              </span>
            )}
          </div>
          {item.category && (
            <p className="text-[10px] tracking-widest uppercase text-ojo-muted mt-0.5">
              {inventoryCategoryLabel(item.category, tc)}
            </p>
          )}
          <p className="text-xs text-ojo-cream/65 mt-0.5" data-testid="item-cost">
            {avgCost > 0
              ? t("cost", {
                  cost: formatMoney(avgCost, locale),
                  value: formatMoney(itemValue(item), locale),
                })
              : t("no_cost")}
          </p>
          {minimum != null && level !== "ok" && (
            <p className={cn("text-xs mt-1", style.text)}>
              {level === "empty"
                ? t("refill")
                : t(fromTargets ? "ideal_targets" : "ideal", {
                    amount: formatQuantity(minimum, locale),
                    unit: item.unit,
                  })}
            </p>
          )}
        </div>
        <div className="flex items-center gap-2 flex-none">
          {canManage ? (
            <>
              <QuantityEditor item={item} ringClass={style.ring} branchId={branch?.id} />
              <button
                onClick={() => void archive(true)}
                className="text-ojo-muted hover:text-ojo-ember ml-1"
                aria-label={t("archive")}
              >
                <Archive className="w-4 h-4" />
              </button>
            </>
          ) : (
            <p className="flex items-center gap-2" data-testid="item-quantity">
              <span className={cn("font-display text-lg", style.ring)}>
                {formatQuantity(item.quantity, locale)}
              </span>
              <span className="text-xs text-ojo-muted">{item.unit}</span>
            </p>
          )}
        </div>
      </div>
      {canManage && <MinimumEditor item={item} computedMin={computedMin} />}
      {canManage && <PurchaseUnitEditor item={item} />}
      {canManage && branch && targets.length > 0 && Number(item.quantity) > 0 && (
        <TransferEditor item={item} from={branch} targets={targets} />
      )}
    </div>
  );
}
