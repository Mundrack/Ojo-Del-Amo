import { friendlyError } from "@/lib/errors";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { Database, Json } from "@/lib/database.types";
import type { IsolatedClient } from "@/lib/services/isolated-auth";
import type { RpcResult } from "@/lib/types";

/**
 * La puerta de las RPC del navegador (D108, F-357). El nombre y los
 * argumentos salen de los tipos generados (`lib/database.types.ts`, con
 * `npm run types:gen`): una RPC que no existe, un argumento que falta, que
 * sobra o que cambió de tipo no compila. La base valida y decide; quien
 * llama revisa `error` y `result.ok` y muestra el `message` del servidor tal
 * cual (`failureMessage`, regla de CLAUDE.md y C5 de docs/00).
 */
type Functions = Database["public"]["Functions"];

/** El nombre de una RPC de `public`. */
export type RpcName = Extract<keyof Functions, string>;

/** Los argumentos de una RPC, como los generó `types:gen`. */
export type RpcArgs<F extends RpcName> = Functions[F]["Args"];

/**
 * Las RPC que devuelven jsonb: las únicas que pueden responder `{ok, …}` o
 * `{ok:false, error, message}`. Una que devuelve un número, un booleano o
 * filas no pasa por aquí.
 */
export type JsonRpcName = {
  [K in RpcName]: [Json] extends [Functions[K]["Returns"]] ? K : never;
}[RpcName];

/** La respuesta de la base (o null) y el error de PostgREST o de la red, tal cual. */
export interface ServiceResult<T = RpcResult> {
  result: T | null;
  error: unknown;
}

/** El cliente del navegador o uno aislado (reautenticación fuerte, autorización). */
type RpcClient = Awaited<ReturnType<typeof loadBrowserClient>> | IsolatedClient;

/** `null` si salió bien; si no, el mensaje del servidor o, si falló la red, el amable. */
export function failureMessage({ result, error }: ServiceResult): string | null {
  if (!error && result?.ok) return null;
  return result && !result.ok ? result.message : friendlyError(error);
}

/**
 * Una RPC con el cliente que se le da (el aislado de `strong-auth.ts` o de
 * `authorize.ts`). No atrapa: si algo lanza, quien llama decide (por
 * ejemplo, `withStrongAuth` responde `network`).
 */
export async function rpcWith<F extends JsonRpcName>(
  client: RpcClient,
  fn: F,
  args: RpcArgs<F>
): Promise<ServiceResult> {
  const { data, error } = await client.rpc(fn, args);
  // El generador escribe jsonb como `Json`; la forma {ok, …} es el contrato
  // de las RPC del proyecto (CLAUDE.md), que no puede deducir.
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Una RPC con el cliente del navegador (la sesión del panel o de la web). */
export async function callRpc<F extends JsonRpcName>(
  fn: F,
  args: RpcArgs<F>
): Promise<ServiceResult> {
  return rpcWith(await loadBrowserClient(), fn, args);
}
