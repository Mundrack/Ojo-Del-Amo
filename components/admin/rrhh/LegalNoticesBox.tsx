"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDateKey } from "@/lib/utils";
import { confirmLegalNotice } from "@/lib/services/rrhh";
import type { PayrollPendingNotice } from "@/lib/payroll-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import LegalValue from "@/components/admin/rrhh/LegalValue";

const BUTTON =
  "h-8 px-3 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";

/**
 * Los cambios legales (G07) que RRHH y contabilidad todavía no confirman:
 * los de la nómina del mes, los de la fecha de una salida o los del
 * ejercicio de unas utilidades. Sin confirmarlos, la base no deja aprobar.
 */
export default function LegalNoticesBox({
  notices,
  canReview,
  canApprove,
}: {
  notices: PayrollPendingNotice[];
  canReview: boolean;
  canApprove: boolean;
}) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  if (notices.length === 0) return null;
  return (
    <div
      className="rounded-2xl border border-ojo-line p-3 space-y-2 text-xs"
      data-testid="legal-notices"
    >
      <p className="text-ojo-cream/85">{t("notices_title")}</p>
      <ul className="space-y-2">
        {notices.map((n) => (
          <li key={n.id} className="flex flex-wrap items-center gap-2">
            <span className="flex-1 text-ojo-cream/80">
              {n.label} · <LegalValue value={n.value} /> ·{" "}
              {t("applies_from", { date: formatDateKey(n.applies_from, locale) })}
            </span>
            {!n.hr_confirmed && canReview && (
              <button
                type="button"
                disabled={busy}
                className={BUTTON}
                onClick={() =>
                  void run(confirmLegalNotice(n.id, "hr"), t("notice_confirmed"))
                }
              >
                {t("confirm_hr")}
              </button>
            )}
            {!n.accounting_confirmed && canApprove && (
              <button
                type="button"
                disabled={busy}
                className={BUTTON}
                onClick={() =>
                  void run(confirmLegalNotice(n.id, "accounting"), t("notice_confirmed"))
                }
              >
                {t("confirm_accounting")}
              </button>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}
