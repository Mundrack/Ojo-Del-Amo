"use client";

import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { saveEmployee, saveJobPosition } from "@/lib/services/rrhh";
import { failureMessage } from "@/lib/services/settings";
import type { EmployeeRow, EmployeesOverview } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import {
  IdentityFields,
  PayrollFields,
  RelationFields,
} from "@/components/admin/rrhh/EmployeeFields";

/**
 * Alta o edición de una ficha (G09). La base valida la cédula, el SBU
 * proporcional a la jornada, la edad y el acuerdo de confidencialidad; los
 * avisos de la ley (cuotas, adolescentes) llegan como advertencias.
 */
export default function EmployeeForm({
  employee,
  data,
  onDone,
}: {
  employee: EmployeeRow | null;
  data: EmployeesOverview;
  onDone: () => void;
}) {
  const t = useTranslations("admin.hr.form");
  const { busy, run } = useRpcRunner();

  async function submit(form: HTMLFormElement) {
    const d = new FormData(form);
    const field = (name: string) => String(d.get(name) ?? "").trim();
    let positionId = field("position_id");
    // «Crear nueva opción» (R30): si escribió un cargo nuevo, se crea primero.
    if (field("new_position")) {
      const created = await saveJobPosition({ name: field("new_position") });
      const failure = failureMessage(created);
      if (failure) return void toast.error(failure);
      positionId = String((created.result as { id?: string } | null)?.id ?? "");
    }
    const r = (await run(
      saveEmployee({
        id: employee?.id ?? null,
        user_id: employee?.user_id ?? null,
        first_names: field("first_names"),
        last_names: field("last_names"),
        id_type: field("id_type"),
        id_number: field("id_number"),
        birth_date: field("birth_date"),
        marital_status: field("marital_status"),
        gender: field("gender"),
        origin: field("origin"),
        email: field("email"),
        phone: field("phone"),
        address: field("address"),
        branch_id: field("branch_id"),
        branch_since: field("branch_since") || null,
        position_id: positionId || null,
        hired_on: field("hired_on"),
        contract_type: field("contract_type"),
        hours_per_week: Number(field("hours_per_week") || 40),
        iess_affiliated_on: field("iess_affiliated_on") || null,
        mdt_registered_on: field("mdt_registered_on") || null,
        trusted_position: d.get("trusted_position") === "on",
        efficient_schedule: d.get("efficient_schedule") === "on",
        service_charge: d.get("service_charge") === "on",
        base_salary: Number(field("base_salary")),
        salary_since: field("salary_since") || null,
        d13_mode: field("d13_mode"),
        d14_mode: field("d14_mode"),
        decimos_request_on: field("decimos_request_on") || null,
        reserve_fund_mode: field("reserve_fund_mode"),
        bank_name: field("bank_name"),
        bank_account: field("bank_account"),
        ir_personal_expenses: Number(field("ir_personal_expenses") || 0),
        ir_other_income: Number(field("ir_other_income") || 0),
        ir_other_iess: Number(field("ir_other_iess") || 0),
        ir_year: Number(field("ir_year")) || null,
        ir_other_withheld: Number(field("ir_other_withheld") || 0),
        ir_withholding_agent: d.get("ir_withholding_agent") === "on",
      }),
      t("saved")
    )) as { warnings?: string[] } | null;
    if (!r) return;
    for (const warning of r.warnings ?? []) toast.warning(warning, { duration: 10_000 });
    onDone();
  }

  return (
    <form
      className="space-y-5"
      data-testid="employee-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        void submit(ev.currentTarget);
      }}
    >
      <IdentityFields e={employee} />
      <RelationFields e={employee} data={data} />
      <PayrollFields e={employee} />
      <div className="flex gap-3">
        <button
          type="submit"
          disabled={busy}
          className="h-10 rounded-full bg-ojo-gold px-5 text-sm font-medium text-ojo-black hover:bg-ojo-gold-soft disabled:opacity-50"
        >
          {t("save")}
        </button>
        <button
          type="button"
          onClick={onDone}
          className="h-10 rounded-full border border-ojo-line px-5 text-sm text-ojo-cream/70"
        >
          {t("cancel")}
        </button>
      </div>
    </form>
  );
}
