"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import ChargeBillingFields from "@/components/admin/order-card/ChargeBillingFields";
import {
  chargeBillingError,
  formatCap,
  initialChargeBilling,
  type ChargeBilling,
} from "@/lib/billing-rule-pure";
import { useChargeRule } from "@/lib/order-flow/use-charge-rule";
import {
  addBillingToOrder,
  dismissUninvoicedSale,
  prepareUninvoiced,
} from "@/lib/services/sri";
import { failureMessage } from "@/lib/services/settings";
import type { UninvoicedRow } from "@/lib/invoicing-pure";
import { formatMoney } from "@/lib/utils";

/** Lo que vuelve de `prepare_uninvoiced` por cada venta. */
interface IssueResult {
  ok: boolean;
  number?: string;
  message?: string;
}

/**
 * El cuadro de una venta cobrada sin comprobante (3.2). «Emitir»: los datos
 * del comprador (los del pedido, precargados) y la factura con la regla del
 * cobro (`prepare_uninvoiced`; por encima del tope de consumidor final, con
 * datos); sale al SRI en el acto. «Descartar»: con el motivo (por ejemplo, la
 * factura hecha a mano en la transición). Si la base rechaza, su mensaje se
 * muestra tal cual.
 */
export default function UninvoicedDialog({
  sale,
  mode,
  onClose,
}: {
  sale: UninvoicedRow;
  mode: "issue" | "dismiss";
  onClose: () => void;
}) {
  const t = useTranslations("admin.invoicing.uninvoiced");
  const tc = useTranslations("admin.orders.charge");
  const locale = useLocale();
  const router = useRouter();
  const titleId = useId();
  const rule = useChargeRule(mode === "issue" ? sale.order_id : null);
  const [billing, setBilling] = useState<ChargeBilling>(() =>
    initialChargeBilling({
      customer_name: sale.customer_name,
      billing_type: sale.billing.type,
      billing_id: sale.billing.id,
      billing_name: sale.billing.name,
      billing_email: sale.billing.email,
      billing_address: sale.billing.address,
    })
  );
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const overCap = rule?.buyerRequired ?? false;
  const effective: ChargeBilling =
    overCap && billing.type === "consumidor_final"
      ? { ...billing, type: "factura" }
      : billing;

  async function issue() {
    const invalid = chargeBillingError(effective);
    if (invalid) return setError(tc(`errors.${invalid}`));
    setBusy(true);
    const saved = await addBillingToOrder({
      order_id: sale.order_id,
      billing_type: effective.type,
      billing_id: effective.id,
      billing_name: effective.name,
      billing_email: effective.email,
      billing_address: effective.address,
    });
    const savedFailure = failureMessage(saved);
    if (savedFailure) {
      setBusy(false);
      return setError(savedFailure);
    }
    const prepared = await prepareUninvoiced([sale.order_id]);
    setBusy(false);
    const failure = failureMessage(prepared);
    if (failure) return setError(failure);
    const one = ((prepared.result as { results?: IssueResult[] } | null)?.results ??
      [])[0];
    if (!one?.ok) return setError(one?.message ?? t("issue_failed"));
    toast.success(t("issued", { number: String(one.number ?? "") }));
    onClose();
    router.refresh();
  }

  async function dismiss() {
    setBusy(true);
    const r = await dismissUninvoicedSale({ order_id: sale.order_id, note });
    setBusy(false);
    const failure = failureMessage(r);
    if (failure) return setError(failure);
    toast.success(t("dismissed"));
    onClose();
    router.refresh();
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
        {t(mode === "issue" ? "issue_title" : "dismiss_title")}
      </h2>
      <p className="mt-1 text-sm text-ojo-cream/80">
        {sale.customer_name} · {formatMoney(sale.total, locale)}
      </p>
      <form
        className="mt-4 space-y-3"
        noValidate
        data-testid="uninvoiced-form"
        onSubmit={(ev) => {
          ev.preventDefault();
          setError(null);
          void (mode === "issue" ? issue() : dismiss());
        }}
      >
        {mode === "issue" ? (
          <ChargeBillingFields
            value={effective}
            onChange={setBilling}
            overCap={overCap}
            capText={rule ? formatCap(rule.finalConsumerCap, locale) : ""}
          />
        ) : (
          <>
            <p className="text-xs text-ojo-cream/65">{t("dismiss_hint")}</p>
            <label className={LABEL}>
              {t("dismiss_note")}
              <textarea
                value={note}
                onChange={(e) => setNote(e.target.value)}
                required
                minLength={3}
                maxLength={300}
                rows={3}
                placeholder={t("dismiss_note_placeholder")}
                className={`${FIELD} h-auto py-2`}
              />
            </label>
          </>
        )}
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="uninvoiced-error"
          >
            {error}
          </p>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button
            type="submit"
            disabled={busy}
            className={PRIMARY}
            data-testid="uninvoiced-submit"
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {t(mode === "issue" ? "issue_confirm" : "dismiss_confirm")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
