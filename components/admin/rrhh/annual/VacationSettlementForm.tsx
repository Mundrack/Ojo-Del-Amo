"use client";

import { useTranslations } from "next-intl";
import { saveVacationSettlement } from "@/lib/services/annual";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * «Vacaciones al día hasta…» (G13): lo de antes del sistema. Los años de
 * servicio que terminan ese día o antes cuentan como gozados o pagados;
 * vacía, se quita. La base valida la fecha (entre el ingreso y hoy).
 */
export default function VacationSettlementForm({
  employeeId,
  settledUntil,
  hiredOn,
  today,
}: {
  employeeId: string;
  settledUntil: string | null;
  hiredOn: string;
  today: string;
}) {
  const t = useTranslations("admin.hr.annual");
  const { busy, run } = useRpcRunner();
  return (
    <form
      className="flex flex-wrap items-end gap-2"
      onSubmit={(ev) => {
        ev.preventDefault();
        const value = String(new FormData(ev.currentTarget).get("settled_until") ?? "");
        void run(
          saveVacationSettlement({ employee_id: employeeId, settled_until: value }),
          t("settled_saved")
        );
      }}
    >
      <label className="text-xs text-ojo-cream/70">
        {t("settled_until")}
        <input
          name="settled_until"
          type="date"
          min={hiredOn}
          max={today}
          defaultValue={settledUntil ?? ""}
          className={FIELD}
        />
      </label>
      <button
        type="submit"
        disabled={busy}
        className="h-10 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
      >
        {t("save_settled")}
      </button>
    </form>
  );
}
