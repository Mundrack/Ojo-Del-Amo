"use client";

import "maplibre-gl/dist/maplibre-gl.css";
import { useEffect, useRef, useState } from "react";
import { useTranslations } from "next-intl";
import { Crosshair, Loader2, MapPin } from "lucide-react";
import type { Map as MapLibreMap, MapMouseEvent, Marker } from "maplibre-gl";
import { loadMapLibre } from "@/lib/maplibre-loader";
import {
  MAP_STYLE_URL,
  PIN_ZOOM,
  QUITO_CENTER,
  START_ZOOM,
  locationFromPin,
} from "@/lib/delivery-map-pure";
import { BRAND_COLORS } from "@/lib/brand";

const GOLD = BRAND_COLORS.gold;

/** Número de una coordenada escrita en el formulario, o null si no es uno. */
function coord(value: string): number | null {
  const n = Number(value);
  return value.trim() !== "" && Number.isFinite(n) ? n : null;
}

/**
 * Pin del local en el mapa (DR22): desde aquí se mide la distancia de cada
 * entrega y sale la tarifa. Se mueve arrastrando, con un toque o con la
 * ubicación del teléfono (solo al pulsar el botón). Escribe la latitud y la
 * longitud del formulario; las guarda `update_business_profile`.
 */
export default function StorePinMap({
  lat,
  lng,
  onChange,
}: {
  lat: string;
  lng: string;
  onChange: (lat: string, lng: string) => void;
}) {
  const t = useTranslations("admin.config.business");
  const box = useRef<HTMLDivElement>(null);
  const map = useRef<MapLibreMap | null>(null);
  const marker = useRef<Marker | null>(null);
  const onChangeRef = useRef(onChange);
  const initial = useRef({ lat: coord(lat), lng: coord(lng) });
  const [failed, setFailed] = useState(false);
  const [locating, setLocating] = useState(false);

  useEffect(() => {
    onChangeRef.current = onChange;
  }, [onChange]);

  useEffect(() => {
    let cancelled = false;
    const place = (lngValue: number, latValue: number) => {
      const p = locationFromPin(lngValue, latValue);
      onChangeRef.current(String(p.lat), String(p.lng));
    };
    loadMapLibre()
      .then((maplibre) => {
        if (cancelled || !box.current) return;
        const start = initial.current;
        const has = start.lat !== null && start.lng !== null;
        const instance = new maplibre.Map({
          container: box.current,
          style: MAP_STYLE_URL,
          center: has ? [start.lng as number, start.lat as number] : QUITO_CENTER,
          zoom: has ? PIN_ZOOM : START_ZOOM,
          attributionControl: { compact: true },
        });
        const pin = new maplibre.Marker({ draggable: true, color: GOLD });
        if (has)
          pin.setLngLat([start.lng as number, start.lat as number]).addTo(instance);
        pin.on("dragend", () => {
          const p = pin.getLngLat();
          place(p.lng, p.lat);
        });
        instance.on("click", (e: MapMouseEvent) => {
          pin.setLngLat(e.lngLat).addTo(instance);
          place(e.lngLat.lng, e.lngLat.lat);
        });
        map.current = instance;
        marker.current = pin;
      })
      .catch(() => {
        if (!cancelled) setFailed(true);
      });
    return () => {
      cancelled = true;
      map.current?.remove();
      map.current = null;
    };
  }, []);

  function locateMe() {
    if (!("geolocation" in navigator)) return;
    setLocating(true);
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        setLocating(false);
        const p = locationFromPin(pos.coords.longitude, pos.coords.latitude);
        onChange(String(p.lat), String(p.lng));
        if (map.current && marker.current) {
          marker.current.setLngLat([p.lng, p.lat]).addTo(map.current);
          map.current.flyTo({ center: [p.lng, p.lat], zoom: PIN_ZOOM });
        }
      },
      () => setLocating(false),
      { enableHighAccuracy: true, timeout: 15000 }
    );
  }

  return (
    <div className="sm:col-span-2 space-y-2" data-testid="store-pin-map">
      <p className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted flex items-center gap-1">
        <MapPin className="w-3 h-3" /> {t("map_title")}
      </p>
      {!failed && (
        <div
          ref={box}
          className="h-56 md:h-64 w-full overflow-hidden rounded-xl border border-ojo-line"
          aria-label={t("map_title")}
        />
      )}
      <button
        type="button"
        onClick={locateMe}
        disabled={locating}
        className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/50 px-4 py-2 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
      >
        {locating ? (
          <Loader2 className="w-3.5 h-3.5 animate-spin" />
        ) : (
          <Crosshair className="w-3.5 h-3.5" />
        )}
        {t("map_use_location")}
      </button>
      <p className="text-[11px] text-ojo-cream/70">{t("map_hint")}</p>
    </div>
  );
}
