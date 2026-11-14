"use client";

import Link from "next/link";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { cn, formatMoney } from "@/lib/utils";
import { createProfitSharingRun } from "@/lib/services/annual";
import type { ProfitSharingOverview } from "@/lib/annual-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

const BASE = "/admin/rrhh/anual?vista=utilidades";
/** El primer ejercicio que se puede abrir (lo valida también la base). */
const FIRST_YEAR = 2016;
const NOTE_MIN = 3;
const NOTE_MAX = 300;
const WARNING_MS = 10_000;

/**
 * Las utilidades por RUC y ejercicio (G13, CT arts. 97-105). RRHH abre las
 * de un ejercicio con la utilidad líquida que da el contador y de dónde
 * sale; la base reparte el 10 % por días y el 5 % por cargas y calcula la
 * compensación del salario digno.
 */
export default function ProfitSharingRunsList({
  data,
  selected,
  thisYear,
}: {
  data: ProfitSharingOverview;
  selected: string | null;
  /** El año en curso en Ecuador: el último que se puede abrir (como simulación). */
  thisYear: number;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  // El RUC elegido: «sin contabilidad» va junto a «RUC» y no dentro de la
  // opción, que el selector recortaba («Persona Natural (sin c»).
  const [entityId, setEntityId] = useState(data.legal_entities[0]?.id ?? "");
  const entity = data.legal_entities.find((le) => le.id === entityId);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="profit-runs"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("ps_title")}</h2>
      {data.can_review && data.legal_entities.length > 0 && (
        <form
          className="grid gap-3 sm:grid-cols-2 sm:items-end xl:grid-cols-[2fr_1fr_1fr_2fr_auto]"
          onSubmit={(ev) => {
            ev.preventDefault();
            const d = new FormData(ev.currentTarget);
            void run(
              createProfitSharingRun({
                legal_entity_id: String(d.get("legal_entity_id") ?? ""),
                fiscal_year: String(d.get("fiscal_year") ?? ""),
                profit_base: String(d.get("profit_base") ?? ""),
                profit_source_note: String(d.get("profit_source_note") ?? ""),
              }),
              t("ps_created")
            ).then((r) => {
              const res = r as { id?: string; warnings?: string[] } | null;
              (res?.warnings ?? []).forEach((w) =>
                toast.warning(w, { duration: WARNING_MS })
              );
              if (res?.id) router.push(`${BASE}&corrida=${res.id}`);
            });
          }}
        >
          <label className="text-xs text-ojo-cream/70">
            {t("ps_entity")}
            {entity && !entity.keeps_books && ` · ${t("ps_no_books")}`}
            <select
              name="legal_entity_id"
              required
              value={entityId}
              onChange={(ev) => setEntityId(ev.target.value)}
              className={FIELD}
            >
              {data.legal_entities.map((le) => (
                <option key={le.id} value={le.id}>
                  {le.legal_name}
                </option>
              ))}
            </select>
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("ps_year")}
            <input
              name="fiscal_year"
              type="number"
              required
              min={FIRST_YEAR}
              max={thisYear}
              defaultValue={thisYear - 1}
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("ps_base")}
            <input
              name="profit_base"
              type="number"
              required
              min="0"
              step="0.01"
              className={FIELD}
            />
          </label>
          <label className="text-xs text-ojo-cream/70">
            {t("ps_source")}
            <input
              name="profit_source_note"
              required
              minLength={NOTE_MIN}
              maxLength={NOTE_MAX}
              placeholder={t("ps_source_placeholder")}
              className={FIELD}
            />
          </label>
          <button
            type="submit"
            disabled={busy}
            className="h-10 px-5 rounded-full bg-ojo-gold text-ojo-black text-sm font-medium disabled:opacity-50"
          >
            {t("ps_create")}
          </button>
        </form>
      )}
      {data.runs.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("ps_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.runs.map((r) => (
            <li key={r.id}>
              <Link
                href={`${BASE}&corrida=${r.id}`}
                aria-current={selected === r.id ? "page" : undefined}
                className={cn(
                  "flex flex-wrap items-center gap-x-4 gap-y-1 py-3",
                  selected === r.id
                    ? "text-ojo-gold"
                    : "text-ojo-cream/85 hover:text-ojo-cream"
                )}
              >
                <span className="flex-1">
                  {r.legal_name} · {r.fiscal_year}
                </span>
                <span className="text-xs rounded-full border border-ojo-line px-2 py-0.5">
                  {t(`status.${r.status}`)}
                  {r.fiscal_year >= thisYear && ` · ${t("ps_simulation_badge")}`}
                </span>
                <span className="text-xs text-ojo-cream/70 tabular-nums">
                  {t("ps_participation")}{" "}
                  {formatMoney(Number(r.participation_total), locale)}
                  {Number(r.dignified_total) > 0 &&
                    ` · ${t("ps_dignified")} ${formatMoney(Number(r.dignified_total), locale)}`}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
