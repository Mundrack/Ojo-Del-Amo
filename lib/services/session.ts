import { loadBrowserClient } from "@/lib/supabase/lazy-client";

/**
 * Cierra la sesión solo en este aparato (scope «local»): el celular o la
 * computadora donde la persona tocó «Salir». Las demás sesiones abiertas de
 * la misma cuenta siguen activas, como en cualquier app. Si la red falla, el
 * cliente borra igual la sesión guardada en este navegador.
 */
export async function signOutThisDevice(): Promise<void> {
  const supabase = await loadBrowserClient();
  await supabase.auth.signOut({ scope: "local" });
}
