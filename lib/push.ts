/**
 * 6.9: suscribir este teléfono a los avisos de un pedido (Web Push), en el
 * navegador. Registra el service worker (`/sw.js`), pide la suscripción al
 * servicio de push del navegador con la clave pública del servidor y la
 * guarda en la base con los textos en su idioma. Recuerda qué pedidos ya
 * avisan aquí. Todo falla en silencio: sin push, quedan los avisos con la
 * página abierta.
 */
import {
  base64UrlToBytes,
  subscriptionFields,
  type PushEnvironment,
  type PushTexts,
} from "@/lib/push-pure";
import { savePushSubscription } from "@/lib/services/push";

const KEY = "ojo_push_orders";
const MAX = 20;
const SERVICE_WORKER = "/sw.js";

/** Lo que este navegador sabe hacer (para `pushSupport`). */
export function pushEnvironment(): PushEnvironment {
  const nav = navigator as Navigator & { standalone?: boolean };
  const ios =
    /iPhone|iPad|iPod/.test(nav.userAgent) ||
    (nav.userAgent.includes("Macintosh") && nav.maxTouchPoints > 1);
  return {
    serviceWorker: "serviceWorker" in nav,
    pushManager: "PushManager" in window,
    notification: "Notification" in window,
    ios,
    standalone:
      window.matchMedia("(display-mode: standalone)").matches || nav.standalone === true,
  };
}

function remembered(): string[] {
  try {
    const value: unknown = JSON.parse(window.localStorage.getItem(KEY) ?? "[]");
    return Array.isArray(value)
      ? value.filter((v): v is string => typeof v === "string")
      : [];
  } catch {
    return [];
  }
}

/** ¿Este pedido ya avisa a este teléfono con la pantalla bloqueada? */
export function pushRemembered(orderId: string): boolean {
  return remembered().includes(orderId);
}

/**
 * Suscribe el teléfono a los avisos de un pedido. Devuelve el resultado de la
 * base (con su mensaje) o el de este navegador si no se pudo suscribir.
 */
export async function subscribeOrder(
  orderId: string,
  publicKey: string,
  texts: PushTexts
): Promise<{ ok: boolean; message?: string }> {
  try {
    const registration = await navigator.serviceWorker.register(SERVICE_WORKER);
    await navigator.serviceWorker.ready;
    const subscription =
      (await registration.pushManager.getSubscription()) ??
      (await registration.pushManager.subscribe({
        userVisibleOnly: true,
        applicationServerKey: base64UrlToBytes(publicKey),
      }));
    const fields = subscriptionFields(subscription.toJSON());
    if (!fields) return { ok: false };
    const { result, error } = await savePushSubscription({
      order_id: orderId,
      ...fields,
      texts,
    });
    if (error || !result?.ok)
      return { ok: false, message: result?.ok ? undefined : result?.message };
    try {
      const list = [orderId, ...remembered().filter((id) => id !== orderId)];
      window.localStorage.setItem(KEY, JSON.stringify(list.slice(0, MAX)));
    } catch {
      /* sin almacenamiento: solo se vuelve a ofrecer */
    }
    return { ok: true };
  } catch {
    return { ok: false };
  }
}
