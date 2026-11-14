"use client";

import { useLocale, useTranslations } from "next-intl";
import type { CustomerRecord } from "@/lib/customers-pure";
import { formatDate, formatMoney } from "@/lib/utils";
import { BUTTON } from "@/components/admin/customers/ui";

const HOUR_LABEL_WIDTH = 2;

/**
 * La ficha de un cliente (G06): sus datos, sus pedidos y montos, por
 * sucursal, por día y por hora, los últimos pedidos y, solo con el
 * consentimiento de cliente frecuente, sus platos favoritos. Los pedidos
 * existen por el contrato; lo por persona necesita su base propia (H16).
 */
export default function CustomerRecordView({
  record,
  onClose,
}: {
  record: CustomerRecord;
  onClose: () => void;
}) {
  const t = useTranslations("admin.management.customers.record");
  const tw = useTranslations("admin.marketing.weekdays");
  const locale = useLocale();
  const c = record.customer;
  const date = (iso: string | null) => (iso ? formatDate(iso, locale) : "—");
  return (
    <div
      className="rounded-2xl border border-ojo-line/70 p-4 space-y-4 text-sm"
      data-testid="customer-record"
    >
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div>
          <h3 className="font-display text-lg text-ojo-cream">
            {t("title", { name: c.full_name ?? "—" })}
          </h3>
          <p className="text-xs text-ojo-cream/70">
            {[c.email, c.phone, c.cedula].filter(Boolean).join(" · ")}
            {" · "}
            {t("since", { date: date(c.created_at) })}
            {" · "}
            {c.consent_version
              ? t("policy", { version: c.consent_version, date: date(c.consent_at) })
              : t("policy_none")}
          </p>
        </div>
        <button
          type="button"
          onClick={onClose}
          className={`${BUTTON} border-ojo-line text-ojo-cream/70`}
        >
          {t("close")}
        </button>
      </div>

      <dl className="grid grid-cols-2 gap-2 sm:grid-cols-5 text-xs">
        {(
          [
            ["stats", String(record.stats.orders)],
            ["total", formatMoney(record.stats.total, locale)],
            ["first", date(record.stats.first_order)],
            ["last", date(record.stats.last_order)],
            ["cancelled", String(record.stats.cancelled)],
          ] as const
        ).map(([k, v]) => (
          <div key={k} className="rounded-xl bg-ojo-black/40 p-2">
            <dt className="text-ojo-cream/65">{t(k)}</dt>
            <dd className="text-ojo-cream">{v}</dd>
          </div>
        ))}
      </dl>

      <div className="grid gap-4 md:grid-cols-3 text-xs">
        <div>
          <h4 className="text-ojo-cream/70 mb-1">{t("by_branch")}</h4>
          <ul className="space-y-0.5 text-ojo-cream/85">
            {record.by_branch.map((b) => (
              <li key={b.branch ?? "—"}>
                {b.branch ?? "—"} · {b.orders} · {formatMoney(b.total, locale)}
              </li>
            ))}
          </ul>
        </div>
        <div>
          <h4 className="text-ojo-cream/70 mb-1">{t("by_weekday")}</h4>
          <ul className="space-y-0.5 text-ojo-cream/85">
            {record.by_weekday.map((d) => (
              <li key={d.weekday}>
                {tw(`d${d.weekday}`)} · {d.orders}
              </li>
            ))}
          </ul>
        </div>
        <div>
          <h4 className="text-ojo-cream/70 mb-1">{t("by_hour")}</h4>
          <ul className="space-y-0.5 text-ojo-cream/85">
            {record.by_hour.map((h) => (
              <li key={h.hour}>
                {String(h.hour).padStart(HOUR_LABEL_WIDTH, "0")}:00 · {h.orders}
              </li>
            ))}
          </ul>
        </div>
      </div>

      <div className="text-xs">
        <h4 className="text-ojo-cream/70 mb-1">
          {t("favorites", { months: record.window_months })}
        </h4>
        {record.favorites ? (
          <ul className="space-y-0.5 text-ojo-cream/85">
            {record.favorites.map((f) => (
              <li key={f.item}>
                {f.item} · {t("units", { units: f.units })}
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-ojo-cream/65" data-testid="favorites-locked">
            {t("favorites_locked")}
          </p>
        )}
      </div>

      <div className="text-xs">
        <h4 className="text-ojo-cream/70 mb-1">{t("consents")}</h4>
        {record.consents.length === 0 ? (
          <p className="text-ojo-cream/65">{t("no_consents")}</p>
        ) : (
          <ul className="space-y-0.5 text-ojo-cream/85">
            {record.consents.map((k, i) => (
              <li key={`${k.purpose}-${i}`}>
                {k.purpose} ·{" "}
                {k.withdrawn_at
                  ? t("consent_withdrawn", { date: date(k.withdrawn_at) })
                  : t("consent_active", { date: date(k.granted_at) })}
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="text-xs">
        <h4 className="text-ojo-cream/70 mb-1">{t("recent")}</h4>
        <ul className="divide-y divide-ojo-line/40 text-ojo-cream/85">
          {record.recent.map((o) => (
            <li key={o.id} className="py-1">
              {date(o.created_at)} · {o.order_type} · {o.status} ·{" "}
              {formatMoney(o.total, locale)}
              {o.branch ? ` · ${o.branch}` : ""}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
