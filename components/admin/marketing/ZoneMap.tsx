"use client";

import "maplibre-gl/dist/maplibre-gl.css";
import { useEffect, useMemo, useRef, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import type { Map as MapLibreMap, MapMouseEvent } from "maplibre-gl";
import { loadMapLibre } from "@/lib/maplibre-loader";
import { MAP_STYLE_URL, QUITO_CENTER, START_ZOOM } from "@/lib/delivery-map-pure";
import { formatMoney } from "@/lib/utils";
import {
  MONEY_ZONE_METRICS,
  ZONE_BINS,
  zoneBin,
  zoneBinEdges,
  zoneFocusBounds,
  zoneLegend,
  zoneValue,
  type ZoneCollection,
  type ZoneMetric,
} from "@/lib/zones-pure";
import { useZoneSelection } from "./ZoneSelectionProvider";

const SOURCE = "zones";
const FILL = "zones-fill";
const LINE = "zones-line";
const TOKENS = Array.from({ length: ZONE_BINS }, (_, i) => `--ojo-zone-${i + 1}`);
const NONE_TOKEN = "--ojo-graphite";
const LINE_TOKEN = "--ojo-line";
const FILL_OPACITY = 0.6;
const FIT_PADDING = 24;
/** Sin pasar de aquí al acercarse a pocos sectores, para no perder el barrio de alrededor. */
const FOCUS_MAX_ZOOM = 13;
const LINE_WIDTH = 1;
/** El borde del sector abierto, más grueso para encontrarlo en el mapa. */
const SELECTED_LINE_WIDTH = 3;

/** Los colores de los tramos desde los tokens del tema (claro u oscuro). */
function themeColors(): string[] {
  const style = getComputedStyle(document.documentElement);
  return [NONE_TOKEN, ...TOKENS, LINE_TOKEN].map((k) => style.getPropertyValue(k).trim());
}

/**
 * El mapa de sectores (H20): cada parroquia se colorea según la métrica
 * elegida (cinco tramos por cuantiles, colores del tema aptos para
 * daltonismo); al tocar un sector se abre su detalle (`ZoneDetail`, el
 * mismo que desde la tabla) y su borde se resalta. Un sector sin k pedidos
 * de k clientes distintos sale gris, sin cifras. Sin WebGL, queda la tabla.
 */
export default function ZoneMap({
  collection,
  metric,
  k,
}: {
  collection: ZoneCollection;
  metric: ZoneMetric;
  k: number;
}) {
  const t = useTranslations("admin.marketing.sectors");
  const locale = useLocale();
  const { selected, select } = useZoneSelection();
  const box = useRef<HTMLDivElement>(null);
  const map = useRef<MapLibreMap | null>(null);
  const [ready, setReady] = useState(false);
  const [failed, setFailed] = useState(false);
  const [colors, setColors] = useState<string[]>([]);
  const money = MONEY_ZONE_METRICS.includes(metric);
  const fmt = (n: number) => (money ? formatMoney(n, locale) : String(Math.round(n)));
  const edges = useMemo(
    () =>
      zoneBinEdges(
        collection.features
          .map((f) => zoneValue(f.properties, metric))
          .filter((v): v is number => v !== null)
      ),
    [collection, metric]
  );
  const colored = useMemo(
    () => ({
      ...collection,
      features: collection.features.map((f) => ({
        ...f,
        properties: {
          ...f.properties,
          bin: zoneBin(zoneValue(f.properties, metric), edges),
        },
      })),
    }),
    [collection, metric, edges]
  );

  // Los colores del tema, y otra vez si el tema cambia.
  useEffect(() => {
    // Los tokens solo existen en el navegador (el servidor no tiene el tema).
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setColors(themeColors());
    const observer = new MutationObserver(() => setColors(themeColors()));
    observer.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    });
    return () => observer.disconnect();
  }, []);

  // El mapa se crea una vez (`select` es estable: useCallback sin dependencias).
  useEffect(() => {
    let cancelled = false;
    loadMapLibre()
      .then((maplibre) => {
        if (cancelled || !box.current) return;
        const instance = new maplibre.Map({
          container: box.current,
          style: MAP_STYLE_URL,
          center: QUITO_CENTER,
          zoom: START_ZOOM,
          attributionControl: { compact: true },
        });
        instance.on("load", () => {
          instance.addSource(SOURCE, {
            type: "geojson",
            data: { type: "FeatureCollection", features: [] },
          });
          instance.addLayer({
            id: FILL,
            type: "fill",
            source: SOURCE,
            paint: { "fill-opacity": FILL_OPACITY },
          });
          instance.addLayer({
            id: LINE,
            type: "line",
            source: SOURCE,
            paint: { "line-width": LINE_WIDTH },
          });
          instance.on(
            "click",
            FILL,
            (
              e: MapMouseEvent & { features?: { properties?: Record<string, unknown> }[] }
            ) => {
              // Solo el id: el detalle sale de las cifras de la página, no del
              // mapa. Al cerrarlo, el foco vuelve al mapa.
              const zoneId = e.features?.[0]?.properties?.zone_id;
              if (typeof zoneId === "string") select(zoneId, instance.getCanvas());
            }
          );
          instance.on(
            "mouseenter",
            FILL,
            () => (instance.getCanvas().style.cursor = "pointer")
          );
          instance.on("mouseleave", FILL, () => (instance.getCanvas().style.cursor = ""));
          setReady(true);
        });
        map.current = instance;
      })
      .catch(() => setFailed(true));
    return () => {
      cancelled = true;
      map.current?.remove();
      map.current = null;
    };
  }, [select]);

  // Los datos y los colores, cada vez que cambian.
  useEffect(() => {
    const instance = map.current;
    if (!ready || !instance || colors.length === 0) return;
    const source = instance.getSource(SOURCE) as
      { setData: (d: unknown) => void } | undefined;
    source?.setData(colored);
    const match: unknown[] = ["match", ["get", "bin"]];
    TOKENS.forEach((_, i) => match.push(i + 1, colors[i + 1]));
    match.push(colors[0]);
    instance.setPaintProperty(FILL, "fill-color", match as never);
    instance.setPaintProperty(LINE, "line-color", colors[colors.length - 1]);
    const bounds = zoneFocusBounds(colored);
    if (bounds)
      instance.fitBounds(bounds, {
        padding: FIT_PADDING,
        maxZoom: FOCUS_MAX_ZOOM,
        duration: 0,
      });
  }, [ready, colored, colors]);

  // El sector abierto (en el mapa o en la tabla), con el borde más grueso.
  useEffect(() => {
    const instance = map.current;
    if (!ready || !instance) return;
    instance.setPaintProperty(LINE, "line-width", [
      "case",
      ["==", ["get", "zone_id"], selected ?? ""],
      SELECTED_LINE_WIDTH,
      LINE_WIDTH,
    ] as never);
  }, [ready, selected]);

  const legend = zoneLegend(edges, fmt);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="zone-map"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-display text-xl text-ojo-cream">{t("map_title")}</h2>
        <p className="text-xs text-ojo-muted">{t("map_hint", { k })}</p>
      </div>
      {failed ? (
        <p className="text-sm text-ojo-cream/70">{t("no_webgl")}</p>
      ) : (
        <div
          ref={box}
          className="h-[420px] w-full overflow-hidden rounded-2xl border border-ojo-line"
        />
      )}
      <ul className="flex flex-wrap items-center gap-3 text-xs" data-testid="zone-legend">
        <li className="text-ojo-muted">{t(`metric.${metric}`)}:</li>
        {legend.map((label, i) => (
          <li key={label} className="flex items-center gap-1">
            <span
              className="inline-block h-3 w-5 rounded border border-ojo-line"
              style={{ background: colors[i + 1] }}
            />
            {label}
          </li>
        ))}
        <li className="flex items-center gap-1 text-ojo-muted">
          <span
            className="inline-block h-3 w-5 rounded border border-ojo-line"
            style={{ background: colors[0] }}
          />
          {t("legend_none", { k })}
        </li>
      </ul>
    </section>
  );
}
