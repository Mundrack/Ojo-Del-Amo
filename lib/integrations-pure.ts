/**
 * Configuración → Integraciones (pedido del dueño, 2026-10-12): las claves
 * de servicios externos que el dueño pega en el panel. Módulo puro: lo usan
 * la página (servidor) y las tarjetas (navegador).
 */

/** Proveedores que admite la Edge Function `integrations` (la base valida el formato). */
/** Desde H24 también las fuentes oficiales: YouTube (clave de API) y Meta (token + ID de Instagram). */
/** Desde 3b, PayPhone (token + Store ID de la tienda); desde B8.5, Google AI (Gemini). */
export type IntegrationProvider =
  "anthropic" | "email" | "youtube" | "meta" | "payphone" | "google";

/** Cómo sale el correo: el correo propio por SMTP o un dominio en Resend. */
export type EmailMode = "smtp" | "resend";

/** Lo que el panel puede ver de una clave: nunca el valor. */
export interface IntegrationStatus {
  provider: IntegrationProvider;
  last4: string;
  set_at: string;
  config: {
    mode?: EmailMode;
    sender?: string;
    host?: string;
    port?: number;
    /** H24, solo meta: la cuenta de Instagram de negocio desde la que se consulta. */
    ig_user_id?: string;
    /** 3b, solo payphone: el Store ID de la tienda en PayPhone Developer. */
    store_id?: string;
  };
  check_ok: boolean | null;
  check_note: string | null;
  checked_at: string | null;
}

/** Gmail por SSL: Supabase no deja salir por los puertos 25 ni 587. */
export const SMTP_DEFAULTS = { host: "smtp.gmail.com", port: 465 } as const;

/** Dónde se crea cada clave (se abre en otra pestaña). */
export const INTEGRATION_CONSOLES = {
  anthropic: "https://console.anthropic.com/settings/keys",
  resend: "https://resend.com/api-keys",
  smtp: "https://myaccount.google.com/apppasswords",
  youtube: "https://console.cloud.google.com/apis/credentials",
  meta: "https://developers.facebook.com/tools/explorer/",
  payphone: "https://appdeveloper.payphonetodoesposible.com/",
  // B8.5: la clave de Gemini se crea en Google AI Studio.
  google: "https://aistudio.google.com/app/apikey",
} as const;
