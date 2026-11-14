import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { cn } from "@/lib/utils";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import {
  INVOICE_GROUPS,
  INVOICES_QUERY_MAX,
  INVOICING_PATH,
  invoicesHref,
  type InvoiceCounts,
  type InvoicesFilters,
} from "@/lib/invoicing-pure";

/**
 * Los grupos de Gerencia → Facturación con su cuenta, y los filtros (fechas,
 * número o comprador, ambiente). Todo va en la URL: un formulario GET, sin
 * JavaScript, que se puede compartir o recargar.
 */
export default async function InvoiceFilters({
  filters,
  counts,
}: {
  filters: InvoicesFilters;
  counts: InvoiceCounts;
}) {
  const t = await getTranslations("admin.invoicing");
  const filtered = !!(filters.from || filters.to || filters.q || filters.environment);
  return (
    <div className="space-y-4">
      <nav
        aria-label={t("groups_label")}
        className="flex flex-wrap gap-2"
        data-testid="invoice-groups"
      >
        {INVOICE_GROUPS.map((g) => {
          const active = g === filters.group;
          return (
            <Link
              key={g}
              href={invoicesHref({ ...filters, group: g, cursor: null })}
              aria-current={active ? "page" : undefined}
              data-group={g}
              className={cn(
                "inline-flex items-center gap-2 min-h-11 rounded-full border px-4 text-xs",
                active
                  ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
                  : "border-ojo-line text-ojo-cream/75 hover:border-ojo-gold hover:text-ojo-gold"
              )}
            >
              {t(`groups.${g}`)}
              <span className="tabular-nums rounded-full bg-ojo-line/40 px-2 py-0.5">
                {counts[g]}
              </span>
            </Link>
          );
        })}
      </nav>
      <form
        method="get"
        action={INVOICING_PATH}
        className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5 items-end"
      >
        {filters.group !== "por_enviar" && (
          <input type="hidden" name="grupo" value={filters.group} />
        )}
        <label className={LABEL}>
          {t("filters.from")}
          <input
            type="date"
            name="desde"
            defaultValue={filters.from ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("filters.to")}
          <input
            type="date"
            name="hasta"
            defaultValue={filters.to ?? ""}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("filters.search")}
          <input
            type="search"
            name="buscar"
            defaultValue={filters.q ?? ""}
            maxLength={INVOICES_QUERY_MAX}
            placeholder={t("filters.search_placeholder")}
            className={FIELD}
          />
        </label>
        <label className={LABEL}>
          {t("filters.environment")}
          <select
            name="ambiente"
            defaultValue={filters.environment ?? ""}
            className={FIELD}
          >
            <option value="">{t("filters.env_all")}</option>
            <option value="1">{t("filters.env_test")}</option>
            <option value="2">{t("filters.env_prod")}</option>
          </select>
        </label>
        <div className="flex flex-wrap gap-2">
          <button type="submit" className={GOLD}>
            {t("filters.apply")}
          </button>
          {filtered && (
            <Link
              href={invoicesHref({
                group: filters.group,
                from: null,
                to: null,
                q: null,
                environment: null,
                cursor: null,
              })}
              className={BUTTON}
            >
              {t("filters.clear")}
            </Link>
          )}
        </div>
      </form>
    </div>
  );
}
