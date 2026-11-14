import { NextResponse } from "next/server";
import { parseCspReports } from "@/lib/csp-report-pure";
import { logCspViolation } from "@/lib/log";

/**
 * Colector de informes de la CSP (H32, docs/08): la CSP es obligatoria (D26)
 * y el navegador manda aquí lo que bloquea (`report-uri`). DR8 (Sentry)
 * sigue sin cuenta, así que los informes van a los registros de Vercel como
 * avisos `scope: "csp"`, reducidos a directiva, origen, ruta y archivo.
 *
 * Es público por fuerza (lo llama el navegador de cualquier visitante), así
 * que limita el tamaño y la cantidad: 10 KB por informe y, por instancia,
 * 20 informes por IP y 200 en total cada minuto. Nunca devuelve datos.
 */
const MAX_BODY_BYTES = 10_000;
const MAX_REPORTS_PER_REQUEST = 10;
const WINDOW_MS = 60_000;
const MAX_PER_IP = 20;
const MAX_TOTAL = 200;
const MAX_TRACKED_IPS = 1_000;

let windowStart = 0;
let total = 0;
const perIp = new Map<string, number>();

/** ¿Entra este informe en el cupo del minuto? */
function allow(ip: string, now: number): boolean {
  if (now - windowStart > WINDOW_MS) {
    windowStart = now;
    total = 0;
    perIp.clear();
  }
  if (total >= MAX_TOTAL) return false;
  if (!perIp.has(ip) && perIp.size >= MAX_TRACKED_IPS) return false;
  const count = (perIp.get(ip) ?? 0) + 1;
  perIp.set(ip, count);
  total++;
  return count <= MAX_PER_IP;
}

/** Recibe un informe del navegador, lo reduce y lo anota; responde 204 sin cuerpo. */
export async function POST(request: Request): Promise<Response> {
  const ip =
    request.headers.get("x-real-ip") ??
    request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
    "desconocida";
  if (!allow(ip, Date.now())) return new NextResponse(null, { status: 429 });
  if (Number(request.headers.get("content-length") ?? 0) > MAX_BODY_BYTES) {
    return new NextResponse(null, { status: 413 });
  }
  const body = await request.text();
  if (body.length > MAX_BODY_BYTES) return new NextResponse(null, { status: 413 });
  for (const violation of parseCspReports(body).slice(0, MAX_REPORTS_PER_REQUEST)) {
    logCspViolation(violation);
  }
  return new NextResponse(null, { status: 204 });
}
