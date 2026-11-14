"use client";

import { useLocale, useTranslations } from "next-intl";
import { localeTag } from "@/i18n/config";
import { raiseSalariesToMinimum } from "@/lib/services/rrhh";
import { provisionalKeys, type PayrollRunDetail } from "@/lib/payroll-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import LegalNoticesBox from "@/components/admin/rrhh/LegalNoticesBox";

const BUTTON =
  "h-8 px-3 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold";

/**
 * Lo que hay que saber antes de avanzar una nómina (G12): lo que la bloquea,
 * si cambió algo después de calcular, los valores provisionales, los avisos
 * legales sin confirmar (con sus botones) y los avisos del cálculo.
 */
export default function PayrollRunNotices({ data }: { data: PayrollRunDetail }) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const r = data.run;
  const provisional = provisionalKeys(r.params).map((k) => data.param_labels[k] ?? k);
  const list = (items: string[]) =>
    new Intl.ListFormat(localeTag(locale), { type: "conjunction" }).format(items);

  async function raise() {
    const n = data.below_minimum;
    if (!(await ask({ message: t("raise_confirm", { n }), okLabel: t("raise", { n }) })))
      return;
    await run(raiseSalariesToMinimum(r.id), t("raised"));
  }

  return (
    <div className="space-y-3 text-xs">
      {data.stale && r.status !== "closed" && (
        <p className="rounded-2xl border border-ojo-ember/50 p-3 text-ojo-ember">
          {t("stale")}
        </p>
      )}
      {r.blockers.length > 0 && (
        <div
          className="rounded-2xl border border-ojo-ember/50 p-3 space-y-1"
          data-testid="payroll-blockers"
        >
          <p className="text-ojo-ember">{t("blockers_title")}</p>
          <ul className="list-disc pl-5 text-ojo-cream/85">
            {r.blockers.map((b, i) => (
              <li key={`${i}-${b}`}>{b}</li>
            ))}
          </ul>
          {data.below_minimum > 0 &&
            data.can_manage &&
            data.can_review &&
            r.status === "draft" && (
              <button
                type="button"
                disabled={busy}
                className={BUTTON}
                onClick={() => void raise()}
              >
                {t("raise", { n: data.below_minimum })}
              </button>
            )}
        </div>
      )}
      <LegalNoticesBox
        notices={data.pending_notices}
        canReview={data.can_review}
        canApprove={data.can_approve}
      />
      {provisional.length > 0 && (
        <p className="text-ojo-ember">{t("provisional", { keys: list(provisional) })}</p>
      )}
      {r.warnings.length > 0 && (
        <ul className="space-y-1 text-ojo-ember" data-testid="payroll-warnings">
          {r.warnings.map((w, i) => (
            <li key={`${i}-${w}`}>{w}</li>
          ))}
        </ul>
      )}
    </div>
  );
}
