import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import type {
  LegalDetection,
  LegalParameter,
  LegalSourceHealth,
  LegalWatchCounts,
} from "@/lib/legal-params-pure";

/** ¿La sesión es del desarrollador de la plataforma? (G07; la base decide). */
export async function isPlatformAdmin(): Promise<boolean> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("is_platform_admin");
  if (error) logError("plataforma.acceso", error);
  return data === true;
}

/**
 * Todo lo que muestra la consola de la plataforma: el catálogo de
 * parámetros con sus versiones (G07). Solo el desarrollador (la base vuelve
 * a validarlo); un fallo deja `degraded` (regla C11).
 */
export async function loadPlatformParams(): Promise<{
  parameters: LegalParameter[];
  degraded: boolean;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("platform_params_overview");
  const result = data as { ok?: boolean; parameters?: LegalParameter[] } | null;
  if (error || !result?.ok) logError("plataforma.parametros", error ?? result);
  return { parameters: result?.parameters ?? [], degraded: !!error || !result?.ok };
}

/**
 * La bandeja del vigilante normativo (G08): las detecciones, la salud de
 * las fuentes y la última corrida. Solo el desarrollador; un fallo deja
 * `degraded` (regla C11). `readAtMs` es el momento de la lectura (como en
 * `loadAutomations`): con él se mide el atraso de cada fuente, y la página
 * no lee el reloj al pintarse.
 */
export async function loadPlatformWatch(): Promise<{
  detections: LegalDetection[];
  counts: LegalWatchCounts;
  sources: LegalSourceHealth[];
  lastRunAt: string | null;
  degraded: boolean;
  readAtMs: number;
}> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("platform_watch_overview");
  const result = data as {
    ok?: boolean;
    detections?: LegalDetection[];
    counts?: Omit<LegalWatchCounts, "closed_limit">;
    closed_limit?: number;
    sources?: LegalSourceHealth[];
    last_run_at?: string | null;
  } | null;
  if (error || !result?.ok) logError("plataforma.vigilante", error ?? result);
  return {
    detections: result?.detections ?? [],
    counts: {
      new: result?.counts?.new ?? 0,
      triaged: result?.counts?.triaged ?? 0,
      critical_open: result?.counts?.critical_open ?? 0,
      closed: result?.counts?.closed ?? 0,
      closed_limit: result?.closed_limit ?? 0,
    },
    sources: result?.sources ?? [],
    lastRunAt: result?.last_run_at ?? null,
    degraded: !!error || !result?.ok,
    readAtMs: Date.now(),
  };
}
