import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Json } from "@/lib/database.types";
import type { AccountDeletion } from "@/lib/account-deletion-pure";
import {
  NO_ALLERGENS,
  parseMyAllergens,
  type MyAllergens,
} from "@/lib/my-allergens-pure";
import type { Allergen, RpcResult } from "@/lib/types";

/**
 * «Mi cuenta» desde el navegador de la persona (H31b): rectificación,
 * consentimiento, acceso y supresión (LOPDP). RLS deja a cada uno tocar solo
 * su perfil; `consent_at` lo fija la base (`guard_profile`) y las dos RPC
 * existen desde la Fase 4.
 */
export interface ProfileChanges {
  full_name: string;
  phone: string | null;
  cedula: string | null;
}

/** Rectificación: nombre, teléfono y cédula del propio perfil (la base valida la cédula). */
export async function updateMyProfile(
  id: string,
  changes: ProfileChanges
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase.from("profiles").update(changes).eq("id", id);
  return { error };
}

/** Acepta la versión vigente de la política; la fecha la pone la base. */
export async function acceptPrivacyPolicy(
  id: string,
  version: string
): Promise<{ error: unknown }> {
  const supabase = await loadBrowserClient();
  const { error } = await supabase
    .from("profiles")
    .update({ consent_version: version })
    .eq("id", id);
  return { error };
}

/** Todo lo que la base guarda de la persona (`export_my_data`). */
export async function exportMyData(): Promise<{ data: Json | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("export_my_data");
  return { data: data ?? null, error };
}

/**
 * Anonimiza sus pedidos y borra la cuenta (`delete_my_account`); si sale bien,
 * cierra la sesión. El resultado trae, si quedan, cuántas facturas se
 * conservan y el aviso de la base (F-369).
 */
export async function deleteMyAccount(): Promise<{
  result: RpcResult<AccountDeletion> | null;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("delete_my_account");
  const result = (data as RpcResult<AccountDeletion> | null) ?? null;
  if (!error && result?.ok) await supabase.auth.signOut();
  return { result, error };
}

/** 6.5 (B6.3): las alergias guardadas en la propia cuenta (`get_my_allergens`). */
export async function getMyAllergens(): Promise<MyAllergens> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.rpc("get_my_allergens");
    return error ? NO_ALLERGENS : parseMyAllergens(data);
  } catch {
    return NO_ALLERGENS;
  }
}

/** Guarda las alergias de la cuenta con la autorización (dato de salud). */
export async function saveMyAllergens(
  allergens: Allergen[],
  consent: boolean
): Promise<{ result: RpcResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("save_my_allergens", {
    p: { allergens, consent },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Revoca: borra en el acto las alergias guardadas (`forget_my_allergens`). */
export async function forgetMyAllergens(): Promise<{
  result: RpcResult | null;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("forget_my_allergens");
  return { result: (data as RpcResult | null) ?? null, error };
}
