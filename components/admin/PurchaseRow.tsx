"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Ban } from "lucide-react";
import VoidReasonDialog from "@/components/admin/VoidReasonDialog";
import { voidPurchase } from "@/lib/services/purchases";
import { cn, formatDate, formatMoney, formatQuantity } from "@/lib/utils";

interface Row {
  id: string;
  item_name: string;
  quantity: number;
  unit: string;
  unit_price: number;
  total: number;
  purchased_at: string;
  notes: string | null;
  voided_at?: string | null;
  void_reason?: string | null;
}

/**
 * Una compra en la lista (H05). R6b-2: no se borra; se anula con su motivo
 * por `void_purchase`, que en la misma transacción devuelve al inventario lo
 * que la compra había sumado; el mensaje del servidor dice si el stock se
 * devolvió. Anulada, se queda en la lista tachada y con su motivo.
 */
export default function PurchaseRow({ row }: { row: Row }) {
  const t = useTranslations("admin.purchases");
  const locale = useLocale();
  const [voiding, setVoiding] = useState(false);
  const voided = !!row.voided_at;

  return (
    <div
      data-testid="purchase-row"
      className={cn(
        "p-4 rounded-2xl border transition-colors",
        voided ? "border-ojo-line/50" : "border-ojo-line hover:border-ojo-gold/40"
      )}
    >
      <div className="flex justify-between items-start gap-3">
        <div className="min-w-0 flex-1">
          <p className={cn("truncate", voided ? "text-ojo-cream/70" : "text-ojo-cream")}>
            {row.item_name}
          </p>
          <p className="text-xs text-ojo-muted mt-0.5">
            {formatQuantity(row.quantity, locale, row.unit)} ·{" "}
            {formatMoney(row.unit_price, locale)}/u ·{" "}
            {formatDate(row.purchased_at, locale)}
          </p>
          {row.notes && (
            <p className="text-xs text-ojo-cream/65 mt-1 italic">{row.notes}</p>
          )}
          {voided && (
            <p className="text-xs text-ojo-ember mt-1" data-testid="purchase-voided">
              {t("voided_on", {
                date: formatDate(row.voided_at ?? "", locale),
                reason: row.void_reason ?? "",
              })}
            </p>
          )}
        </div>
        <div className="text-right flex-none flex flex-col items-end gap-2">
          <p
            className={cn(
              "font-display text-lg",
              voided ? "text-ojo-cream/65 line-through" : "gradient-text-gold"
            )}
          >
            {formatMoney(row.total, locale)}
          </p>
          {!voided && (
            <button
              onClick={() => setVoiding(true)}
              className="text-ojo-muted hover:text-ojo-ember"
              aria-label={t("void_open", { name: row.item_name })}
            >
              <Ban className="w-4 h-4" />
            </button>
          )}
        </div>
      </div>
      {voiding && (
        <VoidReasonDialog
          open={voiding}
          onClose={() => setVoiding(false)}
          title={t("void_title", { name: row.item_name })}
          hint={t("void_hint")}
          confirmLabel={t("void_confirm")}
          onVoid={(reason) => voidPurchase(row.id, reason)}
        />
      )}
    </div>
  );
}
