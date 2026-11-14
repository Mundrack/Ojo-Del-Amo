"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDate } from "@/lib/utils";
import type { AssetCountData } from "@/lib/assets-reports-pure";
import { CARD, FIELD, LABEL, PRIMARY } from "@/components/admin/accounting/ui";

const MIN_YEAR = 2000;
const MAX_YEAR = 2100;

/** Empezar una toma física (G15b) y las tomas anteriores. */
export default function AssetCountStart({
  data,
  branches,
  today,
  busy,
  onStart,
}: {
  data: AssetCountData;
  branches: { id: string; name: string }[];
  today: string;
  busy: boolean;
  onStart: (p: {
    fiscal_year: number;
    branch_id: string | null;
    note: string | null;
  }) => void;
}) {
  const t = useTranslations("admin.assets.count");
  const locale = useLocale();
  return (
    <>
      <section className={`${CARD} space-y-3`}>
        <h2 className="font-display text-xl text-ojo-cream">{t("start_title")}</h2>
        <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
        {data.can_manage ? (
          <form
            className="flex flex-wrap items-end gap-3"
            onSubmit={(e) => {
              e.preventDefault();
              const d = new FormData(e.currentTarget);
              onStart({
                fiscal_year: Number(d.get("fiscal_year")),
                branch_id: String(d.get("branch_id") ?? "") || null,
                note: String(d.get("note") ?? "") || null,
              });
            }}
            data-testid="assets-count-start"
          >
            <label className={LABEL}>
              {t("year")}
              <input
                type="number"
                name="fiscal_year"
                defaultValue={today.slice(0, 4)}
                min={MIN_YEAR}
                max={MAX_YEAR}
                className={FIELD}
              />
            </label>
            {branches.length > 1 && (
              <label className={LABEL}>
                {t("branch")}
                <select name="branch_id" className={FIELD} defaultValue="">
                  <option value="">{t("all_branches")}</option>
                  {branches.map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.name}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <label className={LABEL}>
              {t("note")}
              <input name="note" className={FIELD} maxLength={300} />
            </label>
            <button type="submit" disabled={busy} className={PRIMARY}>
              {t("start")}
            </button>
          </form>
        ) : (
          <p className="text-sm text-ojo-cream/70">{t("no_permission")}</p>
        )}
      </section>
      {data.recent.length > 0 && (
        <section className={`${CARD} space-y-2`}>
          <h3 className="font-display text-lg text-ojo-cream">{t("recent_title")}</h3>
          <ul className="text-sm text-ojo-cream/80">
            {data.recent.map((c) => (
              <li key={c.id}>
                {c.fiscal_year} · {c.branch ?? t("all_branches")} ·{" "}
                {formatDate(c.started_at, locale)}
                {c.closed_at
                  ? ` · ${t("recent_closed", { found: c.found ?? 0, missing: c.missing ?? 0 })}`
                  : ` · ${t("recent_open")}`}
              </li>
            ))}
          </ul>
        </section>
      )}
    </>
  );
}
