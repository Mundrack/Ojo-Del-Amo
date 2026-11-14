"use client";

import { useId, useRef, useState } from "react";
import { useTranslations } from "next-intl";
import { ImagePlus, Loader2, Trash2 } from "lucide-react";
import { toast } from "sonner";
import MenuItemImage from "@/components/public/MenuItemImage";
import { friendlyError } from "@/lib/errors";
import {
  ImageTooLargeError,
  resizeForMenu,
  uploadMenuImage,
} from "@/lib/services/images";
import type { ImageFolder } from "@/lib/menu-images";

const ACCEPTED = "image/jpeg,image/png,image/webp";

/**
 * «Cargar imagen» para platos e ingredientes (H05b, R17). La foto se achica a
 * WebP en el navegador y se sube al bucket `menu-images`; el formulario
 * guarda la URL. La foto anterior la borra el formulario después de guardar
 * (`deleteMenuImage`), así un cambio cancelado no deja el plato sin foto. La
 * URL manual queda como opción avanzada.
 */
export default function ImageUploadField({
  value,
  onChange,
  folder,
  alt,
}: {
  value: string;
  onChange: (url: string) => void;
  folder: ImageFolder;
  /** Texto alternativo de la vista previa (el nombre del plato o del ingrediente). */
  alt: string;
}) {
  const t = useTranslations("admin.images");
  const inputId = useId();
  const inputRef = useRef<HTMLInputElement>(null);
  const [uploading, setUploading] = useState(false);

  async function onFile(file: File | undefined) {
    if (!file) return;
    setUploading(true);
    try {
      const blob = await resizeForMenu(file);
      onChange(await uploadMenuImage(blob, folder));
      toast.success(t("uploaded"));
    } catch (err) {
      toast.error(
        err instanceof ImageTooLargeError ? t("too_large") : friendlyError(err)
      );
    } finally {
      setUploading(false);
      if (inputRef.current) inputRef.current.value = "";
    }
  }

  return (
    <div className="rounded-2xl border border-ojo-line/60 p-4" data-testid="image-upload">
      <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-3">
        {folder === "platos" ? t("dish_label") : t("ingredient_label")}
      </p>
      <div className="flex items-center gap-4">
        <div className="w-28 flex-none">
          <MenuItemImage url={value || null} alt={alt || t("preview_alt")} ratio="4/3" />
        </div>
        <div className="flex flex-wrap gap-2">
          <label
            htmlFor={inputId}
            className="inline-flex items-center gap-2 rounded-full border border-ojo-line hover:border-ojo-gold px-4 py-2 text-sm text-ojo-cream cursor-pointer"
          >
            {uploading ? (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            ) : (
              <ImagePlus className="w-4 h-4" aria-hidden />
            )}
            {value ? t("change") : t("upload")}
          </label>
          <input
            id={inputId}
            ref={inputRef}
            type="file"
            accept={ACCEPTED}
            className="sr-only"
            disabled={uploading}
            onChange={(e) => onFile(e.target.files?.[0])}
            data-testid="image-input"
          />
          {value && (
            <button
              type="button"
              onClick={() => onChange("")}
              className="inline-flex items-center gap-2 rounded-full border border-ojo-line hover:border-ojo-ember hover:text-ojo-ember px-4 py-2 text-sm text-ojo-cream/80"
            >
              <Trash2 className="w-4 h-4" aria-hidden />
              {t("remove")}
            </button>
          )}
        </div>
      </div>
      <details className="mt-3">
        <summary className="text-xs text-ojo-muted cursor-pointer">
          {t("manual_url")}
        </summary>
        <input
          value={value}
          onChange={(e) => onChange(e.target.value)}
          className="input mt-2"
          placeholder={t("url_placeholder")}
          aria-label={t("manual_url")}
        />
      </details>
    </div>
  );
}
