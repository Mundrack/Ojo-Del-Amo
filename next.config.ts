import type { NextConfig } from "next";
import createNextIntlPlugin from "next-intl/plugin";
import { adminCsp, originOf, publicCsp } from "./lib/csp";

// Internacionalización sin prefijo de ruta (docs/20): el idioma viene de la cookie.
const withNextIntl = createNextIntlPlugin("./i18n/request.ts");

/**
 * Cabeceras de seguridad (docs/12, Fase 1 · SEC-07).
 *
 * La CSP permite scripts y estilos inline porque Next.js los necesita para
 * hidratar y Framer Motion aplica estilos inline; el paso a nonces por
 * petición queda para H32 (docs/21). Aun así bloquea scripts, conexiones e
 * imágenes de orígenes ajenos, iframes de terceros y envíos de formularios
 * fuera del sitio.
 */
const supabaseOrigin = originOf(process.env.NEXT_PUBLIC_SUPABASE_URL);
const isDev = process.env.NODE_ENV === "development";

/**
 * Carpetas desde las que se sirve el arranque del worker de traducción
 * (`turbopack-worker-*.js`): `next start` usa la primera; el adaptador de
 * Vercel (`supportsImmutableAssets`) usa la segunda. `idiomas.spec.ts`
 * comprueba la cabecera en las dos.
 */
const WORKER_CHUNK_DIRS = ["/_next/static/chunks", "/_next/static/immutable/chunks"];

/** El service worker de los avisos (6.9), en public/; `lib/push.ts` lo registra. */
const SERVICE_WORKER_PATH = "/sw.js";

/** Hosts de la pila local de Supabase (`supabase start`). */
const LOCAL_HOSTS = new Set(["127.0.0.1", "localhost"]);

/** ¿El Supabase configurado corre en esta máquina? */
function supabaseIsLocal(): boolean {
  if (!supabaseOrigin) return false;
  return LOCAL_HOSTS.has(new URL(supabaseOrigin).hostname);
}

/** Patrón de `next/image` para el Storage de Supabase, sacado de la URL configurada. */
function supabaseImagePatterns() {
  if (!supabaseOrigin) return [];
  const url = new URL(supabaseOrigin);
  return [
    {
      protocol: url.protocol.replace(":", "") as "http" | "https",
      hostname: url.hostname,
      ...(url.port ? { port: url.port } : {}),
      pathname: "/storage/v1/object/public/**",
    },
  ];
}

// La CSP se arma en lib/csp.ts desde H06 (antes estaba aquí, idéntica).
const cspOptions = { supabaseOrigin, isDev };

// Desde H32 la CSP de las páginas la pone `proxy.ts`, con un nonce por
// petición. Aquí quedan las demás cabeceras de seguridad para todo, y la CSP
// solo para los archivos de `/_next/static` (abajo): si esta configuración
// también la pusiera en las páginas, Vercel la usaría en lugar de la del
// proxy y Next se quedaría sin nonce (vercel/next.js#99360).
const securityHeaders = [
  {
    key: "Strict-Transport-Security",
    value: "max-age=63072000; includeSubDomains; preload",
  },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  {
    key: "Permissions-Policy",
    value: "camera=(), microphone=(), geolocation=(self), payment=(), usb=()",
  },
];

const nextConfig: NextConfig = {
  reactStrictMode: true,
  // `next dev` agrega por su cuenta un bloque a AGENTS.md y CLAUDE.md, y eso
  // rompe la regla T9 (los dos deben ser idénticos, agents-md.test.ts).
  agentRules: false,
  // Next 15 "transmite" el título y la descripción al final del <body> para
  // los navegadores y para Googlebot. En el diagnóstico de H02, Googlebot y
  // Lighthouse los recibían fuera del <head>. Con esta expresión todos los
  // agentes reciben la metadata dentro del <head>; cuesta poco porque
  // generateMetadata solo lee traducciones (docs/09, D22).
  htmlLimitedBots: /.*/,
  // F-178: sin la cabecera X-Powered-By: Next.js.
  poweredByHeader: false,
  images: {
    // Las fotos de la carta salen del Storage del Supabase configurado (H05b):
    // se deriva de NEXT_PUBLIC_SUPABASE_URL para no tener el dominio fijo
    // (docs/08 avisaba que se rompía al cambiar de proyecto) y para que la CI
    // funcione con el Supabase local.
    // F-178: sin images.unsplash.com (nadie lo usaba y dejaba el optimizador
    // como un redimensionador gratis para cualquiera).
    remotePatterns: supabaseImagePatterns(),
    // Next 16 no optimiza imágenes de una IP privada (riesgo de SSRF). Solo se
    // permite cuando el Supabase configurado es el de esta máquina (la app en
    // local y la CI); en producción el host es público y queda en false.
    dangerouslyAllowLocalIP: supabaseIsLocal(),
  },
  async headers() {
    // El panel queda fuera de Google con una cabecera y no con `Disallow` en
    // robots.txt: si se bloqueara el rastreo, Google no podría leer el
    // noindex (H02, docs/21). La protección real es la sesión de admin.
    // La CSP del panel (H10) la pone el proxy desde H32, como la pública.
    const adminHeaders = [{ key: "X-Robots-Tag", value: "noindex, nofollow" }];
    // Archivos estáticos: la política pública sin nonce (un chunk no es una
    // página); el arranque del worker de traducción la cambia por la del panel.
    const staticCsp = [{ key: "Content-Security-Policy", value: publicCsp(cspOptions) }];
    // Un Web Worker no hereda la CSP de la página: usa la de la respuesta de
    // su propio script. El worker de traducción (H10) nace del arranque
    // `turbopack-worker-*.js`, que sin esta regla recibía la CSP pública y
    // no podía descargar los modelos (connect-src sin Hugging Face).
    // Vercel (adaptador con `supportsImmutableAssets`) sirve los chunks desde
    // `/_next/static/immutable/chunks/`; `next start` desde
    // `/_next/static/chunks/`. Las dos rutas llevan la regla.
    const workerCsp = [{ key: "Content-Security-Policy", value: adminCsp(cspOptions) }];
    const workerRules = WORKER_CHUNK_DIRS.map((dir) => ({
      source: `${dir}/:file(turbopack-worker-.*\\.js)`,
      headers: workerCsp,
    }));
    return [
      { source: "/(.*)", headers: securityHeaders },
      { source: "/admin", headers: adminHeaders },
      { source: "/admin/:path*", headers: adminHeaders },
      { source: "/_next/static/:path*", headers: staticCsp },
      // El service worker de los avisos (public/sw.js) tampoco pasa por el
      // proxy (F-348), y un service worker se rige por la CSP de la respuesta
      // de su propio script: lleva la pública sin nonce, como un chunk. Antes
      // recibía la de una página, con un nonce que no usaba.
      { source: SERVICE_WORKER_PATH, headers: staticCsp },
      ...workerRules,
    ];
  },
};

export default withNextIntl(nextConfig);
