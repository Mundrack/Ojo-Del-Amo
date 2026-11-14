"use client";

import { useTranslations } from "next-intl";
import { saveAppSettings } from "@/lib/services/settings";
import type { CashContext } from "@/lib/cash-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const KEYS = [
  ["cash_default_float", "default_float"],
  ["cash_approval_threshold", "approval_threshold"],
  ["cash_difference_threshold", "difference_threshold"],
] as const;

/**
 * Los montos de la caja que decide el dueño (G05): fondo inicial habitual,
 * desde cuánto un movimiento pide autorización y desde qué diferencia la
 * revisión es obligatoria. No hay números fijos en el código.
 */
export default function CashSettingsCard({ context }: { context: CashContext }) {
  const t = useTranslations("admin.management.cash");
  const { busy, run } = useRpcRunner();
  return (
    <form
      className="card-elevated rounded-3xl p-5 md:p-6 grid gap-3 sm:grid-cols-4"
      data-testid="cash-settings"
      onSubmit={(ev) => {
        ev.preventDefault();
        const d = new FormData(ev.currentTarget);
        void run(
          saveAppSettings(
            KEYS.map(([key, field]) => [key, Number(d.get(field) ?? 0)] as const)
          ),
          t("settings_saved")
        );
      }}
    >
      <h2 className="sm:col-span-4 font-display text-xl text-ojo-cream">
        {t("settings_title")}
      </h2>
      {KEYS.map(([, field]) => (
        <label key={field} className="text-xs text-ojo-cream/70">
          {t(`settings.${field}`)}
          <input
            name={field}
            type="number"
            min={0}
            max={10000}
            step="0.01"
            required
            defaultValue={context[field] ?? undefined}
            className={FIELD}
          />
        </label>
      ))}
      <button
        type="submit"
        disabled={busy}
        className="self-end h-10 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
      >
        {t("save")}
      </button>
    </form>
  );
}
