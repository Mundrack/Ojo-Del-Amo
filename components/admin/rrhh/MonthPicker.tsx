"use client";

import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/** Elegir el mes de la pestaña (va en la URL, junto a la persona). */
export default function MonthPicker({
  month,
  basePath,
  employeeId,
}: {
  month: string;
  basePath: string;
  employeeId: string | null;
}) {
  const t = useTranslations("admin.hr");
  const router = useRouter();
  return (
    <label className="block max-w-xs text-xs text-ojo-cream/70">
      {t("pick_month")}
      <input
        type="month"
        value={month.slice(0, 7)}
        onChange={(e) => {
          const params = new URLSearchParams();
          if (employeeId) params.set("empleado", employeeId);
          if (e.target.value) params.set("mes", e.target.value);
          router.push(`${basePath}?${params.toString()}`);
        }}
        className={FIELD}
      />
    </label>
  );
}
