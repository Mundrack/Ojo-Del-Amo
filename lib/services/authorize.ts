import { loadBrowserClient, loadIsolatedClient } from "@/lib/supabase/lazy-client";
import { closeIsolated, type IsolatedClient } from "@/lib/services/isolated-auth";
import { rpcWith, type RpcArgs, type ServiceResult } from "@/lib/services/rpc";
import {
  authFailure,
  sessionFailure,
  verifiedByAge,
  type StrongAuthFailure,
} from "@/lib/strong-auth-pure";

/**
 * La autorización de quien aprueba una acción sobre un pedido (filas 3.4 y
 * 3.5 del plan de la fase 2, D-d del bloque 3): revertir un cobro y, desde
 * P4, cancelar cobrado, anular, rehacer, dar una cortesía o quitar un plato.
 * La base exige la contraseña de quien autoriza de hace menos de 5 minutos
 * (`recent_password_auth`) y revisa SU permiso. En una caja compartida, el
 * gerente escribe su correo y su contraseña sin tocar la sesión del cajero:
 * se entra en un cliente aislado en memoria (como `strong-auth.ts`), se
 * llama la RPC con ESE cliente y al final se cierra esa sesión. Si la cuenta
 * tiene una app autenticadora (Supabase pide aal2), hace falta su código.
 */

/** Lo que se escribe en el cuadro: correo, contraseña y, si la cuenta lo pide, el código. */
export interface AuthorizerCredentials {
  email: string;
  password: string;
  code?: string;
}

/** Por qué no se pudo autorizar; `needs_code`: la cuenta tiene app y falta su código. */
export type AuthorizeFailure = StrongAuthFailure | "needs_code";

/** El paso que falló antes de llegar a la base, o la respuesta de la base (con lo que agregue la acción). */
export type AuthorizeOutcome<T extends ServiceResult = ServiceResult> =
  { failure: AuthorizeFailure } | { response: T };

/**
 * Si la cuenta tiene app (Supabase sube la sesión a aal2), pasa el código de
 * su app TOTP verificada más vieja. null si salió bien o no hacía falta.
 */
async function secondFactor(
  client: IsolatedClient,
  code: string | undefined
): Promise<AuthorizeFailure | null> {
  const level = await client.auth.mfa.getAuthenticatorAssuranceLevel();
  if (level.error || !level.data) return sessionFailure(level.error) ?? "network";
  if (level.data.nextLevel !== "aal2" || level.data.currentLevel === "aal2") return null;
  if (!code) return "needs_code";
  const factors = await client.auth.mfa.listFactors();
  if (factors.error || !factors.data) return sessionFailure(factors.error) ?? "network";
  const totp = verifiedByAge(factors.data.all).find((f) => f.factor_type === "totp");
  if (!totp) return "no_factor";
  const challenge = await client.auth.mfa.challenge({ factorId: totp.id });
  if (challenge.error || !challenge.data) {
    return authFailure(challenge.error, "code") ?? "network";
  }
  const verify = await client.auth.mfa.verify({
    factorId: totp.id,
    challengeId: challenge.data.id,
    code,
  });
  return authFailure(verify.error, "code");
}

/**
 * Entra como quien autoriza en un cliente aislado y, solo si salió bien,
 * ejecuta la acción con ESE cliente. Siempre cierra la sesión aislada al
 * final. Quien llama muestra el `message` de la base tal cual. Nunca lanza.
 */
export async function withAuthorizer<T extends ServiceResult>(
  c: AuthorizerCredentials,
  action: (client: IsolatedClient) => Promise<T>
): Promise<AuthorizeOutcome<T>> {
  let client: IsolatedClient;
  try {
    client = await loadIsolatedClient();
  } catch {
    return { failure: "network" };
  }
  try {
    const signIn = await client.auth.signInWithPassword({
      email: c.email.trim(),
      password: c.password,
    });
    const passwordFailure = authFailure(signIn.error, "password");
    if (passwordFailure) return { failure: passwordFailure };
    const factorFailure = await secondFactor(client, c.code);
    if (factorFailure) return { failure: factorFailure };
    return { response: await action(client) };
  } catch {
    return { failure: "network" };
  } finally {
    await closeIsolated(client);
  }
}

/** Las RPC que se confirman con la contraseña de quien autoriza (filas 3.4 y 3.5). */
export type AuthorizedRpcName =
  | "cancel_order"
  | "void_order"
  | "decide_refund"
  | "correct_order_item"
  | "add_courtesy_item"
  | "cancel_reservation"
  | "cancel_reservation_account"
  // B11.5: la devolución del anticipo y «No llegó».
  | "decide_reservation_refund"
  | "close_no_show_reservation"
  // D62: el plato registrado por error de una orden sin cobrar (solo el dueño).
  | "remove_unpaid_item";

/**
 * Una RPC con el cliente de quien autoriza; devuelve la respuesta de la base
 * o el error de red. Los argumentos, de los tipos generados (D108).
 */
export function authorizedRpc<F extends AuthorizedRpcName>(
  client: IsolatedClient,
  fn: F,
  args: RpcArgs<F>
): Promise<ServiceResult> {
  return rpcWith(client, fn, args);
}

/**
 * La cuenta en sesión en el panel (no se toca): su correo precarga el cuadro
 * y su id viaja como `requested_by` (quien pidió la acción, solo como dato).
 * null si no hay sesión o no se pudo leer. Nunca lanza.
 */
export async function panelSession(): Promise<{ email: string; userId: string } | null> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.auth.getSession();
    const user = data.session?.user;
    if (error || !user?.email) return null;
    return { email: user.email, userId: user.id };
  } catch {
    return null;
  }
}
