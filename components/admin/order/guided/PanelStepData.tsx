"use client";

import { useTranslations } from "next-intl";
import BranchPicker from "@/components/public/guided/BranchPicker";
import GuidedField, { FIELD_CLASS } from "@/components/public/guided/GuidedField";
import StepTable from "@/components/public/guided/StepTable";
import { StepDelivery, StepReservation } from "@/components/public/guided/lazy-steps";
import AdminLoyaltyPicker from "@/components/admin/loyalty/AdminLoyaltyPicker";
import PanelHoursWarning from "./PanelHoursWarning";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import type { PanelOrderState } from "@/lib/order-flow/use-panel-order";
import { useModuleEnabled } from "@/lib/order-flow/use-module-enabled";
import { EMPTY_CHECKOUT_FORM } from "@/lib/order-payload-pure";
import { reservationInputBounds } from "@/lib/reservation-window-pure";
import { ecuadorInputValue } from "@/lib/utils";

/** Topes de la base: nombre (120) y teléfono (30). */
const MAX_NAME = 120;
const MAX_PHONE = 30;

/**
 * Los datos de la orden en el panel (6.1, parte C): quién (el nombre; el
 * teléfono es opcional) y lo del tipo: la mesa, la dirección con el mapa y la
 * tarifa a mano, o el día y las personas de la reserva (que puede ser para
 * dentro de un rato). Con «Clientes» encendido, el cliente frecuente. Desde
 * D116, con dos o más sucursales donde la sesión registra pedidos, primero
 * la sucursal (sus mesas, su servicio y su tope). Desde D123, fuera del
 * horario avisa (ahora, o a la hora de la reserva) sin frenar la orden.
 */
export default function PanelStepData({ g }: { g: PanelOrderState }) {
  const t = useTranslations("admin.guided_order");
  const { details, set } = g.order;
  const mapEnabled = useModuleEnabled("module_mapa");
  const loyaltyEnabled = useModuleEnabled("module_clientes");
  const reserva = g.orderType === "reserva";
  // StepDelivery pide el contacto con el formulario de la web: aquí el del panel.
  const form = { ...EMPTY_CHECKOUT_FORM, name: g.customer.name, phone: g.customer.phone };
  const setField: SetCheckoutField = (key, value) => {
    if (key === "name" || key === "phone")
      g.setCustomer((c) => ({ ...c, [key]: String(value) }));
  };

  const contact = (
    <div className="grid gap-4 sm:grid-cols-2">
      <GuidedField label={t("customer")}>
        <input
          value={g.customer.name}
          onChange={(e) => g.setCustomer((c) => ({ ...c, name: e.target.value }))}
          maxLength={MAX_NAME}
          placeholder={t("customer_placeholder")}
          autoComplete="off"
          className={FIELD_CLASS}
          data-testid="panel-order-name"
        />
      </GuidedField>
      <GuidedField label={reserva ? t("phone_reservation") : t("phone")}>
        <input
          value={g.customer.phone}
          onChange={(e) => g.setCustomer((c) => ({ ...c, phone: e.target.value }))}
          maxLength={MAX_PHONE}
          inputMode="tel"
          placeholder="09…"
          autoComplete="off"
          className={FIELD_CLASS}
          data-testid="panel-order-phone"
        />
      </GuidedField>
    </div>
  );

  return (
    <div className="space-y-6">
      <PanelHoursWarning
        branchId={g.branchId}
        orderType={g.orderType}
        reservationAt={details.reservationAt}
      />
      <BranchPicker
        branches={g.branches}
        value={g.branchId}
        onChange={g.chooseBranch}
        label={t("branch")}
      />
      {g.orderType !== "domicilio" && contact}
      {loyaltyEnabled && !reserva && (
        <AdminLoyaltyPicker
          member={g.member}
          onChange={(picked) => {
            g.setMember(picked);
            if (picked && !g.customer.name.trim())
              g.setCustomer((c) => ({ ...c, name: picked.name }));
          }}
        />
      )}
      {g.orderType === "restaurante" && (
        <StepTable
          value={details.tableNumber}
          onChange={(n) => set("tableNumber", n)}
          count={g.tables}
        />
      )}
      {g.orderType === "domicilio" && (
        <>
          <StepDelivery
            details={details}
            set={set}
            mapEnabled={mapEnabled}
            form={form}
            setField={setField}
          />
          <GuidedField label={t("manual_fee")}>
            <input
              value={details.manualDeliveryFee}
              onChange={(e) => set("manualDeliveryFee", e.target.value)}
              inputMode="decimal"
              placeholder={t("manual_fee_placeholder")}
              className={FIELD_CLASS}
              data-testid="manual-delivery-fee"
            />
          </GuidedField>
        </>
      )}
      {reserva && (
        <StepReservation
          details={details}
          set={set}
          specialsMin={g.config.specialsMinPeople}
          bounds={{ min: ecuadorInputValue(), max: reservationInputBounds().max }}
        />
      )}
    </div>
  );
}
