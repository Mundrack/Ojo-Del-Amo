import type { loadIsolatedClient } from "@/lib/supabase/lazy-client";

/**
 * Lo que comparten las dos maneras de confirmar con una contraseña en un
 * cliente de Supabase APARTE, en memoria (la sesión del navegador no se
 * toca): la reautenticación fuerte del dueño (`strong-auth.ts`, fila 2.5) y
 * la autorización de quien aprueba una acción sobre un pedido
 * (`authorize.ts`, filas 3.4 y 3.5).
 */

/** El cliente aislado con el que sale la RPC (su JWT trae la contraseña de ahora). */
export type IsolatedClient = Awaited<ReturnType<typeof loadIsolatedClient>>;

/**
 * Cierra la sesión del cliente aislado (Supabase Auth la revoca: su JWT deja
 * de servir para `recent_strong_auth` y `recent_password_auth` aunque no haya
 * vencido) y lo desarma. Nunca lanza: sin red, la sesión queda solo en la
 * memoria de este cliente.
 */
export async function closeIsolated(client: IsolatedClient): Promise<void> {
  await client.auth.signOut({ scope: "local" }).catch(() => undefined);
  await client.auth.dispose().catch(() => undefined);
}
