"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney } from "@/lib/utils";
import {
  draftTotals,
  toCents,
  type AccountingBranch,
  type AccountingEntity,
  type DraftLine,
  type EntryDetail,
  type LedgerAccount,
} from "@/lib/accounting-pure";
import { saveManualEntry } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, FIELD, LABEL, PRIMARY } from "@/components/admin/accounting/ui";

const MAX_LINES = 200;
const MEMO_MAX = 300;
const LINE_MEMO_MAX = 200;
const CENTS = 100;
const EMPTY: DraftLine = {
  account_id: "",
  debit: "",
  credit: "",
  branch_id: "",
  memo: "",
};

/**
 * Un asiento manual (o el de apertura) en borrador (G16a): cuentas que
 * reciben movimientos, cada línea al debe o al haber, y la suma en vivo. La
 * base vuelve a validar todo; un asiento que no cuadra se guarda, pero no
 * se aprueba. Lo aprueba otra persona, salvo el dueño.
 */
export default function ManualEntryEditor({
  accounts,
  branches,
  entities,
  initial,
  defaultDate,
  family,
  query,
}: {
  accounts: LedgerAccount[];
  branches: AccountingBranch[];
  entities: AccountingEntity[];
  initial: EntryDetail | null;
  defaultDate: string;
  family: "manual" | "opening";
  query: string;
}) {
  const t = useTranslations("admin.accounting.editor");
  const locale = useLocale();
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [date, setDate] = useState(initial?.entry.entry_date ?? defaultDate);
  const [memo, setMemo] = useState(initial?.entry.memo ?? "");
  const [entity, setEntity] = useState(
    initial?.entry.legal_entity_id ??
      entities.find((e) => e.is_default)?.id ??
      entities[0]?.id ??
      ""
  );
  const [lines, setLines] = useState<DraftLine[]>(
    initial
      ? initial.lines.map((l) => ({
          account_id: l.account_id,
          debit: Number(l.debit) > 0 ? String(l.debit) : "",
          credit: Number(l.credit) > 0 ? String(l.credit) : "",
          branch_id: l.branch_id ?? "",
          memo: l.memo ?? "",
        }))
      : [{ ...EMPTY }, { ...EMPTY }]
  );
  const totals = draftTotals(lines);
  const entityBranches = branches.filter((b) => b.legal_entity_id === entity);
  const set = (i: number, patch: Partial<DraftLine>) =>
    setLines((cur) => cur.map((l, j) => (j === i ? { ...l, ...patch } : l)));

  async function save() {
    const r = (await run(
      saveManualEntry({
        id: initial?.entry.id ?? null,
        entry_date: date,
        memo,
        family: initial ? (initial.entry.family as "manual" | "opening") : family,
        legal_entity_id: entity || null,
        lines: lines.map((l) => ({
          account_id: l.account_id,
          debit: (toCents(l.debit) ?? 0) / CENTS,
          credit: (toCents(l.credit) ?? 0) / CENTS,
          branch_id: l.branch_id || null,
          memo: l.memo || null,
        })),
      }),
      t("saved")
    )) as { id?: string } | null;
    if (r?.id) router.push(`/admin/contabilidad/asientos?${query}&asiento=${r.id}`);
  }

  return (
    <section className={`${CARD} space-y-4`} data-testid="accounting-editor">
      <h2 className="font-display text-xl text-ojo-cream">
        {initial
          ? t("title_edit")
          : family === "opening"
            ? t("title_opening")
            : t("title_new")}
      </h2>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      <div className="flex flex-wrap items-end gap-3">
        <label className={LABEL}>
          {t("date")}
          <input
            type="date"
            value={date}
            onChange={(e) => setDate(e.target.value)}
            className={FIELD}
          />
        </label>
        {entities.length > 1 && (
          <label className={LABEL}>
            {t("entity")}
            <select
              value={entity}
              onChange={(e) => setEntity(e.target.value)}
              className={FIELD}
            >
              {entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.legal_name}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={`${LABEL} min-w-[16rem] flex-1`}>
          {t("memo")}
          <input
            value={memo}
            maxLength={MEMO_MAX}
            onChange={(e) => setMemo(e.target.value)}
            className={FIELD}
          />
        </label>
      </div>
      <ol className="space-y-2">
        {lines.map((l, i) => (
          <li
            key={i}
            className="grid gap-2 sm:grid-cols-[2fr_1fr_1fr_1fr_1.5fr_auto] items-end"
          >
            <label className={LABEL}>
              {t("account", { n: i + 1 })}
              <select
                value={l.account_id}
                onChange={(e) => set(i, { account_id: e.target.value })}
                className={FIELD}
              >
                <option value="">{t("choose_account")}</option>
                {accounts.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.code} {a.name}
                  </option>
                ))}
              </select>
            </label>
            <label className={LABEL}>
              {t("debit")}
              <input
                inputMode="decimal"
                value={l.debit}
                onChange={(e) => set(i, { debit: e.target.value })}
                className={FIELD}
              />
            </label>
            <label className={LABEL}>
              {t("credit")}
              <input
                inputMode="decimal"
                value={l.credit}
                onChange={(e) => set(i, { credit: e.target.value })}
                className={FIELD}
              />
            </label>
            <label className={LABEL}>
              {t("branch")}
              <select
                value={l.branch_id}
                onChange={(e) => set(i, { branch_id: e.target.value })}
                className={FIELD}
              >
                <option value="">—</option>
                {entityBranches.map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.name}
                  </option>
                ))}
              </select>
            </label>
            <label className={LABEL}>
              {t("line_memo")}
              <input
                value={l.memo}
                maxLength={LINE_MEMO_MAX}
                onChange={(e) => set(i, { memo: e.target.value })}
                className={FIELD}
              />
            </label>
            <button
              type="button"
              disabled={lines.length <= 2}
              onClick={() => setLines((cur) => cur.filter((_, j) => j !== i))}
              aria-label={t("remove_line", { n: i + 1 })}
              className="h-10 px-3 text-xs text-ojo-cream/70 disabled:opacity-30"
            >
              ×
            </button>
          </li>
        ))}
      </ol>
      <div className="flex flex-wrap items-center gap-3">
        <button
          type="button"
          disabled={lines.length >= MAX_LINES}
          onClick={() => setLines((cur) => [...cur, { ...EMPTY }])}
          className={BUTTON}
        >
          {t("add_line")}
        </button>
        <p
          className={`text-sm tabular-nums ${totals.balanced ? "text-ojo-gold" : "text-ojo-ember"}`}
          data-testid="accounting-balance"
          aria-live="polite"
        >
          {t("totals", {
            debit: formatMoney(totals.debit, locale),
            credit: formatMoney(totals.credit, locale),
          })}{" "}
          ·{" "}
          {totals.balanced
            ? t("balanced")
            : t("difference", { amount: formatMoney(Math.abs(totals.diff), locale) })}
        </p>
      </div>
      {!totals.linesOk && <p className="text-xs text-ojo-ember">{t("lines_hint")}</p>}
      <button
        type="button"
        disabled={busy || !totals.linesOk || memo.trim().length < 3}
        onClick={() => void save()}
        className={PRIMARY}
      >
        {t("save")}
      </button>
    </section>
  );
}
