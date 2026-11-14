"use client";

import { useId, useState } from "react";
import dynamic from "next/dynamic";
import { useLocale, useTranslations } from "next-intl";
import { ChevronLeft, Loader2, X } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import StepType from "@/components/public/guided/StepType";
import {
  DishSheet,
  StepAccounts,
  StepReview,
} from "@/components/public/guided/lazy-steps";
import { adminDeliveryFee, orderTotal } from "@/lib/delivery-fee-pure";
import { accountNames } from "@/lib/guided-reservation-pure";
import { forBranch, portionLimitsApply } from "@/lib/menu-portions-pure";
import { useMenuPortions } from "@/lib/order-flow/use-menu-portions";
import { usePanelDish } from "@/lib/order-flow/use-panel-dish";
import { usePanelOrder } from "@/lib/order-flow/use-panel-order";
import { paymentMethodOf } from "@/lib/order-flow-pure";
import type { MenuItem } from "@/lib/types";
import { formatMoney } from "@/lib/utils";
import PanelMenu from "./PanelMenu";
import PanelStepCharge from "./PanelStepCharge";
import PanelStepData from "./PanelStepData";

/** El cuadro «Cobrar» (3.3) baja recién al cobrar. */
const ChargeDialog = dynamic(() => import("../../order-card/ChargeDialog"));

/** F-257: lo que muestra y manda «Cobrar», fijo desde que se abre. */
type ChargeView = { total: number; service: number; pct: number };

/**
 * «Nueva orden» del panel con el pedido guiado (6.1, parte C, docs/42): los
 * mismos pasos y la misma pantalla del plato que la web, dentro de una
 * ventana del panel, con lo propio del personal: cualquier forma de pago,
 * guardar sin cobrar o cobrar al momento («Cobrar»), y la reserva por
 * teléfono con sus cuentas y lo que ya se pagó. El estado vive en
 * `usePanelOrder`; queda montado al cerrar (lo escrito sigue al volver).
 * Platos agotados al elegir (28-oct): con lo que queda de cada plato
 * (`useMenuPortions`), la carta marca «Agotado» y el plato no deja pasar de lo
 * que alcanza; en una reserva no hay tope (su stock se descuenta el día que la
 * cocina la empieza). La base decide igual al guardar. Desde F-247 la pantalla
 * del plato y sus topes viven en `usePanelDish`, que comparte «Agregar
 * platos» de la tarjeta. Desde F-257 (D74), «Cobrar y guardar» pide primero a
 * la base el servicio de las líneas y abre «Cobrar» con el total que se cobra
 * (platos + servicio + envío); `create_order` recibe ese total y no cobra
 * otro.
 */
export default function PanelOrderPanel({
  items,
  open,
  onClose,
}: {
  items: MenuItem[];
  open: boolean;
  onClose: () => void;
}) {
  const t = useTranslations("admin.guided_order");
  const locale = useLocale();
  const titleId = useId();
  const stock = useMenuPortions(open);
  const g = usePanelOrder(onClose, () => void stock.refresh());
  const { details, set } = g.order;
  // D117: las porciones de la sucursal donde se registra la orden.
  const limits = portionLimitsApply(g.orderType)
    ? forBranch(stock.all, g.branchId)
    : null;
  const picker = usePanelDish(items, g.lines, limits, stock.refresh);
  const [charging, setCharging] = useState<ChargeView | null>(null);
  const reserva = g.orderType === "reserva";
  const accounts =
    reserva && g.plan.split ? accountNames(g.plan, g.customer.name) : undefined;
  const specialsOpen = reserva && details.peopleCount >= g.config.specialsMinPeople;
  const total = orderTotal(g.total, adminDeliveryFee(details));
  const count = g.lines.reduce((s, l) => s + l.quantity, 0);
  const isMenu = g.step === "carta";

  /** F-257 (D74): con el servicio que calculó la base, abre «Cobrar». */
  async function openCharge() {
    const quote = await g.quoteService();
    if (!quote) return;
    setCharging({
      service: quote.serviceCharge,
      pct: quote.serviceChargePct,
      total: orderTotal(g.total + quote.serviceCharge, adminDeliveryFee(details)),
    });
  }

  function onNext() {
    const error = g.next();
    if (error) toast.error(t(`errors.${error}`));
  }

  const nextLabel =
    g.step === "carta"
      ? count > 0
        ? t("to_order", { count })
        : reserva
          ? t("next")
          : t("empty_order")
      : g.step === "pedido"
        ? t("to_charge")
        : g.step === "datos" && !reserva
          ? t("to_menu")
          : g.step === "cuentas"
            ? t("to_menu")
            : t("next");

  return (
    <>
      <Dialog
        open={open}
        // Con el plato abierto, Esc cierra el plato y no la orden.
        onClose={() => {
          if (!picker.dish) onClose();
        }}
        labelledBy={titleId}
        panelClassName="w-full md:max-w-5xl bg-ojo-black border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden"
      >
        <div className="flex flex-none items-start gap-3 border-b border-ojo-line p-4 md:p-5">
          {g.progress.current > 1 && (
            <button
              type="button"
              onClick={g.back}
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
            <h2 className="mt-1 font-display text-xl text-ojo-cream md:text-2xl">
              {t(`titles.${g.step}`)}
            </h2>
            <p className="mt-0.5 text-xs text-ojo-cream/70">
              {t("step_of", g.progress)} · {t(`steps.${g.step}`)}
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
          className={`min-h-0 flex-1 overflow-y-auto overscroll-contain ${isMenu ? "py-4" : "p-4 md:p-6"}`}
          data-testid="panel-order-body"
        >
          {g.step === "tipo" && <StepType value={g.orderType} onChoose={g.chooseType} />}
          {g.step === "datos" && <PanelStepData g={g} />}
          {g.step === "cuentas" && (
            <StepAccounts
              plan={g.plan}
              onChange={g.setPlan}
              holder={g.customer.name.trim()}
            />
          )}
          {isMenu && (
            <PanelMenu
              items={items}
              lines={g.lines}
              specialsOpen={specialsOpen}
              accounts={accounts}
              active={g.plan.active}
              onPickAccount={(active) => g.setPlan({ ...g.plan, active })}
              onOpenDish={picker.open}
              soldOut={picker.soldOut}
              reservationAt={
                details.orderType === "reserva" ? details.reservationAt : undefined
              }
            />
          )}
          {g.step === "pedido" && (
            <StepReview
              cart={g.lines}
              details={details}
              set={set}
              itemsTotal={g.total}
              deliveryFee={
                details.orderType === "domicilio" ? adminDeliveryFee(details) : null
              }
              total={total}
              servicePct={g.servicePct}
              onMore={() => g.goTo("carta")}
              accounts={accounts}
              actions={g.actions}
              retentionDays={g.config.contactRetentionDays}
            />
          )}
          {g.step === "cobro" && <PanelStepCharge g={g} />}
        </div>

        {g.step !== "tipo" && (
          <div
            className="flex-none space-y-2 border-t border-ojo-line bg-ojo-charcoal p-4 md:px-6"
            data-testid="new-order-footer"
          >
            <div className="flex items-baseline justify-between gap-3">
              <span className="text-sm text-ojo-cream/70">{t("total")}</span>
              <span className="font-display text-2xl tabular-nums text-ojo-cream">
                {formatMoney(total, locale)}
              </span>
            </div>
            {g.step !== "cobro" ? (
              <button
                type="button"
                onClick={onNext}
                disabled={isMenu && count === 0 && !reserva}
                className={`${PRIMARY} w-full`}
                data-testid="panel-order-next"
              >
                {nextLabel}
              </button>
            ) : reserva ? (
              <button
                type="button"
                onClick={() => void g.saveReservation()}
                disabled={g.saving}
                className={`${PRIMARY} w-full`}
              >
                {g.saving && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
                {g.saving ? t("saving") : t("save_reservation")}
              </button>
            ) : (
              <div className="grid gap-2 sm:grid-cols-2">
                <button
                  type="button"
                  onClick={() => void g.saveOrder(null)}
                  disabled={g.saving || g.quoting}
                  className={`${BUTTON} w-full text-sm`}
                >
                  {g.saving && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
                  {t("save_preparing")}
                </button>
                <button
                  type="button"
                  onClick={() => void openCharge()}
                  disabled={g.saving || g.quoting}
                  className={`${PRIMARY} w-full`}
                >
                  {g.quoting && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
                  {t("charge_and_save")}
                </button>
              </div>
            )}
          </div>
        )}
      </Dialog>

      {picker.dish && (
        <DishSheet
          item={picker.dish}
          addonOptions={picker.addonOptions}
          consent={details.healthConsent}
          onConsent={(v) => set("healthConsent", v)}
          onClose={picker.close}
          account={accounts ? g.plan.active : 0}
          onAdd={g.addLine}
          unitsLeft={picker.unitsLeft}
          retentionDays={g.config.contactRetentionDays}
        />
      )}
      {/* Encima de la orden: el cuadro «Cobrar» es otra ventana (ui/Dialog lleva la pila). */}
      {charging && (
        <ChargeDialog
          total={charging.total}
          serviceCharge={charging.service}
          servicePct={charging.pct}
          branchRule={g.billingRule}
          orderType={details.orderType}
          method={paymentMethodOf(details.payment)}
          initial={{
            type: "consumidor_final",
            id: "",
            name: g.customer.name,
            email: "",
            address: "",
          }}
          onClose={() => setCharging(null)}
          onConfirm={(choice) => g.saveOrder(choice)}
        />
      )}
    </>
  );
}
