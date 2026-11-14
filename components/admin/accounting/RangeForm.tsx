import { useTranslations } from "next-intl";
import type { AccountingBranch, AccountingEntity } from "@/lib/accounting-pure";
import { BUTTON, FIELD, LABEL } from "@/components/admin/accounting/ui";

/**
 * El rango de fechas, el RUC y (si se pide) la sucursal de un reporte: un
 * formulario GET, sin JavaScript; lo que se elige queda en la URL.
 */
export default function RangeForm({
  action,
  from,
  to,
  entities,
  entityId,
  branches,
  branchId,
  children,
}: {
  action: string;
  from: string;
  to: string;
  entities: AccountingEntity[];
  entityId: string | null;
  /** Con sucursales, el filtro por sucursal. */
  branches?: AccountingBranch[];
  branchId?: string | null;
  /** Otros campos del reporte (por ejemplo la cuenta del mayor). */
  children?: React.ReactNode;
}) {
  const t = useTranslations("admin.accounting.range");
  return (
    <form
      method="get"
      action={action}
      className="flex flex-wrap items-end gap-3 print:hidden"
      data-testid="accounting-range"
    >
      {children}
      <label className={LABEL}>
        {t("from")}
        <input type="date" name="desde" defaultValue={from} required className={FIELD} />
      </label>
      <label className={LABEL}>
        {t("to")}
        <input type="date" name="hasta" defaultValue={to} required className={FIELD} />
      </label>
      {entities.length > 1 && (
        <label className={LABEL}>
          {t("entity")}
          <select name="ruc" defaultValue={entityId ?? ""} className={FIELD}>
            {entities.map((e) => (
              <option key={e.id} value={e.id}>
                {e.legal_name}
                {e.ruc ? ` · ${e.ruc}` : ""}
              </option>
            ))}
          </select>
        </label>
      )}
      {branches && branches.length > 1 && (
        <label className={LABEL}>
          {t("branch")}
          <select name="sucursal" defaultValue={branchId ?? ""} className={FIELD}>
            <option value="">{t("all_branches")}</option>
            {branches.map((b) => (
              <option key={b.id} value={b.id}>
                {b.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <button type="submit" className={BUTTON}>
        {t("show")}
      </button>
    </form>
  );
}
