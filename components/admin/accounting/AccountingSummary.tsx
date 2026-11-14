"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { AlertTriangle } from "lucide-react";
import { formatDate, formatDateKey, formatMoney } from "@/lib/utils";
import { localeTag } from "@/i18n/config";
import type { AccountingOverview } from "@/lib/accounting-pure";
import { unclassifiedParts } from "@/lib/accounting-auto-pure";
import GeneratePanel from "@/components/admin/accounting/GeneratePanel";
import { CARD } from "@/components/admin/accounting/ui";

/**
 * Contabilidad → Resumen (G16a y G16b): lo que falta para llevar los libros
 * (la fecha de inicio, el plan validado, los roles sin cuenta), generar y
 * simular los asientos automáticos, lo que dejó la última corrida, los
 * borradores por aprobar y lo que está «por clasificar», que no deja cerrar
 * el mes. Lote 4 (p3): son dos cosas y se nombran distinto: los orígenes sin
 * cuenta (todavía sin asiento, el aviso de arriba) y el saldo de las cuentas
 * «por clasificar» de los libros (la tarjeta), que también los menciona para
 * no decir «nada por clasificar» mientras el aviso dice lo contrario.
 */
export default function AccountingSummary({ data }: { data: AccountingOverview }) {
  const t = useTranslations("admin.accounting.summary");
  const ts = useTranslations("admin.accounting");
  const tg = useTranslations("admin.accounting.generate");
  const locale = useLocale();
  const router = useRouter();
  const money = (n: number) => formatMoney(Number(n), locale);
  const notKeeping = data.entities.filter((e) => !e.keeps_books);
  const entityName = (id: string) =>
    data.entities.find((e) => e.id === id)?.legal_name ?? "";
  const sync = data.sync;
  const syncResult = "ok" in sync.result ? sync.result : null;
  const unclassified = unclassifiedParts(data.unclassified);
  const unclassifiedItems = new Intl.ListFormat(localeTag(locale), {
    type: "conjunction",
  }).format(unclassified.map((p) => t(p.key, { count: p.count })));
  const unclassifiedTotal = unclassified.reduce((s, p) => s + p.count, 0);
  return (
    <div className="space-y-6" data-testid="accounting-summary">
      <div className="space-y-2">
        {!data.settings.start_date && (
          <Banner>
            {t("no_start")}{" "}
            <Link href="/admin/contabilidad/periodos" className="underline">
              {t("go_periods")}
            </Link>
          </Banner>
        )}
        {!data.settings.chart_validated_at && <Banner>{t("chart_provisional")}</Banner>}
        {notKeeping.length > 0 && (
          <Banner>
            {t("not_keeping_books", {
              names: notKeeping.map((e) => e.legal_name).join(", "),
            })}
          </Banner>
        )}
        {data.unmapped_roles.length > 0 && (
          <Banner>
            {t("unmapped_roles", { count: data.unmapped_roles.length })}{" "}
            <Link href="/admin/contabilidad/plan-de-cuentas" className="underline">
              {t("go_chart")}
            </Link>
          </Banner>
        )}
        {unclassified.length > 0 && (
          <Banner>
            {t("unclassified", { items: unclassifiedItems, total: unclassifiedTotal })}{" "}
            <Link href="/admin/contabilidad/plan-de-cuentas" className="underline">
              {t("go_classify")}
            </Link>
          </Banner>
        )}
      </div>
      {data.settings.start_date && (
        <p className="text-sm text-ojo-cream/80">
          {t("start", { date: formatDateKey(data.settings.start_date, locale) })}
        </p>
      )}
      {data.can_manage && (
        <GeneratePanel
          today={data.today}
          hasStart={!!data.settings.start_date}
          onGenerated={() => router.refresh()}
        />
      )}
      <section className={`${CARD} space-y-2`} data-testid="accounting-sync">
        <h2 className="font-display text-xl text-ojo-cream">{t("sync_title")}</h2>
        <p className="text-sm text-ojo-cream/80">
          {sync.last_synced_at
            ? t("sync_last", { date: formatDate(sync.last_synced_at, locale) })
            : t("sync_never")}
        </p>
        {syncResult && syncResult.ok && (
          <p className="text-xs text-ojo-cream/70">
            {tg("generated", {
              synced: syncResult.synced ?? 0,
              unchanged: syncResult.unchanged ?? 0,
              errors: syncResult.error_count ?? 0,
              drafts: syncResult.drafts ?? 0,
            })}
          </p>
        )}
        {syncResult && !syncResult.ok && (
          <p className="text-xs text-ojo-ember">{syncResult.message}</p>
        )}
        {sync.errors.length > 0 && (
          <ul className="space-y-1 text-xs text-ojo-ember" data-testid="sync-errors">
            {sync.errors.map((e) => (
              <li key={`${e.source_type}-${e.source_id}`}>
                {tg(`source_types.${e.source_type}`)} · {e.source_id.slice(0, 8)} ·{" "}
                {e.message}
              </li>
            ))}
          </ul>
        )}
      </section>
      <section className={`${CARD} space-y-3`} data-testid="accounting-drafts">
        <h2 className="font-display text-xl text-ojo-cream">{t("drafts_title")}</h2>
        {data.drafts.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("no_drafts")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/50 text-sm">
            {data.drafts.map((d) => (
              <li
                key={`${d.family}-${d.origin}`}
                className="flex flex-wrap items-center justify-between gap-2 py-2"
              >
                <Link
                  href={`/admin/contabilidad/asientos?estado=draft&familia=${d.family}`}
                  className="text-ojo-gold underline"
                >
                  {ts(`families.${d.family}`)} · {ts(`origins.${d.origin}`)}
                </Link>
                <span className="text-xs text-ojo-cream/80 tabular-nums">
                  {t("drafts_line", { count: d.count, amount: money(d.debit) })}
                </span>
              </li>
            ))}
          </ul>
        )}
      </section>
      <section className={`${CARD} space-y-3`} data-testid="accounting-suspense">
        <h2 className="font-display text-xl text-ojo-cream">{t("suspense_title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("suspense_hint")}</p>
        {unclassified.length > 0 && (
          <p
            className="text-sm text-ojo-cream/80"
            data-testid="accounting-unclassified-sources"
          >
            {t("unclassified_sources", { items: unclassifiedItems })}{" "}
            <Link
              href="/admin/contabilidad/plan-de-cuentas"
              className="text-ojo-gold underline"
            >
              {t("go_classify")}
            </Link>
          </p>
        )}
        {data.suspense.length === 0 ? (
          <p className="text-sm text-ojo-cream/70">{t("no_suspense")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/50 text-sm">
            {data.suspense.map((s) => (
              <li
                key={`${s.account_id}-${s.legal_entity_id}`}
                className="flex flex-wrap items-center justify-between gap-2 py-2"
              >
                <Link
                  href={`/admin/contabilidad/mayor?cuenta=${s.account_id}&ruc=${s.legal_entity_id}`}
                  className="text-ojo-gold underline"
                >
                  {s.code} {s.name}
                  {data.entities.length > 1 && ` · ${entityName(s.legal_entity_id)}`}
                </Link>
                <span className="text-xs text-ojo-ember tabular-nums">
                  {money(s.balance)}
                </span>
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}

function Banner({ children }: { children: React.ReactNode }) {
  return (
    <p className="flex items-start gap-2 rounded-2xl border border-ojo-gold/40 p-3 text-xs text-ojo-cream/85">
      <AlertTriangle className="mt-0.5 h-4 w-4 flex-none text-ojo-gold" aria-hidden />
      <span>{children}</span>
    </p>
  );
}
