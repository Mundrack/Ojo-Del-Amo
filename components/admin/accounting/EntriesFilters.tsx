import Link from "next/link";
import { useTranslations } from "next-intl";
import { ENTRY_FAMILIES, type AccountingEntity } from "@/lib/accounting-pure";
import { BUTTON, FIELD, LABEL } from "@/components/admin/accounting/ui";

/**
 * Los filtros de la lista de asientos (un formulario GET: quedan en la URL)
 * y, para quien lleva los libros, los botones de un asiento nuevo.
 */
export default function EntriesFilters({
  status,
  family,
  from,
  to,
  entityId,
  entities,
  canManage,
  query,
}: {
  status: string | null;
  family: string | null;
  from: string | null;
  to: string | null;
  entityId: string | null;
  entities: AccountingEntity[];
  canManage: boolean;
  query: string;
}) {
  const t = useTranslations("admin.accounting.entries");
  const ts = useTranslations("admin.accounting");
  return (
    <div className="space-y-3">
      <form
        method="get"
        className="flex flex-wrap items-end gap-3"
        data-testid="entries-filters"
      >
        <label className={LABEL}>
          {t("status")}
          <select name="estado" defaultValue={status ?? ""} className={FIELD}>
            <option value="">{t("all")}</option>
            <option value="draft">{ts("statuses.draft")}</option>
            <option value="posted">{ts("statuses.posted")}</option>
          </select>
        </label>
        <label className={LABEL}>
          {t("family")}
          <select name="familia" defaultValue={family ?? ""} className={FIELD}>
            <option value="">{t("all")}</option>
            {ENTRY_FAMILIES.map((f) => (
              <option key={f} value={f}>
                {ts(`families.${f}`)}
              </option>
            ))}
          </select>
        </label>
        <label className={LABEL}>
          {t("from")}
          <input type="date" name="desde" defaultValue={from ?? ""} className={FIELD} />
        </label>
        <label className={LABEL}>
          {t("to")}
          <input type="date" name="hasta" defaultValue={to ?? ""} className={FIELD} />
        </label>
        {entities.length > 1 && (
          <label className={LABEL}>
            {t("entity")}
            <select name="ruc" defaultValue={entityId ?? ""} className={FIELD}>
              <option value="">{t("all")}</option>
              {entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.legal_name}
                </option>
              ))}
            </select>
          </label>
        )}
        <button type="submit" className={BUTTON}>
          {t("filter")}
        </button>
      </form>
      {canManage && (
        <div className="flex flex-wrap gap-2">
          <Link
            href={`/admin/contabilidad/asientos?${query}&nuevo=manual`}
            className={`${BUTTON} inline-flex items-center`}
            data-testid="new-entry"
          >
            {t("new_manual")}
          </Link>
          <Link
            href={`/admin/contabilidad/asientos?${query}&nuevo=apertura`}
            className={`${BUTTON} inline-flex items-center`}
          >
            {t("new_opening")}
          </Link>
        </div>
      )}
    </div>
  );
}
