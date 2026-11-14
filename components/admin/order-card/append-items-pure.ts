import { errorKey, friendlyError, type ErrorKey } from "@/lib/errors";
import type { ServiceResult } from "@/lib/services/settings";
import type { Order, OrderItem, OrderStatus, RpcResult } from "@/lib/types";

/**
 * «Agregar platos» a un ticket sin cobrar (F-247, pedido del dueño del
 * 28-oct): lo que la tarjeta y su cuadro resuelven sin la base. Si una orden
 * admite platos lo decide la base (`order_accepts_items`), nunca este módulo.
 */

/** Desde este tiempo después de crear la orden, una línea nueva se marca «Agregado». */
const ADDED_LATER_MS = 60_000;
/** La marca sirve mientras la cocina la prepara; servida o cerrada, ya no es «lo nuevo». */
const IN_KITCHEN: readonly OrderStatus[] = ["nueva", "preparando"];

/**
 * La línea llegó después de crear la orden («Agregar platos»): la tarjeta la
 * marca para que la cocina vea lo nuevo (una orden servida que recibe platos
 * vuelve a «preparando»). La hora es la de la base (`order_items(*)` trae
 * `created_at`, aunque `OrderItem` no la declare); sin una hora válida, no se
 * marca. Solo un plato normal (la cortesía ya dice «Cortesía») y nunca en una
 * reserva: ahí pasar porciones a otra cuenta también crea una línea, y no es
 * nueva para la cocina.
 */
export function addedAfterCreation(
  order: Pick<Order, "created_at" | "order_type" | "status">,
  line: OrderItem & { created_at?: string | null }
): boolean {
  if (
    order.order_type === "reserva" ||
    !IN_KITCHEN.includes(order.status) ||
    (line.line_kind ?? "normal") !== "normal"
  ) {
    return false;
  }
  const lineAt = Date.parse(line.created_at ?? "");
  const orderAt = Date.parse(order.created_at);
  return (
    Number.isFinite(lineAt) &&
    Number.isFinite(orderAt) &&
    lineAt - orderAt > ADDED_LATER_MS
  );
}

/** Por qué no se agregaron los platos y cómo avisarlo. */
export interface AppendFailure {
  /** El texto del aviso: el `message` de la base tal cual, o uno amable. */
  message: string;
  /** Se acabó algo (out_of_stock): el aviso dura más, para leer qué. */
  outOfStock: boolean;
  /**
   * La orden cambió en otra pantalla (cobrada, cancelada, otra etapa) o no se
   * sabe si la base agregó los platos: la lista se pone al día.
   */
  stale: boolean;
}

/** Los textos del aviso: el genérico y el de cuando no se sabe si se agregaron. */
export interface AppendTexts {
  failed: string;
  unknown: string;
}

/**
 * Errores técnicos tras los que no se sabe si la base agregó los platos: la
 * red (la respuesta pudo perderse después de guardar) y lo que no se
 * clasifica (un 5xx). Los demás (la sesión vencida, sin permiso, el límite
 * de intentos, un rechazo redactado) no llegaron a agregar nada.
 */
const UNKNOWN_OUTCOME: ReadonlySet<ErrorKey | null> = new Set<ErrorKey | null>([
  "network",
  "default",
]);

/**
 * null si la base agregó los platos. Un `{ok:false}` muestra el `message` de
 * la base sin reescribirlo. Un error técnico nunca muestra el texto crudo del
 * servidor (C6). Si con él no se sabe si se agregaron (sin respuesta, o la
 * red), `unknown` pide revisar la orden y la lista se pone al día: agregar no
 * tiene clave de idempotencia y un reintento a ciegas los sumaría dos veces
 * (revisión de F-247). Si no, `friendlyError` con `failed`.
 */
export function appendFailure(
  { result, error }: ServiceResult,
  texts: AppendTexts
): AppendFailure | null {
  if (error)
    return UNKNOWN_OUTCOME.has(errorKey(error))
      ? { message: texts.unknown, outOfStock: false, stale: true }
      : { message: friendlyError(error, texts.failed), outOfStock: false, stale: false };
  if (!result) return { message: texts.unknown, outOfStock: false, stale: true };
  if (result.ok) return null;
  return {
    message: result.message || texts.failed,
    outOfStock: result.error === "out_of_stock",
    stale: result.error === "invalid_state" || result.error === "not_found",
  };
}

/** El total nuevo de la orden que devuelve la base al agregar; null si no vino. */
export function appendedTotal(result: RpcResult | null): number | null {
  if (!result?.ok) return null;
  const total = result.total;
  return typeof total === "number" && Number.isFinite(total) ? total : null;
}
