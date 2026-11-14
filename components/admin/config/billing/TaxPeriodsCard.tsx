"use client";

import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { toast } from "sonner";
import { formatDateKey, formatNumber, formatPercent } from "@/lib/utils";
import { Trash2 } from "lucide-react";
import { deleteTaxRatePeriod, saveTaxRatePeriod } from "@/lib/services/sri";
import type { TaxPeriod } from "@/lib/sri-pure";
import {
  SRI_DIFFERENTIATED_CODE,
  SRI_TAX_RATE_CODES,
  taxRateForCode,
} from "@/lib/sri-config-pure";
import type { Json } from "@/lib/database.types";
import { useConfirm } from "@/lib/use-confirm";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

const FIELD =
  "w-full h-9 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const LABEL = "text-xs text-ojo-cream/70";

/** Lo que espera el cuadro de reautenticación: agregar una tarifa o borrar un decreto. */
type Pending =
  | { kind: "add"; period: { [key: string]: Json }; summary: string }
  | { kind: "delete"; period: TaxPeriod; summary: string };

/**
 * Tarifas de IVA por fecha (H25, docs/22 §4.2). Arranca con el 15 % general;
 * cada decreto del 8 % (feriados, solo negocios en el catastro turístico)
 * se carga aquí con sus días, incluso el mismo día en que sale. La tarifa es
 * un valor legal: desde 2.5 agregarla o borrarla pide el motivo, la
 * contraseña y el código de la app (`StrongAuthDialog`), y lo exige la base.
 * Desde D78 (F-313) se elige el par porcentaje–código de la Tabla 17 de una
 * lista, y la base rechaza los periodos que se cruzan; una general nueva sin
 * fecha de fin cierra la vigente el día anterior.
 */
export default function TaxPeriodsCard({ periods }: { periods: TaxPeriod[] }) {
  const t = useTranslations("admin.config.invoicing");
  const locale = useLocale();
  const ask = useConfirm();
  const router = useRouter();
  const formRef = useRef<HTMLFormElement>(null);
  const [pending, setPending] = useState<Pending | null>(null);
  const range = (from: string, to: string | null) =>
    `${formatDateKey(from, locale)} → ${to ? formatDateKey(to, locale) : t("open_ended")}`;

  async function remove(p: TaxPeriod) {
    const date = formatDateKey(p.starts_on, locale);
    if (!(await ask({ message: t("confirm_delete_period", { date }), danger: true })))
      return;
    setPending({
      kind: "delete",
      period: p,
      summary: `${formatPercent(p.rate, locale, 2, 0)} · ${range(p.starts_on, p.ends_on)}`,
    });
  }

  function add(form: HTMLFormElement) {
    const d = new FormData(form);
    const startsOn = String(d.get("starts_on") ?? "");
    const endsOn = String(d.get("ends_on") ?? "") || null;
    // D78: el porcentaje sale del código elegido (la base revisa el par igual).
    const code = String(d.get("tariff") ?? "");
    const rate = taxRateForCode(code) ?? 0;
    setPending({
      kind: "add",
      period: {
        starts_on: startsOn,
        ends_on: endsOn,
        rate,
        sri_code: code,
        tourism_only: d.get("tourism_only") === "on",
        decree: String(d.get("decree") ?? ""),
      },
      summary: `${formatPercent(rate, locale, 2, 0)} · ${range(startsOn, endsOn)}`,
    });
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-4"
      data-testid="sri-tax-periods"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("periods_title")}</h2>
      <ul className="text-sm divide-y divide-ojo-line/60">
        {periods.map((p) => (
          <li key={p.id} className="py-2 text-ojo-cream/85">
            {formatPercent(p.rate, locale, 2, 0)} ·{" "}
            {t("sri_code_label", { code: p.sri_code })} · {range(p.starts_on, p.ends_on)}
            {p.tourism_only && ` · ${t("tourism_only")}`}
            {p.tourism_only && (
              <button
                type="button"
                disabled={pending !== null}
                onClick={() => void remove(p)}
                className="ml-2 align-middle text-ojo-cream/65 hover:text-ojo-ember"
                aria-label={t("delete_period", {
                  date: formatDateKey(p.starts_on, locale),
                })}
              >
                <Trash2 className="inline w-3.5 h-3.5" />
              </button>
            )}
            {p.decree && (
              <span className="block text-xs text-ojo-cream/65">{p.decree}</span>
            )}
          </li>
        ))}
      </ul>
      <form
        ref={formRef}
        className="grid gap-2 sm:grid-cols-3 lg:grid-cols-5 items-end"
        onSubmit={(ev) => {
          ev.preventDefault();
          add(ev.currentTarget);
        }}
      >
        <label className={LABEL}>
          {t("starts_on")}
          <input name="starts_on" type="date" required className={FIELD} />
        </label>
        <label className={LABEL}>
          {t("ends_on")}
          <input name="ends_on" type="date" className={FIELD} />
        </label>
        <label className={LABEL}>
          {t("tariff")}
          <select name="tariff" defaultValue={SRI_DIFFERENTIATED_CODE} className={FIELD}>
            {SRI_TAX_RATE_CODES.map((c) => (
              <option key={c.code} value={c.code}>
                {t("tariff_option", { rate: formatNumber(c.rate, locale), code: c.code })}
              </option>
            ))}
          </select>
        </label>
        <label className={LABEL}>
          {t("decree")}
          <input name="decree" maxLength={200} className={FIELD} />
        </label>
        <label className={`${LABEL} flex items-center gap-2 h-9`}>
          <input
            name="tourism_only"
            type="checkbox"
            defaultChecked
            className="accent-ojo-gold"
          />
          {t("tourism_only")}
        </label>
        <button
          type="submit"
          disabled={pending !== null}
          className="sm:col-span-3 lg:col-span-5 h-9 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
        >
          {t("add_period")}
        </button>
      </form>
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t(pending.kind === "add" ? "strong_add_title" : "strong_delete_title")}
          summary={pending.summary}
          confirmLabel={t(
            pending.kind === "add" ? "strong_add_confirm" : "strong_delete_confirm"
          )}
          danger={pending.kind === "delete"}
          run={({ reason, credentials }) =>
            pending.kind === "add"
              ? saveTaxRatePeriod({ ...pending.period, reason }, credentials)
              : deleteTaxRatePeriod(pending.period.id, reason, credentials)
          }
          onDone={() => {
            toast.success(t(pending.kind === "add" ? "saved" : "period_deleted"));
            if (pending.kind === "add") formRef.current?.reset();
            router.refresh();
          }}
        />
      )}
    </section>
  );
}
