"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import type { CartLine } from "@/lib/cart-store";
import { fetchPaymentSettings } from "@/lib/services/orders";
import { useMoney } from "@/lib/i18n/use-format";
import type { OrderDetails } from "@/lib/order-flow-pure";
import type { ConsentNeed } from "@/lib/legal-consent-pure";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import type { SetCheckoutField } from "@/lib/order-flow/use-checkout-form";
import type { useReceiptUpload } from "@/lib/order-flow/use-receipt-upload";
import type { PaymentSettings } from "@/lib/types";
import BankDetails from "@/components/public/checkout/BankDetails";
import ReceiptUploader from "@/components/public/checkout/ReceiptUploader";
import LoyaltyConsents from "@/components/public/LoyaltyConsents";
import CartSummary from "./CartSummary";
import ConsentBlock from "./ConsentBlock";
import ContactFields from "./ContactFields";

/**
 * Revisa y confirma (6.1): dónde y cuándo, lo que se pidió, el total, el
 * nombre y el teléfono si no se pidieron antes (en la mesa), la cuenta del
 * restaurante y la captura si es transferencia (1.7; desde 6.4 se puede
 * subir después, desde el seguimiento), y la aceptación de la
 * política y los términos para quien no la tiene vigente. En una reserva
 * (6.1 B): lo pedido por cuenta, lo que se paga hoy y lo que queda para el
 * local.
 */
export default function StepConfirm({
  where,
  cart,
  total,
  details,
  form,
  setField,
  askContact,
  consent,
  guest,
  receipt,
  reservation,
}: {
  where: string;
  cart: CartLine[];
  total: number;
  details: OrderDetails;
  form: CheckoutForm;
  setField: SetCheckoutField;
  askContact: boolean;
  /** 6.6 (B6.2): la casilla o la línea «Ya aceptaste los términos…». */
  consent: ConsentNeed;
  guest: boolean;
  receipt: ReturnType<typeof useReceiptUpload>;
  /** 6.1 B: el anticipo de hoy y las cuentas (si son separadas). */
  reservation?: { advance: number; accounts?: string[] };
}) {
  const t = useTranslations("guided.confirm");
  const tr = useTranslations("guided.confirm_reservation");
  const tc = useTranslations("checkout");
  const money = useMoney();
  const transfer = details.payment === "transferencia";
  // Datos para transferir: undefined = cargando, null = sin configurar.
  const [bank, setBank] = useState<PaymentSettings | null | undefined>(undefined);
  useEffect(() => {
    if (!transfer) return;
    let active = true;
    fetchPaymentSettings().then((settings) => {
      if (active) setBank(settings);
    });
    return () => {
      active = false;
    };
  }, [transfer]);

  return (
    <div className="space-y-5" data-testid="guided-confirm">
      <section className="rounded-3xl border border-ojo-line bg-ojo-charcoal p-4">
        <p className="text-sm text-ojo-cream/70 [overflow-wrap:anywhere]">{where}</p>
        <div className="mt-2">
          <CartSummary cart={cart} accounts={reservation?.accounts} />
        </div>
        <div className="mt-2 flex justify-between border-t border-ojo-line pt-3 text-lg font-semibold text-ojo-cream">
          <span>{t("total")}</span>
          <span className="tabular-nums">{money(total)}</span>
        </div>
        {reservation && (
          <dl className="mt-3 space-y-1 border-t border-ojo-line pt-3">
            <div className="flex justify-between gap-3 text-lg font-semibold text-ojo-gold">
              <dt>{tr("today")}</dt>
              <dd className="flex-none tabular-nums" data-testid="guided-advance-today">
                {money(reservation.advance)}
              </dd>
            </div>
            <div className="flex justify-between gap-3 text-sm text-ojo-cream/70">
              <dt className="min-w-0">{tr("rest")}</dt>
              <dd className="flex-none tabular-nums">
                {money(Math.max(0, total - reservation.advance))}
              </dd>
            </div>
          </dl>
        )}
      </section>

      {askContact && (
        <section>
          <h3 className="mb-3 font-display text-xl text-ojo-cream">{t("who")}</h3>
          <ContactFields form={form} set={setField} />
        </section>
      )}

      {/* 3b: la tarjeta en línea se paga en la página de PayPhone, justo después. */}
      {details.payment === "tarjeta_en_linea" && (
        <section
          className="rounded-3xl border border-ojo-line bg-ojo-charcoal p-4"
          data-testid="online-card-note"
        >
          <p className="font-semibold text-ojo-cream">{tc("card_online_title")}</p>
          <p className="mt-1 text-sm text-ojo-cream/70">{tc("card_online_note")}</p>
        </section>
      )}

      {transfer && (
        <section className="space-y-4 rounded-3xl border border-ojo-gold/50 bg-ojo-gold/5 p-4">
          <h3 className="font-semibold text-ojo-cream">{t("transfer_title")}</h3>
          <BankDetails bank={bank} />
          <p className="text-sm text-ojo-cream/75" data-testid="receipt-later-note">
            {t("receipt_later")}
          </p>
          <ReceiptUploader receipt={receipt} />
        </section>
      )}

      {/* 6.6 (B6.2): la casilla, o «Ya aceptaste…» si ya se aceptó la vigente. */}
      <ConsentBlock consent={consent} form={form} setField={setField} />

      {!guest && <LoyaltyConsents />}
    </div>
  );
}
