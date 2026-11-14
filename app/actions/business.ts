"use server";

import { revalidateTag } from "next/cache";
import { isSignedInAdmin } from "@/lib/panel-access";
import { BUSINESS_CACHE_TAG } from "@/lib/business";

/**
 * Tras guardar en Configuración, el panel pide refrescar la caché de los
 * datos públicos del negocio (H07). No toca datos: solo invalida la
 * etiqueta; la escritura ya la hizo la RPC con sus validaciones. Se exige
 * sesión de admin para que nadie use la acción para vaciar la caché a
 * discreción.
 */
export async function revalidateBusiness(): Promise<{ ok: boolean }> {
  if (!(await isSignedInAdmin())) return { ok: false };
  revalidateTag(BUSINESS_CACHE_TAG, "max");
  return { ok: true };
}
