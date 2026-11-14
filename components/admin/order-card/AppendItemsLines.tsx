"use client";

import { useTranslations } from "next-intl";
import { BUTTON } from "@/components/admin/branches/ui";
import ReviewLine, {
  REVIEW_LIST_CLASS,
  type LineActions,
} from "@/components/public/guided/ReviewLine";
import type { CartLine } from "@/lib/cart-store";

/**
 * El repaso de «Agregar platos» (F-247): lo que se suma a la orden antes de
 * mandarlo, con la misma línea de «Tu pedido» (`ReviewLine`: lo que se le
 * cambió a cada plato, sus porciones y sus alergias, la cantidad y quitar).
 * Los precios son orientativos: la base los pone al guardar.
 */
export default function AppendItemsLines({
  lines,
  actions,
  onMore,
}: {
  lines: CartLine[];
  actions: LineActions;
  /** Volver a la carta para elegir otro plato. */
  onMore: () => void;
}) {
  const t = useTranslations("admin.orders.append");
  return (
    <div className="space-y-4">
      <p className="text-sm text-ojo-cream/70">{t("hint")}</p>
      {lines.length === 0 ? (
        <p className="py-6 text-center text-sm text-ojo-cream/65">{t("empty")}</p>
      ) : (
        <ul className={REVIEW_LIST_CLASS} data-testid="append-items-lines">
          {lines.map((l) => (
            <ReviewLine key={l.id} line={l} actions={actions} />
          ))}
        </ul>
      )}
      <button type="button" onClick={onMore} className={`${BUTTON} w-full text-sm`}>
        {t("more_dishes")}
      </button>
    </div>
  );
}
