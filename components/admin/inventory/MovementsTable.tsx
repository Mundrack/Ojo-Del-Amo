import { getLocale, getTranslations } from "next-intl/server";
import type { InventoryMovement } from "@/lib/inventory-pure";
import { cn, formatDate, formatMoney, formatQuantity } from "@/lib/utils";
import { voidWasteReasonCode } from "@/lib/movement-reason-pure";

const KIND_TONE: Record<InventoryMovement["kind"], string> = {
  compra: "text-ojo-ok",
  venta: "text-ojo-cream/80",
  ajuste: "text-ojo-gold",
  merma: "text-ojo-ember",
  devolucion: "text-ojo-cream/80",
  apertura: "text-ojo-cream/70",
  // P5: una cortesía es pérdida de servicio, como la merma.
  cortesia: "text-ojo-ember",
  // D117: un traslado entre sucursales no cambia el total del negocio.
  traslado: "text-ojo-cream/80",
};

/** H34: la tabla del libro de movimientos (servidor); D117: con dos o más sucursales, la de cada fila. */
export default async function MovementsTable({
  rows,
  showBranch = false,
}: {
  rows: InventoryMovement[];
  showBranch?: boolean;
}) {
  const [t, reasons, locale] = await Promise.all([
    getTranslations("admin.inventory.movements"),
    getTranslations("admin.orders.reasons"),
    getLocale(),
  ]);
  // D110: la merma por anulación con el motivo en texto, no con su código.
  const reasonText = (reason: string | null) => {
    const code = voidWasteReasonCode(reason);
    if (!code) return reason ?? "";
    return t("void_waste", { reason: reasons.has(code) ? reasons(code) : code });
  };
  if (rows.length === 0) {
    return <p className="mt-6 text-sm text-ojo-cream/70">{t("empty")}</p>;
  }
  return (
    <div
      className="mt-6 overflow-x-auto card-elevated rounded-3xl p-4"
      data-testid="movements"
    >
      <table className="w-full text-xs">
        <thead className="text-ojo-cream/65">
          <tr>
            {(
              [
                "when",
                "item",
                ...(showBranch ? (["branch"] as const) : []),
                "kind",
                "quantity",
                "unit_cost",
                "total",
                "balance",
                "avg",
                "reason",
              ] as const
            ).map((c) => (
              <th key={c} className="py-1 pr-2 font-normal text-left whitespace-nowrap">
                {t(`columns.${c}`)}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="text-ojo-cream/85">
          {rows.map((m) => (
            <tr key={m.id} className="border-t border-ojo-line/40" data-kind={m.kind}>
              <td className="py-1 pr-2 whitespace-nowrap">{formatDate(m.at, locale)}</td>
              <td className="py-1 pr-2">{m.item}</td>
              {showBranch && <td className="py-1 pr-2">{m.branch ?? ""}</td>}
              <td className={cn("py-1 pr-2", KIND_TONE[m.kind])}>
                {t(`kinds.${m.kind}`)}
              </td>
              <td className="py-1 pr-2 text-right tabular-nums whitespace-nowrap">
                {formatQuantity(m.quantity, locale, m.unit, { signed: true })}
              </td>
              <td className="py-1 pr-2 text-right tabular-nums">
                {formatMoney(m.unit_cost, locale)}
              </td>
              <td className="py-1 pr-2 text-right tabular-nums">
                {formatMoney(m.total_cost, locale)}
              </td>
              <td className="py-1 pr-2 text-right tabular-nums">
                {formatQuantity(m.balance_after, locale)}
              </td>
              <td className="py-1 pr-2 text-right tabular-nums">
                {formatMoney(m.avg_cost_after, locale)}
              </td>
              <td className="py-1 pr-2 text-ojo-cream/70">
                {reasonText(m.reason)}
                {m.actor_email && (
                  <span className="block text-ojo-cream/65">{m.actor_email}</span>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
