"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { Loader2, UserPlus } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import type { DispatchDriver } from "@/lib/dispatch-pure";
import { saveDriver, setDriverActive, type ServiceAction } from "@/lib/services/delivery";
import ConfigField from "./ConfigField";

const EMPTY = { alias: "", phone: "", permission: false };

/**
 * Motorizados de confianza (H17, DR20): solo alias y teléfono, con su
 * permiso. Desactivar se puede siempre e inicia el plazo de borrado; dar de
 * alta o reactivar exige `module_envios` encendido.
 */
export default function DriversPanel({
  drivers,
  enabled,
}: {
  drivers: DispatchDriver[];
  enabled: boolean;
}) {
  const t = useTranslations("admin.config.shipping");
  const router = useRouter();
  const [v, setV] = useState(EMPTY);
  const [busy, setBusy] = useState(false);

  /** Corre la RPC y avisa; devuelve si se guardó. */
  async function run(action: ServiceAction, success: string) {
    setBusy(true);
    const { result, error } = await action();
    setBusy(false);
    if (error) {
      toast.error(friendlyError(error));
      return false;
    }
    if (!result?.ok) {
      toast.error(result?.message ?? t("failed"));
      return false;
    }
    toast.success(success);
    router.refresh();
    return true;
  }

  async function add(e: React.FormEvent) {
    e.preventDefault();
    if (await run(() => saveDriver(v), t("driver_saved", { alias: v.alias.trim() }))) {
      setV(EMPTY);
    }
  }

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-4">
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("drivers_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("drivers_hint")}</p>
      </div>
      {drivers.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("no_drivers")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60" data-testid="drivers-list">
          {drivers.map((d) => (
            <li key={d.id} className="flex items-center justify-between gap-4 py-3">
              <div className="min-w-0">
                <p className="text-sm text-ojo-cream">{d.alias}</p>
                <p className="text-xs text-ojo-muted">
                  {d.phone} · {d.active ? t("active") : t("inactive")}
                </p>
              </div>
              <button
                type="button"
                disabled={busy || (!d.active && !enabled)}
                onClick={() =>
                  run(
                    () => setDriverActive(d.id, !d.active),
                    d.active
                      ? t("deactivated", { alias: d.alias })
                      : t("activated", { alias: d.alias })
                  )
                }
                className="rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50"
              >
                {d.active ? t("deactivate") : t("activate")}
              </button>
            </li>
          ))}
        </ul>
      )}
      {enabled && (
        <form onSubmit={add} className="space-y-3 border-t border-ojo-line/60 pt-4">
          <div className="grid gap-4 sm:grid-cols-2">
            <ConfigField
              id="driver-alias"
              label={t("alias")}
              required
              maxLength={60}
              value={v.alias}
              onChange={(alias) => setV((d) => ({ ...d, alias }))}
            />
            <ConfigField
              id="driver-phone"
              label={t("phone")}
              type="tel"
              required
              maxLength={20}
              value={v.phone}
              onChange={(phone) => setV((d) => ({ ...d, phone }))}
            />
          </div>
          <label className="flex items-start gap-2.5 text-xs text-ojo-cream/75 cursor-pointer">
            <input
              type="checkbox"
              checked={v.permission}
              onChange={(e) => setV((d) => ({ ...d, permission: e.target.checked }))}
              className="mt-0.5 accent-ojo-gold w-4 h-4 flex-none"
              data-testid="driver-permission"
            />
            <span>{t("permission")}</span>
          </label>
          <button
            type="submit"
            disabled={busy}
            className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium disabled:opacity-50"
          >
            {busy ? (
              <Loader2 className="w-4 h-4 animate-spin" />
            ) : (
              <UserPlus className="w-4 h-4" />
            )}
            {t("add_driver")}
          </button>
        </form>
      )}
    </section>
  );
}
