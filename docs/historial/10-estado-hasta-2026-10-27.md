# 10 · Estado del proyecto y pendientes (historial del 20 al 27-oct-2026)

> **Archivo histórico.** Lo publicado que `docs/10-estado-y-pendientes.md`
> traía hasta el 4-nov-2026, movido aquí tal cual para que `docs/10` vuelva a
> ser corto (`docs/40`, mejora 2): lo publicado el 20 y el 21-oct (los PR #93
> a #127), lo publicado en el PR #129 (27-oct) y la última actualización de
> entonces. **El estado vigente está en [`docs/10`](../10-estado-y-pendientes.md).**
> Lo de antes del 20-oct está en
> [`10-estado-hasta-2026-10-20.md`](10-estado-hasta-2026-10-20.md).

## Publicado el 20 y el 21-oct

**Publicado el 20-oct:**

| PR | Qué | Migración |
| --- | --- | --- |
| #93 | `npm run sql:vigente`, la auditoría SEO y el respaldo nocturno que reintenta | — |
| #94 | 2.2 · Pestañas que no se esconden y Configuración en cuatro grupos | — |
| #95 | SRI: firmar con el certificado de firma del `.p12` (error 39) | — (`sri-invoices` y `sri-certificate` desplegadas) |
| #96 | La portada con la parrilla y el costillar al compartir | — |
| #97 | 2.1 · Base para celular y tableta | — |
| #98 | 2.4 · Traducir el plato al guardar | `20261015120000` |
| #99 | 3.1 · Toda venta cobrada se factura y sale al SRI en el acto; 3.3 y 3.4 · cobrar con comprobante y revertir con huella | `20261016010000`, `20261016020000` (`sri-invoices` desplegada) |
| #100 | Documentación de P1 y P2 | — |
| #101 | 3.2 · Gerencia → Facturación electrónica | `20261016030000` |
| #102 | `docs/10` corto y el historial aparte | — |
| #103 | 3.5 (P4) · Cancelar con motivo y anular con autorización, con devolución completa y merma | `20261016040000` |
| #104 | Documentación de P4 | — |
| #105 | 4.2 · Los pedidos sin pagar vencidos se anulan cada 15 minutos, con su motivo | `20261016045000` |
| #106 | Configuración → Facturación para cualquier entidad legal (la de pruebas del SRI incluida) | — |
| #107 | Pulido: la tarjeta del pedido traducida («Reactivar», «Eliminar», avisos) y el subtítulo de Gerencia | — |
| #108 | La revisión adversaria de P4 y 4.2: 2 fallas altas, 3 medias y 6 bajas cerradas (no se regresa a «nueva», el stock no se toca por la API, la conservación no cancela cobrados, la tarea no toca transferencias con comprobante…) | `20261016046000` |
| #109 | Documentos: las reglas R1 a R7 del dueño, el registro de fallas (`docs/41`) y la propuesta de los botones del pedido | — |
| #110 | Idiomas: el panel solo en español e inglés (sus idiomas completos), la tarjeta del pedido traducida y la e2e de facturas en los 7 idiomas | — |
| #111 | P4b: la devolución en dos pasos (la caja pide, otra persona autoriza), R1 y R2 en la base, el pedido en pausa mientras se decide, `cash_close` que bloquea el turno; la investigación de devoluciones y anticipos | `20261016047000`, `20261016048000` |

**Publicado el 21-oct:**

| PR | Qué | Migración |
| --- | --- | --- |
| #112 | P4c: la tarjeta con el paso, «Cobrar» y «Más»; deshacer solo 30 minutos; revertir un cobro en dos pasos (F-30); sin «Eliminar» y nada se borra sin registro (R6) | `20261016049000`, `20261016049500` |
| #113 | R5: la merma de un pedido va a «Cortesías y pérdidas de servicio» (5.3.05, configurable); F-16b: los avisos de las tareas en Configuración → Automatizaciones | `20261016049700` |
| #114 | R4: la reserva se factura al consumirse y el anticipo va a «Anticipos de clientes» (2.1.16); R1: la política de devolución antes de cobrar (web y caja); F-28 arreglada | `20261016049800` |
| #115 | P5: «Corregir un plato» y «Dar cortesía» (en «Más»), con motivo y contraseña; la cortesía a 0 sin factura; F-45 (las líneas no se cambian por la API) | `20261016050000` |
| #116 | F-47: los montos de un pedido no se cambian por la API, tampoco el dueño | `20261016050500` |
| #117 | P6a: quitar un plato con devolución en dos pasos (R1 a R3, R6); F-24 (lo devuelto a consumidor final es pérdida y la venta facturada se queda) | `20261016060000` |
| #118 | 4.4: la reserva descuenta su stock cuando la cocina la empieza y Finanzas cuenta su venta el día del evento | `20261016070000` |
| #119 | P5b: Finanzas → Pérdidas (por plato, motivo y turno), la calidad por plato en Marketing y Marketing sin cortesías ni platos quitados | `20261016080000` |
| #120 | 8.5: la web pública revisada en los 5 idiomas (F-48, también los alérgenos); F-49: se puede volver a borrar un plato traducido (la foto completa en `deleted_rows`) | `20261016090000` |
| #121 | R6b-1: los platos y los insumos se archivan, no se borran; un insumo en una receta vigente no se archiva y comprarlo lo desarchiva | `20261016100000` |
| #122 | R6b-2: los gastos terminan o se anulan con motivo, las compras se anulan (F-51: su stock ya no es costo), y los competidores y las consultas se archivan; F-21 cerrada | `20261016110000` |
| #123 | P6b: quitar un plato de un pedido con factura con datos pide su nota de crédito parcial; una factura admite varias notas sin pasar su total | `20261016120000` |
| #124 | 8.2 (primera parte): los alérgenos de un plato de una vez (F-54), todo pedido con sucursal y la web sin los textos del panel (de ~104 a ~37 KB comprimidos por página) | `20261016130000`, `20261016140000` |
| #125 | 6.7 y 6.8: el seguimiento suena (tono por estado, voz y vibración) y Configuración → Avisos; 6.10: la guía de RRHH y Contabilidad | `20261016150000` |
| #126 | 3b.1: la tarjeta en línea con PayPhone, apagada (la base y las Edge Functions `payphone` e `integrations`) | `20261016160000` |
| #127 | 3b.2 y 3b.3: la tarjeta en línea en la web y el panel, anularla por la devolución en dos pasos y la tarjeta en la factura (bloque 3b completo, apagado) | `20261016170000` (`payphone` desplegada) |

Cada una pasó `ci:local` completo antes de publicarse (B10; GitHub Actions no
tiene minutos hasta el 1-nov), con respaldo local antes de cada migración y
humo en producción después. Los humos están en
`herramientas-claude/humo-prod-*.mjs` (fuera del repositorio).

## Publicado en el PR #129 (27-oct)

**Hecho en local desde el 22-oct; en producción desde el PR #129 (27-oct):**
la parte A de 6.1, el pedido guiado (`docs/42`), en la rama
`fase/pedido-guiado`. Desde el 21-oct todo se construye y se mira en local, y
a producción va solo «a limpio» (regla del dueño).
- `/pedido` ya es el pedido guiado (se quitó el flujo viejo).
- La base: «Agrégale» unido a su plato, alergias por plato, mesas y web por
  local, y especiales para reservas grandes (la parrillada de pollo).
  Migraciones `20261017010000` y `20261017020000`.
- El panel: la cocina, la carta, las sucursales y «Reserva grande desde».
- Probado en local: sus pruebas SQL y unitarias, y las e2e que pasan por
  `/pedido`, reescritas.
- `ci:local` de la parte A en verde el 22-oct.
- **Parte B-1 (la base de las reservas por cuentas) hecha el 22-oct**:
  migración `20261017030000` en el Supabase local; cada cuenta es un
  pedido, el anticipo en «Pagos de la reserva» repartido en los platos, la
  caja, los libros y la factura con dos formas de pago (`docs/03`, «Las
  reservas por cuentas»). Probada con `verificar-reservas.sql` y la suite
  SQL completa.
- **Parte B-2 (la web) hecha el 22-oct**: los pasos «Cuentas» y
  «Anticipo», «Pidiendo para» en la carta, el pedido por cuenta y el
  seguimiento de cada cuenta; textos en los 7 idiomas revisados a mano.
  Probada con `reservas-cuentas.spec.ts` (tres cuentas, una vacía, la
  mitad de anticipo).
- **Parte B-3 (el panel) hecha el 22-oct**: la pestaña «Reservas» de
  Órdenes que titila con las reservas sin abrir, el detalle con sus
  cuentas, «Pagos de la reserva» (verificar, rechazar, registrar),
  «Agregar platos», cancelar con autorización, y el cuadro «Cobrar» con lo
  que pagó el anticipo. Probada con `reservas-panel.spec.ts` (de punta a
  punta y en 4 anchos).
- **Parte B-4 (la revisión adversaria) hecha el 22-oct**: 13 fallas (1
  alta, 6 medias, 6 bajas; F-58 a F-70 de `docs/41`), todas corregidas con
  su prueba (`verificar-reservas.sql` §8) salvo dos mitigadas.
- **Parte C («Nueva orden» del panel con el pedido guiado) hecha el
  22-oct**: los mismos pasos y la pantalla del plato de la web, guardar sin
  cobrar o cobrar, y la reserva por teléfono con sus cuentas y lo pagado.
  Probada con `nueva-orden-guiada.spec.ts` y las e2e que usaban «Nueva
  orden».
- `ci:local` completo del 22-oct (04:30): SQL 36/36, `verify:schema`
  2372/2372 y 230 de 231 e2e; la que faltaba (Órdenes en 266 kB de JS
  inicial, tope 265) se arregló sacando el enlace del comprobante a su propio
  módulo: Órdenes queda en 264 kB y `/pedido` en 256. Las e2e de reservas,
  cobro y «Nueva orden» pasan contra ese build. **Órdenes queda justo en su
  tope**: lo próximo que se le agregue tiene que bajar aparte.
- **Revisión del dueño en local (22-oct, mañana)**, con lo que pidió:
  - **B-5 · dividir la cuenta al llegar**: «Agregar cuenta» (hasta 20),
    «Cambiar nombre» y «Pasar a otra cuenta» en cada plato. Lo pagado por el
    anticipo va con el plato. Migración `20261017040000`; probada con §9 de
    `verificar-reservas.sql`, `reservas-panel.test.ts` y una e2e nueva.
  - **Las reservas en Órdenes** titilan desde su hora y no desde que se
    crean; antes llevan un borde dorado.
  - **A domicilio, el local más cercano**: cada local con su punto en el
    mapa (Gerencia → Sucursales); el domicilio del público lo entrega el
    local abierto con pedidos de la web más cercano, con la tarifa medida
    desde él, y el mapa lo nombra. Migración `20261017050000`
    (`create_order` v20); probada con `verificar-domicilio-cercano.sql` y
    una e2e nueva en `tarifa-envio.spec.ts`. Retirar, comer en el local y
    reservar ya preguntaban el local con dos o más.
  - F-71 (el comprobante en la copia local), F-72 (la foto de prueba que
    `imagenes.spec` dejaba en un plato) y F-73 (las e2e que apagaban los
    módulos encendidos), en `docs/41`.
  - **`verify:schema` queda para el `ci:local` final**: hoy las funciones
    locales mandan al SRI de pruebas de verdad, y esa suite firma facturas
    y reescribe el emisor de la base local que el dueño está configurando.
    Antes de correrla: volver las funciones al SRI simulado y borrar la
    firma.
  - **Anticipos de reserva (Q-B3.1 del plan de cierre, 23-oct):** se
    publican encendidos, como los pidió el dueño (14-oct: «anticipo 50 %,
    comprobante obligatorio») y los aprobó el 21-oct; producción ya cobra las
    reservas por adelantado. Riesgo anotado: el contador no ha confirmado 8c
    (cómo se factura el anticipo) y los términos vigentes no lo cuentan; se
    ajusta en 9.5 con la política nueva.
  - **Las traducciones del pedido guiado revisadas (23-oct, B3.2):** los
    141 textos `guided.*` de los 5 idiomas estaban sin revisar y con los
    errores de F-48 de vuelta (F-76); se revisaron los 705 uno por uno y hay
    un revisor automático, `scripts/revisar-traducciones.mjs` (`docs/20`).
  - Las e2e con el panel entran desde el 23-oct con `pruebas@local.test`
    (B2 del plan de cierre): el dueño registró una app autenticadora en
    `admin@local.test`, y `ci:local` ya no usa esa cuenta ni la toca; si la de
    pruebas queda con una app (una e2e de MFA cortada), el paso `usuarios` se
    detiene y `--limpiar-factores-pruebas` la quita.

**Desde el 23-oct manda el plan de cierre**
([`docs/dueno/planes/plan-cierre-2026-10-23.md`](../dueno/planes/plan-cierre-2026-10-23.md)):
B2 (las e2e entran con `pruebas@local.test`) → B1 (cerrar el visor 3D sin commit) →
B3 (Publicación 1: esta rama entera) → B4 (evidencia) → B5 (sembrador por módulo) →
B6 (pulido) → B7 (traducción automática) → B8 (IA: historial y Gemini) → B9 (cierre
técnico) → B10 (manual, recetas, limpieza) → B11 (legal, PayPhone, SRI real) → B12
(tesis). Sus §10 son las preguntas que el dueño debe responder; su §11, cómo arranca
cada bloque. La lista de abajo queda como estaba hasta que B3 la actualice.

**Avance del plan de cierre (23 al 27-oct); el código, en producción desde el
PR #129:** B2, B1, B3.2, B3.1-d y B3.6 en `fase/pedido-guiado` (sin
Publicación 1 aparte); Next.js 16.4.3 (F-78) en `fix/next-16-4`, publicado en
el PR #128; B4 en `fase/b4-evidencia`; **B5 en `fase/b5-sembrador`**: `npm run demo:operacion`
(`docs/08`) siembra en la base local meses de operación con fechas reales,
del ticket a los activos, y `--borrar` la deja como estaba; cinco suites
nuevas (SQL 42/42) y la guía `docs/dueno/guias/recorrido-con-datos-de-prueba.md`.
Encontró **F-79** (ningún mes real cerraba en Contabilidad), arreglada con la
migración `20261023100000`, ya aplicada en la base local. **B6 en
`fase/b6-pulido` (24-oct):** B6.1, la captura de la transferencia después
(2 horas; 24 la reserva), sin captura no hay cocina y F-40 cerrada
(migración `20261024010000`, aplicada en la base local; `docs/03`, «El
comprobante después»); SQL 43/43. B6.2: los términos se aceptan una vez,
también sin cuenta (el teléfono recuerda la versión; `docs/03`, Fase 4).
B6.3: las alergias en la cuenta, listas pero apagadas (migración
`20261024030000`, aplicada en local; `docs/02`). B6.4/B6.5: el panel en el
celular probado en 6 anchos (F-90 y F-91 arregladas). B6.6: las decisiones
chicas del flujo (migración `20261024035000`, aplicada en local; `docs/03`,
«Las decisiones chicas del flujo»): «Volver a la cocina» con motivo (F-46
cerrada), «No retirado» para llevar cobrado (R1), la foto de los borradores
(F-52 cerrada), el historial de Gerencia sin contacto por la vista
`order_history` y el seguimiento a 30 días; SQL 45/45. F-92 (la vista nacía
con escritura) se encontró y cerró antes del commit: desde ahí
`verificar-privilegios.mjs` revisa también las vistas. B6.7: los restos de
las reservas por cuentas (migración `20261024040000`, aplicada en local;
`docs/03`): cambiar la fecha, cancelar una cuenta sola (su parte del anticipo
pasa a las otras), juntar dos cuentas y el flujo de caja con los anticipos el
día que se verifican; SQL 45/45 y la e2e del panel de reservas. La revisión
encontró F-100 a F-102 (el stock de dos cuentas que se mezclan, la cuenta
juntada que se reactivaba y un «juntar» rechazado que cambiaba el stock),
cerradas. B6.8: la
accesibilidad pública fuera de DR30: el menú del celular y la hoja del plato
atrapan el foco (`useModalFocus`), los campos del pedido guiado con error se
marcan y reciben el foco, y el buscador de la carta tiene nombre
(i18n-a11y-perf-12 y -15 de `docs/26`); el viejo checkout y la hoja del
carrito ya no existen (los reemplazó el pedido guiado). B7.1 (rama
`fase/b7-traduccion`): la cola de traducción en el servidor (migración
`20261025010000`, aplicada en local; `docs/20`): con el motor «ai» se
encolan los textos que cambian en platos, opciones, ingredientes y
categorías, se aplican sin pisar lo manual y lo escrito en otro idioma pasa a
español; se publica con el motor del navegador, así que no cambia nada hasta
que el dueño la encienda. SQL 46/46 en el último cambio (la suite nueva, con
tres mutantes). B7.2: la Edge Function `translate` (Haiku 5.5, lotes de hasta
20 textos, la revisión de B3.2 antes de guardar y un simulado en la pila
local), probada de punta a punta en local sin gastar; falta la clave de la
IA para la primera corrida real (el humo con 5 textos del plan). B7.3 y B7.4:
el traductor del navegador deja pendiente lo que no está en español, la
carta muestra traducidas las opciones y su título, el editor tiene «Nombre
común» y el carrito manda la clave de la opción (`variant_key`). B7.8: la
tarjeta «Traducción en el servidor» de Configuración → Idiomas (encender con
confirmación, cola, gasto y tope del mes, «Traducir ahora», «Reintentar
fallidos»); e2e `traducir-en-servidor.spec.ts` en verde. B7.5: la revisión
automática mira la consistencia y los términos de la 8.5. B7.6: el panel
entero sin textos fijos (191 claves nuevas; F-104), `npm run i18n:completar`
(la IA del servidor o los modelos locales) con la acción `texts` de
`translate`, y la guardia «igual al inglés»; un idioma del panel solo se
frena por los motivos que dicen error (Q-B7.5). La corrida completa de las e2e
sobre la base sembrada (238 de 254) encontró F-105 (diez e2e que dependían de
los datos, arregladas) y F-106 (correrla ahí dejó restos, ya limpiados). La
revisión adversaria de B7 (el código y la base; ninguna alta) encontró F-108 a
F-119, ya arregladas (la base, con la migración `20261025020000`, aplicada en
local). Falta B7.7 (la corrida real: clave y permiso del dueño). B8 (rama
`fase/b8-ia`): B8.1, la tabla «Gemini: imágenes y video» en `docs/16` §8 con
la documentación oficial de Google (Imagen y Veo, retirados; imágenes con
`gemini-nano-banana-2.1` y video con `gemini-omni-1.1-flash`, por la API de
interacciones; la clave no se valida con `^AIza`). B8.2: el historial de las
propuestas en la base (migración `20261026010000`, aplicada en local; `docs/02`
y `docs/16` §4 y §10): cada versión de una propuesta y de su guion, lo que la
rúbrica rechazó y las originales reescritas con su motivo, lo reemplazado al
rehacer la semana (ya no se borra), el paso y la llamada de cada una, el
estado `enviada` y la edición del dueño con su bitácora; SQL 47/47 (la suite
nueva, con doce mutantes) y una prueba de punta a punta en la pila local.
Encontró F-121 (permisos de más en las tablas, sin uso por la API; va a
B9.3). B8.3: el panel de Contenido con el historial (`docs/16` §4): editar la
propuesta y su guion, ver sus versiones, la insignia «Editada», «Marcar
enviada», «Copiar prompt» y, plegadas, las rechazadas por la rúbrica y las
reemplazadas al rehacer; 82 textos nuevos del panel (es y en; los demás
idiomas, `copia_en`), revisado en local a 1280 y 390 px sin desborde. Su e2e
va en `contenido-semana.spec.ts` y corre en la `ci:local` final sobre base
nueva (B8.8). B8.4: el guion trae tres prompts de imagen y uno de video
(migración `20261026020000`, aplicada en local; `docs/16` §8), las reglas
fijas las pone el código al usarlos (`lib/ai/media-rules.ts`) y el dueño los
corrige en el editor del guion; SQL §6 y `ia-guion.test.ts`, y la evaluación
simulada en verde. B8.5: Configuración → IA (pestaña de Sistema) con las
claves de Anthropic y de Google, los topes (Claude por semana y por mes; las
imágenes y el video aparte) y el gasto en seis montos con los últimos frenos
(migración `20261026030000`, aplicada en local; `docs/16` §11); la clave de
Google se prueba listando los modelos; SQL §7 y la e2e
`configuracion-ia.spec.ts` en verde, también a 390 px. B8.6: las imágenes con
IA (migración `20261026040000`, aplicada en local; `docs/16` §8 y D46): el
dueño pide una por escena, Google la genera a partir de la foto real del plato
(Edge Function `ai-media`, simulada en local), se guarda en el bucket privado
`marketing-media` y el gasto va al tope de las imágenes; publicar con imágenes
pide la casilla «El plato se ve igual al real» y la etiqueta «Hecho con IA»,
que la base agrega al texto. SQL nueva (6 bloques, 18 mutantes atrapados),
`ia-medios.test.ts` y la e2e `contenido-medios.spec.ts` en verde, también a
390 px. Encontró F-122 (la copia oculta del streaming en las e2e) y F-123.
B8.7 (el video por la API) queda para después del piloto (Q-B8.1 a; `docs/16`
§8). B8.8: la limpieza diaria borra las imágenes vencidas y, por F-124, se
despierta también por los documentos de los activos y los oficios (migración
`20261026050000`, aplicada en local); la `ci:local` final sobre base nueva,
en verde el 27-oct.
**B9 (cierre técnico, rama `fase/b9-cierre`, 25-oct, en producción desde el
PR #129; migraciones `20261027010000` a `20261027190000`):**
B9.1 hecho (F-37, F-69, F-16a, S15, F-35, la purga del historial de tareas,
F-57, F-68, B12 y DR34 en sus dos partes); DR40 diseñado (D47), espera
Q-B9.2b y las pruebas del SRI; F-85 va a la `ci:local` final. B9.2, la
documentación al día. B9.3: la parte 1 (RLS, F-127 y F-128;
`docs/historial/auditoria-final-1-rls.md`), la 2 (dinero, F-129 a F-140;
`auditoria-final-2-dinero.md`) y F-126 de la 4. B9.4: el umbral de cobertura
(T2b), DR30 con WCAG 2.2 AA sin excepciones (T11), el foco y los avisos por
campo del panel (F2; E7 pasa a ✅), WebKit con la pantalla de un iPhone en
tres specs (T3; encontró F-141 a F-145, `docs/07` «Navegadores») y la prueba
de carga con su p95 de a uno (T4 y T5, paso `carga` de `ci:local`; la
corrida de 100 pedidos va sobre base nueva) y Lighthouse en local (T6:
accesibilidad, buenas prácticas y SEO 100). F-121 (la API sin TRUNCATE,
migración `20261027200000`). B9.5: los documentos de la tesis (`docs/43` a
`docs/45`, `docs/41` con sus pendientes priorizados, `docs/30` §4 y §8.3 y
`AI-USAGE.md`), vigilados por `trazabilidad.test.ts`. Quedan de B9 las
partes 3 y 5 a 8 de la auditoría (después de la Publicación 3, según el
plan) y lo que espera una base nueva (B3.3). **B10.2:** el importador de
recetas (`npm run recetas:importar`, guía `docs/dueno/guias/recetas.md`);
faltan las recetas reales y el conteo inicial del dueño. **B10.1:** el
manual del dueño (`docs/dueno/manual/`: 16 pantallas con 17 capturas de la
base local, sin datos personales; encontró F-148 y F-149, Finanzas → Hogar
solo del dueño, migración `20261027210000`, aplicada en local); faltan la
semana del dueño con el manual, su acta y el SUS.
**25-oct, «termina todo lo del plan»** (respuestas del dueño en el plan,
§10): F-93 cerrada (Q-B6.10: no se devuelve; la tarjeta ya no ofrece
cancelar, `order_delivered_paid`, migración `20261027220000`, aplicada en
local), DR43 «mínimo fijo» (`lib/legal.ts` solo con el nombre y el
WhatsApp), `legal-textos.test.ts` (B11.1, armada para la política nueva) y
5.1 como trabajo futuro.
Después, con sus respuestas: F-137 (las salidas del turno se suman y el
fondo se compara, migración `20261027230000`) y F-133 (cada variante con su
receta y la del combo, migración `20261027240000`; editor por parte e
importador con `variante` y `combo`) y F-140 (la anulación en PayPhone
queda debida y la reintenta la tarea `payphone-reverse`, migración
`20261027250000`), aplicadas en local. **B9.3, partes 3 y 6 de la
auditoría:** volvieron el SRI (11 hallazgos) y los permisos del panel (10);
se verifican y cierran uno por uno. F-150 (el hogar tampoco se lee desde
Finanzas: policies y `household_purchase_totals`, migración
`20261027260000`, aplicada en local), F-151 (el aviso de la meta ya no
dice que el hogar entra en ella), F-152 (la bitácora, cada uno la de su
área, migración `20261027270000`), F-153 (RRHH administra las cuentas
operativas, migración `20261027280000`) y F-154 (supervisar la caja es
otro permiso, `cash.supervise`, migración `20261027290000`) y F-155
(«Eliminar mi cuenta» solo para clientes: el dueño sin segundo factor podía
borrar la suya, migración `20261027300000`) y F-156 (Contabilidad ve de la
ficha solo la nómina, migración `20261027310000`) y F-157 (lo propio no se
decide con la cédula que la persona cambia, migración `20261027320000`) y
F-158 (un permiso de una sucursal no abre las otras, migración
`20261027330000`) y F-159 (revocar un permiso temporal programado lo
quita, migración `20261027340000`) y F-160 (quien confirma cobros ve los
comprobantes de su sucursal, migración `20261027350000`), aplicadas en
local. Con esto quedan cerrados los diez hallazgos de la parte 6
(`docs/historial/auditoria-final-6-panel.md`); el build y las e2e de roles,
personal, caja, cobro, órdenes, rutas del panel y finanzas, en verde.
Parte 3 (SRI): F-161 (con Facturación apagada en producción la venta queda
en «Ventas sin comprobante» y apagarla pide reautenticarse, migración
`20261027360000`) y F-163 (una nota rechazada y ya reemplazada no se
reenvía, migración `20261027370000`) y F-164 (lo crítico del emisor pide
reautenticarse: producción, la firma, el RUC y la razón social y lo que sale
en cada factura, migraciones `20261027380000` y `390000`) y F-165 (la foto
de una factura borrada no guarda al comprador, migración `20261027400000`) y
F-166/F-167 (el texto del comprador no rompe el XML, «Emitir de nuevo» una
rechazada de producción y no facturar a mano una reserva sin servir,
migración `20261027410000`) y F-168 (una nota de crédito sin solicitud,
solo el dueño, migración `20261027430000`) y F-169 (no se quita un plato
con la factura no autorizada, migración `20261027440000`), aplicadas en
local, F-170 (un error del emisor corta la cola y no quema la factura) y
F-171 (el correo de una factura de prueba lo dice), en la Edge Function
`sri-invoices`; F-172 (el IVA por línea) se comprueba con las pruebas del
SRI del dueño (informe: `docs/historial/auditoria-final-3-sri.md`; el
build y las e2e de facturación, configuración, cuenta, alergias y pedidos,
en verde); F-162
(reservas cobradas sin cerrar) va con B11.5.
F-136 (respuesta del dueño): el 10 % de servicio va en el pedido y solo en
el local (restaurante y reserva); la factura lo copia como propina, en los
libros es un pasivo (2.1.17) y Finanzas no lo cuenta como venta; la web lo
avisa y nadie lo cambia a mano (migraciones `20261027450000` a `480000`,
aplicadas en local; `verificar-servicio-en-mesa.sql`). F-173: una prueba de
caja intermitente, arreglada. **Partes 4, 5, 7 y 8 de la auditoría:**
volvieron sin hallazgos altos; F-174 (las capturas de pago se suben a una
ruta que la base reserva, con tope, y se limpian las que nadie usó,
migración `20261027490000`, aplicada en local) y F-175 (las librerías de las
Edge Functions entran a la auditoría de dependencias: nodemailer 10.2.1 y
supabase-js fijo; el correo de una factura sale solo a una dirección simple)
y F-176 (la guardia «solo local» en los tres scripts que escribían sin ella;
al probarla salió F-177: `recetas:importar` no arrancaba desde F-133, ya
arreglado) y F-178 (sin Unsplash en el optimizador ni en la CSP, sin
`X-Powered-By`, `.env*` ignorados y la carta no se rompe con la foto de otro
host). Informe: `docs/historial/auditoria-final-5-8-web-e-infraestructura.md`.
**B11.6:** la lista de los paneles del dueño (Supabase, Vercel, GitHub y la
IA) está en `docs/dueno/guias/revisar-paneles-de-cuentas.md`; falta que él la
recorra. **Partes 4 y 7 (datos personales y funciones):** F-179 (a los 5 años
de la salida también se retira la cuenta del panel, migración
`20261027500000`) y F-180 (las reservas en «Mis datos», en «Eliminar mi
cuenta» y en la conservación aunque sigan abiertas, migración
`20261027510000`) y F-181 (el cliente frecuente que se retira o no vuelve en
24 meses se borra, migración `20261027520000`) y F-182 (los archivos de una
factura de prueba borrada también se van, migración `20261027530000` y la
limpieza diaria) y F-183 (los motivos escritos a mano se van con el contacto,
también de la bitácora, migración `20261027540000`) y F-184 (los topes de
intentos guardan la clave como HMAC, sin el teléfono ni la IP, migración
`20261027550000`) y F-185 (PayPhone vuelve solo a los sitios permitidos y
confirma con tope; el correo propio no apunta a una red interna, migración
`20261027560000`; el respaldo dice que lleva todos los secretos de Vault)
y F-186 (la ficha de un cliente pide motivo y buscar deja huella, migración
`20261027570000`; R31 aceptado), aplicadas en local. Informe:
`docs/historial/auditoria-final-4-7-datos-y-funciones.md`. Con esto quedan
cerradas las ocho partes de la auditoría final (B9.3).
**B11.5 (anticipos):** devolver el anticipo en dos pasos (la caja pide,
otra persona autoriza con su contraseña; la política provisional de las 48
horas), «No llegó» (el anticipo se retiene) y el cierre diario de reservas
(F-162 cerrada), migración `20261027580000`, aplicada en local; quedan las
preguntas 55 (contador) y 56 (abogado) de `docs/25`.
**B10.3 (limpieza final):** la herramienta está (`scripts/sql/limpieza-final.sql`
y `herramientas-claude/limpieza-prod.mjs`, probada con filas sintéticas; F-53
cerrada); el 27-oct la reemplazó el vaciado total de producción (`docs/08`,
«Vaciado total de producción»), salvo la entidad de pruebas del SRI y la firma
del autor, que se quitan en S13 (`docs/08`, «Limpieza final de la base»).
**EIPD de RRHH:** el borrador está en `docs/47` (para el dueño y la revisión
LOPDP antes de cargar datos reales del personal).
**Revisión a detalle y revisión de B11.5 (25-oct, tarde):** la revisión
independiente de B11.5 encontró 12 fallas (F-187 a F-198; una alta: la
devolución y lo retenido no llegaban a los libros). Su arreglo está escrito
**y sin probar** en `supabase/borradores/20261027590000_anticipo_revision.sql`
(fuera de las migraciones a propósito). La revisión a detalle que pidió el
dueño (nómina tipo por tipo, finanzas y contabilidad) dejó F-199 a F-216, todas
abiertas: informe en `docs/dueno/informes/revision-2026-10-25/` y el estado
completo, con quién hace qué y qué depende de qué, en
`docs/dueno/planes/estado-y-plan-2026-10-25.md`.
**27-oct:** el borrador de B11.5 quedó cerrado (migración `20261027590000`,
aplicada en local; `verificar-anticipo-revision.sql`, pantalla y textos en 7
idiomas; F-187 a F-198 cerradas, publicadas en el PR #129). **Avisos de seguridad de
octubre (F-217):** producción pasó a Next.js 16.4.3 con node-forge 1.4.2 y zod
4.6.7 (PR #128, con el permiso del dueño), y la PC y Jenkins quedaron
parchados; lo que espera de afuera está en F-218. **Revisión a detalle,
27-oct:** cerradas F-199, F-206 a F-214 y F-216 (con las decisiones del dueño:
la meta con su texto, los sueldos solo en RRHH y los rubros de los gastos;
migraciones `20261027600000`, `610000` y `630000`) y la segunda revisión de
B11.5 (F-219 a F-223, `20261027620000`). Esperan al contador o al abogado
F-200 a F-205 y F-215. **Tesis (B12), 27-oct:** plan de Fable en
`docs/dueno/planes/plan-tesis-2026-10-27.md`; E1 hecho (matriz, modelo de
calidad y actas al día; F-224). La arquitectura de la tesis, sacada de la base
real (`docs/46`), destapó F-225 (diez documentos que ya no decían lo que hace
el SQL, corregidos) y F-226 (doce funciones de disparador que anon podía
ejecutar; migración `20261027640000` y `verificar-disparadores-sin-api.sql`,
88 de 88 suites; publicada en el PR #129). Todos los capítulos están en borrador en
`herramientas-claude/tesis/final/`, con sus 39 figuras; la prueba v4 del Word
tiene 229 páginas y espera el día de medición (E12), la lectura del dueño
(E11) y sus respuestas al §6 del plan.
Aparte, para la materia de
DevOps: `ci/jenkins/`, Jenkins en Docker en la laptop, que solo lee el
repositorio y no despliega (`docs/08`, «Jenkins local»).

**Siguiente, en orden (lista anterior al plan de cierre):**

1. **8.2** (deuda técnica), hecho. En el PR #124: los alérgenos de una
   vez (F-54), la sucursal obligatoria en cada pedido y los mensajes por
   página (H33). En producción desde el PR #129 (27-oct; antes se llamaban
   «PR #128» y «PR #129», pero nunca se abrieron con esos números): lo vencido
   de RRHH se anonimiza sin borrar (R6, commits `0da208a` y `1eb54d4`), y
   F-03, la semana de IA sin publicaciones queda «sin datos», no «fallida»
   (`e32eec0`). El grafo de arquitectura se rehízo el 21-oct
   (`graphify-out/`, 8 781 nodos, local y sin subir). DR34 confirmada
   (Q-B9.1): Finanzas e Inventario ya se abren con permisos, y la Carta y
   los Gastos del local para roles propios (B9.1, publicado en el PR #129);
   el hogar y Marketing siguen del dueño.
2. El bloque 3b (PayPhone) quedó completo y apagado en los PR #126 y
   #127; **6.9** (los avisos con la pantalla bloqueada), en el PR #129
   (`0c3537f`, el antes llamado «PR #130»), también apagado. Los dos se encienden con la política nueva (9.2).
3. **4.1 y 4.3** (especiales de reservas grandes y anticipo): hechos el
   22-oct dentro de 6.1, con los restos de 4.3 en B6.7; en producción desde el
   PR #129.
4. **Bloques 5 a 9** del plan del dueño
   ([`docs/dueno/planes/plan-fase-2.md`](../dueno/planes/plan-fase-2.md)).
5. **La limpieza final** (bloque 8): la reemplazó el vaciado total de
   producción del 27-oct (`docs/08`, «Vaciado total de producción»), salvo la
   entidad de pruebas del SRI y la firma del autor, que se quitan en S13.

**P4 en producción (20-oct, 18:56):** «Cancelar» solo en «nueva» y «Anular
con autorización» desde la preparación, con motivo y la contraseña de quien
autoriza (también el dueño); cobrado, la devolución completa (`order_refunds`)
y, en efectivo con el turno del cobro cerrado, el «refund» de un turno
abierto; lo usado va a merma; nadie cancela por PATCH. Verificación:
`ci:local` 11/11 (e2e 207/207, `verify:schema` 2198/2198), la prueba SQL
nueva `verificar-cancelar.sql` y humo en producción 5/5 (con dos pedidos sin
cobrar en la sucursal de pruebas, borrados al final). Respaldo
`antes-cancelar-y-anular`.

**P4c en producción (21-oct, 00:36):** `ci:local` 11/11 sobre una base
local nueva (`verify:schema` 2226/2226, e2e 209 bien y 1 inestable conocida,
F-28), respaldo `2026-10-21-antes-botones-y-registro` (170 tablas) y humo en
producción 6/6: revertir ya no va de un paso, pedir revertir sin cobro da
`invalid_state`, la tarjeta lee `order_can_undo`, el dueño no borra pedidos
por la API y «Cancelar» sigue funcionando (pedido de prueba borrado al final).

**R5 en producción (21-oct, 01:12):** `ci:local` 11/11 sobre una base nueva,
respaldo `perdidas-y-avisos` y humo 6/6, solo de lectura: la cuenta 5.3.05
asignada, las 15 tareas traen sus avisos y el público no los lee.

**R4 en producción (21-oct, 01:45):** `ci:local` 11/11 (las 210 e2e al primer
intento), respaldo `reserva-y-politica` y humo 6/6: una reserva de prueba
cobrada en la sucursal de pruebas no se facturó ni quedó «sin comprobante»,
la cuenta 2.1.16 está asignada y la reserva se borró al final.

**P5 en producción (21-oct, 02:15):** `ci:local` 11/11 (`verify:schema`
2238/2238, las 211 e2e al primer intento), respaldo `corregir-y-cortesia` y
humo 9/9 con un pedido sin cobrar en la sucursal de pruebas (rehacer,
cortesía a $0, sus registros, F-45), anulado y borrado al final.

**F-47 en producción (21-oct, 02:40):** `ci:local` 11/11 (211 e2e), respaldo
`montos-del-pedido` y humo 3/3: el dueño no cambia el total por la API (42501)
y el estado sí se avanza.

**P6a en producción (21-oct, 03:35):** `ci:local` 11/11 (212 e2e), respaldo
`quitar-plato` y humo con una reserva de prueba (sin factura, por R4).

**4.4 en producción (21-oct, 03:40):** `ci:local` 11/11 (212 e2e), respaldo
`reserva-stock` y humo 5/5 (`create_order` sigue creando reservas y pedidos).

El diseño técnico de P5 y P6 está en
[`docs/39`](../39-bloque-3-sri-y-cancelaciones.md) §3; su §5 trae las respuestas
del dueño del 15-oct, que mandan (motivo y contraseña para todos, también el
dueño; la devolución sin nota de crédito, las cortesías y las mermas van a
«Cortesías y pérdidas de servicio», al costo).

## La última actualización de entonces

Última actualización: **2026-10-28**: este documento y `docs/41` al día con el PR #129 y el vaciado total de producción del 27-oct (ver «Estado actual»). Antes, **2026-10-23 (mañana)**: empezó el plan de cierre (`docs/dueno/planes/plan-cierre-2026-10-23.md`): B2 (las e2e con `pruebas@local.test`), B1 (el 3D de los platos servidos, 5.2 parte 1), B3.2 (las traducciones del pedido guiado revisadas, F-76), el respaldo de la base local (B3.1) y la documentación al día para la Publicación 1 (B3.6). Antes, **2026-10-21 (tarde)**: 8.2 empezado, los
alérgenos de un plato de una vez (PR #124, F-54); P6b, la nota de crédito
parcial, en producción desde el PR #123; R6b-2 en producción desde el PR #122 (F-21 cerrada,
F-51); R6b-1 desde el PR #121; 8.5 y F-49 desde el PR #120;
devolución en dos pasos y F-24, en producción desde el PR #117; F-47 en producción desde el PR #116
(los montos no se cambian por la API); P5, corregir un plato y dar una
cortesía (PR #115); R4 y R1 en producción desde el PR #114; R5 y
F-16b desde el PR #113; P4c, los botones del pedido, revertir
en dos pasos y nada se borra, desde el PR #112. Antes, **2026-10-20 (noche)**: P4b, la devolución en dos
pasos, en producción desde el PR #111; los idiomas del panel (PR #110); las
decisiones del dueño sobre devoluciones, anticipo, pérdidas y borrado
(`docs/39` §6) y el registro de fallas (`docs/41`); la revisión adversaria de P4
y 4.2 en producción desde el PR #108; 4.2 (los pedidos sin pagar vencidos se
anulan cada 15 minutos) desde el PR #105; P4
(cancelar y anular) desde el PR #103; P3 (Gerencia → Facturación) desde el PR #101;
`docs/10` partido en estado actual e historial (PR #102).
