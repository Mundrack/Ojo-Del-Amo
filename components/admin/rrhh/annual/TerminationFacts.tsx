import { useLocale, useTranslations } from "next-intl";
import { formatDateKey, formatMoney } from "@/lib/utils";
import type { Termination } from "@/lib/annual-pure";

/**
 * Lo registrado de una salida para que quien revisa y quien aprueba lo vean
 * (G13, uidocs-6): la nota de la causa, el aviso, las opciones marcadas, la
 * remuneración a mano con su nota, el pago y el motivo de una cancelación.
 */
export default function TerminationFacts({
  termination: x,
}: {
  termination: Termination;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const o = x.options ?? {};
  const facts: [string, string][] = [];
  if (x.cause_note) facts.push([t("cause_note"), x.cause_note]);
  if (x.notice_on) facts.push([t("notice_on"), formatDateKey(x.notice_on, locale)]);
  if (o.prev_d13_paid) facts.push([t("opt_prev_d13_paid"), t("yes")]);
  if (o.prev_d14_paid) facts.push([t("opt_prev_d14_paid"), t("yes")]);
  if (o.vacation_art74) facts.push([t("opt_vacation_art74"), t("yes")]);
  if (o.reference_override !== undefined && o.reference_override !== null)
    facts.push([
      t("opt_override"),
      `${formatMoney(Number(o.reference_override), locale)} · ${String(o.override_note ?? "")}`,
    ]);
  if (x.status === "paid" && x.paid_on)
    facts.push([
      t("status.paid"),
      t("paid_line", {
        date: formatDateKey(x.paid_on, locale),
        reference: x.payment_reference ?? "",
      }),
    ]);
  if (x.status === "cancelled" && x.cancel_reason)
    facts.push([t("cancel_reason"), x.cancel_reason]);
  if (facts.length === 0) return null;
  return (
    <section aria-label={t("facts_title")} data-testid="termination-facts">
      <dl className="grid gap-2 text-xs sm:grid-cols-2">
        {facts.map(([label, value]) => (
          <div key={label}>
            <dt className="text-ojo-cream/70">{label}</dt>
            <dd className="text-ojo-cream/90">{value}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
