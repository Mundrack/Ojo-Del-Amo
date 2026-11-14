"use client";

import { useId, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Box, Loader2, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { removeMenuItemModel, uploadMenuItemModel } from "@/lib/services/menu-models";
import { friendlyError } from "@/lib/errors";
import { useConfirm } from "@/lib/use-confirm";
import { inspectGlb, modelWarnings, type GlbSummary } from "@/lib/glb-pure";
import { formatNumber } from "@/lib/utils";

/**
 * «Subir modelo» del plato (H29, piloto): un GLB con Draco de hasta 1,5 MB
 * al bucket `menu-models`; la fila se guarda por RPC al instante, así que
 * solo existe para un plato ya guardado. Quitarlo borra el archivo, así que
 * pregunta antes (G02b). Antes de subirlo se lee su encabezado (5.2): si no
 * es un GLB no se sube, y lo que conviene revisar (sin partes para separar,
 * plato sin ranuras, muchos triángulos) se avisa sin impedir la subida.
 */
export default function ModelUploadField({
  menuItemId,
  sizeKb,
}: {
  /** null en un plato nuevo: primero hay que guardarlo. */
  menuItemId: string | null;
  /** Peso del modelo cargado, o null si no hay. */
  sizeKb: number | null;
}) {
  const t = useTranslations("admin.menu.model");
  const locale = useLocale();
  const ask = useConfirm();
  const router = useRouter();
  const inputId = useId();
  const inputRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [checked, setChecked] = useState<GlbSummary | null>(null);

  async function onFile(file: File | undefined) {
    if (!file || !menuItemId) return;
    setBusy(true);
    const summary = inspectGlb(await file.arrayBuffer());
    if (!summary) {
      setBusy(false);
      if (inputRef.current) inputRef.current.value = "";
      return void toast.error(t("format"));
    }
    const r = await uploadMenuItemModel(menuItemId, file);
    setBusy(false);
    if (inputRef.current) inputRef.current.value = "";
    if (!r.ok) {
      // F-360 y F-362: el mensaje de la base tal cual; lo técnico, con texto propio.
      return void toast.error(
        r.reason === "format"
          ? t("format")
          : r.reason === "too_large"
            ? t("too_large")
            : friendlyError(r.cause, t("upload_failed"))
      );
    }
    setChecked(summary);
    toast.success(t("uploaded"));
    router.refresh();
  }

  async function remove() {
    if (!menuItemId) return;
    const message = t("remove_confirm");
    if (!(await ask({ message, danger: true, okLabel: t("remove") }))) return;
    setBusy(true);
    const { error } = await removeMenuItemModel(menuItemId);
    setBusy(false);
    if (error) return void toast.error(friendlyError(error, t("remove_failed")));
    toast.success(t("removed"));
    router.refresh();
  }

  return (
    <div
      className="rounded-2xl border border-ojo-line/60 p-4 space-y-2"
      data-testid="model-upload"
    >
      <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
        {t("title")}
      </p>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      {!menuItemId ? (
        <p className="text-xs text-ojo-cream/65">{t("save_first")}</p>
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs text-ojo-cream/70">
            {sizeKb ? t("current", { kb: sizeKb }) : t("none")}
          </span>
          <label
            htmlFor={inputId}
            className="inline-flex items-center gap-2 rounded-full border border-ojo-line hover:border-ojo-gold px-4 py-2 text-sm text-ojo-cream cursor-pointer"
          >
            {busy ? (
              <Loader2 className="w-4 h-4 animate-spin" aria-hidden />
            ) : (
              <Box className="w-4 h-4" aria-hidden />
            )}
            {sizeKb ? t("replace") : t("upload")}
          </label>
          <input
            id={inputId}
            ref={inputRef}
            type="file"
            accept=".glb,model/gltf-binary"
            className="sr-only"
            disabled={busy}
            onChange={(e) => void onFile(e.target.files?.[0])}
          />
          {sizeKb ? (
            <button
              type="button"
              onClick={() => void remove()}
              disabled={busy}
              className="inline-flex items-center gap-1 rounded-full border border-ojo-line px-3 py-2 text-xs text-ojo-cream/70 hover:text-ojo-ember"
            >
              <Trash2 className="w-3.5 h-3.5" aria-hidden /> {t("remove")}
            </button>
          ) : null}
        </div>
      )}
      {checked && modelWarnings(checked).length > 0 && (
        <ul className="space-y-1 text-xs text-ojo-gold-soft" data-testid="model-warnings">
          {modelWarnings(checked).map((w) => (
            <li key={w} data-warning={w}>
              {t(`warn_${w}`, { triangles: formatNumber(checked.triangles, locale, 0) })}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
