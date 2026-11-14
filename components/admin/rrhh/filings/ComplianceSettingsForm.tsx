"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDateKey } from "@/lib/utils";
import { saveComplianceSettings } from "@/lib/services/compliance";
import type { ComplianceOverview } from "@/lib/compliance-pure";
import { useConfirm } from "@/lib/use-confirm";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/**
 * Desde cuándo el sistema lleva el calendario (D36: lo de antes no se
 * inventa; hasta hoy) y si salen los correos de aviso a 7, 3 y 1 días (sin
 * datos personales, D37). Lo guarda contabilidad o el dueño. Si la fecha
 * nueva quita obligaciones pendientes, la base pide confirmar diciendo
 * cuántas (su mensaje se muestra tal cual en el cuadro del panel, G02b). La
 * pantalla dice si hay un correo configurado y cómo salió el último aviso.
 */
export default function ComplianceSettingsForm({
  overview,
  suggestedStart,
}: {
  overview: ComplianceOverview;
  suggestedStart: string;
}) {
  const t = useTranslations("admin.hr.filings.settings");
  const locale = useLocale();
  const ask = useConfirm();
  const { busy, run } = useRpcRunner();
  const s = overview.settings;
  const canSave = overview.can_approve || overview.is_owner;

  async function save(start: string, mail: boolean) {
    const p = { start_on: start, email_reminders: mail };
    const first = await saveComplianceSettings(p);
    const r = first.result as { ok?: boolean; error?: string; message?: string } | null;
    if (r?.error === "needs_confirmation") {
      if (!(await ask({ message: r.message ?? t("confirm") }))) return;
      return void run(saveComplianceSettings({ ...p, confirm: true }), t("saved"));
    }
    void run(Promise.resolve(first), t("saved"));
  }

  return (
    <form
      className="card-elevated rounded-3xl p-5 md:p-6 grid gap-3 sm:grid-cols-2"
      data-testid="compliance-settings"
      onSubmit={(ev) => {
        ev.preventDefault();
        const d = new FormData(ev.currentTarget);
        void save(String(d.get("start_on") ?? ""), d.get("email_reminders") === "on");
      }}
    >
      <h2 className="sm:col-span-2 font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="sm:col-span-2 text-sm text-ojo-cream/70">{t("start_help")}</p>
      <label className="text-xs text-ojo-cream/70">
        {t("start_on")}
        <input
          name="start_on"
          type="date"
          required
          max={overview.today}
          defaultValue={s.start_on ?? suggestedStart}
          disabled={!canSave}
          className={FIELD}
        />
      </label>
      <label className="flex items-center gap-2 self-end text-sm text-ojo-cream/80">
        <input
          name="email_reminders"
          type="checkbox"
          defaultChecked={s.email_reminders}
          disabled={!canSave}
        />
        {t("email_reminders", { days: overview.thresholds.join(", ") })}
      </label>
      {!overview.mail_configured && (
        <p className="sm:col-span-2 text-xs text-ojo-ember" data-testid="mail-missing">
          {t("mail_missing")}
        </p>
      )}
      {s.last_reminder_at && (
        <p className="sm:col-span-2 text-xs text-ojo-cream/70">
          {t(s.last_reminder_ok ? "last_ok" : "last_failed", {
            date: formatDateKey(s.last_reminder_at.slice(0, 10), locale),
            note: s.last_reminder_note ?? "",
          })}
        </p>
      )}
      <p className="sm:col-span-2 text-xs text-ojo-cream/70">{t("privacy")}</p>
      {canSave ? (
        <div className="sm:col-span-2">
          <button
            type="submit"
            disabled={busy}
            className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
          >
            {t("save")}
          </button>
        </div>
      ) : (
        <p className="sm:col-span-2 text-xs text-ojo-cream/70">{t("only_approver")}</p>
      )}
    </form>
  );
}
