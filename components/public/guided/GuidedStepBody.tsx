"use client";

import { useTranslations } from "next-intl";
import { serviceChargeNotice } from "@/lib/billing-rule-pure";
import { asksContactOn, paymentUnavailable } from "@/lib/guided-order-pure";
import { accountNames } from "@/lib/guided-reservation-pure";
import { reservationNote } from "@/lib/order-hours-pure";
import type { GuidedOrderState } from "@/lib/guided-order/use-guided-order";
import { ORDER_TYPES, type MenuItem } from "@/lib/types";
import OrderHoursNotice from "@/components/public/OrderHoursNotice";
import AccountChips from "./AccountChips";
import BranchPicker from "./BranchPicker";
import ContactFields from "./ContactFields";
import StepPickup from "./StepPickup";
import StepTable from "./StepTable";
import StepType from "./StepType";
import {
  BillingAccountsNote,
  StepAccounts,
  StepAdvance,
  StepBilling,
  StepConfirm,
  StepDelivery,
  StepMenu,
  StepPayment,
  StepReservation,
  StepReview,
} from "./lazy-steps";

/**
 * Lo que va en el centro de cada paso del pedido guiado (6.1, docs/42). La
 * cabecera, el botón de seguir y la pantalla del plato los pone
 * `GuidedOrder`; aquí, un paso a la vez.
 */
export default function GuidedStepBody({
  g,
  items,
  where,
  capText,
  deliveryFee,
  mapEnabled,
  hasSpecials,
  onOpenDish,
  soldOut,
  notOnDay,
}: {
  g: GuidedOrderState;
  items: MenuItem[];
  where: string;
  capText: string;
  deliveryFee: number | null;
  mapEnabled: boolean;
  hasSpecials: boolean;
  onOpenDish: (item: MenuItem) => void;
  /** F-244: si un plato de la carta está agotado (undefined: sin dato o en una reserva). */
  soldOut?: (item: MenuItem) => boolean;
  /** D126: el plato no se vende el día del pedido (hoy o el de la reserva). */
  notOnDay?: (item: MenuItem) => "block" | undefined;
}) {
  const tt = useTranslations("guided.types");
  const th = useTranslations("order_hours");
  const { details, set } = g.order;
  const { form, set: setField, consent, userId } = g.checkout;
  const { plan, setPlan } = g;
  const reserva = g.orderType === "reserva";
  // 6.1 B: con cuentas separadas, sus nombres (la carta, el pedido y confirmar).
  const accounts = reserva && plan.split ? accountNames(plan, form.name) : undefined;
  const step = g.step;
  const isMenu = step === "carta";
  // D82 (F-349): los tipos que la web no puede cobrar (sin cuenta para transferir).
  const unavailable = ORDER_TYPES.filter((type) =>
    paymentUnavailable(type, g.paymentOptions)
  );
  const typeOff =
    step !== "tipo" && g.orderType !== null && unavailable.includes(g.orderType);
  // D123: fuera del horario, la elección del tipo, la carta, el carrito y
  // confirmar lo dicen (y no se sigue al pago). La reserva se juzga por su
  // hora, en su paso. La regla vive en create_order.
  const hoursShown =
    !reserva && (step === "tipo" || isMenu || step === "pedido" || step === "confirmar");
  const note = reserva ? reservationNote(g.reservationHours) : null;
  const closedNote = !note
    ? null
    : note.key === "reservation_closed"
      ? th(note.key, { opens: note.opens, closes: note.closes })
      : th(note.key);

  return (
    <div className={isMenu ? "mt-5" : "mx-auto mt-6 w-full max-w-3xl px-4 md:px-8"}>
      {/* El tipo llegó por la dirección (?tipo=) o un borrador: se avisa antes de pedir datos. */}
      {typeOff && (
        <div className={isMenu ? "px-4 md:px-8 lg:mx-auto lg:max-w-7xl" : undefined}>
          <p
            role="status"
            className="mb-5 rounded-2xl border border-ojo-warn/50 p-3 text-sm text-ojo-warn"
            data-testid="guided-type-unavailable-notice"
          >
            {tt("unavailable")}
          </p>
        </div>
      )}
      {hoursShown && (
        <div className={isMenu ? "px-4 md:px-8 lg:mx-auto lg:max-w-7xl" : undefined}>
          <OrderHoursNotice hours={g.hours} hint className="mb-5" />
        </div>
      )}
      {step === "tipo" && (
        <StepType value={g.orderType} onChoose={g.chooseType} unavailable={unavailable} />
      )}
      {(step === "mesa" || step === "retiro" || step === "reserva") && (
        <BranchPicker
          branches={g.config.branches}
          value={g.branch?.id ?? null}
          onChange={g.chooseBranch}
        />
      )}
      {step === "mesa" && (
        <StepTable
          value={details.tableNumber}
          onChange={(n) => set("tableNumber", n)}
          count={g.tables}
        />
      )}
      {step === "retiro" && <StepPickup form={form} setField={setField} />}
      {step === "direccion" && (
        <StepDelivery
          details={details}
          set={set}
          mapEnabled={mapEnabled}
          form={form}
          setField={setField}
        />
      )}
      {step === "reserva" && (
        <StepReservation
          details={details}
          set={set}
          specialsMin={hasSpecials ? g.config.specialsMinPeople : null}
          closedNote={closedNote}
        />
      )}
      {step === "titular" && <ContactFields form={form} set={setField} />}
      {step === "cuentas" && (
        <StepAccounts plan={plan} onChange={setPlan} holder={form.name.trim()} />
      )}
      {isMenu && accounts && (
        <div className="px-4 md:px-8 lg:mx-auto lg:max-w-7xl">
          <AccountChips
            names={accounts}
            active={plan.active}
            onPick={(active) => setPlan({ ...plan, active })}
          />
        </div>
      )}
      {isMenu && (
        <StepMenu
          items={items}
          cart={g.cart}
          specialsOpen={g.specialsOpen}
          onOpenDish={onOpenDish}
          accounts={accounts}
          soldOut={soldOut}
          notOnDay={notOnDay}
        />
      )}
      {step === "pedido" && (
        <StepReview
          cart={g.cart}
          details={details}
          set={set}
          itemsTotal={g.itemsTotal}
          deliveryFee={deliveryFee}
          total={g.total}
          servicePct={serviceChargeNotice(g.rule, g.orderType)}
          onMore={() => g.goTo("carta")}
          accounts={accounts}
          retentionDays={g.config.contactRetentionDays}
        />
      )}
      {step === "pago" && g.orderType && (
        <StepPayment
          orderType={g.orderType}
          payment={details.payment}
          options={g.paymentOptions}
          onChange={(p) => set("payment", p)}
        />
      )}
      {step === "anticipo" && (
        <StepAdvance
          advance={plan.advance}
          onChange={(advance) => setPlan({ ...plan, advance })}
          total={g.itemsTotal}
          holder={form.name.trim()}
          split={plan.split}
        />
      )}
      {step === "comprobante" &&
        (accounts ? (
          <BillingAccountsNote names={accounts} capText={capText} />
        ) : (
          <StepBilling form={form} set={setField} overCap={g.overCap} capText={capText} />
        ))}
      {step === "confirmar" && (
        <StepConfirm
          where={where}
          cart={g.cart}
          total={g.total}
          details={details}
          form={form}
          setField={setField}
          askContact={asksContactOn(g.orderType) === "confirmar"}
          consent={consent}
          guest={!userId}
          receipt={g.receipt}
          reservation={reserva ? { advance: g.advance, accounts } : undefined}
        />
      )}
    </div>
  );
}
