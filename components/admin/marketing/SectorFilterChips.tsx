import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { X } from "lucide-react";
import { formatDateKey } from "@/lib/utils";
import type { MarketingFilters } from "@/lib/marketing-pure";
import {
  clearSectorFiltersHref,
  hasSectorFilters,
  sectorChips,
  sectorsHref,
  type FilterChip,
  type IgnoredOnMap,
} from "@/lib/sectors-pure";
import type { ZoneMetric } from "@/lib/zones-pure";

const HOUR_DIGITS = 2;
const hour = (h: string) => h.padStart(HOUR_DIGITS, "0");

/**
 * Los filtros activos a la vista sobre el mapa de Sectores (mapa por
 * sectores): el rango, cada filtro con su × para quitarlo, la métrica que
 * colorea y «Quitar filtros» (mismo rango y misma métrica). Si la dirección
 * trae una persona o un sector, dice que el mapa no se filtra por ellos y
 * ofrece quitarlos. Son enlaces: sin JavaScript, como la barra de filtros.
 * Componente de servidor.
 */
export default async function SectorFilterChips({
  path,
  filters,
  metric,
  labels,
  ignored,
}: {
  path: string;
  /** Los filtros del mapa (`mapFilters`). */
  filters: MarketingFilters;
  metric: ZoneMetric;
  /** Nombres de lo que viaja como id o clave: plato y categoría. */
  labels: { item?: string; category?: string };
  /** La persona o el sector de la dirección, que el mapa no usa. */
  ignored: IgnoredOnMap[];
}) {
  const t = await getTranslations("admin.marketing");
  const locale = await getLocale();
  const text = (c: FilterChip): string => {
    switch (c.key) {
      case "range":
        return `${formatDateKey(c.value, locale)} – ${formatDateKey(c.until ?? c.value, locale)}`;
      case "metric":
        return t(`sectors.metric.${c.value}`);
      case "item":
        return labels.item ?? t("sectors.chips.unknown");
      case "category":
        return labels.category ?? c.value;
      case "weekday":
        return t(`weekdays.d${c.value}`);
      case "hours":
        return `${hour(c.value)}:00 – ${hour(c.until ?? c.value)}:59`;
      case "type":
        return t(`filters.types.${c.value}`);
      case "channel":
        return t(`filters.channel_${c.value}`);
    }
  };
  return (
    <div className="space-y-2 text-xs">
      <div
        role="group"
        aria-label={t("sectors.chips.title")}
        className="flex flex-wrap items-center gap-2"
        data-testid="sector-chips"
      >
        <span className="text-ojo-muted">{t("sectors.chips.title")}</span>
        {sectorChips(path, filters, metric).map((c) => (
          <span
            key={c.key}
            className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-1 text-ojo-cream"
            data-testid={`chip-${c.key}`}
          >
            <span className="text-ojo-muted">{t(`sectors.chips.${c.key}`)}:</span>
            <span>{text(c)}</span>
            {c.removeHref && (
              <Link
                href={c.removeHref}
                aria-label={t("sectors.chips.remove", {
                  filter: t(`sectors.chips.${c.key}`),
                })}
                className="ml-1 rounded-full p-1 text-ojo-muted hover:text-ojo-cream"
                data-testid={`chip-remove-${c.key}`}
              >
                <X className="h-3 w-3" aria-hidden />
              </Link>
            )}
          </span>
        ))}
        {hasSectorFilters(filters) && (
          <Link
            href={clearSectorFiltersHref(path, filters, metric)}
            className="ml-1 text-ojo-gold underline underline-offset-2"
            data-testid="chips-clear"
          >
            {t("sectors.chips.clear")}
          </Link>
        )}
      </div>
      {ignored.length > 0 && (
        <p className="text-ojo-cream/80" data-testid="chips-ignored">
          {ignored.map((key) => t(`sectors.chips.ignored_${key}`)).join(" ")}{" "}
          <Link
            href={sectorsHref(path, filters, metric)}
            className="text-ojo-gold underline underline-offset-2"
            data-testid="chips-ignored-remove"
          >
            {t("sectors.chips.ignored_remove")}
          </Link>
        </p>
      )}
    </div>
  );
}
