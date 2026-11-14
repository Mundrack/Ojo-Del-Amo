"use client";

import { useLocale, useTranslations } from "next-intl";
import { AlertTriangle, Check, X } from "lucide-react";
import { formatMoney, formatTime } from "@/lib/utils";
import { decideCashMovement } from "@/lib/services/cash";
import type { PendingApproval } from "@/lib/cash-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

/**
 * Movimientos grandes que esperan a otra persona (G05): los ve quien tiene
 * `cash.supervise` en esa sucursal (F-154), nunca quien los registró. Desde
 * D118 §2, una salida o un retiro que dejaría lo esperado del turno bajo 0
 * lo dice (`over_expected`, sin el monto de lo esperado).
 */
export default function ApprovalsPanel({ approvals }: { approvals: PendingApproval[] }) {
  const t = useTranslations("admin.management.cash");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  if (approvals.length === 0) return null;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="cash-approvals"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("approvals_title")}</h2>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {approvals.map((a) => (
          <li key={a.id} className="py-3 flex flex-wrap items-center gap-3">
            <span className="flex-1 min-w-0 text-ojo-cream/85">
              {formatMoney(a.amount, locale)} · {t(`kinds.${a.kind}`)} · {a.reason}
              <span className="block text-xs text-ojo-cream/65">
                {a.register_name} · {a.by ?? ""} · {formatTime(a.created_at, locale)}
              </span>
              {a.over_expected && (
                <span
                  className="mt-1 flex items-start gap-1 text-xs text-ojo-warn"
                  data-testid="cash-approval-over-expected"
                >
                  <AlertTriangle className="w-3.5 h-3.5 flex-none mt-0.5" aria-hidden />
                  {t("approval_over_expected")}
                </span>
              )}
            </span>
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void run(decideCashMovement({ id: a.id, approve: true }), t("approved"))
              }
              className="inline-flex items-center gap-1 rounded-full border border-ojo-ok/50 px-3 py-1.5 text-xs text-ojo-ok hover:bg-ojo-ok/10"
            >
              <Check className="w-3.5 h-3.5" /> {t("approve")}
            </button>
            <button
              type="button"
              disabled={busy}
              onClick={() =>
                void run(decideCashMovement({ id: a.id, approve: false }), t("rejected"))
              }
              className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/70 hover:border-ojo-ember hover:text-ojo-ember"
            >
              <X className="w-3.5 h-3.5" /> {t("reject")}
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
