/**
 * 6.9: reglas puras de los avisos con el teléfono bloqueado en la web (sin
 * navegador). Los textos de cada evento son los mismos del aviso con la
 * página abierta («Tu pedido: <estado>» y el del pago) y viajan a la base al
 * suscribirse; el servidor los manda tal cual (`_shared/push-events.ts`).
 */
import { SOUND_EVENTS, type SoundEvent } from "@/lib/order-sounds-pure";

/** El texto de cada evento, en el idioma del teléfono. */
export type PushTexts = Record<SoundEvent, string>;

/**
 * Los textos del aviso para un pedido: el estado como lo nombra el
 * seguimiento (la reserva terminada es «completada», no «entregada») y el
 * del pago confirmado.
 */
export function pushTexts(
  orderType: string,
  labels: {
    status: (key: string) => string;
    notify: (label: string) => string;
    paid: string;
  }
): PushTexts {
  const texts = {} as PushTexts;
  for (const event of SOUND_EVENTS) {
    if (event === "paid") {
      texts.paid = labels.paid;
      continue;
    }
    const key = event === "delivered" && orderType === "reserva" ? "completed" : event;
    texts[event] = labels.notify(labels.status(key));
  }
  return texts;
}

/** Lo que el navegador sabe hacer, leído en `lib/push.ts`. */
export interface PushEnvironment {
  serviceWorker: boolean;
  pushManager: boolean;
  notification: boolean;
  /** iPhone o iPad. */
  ios: boolean;
  /** La web abierta desde la pantalla de inicio. */
  standalone: boolean;
}

/**
 * ¿Puede este navegador recibir avisos con el teléfono bloqueado? En iPhone
 * hace falta abrir la web desde la pantalla de inicio: se explica cómo.
 */
export function pushSupport(
  env: PushEnvironment
): "supported" | "ios_install" | "unsupported" {
  if (env.serviceWorker && env.pushManager && env.notification) return "supported";
  if (env.ios && !env.standalone) return "ios_install";
  return "unsupported";
}

/** La suscripción del navegador (`PushSubscription.toJSON()`) como la guarda la base, o null si le falta algo. */
export function subscriptionFields(json: {
  endpoint?: string | null;
  keys?: Record<string, string>;
}): { endpoint: string; p256dh: string; auth: string } | null {
  const endpoint = json.endpoint ?? "";
  const p256dh = json.keys?.p256dh ?? "";
  const auth = json.keys?.auth ?? "";
  return endpoint && p256dh && auth ? { endpoint, p256dh, auth } : null;
}

/** La clave pública VAPID (base64url) como bytes, para `pushManager.subscribe`. */
export function base64UrlToBytes(text: string): Uint8Array<ArrayBuffer> {
  const base = text.replace(/-/g, "+").replace(/_/g, "/");
  const raw = atob(base + "=".repeat((4 - (base.length % 4)) % 4));
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

/** El estado de los avisos para Configuración → Avisos (`get_push_status`). */
export interface PushStatus {
  /** Las claves VAPID existen. */
  keys: boolean;
  /** El negocio tiene correo de privacidad (el contacto de VAPID). */
  contact: boolean;
  /** El interruptor del dueño. */
  switched: boolean;
  /** Teléfonos que esperan un aviso ahora. */
  live: number;
}

/** El estado como lo devuelve la base, o null si no tiene la forma esperada. */
export function parsePushStatus(raw: unknown): PushStatus | null {
  const r = (raw ?? null) as Record<string, unknown> | null;
  if (!r || r.ok !== true) return null;
  const flag = (key: string) => r[key] === true;
  return {
    keys: flag("keys"),
    contact: flag("contact"),
    switched: flag("switched"),
    live: typeof r.live === "number" ? r.live : 0,
  };
}
