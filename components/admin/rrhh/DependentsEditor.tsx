"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Plus, Trash2 } from "lucide-react";
import { saveEmployeeDependents } from "@/lib/services/rrhh";
import { RELATIONSHIPS, type DependentInput } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * Las cargas familiares (G09). Se guarda el parentesco, la fecha de
 * nacimiento y si tiene discapacidad; la base calcula cuántas cuentan para
 * las utilidades (sin padres, hijos menores de 18) y cuántas para el SRI
 * (con padres, hijos hasta 21).
 */
export default function DependentsEditor({
  employeeId,
  counts,
}: {
  employeeId: string;
  counts: { profit_share: number; sri: number };
}) {
  const t = useTranslations("admin.hr.dependents");
  const { busy, run } = useRpcRunner();
  const [rows, setRows] = useState<DependentInput[]>([]);
  const set = (i: number, patch: Partial<DependentInput>) =>
    setRows(rows.map((r, k) => (k === i ? { ...r, ...patch } : r)));

  return (
    <div className="space-y-3" data-testid="dependents">
      <p className="text-xs text-ojo-cream/70">
        {t("counts", { profit: counts.profit_share, sri: counts.sri })}
      </p>
      {rows.map((r, i) => (
        <div key={i} className="grid gap-2 sm:grid-cols-4 items-end">
          <select
            value={r.relationship}
            onChange={(e) =>
              set(i, { relationship: e.target.value as DependentInput["relationship"] })
            }
            aria-label={t("relationship")}
            className={FIELD}
          >
            {RELATIONSHIPS.map((k) => (
              <option key={k} value={k}>
                {t(`kinds.${k}`)}
              </option>
            ))}
          </select>
          <input
            type="date"
            value={r.birth_date ?? ""}
            onChange={(e) => set(i, { birth_date: e.target.value || null })}
            aria-label={t("birth_date")}
            className={FIELD}
          />
          <label className="flex items-center gap-2 text-xs text-ojo-cream/70">
            <input
              type="checkbox"
              checked={r.disability}
              onChange={(e) => set(i, { disability: e.target.checked })}
            />
            {t("disability")}
          </label>
          <button
            type="button"
            onClick={() => setRows(rows.filter((_, k) => k !== i))}
            className="justify-self-start p-2 text-ojo-cream/65 hover:text-ojo-ember"
            aria-label={t("remove")}
          >
            <Trash2 className="w-4 h-4" />
          </button>
        </div>
      ))}
      <div className="flex flex-wrap gap-2">
        <button
          type="button"
          onClick={() =>
            setRows([
              ...rows,
              { relationship: "hijo", birth_date: null, disability: false },
            ])
          }
          className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/80"
        >
          <Plus className="w-3.5 h-3.5" /> {t("add")}
        </button>
        <button
          type="button"
          disabled={busy}
          onClick={() =>
            void run(
              saveEmployeeDependents({
                employee_id: employeeId,
                dependents: rows as never,
              }),
              t("saved")
            )
          }
          className="rounded-full border border-ojo-gold/50 px-3 py-1.5 text-xs text-ojo-gold disabled:opacity-50"
        >
          {t("save")}
        </button>
      </div>
      <p className="text-xs text-ojo-cream/65">{t("hint")}</p>
    </div>
  );
}
