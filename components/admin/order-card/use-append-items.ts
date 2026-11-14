"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { serviceChargeNotice } from "@/lib/billing-rule-pure";
import { cartTotals } from "@/lib/cart-store";
import { useBillingRule } from "@/lib/order-flow/use-billing-rule";
import {
  OUT_OF_STOCK_TOAST_MS,
  SAVE_TOAST_MS,
  usePanelLines,
} from "@/lib/order-flow/use-panel-lines";
import { cartToItems } from "@/lib/order-payload-pure";
import { appendOrderItems } from "@/lib/services/order-adjust";
import type { ServiceResult } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import { formatMoney } from "@/lib/utils";
import { appendedTotal, appendFailure } from "./append-items-pure";

/** Lo que avisa el cuadro hacia la tarjeta. */
interface AppendHandlers {
  /** La base agregó los platos: el aviso con el total nuevo. */
  done: (message: string) => void;
  /** La orden cambió en otra pantalla, o no se sabe si se agregó: la lista se pone al día. */
  stale: () => void;
  /** Después de cada intento de guardar: vuelve a leer lo que queda de cada plato. */
  stockChange: () => void;
}

/**
 * El estado de «Agregar platos» (F-247): las líneas a agregar (las mismas de
 * «Nueva orden», `usePanelLines`), el permiso de salud de las alergias que
 * se marquen en un plato, el monto y guardar con `append_order_items`. La
 * carta llega por el cuadro, de la página. La base decide todo y su
 * `message` se muestra tal cual.
 */
export function useAppendItems(
  order: Pick<Order, "id" | "order_type">,
  on: AppendHandlers
) {
  const t = useTranslations("admin.orders.append");
  const locale = useLocale();
  const { lines, setLines, addLine, actions } = usePanelLines();
  const [consent, setConsent] = useState(false);
  const [saving, setSaving] = useState(false);
  // F-136: el servicio que la base suma en el local, para avisarlo junto al monto.
  const billingRule = useBillingRule(true);
  const servicePct = serviceChargeNotice(billingRule, order.order_type);

  async function save(): Promise<void> {
    if (lines.length === 0 || saving) return;
    setSaving(true);
    let res: ServiceResult;
    try {
      res = await appendOrderItems(order.id, cartToItems(lines), consent);
    } catch (error) {
      res = { result: null, error };
    }
    setSaving(false);
    on.stockChange();
    const failure = appendFailure(res, { failed: t("failed"), unknown: t("unknown") });
    if (failure) {
      toast.error(failure.message, {
        duration: failure.outOfStock ? OUT_OF_STOCK_TOAST_MS : SAVE_TOAST_MS,
      });
      if (failure.stale) on.stale();
      return;
    }
    const total = appendedTotal(res.result);
    setLines([]);
    on.done(
      total === null ? t("done_plain") : t("done", { total: formatMoney(total, locale) })
    );
  }

  return {
    lines,
    addLine,
    actions,
    count: lines.reduce((sum, l) => sum + l.quantity, 0),
    amount: cartTotals(lines).total,
    servicePct,
    consent,
    setConsent,
    saving,
    save,
  };
}
