"use client";

import { useLocale, useTranslations } from "next-intl";
import { cartTotals, type CartLine } from "@/lib/cart-store";
import { hasAllergyData } from "@/lib/guided-order-pure";
import { linesByAccount } from "@/lib/guided-reservation-pure";
import { useMoney } from "@/lib/i18n/use-format";
import type { OrderDetails } from "@/lib/order-flow-pure";
import { formatNumber } from "@/lib/utils";
import type { SetDetail } from "@/lib/order-flow/use-order-details";
import ReviewLine, {
  REVIEW_LIST_CLASS as LIST_CLASS,
  type LineActions,
} from "./ReviewLine";

/** Topes de la base: alergias escritas (300) y notas del pedido (500). */
const MAX_ALLERGY = 300;
const MAX_NOTES = 500;

/** Los platos de cada cuenta de la reserva (6.1 B), con su subtotal. */
function AccountGroups({
  cart,
  accounts,
  actions,
}: {
  cart: CartLine[];
  accounts: string[];
  actions?: LineActions;
}) {
  const ta = useTranslations("guided.accounts");
  const money = useMoney();
  return (
    <div className="space-y-4">
      {linesByAccount(cart, accounts.length).map((lines, i) => (
        <section key={i} className="min-w-0" data-testid="guided-review-account">
          <div className="mb-2 flex items-baseline justify-between gap-3 px-1">
            <h3 className="min-w-0 font-display text-lg text-ojo-gold [overflow-wrap:anywhere]">
              {accounts[i]}
            </h3>
            <span className="flex-none text-sm tabular-nums text-ojo-cream/80">
              {money(cartTotals(lines).total)}
            </span>
          </div>
          {lines.length > 0 ? (
            <ul className={LIST_CLASS}>
              {lines.map((line) => (
                <ReviewLine key={line.id} line={line} actions={actions} />
              ))}
            </ul>
          ) : (
            <p className="rounded-3xl border border-dashed border-ojo-line p-4 text-sm text-ojo-cream/70">
              {ta("empty")}
            </p>
          )}
        </section>
      ))}
    </div>
  );
}

/**
 * «Tu pedido» (6.1 y 6.5): cada plato con lo que se le cambió, sus porciones y
 * sus alergias, la cantidad y quitar; «Seguir pidiendo»; el repaso de las
 * alergias con su autorización y otra alergia escrita a mano; y los totales
 * (a domicilio sin tarifa por distancia, el aviso de que el envío se acuerda;
 * en el local, el del servicio, F-136). En una reserva con cuentas separadas
 * (6.1 B), los platos van por cuenta.
 */
export default function StepReview({
  cart,
  details,
  set,
  itemsTotal,
  deliveryFee,
  total,
  servicePct = null,
  onMore,
  accounts,
  actions,
  retentionDays,
}: {
  cart: CartLine[];
  details: OrderDetails;
  set: SetDetail;
  itemsTotal: number;
  deliveryFee: number | null;
  total: number;
  /** F-136: el % de servicio que se suma en el local; null si este pedido no lo paga. */
  servicePct?: number | null;
  onMore: () => void;
  /** Los nombres de las cuentas, si son separadas. */
  accounts?: string[];
  /** 6.1 C: en el panel, las líneas son de la orden y no del carrito del teléfono. */
  actions?: LineActions;
  /** F-338: los días que dice el permiso de salud (`contact_retention_days`). */
  retentionDays: number;
}) {
  const t = useTranslations("guided.review");
  const locale = useLocale();
  const tc = useTranslations("checkout");
  const money = useMoney();
  const flagged = cart.filter((l) => (l.allergens?.length ?? 0) > 0).length;
  const needsConsent = hasAllergyData(cart, details.allergyNotes);
  return (
    <div className="space-y-5">
      {accounts && accounts.length > 1 ? (
        <AccountGroups cart={cart} accounts={accounts} actions={actions} />
      ) : (
        <ul className={LIST_CLASS} data-testid="guided-review">
          {cart.map((line) => (
            <ReviewLine key={line.id} line={line} actions={actions} />
          ))}
        </ul>
      )}

      <button
        type="button"
        onClick={onMore}
        className="min-h-12 w-full rounded-2xl border border-ojo-line text-base text-ojo-cream transition hover:border-ojo-gold"
      >
        {t("keep_ordering")}
      </button>

      <section className="rounded-3xl border border-ojo-line p-4">
        <h3 className="font-semibold text-ojo-cream">{t("allergies")}</h3>
        <p className="mt-1 text-sm text-ojo-cream/70">
          {flagged > 0 ? t("allergies_some", { count: flagged }) : t("allergies_none")}
        </p>
        <label className="mt-3 block">
          <span className="text-sm text-ojo-cream/80">{t("allergy_free")}</span>
          <textarea
            value={details.allergyNotes}
            onChange={(e) => set("allergyNotes", e.target.value)}
            maxLength={MAX_ALLERGY}
            rows={2}
            className="mt-1.5 w-full rounded-2xl border border-ojo-line bg-transparent p-3 text-base text-ojo-cream focus:border-ojo-gold focus:outline-none"
          />
        </label>
        {needsConsent && (
          <label className="mt-3 flex items-start gap-3 text-sm text-ojo-cream/80">
            <input
              type="checkbox"
              checked={details.healthConsent}
              onChange={(e) => set("healthConsent", e.target.checked)}
              className="mt-0.5 h-5 w-5 flex-none accent-ojo-gold"
            />
            <span>{t("allergy_consent", { days: retentionDays })}</span>
          </label>
        )}
      </section>

      <label className="block">
        <span className="text-sm text-ojo-cream/80">{t("notes")}</span>
        <textarea
          value={details.notes}
          onChange={(e) => set("notes", e.target.value)}
          maxLength={MAX_NOTES}
          rows={2}
          placeholder={t("notes_placeholder")}
          className="mt-1.5 w-full rounded-2xl border border-ojo-line bg-transparent p-3 text-base text-ojo-cream placeholder:text-ojo-muted focus:border-ojo-gold focus:outline-none"
        />
      </label>

      <dl className="space-y-1 rounded-3xl border border-ojo-line p-4 text-sm">
        {deliveryFee !== null && (
          <>
            <div className="flex justify-between text-ojo-cream/70">
              <dt>{t("items")}</dt>
              <dd className="tabular-nums">{money(itemsTotal)}</dd>
            </div>
            <div className="flex justify-between text-ojo-cream/70">
              <dt>{t("delivery")}</dt>
              <dd className="tabular-nums" data-testid="guided-delivery-fee">
                {money(deliveryFee)}
              </dd>
            </div>
          </>
        )}
        <div className="flex justify-between text-lg font-semibold text-ojo-cream">
          <dt>{t("total")}</dt>
          <dd className="tabular-nums">{money(total)}</dd>
        </div>
      </dl>
      {/* DR22: sin tarifa por distancia, el envío se acuerda por WhatsApp. */}
      {details.orderType === "domicilio" && deliveryFee === null && (
        <p className="pt-1 text-xs text-ojo-cream/70" data-testid="delivery-fee-note">
          {tc("delivery_fee_note")}
        </p>
      )}
      {servicePct !== null && (
        <p className="pt-1 text-xs text-ojo-cream/70" data-testid="service-charge-note">
          {t("service_note", { pct: formatNumber(servicePct, locale) })}
        </p>
      )}
    </div>
  );
}
