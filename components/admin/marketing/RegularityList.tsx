import { getLocale, getTranslations } from "next-intl/server";
import { formatNumber } from "@/lib/utils";
import type { WeekdayRegularity } from "@/lib/marketing-pure";

/**
 * «Viene casi todos los viernes» (H19): por persona, su día preferido, qué
 * parte de sus pedidos cae ahí y en cuántas semanas del rango vino. Los
 * regulares (frecuentes y con el 60 % o más en un día) van primero.
 */
export default async function RegularityList({ rows }: { rows: WeekdayRegularity[] }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.marketing"),
    getLocale(),
  ]);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6"
      data-testid="regularity-list"
    >
      <h2 className="font-display text-xl text-ojo-cream">
        {t("customers.regular_title")}
      </h2>
      <p className="mt-1 text-xs text-ojo-muted">{t("customers.regular_hint")}</p>
      {rows.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("customers.empty")}</p>
      ) : (
        <ul className="mt-4 space-y-2 text-sm">
          {rows.map((r) => (
            <li
              key={r.person}
              className={`rounded-2xl border px-3 py-2 ${r.regular ? "border-ojo-gold/50" : "border-ojo-line/40 text-ojo-cream/70"}`}
            >
              <span className="text-ojo-cream">{r.name}</span>
              {r.tag && (
                <span className="ml-1 text-xs text-ojo-muted">(…{r.tag})</span>
              )}{" "}
              {t(r.regular ? "customers.regular_line" : "customers.irregular_line", {
                weekday: t(`weekdays.d${r.weekday}`),
                share: formatNumber(r.share, locale),
                orders: r.orders,
                weeksPresent: r.weeks_present,
                weeksTotal: r.weeks_total,
              })}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
