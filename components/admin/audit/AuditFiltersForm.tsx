"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { AUDIT_GROUPS, type AuditFilters } from "@/lib/audit-pure";

const FIELD =
  "h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/** Filtros de la bitácora (G01): persona, tipo de acción y fechas, en la dirección. */
export default function AuditFiltersForm({
  people,
  filters,
}: {
  people: { id: string; email: string | null }[];
  filters: AuditFilters;
}) {
  const t = useTranslations("admin.management.audit");
  const router = useRouter();

  function apply(form: HTMLFormElement) {
    const data = new FormData(form);
    const query = new URLSearchParams();
    for (const key of ["persona", "grupo", "desde", "hasta"]) {
      const value = String(data.get(key) ?? "");
      if (value) query.set(key, value);
    }
    const qs = query.toString();
    router.push(qs ? `/admin/gerencia?${qs}` : "/admin/gerencia");
  }

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        apply(e.currentTarget);
      }}
      className="flex flex-wrap items-end gap-3"
    >
      <label className="block">
        <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
          {t("filter_who")}
        </span>
        <select name="persona" defaultValue={filters.actor ?? ""} className={FIELD}>
          <option value="">{t("everyone")}</option>
          {people.map((p) => (
            <option key={p.id} value={p.id}>
              {p.email ?? p.id}
            </option>
          ))}
        </select>
      </label>
      <label className="block">
        <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
          {t("filter_what")}
        </span>
        <select name="grupo" defaultValue={filters.group ?? ""} className={FIELD}>
          <option value="">{t("all_actions")}</option>
          {AUDIT_GROUPS.map((g) => (
            <option key={g} value={g}>
              {t(`groups.${g}`)}
            </option>
          ))}
        </select>
      </label>
      <label className="block">
        <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
          {t("from")}
        </span>
        <input
          type="date"
          name="desde"
          defaultValue={filters.from ?? ""}
          className={FIELD}
        />
      </label>
      <label className="block">
        <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
          {t("to")}
        </span>
        <input
          type="date"
          name="hasta"
          defaultValue={filters.to ?? ""}
          className={FIELD}
        />
      </label>
      <button
        type="submit"
        className="h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 text-sm font-medium"
      >
        {t("apply")}
      </button>
    </form>
  );
}
