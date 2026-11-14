import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import {
  activeConsents,
  parseLoyaltyMember,
  type ConsentPurpose,
  type ConsentState,
  type LoyaltyMember,
} from "@/lib/loyalty-pure";
import type { ServiceResult } from "@/lib/services/rpc";
import type { RpcResult } from "@/lib/types";

/**
 * Clientes frecuentes (H16): todas las llamadas a Supabase del programa
 * viven aquí. Las RPC devuelven {ok:false, error, message}; quien llama
 * revisa `error` y `result.ok` y muestra el `message` del servidor.
 */

/** Finalidades vigentes de la cuenta con sesión (RLS: el titular ve lo suyo). */
export async function fetchMyConsents(): Promise<{
  state: ConsentState;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase
    .from("customer_consents")
    .select("purpose, withdrawn_at");
  return { state: activeConsents(data), error };
}

/** Da o retira una finalidad (`set_my_consent`). Retirar se puede siempre. */
export async function setMyConsent(
  purpose: ConsentPurpose,
  granted: boolean
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("set_my_consent", {
    p_purpose: purpose,
    p_granted: granted,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

type MemberResult = RpcResult & { member?: unknown };

function withMember(
  data: unknown
): (RpcResult & { member: LoyaltyMember | null }) | null {
  const payload = data as MemberResult | null;
  if (!payload) return null;
  return { ...payload, member: parseLoyaltyMember(payload.member) };
}

/** Registro en el local con el formulario firmado (solo admin por dentro). */
export async function registerLoyaltyMember(input: {
  name: string;
  cedula: string;
  promotions: boolean;
  formSigned: boolean;
}): Promise<ServiceResult<RpcResult & { member: LoyaltyMember | null }>> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("register_loyalty_member", {
    p_name: input.name,
    p_cedula: input.cedula,
    p_promotions: input.promotions,
    p_form_signed: input.formSigned,
  });
  return { result: withMember(data), error };
}

/** Busca por cédula; `member` null si no está o retiró su consentimiento. */
export async function findLoyaltyMember(
  cedula: string
): Promise<ServiceResult<RpcResult & { member: LoyaltyMember | null }>> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("find_loyalty_member", { p_cedula: cedula });
  return { result: withMember(data), error };
}

/** Retira una finalidad de un miembro del local (solo admin por dentro). */
export async function withdrawMemberConsent(
  memberId: string,
  purpose: ConsentPurpose
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("withdraw_member_consent", {
    p_member_id: memberId,
    p_purpose: purpose,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
