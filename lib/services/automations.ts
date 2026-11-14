import {
  strongRpc,
  withStrongAuth,
  type StrongActionResult,
  type StrongCredentials,
} from "@/lib/services/strong-auth";

/**
 * Configuración → Automatizaciones (fila 2.5): el dueño pausa, reanuda o
 * cambia la hora de una tarea de pg_cron. La base decide todo
 * (`set_automation`: el dueño, la reautenticación de los últimos 5 minutos
 * con su app, el motivo, lo que admite cada tarea y la bitácora); aquí solo
 * se reautentica en un cliente aparte y se manda el pedido con él.
 */

/** Lo que el dueño pide: el horario va en UTC, ya convertido desde Quito. */
export interface AutomationChange {
  jobname: string;
  action: "pause" | "resume" | "schedule";
  schedule?: string;
  reason: string;
}

/** Reautentica y cambia la automatización; devuelve el paso que falló o la respuesta de la base. */
export function changeAutomation(
  change: AutomationChange,
  credentials: StrongCredentials
): Promise<StrongActionResult> {
  return withStrongAuth(credentials, (client) =>
    strongRpc(client, "set_automation", { p: { ...change } })
  );
}
