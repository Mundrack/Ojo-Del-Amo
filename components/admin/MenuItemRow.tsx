"use client";

import { useState } from "react";
import { Archive, ArchiveRestore, Eye, EyeOff, Pencil, Loader2 } from "lucide-react";
import { useLocale, useTranslations } from "next-intl";
import { archiveMenuItem, setMenuItemActive } from "@/lib/services/menu";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { useConfirm } from "@/lib/use-confirm";
import type { MenuItem } from "@/lib/types";
import { translatableLocales } from "@/lib/translate";
import { failedTranslations } from "@/lib/translate/menu-batch";
import { menuItemToSource } from "@/lib/menu-item-draft-pure";
import { fromPrice, hasPriceRange } from "@/lib/guided-menu-pure";
import { formatMoney, formatQuantity, cn } from "@/lib/utils";
import MenuItemForm from "./MenuItemForm";

export default function MenuItemRow({ item }: { item: MenuItem }) {
  // Todos sus textos usan claves desde B7.6 (antes, solo la pregunta y las
  // etiquetas de traducción).
  const t = useTranslations("admin.menu");
  const locale = useLocale();
  const ask = useConfirm();
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function toggleActive() {
    setBusy(true);
    const { error } = await setMenuItemActive(item.id, !item.is_active);
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    toast.success(item.is_active ? t("row.hidden_done") : t("row.shown_done"));
    router.refresh();
  }

  // R6b: un plato no se borra; se archiva (su receta y sus ventas se guardan).
  async function archive(archived: boolean) {
    if (
      archived &&
      !(await ask({ message: t("confirm_archive", { name: item.name }), danger: true }))
    )
      return;
    setBusy(true);
    const { error } = await archiveMenuItem(item.id, archived);
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    toast.success(t(archived ? "archived_done" : "restored_done"));
    router.refresh();
  }

  if (item.archived_at)
    return (
      <div className="flex items-center justify-between gap-3 rounded-2xl border border-ojo-line/50 p-3 text-sm text-ojo-cream/70">
        <span className="min-w-0 break-words">{item.name}</span>
        <button
          onClick={() => void archive(false)}
          disabled={busy}
          className="shrink-0 inline-flex items-center gap-1.5 rounded-full border border-ojo-line px-3 py-1 text-xs hover:border-ojo-gold hover:text-ojo-gold"
        >
          <ArchiveRestore className="w-3.5 h-3.5" aria-hidden />
          {t("restore")}
        </button>
      </div>
    );

  // Fila 2.4: el nombre queda en español a propósito; lo que se avisa es el
  // plato que espera al traductor o el texto que el modelo no pudo traducir.
  const needsReview =
    !item.translation_pending &&
    failedTranslations(menuItemToSource(item), translatableLocales()).length > 0;
  // «desde» solo si las opciones cuestan distinto (la parrillada: 4,50 las dos).
  const priceLabel = hasPriceRange(item)
    ? t("row.from_price", { price: formatMoney(fromPrice(item), locale) })
    : formatMoney(fromPrice(item), locale);

  return (
    <div
      data-testid="menu-item-row"
      className={cn(
        "p-4 rounded-2xl border transition-colors",
        item.is_active
          ? "border-ojo-line hover:border-ojo-gold/40"
          : "border-ojo-line/50 bg-ojo-graphite/40 opacity-70"
      )}
    >
      {/* En el celular el precio y los botones bajan bajo el nombre: el nombre
          entero usa todo el ancho y no se corta con puntos suspensivos. */}
      <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-2 flex-wrap">
            <p className="text-ojo-cream min-w-0 break-words">{item.name}</p>
            {!item.is_active && (
              <span className="text-[9px] tracking-widest uppercase px-2 py-0.5 rounded-full border border-ojo-muted/40 text-ojo-muted">
                {t("row.hidden")}
              </span>
            )}
            {item.translation_pending && (
              <span
                data-testid="translation-pending"
                className="text-[9px] tracking-widest uppercase px-2 py-0.5 rounded-full border border-ojo-ember/40 text-ojo-ember"
                title={t("translation_pending_hint")}
              >
                {t("translation_pending")}
              </span>
            )}
            {needsReview && (
              <span
                data-testid="translation-review"
                className="text-[9px] tracking-widest uppercase px-2 py-0.5 rounded-full border border-ojo-ember/40 text-ojo-ember"
                title={t("translation_review_hint")}
              >
                {t("translation_review")}
              </span>
            )}
            {item.target_batch != null && item.target_batch > 0 && (
              <span className="text-[9px] tracking-widest uppercase px-2 py-0.5 rounded-full border border-ojo-gold/40 text-ojo-gold bg-ojo-gold/10">
                {t("row.target", { units: item.target_batch })}
              </span>
            )}
          </div>
          {item.description && (
            <p className="mt-1 text-xs text-ojo-cream/70 line-clamp-2">
              {item.description}
            </p>
          )}
          <p className="mt-1 text-xs text-ojo-muted">
            #{item.sort_order}
            {item.weight_grams
              ? ` · ${formatQuantity(item.weight_grams, locale, "g")}`
              : ""}
            {item.availability_note ? ` · ${item.availability_note}` : ""}
          </p>
        </div>
        <div className="flex items-center justify-between gap-2 sm:flex-none sm:flex-col sm:items-end sm:justify-start sm:text-right">
          <p className="font-display text-lg gradient-text-gold">{priceLabel}</p>
          <div className="flex items-center gap-1">
            <MenuItemForm
              mode="edit"
              item={item}
              trigger={
                <button
                  className="w-8 h-8 rounded-lg border border-ojo-line grid place-items-center text-ojo-cream/70 hover:text-ojo-gold hover:border-ojo-gold"
                  aria-label={t("row.edit")}
                >
                  <Pencil className="w-3.5 h-3.5" />
                </button>
              }
            />
            <button
              onClick={toggleActive}
              disabled={busy}
              className="w-8 h-8 rounded-lg border border-ojo-line grid place-items-center text-ojo-cream/70 hover:text-ojo-gold hover:border-ojo-gold"
              aria-label={item.is_active ? t("row.hide") : t("row.show")}
            >
              {busy ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : item.is_active ? (
                <Eye className="w-3.5 h-3.5" />
              ) : (
                <EyeOff className="w-3.5 h-3.5" />
              )}
            </button>
            <button
              onClick={() => void archive(true)}
              disabled={busy}
              className="w-8 h-8 rounded-lg text-ojo-muted hover:text-ojo-ember grid place-items-center"
              aria-label={t("archive")}
            >
              <Archive className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
