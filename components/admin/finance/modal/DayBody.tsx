"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatTime, formatQuantity } from "@/lib/utils";
import {
  groupDayOrders,
  modalTotals,
  sumTotals,
  type DayOrder,
  type GroupBy,
  type ModalTotals,
} from "@/lib/finance-modal-pure";
import type { DayData } from "@/lib/finance-modal-data";
import {
  BoxHeader,
  GroupChips,
  GroupIcon,
  Metric,
  RecurringList,
  useEnumLabel,
} from "./ModalAtoms";

/**
 * Cuerpo del detalle de un día (H31a): las tres cifras, cada pedido no
 * cancelado con su hora, y los gastos (compras de stock y recurrentes del
 * restaurante). Los pedidos llegan sin contacto, factura ni alergias.
 */
export default function DayBody({ data }: { data: DayData }) {
  const t = useTranslations("admin.finance.modal");
  const { detail, recurring } = data;
  const totals = modalTotals(
    sumTotals(detail.orders),
    sumTotals(detail.purchases),
    recurring.total
  );
  return (
    <>
      <div className="grid gap-3 sm:grid-cols-3">
        <Metric label={t("revenue")} value={totals.revenue} tone="pos" />
        <Metric label={t("expenses")} value={totals.expenses} tone="neg" />
        <Metric
          label={t("net")}
          value={totals.net}
          tone={totals.net >= 0 ? "pos" : "neg"}
        />
      </div>
      <p className="text-[11px] text-ojo-cream/70">
        {t.rich("day.formula", {
          b: (chunks) => <strong className="text-ojo-cream">{chunks}</strong>,
        })}
      </p>
      <DayOrders orders={detail.orders} />
      <DayExpenses data={data} totals={totals} />
    </>
  );
}

function DayOrders({ orders }: { orders: DayOrder[] }) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  const label = useEnumLabel();
  const [by, setBy] = useState<GroupBy>("type");
  const groups = groupDayOrders(orders, by);
  return (
    <section>
      <div className="flex items-center justify-between gap-3 mb-3 flex-wrap">
        <div>
          <h3 className="font-display text-lg text-ojo-cream">
            {t.rich("day.orders_title", {
              count: orders.length,
              hl: (chunks) => <span className="text-ojo-gold">{chunks}</span>,
            })}
          </h3>
          <p className="text-[11px] text-ojo-cream/70">{t("day.orders_hint")}</p>
        </div>
        <GroupChips value={by} onChange={setBy} />
      </div>
      {orders.length === 0 ? (
        <p className="text-sm text-ojo-cream/65 py-6 text-center">{t("day.no_orders")}</p>
      ) : (
        <div className="space-y-3">
          {groups.map((g) => (
            <div
              key={g.key}
              className="rounded-2xl border border-ojo-line overflow-hidden"
            >
              <div className="p-3 flex items-center justify-between bg-ojo-graphite/40">
                <div className="flex items-center gap-2">
                  <GroupIcon by={by} value={g.key} />
                  <span className="text-sm text-ojo-cream">{label(by, g.key)}</span>
                  <span className="text-xs text-ojo-cream/65">
                    · {t("day.group_count", { count: g.orders.length })}
                  </span>
                </div>
                <span className="font-display text-lg gradient-text-gold tabular-nums">
                  {formatMoney(g.total, locale)}
                </span>
              </div>
              <ul className="divide-y divide-ojo-line/50">
                {g.orders.map((o) => (
                  <li
                    key={o.id}
                    className="px-3 py-2 flex items-center justify-between text-xs gap-3"
                  >
                    <div className="min-w-0 flex-1">
                      <p className="text-ojo-cream truncate">
                        <span className="text-ojo-gold tabular-nums mr-1.5">
                          {formatTime(o.created_at, locale)}
                        </span>
                        {o.customer_name}
                        {o.table_number != null && (
                          <span className="text-ojo-cream/70">
                            {" · "}
                            {t("day.table", { table: o.table_number })}
                          </span>
                        )}
                      </p>
                      <p className="text-ojo-muted">
                        {[
                          label("payment_status", o.payment_status),
                          o.payment_method ? label("payment", o.payment_method) : null,
                          t("day.kitchen", { status: label("status", o.status) }),
                        ]
                          .filter(Boolean)
                          .join(" · ")}
                      </p>
                    </div>
                    <span className="text-ojo-cream tabular-nums flex-none">
                      {formatMoney(o.total, locale)}
                    </span>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      )}
    </section>
  );
}

function DayExpenses({ data, totals }: { data: DayData; totals: ModalTotals }) {
  const t = useTranslations("admin.finance.modal");
  const locale = useLocale();
  const purchases = data.detail.purchases;
  return (
    <section>
      <h3 className="font-display text-lg text-ojo-cream mb-3">
        {t("day.expenses_title", { amount: formatMoney(totals.expenses, locale) })}
      </h3>
      <div className="rounded-2xl border border-ojo-line overflow-hidden mb-3">
        <BoxHeader label={t("stock")} amount={totals.stock} />
        {purchases.length === 0 ? (
          <p className="p-3 text-xs text-ojo-cream/65">{t("day.no_purchases")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/50">
            {purchases.map((p) => (
              <li
                key={p.id}
                className="px-3 py-2 flex items-center justify-between text-xs"
              >
                <span className="text-ojo-cream/90 truncate">
                  {t("day.purchase", {
                    quantity: formatQuantity(p.quantity, locale),
                    unit: p.unit,
                    item: p.item_name,
                  })}
                </span>
                <span className="text-ojo-cream tabular-nums">
                  {formatMoney(p.total, locale)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </div>
      <div className="rounded-2xl border border-ojo-line overflow-hidden">
        <BoxHeader label={t("day.recurring")} amount={totals.recurring} />
        <RecurringList items={data.recurring.items} empty={t("day.no_recurring")} />
      </div>
    </section>
  );
}
