"use client";

import { useTranslations } from "next-intl";
import { saveComplianceEntity } from "@/lib/services/compliance";
import { LABOR_REGIONS, type ComplianceOverview } from "@/lib/compliance-pure";
import { cantonLabel } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";
import EntityTaxHistory from "@/components/admin/rrhh/filings/EntityTaxHistory";

const CANTON_MAX = 40;

/**
 * Cada RUC con lo que cambia sus fechas: el noveno dígito, el régimen
 * (RIMPE declara las retenciones cada semestre), si es contribuyente
 * especial, si lleva contabilidad (utilidades), su domicilio tributario
 * (Galápagos vence el 28; el cantón trae sus feriados locales) y la historia
 * de su régimen por ejercicio.
 */
export default function EntityDomicileList({
  overview,
}: {
  overview: ComplianceOverview;
}) {
  const t = useTranslations("admin.hr.filings.settings");
  const tf = useTranslations("admin.hr.filings");
  const { busy, run } = useRpcRunner();
  const canSave = overview.can_approve || overview.is_owner;
  // D110: los cantones con feriados cargados se eligen de una lista, por
  // región; sin ninguno cargado queda el campo de texto de siempre.
  const cantons = overview.holiday_cantons ?? [];
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="compliance-entities"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("entities_title")}</h2>
      <ul className="space-y-4">
        {overview.entities.map((e) => (
          <li key={e.id} className="rounded-2xl border border-ojo-line/50 p-4 space-y-3">
            <div>
              <p className="text-sm text-ojo-cream">{e.legal_name}</p>
              <p className="text-xs text-ojo-cream/70">
                {e.ruc
                  ? t("ruc_line", { ruc: e.ruc, digit: e.ninth_digit ?? "" })
                  : t("no_ruc")}
                {" · "}
                {t(`regime.${e.regime}`)}
                {e.special_taxpayer && ` · ${t("special")}`}
                {` · ${e.keeps_books ? t("keeps_books") : t("no_books")}`}
              </p>
              {e.regions.length > 0 && (
                <p className="text-xs text-ojo-cream/70">
                  {t("regions", {
                    list: e.regions.map((r) => tf(`regions.${r}`)).join(", "),
                  })}
                </p>
              )}
            </div>
            <form
              className="flex flex-wrap items-end gap-2"
              onSubmit={(ev) => {
                ev.preventDefault();
                const d = new FormData(ev.currentTarget);
                void run(
                  saveComplianceEntity({
                    legal_entity_id: e.id,
                    domicile_region: String(d.get("domicile_region") ?? ""),
                    domicile_canton: String(d.get("domicile_canton") ?? ""),
                  }),
                  t("saved")
                );
              }}
            >
              <label className="text-xs text-ojo-cream/70">
                {t("domicile_region")}
                <select
                  name="domicile_region"
                  defaultValue={e.domicile_region}
                  disabled={!canSave}
                  className={FIELD}
                >
                  {LABOR_REGIONS.map((r) => (
                    <option key={r} value={r}>
                      {tf(`regions.${r}`)}
                    </option>
                  ))}
                </select>
              </label>
              <label className="text-xs text-ojo-cream/70">
                {t("domicile_canton")}
                {cantons.length > 0 ? (
                  <select
                    name="domicile_canton"
                    defaultValue={e.domicile_canton ?? ""}
                    disabled={!canSave}
                    className={FIELD}
                  >
                    <option value="">{t("domicile_canton_none")}</option>
                    {LABOR_REGIONS.filter((r) => cantons.some((c) => c.region === r)).map(
                      (r) => (
                        <optgroup key={r} label={tf(`regions.${r}`)}>
                          {cantons
                            .filter((c) => c.region === r)
                            .map((c) => (
                              <option key={c.canton} value={c.canton}>
                                {cantonLabel(c.canton)}
                              </option>
                            ))}
                        </optgroup>
                      )
                    )}
                    {e.domicile_canton &&
                      !cantons.some((c) => c.canton === e.domicile_canton) && (
                        <option value={e.domicile_canton}>
                          {cantonLabel(e.domicile_canton)}
                        </option>
                      )}
                  </select>
                ) : (
                  <input
                    name="domicile_canton"
                    defaultValue={e.domicile_canton ?? ""}
                    maxLength={CANTON_MAX}
                    pattern="[a-z_]{2,40}"
                    disabled={!canSave}
                    className={FIELD}
                  />
                )}
              </label>
              {canSave && (
                <button
                  type="submit"
                  disabled={busy}
                  className="h-9 px-4 rounded-full border text-xs disabled:opacity-50 border-ojo-gold/50 text-ojo-gold"
                >
                  {t("save")}
                </button>
              )}
            </form>
            <EntityTaxHistory
              entity={e}
              isOwner={overview.is_owner}
              year={Number(overview.today.slice(0, 4))}
            />
          </li>
        ))}
      </ul>
      <p className="text-xs text-ojo-cream/70">{t("where_to_change")}</p>
    </section>
  );
}
