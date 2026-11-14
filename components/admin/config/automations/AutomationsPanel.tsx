"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import AutomationCard from "@/components/admin/config/automations/AutomationCard";
import AutomationDialog, {
  type AutomationAction,
} from "@/components/admin/config/automations/AutomationDialog";
import { groupByCategory, type Automation } from "@/lib/automation-list-pure";

/**
 * Configuración → Automatizaciones (fila 2.5): las tareas de la base
 * agrupadas (legales, del negocio, de marketing y, si alguien creó una a
 * mano, las de fuera del catálogo). Cada botón abre el cuadro de
 * reautenticación fuerte; al salir bien se avisa y la página se recarga con
 * lo que quedó en pg_cron.
 */
export default function AutomationsPanel({
  rows,
  nowMs,
}: {
  rows: Automation[];
  nowMs: number;
}) {
  const t = useTranslations("admin.config.automations");
  const router = useRouter();
  const [pending, setPending] = useState<{
    row: Automation;
    action: AutomationAction;
  } | null>(null);
  const groups = groupByCategory(rows);

  if (groups.length === 0) {
    return <p className="text-sm text-ojo-cream/70">{t("empty")}</p>;
  }
  return (
    <div className="space-y-6">
      {groups.map((group) => (
        <section
          key={group.category}
          aria-labelledby={`automations-${group.category}`}
          data-testid={`automations-group-${group.category}`}
          className="card-elevated rounded-3xl p-5 md:p-6"
        >
          <h2
            id={`automations-${group.category}`}
            className="font-display text-xl text-ojo-cream"
          >
            {t(`groups.${group.category}`)}
          </h2>
          <p className="mt-1 text-xs text-ojo-cream/70">
            {t(`group_hints.${group.category}`)}
          </p>
          <ul className="mt-2 divide-y divide-ojo-line/60">
            {group.rows.map((row) => (
              <AutomationCard
                key={row.jobname}
                row={row}
                nowMs={nowMs}
                onAction={(action) => setPending({ row, action })}
              />
            ))}
          </ul>
        </section>
      ))}
      {pending && (
        <AutomationDialog
          row={pending.row}
          action={pending.action}
          onClose={() => setPending(null)}
          onDone={() => {
            toast.success(t(`done.${pending.action}`));
            router.refresh();
          }}
        />
      )}
    </div>
  );
}
