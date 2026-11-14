"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import {
  ACCOUNT_TYPES,
  SECTIONS_BY_TYPE,
  chartTree,
  type AccountSection,
  type AccountType,
  type ChartData,
  type LedgerAccount,
} from "@/lib/accounting-pure";
import { saveLedgerAccount } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, FIELD, LABEL, PRIMARY } from "@/components/admin/accounting/ui";

const NAME_MAX = 120;
const INDENT_REM = 1;

interface Form {
  id: string | null;
  code: string;
  name: string;
  parent_id: string;
  type: AccountType;
  section: AccountSection;
  is_postable: boolean;
  active: boolean;
}
const NEW: Form = {
  id: null,
  code: "",
  name: "",
  parent_id: "",
  type: "expense",
  section: "operating_expense",
  is_postable: true,
  active: true,
};

/**
 * El plan de cuentas (G16a): el árbol en orden de código y, para quien lleva
 * los libros, crear o cambiar una cuenta («crear nueva opción», R30). La
 * base cuida las reglas: una madre no recibe movimientos; el tipo de una
 * cuenta con movimientos no cambia; con saldo o con un rol no se apaga.
 */
export default function ChartOfAccountsPanel({ data }: { data: ChartData }) {
  const t = useTranslations("admin.accounting.chart");
  const { busy, run } = useRpcRunner();
  const [form, setForm] = useState<Form | null>(null);
  const tree = chartTree(data.accounts);
  const parents = tree.filter((a) => !a.is_postable);

  function edit(a: LedgerAccount) {
    setForm({
      id: a.id,
      code: a.code,
      name: a.name,
      parent_id: a.parent_id ?? "",
      type: a.type,
      section: a.section,
      is_postable: a.is_postable,
      active: a.active,
    });
  }

  async function save() {
    if (!form) return;
    const r = await run(
      saveLedgerAccount({ ...form, parent_id: form.parent_id || null }),
      t("saved")
    );
    if (r) setForm(null);
  }

  return (
    <section className={`${CARD} space-y-4`} data-testid="accounting-chart">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        {data.can_manage && (
          <button type="button" onClick={() => setForm({ ...NEW })} className={BUTTON}>
            {t("new")}
          </button>
        )}
      </div>
      {form && (
        <div
          className="grid gap-3 rounded-2xl border border-ojo-line/60 p-4 sm:grid-cols-2"
          data-testid="account-form"
        >
          <label className={LABEL}>
            {t("code")}
            <input
              value={form.code}
              onChange={(e) => setForm({ ...form, code: e.target.value })}
              className={FIELD}
            />
          </label>
          <label className={LABEL}>
            {t("name")}
            <input
              value={form.name}
              maxLength={NAME_MAX}
              onChange={(e) => setForm({ ...form, name: e.target.value })}
              className={FIELD}
            />
          </label>
          <label className={LABEL}>
            {t("parent")}
            <select
              value={form.parent_id}
              onChange={(e) => setForm({ ...form, parent_id: e.target.value })}
              className={FIELD}
            >
              <option value="">{t("no_parent")}</option>
              {parents.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.code} {p.name}
                </option>
              ))}
            </select>
          </label>
          <label className={LABEL}>
            {t("type")}
            <select
              value={form.type}
              onChange={(e) => {
                const type = e.target.value as AccountType;
                setForm({ ...form, type, section: SECTIONS_BY_TYPE[type][0] });
              }}
              className={FIELD}
            >
              {ACCOUNT_TYPES.map((ty) => (
                <option key={ty} value={ty}>
                  {t(`types.${ty}`)}
                </option>
              ))}
            </select>
          </label>
          <label className={LABEL}>
            {t("section")}
            <select
              value={form.section}
              onChange={(e) =>
                setForm({ ...form, section: e.target.value as AccountSection })
              }
              className={FIELD}
            >
              {SECTIONS_BY_TYPE[form.type].map((s) => (
                <option key={s} value={s}>
                  {t(`sections.${s}`)}
                </option>
              ))}
            </select>
          </label>
          <div className="flex flex-wrap items-center gap-4 text-sm text-ojo-cream/85">
            <label className="inline-flex items-center gap-2">
              <input
                type="checkbox"
                checked={form.is_postable}
                onChange={(e) => setForm({ ...form, is_postable: e.target.checked })}
              />
              {t("postable")}
            </label>
            <label className="inline-flex items-center gap-2">
              <input
                type="checkbox"
                checked={form.active}
                onChange={(e) => setForm({ ...form, active: e.target.checked })}
              />
              {t("active")}
            </label>
          </div>
          <div className="flex gap-2 sm:col-span-2">
            <button
              type="button"
              disabled={busy}
              onClick={() => void save()}
              className={PRIMARY}
            >
              {t("save")}
            </button>
            <button type="button" onClick={() => setForm(null)} className={BUTTON}>
              {t("cancel")}
            </button>
          </div>
        </div>
      )}
      <ul className="divide-y divide-ojo-line/40 text-sm">
        {tree.map((a) => (
          <li
            key={a.id}
            className="flex items-center justify-between gap-2 py-1.5"
            style={{ paddingLeft: `${a.depth * INDENT_REM}rem` }}
          >
            {/* Lote 4 (p3): un nombre largo se parte en su caja y «Editar» sigue a la derecha. */}
            <span
              className={`min-w-0 flex-1 ${
                a.is_postable ? "text-ojo-cream/85" : "font-medium text-ojo-cream"
              }`}
            >
              <span className="tabular-nums text-ojo-cream/70">{a.code}</span> {a.name}
              {!a.active && (
                <span className="text-xs text-ojo-cream/70"> · {t("inactive")}</span>
              )}
              {a.is_suspense && (
                <span className="text-xs text-ojo-gold"> · {t("suspense")}</span>
              )}
            </span>
            {data.can_manage && (
              <button
                type="button"
                onClick={() => edit(a)}
                aria-label={t("edit_label", { name: a.name })}
                className="shrink-0 text-xs text-ojo-gold underline"
              >
                {t("edit")}
              </button>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}
