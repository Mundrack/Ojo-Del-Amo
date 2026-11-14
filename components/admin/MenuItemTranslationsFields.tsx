"use client";

import { useTranslations } from "next-intl";
import { DEFAULT_LOCALE, LOCALES, LOCALE_NAMES } from "@/i18n/config";
import { TRANSLATABLE_FIELDS } from "@/lib/menu-i18n";
import {
  AUTO_FIELDS,
  MAX_TRANSLATION_CHARS,
  fieldState,
  type MenuSource,
} from "@/lib/translate/menu-batch";
import type { MenuItemTranslation, MenuTranslations } from "@/lib/types";

type Tag = "auto" | "manual" | "failed" | "pending" | null;

/** Etiqueta de un campo: qué hizo el traductor con él (fila 2.4). */
function tagFor(
  source: MenuSource,
  original: MenuTranslations,
  value: MenuTranslations,
  locale: string,
  field: keyof MenuItemTranslation
): Tag {
  if (!(AUTO_FIELDS as readonly string[]).includes(field)) return null;
  const auto = field as (typeof AUTO_FIELDS)[number];
  const edited =
    (value[locale]?.[field] ?? "").trim() !== (original[locale]?.[field] ?? "").trim();
  if (edited) return (value[locale]?.[field] ?? "").trim() ? "manual" : "pending";
  const state = fieldState({ ...source, translations: original }, locale, auto);
  if (state === "done") return "auto";
  if (state === "manual") return "manual";
  if (state === "failed") return "failed";
  return state === "missing" || state === "stale" ? "pending" : null;
}

/**
 * «Ver o corregir traducciones» (fila 2.4, docs/20): los mismos campos por
 * idioma de siempre, plegados. Al guardar, la descripción, el combo y el aviso
 * se traducen solos; aquí el dueño corrige lo que salió mal (queda «corregida
 * a mano» y no se vuelve a traducir) o escribe un nombre traducido. Cada campo
 * dice qué hizo el traductor. Agregar un idioma en `i18n/config.ts` añade su
 * bloque sin tocar esto.
 */
export default function MenuItemTranslationsFields({
  value,
  onChange,
  source,
  original,
}: {
  value: MenuTranslations;
  onChange: (next: MenuTranslations) => void;
  /** El español y las marcas del plato tal como se abrió. */
  source: MenuSource;
  /** Las traducciones tal como se abrió el plato. */
  original: MenuTranslations;
}) {
  const t = useTranslations("admin.translate.panel");
  const locales = LOCALES.filter((l) => l !== DEFAULT_LOCALE);

  function set(locale: string, field: keyof MenuItemTranslation, text: string) {
    onChange({ ...value, [locale]: { ...value[locale], [field]: text } });
  }

  return (
    <details
      data-testid="translations-panel"
      className="group rounded-2xl border border-ojo-line/60 p-4"
    >
      <summary className="cursor-pointer text-sm text-ojo-gold">{t("summary")}</summary>
      <div className="mt-4 space-y-4">
        <p className="text-xs text-ojo-muted">{t("hint")}</p>
        {locales.map((locale) => (
          <div key={locale} className="space-y-3">
            <p className="text-xs text-ojo-cream/80">{LOCALE_NAMES[locale]}</p>
            {TRANSLATABLE_FIELDS.map((field) => {
              const tag = tagFor(source, original, value, locale, field);
              return (
                <label key={field} className="block" data-testid="translation-field">
                  <span className="text-[10px] md:text-xs tracking-[0.2em] uppercase text-ojo-muted mb-1.5 flex flex-wrap items-center gap-2">
                    {t(`fields.${field}`)}
                    {tag && (
                      <span className="normal-case tracking-normal text-ojo-cream/70">
                        · {t(`tags.${tag}`)}
                      </span>
                    )}
                  </span>
                  {field === "description" ? (
                    <textarea
                      value={value[locale]?.[field] ?? ""}
                      onChange={(e) => set(locale, field, e.target.value)}
                      maxLength={MAX_TRANSLATION_CHARS}
                      rows={2}
                      className="input h-auto py-3"
                    />
                  ) : (
                    <input
                      value={value[locale]?.[field] ?? ""}
                      onChange={(e) => set(locale, field, e.target.value)}
                      maxLength={MAX_TRANSLATION_CHARS}
                      className="input"
                    />
                  )}
                </label>
              );
            })}
          </div>
        ))}
      </div>
    </details>
  );
}
