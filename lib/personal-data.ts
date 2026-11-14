import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { BILLING_RETENTION_YEARS, CONTACT_RETENTION_DAYS } from "@/lib/legal";
import { expiredContactOr, type QueuedReceipt } from "@/lib/retention-pure";
import { DAY_MS } from "@/lib/time-pure";

/**
 * Lectura de Datos personales (H31b, solo servidor): la cola de comprobantes
 * por borrar, los pedidos que ya pasaron el plazo de contacto y el estado del
 * consentimiento. Antes un fallo se veía como «0 / 0»; ahora `degraded` lo
 * avisa (regla C11).
 */
/** Tope de comprobantes que se listan de una vez. */
const QUEUE_LIMIT = 500;

export interface DataOverview {
  queue: QueuedReceipt[];
  /**
   * Pedidos que ya pasaron el plazo de contacto y siguen con datos, cerrados
   * o no (D63; la cuenta de una reserva abierta, también desde su fecha): lo
   * que retira «Aplicar ahora» (`expiredContactOr`, que dice qué no descuenta).
   */
  eligibleContact: number;
  contactDays: number;
  billingYears: number;
  accounts: { total: number; consented: number };
  guests: { total: number; consented: number };
  degraded: boolean;
}

/** Cola de comprobantes, pedidos vencidos y consentimientos para Datos personales; nunca lanza. */
export async function loadDataOverview(): Promise<DataOverview> {
  const supabase = await createClient();
  // Plazos vigentes desde app_settings (H07); las constantes son el respaldo.
  const settings = await supabase
    .from("app_settings")
    .select("key, value")
    .in("key", ["contact_retention_days", "billing_retention_years"]);
  const settingInt = (key: string, fallback: number) => {
    const v = Number(settings.data?.find((s) => s.key === key)?.value);
    return Number.isInteger(v) && v > 0 ? v : fallback;
  };
  const contactDays = settingInt("contact_retention_days", CONTACT_RETENTION_DAYS);
  const billingYears = settingInt("billing_retention_years", BILLING_RETENTION_YEARS);
  const contactCutoff = new Date(Date.now() - contactDays * DAY_MS).toISOString();
  const count = { count: "exact", head: true } as const;

  const [queue, eligible, profiles, consented, guests, guestsConsented] =
    await Promise.all([
      supabase
        .from("receipt_cleanup_queue")
        .select("id, path, reason, requested_at")
        .is("processed_at", null)
        .order("requested_at", { ascending: true })
        .limit(QUEUE_LIMIT),
      supabase
        .from("orders")
        .select("id", count)
        .is("anonymized_at", null)
        .lt("created_at", contactCutoff)
        .or(expiredContactOr(contactCutoff)),
      supabase.from("profiles").select("id", count),
      supabase.from("profiles").select("id", count).not("consent_at", "is", null),
      // Invitados: sin cuenta y sin admin que lo registrara (H11a: los pedidos
      // del panel tienen customer_id null y created_by = admin, y no cuentan).
      supabase
        .from("orders")
        .select("id", count)
        .is("customer_id", null)
        .is("created_by", null),
      supabase
        .from("orders")
        .select("id", count)
        .is("customer_id", null)
        .is("created_by", null)
        .not("consent_at", "is", null),
    ]);

  const failures = [
    settings,
    queue,
    eligible,
    profiles,
    consented,
    guests,
    guestsConsented,
  ]
    .map((r) => r.error)
    .filter(Boolean);
  for (const error of failures) logError("datos", error);

  return {
    queue: (queue.data ?? []) as QueuedReceipt[],
    eligibleContact: eligible.count ?? 0,
    contactDays,
    billingYears,
    accounts: { total: profiles.count ?? 0, consented: consented.count ?? 0 },
    guests: { total: guests.count ?? 0, consented: guestsConsented.count ?? 0 },
    degraded: failures.length > 0,
  };
}
