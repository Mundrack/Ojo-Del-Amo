"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import type { AssetsOverview } from "@/lib/assets-pure";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";

/** Los filtros de la lista de bienes (G15a); viven en la URL para compartir la vista. */
export default function AssetsFilters({
  overview,
  status,
  branch,
  category,
  q,
}: {
  overview: AssetsOverview;
  status: string;
  branch: string | null;
  category: string | null;
  q: string | null;
}) {
  const t = useTranslations("admin.assets.list");
  const router = useRouter();

  function go(next: Partial<Record<"estado" | "sucursal" | "categoria" | "q", string>>) {
    const params = new URLSearchParams();
    const values = {
      estado: next.estado ?? status,
      sucursal: next.sucursal ?? branch ?? "",
      categoria: next.categoria ?? category ?? "",
      q: next.q ?? q ?? "",
    };
    for (const [k, v] of Object.entries(values)) if (v) params.set(k, v);
    router.push(`/admin/activos/bienes?${params.toString()}`);
  }

  return (
    <form
      className="flex flex-wrap items-end gap-3"
      onSubmit={(e) => {
        e.preventDefault();
        go({ q: String(new FormData(e.currentTarget).get("q") ?? "") });
      }}
      data-testid="assets-filters"
    >
      <label className={LABEL}>
        {t("status")}
        <select
          value={status}
          onChange={(e) => go({ estado: e.target.value })}
          className={FIELD}
        >
          <option value="active">{t("status_active")}</option>
          <option value="disposed">{t("status_disposed")}</option>
          <option value="all">{t("status_all")}</option>
        </select>
      </label>
      {overview.branches.length > 1 && (
        <label className={LABEL}>
          {t("branch")}
          <select
            value={branch ?? ""}
            onChange={(e) => go({ sucursal: e.target.value })}
            className={FIELD}
          >
            <option value="">{t("all_branches")}</option>
            {overview.branches.map((b) => (
              <option key={b.id} value={b.id}>
                {b.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={LABEL}>
        {t("category")}
        <select
          value={category ?? ""}
          onChange={(e) => go({ categoria: e.target.value })}
          className={FIELD}
        >
          <option value="">{t("all_categories")}</option>
          {overview.categories.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name}
            </option>
          ))}
        </select>
      </label>
      <label className={LABEL}>
        {t("search")}
        <input name="q" defaultValue={q ?? ""} className={FIELD} maxLength={80} />
      </label>
    </form>
  );
}
