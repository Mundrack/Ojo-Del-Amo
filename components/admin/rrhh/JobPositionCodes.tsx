"use client";

import { useTranslations } from "next-intl";
import { saveJobPosition } from "@/lib/services/rrhh";
import type { EmployeesOverview } from "@/lib/rrhh-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { FIELD } from "@/components/admin/rrhh/EmployeeFields";

/** Los dígitos del código sectorial del ministerio (la base lo valida). */
const SECTORAL_CODE_DIGITS = 13;

/**
 * Los cargos y su código sectorial (la ocupación de la tabla de salarios del
 * Ministerio del Trabajo): Salarios en Línea lo pide si el archivo de ejemplo
 * del portal trae esa columna (revisión de G14b, mdt-7). La base lo valida
 * y deja huella; vacío, se borra.
 */
export default function JobPositionCodes({
  positions,
}: {
  positions: EmployeesOverview["positions"];
}) {
  const t = useTranslations("admin.hr.side");
  const { busy, run } = useRpcRunner();
  if (positions.length === 0) return null;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="job-position-codes"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("codes_title")}</h2>
      <p className="text-xs text-ojo-cream/70">{t("codes_hint")}</p>
      <ul className="space-y-2 text-sm">
        {positions.map((p) => (
          <li key={p.id}>
            <form
              className="flex flex-wrap items-center gap-2"
              onSubmit={(ev) => {
                ev.preventDefault();
                const code = String(
                  new FormData(ev.currentTarget).get("code") ?? ""
                ).trim();
                void run(
                  saveJobPosition({ id: p.id, sectoral_code: code || null }),
                  t("code_saved")
                );
              }}
            >
              <span className="flex-1 text-ojo-cream/85">{p.name}</span>
              <input
                name="code"
                defaultValue={p.sectoral_code ?? ""}
                inputMode="numeric"
                pattern={`[0-9]{${SECTORAL_CODE_DIGITS}}`}
                maxLength={SECTORAL_CODE_DIGITS}
                aria-label={t("code_of", { position: p.name })}
                className={`${FIELD} max-w-48 tabular-nums`}
              />
              <button
                type="submit"
                disabled={busy}
                className="rounded-full border border-ojo-gold/50 px-3 py-1 text-xs text-ojo-gold disabled:opacity-50"
              >
                {t("code_save")}
              </button>
            </form>
          </li>
        ))}
      </ul>
    </section>
  );
}
