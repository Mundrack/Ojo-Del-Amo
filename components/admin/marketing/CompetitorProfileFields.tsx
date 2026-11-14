"use client";

import { useLocale, useTranslations } from "next-intl";
import { Plus, X } from "lucide-react";
import FieldMessage from "@/components/admin/FieldMessage";
import { formatBounds } from "@/lib/utils";
import ConfigField from "@/components/admin/config/ConfigField";
import {
  COMPETITOR_PROFILE_LIMITS,
  PRICE_RANGES,
  RATING_SOURCES,
  type CompetitorProfileForm,
} from "@/lib/competitor-profile-pure";
import type { FieldErrors } from "@/lib/use-field-errors";

const LABEL =
  "text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block";
const FIELD =
  "w-full h-11 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const AREA =
  "w-full px-3 py-2 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const HINT = "mt-1 block text-[11px] text-ojo-cream/65";
const SMALL_BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85";

/**
 * Los campos de la ficha de un competidor (D87): sector, cocina, precios,
 * platos destacados, apps de domicilio, rating con su fuente, cómo se
 * presenta, notas y el día en que lo viste. Los límites son los de la base
 * (`COMPETITOR_PROFILE_LIMITS`); el estado y el guardado viven en
 * `CompetitorProfileForm`.
 */
export default function CompetitorProfileFields({
  form,
  errors,
  onChange,
}: {
  form: CompetitorProfileForm;
  errors: FieldErrors;
  onChange: (next: CompetitorProfileForm) => void;
}) {
  const t = useTranslations("admin.competition.profile");
  const locale = useLocale();
  const L = COMPETITOR_PROFILE_LIMITS;
  const set = <K extends keyof CompetitorProfileForm>(
    key: K,
    value: CompetitorProfileForm[K]
  ) => onChange({ ...form, [key]: value });
  const setDish = (i: number, patch: Partial<CompetitorProfileForm["dishes"][number]>) =>
    set(
      "dishes",
      form.dishes.map((d, j) => (j === i ? { ...d, ...patch } : d))
    );
  const text = (key: "sector" | "cuisine", max: number) => (
    <ConfigField
      id={`competitor-${key}`}
      label={t(key)}
      maxLength={max}
      value={form[key]}
      onChange={(v) => set(key, v)}
      field={errors.field(key)}
      message={errors.message(key)}
    />
  );

  return (
    <div className="space-y-4">
      <div className="grid gap-3 sm:grid-cols-2">
        {text("sector", L.label.max)}
        {text("cuisine", L.label.max)}
      </div>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="block">
          <span className={LABEL}>{t("price_range")}</span>
          <select
            value={form.price_range}
            onChange={(e) =>
              set("price_range", e.target.value as CompetitorProfileForm["price_range"])
            }
            className={FIELD}
            data-testid="competitor-price-range"
          >
            <option value="">{t("none")}</option>
            {PRICE_RANGES.map((r) => (
              <option key={r} value={r}>
                {t(`price_ranges.${r}`)}
              </option>
            ))}
          </select>
        </label>
        <ConfigField
          id="competitor-typical-price"
          label={t("typical_price")}
          value={form.typical_price}
          onChange={(v) => set("typical_price", v)}
          hint={t("typical_price_hint", { max: L.price.max })}
          field={errors.field("typical_price")}
          message={errors.message("typical_price")}
        />
      </div>

      <fieldset className="space-y-2">
        <legend className={LABEL}>{t("dishes")}</legend>
        {form.dishes.map((d, i) => (
          <div key={i} className="grid gap-2 sm:grid-cols-[2fr_1fr_auto] items-start">
            <div>
              <input
                {...errors.field(`dish_name_${i}`)}
                aria-label={t("dish_name", { n: i + 1 })}
                placeholder={t("dish_name", { n: i + 1 })}
                maxLength={L.dishes.nameMax}
                value={d.name}
                onChange={(e) => setDish(i, { name: e.target.value })}
                className={FIELD}
              />
              <FieldMessage message={errors.message(`dish_name_${i}`)} />
            </div>
            <div>
              <input
                {...errors.field(`dish_price_${i}`)}
                aria-label={t("dish_price", { n: i + 1 })}
                placeholder={t("dish_price", { n: i + 1 })}
                inputMode="decimal"
                value={d.price}
                onChange={(e) => setDish(i, { price: e.target.value })}
                className={FIELD}
              />
              <FieldMessage message={errors.message(`dish_price_${i}`)} />
            </div>
            <button
              type="button"
              onClick={() =>
                set(
                  "dishes",
                  form.dishes.filter((_, j) => j !== i)
                )
              }
              className={SMALL_BUTTON}
            >
              <X className="w-3.5 h-3.5" aria-hidden />
              {t("remove_dish")}
            </button>
          </div>
        ))}
        <FieldMessage message={errors.message("dishes")} />
        {form.dishes.length < L.dishes.items && (
          <button
            type="button"
            {...errors.field("dishes")}
            onClick={() => set("dishes", [...form.dishes, { name: "", price: "" }])}
            className={SMALL_BUTTON}
            data-testid="competitor-add-dish"
          >
            <Plus className="w-3.5 h-3.5" aria-hidden />
            {t("add_dish")}
          </button>
        )}
        <span className={HINT}>{t("dishes_hint", { items: L.dishes.items })}</span>
      </fieldset>

      <ConfigField
        id="competitor-apps"
        label={t("apps")}
        value={form.apps}
        onChange={(v) => set("apps", v)}
        hint={t("apps_hint", { ...L.apps })}
        field={errors.field("apps")}
        message={errors.message("apps")}
      />

      <div className="grid gap-3 sm:grid-cols-3">
        <ConfigField
          id="competitor-rating"
          label={t("rating")}
          value={form.rating}
          onChange={(v) => set("rating", v)}
          hint={t("rating_hint", formatBounds(L.rating, locale))}
          field={errors.field("rating")}
          message={errors.message("rating")}
        />
        <ConfigField
          id="competitor-rating-count"
          label={t("rating_count")}
          value={form.rating_count}
          onChange={(v) => set("rating_count", v)}
          field={errors.field("rating_count")}
          message={errors.message("rating_count")}
        />
        <div>
          <label className="block">
            <span className={LABEL}>{t("rating_source")}</span>
            <select
              {...errors.field("rating_source")}
              value={form.rating_source}
              onChange={(e) =>
                set(
                  "rating_source",
                  e.target.value as CompetitorProfileForm["rating_source"]
                )
              }
              className={FIELD}
              data-testid="competitor-rating-source"
            >
              <option value="">{t("none")}</option>
              {RATING_SOURCES.map((s) => (
                <option key={s} value={s}>
                  {t(`rating_sources.${s}`)}
                </option>
              ))}
            </select>
          </label>
          <FieldMessage message={errors.message("rating_source")} />
        </div>
      </div>

      {(["positioning", "notes"] as const).map((key) => (
        <div key={key}>
          <label htmlFor={`competitor-${key}`} className="block">
            <span className={LABEL}>{t(key)}</span>
            <textarea
              {...errors.field(key)}
              id={`competitor-${key}`}
              rows={key === "notes" ? 3 : 2}
              maxLength={L[key].max}
              value={form[key]}
              onChange={(e) => set(key, e.target.value)}
              className={AREA}
            />
            <span className={HINT}>{t(`${key}_hint`, { max: L[key].max })}</span>
          </label>
          <FieldMessage message={errors.message(key)} />
        </div>
      ))}

      <ConfigField
        id="competitor-observed-on"
        label={t("observed_on")}
        type="date"
        value={form.observed_on}
        onChange={(v) => set("observed_on", v)}
        hint={t("observed_on_hint")}
        field={errors.field("observed_on")}
        message={errors.message("observed_on")}
      />
    </div>
  );
}
