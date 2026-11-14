"use client";

import { useId, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import Dialog from "@/components/ui/Dialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import ChargeBillingFields from "./ChargeBillingFields";
import {
  buyerRequired,
  chargeBillingError,
  expectedDueOf,
  formatCap,
  overCapByInvoiceOnly,
  type BillingRule,
  type ChargeBilling,
  type ChargeChoice,
} from "@/lib/billing-rule-pure";
import { useBillingRule } from "@/lib/order-flow/use-billing-rule";
import { useChargeRule } from "@/lib/order-flow/use-charge-rule";
import type { OrderType, PaymentMethod } from "@/lib/types";
import { formatMoney, formatNumber } from "@/lib/utils";

/** Las formas con que se cobra («pendiente» no cobra). */
const CHARGE_METHODS = ["efectivo", "tarjeta", "transferencia"] as const;
export type ChargeMethod = (typeof CHARGE_METHODS)[number];

/**
 * «Cobrar» (fila 3.3 del plan de la fase 2): consumidor final o factura con
 * los datos del cliente (precargados con los del pedido). Por encima del
 * tope de consumidor final de Configuración → Facturación, solo con datos;
 * a consumidor final avisa que la factura ya no se anula, y en una reserva,
 * que se factura al consumirse y no al cobrar el anticipo (R4 del dueño,
 * 20-oct). A todos les recuerda la política de devolución para que la caja la
 * diga antes de cobrar (R1: la ley pide avisarla antes). La base lo exige igual
 * (`confirm_payment` o, en «Nueva orden», `create_order`): `onConfirm`
 * devuelve el `message` de la base si rechazó, y el cuadro lo muestra tal
 * cual. Lo usan la tarjeta del pedido y «Nueva orden» cuando cobra en caja.
 *
 * Revisión de P2: con un pedido guardado (`orderId`, la tarjeta), el tope es
 * el de SU sucursal y se compara el importe de su factura, con el recargo de
 * servicio (`get_charge_rule`, la misma regla de `confirm_payment`). En
 * «Nueva orden» todavía no hay pedido: el tope de la sucursal principal (la
 * de los pedidos nuevos del panel) con el total; si la factura pasa por el
 * recargo de servicio, `create_order` responde `billing_required` y el cuadro
 * muestra su mensaje.
 *
 * D75: el total se fija al abrir el cuadro (F-266): es el que se muestra y el
 * que viaja. Si el de la tarjeta cambia con el cuadro abierto (Realtime),
 * avisa «El total cambió…» y no cobra hasta «Usar el total nuevo». Con el
 * anticipo de una reserva manda también lo que falta cobrar (F-262); si la
 * base no cobró, vuelve a leer la regla. En «Nueva orden» el total ya trae el
 * servicio que calculó la base (F-257, D74) y lo dice.
 */
export default function ChargeDialog({
  orderId,
  total,
  serviceCharge = null,
  servicePct = null,
  orderType,
  method,
  verify = false,
  initial,
  branchRule = null,
  onClose,
  onConfirm,
}: {
  /** El pedido guardado que se cobra; sin él, el cobro de «Nueva orden». */
  orderId?: string;
  /** D116: en «Nueva orden», la regla (tope) de la sucursal elegida. */
  branchRule?: BillingRule | null;
  /** El total de ahora; el cuadro muestra y manda el que tenía al abrirse. */
  total: number;
  /** F-257: el servicio que ya suma `total` y su % («Nueva orden»). */
  serviceCharge?: number | null;
  servicePct?: number | null;
  orderType: OrderType;
  /** La forma de pago del pedido; «pendiente» o null = hay que elegirla. */
  method: PaymentMethod | null;
  /** Transferencia: «Verificar el pago» en vez de «Cobrar». */
  verify?: boolean;
  initial: ChargeBilling;
  onClose: () => void;
  /** Cobra; null si salió bien (el cuadro se cierra) o el mensaje para mostrar. */
  onConfirm: (choice: ChargeChoice) => Promise<string | null>;
}) {
  const t = useTranslations("admin.orders.charge");
  const locale = useLocale();
  const titleId = useId();
  // F-266: el total con que se abrió; F-262: la regla se vuelve a leer.
  const [expected, setExpected] = useState(total);
  const changed = total !== expected;
  const [version, setVersion] = useState(0);
  const saved = useChargeRule(orderId ?? null, version);
  const fetched = useBillingRule(!orderId && !branchRule);
  const principal = branchRule ?? fetched;
  const rule = orderId ? saved : principal;
  const overCap = orderId
    ? (saved?.buyerRequired ?? false)
    : buyerRequired(principal, expected);
  const byInvoice = overCapByInvoiceOnly(saved, expected);
  const due = expectedDueOf(saved, expected);
  const [billing, setBilling] = useState<ChargeBilling>(initial);
  const [chosen, setChosen] = useState<ChargeMethod | "">(
    method && method !== "pendiente" ? method : ""
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // Por encima del tope, consumidor final no se puede elegir.
  const effective: ChargeBilling =
    overCap && billing.type === "consumidor_final"
      ? { ...billing, type: "factura" }
      : billing;
  const invoicing = rule?.invoicingOn ?? false;
  // 6.1 B: la cuenta de una reserva ya trae lo que pagó el anticipo.
  const advance = saved && saved.advanceApplied > 0 ? saved : null;
  const blocked = saved?.advancePending ?? false;

  /** F-266: quien cobra acepta el total de ahora (y lo que falta con él). */
  function acceptNewTotal() {
    setExpected(total);
    setVersion((v) => v + 1);
    setError(null);
  }

  async function submit(ev: React.FormEvent) {
    ev.preventDefault();
    if (changed) return;
    if (!chosen) return setError(t("errors.method_required"));
    const invalid = chargeBillingError(effective);
    if (invalid) return setError(t(`errors.${invalid}`));
    setError(null);
    setBusy(true);
    const failure = await onConfirm({
      billing: effective,
      method: chosen,
      expectedTotal: expected,
      expectedDue: due,
    });
    setBusy(false);
    if (!failure) return onClose();
    // El total o lo que falta pudieron cambiar en otra pantalla.
    setVersion((v) => v + 1);
    setError(failure);
  }

  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md max-h-[90vh] overflow-y-auto bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {verify ? t("title_verify") : t("title")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/80">
        {t("total", { total: formatMoney(expected, locale) })}
      </p>
      {serviceCharge !== null && serviceCharge > 0 && (
        <p className="text-xs text-ojo-cream/70" data-testid="charge-service">
          {t("service_included", {
            amount: formatMoney(serviceCharge, locale),
            pct: formatNumber(servicePct ?? 0, locale),
          })}
        </p>
      )}
      {changed && (
        <div
          role="alert"
          className="mt-2 rounded-xl border border-ojo-warn/50 bg-ojo-warn/10 p-3 text-sm text-ojo-warn"
          data-testid="charge-total-changed"
        >
          <p>{t("total_changed", { total: formatMoney(total, locale) })}</p>
          <button
            type="button"
            onClick={acceptNewTotal}
            className={`${BUTTON} mt-2 text-sm`}
            data-testid="charge-use-new-total"
          >
            {t("use_new_total")}
          </button>
        </div>
      )}
      {advance && (
        <div className="mt-1 text-sm" data-testid="charge-advance">
          <p className="text-ojo-cream/70">
            {t("advance_paid", { amount: formatMoney(advance.advanceApplied, locale) })}
          </p>
          <p className="font-semibold text-ojo-cream">
            {t("amount_due", { amount: formatMoney(due ?? expected, locale) })}
          </p>
        </div>
      )}
      {blocked && (
        <p
          role="alert"
          className="mt-2 rounded-xl border border-ojo-warn/50 bg-ojo-warn/10 p-3 text-sm text-ojo-warn"
          data-testid="charge-advance-pending"
        >
          {t("advance_pending")}
        </p>
      )}
      {/* noValidate: el aviso es el de chargeBillingError, en el idioma del panel,
          y no el globo del navegador; `required` queda para los lectores de pantalla. */}
      <form
        className="mt-4 space-y-3"
        data-testid="charge-form"
        noValidate
        onSubmit={(ev) => void submit(ev)}
      >
        <label className={LABEL}>
          {t("method")}
          <select
            value={chosen}
            onChange={(e) => setChosen(e.target.value as ChargeMethod | "")}
            required
            className={FIELD}
          >
            <option value="">{t("method_placeholder")}</option>
            {CHARGE_METHODS.map((m) => (
              <option key={m} value={m}>
                {t(`methods.${m}`)}
              </option>
            ))}
          </select>
        </label>
        <ChargeBillingFields
          value={effective}
          onChange={setBilling}
          overCap={overCap}
          capText={rule ? formatCap(rule.finalConsumerCap, locale) : ""}
          lookupBuyer
        />
        {byInvoice && saved && (
          <p className="text-xs text-ojo-cream/70" data-testid="charge-invoice-amount">
            {t("invoice_amount_note", {
              amount: formatMoney(saved.invoiceAmount, locale),
            })}
          </p>
        )}
        {invoicing && effective.type === "consumidor_final" && (
          <p className="text-xs text-ojo-cream/70" data-testid="charge-final-warning">
            {t("final_consumer_warning")}
          </p>
        )}
        {invoicing && orderType === "reserva" && (
          <p className="text-xs text-ojo-warn" data-testid="charge-reservation-warning">
            {t("reservation_warning")}
          </p>
        )}
        <p className="text-xs text-ojo-cream/70" data-testid="charge-refund-policy">
          {t("refund_policy")}
        </p>
        {error && (
          <p role="alert" className="text-sm text-ojo-danger" data-testid="charge-error">
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button
            type="submit"
            disabled={busy || blocked || changed}
            data-testid="charge-submit"
            className={PRIMARY}
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {verify ? t("submit_verify") : t("submit")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
