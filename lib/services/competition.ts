import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Platform, postFromForm } from "@/lib/competition-pure";

/**
 * Captura asistida (H21): todas las escrituras del tablero de competencia
 * viven aquí. Las tablas tienen RLS de admin y los CHECK de la base validan
 * cada campo (enlace https, números no negativos, etiquetas de la lista).
 */
export interface WriteResult {
  error: unknown;
}

/** Una escritura sin argumentos (para los botones que la ejecutan). */
export type WriteAction = () => Promise<WriteResult>;

/** Agrega una cuenta a seguir, propia o de la competencia. */
export async function addCompetitor(input: {
  name: string;
  platform: Platform;
  handle: string;
  is_own: boolean;
}): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase.from("competitors").insert({
    name: input.name.trim(),
    platform: input.platform,
    handle: input.handle.trim().replace(/^@/, ""),
    is_own: input.is_own,
  });
  return { error };
}

/** Activa o pausa el seguimiento de una cuenta. */
export async function setCompetitorActive(
  id: string,
  active: boolean
): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase.from("competitors").update({ active }).eq("id", id);
  return { error };
}

/**
 * R6b-2: archiva o restaura una cuenta (nunca se borra: sus publicaciones se
 * guardan). Archivada deja de seguirse y de verse; restaurada queda en
 * pausa. La fecha la pone la base.
 */
export async function archiveCompetitor(
  id: string,
  archived: boolean
): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("competitors")
    .update({ archived_at: archived ? new Date().toISOString() : null })
    .eq("id", id);
  return { error };
}

export type PostInput = ReturnType<typeof postFromForm>;

/** Registra una publicación capturada a mano con sus métricas. */
export async function addPost(input: PostInput): Promise<WriteResult> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase.from("competitor_posts").insert(input);
  return { error };
}

/** Lo que responde `sources-collect` (H24): una corrida por red con su nota. */
export interface CollectResult {
  ok: boolean;
  error?: string;
  message?: string;
  runs?: {
    platform: "instagram" | "youtube";
    status: "ok" | "fallido" | "sin_clave";
    note: string;
  }[];
}

/** Recolecta ahora las publicaciones de las cuentas vigiladas por las APIs oficiales (Edge Function `sources-collect`). */
export async function collectSources(): Promise<{
  result: CollectResult | null;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("sources-collect", {
    body: { action: "run" },
  });
  return { result: (data as CollectResult | null) ?? null, error };
}
