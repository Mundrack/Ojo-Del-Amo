import { getLocale, getTranslations } from "next-intl/server";
import { spendPercent, type AiStop, type SpendLine } from "@/lib/ai-spend-pure";
import { formatDate, formatMoney } from "@/lib/utils";

/**
 * El gasto de la IA en Configuración → IA (B8.5, docs/16 §11): los seis
 * montos con su barra (Claude en la semana y en el mes, la traducción, las
 * imágenes, el video y el total del mes), los mismos con que frena la base, y
 * los últimos frenos con su motivo. Lo que no se pudo leer lo dice en vez de
 * mostrar ceros.
 */
export default async function AiSpendCard({
  spend,
  stops,
}: {
  spend: SpendLine[] | null;
  stops: AiStop[] | null;
}) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.config.ai"),
    getLocale(),
  ]);
  const money = (usd: number) => formatMoney(usd, locale);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="ai-spend"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("spend.title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("spend.hint")}</p>
      </div>
      {spend ? (
        <ul className="space-y-3">
          {spend.map((line) => {
            const percent = spendPercent(line.spent, line.cap);
            return (
              <li key={line.key} data-testid={`ai-spend-${line.key}`}>
                <div className="flex flex-wrap items-baseline justify-between gap-2 text-sm">
                  <span className="text-ojo-cream/85">
                    {t(`spend.lines.${line.key}`)}
                  </span>
                  <span className="tabular-nums text-ojo-cream">
                    {line.cap === null
                      ? money(line.spent)
                      : t("spend.amount", {
                          spent: money(line.spent),
                          cap: money(line.cap),
                        })}
                  </span>
                </div>
                {percent !== null && (
                  <div
                    className="mt-1 h-1.5 rounded-full bg-ojo-line/60 overflow-hidden"
                    role="meter"
                    aria-label={t(`spend.lines.${line.key}`)}
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={percent}
                  >
                    <div
                      className={
                        percent >= 100 ? "h-full bg-ojo-ember" : "h-full bg-ojo-gold"
                      }
                      style={{ width: `${percent}%` }}
                    />
                  </div>
                )}
                {line.cap === 0 && (
                  <p className="mt-0.5 text-[11px] text-ojo-muted">
                    {t("spend.cap_off")}
                  </p>
                )}
              </li>
            );
          })}
        </ul>
      ) : (
        <p className="text-sm text-ojo-warn">{t("spend.unavailable")}</p>
      )}
      <div className="space-y-2" data-testid="ai-stops">
        <h3 className="text-[10px] tracking-widest uppercase text-ojo-gold">
          {t("stops.title")}
        </h3>
        {stops === null ? (
          <p className="text-xs text-ojo-warn">{t("stops.unavailable")}</p>
        ) : stops.length === 0 ? (
          <p className="text-xs text-ojo-muted">{t("stops.empty")}</p>
        ) : (
          <ul className="divide-y divide-ojo-line/50">
            {stops.map((stop, i) => (
              <li key={`${stop.at}-${i}`} className="py-2 text-xs">
                <p className="text-ojo-muted">
                  {t("stops.item", {
                    when: formatDate(stop.at, locale),
                    step: stop.step,
                    provider: t(`provider.${stop.provider}`),
                  })}
                </p>
                <p className="text-ojo-cream/85">{stop.note}</p>
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}
