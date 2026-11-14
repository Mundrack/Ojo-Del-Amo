"use client";

import { useLocale, useTranslations } from "next-intl";
import { Loader2, PlayCircle } from "lucide-react";
import { toast } from "sonner";
import { formatMoney } from "@/lib/utils";
import { openCashSession } from "@/lib/services/cash";
import type { CashRegisterOption } from "@/lib/cash-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Abrir el turno (G05): la caja (solo las de sucursales donde la persona
 * tiene permiso de caja) y el fondo inicial. Una caja con turno abierto no
 * se puede elegir; la base lo vuelve a impedir. Si el fondo no coincide con
 * lo contado al cerrar el turno anterior de esa caja, la base lo anota y el
 * aviso lo dice (F-137): el turno queda para revisar.
 */
export default function OpenShiftForm({
  registers,
  defaultFloat,
}: {
  registers: CashRegisterOption[];
  defaultFloat: number;
}) {
  const t = useTranslations("admin.management.cash");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  const free = registers.filter((r) => !r.busy);

  if (registers.length === 0) {
    return <p className="text-sm text-ojo-cream/70">{t("no_registers")}</p>;
  }
  return (
    <form
      className="grid gap-3 sm:grid-cols-3"
      data-testid="open-shift"
      onSubmit={(ev) => {
        ev.preventDefault();
        const d = new FormData(ev.currentTarget);
        void run(
          openCashSession({
            register_id: String(d.get("register_id") ?? ""),
            opening_float: Number(d.get("opening_float") ?? 0),
          }),
          t("opened")
        ).then((r) => {
          const gap = (r as { float_gap?: number | null } | null)?.float_gap;
          if (gap)
            toast.warning(t("float_gap_opened", { amount: formatMoney(gap, locale) }));
        });
      }}
    >
      <select name="register_id" required aria-label={t("register")} className={FIELD}>
        {registers.map((r) => (
          <option key={r.id} value={r.id} disabled={r.busy}>
            {r.branch_name} · {r.name}
            {r.busy ? ` (${t("busy")})` : ""}
          </option>
        ))}
      </select>
      <label className="text-xs text-ojo-cream/70">
        {t("opening_float")}
        <input
          name="opening_float"
          type="number"
          min={0}
          step="0.01"
          required
          defaultValue={defaultFloat}
          className={FIELD}
        />
      </label>
      <button
        type="submit"
        disabled={busy || free.length === 0}
        className="self-end inline-flex items-center justify-center gap-2 h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black text-sm font-medium disabled:opacity-50"
      >
        {busy ? (
          <Loader2 className="w-4 h-4 animate-spin" />
        ) : (
          <PlayCircle className="w-4 h-4" />
        )}
        {t("open")}
      </button>
    </form>
  );
}
