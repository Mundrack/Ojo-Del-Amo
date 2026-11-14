"use client";

import { useEffect, useRef, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { localeTag } from "@/i18n/config";
import { loadOrderSounds, trackOrders } from "@/lib/services/orders";
import {
  DEFAULT_ORDER_SOUNDS,
  soundEventFor,
  type OrderSounds,
  type SoundEvent,
} from "@/lib/order-sounds-pure";
import { playTone, soundOn, speak, vibrate } from "@/lib/order-sounds";
import {
  browserNotify,
  getNotifBaseline,
  isFinalStatus,
  kitchenStatusKey,
  setNotifBaseline,
  type TrackedOrder,
} from "@/lib/order-tracking";

/** Cada cuánto se vuelve a consultar el pedido. */
const POLL_MS = 10_000;
const STATUS_TOAST_MS = 8000;

export type TrackState = "loading" | "ok" | "not_found" | "error";

type Translator = ReturnType<typeof useTranslations>;

/** Lo que el aviso necesita además del pedido: textos, idioma y sonidos. */
interface Announcer {
  t: Translator;
  brand: string;
  lang: string;
  sounds: OrderSounds;
}

/**
 * 6.7: con «Activar sonido» en este teléfono, el tono del estado, la voz que
 * lo dice (si el dueño no la apagó) y la vibración.
 */
function ring(event: SoundEvent | null, text: string, a: Announcer) {
  if (!event || !soundOn()) return;
  playTone(a.sounds.tones[event]);
  if (a.sounds.voice) speak(text, a.lang);
  vibrate();
}

/**
 * Avisa (toast y, si hay permiso, notificación del navegador; con sonido, el
 * tono y la voz) si el estado o el pago cambiaron desde la última vez que
 * este dispositivo vio el pedido.
 */
function announceChange(found: TrackedOrder, a: Announcer) {
  const { t, brand } = a;
  const baseline = getNotifBaseline()[found.id];
  const pay = found.payment_status ?? "pendiente";
  if (baseline) {
    if (baseline.s !== found.status) {
      const key = kitchenStatusKey(found.status, found.order_type, found.not_picked_up);
      const label = t(`status.${key}`);
      toast.success(t("status_changed", { label }), { duration: STATUS_TOAST_MS });
      browserNotify(brand, t("notif_status", { label }));
      ring(soundEventFor(key), t("notif_status", { label }), a);
    } else if (baseline.p !== pay && pay === "pagada") {
      toast.success(t("payment_confirmed"), { duration: STATUS_TOAST_MS });
      browserNotify(brand, t("notif_payment"));
      ring("paid", t("notif_payment"), a);
    }
  }
  setNotifBaseline(found.id, found.status, pay);
}

/**
 * Seguimiento de un pedido en vivo (H31b): consulta `track_orders_v2` cada
 * 10 s mientras haya algo que esperar. Deja de consultar con el pedido
 * cerrado, con un id que no existe o con un fallo antes de cargarlo
 * (validacion-entradas-10: sin reintentos infinitos; `retry` vuelve a
 * empezar). Un fallo nunca se muestra como «no existe» y, si el pedido ya se
 * había cargado, se conserva (regla C11).
 */
export function useTrackedOrder(orderId: string) {
  const t = useTranslations("tracking");
  const brand = useTranslations("common")("brand");
  const lang = localeTag(useLocale());
  const [order, setOrder] = useState<TrackedOrder | null>(null);
  const [state, setState] = useState<TrackState>("loading");
  const [attempt, setAttempt] = useState(0);
  // El idioma puede cambiar mientras se consulta: se avisa con el traductor más reciente.
  const latest = useRef({ t, brand, lang });
  useEffect(() => {
    latest.current = { t, brand, lang };
  });
  // 6.7: los tonos del dueño; mientras llegan (o si fallan), los de fábrica.
  const sounds = useRef<OrderSounds>(DEFAULT_ORDER_SOUNDS);
  useEffect(() => {
    let alive = true;
    void loadOrderSounds().then((s) => {
      if (alive) sounds.current = s;
    });
    return () => {
      alive = false;
    };
  }, []);

  useEffect(() => {
    let alive = true;
    let loaded = false;
    const timer = window.setInterval(() => void tick(), POLL_MS);
    const stop = () => window.clearInterval(timer);

    async function tick() {
      const result = await trackOrders([orderId]);
      if (!alive) return;
      if (!result.ok) {
        if (!loaded) {
          setState("error");
          stop();
        }
        return;
      }
      const found = result.orders.find((o) => o.id === orderId) ?? null;
      if (!found) {
        setState("not_found");
        stop();
        return;
      }
      announceChange(found, { ...latest.current, sounds: sounds.current });
      loaded = true;
      setOrder(found);
      setState("ok");
      if (isFinalStatus(found.status)) stop();
    }

    void tick();
    return () => {
      alive = false;
      stop();
    };
  }, [orderId, attempt]);

  function retry() {
    setState("loading");
    setAttempt((n) => n + 1);
  }

  return { order, state, retry };
}
