import { loadBrowserClient, loadIsolatedClient } from "@/lib/supabase/lazy-client";
import {
  rpcWith,
  type JsonRpcName,
  type RpcArgs,
  type ServiceResult,
} from "@/lib/services/rpc";
import { closeIsolated, type IsolatedClient } from "@/lib/services/isolated-auth";
import {
  authFailure,
  ownerFactor,
  sessionFailure,
  type OwnerFactor,
  type StrongAuthFailure,
} from "@/lib/strong-auth-pure";

/**
 * Reautenticación fuerte (fila 2.5 del plan de la fase 2): antes de cambiar
 * una automatización o algo que mueve el IVA o un valor legal, la base exige
 * que la sesión haya puesto la contraseña y el código de la app más vieja de
 * la cuenta hace menos de 5 minutos (`recent_strong_auth`, migración
 * 20261015100000). Este módulo lo cumple con la API de Supabase Auth en un
 * cliente APARTE, en memoria (revisión adversaria REAUTH-01/02): entra con la
 * contraseña y pasa el código ahí, llama la RPC con ESE cliente y al final
 * cierra esa sesión. La del navegador no se toca: si el código falla, el
 * panel y las otras pestañas siguen igual, y «Salir» sigue cerrando la sesión
 * de siempre.
 */

/** El cliente aislado con el que sale la RPC (su JWT trae la reautenticación). */
export type StrongClient = IsolatedClient;

/** Lo que pide el cuadro: la contraseña de la cuenta y el código de la app. */
export interface StrongCredentials {
  password: string;
  code: string;
}

/** Lo que hace el cuadro al confirmar: reautentica y llama a la base con el motivo. */
export type StrongRun = (input: {
  reason: string;
  credentials: StrongCredentials;
}) => Promise<StrongActionResult>;

/** El paso que falló antes de llegar a la base, o la respuesta de la base. */
export type StrongActionResult =
  { failure: StrongAuthFailure } | { response: ServiceResult };

/**
 * Cómo está la app autenticadora de la cuenta (lo que muestra el cuadro al
 * abrirse); `others` son las demás apps verificadas, que el cuadro avisa.
 */
export type FactorCheck =
  | { status: "ok" | "too_new"; readyAtMs: number; others: number }
  | { status: "missing" | "error" };

/** La app que acepta la base, «none» si no hay o por qué no se pudo leer. Nunca lanza. */
async function readOwnerFactor(): Promise<OwnerFactor | "none" | StrongAuthFailure> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.auth.mfa.listFactors();
    if (error || !data) return sessionFailure(error) ?? "network";
    return ownerFactor(data.all) ?? "none";
  } catch {
    return "network";
  }
}

/**
 * La app de la cuenta para el cuadro (REAUTH-04): sin red es `error` (el
 * cuadro ofrece volver a comprobar), no «no tienes app»; una registrada hace
 * menos de 24 horas es `too_new`, con la hora desde la que la base la acepta;
 * `others` cuenta las demás apps verificadas. Nunca lanza.
 */
export async function checkStrongFactor(nowMs = Date.now()): Promise<FactorCheck> {
  const factor = await readOwnerFactor();
  if (factor === "none") return { status: "missing" };
  if (typeof factor === "string") return { status: "error" };
  return {
    status: factor.readyAtMs > nowMs ? "too_new" : "ok",
    readyAtMs: factor.readyAtMs,
    others: factor.others,
  };
}

/** El correo de la sesión del navegador (que no se toca), o por qué no. Nunca lanza. */
async function sessionEmail(): Promise<
  { email: string } | { failure: StrongAuthFailure }
> {
  try {
    const supabase = await loadBrowserClient();
    const { data, error } = await supabase.auth.getSession();
    if (error) return { failure: sessionFailure(error) ?? "network" };
    const email = data.session?.user.email;
    return email ? { email } : { failure: "no_session" };
  } catch {
    return { failure: "network" };
  }
}

/**
 * En el cliente aislado: entra con la contraseña (sesión nueva, `amr` con
 * `password` de ahora, aal1) y pasa el código de la app (`amr` con `totp`,
 * aal2 y esa app como factor de la sesión). null si salió bien.
 */
async function reauthenticate(
  client: StrongClient,
  email: string,
  factorId: string,
  c: StrongCredentials
): Promise<StrongAuthFailure | null> {
  const signIn = await client.auth.signInWithPassword({ email, password: c.password });
  const passwordFailure = authFailure(signIn.error, "password");
  if (passwordFailure) return passwordFailure;
  const challenge = await client.auth.mfa.challenge({ factorId });
  if (challenge.error || !challenge.data) {
    return authFailure(challenge.error, "code") ?? "network";
  }
  const verify = await client.auth.mfa.verify({
    factorId,
    challengeId: challenge.data.id,
    code: c.code,
  });
  return authFailure(verify.error, "code");
}

/**
 * Reautentica en un cliente aislado y, solo si salió bien, ejecuta la acción
 * con ESE cliente (una RPC que exige `recent_strong_auth`). Siempre cierra la
 * sesión aislada al final, haya salido bien o no. Quien llama muestra el
 * `message` de la base tal cual. Nunca lanza.
 */
export async function withStrongAuth(
  c: StrongCredentials,
  action: (client: StrongClient) => Promise<ServiceResult>
): Promise<StrongActionResult> {
  const session = await sessionEmail();
  if ("failure" in session) return session;
  const factor = await readOwnerFactor();
  if (factor === "none") return { failure: "no_factor" };
  if (typeof factor === "string") return { failure: factor };
  let client: StrongClient;
  try {
    client = await loadIsolatedClient();
  } catch {
    return { failure: "network" };
  }
  try {
    const failure = await reauthenticate(client, session.email, factor.id, c);
    if (failure) return { failure };
    return { response: await action(client) };
  } catch {
    return { failure: "network" };
  } finally {
    await closeIsolated(client);
  }
}

/**
 * Una RPC con el cliente aislado; devuelve la respuesta de la base o el error
 * de red. El nombre y los argumentos, de los tipos generados (D108).
 */
export function strongRpc<F extends JsonRpcName>(
  client: StrongClient,
  fn: F,
  args: RpcArgs<F>
): Promise<ServiceResult> {
  return rpcWith(client, fn, args);
}
