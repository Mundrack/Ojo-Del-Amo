"use client";

import { useTranslations } from "next-intl";
import { MapPin } from "lucide-react";
import { deliveryFeeNote } from "@/lib/delivery-fee-pure";
import { useMoney } from "@/lib/i18n/use-format";
import type { OrderDetails } from "@/lib/order-flow-pure";
import type { SetDetail } from "@/lib/order-flow/use-order-details";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import DeliveryMapPicker from "@/components/public/order/DeliveryMapPicker";
import ContactFields from "./ContactFields";
import GuidedField, { FIELD_CLASS } from "./GuidedField";

/** Tope de la base para la dirección y la referencia (`create_order`). */
const MAX_ADDRESS = 300;

/**
 * Paso de la dirección (6.1): la dirección, una referencia, el pin en el mapa
 * (con `module_mapa`; cotiza el envío por distancia, DR22) y quién recibe.
 * La tarifa que vale la cobra `create_order`; aquí solo se muestra, y el
 * aviso del envío dice lo mismo que hará la base (`deliveryFeeNote`, F-337):
 * con el mapa apagado o sin tarifa, que se acuerda por WhatsApp, como
 * «Revisar».
 */
export default function StepDelivery({
  details,
  set,
  mapEnabled,
  form,
  setField,
}: {
  details: OrderDetails;
  set: SetDetail;
  mapEnabled: boolean;
  form: CheckoutForm;
  setField: SetCheckoutField;
}) {
  const t = useTranslations("guided.delivery");
  const tc = useTranslations("checkout");
  const money = useMoney();
  const quote = details.deliveryQuote;
  const note = deliveryFeeNote(mapEnabled, quote);
  return (
    <div className="space-y-5">
      <div className="space-y-4">
        <GuidedField label={t("address")} field="address">
          <input
            value={details.address}
            onChange={(e) => set("address", e.target.value)}
            autoComplete="street-address"
            maxLength={MAX_ADDRESS}
            className={FIELD_CLASS}
            placeholder={t("address_placeholder")}
            data-testid="guided-address"
          />
        </GuidedField>
        <GuidedField label={t("reference")}>
          <input
            value={details.reference}
            onChange={(e) => set("reference", e.target.value)}
            maxLength={MAX_ADDRESS}
            className={FIELD_CLASS}
            placeholder={t("reference_placeholder")}
          />
        </GuidedField>
      </div>

      {mapEnabled && (
        <DeliveryMapPicker
          value={details.location}
          onChange={(location) => {
            set("location", location);
            set("deliveryQuote", null);
          }}
          onQuote={(q) => set("deliveryQuote", q)}
        />
      )}

      {note !== null && (
        <p
          className="flex items-start gap-2 rounded-2xl border border-ojo-gold/40 bg-ojo-gold/5 p-3 text-sm text-ojo-cream/85"
          data-testid="guided-delivery-note"
        >
          <MapPin className="mt-0.5 h-4 w-4 flex-none text-ojo-gold" aria-hidden />
          <span className="min-w-0">
            {note === "quoted" && quote?.status === "quoted"
              ? t("fee", { amount: money(quote.fee) })
              : note === "pending"
                ? t("fee_note")
                : tc("delivery_fee_note")}
          </span>
        </p>
      )}

      <div>
        <p className="mb-3 font-display text-xl text-ojo-cream">{t("who")}</p>
        <ContactFields form={form} set={setField} />
      </div>
    </div>
  );
}
