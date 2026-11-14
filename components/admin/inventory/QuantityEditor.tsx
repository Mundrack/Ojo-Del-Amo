"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { Check, Loader2, Pencil } from "lucide-react";
import FieldMessage from "@/components/admin/FieldMessage";
import { parseQuantityInput } from "@/lib/admin-forms-pure";
import { registerStockWaste, updateInventoryQuantity } from "@/lib/services/inventory";
import { failureMessage } from "@/lib/services/settings";
import type { StockItem } from "@/lib/inventory-pure";
import { STOCK_REASON_MAX, stockReasonMissing } from "@/lib/stock-rules-pure";
import { useFieldErrors } from "@/lib/use-field-errors";
import { cn, formatQuantity } from "@/lib/utils";

const INPUT =
  "h-9 px-2 bg-transparent border border-ojo-gold rounded-lg text-ojo-cream text-sm focus:outline-none";

/**
 * La cantidad en stock de un insumo (H34): se toca, se corrige y se guarda
 * como un ajuste (la cantidad real contada) o como una merma (lo que se
 * perdió, con motivo). La base registra el movimiento y su costo. Una
 * cantidad que no sirve marca el campo y deja el aviso debajo (B9.4). D90
 * (F-326): bajar la cantidad lleva motivo, como la merma. Desde D117, con
 * dos o más sucursales, el ajuste y la merma son de la sucursal que se ve.
 */
export default function QuantityEditor({
  item,
  ringClass,
  branchId = null,
}: {
  item: StockItem;
  ringClass: string;
  /** D117: la sucursal que se ve (null: la principal, como antes). */
  branchId?: string | null;
}) {
  const t = useTranslations("admin.inventory.row");
  const locale = useLocale();
  const router = useRouter();
  const [editing, setEditing] = useState(false);
  const [kind, setKind] = useState<"ajuste" | "merma">("ajuste");
  const [qty, setQty] = useState(String(item.quantity));
  const [reason, setReason] = useState("");
  const [saving, setSaving] = useState(false);
  const errors = useFieldErrors();

  function pick(next: "ajuste" | "merma") {
    setKind(next);
    setQty(next === "ajuste" ? String(item.quantity) : "");
    errors.clear();
  }

  async function save() {
    // Campo vacío o basura: antes `Number("")` guardaba 0 sin avisar
    // (hallazgo validacion-entradas-5).
    errors.clear();
    const value = parseQuantityInput(qty);
    if (value === null) return errors.show("quantity", t("invalid_quantity"));
    if (stockReasonMissing(kind, value, item.quantity, reason))
      return errors.show("reason", t("reason_required"));
    setSaving(true);
    const response =
      kind === "merma"
        ? await registerStockWaste(item.id, value, reason, branchId)
        : await updateInventoryQuantity(item.id, value, reason, branchId);
    setSaving(false);
    const failure = failureMessage(response);
    if (failure) {
      toast.error(failure);
      return;
    }
    toast.success(t(kind === "merma" ? "waste_saved" : "quantity_saved"));
    setEditing(false);
    setReason("");
    router.refresh();
  }

  if (!editing) {
    return (
      <button onClick={() => setEditing(true)} className="flex items-center gap-2 group">
        <span className={cn("font-display text-lg", ringClass)}>
          {formatQuantity(item.quantity, locale)}
        </span>
        <span className="text-xs text-ojo-muted">{item.unit}</span>
        <Pencil className="w-3.5 h-3.5 text-ojo-muted group-hover:text-ojo-gold" />
      </button>
    );
  }
  return (
    <div>
      <div className="flex flex-wrap items-center gap-1 justify-end">
        <select
          value={kind}
          onChange={(e) => pick(e.target.value as "ajuste" | "merma")}
          aria-label={t("kind_label")}
          className={cn(INPUT, "w-24")}
        >
          <option value="ajuste">{t("kinds.ajuste")}</option>
          <option value="merma">{t("kinds.merma")}</option>
        </select>
        <input
          {...errors.field("quantity")}
          type="number"
          step="0.01"
          min={0}
          value={qty}
          onChange={(e) => setQty(e.target.value)}
          aria-label={t("quantity_label")}
          className={cn(INPUT, "w-20")}
          autoFocus
        />
        <span className="text-xs text-ojo-muted">{item.unit}</span>
        <input
          {...errors.field("reason")}
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          placeholder={t("reason_placeholder")}
          aria-label={t("reason_label")}
          maxLength={STOCK_REASON_MAX}
          className={cn(INPUT, "w-36")}
        />
        <button
          onClick={save}
          disabled={saving}
          className="w-8 h-8 rounded-lg bg-ojo-gold text-ojo-black grid place-items-center"
          aria-label={t("save")}
        >
          {saving ? (
            <Loader2 className="w-3 h-3 animate-spin" />
          ) : (
            <Check className="w-3.5 h-3.5" />
          )}
        </button>
      </div>
      <FieldMessage message={errors.message("quantity")} className="text-right" />
      <FieldMessage message={errors.message("reason")} className="text-right" />
    </div>
  );
}
