"use client";

import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { rehireEmployee } from "@/lib/services/rrhh";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const WARNING_MS = 10_000;

/**
 * Reingreso (G13, g13sec-14): la misma ficha vuelve a estar activa con su
 * nueva fecha de ingreso, por ejemplo el personal de temporada. La salida
 * anterior (pagada o cancelada) y su historia quedan; la base lo valida.
 */
export default function RehireForm({
  employeeId,
  after,
}: {
  employeeId: string;
  /** La salida anterior: el nuevo ingreso va después. */
  after: string;
}) {
  const t = useTranslations("admin.hr.staff");
  const { busy, run } = useRpcRunner();
  return (
    <form
      className="flex flex-wrap items-end gap-2"
      data-testid="rehire-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        const d = new FormData(ev.currentTarget);
        void run(
          rehireEmployee({
            employee_id: employeeId,
            hired_on: String(d.get("hired_on") ?? ""),
          }),
          t("rehired")
        ).then((r) =>
          ((r as { warnings?: string[] } | null)?.warnings ?? []).forEach((w) =>
            toast.warning(w, { duration: WARNING_MS })
          )
        );
      }}
    >
      <label className="text-xs text-ojo-cream/70">
        {t("rehire_date")}
        <input name="hired_on" type="date" required min={after} className={FIELD} />
      </label>
      <button
        type="submit"
        disabled={busy}
        className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
      >
        {t("rehire_confirm")}
      </button>
    </form>
  );
}
