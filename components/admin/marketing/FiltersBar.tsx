import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { CHANNELS, type MarketingFilters } from "@/lib/marketing-pure";
import ChoiceFilter from "./ChoiceFilter";
import { FILTER_FIELD as FIELD, FILTER_LABEL as LABEL } from "./filter-styles";

const ORDER_TYPES = ["restaurante", "domicilio", "reserva", "para_llevar"] as const;
const WEEKDAYS = [0, 1, 2, 3, 4, 5, 6] as const;
const HOURS = Array.from({ length: 24 }, (_, h) => h);

type Option = { value: string; label: string };

/**
 * Filtros de Marketing (H11): un formulario GET sin JavaScript; los valores
 * viajan en la dirección y la página los vuelve a leer con
 * `parseMarketingFilters`. Componente de servidor. Cada pestaña pasa como
 * campo el plato, la persona y el sector si filtran sus cifras (mapa por
 * sectores, 2026-10-15): así nada filtra sin verse, y lo que una pestaña no
 * usa no se arrastra oculto al aplicar.
 */
export default async function FiltersBar({
  filters,
  action,
  categories,
  items,
  persons,
  zones,
  children,
}: {
  filters: MarketingFilters;
  action: string;
  categories: { key: string; label: string }[];
  /** Platos para el filtro «Plato», en las pestañas que filtran por plato. */
  items?: Option[];
  /** Personas con consentimiento para el filtro «Persona» (solo con el programa encendido). */
  persons?: Option[];
  /** Sectores para el filtro «Sector» (el Explorador). */
  zones?: Option[];
  /** Campos extra dentro del mismo formulario (el explorador, H12). */
  children?: React.ReactNode;
}) {
  const t = await getTranslations("admin.marketing");
  const tc = await getTranslations("categories");
  const categoryLabel = (c: { key: string; label: string }) =>
    tc.has(c.key) ? tc(c.key) : c.label;
  return (
    <form
      method="get"
      action={action}
      data-testid="marketing-filters"
      className="card-elevated rounded-3xl p-5 md:p-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-4"
    >
      <div>
        <label htmlFor="from" className={LABEL}>
          {t("filters.from")}
        </label>
        <input
          id="from"
          name="from"
          type="date"
          defaultValue={filters.from}
          className={FIELD}
        />
      </div>
      <div>
        <label htmlFor="to" className={LABEL}>
          {t("filters.to")}
        </label>
        <input
          id="to"
          name="to"
          type="date"
          defaultValue={filters.to}
          className={FIELD}
        />
      </div>
      <div>
        <label htmlFor="weekday" className={LABEL}>
          {t("filters.weekday")}
        </label>
        <select
          id="weekday"
          name="weekday"
          defaultValue={filters.weekday ?? ""}
          className={FIELD}
        >
          <option value="">{t("filters.any_day")}</option>
          {WEEKDAYS.map((d) => (
            <option key={d} value={d}>
              {t(`weekdays.d${d}`)}
            </option>
          ))}
        </select>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <div>
          <label htmlFor="hour_from" className={LABEL}>
            {t("filters.hour_from")}
          </label>
          <select
            id="hour_from"
            name="hour_from"
            defaultValue={filters.hourFrom ?? ""}
            className={FIELD}
          >
            <option value="">{t("filters.any_hour")}</option>
            {HOURS.map((h) => (
              <option key={h} value={h}>
                {String(h).padStart(2, "0")}:00
              </option>
            ))}
          </select>
        </div>
        <div>
          <label htmlFor="hour_to" className={LABEL}>
            {t("filters.hour_to")}
          </label>
          <select
            id="hour_to"
            name="hour_to"
            defaultValue={filters.hourTo ?? ""}
            className={FIELD}
          >
            <option value="">{t("filters.any_hour")}</option>
            {HOURS.map((h) => (
              <option key={h} value={h}>
                {String(h).padStart(2, "0")}:59
              </option>
            ))}
          </select>
        </div>
      </div>
      <div>
        <label htmlFor="type" className={LABEL}>
          {t("filters.type")}
        </label>
        <select
          id="type"
          name="type"
          defaultValue={filters.orderType ?? ""}
          className={FIELD}
        >
          <option value="">{t("filters.any_type")}</option>
          {ORDER_TYPES.map((o) => (
            <option key={o} value={o}>
              {t(`filters.types.${o}`)}
            </option>
          ))}
        </select>
      </div>
      <div>
        <label htmlFor="channel" className={LABEL}>
          {t("filters.channel")}
        </label>
        <select
          id="channel"
          name="channel"
          defaultValue={filters.channel ?? ""}
          className={FIELD}
        >
          <option value="">{t("filters.any_channel")}</option>
          {CHANNELS.map((c) => (
            <option key={c} value={c}>
              {t(`filters.channel_${c}`)}
            </option>
          ))}
        </select>
      </div>
      <div>
        <label htmlFor="category" className={LABEL}>
          {t("filters.category")}
        </label>
        <select
          id="category"
          name="category"
          defaultValue={filters.category ?? ""}
          className={FIELD}
        >
          <option value="">{t("filters.any_category")}</option>
          {categories.map((c) => (
            <option key={c.key} value={c.key}>
              {categoryLabel(c)}
            </option>
          ))}
        </select>
      </div>
      {items && (
        <ChoiceFilter
          id="item"
          label={t("filters.item")}
          anyLabel={t("filters.any_item")}
          selectedLabel={t("filters.selected_item")}
          value={filters.menuItemId}
          options={items}
        />
      )}
      {persons && (
        <ChoiceFilter
          id="person"
          label={t("filters.person")}
          anyLabel={t("filters.any_person")}
          selectedLabel={t("filters.selected_person")}
          value={filters.person}
          options={persons}
        />
      )}
      {zones && (
        <ChoiceFilter
          id="zone"
          label={t("filters.zone")}
          anyLabel={t("filters.any_zone")}
          selectedLabel={t("filters.selected_zone")}
          value={filters.zone}
          options={zones}
        />
      )}
      {children}
      <div className="flex items-end gap-2">
        <button
          type="submit"
          className="rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium"
        >
          {t("filters.apply")}
        </button>
        <Link
          href={action}
          className="px-3 py-2.5 text-sm text-ojo-cream/70 hover:text-ojo-cream"
        >
          {t("filters.clear")}
        </Link>
      </div>
      <p className="sm:col-span-2 lg:col-span-4 text-xs text-ojo-muted">
        {t("filters.hint")}
      </p>
    </form>
  );
}
