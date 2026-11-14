"use client";

import Link from "next/link";
import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatDateKey, formatMoney } from "@/lib/utils";
import type { EntriesPage } from "@/lib/accounting-pure";
import { approveEntries } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, TD_NUM, TH } from "@/components/admin/accounting/ui";

/**
 * Los asientos de un rango, del más nuevo al más viejo: se abren uno por uno
 * y los borradores se aprueban de a varios. La base decide cada uno (cuadra,
 * mes abierto, cuatro ojos) y dice por qué no aprobó los que no.
 */
export default function EntriesList({
  page,
  query,
  selected,
}: {
  page: EntriesPage;
  /** Los filtros de la URL, para armar los enlaces. */
  query: string;
  selected: string | null;
}) {
  const t = useTranslations("admin.accounting.entries");
  const ts = useTranslations("admin.accounting");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const [ids, setIds] = useState<string[]>([]);
  const drafts = page.entries.filter((e) => e.status === "draft");
  const last = page.entries.at(-1);
  const toggle = (id: string) =>
    setIds((cur) => (cur.includes(id) ? cur.filter((x) => x !== id) : [...cur, id]));

  async function approve() {
    const r = (await run(approveEntries(ids))) as {
      approved?: number;
      rejected?: { message: string }[];
    } | null;
    if (!r) return;
    toast.success(t("approved", { count: r.approved ?? 0 }));
    for (const x of r.rejected ?? []) toast.error(x.message);
    setIds([]);
  }

  return (
    <section className={`${CARD} space-y-3`} data-testid="accounting-entries">
      {page.can_approve && drafts.length > 0 && (
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            disabled={busy || ids.length === 0}
            onClick={() => void approve()}
            className={BUTTON}
          >
            {t("approve_selected", { count: ids.length })}
          </button>
          <button
            type="button"
            onClick={() => setIds(drafts.map((d) => d.id))}
            className="text-xs text-ojo-cream/70 underline"
          >
            {t("select_drafts")}
          </button>
        </div>
      )}
      {page.entries.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[40rem] text-xs">
            <caption className="sr-only">{t("caption")}</caption>
            <thead className="text-ojo-cream/70">
              <tr>
                <th scope="col" className={TH}>
                  <span className="sr-only">{t("select")}</span>
                </th>
                <th scope="col" className={TH}>
                  {t("date")}
                </th>
                <th scope="col" className={TH}>
                  {t("number")}
                </th>
                <th scope="col" className={TH}>
                  {t("memo")}
                </th>
                <th scope="col" className={TH}>
                  {t("status")}
                </th>
                <th scope="col" className={`${TH} text-right`}>
                  {t("amount")}
                </th>
              </tr>
            </thead>
            <tbody>
              {page.entries.map((e) => (
                <tr
                  key={e.id}
                  className="border-t border-ojo-line/40"
                  aria-current={selected === e.id ? "true" : undefined}
                >
                  <td className="py-1 pr-2">
                    {page.can_approve && e.status === "draft" && (
                      <input
                        type="checkbox"
                        checked={ids.includes(e.id)}
                        onChange={() => toggle(e.id)}
                        aria-label={t("select_one", { memo: e.memo })}
                      />
                    )}
                  </td>
                  <td className="py-1 pr-2 tabular-nums">
                    {formatDateKey(e.entry_date, locale)}
                  </td>
                  <td className="py-1 pr-2 tabular-nums">
                    {e.number ?? (e.status === "posted" ? t("provisional") : "—")}
                  </td>
                  <td className="py-1 pr-2">
                    <Link
                      href={`/admin/contabilidad/asientos?${query}&asiento=${e.id}`}
                      className="text-ojo-gold underline"
                    >
                      {e.memo}
                    </Link>
                    <span className="block text-ojo-cream/70">
                      {ts(`families.${e.family}`)}
                      {e.warnings > 0 && ` · ${t("with_warnings")}`}
                      {e.reversed_by && ` · ${t("reversed")}`}
                    </span>
                  </td>
                  <td className="py-1 pr-2">{ts(`statuses.${e.status}`)}</td>
                  <td className={TD_NUM}>{formatMoney(Number(e.debit), locale)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      {last && page.entries.length === page.page_size && (
        <Link
          href={`/admin/contabilidad/asientos?${query}&antes=${last.entry_date}.${last.seq}`}
          className="text-xs text-ojo-gold underline"
        >
          {t("older")}
        </Link>
      )}
    </section>
  );
}
