/**
 * Línea de tiempo del seguimiento (H31b), sin React: qué pasos tiene cada
 * tipo de pedido y en cuál va según su estado. Las claves son las de
 * `tracking.steps` en `messages/*.json`.
 */
export type StepKey =
  | "received"
  | "preparing"
  | "on_the_way"
  | "delivered"
  | "ready_for_pickup"
  | "at_your_table";

export interface TimelineStep {
  key: StepKey;
  /** Ya pasó. */
  done: boolean;
  /** Es el paso actual. */
  current: boolean;
  /** Es el último paso y ya se llegó: el pedido terminó. */
  finished: boolean;
}

/** Pasos según el tipo de pedido (la reserva no tiene línea de tiempo). */
export function stepsFor(orderType: string): StepKey[] {
  if (orderType === "domicilio")
    return ["received", "preparing", "on_the_way", "delivered"];
  if (orderType === "para_llevar")
    return ["received", "preparing", "ready_for_pickup", "delivered"];
  return ["received", "preparing", "at_your_table"];
}

/** Índice del paso actual según el estado de cocina. */
export function stepIndex(status: string, stepCount: number): number {
  switch (status) {
    case "preparando":
      return 1;
    case "motorizado":
    case "retirada":
      return 2;
    case "entregado":
    case "pagada": // estado viejo
      return stepCount - 1;
    default:
      // «nueva», «pendiente» (viejo) o uno desconocido: recién recibido.
      return 0;
  }
}

/** Pasos con su marca de hecho, actual y terminado. */
export function timeline(orderType: string, status: string): TimelineStep[] {
  const keys = stepsFor(orderType);
  const active = stepIndex(status, keys.length);
  return keys.map((key, i) => ({
    key,
    done: i < active,
    current: i === active,
    finished: i === active && i === keys.length - 1,
  }));
}
