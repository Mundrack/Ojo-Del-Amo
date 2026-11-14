"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2, Save } from "lucide-react";
import { REGIMES, type LegalEntity } from "@/lib/branches-pure";
import { FIELD } from "@/components/admin/accounting/ui";

/**
 * El régimen y la contabilidad de un RUC (G02). Rigen por ejercicio (G14a):
 * si cambian, se dice desde cuándo, este ejercicio o, si era un dato mal
 * puesto, siempre. La base guarda lo anterior en la historia del régimen.
 */
export default function LegalEntityTaxForm({
  entity,
  busy,
  onSave,
}: {
  entity: LegalEntity;
  busy: boolean;
  onSave: (body: Record<string, string | boolean | null>) => void;
}) {
  const t = useTranslations("admin.management.branches");
  const [regime, setRegime] = useState<string>(entity.regime ?? "");
  const [books, setBooks] = useState(entity.keeps_books);
  const changed = regime !== (entity.regime ?? "") || books !== entity.keeps_books;
  return (
    <form
      className="flex flex-wrap items-end gap-3"
      onSubmit={(ev) => {
        ev.preventDefault();
        const data = new FormData(ev.currentTarget);
        onSave({
          legal_name: entity.legal_name,
          ruc: entity.ruc,
          keeps_books: books,
          regime: regime || null,
          tax_since: changed ? String(data.get("tax_since") ?? "") || null : null,
        });
      }}
    >
      <label className="block">
        <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
          {t("regime")}
        </span>
        <select
          name="regime"
          value={regime}
          onChange={(ev) => setRegime(ev.target.value)}
          className={FIELD}
        >
          <option value="">{t("regime_unknown")}</option>
          {REGIMES.map((r) => (
            <option key={r} value={r}>
              {t(`regimes.${r}`)}
            </option>
          ))}
        </select>
      </label>
      <label className="inline-flex items-center gap-2 h-10 text-sm text-ojo-cream/85">
        <input
          type="checkbox"
          name="keeps_books"
          checked={books}
          onChange={(ev) => setBooks(ev.target.checked)}
        />
        {t("keeps_books")}
      </label>
      {changed && (
        <label className="block">
          <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
            {t("tax_since")}
          </span>
          <select name="tax_since" defaultValue="" className={FIELD}>
            <option value="">{t("tax_since_current")}</option>
            <option value="always">{t("tax_since_always")}</option>
          </select>
        </label>
      )}
      <button
        type="submit"
        disabled={busy}
        className="inline-flex items-center gap-2 h-10 rounded-full border border-ojo-gold/50 px-4 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
      >
        {busy ? (
          <Loader2 className="w-3.5 h-3.5 animate-spin" />
        ) : (
          <Save className="w-3.5 h-3.5" />
        )}
        {t("save")}
      </button>
    </form>
  );
}
