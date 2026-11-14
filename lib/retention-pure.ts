import { clockLabel, cronToQuito } from "@/lib/automations-pure";
import { BILLING_RETENTION_YEARS } from "@/lib/legal";

/**
 * Claves de `app_settings` que edita Configuración → Datos y retención (H07).
 * Módulo puro: lo leen la página (servidor) y el formulario (cliente). Antes
 * vivía dentro del formulario `"use client"` y el servidor recibía una
 * referencia de cliente en vez del arreglo («RETENTION_KEYS is not
 * iterable» en producción); por eso lo compartido va en módulos puros.
 */
export const RETENTION_KEYS = [
  "contact_retention_days",
  "billing_retention_years",
  "abandoned_new_days",
  "abandoned_other_days",
  // 6.4 (B6.1): horas para subir la captura de la transferencia (las aplica
  // la tarea unpaid-expiry, como los días de los pedidos abandonados).
  "receipt_deadline_hours_order",
  "receipt_deadline_hours_reservation",
] as const;

export type RetentionKey = (typeof RETENTION_KEYS)[number];
export type RetentionValues = Record<RetentionKey, string>;

/**
 * Topes de cada plazo: los mismos que `validate_app_setting` (regla B12; una
 * sola fuente, C2: antes vivían copiados en el formulario). Los años de
 * facturación no bajan de 7 desde F-368 (migración `20261030130000`): la
 * factura se conserva al menos 7 años por obligación tributaria (`docs/22`
 * §2.8). `plazo-de-facturacion-minimo.test.ts` los compara con la base.
 */
export const RETENTION_LIMITS: Readonly<
  Record<RetentionKey, { min: number; max: number }>
> = {
  contact_retention_days: { min: 30, max: 3650 },
  billing_retention_years: { min: BILLING_RETENTION_YEARS, max: 20 },
  abandoned_new_days: { min: 1, max: 60 },
  abandoned_other_days: { min: 1, max: 60 },
  receipt_deadline_hours_order: { min: 1, max: 12 },
  receipt_deadline_hours_reservation: { min: 2, max: 72 },
};

/** El texto de la tarea mensual en Configuración → Datos, con su día y su hora de hoy. */
export type RetentionJobText =
  | { key: "job_active"; values: { day: number; time: string } }
  | { key: "job_active_raw"; values: { cron: string } };

/**
 * F-346 (a): el horario de `retention-monthly` como lo dice la tarjeta de
 * Configuración → Datos, leído de pg_cron (`get_retention_status` → `job.schedule`,
 * en UTC) y pasado a la hora de Quito, en vez de un «día 1 a las 03:00» fijo:
 * el dueño lo cambia en Automatizaciones (tipo `monthly`). Un horario que no
 * tiene la forma mensual se muestra tal cual (en UTC).
 */
export function retentionJobText(schedule: string | null): RetentionJobText {
  const quito = cronToQuito("monthly", schedule);
  if (!quito || quito.day === undefined) {
    return { key: "job_active_raw", values: { cron: schedule ?? "" } };
  }
  return { key: "job_active", values: { day: quito.day, time: clockLabel(quito) } };
}

/** Los estados de un pedido cerrado. */
const CLOSED_ORDER_STATUSES = ["entregado", "cancelada"] as const;

/**
 * D63: el filtro de PostgREST (`.or`) que, junto con `anonymized_at is null`
 * y `created_at` antes del corte, cuenta los pedidos con el contacto vencido
 * que retira «Aplicar ahora»: cerrados o no, salvo la cuenta de una reserva
 * abierta cuya fecha todavía no pasó el corte (la fecha de venta de
 * `order_sale_at`). «Aplicar ahora» anula antes los abandonados sin cobrar
 * (el paso 0) y les retira el contacto en la misma corrida; la cuenta no
 * descuenta los pocos que esa anulación deje para otra tanda (por ejemplo,
 * con «Pedidos sin pagar vencidos» pausada): esos esperan, con su contacto,
 * a que se anulen. `conservacion-diaria.test.ts` lo cuida.
 */
export function expiredContactOr(cutoffIso: string): string {
  return `status.in.(${CLOSED_ORDER_STATUSES.join(",")}),order_type.neq.reserva,reservation_at.lt."${cutoffIso}"`;
}

/** Un comprobante en la cola de borrado (Datos personales, docs/02 · Conservación). */
export interface QueuedReceipt {
  id: number;
  path: string;
  reason: string;
  requested_at: string;
}

/**
 * 8.2: lo que la conservación anonimizó en RRHH en una corrida
 * (`retention_runs.hr_anonymized`, de `hr_anonymize_expired`); `error` si
 * esa parte falló y lo demás siguió.
 */
export interface HrAnonymized {
  health?: number;
  employees?: number;
  slips?: number;
  terminations?: number;
  profit_lines?: number;
  error?: string;
}

/** Los roles, las salidas y las utilidades que quedaron sin los datos de la persona (8.2). */
export function hrRecordsAnonymized(hr: HrAnonymized): number {
  return (hr.slips ?? 0) + (hr.terminations ?? 0) + (hr.profit_lines ?? 0);
}

/** Respuesta de `anonymize_old_orders`: cuántos pedidos perdieron contacto o facturación. */
export interface RetentionRunCounts {
  contact_anonymized: number;
  billing_anonymized: number;
  receipts_queued: number;
  /** F-373: las reservas que perdieron su contacto (una base anterior no lo manda). */
  reservations_anonymized?: number;
}
