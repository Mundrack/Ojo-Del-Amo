import { createClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/database.types";
import { supabaseEnv } from "@/lib/env";

/** Prefijo de la clave de cada cliente aislado (en memoria, nunca la del panel). */
const STORAGE_PREFIX = "ojo-strong-auth";

/**
 * Un cliente de Supabase aparte para la reautenticación fuerte (fila 2.5,
 * revisión adversaria REAUTH-01/02): su sesión vive solo en memoria (sin
 * cookies ni localStorage, sin refrescarse sola, sin leer la URL y sin el
 * canal entre pestañas), así que entrar con la contraseña y pasar el código
 * en él no toca la sesión del navegador ni la de las otras pestañas. Cada uno
 * lleva su propia clave para que auth-js no lo confunda con otro. Quien lo usa
 * cierra su sesión (`signOut` con `scope: "local"`) y lo desarma (`dispose`)
 * al terminar. Solo para el navegador: se descarga aparte con
 * `loadIsolatedClient()` (`lib/supabase/lazy-client.ts`).
 */
export function createIsolatedClient() {
  const { url, anonKey } = supabaseEnv();
  return createClient<Database>(url, anonKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
      storageKey: `${STORAGE_PREFIX}-${crypto.randomUUID()}`,
    },
  });
}
