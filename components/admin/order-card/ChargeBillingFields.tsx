"use client";

import { useRef } from "react";
import { useTranslations } from "next-intl";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import {
  BILLING_ADDRESS_MAX,
  BILLING_EMAIL_MAX,
  BILLING_NAME_MAX,
  type ChargeBilling,
} from "@/lib/billing-rule-pure";
import {
  mergeBuyerData,
  type BuyerData,
  type BuyerField,
  type TouchedFields,
} from "@/lib/billing-lookup-pure";
import { useBuyerLookup } from "@/lib/order-flow/use-buyer-lookup";

/** Dígitos de un RUC: el tope del campo de la cédula o el RUC. */
const RUC_DIGITS = 13;

/**
 * El comprobante del cuadro de cobro (fila 3.3): consumidor final o factura
 * con los datos del cliente. Por encima del tope (`overCap`), consumidor
 * final no se puede elegir y la ayuda dice por qué; la base lo exige igual
 * (`billing_required`).
 *
 * Con `lookupBuyer` (el cuadro «Cobrar»; pedido del dueño del 28-oct), al
 * completar la cédula o el RUC trae los datos de la última factura de ese
 * comprador (`billing_buyer_lookup`) y llena solo lo que la caja no escribió
 * en este cuadro, con un aviso para revisarlos.
 */
export default function ChargeBillingFields({
  value,
  onChange,
  overCap,
  capText,
  lookupBuyer = false,
}: {
  value: ChargeBilling;
  onChange: (next: ChargeBilling) => void;
  overCap: boolean;
  /** El tope como se lee («50» o «50,50»). */
  capText: string;
  /** Traer los datos del comprador por su cédula (solo quien cobra). */
  lookupBuyer?: boolean;
}) {
  const t = useTranslations("admin.orders.charge");
  const set = (patch: Partial<ChargeBilling>) => onChange({ ...value, ...patch });
  // Lo que la caja escribió a mano en este cuadro: la consulta no lo pisa.
  const touched = useRef<TouchedFields>({});
  const lookup = useBuyerLookup((buyer: BuyerData) => {
    if (value.type !== "factura") return false;
    const merged = mergeBuyerData(value, buyer, touched.current);
    if (merged.filled.length > 0) onChange(merged.billing);
    return merged.filled.length > 0;
  });
  const typeIn = (field: BuyerField, text: string) => {
    touched.current = { ...touched.current, [field]: true };
    const patch: Partial<ChargeBilling> = {};
    patch[field] = text;
    set(patch);
  };
  const option = (type: ChargeBilling["type"], label: string, disabled = false) => (
    <label className="flex items-center gap-2 text-sm text-ojo-cream">
      <input
        type="radio"
        name="charge-billing-type"
        value={type}
        checked={value.type === type}
        disabled={disabled}
        onChange={() => set({ type })}
        className="accent-ojo-gold"
      />
      {label}
    </label>
  );

  return (
    <fieldset className="space-y-2">
      <legend className={LABEL}>{t("receipt_label")}</legend>
      {option("consumidor_final", t("final_consumer"), overCap)}
      {overCap && (
        <p className="text-xs text-ojo-warn" data-testid="charge-over-cap">
          {t("final_consumer_blocked", { cap: capText })}
        </p>
      )}
      {option("factura", t("with_data"))}
      {value.type === "factura" && (
        <div className="space-y-2 pt-1">
          <label className={LABEL}>
            {t("id")}
            <input
              value={value.id}
              onChange={(e) => {
                set({ id: e.target.value });
                if (lookupBuyer) lookup.request(e.target.value);
              }}
              inputMode="numeric"
              maxLength={RUC_DIGITS}
              required
              className={FIELD}
            />
          </label>
          {lookup.notice?.kind === "filled" && (
            <p
              role="status"
              className="text-xs text-ojo-cream/70"
              data-testid="charge-buyer-filled"
            >
              {t("buyer_filled")}
            </p>
          )}
          {lookup.notice?.kind === "failed" && (
            <p
              role="alert"
              className="text-xs text-ojo-warn"
              data-testid="charge-buyer-error"
            >
              {lookup.notice.message}
            </p>
          )}
          <label className={LABEL}>
            {t("name")}
            <input
              value={value.name}
              onChange={(e) => typeIn("name", e.target.value)}
              maxLength={BILLING_NAME_MAX}
              required
              className={FIELD}
            />
          </label>
          <label className={LABEL}>
            {t("email")}
            <input
              type="email"
              value={value.email}
              onChange={(e) => typeIn("email", e.target.value)}
              maxLength={BILLING_EMAIL_MAX}
              className={FIELD}
            />
          </label>
          <label className={LABEL}>
            {t("address")}
            <input
              value={value.address}
              onChange={(e) => typeIn("address", e.target.value)}
              maxLength={BILLING_ADDRESS_MAX}
              className={FIELD}
            />
          </label>
        </div>
      )}
    </fieldset>
  );
}
