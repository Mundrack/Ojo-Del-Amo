"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatCap } from "@/lib/billing-rule-pure";
import { deliveryFeeFor } from "@/lib/delivery-fee-pure";
import { addonItems } from "@/lib/guided-menu-pure";
import type { GuidedStep, StepError } from "@/lib/guided-order-pure";
import { useGuidedOrder } from "@/lib/guided-order/use-guided-order";
import { useMoney } from "@/lib/i18n/use-format";
import { isOnDay, localDateWeekday } from "@/lib/menu-days-pure";
import { portionLimitsApply, soldOutLimiter } from "@/lib/menu-portions-pure";
import { loadSavedAllergens, useSavedAllergens } from "@/lib/my-allergens";
import { findWantedItem } from "@/lib/order-flow-pure";
import { useMenuSoldOut } from "@/lib/order-flow/use-menu-sold-out";
import { useModuleEnabled } from "@/lib/order-flow/use-module-enabled";
import {
  RESERVATION_WINDOW_VALUES,
  reservationInstant,
} from "@/lib/reservation-window-pure";
import type { MenuItem } from "@/lib/types";
import { useQuitoWeekday } from "@/lib/use-quito-weekday";
import { formatDate } from "@/lib/utils";
import { parseKnownOrderType } from "@/lib/validation";
import { GuidedErrorProvider, useGuidedErrors } from "./field-error";
import GuidedFooter from "./GuidedFooter";
import GuidedHeader from "./GuidedHeader";
import GuidedStepBody from "./GuidedStepBody";
import { DishSheet } from "./lazy-steps";

/** Cuánto se ve un aviso de error; el de «se agotó» es largo y dura más. */
const TOAST_MS = 5000;
const OUT_OF_STOCK_TOAST_MS = 9000;

/**
 * El texto del botón de seguir en cada paso (los demás dicen «Seguir»). En la
 * reserva, después del titular vienen las cuentas y de ahí la carta (6.1 B).
 */
const NEXT_LABEL: Partial<Record<GuidedStep, string>> = {
  mesa: "to_menu",
  retiro: "to_menu",
  direccion: "to_menu",
  cuentas: "to_menu",
  pedido: "to_payment",
};

/**
 * El pedido guiado (6.1, docs/42): una decisión por pantalla, con «Atrás», la
 * barra de avance y el botón de seguir siempre a la vista. El estado y las
 * reglas viven en `useGuidedOrder` y `lib/guided-order-pure.ts`; cada paso es
 * su propio componente (`GuidedStepBody`). El pedido lo crea `create_order`
 * (docs/03); la reserva por cuentas, `create_reservation` (6.1 B).
 */
export default function GuidedOrder({
  items,
  degraded = false,
}: {
  items: MenuItem[];
  degraded?: boolean;
}) {
  const t = useTranslations("guided");
  const tOrder = useTranslations("order");
  const tCheckout = useTranslations("checkout");
  const locale = useLocale();
  const money = useMoney();
  const params = useSearchParams();
  // D112: solo un tipo real salta la elección del tipo; uno que no existe
  // (`?tipo=delivery`) abre el primer paso, sin elegir nada.
  const g = useGuidedOrder(parseKnownOrderType(params.get("tipo")), degraded);
  const { details, set } = g.order;
  const mapEnabled = useModuleEnabled("module_mapa");
  const addonOptions = useMemo(() => addonItems(items), [items]);
  const hasSpecials = useMemo(
    () => items.some((i) => i.reservation_only && i.is_active),
    [items]
  );
  const manyBranches = g.config.branches.length > 1;
  const [dish, setDish] = useState<MenuItem | null>(null);
  const [wanted, setWanted] = useState(() => findWantedItem(items, params.get("item")));
  const [busy, setBusy] = useState(false);
  // B6.8: el aviso de un campo se marca en el campo (y el foco va ahí).
  const errors = useGuidedErrors(g.step);
  const capText = g.rule ? `${formatCap(g.rule.finalConsumerCap, locale)} USD` : "";
  const reserva = g.orderType === "reserva";
  // 6.5 (B6.3): con sesión, las alergias guardadas en la cuenta (si el dueño
  // encendió la opción) abren ya marcadas en cada plato.
  const saved = useSavedAllergens();
  const userId = g.checkout.userId;
  useEffect(() => {
    if (userId) void loadSavedAllergens(userId);
  }, [userId]);

  // `?item=` (desde /menu): el plato se abre al llegar a la carta.
  const shown = dish ?? (g.step === "carta" ? wanted : null);
  function closeDish() {
    setDish(null);
    setWanted(null);
  }
  // F-244: lo agotado se lee al llegar a la carta (la carta viene en caché);
  // en una reserva no hay tope (se descuenta el día que la cocina la empieza).
  const limitsApply = portionLimitsApply(g.orderType);
  // D117: lo agotado en el local elegido; a domicilio, la principal (la web
  // no sabe todavía qué local entrega).
  const limits = useMenuSoldOut(
    limitsApply && (g.step === "carta" || shown !== null),
    g.orderType === "domicilio" ? null : g.branch?.id
  );
  const sold = limitsApply ? limits.soldOut : null;
  // D126: un plato fuera de su día no se pide; el día es el de la reserva u hoy.
  const today = useQuitoWeekday();
  const serveDay = reserva ? localDateWeekday(details.reservationAt) : today;
  const notOnDay = (item: MenuItem) =>
    serveDay !== null && !isOnDay(item, serveDay) ? ("block" as const) : undefined;

  // Al cambiar de paso, arriba de la página. Al montar no (F-483): la página
  // ya abre arriba, y el pedido guiado hidrata en su propio Suspense, a veces
  // después del resto; quien ya había bajado volvía de golpe arriba.
  const shownStep = useRef(g.step);
  useEffect(() => {
    if (shownStep.current === g.step) return;
    shownStep.current = g.step;
    window.scrollTo({ top: 0, behavior: "auto" });
  }, [g.step]);

  function errorText(error: StepError): string {
    const values = { ...RESERVATION_WINDOW_VALUES, cap: capText };
    if (t.has(`errors.${error}`)) return t(`errors.${error}`, values);
    if (tOrder.has(error)) return tOrder(error, values);
    return tCheckout(error, values);
  }

  async function onNext() {
    if (g.step !== "confirmar") {
      const error = g.next();
      if (error && !errors.show(error, errorText(error))) toast.error(errorText(error));
      return;
    }
    setBusy(true);
    const failure = await g.submit();
    setBusy(false);
    if (!failure) return;
    if (typeof failure === "string") {
      if (!errors.show(failure, errorText(failure))) toast.error(errorText(failure));
      return;
    }
    toast.error(failure.message, {
      duration: failure.outOfStock ? OUT_OF_STOCK_TOAST_MS : TOAST_MS,
    });
    // Lo que se acabó sale «Agotado» al volver a la carta.
    if (failure.outOfStock) void limits.refresh();
  }

  const count = g.cart.reduce((s, l) => s + l.quantity, 0);
  const isMenu = g.step === "carta";
  const footer = (() => {
    if (g.step === "tipo") return null;
    if (isMenu) {
      return {
        label: count > 0 ? t("next.to_order", { count }) : t("next.empty_order"),
        amount: money(g.itemsTotal),
        disabled: count === 0,
      };
    }
    if (g.step === "confirmar") {
      return {
        label: busy
          ? t("next.sending")
          : t(`next.${reserva ? "confirm_reservation" : "confirm_order"}`),
        // En una reserva se paga hoy el anticipo (6.1 B).
        amount: money(reserva ? g.advance : g.total),
        disabled: false,
      };
    }
    const amount =
      g.step === "anticipo"
        ? money(g.advance)
        : g.step === "pedido" || g.step === "pago"
          ? money(g.total)
          : undefined;
    return {
      label: t(`next.${NEXT_LABEL[g.step] ?? "default"}`),
      amount,
      disabled: false,
    };
  })();

  const place = (() => {
    if (g.orderType === "restaurante")
      return t("where.restaurante", { table: details.tableNumber ?? "—" });
    if (g.orderType === "domicilio")
      return t("where.domicilio", { address: details.address });
    if (reserva) {
      // La hora que se tecleó es de Ecuador (`reservationInstant`), también
      // si el navegador está en otra zona (D109).
      const at = reservationInstant(details.reservationAt);
      const date = at ? formatDate(at.toISOString(), locale) : "";
      return t("where.reserva", { date, people: details.peopleCount });
    }
    return t("where.para_llevar");
  })();
  // Con varios locales, también dónde (6.1). A domicilio lo dice el mapa: el
  // más cercano al punto, que elige la base (22-oct).
  const where =
    manyBranches && g.branch && g.orderType !== "domicilio"
      ? `${place} · ${g.branch.name}`
      : place;

  return (
    <div className="pt-20 md:pt-28">
      {degraded && (
        <p
          role="alert"
          className="mx-auto mb-4 max-w-3xl rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember"
        >
          {tOrder("degraded_notice")}
        </p>
      )}
      <GuidedHeader
        title={t(`titles.${g.step}`)}
        subtitle={t(`subtitles.${g.step}`)}
        stepLabel={t(`steps.${g.step}`)}
        current={g.progress.current}
        total={g.progress.total}
        onBack={g.progress.current > 1 ? g.back : undefined}
        wide={isMenu}
      />

      <GuidedErrorProvider value={errors.value}>
        <GuidedStepBody
          g={g}
          items={items}
          where={where}
          capText={capText}
          deliveryFee={deliveryFeeFor(details)}
          mapEnabled={mapEnabled}
          hasSpecials={hasSpecials}
          onOpenDish={setDish}
          soldOut={sold ? (item) => sold.has(item.id) : undefined}
          notOnDay={notOnDay}
        />
      </GuidedErrorProvider>

      {footer && (
        <GuidedFooter
          label={footer.label}
          amount={footer.amount}
          disabled={footer.disabled}
          busy={busy}
          onClick={onNext}
          wide={isMenu}
        />
      )}

      {shown && (
        <DishSheet
          item={shown}
          addonOptions={addonOptions}
          consent={details.healthConsent}
          onConsent={(v) => set("healthConsent", v)}
          onClose={closeDish}
          account={reserva && g.plan.split ? g.plan.active : 0}
          savedAllergens={saved.allergens}
          unitsLeft={sold ? soldOutLimiter(sold, shown.id) : undefined}
          soldOut={sold?.has(shown.id) ?? false}
          notOnDay={
            notOnDay(shown) === "block" ? (reserva ? "that_day" : "today") : undefined
          }
          retentionDays={g.config.contactRetentionDays}
        />
      )}
    </div>
  );
}
