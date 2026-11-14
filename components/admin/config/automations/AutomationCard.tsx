"use client";

import { useLocale, useTranslations } from "next-intl";
import { CalendarClock, CheckCircle2, Clock, Loader2, XCircle } from "lucide-react";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";
import { useScheduleText } from "@/components/admin/config/automations/use-schedule-text";
import type { AutomationAction } from "@/components/admin/config/automations/AutomationDialog";
import {
  canPause,
  canReschedule,
  canResume,
  runOutcome,
  type Automation,
  type LastRun,
} from "@/lib/automation-list-pure";
import { cn, formatDate } from "@/lib/utils";

/** El ícono de la última corrida y su color de estado (tokens del tema, regla F1). */
const OUTCOME_ICON = {
  ok: { Icon: CheckCircle2, color: "text-ojo-ok" },
  failed: { Icon: XCircle, color: "text-ojo-danger" },
  running: { Icon: Loader2, color: "text-ojo-info" },
  none: { Icon: CalendarClock, color: "text-ojo-cream/65" },
} as const;

/** Cómo le fue la última vez: ✓ o ✗, cuándo y, si falló, el mensaje corto de la base. */
function LastRunLine({ run }: { run: LastRun | null }) {
  const t = useTranslations("admin.config.automations");
  const locale = useLocale();
  const outcome = runOutcome(run);
  const { Icon, color } = OUTCOME_ICON[outcome];
  const date = run?.startTime ? formatDate(run.startTime, locale) : "";
  return (
    <div className="mt-1 text-xs text-ojo-cream/70" data-testid="automation-last-run">
      <p className="flex items-center gap-1.5" data-outcome={outcome}>
        <Icon className={cn("w-4 h-4 flex-none", color)} aria-hidden />
        {t(`last.${outcome}`, { date })}
      </p>
      {outcome === "failed" && run?.message && (
        <p className="mt-0.5 pl-5 text-ojo-cream/65 line-clamp-2" title={run.message}>
          {t("detail", { message: run.message })}
        </p>
      )}
    </div>
  );
}

/** F-16b: lo que la tarea no pudo hacer (un pedido que no se canceló…), para que alguien lo vea. */
function NoticesList({ row }: { row: Automation }) {
  const t = useTranslations("admin.config.automations");
  if (row.notices.length === 0) return null;
  return (
    <ul className="mt-1 pl-5 space-y-0.5 text-xs" data-testid="automation-notices">
      <li className="text-ojo-warn">{t("notices", { count: row.noticesTotal })}</li>
      {/* El aviso entero (son 5 como máximo): dice dónde actuar y en el celular no hay tooltip. */}
      {row.notices.map((n) => (
        <li key={n.at} className="text-ojo-cream/70 break-words">
          {n.message}
        </li>
      ))}
    </ul>
  );
}

/**
 * Una tarea de Configuración → Automatizaciones (fila 2.5): qué hace, cuándo
 * corre en hora de Quito, la próxima y la última vez, si está activa y los
 * botones que la base le permite (una legal no se pausa; sri-dispatch no
 * cambia de hora). Los botones solo abren el cuadro: la base decide.
 */
export default function AutomationCard({
  row,
  nowMs,
  onAction,
}: {
  row: Automation;
  nowMs: number;
  onAction: (action: AutomationAction) => void;
}) {
  const t = useTranslations("admin.config.automations");
  const text = useScheduleText();
  const name = text.title(row);
  const description = text.description(row);
  const next = row.active
    ? text.next(row.scheduleKind, row.schedule, new Date(nowMs))
    : null;
  const status = !row.exists ? "missing" : row.active ? "active" : "paused";
  const actions: AutomationAction[] = [
    ...(canPause(row) ? (["pause"] as const) : []),
    ...(canResume(row) ? (["resume"] as const) : []),
    ...(canReschedule(row) ? (["schedule"] as const) : []),
  ];

  return (
    <li className="py-4" data-testid="automation-row" data-jobname={row.jobname}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1">
          <h3 className="text-sm font-medium text-ojo-cream">{name}</h3>
          {description && <p className="mt-1 text-xs text-ojo-cream/70">{description}</p>}
          <p className="mt-2 flex items-center gap-1.5 text-sm text-ojo-cream/85">
            <Clock className="w-4 h-4 flex-none text-ojo-gold" aria-hidden />
            <span data-testid="automation-when">
              {text.when(row.scheduleKind, row.schedule)}
            </span>
          </p>
          {next && <p className="mt-1 pl-5 text-xs text-ojo-cream/70">{next}</p>}
          <LastRunLine run={row.lastRun} />
          <NoticesList row={row} />
        </div>
        <div className="flex flex-col items-end gap-2">
          <span
            data-testid="automation-status"
            className={cn(
              "rounded-full border px-2.5 py-0.5 text-xs",
              status === "active" && "border-ojo-ok/50 text-ojo-ok",
              status === "paused" && "border-ojo-warn/50 text-ojo-warn",
              status === "missing" && "border-ojo-danger/50 text-ojo-danger"
            )}
          >
            {t(`status.${status}`)}
          </span>
          {row.category === "legal" && (
            <span className="text-xs text-ojo-cream/65">
              {row.scheduleKind === "fixed" ? t("fixed_note") : t("legal_note")}
            </span>
          )}
          {actions.length > 0 && (
            <div className="flex flex-wrap justify-end gap-2">
              {actions.map((action) => (
                <button
                  key={action}
                  type="button"
                  onClick={() => onAction(action)}
                  aria-label={t(`actions_aria.${action}`, { name })}
                  className={action === "schedule" ? GOLD : BUTTON}
                >
                  {t(`actions.${action}`)}
                </button>
              ))}
            </div>
          )}
        </div>
      </div>
    </li>
  );
}
