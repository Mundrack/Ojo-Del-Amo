/**
 * La sesión de admin de los scripts que trabajan con la cuenta del dueño
 * (`i18n:carta`, H10; `i18n:completar`, B7.6): el cliente de Supabase con la
 * clave pública, nunca la de `service_role` (RLS y la Edge Function mandan),
 * y la forma que pide `signInAsAdmin` (lib/translate/menu-script.ts).
 */
import { createClient } from "@supabase/supabase-js";

function fail(error) {
  throw new Error(error.message ?? String(error));
}

/**
 * Pide un dato sin mostrarlo en la terminal (la contraseña; revisión
 * adversaria de B7). `_writeToOutput` es la salida interna de readline: si
 * una versión de Node no la tiene, el dato se ve como antes.
 */
export async function askHidden(rl, question) {
  process.stdout.write(question);
  const original = rl._writeToOutput;
  rl._writeToOutput = () => {};
  try {
    return await rl.question("");
  } finally {
    rl._writeToOutput = original;
    process.stdout.write("\n");
  }
}

/**
 * Cierra solo la sesión del script. `signOut()` sin más cierra la del dueño
 * en todos sus equipos (el alcance «global» de Supabase): el panel abierto en
 * el local o en el teléfono se caería (revisión adversaria de B7).
 */
export async function endSession(supabase) {
  await supabase.auth.signOut({ scope: "local" });
}

/** El cliente contra `url` con la clave pública y los pasos para entrar como admin (con la app autenticadora si la hay). */
export function adminSession(url, anonKey) {
  const supabase = createClient(url, anonKey, { auth: { persistSession: false } });
  const auth = {
    async signIn(email, password) {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) fail(error);
    },
    async hasSecondFactor() {
      const { data, error } = await supabase.auth.mfa.listFactors();
      if (error) fail(error);
      return (data?.totp ?? []).some((f) => f.status === "verified");
    },
    async verifyCode(code) {
      const { data } = await supabase.auth.mfa.listFactors();
      const factor = (data?.totp ?? []).find((f) => f.status === "verified");
      const { error } = await supabase.auth.mfa.challengeAndVerify({
        factorId: factor.id,
        code,
      });
      if (error) fail(error);
    },
    async isAdmin() {
      const { data, error } = await supabase.rpc("is_admin");
      if (error) fail(error);
      return data === true;
    },
  };
  return { supabase, auth };
}
