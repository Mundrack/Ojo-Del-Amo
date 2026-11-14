# 20 · Internacionalización: español e inglés primero, más idiomas después (siete desde H10)

**Estado:** requisito aprobado por el autor el 2026-10-08 · **Fase 2b
ejecutada y aplicada en producción el 2026-10-09** (web pública completa en
español e inglés, carta traducible desde el panel, verificación automática en
CI; migración `20261009120000` aplicada con permiso del autor y tipos
regenerados) · **H10 hecha el 2026-10-10** (traducción automática y gratuita:
siete idiomas, motor en el navegador del admin y en scripts de Node, ver la
sección «Traducción automática» al final) · **Fila 2.4 del plan del dueño
hecha el 2026-10-15** en la rama `fase/traducir-al-guardar` (el plato se
traduce solo al guardarlo en una computadora; el celular lo deja pendiente;
los nombres quedan en español; guardar los ingredientes ya no borra sus
traducciones; migración `20261015120000` sin aplicar en producción; sección
«Traducción al guardar el plato» al final) · **Alcance:** web pública
completa; panel administrativo por partes (DR4).

## Requisito

1. La web funciona completa en **español** (idioma fuente) y en **inglés**;
   desde H10 también en francés, italiano, alemán, portugués y chino, con
   traducción automática marcada para revisar.
2. Agregar un idioma es un comando (`npm run i18n:add -- <código>`) y una
   línea en `i18n/config.ts`; las traducciones de la carta se hacen desde el
   panel.
3. Siempre existe un **botón estándar de idioma**, en el mismo lugar en todas
   las pantallas, con la etiqueta fija **"Idioma / Language"** y un icono de
   globo, para que cualquier persona sepa dónde cambiarlo aunque no entienda
   el idioma actual.

## Decisiones técnicas

| Tema | Decisión | Por qué |
| --- | --- | --- |
| Biblioteca | `next-intl` | Estándar para el App Router de Next.js; soporta mensajes por espacio de nombres, formato de fechas y números por idioma, y los dos modos de enrutado |
| Cómo se elige el idioma | **Sin prefijo en la URL**: cookie `NEXT_LOCALE`; si no hay cookie, **español**. Desde H02 (2026-10-09, D22) el servidor ya no mira `Accept-Language`: Google y las herramientas de SEO siempre reciben español en la misma URL. La sugerencia de idioma para visitantes de otros países pasa al navegador en H03 | No cambia ninguna URL ni rompe los enlaces de seguimiento de pedidos que ya circulan; migrar a `/en/...` para SEO por idioma es un cambio de configuración, no de código |
| Dónde viven los textos | `messages/es.json` y `messages/en.json`, organizados por pantalla: `nav`, `home`, `menu`, `order`, `checkout`, `tracking`, `auth`, `account`, `legal`, `errors`, `admin.*` | Un traductor trabaja un solo archivo; el código usa claves, no frases |
| Contenido de la base (carta) | Columna `translations jsonb` en `menu_items` y `menu_categories`: `{"en": {"name": "…", "description": "…"}}`, con fallback al español; editable desde el panel | Los platos son datos, no interfaz; en la plataforma multi-tenant cada negocio traduce lo suyo |
| Mensajes de las RPC | Se traducen **por código**: `errors.create_order.out_of_stock` en los mensajes i18n; el `message` en español del servidor queda como respaldo cuando un código no tiene traducción | Precisa la regla actual de "mostrar el `message` del servidor": sigue siendo la fuente en español, pero el cliente elige el idioma |
| Formato | Fechas, horas, números, cantidades, porcentajes y montos con los formateadores de `lib/format.ts` (las fechas, en `lib/format-dates.ts`, que arma su `Intl` con `dateFormat` de `lib/format.ts`), que reexporta `lib/utils.ts` (`Intl` con la etiqueta del idioma y la zona `America/Guayaquil`); todos piden el idioma y ni las pantallas ni `lib/` formatean a mano (D109: «-$15,00», «94,0 %», «0,381 kg», «jun 2026»; `tests/unit/formatos-a-mano.test.ts` lo vigila y anota cada excepción con su motivo: las claves ISO, los CSV de D99, los textos de la IA que son espejo de la Edge Function y el tope de factura que espeja el mensaje SQL, los dos últimos pendientes); en `es.json` el «%» va tras un espacio que no se corta, como en `formatPercent`; moneda siempre USD | Ecuador usa dólares; el formato cambia, la moneda no. Un solo juego de formateadores evita que cada pantalla escriba la misma cifra distinto |
| Textos legales | Privacidad y términos (Fase 4) nacen en los dos idiomas; en los idiomas automáticos (H10) la página avisa que es una traducción y que prevalece el español | Obligación con usuarios que no leen español |

## El botón de idioma

- **Desde H03 (2026-10-09), pedido del dueño:** componente `LanguageMenu`, una
  **bolita con el globo, sin texto**. Al tocarla se abre la lista con el nombre
  nativo de cada idioma ("Español", "English"), que sale de `LOCALES` y crece
  sola con cada idioma nuevo. Nombre accesible fijo "Idioma / Language",
  `aria-haspopup="menu"`, opciones `menuitemradio`, flechas, Inicio/Fin, Esc y
  clic fuera. Reemplaza al `LanguageSwitcher` con etiqueta visible.
- Mismo lugar siempre: barra superior de la web pública a la derecha, pie de
  página, barra lateral del panel (escritorio y barra móvil) y login del panel,
  siempre junto al botón claro/oscuro.
- **Sugerencia de idioma (H03, D22):** el aviso de términos que sale al entrar
  (`WelcomeNotice`) ofrece el idioma del navegador si está disponible y la
  persona todavía no eligió uno. Se pinta solo en el navegador, con
  `data-nosnippet`, y no escribe la cookie hasta el clic: Google sigue
  recibiendo español en la misma URL.
- **El panel, entero con claves (DR4, cerrado en B7.6, 24-oct):**
  `npm run i18n:check` revisa todo `app/admin` y `components/admin`; ya no
  quedan pantallas «por partir» (ver «Completar los idiomas»).
- **Textos nuevos del panel (desde el 2026-10-12):**
  - se escriben a mano en español y en inglés;
  - en francés, italiano, alemán, portugués y chino llevan el texto en inglés
    y quedan en `messages/pendientes` con el motivo `copia_en`;
  - `npm run i18n:completar` los completa (B7.6), con la IA del servidor o
    con los modelos de esta computadora, y los deja marcados para revisar
    (`auto_ai` o `auto`);
  - si uno queda igual al inglés sin estar anotado, `i18n:check` falla;
  - la web pública sigue con los 7 idiomas a mano.
  - **Por qué:** el panel lo usan el dueño y su personal en español, y
    traducir a mano cada pantalla del panel en 7 idiomas no aporta al
    restaurante. Las claves siguen existiendo en todos los idiomas, así que
    nada se rompe y el cambio se revierte traduciendo.
- **El panel solo en sus idiomas completos (20-oct, F-23 de `docs/41`):** el
  dueño vio el panel en italiano con frases en inglés (unas 2.900 por idioma)
  y pidió corregirlo.
  - `PANEL_LOCALES` (`i18n/config.ts`) lista los idiomas del panel sin textos
    pendientes: hoy, español e inglés.
  - `proxy.ts` le pasa a la página la cabecera `x-ojo-area` (`panel` o
    `web`); `i18n/request.ts` sirve el panel con `servedLocale`: si la
    cookie trae otro idioma, en español. La web pública sigue con los 7.
  - El menú de idioma del panel ofrece solo esos; Configuración → Idiomas lo
    explica.
  - Una prueba unitaria impide ofrecer en el panel un idioma con textos del
    panel sin traducir o con error (`copia_en`, `icu`, `markers`, `empty`,
    `garbled`: regla Q-B7.5, B7.6); la traducción automática que ya pasó
    `npm run i18n:revisar` (`auto`, `auto_ai`) sí se sirve, con el aviso de
    traducción automática. La e2e `idiomas-panel` abre Gerencia →
    Facturación con la cookie de cada idioma (F-01).
  - Un idioma vuelve al panel cuando no le quedan textos del panel con esos
    motivos (fila 8.1, B7.7): se agrega a `PANEL_LOCALES`.
- Al elegir, guarda la cookie y refresca la vista sin perder el carrito ni
  el paso del checkout.

## Reglas que se incorporan a `docs/00` desde la Fase 2b

- Ninguna cadena visible nueva se escribe en un componente: va a
  `messages/*.json` y se usa por clave.
- Claves en inglés (`checkout.pay_by_transfer`), español como fuente.
- `npm run i18n:check` falla si una clave existe en un idioma y no en otro,
  o si un componente contiene texto visible fuera de i18n (regla lint).

## Plan de ejecución (Fase 2b, ≈ 4 sesiones)

| Sesión | Entregable | Hecho cuando |
| --- | --- | --- |
| 1 · Infraestructura | `next-intl` configurado, cookie, `LanguageSwitcher` en navbar y pie, portada y navegación traducidas | Se cambia el idioma desde el botón y la portada aparece en inglés |
| 2 · Carta y pedido | Carta, flujo de pedido, checkout, seguimiento y mensajes de error por código | Un pedido completo se puede hacer en inglés de principio a fin |
| 3 · Cuenta y contenido | Login, registro, recuperar contraseña, mi cuenta; columna `translations` con migración y editor en el panel para platos y categorías | Los platos muestran nombre y descripción en inglés cuando existen, y español si no |
| 4 · Verificación | `i18n:check`, regla lint, pruebas end-to-end en ambos idiomas, documentación | CI falla ante una clave faltante |

El panel administrativo se traduce cuando lo use alguien que no lea español
(plataforma multi-tenant); su infraestructura queda lista desde la sesión 1.

## Estado de ejecución (2026-10-09)

| Sesión | Estado |
| --- | --- |
| 1 · Infraestructura | ✅ `next-intl` 4 sin prefijo de ruta; cookie `NEXT_LOCALE` escrita por la acción de servidor `app/actions/locale.ts`; `i18n/config.ts` (idiomas, nombres nativos, zona horaria; la lectura de `Accept-Language` se retiró en H02, ver D22) e `i18n/request.ts`; `LanguageSwitcher` en la barra (escritorio y menú móvil) y en el pie; `<html lang>` por idioma |
| 2 · Carta y pedido | ✅ Portada, carta, selector de plato, flujo de pedido, checkout, seguimiento (`OrderTracker`, `OrderNotifications`, `GuestOrdersView`, mis pedidos) y errores: `messages/es.json` y `messages/en.json` con 419 claves por idioma al cerrar la fase (529 desde la Fase 4); dinero y fechas con `useMoney` / `useDate` (`lib/i18n/use-format.ts`); categorías y alérgenos por clave |
| 3 · Cuenta y contenido | ✅ Login, registro, recuperar y actualizar contraseña, salir; migración `20261009120000_fase2b_traducciones_carta.sql` (`translations jsonb` en `menu_items` y `menu_categories` con validación `is_translations`); `loadMenu(locale)` mezcla la traducción sobre el español (`lib/menu-i18n.ts`); editor del panel con un bloque por idioma y aviso "sin English" en los platos sin traducir |
| 4 · Verificación | ✅ `npm run i18n:check` (`scripts/verificar-i18n.mjs`: mismas claves y marcadores en todos los idiomas, ningún texto fijo en la web pública ni en las pantallas del panel ya traducidas, una lista que solo crece: desde H06d incluye la barra lateral, el login, compras, fotos, gastos del hogar y las pantallas de error y 404 del panel; desde H07, Configuración completa; desde H09, la pantalla del código; desde H33, el selector de día de Órdenes y la cabecera, los indicadores y los filtros de Órdenes; desde la fila 2.2, las pestañas compartidas `SectionTabs` y las barras de Finanzas, Gastos, Activos y Contabilidad) dentro de `npm run check` y de CI; 6 pruebas unitarias de i18n; prueba e2e que cambia el idioma desde el botón y lo conserva entre páginas |

Decisiones tomadas al implementar:

- **Los mensajes de error se clasifican una sola vez** (`errorKey` en
  `lib/errors.ts`) y la redacción vive en `messages/es.json` → `errors.*`.
  La web pública traduce con `useFriendlyError`; el panel, que sigue en
  español, usa `friendlyError`, que lee el mismo archivo: una sola fuente.
  Desde H33 lo lee por una copia pequeña generada (`lib/i18n/client-messages.json`,
  `npm run i18n:cliente`), igual que la página de error global: importar el JSON
  entero metía todas las traducciones (~45 kB gzip) en cada página.
  `tests/unit/mensajes-en-cliente.test.ts` falla si la copia se atrasa.
- **Rechazos de `create_order`:** en español se muestra el `message` del
  servidor (varios códigos tienen más de una redacción, p. ej. la mesa fuera
  de rango); en otros idiomas, la traducción por código con el `message`
  como respaldo. `out_of_stock` conserva el plato agotado (`{item}`).
- **Las etiquetas de estado no viven en código:** `lib/order-tracking.ts`
  devuelve claves (`received`, `verifying`, `takeaway`…) y el componente
  las traduce bajo `tracking.*`. Mis pedidos (con cuenta) usa las mismas
  claves que el seguimiento de invitados: antes mostraba estados crudos.
- **El pedido se guarda en español.** `order_items.name` lo escribe el
  servidor desde la base: la cocina y el panel ven siempre el nombre
  original, aunque el cliente haya pedido en inglés. El seguimiento muestra
  por eso los nombres de los platos en español.
- **Los nombres de categoría** salen de `messages/*.json` (`categories.*`)
  porque la lista es fija en el código (`Category`). La columna
  `menu_categories.translations` queda sembrada con el inglés para cuando
  las categorías sean dinámicas (plataforma multi-tenant).
- **El panel administrativo sigue en español** (incluido el nuevo bloque de
  traducciones del editor). `ThemeToggle`, que comparten web y panel, ya
  pasa por i18n.
- **Playwright pide español** (`locale: "es-EC"`): Chromium enviaría inglés
  por defecto y la web arrancaría en inglés; la prueba del botón cambia el
  idioma de forma explícita.
- Se retiró del registro la nota técnica "Si eres el admin y quieres
  desactivar esto: Supabase → …", que no es un texto para clientes (el
  bloqueante sigue documentado en `docs/10`).

La migración `20261009120000` se aplicó en producción el 2026-10-09, con
permiso del autor, y `lib/database.types.ts` se regeneró con `supabase gen
types`, así que ya no lleva columnas añadidas a mano (desde H01, la CI falla si
ese archivo no coincide con las migraciones). Queda pendiente, con fase en
`docs/21`: el inglés de los 59 platos (H10) y enviar al cliente solo los
espacios de nombres de mensajes que usa cada página (H33).

## Riesgos

| Riesgo | Mitigación |
| --- | --- |
| Textos olvidados en español dentro de componentes | `scripts/verificar-i18n.mjs` (heurística en `npm run check` y CI) + revisión visual en inglés de cada pantalla |
| Mensajes de negocio generados en SQL | Traducción por código de error; el servidor no cambia |
| Tamaño del paquete de mensajes | Pendiente (H33): hoy `i18n/request.ts` carga todos los mensajes; la carga por espacio de nombres está planificada, no hecha |
| Traducciones de la carta desactualizadas | El panel marca los platos sin traducción y la web usa el español como respaldo |
| Traducción automática con errores de sentido («Ordenar» → «Tri» en francés, «Oveja Negra» → «Oie Noire») | Toda clave automática queda en `messages/pendientes/<idioma>.json` hasta que una persona la revise; las páginas legales lo avisan; los platos se corrigen en «Ver o corregir traducciones» y una corrección queda «manual» (fila 2.4) |

## Traducción automática (H10, 2026-10-10)

**Qué hay.** Siete idiomas en `i18n/config.ts` (`LOCALES`): español (fuente),
inglés (revisado por una persona) y cinco automáticos: francés, italiano,
alemán, portugués y chino simplificado. Cada uno tiene nombre nativo
(`LOCALE_NAMES`) y etiqueta BCP 47 (`LOCALE_TAGS`: `es-EC`, `en-US`, `fr-FR`,
`it-IT`, `de-DE`, `pt-BR`, `zh-Hans`), que va en `<html lang>`, en
`Content-Language` y en `Intl`. `HUMAN_LOCALES` dice cuáles revisó una
persona: en los demás, privacidad y términos muestran «traducción automática;
prevalece el español».

**Dónde corre el modelo.** Nunca en el navegador del visitante ni en Vercel.

- En el **navegador del admin**: un Web Worker (`lib/translate/worker.ts`)
  con `@huggingface/transformers` sobre ONNX Runtime. El runtime WASM se
  sirve desde `/ort/` en sus cuatro variantes (asyncify, jsep, jspi y simple;
  dentro del worker transformers.js elige la asyncify) y lo copia
  `scripts/copiar-ort.mjs` antes de `build` y `dev` (`public/ort/` está en
  `.gitignore`) y los modelos se descargan de
  Hugging Face a la caché del navegador la primera vez (~107 MB por par).
  La CSP del panel (`adminCsp` en `lib/csp.ts`) suma `'wasm-unsafe-eval'`,
  `connect-src` hacia `huggingface.co` y `*.hf.co` y `worker-src 'self'
  blob:`; la pública no cambia (`tests/unit/csp.test.ts` la compara
  carácter por carácter y `idiomas.spec.ts` lee las cabeceras reales).
  **Tres trampas que se vieron en producción (2026-10-10):** un Web Worker
  no hereda la CSP de la página sino la de la respuesta de su propio
  script, así que `next.config.ts` sirve el arranque
  `turbopack-worker-*.js` con la CSP del panel (si no, el worker no puede
  descargar los modelos); el worker se crea clásico, no `type: "module"`,
  porque ese arranque usa `importScripts`; y en Vercel ese arranque **no**
  vive en `/_next/static/chunks/` como con `next start`, sino en
  `/_next/static/immutable/chunks/` (el adaptador activa
  `supportsImmutableAssets`), así que la regla cubre las dos carpetas. La
  e2e crea el worker, lee la cabecera de su script, hace una petición real a
  Hugging Face desde él y pide la cabecera en las dos carpetas (la regla
  aplica aunque el archivo no exista).
- En **Node**, en la computadora del desarrollador: `scripts/traducir-mensajes.mjs`
  (`npm run i18n:add -- fr`, `npm run i18n:sync`, `--redo`) genera y completa
  `messages/<idioma>.json`; `scripts/traducir-carta.mjs` (`npm run i18n:carta
  -- pt`) hace lo mismo que «Traducir lo pendiente» desde la terminal: entra
  como admin con correo y contraseña de `.env.local`, pide el código de la
  app autenticadora si existe (H09), comprueba con `is_admin()` que la base
  reconoce la sesión antes de escribir y guarda con el mismo `update` del
  panel (RLS; nunca `service_role`). Los modelos quedan en
  `node_modules/.cache/ojo-traduccion`. Node 22.18+ carga los módulos `.ts`
  del proyecto sin compilar, por eso `lib/translate/` y `lib/menu-i18n.ts`
  usan importaciones relativas con extensión.

**Modelos y rutas** (`lib/translate/pairs.ts`):

| Idioma | Ruta | Modelo | Licencia |
| --- | --- | --- | --- |
| en, fr, it | directa es→xx | `Xenova/opus-mt-es-{en,fr,it}` (Helsinki-NLP Opus-MT, ONNX) | CC-BY-4.0 |
| de | pivote es→en→de | `Xenova/opus-mt-es-en` + `Xenova/opus-mt-en-de` (el par es→de directo degenera en la mitad de los textos: «der Kommission der Kommission…») | CC-BY-4.0 |
| zh | pivote es→en→zh | `Xenova/opus-mt-es-en` + `Xenova/opus-mt-en-zh` | CC-BY-4.0 |
| pt | pivote es→en→pt | `Xenova/opus-mt-es-en` + `Xenova/opus-mt-en-ROMANCE` con la ficha `>>pt_BR<<`, que el motor antepone a mano porque el tokenizador de transformers.js la parte | CC-BY-4.0 |
| ja | **sin ruta** | probados y descartados el 2026-10-10: M2M100-418M y mBART-50 (repiten la oración y cambian de idioma en este runtime), `opus-mt-en-jap` (Biblia) y una conversión de terceros de `opus-tatoeba-en-ja` (degenera). NLLB no se usa por licencia (no comercial) | — |

**Cómo se protege el texto** (`lib/translate/protect.ts`, `index.ts`):
los marcadores `{x}` y las etiquetas `<x>` se cambian por fichas `[0]`,
`[1]`… (se probaron seis formatos contra los modelos reales; los corchetes
con número son los únicos que sobreviven en todos); los mensajes con plural o
`select` ICU no se traducen; cada mensaje se parte en oraciones (los Opus se
entrenaron con oraciones) y se vuelve a unir (sin espacio en chino); el
remate de puntos que agregan los modelos cuantizados se recorta; al final se
comprueba que la traducción conserva exactamente los marcadores y que ninguna
etiqueta quedó vacía. Lo que no pasa queda en español y marcado. El motor
manda **un texto por llamada**: en un lote con relleno los textos cortos
degeneran («a fuego lento» → «au feu lent.,,,,,,,», «Bebidas» → una frase
sobre pesca) y uno a uno salen limpios; en CPU el lote tampoco acelera. Una
palabra suelta («Cantidad», «Gastos») también degenera: si el primer intento
sale mal y el texto es corto sin puntuación, se reintenta como oración
(«Cantidad.») y se quita el punto que devuelve el modelo (`--retry` en el
script repite solo lo que quedó en español). Los plurales ICU y los textos
que el modelo descolocó se tradujeron a mano para los cinco idiomas
(`scratchpad`, 2026-10-10) y ya no están en `pendientes`.

**Pendientes de revisar.** `messages/pendientes/<idioma>.json` lista cada
clave con su motivo (la lista está en `i18n/pending.ts`): `auto` (traducción
automática en esta computadora, sin revisar), `auto_ai` (con la IA del
servidor, B7.6, sin revisar), `icu`, `markers`, `empty` o `garbled` (se dejó
en español; la traduce una persona) y `copia_en` (texto del panel que se
dejó en inglés a propósito; ver «Textos nuevos del panel»).
`garbled` son las señales de degeneración que se vieron con los modelos
reales (ristras de signos, palabras o pares repetidos, textos tres veces más
largos: «der Kommission der Kommission…»); `--recheck` las aplica a lo ya
traducido sin cargar el modelo. Revisar es
editar `messages/<idioma>.json` y borrar la clave de `pendientes`.
`npm run i18n:check` exige que los archivos de `messages/` sean exactamente
`LOCALES`, que `pendientes` solo nombre claves existentes con motivos
conocidos, y resume cuántas faltan por idioma. Configuración → Idiomas
muestra los mismos conteos.

**Panel (H10).** Configuración → Idiomas (estado por idioma: web y platos, y
«Traducir lo pendiente», que rellena en el navegador los textos vacíos de
todos los platos y los guarda) y, hasta la fila 2.4, «Traducir lo que falta»
en el editor de cada plato, que rellenaba los campos vacíos para revisarlos
antes de Guardar. Regla del dueño de entonces (DR15): los nombres comunes se
traducen («Oveja Negra» → «Black Sheep») y los platos típicos conservan su
nombre («Yaguarlocro»). **Desde la fila 2.4 (2026-10-15) los nombres quedan
en español** y el botón del editor desapareció: ver la última sección.

**Fuentes para chino.** No se agregan fuentes propias: Inter y Playfair no
tienen glifos CJK y el navegador cae a la fuente del sistema (PingFang,
Microsoft YaHei, Noto Sans CJK), que es lo que hacen la mayoría de los
sitios; `lang="zh-Hans"` elige los glifos simplificados. Cargar Noto Sans SC
costaría decenas de reglas `@font-face` para todos los visitantes.

**Calidad y honestidad.** Es traducción automática gratuita: hay errores de
sentido (en francés «Ordenar» salió «Tri» y «Inicio», «Sommaire») y en chino
el pivote agrega ruido. Por eso todo queda marcado para revisar y las páginas
legales lo avisan. Agregar un idioma sigue siendo una línea en
`i18n/config.ts`, una ruta en `pairs.ts`, un comando, un commit y un deploy.

## Traducción al guardar el plato (fila 2.4, 2026-10-15)

**Pedido del dueño (plan de la fase 2, fila 2.4).** «Desaparecen los 24
campos de idiomas (queda un enlace plegado “Ver o corregir traducciones”).
Al guardar, el plato se traduce solo en tu PC […], con aviso de avance y
reintento. Si guardas desde el celular, se traduce después, al abrir el
panel en la PC. Los nombres de los platos quedan en español […]. Guardar los
ingredientes ya no borra sus traducciones.» Antes (H10) había que pulsar
«Traducir lo que falta» en cada plato o «Traducir lo pendiente» en
Configuración → Idiomas.

**El editor.**

- Los 24 campos (6 idiomas × nombre, descripción, combo y aviso) quedan
  plegados en «Ver o corregir traducciones» (`MenuItemTranslationsFields`,
  un `<details>`). Cada campo dice qué hizo el traductor: «automática»,
  «corregida a mano», «no se pudo traducir: escríbela tú» o «se traduce al
  guardar».
- Guardar escribe primero el español y cierra el modal. En una computadora,
  el plato entra a la cola del traductor del panel
  (`DishTranslationProvider`, en el layout) y se traduce a los seis idiomas
  con un aviso en la esquina («Traduciendo «Piña Lamb» al francés… (2 de
  6)», más la descarga del modelo la primera vez) y «Reintentar» si falla.
  No bloquea: se puede seguir trabajando y cambiar de pantalla, y el aviso
  se puede cerrar también mientras traduce.
- El borrador se arma al abrir el editor, no con cada refresco de la
  pantalla: al terminar, el traductor refresca Menú (e Idiomas) y antes eso
  devolvía el formulario abierto a lo que había en la base. Si llega una
  versión más nueva del plato con el editor abierto, lo que el dueño no tocó
  toma lo nuevo, lo que escribió se conserva (`rebaseDraft`, mezcla de tres
  vías) y el editor lo avisa. En otras pantallas el traductor no refresca:
  podía pisar un formulario abierto.
- En un celular o un equipo chico no se traduce: el plato queda
  «traducción pendiente» (etiqueta en Menú) y el aviso lo dice. Al abrir el
  panel en una computadora, cuando el navegador queda libre, la cola traduce
  los pendientes en segundo plano.
- Los nombres quedan en español: el traductor solo toca la descripción, el
  combo y el aviso (`AUTO_FIELDS`). Un nombre traducido («Black Sheep») se
  escribe a mano en el plegable.
- «Traducir lo pendiente» de Configuración → Idiomas usa la misma cola: un
  solo Web Worker por pestaña (cada modelo ocupa cientos de MB). Traduce
  aunque el equipo no sea una computadora, porque lo pide el dueño a
  propósito.

**Qué equipo traduce** (`lib/translate/device.ts`, `canTranslateHere`). H10
no tenía un criterio: traducía donde se pulsara el botón. Se fijó aquí:

1. hace falta Web Worker y WebAssembly;
2. un navegador automatizado (`navigator.webdriver`: Playwright, bots) no
   traduce, así las e2e nunca descargan los modelos;
3. un celular o una tableta no (`userAgentData.mobile`, el agente de usuario
   o un iPad que se presenta como Mac): 680 MB de datos, memoria limitada y
   un solo hilo. Como el agente engaña (una tableta Android o un celular en
   «Sitio de escritorio» se presentan como Linux de escritorio), también se
   mira el puntero: pantalla táctil (más de un punto de toque y puntero
   principal grueso) sin ningún puntero fino (`any-pointer: fine`) no
   traduce; una laptop táctil con panel táctil sí;
4. tampoco con el ahorro de datos del navegador (`connection.saveData`);
5. ni un equipo con menos de 4 núcleos o menos de 4 GB, cuando el navegador
   lo dice (Safari y Firefox no informan la memoria y se acepta).

Si el dueño lo pide a propósito (Configuración → Idiomas, «Reintentar»), se
traduce en cualquier equipo.

**Automática o corregida** (`menu_items.translations_auto`, reglas en
`lib/translate/menu-batch.ts` y `dish-marks.ts`):

| Marca del campo | Qué significa | Qué hace el traductor |
| --- | --- | --- |
| Huella del español (FNV-1a de 32 bits, 8 cifras hexadecimales), con texto | Traducción automática de ese español | La rehace si el español cambió; si no, nada |
| Huella, sin texto | El modelo no pudo (degeneró o perdió un marcador) o su traducción no cabía en la base | Queda en español; no se reintenta en cada apertura, solo si el español cambia o a pedido (Configuración → Idiomas y «Reintentar», `retryFailed`) |
| `manual` | El dueño la escribió o corrigió en el plegable | Nunca la pisa |
| Sin marca | Anterior a 2.4 (H10 o a mano) | La respeta. Si el dueño cambia ese español en el editor, se adopta como automática del español viejo y se rehace |

Vaciar un campo lo devuelve al traductor. Si el dueño borra la descripción
en español, se quita su traducción automática; la manual queda. Lo que la
base rechazaría no se manda: una traducción de más de 600 letras (el tope
de `is_translations`) cuenta como «no se pudo», y si la columna entera
pasara de 8 000 se quitan, de mayor a menor, las automáticas de esa pasada.
El editor limita la descripción y el combo a 600 y el aviso a 160. La huella se
calcula solo en el navegador (un algoritmo, un lugar, con sus vectores de
prueba): sirve para saber si el español cambió, no es seguridad. La base
valida la forma de la columna con `is_translations`, el mismo check que
`translations`.

**Dónde vive «pendiente de traducir» y por qué una columna.**
`menu_items.translation_pending boolean not null default false` (migración
`20261015120000`). Se descartó derivarlo de las marcas en el navegador:

- con la columna, el panel pregunta solo por los pendientes (casi siempre
  ninguno) en vez de bajar la carta entera al abrir cada pantalla;
- la marca la pone la base: el disparador `menu_items_translation_pending`
  la enciende cuando la descripción, el combo o el aviso cambian por la API
  (el editor, los scripts), aunque el cliente mande `false` en la misma
  escritura; el nombre y el precio no la encienden;
- la apaga el traductor en una escritura que no toca el español, y solo si
  el plato no cambió desde que lo leyó (`updated_at`); si cambió, lo vuelve a
  leer, hasta dos veces;
- las sesiones sin claims de la API (migraciones, semilla, restaurar un
  respaldo) no marcan, como `guard_menu_item_tax`;
- los 59 platos de producción quedan en `false`: lo que ya les falte se
  traduce con «Traducir lo pendiente».

**La cola no se traba.** Un fallo del motor (el worker no carga, se cortó la
red en la descarga) corta la cola y ofrece «Reintentar»; el worker caído se
termina y el reintento levanta uno nuevo, y uno que se queda callado más de
dos minutos cuenta como caído (`use-translator.ts`). Un plato que no se
puede leer o guardar no corta la cola: los demás siguen, ese queda
pendiente y el aviso lo nombra («No se pudo guardar la traducción de…»; si
fue un check de la base, dice que hay que acortar el texto a mano). Los
platos que cambiaron mientras se traducían también se avisan. Entre
pestañas, la Web Locks API (`navigator.locks`, `tab-lock.ts`) deja traducir
a una sola: la pasada de pendientes no espera (si otra pestaña traduce, no
hace nada) y lo guardado espera su turno y relee el plato.

**El editor no pisa al traductor.** Si el dueño no toca el plegable, el
guardado no manda las traducciones (el traductor pudo escribirlas mientras
el editor estaba abierto). Si las toca, el guardado exige que el plato no
haya cambiado desde que se abrió; si cambió, no escribe nada, relee el
plato, mezcla lo que el dueño escribió sobre lo nuevo y deja el editor
abierto: «Se cargó lo nuevo y se conservó lo que escribiste: revísalo y
vuelve a guardar». `npm run i18n:carta` sigue la misma regla: guarda cada
plato con su `updated_at` y, si cambió mientras traducía, lo relee y rehace
la mezcla sobre lo nuevo (lo corregido a mano queda), sin volver a traducir
lo ya traducido.

**Ingredientes.** H28 guardaba `coalesce(r->'translations', '{}')`: como el
editor no manda traducciones por ingrediente, guardar los ingredientes las
borraba (diagnóstico del 14-oct). Desde `20261015120000`,
`save_menu_item_components` las conserva cuando la fila no las trae (o trae
`null`): las del mismo ingrediente si conserva su nombre, o las de un
ingrediente del plato con el mismo nombre (uno que vuelve sin id). Un
ingrediente que cambia de nombre pierde las suyas (eran del nombre viejo) y
un objeto, incluido `{}`, las reemplaza. De paso, todo se valida antes de
escribir la primera fila (una fila mala ya no deja guardadas las anteriores)
y nada llega sin validar a un cast o a un check: una casilla «x», alérgenos
que no son lista o una clave de capa rara son `invalid_input`, no un error
500. Los ingredientes se traducirán solos en la fila 5.1.

**Carta pública.** `menu-loader.ts` quita `translations_auto` y
`translation_pending` antes de cachear: no viajan en el HTML. Por la API sí
se pueden leer (revisión TR-15): se decidió dejarlo así y está explicado en
`docs/02` (no son datos personales y cerrarlas por columna no alcanza a los
clientes con cuenta).

**Pruebas.** Unitarias `traducir-al-guardar.test.ts` (la huella con vectores
conocidos; los estados de un campo; el nombre nunca se traduce; lo manual no
se pisa; lo anterior a 2.4; la decisión del editor; qué equipo traduce; la
cola con un traductor simulado: avance por idioma, plato que cambió, fallo
del motor con reintento e intento fallido que no se repite) y
`translate-carta.test.ts` (el script con las reglas nuevas); SQL
`scripts/sql/verificar-traducciones.sql` (en la suite; con el cuerpo de H28
falla: «la lechuga perdió su traducción»); `verify:schema` §8u-bis (también la condición de `updated_at` con el valor
que devuelve PostgREST); unitarias `traducir-revision.test.ts` (la revisión
adversaria: el tope de la base, la cola que sigue, el reintento a pedido,
la tableta en modo escritorio, el candado entre pestañas y la mezcla del
borrador); e2e `traducir-al-guardar.spec.ts` (los campos no se ven y el
plegable sí; en un equipo chico que no parece automatizado, porque la
prueba oculta `navigator.webdriver` para que decidan el núcleo y el 1 GB,
guardar deja el pendiente, avisa y no levanta el worker).

**Lo que queda.**

- Los nombres que H10 tradujo solo en producción (el diagnóstico vio «Piña
  Lamb» → «Pineapple, not further worked than hot-rolled») siguen guardados:
  son datos y la migración no los toca. Quitarlos es decisión del dueño (en
  el plegable, plato por plato, o con un script y su permiso).
- Los ingredientes se traducen solos en la fila 5.1; las 14 categorías
  entran en la revisión de la fila 8.5.

## La cola de traducción en el servidor (B7.1, 24-oct)

**Por qué.** Hasta aquí traducía solo el navegador del panel (fila 2.4): un
plato cargado desde el celular quedaba «pendiente» hasta que alguien abriera
el panel en una computadora, y solo se traducían la descripción, el combo y
el aviso, desde el español (H-1, H-2, H-4 a H-6 del informe del plan de
cierre). B7.1 deja en la base una cola que traduce un proceso del servidor
(la Edge Function `translate`, B7.2), con su tope de gasto propio.

**Dos motores** (`app_settings.translation_engine`, Q-B7.1):

- `browser_free` (de fábrica, con el que se publica): todo sigue como en 2.4.
  No hay cola ni corridas vacías: la tarea `translation-dispatch` no despierta
  a nadie.
- `ai`: el dueño lo enciende en Configuración → Idiomas (B7.8) cuando cargue
  la clave y apruebe el gasto. Al encenderlo se encola lo que falta de la
  carta; al apagarlo, la cola se vacía y el panel retoma por
  `translation_pending`.

**Qué se encola** (solo lo que escribe la API: el panel desde cualquier
equipo, un script con la sesión del dueño). Cada campo de un plato con algo
que hacer en algún idioma (falta o quedó vieja su traducción), con los mismos
estados que el panel (`fieldState`): la descripción, el combo, el aviso, el
título de las opciones («Tamaño»), el nombre de cada opción (`opt_<clave>`) y
el nombre del plato solo si es un «nombre común» (casilla
`translate_name`, Q-B7.3: «Limonada» sí, «Oveja Negra» no). También el nombre
de cada ingrediente y de cada categoría nueva o renombrada (las de siempre
siguen con su traducción revisada en `categories.*`). Lo corregido a mano
(«manual») y lo anterior a 2.4 no se encolan ni se pisan; un campo vaciado,
una opción quitada o un nombre que deja de ser común pierden su traducción
automática.

**Cómo se aplica.** La función toma hasta 40 textos, los traduce y los
devuelve; `translation_apply` escribe cada uno solo si el español no cambió
mientras tanto (si cambió, ese trabajo se salta y queda el del texto nuevo).
Cada traducción lleva la huella del español, la misma que calcula el panel,
así los dos motores se entienden. Lo que no llegó o es más de 3 veces más
largo que el español queda «no se pudo» y se reintenta con «Reintentar
fallidos».

**Escrito en otro idioma** (B7.3, Q-B7.2). La IA dice en qué idioma venía el
texto. Si no era español, el español que ella da pasa a la columna (la cocina,
la comanda y la factura van en español) y lo que escribió el dueño queda como
su traducción, corregida a mano, en ese idioma. Queda en la bitácora
(«Pasó a español un texto de la carta escrito en otro idioma»).

**El gasto.** Tope propio de 0,50 USD al mes (`ai_translation_monthly_cap_usd`,
0 a 0,50), dentro del semanal y el mensual de la IA: `ai_reserve` frena la
traducción primero por el suyo. Con un tope lleno la tarea no despierta a la
función.

**La función que traduce** (B7.2, `supabase/functions/translate/`). La
despierta pg_cron cada 5 minutos solo si hay algo que hacer; toma hasta 40
textos, los parte en llamadas de hasta 20 (`lib/ai/translate.ts`, en el
espejo de Deno) y le pide a Haiku 5.5, por texto, el idioma en que venía, el
español y los seis idiomas, con el glosario de alérgenos de la carta
revisada en el prompt. Antes de guardar, cada traducción pasa la revisión de
B3.2: las `{variables}` y `<etiquetas>` del original, nada degenerado y
ninguna palabra de los errores graves que ya hubo (F-48); la que no la pasa
queda en español («no se pudo») en vez de mostrarse mal. Sin la clave de la
IA, en producción no toma nada (la cola espera) y en la pila local traduce
un simulado («(fr) Seco de chivo»), que sirve para probar todo el camino sin
gastar. Un tope, el tiempo o una falla de la base devuelven los textos a la
cola sin gastarles un intento; una falla de la IA sí.

**El detector de idioma** (B7.3, `lib/translate/detect-pure.ts`): palabras
frecuentes de una carta en cada idioma; con dos o más de otro idioma, y más
que del español, dice ese; ante la duda, «es». Lo usan el simulado y el
traductor del navegador: un texto que no parece español no se traduce ahí
(saldría basura) y el plato queda pendiente, con un aviso que propone
escribirlo en español o encender la traducción en el servidor
(`foreignFields`, `runDishQueue`).

**Opciones, nombre común e ingredientes en la carta** (B7.4). La carta
traducida muestra el título de las opciones (`variant_title`) y el nombre de
cada opción (`opt_<clave>`, `optionField` en `lib/translate/fingerprint.ts`,
la misma regla que `translation_option_field`), además del nombre de cada
ingrediente, que ya se mostraba. El editor tiene la casilla «Nombre común»
(`translate_name`, Q-B7.3) y ya no borra esas traducciones al guardar
(`compactTranslations` conserva las opciones y su título). Como la etiqueta
de una opción puede verse traducida, el carrito manda su clave
(`variant_key`, `docs/03`). Las categorías siguen con su traducción revisada
de `categories.*`: en la web son una lista fija del código, así que la cola
solo las traduciría si algún día se crean desde el panel. Con el navegador,
las opciones, los ingredientes y el nombre común no se traducen solos: eso lo
hace la traducción en el servidor.

**En el panel** (B7.8). Configuración → Idiomas tiene la tarjeta
«Traducción en el servidor (con IA)» (`ServerTranslationCard`): encenderla
pide confirmación (dice el tope del mes), muestra la cola (en la cola,
fallidos, traducidos este mes), el último aviso (por ejemplo, la clave que
falta), el gasto del mes contra su tope y el campo del tope (0 a 0,50), y
ofrece «Traducir ahora» (llama a la función con la sesión del dueño, sin
esperar los 5 minutos) y «Reintentar fallidos». Con ella encendida, el
traductor del navegador no traduce platos solo (`DishTranslationProvider`
recibe el motor desde el layout), «Traducir lo pendiente» queda desactivado y
guardar un plato avisa «Este plato se traduce en el servidor en unos 5
minutos».

**Lo que encontró la revisión adversaria de la base (24-oct, F-113 a
F-119).** El tope de la traducción ya no se salta con el nombre del paso
(«Translate»). Un texto escrito en un idioma que la carta no maneja (japonés,
ruso…) ya no se pierde: el trabajo falla con su motivo y el texto queda como
está; desde los seis de la carta, el español de la IA tiene que tener un largo
razonable y la bitácora guarda el original. La categoría solo llena los
idiomas que le faltan y, al renombrarla, suelta los nombres viejos. Apagar la
IA con una tanda en vuelo deja el plato pendiente para el panel; dos tandas a
la vez no se traban; el combo llega hasta 600 caracteres, como la
descripción; archivar un plato saca de la cola también sus ingredientes.

El detalle de tablas y funciones está en `docs/02` («La cola de traducción
en el servidor» y la sección que le sigue). Pruebas:
`scripts/sql/verificar-cola-traduccion.sql` (siete partes, siete mutantes), `verify:schema` §8u-bis2,
`tests/unit/cola-traduccion.test.ts`, `translate-batch-pure.test.ts` y
`detect-pure.test.ts`, más una sonda local de punta a punta (la función con
el simulado: un plato en español, otro en inglés y un ingrediente en
inglés) y la e2e `traducir-en-servidor.spec.ts` (encender, guardar un plato,
«Traducir ahora» y la carta en francés con la descripción traducida).

## La web pública, revisada en los 5 idiomas (fila 8.5, 2026-10-21)

Los ~500 textos públicos por idioma que la traducción automática (H10) había
dejado «por revisar» se revisaron uno por uno en francés, italiano, alemán,
portugués (Brasil) y chino simplificado, con el español como fuente y una
terminología fija por idioma (pedido, carta, reserva, comprobante, factura,
consumidor final). Cambiaron 1 757 de 2 535 textos; los demás estaban bien.

- **Errores graves que había:** los alérgenos (en alemán y portugués
  «mostaza» decía «guisantes»; en francés «apio» decía «cítricos»; en chino
  «mostaza» decía «judías verdes»), «Cervezas» como «bayas», el barrio
  Carcelén como «cárcel», «Mesa {n}» como «Funcionarios» o «Escritorio»,
  «Cancelado» como «Murió», «Factura» como «Gráfico» y «Pedido» como «Orden»
  u «orden militar» en decenas de textos (F-48 de `docs/41`).
- **Tratamiento:** «vous» en francés, «tu» en italiano, «du» en alemán,
  «você» en portugués y «您» en chino, en todos los textos.
- **Se respetan** las variables ICU y las etiquetas: el script de aplicación
  rechaza un texto si cambia sus `{variables}` o sus `<etiquetas>` (no
  rechazó ninguno). Los nombres propios (El Ojo del Amo, Carcelén, Quito,
  RUC, WhatsApp, «Seco de chivo») quedan como están.
- Los textos revisados salen de `messages/pendientes/<idioma>.json`. Siguen
  ahí los del panel (copias en inglés, fila 8.1).
- Las páginas legales siguen avisando que son una traducción y que prevalece
  el español: las revisó un traductor, no un abogado.

## El pedido guiado revisado y la revisión automática (B3.2, 2026-10-23)

Los 141 textos nuevos del pedido guiado (`guided.*`, fila 6.1) habían
entrado con la traducción automática sin revisar y repetían los errores de
8.5 («La carta» como «La lettre», «Mesa» como «Schreibtisch», «Pedido» como
«Befehl», «ordem» o «命令», «Alergia» como «Agarrafa»; F-76 de `docs/41`).
Antes de publicar la rama se revisaron los 705 textos uno por uno, con la
misma terminología y el mismo trato de 8.5; cambiaron 528.

**`npm run i18n:revisar`** (`scripts/revisar-traducciones.mjs`; lógica en
`lib/translate/review-pure.ts`, pruebas en
`tests/unit/revisar-traducciones.test.ts`) hace por máquina lo que no debería
buscarse a ojo antes de publicar textos traducidos:

- las `{variables}` y `<etiquetas>` tienen que ser las del español;
- lo que quedó en español o en inglés (en lo recién traducido, cualquier
  copia; en lo ya revisado, solo las frases: «Total» se escribe igual en
  varios idiomas). Los iguales a propósito (cognados como «Consumidor final»
  en portugués) están en `SAME_ON_PURPOSE`;
- lo que el modelo repitió o hizo crecer demasiado (`looksGarbled`);
- las palabras de los errores graves que ya hubo (`BLACKLIST`: «Erbsen»,
  «Schreibtisch», «Befehl», «ordem», «命令»…);
- si el español nombra un alérgeno, la traducción lo nombra como la carta
  (el glosario sale de las claves `allergens.*` revisadas en 8.5, una sola
  fuente).

Por defecto revisa lo anotado en `messages/pendientes` (sin las copias en
inglés del panel, que son la fila 8.1); `--solo guided` limita a un prefijo,
`--idioma fr` a un idioma y `--todo` revisa todo, revisado o no. Sale con 1 si
encuentra algo. No traduce ni corrige: el sentido lo revisa una persona.
`--solo guided --todo` queda sin hallazgos desde el 23-oct.

**B7.5 (24-oct) lo amplía.** Además de lo anterior:

- **Consistencia:** un texto nuevo (anotado en `pendientes`) que traduce
  distinto un español que ya se revisó igual en otra clave se avisa
  (`inconsistencies`), salvo que lo revisado ya tenga dos formas (ahí manda
  el contexto).
- **Términos fijos de la 8.5** (`lib/translate/glossary-pure.ts`): pedido,
  mesa, la carta, platos, reserva, comprobante, factura, consumidor final,
  para llevar, a domicilio, bebidas, alergias, cantidad, transferencia, en
  camino, teléfono, dirección, correo, ingredientes y personas, tomados de
  claves ya revisadas (una sola fuente, como los alérgenos): con los doce
  alérgenos, 32 por idioma. En francés, italiano y portugués se avisan
  aparte («⚠ términos») y no frenan, porque una traducción libre que está
  bien («reserva tu mesa» → «réservez votre table») también los nombra
  distinto; en alemán (palabras compuestas) y chino (abreviaturas) solo van
  al prompt. El español se compara como palabra entera («facturación» no
  nombra «Factura») y la traducción por su raíz («piatto» vale por
  «Piatti»).
- **Largo:** lo que crece más de 3 veces sigue siendo «degenerado»
  (`looksGarbled`).
- Al estrenarlo se unificaron siete textos revisados con lo que dice la
  mayoría: en portugués «nota» → «fatura» (cuatro textos del pedido guiado;
  23 de 27 decían «fatura») y en italiano «e-mail» → «email» (tres; 18 de
  21 decían «email»).
- La retrotraducción de una muestra con IA queda para B7.7, con la clave.

## Completar los idiomas y el panel sin textos fijos (B7.6, 24-oct)

**El panel entero, sin textos fijos.** `SCAN_TARGETS` de
`scripts/verificar-i18n.mjs` ya no es una lista de pantallas que solo
crecía: cubre todo `app/admin`, `components/admin` y `components/platform`.
Pasaron a claves los textos que quedaban (191 claves nuevas en 30 archivos):
el inicio del panel, Datos, el editor del plato y su fila, la carta de
«Nueva orden», Finanzas (Diario, Contraste, el selector de fechas, las
tarjetas y los gráficos), Gastos (sus tres páginas, el formulario y la fila
de cada gasto) y el título de la pestaña del panel. En español no cambió
ningún texto (las e2e los buscan por su nombre), salvo el aviso de Datos al
borrar comprobantes, que ahora dice el plural bien («1 comprobante borrado del
bucket», no «comprobante(s)»; `retencion.spec` lo busca así). Las fechas y los meses de
esas pantallas salen en el idioma del panel (`useLocale`/`getLocale`,
`localeTag`; `calendarPeriods` recibe el idioma).

El escáner veía el texto entre dos etiquetas, cuatro atributos y los avisos.
Se le escapaban cuatro formas, que ahora también mira (F-104 de `docs/41`):

- el texto pegado a una expresión: «Neto {monto}», «{n} días anteriores»;
- `label="…"`, la etiqueta de las tarjetas y los campos del panel;
- una plantilla en esos atributos: `` label={`Neto hoy · ${x}`} ``;
- el nombre de una serie de un gráfico (`<Bar name="Ingresos">`, sale en la
  leyenda): solo el que empieza con mayúscula, porque los `name` de los
  campos de un formulario van en minúscula.

Una comilla invertida cuenta como código (`a > MAX ? `${a}…` : a`) y «km»
se permite (se escribe igual en los siete idiomas). También mira los `.ts`
(hooks y ayudas, solo sus avisos) y el texto fijo de un aviso aunque vaya en
una expresión (`toast.success(ok ? "Guardado" : "Falló")`, `?? "…"`): así
salieron los siete textos del editor del plato (`use-menu-item-editor.ts`:
«Plato creado» y las validaciones). Lo que el escáner sigue sin ver: textos
en objetos (`{ label: "…" }`), los que una función devuelve para mostrarlos
después y los mensajes que vienen de la base, que van en español por regla
(`docs/03`).

**Los errores del panel, en su idioma (F-107).** El panel y el código que no
es un componente muestran los errores técnicos con `friendlyError` (35 usos
en 30 archivos), que leía siempre el español de `errors.*`. Desde B7.6 toma
el idioma de la página (el `lang` de `<html>`, que pone el servidor; fuera
del navegador, el español) y la copia chica `lib/i18n/client-messages.json`
(`npm run i18n:cliente`) lleva los `errors.*` de los siete idiomas, unos
2 kB más. La web pública sigue con `useFriendlyError`.

**`npm run i18n:completar`** (`scripts/completar-i18n.mjs`; lo puro en
`completar-i18n-pure.mjs`, `mensajes-pure.mjs` es común con `i18n:check` e
`i18n:add`) toma las claves que en fr, it, de, pt y zh siguen sin traducir
(por defecto las `copia_en` y las que falten) y las traduce:

- `--engine ai`: la IA del servidor (acción `texts` de la Edge Function
  `translate`), con la sesión del dueño (correo, contraseña y el código de
  la app autenticadora, como `i18n:carta`; nunca la clave `service_role`);
- `--engine local`: los modelos de esta computadora (H10, gratis y con más
  errores).

El motor es obligatorio: ni gastar en la IA ni cargar los modelos por
descuido. Otras opciones: los idiomas, `--motivos`, `--solo <prefijo>`,
`--limite`, `--max-usd` (0,50 por defecto: no empieza una petición cuyo peor
caso lo pasaría), `--dir` (otra carpeta, para probar), `--simular` (cuántas
claves y cuánto costaría como mucho, sin traducir ni escribir) y `--si`.
Contra un servidor que no es el local pregunta antes de usar la IA, y no
guarda en `messages/` lo que devuelve el simulado de la pila local. Lo
traducido queda marcado (`auto_ai` o `auto`) para `npm run i18n:revisar`; lo
que no pasó la revisión sigue como estaba y sale en el resumen con su
motivo; los plurales ICU se listan para traducirlos a mano. Guarda después
de cada petición: si se corta, se retoma donde iba.

**La acción `texts`** (`lib/ai/translate-texts.ts` y
`translate-texts-reply.ts`, en el espejo de Deno): solo con la sesión del
dueño (el token del despertador es para la cola y recibe 403) y sin
depender del motor de la carta (`translation_engine`: la pide el dueño
cuando la necesita), hasta 40
mensajes por petición y 20 por llamada, los cinco idiomas de una vez, con el
inglés revisado como referencia y la clave del mensaje (dice en qué pantalla
aparece). Las `{variables}` y `<etiquetas>` viajan como fichas `[0]` y
vuelven solo si la IA las conservó; los plurales ICU no se mandan. El prompt
lleva los 32 términos por idioma de la 8.5 (los 20 de
`glossary-pure.ts` y los alérgenos: 12 hasta D129, 14 con la piña y el ajo), que el espejo genera de las claves
revisadas (`TEXTS_GLOSSARY` en `_shared/ai/translate-glossary.ts`). Cada
traducción pasa la revisión de B3.2 (`reviewText`, sin copia estricta:
«Notes» se escribe igual en francés); los términos no frenan (B7.5). Haiku
5.5, esfuerzo bajo, sin respaldo; el paso `translate_texts` cuenta en el tope
de la traducción (0,50 USD al mes) y queda en `ai_runs` (`docs/16` §11).

**Lo que encontró la revisión adversaria (24-oct, F-108 a F-112).** La IA
devuelve la clave de cada mensaje y, si no es la suya, el mensaje se descarta
(`mismatch`): así dos respuestas cruzadas no se guardan; en la cola de la
carta, con el texto en español, repite el español y se compara. Un apóstrofo
recto pegado a una `{variable}` o `<etiqueta>` pasa al tipográfico (’): en ICU
el recto la rompe. El script revisa otra vez lo que vuelve del servidor,
cuenta el reintento en el peor caso, no pisa una `copia_en` ya traducida a
mano, escribe los archivos de una sola vez, para con Ctrl-C al terminar la
petición en curso y cierra solo su propia sesión (antes cerraba la del dueño
en todos sus equipos, como `i18n:carta`). Queda como está: pedir un solo
idioma traduce los cinco (se cobran los cinco; la corrida de B7.7 pide los
cinco juntos) y el glosario de alérgenos va en el prompt sin descartar
traducciones (B7.2).

**Cuánto cuesta.** Quedan 3 591 claves `copia_en` por idioma (29 son plurales
ICU). En el peor caso (cada llamada gasta todos los tokens que pide) cada
texto cuesta 0,00015 USD en los cinco idiomas (`traducir-textos.test.ts`
lo imprime) y las 3 591, ≈ 0,54 USD; lo real ronda un tercio, ≈ 0,20 USD,
dentro del tope del mes. La corrida real es B7.7 y necesita la clave y el
permiso del dueño.

**Que no vuelva a pasar (H-9).** `i18n:check` falla si un texto de fr, it,
de, pt o zh queda igual al inglés (y distinto del español) sin estar anotado
en `pendientes/<idioma>.json`: así un texto nuevo no se queda en inglés sin
que nadie lo sepa. Los que se escriben igual a propósito («Notes», «Version
{version}», «Grill», «Email») están en
`messages/revisadas/igual-al-ingles.json` (79 al estrenarla, revisados uno
por uno); si uno deja de ser igual, el chequeo pide sacarlo de la lista. Lo
igual en los tres idiomas (la marca) no cuenta. Al revisar un texto de la
máquina que quedó igual al inglés y está bien así, se borra de `pendientes`
y se agrega a esa lista.

**Los alérgenos, en los siete idiomas (F-48).** `i18n.test.ts` exige que
cada alérgeno de la base (`ALLERGEN_LABELS`) tenga nombre en cada idioma,
revisado (fuera de `pendientes`) y distinto del español, salvo los cognados
revisados («Gluten» en inglés, francés y alemán; «Lácteos» y «Sulfitos» en
portugués). La e2e de `idiomas.spec.ts` crea un plato con los doce desde el
editor y comprueba que la carta los muestra con ese nombre en los siete
idiomas. Las alergias de la comanda las prueban `alergias-cuenta.spec` y
`verificar-reservas.sql` (F-58).

**Probado.** `traducir-textos.test.ts` (14: la petición, las fichas, los
lotes, el costo, la revisión y el simulado con `runStep`),
`completar-i18n.test.ts` (13) e `i18n.test.ts` con la regla Q-B7.5; en local,
el script contra la función servida con el simulado: 60 claves → 300
traducciones en una copia de `messages/`, solo esas claves y con su marca;
otra corrida con un plural ICU y `{variables}`; la negativa a guardar el
simulado en `messages/`, y una sonda con las cinco formas nuevas del
escáner. Las filas de `ai_runs` de las pruebas se borraron. Sin ejecutar: el
403 con el token del despertador (en la base local no hay token, y crearlo
despertaría `sri-dispatch`).

