"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { defaultCloseYear, type AccountingOverview } from "@/lib/accounting-pure";
import { closeYear } from "@/lib/services/accounting";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, CARD, FIELD, LABEL } from "@/components/admin/accounting/ui";

/**
 * El cierre del ejercicio (G16b): con enero a noviembre cerrados y diciembre
 * abierto y sin borradores, un borrador al 31 de diciembre lleva las cuentas
 * de resultados al resultado del ejercicio. Se aprueba como cualquier asiento.
 * D102 (F-281): si después se aprueba algo más de diciembre, armarlo otra vez
 * deja un complemento solo con lo que faltaba, y diciembre no cierra hasta
 * que el cierre esté completo (y, si toca, las utilidades aprobadas); al
 * cerrarlo, los cierres reciben los últimos números del año. Los mensajes
 * los trae la base y `useRpcRunner` los muestra tal cual.
 */
export default function CloseYearPanel({ data }: { data: AccountingOverview }) {
  const t = useTranslations("admin.accounting.periods");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const thisYear = Number(data.today.slice(0, 4));
  // Lote 4 (p3): el año que propone cabe en el campo (min = inicio de los libros).
  const [year, setYear] = useState(
    String(defaultCloseYear(data.today, data.settings.start_date))
  );
  const [entity, setEntity] = useState(data.entities[0]?.id ?? "");
  if (!data.can_close || !data.settings.start_date) return null;
  const firstYear = Number(data.settings.start_date.slice(0, 4));

  async function submit() {
    const r = (await run(
      closeYear({ year: Number(year), legal_entity_id: entity || null }),
      t("year_closed")
    )) as { id?: string } | null;
    if (r?.id) router.push(`/admin/contabilidad/asientos?asiento=${r.id}`);
  }

  return (
    <section className={`${CARD} space-y-3`} data-testid="accounting-close-year">
      <h2 className="font-display text-xl text-ojo-cream">{t("close_year_title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("close_year_hint")}</p>
      <div className="flex flex-wrap items-end gap-3">
        <label className={LABEL}>
          {t("year")}
          <input
            type="number"
            value={year}
            min={firstYear}
            max={thisYear}
            onChange={(e) => setYear(e.target.value)}
            className={`${FIELD} w-32`}
          />
        </label>
        {data.entities.length > 1 && (
          <label className={LABEL}>
            {t("entity")}
            <select
              value={entity}
              onChange={(e) => setEntity(e.target.value)}
              className={FIELD}
            >
              {data.entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.legal_name}
                </option>
              ))}
            </select>
          </label>
        )}
        <button
          type="button"
          disabled={busy}
          onClick={() => void submit()}
          className={BUTTON}
        >
          {t("close_year")}
        </button>
      </div>
    </section>
  );
}
