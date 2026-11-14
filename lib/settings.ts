import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded } from "@/lib/query-result";
import { parseModuleSwitches, type ModuleSwitches } from "@/lib/modules-pure";
import { parseHolidayHours, type HolidayHoursList } from "@/lib/holiday-hours-pure";
import {
  parseQueueStatus,
  type TranslationEngine,
  type TranslationQueueStatus,
} from "@/lib/translation-queue-pure";
import type { Database, Json } from "@/lib/database.types";

/**
 * Lecturas de Configuración (H31b, solo servidor): las páginas ya no llaman a
 * Supabase. Todas las tablas son del admin por RLS. Ninguna lanza: anotan el
 * error con el ámbito de la pantalla y devuelven `degraded: true`, para que la
 * página avise en vez de mostrar valores por defecto como si fueran reales
 * (regla C11).
 */
type Tables = Database["public"]["Tables"];

export interface SettingsRead {
  /** Las filas tal cual, para quien las interpreta en bloque (`loyaltySettingsFrom`). */
  rows: { key: string; value: Json }[];
  values: Partial<Record<string, Json>>;
  degraded: boolean;
}

/** Valores de `app_settings` por clave (las que falten no vienen). */
export async function loadAppSettings(
  scope: string,
  keys: readonly string[]
): Promise<SettingsRead> {
  const supabase = await createClient();
  const res = await supabase
    .from("app_settings")
    .select("key, value")
    .in("key", [...keys]);
  const { rows, degraded } = rowsOrDegraded(scope, res);
  return {
    rows,
    values: Object.fromEntries(rows.map((r) => [r.key, r.value])),
    degraded,
  };
}

/** Interruptores de los módulos (`get_module_switches`); si falla, todo apagado. */
export async function loadModuleSwitches(
  scope: string
): Promise<{ switches: ModuleSwitches; degraded: boolean }> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("get_module_switches");
  if (error) logError(scope, error);
  const payload = data as { ok?: boolean; data?: unknown } | null;
  return {
    switches: parseModuleSwitches(payload?.data),
    degraded: !!error || !payload?.ok,
  };
}

export interface BusinessConfig {
  profile: Tables["business_profile"]["Row"] | null;
  hours: Pick<
    Tables["business_hours"]["Row"],
    "weekday" | "opens_at" | "closes_at" | "closed"
  >[];
  degraded: boolean;
}

/** Configuración → Negocio: la ficha y su horario. */
export async function loadBusinessConfig(): Promise<BusinessConfig> {
  const supabase = await createClient();
  const [profileRes, hoursRes] = await Promise.all([
    supabase.from("business_profile").select("*").maybeSingle(),
    supabase
      .from("business_hours")
      .select("weekday, opens_at, closes_at, closed")
      .order("weekday"),
  ]);
  if (profileRes.error) logError("configuracion.negocio", profileRes.error);
  const hours = rowsOrDegraded("configuracion.horario", hoursRes);
  return {
    profile: profileRes.data,
    hours: hours.rows,
    degraded: !!profileRes.error || hours.degraded,
  };
}

/**
 * Configuración → Negocio (D125): los feriados de los próximos 12 meses con
 * la decisión de cada uno (`holiday_hours_list`, solo el admin). Null si no
 * se pudo leer: la página avisa con `LoadErrorAlert` en vez de mostrar la
 * lista vacía (regla C11).
 */
export async function loadHolidayHours(): Promise<HolidayHoursList | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("holiday_hours_list");
  if (error) logError("configuracion.feriados", error);
  return error ? null : parseHolidayHours(data);
}

export type PaymentSettingsRow = Pick<
  Tables["payment_settings"]["Row"],
  | "bank"
  | "account_type"
  | "account_number"
  | "holder_name"
  | "holder_id"
  | "email"
  | "show_holder_id"
  | "card_on_site"
  | "cash_on_pickup"
  | "cash_on_delivery"
>;

/**
 * Configuración → Pagos: los datos para transferir y, desde 1.7, las formas
 * de pago que la web ofrece (una sola fila, id 1).
 */
export async function loadPaymentSettings(): Promise<{
  settings: PaymentSettingsRow | null;
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("payment_settings")
    .select(
      "bank, account_type, account_number, holder_name, holder_id, email, show_holder_id, card_on_site, cash_on_pickup, cash_on_delivery"
    )
    .eq("id", 1)
    .maybeSingle();
  if (error) logError("configuracion.pagos", error);
  return { settings: data, degraded: !!error };
}

/** Configuración → Datos: la última corrida de la conservación (`get_retention_status`). */
export async function loadRetentionStatus(): Promise<{
  status: unknown;
  failed: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("get_retention_status");
  if (error) logError("configuracion.retencion", error);
  return { status: data ?? null, failed: !!error };
}

/** Configuración → Avisos (6.9): el estado de los avisos con el teléfono bloqueado (`get_push_status`). */
export async function loadPushStatus(): Promise<{ status: unknown; failed: boolean }> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("get_push_status");
  if (error) logError("configuracion.avisos.push", error);
  return { status: data ?? null, failed: !!error };
}

const TRANSLATABLE_COLUMNS =
  "id, name, description, combo_description, availability_note, translations, translations_auto";

export type TranslatableMenuRow = Pick<
  Tables["menu_items"]["Row"],
  | "id"
  | "name"
  | "description"
  | "combo_description"
  | "availability_note"
  | "translations"
  | "translations_auto"
>;

/** B7.8: quién traduce la carta (`translation_engine`); sin fila o si falla, el navegador. */
export async function loadTranslationEngine(): Promise<TranslationEngine> {
  const { values } = await loadAppSettings("panel.traduccion", ["translation_engine"]);
  return values.translation_engine === "ai" ? "ai" : "browser_free";
}

/** B7.8: cómo va la traducción en el servidor (`translation_queue_status`, solo el dueño). */
export async function loadTranslationQueue(): Promise<{
  status: TranslationQueueStatus | null;
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("translation_queue_status");
  if (error) logError("configuracion.idiomas", error);
  const status = parseQueueStatus(data);
  return { status, degraded: !!error || !status };
}

/** Configuración → Idiomas: los textos traducibles de cada plato, en el orden de la carta. */
export async function loadTranslatableMenu(): Promise<{
  rows: TranslatableMenuRow[];
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("menu_items")
    .select(TRANSLATABLE_COLUMNS)
    .is("archived_at", null)
    .order("sort_order");
  if (error) logError("configuracion.idiomas", error);
  return { rows: data ?? [], degraded: !!error };
}
