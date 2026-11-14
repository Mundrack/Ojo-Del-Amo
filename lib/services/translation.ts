import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { TranslationEngine } from "@/lib/translation-queue-pure";
import type { RpcResult } from "@/lib/types";
import { setAppSetting, type ServiceResult } from "./settings";

/**
 * La traducción en el servidor desde Configuración → Idiomas (B7.8): el
 * motor y el tope del mes los valida la base (`set_app_setting`), el
 * reintento es `translation_retry_failed` (solo el dueño) y «Traducir ahora»
 * llama a la Edge Function `translate` con la sesión del dueño, sin esperar a
 * la tarea de cada 5 minutos. Quien llama muestra el `message` del servidor
 * con `failureMessage`.
 */
/** Enciende (`ai`) o apaga (`browser_free`) la traducción en el servidor. */
export const setTranslationEngine = (engine: TranslationEngine): Promise<ServiceResult> =>
  setAppSetting("translation_engine", engine);

/** El tope del mes de la traducción con IA (USD, de 0 a 0,50). */
export const setTranslationCap = (usd: number): Promise<ServiceResult> =>
  setAppSetting("ai_translation_monthly_cap_usd", usd);

/** Lo que vuelve de «Reintentar fallidos»: cuántos textos vuelven a la cola. */
export type RetryResult = RpcResult & { retried?: number };

/** Devuelve a la cola lo que falló y lo que la IA no pudo traducir (`translation_retry_failed`). */
export async function retryFailedTranslations(): Promise<{
  result: RetryResult | null;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("translation_retry_failed");
  return { result: (data as RetryResult | null) ?? null, error };
}

/** Lo que responde la Edge Function `translate` al vaciar la cola. */
export type QueueRunResult = RpcResult & {
  /** El motor está en el navegador: no hizo nada. */
  off?: boolean;
  done?: number;
  failed?: number;
  calls?: number;
};

/** Traduce ya lo que hay en la cola (Edge Function `translate`, con la sesión del dueño). */
export async function translateQueueNow(): Promise<{
  result: QueueRunResult | null;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("translate", {
    body: { action: "process_queue" },
  });
  return { result: (data as QueueRunResult | null) ?? null, error };
}
