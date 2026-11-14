import { getTranslations } from "next-intl/server";
import type { DishQuality } from "@/lib/marketing-pure";
import TableScroll from "@/components/admin/TableScroll";

const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";

/**
 * Marketing → Platos (P5b; respuesta 6 del dueño): los platos con más
 * correcciones (rehechos) o devoluciones (quitados), como señal de calidad.
 * Solo totales: sin pedidos ni personas.
 */
export default async function DishQualityCard({ rows }: { rows: DishQuality[] }) {
  const t = await getTranslations("admin.marketing.quality");
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="dish-quality">
      <h2 className="font-display text-xl text-ojo-cream">{t("title")}</h2>
      <p className="mt-1 text-xs text-ojo-cream/70">{t("hint")}</p>
      {rows.length === 0 ? (
        <p className="mt-3 text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <TableScroll label={t("title")} className="mt-3">
          <table className="w-full text-xs">
            <thead className="text-ojo-cream/70">
              <tr>
                <th className="py-1 pr-3 font-normal text-left">{t("columns.name")}</th>
                <th className={TD}>{t("columns.remakes")}</th>
                <th className={TD}>{t("columns.removals")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr
                  key={r.menu_item_id ?? r.name}
                  className="border-t border-ojo-line/40"
                >
                  <td className="py-1 pr-3">{r.name}</td>
                  <td className={TD}>{r.remakes}</td>
                  <td className={TD}>{r.removals}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </TableScroll>
      )}
    </section>
  );
}
