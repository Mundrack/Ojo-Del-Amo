import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { orderHref } from "@/lib/admin-orders-pure";
import { itemsSummary, type HistoryOrder } from "@/lib/order-history-pure";
import { formatDate, formatMoney } from "@/lib/utils";

const CELL = "px-4 py-3";

/**
 * Las filas del historial de órdenes (2.3): fecha, cliente con sus platos,
 * tipo, estado, pago y total. La lista no muestra datos de contacto (ni
 * teléfono, ni dirección, ni factura): es para revisar o cuadrar. Cada fila
 * abre su pedido en Órdenes, con la tarjeta y sus acciones (revisión de 2.3),
 * al dueño (`canOpen`, B6.6); la base decide qué ve y qué cambia. Un pedido
 * cerrado como «No retirado» lo dice en su estado. Con dos o más sucursales a
 * la vista (`showBranch`, D116), cada fila dice de cuál es.
 */
export default async function OrderHistoryTable({
  rows,
  locale,
  canOpen,
  showBranch = false,
}: {
  rows: HistoryOrder[];
  locale: string;
  /** true para el dueño (B6.6): las filas llevan «Abrir». */
  canOpen: boolean;
  /** D116: la sucursal de cada fila (solo con varias a la vista). */
  showBranch?: boolean;
}) {
  const t = await getTranslations("admin.management.orders");
  return (
    // `relative`: el texto solo para lectores («Acciones», `sr-only`, que es
    // absoluto) queda dentro de la caja que se desliza; si no, se escapaba y
    // la página entera medía 711 px en el celular (B6.5).
    <div className="card-elevated relative rounded-3xl overflow-x-auto">
      <table className="w-full text-sm" data-testid="order-history-table">
        <caption className="sr-only">{t("caption")}</caption>
        <thead className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
          <tr>
            <th scope="col" className={CELL}>
              {t("when")}
            </th>
            <th scope="col" className={CELL}>
              {t("who")}
            </th>
            <th scope="col" className={CELL}>
              {t("kind")}
            </th>
            <th scope="col" className={CELL}>
              {t("state")}
            </th>
            <th scope="col" className={CELL}>
              {t("payment")}
            </th>
            <th scope="col" className={`${CELL} text-right`}>
              {t("total")}
            </th>
            {canOpen && (
              <th scope="col" className={CELL}>
                <span className="sr-only">{t("actions")}</span>
              </th>
            )}
          </tr>
        </thead>
        <tbody className="divide-y divide-ojo-line/60">
          {rows.map((o) => {
            const items = itemsSummary(o.items);
            const method =
              o.payment_method && o.payment_method !== "pendiente"
                ? ` · ${t(`methods.${o.payment_method}`)}`
                : "";
            return (
              <tr
                key={o.id}
                className="align-top text-ojo-cream/85"
                data-testid="order-history-row"
              >
                <td className={`${CELL} whitespace-nowrap tabular-nums`}>
                  {formatDate(o.created_at, locale)}
                </td>
                <td className={CELL}>
                  <p className="text-ojo-cream">{o.customer_name}</p>
                  {items && <p className="mt-1 text-xs text-ojo-cream/70">{items}</p>}
                </td>
                <td className={CELL}>
                  {t(`types.${o.order_type}`)}
                  {o.order_type === "reserva" && o.reservation_at && (
                    <p className="mt-1 text-xs text-ojo-cream/70">
                      {t("reservation_for", {
                        date: formatDate(o.reservation_at, locale),
                      })}
                    </p>
                  )}
                  {o.table_number != null && (
                    <p className="mt-1 text-xs text-ojo-cream/70">
                      {t("table", { table: o.table_number })}
                    </p>
                  )}
                  {showBranch && o.branch_name && (
                    <p
                      className="mt-1 text-xs text-ojo-cream/70"
                      data-testid="order-history-branch"
                    >
                      {t("branch_of", { name: o.branch_name })}
                    </p>
                  )}
                </td>
                <td className={CELL}>
                  {o.not_picked_up_at
                    ? t("statuses.not_picked_up")
                    : t(`statuses.${o.status}`)}
                </td>
                <td className={CELL}>
                  {t(`payments.${o.payment_status ?? "pendiente"}`)}
                  {method}
                </td>
                <td className={`${CELL} text-right tabular-nums`}>
                  {formatMoney(o.total, locale)}
                </td>
                {canOpen && (
                  <td className={`${CELL} text-right`}>
                    {/* Sin prefetch: 50 filas serían 50 pedidos pedidos al servidor. */}
                    <Link
                      href={orderHref(o.id)}
                      prefetch={false}
                      aria-label={t("open_label", { name: o.customer_name })}
                      className="inline-flex rounded-full border border-ojo-line px-3 py-1 text-xs text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
                      data-testid="order-history-open"
                    >
                      {t("open")}
                    </Link>
                  </td>
                )}
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
