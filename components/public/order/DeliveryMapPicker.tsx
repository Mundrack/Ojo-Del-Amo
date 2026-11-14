"use client";

import "maplibre-gl/dist/maplibre-gl.css";
import { useEffect, useRef, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { Crosshair, Loader2, MapPin, X } from "lucide-react";
import type { Map as MapLibreMap, MapMouseEvent, Marker } from "maplibre-gl";
import { loadMapLibre } from "@/lib/maplibre-loader";
import { DEFAULT_LOCALE } from "@/i18n/config";
import {
  initialCenter,
  locationFromGps,
  locationFromPin,
  MAP_STYLE_URL,
  PIN_ZOOM,
  ZONE_DEBOUNCE_MS,
} from "@/lib/delivery-map-pure";
import type { DeliveryLocation } from "@/lib/order-flow-pure";
import type { DeliveryQuote } from "@/lib/delivery-fee-pure";
import { useMoney } from "@/lib/i18n/use-format";
import { deliveryZoneFor, type ZoneLookup } from "@/lib/services/orders";
import { BRAND_COLORS } from "@/lib/brand";

const GOLD = BRAND_COLORS.gold;
type GeoState = "idle" | "locating" | "denied" | "unavailable";

/**
 * Mapa de entrega (H15b): pin que se arrastra o se pone con un toque, y
 * «Usar mi ubicación» (el GPS solo se pide con un clic). La zona la dice la
 * base (`delivery_zone_for`), y con ella la tarifa de envío (DR22), que se
 * avisa con `onQuote` para sumarla al total. Se carga en diferido y sin SSR;
 * si el navegador no tiene WebGL, el GPS sigue funcionando sin dibujar el mapa.
 */
export default function DeliveryMapPicker({
  value,
  onChange,
  onQuote,
}: {
  value: DeliveryLocation | null;
  onChange: (location: DeliveryLocation | null) => void;
  onQuote?: (quote: DeliveryQuote | null) => void;
}) {
  const t = useTranslations("order");
  const money = useMoney();
  const te = useTranslations("errors");
  const locale = useLocale();
  const box = useRef<HTMLDivElement>(null);
  const map = useRef<MapLibreMap | null>(null);
  const marker = useRef<Marker | null>(null);
  const onChangeRef = useRef(onChange);
  const onQuoteRef = useRef(onQuote);
  // Solo centra el mapa al crearlo; después manda el pin.
  const initialValue = useRef(value);
  const [mapFailed, setMapFailed] = useState(false);
  const [geo, setGeo] = useState<GeoState>("idle");
  const [zone, setZone] = useState<ZoneLookup | null>(null);

  useEffect(() => {
    onChangeRef.current = onChange;
    onQuoteRef.current = onQuote;
  }, [onChange, onQuote]);

  // El mapa se crea una vez; la ubicación inicial solo centra.
  useEffect(() => {
    let cancelled = false;
    loadMapLibre()
      .then((maplibre) => {
        if (cancelled || !box.current) return;
        const start = initialCenter(initialValue.current);
        const instance = new maplibre.Map({
          container: box.current,
          style: MAP_STYLE_URL,
          center: start.center,
          zoom: start.zoom,
          attributionControl: { compact: true },
        });
        const pin = new maplibre.Marker({ draggable: true, color: GOLD });
        pin.on("dragend", () => {
          const p = pin.getLngLat();
          onChangeRef.current(locationFromPin(p.lng, p.lat));
        });
        instance.on("click", (e: MapMouseEvent) => {
          pin.setLngLat(e.lngLat).addTo(instance);
          onChangeRef.current(locationFromPin(e.lngLat.lng, e.lngLat.lat));
        });
        const first = initialValue.current;
        if (first) pin.setLngLat([first.lng, first.lat]).addTo(instance);
        map.current = instance;
        marker.current = pin;
      })
      .catch(() => {
        if (!cancelled) setMapFailed(true);
      });
    return () => {
      cancelled = true;
      map.current?.remove();
      map.current = null;
    };
  }, []);

  // Zona del pin, preguntada a la base con un pequeño retraso.
  useEffect(() => {
    if (!value) return;
    let active = true;
    const timer = setTimeout(() => {
      deliveryZoneFor(value.lat, value.lng).then((r) => {
        if (!active) return;
        setZone(r);
        onQuoteRef.current?.(r.ok ? r.quote : null);
      });
    }, ZONE_DEBOUNCE_MS);
    return () => {
      active = false;
      clearTimeout(timer);
    };
  }, [value]);

  function locateMe() {
    if (!("geolocation" in navigator)) return setGeo("unavailable");
    setGeo("locating");
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const location = locationFromGps(pos.coords);
        setGeo("idle");
        onChange(location);
        if (map.current && marker.current) {
          marker.current.setLngLat([location.lng, location.lat]).addTo(map.current);
          map.current.flyTo({ center: [location.lng, location.lat], zoom: PIN_ZOOM });
        }
      },
      (err) => setGeo(err.code === err.PERMISSION_DENIED ? "denied" : "unavailable"),
      { enableHighAccuracy: true, timeout: 15000 }
    );
  }

  function clearPin() {
    marker.current?.remove();
    setZone(null);
    onQuote?.(null);
    onChange(null);
  }

  const zoneText =
    !value || !zone
      ? null
      : zone.ok
        ? t("map_zone", { zone: zone.zone })
        : locale !== DEFAULT_LOCALE && te.has(`create_order.${zone.error}`)
          ? te(`create_order.${zone.error}`)
          : zone.message || te("default");
  const quote = value && zone?.ok ? zone.quote : null;
  const meters = quote && quote.status !== "off" ? (quote.distanceM ?? 0) : 0;
  const feeText = !quote
    ? null
    : quote.status === "quoted"
      ? quote.fee === 0
        ? t("map_fee_free", { meters })
        : t("map_fee_quoted", { fee: money(quote.fee), meters })
      : quote.status === "beyond"
        ? t(
            quote.mode === "reject" ? "map_fee_beyond_reject" : "map_fee_beyond_whatsapp",
            {
              meters,
            }
          )
        : null;

  return (
    <div className="space-y-2" data-testid="delivery-map">
      <p className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted flex items-center gap-1">
        <MapPin className="w-3 h-3" /> {t("map_title")}
      </p>
      {!mapFailed && (
        <div
          ref={box}
          className="h-56 md:h-64 w-full overflow-hidden rounded-xl border border-ojo-line"
          aria-label={t("map_title")}
        />
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          onClick={locateMe}
          disabled={geo === "locating"}
          className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/50 px-4 py-2 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
        >
          {geo === "locating" ? (
            <Loader2 className="w-3.5 h-3.5 animate-spin" />
          ) : (
            <Crosshair className="w-3.5 h-3.5" />
          )}
          {geo === "locating" ? t("map_locating") : t("map_use_location")}
        </button>
        {value && (
          <button
            type="button"
            onClick={clearPin}
            className="inline-flex items-center gap-1 text-xs text-ojo-cream/70 hover:text-ojo-cream"
          >
            <X className="w-3.5 h-3.5" /> {t("map_clear")}
          </button>
        )}
      </div>
      {zoneText && (
        <p
          role="status"
          data-testid="delivery-zone"
          className={zone?.ok ? "text-xs text-ojo-ok" : "text-xs text-ojo-ember"}
        >
          {zoneText}
        </p>
      )}
      {value && zone?.ok && zone.branch && (
        <p data-testid="delivery-branch" className="text-xs text-ojo-cream/80">
          {t("map_branch", { name: zone.branch })}
        </p>
      )}
      {feeText && (
        <p
          data-testid="delivery-fee"
          className={
            quote?.status === "beyond" && quote.mode === "reject"
              ? "text-xs text-ojo-ember"
              : "text-xs text-ojo-cream/80"
          }
        >
          {feeText}
        </p>
      )}
      {geo === "denied" && (
        <p className="text-xs text-ojo-ember">{t("map_geo_denied")}</p>
      )}
      {geo === "unavailable" && (
        <p className="text-xs text-ojo-ember">{t("map_geo_unavailable")}</p>
      )}
      <p className="text-[11px] text-ojo-cream/70">{t("map_hint")}</p>
      <p className="text-[11px] text-ojo-cream/65">{t("map_privacy")}</p>
    </div>
  );
}
