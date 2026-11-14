"use client";

import { useLocale, useTranslations } from "next-intl";
import { cn, formatDate, formatDateKey, toEcuadorDateKey } from "@/lib/utils";
import { daysUntil, requestAbilities, type AuthorityRequest } from "@/lib/customers-pure";
import AuthorityRequestActions from "@/components/admin/customers/AuthorityRequestActions";
import { BUTTON } from "@/components/admin/customers/ui";

const STATUS_CLASS: Record<AuthorityRequest["status"], string> = {
  registered: "text-ojo-cream/70",
  approved: "text-ojo-gold",
  delivered: "text-ojo-ok",
  rejected: "text-ojo-ember",
};

/**
 * Una fila de requerimiento (G06): el oficio, su estado, el plazo, los
 * titulares y el periodo, la última exportación con su huella, las
 * entregas registradas y, debajo, las acciones que quedan.
 */
export default function AuthorityRequestRow({
  request: r,
  canExport,
  canRelease,
  onEdit,
}: {
  request: AuthorityRequest;
  canExport: boolean;
  canRelease: boolean;
  onEdit: () => void;
}) {
  const t = useTranslations("admin.management.customers");
  const locale = useLocale();
  const abilities = requestAbilities(r, canExport);
  const days = daysUntil(r.due_on, toEcuadorDateKey(new Date()));
  const due =
    r.due_on === null
      ? null
      : days === null
        ? t("row.due", { date: formatDateKey(r.due_on, locale) })
        : days < 0
          ? t("row.overdue", { days: -days })
          : t("row.due_in", { days });
  return (
    <li className="py-4 space-y-2" data-testid="authority-row" data-status={r.status}>
      <div className="flex flex-wrap items-start justify-between gap-2 text-sm">
        <div className="space-y-1">
          <p className="text-ojo-cream/90">
            <span className="font-medium">{r.authority}</span> · {r.reference}
            <span
              className={cn("ml-2 text-xs", STATUS_CLASS[r.status])}
              data-testid="request-status"
            >
              {t(`status.${r.status}`)}
            </span>
          </p>
          <p className="text-xs text-ojo-cream/65">
            {t("row.requested", { date: formatDateKey(r.requested_on, locale) })}
            {due && ` · ${due}`}
            {" · "}
            {t("row.subjects", { count: r.subjects.length })}
            {" · "}
            {r.period_from && r.period_to
              ? t("row.period", {
                  from: formatDateKey(r.period_from, locale),
                  to: formatDateKey(r.period_to, locale),
                })
              : t("row.no_period")}
          </p>
          <p className="text-xs text-ojo-cream/65">
            {r.legal_basis} · {r.scope}
          </p>
          {r.approved_at && (
            <p className="text-xs text-ojo-cream/65">
              {t("row.decided", {
                status: t(`status.${r.status === "rejected" ? "rejected" : "approved"}`),
                date: formatDate(r.approved_at, locale),
              })}
              {r.decision_note && ` · ${r.decision_note}`}
            </p>
          )}
          {r.last_exported_at && r.last_export_sha256 && (
            <p className="text-xs text-ojo-cream/65">
              {t("row.exported", {
                date: formatDate(r.last_exported_at, locale),
                found: r.last_export_found ?? 0,
                orders: r.last_export_orders ?? 0,
              })}
              <span className="block break-all text-ojo-cream/65">
                {t("row.sha256")}: <code>{r.last_export_sha256}</code>
              </span>
            </p>
          )}
          <p className="text-xs text-ojo-cream/65">
            {t("actions.file")}: {t(`file_status.${r.file_status}`)}
            {r.file_name && ` · ${r.file_name}`}
            {r.file_note && ` · ${r.file_note}`}
          </p>
        </div>
        {abilities.edit && (
          <button
            type="button"
            onClick={onEdit}
            className={`${BUTTON} border-ojo-line text-ojo-cream/70`}
          >
            {t("row.edit")}
          </button>
        )}
      </div>
      {r.disclosures.length > 0 && (
        <div className="text-xs" data-testid="disclosures">
          <p className="text-ojo-cream/70">{t("disclosures.title")}</p>
          <ul className="text-ojo-cream/80">
            {r.disclosures.map((d) => (
              <li key={d.id}>
                {t("disclosures.row", {
                  date: formatDate(d.delivered_at, locale),
                  recipient: d.recipient,
                  channel: t(`actions.channels.${d.channel}`),
                  subjects: d.subjects_count,
                  orders: d.orders_count,
                })}
                {d.notes && ` · ${d.notes}`}
              </li>
            ))}
          </ul>
        </div>
      )}
      <AuthorityRequestActions
        request={r}
        abilities={abilities}
        canRelease={canRelease}
      />
    </li>
  );
}
