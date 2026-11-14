"use client";

import { useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { FISCAL_CLASSES, type AssetCategory, type FiscalClass } from "@/lib/assets-pure";
import { saveAssetCategory } from "@/lib/services/assets";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import {
  BUTTON,
  CARD,
  FIELD,
  LABEL,
  PRIMARY,
  TD_NUM,
  TH,
} from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";
import { formatPercent } from "@/lib/utils";

interface Draft {
  id: string | null;
  name: string;
  fiscal_class: FiscalClass;
  default_life_months: string;
  active: boolean;
}

const EMPTY: Draft = {
  id: null,
  name: "",
  fiscal_class: "machinery",
  default_life_months: "120",
  active: true,
};

/**
 * Las categorías de bienes (G15a, R30): cada una ligada a una clase fiscal
 * de la ley, que manda el tope del SRI. La clase no cambia si ya tiene
 * bienes; las del sistema se renombran o apagan.
 */
export default function AssetCategoriesPanel({
  categories,
  canManage,
}: {
  categories: AssetCategory[];
  canManage: boolean;
}) {
  const t = useTranslations("admin.assets.categories");
  const tc = useTranslations("admin.assets.classes");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const [draft, setDraft] = useState<Draft | null>(null);
  const editing = draft?.id ? categories.find((c) => c.id === draft.id) : null;
  const classLocked = (editing?.assets ?? 0) > 0;

  async function save() {
    if (!draft) return;
    const r = await run(
      saveAssetCategory({
        id: draft.id,
        name: draft.name,
        fiscal_class: draft.fiscal_class,
        default_life_months:
          draft.fiscal_class === "land" ? null : Number(draft.default_life_months),
        active: draft.active,
      }),
      t("saved")
    );
    if (r) setDraft(null);
  }

  return (
    <section className={`${CARD} space-y-4`} data-testid="assets-categories">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
        {canManage && !draft && (
          <button type="button" onClick={() => setDraft(EMPTY)} className={BUTTON}>
            {t("new")}
          </button>
        )}
      </div>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      <TableScroll label={t("title")}>
        <table className="w-full text-sm">
          <thead className="text-xs text-ojo-cream/70">
            <tr>
              <th className={TH}>{t("col_name")}</th>
              <th className={TH}>{t("col_class")}</th>
              <th className={`${TH} text-right`}>{t("col_cap")}</th>
              <th className={`${TH} text-right`}>{t("col_life")}</th>
              <th className={`${TH} text-right`}>{t("col_assets")}</th>
              <th className={TH}></th>
            </tr>
          </thead>
          <tbody>
            {categories.map((c) => (
              <tr
                key={c.id}
                className={`border-t border-ojo-line/30 ${c.active ? "" : "opacity-50"}`}
              >
                <td className="py-1 pr-2">
                  {c.name}
                  {!c.active && (
                    <span className="ml-2 text-xs text-ojo-cream/70">
                      {t("inactive")}
                    </span>
                  )}
                </td>
                <td className="py-1 pr-2">{tc(c.fiscal_class)}</td>
                <td className={TD_NUM}>{formatPercent(c.cap_pct, locale, 2, 0)}</td>
                <td className={TD_NUM}>{c.default_life_months ?? "—"}</td>
                <td className={TD_NUM}>{c.assets}</td>
                <td className="py-1 text-right">
                  {canManage && (
                    <button
                      type="button"
                      className="text-xs text-ojo-gold hover:underline"
                      onClick={() =>
                        setDraft({
                          id: c.id,
                          name: c.name,
                          fiscal_class: c.fiscal_class,
                          default_life_months: String(c.default_life_months ?? ""),
                          active: c.active,
                        })
                      }
                    >
                      {t("edit")}
                    </button>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </TableScroll>
      {draft && (
        <form
          className="grid gap-3 rounded-2xl border border-ojo-line/50 p-4 sm:grid-cols-2"
          onSubmit={(e) => {
            e.preventDefault();
            void save();
          }}
          data-testid="assets-category-form"
        >
          <label className={LABEL}>
            {t("name")}
            <input
              value={draft.name}
              onChange={(e) => setDraft({ ...draft, name: e.target.value })}
              className={FIELD}
              maxLength={80}
              required
            />
          </label>
          <label className={LABEL}>
            {t("fiscal_class")}
            <select
              value={draft.fiscal_class}
              disabled={classLocked}
              onChange={(e) => {
                const fiscal_class = e.target.value as FiscalClass;
                setDraft({
                  ...draft,
                  fiscal_class,
                  default_life_months:
                    fiscal_class === "land" ? "" : draft.default_life_months,
                });
              }}
              className={FIELD}
            >
              {FISCAL_CLASSES.map((k) => (
                <option key={k} value={k}>
                  {tc(k)}
                </option>
              ))}
            </select>
            {classLocked && (
              <span className="mt-1 block text-ojo-cream/70">{t("class_locked")}</span>
            )}
          </label>
          {draft.fiscal_class !== "land" && (
            <label className={LABEL}>
              {t("default_life")}
              <input
                type="number"
                min={1}
                max={600}
                value={draft.default_life_months}
                onChange={(e) =>
                  setDraft({ ...draft, default_life_months: e.target.value })
                }
                className={FIELD}
                required
              />
            </label>
          )}
          <label className="flex items-center gap-2 text-sm text-ojo-cream/80">
            <input
              type="checkbox"
              checked={draft.active}
              onChange={(e) => setDraft({ ...draft, active: e.target.checked })}
            />
            {t("active")}
          </label>
          <div className="flex gap-2 sm:col-span-2">
            <button type="submit" disabled={busy} className={PRIMARY}>
              {t("save")}
            </button>
            <button type="button" onClick={() => setDraft(null)} className={BUTTON}>
              {t("cancel")}
            </button>
          </div>
        </form>
      )}
    </section>
  );
}
