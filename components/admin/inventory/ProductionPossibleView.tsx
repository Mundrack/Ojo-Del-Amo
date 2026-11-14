import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { formatDateKey, formatMoney, formatNumber, formatQuantity } from "@/lib/utils";
import type { ProductionPossible } from "@/lib/production-possible-pure";

const CELL = "py-3 px-4";
const NUM = `${CELL} text-right`;

/** Una cifra del resumen, con su pista debajo. */
function Box({ label, value, hint }: { label: string; value: string; hint?: string }) {
  return (
    <div className="rounded-2xl border border-ojo-line p-4">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className="mt-2 font-display text-xl text-ojo-cream">{value}</p>
      {hint && <p className="mt-1 text-xs text-ojo-cream/70">{hint}</p>}
    </div>
  );
}

/**
 * D48: el resumen (venta alcanzable sin IVA, el insumo que se acaba primero y
 * en cuántos días), la nota de cómo leerlo, la muestra de ventas y la tabla
 * de todos los platos activos con receta, de la venta más alta a la más baja.
 */
export default async function ProductionPossibleView({
  data,
  locale,
  purchasesHref,
}: {
  data: ProductionPossible;
  locale: string;
  /** Marketing → Compras, solo para quien abre Marketing. */
  purchasesHref: string | null;
}) {
  const t = await getTranslations("admin.inventory.possible");
  if (data.dishes.length === 0) {
    return (
      <p className="mt-6 text-sm text-ojo-cream/70" data-testid="production-empty">
        {t.rich("empty", {
          link: (chunks) => (
            <Link href="/admin/inventario" className="text-ojo-gold hover:underline">
              {chunks}
            </Link>
          ),
        })}
      </p>
    );
  }
  const first = data.firstToRunOut;
  const range = {
    from: formatDateKey(data.sample.from, locale),
    to: formatDateKey(data.sample.to, locale),
  };
  return (
    <div className="mt-6 space-y-5" data-testid="production-possible">
      <div className="grid gap-3 sm:grid-cols-3">
        <Box
          label={t("total")}
          value={formatMoney(data.achievable.net, locale)}
          hint={t("portions", { count: data.achievable.portions })}
        />
        <Box
          label={t("first")}
          value={first ? first.name : t("first_none")}
          hint={
            first
              ? t("first_left", {
                  quantity: formatQuantity(first.quantity, locale),
                  unit: first.unit,
                })
              : undefined
          }
        />
        <Box
          label={t("days")}
          value={
            data.daysCovered === null
              ? t("days_none")
              : t("days_value", { days: formatNumber(data.daysCovered, locale) })
          }
          hint={t("days_hint")}
        />
      </div>
      <p className="text-sm text-ojo-cream/80" data-testid="production-note">
        {t("note")}
      </p>
      <div className="space-y-1 text-xs text-ojo-cream/70">
        <p>
          {data.sample.fallbackEqualShares
            ? t("sample_fallback", range)
            : t("sample", { ...range, portions: data.sample.portions })}
        </p>
        {data.sample.unavailablePortions > 0 && (
          <p>{t("sample_unavailable", { portions: data.sample.unavailablePortions })}</p>
        )}
      </div>
      <div className="overflow-x-auto -mx-4 md:mx-0">
        <table className="w-full text-sm min-w-[640px]" data-testid="production-table">
          <thead>
            <tr className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
              <th className={CELL}>{t("columns.dish")}</th>
              <th className={NUM}>{t("columns.alone")}</th>
              <th className={NUM}>{t("columns.achievable")}</th>
              <th className={NUM}>{t("columns.price")}</th>
              <th className={NUM}>{t("columns.net")}</th>
            </tr>
          </thead>
          <tbody>
            {data.dishes.map((d) => (
              <tr key={d.id} className="border-t border-ojo-line/60">
                <td className={`${CELL} text-ojo-cream`}>{d.name}</td>
                <td
                  className={`${NUM} ${d.possibleAlone === 0 ? "text-ojo-ember" : "text-ojo-cream/80"}`}
                >
                  {d.possibleAlone === null
                    ? t("none")
                    : formatNumber(d.possibleAlone, locale)}
                </td>
                <td className={`${NUM} text-ojo-cream`}>
                  {formatNumber(d.achievable, locale)}
                </td>
                <td className={`${NUM} text-ojo-cream/70`}>
                  {formatMoney(d.unitPriceNet, locale)}
                </td>
                <td className={`${NUM} text-ojo-gold-soft`}>
                  {formatMoney(d.net, locale)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {purchasesHref && (
        <Link
          href={purchasesHref}
          className="inline-block text-sm text-ojo-gold hover:underline"
        >
          {t("purchases")}
        </Link>
      )}
    </div>
  );
}
