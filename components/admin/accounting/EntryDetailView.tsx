"use client";

import Link from "next/link";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatDateKey, formatMoney } from "@/lib/utils";
import type { EntryDetail } from "@/lib/accounting-pure";
import {
  approveEntries,
  deleteDraftEntry,
  reverseEntry,
} from "@/lib/services/accounting";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import EntrySourcesList from "@/components/admin/accounting/EntrySourcesList";
import {
  BUTTON,
  CARD,
  DANGER,
  FIELD,
  LABEL,
  TD_NUM,
  TH,
} from "@/components/admin/accounting/ui";

const REASON_MIN = 5;
const REASON_MAX = 300;

/**
 * Un asiento con sus líneas (G16a): lo que dice la base y lo que se puede
 * hacer según su estado y el permiso. Aprobar lo decide la base (cuadra, mes
 * abierto, cuatro ojos); un manual aprobado se revierte con otro asiento.
 */
export default function EntryDetailView({
  data,
  query,
  today,
}: {
  data: EntryDetail;
  query: string;
  today: string;
}) {
  const t = useTranslations("admin.accounting.detail");
  const ts = useTranslations("admin.accounting");
  const locale = useLocale();
  const router = useRouter();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  const [date, setDate] = useState(today);
  const e = data.entry;
  const money = (n: number) => formatMoney(Number(n), locale);
  const sum = (k: "debit" | "credit") => data.lines.reduce((s, l) => s + Number(l[k]), 0);
  const manualDraft = e.status === "draft" && e.origin === "manual" && !e.reversal_of;
  const canReverse =
    data.can_approve &&
    e.status === "posted" &&
    e.origin === "manual" &&
    !e.reversed_by &&
    !e.reversal_of;

  async function approve() {
    const r = (await run(approveEntries([e.id]))) as {
      approved?: number;
      rejected?: { message: string }[];
    } | null;
    if (!r) return;
    if (r.approved) toast.success(t("approved"));
    for (const x of r.rejected ?? []) toast.error(x.message);
  }

  async function remove() {
    if (!(await ask({ message: t("delete_confirm"), danger: true }))) return;
    const r = await run(deleteDraftEntry(e.id), t("deleted"));
    if (r) router.push(`/admin/contabilidad/asientos?${query}`);
  }

  async function reverse() {
    const r = (await run(
      reverseEntry({ id: e.id, entry_date: date, reason }),
      t("reversed")
    )) as {
      id?: string;
    } | null;
    if (r?.id) router.push(`/admin/contabilidad/asientos?${query}&asiento=${r.id}`);
  }

  return (
    <section className={`${CARD} space-y-4`} data-testid="accounting-entry">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{e.memo}</h2>
        <p className="text-sm text-ojo-cream/70">
          {formatDateKey(e.entry_date, locale)} · {e.legal_name} ·{" "}
          {e.number ? t("number", { number: e.number }) : t("no_number")} ·{" "}
          {ts(`statuses.${e.status}`)} · {ts(`origins.${e.origin}`)}
        </p>
        {e.reversal_of && (
          <Link
            href={`/admin/contabilidad/asientos?${query}&asiento=${e.reversal_of}`}
            className="text-xs text-ojo-gold underline"
          >
            {t("reversal_of")}
          </Link>
        )}
        {e.reversed_by && (
          <Link
            href={`/admin/contabilidad/asientos?${query}&asiento=${e.reversed_by}`}
            className="block text-xs text-ojo-gold underline"
          >
            {t("reversed_by")}
          </Link>
        )}
      </div>
      {e.warnings.length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-gold" aria-label={t("warnings")}>
          {e.warnings.map((w) => (
            <li key={w}>{w}</li>
          ))}
        </ul>
      )}
      <div className="overflow-x-auto">
        <table className="w-full min-w-[36rem] text-xs" data-testid="accounting-lines">
          <caption className="sr-only">{t("lines")}</caption>
          <thead className="text-ojo-cream/70">
            <tr>
              <th scope="col" className={TH}>
                {t("account")}
              </th>
              <th scope="col" className={TH}>
                {t("branch")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("debit")}
              </th>
              <th scope="col" className={`${TH} text-right`}>
                {t("credit")}
              </th>
            </tr>
          </thead>
          <tbody>
            {data.lines.map((l) => (
              <tr key={l.line_no} className="border-t border-ojo-line/40">
                <th scope="row" className="py-1 pr-2 text-left font-normal">
                  {l.code} {l.name}
                  {l.memo && <span className="block text-ojo-cream/70">{l.memo}</span>}
                </th>
                <td className="py-1 pr-2">{l.branch ?? "—"}</td>
                <td className={TD_NUM}>{Number(l.debit) > 0 ? money(l.debit) : ""}</td>
                <td className={TD_NUM}>{Number(l.credit) > 0 ? money(l.credit) : ""}</td>
              </tr>
            ))}
            <tr className="border-t border-ojo-line font-medium">
              <th scope="row" className="py-1 pr-2 text-left" colSpan={2}>
                {t("totals")}
              </th>
              <td className={TD_NUM}>{money(sum("debit"))}</td>
              <td className={TD_NUM}>{money(sum("credit"))}</td>
            </tr>
          </tbody>
        </table>
      </div>
      {e.origin === "auto" && (
        <EntrySourcesList sources={data.sources} total={data.source_count} />
      )}
      <div className="flex flex-wrap items-end gap-2">
        {data.can_approve && e.status === "draft" && (
          <button
            type="button"
            disabled={busy}
            onClick={() => void approve()}
            className={BUTTON}
          >
            {t("approve")}
          </button>
        )}
        {e.status === "draft" && !data.can_approve && e.mine && (
          <p className="text-xs text-ojo-cream/70">{t("four_eyes")}</p>
        )}
        {data.can_manage && manualDraft && (
          <>
            <Link
              href={`/admin/contabilidad/asientos?${query}&editar=${e.id}`}
              className={`${BUTTON} inline-flex items-center`}
            >
              {t("edit")}
            </Link>
            <button
              type="button"
              disabled={busy}
              onClick={() => void remove()}
              className={DANGER}
            >
              {t("delete")}
            </button>
          </>
        )}
        {canReverse && (
          <>
            <label className={LABEL}>
              {t("reverse_date")}
              <input
                type="date"
                value={date}
                min={e.entry_date}
                onChange={(ev) => setDate(ev.target.value)}
                className={FIELD}
              />
            </label>
            <input
              value={reason}
              maxLength={REASON_MAX}
              onChange={(ev) => setReason(ev.target.value)}
              placeholder={t("reverse_reason")}
              aria-label={t("reverse_reason")}
              className={`${FIELD} max-w-sm`}
            />
            <button
              type="button"
              disabled={busy || reason.trim().length < REASON_MIN}
              onClick={() => void reverse()}
              className={DANGER}
            >
              {t("reverse")}
            </button>
          </>
        )}
      </div>
    </section>
  );
}
