"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Eye } from "lucide-react";
import { toast } from "sonner";
import { readEmployeeSensitive, saveEmployeeSensitive } from "@/lib/services/rrhh";
import { failureMessage } from "@/lib/services/settings";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

interface Sensitive {
  disability: boolean;
  disability_pct: number | null;
  disability_substitute: boolean;
  catastrophic_illness: boolean;
  bank_account: string | null;
  police_record_verified: boolean;
  police_record_verified_on: string | null;
  substituted_id_type: "cedula" | "pasaporte" | null;
  substituted_id: string | null;
}

/**
 * El tercer nivel de la ficha (G09): salud, discapacidad, la cuenta
 * completa y el récord policial verificado (solo sí o no). Verlo pide un
 * motivo y deja huella en la bitácora; nunca se guarda un diagnóstico.
 */
export default function SensitivePanel({ employeeId }: { employeeId: string }) {
  const t = useTranslations("admin.hr.sensitive");
  const { busy, run } = useRpcRunner();
  const [reason, setReason] = useState("");
  const [data, setData] = useState<Sensitive | null>(null);
  const [loaded, setLoaded] = useState(false);

  async function open() {
    const r = await readEmployeeSensitive({ employee_id: employeeId, reason });
    const failure = failureMessage(r);
    if (failure) return void toast.error(failure);
    setData((r.result as { data?: Sensitive | null } | null)?.data ?? null);
    setLoaded(true);
  }

  if (!loaded) {
    return (
      <div className="flex flex-wrap gap-2" data-testid="sensitive-open">
        <input
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          placeholder={t("reason")}
          aria-label={t("reason")}
          className={`${FIELD} flex-1 min-w-0`}
        />
        <button
          type="button"
          onClick={() => void open()}
          className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1.5 text-xs text-ojo-cream/80"
        >
          <Eye className="w-3.5 h-3.5" /> {t("open")}
        </button>
      </div>
    );
  }

  return (
    <form
      className="grid gap-3 sm:grid-cols-3"
      data-testid="sensitive-form"
      onSubmit={(ev) => {
        ev.preventDefault();
        const d = new FormData(ev.currentTarget);
        void run(
          saveEmployeeSensitive({
            employee_id: employeeId,
            disability: d.get("disability") === "on",
            disability_pct: d.get("disability_pct")
              ? Number(d.get("disability_pct"))
              : null,
            disability_substitute: d.get("disability_substitute") === "on",
            catastrophic_illness: d.get("catastrophic_illness") === "on",
            police_record_verified: d.get("police_record_verified") === "on",
            substituted_id_type: String(d.get("substituted_id_type") ?? "") || null,
            substituted_id: String(d.get("substituted_id") ?? "") || null,
          }),
          t("saved")
        );
      }}
    >
      <p className="sm:col-span-3 text-xs text-ojo-cream/70">
        {data?.bank_account
          ? t("account", { account: data.bank_account })
          : t("no_account")}
      </p>
      {(
        [
          "disability",
          "disability_substitute",
          "catastrophic_illness",
          "police_record_verified",
        ] as const
      ).map((k) => (
        <label key={k} className="flex items-center gap-2 text-xs text-ojo-cream/80">
          <input type="checkbox" name={k} defaultChecked={!!data?.[k]} /> {t(k)}
        </label>
      ))}
      <label className="text-xs text-ojo-cream/70">
        {t("disability_pct")}
        <input
          name="disability_pct"
          type="number"
          min={0}
          max={100}
          defaultValue={data?.disability_pct ?? ""}
          className={FIELD}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("substituted_id_type")}
        <select
          name="substituted_id_type"
          defaultValue={data?.substituted_id_type ?? "cedula"}
          className={FIELD}
        >
          <option value="cedula">{t("substituted_types.cedula")}</option>
          <option value="pasaporte">{t("substituted_types.pasaporte")}</option>
        </select>
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("substituted_id")}
        <input
          name="substituted_id"
          maxLength={13}
          defaultValue={data?.substituted_id ?? ""}
          className={FIELD}
        />
      </label>
      <p className="sm:col-span-3 text-xs text-ojo-cream/65">{t("substituted_help")}</p>
      <p className="sm:col-span-3 text-xs text-ojo-cream/65">{t("hint")}</p>
      <button
        type="submit"
        disabled={busy}
        className="sm:col-span-3 h-9 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold disabled:opacity-50"
      >
        {t("save")}
      </button>
    </form>
  );
}
