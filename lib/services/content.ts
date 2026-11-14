import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { ProposalDecision } from "@/lib/content-pure";
import type { ProposalVersion } from "@/lib/content-history-pure";
import { ioCopy, type IoCopy } from "@/lib/content-io-pure";
import type { Json } from "@/lib/database.types";
import type { ServiceResult } from "@/lib/services/rpc";
import type { RpcResult } from "@/lib/types";

/**
 * Decisiones del equipo en Marketing → Contenido (H23a). Las RPC validan el
 * estado y el motivo; quien llama revisa `error` y `result.ok` y muestra el
 * `message` del servidor.
 */

/** Aprueba, descarta con motivo o marca publicada una propuesta (`ai_decide_proposal`). */
export async function decideProposal(
  id: string,
  decision: ProposalDecision,
  reason: string | null
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_decide_proposal", {
    p_id: id,
    p_decision: decision,
    p_reason: reason ?? "",
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Lo que responde una edición (B8.2): la versión que quedó y si hubo cambios. */
export type EditResult = RpcResult<{ version: number; changed: boolean }>;

/** Corrige una propuesta (`ai_edit_proposal`): solo lo que cambió y la versión a la vista. */
export async function editProposal(
  id: string,
  p: Record<string, unknown>
): Promise<{ result: EditResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  // Lo arma proposalEditPayload: textos, null y la versión, todo JSON.
  const { data, error } = await supabase.rpc("ai_edit_proposal", {
    p_id: id,
    p: p as Json,
  });
  return { result: (data as EditResult | null) ?? null, error };
}

/** Corrige el guion de una propuesta elegida (`ai_edit_script`). */
export async function editScript(
  proposalId: string,
  p: Record<string, unknown>
): Promise<{ result: EditResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_edit_script", {
    p_proposal_id: proposalId,
    p: p as Json,
  });
  return { result: (data as EditResult | null) ?? null, error };
}

/** Las versiones de una propuesta y de su guion (`proposal_versions`, solo el dueño las lee). */
export async function loadProposalVersions(
  proposalId: string
): Promise<{ versions: ProposalVersion[]; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("proposal_versions")
    .select("kind, version, author, created_at, content")
    .eq("proposal_id", proposalId)
    .order("kind")
    .order("version");
  return { versions: (data ?? []) as ProposalVersion[], error };
}

/**
 * D85 (F-343): lo que se mandó a la IA y lo que volvió en una corrida
 * (`ai_run_io`, solo el dueño la lee y mientras no vence). Se lee al abrirla:
 * puede pasar de 100 KB. Sin fila (vencida o de otro), `copy` es null.
 */
export async function loadRunIoCopy(
  runId: string
): Promise<{ copy: IoCopy | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("ai_run_io")
    .select("payload_json, response_json")
    .eq("run_id", runId)
    .maybeSingle();
  return { copy: data ? ioCopy(data.payload_json, data.response_json) : null, error };
}

/** Lo que responde `ai-weekly` al preparar la semana (H23b); los mensajes son del servidor. */
export type WeekRunResult = RpcResult & {
  skipped?: boolean;
  week_start?: string;
  status?: "listo" | "fallido" | "sin_datos";
  proposals?: number;
  purchases?: number;
  note?: string | null;
  mail?: { sent: number; reason: string | null } | null;
};

/** Llama a la Edge Function `ai-weekly` con la sesión del dueño (H23b, regla S14). */
async function aiWeekly<T extends RpcResult>(
  body: Record<string, unknown>
): Promise<{ result: T | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke("ai-weekly", { body });
  return { result: (data as T | null) ?? null, error };
}

/** Prepara la semana en curso ahora; con `force`, la rehace aunque ya esté lista. */
export async function prepareWeekNow(
  force: boolean
): Promise<{ result: WeekRunResult | null; error: unknown }> {
  return aiWeekly<WeekRunResult>({ action: "run", force });
}

/** Pide a la IA el guion de una propuesta aprobada (con cupo semanal). */
export async function writeProposalScript(id: string): Promise<ServiceResult> {
  return aiWeekly<RpcResult>({ action: "script", proposal_id: id });
}

/** Pide a la IA una variante de una propuesta (con cupo semanal). */
export async function requestProposalVariant(id: string): Promise<ServiceResult> {
  return aiWeekly<RpcResult>({ action: "variant", proposal_id: id });
}

/** Marca una compra sugerida como comprada, descartada o de nuevo sugerida (`ai_mark_purchase`). */
export async function markPurchase(
  id: string,
  status: "sugerida" | "comprada" | "descartada"
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_mark_purchase", {
    p_id: id,
    p_status: status,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * B8.6: lo que responde una Edge Function; con un HTTP de error, su cuerpo
 * `{ok:false, …}` si lo trae (así se ve el mensaje del servidor tal cual).
 */
async function invokeResult(
  name: string,
  body: Record<string, unknown>
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.functions.invoke(name, { body });
  if (!error) return { result: (data as RpcResult | null) ?? null, error: null };
  const response = (error as { context?: Response }).context;
  const parsed = (await response?.json().catch(() => null)) as RpcResult | null;
  return parsed?.ok === false ? { result: parsed, error: null } : { result: null, error };
}

/** Pide a Google una imagen para una escena del guion (Edge Function `ai-media`, con cupo). */
export async function requestImage(
  proposalId: string,
  sceneIndex: number
): Promise<ServiceResult> {
  return invokeResult("ai-media", {
    action: "generate",
    proposal_id: proposalId,
    scene_index: sceneIndex,
  });
}

/** La casilla «El plato se ve igual al real» de una imagen lista (`ai_media_mark_real`). */
export async function markMediaReal(id: string, value: boolean): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_media_mark_real", {
    p_id: id,
    p_value: value,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Descarta una imagen con su motivo (`ai_discard_media`; R6: se marca, no se borra). */
export async function discardMedia(id: string, reason: string): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_discard_media", {
    p_id: id,
    p_reason: reason,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Confirma que la publicación lleva la etiqueta «Hecho con IA» (`ai_confirm_label`). */
export async function confirmAiLabel(proposalId: string): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("ai_confirm_label", { p_id: proposalId });
  return { result: (data as RpcResult | null) ?? null, error };
}
