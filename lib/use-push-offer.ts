"use client";

import { useEffect, useState } from "react";
import { pushSupport } from "@/lib/push-pure";
import { pushEnvironment, pushRemembered } from "@/lib/push";
import { loadPushConfig } from "@/lib/services/push";

/** Lo que el seguimiento ofrece de los avisos con el teléfono bloqueado. */
export interface PushOffer {
  publicKey: string | null;
  support: ReturnType<typeof pushSupport>;
  subscribed: boolean;
}

/**
 * 6.9: si el seguimiento ofrece avisos con el teléfono bloqueado: el negocio
 * los manda, este navegador puede (o, en iPhone, tiene que abrir la web desde
 * la pantalla de inicio) y si este pedido ya avisa aquí. Mientras no se sepa,
 * o con el negocio apagado, null: quedan los avisos con la página abierta.
 */
export function usePushOffer(orderId: string, active: boolean) {
  const [offer, setOffer] = useState<PushOffer | null>(null);
  useEffect(() => {
    if (!active) return;
    let alive = true;
    void loadPushConfig().then((config) => {
      if (!alive || !config.enabled) return;
      setOffer({
        publicKey: config.publicKey,
        support: pushSupport(pushEnvironment()),
        subscribed: pushRemembered(orderId),
      });
    });
    return () => {
      alive = false;
    };
  }, [orderId, active]);
  const markSubscribed = () => setOffer((o) => (o ? { ...o, subscribed: true } : o));
  return { offer, markSubscribed };
}
