"use client";

import { useTranslations } from "next-intl";
import { CATEGORY_LABELS, CATEGORY_ORDER } from "@/lib/menu-catalog";
import type { Category, MenuItem } from "@/lib/types";
import { MENU_TEXT_LIMITS, type MenuItemDraft } from "@/lib/menu-item-draft-pure";
import MenuItemTranslationsFields from "./MenuItemTranslationsFields";
import MenuItemPriceFields from "./MenuItemPriceFields";
import type { FieldErrors } from "@/lib/use-field-errors";
import { LabeledField as Field } from "./FieldMessage";
import MenuItemExtrasFields from "./MenuItemExtrasFields";

/**
 * Los campos del plato (H28 partió `MenuItemForm`): nombre, categoría y
 * orden, descripción, precio o variantes, lo demás (combo, peso, foto,
 * alérgenos, banderas) en `MenuItemExtrasFields` y, al final y plegadas, las
 * traducciones (fila 2.4: se hacen solas al guardar; aquí se corrigen).
 */
export default function MenuItemFormFields({
  draft,
  update,
  item,
  errors,
}: {
  draft: MenuItemDraft;
  update: <K extends keyof MenuItemDraft>(key: K, value: MenuItemDraft[K]) => void;
  /** El plato tal como se abrió (sin él, uno nuevo). */
  item?: MenuItem;
  /** El aviso del editor (B9.4): nombre, precio y variantes. */
  errors: FieldErrors;
}) {
  const t = useTranslations("admin.menu.form");
  const tc = useTranslations("categories");
  return (
    <>
      <Field label={t("name")} message={errors.message("name")}>
        <input
          {...errors.field("name")}
          value={draft.name}
          onChange={(e) => update("name", e.target.value)}
          className="input"
          placeholder={t("name_placeholder")}
        />
      </Field>

      <div className="grid grid-cols-2 gap-3">
        <Field label={t("category")}>
          <select
            value={draft.category}
            onChange={(e) => update("category", e.target.value as Category)}
            className="input"
          >
            {CATEGORY_ORDER.map((c) => (
              <option key={c} value={c}>
                {tc.has(c) ? tc(c) : CATEGORY_LABELS[c]}
              </option>
            ))}
          </select>
        </Field>
        <Field label={t("sort_order")}>
          <input
            type="number"
            min={0}
            value={draft.sort_order}
            onChange={(e) => update("sort_order", e.target.value)}
            className="input"
            placeholder="0"
          />
        </Field>
      </div>

      <Field label={t("description")}>
        <textarea
          value={draft.description}
          onChange={(e) => update("description", e.target.value)}
          maxLength={MENU_TEXT_LIMITS.description}
          rows={3}
          className="input h-auto py-3"
          placeholder={t("description_placeholder")}
        />
      </Field>

      <MenuItemPriceFields
        hasVariants={draft.hasVariants}
        price={draft.price}
        variants={draft.variants}
        variantTitle={draft.variant_title}
        onHasVariants={(v) => update("hasVariants", v)}
        onPrice={(v) => update("price", v)}
        onVariants={(v) => update("variants", v)}
        onVariantTitle={(v) => update("variant_title", v)}
        errors={errors}
      />

      <MenuItemExtrasFields draft={draft} update={update} />

      <MenuItemTranslationsFields
        value={draft.translations}
        onChange={(v) => update("translations", v)}
        original={item?.translations ?? {}}
        source={{
          id: item?.id ?? "draft",
          name: draft.name,
          description: draft.description,
          combo_description: draft.combo_description,
          availability_note: draft.availability_note,
          translations: item?.translations ?? {},
          translations_auto: item?.translations_auto ?? {},
        }}
      />
    </>
  );
}
