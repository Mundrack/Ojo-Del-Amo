import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { cn, formatDateKey, formatMoney } from "@/lib/utils";
import type { TerminationsOverview } from "@/lib/annual-pure";

/**
 * Las salidas registradas (G13): persona, fecha, causa, estado, neto, el
 * plazo para registrar el acta en el SUT y si ya está el acta firmada.
 */
export default function TerminationsList({
  data,
  selected,
}: {
  data: TerminationsOverview;
  selected: string | null;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="terminations-list"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 className="font-display text-xl text-ojo-cream">{t("list_title")}</h2>
        {data.can_manage && (
          <Link
            href="/admin/rrhh/anual?vista=salidas&nueva_salida=1"
            className="inline-flex h-9 items-center rounded-full border border-ojo-gold/50 px-4 text-xs text-ojo-gold"
          >
            {t("new")}
          </Link>
        )}
      </div>
      {data.terminations.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("list_empty")}</p>
      ) : (
        <ul className="divide-y divide-ojo-line/60 text-sm">
          {data.terminations.map((x) => (
            <li key={x.id}>
              <Link
                href={`/admin/rrhh/anual?vista=salidas&salida=${x.id}`}
                aria-current={selected === x.id ? "page" : undefined}
                className={cn(
                  "flex flex-wrap items-center gap-x-4 gap-y-1 py-3",
                  selected === x.id
                    ? "text-ojo-gold"
                    : "text-ojo-cream/85 hover:text-ojo-cream"
                )}
              >
                <span className="flex-1">
                  {x.last_names}, {x.first_names}
                  <span className="block text-xs text-ojo-cream/70">
                    {formatDateKey(x.terminated_on, locale)} · {t(`causes.${x.cause}`)}
                  </span>
                </span>
                <span className="text-xs rounded-full border border-ojo-line px-2 py-0.5">
                  {t(`status.${x.status}`)}
                </span>
                <span className="text-xs text-ojo-cream/70 tabular-nums">
                  {formatMoney(Number(x.net), locale)}
                  {x.status !== "cancelled" &&
                    ` · ${
                      x.has_signed_document
                        ? t("act_uploaded")
                        : t("act_due", {
                            date: formatDateKey(x.finiquito_due_on, locale),
                          })
                    }`}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
