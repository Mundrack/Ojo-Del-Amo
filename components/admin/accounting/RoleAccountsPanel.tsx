"use client";

import { useTranslations } from "next-intl";
import { postableAccounts, type ChartData } from "@/lib/accounting-pure";
import { setRoleAccount } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { CARD, FIELD } from "@/components/admin/accounting/ui";

/**
 * Las cuentas del sistema (G16a): a qué cuenta del plan va cada parte de un
 * asiento automático (caja, ventas, IVA, sueldos…). Solo se ofrecen cuentas
 * del tipo que pide cada rol; la base lo vuelve a exigir.
 */
export default function RoleAccountsPanel({ data }: { data: ChartData }) {
  const t = useTranslations("admin.accounting.roles");
  const { busy, run } = useRpcRunner();
  const accounts = postableAccounts(data.accounts);
  return (
    <section className={`${CARD} space-y-3`} data-testid="accounting-roles">
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      <ul className="divide-y divide-ojo-line/40 text-sm">
        {data.roles.map((r) => (
          <li
            key={r.key}
            // Columnas que se encogen: los nombres largos de las cuentas no sacan
            // la lista de la pantalla del celular (B6.5).
            className="grid grid-cols-1 gap-2 py-2 sm:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)] sm:items-center"
          >
            <span className="text-ojo-cream/85">
              {t(`keys.${r.key}`)}
              {r.is_suspense && (
                <span className="text-xs text-ojo-gold"> · {t("suspense")}</span>
              )}
              {r.retired && (
                <span className="text-xs text-ojo-cream/70"> · {t("retired")}</span>
              )}
            </span>
            <select
              value={r.account_id ?? ""}
              disabled={!data.can_manage || busy}
              aria-label={t("account_of", { role: t(`keys.${r.key}`) })}
              onChange={(e) =>
                void run(
                  setRoleAccount({ role: r.key, account_id: e.target.value }),
                  t("saved")
                )
              }
              className={FIELD}
            >
              {!r.account_id && <option value="">{t("unmapped")}</option>}
              {accounts
                .filter((a) => a.type === r.expected_type)
                .map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.code} {a.name}
                  </option>
                ))}
            </select>
          </li>
        ))}
      </ul>
    </section>
  );
}
