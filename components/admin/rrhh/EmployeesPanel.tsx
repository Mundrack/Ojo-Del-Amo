"use client";

import { useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Plus } from "lucide-react";
import { cn, formatDateKey, formatMoney } from "@/lib/utils";
import { employeeName, type EmployeesOverview } from "@/lib/rrhh-pure";
import EmployeeForm from "@/components/admin/rrhh/EmployeeForm";
import DependentsEditor from "@/components/admin/rrhh/DependentsEditor";
import SensitivePanel from "@/components/admin/rrhh/SensitivePanel";
import RehireForm from "@/components/admin/rrhh/RehireForm";

const TAB = "rounded-full px-3 py-1 text-xs border";

/**
 * RRHH → Personal (G09): la lista de fichas y, en cada una, lo que la
 * persona puede ver o cambiar según su permiso: la ficha, las cargas y el
 * tercer nivel (salud y cuenta, con huella).
 */
export default function EmployeesPanel({ data }: { data: EmployeesOverview }) {
  const t = useTranslations("admin.hr.staff");
  const locale = useLocale();
  const router = useRouter();
  const [open, setOpen] = useState<string | null>(null);
  const [view, setView] = useState<"form" | "dependents" | "sensitive">("form");
  const [creating, setCreating] = useState(false);
  const done = () => {
    setCreating(false);
    setOpen(null);
    router.refresh();
  };

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="employees"
    >
      <div className="flex flex-wrap items-center gap-3">
        <h2 className="flex-1 font-display text-xl text-ojo-cream">{t("title")}</h2>
        {data.can_manage && !creating && (
          <button
            type="button"
            onClick={() => setCreating(true)}
            className="inline-flex items-center gap-1 rounded-full border border-ojo-gold/50 px-3 py-1.5 text-xs text-ojo-gold"
          >
            <Plus className="w-3.5 h-3.5" /> {t("new")}
          </button>
        )}
      </div>
      {creating && <EmployeeForm employee={null} data={data} onDone={done} />}
      {data.employees.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.employees.map((e) => (
            <li key={e.id} className="py-3 space-y-3" data-employee={e.id}>
              <button
                type="button"
                onClick={() => {
                  setOpen(open === e.id ? null : e.id);
                  setView("form");
                }}
                aria-expanded={open === e.id}
                className="flex w-full flex-wrap items-baseline gap-3 text-left"
              >
                <span className="flex-1 min-w-0 text-ojo-cream/90">
                  {employeeName(e)}
                  <span className="block text-xs text-ojo-cream/65">
                    {e.position ?? t("no_position")} · {e.branch} ·{" "}
                    {t(`regions.${e.labor_region}`)} ·{" "}
                    {t("since", { date: formatDateKey(e.hired_on, locale) })}
                    {e.status === "terminated" && ` · ${t("terminated")}`}
                  </span>
                </span>
                {e.payroll && (
                  <span className="tabular-nums text-ojo-cream/80">
                    {formatMoney(e.payroll.base_salary, locale)}
                  </span>
                )}
              </button>
              {open === e.id && (
                <div className="space-y-3 pl-3">
                  <p className="text-xs text-ojo-cream/70">
                    {t("d14", { month: t(`months.${e.d14_start_month}`) })} ·{" "}
                    {t("dependents", {
                      profit: e.dependents_profit_share,
                      sri: e.dependents_sri,
                    })}
                  </p>
                  {data.can_manage && (
                    <div className="flex flex-wrap gap-2">
                      {(
                        [
                          "form",
                          "dependents",
                          ...(data.can_sensitive ? ["sensitive"] : []),
                        ] as const
                      ).map((v) => (
                        <button
                          key={v}
                          type="button"
                          onClick={() => setView(v as typeof view)}
                          className={cn(
                            TAB,
                            view === v
                              ? "border-ojo-gold text-ojo-gold"
                              : "border-ojo-line text-ojo-cream/70"
                          )}
                        >
                          {t(`views.${v}`)}
                        </button>
                      ))}
                      {data.can_terminate && e.status === "active" && (
                        <Link
                          href={`/admin/rrhh/anual?vista=salidas&nueva_salida=1&empleado=${e.id}`}
                          className={cn(TAB, "border-ojo-ember/50 text-ojo-ember")}
                        >
                          {t("register_exit")}
                        </Link>
                      )}
                    </div>
                  )}
                  {data.can_manage && view === "form" && e.status === "active" && (
                    <EmployeeForm employee={e} data={data} onDone={done} />
                  )}
                  {data.can_manage &&
                    view === "form" &&
                    e.status === "terminated" &&
                    e.terminated_on && (
                      <RehireForm employeeId={e.id} after={e.terminated_on} />
                    )}
                  {data.can_manage && view === "dependents" && (
                    <DependentsEditor
                      employeeId={e.id}
                      counts={{
                        profit_share: e.dependents_profit_share,
                        sri: e.dependents_sri,
                      }}
                    />
                  )}
                  {data.can_sensitive && view === "sensitive" && (
                    <SensitivePanel employeeId={e.id} />
                  )}
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
