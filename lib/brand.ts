/**
 * Identidad de la marca en un solo lugar (plantilla, DR31; guía en docs/34).
 * Para otro restaurante se cambia este archivo junto con la paleta de
 * `app/globals.css`, las imágenes de `public/` y los textos de `messages/`.
 * `npm run plantilla:revisar` lista lo que falta. Los datos que el dueño edita
 * en el panel (dirección, teléfonos, horario) viven en la base; aquí solo va
 * lo que el código necesita aunque la base no responda.
 *
 * Una prueba (`tests/unit/marca-en-un-lugar.test.ts`) impide escribir el
 * nombre o estos colores sueltos en `app/`, `components/` y `lib/`.
 */
export const BRAND = {
  /** Nombre comercial: logo, títulos del panel y respaldo si la base no responde. */
  name: "El Ojo del Amo",
  /** Lema bajo el logo. */
  slogan: "La Casa del Cordero",
  /** Nombre del segundo factor en la app autenticadora del panel (MFA). */
  mfaIssuer: "Panel El Ojo del Amo",
  /** En el login del panel, el usuario «Admin» equivale a admin@<este dominio>. */
  adminEmailDomain: "elojodelamo.com",
  /** Dominio publicado: último recurso de `lib/site.ts` si no hay variables. */
  publishedUrl: "https://ojo-del-amo.vercel.app",
  /** Token de Google Search Console de ese dominio (público: va en el HTML). */
  googleSiteVerification: "Zqae40DwsDdEiqCkZiA-GTKruw-xCpWMk8Wtkw8gIzg",
  /** Prefijo de las claves de localStorage (cambiarlo vacía los carritos guardados). */
  storagePrefix: "ojo-del-amo",
} as const;

/**
 * Logo oficial (llegó el 4-nov-2026): la versión clara (café sobre crema) va
 * en el tema claro y la oscura (dorado sobre negro) en el oscuro. Los
 * archivos de `public/marca/` salen de los dos originales del dueño, con el
 * fondo quitado y del tamaño justo (docs/07, «El logo oficial»). Medidas en
 * píxeles del archivo; las dos versiones de cada pieza miden lo mismo, así el
 * cambio de tema no mueve nada.
 */
export const BRAND_LOGOS = {
  /** El emblema: el cordero en su círculo, con transparencia. */
  emblem: {
    light: "/marca/emblema-claro.webp",
    dark: "/marca/emblema-oscuro.webp",
    width: 512,
    height: 512,
  },
  /** El logo completo: emblema, nombre y lema, con transparencia. */
  full: {
    light: "/marca/logo-claro.webp",
    dark: "/marca/logo-oscuro.webp",
    width: 600,
    height: 640,
  },
} as const;

/**
 * Íconos del navegador y de la web instalada, hechos del emblema. La pestaña
 * sigue el tema del sistema (`favicon.svg` lleva las dos versiones); el
 * `.ico` es el respaldo de Safari. Los de la app usan la versión oscura, como
 * el manifiesto (`app/manifest.ts`), que no puede cambiar con el tema.
 * `public/sw.js` no importa módulos: repite `appSmall` y `badge` (lo vigila
 * `tests/unit/logo-oficial.test.ts`).
 */
export const BRAND_ICONS = {
  favicon: { url: "/favicon.ico", sizes: "32x32" },
  faviconSvg: "/marca/favicon.svg",
  apple: { url: "/marca/apple-touch-icon.png", size: 180 },
  appSmall: { url: "/marca/app-192.png", size: 192 },
  appLarge: { url: "/marca/app-512.png", size: 512 },
  /** Con margen para que Android lo recorte en círculo o gota sin comerse el emblema. */
  appMaskable: { url: "/marca/app-maskable-512.png", size: 512 },
  /** Silueta blanca para la barra de avisos de Android. */
  badge: { url: "/marca/insignia-aviso.png", size: 96 },
} as const;

/**
 * Colores que no pueden leer las variables de `app/globals.css`: el
 * manifiesto de la web instalable, la barra del navegador, la pantalla de
 * error global (sin hojas de estilo), los gráficos SVG y los pins del mapa.
 * Deben coincidir con la paleta de globals.css (tema oscuro).
 */
export const BRAND_COLORS = {
  /** Fondo de la barra del navegador en cada tema (`themeColor`). */
  barLight: "#fcf9f4",
  barDark: "#0a0a0a",
  /** Fondo, texto y acento del tema oscuro. */
  background: "#0a0a0a",
  surface: "#141414",
  text: "#f5f0e6",
  gold: "#c9a24b",
  goldSoft: "#d9b76a",
  /** Gráficos: ingresos (gold), gastos y lo neto. */
  expense: "#b04a2b",
  positive: "#8fbf72",
} as const;
