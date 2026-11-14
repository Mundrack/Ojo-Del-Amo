"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { ORDERS_FILTERS, parseOrdersFilter } from "@/lib/admin-orders-pure";
import {
  HISTORY_CUSTOMER_MAX,
  ORDER_HISTORY_PATH,
  hasHistoryFilters,
  historyHref,
  parseCustomerQuery,
  parseHistoryType,
  type OrderHistoryFilters,
} from "@/lib/order-history-pure";
import { ORDER_TYPES } from "@/lib/types";
import { parseDateKey, parseUuid } from "@/lib/validation";

// F-484: un nombre largo de sucursal ensanchaba su lista (el <select> mide su
// opción más larga) y en un teléfono de 320 px la página se deslizaba de lado.
// `max-w-full` en el campo y en su etiqueta: WebKit no lo achica con solo el
// del campo.
const FIELD =
  "max-w-full h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const BOX = "block max-w-full";
const LABEL = "text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block";

/**
 * Filtros del historial de órdenes (2.3): fechas, estado, tipo y nombre del
 * cliente, en la dirección. Mismo patrón que la bitácora: lo vacío no va a la
 * URL y cambiar un filtro vuelve a la primera página. La página vuelve a
 * validar todo (regla S11). Desde D116, con dos o más sucursales a la vista
 * (`branches`), también la sucursal.
 */
export default function OrderHistoryFiltersForm({
  filters,
  branches = [],
}: {
  filters: OrderHistoryFilters;
  /** D116: las sucursales para elegir; vacía, sin ese filtro. */
  branches?: { id: string; name: string }[];
}) {
  const t = useTranslations("admin.management.orders");
  const tabs = useTranslations("admin.orders.filters");
  const router = useRouter();

  function apply(form: HTMLFormElement) {
    const data = new FormData(form);
    const text = (key: string) => String(data.get(key) ?? "");
    router.push(
      historyHref({
        from: parseDateKey(text("desde")),
        to: parseDateKey(text("hasta")),
        status: parseOrdersFilter(text("estado"), "todas"),
        type: parseHistoryType(text("tipo")),
        customer: parseCustomerQuery(text("cliente")),
        branch: parseUuid(text("sucursal")),
        before: null,
      })
    );
  }

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        apply(e.currentTarget);
      }}
      className="flex flex-wrap items-end gap-3"
      data-testid="order-history-filters"
    >
      <label className={BOX}>
        <span className={LABEL}>{t("from")}</span>
        <input
          type="date"
          name="desde"
          defaultValue={filters.from ?? ""}
          className={FIELD}
        />
      </label>
      <label className={BOX}>
        <span className={LABEL}>{t("to")}</span>
        <input
          type="date"
          name="hasta"
          defaultValue={filters.to ?? ""}
          className={FIELD}
        />
      </label>
      <label className={BOX}>
        <span className={LABEL}>{t("status")}</span>
        <select name="estado" defaultValue={filters.status} className={FIELD}>
          {ORDERS_FILTERS.map((k) => (
            <option key={k} value={k}>
              {tabs(k)}
            </option>
          ))}
        </select>
      </label>
      <label className={BOX}>
        <span className={LABEL}>{t("type")}</span>
        <select name="tipo" defaultValue={filters.type ?? ""} className={FIELD}>
          <option value="">{t("all_types")}</option>
          {ORDER_TYPES.map((k) => (
            <option key={k} value={k}>
              {t(`types.${k}`)}
            </option>
          ))}
        </select>
      </label>
      <label className={BOX}>
        <span className={LABEL}>{t("customer")}</span>
        <input
          type="search"
          name="cliente"
          defaultValue={filters.customer ?? ""}
          maxLength={HISTORY_CUSTOMER_MAX}
          className={FIELD}
        />
      </label>
      {branches.length > 1 && (
        <label className={BOX}>
          <span className={LABEL}>{t("branch")}</span>
          <select
            name="sucursal"
            defaultValue={filters.branch ?? ""}
            className={FIELD}
            data-testid="order-history-branch-filter"
          >
            <option value="">{t("all_branches")}</option>
            {branches.map((b) => (
              <option key={b.id} value={b.id}>
                {b.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <button
        type="submit"
        className="h-10 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 text-sm font-medium"
      >
        {t("apply")}
      </button>
      {hasHistoryFilters(filters) && (
        <Link
          href={ORDER_HISTORY_PATH}
          className="h-10 inline-flex items-center rounded-full border border-ojo-line px-4 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
        >
          {t("clear")}
        </Link>
      )}
    </form>
  );
}
