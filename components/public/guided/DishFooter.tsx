"use client";

import type { Dispatch, SetStateAction } from "react";
import { useTranslations } from "next-intl";
import { Minus, Plus } from "lucide-react";

const QTY_BUTTON =
  "grid h-12 w-12 place-items-center rounded-xl border border-ojo-line text-ojo-cream transition active:scale-95 disabled:opacity-40";
const ADD_BUTTON =
  "flex min-h-14 w-full items-center justify-between gap-3 rounded-2xl bg-ojo-gold px-5 text-base font-semibold text-ojo-black transition hover:bg-ojo-gold-soft active:scale-[0.99] sm:text-lg";

/**
 * El pie de la pantalla del plato (6.2): la cantidad y «Agregar al pedido»
 * con el precio. `left` son las unidades que todavía alcanzan de la opción
 * elegida, ya restado lo que va en la orden (28-oct, «Nueva orden» del
 * panel; desde F-244 también la web, que solo pasa 0 si el plato está
 * agotado): al llegar al tope dice «Solo quedan N» (o «Agotado») y no deja
 * agregar más. null = sin tope: el pie de siempre. `unavailable` (D126) es
 * el motivo por el que el plato no se pide ese día: lo dice y no deja agregar.
 */
export default function DishFooter({
  qty,
  setQty,
  maxQty,
  left,
  price,
  onAdd,
  unavailable,
}: {
  qty: number;
  setQty: Dispatch<SetStateAction<number>>;
  maxQty: number;
  left: number | null;
  price: string;
  onAdd: () => void;
  unavailable?: string;
}) {
  const t = useTranslations("guided.dish");
  const cap = left === null ? maxQty : Math.min(maxQty, Math.max(1, left));
  const blocked = !!unavailable || (left !== null && (left === 0 || qty > left));
  return (
    <div className="flex-none border-t border-ojo-line bg-ojo-black px-5 pb-[max(var(--ojo-safe-bottom),0.75rem)] pt-3 md:px-7">
      {unavailable && (
        <p
          className="mb-2 text-sm font-semibold text-ojo-ember"
          role="status"
          data-testid="guided-dish-not-today"
        >
          {unavailable}
        </p>
      )}
      {!unavailable && left !== null && qty >= left && (
        <p
          className="mb-2 text-sm font-semibold text-ojo-ember"
          role="status"
          data-testid="guided-dish-left"
        >
          {left === 0 ? t("sold_out") : t("only_left", { count: left })}
        </p>
      )}
      <div className="mb-3 flex items-center justify-between">
        <span className="text-sm text-ojo-cream/80">{t("quantity")}</span>
        <div className="flex items-center gap-3">
          <button
            type="button"
            onClick={() => setQty((q) => Math.max(1, q - 1))}
            disabled={qty <= 1}
            aria-label={t("fewer")}
            className={QTY_BUTTON}
          >
            <Minus className="h-5 w-5" aria-hidden />
          </button>
          <output
            className="w-8 text-center text-xl font-semibold tabular-nums text-ojo-cream"
            aria-live="polite"
          >
            {qty}
          </output>
          <button
            type="button"
            onClick={() => setQty((q) => Math.min(cap, q + 1))}
            disabled={qty >= cap}
            aria-label={t("more_qty")}
            className={QTY_BUTTON}
          >
            <Plus className="h-5 w-5" aria-hidden />
          </button>
        </div>
      </div>
      <button
        type="button"
        onClick={onAdd}
        disabled={blocked || undefined}
        data-testid="guided-add"
        className={blocked ? `${ADD_BUTTON} cursor-not-allowed opacity-40` : ADD_BUTTON}
      >
        <span className="min-w-0 text-left [overflow-wrap:anywhere]">
          {t("add_to_order")}
        </span>
        <span className="flex-none tabular-nums">{price}</span>
      </button>
    </div>
  );
}
