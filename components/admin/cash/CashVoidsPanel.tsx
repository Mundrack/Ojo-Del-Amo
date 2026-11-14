"use client";

import { useLocale, useTranslations } from "next-intl";
import { formatDate, formatMoney } from "@/lib/utils";
import { saveAppSettings } from "@/lib/services/settings";
import type { CashVoidsReport } from "@/lib/cash-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { usePersonText } from "@/components/admin/cash/use-person-text";

const FIELD =
  "w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
/** Límites de los ajustes (la base vuelve a validarlos en validate_app_setting). */
const MAX_ALERT_COUNT = 50;
const MAX_ALERT_DAYS = 90;

/**
 * Las anulaciones en efectivo de los últimos días (G05b): pedidos en
 * efectivo cancelados, reembolsados, borrados o cambiados a otra forma de
 * pago, y devoluciones registradas en la caja. Por persona, para cruzarlas
 * con los faltantes del conteo ciego. El dueño ajusta cuándo salta la alerta.
 */
export default function CashVoidsPanel({
  report,
  canEditSettings,
}: {
  report: CashVoidsReport;
  canEditSettings: boolean;
}) {
  const t = useTranslations("admin.management.cash");
  const locale = useLocale();
  const { busy, run } = useRpcRunner();
  // Revisión visual del 3-nov: la base ya no escribe «—» por una cuenta borrada.
  const personText = usePersonText();

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="cash-voids"
    >
      <h2 className="font-display text-xl text-ojo-cream">
        {t("voids_title", { days: report.days })}
      </h2>
      <p className="text-xs text-ojo-cream/70">{t("voids_hint")}</p>
      {report.people.length > 0 && (
        <ul className="flex flex-wrap gap-2 text-xs" data-testid="cash-voids-people">
          {report.people.map((p, i) => (
            <li
              key={`${p.person ?? ""}-${i}`}
              className="rounded-full border border-ojo-line px-3 py-1 text-ojo-cream/80 tabular-nums"
            >
              {personText(p)}
              {p.owner && ` (${t("owner")})`} · {p.events} ·{" "}
              {formatMoney(p.amount, locale)}
            </li>
          ))}
        </ul>
      )}
      {report.events.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("voids_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm max-h-96 overflow-y-auto">
          {report.events.map((e, i) => (
            <li
              key={`${e.at}-${i}`}
              className="py-2 flex flex-wrap items-center gap-3"
              data-void={e.kind}
            >
              <span className="flex-1 min-w-0 text-ojo-cream/85">
                {t(`void_kinds.${e.kind}`)} · {personText(e)}
                <span className="block text-xs text-ojo-cream/65">
                  {formatDate(e.at, locale)}
                  {e.order_code && ` · #${e.order_code}`}
                  {e.branch && ` · ${e.branch}`}
                  {e.register && ` · ${e.register}`}
                  {e.kind === "cambio_de_pago" || e.kind === "devolucion_caja"
                    ? e.note && ` · ${e.note}`
                    : ""}
                </span>
              </span>
              <span className="tabular-nums text-ojo-cream">
                {formatMoney(e.total, locale)}
              </span>
            </li>
          ))}
        </ul>
      )}
      {canEditSettings && (
        <form
          className="grid gap-3 sm:grid-cols-3 border-t border-ojo-line/60 pt-4"
          data-testid="cash-alert-settings"
          onSubmit={(ev) => {
            ev.preventDefault();
            const d = new FormData(ev.currentTarget);
            void run(
              saveAppSettings([
                ["cash_alert_count", Number(d.get("count") ?? 0)],
                ["cash_alert_days", Number(d.get("days") ?? 0)],
              ]),
              t("settings_saved")
            );
          }}
        >
          <label className="text-xs text-ojo-cream/70">
            {t("alert_count")}
            <input
              name="count"
              type="number"
              min={1}
              max={MAX_ALERT_COUNT}
              step={1}
              required
              defaultValue={report.alert_count}
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("alert_days")}
            <input
              name="days"
              type="number"
              min={1}
              max={MAX_ALERT_DAYS}
              step={1}
              required
              defaultValue={report.alert_days}
              className={FIELD}
            />
          </label>
          <button
            type="submit"
            disabled={busy}
            className="self-end h-10 rounded-full border border-ojo-gold/50 text-sm text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
          >
            {t("save")}
          </button>
        </form>
      )}
    </section>
  );
}
