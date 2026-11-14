"use client";

import { useLocale, useTranslations } from "next-intl";
import { groupOrderLines } from "@/lib/order-lines-pure";
import { formatMoney } from "@/lib/utils";
import type { Order, OrderItem } from "@/lib/types";
import { addedAfterCreation } from "./append-items-pure";

/** P5: unidades de esa línea que la cocina todavía tiene que rehacer. */
function remakeOf(order: Order, itemId: string | undefined): number {
  return (order.adjustments ?? [])
    .filter(
      (a) => a.kind === "remake" && a.status === "pendiente" && a.order_item_id === itemId
    )
    .reduce((sum, a) => sum + a.quantity, 0);
}

/** P6a: unidades de esa línea que se quitaron con su devolución. */
function removedOf(order: Order, itemId: string | undefined): number {
  return (order.adjustments ?? [])
    .filter((a) => a.kind === "removal" && a.order_item_id === itemId)
    .reduce((sum, a) => sum + a.quantity, 0);
}

/**
 * Los platos de la tarjeta: cada uno con sus cambios, su nota, las alergias de
 * quien lo come y lo de «Agrégale» debajo (6.1), más lo que se rehace o se
 * quitó (P5, P6a). Desde F-247, lo que se agregó después de crear la orden
 * lleva «Agregado», para que la cocina vea lo nuevo.
 */
export default function OrderCardLines({ order }: { order: Order }) {
  const items = order.items ?? [];
  if (items.length === 0) return null;
  return (
    <ul className="mt-4 space-y-1.5">
      {groupOrderLines(items).map(({ line, addons }) => (
        <li key={line.id} className="text-sm text-ojo-cream/80">
          <Line order={order} it={line} />
          {addons.length > 0 && (
            <ul className="mt-1 space-y-1 border-l border-ojo-gold/30 pl-3">
              {addons.map((addon) => (
                <li key={addon.id}>
                  <Line order={order} it={addon} addon />
                </li>
              ))}
            </ul>
          )}
        </li>
      ))}
    </ul>
  );
}

function Line({
  order,
  it,
  addon = false,
}: {
  order: Order;
  it: OrderItem;
  addon?: boolean;
}) {
  const t = useTranslations("admin.orders");
  const tAllergen = useTranslations("allergens");
  const locale = useLocale();
  const allergens = it.allergens ?? [];
  return (
    <div
      className="flex justify-between gap-3"
      data-testid={addon ? "order-line-addon" : undefined}
    >
      <span className="min-w-0 flex-1">
        <span className="block truncate">
          {addon && (
            <span className="text-ojo-gold" aria-label={t("card.addon")}>
              +{" "}
            </span>
          )}
          {it.quantity} × {it.name}
          {it.variant_label && (
            <span className="text-ojo-muted"> · {it.variant_label}</span>
          )}
          {it.line_kind === "quitada" && (
            <span
              className="ml-2 rounded-full border border-ojo-danger/50 px-2 text-[11px] text-ojo-danger"
              data-testid="order-line-removed"
            >
              {t("card.removed")}
            </span>
          )}
          {it.line_kind === "cortesia" && (
            <span className="ml-2 rounded-full border border-ojo-gold/50 px-2 text-[11px] text-ojo-gold">
              {t("card.courtesy")}
            </span>
          )}
          {!addon && addedAfterCreation(order, it) && (
            <span
              className="ml-2 rounded-full border border-ojo-info/50 px-2 text-[11px] text-ojo-info"
              data-testid="order-line-added"
            >
              {t("card.added_later")}
            </span>
          )}
        </span>
        {/* 6.1: las alergias de quien come este plato (dato de salud, con permiso) */}
        {allergens.length > 0 && (
          <span
            className="mt-0.5 inline-block rounded-md border border-ojo-ember/50 bg-ojo-ember/10 px-1.5 text-xs text-ojo-ember [overflow-wrap:anywhere]"
            data-testid="order-line-allergens"
          >
            {t("card.line_allergies", {
              list: allergens.map((a) => tAllergen(a)).join(", "),
            })}
          </span>
        )}
        {/* P6a: lo que se quitó de esta línea con su devolución */}
        {it.line_kind !== "quitada" && removedOf(order, it.id) > 0 && (
          <span className="block text-xs text-ojo-cream/65" data-testid="order-removed">
            {t("card.removed_units", { quantity: removedOf(order, it.id) })}
          </span>
        )}
        {/* P5: lo que la cocina tiene que rehacer de esta línea */}
        {remakeOf(order, it.id) > 0 && (
          <span className="block text-xs text-ojo-warn" data-testid="order-remake">
            {t("card.remake_pending", { quantity: remakeOf(order, it.id) })}
          </span>
        )}
        {/* H28: los cambios de ingredientes, tal como los guardó la base */}
        {it.modifiers_label && (
          <span className="block text-xs text-ojo-gold/90">{it.modifiers_label}</span>
        )}
        {/* Nota por ítem: cocina la necesita ("sin cebolla", "término medio") */}
        {it.notes && (
          <span className="block text-xs text-ojo-gold/90 italic">
            {t("card.item_note", { note: it.notes })}
          </span>
        )}
      </span>
      <span className="text-ojo-cream/70 flex-none">
        {formatMoney(it.subtotal, locale)}
      </span>
    </div>
  );
}
