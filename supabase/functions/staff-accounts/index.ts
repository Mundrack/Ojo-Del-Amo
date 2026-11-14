// Edge Function `staff-accounts` (G04, DR33): crea y administra las cuentas
// del personal. Es el único lugar que usa la clave secreta de Supabase
// (SUPABASE_SERVICE_ROLE_KEY, que Supabase inyecta: nunca está en Vercel ni
// en el repo).
//
// Orden fijo de cada acción:
//   1. staff_account_authorize con el JWT de quien llama: la base valida el
//      permiso (staff.manage, staff.reset_password…) y la entrada;
//   2. recién entonces la clave secreta toca Auth;
//   3. staff_account_complete (solo service_role) cierra y deja la bitácora;
//      su resultado se revisa en las tres acciones que lo llaman (crear,
//      restablecer y la primera contraseña, F-332): si no cerró, la acción
//      falla y la contraseña temporal no se entrega.
// La contraseña temporal se devuelve una sola vez y no se guarda ni se
// registra en ningún log.
import { createClient } from "jsr:@supabase/supabase-js@2.117.3";
import { passwordProblem, temporaryPassword } from "./password.ts";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

const ACTIONS = [
  "create",
  "reset_password",
  "suspend",
  "reactivate",
  "terminate",
  "first_password",
] as const;
type Action = (typeof ACTIONS)[number];

/** Bloqueo «indefinido» de Auth al suspender o dar de baja (100 años). */
const BAN_FOREVER = "876000h";

// El panel llama con el token en la cabecera (no hay cookies): abrir CORS
// no da acceso a nadie que no tenga ya una sesión válida.
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

const fail = (error: string, message: string, status = 200) =>
  reply({ ok: false, error, message }, status);

interface Authorized {
  ok: boolean;
  member_id?: string;
  user_id?: string;
  email?: string;
  full_name?: string;
  actor?: string;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("forbidden", "Inicia sesión.", 401);

  let body: { action?: unknown; payload?: unknown };
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  const action = body.action as Action;
  if (!ACTIONS.includes(action)) return fail("invalid_input", "Acción no válida.", 400);
  const payload =
    body.payload && typeof body.payload === "object" && !Array.isArray(body.payload)
      ? (body.payload as Record<string, unknown>)
      : {};

  // La contraseña nueva no viaja a la base: se revisa aquí y va solo a Auth.
  const chosen = action === "first_password" ? payload.password : undefined;
  if (action === "first_password") {
    const problem = passwordProblem(chosen);
    if (problem) return fail("invalid_input", problem);
  }
  const { password: _omit, ...forDb } = payload;

  // 1) La base decide con el JWT de quien llama.
  const asCaller = createClient(URL, ANON_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await asCaller.rpc("staff_account_authorize", {
    p_action: action,
    p: forDb,
  });
  // Sin sesión de usuario (por ejemplo, con la clave pública) la base niega
  // la función: es un 401, no un fallo del servidor.
  if (error?.code === "42501") return fail("forbidden", "Inicia sesión.", 401);
  if (error) return fail("server_error", "No se pudo validar la petición.", 500);
  const allowed = data as Authorized & { error?: string; message?: string };
  if (!allowed?.ok) return reply(allowed ?? { ok: false, error: "forbidden" });

  // 2) Recién ahora, la clave secreta.
  const admin = createClient(URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const complete = (step: string, user: string | null) =>
    admin.rpc("staff_account_complete", {
      p_action: step,
      p_member: allowed.member_id,
      p_user: user,
      p_actor: allowed.actor,
    });

  if (action === "create") {
    const temporary = temporaryPassword();
    const created = await admin.auth.admin.createUser({
      email: allowed.email,
      password: temporary,
      email_confirm: true,
      user_metadata: { full_name: allowed.full_name },
    });
    if (created.error || !created.data.user) {
      await complete("abort", null);
      const taken = created.error?.code === "email_exists";
      return fail(
        taken ? "duplicate" : "auth_error",
        taken
          ? "Ese correo ya tiene una cuenta."
          : "No se pudo crear la cuenta. Intenta de nuevo."
      );
    }
    const done = await complete("create", created.data.user.id);
    if (done.error || !done.data?.ok) {
      await admin.auth.admin.deleteUser(created.data.user.id);
      await complete("abort", null);
      return fail(
        "server_error",
        "No se pudo terminar el alta. No quedó ninguna cuenta."
      );
    }
    return reply({
      ok: true,
      member_id: allowed.member_id,
      temporary_password: temporary,
    });
  }

  if (action === "reset_password") {
    const temporary = temporaryPassword();
    const updated = await admin.auth.admin.updateUserById(allowed.user_id ?? "", {
      password: temporary,
    });
    if (updated.error) return fail("auth_error", "No se pudo restablecer la contraseña.");
    const done = await complete("reset_password", allowed.user_id ?? null);
    if (done.error || !done.data?.ok) {
      // F-332: Auth ya cambió la contraseña, pero la base no cerró el paso
      // (sin must_change_password ni bitácora). La temporal no sale de aquí:
      // nadie la conoce, y quien la pidió la restablece otra vez.
      return fail(
        "server_error",
        "La contraseña se cambió pero no se pudo registrar el restablecimiento. Nadie recibió la temporal: vuelve a restablecerla."
      );
    }
    return reply({
      ok: true,
      member_id: allowed.member_id,
      temporary_password: temporary,
    });
  }

  if (action === "first_password") {
    const updated = await admin.auth.admin.updateUserById(allowed.user_id ?? "", {
      password: chosen as string,
    });
    if (updated.error) {
      const weak =
        updated.error.code === "weak_password" || updated.error.code === "same_password";
      return fail(
        "invalid_input",
        weak
          ? "Elige una contraseña más segura y distinta de la temporal."
          : "No se pudo cambiar la contraseña."
      );
    }
    const done = await complete("first_password", allowed.user_id ?? null);
    if (done.error || !done.data?.ok)
      return fail("server_error", "No se pudo terminar el cambio.");
    return reply({ ok: true });
  }

  // suspend, terminate y reactivate: la base ya cortó (o devolvió) el
  // acceso; Auth bloquea o desbloquea el ingreso.
  const ban = action === "reactivate" ? "none" : BAN_FOREVER;
  const banned = await admin.auth.admin.updateUserById(allowed.user_id ?? "", {
    ban_duration: ban,
  });
  if (banned.error) {
    return fail(
      "auth_error",
      action === "reactivate"
        ? "La ficha quedó activa, pero Auth no desbloqueó el ingreso. Intenta de nuevo."
        : "La base ya cortó el acceso, pero Auth no bloqueó el ingreso. Intenta de nuevo."
    );
  }
  return reply({ ok: true, member_id: allowed.member_id });
});
