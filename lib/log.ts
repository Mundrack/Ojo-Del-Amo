/**
 * Registro de errores estructurado y sin datos personales (H04, docs/21).
 * Solo guarda el ámbito, el tipo de error, el `digest` que Next asigna (para
 * cruzarlo con los registros de Vercel) y un contexto con lista blanca. El
 * mensaje del error no se guarda: puede traer datos de una persona.
 *
 * Hasta que exista la cuenta de Sentry (DR8 de docs/21) va a la consola del
 * servidor o del navegador; Sentry se conectará aquí mismo.
 */
export interface LogContext {
  /** Id del pedido, si el error ocurrió con uno (nunca nombre ni teléfono). */
  orderId?: string;
  /** Código de error de negocio (`out_of_stock`, `invalid_input`…). */
  code?: string;
}

interface ErrorLike {
  name?: unknown;
  digest?: unknown;
}

/** Anota un error sin datos personales: ámbito, tipo, digest y el contexto permitido. */
export function logError(scope: string, error: unknown, context: LogContext = {}): void {
  const e = (error ?? {}) as ErrorLike;
  const entry = {
    level: "error",
    scope,
    name: typeof e.name === "string" ? e.name : "Error",
    ...(typeof e.digest === "string" ? { digest: e.digest } : {}),
    ...(context.orderId ? { orderId: context.orderId } : {}),
    ...(context.code ? { code: context.code } : {}),
    at: new Date().toISOString(),
  };
  console.error(JSON.stringify(entry));
}

/**
 * Anota una violación de la CSP «solo informar» (H32) como aviso, con los
 * campos ya reducidos por `parseCspReports` (sin datos de nadie).
 */
export function logCspViolation(violation: {
  directive: string;
  blocked: string;
  page: string;
  source: string;
}): void {
  console.warn(
    JSON.stringify({
      level: "warn",
      scope: "csp",
      ...violation,
      at: new Date().toISOString(),
    })
  );
}
