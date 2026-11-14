import { getLocale, getTranslations } from "next-intl/server";
import type { IoEntry } from "@/lib/content-io-pure";
import { formatDate, formatMoney } from "@/lib/utils";
import RunIoCopy from "./RunIoCopy";

/**
 * «Qué se envió y qué volvió» de la semana (D85; F-343): cada corrida de
 * Claude con su paso, su modelo, cuándo fue, lo que costó y hasta cuándo se
 * conserva la copia (180 días). El contenido se abre corrida por corrida
 * (`RunIoCopy`). Las corridas anteriores a D85, o las de `npm run ai:week`,
 * no tienen copia.
 */
export default async function RunIoList({ entries }: { entries: IoEntry[] }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.content.io"),
    getLocale(),
  ]);
  return (
    <details className="card-elevated rounded-3xl p-5 md:p-6" data-testid="week-io">
      <summary className="cursor-pointer font-display text-lg text-ojo-cream">
        {t("title", { count: entries.length })}
      </summary>
      <p className="mt-2 text-xs text-ojo-muted">{t("hint")}</p>
      {entries.length === 0 ? (
        <p className="mt-3 text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <ol className="mt-3 space-y-3">
          {entries.map((e) => (
            <li
              key={e.runId}
              className="rounded-2xl border border-ojo-line/70 p-3 space-y-1 text-xs"
              data-testid="io-item"
            >
              <p className="text-ojo-cream">
                {t("run", {
                  step: e.step,
                  model: e.model ?? "—",
                  when: formatDate(e.when, locale),
                  cost: formatMoney(e.cost, locale),
                })}
              </p>
              <p className="text-ojo-muted">
                {t("expires", { when: formatDate(e.expiresAt, locale) })}
              </p>
              <RunIoCopy runId={e.runId} />
            </li>
          ))}
        </ol>
      )}
    </details>
  );
}
