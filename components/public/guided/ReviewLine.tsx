"use client";

import { useTranslations } from "next-intl";
import { Minus, Plus, Trash2 } from "lucide-react";
import {
  lineUnitPrice,
  removeFromCart,
  updateQuantity,
  type CartLine,
} from "@/lib/cart-store";
import { useMoney } from "@/lib/i18n/use-format";
import { LineExtras } from "./CartSummary";

/** La lista donde van las líneas (`<ul>`): la de «Tu pedido». */
export const REVIEW_LIST_CLASS =
  "divide-y divide-ojo-line rounded-3xl border border-ojo-line bg-ojo-charcoal px-4";

/** Cambiar la cantidad y quitar: en la web, el carrito del teléfono; en el panel, la orden (6.1 C). */
export interface LineActions {
  onQuantity: (id: string, quantity: number) => void;
  onRemove: (id: string) => void;
}
const CART_ACTIONS: LineActions = {
  onQuantity: updateQuantity,
  onRemove: removeFromCart,
};

/**
 * Un plato de «Tu pedido»: lo cambiado, la cantidad y quitar. Va dentro de
 * una lista (`<ul>`). Lo usan «Tu pedido» de la web y de «Nueva orden»
 * (`StepReview`) y, desde F-247, el repaso de «Agregar platos» de la tarjeta
 * del pedido: una sola línea para los tres.
 */
export default function ReviewLine({
  line,
  actions = CART_ACTIONS,
}: {
  line: CartLine;
  actions?: LineActions;
}) {
  const t = useTranslations("guided.review");
  const money = useMoney();
  const round =
    "grid h-11 w-11 place-items-center rounded-xl border border-ojo-line text-ojo-cream active:scale-95";
  return (
    <li className="py-4">
      <div className="flex items-start justify-between gap-3">
        <p className="min-w-0 text-base font-semibold text-ojo-cream [overflow-wrap:anywhere]">
          {line.name}
          {line.variant_label ? ` · ${line.variant_label}` : ""}
        </p>
        <p className="flex-none text-base font-semibold tabular-nums text-ojo-cream">
          {money(lineUnitPrice(line) * line.quantity)}
        </p>
      </div>
      <LineExtras line={line} />
      <div className="mt-3 flex items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => actions.onQuantity(line.id, line.quantity - 1)}
            aria-label={t("fewer", { name: line.name })}
            className={round}
          >
            <Minus className="h-4 w-4" aria-hidden />
          </button>
          <span className="w-7 text-center tabular-nums text-ojo-cream">
            {line.quantity}
          </span>
          <button
            type="button"
            onClick={() => actions.onQuantity(line.id, line.quantity + 1)}
            aria-label={t("more", { name: line.name })}
            className={round}
          >
            <Plus className="h-4 w-4" aria-hidden />
          </button>
        </div>
        <button
          type="button"
          onClick={() => actions.onRemove(line.id)}
          className="inline-flex min-h-11 items-center gap-1.5 rounded-xl px-3 text-sm text-ojo-cream/70 hover:text-ojo-ember"
        >
          <Trash2 className="h-4 w-4" aria-hidden /> {t("remove")}
        </button>
      </div>
    </li>
  );
}
