import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { refreshPublicMenu } from "@/app/actions/menu";
import { rpcFailure } from "@/lib/errors";
import {
  MENU_MODELS_BUCKET,
  modelFileError,
  modelObjectPath,
  type LayerOffsets,
} from "@/lib/viewer-pure";

/**
 * El modelo 3D de un plato desde el panel (H29): el GLB sube al bucket
 * público `menu-models` (solo el dueño o `menu.manage`, policies de la
 * migración 20261013210000) y la fila se guarda por RPC; el archivo
 * anterior se borra después, cuando la base ya apunta al nuevo.
 * Los errores vuelven como errores, no como texto (F-360 y F-362): la
 * pantalla los pasa por `friendlyError` con su clave.
 */
const ONE_YEAR_SECONDS = "31536000";
const KB = 1024;

/**
 * `cause` es el error de Storage o de la base (con el `message` de la RPC
 * como error de negocio, `rpcFailure`); `format` y `too_large` no lo traen.
 */
export type ModelUploadResult =
  | { ok: true; sizeKb: number }
  | { ok: false; reason: "format" | "too_large" | "upload" | "save"; cause?: unknown };

/** Sube el GLB, lo enlaza al plato y borra el modelo anterior si lo había. */
export async function uploadMenuItemModel(
  menuItemId: string,
  file: File,
  layerOffsets: LayerOffsets = {}
): Promise<ModelUploadResult> {
  const reason = modelFileError(file.name, file.size);
  if (reason) return { ok: false, reason };
  const supabase = await loadBrowserClient();
  const path = modelObjectPath(crypto.randomUUID());
  const up = await supabase.storage.from(MENU_MODELS_BUCKET).upload(path, file, {
    cacheControl: ONE_YEAR_SECONDS,
    upsert: false,
    contentType: "model/gltf-binary",
  });
  if (up.error) return { ok: false, reason: "upload", cause: up.error };
  const sizeKb = Math.max(1, Math.ceil(file.size / KB));
  const { data, error } = await supabase.rpc("save_menu_item_model", {
    p: { menu_item_id: menuItemId, path, size_kb: sizeKb, layer_offsets: layerOffsets },
  });
  const r = data as {
    ok?: boolean;
    message?: string;
    previous_path?: string | null;
  } | null;
  if (error || !r?.ok) {
    await supabase.storage.from(MENU_MODELS_BUCKET).remove([path]);
    return { ok: false, reason: "save", cause: error ?? rpcFailure(r) };
  }
  if (r.previous_path)
    await supabase.storage.from(MENU_MODELS_BUCKET).remove([r.previous_path]);
  await refreshPublicMenu().catch(() => undefined);
  return { ok: true, sizeKb };
}

/** Quita el modelo del plato y borra su archivo. Devuelve el error, si hubo. */
export async function removeMenuItemModel(
  menuItemId: string
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("delete_menu_item_model", {
    p: { menu_item_id: menuItemId },
  });
  const r = data as { ok?: boolean; message?: string; previous_path?: string } | null;
  if (error) return { error };
  if (!r?.ok) return { error: rpcFailure(r) };
  if (r.previous_path)
    await supabase.storage.from(MENU_MODELS_BUCKET).remove([r.previous_path]);
  await refreshPublicMenu().catch(() => undefined);
  return { error: null };
}
