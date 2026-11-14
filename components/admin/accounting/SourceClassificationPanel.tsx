"use client";

import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { formatDate, formatDateKey, formatMoney } from "@/lib/utils";
import { postableAccounts, type ChartData } from "@/lib/accounting-pure";
import type { ClassificationData } from "@/lib/accounting-auto-pure";
import { classifySource } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { CARD, FIELD } from "@/components/admin/accounting/ui";

type SourceKind = "expense" | "cash_movement" | "purchase";

/**
 * Clasificar (G16b): a qué cuenta va cada gasto fijo del restaurante, cada
 * movimiento de caja (entrada, salida o devolución) y cada compra. Sin
 * cuenta, van a «por clasificar» (que no deja cerrar el mes) o a su cuenta
 * de siempre. Al elegir, el asiento se rehace al momento; lo aprobado no
 * cambia: nace la reclasificación con la fecha del hecho.
 */
export default function SourceClassificationPanel({
  data,
  chart,
}: {
  data: ClassificationData;
  chart: ChartData;
}) {
  const t = useTranslations("admin.accounting.classify");
  const locale = useLocale();
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const accounts = postableAccounts(chart.accounts);
  const money = (n: number) => formatMoney(Number(n), locale);

  async function classify(type: SourceKind, id: string, accountId: string) {
    const r = await run(
      classifySource({ source_type: type, source_id: id, account_id: accountId || null }),
      t("saved")
    );
    if (r) router.refresh();
  }

  function select(type: SourceKind, id: string, value: string | null, name: string) {
    return (
      <select
        value={value ?? ""}
        disabled={!data.can_manage || busy}
        aria-label={t("account_of", { name })}
        onChange={(e) => void classify(type, id, e.target.value)}
        className={FIELD}
      >
        <option value="">{t("unclassified")}</option>
        {accounts
          .filter(
            (a) => a.type === "expense" || a.type === "asset" || a.type === "liability"
          )
          .map((a) => (
            <option key={a.id} value={a.id}>
              {a.code} {a.name}
            </option>
          ))}
      </select>
    );
  }

  return (
    <section className={`${CARD} space-y-5`} data-testid="accounting-classify">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("hint", { days: data.days })}</p>
      </div>

      <div className="space-y-2" data-testid="classify-expenses">
        <h3 className="text-sm text-ojo-cream">{t("expenses_title")}</h3>
        {data.expenses.length === 0 ? (
          <p className="text-xs text-ojo-cream/70">{t("none")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/40 text-sm">
            {data.expenses.map((e) => (
              <li
                key={e.id}
                className="grid grid-cols-1 gap-2 py-2 sm:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)] sm:items-center"
              >
                <span className="text-ojo-cream/85">
                  {e.name} · {money(e.amount)} · {t(`frequencies.${e.frequency}`)}
                  {e.end_date &&
                    ` · ${t("until", { date: formatDateKey(e.end_date, locale) })}`}
                </span>
                {select("expense", e.id, e.account_id, e.name)}
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="space-y-2" data-testid="classify-cash">
        <h3 className="text-sm text-ojo-cream">{t("cash_title")}</h3>
        {data.cash_movements.length === 0 ? (
          <p className="text-xs text-ojo-cream/70">{t("none")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/40 text-sm">
            {data.cash_movements.map((m) => (
              <li
                key={m.id}
                className="grid grid-cols-1 gap-2 py-2 sm:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)] sm:items-center"
              >
                <span className="text-ojo-cream/85">
                  {formatDate(m.at, locale)} · {t(`kinds.${m.kind}`)} · {money(m.amount)}{" "}
                  · {m.reason}
                  <span className="block text-xs text-ojo-cream/70">
                    {m.branch} · {m.register}
                  </span>
                </span>
                {select("cash_movement", m.id, m.account_id, m.reason)}
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="space-y-2" data-testid="classify-purchases">
        <h3 className="text-sm text-ojo-cream">{t("purchases_title")}</h3>
        <p className="text-xs text-ojo-cream/70">{t("purchases_hint")}</p>
        {data.purchases.length === 0 ? (
          <p className="text-xs text-ojo-cream/70">{t("none")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/40 text-sm">
            {data.purchases.map((p) => (
              <li
                key={p.id}
                className="grid grid-cols-1 gap-2 py-2 sm:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)] sm:items-center"
              >
                <span className="text-ojo-cream/85">
                  {formatDate(p.at, locale)} · {p.item} · {money(p.total)}
                </span>
                {select("purchase", p.id, p.account_id, p.item)}
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}
