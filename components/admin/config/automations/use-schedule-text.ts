"use client";

import { useLocale, useTranslations } from "next-intl";
import {
  clockLabel,
  cronToQuito,
  everyMinutes,
  nextRun,
  relativeDay,
  WEEKDAY_KEYS,
  type ScheduleKind,
} from "@/lib/automations-pure";
import type { Automation } from "@/lib/automation-list-pure";
import { formatDayKey, formatTime, toEcuadorDateKey } from "@/lib/utils";

/**
 * Los textos de una tarea en Configuración → Automatizaciones (fila 2.5): su
 * nombre y qué hace (los de `messages`; si una tarea no los tiene, los de la
 * base), cuándo corre en hora de Quito y cuándo es la próxima vez.
 */
export function useScheduleText() {
  const t = useTranslations("admin.config.automations");
  const locale = useLocale();

  /** El nombre de la tarea en el idioma de la pantalla. */
  function title(row: Automation): string {
    const key = `jobs.${row.jobname}.title`;
    return t.has(key) ? t(key) : row.title;
  }

  /** Qué hace la tarea, o null si no hay texto. */
  function description(row: Automation): string | null {
    const key = `jobs.${row.jobname}.description`;
    return t.has(key) ? t(key) : row.description;
  }

  /** «Todos los días a las 04:15», «Los lunes a las 06:00»… o el cron tal cual (UTC). */
  function when(kind: ScheduleKind, cron: string | null): string {
    const raw = t("when.raw", { cron: cron ?? "—" });
    if (kind === "fixed") {
      const every = everyMinutes(cron);
      return every ? t("when.every", { minutes: every }) : raw;
    }
    const q = cronToQuito(kind, cron);
    if (!q) return raw;
    const time = clockLabel(q);
    if (q.kind === "daily") return t("when.daily", { time });
    if (q.kind === "weekly") {
      return t("when.weekly", { weekday: WEEKDAY_KEYS[q.weekday ?? 0], time });
    }
    return t("when.monthly", { day: q.day ?? 1, time });
  }

  /** «Próxima: mañana a las 04:15», o null si no se sabe. */
  function next(kind: ScheduleKind, cron: string | null, now: Date): string | null {
    const at = nextRun(kind, cron, now);
    if (!at) return null;
    const time = formatTime(at.toISOString(), locale);
    const day = relativeDay(at, now);
    if (day === "later") {
      return t("next.later", { date: formatDayKey(toEcuadorDateKey(at), locale), time });
    }
    return t(day === "today" ? "next.today" : "next.tomorrow", { time });
  }

  return { title, description, when, next };
}
