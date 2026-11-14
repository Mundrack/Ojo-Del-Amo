import { getTranslations } from "next-intl/server";
import {
  EXPLORER_DIMENSIONS,
  EXPLORER_METRICS,
  MAX_DIMENSIONS,
  MAX_METRICS,
  type ExplorerQuery,
} from "@/lib/explorer-pure";

const CHECK =
  "inline-flex items-center gap-2 rounded-xl border border-ojo-line px-3 py-2 text-sm text-ojo-cream/80 has-[:checked]:border-ojo-gold has-[:checked]:text-ojo-gold cursor-pointer";
const LABEL = "block text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-2";

/**
 * Explorador (H12): qué cruzar (dimensiones) y qué medir (métricas), como
 * casillas dentro del formulario de filtros. Los valores viajan en la
 * dirección (`dims`, `metrics`) y la página los vuelve a leer contra la
 * lista blanca. Componente de servidor, sin JavaScript.
 */
export default async function ExplorerPicker({ query }: { query: ExplorerQuery }) {
  const t = await getTranslations("admin.marketing.explorer");
  return (
    <>
      <fieldset className="sm:col-span-2 lg:col-span-4" data-testid="explorer-dimensions">
        <legend className={LABEL}>{t("dimensions", { max: MAX_DIMENSIONS })}</legend>
        <div className="flex flex-wrap gap-2">
          {EXPLORER_DIMENSIONS.map((d) => (
            <label key={d} className={CHECK}>
              <input
                type="checkbox"
                name="dims"
                value={d}
                defaultChecked={query.dimensions.includes(d)}
                className="accent-ojo-gold"
              />
              {t(`dim.${d}`)}
            </label>
          ))}
        </div>
      </fieldset>
      <fieldset className="sm:col-span-2 lg:col-span-4" data-testid="explorer-metrics">
        <legend className={LABEL}>{t("metrics", { max: MAX_METRICS })}</legend>
        <div className="flex flex-wrap gap-2">
          {EXPLORER_METRICS.map((m) => (
            <label key={m} className={CHECK}>
              <input
                type="checkbox"
                name="metrics"
                value={m}
                defaultChecked={query.metrics.includes(m)}
                className="accent-ojo-gold"
              />
              {t(`metric.${m}`)}
            </label>
          ))}
        </div>
      </fieldset>
    </>
  );
}
