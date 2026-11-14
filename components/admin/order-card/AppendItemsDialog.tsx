"use client";

import { useId, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { ChevronLeft, Loader2, X } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import PanelMenu from "@/components/admin/order/guided/PanelMenu";
import { DishSheet } from "@/components/public/guided/lazy-steps";
import { useGuidedConfig } from "@/lib/guided-order/use-guided-config";
import { portionLimitsApply } from "@/lib/menu-portions-pure";
import { useMenuPortions } from "@/lib/order-flow/use-menu-portions";
import { usePanelDish } from "@/lib/order-flow/use-panel-dish";
import type { MenuItem, Order } from "@/lib/types";
import { formatMoney, formatNumber } from "@/lib/utils";
import AppendItemsLines from "./AppendItemsLines";
import { useAppendItems } from "./use-append-items";

/** Sin la carta, la pantalla del plato no tiene qué ofrecer en «Agrégale». */
const NO_MENU: MenuItem[] = [];
/** Un ticket no tiene cuentas: la carta no muestra «Pidiendo para». */
const SINGLE_ACCOUNT = 0;
/** `detail` de un clic suelto; el segundo de un doble clic trae 2. */
const SINGLE_CLICK = 1;

/**
 * «Agregar platos» a un ticket sin cobrar (F-247, pedido del dueño del
 * 28-oct): la mesa o el pedido para llevar que se guardó «sin cobrar» sigue
 * pidiendo y todo se cobra una vez. Primero la carta de «Nueva orden»
 * (`PanelMenu` y la pantalla del plato, con «Agotado» y «Solo quedan N»,
 * contando lo elegido aquí); después el repaso, con la cantidad, quitar y
 * el monto, y «Agregar a la orden». La carta es la que la página ya cargó
 * para «Nueva orden» (sin acción de servidor, docs/00 §2). La base lo suma
 * con los precios, el stock y las reglas de `create_order`
 * (`append_order_items`); si ya se había servido, vuelve a la cocina.
 */
export default function AppendItemsDialog({
  order,
  menu,
  onClose,
  onDone,
  onStale,
}: {
  order: Pick<
    Order,
    "id" | "order_type" | "customer_name" | "table_number" | "total" | "branch_id"
  >;
  /** La carta de la página; null si no se pudo leer (la de respaldo no sirve para pedir, C11). */
  menu: MenuItem[] | null;
  onClose: () => void;
  /** La base agregó los platos: avisa con este texto y pone la lista al día. */
  onDone: (message: string) => void;
  /**
   * La orden cambió en otra pantalla, no se sabe si se agregó o falta la
   * carta: la página se pone al día (la lista y, con ella, la carta).
   */
  onStale: () => void;
}) {
  const t = useTranslations("admin.orders.append");
  const tCard = useTranslations("admin.orders.card");
  const locale = useLocale();
  const titleId = useId();
  const [review, setReview] = useState(false);
  // D117: las porciones de la sucursal de la orden (create_order saca de ahí).
  const stock = useMenuPortions(true, order.branch_id);
  // F-338: el plazo que dice el permiso de salud de la pantalla del plato.
  const config = useGuidedConfig();
  const a = useAppendItems(order, {
    done: (message) => {
      onDone(message);
      onClose();
    },
    stale: onStale,
    stockChange: () => void stock.refresh(),
  });
  const limits = portionLimitsApply(order.order_type) ? stock.portions : null;
  const picker = usePanelDish(menu ?? NO_MENU, a.lines, limits, stock.refresh);
  // Qué orden es: la mesa y el nombre, como en la tarjeta.
  const heading =
    order.order_type === "restaurante" && order.table_number != null
      ? `${tCard("table", { number: order.table_number })} · ${order.customer_name}`
      : order.customer_name;

  return (
    <>
      <Dialog
        open
        // Con el plato abierto, Esc cierra el plato y no el cuadro.
        onClose={() => {
          if (!picker.dish) onClose();
        }}
        labelledBy={titleId}
        panelClassName="w-full md:max-w-5xl bg-ojo-black border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden"
      >
        <div className="flex flex-none items-start gap-3 border-b border-ojo-line p-4 md:p-5">
          {review && (
            <button
              type="button"
              onClick={() => setReview(false)}
              aria-label={t("back")}
              className="grid h-11 w-11 flex-none place-items-center rounded-full border border-ojo-line text-ojo-cream"
            >
              <ChevronLeft className="h-5 w-5" aria-hidden />
            </button>
          )}
          <div className="min-w-0 flex-1">
            <p
              id={titleId}
              className="text-[10px] uppercase tracking-[0.3em] text-ojo-gold md:text-xs"
            >
              {t("title")}
            </p>
            <h2 className="mt-1 font-display text-xl text-ojo-cream [overflow-wrap:anywhere] md:text-2xl">
              {heading}
            </h2>
            <p className="mt-0.5 text-xs text-ojo-cream/70">
              {t("current_total", { total: formatMoney(order.total, locale) })} ·{" "}
              {t(review ? "step_review" : "step_menu")}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label={t("close")}
            className="grid h-11 w-11 flex-none place-items-center rounded-full border border-ojo-line text-ojo-cream/70"
          >
            <X className="h-4 w-4" aria-hidden />
          </button>
        </div>

        <div
          className={`min-h-0 flex-1 overflow-y-auto overscroll-contain ${review ? "p-4 md:p-6" : "py-4"}`}
          data-testid="append-items-body"
        >
          {review ? (
            <AppendItemsLines
              lines={a.lines}
              actions={a.actions}
              onMore={() => setReview(false)}
            />
          ) : menu === null ? (
            // Reintentar vuelve a cargar la página, y con ella la carta.
            <div role="alert" className="px-4 py-10 text-center md:px-6">
              <p className="text-sm text-ojo-cream/80">{t("menu_failed")}</p>
              <button
                type="button"
                onClick={onStale}
                className={`${BUTTON} mt-3 text-sm`}
              >
                {t("retry")}
              </button>
            </div>
          ) : (
            <PanelMenu
              items={menu}
              lines={a.lines}
              specialsOpen={false}
              active={SINGLE_ACCOUNT}
              onPickAccount={() => undefined}
              onOpenDish={picker.open}
              soldOut={picker.soldOut}
            />
          )}
        </div>

        <div
          className="flex-none space-y-2 border-t border-ojo-line bg-ojo-charcoal p-4 md:px-6"
          data-testid="append-items-footer"
        >
          <div className="flex items-baseline justify-between gap-3">
            <span className="text-sm text-ojo-cream/70">{t("amount")}</span>
            <span
              className="font-display text-2xl tabular-nums text-ojo-cream"
              data-testid="append-items-amount"
            >
              {formatMoney(a.amount, locale)}
            </span>
          </div>
          {a.servicePct !== null && (
            <p className="text-xs text-ojo-cream/70">
              {t("service_note", { pct: formatNumber(a.servicePct, locale) })}
            </p>
          )}
          {review ? (
            <button
              type="button"
              // «Ver lo que se agrega» estaba en el mismo lugar: el segundo
              // clic de un doble clic no agrega sin pasar por el repaso.
              onClick={(e) => {
                if (e.detail > SINGLE_CLICK) return;
                void a.save();
              }}
              disabled={a.saving || a.count === 0}
              className={`${PRIMARY} w-full`}
              data-testid="append-items-submit"
            >
              {a.saving && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
              {a.saving ? t("saving") : t("submit")}
            </button>
          ) : (
            <button
              type="button"
              onClick={() => setReview(true)}
              disabled={a.count === 0}
              className={`${PRIMARY} w-full`}
              data-testid="append-items-next"
            >
              {a.count > 0 ? t("to_review", { count: a.count }) : t("empty_order")}
            </button>
          )}
        </div>
      </Dialog>

      {picker.dish && (
        <DishSheet
          item={picker.dish}
          addonOptions={picker.addonOptions}
          consent={a.consent}
          onConsent={a.setConsent}
          onClose={picker.close}
          onAdd={a.addLine}
          unitsLeft={picker.unitsLeft}
          retentionDays={config.contactRetentionDays}
        />
      )}
    </>
  );
}
