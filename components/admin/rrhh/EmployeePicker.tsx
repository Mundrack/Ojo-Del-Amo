"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { employeeName, type EmployeeRow } from "@/lib/rrhh-pure";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/** Elegir a la persona de la pestaña (Documentos, Horarios…): va en la URL. */
export default function EmployeePicker({
  employees,
  selected,
  basePath,
}: {
  employees: Pick<EmployeeRow, "id" | "first_names" | "last_names">[];
  selected: string | null;
  basePath: string;
}) {
  const t = useTranslations("admin.hr");
  const router = useRouter();
  return (
    <label className="block max-w-md text-xs text-ojo-cream/70">
      {t("pick_employee")}
      <select
        value={selected ?? ""}
        onChange={(e) =>
          router.push(
            e.target.value ? `${basePath}?empleado=${e.target.value}` : basePath
          )
        }
        className={FIELD}
      >
        <option value="">—</option>
        {employees.map((e) => (
          <option key={e.id} value={e.id}>
            {employeeName(e)}
          </option>
        ))}
      </select>
    </label>
  );
}
