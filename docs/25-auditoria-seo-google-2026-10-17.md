# 25 · Auditoría SEO y Google — 2026-10-17

**Estado:** auditoría cerrada; correcciones pendientes de autorización y del
cierre del desarrollo. **Sitio:** https://ojo-del-amo.vercel.app/.

Este documento conserva los resultados de la auditoría realizada con Codex
y el plan final acordado con el autor. No implementa correcciones ni autoriza
cambios. Complementa [24 · SEO](24-seo.md), [10 · Estado y pendientes](10-estado-y-pendientes.md)
y [21 · Hoja de ruta](21-hoja-de-ruta.md).

El nombre de archivo solicitado estaba libre. El prefijo 25 también se usa
en `25-gerencia-rrhh-activos.md`; este informe conserva expresamente el nombre
pedido, sin renumerar documentos ni modificar el índice.

## 1. Alcance, evidencia y límites

- Lectura del código y documentación relacionados con SEO, arquitectura
  pública, internacionalización, pruebas y despliegue; consultas HTTP públicas
  el 17 de octubre de 2026.
- Inventario y búsquedas transversales sobre 74 archivos Markdown. No se
  afirma una lectura íntegra de los aproximadamente 3,1 millones de caracteres
  ni una auditoría exhaustiva de todas las RPC, seguridad, finanzas o nómina.
- Estado de Google Search Console **confirmado por el autor en esta
  conversación el 17/10/2026**. Codex no accedió directamente a la cuenta ni
  verificó sus informes autenticados.
- Las peticiones con user-agent de Googlebot comprueban la respuesta a ese
  identificador; no prueban el acceso desde la infraestructura real de Google.
- No se ejecutaron `npm run check`, build, pruebas de base ni e2e durante la
  auditoría. Las comprobaciones HTTP y la lectura de pruebas no equivalen a
  una suite aprobada ni a una medición actual de Core Web Vitals.
- No se modificaron código, configuración, producción ni datos. La única
  escritura autorizada al cerrar la auditoría es este documento; sin commits,
  push, migraciones, despliegues ni solicitudes de indexación.

## 2. Estado confirmado de Search Console al 17/10/2026

| Elemento | Estado comunicado por el autor |
| --- | --- |
| Portada `/` | Indexada correctamente |
| Sitemap | Procesado por Google; descubrió las cinco URLs |
| `/menu` | Todavía no indexada; la inspección indica URL no reconocida y ningún rastreo registrado |
| `/sitemap.xml` y `/robots.txt` | Funcionan correctamente |
| Desarrollo | En curso; Claude continuará terminando las funcionalidades |

El sitemap procesado y la inspección de `/menu` describen informes distintos:
el primero confirma descubrimiento de las URLs del archivo, pero no demuestra
que Google haya rastreado o indexado cada una. No hay evidencia de que `/menu`
esté excluida por `noindex`. La causa exacta de la ausencia de rastreo no quedó
determinada.

### Decisión vigente

**Mantener indexada la portada y no solicitar nuevas indexaciones manuales
hasta finalizar el desarrollo.** Esta decisión no impide que Google rastree
o indexe otras páginas por iniciativa propia. No se añadirán bloqueos para
forzar que únicamente aparezca la portada.

**El sitemap y robots.txt no requieren cambios actualmente.** No se cambia
la configuración SEO de producción como consecuencia de este informe.

## 3. Implementaciones correctas comprobadas

| Comprobación pública | Resultado observado |
| --- | --- |
| `/sitemap.xml` | HTTP 200, `application/xml`, cinco URLs absolutas del dominio correcto |
| `/robots.txt` | HTTP 200, texto que permite el rastreo y declara el sitemap correcto |
| URLs del sitemap | `/`, `/menu`, `/pedido`, `/privacidad`, `/terminos`; respuestas HTTP 200 |
| Metadata pública | Títulos y descripciones propios; canonical correcto; sin `noindex` en las cinco páginas examinadas |
| Metadata con user-agent de Googlebot | Título, descripción y canonical dentro del `<head>` |
| `/pedido?tipo=delivery` | Canonical dirigido a `/pedido`, sin parámetros |
| Autenticación y cuenta | `noindex` en login, registro, recuperación, actualización de contraseña y mis pedidos |
| Administración sin sesión | Redirección al login; `X-Robots-Tag: noindex, nofollow` en `/admin` y `/admin/login` |
| Seguimiento | El código usa metadata privada; un identificador inválido devolvió 404 y `noindex` |
| Idioma | Sin cookie se sirve español, aun con `Accept-Language: en`; la cookie inglesa produce inglés con el mismo canonical |
| URL inexistente examinada | HTTP 404 y página propia en español |
| JSON-LD | Bloque `Restaurant` presente y sintácticamente válido en la portada |
| Imagen social e iconos | `/og-default.jpg`, `/icon` y `/apple-icon` respondieron HTTP 200 |
| Search Console | Etiqueta de verificación HTML presente; no acredita por sí sola el acceso actual a la propiedad |

El `Internal Error` devuelto por una herramienta de navegación no demuestra
un HTTP 404 del servidor. Las consultas HTTP directas no reprodujeron el
antiguo 404 del sitemap ni de robots.

## 4. Clasificación y orden de corrección

**Confirmado** significa observado en el código o la respuesta pública, con
las limitaciones anteriores. **Riesgo potencial** describe un efecto posible
que no se comprobó en visitantes reales o en el índice de Google.
**Mejora opcional** no es un defecto demostrado.

- **P1:** contenido esencial y uso sin JavaScript; primera corrección al
  retomar, salvo que se autorice adelantarla por su efecto sobre visitantes.
- **P2:** rendimiento, verificación, coherencia del negocio y documentación;
  completar antes de dar por cerrada la preparación SEO del sistema terminado.

Las prioridades son orden de trabajo, no afirmaciones de penalización por Google.

### H01 · P1 · Contenido esencial inicialmente transparente

**Confirmado:** el `h1` de la portada y las 60 tarjetas del menú examinadas
llegan con `opacity:0`. Las tarjetas usan `whileInView`; otras secciones
repiten entradas animadas. El texto existe en el HTML.

**Riesgo potencial:** si JavaScript falla, está desactivado o la animación no
se activa, el visitante puede no ver el contenido. El efecto exacto sobre la
indexación no se verificó. El pendiente conocido de H33/DR30 abarca más que el
`h1`.

**Archivos:** `components/public/Hero.tsx`, `MenuBrowser.tsx`,
`Specialties.tsx`, `Philosophy.tsx`, `Categories.tsx`, `Story.tsx` y
`CtaOrder.tsx`.

**Corrección recomendada:** contenido esencial visible desde el servidor;
animaciones como mejora posterior, respetando movimiento reducido. Presentar
los cambios visuales conforme a DR30 antes de implementarlos.

**Criterios de aceptación:**

- [ ] Sin JavaScript se ven el título principal y los nombres, descripciones,
  precios y enlaces presentes en la carta, también fuera del primer viewport.
- [ ] Con JavaScript no hay elementos esenciales que permanezcan transparentes.
- [ ] Movimiento reducido mantiene el contenido visible y utilizable.
- [ ] Una prueba de navegador verifica visibilidad real con JavaScript
  desactivado; no basta buscar el texto en el HTML.
- [ ] Tras publicar con autorización, revisar la captura renderizada en
  Search Console sin asumir que una prueba local representa a Google.

### H02 · P2 · Traducciones administrativas en páginas públicas

**Confirmado:** `app/layout.tsx` entrega `getMessages()` completo a
`NextIntlClientProvider`. El JSON español compactado medido tenía unos
217 kB, incluidos unos 180 kB del espacio `admin`. Son tamaños del diccionario,
no ahorro de red garantizado.

**Riesgo potencial:** transferencia y procesamiento innecesarios. No se
demostró que esto causara la falta de indexación de `/menu`.

**Archivos:** `app/layout.tsx`, `i18n/request.ts`,
`app/(public)/layout.tsx` y los layouts administrativos pertinentes.

**Corrección recomendada:** separar mensajes públicos y administrativos;
entregar únicamente los espacios necesarios a cada árbol. Pendiente ya
reconocido en H33 y `docs/20-internacionalizacion.md`.

**Criterios de aceptación:**

- [ ] Las respuestas públicas no serializan el diccionario completo `admin`.
- [ ] Todos los idiomas y los componentes compartidos funcionan sin claves
  faltantes ni mezcla de idiomas entre peticiones.
- [ ] Comparación antes/después del HTML, comprimido y sin comprimir, con
  catálogo e idioma equivalentes; registrar la reducción real.

### H03 · P2 · Presupuesto de rendimiento incompleto

**Confirmado:** `tests/e2e/rendimiento.spec.ts` mide archivos externos
`<script src>`, pero no contabiliza HTML ni datos inline de React. Las
respuestas observadas tenían aproximadamente 386 kB en portada, 517 kB en
menú y 499 kB en pedidos, sin compresión. Su compresión gzip calculada fue
aproximadamente 96–97 kB; no es una medición de transferencia real ni incluye
todos los recursos de la página.

**Riesgo potencial:** una regresión en mensajes o datos inline puede pasar
el presupuesto actual. No se diagnosticó un incumplimiento de Core Web Vitals.

**Archivos:** `tests/e2e/rendimiento.spec.ts`, `app/layout.tsx` y componentes
que serializan datos al cliente.

**Corrección recomendada:** mantener el presupuesto de JavaScript externo y
agregar presupuestos de HTML/datos inline, con línea base y umbrales
justificados. Medir por separado la experiencia en navegador.

**Criterios de aceptación:**

- [ ] El control registra HTML e inline además de JavaScript externo, sin
  sumar dos veces la misma transferencia.
- [ ] Una ampliación deliberada del diccionario en un entorno de pruebas
  provoca el fallo del presupuesto correspondiente.
- [ ] Se registran mediciones reproducibles de LCP, INP y CLS, distinguiendo
  laboratorio y datos de campo cuando estos estén disponibles.
- [ ] No se presenta una mejora de bytes como prueba automática de mejor
  posición o indexación en Google.

### H04 · P2 · Huecos en las pruebas SEO y de despliegue

**Confirmado:** la prueba e2e del sitemap acepta cuatro o más URLs y cualquier
host HTTPS; la prueba de JSON-LD verifica propiedades básicas. No comprueban
la calidad completa del marcado ni la visibilidad sin JavaScript. Las e2e
corren en la revisión pesada a pedido, no en cada revisión rápida.

**Riesgo potencial:** cambios SEO pueden superar la revisión rápida sin
ejercitar las e2e; pruebas locales tampoco acreditan el despliegue real.

**Archivos:** `tests/e2e/smoke.spec.ts`, `tests/unit/seo.test.ts`,
`.github/workflows/ci.yml` y el mecanismo futuro de comprobación posterior al
despliegue, si se aprueba.

**Corrección recomendada:** comprobar rutas y origen esperados, exclusiones
privadas, metadata y visibilidad; prever una comprobación pública de solo
lectura tras el despliegue autorizado. No modificar la política de CI sin
considerar la decisión existente de ahorro de minutos.

**Criterios de aceptación:**

- [ ] El sitemap coincide con el conjunto esperado de rutas indexables
  (cinco actualmente), sin rutas privadas ni hosts de preview.
- [ ] Cambiar el canonical a un dominio incorrecto, omitir una ruta o añadir
  `noindex` a una página indexable hace fallar la comprobación pertinente.
- [ ] Se ejecutan las e2e SEO pertinentes en el entorno de pruebas autorizado.
- [ ] La comprobación posterior al despliegue solo lee páginas públicas; no
  crea pedidos, cuentas ni datos de prueba en producción.

### H05 · P2 · Ficha del restaurante incompleta

**Confirmado:** el JSON-LD publicado omite foto, coordenadas y horario
confirmado. La imagen social es provisional y
`SHARE_IMAGE_APPROVED` está en `false`.

**Riesgo potencial:** menor información verificable sobre el negocio. Estas
omisiones no prueban un bloqueo de indexación ni garantizan resultados
enriquecidos al corregirse.

**Archivos:** `lib/seo.ts`, `components/seo/RestaurantJsonLd.tsx`,
`public/og-default.jpg` y el flujo existente de Configuración → Negocio.

**Corrección recomendada:** el dueño confirma dirección, pin, teléfonos y
horarios; aporta foto real y representativa. Usar la configuración vigente
del panel, sin inventar datos ni tratar las constantes de respaldo como la
fuente actual de los horarios. Revisar aprobación y publicación de la imagen.

**Criterios de aceptación:**

- [ ] Datos visibles y JSON-LD coinciden con lo confirmado por el dueño.
- [ ] Foto accesible e identificable como el restaurante o sus platos.
- [ ] Horarios y coordenadas solo se publican cuando estén confirmados.
- [ ] Prueba de resultados enriquecidos ejecutada tras el despliegue
  autorizado; registrar errores y advertencias sin prometer su aparición.
- [ ] Comparación manual con el Perfil de Empresa de Google.

### H06 · P2 · Respaldo del negocio y fuentes de identidad diferentes

**Confirmado:** `getBusiness()` devuelve un respaldo completo si falla la
lectura. `pageMetadata()` toma `og:site_name` del respaldo, mientras el layout
y el JSON-LD admiten datos configurados en la base.

**Riesgo potencial:** información antigua o contradictoria ante una caída o
un cambio del negocio. No se comprobó una caída actual ni una contradicción
visible en producción.

**Archivos:** `lib/business.ts`, `lib/business-pure.ts`, `lib/seo.ts`,
`app/layout.tsx`, `components/public/Footer.tsx` y consumidores de `getBusiness()`.

**Corrección recomendada:** resolver e implementar la política de DR43;
distinguir lectura degradada y unificar la fuente de identidad pública.

**Hecho (25-oct, B9):** DR43 «mínimo fijo». `lib/legal.ts` guarda solo el
nombre comercial y el WhatsApp; el pie de página, las páginas legales y el
JSON-LD omiten la dirección, los teléfonos, las redes y el horario si la base
no los da (`tests/unit/business-pure.test.ts` y `seo.test.ts`). La lectura
fallida ya se registraba con `logError` y la página no lo muestra.

**Criterios de aceptación:**

- [ ] Una caída simulada en el entorno de pruebas produce exactamente el
  respaldo acordado, sin dirección u horarios obsoletos si así se decide.
- [ ] Página, Open Graph y JSON-LD no muestran identidades contradictorias.
- [ ] El fallo se registra de forma segura y se distingue de una lectura
  normal; no se exponen datos técnicos al visitante.

### H07 · P2 · Documentación desactualizada

**Confirmado:** existen instrucciones o estados que ya no coinciden entre
sí o con el código revisado:

- `docs/24` propone confirmar horarios cambiando `HOURS_CONFIRMED`, aunque
  existe el flujo de confirmación desde el panel.
- `docs/24` dice que las cinco páginas deben estar indexadas a los 3–7 días;
  ni el plazo ni el resultado pueden garantizarse.
- C9 de `docs/00` presenta `knip` como pendiente de CI, aunque el workflow ya
  lo incluye.
- La deuda técnica de `docs/10` dice que `delivery_fee` no se calcula, pero
  una sección posterior documenta su implementación condicionada al módulo
  de mapas. Debe distinguir implementación de activación.

**Riesgo potencial:** trabajar sobre instrucciones antiguas o presentar como
evidencia actual una auditoría histórica.

**Archivos:** `docs/00-estandares-de-desarrollo.md`,
`docs/10-estado-y-pendientes.md`, `docs/21-hoja-de-ruta.md`, `docs/24-seo.md`
y referencias relacionadas, incluido `docs/07-frontend.md` al describir la
fuente del JSON-LD.

**Corrección recomendada:** separar estado vigente, decisiones, pendientes
e informes históricos. Revalidar los hallazgos de `docs/11` y `docs/26` antes
de tratarlos como defectos actuales; no borrar su valor histórico.

**Criterios de aceptación:**

- [ ] Cada afirmación vigente se apoya en código, prueba o comprobación fechada.
- [ ] No hay garantías de indexación ni instrucciones que eviten el flujo
  actual de configuración.
- [ ] Estado de implementación y estado de activación están separados.
- [ ] Los documentos afectados se actualizan junto con cada corrección,
  únicamente cuando el autor lo autorice.

## 5. Riesgo inmediato para visitantes

**H01 es el riesgo inmediato confirmado de robustez visual:** sin ejecución
correcta de JavaScript/animaciones, contenido esencial puede permanecer
invisible. No se midió su frecuencia entre visitantes actuales. Se recomienda
considerarlo primero al autorizar correcciones; esta observación no autoriza
adelantar cambios por cuenta del asistente.

H02–H04 pueden afectar eficiencia y detección de regresiones; H06 podría
publicar información incorrecta ante fallos. Sus consecuencias concretas no
se observaron en usuarios reales. Esta revisión no encontró un riesgo
inmediato confirmado de exposición de datos o pérdida de dinero y tampoco
certifica la ausencia de esos riesgos en todo el proyecto.

## 6. Tareas externas pendientes

### Google Search Console

**Durante el desarrollo:** conservar el estado de la sección 2; no solicitar
nuevas indexaciones manuales ni añadir bloqueos para limitar la indexación a
la portada.

**Después del desarrollo y con autorización para las acciones pertinentes:**

- [ ] Inspeccionar `/` y `/menu`: estado, último rastreo y canonical
  declarado frente al elegido por Google.
- [ ] Probar URL publicada y revisar HTML, captura y recursos bloqueados.
- [ ] Confirmar última lectura del sitemap, cinco URLs actuales y errores.
- [ ] Revisar motivos de exclusión, estadísticas de rastreo, acciones
  manuales y problemas de seguridad.
- [ ] Revisar impresiones, clics, consultas y páginas; distinguir falta de
  indexación de una posición baja.
- [ ] Decidir expresamente si solicitar indexación de `/menu` y otras URLs.
  El informe por sí solo no autoriza enviarlas.
- [ ] Registrar fecha, resultado y seguimiento, sin imponer un plazo fijo
  para indexación ni usar solo búsquedas `site:` como prueba.

### Vercel

- [ ] Confirmar rama, commit y despliegue que sirve el dominio principal.
- [ ] Revisar `NEXT_PUBLIC_SITE_URL`, dominio de producción y variables
  separadas por entorno, sin copiar valores secretos al informe.
- [ ] Comprobar dominios alternativos y redirecciones; canonical y sitemap
  deben usar el dominio elegido.
- [ ] Confirmar que producción pública no recibe un `noindex` global ni
  protección de acceso involuntaria.
- [ ] Revisar firewall y posibles bloqueos al Googlebot real, mediante
  evidencia de Search Console o registros disponibles; el user-agent solo
  no permite descartarlos.
- [ ] Identificar protección de previews y base de destino antes de probar.
  La documentación indica que usan producción: no asumir que son staging.
- [ ] Verificar tras un despliegue autorizado las rutas públicas y privadas
  mediante lecturas, sin pruebas con escrituras en producción.

En las respuestas públicas auditadas no se observó `noindex` global ni una
barrera de acceso en el dominio principal. No se verificaron los ajustes
autenticados de Vercel ni el SHA exacto desplegado.

### Perfil de Empresa de Google

- [ ] Confirmar existencia, acceso y propiedad del perfil, sin asumir que la
  verificación de Search Console verifica también el negocio en Maps.
- [ ] Confirmar nombre comercial, categoría, URL, dirección y pin del local.
- [ ] Contrastar teléfonos, horarios ordinarios y excepciones con el dueño.
- [ ] Incorporar fotos reales aprobadas y contrastar la ficha con web y JSON-LD.
- [ ] No prometer presencia en Maps como resultado de añadir datos estructurados.

## 7. Mejoras opcionales y decisiones conservadas

- **Dominio propio:** mejora opcional de identidad. Su ausencia no demuestra
  un bloqueo de indexación. Un cambio futuro requiere plan separado para
  canonical, redirecciones, sitemap, Search Console y Auth.
- **URLs por idioma y `hreflang`:** opcionales si se busca posicionar otros
  idiomas. No añadir `hreflang` sin URLs correspondientes; hoy se conserva
  español por defecto y selección por cookie.
- **Metadata bloqueante:** `htmlLimitedBots: /.*/` funciona y mantiene la
  metadata en el `<head>`. Evaluar su coste únicamente si se mide una necesidad;
  no se propone retirarlo como arreglo urgente.
- **Acceso administrativo:** conservar el login único y no eliminar accesos
  por SEO. Hay una discrepancia con el historial: el Footer revisado no incluye
  ese enlace; `Navbar.tsx` sí referencia el login. Resolver su ubicación como
  decisión de interfaz, sin restaurarlo ni quitarlo automáticamente.
- **Robots abierto:** conservarlo. No añadir `Disallow` a páginas privadas
  como sustituto de `noindex` o de la autorización real.
- **Sin cambios artificiales al sitemap:** no añadir fechas inventadas,
  páginas personales o nuevas rutas solo para intentar acelerar la indexación.

## 8. Lista de verificación para retomar tras Claude

- [ ] Confirmar con el autor que las funcionalidades están terminadas y
  obtener autorización para el alcance concreto de implementación.
- [ ] Leer las versiones actuales de `docs/README`, `docs/00`, `docs/10`,
  `docs/21`, `docs/24` y este informe; revisar cambios desde el 17/10/2026.
- [ ] Revalidar H01–H07 contra el código actual y marcar lo que Claude ya
  haya solucionado. No repetir correcciones cerradas.
- [ ] Registrar nueva línea base de visibilidad, HTML, JavaScript e idiomas.
- [ ] Implementar primero H01; después mensajes/rendimiento/pruebas y
  coherencia de datos, con documentación afectada en cada cambio autorizado.
- [ ] Reunir datos y fotos del dueño antes de completar H05.
- [ ] Ejecutar `npm run check` y `npm run build` tras las correcciones;
  ejecutar e2e pertinentes solo contra un entorno de pruebas autorizado.
- [ ] No ejecutar suites de base ni pruebas con escrituras contra producción.
  Si surgieran cambios SQL, seguir las reglas de migración y revisión pesada.
- [ ] Presentar los cambios revisables antes de pedir autorización para
  desplegar. No hacer commit, push ni despliegue sin autorización aplicable.
- [ ] Tras publicar con permiso, comprobar HTTP, metadata, contenido visible,
  exclusiones privadas y datos estructurados mediante lecturas públicas.
- [ ] Completar las verificaciones externas de la sección 6 y decidir por
  separado las solicitudes manuales de indexación.
- [ ] Registrar resultados reales y pendientes, preservando la distinción
  entre rastreo, indexación, resultados de búsqueda y presencia en Maps.

## 9. Fuentes técnicas consultadas

- [Google: requisitos técnicos de búsqueda](https://developers.google.com/search/docs/essentials/technical).
- [Google: alcance y límites de los sitemaps](https://developers.google.com/search/docs/crawling-indexing/sitemaps/overview).
- [Google: contenido de carga diferida](https://developers.google.com/search/docs/crawling-indexing/javascript/lazy-loading).
- [Google: datos estructurados de negocios locales](https://developers.google.com/search/docs/appearance/structured-data/local-business).
- [Google: limitaciones del operador site:](https://developers.google.com/search/docs/monitor-debug/search-operators/all-search-site).
- [Next.js: htmlLimitedBots](https://nextjs.org/docs/app/api-reference/config/next-config-js/htmlLimitedBots).
- [Vercel: cabeceras de respuesta y X-Robots-Tag](https://vercel.com/docs/headers/response-headers).

## Invariantes de este cierre

1. La portada permanece indexable; no se solicitan nuevas indexaciones
   manuales hasta terminar el desarrollo y decidirlo con el autor.
2. Sitemap y robots funcionan; este informe no autoriza modificarlos.
3. Ningún riesgo potencial se presenta como causa probada de desindexación.
4. El marcado del negocio usa datos reales confirmados, nunca inventados.
5. Las correcciones requieren autorización; este cierre solo conserva evidencia
   y tareas. No cambia código, configuración, otros documentos ni datos.
