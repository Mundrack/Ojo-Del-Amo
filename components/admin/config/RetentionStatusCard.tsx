import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { CalendarClock, CheckCircle2, XCircle } from "lucide-react";
import {
  hrRecordsAnonymized,
  retentionJobText,
  type HrAnonymized,
} from "@/lib/retention-pure";
import { loadRetentionStatus } from "@/lib/settings";
import { formatDate } from "@/lib/utils";

interface LastRun {
  source: string;
  started_at: string;
  finished_at: string | null;
  ok: boolean | null;
  contact_anonymized: number | null;
  billing_anonymized: number | null;
  receipts_queued: number | null;
  abandoned_cancelled: number | null;
  /** F-373: las reservas sin contacto (antes de la migración 20261030135000, null). */
  reservations_anonymized: number | null;
  /** 8.2: lo de RRHH (antes de 8.2, null). */
  hr_anonymized: HrAnonymized | null;
  error: string | null;
}

interface RetentionStatus {
  ok: boolean;
  last_run: LastRun | null;
  queued_receipts: number;
  job: { schedule: string; active: boolean } | null;
}

/**
 * Configuración → Datos (H08): la última corrida de la conservación (job o
 * botón), los comprobantes que esperan borrado y si el job mensual existe,
 * con su día y su hora de hoy (F-346: antes decía siempre «el día 1 a las
 * 03:00», aunque el horario se cambia en Automatizaciones).
 */
export default async function RetentionStatusCard() {
  const [t, locale] = await Promise.all([
    getTranslations("admin.config.data.status"),
    getLocale(),
  ]);
  const { status: raw, failed } = await loadRetentionStatus();
  const status = raw as RetentionStatus | null;
  const run = status?.last_run ?? null;
  // F-346 (a): el día y la hora de hoy de la tarea, no los de fábrica.
  const job = status?.job?.active ? retentionJobText(status.job.schedule) : null;

  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6">
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="mt-1 text-xs text-ojo-cream/70">
        {job ? t(job.key, job.values) : t("job_missing")}
      </p>
      {failed || !status?.ok ? (
        <p role="alert" className="mt-4 text-sm text-ojo-ember">
          {t("load_failed")}
        </p>
      ) : run ? (
        <div className="mt-4 flex items-start gap-3 text-sm">
          {run.ok ? (
            <CheckCircle2 className="w-5 h-5 flex-none text-ojo-ok" aria-hidden />
          ) : (
            <XCircle className="w-5 h-5 flex-none text-ojo-danger" aria-hidden />
          )}
          <div className="space-y-1 text-ojo-cream/80">
            <p>
              {t(run.ok ? "last_ok" : "last_failed", {
                date: formatDate(run.started_at, locale),
                source: t(run.source === "cron" ? "source_cron" : "source_manual"),
              })}
            </p>
            {run.ok ? (
              <>
                <p className="text-xs text-ojo-cream/70">
                  {t("counts", {
                    contact: run.contact_anonymized ?? 0,
                    reservations: run.reservations_anonymized ?? 0,
                    billing: run.billing_anonymized ?? 0,
                    receipts: run.receipts_queued ?? 0,
                    cancelled: run.abandoned_cancelled ?? 0,
                  })}
                </p>
                {run.hr_anonymized && (
                  <p className="text-xs text-ojo-cream/70">
                    {run.hr_anonymized.error
                      ? t("hr_failed", { error: run.hr_anonymized.error })
                      : t("hr_counts", {
                          employees: run.hr_anonymized.employees ?? 0,
                          health: run.hr_anonymized.health ?? 0,
                          records: hrRecordsAnonymized(run.hr_anonymized),
                        })}
                  </p>
                )}
              </>
            ) : (
              <p className="text-xs text-ojo-danger">{run.error}</p>
            )}
          </div>
        </div>
      ) : (
        <p className="mt-4 flex items-center gap-2 text-sm text-ojo-cream/70">
          <CalendarClock className="w-4 h-4 text-ojo-gold" aria-hidden /> {t("never")}
        </p>
      )}
      {status?.ok && (
        <p className="mt-4 text-sm text-ojo-cream/80">
          {t("queued", { count: status.queued_receipts })}{" "}
          <Link href="/admin/datos" className="text-ojo-gold hover:underline">
            {t("queued_link")}
          </Link>
        </p>
      )}
    </section>
  );
}
