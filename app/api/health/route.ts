import { NextResponse } from "next/server";
import { supabaseEnv } from "@/lib/env";
import {
  databaseResponds,
  HEALTH_TTL_MS,
  healthResponse,
  makeHealthChecker,
} from "@/lib/health-pure";

/**
 * La salud de la app (B4.3 del plan de cierre, docs/08): un monitor externo
 * la llama para medir la disponibilidad. Responde 200 si la base contesta y
 * 503 si no, con la versión desplegada y la hora; nunca datos. Es pública por
 * fuerza y barata: la comprobación se guarda 30 s por instancia y la
 * respuesta se cachea 30 s en la CDN, así que llamarla mucho no llega a la
 * base. Queda fuera del proxy (sin sesión ni CSP de página).
 */
export const dynamic = "force-dynamic";

const SECONDS = 1_000;
const SHORT_SHA = 7;
const checkDatabase = makeHealthChecker(() => {
  const { url, anonKey } = supabaseEnv();
  return databaseResponds(fetch, url, anonKey);
});

export async function GET() {
  const now = Date.now();
  const dbOk = await checkDatabase(now);
  const version = process.env.VERCEL_GIT_COMMIT_SHA?.slice(0, SHORT_SHA) ?? "local";
  const { status, body } = healthResponse(dbOk, version, new Date(now));
  return NextResponse.json(body, {
    status,
    headers: {
      "Cache-Control": `public, max-age=0, s-maxage=${HEALTH_TTL_MS / SECONDS}`,
    },
  });
}
