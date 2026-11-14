"use client";

import { useLocale, useTranslations } from "next-intl";
import { ALLERGEN_LABELS, LEGAL_DRINKING_AGE } from "@/lib/allergens";
import { WEEK_FROM_MONDAY } from "@/lib/menu-days-pure";
import { formatWeekdayName } from "@/lib/utils";
import type { Allergen } from "@/lib/types";
import { MENU_TEXT_LIMITS, type MenuItemDraft } from "@/lib/menu-item-draft-pure";
import ImageUploadField from "@/components/admin/ImageUploadField";
import { LabeledField as Field } from "./FieldMessage";

const ALL_ALLERGENS = Object.keys(ALLERGEN_LABELS) as Allergen[];

/**
 * Combo, peso y aviso, foto, alérgenos, los días en que se vende (D126) y
 * las banderas del plato.
 */
export default function MenuItemExtrasFields({
  draft,
  update,
}: {
  draft: MenuItemDraft;
  update: <K extends keyof MenuItemDraft>(key: K, value: MenuItemDraft[K]) => void;
}) {
  const t = useTranslations("admin.menu");
  // B7.6: los alérgenos con el nombre de la carta revisada (`allergens.*`, F-48).
  const ta = useTranslations("allergens");
  const locale = useLocale();
  function toggleDay(day: number) {
    const days = draft.available_weekdays;
    update(
      "available_weekdays",
      days.includes(day) ? days.filter((d) => d !== day) : [...days, day]
    );
  }
  function toggleAllergen(a: Allergen) {
    update(
      "allergens",
      draft.allergens.includes(a)
        ? draft.allergens.filter((x) => x !== a)
        : [...draft.allergens, a]
    );
  }
  return (
    <>
      {/* Combo */}
      <div className="rounded-2xl border border-ojo-line/60 p-4 space-y-3">
        <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
          {t("extras.combo")}
        </p>
        <div className="grid grid-cols-2 gap-3">
          <Field label={t("extras.combo_price")}>
            <input
              type="number"
              step="0.01"
              value={draft.combo_extra_price}
              onChange={(e) => update("combo_extra_price", e.target.value)}
              className="input"
              placeholder="+2.00"
            />
          </Field>
          <Field label={t("extras.combo_description")}>
            <input
              value={draft.combo_description}
              onChange={(e) => update("combo_description", e.target.value)}
              maxLength={MENU_TEXT_LIMITS.combo_description}
              className="input"
              placeholder={t("extras.combo_placeholder")}
            />
          </Field>
        </div>
      </div>

      {/* Otros */}
      <div className="grid grid-cols-2 gap-3">
        <Field label={t("extras.weight")}>
          <input
            type="number"
            value={draft.weight_grams}
            onChange={(e) => update("weight_grams", e.target.value)}
            className="input"
            placeholder="160"
          />
        </Field>
        <Field label={t("extras.availability")}>
          <input
            value={draft.availability_note}
            onChange={(e) => update("availability_note", e.target.value)}
            maxLength={MENU_TEXT_LIMITS.availability_note}
            className="input"
            placeholder={t("extras.availability_placeholder")}
          />
        </Field>
      </div>

      <ImageUploadField
        value={draft.image_url}
        onChange={(url) => update("image_url", url)}
        folder="platos"
        alt={draft.name}
      />

      {/* Alérgenos: se muestran en la carta y en el detalle del plato */}
      <div className="rounded-2xl border border-ojo-line/60 p-4">
        <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-3">
          {t("extras.allergens")}
        </p>
        <div className="grid grid-cols-2 sm:grid-cols-3 gap-2">
          {ALL_ALLERGENS.map((a) => (
            <label
              key={a}
              className="flex items-center gap-2 text-sm text-ojo-cream/80 cursor-pointer"
            >
              <input
                type="checkbox"
                checked={draft.allergens.includes(a)}
                onChange={() => toggleAllergen(a)}
                className="accent-ojo-gold w-4 h-4"
              />
              <span>{ta(a)}</span>
            </label>
          ))}
        </div>
      </div>

      {/* D126: solo ciertos días (el Yaguarlocro, sábados y domingos). */}
      <fieldset
        className="rounded-2xl border border-ojo-line/60 p-4"
        data-testid="menu-weekdays"
      >
        <legend className="px-1 text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
          {t("extras.weekdays")}
        </legend>
        <p className="mb-3 text-xs text-ojo-cream/65">{t("extras.weekdays_hint")}</p>
        <div className="flex flex-wrap gap-2">
          {WEEK_FROM_MONDAY.map((day) => (
            <label
              key={day}
              className="flex items-center gap-2 rounded-full border border-ojo-line px-3 py-1.5 text-sm capitalize text-ojo-cream/80 cursor-pointer"
            >
              <input
                type="checkbox"
                checked={draft.available_weekdays.includes(day)}
                onChange={() => toggleDay(day)}
                className="accent-ojo-gold w-4 h-4"
              />
              <span>{formatWeekdayName(day, locale)}</span>
            </label>
          ))}
        </div>
      </fieldset>

      <label className="flex items-center gap-3 text-sm text-ojo-cream/80 cursor-pointer">
        <input
          type="checkbox"
          checked={draft.is_alcohol}
          onChange={(e) => update("is_alcohol", e.target.checked)}
          className="accent-ojo-gold w-4 h-4"
        />
        <span>{t("extras.alcohol", { age: LEGAL_DRINKING_AGE })}</span>
      </label>

      <label className="flex items-center gap-3 text-sm text-ojo-cream/80 cursor-pointer">
        <input
          type="checkbox"
          checked={draft.is_active}
          onChange={(e) => update("is_active", e.target.checked)}
          className="accent-ojo-gold w-4 h-4"
        />
        <span>{t("extras.visible")}</span>
      </label>

      {/* B7.1 (Q-B7.3): el nombre queda como se escribió, salvo un nombre común */}
      <label className="flex items-start gap-3 text-sm text-ojo-cream/80 cursor-pointer">
        <input
          type="checkbox"
          checked={draft.translate_name}
          onChange={(e) => update("translate_name", e.target.checked)}
          className="accent-ojo-gold w-4 h-4 mt-0.5 flex-none"
          data-testid="menu-translate-name"
        />
        <span>
          {t("translate_name")}
          <span className="block text-xs text-ojo-cream/65">
            {t("translate_name_hint")}
          </span>
        </span>
      </label>

      {/* 6.1: solo cuenta en un plato de una categoría «Solo para reservas grandes» */}
      <label className="flex items-start gap-3 text-sm text-ojo-cream/80 cursor-pointer">
        <input
          type="checkbox"
          checked={draft.also_regular}
          onChange={(e) => update("also_regular", e.target.checked)}
          className="accent-ojo-gold w-4 h-4 mt-0.5 flex-none"
          data-testid="menu-also-regular"
        />
        <span>
          {t("also_regular")}
          <span className="block text-xs text-ojo-cream/65">
            {t("also_regular_hint")}
          </span>
        </span>
      </label>
    </>
  );
}
