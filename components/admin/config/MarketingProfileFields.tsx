"use client";

import { useTranslations } from "next-intl";
import { Plus, X } from "lucide-react";
import FieldMessage from "@/components/admin/FieldMessage";
import {
  lines,
  PROFILE_LIMITS,
  PROFILE_LISTS,
  PROFILE_NETWORKS,
  type ProfileDishOption,
  type ProfileForm,
} from "@/lib/marketing-profile-pure";
import type { FieldErrors } from "@/lib/use-field-errors";
import ConfigField from "./ConfigField";

const LABEL =
  "text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 block";
const AREA =
  "w-full px-3 py-2 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const HINT = "mt-1 block text-[11px] text-ojo-cream/65";
const FIELD =
  "w-full h-11 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const SMALL_BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85 disabled:opacity-50";

/**
 * Los campos del perfil de marca (F-344, D87): la voz (tres adjetivos y dos
 * frases de ejemplo), el público, el nicho, las listas «una por línea», las
 * redes en las que publica el negocio, los platos insignia de la carta y la
 * nota del equipo. Los límites son los de la base (`PROFILE_LIMITS`); el
 * estado y el guardado viven en `MarketingProfileForm`.
 */
export default function MarketingProfileFields({
  form,
  dishes,
  errors,
  onChange,
}: {
  form: ProfileForm;
  dishes: ProfileDishOption[];
  errors: FieldErrors;
  onChange: (next: ProfileForm) => void;
}) {
  const t = useTranslations("admin.config.marketing.profile");
  const L = PROFILE_LIMITS;
  const set = <K extends keyof ProfileForm>(key: K, value: ProfileForm[K]) =>
    onChange({ ...form, [key]: value });
  const chosen = new Set(form.dishes.map((d) => d.menu_item_id));

  return (
    <div className="space-y-5">
      <fieldset className="space-y-3">
        <legend className="font-display text-lg text-ojo-cream">
          {t("voice_title")}
        </legend>
        <div className="grid gap-3 sm:grid-cols-3">
          {form.adjectives.map((value, i) => (
            <ConfigField
              key={i}
              id={`profile-adjective-${i}`}
              label={t("adjective", { n: i + 1 })}
              maxLength={L.adjectives.max}
              value={value}
              onChange={(v) =>
                set(
                  "adjectives",
                  form.adjectives.map((a, j) => (j === i ? v : a))
                )
              }
              field={i === 0 ? errors.field("adjectives") : undefined}
              message={i === 0 ? errors.message("adjectives") : null}
            />
          ))}
        </div>
        <p className={HINT}>{t("adjectives_hint", L.adjectives)}</p>
        <div className="grid gap-3 sm:grid-cols-2">
          {(["example_yes", "example_no"] as const).map((key) => (
            <ConfigField
              key={key}
              id={`profile-${key}`}
              label={t(key)}
              maxLength={L.example.max}
              value={form[key]}
              onChange={(v) => set(key, v)}
              field={errors.field(key)}
              message={errors.message(key)}
            />
          ))}
        </div>
      </fieldset>

      {(["audience", "niche", "team_note"] as const).map((key) => (
        <div key={key}>
          <label htmlFor={`profile-${key}`} className="block">
            <span className={LABEL}>{t(key)}</span>
            <textarea
              {...errors.field(key)}
              id={`profile-${key}`}
              rows={key === "audience" ? 3 : 2}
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

      {PROFILE_LISTS.map((key) => (
        <div key={key}>
          <label htmlFor={`profile-${key}`} className="block">
            <span className={LABEL}>{t(`lists.${key}`)}</span>
            <textarea
              {...errors.field(key)}
              id={`profile-${key}`}
              rows={4}
              value={form[key]}
              onChange={(e) => set(key, e.target.value)}
              className={AREA}
            />
            <span className={HINT}>
              {t("list_hint", { ...L[key], count: lines(form[key]).length })}
            </span>
          </label>
          <FieldMessage message={errors.message(key)} />
        </div>
      ))}

      <fieldset>
        <legend className={LABEL}>{t("networks")}</legend>
        <div className="flex flex-wrap gap-4">
          {PROFILE_NETWORKS.map((n) => (
            <label key={n} className="flex items-center gap-2 text-sm text-ojo-cream/85">
              <input
                type="checkbox"
                checked={form.networks.includes(n)}
                onChange={(e) =>
                  set(
                    "networks",
                    e.target.checked
                      ? [...form.networks, n]
                      : form.networks.filter((x) => x !== n)
                  )
                }
                data-testid={`profile-network-${n}`}
              />
              {t(`network.${n}`)}
            </label>
          ))}
        </div>
        <span className={HINT}>{t("networks_hint")}</span>
      </fieldset>

      <fieldset className="space-y-2">
        <legend className={LABEL}>{t("dishes")}</legend>
        {form.dishes.map((d, i) => (
          <div key={i} className="grid gap-2 sm:grid-cols-[1fr_1fr_auto] items-start">
            <select
              {...(i === 0 ? errors.field("dishes") : {})}
              aria-label={t("dish", { n: i + 1 })}
              value={d.menu_item_id}
              onChange={(e) =>
                set(
                  "dishes",
                  form.dishes.map((x, j) =>
                    j === i ? { ...x, menu_item_id: e.target.value } : x
                  )
                )
              }
              className={FIELD}
            >
              <option value="">{t("dish_none")}</option>
              {dishes.map((o) => (
                <option
                  key={o.id}
                  value={o.id}
                  disabled={o.id !== d.menu_item_id && chosen.has(o.id)}
                >
                  {o.name}
                </option>
              ))}
            </select>
            <div>
              <input
                {...errors.field(`dish_why_${i}`)}
                aria-label={t("dish_why", { n: i + 1 })}
                placeholder={t("dish_why", { n: i + 1 })}
                maxLength={L.dishes.whyMax}
                value={d.why}
                onChange={(e) =>
                  set(
                    "dishes",
                    form.dishes.map((x, j) =>
                      j === i ? { ...x, why: e.target.value } : x
                    )
                  )
                }
                className={FIELD}
              />
              <FieldMessage message={errors.message(`dish_why_${i}`)} />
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
            onClick={() => set("dishes", [...form.dishes, { menu_item_id: "", why: "" }])}
            className={SMALL_BUTTON}
            data-testid="profile-add-dish"
          >
            <Plus className="w-3.5 h-3.5" aria-hidden />
            {t("add_dish")}
          </button>
        )}
        <span className={HINT}>{t("dishes_hint", { items: L.dishes.items })}</span>
      </fieldset>
    </div>
  );
}
