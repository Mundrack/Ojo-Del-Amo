"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";
import ScheduleFields from "@/components/admin/config/automations/ScheduleFields";
import { useScheduleText } from "@/components/admin/config/automations/use-schedule-text";
import {
  cronToQuito,
  defaultSchedule,
  quitoToCron,
  type QuitoSchedule,
} from "@/lib/automations-pure";
import type { Automation } from "@/lib/automation-list-pure";
import { changeAutomation, type AutomationChange } from "@/lib/services/automations";

/** Lo que el dueño pide hacer con una tarea. */
export type AutomationAction = AutomationChange["action"];

/**
 * Pausar, reanudar o cambiar la hora de una tarea (fila 2.5): el cuadro de
 * reautenticación fuerte con, si es la hora, el editor en hora de Quito. El
 * pedido lleva el cron en UTC que arma `quitoToCron`; la base decide si se
 * puede (`set_automation`) y su `message` se muestra tal cual.
 */
export default function AutomationDialog({
  row,
  action,
  onClose,
  onDone,
}: {
  row: Automation;
  action: AutomationAction;
  onClose: () => void;
  onDone: () => void;
}) {
  const t = useTranslations("admin.config.automations");
  const text = useScheduleText();
  const editable = row.scheduleKind === "fixed" ? null : row.scheduleKind;
  const [draft, setDraft] = useState<QuitoSchedule | null>(() =>
    action === "schedule" && editable
      ? (cronToQuito(editable, row.schedule) ?? defaultSchedule(editable))
      : null
  );
  const cron = draft ? quitoToCron(draft) : null;
  // La hora de hoy no se «cambia»: no se pide la contraseña ni el código para nada.
  const same = cron?.ok === true && cron.cron === row.schedule;
  const name = text.title(row);
  const current = text.when(row.scheduleKind, row.schedule);

  return (
    <StrongAuthDialog
      open
      onClose={onClose}
      title={t(`dialog.${action}`, { name })}
      summary={
        action === "schedule"
          ? t("dialog.schedule_summary", { current })
          : t(`dialog.${action}_summary`)
      }
      confirmLabel={t(`dialog.confirm_${action}`)}
      ready={action !== "schedule" || (cron?.ok === true && !same)}
      danger={action === "pause"}
      run={({ reason, credentials }) =>
        changeAutomation(
          {
            jobname: row.jobname,
            action,
            reason,
            ...(cron?.ok ? { schedule: cron.cron } : {}),
          },
          credentials
        )
      }
      onDone={onDone}
    >
      {draft && (
        <ScheduleFields
          value={draft}
          onChange={setDraft}
          preview={cron?.ok ? text.when(row.scheduleKind, cron.cron) : null}
          same={same}
          error={cron && !cron.ok ? t(`schedule_errors.${cron.reason}`) : null}
        />
      )}
    </StrongAuthDialog>
  );
}
