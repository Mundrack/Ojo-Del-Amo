"use client";

import Link from "next/link";
import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatPeriod } from "@/lib/payroll-pure";
import { type AccountingOverview } from "@/lib/accounting-pure";
import { monthStart } from "@/lib/accounting-reports-pure";
import { saveAccountingSettings, setPeriodStatus } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, DANGER, FIELD, LABEL } from "@/components/admin/accounting/ui";

const MONTHS_SHOWN = 12;
const REASON_MIN = 3;

/** Los meses desde el inicio de los libros (como mucho los últimos 12), del más nuevo al más viejo. */
function monthsSince(start: string, today: string): string[] {
  const out: string[] = [];
  let [y, m] = today.slice(0, 7).split("-").map(Number);
  while (out.length < MONTHS_SHOWN) {
    const key = `${y}-${String(m).padStart(2, "0")}-01`;
    if (key < start) break;
    out.push(key);
    m -= 1;
    if (m === 0) [y, m] = [y - 1, 12];
  }
  return out;
}

/**
 * Contabilidad → Periodos (G16a): desde cuándo se llevan los libros, el
 * método de inventario y si el plan está validado (lo decide el dueño), y los
 * meses: cierran en orden cuando terminaron y al cerrar numeran sus asientos;
 * solo el último cerrado se reabre, con motivo.
 */
export default function PeriodsPanel({ data }: { data: AccountingOverview }) {
  const t = useTranslations("admin.accounting.periods");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const s = data.settings;
  const [start, setStart] = useState(s.start_date?.slice(0, 7) ?? "");
  const [method, setMethod] = useState(s.inventory_method);
  const [validated, setValidated] = useState(!!s.chart_validated_at);
  const [reason, setReason] = useState("");
  const current = monthStart(data.today);
  const startDate = s.start_date;
  const status = (entity: string, period: string) =>
    data.periods.find((p) => p.legal_entity_id === entity && p.period === period)
      ?.status ?? "open";

  return (
    <div className="space-y-6" data-testid="accounting-periods">
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("settings_title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("settings_hint")}</p>
        <div className="flex flex-wrap items-end gap-3">
          <label className={LABEL}>
            {t("start")}
            <input
              type="month"
              value={start}
              disabled={!data.is_owner || data.has_posted}
              onChange={(e) => setStart(e.target.value)}
              className={FIELD}
            />
          </label>
          <label className={LABEL}>
            {t("method")}
            <select
              value={method}
              disabled={!data.is_owner || data.has_posted}
              onChange={(e) => setMethod(e.target.value as "periodic" | "perpetual")}
              className={FIELD}
            >
              <option value="periodic">{t("methods.periodic")}</option>
              <option value="perpetual">{t("methods.perpetual")}</option>
            </select>
          </label>
          <label className="inline-flex h-10 items-center gap-2 text-sm text-ojo-cream/85">
            <input
              type="checkbox"
              checked={validated}
              disabled={!data.is_owner || !!s.chart_validated_at}
              onChange={(e) => setValidated(e.target.checked)}
            />
            {t("chart_validated")}
          </label>
          {data.is_owner && (
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void run(
                  saveAccountingSettings({
                    start_date: start ? `${start}-01` : null,
                    inventory_method: method,
                    chart_validated: validated,
                  }),
                  t("saved")
                )
              }
              className={BUTTON}
            >
              {t("save")}
            </button>
          )}
        </div>
        {data.has_posted && (
          <p className="text-xs text-ojo-cream/70">
            {t("start_locked")} {t("method_locked")}
          </p>
        )}
        {s.start_date && (
          <p className="text-xs text-ojo-cream/70">
            {t("opening_hint")}{" "}
            <Link
              href="/admin/contabilidad/asientos?nuevo=apertura"
              className="text-ojo-gold underline"
            >
              {t("opening_link")}
            </Link>
          </p>
        )}
      </section>
      {s.start_date &&
        data.entities.map((entity) => (
          <section
            key={entity.id}
            className={`${CARD} space-y-3`}
            data-testid="periods-entity"
          >
            <h2 className="font-display text-xl text-ojo-cream">{entity.legal_name}</h2>
            {data.can_close && (
              <input
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                placeholder={t("reopen_reason")}
                aria-label={t("reopen_reason")}
                className={`${FIELD} max-w-sm`}
              />
            )}
            <ul className="divide-y divide-ojo-line/40 text-sm">
              {monthsSince(startDate ?? current, data.today).map((period, i, all) => {
                const st = status(entity.id, period);
                const later = all
                  .slice(0, i)
                  .some((p) => status(entity.id, p) === "closed");
                return (
                  <li
                    key={period}
                    className="flex flex-wrap items-center justify-between gap-2 py-2"
                  >
                    <span className="text-ojo-cream/85">
                      {formatPeriod(period, locale)} · {t(`statuses.${st}`)}
                    </span>
                    {data.can_close && st === "open" && period < current && (
                      <button
                        type="button"
                        disabled={busy}
                        onClick={() =>
                          void run(
                            setPeriodStatus({
                              legal_entity_id: entity.id,
                              period,
                              action: "close",
                            }),
                            t("closed")
                          )
                        }
                        className={BUTTON}
                      >
                        {t("close")}
                      </button>
                    )}
                    {data.can_close && st === "closed" && !later && (
                      <button
                        type="button"
                        disabled={busy || reason.trim().length < REASON_MIN}
                        onClick={() =>
                          void run(
                            setPeriodStatus({
                              legal_entity_id: entity.id,
                              period,
                              action: "reopen",
                              reason,
                            }),
                            t("reopened")
                          )
                        }
                        className={DANGER}
                      >
                        {t("reopen")}
                      </button>
                    )}
                  </li>
                );
              })}
            </ul>
          </section>
        ))}
    </div>
  );
}
