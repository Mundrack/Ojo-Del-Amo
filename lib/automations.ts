import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { parseAutomations, type Automation } from "@/lib/automation-list-pure";

/**
 * Configuración → Automatizaciones (fila 2.5, solo servidor): las tareas de
 * pg_cron con su horario, su estado y su última corrida (`list_automations`,
 * que solo responde al dueño). Nunca lanza: si la base falla o niega, anota
 * el error y devuelve `degraded: true`, para que la página avise en vez de
 * mostrar una lista vacía como si fuera real (regla C11). `readAtMs` es el
 * momento de la lectura: con él se calcula la próxima corrida de cada tarea.
 */
export async function loadAutomations(): Promise<{
  rows: Automation[];
  degraded: boolean;
  readAtMs: number;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("list_automations");
  if (error) logError("configuracion.automatizaciones", error);
  const payload = data as { ok?: boolean; data?: unknown } | null;
  return {
    rows: parseAutomations(payload?.data),
    degraded: !!error || payload?.ok !== true,
    readAtMs: Date.now(),
  };
}
