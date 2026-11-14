"use client";

import { useTranslations } from "next-intl";
import {
  businessDaysBetween,
  sourceState,
  type LegalSourceHealth,
} from "@/lib/legal-params-pure";
import { toEcuadorDateKey } from "@/lib/utils";

/** Días hábiles sin correr después de los que se avisa en la consola. */
const STALE_BUSINESS_DAYS = 3;

/**
 * La salud de las fuentes oficiales del vigilante (G08): cuándo se revisó
 * bien cada una (en hora de Ecuador), cuántos elementos trae, si está
 * apagada, falla, cambió de forma o va atrasada para su cadencia, y un aviso
 * si el vigilante no corre hace días.
 */
export default function LegalSourcesHealth({
  sources,
  lastRunAt,
  today,
  nowMs,
}: {
  sources: LegalSourceHealth[];
  lastRunAt: string | null;
  today: string;
  nowMs: number;
}) {
  const t = useTranslations("admin.platform.watch");
  const lastRunDay = lastRunAt ? toEcuadorDateKey(lastRunAt) : null;
  const stale =
    !lastRunDay || businessDaysBetween(lastRunDay, today) > STALE_BUSINESS_DAYS;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="watch-sources"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("sources_title")}</h2>
      {stale && (
        <p className="text-sm text-ojo-ember">
          {lastRunDay ? t("stale_banner", { date: lastRunDay }) : t("never_ran")}
        </p>
      )}
      <div className="overflow-x-auto">
        <table className="w-full min-w-[40rem] text-xs">
          <caption className="sr-only">{t("sources_title")}</caption>
          <thead className="text-left text-ojo-cream/70">
            <tr>
              <th scope="col" className="py-1 pr-2 font-normal">
                {t("source")}
              </th>
              <th scope="col" className="py-1 pr-2 font-normal">
                {t("cadence")}
              </th>
              <th scope="col" className="py-1 pr-2 font-normal">
                {t("last_ok")}
              </th>
              <th scope="col" className="py-1 pr-2 font-normal">
                {t("items")}
              </th>
              <th scope="col" className="py-1 pr-2 font-normal">
                {t("state")}
              </th>
            </tr>
          </thead>
          <tbody>
            {sources.map((s) => {
              const state = sourceState(s, nowMs);
              return (
                <tr key={s.id} className="border-t border-ojo-line/40">
                  <th
                    scope="row"
                    className="py-1 pr-2 text-left font-normal text-ojo-cream"
                  >
                    {s.label}
                  </th>
                  <td className="py-1 pr-2 text-ojo-cream/70">
                    {t(`cadences.${s.cadence}`)}
                  </td>
                  <td className="py-1 pr-2 text-ojo-cream/70">
                    {s.last_ok_at ? toEcuadorDateKey(s.last_ok_at) : "—"}
                  </td>
                  <td className="py-1 pr-2 text-ojo-cream/70">
                    {s.last_item_count ?? "—"}
                  </td>
                  <td
                    className={`py-1 pr-2 ${state === "ok" ? "text-ojo-cream/70" : "text-ojo-ember"}`}
                  >
                    {t(`states.${state}`, { n: s.consecutive_failures })}
                    {s.last_error && state === "failing" ? ` · ${s.last_error}` : ""}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </section>
  );
}
