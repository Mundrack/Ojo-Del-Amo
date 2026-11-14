"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { cn, formatMoney } from "@/lib/utils";
import { createPayrollRun } from "@/lib/services/rrhh";
import { formatPeriod, type PayrollRunsOverview } from "@/lib/payroll-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BASE = "/admin/rrhh/nomina";

/**
 * Las nóminas por mes (G12). RRHH abre la de un mes y la base la calcula
 * con los parámetros vigentes; si falla, no queda nada abierto.
 */
export default function PayrollRunsList({
  data,
  selected,
  thisMonth,
}: {
  data: PayrollRunsOverview;
  selected: string | null;
  /** El mes en curso en Ecuador («2026-10»): el último que se puede abrir. */
  thisMonth: string;
}) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const router = useRouter();
  const { busy, run } = useRpcRunner();

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="payroll-runs"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("runs_title")}</h2>
      {data.can_review && (
        <form
          className="flex flex-wrap items-end gap-3"
          onSubmit={(ev) => {
            ev.preventDefault();
            const period = String(new FormData(ev.currentTarget).get("period") ?? "");
            void run(createPayrollRun(period), t("created")).then((r) => {
              const id = (r as { id?: string } | null)?.id;
              if (id) router.push(`${BASE}?nomina=${id}`);
            });
          }}
        >
          <label className="text-xs text-ojo-cream/70">
            {t("period")}
            <input
              name="period"
              type="month"
              required
              defaultValue={thisMonth}
              max={thisMonth}
              pattern="\d{4}-\d{2}"
              placeholder={t("period_placeholder")}
              title={t("period_placeholder")}
              className={FIELD}
            />
          </label>
          <button
            type="submit"
            disabled={busy}
            className="h-10 px-5 rounded-full bg-ojo-gold text-ojo-black text-sm font-medium disabled:opacity-50"
          >
            {t("create")}
          </button>
        </form>
      )}
      {data.runs.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("runs_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.runs.map((r) => (
            <li key={r.id}>
              <Link
                href={`${BASE}?nomina=${r.id}`}
                aria-current={selected === r.id ? "page" : undefined}
                className={cn(
                  "flex flex-wrap items-center gap-x-4 gap-y-1 py-3",
                  selected === r.id
                    ? "text-ojo-gold"
                    : "text-ojo-cream/85 hover:text-ojo-cream"
                )}
              >
                <span className="flex-1">{formatPeriod(r.period, locale)}</span>
                <span className="text-xs rounded-full border border-ojo-line px-2 py-0.5">
                  {t(`status.${r.status}`)}
                </span>
                <span className="text-xs text-ojo-cream/70 tabular-nums">
                  {t("people", { n: r.employees })} · {t("net")}{" "}
                  {formatMoney(Number(r.net), locale)} · {t("cost")}{" "}
                  {formatMoney(Number(r.cost), locale)}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
