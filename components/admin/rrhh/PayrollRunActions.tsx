"use client";

import Link from "next/link";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Printer } from "lucide-react";
import { formatDate, formatDateKey } from "@/lib/utils";
import {
  advancePayrollRun,
  calculatePayroll,
  deletePayrollRun,
} from "@/lib/services/rrhh";
import {
  formatPeriod,
  PAYROLL_STATUSES,
  periodEnd,
  type PayrollRunDetail,
} from "@/lib/payroll-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";
import PayrollRunNotices from "@/components/admin/rrhh/PayrollRunNotices";
import PayrollCsvButton from "@/components/admin/rrhh/PayrollCsvButton";

const BUTTON =
  "h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";
/** Largo del motivo para devolver (lo valida también la base). */
const REASON_MAX = 300;
const REASON_MIN = 3;

/** El día siguiente a una fecha «AAAA-MM-DD». */
function nextDay(key: string): string {
  const d = new Date(`${key}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + 1);
  return d.toISOString().slice(0, 10);
}

/**
 * El estado de una nómina y lo que se puede hacer (G12): RRHH recalcula y
 * revisa; contabilidad aprueba (si no fue quien revisó) y cierra cuando el
 * mes ya terminó; con avisos legales sin confirmar no se aprueba ni se
 * cierra; una revisada o aprobada se devuelve con motivo. La base decide
 * cada paso; los botones solo evitan pedir lo que va a negar.
 */
export default function PayrollRunActions({
  data,
  today,
}: {
  data: PayrollRunDetail;
  /** Hoy en Ecuador: la nómina se cierra cuando su mes ya terminó. */
  today: string;
}) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const router = useRouter();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  const r = data.run;
  const step = PAYROLL_STATUSES.indexOf(r.status);
  const blocked = data.stale || r.blockers.length > 0 || data.slips.length === 0;
  const notices = data.pending_notices.length > 0;
  const monthOpen = today <= periodEnd(r.period);
  const advance = (action: string, ok: string) =>
    void run(
      advancePayrollRun({
        run_id: r.id,
        action,
        ...(action === "return" ? { reason } : {}),
      }),
      ok
    ).then((res) => {
      if (res && action === "return") setReason("");
    });

  async function remove() {
    if (!(await ask({ message: t("delete_confirm"), danger: true }))) return;
    const ok = await run(deletePayrollRun(r.id), t("deleted"));
    if (ok) router.push("/admin/rrhh/nomina");
  }

  async function close() {
    const message = t("close_confirm");
    if (await ask({ message, danger: true, okLabel: t("close") }))
      advance("close", t("closed"));
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="payroll-run"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-display text-2xl text-ojo-cream first-letter:uppercase">
          {formatPeriod(r.period, locale)}
        </h2>
        {data.slips.length > 0 && (
          <Link
            href={`/admin/rrhh/nomina/imprimir?nomina=${r.id}`}
            className="inline-flex items-center gap-1.5 text-xs text-ojo-gold"
          >
            <Printer className="w-4 h-4" /> {t("print_all")}
          </Link>
        )}
      </div>
      {/* D54: el rol general para el contador, con motivo (la base lo anota). */}
      {data.slips.length > 0 && <PayrollCsvButton runId={r.id} disabled={data.stale} />}
      <ol className="flex flex-wrap gap-2 text-xs" aria-label={t("flow")}>
        {PAYROLL_STATUSES.map((s, i) => (
          <li
            key={s}
            aria-current={i === step ? "step" : undefined}
            className={
              i <= step
                ? "rounded-full bg-ojo-gold/15 text-ojo-gold px-3 py-1"
                : "rounded-full border border-ojo-line text-ojo-cream/70 px-3 py-1"
            }
          >
            {t(`status.${s}`)}
          </li>
        ))}
      </ol>
      {r.calculated_at ? (
        <p className="text-xs text-ojo-cream/70">
          {t("calculated_at", { at: formatDate(r.calculated_at, locale) })}
        </p>
      ) : (
        r.status === "draft" && (
          <p className="text-xs text-ojo-ember">{t("not_calculated")}</p>
        )
      )}
      <PayrollRunNotices data={data} />
      <div className="flex flex-wrap items-center gap-2">
        {r.status === "draft" && data.can_review && (
          <>
            <button
              type="button"
              disabled={busy}
              className={BUTTON}
              onClick={() => void run(calculatePayroll(r.id), t("recalculated"))}
            >
              {t("recalculate")}
            </button>
            <button
              type="button"
              disabled={busy || !r.calculated_at || blocked}
              className={BUTTON}
              onClick={() => advance("review", t("reviewed"))}
            >
              {t("review")}
            </button>
            <button
              type="button"
              disabled={busy}
              className={`${BUTTON} border-ojo-ember/50 text-ojo-ember`}
              onClick={() => void remove()}
            >
              {t("delete")}
            </button>
          </>
        )}
        {r.status === "reviewed" && data.can_approve && (
          <button
            type="button"
            disabled={busy || data.reviewed_by_me || data.stale || notices}
            className={BUTTON}
            onClick={() => advance("approve", t("approved"))}
          >
            {t("approve")}
          </button>
        )}
        {r.status === "approved" && data.can_approve && (
          <button
            type="button"
            disabled={busy || data.stale || notices || monthOpen}
            className={BUTTON}
            onClick={() => void close()}
          >
            {t("close")}
          </button>
        )}
        {(r.status === "reviewed" || r.status === "approved") && (
          <>
            <input
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              maxLength={REASON_MAX}
              placeholder={t("return_reason")}
              aria-label={t("return_reason")}
              className={`${FIELD} max-w-xs`}
            />
            <button
              type="button"
              disabled={busy || reason.trim().length < REASON_MIN}
              className={BUTTON}
              onClick={() => advance("return", t("returned"))}
            >
              {t("return")}
            </button>
          </>
        )}
      </div>
      {r.status === "reviewed" && data.reviewed_by_me && (
        <p className="text-xs text-ojo-cream/70">{t("four_eyes")}</p>
      )}
      {r.status === "approved" && monthOpen && (
        <p className="text-xs text-ojo-cream/70">
          {t("close_from", { date: formatDateKey(nextDay(periodEnd(r.period)), locale) })}
        </p>
      )}
      {r.status === "closed" && (
        <p className="text-xs text-ojo-cream/70">{t("closed_hint")}</p>
      )}
    </section>
  );
}
