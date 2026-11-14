import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import type { ComplianceDataSheet } from "@/lib/compliance-pure";

/**
 * La hoja de datos de un aviso (G14a): lo que se copia en el portal del
 * IESS o del Ministerio, en su orden, para imprimir o guardar en PDF. No
 * hay API pública: la persona entra al portal y lo registra.
 */
export default function DataSheet({ sheet }: { sheet: ComplianceDataSheet }) {
  const t = useTranslations("admin.hr.filings");
  const tf = useTranslations("admin.hr.form");
  const ta = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const date = (d: string | null) => (d ? formatDateKey(d, locale) : "—");
  const rows: [string, string][] = [
    [
      t("sheet.employer"),
      `${sheet.employer.legal_name}${sheet.employer.ruc ? ` · ${sheet.employer.ruc}` : ""}`,
    ],
    [t("sheet.branch"), `${sheet.branch} · ${t(`regions.${sheet.labor_region}`)}`],
    [
      t("sheet.id"),
      `${tf(sheet.id_type === "cedula" ? "cedula" : "passport")} ${sheet.id_number}`,
    ],
    [t("sheet.last_names"), sheet.last_names],
    [t("sheet.first_names"), sheet.first_names],
    [t("sheet.birth_date"), date(sheet.birth_date)],
    [t("sheet.hired_on"), date(sheet.hired_on)],
    [
      t("sheet.position"),
      `${sheet.position ?? "—"}${sheet.sectoral_code ? ` · ${sheet.sectoral_code}` : ""}`,
    ],
    [
      t("sheet.salary"),
      sheet.base_salary === null ? "—" : formatMoney(Number(sheet.base_salary), locale),
    ],
    [
      t("sheet.hours"),
      sheet.hours_per_week === null ? "—" : String(sheet.hours_per_week),
    ],
    [
      t("sheet.contract"),
      sheet.contract_type ? tf(`contract.${sheet.contract_type}`) : "—",
    ],
  ];
  if (sheet.terminated_on) {
    rows.push([t("sheet.terminated_on"), date(sheet.terminated_on)]);
    rows.push([
      t("sheet.cause"),
      sheet.termination_cause ? ta(`causes.${sheet.termination_cause}`) : "—",
    ]);
  }
  return (
    <article
      className="card-elevated rounded-3xl p-6 space-y-4 print:shadow-none"
      data-testid="data-sheet"
    >
      <h1 className="font-display text-2xl text-ojo-cream">{t(`kinds.${sheet.kind}`)}</h1>
      <p className="text-sm text-ojo-cream/70">
        {t("sheet.event_due", { event: date(sheet.event_on), due: date(sheet.due_on) })}
      </p>
      <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
        {rows.map(([label, value]) => (
          <div
            key={label}
            className="flex justify-between gap-3 border-b border-ojo-line/40 py-1"
          >
            <dt className="text-ojo-cream/70">{label}</dt>
            <dd className="text-right text-ojo-cream">{value}</dd>
          </div>
        ))}
      </dl>
      <p className="text-xs text-ojo-cream/70">{t("sheet.manual")}</p>
    </article>
  );
}
