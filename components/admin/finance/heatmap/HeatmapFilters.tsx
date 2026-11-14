import { getTranslations } from "next-intl/server";
import { ORDER_TYPES } from "@/lib/types";
import {
  HEATMAP_CHANNELS,
  type HeatmapFilters as Filters,
} from "@/lib/finance-heatmap-pure";

// F-484: un <select> mide su opción más larga; con un nombre largo de sucursal
// la página se deslizaba de lado en un teléfono de 320 px. `max-w-full` en el
// campo y en su etiqueta: WebKit no lo achica con solo el del campo.
const LABEL = "max-w-full text-xs text-ojo-cream/70";
const FIELD =
  "mt-1 max-w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * Los filtros de Finanzas → Cuándo vendo (D49): un formulario GET con el
 * rango (`?desde=&hasta=`), la sucursal (solo si hay más de una), el tipo de
 * pedido y el canal; la métrica elegida viaja escondida. La página valida lo
 * que llega (regla S11) y la base vuelve a validar. A la derecha va lo que
 * pase la página (el CSV).
 */
export default async function HeatmapFilters({
  from,
  to,
  filters,
  branches,
  children,
}: {
  from: string;
  to: string;
  filters: Filters;
  branches: { id: string; name: string }[];
  children?: React.ReactNode;
}) {
  const [t, ta, tt] = await Promise.all([
    getTranslations("admin.finance.heatmap"),
    getTranslations("admin.finance.advanced"),
    getTranslations("admin.orders.order_type"),
  ]);
  return (
    <form
      method="get"
      className="flex flex-wrap items-end gap-3"
      data-testid="heatmap-form"
    >
      <label className={LABEL}>
        {ta("from")}
        <input
          name="desde"
          type="date"
          defaultValue={from}
          required
          className={`${FIELD} block`}
        />
      </label>
      <label className={LABEL}>
        {ta("to")}
        <input
          name="hasta"
          type="date"
          defaultValue={to}
          required
          className={`${FIELD} block`}
        />
      </label>
      {branches.length > 1 && (
        <label className={LABEL}>
          {t("filters.branch")}
          <select
            name="sucursal"
            defaultValue={filters.branchId ?? ""}
            className={`${FIELD} block`}
          >
            <option value="">{t("filters.any_branch")}</option>
            {branches.map((b) => (
              <option key={b.id} value={b.id}>
                {b.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={LABEL}>
        {t("filters.type")}
        <select
          name="tipo"
          defaultValue={filters.orderType ?? ""}
          className={`${FIELD} block`}
        >
          <option value="">{t("filters.any_type")}</option>
          {ORDER_TYPES.map((type) => (
            <option key={type} value={type}>
              {tt(type)}
            </option>
          ))}
        </select>
      </label>
      <label className={LABEL}>
        {t("filters.channel")}
        <select
          name="canal"
          defaultValue={filters.channel ?? ""}
          className={`${FIELD} block`}
        >
          <option value="">{t("filters.any_channel")}</option>
          {HEATMAP_CHANNELS.map((channel) => (
            <option key={channel} value={channel}>
              {t(`channel.${channel}`)}
            </option>
          ))}
        </select>
      </label>
      {filters.metric !== "revenue" && (
        <input type="hidden" name="metrica" value={filters.metric} />
      )}
      <button
        type="submit"
        className="h-10 rounded-full border border-ojo-gold/50 px-4 text-sm text-ojo-gold"
      >
        {ta("apply")}
      </button>
      <div className="ml-auto flex items-end gap-2">{children}</div>
    </form>
  );
}
