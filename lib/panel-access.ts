import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import type { PanelAccess } from "@/lib/panel-sections-pure";

/**
 * La barrera del panel (H31b, solo servidor). Quién es admin lo decide la
 * base (`profiles.role`, `is_admin()`), nunca una cabecera ni el navegador
 * (docs/12, SEC-02).
 */

/** Rol y correo del perfil, para el layout del panel. */
export async function loadPanelProfile(
  userId: string
): Promise<{ role: string; email: string | null } | null> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("profiles")
    .select("role, email")
    .eq("id", userId)
    .single();
  return data;
}

/** Rol de la sesión actual según la base (login único, G01); null sin sesión. */
export async function loadSignedInRole(): Promise<{ role: string | null } | null> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return null;
  const { data } = await supabase
    .from("profiles")
    .select("role")
    .eq("id", user.id)
    .maybeSingle();
  return { role: data?.role ?? null };
}

/** true solo con sesión y si la base responde que es admin. */
export async function isSignedInAdmin(): Promise<boolean> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return false;
  const { data } = await supabase.rpc("is_admin");
  return data === true;
}

/**
 * Lo que la sesión puede hacer en el panel (G03): `my_permissions` decide.
 * Una sola lectura por petición (`cache`). Si la base falla, nada. Desde
 * G03b trae también `next_change_at`: cuándo vence o empieza por reloj el
 * próximo rol o permiso temporal (el vigilante del panel vuelve a preguntar
 * en ese momento).
 */
export const loadPanelAccess = cache(
  async (): Promise<PanelAccess & { next_change_at: string | null }> => {
    const supabase = await createClient();
    const { data, error } = await supabase.rpc("my_permissions");
    const r = data as {
      ok?: boolean;
      admin?: boolean;
      permissions?: string[];
      next_change_at?: string | null;
    } | null;
    if (error || !r?.ok) return { admin: false, permissions: [], next_change_at: null };
    return {
      admin: r.admin === true,
      permissions: r.permissions ?? [],
      next_change_at: r.next_change_at ?? null,
    };
  }
);
