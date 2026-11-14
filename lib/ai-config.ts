import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { loadIntegrations } from "@/lib/integrations";
import { loadAppSettings } from "@/lib/settings";
import {
  AI_CHOICE_KEYS,
  AI_NOTIFY_KEY,
  AI_SETTING_KEYS,
  aiSettingsFrom,
  type AiSettingsInitial,
} from "@/lib/ai-settings-pure";
import {
  parseSpend,
  parseStops,
  STOPS_SHOWN,
  type AiStop,
  type SpendLine,
} from "@/lib/ai-spend-pure";
import type { IntegrationStatus } from "@/lib/integrations-pure";

/**
 * La lectura de Configuración → IA (B8.5, solo servidor): las claves de
 * Anthropic y de Google (sin su valor: los últimos 4 caracteres y la última
 * prueba), los topes y ajustes de `app_settings`, los seis montos del gasto y
 * los últimos frenos. Nunca lanza: lo que no se pudo leer queda `null` (el
 * gasto y los frenos) o marca `degraded` (las claves y los topes).
 */
export interface AiConfig {
  keys: { anthropic: IntegrationStatus | null; google: IntegrationStatus | null };
  settings: AiSettingsInitial;
  spend: SpendLine[] | null;
  stops: AiStop[] | null;
  degraded: boolean;
}

/** Todo lo de la pestaña en paralelo; nunca lanza. */
export async function loadAiConfig(): Promise<AiConfig> {
  const [integrations, settings, supabase] = await Promise.all([
    loadIntegrations(),
    loadAppSettings("configuracion.ia", [
      ...AI_SETTING_KEYS,
      ...AI_CHOICE_KEYS,
      AI_NOTIFY_KEY,
    ]),
    createClient(),
  ]);
  const [budget, stops] = await Promise.all([
    supabase.rpc("ai_budget_status"),
    supabase.rpc("ai_recent_stops", { p_limit: STOPS_SHOWN }),
  ]);
  if (budget.error) logError("configuracion.ia.gasto", budget.error);
  if (stops.error) logError("configuracion.ia.frenos", stops.error);
  const statusOf = (provider: string) =>
    integrations.statuses.find((s) => s.provider === provider) ?? null;
  return {
    keys: { anthropic: statusOf("anthropic"), google: statusOf("google") },
    settings: aiSettingsFrom(settings.values),
    spend: budget.error ? null : parseSpend(budget.data),
    stops: stops.error ? null : parseStops(stops.data),
    degraded: integrations.degraded || settings.degraded,
  };
}
