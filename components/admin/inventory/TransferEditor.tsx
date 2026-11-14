"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { ArrowRightLeft, Check, Loader2, X } from "lucide-react";
import FieldMessage from "@/components/admin/FieldMessage";
import { parseQuantityInput } from "@/lib/admin-forms-pure";
import type { InventoryBranch } from "@/lib/inventory-branches-pure";
import type { StockItem } from "@/lib/inventory-pure";
import { transferStock } from "@/lib/services/inventory";
import { failureMessage } from "@/lib/services/settings";
import { STOCK_REASON_MAX, STOCK_REASON_MIN } from "@/lib/stock-rules-pure";
import { useFieldErrors } from "@/lib/use-field-errors";
import { cn } from "@/lib/utils";

const INPUT =
  "h-9 px-2 bg-transparent border border-ojo-gold rounded-lg text-ojo-cream text-sm focus:outline-none";

/**
 * D117: trasladar stock de un insumo desde la sucursal que se ve a otra de la
 * misma empresa (`transfer_stock`: al costo, con motivo y bitácora). Solo
 * aparece con un destino posible; la base vuelve a revisar el permiso en las
 * dos sucursales, la empresa y el stock, y su `message` se muestra tal cual.
 */
export default function TransferEditor({
  item,
  from,
  targets,
}: {
  item: StockItem;
  from: InventoryBranch;
  targets: InventoryBranch[];
}) {
  const t = useTranslations("admin.inventory.transfer");
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [to, setTo] = useState(targets[0]?.id ?? "");
  const [qty, setQty] = useState("");
  const [reason, setReason] = useState("");
  const [saving, setSaving] = useState(false);
  const errors = useFieldErrors();

  async function save() {
    errors.clear();
    const value = parseQuantityInput(qty);
    if (value === null || value <= 0)
      return errors.show("quantity", t("invalid_quantity"));
    if (reason.trim().length < STOCK_REASON_MIN)
      return errors.show("reason", t("reason_required"));
    setSaving(true);
    const response = await transferStock({
      item: item.id,
      from_branch: from.id,
      to_branch: to,
      quantity: value,
      reason: reason.trim(),
    });
    setSaving(false);
    const failure = failureMessage(response);
    if (failure) {
      toast.error(failure);
      return;
    }
    toast.success(t("done"));
    setOpen(false);
    setQty("");
    setReason("");
    router.refresh();
  }

  if (!open) {
    return (
      <button
        onClick={() => setOpen(true)}
        className="mt-2 inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1 text-xs text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
        data-testid="transfer-open"
      >
        <ArrowRightLeft className="w-3.5 h-3.5" aria-hidden />
        {t("open")}
      </button>
    );
  }
  return (
    <div
      className="mt-3 rounded-xl border border-ojo-line/60 p-3"
      data-testid="transfer-form"
    >
      <p className="text-xs text-ojo-cream/70">{t("hint", { from: from.name })}</p>
      <div className="mt-2 flex flex-wrap items-center gap-1">
        <select
          value={to}
          onChange={(e) => setTo(e.target.value)}
          aria-label={t("to")}
          className={cn(INPUT, "w-40")}
        >
          {targets.map((b) => (
            <option key={b.id} value={b.id}>
              {b.name}
            </option>
          ))}
        </select>
        <input
          {...errors.field("quantity")}
          type="number"
          step="0.01"
          min={0}
          value={qty}
          onChange={(e) => setQty(e.target.value)}
          aria-label={t("quantity")}
          className={cn(INPUT, "w-20")}
        />
        <span className="text-xs text-ojo-muted">{item.unit}</span>
        <input
          {...errors.field("reason")}
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          placeholder={t("reason")}
          aria-label={t("reason")}
          maxLength={STOCK_REASON_MAX}
          className={cn(INPUT, "w-44")}
        />
        <button
          onClick={save}
          disabled={saving || !to}
          className="w-8 h-8 rounded-lg bg-ojo-gold text-ojo-black grid place-items-center"
          aria-label={t("submit")}
        >
          {saving ? (
            <Loader2 className="w-3 h-3 animate-spin" />
          ) : (
            <Check className="w-3.5 h-3.5" />
          )}
        </button>
        <button
          onClick={() => setOpen(false)}
          className="w-8 h-8 rounded-lg border border-ojo-line text-ojo-muted grid place-items-center"
          aria-label={t("cancel")}
        >
          <X className="w-3.5 h-3.5" />
        </button>
      </div>
      <FieldMessage message={errors.message("quantity")} />
      <FieldMessage message={errors.message("reason")} />
    </div>
  );
}
