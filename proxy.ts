import { type NextRequest } from "next/server";
import {
  AREA_HEADER,
  isPanelPath,
  localeTag,
  LOCALE_COOKIE,
  servedLocale,
} from "@/i18n/config";
import { updateSession } from "@/lib/supabase/middleware";
import { createNonce, originOf, pageCsp } from "@/lib/csp";
import { isLocalHttp } from "@/lib/local-http";

/**
 * Proxy de Next 16 (antes `middleware.ts`, H06): refresca la sesión de
 * Supabase y protege el panel (lib/supabase/middleware.ts). Además declara el
 * idioma servido con `Content-Language` (etiqueta BCP 47, igual que `<html
 * lang>`): el mismo que decide i18n/request.ts (la cookie o español, D22; en
 * el panel, solo uno completo). Para eso le pasa a la página la cabecera de
 * área (`x-ojo-area`), que pisa la que pudiera mandar el navegador.
 *
 * H32: la CSP de cada página sale de aquí, con un nonce nuevo por petición.
 * La misma política va en la petición (Next saca de ahí el nonce para sus
 * scripts; el layout lo lee de `x-nonce` para el script del tema) y en la
 * respuesta, donde el navegador la hace cumplir. Tienen que ser iguales: en
 * Vercel una CSP distinta en la respuesta reemplaza la de la petición.
 */
const cspOptions = {
  supabaseOrigin: originOf(process.env.NEXT_PUBLIC_SUPABASE_URL),
  isDev: process.env.NODE_ENV !== "production",
};

export async function proxy(request: NextRequest) {
  const nonce = createNonce();
  // T3: por http en la propia máquina (las e2e), sin subir a https (lib/csp.ts).
  const options = { ...cspOptions, localHttp: isLocalHttp(request.nextUrl) };
  const policy = pageCsp(options, nonce, request.nextUrl.pathname);
  const panel = isPanelPath(request.nextUrl.pathname);
  const response = await updateSession(request, {
    "x-nonce": nonce,
    "content-security-policy": policy,
    [AREA_HEADER]: panel ? "panel" : "web",
  });
  response.headers.set("Content-Security-Policy", policy);
  const cookieLocale = request.cookies.get(LOCALE_COOKIE)?.value;
  response.headers.set("Content-Language", localeTag(servedLocale(cookieLocale, panel)));
  return response;
}

export const config = {
  matcher: [
    {
      // Fuera de la sesión: archivos estáticos, imágenes, las rutas de
      // metadata (sitemap, robots e íconos), que no dependen de quién pide
      // (pendiente que dejó H02), el colector de informes de la CSP (H32) y
      // la salud de la app para el monitor (B4.3).
      // Tampoco el worker de MapLibre (public/maplibre/): es un archivo
      // estático que no necesita sesión ni la CSP de una página. Lo mismo
      // los demás archivos estáticos de public/ (F-348): el decodificador
      // Draco (draco/), el runtime de ONNX del traductor (ort/), los modelos
      // 3D (modelos/) y el service worker de los avisos (sw.js, que lleva su
      // CSP desde next.config.ts). Van por carpeta y no por extensión: así
      // una página que no existe sigue recibiendo su CSP.
      // Tampoco los prefetch del router.
      source:
        "/((?!_next/static|_next/image|maplibre/|draco/|ort/|modelos/|sw\\.js$|favicon.ico|sitemap.xml|robots.txt|api/csp-report|api/health|.*\\.(?:svg|png|jpg|jpeg|gif|webp|xml|txt)$).*)",
      missing: [
        { type: "header", key: "next-router-prefetch" },
        { type: "header", key: "purpose", value: "prefetch" },
      ],
    },
  ],
};
