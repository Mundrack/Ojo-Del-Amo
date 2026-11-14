# 24 · SEO: informe de H02 y cómo mantenerlo

> Fase H02 de [`docs/21`](21-hoja-de-ruta.md), hecha el 2026-10-09 a pedido del
> dueño, con su propio prompt de auditoría. Este documento es el informe de
> 7 partes que pidió. Sirve también de guía para no romper el SEO después.

## 1. Causa del error de `/sitemap.xml`

- **El archivo no existía.** No había `app/sitemap.ts`, `app/robots.ts` ni
  `public/sitemap.xml`. Por eso producción respondía `404` en HTML con la
  página de error de Next.js, en inglés. Con `/robots.txt` pasaba lo mismo.
- El middleware no era la causa. Igual corre sobre esas rutas y consulta la
  sesión sin necesidad: se corrige en H06, porque esta fase no podía tocar la
  autenticación.
- **Problemas que encontró el diagnóstico y que se corrigieron:**
  - `metadataBase` apuntaba a `https://elojodelamo.com`, otro dominio. Con él,
    cualquier canonical habría mandado a Google a otro sitio.
  - El servidor elegía el idioma con el `Accept-Language` del navegador. Las
    herramientas que piden inglés (Lighthouse, PageSpeed, crawlers de SEO)
    recibían el cuerpo en inglés y el título en español. De ahí venía que
    «detecten inglés». Decisión D22 de `docs/09`.
  - **Next.js 15 «transmitía» el título y la descripción al final del
    `<body>`** para los navegadores y para Googlebot, en vez de ponerlos en el
    `<head>`. Lighthouse marcaba la portada sin meta description. Se corrigió
    con `htmlLimitedBots: /.*/` en `next.config.ts`. Una prueba e2e lo
    comprueba con el user-agent de Googlebot.
  - Ninguna página tenía canonical, imagen para compartir ni `noindex`. El
    login, el registro, la cuenta y el seguimiento de un pedido (los datos de
    una persona) eran indexables.

## 2. Archivos modificados y motivo

| Archivo | Motivo |
| --- | --- |
| `app/sitemap.ts`, `app/robots.ts` | Nuevos: `/sitemap.xml` y `/robots.txt` |
| `lib/site.ts` | Nuevo: `SITE_URL`, la dirección pública del sitio, en un solo lugar |
| `lib/seo.ts` | Nuevo: metadata por página, sitemap, robots y JSON-LD, en funciones puras con pruebas |
| `lib/business-hours.ts` | Nuevo: el horario como fuente única para el pie de página y para Google (desde H07 el horario vive en la base y desde DR43 este archivo solo guarda el tipo de los días) |
| `lib/legal.ts` | La dirección queda separada en barrio, ciudad, provincia y país |
| `app/layout.tsx` | Metadata base en el idioma servido, `metadataBase` correcto, Open Graph y Twitter |
| `app/(public)/page.tsx`, `menu`, `pedido`, `privacidad`, `terminos` | Canonical, Open Graph e imagen por página |
| `app/(public)/pedido/[id]`, `mis-pedidos` y los `layout.tsx` nuevos de `login`, `registro`, `recuperar-contrasena` y `actualizar-contrasena` | `noindex`, con título propio |
| `app/not-found.tsx` | Nuevo: la 404 en el idioma del visitante |
| `app/apple-icon.tsx`, `components/seo/BrandIcon.tsx`, `app/icon.tsx` | Ícono de 180 px para iPhone y buscadores; el dibujo se comparte con el favicon. Borrados el 4-nov-2026: los íconos son ahora archivos del logo oficial (`public/marca/`, «El logo oficial» de `docs/07`), declarados en `app/layout.tsx` |
| `components/seo/RestaurantJsonLd.tsx` | Nuevo: ficha `Restaurant` de schema.org en la portada |
| `public/og-default.jpg` | Imagen para compartir de 1200×630 (desde el 4-nov, el logo oficial; ver la parte 5) |
| `next.config.ts` | `X-Robots-Tag: noindex, nofollow` en `/admin` y metadata siempre en el `<head>` |
| `app/admin/layout.tsx` | Nuevo: título fijo en español para el panel («Panel \| El Ojo del Amo»), que antes habría heredado el de la portada, y `noindex` como capa extra |
| `i18n/request.ts`, `i18n/config.ts` | El idioma sale de la cookie o es español (D22) |
| `components/public/Footer.tsx` | Horario y dirección desde las fuentes únicas, sin cambio visible |
| `components/public/Navbar.tsx` | Nombre accesible del botón «Ordenar» cuando en el celular solo se ve el ícono |
| `messages/es.json`, `messages/en.json` | Títulos y descripciones únicos (160 caracteres como máximo), textos de la 404 y de la ficha |
| `tests/unit/seo.test.ts`, `tests/unit/i18n.test.ts`, `tests/e2e/smoke.spec.ts` | Pruebas nuevas y ajustadas |
| `knip.json` | El sitemap, el robots y los íconos cuentan como entradas |
| `scripts/verificar-i18n.mjs` | La 404 y `components/seo` también se revisan contra textos fijos |

## 3. Cambios SEO

- **Sitemap** (`/sitemap.xml`, XML, código 200):
  - Lleva `/`, `/menu`, `/pedido`, `/privacidad` y `/terminos`, con URLs
    absolutas.
  - `/pedido` entra porque su HTML sin JavaScript muestra contenido propio
    (tipos de pedido, categorías y platos).
  - `lastmod` va solo donde la fecha es real y sigue lo que se ve: los
    textos legales (fecha de su versión). La carta no lleva fecha porque
    `updated_at` también cambia con datos que no se publican, y Google
    descarta un `lastmod` que no es confiable.
  - Quedan fuera el seguimiento, la cuenta, la autenticación y el panel.
- **robots.txt:** permite todo y declara el sitemap. **No** tiene `Disallow`
  para el panel: si lo tuviera, Google no podría leer su `noindex`. El panel
  sale de Google con la cabecera `X-Robots-Tag`, y lo que lo protege de
  verdad es la sesión de admin.
- **Títulos y descripciones:** únicos por página, con la marca y la ciudad.
  Por ejemplo, la portada es «El Ojo del Amo | Restaurante de cordero en
  Quito».
- **Canonical en cada página pública:** `/pedido?item=…` y `/pedido?tipo=…`
  apuntan a `/pedido`.
- **Open Graph y Twitter (`summary_large_image`):** `og:locale` sigue al
  idioma servido, e imagen de 1200×630 en todas las páginas.
- **Idioma:** Google y las herramientas reciben siempre `lang="es"` en la
  misma URL. No hay `hreflang` porque el inglés no tiene URL propia (DR3 de
  `docs/21`).
- **JSON-LD `Restaurant` solo con datos verificados y visibles:**
  - nombre, URL y descripción;
  - dirección (calle, Quito, Pichincha, EC) y teléfono;
  - cocina, enlace a la carta y reservas;
  - Facebook e Instagram.
  - No se publican el horario (hasta que el dueño lo confirme en
    Configuración → Negocio; antes era `HOURS_CONFIRMED`), la foto del local (hasta que mande una real o apruebe
    la provisional: `SHARE_IMAGE_APPROVED`), las coordenadas, el rango de
    precios, el logo ni calificaciones.
- **404 en español.**

## 4. Pruebas realizadas y resultados

| Prueba | Resultado |
| --- | --- |
| `npm run check` (tipos, ESLint, Prettier, unitarias, secretos, i18n) | ✅ 57 de 57 pruebas unitarias (10 nuevas de SEO); i18n con 548 claves y paridad es/en |
| `npm run dead-code` (knip) | ✅ sin código muerto |
| `npm run build` | ✅ `/robots.txt` y `/sitemap.xml` estáticos |
| `curl` al build local (`next start`) | ✅ sitemap 200 `application/xml` con 5 URLs absolutas; robots 200 `text/plain`; títulos, canonical, `noindex` y `og:image` correctos en las 11 rutas revisadas; `lang="es"` aunque se pida inglés; `X-Robots-Tag` en `/admin` y `/admin/login`; 404 en español; pie de página igual que antes |
| Metadata en el `<head>` | ✅ con el user-agent de Googlebot y con el de Chrome, en `/`, `/menu` y `/pedido` |
| Lighthouse 12.8.2 (local, celular simulado) | **SEO 100** en `/`, `/menu`, `/pedido` y `/privacidad`. Buenas prácticas 100. Accesibilidad entre 87 y 88 (ver la parte 5) |
| Revisión adversarial (15 agentes: CI, SEO y regresiones; cada hallazgo intentó refutarse) | 10 hallazgos reales, todos corregidos: auditoría que fallaba abierta sin red, comando de tipos que en PowerShell rompía la CI (ahora `npm run types:gen`), patrón del escáner, `Doc1.docx` ignorado, dominio mal escrito que tumbaba todas las páginas, `lastmod` poco fiable de la carta, foto provisional fuera de la ficha de Google, título del panel, alcance de `i18n:check` y una línea de `docs/20` |
| Pruebas e2e nuevas (`tests/e2e/smoke.spec.ts`: sitemap, robots, canonical, `noindex`, idioma, JSON-LD, 404 y Googlebot) | Se ejecutan en la CI contra el Supabase local. En esta máquina no se corrieron, porque la regla del proyecto lo pide así sin permiso explícito |

Las pruebas con `curl` y Lighthouse leyeron la carta pública de producción a
través del build local. Fueron solo lecturas, sin crear datos.

## 5. Pendientes y datos que faltan del restaurante

**Datos del restaurante** (con ellos la ficha de Google queda completa):

1. **Horario confirmado** día por día, con feriados. Hoy la web muestra:
   lunes de 18:00 a 22:00 y de martes a domingo de 12:00 a 22:00. Si es el
   oficial, se marca «Confirmo que este horario es el oficial y puede
   publicarse en Google.» en Configuración → Negocio (desde H07;
   `HOURS_CONFIRMED` ya no existe).
2. **Ubicación exacta** (el pin de Google Maps) para `geo`.
3. **Logo** en SVG y en PNG de 512 px o más. Llegó el 4-nov en PNG de
   1254 px (una versión por tema) y ya está en la web, el panel, los íconos y
   la imagen al compartir (`docs/07`). Falta el SVG, y que el dueño apruebe
   publicarlo en la ficha de Google (`logo` del JSON-LD, que hoy no se
   publica: lo exige `tests/unit/seo.test.ts`).
4. **Una foto real** del local o de un plato. Desde el 20-oct (pedido del
   dueño: la cordera bebé en el campo «no pega en absoluto» con un
   restaurante de cordero), la portada (`public/hero-parrilla.webp`) es una
   parrilla con brasas y la imagen para compartir (`public/og-default.jpg`)
   un costillar servido. Son fotos de Wikimedia Commons con licencia CC BY
   («Lamb chops on the barbecue 06», de domdomegg, CC BY 4.0; «Rack of Lamb»,
   de HarshLight, CC BY 2.0), recortadas, y su crédito con enlace está en el
   pie de toda la web (`footer.photo_credits`). Desde el 4-nov la imagen para
   compartir es el logo oficial y el crédito solo nombra la de la portada. La
   portada sigue siendo provisional y ninguna va a la ficha de Google: con la
   foto real del local se cambian la portada y la de compartir, se quita el
   crédito y `SHARE_IMAGE_APPROVED` pasa a `true`.
5. **Rango de precios** y, si existe, el enlace de **Google Business Profile**
   con su categoría y nombre exactos. Para salir en el mapa de Google, ese
   perfil pesa más que la web.
6. **Dominio propio** (DR2). Si se compra, va en el paso aparte «Cambio de
   dominio» de `docs/21`, porque toca la configuración de Auth.

**Pendientes técnicos** (cada uno en su fase de `docs/21`):

- **H03:** la sugerencia de idioma para quien navega en inglés. Mientras
  tanto, esas personas ven español hasta que usan el botón de idioma. Por eso
  conviene publicar H02 junto con H03.
- **H06:** el middleware deja de correr sobre el sitemap, el robots y los
  íconos, y se agrega la cabecera `Content-Language`.
- **H33:**
  - El `h1` de la portada nace invisible (`opacity: 0`) hasta que carga el
    JavaScript.
  - Contraste del dorado (3,42 contra los 4,5 que se piden).
  - Enlaces del pie de página de solo 16 px de alto.
  - Orden de los títulos del pie de página (`h4`).
  - Rendimiento de la portada (TBT alto por las animaciones).
  - Ninguno de estos cambios se hizo, porque cambiaban el diseño.
- La **Prueba de resultados enriquecidos** de Google solo funciona con una
  URL pública: se corre después del deploy.

## 6. Instrucciones para desplegar en Vercel

1. **Opcional:** en Vercel → Settings → Environment Variables, crear
   `NEXT_PUBLIC_SITE_URL = https://ojo-del-amo.vercel.app` (no es secreta).
   Sin ella, el código usa `VERCEL_PROJECT_PRODUCTION_URL`, que Vercel pone
   sola, y si no existe, ese mismo dominio. Cuando haya dominio propio, se
   cambia aquí.
2. El código se sube a `main` solo con permiso del dueño. Vercel publica solo.
   Hay que esperar a que la CI esté en verde (incluye las e2e de SEO).
3. Comprobar en el navegador:
   - `https://ojo-del-amo.vercel.app/sitemap.xml` muestra el XML;
   - `https://ojo-del-amo.vercel.app/robots.txt` muestra el texto;
   - en la portada, «Ver código fuente» muestra `<link rel="canonical"` y
     `application/ld+json`.
4. Si algo falla, Vercel → Deployments → el deploy anterior → «Promote to
   Production»: vuelve atrás en segundos.

## 7. Pasos exactos en Google Search Console

1. Entrar a la propiedad `https://ojo-del-amo.vercel.app/` (ya verificada con
   la etiqueta HTML, que se mantiene).
2. **Sitemaps** → «Añadir un sitemap nuevo» → escribir `sitemap.xml` →
   **Enviar**. El estado debe pasar a «Correcto», con 5 páginas encontradas.
3. **Inspección de URLs:**
   - pegar `https://ojo-del-amo.vercel.app/` → «Probar URL publicada» →
     «Solicitar indexación»;
   - repetir con `https://ojo-del-amo.vercel.app/menu`.
4. **Configuración → robots.txt:** confirmar que Google leyó el archivo nuevo
   sin errores. Si muestra uno viejo, usar «Solicitar un nuevo rastreo».
5. Abrir la [Prueba de resultados enriquecidos](https://search.google.com/test/rich-results)
   con la portada: debe detectar «Restaurante» sin errores.
6. A los 3 a 7 días, revisar **Indexación → Páginas**:
   - las 5 páginas del sitemap deben estar indexadas;
   - el login, la cuenta y el seguimiento deben aparecer como «Excluida por
     la etiqueta noindex», que es lo correcto.
7. **Si un día se cambia de dominio:** la etiqueta HTML solo valida este
   host. Hay que crear una propiedad nueva (mejor una «propiedad de dominio»
   verificada con un registro TXT en el DNS), volver a enviar el sitemap y
   usar «Cambio de dirección» desde la propiedad vieja.

## Cómo no romper el SEO después

- Toda página pública nueva usa `pageMetadata()` de `lib/seo.ts`, con canonical
  sin parámetros, y se agrega a `SITEMAP_ROUTES` si debe aparecer en Google.
- Toda página con datos de una persona usa `privateMetadata()`.
- Ningún dato del JSON-LD se escribe a mano: sale de Configuración → Negocio
  (H07) y los mensajes. Si la base no responde, del respaldo mínimo de
  `lib/legal.ts` (DR43: nombre y WhatsApp), sin dirección ni horario.
- No se vuelve a decidir el idioma con `Accept-Language` en el servidor (D22).
