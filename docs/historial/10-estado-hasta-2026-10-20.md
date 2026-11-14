# 10 · Estado del proyecto y pendientes (historial hasta el 20-oct-2026)

> **Archivo histórico.** Así estaba `docs/10-estado-y-pendientes.md` el
> 20-oct-2026 (noche), antes de partirlo (`docs/40`, mejora 2). Trae el detalle
> de cada fila terminada: qué se hizo, su revisión y su «Antes de publicar».
> **El estado vigente está en [`docs/10`](../10-estado-y-pendientes.md).**
> Cuando otro documento cita «`docs/10`, fila X» de antes de esa fecha, el
> texto está aquí.

## Pausa del 15-oct-2026 (20:45) · empieza aquí al volver

El dueño pidió pausar porque su plan se quedó sin tokens hasta el **martes 20-oct**. Esta sección resume lo que quedó en curso. El detalle de cada rama está en su propio `docs/10`, en la fila correspondiente, con su «Antes de publicar».

**Producción** = `main` hasta el PR #90 (`eb2490a`). El 15-oct se publicaron el mapa por sectores (#89, migración `20261015110000`) y el login que espera a cargar (#90).

**Ramas listas o casi, subidas a GitHub como respaldo y sin PR:**

| Fila | Rama | Commits | Verificado | Falta para publicar |
| --- | --- | --- | --- | --- |
| 2.2 Pestañas y Configuración en 4 grupos | `fase/pestanas` (repo principal) | `84d06f6`, `f252919`, `8d7637b` | **`ci:local` completo en verde al pausar** (11/11 pasos: 17/17 SQL, `verify:schema` 2080/2080, build, e2e 129/129 con un reintento en `rrhh.spec.ts:389`, ajeno a las pestañas) | **Publicada el 20-oct (PR #94)**, sin migración. El dueño no pidió cambios: en tableta vertical, Configuración usa el selector porque los grupos ocupaban 4 o 5 filas; Envíos va en «El negocio» y Marketing en «Clientes» |
| 2.1 Celular y tableta | `fase/celular-tableta` | `c2ff592`, `e1a9df4` | `check` en verde (915 unitarias); revisión adversaria: 14 hallazgos corregidos | **Publicada el 20-oct (PR #97).** `ci:local` completo y la corrida de 76 pruebas tras corregir los créditos de las fotos; queda que el dueño la mire en su iPhone |
| 2.4 Traducir el plato al guardar | `fase/traducir-al-guardar` | `05d6b08`, `79577df` | `check` en verde (904); migración `20261015120000` probada dentro de begin/rollback; revisión: 15 hallazgos corregidos | **Publicada el 20-oct (PR #98)**: `ci:local` completo en verde, respaldo `antes-traducir-al-guardar`, migración y web. Queda la comprobación del dueño en su PC (crear un plato de prueba y ver que se traduce) |
| 3.1 SRI inmediato (P1) | `fase/sri-inmediato` | `ac74d63`, `bb79bba` | revisión: 9 hallazgos corregidos | **Publicada el 20-oct con P2 (PR #99).** Ver la fila siguiente |
| 3.3 + 3.4 Cobro con comprobante y R35 (P2) | `fase/cobro-con-huella` (encima de P1) | `ebd26e1`, `336d433`, `fa00028` | `ci:local` completo: SQL 17/17, build, e2e 204/205 (1 inestable de la IA, ajena); el esquema solo falló en la prueba de dos colas a la vez, por el **tope de CPU** de la Edge Function: arreglado (`fa00028`, tandas de 5 y el `.p12` rearmado una vez por corrida, `docs/22` §3.8) y `verify:schema` 2163/2163; revisión: 12 hallazgos corregidos | **Publicadas P1 y P2 el 20-oct (PR #99):** respaldo `antes-sri-p1-p2`, migraciones `20261016010000` y `20261016020000`, `sri-invoices` desplegada y la web, con 2 minutos de hueco. Humo en producción: una venta de prueba cobrada se facturó y quedó **AUTORIZADA en 4 s** (001-001-000000003, origen «cobro»); las opciones de pago públicas traen la facturación y el tope; revertir el cobro de una venta con factura responde `has_invoice`; Órdenes y Gerencia → Órdenes cargan sin error |
| 3.2 Gerencia → Facturación (P3) | `fase/gerencia-facturacion` | `19e62d9` | `ci:local` completo en verde (11/11 pasos: SQL, `verify:schema` 2181/2181, build, e2e 206/206) y `check` (1049) | Respaldo `antes-gerencia-facturacion` hecho; migración `20261016030000` antes que la web |

**Siguiente:** P4–P6 (3.5, cancelar y corregir), después de publicar P3. El diseño técnico completo está en [`docs/39`](../39-bloque-3-sri-y-cancelaciones.md); su §5 trae las respuestas del dueño del 15-oct, que mandan. Luego vienen el bloque 3b (PayPhone) y los bloques 4 a 9 del plan (`docs/dueno/planes/plan-fase-2.md`).

**Cómo retomar (orden recomendado, ver también `docs/40`):**
1. Mejoras baratas para gastar menos tokens (`docs/40` §2). **20-oct:** `npm run sql:vigente -- <función>` ya está; partir este archivo en estado actual e historial va después de publicar las cinco ramas, porque cada una lo cambia.
2. `delete from public.rate_limits;` en la base local y `npm run ci:local -- --seguir` en cada rama, una a la vez: 2.2 → 2.1 → 2.4. Después, PR y merge con `gh pr merge N --merge`, y humo en producción.
3. ~~P2: corregir sus hallazgos y pasar `ci:local` sobre P1 + P2. Publicar P1 y P2 juntas o seguidas.~~ Hecho el 20-oct (PR #99).

**Herramientas de trabajo de Claude:** se mudaron de `%TEMP%` a `C:\Users\mateo\WORK SPACE\OjoDelAmo\herramientas-claude\`, fuera del repositorio y sin subir:
- consultas y respaldo de producción;
- `textos-panel.py`;
- el borrado de los pedidos de prueba;
- los humos;
- las revisiones en JSON.

**Datos de prueba en producción:** siguen 9 pedidos «PRUEBA Claude · domicilio 1–9» y el motorizado «PRUEBA Claude · motorizado», por un total de $98,90. Se borran cuando el dueño lo diga, con `herramientas-claude/pedidos-prueba/borrar-pedidos-prueba.mjs --confirmar`.

**Respuestas del dueño (15-oct, 21:30):**
- **Celular:** no hay un modelo de iPhone al que ajustarse: tiene que verse bien en cualquier teléfono. El dueño sugiere medidas relativas, en porcentajes. La 2.1 ya usa unidades relativas (`%`, `rem`, `dvh`). Al retomar, agregar a `tests/e2e/celular-tableta.spec.ts` los anchos 320, 360, 390 y 430 px, además de las dos tabletas.
- **App autenticadora:** la activa después.
- **Reserva cancelada o cliente que no llega:** el cliente escribe por WhatsApp y se resuelve a mano: se devuelve el dinero o se cambia la fecha. Va en los términos (fila 9.1). El sistema no devuelve el dinero solo.
- **Anticipo:** el dueño prefiere facturar solo cuando se completa el pago total. **Falta que lo confirme el contador** (pregunta 8c del plan), porque la norma puede exigir facturar el anticipo al cobrarlo. Hoy la reserva paga el total por adelantado, así que no cambia nada. Se decide en el bloque 4.
- **«Huella»:** es el registro de quién hizo cada acción, con contraseña y motivo, tal como está diseñado.
- **Nombres mal traducidos y limpieza de datos:** se limpian al final (bloque 8), con código limpio. Al terminar va una **auditoría súper exhaustiva, por partes**.

**Siguen pendientes del dueño:**
- **Envíos:** el pin del local y los tramos de envío reales.
- **RRHH:** confirmar que los errores se muestran como información y no se descuentan del sueldo.
- **Prueba real del SRI:** ambiente de pruebas en SRI en Línea, firma vigente con el RUC, y el RUC y régimen que confirme el contador.
  - **20-oct, en marcha con el RUC del autor** (aprobado por el SRI para PRUEBAS el 17-oct, solo «Factura»; RIMPE Negocio Popular, sin contabilidad). En producción hay una **entidad de pruebas aparte**: entidad legal con ese RUC, sucursal «Pruebas SRI (no usar)» (la web pública no la ve: el público pide siempre en la principal), caja «Caja pruebas SRI» con el establecimiento 001 y el punto 001, y el emisor en ambiente 1. La «Caja principal» que crea la sucursal quedó desactivada, porque la factura sale de la primera caja activa. La entidad del restaurante no se tocó. Se configuró con las RPC del panel desde `herramientas-claude/sri-pruebas/` (fuera del repositorio, con los datos personales), porque **Configuración → Facturación solo maneja la entidad principal** (pendiente para varias entidades). La firma del autor se cargó con `sri-certificate` (vale hasta el 2027-09-04).
  - **La primera factura (001-001-000000001) volvió NO AUTORIZADA, error 39:** la librería firmaba con el primer certificado del `.p12`. Arreglado en `_shared/p12.ts` (`docs/22` §3.6, PR #95, `sri-invoices` y `sri-certificate` desplegadas el 20-oct). **La factura siguiente, 001-001-000000002 ($1,50, IVA 0 % por RIMPE Negocio Popular), quedó AUTORIZADA en pruebas el 20-oct a las 13:10, con su RIDE.** Las ventas de prueba están anotadas en `herramientas-claude/sri-pruebas/ventas-prueba.json` para borrarlas al terminar.
  - **Con P1+P2 en producción (16:48),** la tercera venta de prueba se facturó sola al cobrarla y quedó **AUTORIZADA en 4 segundos** (001-001-000000003): firma, recepción y autorización con origen «cobro», sin intervención.
  - **Ojo:** `module_facturacion` está encendido (lo exige la entidad de pruebas) y la entidad del restaurante no tiene emisor. Desde P1, cada venta cobrada del restaurante queda como «venta cobrada sin comprobante» (`not_configured`), sin enviar nada al SRI. Se ven y se descartan en Gerencia → Facturación (P3).
  - Para producción: el RUC y la firma del restaurante, el régimen que confirme el contador, pedir en SRI en Línea la autorización de producción con factura y notas de crédito, y dejar de facturar a mano el mismo día. La entidad de pruebas nunca pasa a producción.

**Documentos del dueño:** se mudaron del escritorio a [`docs/dueno/`](../dueno/README.md) (bitácora, informes, planes, precios y 3D). En el escritorio solo va lo que pida puntualmente.

Última actualización: **2026-10-20** (las filas 3.1, 3.3 y 3.4, toda venta cobrada facturada y enviada al SRI en el acto, y cobrar con comprobante y revertir con huella, en producción desde el PR #99 con las migraciones `20261016010000` y `20261016020000` (respaldo local `antes-sri-p1-p2`) y la tanda de 5 por el tope de CPU de la Edge Function; humo con una venta de prueba autorizada por el SRI en 4 s; la fila 2.4, traducción al guardar el plato, en producción desde el PR #98 con la migración `20261015120000` aplicada el 20-oct (respaldo local `antes-traducir-al-guardar`), con la revisión adversaria corregida (14 de 15 hallazgos; el de las columnas legibles por la API, decidido y documentado) y su «Antes de publicar» abajo; la fila 2.1, base para celular y tableta, en producción desde el PR #97, sin migración, con las pruebas en 4 teléfonos, 2 tabletas y la PC; la entidad de pruebas del SRI con el RUC del autor y el arreglo de la firma, PR #95, con la primera factura de pruebas autorizada; la portada con la parrilla, PR #96; la fila 2.2, pestañas que no se esconden y Configuración en cuatro grupos, en producción desde el PR #94, sin migración; `npm run sql:vigente` y el respaldo local que reintenta, PR #93; el pedido del dueño de la tarde, el mapa por sectores: aviso cuando no hay datos, filtros a la vista, detalle del sector y ubicaciones de demostración, en la rama `fase/mapa-sectores`, migración `20261015110000` sin aplicar en producción, con la revisión adversaria corregida (regla k sobre personas, clientes del programa solo con consentimiento) y su «Antes de publicar» abajo; la fila 2.5, Configuración → Automatizaciones con reautenticación fuerte, en la rama `fase/automatizaciones-2` (la de `fase/automatizaciones` rebasada sobre `main`), migración `20261015100000` sin aplicar en producción, con la revisión adversaria corregida y lista para publicar en el orden de su «Antes de publicar»; en producción el 15-oct: la fila 1.8, los topes de la IA (PR #85, migración `20261015060000`), la 2.3, Órdenes de hoy e historial (PR #86, migración `20261015080000`), y el arreglo de Caja, el encargado vuelve a cobrar en efectivo (PR #87, migración `20261015090000`); en producción el 15-oct de madrugada, con respaldos locales `antes-g02b` y `antes-ia-y-pagos`: G02b (PR #79, migración `20261014030000`), «cerrar sesión y mapa» (PR #80), el arreglo de la IA (PR #81, migración `20261015040000` y la función `ai-weekly` desplegada), la CI barata con `npm run ci:local` (PR #82; la CI se estrena el 1-nov, cuando vuelven los minutos de GitHub) y las formas de pago por tipo con las reservas (PR #83, migración `20261015050000` aplicada después de la web); antes, `npm run ci:local` pasó de punta a punta en la laptop sobre toda la pila (109/109 e2e); la CORS de `ai-weekly` y `sources-collect` en la rama `fase/cors-funciones`; los términos publicados todavía contradicen 1.7 y van con la fila 9.1; G03b, acceso en vivo, en producción desde `0249f63` (PR #78, migración `20261014010000` aplicada con respaldo local antes-g03b); R38, respaldo nocturno cifrado, en producción desde `b53f5a0`; bloques 1, 2 y 2c publicados; bloque 3: H07 y H08 en producción desde `c020582` y H09 (MFA) desde `d6adc8a` con la migración `20261010210000` aplicada; H10 (traducción a siete idiomas, sin japonés) en producción desde `681e7e0` (PR #12); bloque 4: H11a en producción desde `1ac558a`; H11b (Marketing I) en producción desde `b2fea47` (PR #15); H11 completa; arreglos de H10 (el worker de traducción) en producción desde `7ca03ed` (PR #16) y `66e8787` (PR #17); R37 (datos de demostración) en `main` desde `7928a6e` (PR #18) y sembrado en producción el 2026-10-11; H12 (explorador) en producción desde `24ac571` (PR #19, migración `20261011020000` aplicada); H13a en producción desde `be4fbf5` (PR #20); H13b desde `875a249` (PR #21); H14 (parte técnica) desde `759c6f1` (PR #22, migración `20261011040000` aplicada); H15a desde `238e74b` (PR #23, migraciones `20261011060000` y `20261011060100` aplicadas con respaldo); H15b desde `dd0682a` (PR #24, sin migración); H16 desde `6ba1ca3` (PR #25, migración `20261011080000` aplicada con respaldo); H17 desde `0f4387d` (PR #26, migración `20261011100000` aplicada con respaldo); H21 desde `b6b0300` (PR #27, migración `20261011120000` aplicada); H22 en código desde `ba924a0` (PR #28, migración `20261011140000` aplicada; la corrida real espera la clave de la API del dueño); H23a desde `f05f9ac` (PR #29, migración `20261011160000` aplicada); piezas 1 y 2 de H31a desde `d75f718` y `ea46e72` (PR #30 y #31, sin migración); piezas 3 y 4 (los modales) desde `64f74e6` (PR #32, migración `20261011180000` aplicada), con lo que H31a queda completa; H31b (1), Inventario, desde `fb2b3c9` (PR #33, sin migración); H31b (2), la carta, desde `30dcf1b` (PR #34, sin migración); H31b (3), el seguimiento, desde `7210e15` (PR #35, sin migración); H31b (4), Configuración, desde `16b1930` (PR #36, sin migración); H31b (5), datos personales, desde `ab27f8e` (PR #37, sin migración); H31b (6), Gastos y Menú, desde `eec45d5` (PR #38, sin migración); H31b (7), sin Supabase en pantallas, desde `2bf7be4` (PR #39, sin migración); H31b (8), cierre, desde `e071e4f` (PR #40, sin migración), con lo que H31b queda completa salvo `MenuItemForm` (H28) y DR43; H32 (CSP con nonces, obligatoria) desde `8e9d492` (PRs #41 a #44, sin migración); H33 (1), menos JavaScript inicial, desde `04df65b` (PR #45, sin migración); H33 (2), accesibilidad sin cambios visuales, desde `f95125a` (PR #46, sin migración); H33 (3), la carta en caché, desde `56d735c` (PR #47, sin migración); H33 (4), listas del panel, desde `6f90b26` (PR #48, sin migración); H18 a H20 esperan la revisión LOPDP de la v2 y H23b la clave y DR25)

## Estado general

El proyecto Supabase original fue **eliminado por el dueño** (y desconectado de
Vercel). El nuevo, `ewsjwcqnklixhgfstrix` (región `ca-central-1`), tiene
**aplicado y verificado** el esquema de `supabase/migrations/` + `seed.sql`
(12 tablas con RLS al crearlo, 15 desde la Fase 1; 27 policies contando las de
storage, 22 funciones, 10 triggers, 59 platos, 41 ítems) y el usuario admin creado. `scripts/verificar-esquema.mjs` reproduce
las pruebas. Repositorio privado en `github.com/ojodelamo/Ojo-Del-Amo`.
Desplegado en Vercel: producción es `ojo-del-amo.vercel.app`. Las cifras de
este párrafo son las de la creación (2026-10-07); las fases siguientes
agregaron tablas y funciones (detalle en `docs/02`).

### Lo que está terminado y verificado

| Área | Estado |
| --- | --- |
| Esquema completo | ✅ 12 tablas, RLS en todas, índices, triggers |
| Datos base | ✅ 59 platos, 41 items de inventario |
| Auth | ✅ Admin creado, roles funcionando, RLS verificada |
| Realtime | ✅ `orders` + `order_items` publicadas |
| Storage | ✅ Bucket `payment-receipts` con policies |
| Seguimiento por link | ✅ RPC `track_orders_v2` (H06b), probada en `scripts/verificar-esquema.mjs` §5c y en la e2e `pedidos.spec.ts` (ve el plato y el código corto) |
| **Pedidos transaccionales** | ✅ Precios del servidor + stock + concurrencia |
| **RLS auditada** | ✅ Escalada de privilegios cerrada (ahora `guard_profile`, INSERT y UPDATE) |
| **Esquema consolidado** | ✅ `supabase/migrations/` aplicado al proyecto nuevo y verificado con `scripts/verificar-esquema.mjs` |
| Portada con foto | ✅ Adaptada a tema claro y oscuro |

### Pruebas ya corridas contra producción

| Prueba | Resultado |
| --- | --- |
| Insertar pedido directo (ataque) | `HTTP 401` — RLS lo bloquea |
| Precio manipulado a $0.01 | Cobró $33.00 (el real) |
| Auto-declararse pagado | Forzado a `pendiente` |
| Admin fijando estado | Respetado (`entregado`/`pagada`) |
| 20 pedidos simultáneos vs 10 de stock | 10 y 10, stock exacto 0, 0 colgados, 1.15 s |
| Cancelar 10 pedidos | Devolvió 10 unidades |
| Cancelar dos veces | No duplicó stock |
| Variante + combo | $7.00 + $2.00 = $9.00 correcto |
| Variante inválida | Rechazada (no cobró $0) |
| Carrito vacío / sin nombre / 60 items | Rechazados con mensaje claro |
| **Cliente se auto-asciende a admin** | **HTTP 403** — cerrado en v8 |
| Cliente lee perfiles ajenos | Solo ve el suyo |
| Cliente lee expenses / purchases / inventory / recipes | `[]` en las cuatro |
| Cliente inserta un gasto | `HTTP 403` |
| Cliente marca su pedido como pagado | Sigue en `pendiente` |
| Cliente baja el total de su pedido | Sigue en $16.50 |
| Cliente borra su pedido | El pedido sigue ahí |
| Cliente inyecta items en un pedido | `HTTP 403` |
| Cliente infla el inventario | 0 filas afectadas |
| 25 intentos seguidos de pedido desde la misma IP | El 11.º devuelve `rate_limited` |
| 6 pedidos sin pagar con el mismo teléfono | El 6.º devuelve `too_many_unpaid` |

---

## ⚠️ Bloqueantes para operar de verdad

### 1. No hay recetas cargadas
`recipes` está **vacía**. El control de stock existe pero **no hace nada**
hasta que se definan las recetas en `/admin/inventario` → "Objetivos y
recetas". Ver [D3](../09-decisiones.md).

### 2. "Confirm email" está activo
`mailer_autoconfirm: false` en Supabase Auth. **Quien se registre no puede
entrar hasta confirmar por correo.** La recomendación de `docs/21` (DR21) es
**mantenerlo activo** y configurar un SMTP propio en H04, porque el correo
por defecto de Supabase tiene un límite bajo de envíos por hora. Es ajuste del
dashboard (Authentication → Providers → Email), no SQL.

### 3. Credenciales que hay que rotar
- La contraseña del admin estuvo en texto plano en el README y en el historial de git: ya se retiró del texto; el proyecto Supabase original fue eliminado, así que esa credencial murió con él.
- La contraseña de la base original se compartió por chat y coincidía con otra cuenta personal del dueño: el proyecto fue recreado con contraseña nueva. Regla permanente: **ninguna contraseña se escribe en el repo ni en el chat**; se rotan si ocurre.
- La `sb_secret_` del proyecto Supabase anterior (`vqxcjiuhyldmbonpxvrd`)
  circuló en texto plano. Rotarla si ese proyecto sigue vivo.

### 4. Datos del responsable para la política de privacidad
`lib/legal.ts` tiene en `null` la razón social, el RUC, el correo para
ejercer derechos y el año de apertura. La política se publica sin inventarlos
(los omite), pero la LOPDP pide identificar al responsable: el dueño debe
completarlos. Los textos legales son un borrador que conviene validar con una
persona experta antes de operar con clientes reales.

---

## Plan pendiente

> **Desde el 2026-10-09, el orden de todo lo que falta está en
> [`docs/21-hoja-de-ruta.md`](../21-hoja-de-ruta.md)** (propuesta pendiente de
> aprobación): reparte las Fases 5–7 de `docs/12`, los pedidos nuevos del dueño
> (SEO, globo de idioma, traducción gratuita, Configuración, Marketing sin IA,
> mapas, envíos asistidos, facturación SRI, 3D, compras del hogar) y los
> módulos de `docs/13`–`docs/17`. Lo de abajo es el historial de cada fase.

La auditoría capstone de octubre 2026 (`docs/11`) produjo 90 hallazgos
confirmados y 45 pendientes de contraste. El plan completo, por fases y con
criterios de "hecho", está en [`docs/12-plan-de-remediacion.md`](../12-plan-de-remediacion.md).

**Fase 1 ejecutada el 2026-10-08** (luz verde del autor): Next.js 15.5.27,
panel sin `x-pathname`, redirecciones seguras, cabeceras de seguridad, rate
limiting en Postgres, tope de pedidos sin pagar, datos bancarios en
`payment_settings`, mensajes de error propios y contraseña mínima de 10.
Suite 50/50. Pendientes de decisión: subir a Next 16 (por `postcss`), fijar
el mínimo de contraseña en Supabase, MFA del admin y si se muestra la cédula
del titular (`payment_settings.show_holder_id`).

**Fase 2 ejecutada el 2026-10-08:** compras y recetas por RPC, finanzas
agregadas en SQL con aviso cuando la base falla, cédula opcional en el
registro, precondiciones de estado y notas de cocina en el panel de pedidos,
carrito inmutable y saneado, comprobante huérfano encolado, tipos alineados
con el esquema, aviso +18 y alérgenos en la carta con su editor. Queda para la
Fase 3 generar los tipos con `supabase gen types`.

**Fase 3 ejecutada el 2026-10-08:** ESLint + Prettier + Husky/lint-staged con
escaneo de secretos, 35 pruebas unitarias (Vitest), 5 de humo (Playwright),
CI en GitHub Actions que corre `npm run check` y, contra un Supabase local en
Docker, la suite del esquema y las e2e; tipos generados de la base
conectados a los clientes (supabase-js 2.117, ssr 0.12). Comandos:
`npm run check`, `npm run build`, `npm run test:e2e`, `npm run dead-code`.
**Fase 2b ejecutada el 2026-10-09 (internacionalización, requisito del
2026-10-08):** `next-intl` sin prefijo de ruta (cookie `NEXT_LOCALE`), botón
estándar "Idioma / Language" en barra y pie, toda la web pública en español e
inglés por claves (`messages/*.json`, 419 por idioma al cerrar la fase y 529
desde la Fase 4), dinero y fechas por idioma, carta traducible desde el panel
(migración `20261009120000`, aplicada en producción el 2026-10-09 con
autorización del autor; tipos regenerados), errores por código,
`npm run i18n:check` en CI, 41 pruebas unitarias y 6 de humo. Diseño,
decisiones y estado en `docs/20`.

**Fase 4 ejecutada el 2026-10-09 (LOPDP, ética y transparencia):** política
de privacidad y términos en dos idiomas, consentimiento con casilla en
registro y checkout (versión y hora del servidor en la base), alergias como
dato de salud con autorización, Mi cuenta (rectificar, descargar mis datos,
eliminar cuenta), Panel → Datos personales (cola de comprobantes y política de
conservación de 90 días / 7 años), cédula y RUC por algoritmo, minimización
(teléfono y cédula opcionales, correo solo para factura), textos veraces y
cifras de la portada calculadas, hogar fuera de los indicadores del negocio y
`AI-USAGE.md`. Migraciones `20261009160000` y `20261009170000` validadas en CI
y aplicadas en producción el 2026-10-09; tipos regenerados. Detalle en
`docs/12` y D20.
Hallazgo nuevo de la fase (D21): el rol anónimo podía ejecutar todas las
funciones de la base por los privilegios por defecto de Supabase, incluida la
del límite de intentos; la migración `20261009170000` lo cierra.
**Siguiente: la hoja de ruta [`docs/21`](../21-hoja-de-ruta.md), aprobada el
2026-10-09.**

**Bloque 1, 2026-10-09 · publicado en producción** (commits `89ea375` y `9ec6c17`, CI en verde):
- **H01 · Puesta a punto:** CI con actions v7, CLI de Supabase fijada en
  2.120.0, `supabase/config.toml` versionado, mínimo privilegio, límites de
  tiempo, verificación de que los tipos están al día (`npm run types:gen`),
  auditoría de dependencias que falla cerrado, firma `.p12` bloqueada en git y
  en el escáner, `CHANGELOG.md`, matriz `docs/23` y documentos al día.
- **H02 · SEO:** `/sitemap.xml`, `/robots.txt`, metadata por página,
  `noindex` en lo privado, JSON-LD `Restaurant`, 404 en español, idioma
  determinista para Google (D22) y metadata siempre en el `<head>`. Informe de
  7 partes en [`docs/24-seo.md`](../24-seo.md). Falta que el dueño envíe el
  sitemap en Search Console (pasos en `docs/24` §7).
- **H03:** bolita de idioma (globo que abre la lista) en la web y el panel,
  botón claro/oscuro en el panel, listas desplegables legibles en modo oscuro,
  menú lateral y login del panel en español e inglés (DR4) y **aviso de
  términos y privacidad al entrar** con sugerencia del idioma del navegador.
- **RUC por formato (D23):** migración `20261009200000` aplicada en producción
  el 2026-10-09 tras la CI y el deploy; verificada con consultas de solo
  lectura. Tipos sin cambios (misma firma).
- **Prueba del dueño (P6):** enviar el sitemap; probar la bolita y el tema en
  la web y el panel, en el celular y en la PC; abrir una lista desplegable del
  panel en modo oscuro; aceptar el aviso de entrada.

**Bloque 2, 2026-10-09 · publicado en producción** (PR #1 a #4, CI en verde en cada uno):
- **H04 · Red de pruebas:** e2e del pedido de invitado completo y del pedido
  desde el panel, `lib/env.ts`, páginas de error, `lib/log.ts`, prueba T7,
  `Dialog` accesible, ESLint `max-lines` 300 con lista que solo se achica.
  Pendiente del dueño: cuentas de Sentry (DR8) y del correo (DR25).
- **H05 · Compras del hogar:** casilla «Esto es del hogar», `delete_purchase`
  devuelve el stock (D24), fecha en hora de Ecuador. Migración
  `20261009210000` aplicada con respaldo previo (0 compras, 42 ítems) y
  verificada; respaldo borrado.
- **H05b · Imágenes:** «Cargar imagen» en platos e ingredientes, bucket
  `menu-images`. Migración `20261009220000` aplicada y verificada.
- **H06 · Next 16.3.8:** `proxy.ts`, CSP en `lib/csp.ts`, sin avisos altos en
  producción (D25). Lighthouse de la portada 44 → 75.
- **Prueba del dueño (P6):** un pedido de invitado y uno desde el panel; una
  compra mixta (la parte de la casa con la casilla); borrar una compra de
  prueba y ver que el stock vuelve; cargar la foto de un plato y verla en la
  carta; recorrer el panel.

Orden propuesto: 1) seguridad explotable (Next.js con CVE, cabeceras, open
redirect, rate limiting, datos bancarios fuera del bundle); 2) compatibilidad
con el esquema nuevo y cableado de las RPC; 3) lint, pruebas y CI con entorno
de pruebas; 4) LOPDP y textos veraces; 5) clean code y arquitectura;
6) accesibilidad y rendimiento; 7) artefactos de tesis.

### Módulos nuevos (diseñados el 2026-10-08, sin código)

El proyecto pasa a plantearse como **plataforma replicable** para comercios de
comida. El diseño completo está en `docs/13` (visión y multi-tenant),
`docs/14` (3D y personalización), `docs/15` (geoanalítica), `docs/16`
(inteligencia de marketing y compras con IA), `docs/17` (finanzas avanzadas)
y `docs/18` (presentación para el tutor). Orden recomendado: endurecer el
núcleo (fases 1–4 de `docs/12`) → multi-tenant → finanzas → geoanalítica →
marketing → 3D.

**Luz verde del autor (2026-10-08) al módulo de inteligencia de marketing y
compras.** El diseño afinado está en `docs/16`: agente por API con adaptador
de proveedor, reparto sistema/IA/equipo, pipeline de seis pasos, costos y
seis fases (A conocimiento, B datos, C cerebro, D automatización y panel,
E fuentes oficiales, F evaluación). La **Fase A está hecha**: carpeta
`ai/` con skills, rúbrica, perfil de negocio, ejemplos y formato de
evaluación. Sigue la Fase B (migración con las tablas del módulo y SQL de
métricas); `docs/21` agenda B a E como H21–H24, con la F en paralelo desde
H23. Las consultas sueltas de marketing se calculan con código, sin IA
(decisión del 2026-10-09; H11 y H12).

Decisiones que el autor debe tomar antes de empezar a programar el resto:

| Decisión | Dónde se explica |
| --- | --- |
| Aprobar el orden y el alcance mínimo de tesis (núcleo + multi-tenant + finanzas + un módulo de inteligencia) | `docs/13`, `docs/18` §10 |
| Multi-tenant por `tenant_id` + RLS en una sola base (frente a copiar el proyecto por cliente) | `docs/13` |
| Fuentes de redes sociales: solo APIs oficiales + captura asistida; iniciar los trámites (app de Meta, clave de YouTube, acceso académico de TikTok) | `docs/16` |
| Proveedor de mapas/geocodificación y zonas (parroquias + H3) | `docs/15` |
| Ruta de producción de modelos 3D (hamburguesas paramétricas primero) | `docs/14` |
| Modelos de IA y presupuesto semanal por negocio (`claude-opus-5-5` / `claude-haiku-5-5`) | `docs/16` |

### Auditoría profunda nº 2 (2026-10-09) y bloque 2c

Sobre el commit `4bdc315`, siete auditores por dimensión y verificadores
independientes confirmaron **132 hallazgos** (0 críticos, 5 altos, 68 medios,
59 bajos; 1 descartado, 12 rebajados). Informe completo en
[`docs/26`](../26-auditoria-profunda-2.md). Los cinco altos: el script
`verificar-esquema.mjs` borra datos reales si corre fuera del Supabase local
(**no volver a correrlo contra producción ni un preview hasta H06b**);
`client_ip()` confía en el primer valor de `x-forwarded-for`; la suite no prueba
al cliente autenticado contra funciones internas; `track_orders` no tiene prueba
directa; los badges de pago son casi invisibles en el tema claro. Reparto: bloque
**2c** (H06b–H06e, ~7 sesiones, antes del bloque 3) y la tabla de fases en
`docs/21`; nueve reglas nuevas en `docs/00` v1.6 (C11, C12, S11, D10, B12, B13,
T8, T9, F2), todas 🟡 hasta tener verificación automática. Decisiones del dueño:
DR38–DR42.

**H06b (2026-10-10, rama `fase/h06b-auditoria2-a`, en PR):** migración
`20261010090000` (`client_ip` por cabecera del proxy, tope global, `client_ref`
idempotente, validaciones espejo, `consent_outdated`, `paid_at` por trigger,
abandonados DR39, `track_orders_v2`, `discard_receipt` solo existentes,
`set_recipe` sin repetidos), `scripts/verificar-esquema.mjs` seguro (B13) con
las pruebas nuevas, `lib/services/orders.ts`, `client_ref` en checkout y panel.
Aplicada y verificada en el Supabase local (`db reset`); **pendiente de aplicar
en producción con permiso del dueño y respaldo de `orders`** (regla 4) y de
confirmar con `request_ip_headers()` qué cabecera llega (DR41). Las
decisiones DR39 y DR42 se tomaron con la recomendación de `docs/21`.

**H06c (2026-10-10, rama `fase/h06c-auditoria2-b`, encima de H06b):** la CI
prueba lo que la documentación decía. `scripts/verificar-esquema.mjs` gana la
matriz rol × función (§4b: cada función de `public` con anon, cliente y
admin), `discard_receipt` completo (§3, §4), el límite 10/h por teléfono
(§5b), la retención con facturas de 100 días y 8 años, `invalid_input` e
idempotencia (§7b), los derechos LOPDP columna por columna (§8) y el registro
real con metadatos (§8b, solo local). `scripts/funciones-publicas.json` es la
lista blanca de quién ejecuta qué (regla S12); `scripts/verificar-privilegios.mjs`
la compara con el catálogo en la CI y `tests/unit/funciones-publicas.test.ts`
con las migraciones y la matriz. Al escribirla aparecieron siete helpers puros
todavía ejecutables por anon: migración `20261010150000` (solo privilegios,
sin datos). También: saneado del carrito con `localStorage` simulado, HSTS y
`Permissions-Policy` en la e2e, registro desde el formulario y barrera del
panel para un cliente (`cuenta.spec.ts`), `knip` en `npm run check` y en la
CI, `test-results/` fuera de git. **Hallazgo de la prueba §8b:** teléfono y cédula
seguían en los metadatos de Auth (GoTrue reescribe `raw_user_meta_data` al confirmar
el correo y pisaba la limpieza de `handle_new_user`); migración `20261010160000`
(trigger BEFORE en `auth.users` + `handle_new_user` lee de la transacción + limpieza
de cuentas previas). Producción: las migraciones `20261010090000` (H06b) y
`20261010160000` van antes del deploy; la de privilegios `20261010150000`, después
(regla 4). **Plan de vuelta, escrito antes de aplicar:** `create_order` y
`handle_new_user` vuelven a su versión de `20261009160000`; `drop trigger
trg_orders_payment_timestamps` y `on_auth_user_strip_metadata`; `grant execute …
to anon, authenticated` en los helpers; `client_ref`, el CHECK `not valid` y
`track_orders_v2` pueden quedarse (no estorban).

**En producción (2026-10-10, con el permiso del dueño «apruebo todo»):** respaldo
cifrado de `orders`, `order_items` y `order_events` fuera del repo (0 pedidos y 180
eventos en ese momento) → migraciones `20261010090000` y `20261010160000` aplicadas
antes del deploy → PR #5 y PR #6 fusionados en `main` (`21d7dc5`) y desplegados →
migración de privilegios `20261010150000` después → una llamada a `request_ip_headers()`
con la sesión del admin (DR41): **llega `cf-connecting-ip`** (Cloudflare delante de
Supabase) y coincide con el único valor de `x-forwarded-for`; `x-real-ip` no llega;
`client_ip()` resolvió la IP real. Comprobado después: `track_orders_v2` responde
`{ok:true, orders:[]}` a anon y `try_int` ya responde 401. Respaldo borrado al terminar.

**H06d (2026-10-10, en producción desde `c020582`):** rutas, errores y pantallas.
`lib/validation.ts` gana `parseUuid`, `parseDateKey`, `parseDateRange` y
`parseOrderType`; `/pedido/<no-uuid>` responde la 404 de la casa y `/admin/<ruta rara>`
la 404 del panel con su menú (DR38, catch-all `[...rest]`); el seguimiento deja de
consultar ante «no existe» o fallo y ofrece reintentar; `lib/query-result.ts` +
`LoadErrorAlert` ponen el aviso de «fallo ≠ vacío» en el panel y en «Mis pedidos»;
`loadMenuResult` marca la carta de respaldo como degradada y el flujo no deja pedir con
ids `local-…` (el carrito tampoco los guarda); el enlace de recuperación vencido ofrece
pedir otro; `PanelErrorView` reemplaza la pantalla de Finanzas que mostraba
`error.message`; regla ESLint `no-console` y `logError` en finanzas y registro;
validaciones puras de los formularios del panel (`lib/admin-forms-pure.ts`); comprobante
por tipo MIME (`lib/receipts-pure.ts`); precios de la portada desde la carta; fecha de
gastos en hora de Ecuador; aviso de bienvenida arriba en el celular; el escáner i18n
revisa las pantallas del panel ya traducidas; tokens de estado `--ojo-ok/warn/danger/info`
y cero clases fijas de color en `app/` y `components/` (`theme-contrast.test.ts`; el
`--ojo-ember` del tema oscuro se aclaró a `#e06b4c` para llegar a 4,5:1). Sin migraciones.

**H06e (2026-10-10, en producción desde `c020582`):** documentación veraz. Los 24
hallazgos `docs-vs-codigo` de `docs/26` corregidos: `AGENTS.md` idéntico a
`CLAUDE.md` con prueba unitaria; `docs/00` (C1–C4, C6, B8, S7, S9, capa de servicios,
«sin backend» reconoce la acción de servidor del idioma); `docs/01`; `docs/02` y `docs/03`
(los cinco eventos de `order_events`, el nombre en `note` hasta H11, efectivo en domicilio
como preferencia de la web); `docs/06` y `supabase/README.md` alineados con DR21 (Confirm
email se queda); `docs/08` (sin `.env.example`, `lib/env.ts` como contrato, migraciones sin
duplicar, `npm run check` completo); esta cabecera y la deuda técnica; `docs/20`; `docs/23`
(N3, N6, R1); `docs/README.md`; `README.md` raíz; `CHANGELOG` con H01–H06 bajo su fecha y
hash; `next.config.ts`. Con esto el **bloque 2c queda cerrado en código**; T9 pasa a ✅.

### Bloque 3 · Configuración (H07, 2026-10-10, rama `fase/h07-configuracion`)

Configuración en el panel con Negocio, Pagos y Datos y retención; los datos
del negocio salen de la base (`business_profile`, `business_hours`, `tenants`
con `current_tenant_id()`, DR12) por `get_public_business_profile()` y se
escriben solo por `update_business_profile()`; `update_payment_settings()`
(DR11) y `validate_app_setting` dentro de `set_app_setting`; los plazos de
conservación viven en `app_settings` y `anonymize_old_orders` los lee sin
argumentos. La web (pie de página, páginas legales, JSON-LD, Hero, metadata)
lee `getBusiness()` con caché etiquetada y respaldo en `lib/legal.ts`; el
panel la refresca con `revalidateBusiness()`. Migración `20261010190000`
aplicada en producción el 2026-10-10 (`main` `c020582`, expand antes del
deploy). Queda para H14 la política v1.1 (revisión LOPDP) y el SMTP propio;
para H31b, retirar `BUSINESS`. **El dueño todavía tiene que cargar** la razón
social, el RUC, el correo de privacidad y el año de apertura en Configuración
→ Negocio, y la cuenta bancaria en Configuración → Pagos.

### Bloque 3 · Conservación programada (H08, 2026-10-10, rama `fase/h08-conservacion-programada`)

`pg_cron` corre `run_scheduled_retention('cron')` el día 1 de cada mes (03:00 de
Ecuador); la lógica de conservación vive solo ahí (sin `is_admin()`, revocada a
todos) y `anonymize_old_orders` delega con origen `manual`; cada corrida queda
en `retention_runs`, que Configuración → Datos muestra por
`get_retention_status()`. La CI corre el job como `postgres` y la suite lo
comprueba. Migración `20261010200000` aplicada en producción el 2026-10-10 con
respaldo previo de pedidos (regla 4); el job `retention-monthly` está activo
(día 1 de cada mes, 03:00 de Ecuador). DR13 decidido: pg_cron.

### Bloque 3 · MFA del admin (H09, 2026-10-10, rama `fase/h09-mfa-admin`)

Registro de la app autenticadora en Configuración → Seguridad, pantalla del
código en el panel cuando la sesión entró solo con contraseña, e `is_admin()`
que exige `aal2` detrás del interruptor `admin_mfa_required` (nace apagado).
Recuperación escrita en `docs/08`. Migración `20261010210000` probada en el
Supabase local con sesiones `aal1`/`aal2` firmadas y **aplicada en producción
el 2026-10-10** (expand, sin respaldo porque no toca pedidos; PR #11 fusionado
por fast-forward, `main` `d6adc8a`); TOTP confirmado habilitado en el
proyecto. La exigencia nace apagada. **El dueño tiene que** instalar Google o
Microsoft Authenticator, registrar la app en Configuración → Seguridad y
encender «Exigir el código».

### Bloque 3 · Traducción automática (H10, 2026-10-10, rama `fase/h10-traduccion`)

Siete idiomas (`es`, `en`, `fr`, `it`, `de`, `pt`, `zh`) con modelos Opus-MT
abiertos que corren en el navegador del admin (Web Worker, CSP propia del
panel, runtime ONNX servido desde `/ort/`) o en scripts de Node
(`i18n:add`, `i18n:sync`, `i18n:carta`). Marcadores protegidos, oraciones,
todo lo automático anotado en `messages/pendientes/` y aviso en las páginas
legales. Sin migración. **En producción el 2026-10-10** (PR #12 por
fast-forward, `main` `681e7e0`, deploy de Vercel correcto). **Japonés fuera** hasta que exista un modelo abierto
usable (se probaron cuatro). **Arreglos en producción el 2026-10-10** (PR #16,
`main` `7ca03ed`, y PR #17, `main` `66e8787`, por fast-forward, sin migración):
«Traducir lo pendiente» no hacía nada en producción por cuatro causas
(worker módulo frente al `importScripts` de Turbopack, el script del worker
recibía la CSP pública, faltaba la variante `asyncify` del runtime ONNX y en
Vercel ese script vive en `/_next/static/immutable/chunks/`, no en
`chunks/`); las cuatro cubiertas por la e2e `idiomas.spec.ts` y el botón
verificado con un navegador real contra producción tras el deploy.
Además, nada queda en español en `messages/pendientes/` (textos cortos
reintentados como oración, plurales ICU y etiquetas traducidos a mano) y
`rutas-panel.spec.ts` abre toda página del panel y de la web. Los 60 platos activos tienen nombre en los seis idiomas (los scripts `i18n:carta` en en, fr, it, de y pt; el botón en producción para zh; «Papas salteadas» en chino a mano).
Los textos de la web en los cinco idiomas nuevos siguen marcados `auto`
para revisar (`npm run i18n:check` dice cuántos). Detalle en `docs/20`.

### Bloque 4 · Pedidos del admin sin cliente (H11a, 2026-10-10, rama `fase/h11a-pedidos-del-admin`)

Primer PR de H11: `orders.created_by` (solo pedidos del panel), `create_order`
deja `customer_id` nulo cuando lo llama el admin, `log_order_delete` deja de
guardar el nombre del cliente, el historial se corrige de forma idempotente
desde el actor del evento `creado` y los conteos de Datos personales dejan
de contar los pedidos del panel como «invitados». Migración `20261010230000`
aplicada en producción el 2026-10-10 con respaldo cifrado previo de pedidos
(regla 4; borrado al terminar), PR #14 por fast-forward (`main` `1ac558a`). Lo
demás de H11 (`/admin/marketing`, RPC `mkt_*`) sigue pendiente.

### Bloque 4 · Marketing I (H11b, 2026-10-10, rama `fase/h11b-marketing`)

`/admin/marketing` (Resumen, Platos, Días y horas) sobre cinco RPC `mkt_*`
que calculan en Postgres, solo para el admin, qué se vende, qué día y a qué
hora; filtros en la URL; CSV; sugerencia de preparación con ventana y
percentil en Configuración → Operación. Migración `20261011000000`
aplicada en producción el 2026-10-10 (expand: solo funciones y dos claves de
configuración; PR #15 por fast-forward, `main` `b2fea47`, deploy correcto).

### Bloque 4 · Datos de demostración (R37, 2026-10-11, rama `fase/r37-datos-demo`)

`npm run demo:sembrar` / `npm run demo:borrar` (`scripts/sembrar-demo.mjs`,
lógica pura en `lib/demo/`): unos cuatro meses de pedidos verosímiles del
local y de la web con el horario real del negocio, compras semanales de
insumos, gastos fijos y recetas para los platos sin receta, todo por las
mismas RPC que usan el panel y la web, con sesión del admin y RLS, y con
marcas para borrarlo. Probado primero en el Supabase local (siembra, cifras
y borrado completo). **Sembrado en producción el 2026-10-11** con el permiso del dueño (`--allow-remote`): 1.814 pedidos del 15 de junio al 10 de octubre (573 web, 1.241 local, 53 cancelados, 3 reservas abiertas), 7.491 líneas, 662 compras, 10 gastos y 43 recetas, sin un solo rechazo de la base, en menos de cuatro minutos; ingresos ≈ $44.300 y compras ≈ $14.500 (33 %), ticket ≈ $25. El dueño pidió los datos
«como si fueran reales» para ver cálculos y pantallas con volumen; el
sistema todavía no se entrega, así que no se mezclan con nada real. Detalle
en `supabase/README.md` («Datos de demostración»).

### Bloque 4 · Explorador de consultas sin IA (H12, 2026-10-11, rama `fase/h12-explorador`)

Marketing → Explorador: el dueño marca dimensiones (día, semana, mes, día
de la semana, hora, plato, categoría, tipo de pedido, canal) y métricas
(pedidos, unidades, ingreso, ticket promedio), con los mismos filtros de las
otras pestañas; `mkt_explore` arma la consulta en Postgres con una lista
blanca (nunca SQL del usuario; «persona», «sector», facturación o una
inyección devuelven `invalid_input`); tabla, gráfico y CSV; consultas
guardadas con nombre (`mkt_saved_queries`, solo admin, insertadas por
`mkt_save_query`). Migración `20261011020000` (expand: tabla y funciones,
sin tocar filas) **aplicada en producción el 2026-10-11** antes del deploy; PR #19 por fast-forward (`main` `24ac571`); el explorador se verificó en producción con un navegador real (seis consultas sobre los datos de demostración, truncado a 500 filas, guardar y borrar). Verificado con el build local contra los datos
de demostración y con `verify:schema` §9 (coincide con las RPC de H11).
Pruebas: unitarias, `verify:schema` §9 con pedidos sembrados y e2e. Detalle
en `docs/21` (H11). **El dueño tiene que** mirar Marketing con sus pedidos
reales y decir si los patrones tienen sentido (prueba P6 del bloque 4).

### Bloque 5 · Flujo de pedido público en piezas (H13a, 2026-10-11, rama `fase/h13a-flujo-pedido`)

Tres commits, uno por componente, en el PR #20 (`main` `be4fbf5`):
`OrderFlow.tsx` (992 → 170 líneas), `CheckoutSheet.tsx` (824 → 210) e
`ItemPicker.tsx` (334 → 127), partidos en `components/public/{order,checkout,
picker}/`; hooks `useOrderDetails`, `useCheckoutForm`, `useReceiptUpload`,
`useOrderSubmit` y `use-picker`; todas las llamadas a Supabase del flujo en
`lib/services/orders.ts`; reglas puras con prueba en `lib/order-flow-pure.ts`
y `lib/order-payload-pure.ts`. Sin `eslint-disable`; los tres archivos fuera
de la lista de excepciones; tope de avisos de ESLint de 17 a 14. El cliente
no ve ningún cambio: las e2e de invitado y de admin pasaron antes y después
en el Supabase local, y tras el deploy se hizo un pedido real de invitado en
producción (mesa 3, efectivo) que llegó al seguimiento y se borró.

### Bloque 5 · Pedido del panel con los mismos hooks (H13b, 2026-10-11, rama `fase/h13b-pedido-panel`)

`NewOrderModal.tsx` (636 → 127 líneas) reutiliza las piezas de H13a:
`useOrderDetails` (con opciones del panel: nace en efectivo y el efectivo
vale para cualquier tipo), las tarjetas de mesa, reserva y domicilio de la
web, `pickerCartLine` (el recargo del combo sale de la base; antes era un
2 fijo) y `create_order` por `lib/services/orders.ts`. Lo propio del local
vive en `useAdminOrder` y en `components/admin/order/`. Sin llamadas
directas a Supabase; fuera de la lista de excepciones; tope de avisos de
ESLint a 13. **En producción el 2026-10-11** (PR #21 por fast-forward,
`main` `875a249`, sin migración): tras el deploy se hizo un pedido real
desde la web y otra orden desde el panel, los dos llegaron y se borraron.

### Bloque 5 · Lote: interruptores y comprobantes privados (H14, parte técnica, 2026-10-11, rama `fase/h14-lote`)

**En producción el 2026-10-11** (PR #22 por fast-forward, `main` `759c6f1`; la migración se aplicó después del deploy porque cierra el bucket): los cinco interruptores apagados, el bucket privado (no había comprobantes guardados, ningún enlace se rompió) y Configuración → Módulos abierta con un navegador real.
Hecho: `module_switches` + `set_module_switch` / `get_module_switches` /
`is_module_enabled` (migración `20261011040000`), Configuración → Módulos,
bucket `payment-receipts` privado con URL firmada en el panel (D17
cerrada), borrador de la EIPD (`docs/31`) y de la política v2 (`docs/32`).
**Pendiente del dueño:** responder DR16, DR19, DR20 y DR23 (ya tienen
propuesta en `docs/21` §6), contratar la revisión LOPDP de la v2, aprobar
la EIPD y los textos, y decidir cómo se archiva el formulario firmado. La
v2 **no** se publica hasta H18. El modelo de consentimiento por finalidad
queda diseñado en `docs/31` y `docs/32`; la tabla nace en H16.

### Bloque 5 · Ubicación de entrega en la base (H15a, 2026-10-11, rama `fase/h15a-ubicacion`)

**En producción el 2026-10-11** (PR #23 por fast-forward, `main` `238e74b`): respaldo cifrado de
los pedidos antes, las dos migraciones aplicadas antes del deploy (son de expansión), PostGIS 3.3.7 en
el esquema `extensions`, las 65 parroquias cargadas, RLS en las dos tablas, el job
`delivery-coords-daily` programado e Iñaquito encontrada por coordenadas; `module_mapa` sigue apagado.
Un pedido real desde la web y otro desde el panel se crearon y se borraron.

PostGIS, `delivery_zones` con las 65 parroquias del DMQ (OpenStreetMap,
ODbL; DR18 con la recomendación), `order_delivery`, `delivery_location_info`
(interna) y `delivery_zone_for` (pública, detrás de `module_mapa`),
`create_order` con ubicación opcional que se valida antes de escribir y el
borrado de coordenadas a los 90 días (job diario y trigger al anonimizar).
Migraciones `20261011060000` y `20261011060100`. Todo detrás de
`module_mapa`, que sigue **apagado**: el mapa del checkout llega en H15b.
**Supuestos que el dueño puede cambiar:** cobertura = todo el DMQ (las 65
parroquias activas); sin radio máximo; la distancia se calcula solo cuando
cargue el pin del local en Configuración → Negocio.

### Bloque 5 · Mapa en el checkout y en el panel (H15b, 2026-10-11, rama `fase/h15b-mapa`)

**En producción el 2026-10-11** (PR #24 por fast-forward, `main` `dd0682a`, sin migración):
`module_mapa` sigue apagado y, así, `/pedido` no muestra el mapa ni descarga MapLibre; la CSP
servida ya incluye OpenFreeMap. Un pedido real desde la web y otro desde el panel se crearon y se borraron.

`DeliveryMapPicker` (MapLibre 6.11.2 + OpenFreeMap, DR17) en la tarjeta de
domicilio de la web y del panel: pin que se arrastra o se pone con un toque,
«Usar mi ubicación» (el GPS solo con un clic), la zona la dice la base
(`delivery_zone_for`) y la ubicación viaja a `create_order`. Se carga en
diferido y sin SSR (MapLibre, 1 MB, no está en el HTML inicial de
`/pedido`); si el navegador no tiene WebGL, el GPS funciona sin dibujar el
mapa. Solo aparece con `module_mapa` encendido, que se consulta desde el
navegador al montar. CSP: OpenFreeMap en `img-src` y `connect-src` y
`worker-src 'self' blob:`, en la política pública y en la del panel.
**Para encenderlo hace falta el dueño:** publicar la política v1.1
(borrador en `docs/33`, tras la revisión LOPDP), probar con el GPS de su
celular y encender `module_mapa` en Configuración → Módulos.

### Bloque 5 · Clientes frecuentes: registro y consentimiento (H16, 2026-10-11, rama `fase/h16-clientes`)

**En producción el 2026-10-11** (PR #25 por fast-forward, `main` `6ba1ca3`): respaldo cifrado
de los pedidos antes; la migración se aplicó antes del deploy (expansión). En producción: la clave
`loyalty_hmac_key` existe en Vault y el HMAC responde, el job `loyalty-unlink-daily` está programado,
RLS y permisos como en la lista blanca, `module_clientes` apagado. Pedidos reales desde la web y
el panel creados y borrados; Marketing → Clientes avisa que el programa está apagado y
Configuración → Marketing carga 24 meses, k = 3 y la versión 2026-10-11.

Migración `20261011080000`: `customer_consents` (solo se agregan filas; un
trigger deja fijar `withdrawn_at` una sola vez y desde la RPC de retiro),
`loyalty_members` (la cédula del programa como HMAC con la clave en Vault y
los últimos 3 dígitos), `orders.loyalty_member_id` y el plazo de 24 meses
(job `loyalty-unlink-daily` y `anonymize_old_orders`, DR23). En la web, dos
casillas opcionales sin marcar en el registro, en Mi cuenta y en el checkout
con sesión; cada una se da y se retira por separado. En el panel, Marketing →
Clientes registra en el local con el formulario firmado, busca por cédula y
retira; la orden del panel vincula al miembro por su cédula. Configuración →
Marketing: versión del consentimiento, ventana y umbral k. El registro se
partió (`lib/auth/`) y salió de las excepciones de 300 líneas. Pruebas:
§8d de la suite (16 comprobaciones), el guardián como postgres en la CI,
`clientes-frecuentes.test.ts` y la e2e `clientes.spec.ts`. **Se despliega con
`module_clientes` apagado;** se enciende en H18, con la política v2
publicada. DR40 (cifrar `profiles.cedula` y `orders.billing_id`) queda como
riesgo aceptado provisional en `docs/00` hasta que responda el dueño.

### Bloque 5 · Envíos asistidos (H17, 2026-10-11, rama `fase/h17-envios`)

**En producción el 2026-10-11** (PR #26 por fast-forward, `main` `0f4387d`): respaldo cifrado de
los pedidos antes; la migración se aplicó antes del deploy (expansión). En producción: RLS de
`delivery_drivers`, columnas del despacho, el job `delivery-drivers-daily`, los triggers y los
permisos como en la lista blanca; `module_envios` apagado (Configuración → Envíos lo avisa y no
ofrece agregar motorizados; las tarjetas de Órdenes no muestran el panel de envío). Pedidos reales
desde la web y el panel creados y borrados.

Migración `20261011100000`: `delivery_drivers` (alias y teléfono con su
permiso, DR20), columnas del despacho en `order_delivery`, `dispatch_order`
(motorizado, costo y «En camino» en un paso, con el pedido bloqueado),
`mark_driver_paid`, `delivery_costs` para Finanzas, el job
`delivery-drivers-daily` (borra a los desactivados pasado
`driver_retention_days`, 30 días provisionales) y la plantilla del WhatsApp.
En el panel: la tarjeta del pedido se partió (cabecera, detalle, acciones y
`lib/services/order-admin.ts`; `OrderCard.tsx` salió de las excepciones de
300 líneas) y suma el panel de envío con Google Maps, Waze, el WhatsApp ya
escrito (sin cédula, alergias ni factura) y el pago al motorizado;
Configuración → Envíos (motorizados, mensaje y plazo); la tarjeta «Envíos del
mes» en Finanzas, aparte de la utilidad. `whatsappHref` pasó a
`lib/whatsapp.ts` (y agrega el 593 a los celulares locales). Pruebas: §8e de
la suite (8 comprobaciones), el plazo con fechas simuladas en la CI,
`envios.test.ts` y la e2e `envios.spec.ts`; `rutas-panel.spec.ts` suma las
pantallas de H12, H14, H16 y H17. **Se despliega con `module_envios`
apagado;** se enciende cuando el dueño publique la v1.1 (`docs/33`), cargue
sus motorizados y lo pruebe. **Pendiente del dueño:** DR22 (si la tarifa de
envío entra al total; hasta entonces no hay tarifas por sector ni cambia
`create_order`) y el plazo definitivo de DR20.

### Bloque 7 · IA-B, datos y números (H21, 2026-10-11, rama `fase/h21-ia-datos`)

**En producción el 2026-10-11** (PR #27 por fast-forward, `main` `b6b0300`): la migración se aplicó
antes del deploy (tablas nuevas y funciones de lectura; no toca pedidos, así que no hizo falta
respaldo). En producción: RLS en las ocho tablas, anon sin privilegios, permisos como en la lista
blanca; Marketing → Compras calcula la cobertura de los 42 ingredientes con los pedidos de
demostración y Marketing → Competencia espera las cuentas del dueño.

H18 a H20 esperan la revisión LOPDP de la v2, así que se adelantó H21, que solo
depende de H07 y H11. Migración `20261011120000`: las tablas de `docs/16`
§10 con RLS de admin y `tenant_id` (el «perfil del negocio» se llama
`marketing_profile`, para no confundirlo con `business_profile`); la captura
asistida en Marketing → Competencia (cuentas vigiladas y propias, formulario
con las listas cerradas de la skill y etiquetas sugeridas por reglas, DR24,
sin IA); el tablero con engagement y outliers (media + 2σ de la cuenta en 8
semanas) calculados en SQL al leer; y Marketing → Compras con la demanda, la
cobertura, la compra sugerida, la tendencia y la confianza por ingrediente,
calculadas con lo que cada pedido descontó de verdad. Configuración →
Marketing suma el tope semanal de la IA (un solo lugar, docs/16) y el plazo de
reposición y el margen. Pruebas: los cálculos exactos con datos de ejemplo en
la CI (`scripts/sql/verificar-ia-datos.sql`), §8f de la suite,
`ia-datos.test.ts` (listas iguales en skill, migración y panel) y la e2e
`competencia.spec.ts`. **Aporta el dueño:** la lista de competidores y de sus
cuentas propias, revisar `ai/business-profile.md` y cargar las recetas (sin
ellas la cobertura no sirve).

### Bloque 7 · IA-C, el lote semanal (H22, 2026-10-11, rama `fase/h22-ia-lote`)

**En `main` y producción el 2026-10-11** (PR #28 por fast-forward, `main` `ba924a0`): la migración
(tres RPC de admin que la web no llama) se aplicó antes del deploy; el panel y la web siguen igual.
El lote no corre en producción: es un script local y espera la clave del dueño.

`lib/ai/`: adaptador de proveedor (SDK oficial `@anthropic-ai/sdk` 0.127.0,
fijado) y uno simulado; topes semanal (`ai_weekly_budget_usd`) y por llamada
(0,5 USD) mirados antes de cada llamada con el peor caso; precios de
`docs/16` §11; esquemas y validación del formato `WeeklyBrief` de la skill
(B7); la evidencia comprobada en código contra el tablero (B1) antes de pagar
el crítico; crítico con la rúbrica y una sola ronda de reescritura; guiones de
las aprobadas; el porqué de las compras con una plantilla (DR24). Al proveedor
solo van agregados y publicaciones públicas: el texto se limpia (correos y
números largos) y una revisión de claves y valores bloquea el envío si algo
parece personal. Migración `20261011140000`: `ai_log_run`, `ai_save_week` y
`ai_save_script` (admin). Scripts `npm run ai:week` (con `--simulado`, sin red
ni costo; no corre contra producción sin `--allow-remote`) y `npm run
ai:eval` con tres casos sintéticos en `ai/eval/cases/`. Pruebas:
`ia-lote.test.ts` (14), §8g de la suite. **Pendiente del dueño:** la clave de
la API con un límite de gasto en la consola; con ella, la corrida real y la
rúbrica sobre las tres semanas de ejemplo (lo que falta para cerrar H22).

### Bloque 7 · IA-D, panel de contenido (H23a, 2026-10-11, rama `fase/h23a-panel-contenido`)

**En producción el 2026-10-11** (PR #29 por fast-forward, `main` `f05f9ac`): la migración se aplicó
antes del deploy; Marketing → Contenido abre con un navegador real y, sin lote todavía, muestra el
aviso de vacío.

Marketing → Contenido: el resumen de la semana con su estado y el costo de la
IA frente al tope, las propuestas ordenadas por puntaje (recomendada desde
7/10, opcional desde 5/10) con su evidencia enlazada a la publicación pública,
aprobar, descartar con motivo o marcar publicada (`ai_decide_proposal`), los
guiones de lo aprobado, las compras sugeridas con su porqué y la marca de
comprada o descartada (`ai_mark_purchase`), y el historial de 8 semanas con
decisiones y costo. Todo se lee de SQL (`lib/content.ts`). Migración
`20261011160000`. Pruebas: §8h, `contenido.test.ts` y la e2e
`contenido.spec.ts` con una semana sembrada; `rutas-panel.spec.ts` suma la
pantalla. **H23b (2026-10-13) lo completó:** el cron semanal (Edge Function
`ai-weekly` + pg_cron), el aviso por correo (DR25), los guiones al aprobar y
«pedir variante» con cupo; falta solo la clave de la IA, que carga el dueño.

### Bloque 10 · Finanzas en piezas, primera pieza (H31a, 2026-10-11, rama `fase/h31a-finanzas`)

**En producción el 2026-10-11** (PR #30 por fast-forward, `main` `d75f718`, sin migración): las
cifras visibles de las seis páginas de Finanzas y del inicio del panel (245 en total) se leyeron con un
navegador antes y después del deploy y son **idénticas**.

Con los bloques 6, 8 y 9 esperando decisiones del dueño (LOPDP v2, DR26, DR27
y DR29) y H23b esperando la clave de la IA, se empezó H31a por su primer paso:
pruebas de caracterización de `lib/finance.ts` con una base simulada y el
«hoy» fijo (`finanzas-lib.test.ts`), y después el archivo partido en
`lib/finance-periods-pure.ts` y `lib/finance-totals-pure.ts`
(`finanzas-periodos.test.ts` suma los bordes de mes y de año). La comparación
de períodos, que estaba copiada tres veces, quedó en una sola función.
`lib/finance.ts` bajó de 621 a 217 líneas y salió de las excepciones; las
pruebas de caracterización pasan igual antes y después. Sin migración ni
cambio visible. **Segunda pieza, en producción el 2026-10-11** (PR #31, `main` `ea46e72`; el texto completo de las cinco páginas de Finanzas y del inicio del panel, leído con un navegador antes y después del deploy, es idéntico): la página de
Finanzas (651 líneas) quedó en 70, con las cuentas en
`lib/finance-summary-pure.ts` (probadas en `finanzas-resumen.test.ts`) y los
bloques en `components/admin/finance/summary/`, con sus textos en
`admin.finance.summary` en los siete idiomas. De paso: el mes de la meta sale
del calendario de Ecuador (antes, de la zona del servidor: la última noche de
cada mes contaba los días del mes siguiente), se quitó una variable muerta y
los umbrales tienen nombre. **Piezas 3 y 4, los dos modales, en producción el 2026-10-11** (PR #32 por fast-forward, `main` `64f74e6`,
migración `20261011180000` aplicada antes del deploy; anon recibe 401 en las dos RPC). Se abrieron los 26
modales de producción con un navegador antes y después: los de un día y los rangos cortos dan las mismas
cifras; los de 90 días, un año y el año calendario, que antes cortaban en 500 filas (90 días mostraba una
pérdida de $4.710,72 y un año, gastos de menos), ahora cuentan 1 336 y 1 762 pedidos y cada cifra es igual a
la de la tarjeta que abre el modal. Detalle técnico: `RangeBreakdownModal` (476 líneas) y `DayDetailModal` (452) dejan de leer filas con
`select("*")` en el navegador y piden `finance_range_breakdown` y `finance_day_detail`, solo para el admin
y con la misma definición que `daily_points`. Se corrige así un error real: el desglose de un rango cortaba
en 500 pedidos y en 90 días o un año mostraba ingresos de menos. Ahora usan la ventana accesible
(`components/ui/Dialog`, regla F2), las cuentas viven en `lib/finance-modal-pure.ts`
(`finanzas-modales.test.ts`), la lectura en `lib/services/finance.ts` y los textos en
`admin.finance.modal` en los siete idiomas; los dos archivos salen de las excepciones de 300 líneas. El día
ya no recibe teléfono, dirección, factura ni alergias. Pruebas: §8i de `verify:schema` (el rango de 400
días cuadra con `daily_points`; anon y el cliente reciben rechazo) y la e2e `finanzas-modales.spec.ts`
(1001 pedidos sembrados en febrero de 2025: el modal los cuenta todos). Con los datos de demostración en
local, cada cifra del modal es igual a la de la tarjeta que lo abre (26 modales revisados). De paso, §8h
filtra sus propuestas por la etiqueta de la corrida para poder repetir la suite en local.

### Bloque 10 · Resto del panel en piezas (H31b, 2026-10-11)

**Primera pieza, Inventario, en producción el 2026-10-11** (PR #33 por fast-forward, `main` `fb2b3c9`, sin
migración). El texto de Inventario y de «Objetivos y recetas» en producción, leído con un navegador antes y
después del deploy, es idéntico salvo «100 %», «70 %» y «30 %», que ahora llevan el espacio de la norma. En la
CI, la primera corrida de las e2e falló porque la portada no terminó de cargar en 30 s en las pruebas que la
abren (ninguna toca Inventario); la misma corrida, relanzada sin cambios, pasó entera. Antes de tocar nada se
escribió la e2e `inventario.spec.ts` (alta de un insumo, cantidad a 0 y a 2, alerta manual, receta y
objetivo de un plato con su «stock necesario», baja desde la pantalla; la receta del plato se restaura) y
pasó con el código viejo. Después: `ProductionPanel` (485 líneas) e `InventoryRow` (335) quedan partidos en
`components/admin/inventory/` (el panel de producción sobre `components/ui/Dialog`), la regla de niveles de
stock deja de estar copiada en la página y en cada tarjeta (`stockLevel` de `lib/inventory-pure.ts`, con
`inventario.test.ts`), la pantalla ya no llama a Supabase (`lib/inventory.ts` para leer, solo las columnas
que usa; `lib/services/inventory.ts` para escribir), el alta y la alerta manual validan la cantidad y los
textos pasan a `admin.inventory` en los siete idiomas. La misma e2e pasa igual después. Medido al empezar
H31b: unas 90 llamadas `.from(`/`.rpc(` en unos 48 archivos de `components/` y `app/`; siguen por piezas.

**Segunda pieza, la carta, en producción el 2026-10-11** (PR #34, `main` `30dcf1b`, sin migración; el texto de
`/menu`, la portada y Menú del panel en producción es idéntico antes y después del deploy):
`lib/menu-catalog.ts` (412 líneas) queda en 55 con las categorías; la carta de respaldo pasa a
`lib/menu-fallback.ts` y sus 59 platos a `lib/menu-fallback.json`. Antes de moverla se volcó la carta vieja
y una prueba de una sola vez confirmó que la nueva es idéntica plato por plato; la prueba permanente
`menu-respaldo.test.ts` exige que coincida con el seed (nombre, categoría, precio y orden), ids `local-`
únicos, alcohol por categoría y la agrupación en orden. Quedan dos excepciones de 300 líneas:
`OrderTracker` (H31b) y `MenuItemForm` (H28).

**Tercera pieza, el seguimiento, en producción el 2026-10-11** (PR #35, `main` `7210e15`, sin migración ni
cambio visible; en producción se hizo un pedido de invitado desde la web, el seguimiento lo mostró sin errores
de página y se borró). Primero
la e2e `seguimiento.spec.ts` (confirmación grande y línea de tiempo de un domicilio, aviso cuando la cocina
lo pasa a preparación, cancelación y un enlace que no existe), pasada con el código viejo. Después
`OrderTracker` (441 líneas) queda en 34: la consulta cada 10 s y los avisos en `useTrackedOrder`
(`lib/use-tracked-order.ts`), los pasos en `lib/tracking-steps-pure.ts` (`seguimiento-pasos.test.ts`) y los
bloques en `components/public/tracking/`. De paso desaparecen sus tres avisos de ESLint (una ref escrita al
pintar y dos `setState` dentro de efectos): el proyecto baja de 13 a 10. La misma e2e pasa igual. Solo queda
`MenuItemForm` en las excepciones, para H28.

**Cuarta pieza, Configuración, en producción el 2026-10-11** (PR #36, `main` `16b1930`, sin migración ni cambio
visible: el texto y los valores de los campos de las nueve páginas de Configuración en producción son idénticos
antes y después del deploy; las escrituras no se probaron en producción para no cambiar ajustes reales, las cubren
las e2e de la CI): las nueve
páginas de Configuración y sus diez formularios ya no llaman a Supabase. Las lecturas pasan a `lib/settings.ts`
(ajustes, ficha del negocio, pagos, módulos, conservación y textos traducibles) y `loadDrivers` de
`lib/dispatch.ts`, con el mismo ámbito de error de cada pantalla y `degraded` en vez de valores por defecto que
parecen reales; las escrituras, a `lib/services/settings.ts` (`saveAppSettings` se detiene en el primer ajuste
que la base rechaza; `failureMessage` muestra el `message` del servidor tal cual, con
`servicios-configuracion.test.ts`) y `saveMenuTranslations` de `lib/services/menu.ts`. Las e2e de
Configuración, Marketing, Idiomas, MFA, Envíos, Clientes y Competencia pasan antes y después (18 con
`rutas-panel`). Nota: en local esas e2e fallan si corren en paralelo, porque `mfa.spec.ts` enciende la
exigencia de MFA mientras otras inician sesión; la CI usa un solo worker y en local se corre con
`--workers=1`. Quedan 44 llamadas en 22 archivos.

**Quinta pieza, datos personales, en producción el 2026-10-11** (PR #37, `main` `ab27f8e`, sin migración; el texto
de Panel → Datos personales en producción es idéntico antes y después del deploy): Panel → Datos personales
lee por `lib/personal-data.ts` (y ahora avisa si una consulta falla, en vez de mostrar «0 / 0» como si fuera
real, regla C11); sus acciones van por `lib/services/retention.ts` (`deleteQueuedReceipts` en tandas de 50, con
`servicios-datos.test.ts`); «Mi cuenta» escribe por `lib/services/account.ts` (el servicio cierra la sesión si la
base borró la cuenta) y «Mis pedidos» lee por `lib/my-account.ts`. Antes de tocarlos, `cuenta.spec.ts` sumó la
rectificación del nombre y la descarga de los datos (el JSON trae el correo y el nombre nuevo); las e2e de
retención, cuenta, clientes, rutas y smoke pasan antes y después (34). Quedan 28 llamadas en 18 archivos.

**Sexta pieza, Gastos y Menú, en producción el 2026-10-11** (PR #38, `main` `eec45d5`, sin migración; el texto y
los campos de las tres páginas de Gastos y de Menú en producción son idénticos antes y después): las tres páginas
de Gastos leen por
`listExpenses` y `listRestaurantPurchases` de `lib/services/expenses.ts` (Restaurante y Hogar ahora avisan si la
consulta falla, en vez de mostrar «sin gastos»), sus formularios escriben por `insertExpense` y `deleteExpense`;
Panel → Menú lee por `loadAdminMenu` (`lib/menu-loader.ts`) y el plato se guarda, oculta o borra por
`lib/services/menu.ts` (`saveMenuItem` crea o actualiza y después reemplaza los alérgenos). La e2e nueva
`gastos-menu.spec.ts` (alta y baja de un gasto; alta, ocultar y baja de un plato) pasó con el build anterior y con
el nuevo, junto a compras, imágenes, inventario y rutas del panel. Quedan 15 llamadas en 10 archivos.

**Séptima pieza, Marketing y el resto del panel, en producción el 2026-10-11** (PR #39, `main` `2bf7be4`, sin
migración; el texto y los campos del inicio, Órdenes y las cinco pantallas de Marketing en producción son idénticos
antes y después, y un pedido de invitado y una orden del panel de prueba se crearon, se vieron y se borraron sin
errores de página): Marketing
(Platos, Días y horas, Explorador, Competencia y Clientes) lee por `lib/marketing.ts` y `loadModuleSwitches`, las
consultas guardadas escriben por `lib/services/saved-queries.ts`, el inicio del panel lee por `lib/dashboard.ts`,
Órdenes por `lib/admin-orders.ts`, y el layout y la acción que refresca la caché del negocio preguntan por
`lib/panel-access.ts`. **Con esto ya no queda ninguna llamada `.from(`/`.rpc(` en `components/` ni en `app/`**, el
primer criterio de H31b; `sin-supabase-en-pantalla.test.ts` lo exige desde ahora. Las 18 e2e de Marketing,
Competencia, Clientes, Pedidos, Envíos, Configuración, rutas del panel y modales de Finanzas pasan con el build
anterior y con el nuevo. Faltan de H31b: los dos `eslint-disable`, `BUSINESS` de `lib/legal.ts` y el JSDoc de
`lib/`.

**Octava pieza, cierre de H31b, en producción el 2026-10-11** (PR #40, `main` `e071e4f`, sin migración; la portada,
la carta, el inicio del panel y Configuración → Seguridad son idénticos antes y después, y un pedido de invitado de
prueba se siguió y se borró): sin `eslint-disable` en `components/`
ni `app/` (el QR del MFA usa `next/image` sin optimizar; los avisos de pedidos leen el traductor y la marca desde un
ref que se actualiza después de pintar, así su efecto no oculta dependencias) y JSDoc en las 78 funciones exportadas
de `lib/` que no lo tenían (`jsdoc-lib.test.ts` lo exige; regla T5 ✅). ESLint baja a 8 avisos. **H31b queda
completa salvo dos cosas que no dependen de ella:** `MenuItemForm` sigue en la lista de excepciones de 300 líneas
porque lo parte H28 (cambian las variantes), y quitar `BUSINESS` de `lib/legal.ts` queda para el dueño. La
condición de `docs/21` se cumple (en producción `get_public_business_profile()` responde con la ficha completa y
los siete días de horario), pero ese respaldo es lo que muestran la web, las páginas legales y los datos de Google
si la base no responde: quitarlo obliga a decidir qué se muestra en ese caso (decisión **DR43** de `docs/21`).

### Bloque 10 · CSP con nonces (H32, 2026-10-11)

**Primer paso, modo informe** (rama `fase/h32-csp-nonces-informe`, sin migración). `proxy.ts` genera un nonce
por petición y publica la política con `script-src 'self' 'nonce-…' 'strict-dynamic'` como
`Content-Security-Policy-Report-Only`; la obligatoria de `next.config.ts` no cambia, así que nada se bloquea. Next
lee el nonce de la cabecera de la petición y lo pone en sus scripts; el layout lo pone en el script del tema. El
colector `POST /api/csp-report` reduce cada informe (sin consultas ni datos de nadie) y lo anota en Vercel como
aviso `"scope":"csp"`, con tope de tamaño y de cantidad por minuto (`docs/08`). Pruebas: `csp-nonce.test.ts` y la
e2e `csp.spec.ts` (nonce distinto por petición, colector, y cinco páginas públicas y cinco del panel sin ninguna
violación). Al escribirla apareció un error viejo: con el Supabase local (`http`), la CSP no permitía el Realtime
(`ws://`); ahora `http` pasa a `ws` y `https` a `wss`, sin cambio en producción. El plan era una semana en modo informe y
recién después el segundo paso.

El primer deploy (PR #41, `main` `b7b4a65`) mostró en producción lo que la e2e local no podía ver: los scripts de
Next salían sin nonce (24 de 25 en local, 1 de 25 en Vercel) y cada visita mandaba informes. Pasarle la política en
`content-security-policy` de la petición (PR #42, `main` `032f98d`) no alcanzó. Un diagnóstico temporal (PR #43,
`main` `2cb418b`, que solo decía sí/no por cabecera) mostró la causa: en Vercel la CSP obligatoria de `next.config.ts`
reemplaza la de la petición (vercel/next.js#99360), así que mientras las dos fueran distintas Next nunca vería el
nonce. **Segundo paso** (rama `fase/h32-csp-obligatoria`, decisión D26): la política con nonce es la obligatoria; el
proxy pone la misma en la petición y en la respuesta, `next.config.ts` deja de mandar CSP a las páginas (solo a
`/_next/static`) y el diagnóstico se borra. La e2e `csp.spec.ts` ahora exige que todo `<script>` ejecutable lleve el
nonce de la cabecera, sin `'unsafe-inline'`; `smoke.spec.ts` compara la política con `pageCsp`.

**En producción** desde `main` `8e9d492` (PR #44, sin migración, 2026-10-11). Verificado en producción: la
portada, la carta y el login del panel traen la CSP obligatoria con nonce distinto por petición, sin
`'unsafe-inline'` en `script-src` y sin cabecera `Report-Only`; todos sus scripts llevan el nonce (24/24, 23/23 y
22/22); siete pantallas públicas y ocho del panel sin ninguna violación ni error de JavaScript; el arranque del
worker de traducción sigue con la CSP del panel; el colector responde 204 y el diagnóstico ya no existe (404). Un
pedido web y una orden del panel de prueba se crearon, se vieron y se borraron. **H32 queda completa.**

### Bloque 10 · Accesibilidad y rendimiento, primera pieza (H33, 2026-10-11)

**JavaScript inicial** (rama `fase/h33-js-inicial`, sin migración ni cambios visuales). Línea base medida en
producción (gzip de los `<script src>` del HTML): portada 381 kB, `/pedido` 395, `/admin/ordenes` 400 y
`/admin/finanzas` 505; toda página cargaba ~370 kB. `next experimental-analyze` mostró por qué: `messages/es.json`
y `en.json` enteros (los importaban `lib/errors.ts` y `app/global-error.tsx`), Framer Motion completo, el cliente de
Supabase en toda página (barra, avisos, servicios) y Recharts en la carga inicial de Finanzas. Cambios: copia
pequeña `lib/i18n/client-messages.json` (`npm run i18n:cliente`, prueba que la compara con la fuente);
`LazyMotion` con `m.*` en 25 archivos y las funciones (`domAnimation`) aparte, más `MotionConfig
reducedMotion="user"` y las alertas que titilan fijas con `prefers-reduced-motion` (A11Y-05); Recharts y los
modales de Finanzas con `next/dynamic` (sin el truco `mounted`); `loadBrowserClient()` en los 15 servicios, la
barra, el Sidebar, MFA y el Realtime del panel (precargado cuando el navegador queda libre, para que un botón no
quede esperando la red si falla la descarga en ese momento), y los avisos de pedidos con `next/dynamic`. Resultado (build
local): portada 243 kB, carta 233, `/pedido` 255, `/admin` 231, `/admin/ordenes` 255 y `/admin/finanzas` 236 (meta
de `docs/21`: < 250 ✅). Guardianes: `tests/e2e/rendimiento.spec.ts` (topes 265/265/250),
`supabase-a-pedido.test.ts` y `mensajes-en-cliente.test.ts`. Siguen en H33: carta en caché por idioma, mensajes
por página, listas del panel, `aria-*`, etiquetas, axe y Lighthouse; el dorado y el `h1` esperan DR30.

**En producción** desde `main` `04df65b` (PR #45, 2026-10-11). Medido en producción: portada 244 kB, carta 233,
`/pedido` 255, `/admin` 231, `/admin/ordenes` 256 y `/admin/finanzas` 236. Sin violaciones de CSP ni errores de
JavaScript en quince pantallas y todos los scripts con nonce; un pedido web y una orden del panel de prueba se
crearon, se vieron y se borraron; los 26 modales de Finanzas dan las mismas cifras que antes del deploy y el texto
de diez pantallas es el mismo (solo cambia la etiqueta flotante de un gráfico). En la CI, la e2e del explorador
falló una vez por un `explorer-table` duplicado un instante (pasó al reintentar); no se repitió en diez corridas
locales ni al relanzar el job: queda anotado por si vuelve.

**Accesibilidad sin cambios visuales** (rama `fase/h33-accesibilidad`, sin migración). Medición previa en
producción con axe-core (WCAG 2.1 A/AA) y Lighthouse (móvil): en el tema oscuro solo fallaban la marca de agua de
la portada, un enlace de «Mis pedidos» y el selector de día de Órdenes sin etiqueta; en el tema claro, además, 428
elementos con poco contraste (el dorado y dos grises). Lighthouse: 91 en `/`, 92 en `/menu`, `/pedido` y
`/admin/ordenes`. Cambios: `aria-pressed` y `aria-current` en 19 componentes (filtros, categorías, tipo de pedido,
mesa, opciones del plato, forma de pago, menús y el paso actual del seguimiento); el selector de día con etiqueta y
traducido (`admin.finance.day_picker`, revisado a mano en los cinco idiomas automáticos); el logo del panel sin un
`aria-label` que no coincidía con lo que se ve (WCAG 2.5.3); los títulos del pie como `h3` (mismo estilo); la marca
de agua en `::before`. `tests/e2e/accesibilidad.spec.ts` (`@axe-core/playwright`, dependencia de desarrollo) exige
WCAG 2.1 A/AA en siete pantallas públicas y siete del panel con los dos temas; espera 3,5 s a que terminen las
entradas animadas, porque a mitad de una el contraste medido es falso. Excepciones hasta DR30: `color-contrast`
en el tema claro y `link-in-text-block`. Lighthouse queda como medición en producción (scripts del autor), no en la
CI: contra el `next start` de la CI, sin CDN, sus cifras de rendimiento no dirían nada; la parte de accesibilidad
es la misma de axe.

**En producción** desde `main` `f95125a` (PR #46, 2026-10-11). Lighthouse después del deploy: 92 en `/`, `/menu` y
`/pedido` y 96 en `/admin/ordenes` (antes 91, 92, 92 y 92); solo fallan `color-contrast` y `target-size`, que son
DR30. axe en producción: en el tema oscuro queda solo el enlace sin subrayar de «Mis pedidos». CSP sin violaciones y
pedidos de prueba web y del panel creados y borrados.

**Carta en caché** (rama `fase/h33-carta-cache`, PERF-04, sin migración). Antes, `loadMenu` usaba el cliente con
cookies y la carta se pedía a Supabase en cada visita y en cada precarga; el `revalidate = 60` de `/menu` y
`/pedido` no hacía nada. Ahora la carta activa se lee con la clave pública y sin cookies (`fetch` con etiqueta
`menu` y 60 s, como `lib/business.ts`), sin traducir, y cada petición la pasa a su idioma. Las cuatro escrituras
de `lib/services/menu.ts` (guardar, ocultar o mostrar, borrar y traducciones) llaman a `refreshPublicMenu()`, que
exige sesión de admin y vence la etiqueta con `updateTag`. Dinero y stock no dependen de esta caché: `create_order`
vuelve a leer precio y disponibilidad en Postgres. Pruebas: la e2e de idiomas en `smoke.spec.ts` y
`gastos-menu.spec.ts`, que mira `/menu` después de crear y de ocultar un plato. Un control negativo (sin la
invalidación) la hizo fallar, así que la caché es real y la prueba la vigila. Suite local: 71/71. De paso,
`docs/00` y `docs/01` dejan de decir que no hay rutas de API (existe `/api/csp-report` desde H32).

**En producción** desde `main` `56d735c` (PR #47, 2026-10-11). En Vercel, un plato de prueba creado desde el panel
apareció en `/menu` enseguida y, al ocultarlo, desapareció enseguida; se borró y no quedó ninguno. El texto de la
portada, la carta, el pedido y las dos pantallas del panel es el mismo que antes del deploy; CSP sin violaciones y
pedidos de prueba creados y borrados.

**Listas del panel** (rama `fase/h33-listas-panel`, PERF-05, -06 y -09, sin migración). Órdenes traía los últimos 200
pedidos con todas sus columnas y calculaba la pestaña y los indicadores sobre esa ventana: con ~1 800 pedidos en
producción, «Sin pagar» o «Activas» podían mentir y no había forma de ver pedidos más viejos. Ahora
`lib/admin-orders.ts` filtra la pestaña en la consulta, pagina de a 50 por `created_at` (`?antes=`, validado por
`parseOrdersCursor`) con las columnas del tipo `Order` (`ORDER_FIELDS`) y cuenta los indicadores con `count`; los
ingresos de hoy suman solo lo pagado hoy y avisan si tocaran el tope de 1 000 filas. La lista de cocina queda con
los cuatro estados del enum (el `pendiente` viejo habría dado error en la consulta). Gastos → Stock cuenta sus
compras y suma el mes con `daily_points` (`lib/purchases-summary.ts`). Realtime ya no escucha `order_items` (los
platos llegan en la misma transacción que el pedido) y comparte con las tarjetas un solo refresco por ráfaga
(`scheduleOrdersRefresh`): antes cada cambio refrescaba dos veces. La cabecera, los indicadores y los filtros de
Órdenes quedan traducidos (`admin.orders`, revisado a mano en los cinco idiomas automáticos) y al cambiar de
pestaña se vuelve a la primera página. Prueba: `ordenes.spec.ts` siembra 55 reservas sin platos movidas a 2024,
recorre las dos páginas y compara los indicadores con los conteos de la base. Suite local: 72/72.

**En producción** desde `main` `6f90b26` (PR #48, 2026-10-11). Antes del deploy, Órdenes mostraba «Activas 40» y
«Sin pagar 9» con 340 y 44 en la base; después, 340 y 44, con 50 tarjetas y el enlace a las más antiguas. Gastos →
Stock pasó de «Total registros 200» a 645. El resto del texto, igual; pedidos de prueba creados y borrados; CSP sin
violaciones. En la CI aparecieron dos fallas de las pruebas, no de la app: `verify:schema` hacía las 62 consultas
de seguimiento cruzando el cambio de minuto (el límite cuenta por minuto fijo; ahora espera al siguiente si queda
poco) y `ordenes.spec.ts` suponía qué entra en la primera página de «Activas» (se quitó esa comprobación).

**H33 queda completa salvo** lo visual, que espera DR30 (dorado, grises, subrayados, tamaño de dos enlaces y `h1`
sin JavaScript), y pasar a cada página solo los mensajes que usa (hoy viajan todos en el HTML, no en el
JavaScript), que se deja para cuando se mida su peso.

**En observación: copia oculta del streaming.** Dos veces, bajo carga, una e2e encontró un elemento duplicado: la
copia del servidor del contenido de la página quedó en `<div hidden id="S:0">` mientras la página se veía bien
(el Explorador en la CI de H33 (1) y Órdenes en local con 1 001 pedidos sembrados). Para el usuario no se ve. No
se pudo reproducir de forma controlada: ni repitiendo la prueba diez veces, ni bloqueando `orders` u `order_items`
para que el contenido llegara tarde con la página ya hidratada, ni con la secuencia exacta de la prueba. Una
hipótesis (la carga aparte de las animaciones) no se confirmó, así que no se cambió nada en la app. Las dos pruebas
ahora buscan elementos visibles (`getByRole` o `filter({ visible: true })`); si vuelve a aparecer, se investiga con
la traza. **Volvió a aparecer el 2026-10-15** con `npm run ci:local` (la pila de la IA, 1.9 y 1.7): en Sectores,
`marketing.spec` (reescrita ese día para mirar `sectors-page`) falló en sus dos intentos con las dos copias, y
`marketing-sectores.spec`, que ya buscaba solo lo visible, pasó. Ahora `marketing.spec` también filtra lo visible.
En la misma corrida apareció una vez en Presupuesto (`finanzas-avanzadas.spec`: dos `month-label`; pasó al
reintentar), y esa prueba también busca solo lo visible. La causa sigue sin aislarse: las trazas de esa corrida
quedaron fuera del repo y la app no se tocó.

### Respaldo nocturno de la base (R38, 2026-10-12, PR #49 y #50)

**En producción desde `b53f5a0`.** Primera copia real (corrida manual): 67 tablas y 13 573 filas, iguales a la base
en vivo (1 815 pedidos, 7 493 líneas, 60 platos). Abierta con la llave del dueño y restaurada en un Supabase local
vacío: las 67 tablas idénticas, 4 tareas de pg_cron, 48 policies, 34 tablas con RLS y el secreto de Vault legible.
La copia abierta se borró al terminar. Desde esta noche corre sola a las 03:00.

**Por qué.** Supabase gratis no guarda respaldos descargables: hasta hoy, un borrado por error no tenía vuelta
atrás. El dueño eligió la opción A: gratis, cada noche, 30 días.

**Qué se hizo:**
- **Flujo nocturno:** `.github/workflows/respaldo.yml`, a las 03:00 de Quito. Hace `supabase db dump` (roles,
  esquema y datos) y además `scripts/sql/respaldo-extras.sql` (pg_cron, Vault e historial de migraciones).
- **Comprobar y cifrar:** `npm run respaldo:empaquetar` revisa los volcados, los comprime y los cifra con age
  para la llave pública del dueño. El artefacto queda 30 días.
- **Abrir:** `npm run respaldo:abrir` comprueba las huellas, descifra, recuenta las filas y arma
  `restaurar.sql`.
- **Llaves:** `npm run respaldo:llave` crea el par.
- **Lógica pura:** `lib/backup-pure.ts`, probada en `tests/unit/respaldo.test.ts`. La biblioteca es
  `age-encryption` ^0.3.1, solo de desarrollo.
- **Procedimiento completo:** en `docs/08`, «Respaldo nocturno de la base».

**Ensayo en local:** se volcó, cifró, abrió y restauró en un Supabase vacío.
- 70 tablas y 36 813 filas idénticas.
- pg_cron, funciones, policies, RLS y Vault iguales.
- La API respondió sobre la base restaurada.

El ensayo destapó tres trampas, ya resueltas en `restaurar.sql`:
- un permiso de parámetro que `postgres` no puede otorgar;
- COPY vacíos a tablas internas de Storage sin permiso de escritura;
- lo que el volcado no trae (pg_cron, Vault, historial de migraciones).

La primera corrida en producción falló porque allí no existe `supabase_migrations.schema_migrations`: las
migraciones se aplican con un script, no con la CLI. Ahora `respaldo-extras.sql` incluye el historial solo si
la tabla existe (`\if` de psql), y se probó con y sin la tabla.

**Falta:**
- Los archivos de Storage: imágenes de la carta y comprobantes.
- El ensayo mensual con un respaldo real de producción.

### Tarifa de envío por distancia (DR22, 2026-10-12, PR #51)

**En producción** (`main` `b2589e2`, migración `20261012100000` aplicada con
respaldo previo). Vercel tardó: hubo un incidente suyo de despliegues y
publicó a las 18:47 UTC. Verificado en producción:
- un pedido de invitado creado y borrado con la base ya migrada;
- Configuración → Envíos muestra los tramos 100 m → $0, 300 m → $1 y
  400 m → $2;
- el mapa del local en Negocio y Finanzas sin errores.

El cobro se activa con `module_mapa`, que sigue apagado.

**Por qué.** El dueño la decidió así: se cobra por distancia en línea recta
desde el local, con tramos que él define y puede cambiar. Los suyos son: hasta
100 m gratis, hasta 300 m $1 y hasta 400 m $2. Le importa que el mapa sepa
exactamente dónde está el local.

**Qué se hizo:**
- **Migración `20261012100000`:**
  - tramos y comportamiento fuera de zona en `app_settings`, validados en la
    base;
  - `delivery_fee_quote` (interna);
  - `delivery_zone_for` devuelve la tarifa;
  - `create_order` la suma al total y acepta la tarifa a mano del admin;
  - `orders.delivery_fee_source`;
  - `delivery_costs` agrega lo cobrado.
- **Checkout:** el mapa muestra la tarifa del pin, y el carrito y el pago
  muestran el envío y el total (`lib/delivery-fee-pure.ts`, `OrderTotal`). Si
  el local eligió «no se entrega», no deja continuar fuera de zona.
- **Panel:**
  - **Configuración → Envíos → Tarifa por distancia** (`FeeTiersForm`), que
    avisa si falta el pin del local o el mapa está apagado;
  - el **pin del local en el mapa** de Configuración → Negocio
    (`StorePinMap`), arrastrable o con el GPS;
  - la tarifa a mano en la orden del panel;
  - el origen de la tarifa en la tarjeta del pedido;
  - lo cobrado y el margen de envíos en Finanzas.
- **Textos** en los 7 idiomas, traducidos a mano.

**Pruebas:**
- `verify:schema` §8c-bis: 7 casos, 475/475 en local.
- `tests/unit/tarifa-envio.test.ts`: espejo de las reglas de la base.
- `tests/e2e/tarifa-envio.spec.ts`: el cliente ve $1 a 250 m y el dueño
  agrega un tramo.

**Se enciende con el mapa** (`module_mapa`). Eso espera la revisión legal del
cambio A, que también trae el texto nuevo de los términos sobre el envío.

### Plantilla para otro restaurante (DR31, 2026-10-12, rama `fase/plantilla`)

**Por qué.** El dueño quiere copiar el sistema para otros restaurantes y
cambiar solo lo visual. No quiere un multi-tenant en una sola base.

**Qué se hizo:**
- **`lib/brand.ts`:** el nombre, el lema, el dominio del correo del admin, el
  dominio publicado, el token de Search Console, el prefijo de `localStorage`,
  el nombre del factor MFA y los colores que no leen CSS (`BRAND_COLORS`).
  Antes estaban repetidos en 14 archivos: logo, metadata del panel, login,
  MFA, `lib/site.ts`, `app/layout.tsx`, `lib/legal.ts`, el carrito, el error
  global, el favicon, cinco gráficos y los dos pins del mapa.
- **Regla C13 de `docs/00`** con su prueba `tests/unit/marca-en-un-lugar.test.ts`.
- **`npm run plantilla:revisar`** (`scripts/plantilla-revisar.mjs` y
  `plantilla-origen.json`): lista las huellas del original que una copia debe
  cambiar.
- **Guía paso a paso** en `docs/34`.

**De paso se arreglaron dos errores reales:**
- **El nombre traducido.** En francés, italiano, alemán, portugués y chino la
  traducción automática de H10 había traducido el nombre del restaurante
  («El Ojo del Mado», «O Olho do Mestre», «师之眼»…) en 24 textos por idioma,
  títulos de página incluidos. Se reescribieron a mano y salieron de
  pendientes.
- **La especialidad sin precio.** La tarjeta «Super Parrillada» de la portada
  no mostraba precio: el plato se llama «Super Parrillada Personal». Las
  especialidades pasaron a `lib/specialties-pure.ts` y una prueba exige que
  existan en la carta.

### Bloque 3b · Bitácora y login único (G01, 2026-10-12, rama `fase/g01-bitacora-login`)

Empieza Gerencia: el dueño dio el «ahora sí» el 2026-10-12.

- **Bitácora:** migración `20261012120000`, con `audit_log` solo para
  agregar, `log_audit` interna, `audit_log_list` del admin y triggers que ya
  registran rol, módulos, configuración, ficha, datos bancarios y
  anonimizaciones manuales. Se guarda 5 años con el job mensual.
- **Gerencia → Bitácora** (`/admin/gerencia`): filtros por persona, tipo y
  fechas, de 50 en 50. Las pestañas Sucursales, Personal, Caja y Clientes
  dicen en qué fase llegan.
- **Login único:**
  - `/login` para todos;
  - `/ingreso` decide en el servidor con el rol;
  - `/admin/login` y el panel sin sesión llevan a `/login?next=…`;
  - el pie ya no tiene «Acceso administración» (DR6);
  - «Admin» sin arroba sigue funcionando.
- **Tema del sistema (DR7):** sin tema guardado, la web sigue el modo claro u
  oscuro del celular.
- **Pruebas:** `verify:schema` §8j (487/487 en local), unitarias
  `login-unico` y `bitacora`, e2e `login-unico.spec.ts` (tema oscuro, el admin
  llega al panel, el cliente se queda en la web y la bitácora muestra el
  cambio de un módulo) y las e2e del login viejo ajustadas.

### Bloque 3b · Sucursales y cajas (G02, 2026-10-12, rama `fase/g02-sucursales`)

- **Migración `20261012140000`:**
  - la entidad legal (el RUC), sincronizada con Configuración → Negocio;
  - el árbol de la cadena con `ltree`, sin ciclos;
  - la sucursal «Matriz» con «Caja principal» y «Web»;
  - los permisos de funcionamiento con vencimiento;
  - las escrituras del admin, cada una con su bitácora;
  - `orders.branch_id` y `orders.channel`, que pone `create_order` y se
    rellenaron en los pedidos viejos;
  - los cinco módulos del bloque 3b y siguientes, apagados.
- **Gerencia → Sucursales:**
  - entidades legales (régimen y contabilidad);
  - sucursales con sus cajas;
  - permisos con el aviso de 30 días;
  - con `module_sucursales`, el árbol y las sucursales nuevas.
- **Pruebas:** `verify:schema` §8k (519/519 en local), unitarias
  `sucursales` y `modulos-y-comprobantes` (ahora lee la última versión de
  `set_module_switch`), y e2e `sucursales.spec.ts`.
- **Queda para después del deploy:** `NOT NULL` en `orders.branch_id`
  (contract).

### Bloque 3b · Roles y permisos (G03, 2026-10-12, rama `fase/g03-permisos`)

- **Migraciones `20261012150000` y `20261012150100`:**
  - la cuenta `personal` y el catálogo de 22 permisos;
  - los roles del sistema (RRHH, Contabilidad, Encargado de caja, Empleado)
    y los propios;
  - las asignaciones con alcance (todas, sucursal o nodo) y vigencia;
  - el permiso temporal de caja;
  - `has_permission`, `permission_branches` y `my_permissions`;
  - las policies de pedidos por sucursal, el guardián de columnas del
    personal y `orders.paid_by`;
  - `create_order` para el personal (`orders.create`, `payments.confirm`);
  - la bitácora para quien tiene `audit.view` y el interruptor
    `staff_mfa_required` (apagado).
- **Panel:**
  - el menú y los botones de Órdenes según los permisos;
  - «sin permiso» por URL (`SectionGate`, `GerenciaTabGate`);
  - **Gerencia → Roles:** roles con sus permisos, crear, editar y borrar
    los propios, y asignar por correo con alcance y vigencia;
  - `SelectWithCreate` (R30), que ya usa también el árbol de sucursales.
- **Pruebas:** `verify:schema` §8l y la matriz de funciones (563/564 en
  local; la que falla es el límite de intentos del seguimiento al correr
  seguido de las e2e), unitarias `roles-y-permisos` y `login-unico`, y e2e
  `roles.spec.ts` y `rutas-panel` (ahora con Gerencia).
- **Queda:**
  - la pantalla del permiso temporal de caja va con los turnos (G05);
  - las cuentas del personal con contraseña temporal, en G04;
  - pasar a permisos las secciones que aún validan `is_admin()` (menú,
    inventario, finanzas…), módulo por módulo;
  - el dueño confirma la tabla de permisos por rol (DR34).

### Bloque 3b · Cuentas del personal (G04, 2026-10-12, rama `fase/g04-cuentas`)

- **Migración `20261012170000`:**
  - `staff_members`, la ficha de quien tiene credenciales;
  - `staff_account_authorize` y `staff_account_complete`;
  - `staff_permission_ok` con la ficha: suspendida o con la contraseña
    temporal, sin permisos;
  - `save_staff_member`.
- **Edge Function `staff-accounts`:** alta, restablecer, suspender,
  reactivar, dar de baja y primer cambio de contraseña. Es la única que usa la
  clave secreta, y la base autoriza antes con el JWT de quien pide.
- **Panel:**
  - Gerencia → Personal, con la contraseña temporal visible una sola vez;
  - el primer ingreso obliga a elegir contraseña;
  - una cuenta suspendida ve «cuenta sin acceso».
- **Pruebas:**
  - `verify:schema` §8m (580/580 en local);
  - unitarias `cuentas-del-personal`;
  - e2e `personal.spec.ts`;
  - la CI sirve la función.
- **Queda (del dueño):**
  - publicar la función en producción (`npx supabase login` y
    `functions deploy`, `docs/08`);
  - el segundo factor del personal sigue apagado por decisión suya.

### Bloque 3b · Turnos de caja (G05, 2026-10-12, rama `fase/g05-caja`)

- **Migración `20261012180000`:**
  - turnos, movimientos y conteos;
  - conteo ciego en dos intentos y cierre forzado;
  - revisión obligatoria sobre el umbral;
  - movimientos grandes que autoriza otra persona;
  - `orders.cash_session_id` y `create_order` con el turno;
  - montos del dueño en `app_settings`.
- **Gerencia → Caja:**
  - mi turno, con movimientos y conteo ciego;
  - movimientos por autorizar y turnos para revisar o cerrar a la fuerza;
  - **la pantalla del permiso temporal de caja** (G03);
  - los montos del dueño.
  - La ven quienes tienen `cash.operate`, `cash.grant_temporary` o
    `finance.view`.
- **Pruebas:** `verify:schema` §8n (623/623 en local), unitarias
  `turnos-de-caja` y e2e `caja.spec.ts` (un turno completo).
- **Queda (del dueño):**
  - encender `module_caja` cuando quiera probarlo;
  - confirmar los montos: fondo habitual, desde cuánto se autoriza y desde
    cuánto se revisa.

### SRI-1 · Emisor, numeración y clave de acceso (H25, 2026-10-12, rama `fase/h25-sri`)

- **Migración `20261012190000`:**
  - emisor por entidad legal, establecimiento por sucursal y punto de emisión
    por caja (G02);
  - tarifas de IVA por fecha y categoría por plato;
  - facturas con copia congelada, líneas e intentos;
  - `prepare_invoice` con numeración sin huecos y clave de 49 dígitos;
  - la firma en Vault;
  - conservación de 7 años en producción;
  - `delete_my_account` y `export_my_data` con las facturas.
- **Edge Function `sri-certificate`:** abre el `.p12`, revisa el vencimiento y
  lo guarda en Vault.
- **Panel:**
  - Configuración → Facturación: emisor, firma, establecimientos y puntos,
    tarifas, la carta y las últimas facturas;
  - «Facturar» en la tarjeta de un pedido cobrado (el dueño, con el módulo
    encendido).
- **Pruebas:**
  - `verify:schema` §8o (671/671 en local);
  - `scripts/sql/verificar-sri.sql` en la CI;
  - unitarias `sri`;
  - e2e `facturacion.spec.ts`, con una firma generada en la prueba.
- **Queda:**
  - H26: XML, firma y envío a `celcer`;
  - H27: RIDE, correo, notas de crédito y producción;
  - las respuestas del contador (`docs/22` §6);
  - publicar `sri-certificate` con la sesión de la CLI del dueño.

### SRI-2 · XML, firma y envío (H26, 2026-10-12, rama `fase/h26-sri-envio`)

- **Edge Function `sri-invoices`:**
  - XML 1.1.0, validado contra el XSD oficial;
  - firma XAdES-BES con la firma de Vault;
  - recepción y autorización;
  - XML firmado y autorizado en el bucket privado `invoices`.
- **Migración `20261012200000`:**
  - `record_invoice_result` y la cola con espera creciente;
  - factura automática al cobrar un pedido con datos de factura;
  - despertador de tareas (`jobs_dispatch` con pg_net y Vault): la cola del
    SRI cada 5 minutos y la limpieza diaria de comprobantes (lo pendiente de
    H08, con la Edge Function `receipt-cleanup`);
  - borrar un decreto mal cargado.
- **Panel:** las últimas facturas muestran el estado, el último mensaje del
  SRI, «Enviar» o «Reintentar» y el XML autorizado.
- **Pruebas:**
  - `verify:schema` §8o con el SRI simulado (705/706 en local; la que falla
    es el límite por hora de la misma IP, por correr la suite seguido);
  - unitarias `sri-xml` (XSD, firma verificada, SOAP);
  - e2e de la firma.
- **Queda:**
  - las 5 facturas en `celcer`, con la firma real del dueño;
  - publicar las Edge Functions y los dos secretos de Vault del despertador
    (`docs/08`);
  - H27.

### SRI-3 · RIDE, correo, conservación y producción (H27, 1.ª parte, 2026-10-12, rama `fase/h27-sri-ride`)

- **Migración `20261012210000`:**
  - el RIDE y el correo de cada factura;
  - `add_billing_to_order`;
  - el cliente lee sus propias facturas;
  - la purga de los 7 años;
  - `enable_sri_production` con la lista de control.
- **`sri-invoices`:** RIDE con `pdf-lib`, correo con el XML y el RIDE
  (Resend o Mailpit) y reenvío.
- **`receipt-cleanup`:** también purga las facturas vencidas.
- **Panel:**
  - «Facturar» con los datos del comprador;
  - las facturas con el RIDE, el XML y el estado del correo;
  - la tarjeta del paso a producción;
  - la factura en Mis pedidos.
- **Pruebas:**
  - `verify:schema` §8o (708/708 en local);
  - `verificar-sri.sql` (purga);
  - unitarias `sri-ride`;
  - la CI ya levanta Mailpit.
- **Queda:**
  - las notas de crédito (2.ª parte, hecha abajo);
  - los términos v3;
  - DR25 con dominio propio;
  - la primera factura real (con el contador).

### SRI-3 · Notas de crédito (H27, 2.ª parte, 2026-10-12, rama `fase/h27b-notas-credito`)

- **Migración `20261012220000`:**
  - la nota de crédito en `electronic_invoices` (`doc_type` 04, con la
    factura que modifica y el motivo);
  - `credit_note_requests` y el trigger que la crea al cancelar o
    reembolsar;
  - `issue_credit_note` y `dismiss_credit_note_request`.
- **Decisión D28:** el número se toma al emitir, no al cancelar; la nota va
  por el total, sin propina, y nunca a consumidor final.
- **`sri-invoices`:**
  - el XML de la nota de crédito 1.1.0 (`buildCreditNoteXml`), validado contra
    el XSD oficial;
  - la firma con `signCreditNoteXml`;
  - el RIDE «NOTA DE CRÉDITO»;
  - el correo con su nombre.
- **Panel:**
  - la tarjeta «Notas de crédito por revisar»;
  - el botón de nota de crédito en cada factura autorizada;
  - las notas en la lista, con la factura que modifican.
- **Mis pedidos:** la factura y su nota de crédito, cada una con su enlace.
- **Textos:** del panel, en español e inglés (`copia_en` en los otros cinco);
  el de Mis pedidos, en los 7 idiomas a mano.
- **Pruebas:**
  - `verify:schema` §8o (730/730 en local);
  - `verificar-sri.sql`;
  - unitarias `sri-xml` y `sri-ride`.
- **Queda:** las notas parciales (devolver un plato) y que el contador
  confirme el trato de la propina.

### EN PRODUCCIÓN · H25–H27 e Integraciones (2026-10-13, `main` `b0fa940`)

- **Respaldo previo:** corrida `respaldo.yml` 38333573183.
- **Migraciones aplicadas en orden:** `20261012190000`, `20261012200000`,
  `20261012210000`, `20261012220000` y `20261012230000`.
- **Privilegios en producción:** 158 funciones, igual que la lista blanca.
  RLS en las 10 tablas nuevas, `pg_net` y los jobs `sri-dispatch` y
  `receipt-cleanup-daily` creados.
- **Edge Functions publicadas:** `staff-accounts`, `sri-certificate`,
  `sri-invoices`, `receipt-cleanup` e `integrations`. `sri-simulado` no se
  publica.
- **Vault:** `jobs_base_url` y `jobs_dispatch_token`. El token se generó
  dentro de la base y no salió de ella.
- **Verificado:**
  - un pedido de invitado, creado y borrado;
  - Gerencia completa;
  - Facturación e Integraciones cargan sin error;
  - las funciones arrancan con sus dependencias (`integrations`
    `not_found` sin clave, la cola del SRI vacía con el módulo apagado);
  - las funciones rechazan las llamadas sin sesión.
- **Hallazgo:** en producción existe `rls_auto_enable()`, el event trigger
  que crea Supabase para encender RLS en tablas nuevas. No se llama por la
  API: se excluye de la revisión de privilegios.
- **`module_facturacion` sigue apagado:** espera la firma del restaurante y
  el visto bueno del contador.

### Integraciones · claves en el panel con prueba de conexión (2026-10-12, rama `fase/integraciones`)

- **Pedido del dueño:** poner él mismo la clave de la IA y el correo de
  salida, que se conecten enseguida, y poder mandar desde su correo personal.
- **Migración `20261012230000`:** `integration_secrets` (sin el valor) y las
  funciones de Vault, solo de `service_role` salvo quitar.
- **Edge Function `integrations`:** valida, prueba la conexión y guarda.
  - Si el proveedor rechaza la clave, no la guarda.
  - «Probar conexión» vuelve a probar la clave guardada.
- **Correo de salida:** su Gmail por SMTP (contraseña de aplicación, puerto
  465, `_shared/smtp.ts` con `nodemailer`) o un dominio en Resend.
  `sri-invoices` usa lo configurado.
- **Decisión D29.** S14 de `docs/00` (v1.32) suma las claves de terceros.
- **Pruebas:**
  - `verify:schema` §8p y §8o (747/747 en local);
  - unitarias `integraciones`;
  - e2e `integraciones.spec.ts`.
- **Falta:**
  - publicar la función (necesita `npx supabase login` del dueño);
  - confirmar en producción que el puerto 465 sale.

### Pedidos del dueño anotados para después (2026-10-12, noche)

- **Claves en el panel:** hecho (Integraciones, arriba).
- **Pedidos en efectivo cancelados o borrados:** hecho (G05b, abajo).

### Fase 2 del dueño · pulido y correcciones (plan del 14-oct, en curso)

El plan de la fase 2 lo dictó el dueño el 14-oct y vive en su escritorio
(«Plan de la fase 2 (14 de octubre de 2026)»: 10 bloques, unas 78
sesiones). El repo cita sus filas por número; estas son las que el código y
los documentos nombran, con su estado:

| Fila | Qué | Estado |
| --- | --- | --- |
| 1.1 | «Clientes frecuentes» y la política nueva | Decisión del dueño (15-oct): queda encendido mientras nadie lo use; la política nueva va antes del uso real |
| 1.2 | Respaldo nocturno sin GitHub | Hecho: el mismo respaldo cifrado corre cada noche en la laptop (`docs/08`, «Respaldo nocturno de la base») |
| 1.3 | Cerrar G02b | En producción (PR #79) |
| 1.4 | IA: la llamada al modelo | En producción (PR #81, migración `20261015040000` y `ai-weekly` desplegada el 15-oct); la primera corrida real es el lunes 19-oct a las 06:00 |
| 1.5 | «Cerrar sesión» siempre a la vista | En producción (PR #80; abajo, «Fase 2 · cerrar sesión y mapa») |
| 1.6 | El mapa a domicilio | En producción (PR #80) |
| 1.7 | Tarjeta en el local, formas de pago por tipo y reservas | En producción (PR #83, migración `20261015050000` aplicada después de la web; abajo) |
| 1.8 | IA: topes | En producción el 15-oct (PR #85, migración `20261015060000`; abajo): el mensual de 6 USD, la nota del freno en Contenido, la reserva atada a la sesión que la abrió (IA-TOPE-01) y la ayuda de la clave de Claude; dos revisores encontraron 7 hallazgos (1 medio y 6 bajos), todos corregidos. El semanal de 0 a 1,50 USD ya estaba en producción con 1.4 |
| 1.9 | CI barata y `npm run ci:local` | En `main` (PR #82; abajo). La CI se estrena el 1-nov |
| 2.1 | Base para celular y tableta | En producción desde el PR #97 (20-oct, sin migración; abajo): ventanas que no mueven el fondo, botón de seguir siempre a la vista, zona segura del iPhone, toque de 44 px y campos de 16 px, las 53 tablas del panel que se deslizan, el aviso y la barra «Abrir pedido» que no tapan nada y el menú del panel como cajón en la tableta vertical; una revisión adversaria encontró 14 hallazgos (0 altos, 3 medios y 11 bajos), todos corregidos; las e2e están escritas y **sin correr** (abajo, con su «Antes de publicar») |
| 2.2 | Pestañas que no se esconden y Configuración en cuatro grupos | En producción desde el PR #94 (20-oct, sin migración; abajo): filas en la PC y la tableta (máximo 2 en laptop y 3 en tableta, medido por la e2e), selector en el celular, en las ocho secciones, las subpestañas de RRHH y del Contraste de Finanzas y los filtros de Órdenes |
| 2.3 | Órdenes solo de hoy; el historial en Gerencia → Órdenes con el permiso `orders.history` | En producción el 15-oct (PR #86, migración `20261015080000`; abajo), con el arreglo de Caja que salió de su revisión (PR #87, migración `20261015090000`); dos revisores encontraron 9 hallazgos (1 alto, 2 medios y 6 bajos; el alto y un medio son el mismo), todos corregidos: cada pedido del historial se abre con sus acciones, el día de Órdenes cambia a las 06:00 y las páginas siguen por hora e id |
| 2.4 | Traducción al guardar el plato; guardar los ingredientes ya no borra sus traducciones | En producción desde el PR #98 (20-oct; migración `20261015120000` aplicada con respaldo; abajo). Una revisión adversaria encontró 15 hallazgos (1 alto, 5 medios y 9 bajos): 14 corregidos (el alto: el refresco del traductor borraba lo que el dueño escribía en el editor abierto) y TR-15, las marcas legibles por la API, decidido y documentado en `docs/02`. Los ingredientes se traducen solos en la fila 5.1 |
| 2.5 | Configuración → Automatizaciones y reautenticación fuerte | En producción el 15-oct (PR #88, migración `20261015100000`; abajo) |
| — | Mapa por sectores (pedido del 15-oct: «no me sale el mapa por sectores… veo el mapa pero no muestra la información») | En producción el 15-oct (PR #89, migración `20261015110000`; abajo) |
| 3.1 | Base del envío al SRI: automático e inmediato al cobrar; el reloj de respaldo cada minuto y reintentos como máximo cada 15 minutos; toda venta cobrada se factura (también a consumidor final); «venta cobrada sin comprobante»; permisos «ver facturas» y «enviar facturas», y quien cobra en caja no envía | **En producción desde el PR #99 (20-oct)**, con la migración `20261016010000`. Una revisión adversaria dejó 9 hallazgos (0 altos, 4 medios y 5 bajos), todos corregidos: la semilla solo se exime con señales del servidor, reactivar un pedido cobrado lo factura, la reserva de una en una con tiempo límite de 20 s por llamada al SRI y el estado mirado antes de firmar. Al publicar, el tope de CPU de la Edge Function bajó la tanda a 5 (`docs/22` §3.8). Humo: una venta de prueba cobrada, autorizada por el SRI en 4 s |
| 3.2 | Gerencia → Facturación electrónica: lo que salió al SRI, lo que falta y lo que hay que corregir, por grupo y con el color de su urgencia; las ventas cobradas sin comprobante (emitir o descartar con motivo) y las notas de crédito por revisar; «Confirmar envío al SRI»; en Órdenes, la etiqueta de la factura en vez de «Facturar» | En la rama `fase/gerencia-facturacion` (`19e62d9`, migración `20261016030000`; abajo) |
| 3.3 | Cobrar con comprobante: consumidor final o con datos; por encima del tope de consumidor final (50 USD, de la configuración) exige cédula o RUC; la reserva se factura al cobrarla, con el aviso | **En producción desde el PR #99 (20-oct)**, con 3.1 (migración `20261016020000`; abajo, con lo que queda) |
| 3.4 | Revertir un cobro con motivo de la lista, permiso «Revertir cobros y devolver dinero» y la contraseña de quien autoriza (todos, también el dueño; sin aviso al cliente); nunca con factura; el PATCH del cobro bloqueado | **En producción desde el PR #99 (20-oct)**, con 3.3. Humo: revertir el cobro de una venta con factura responde `has_invoice` |
| 4.3 | **Anticipo del 50 % de la reserva** | Pendiente. Mientras no exista, la reserva web paga el total por transferencia (1.7) |
| 4.4 | **El stock de una reserva se descuenta el día de la reserva** | Pendiente, aprobado por el dueño. Hoy se descuenta al reservar (D2 y su revisión de 1.7) |
| 9.1 | **Política y términos nuevos** | Pendiente: el dueño con el abogado. Incluye los términos que contradicen 1.7 (abajo) |

#### Traducción al guardar el plato (fila 2.4, 2026-10-15, en producción desde el PR #98)

**Pedido del dueño (plan de la fase 2, fila 2.4):** desaparecen los 24
campos de idiomas del editor (queda «Ver o corregir traducciones»
plegado); al guardar, el plato se traduce solo en la PC, con aviso de avance
y reintento; desde el celular, se traduce después al abrir el panel en la
PC; los nombres quedan en español; guardar los ingredientes ya no borra sus
traducciones.

**Qué se hizo** (detalle en `docs/20`, última sección, y `docs/02`):
- El editor guarda el español y cierra; en una computadora el plato entra a
  la cola del traductor del panel (`DishTranslationProvider`, un solo Web
  Worker por pestaña) y se traduce a los seis idiomas con un aviso en la
  esquina y «Reintentar». En un celular queda «traducción pendiente» y el
  panel abierto en una computadora lo traduce en segundo plano.
- Migración `20261015120000`: `menu_items.translations_auto` (qué hizo el
  traductor, con la huella del español, y qué corrigió el dueño, «manual»),
  `menu_items.translation_pending` con el disparador que la enciende cuando
  cambia el español, y `save_menu_item_components` que conserva las
  traducciones de los ingredientes (por id con el mismo nombre o por nombre)
  y valida las casillas antes del `::boolean`.
- Configuración → Idiomas y `npm run i18n:carta` siguen las mismas reglas:
  el nombre ya no se traduce y lo corregido a mano no se toca.
- En Menú, la etiqueta «sin English / +5» (que miraba el nombre) pasa a
  «traducción pendiente» o «revisar traducción» (un texto que el modelo no
  pudo traducir).

**Decisiones:**
- **Qué equipo traduce** (H10 no tenía criterio): Web Worker y WebAssembly,
  no un navegador automatizado (las e2e no descargan modelos), no un celular
  ni una tableta (incluido el iPad que se presenta como Mac y, desde la
  revisión, una pantalla táctil sin puntero fino aunque el agente diga
  escritorio), no con el ahorro de datos, y al menos 4 núcleos y 4 GB
  cuando el navegador lo dice. Configuración → Idiomas traduce
  en cualquier equipo porque lo pide el dueño a propósito.
- **«Pendiente» es una columna, no un cálculo en el navegador:** el panel
  pregunta solo por los pendientes en vez de bajar la carta al abrir cada
  pantalla, y la marca la pone la base (disparador), también para los
  scripts. La semilla y las migraciones no marcan.
- **Las traducciones anteriores a 2.4 se respetan** (no se sabe si fueron
  de H10 o a mano); si el dueño cambia ese español, se adoptan como
  automáticas y se rehacen. Vaciar un campo lo devuelve al traductor.
- **El editor no pisa al traductor:** sin tocar el plegable no manda
  traducciones; si las toca, exige que el plato no haya cambiado desde que
  lo abrió. El traductor guarda con la misma condición y vuelve a leer el
  plato si cambió.
- **Un texto que el modelo no pudo traducir no se reintenta solo** en cada
  apertura (los Opus son deterministas: saldría igual); queda en español,
  marcado, hasta que cambie el español, el dueño lo escriba o lo pida a
  propósito («Reintentar» o Configuración → Idiomas).
- La huella del español es FNV-1a de 32 bits calculada en el navegador: solo
  sirve para saber si el español cambió; la base valida la forma.
- La carta pública no recibe las marcas (`menu-loader.ts` las quita).

**Verificado en el worktree** (sin la base compartida): `typecheck`;
`lint` con 6 avisos (los de siempre; tope 13); `format:check`; 106
archivos y 890 pruebas unitarias (18 nuevas en `traducir-al-guardar.test.ts`,
`translate-carta.test.ts` reescrita y la de `missingTranslations` retirada); `i18n:check` (4 563 claves);
`dead-code`; escaneo de secretos; y la migración con
`scripts/sql/verificar-traducciones.sql` dentro de `begin … rollback` en el
Supabase local (los dos bloques pasan; con el cuerpo de H28 el bloque 1
falla con «la lechuga perdió su traducción»). **Sin correr** (otra sesión
usaba la base y la laptop): `verify:schema` §8u-bis, la e2e
`traducir-al-guardar.spec.ts`, `npm run build`, el presupuesto de
JavaScript de `rendimiento.spec.ts` y `npm run types:gen` (los tipos de
`menu_items` se escribieron a mano en el orden que genera la CLI). Tampoco
se probó con el modelo real: la cola se prueba con un traductor simulado.

**Revisión adversaria** (15 hallazgos, `revision-traducir.json`; detalle
en `docs/20`):
- **TR-01 (alto), corregido:** el refresco del traductor reiniciaba el
  editor abierto y borraba lo escrito. El borrador se arma al abrir
  (`use-menu-item-editor.ts`); una versión nueva del plato se mezcla en tres
  vías (lo no tocado toma lo nuevo, lo escrito queda) con un aviso; el
  traductor refresca solo Menú e Idiomas.
- **TR-02, corregido:** una traducción de más de 600 letras (o una columna
  de más de 8 000) hacía fallar el guardado y trababa la cola para siempre.
  Ahora no se manda (queda «no se pudo»), y un plato que no se puede leer o
  guardar no corta la cola: los demás siguen y el aviso nombra el plato con
  un mensaje que corresponde (un check de la base pide acortar a mano). El
  editor limita descripción y combo a 600 y aviso a 160.
- **TR-03, corregido:** el conflicto no tenía salida. Ahora relee el plato,
  mezcla lo escrito sobre lo nuevo y deja el editor abierto para volver a
  guardar.
- **TR-04, corregido:** un worker caído dejaba el traductor colgado hasta
  recargar. Se termina y el reintento levanta otro; dos minutos sin noticias
  del worker cuentan como caída; el aviso se puede cerrar siempre.
- **TR-05, corregido:** `i18n:carta` guardaba la copia vieja de cada plato.
  Ahora guarda con `updated_at` y, si cambió, relee y rehace la mezcla
  sobre lo nuevo (lo «manual» queda).
- **TR-06, corregido:** una tableta Android o un celular en «Sitio de
  escritorio» pasaba por computadora. Ahora una pantalla táctil sin puntero
  fino no traduce sola, ni el modo de ahorro de datos.
- **TR-07 a TR-14 (bajos), corregidos:** el reintento a pedido existe
  («Reintentar» y Configuración → Idiomas reintentan lo que el modelo no
  pudo y lo cuentan); la función de ingredientes es todo o nada y no da
  errores 500 (alérgenos que no son lista, clave de capa, alérgenos
  repetidos); el aviso es accesible (región viva siempre montada, el
  porcentaje en un `progressbar`, el error como `alert`); la e2e oculta
  `navigator.webdriver` para probar de verdad el equipo chico; la condición
  de `updated_at` tiene prueba en SQL y en `verify:schema` y el aviso cuenta
  los platos que cambiaron mientras se traducían; los ~60 editores no se
  redibujan con cada avance (dos contextos); una sola pestaña traduce por
  vez (`navigator.locks`).
- **TR-15 (bajo), decidido:** `translations_auto` y `translation_pending`
  siguen legibles por la API; la razón está en `docs/02`.

Verificado después de la revisión, en el worktree: `typecheck`; `lint` con
5 avisos (uno menos: el efecto viejo de `MenuItemForm`); `format:check`; 107
archivos y 904 pruebas unitarias (`traducir-revision.test.ts` nueva y
`translate-carta.test.ts` con los conflictos del script); `i18n:check` (4 571
claves); `dead-code`; escaneo de secretos; y la migración con
`verificar-traducciones.sql` (tres bloques) dentro de `begin … rollback` en
el Supabase local: pasan; con el cuerpo de `05d6b08` el bloque 1 falla con
«una fila inválida dejó escrita la anterior». Siguen **sin correr**
`verify:schema` §8u-bis, las e2e y `npm run build`.

**Antes de publicar** (con permiso del dueño, en este orden):
1. `npm run ci:local` en verde (incluye `verify:schema` §8u-bis, la SQL
   `verificar-traducciones.sql`, los tipos contra las migraciones y las e2e
   con `traducir-al-guardar.spec.ts` y `rendimiento.spec.ts`).
2. **Respaldo** local de producción (`antes-traducir-al-guardar`; `docs/08`).
3. **La migración `20261015120000`** (va después de `20261015110000`). Es
   expand: columnas con valor por defecto y la misma firma de
   `save_menu_item_components`. La web publicada sigue funcionando: deja
   de borrar las traducciones de los ingredientes y la base empieza a marcar
   pendientes que nadie desmarca hasta la web nueva; la carta publicada manda
   las dos columnas en su HTML hasta entonces. Conviene publicar la web
   enseguida.
4. **La web** (fusionar el PR: Vercel publica `main`).
5. **Comprobar** en la PC del dueño: crear un plato de prueba con
   descripción y ver el aviso «Traduciendo… al francés» y las traducciones en
   «Ver o corregir traducciones» (la primera vez descarga unos 680 MB);
   guardarlo desde el celular y ver «traducción pendiente», y que al abrir el
   panel en la PC se traduce solo. Borrar el plato de prueba.
6. **Decisión del dueño:** los nombres que H10 tradujo solos en producción
   siguen guardados (el diagnóstico vio «Piña Lamb» → «Pineapple, not further
   worked than hot-rolled»). Se quitan plato por plato en el plegable o con
   un script y su permiso.


#### 2.1 · Base para celular y tableta (2026-10-15, en producción desde el PR #97)

**Pedido del dueño (plan de la fase 2):** «Ninguna ventana atrapa el
desplazamiento del fondo. El botón de seguir, siempre a la vista (carrito,
pago, nueva orden del panel). Zona segura del iPhone. Botones de al menos
44 px. Letra de 16 px en los campos. Las tablas del panel se deslizan de lado.
El aviso de bienvenida y la barra «Abrir pedido» ya no tapan nada. En tableta
vertical, el menú del panel puede abrirse como cajón». Visto en su iPhone el
14-oct: el aviso tapaba las tarjetas del tipo de pedido en `/pedido` y la
barra «0 items · Abrir pedido» tapaba el pie del mapa de entrega.

**Diagnóstico (leyendo el código):** cada ventana bloqueaba el fondo a su
manera o no lo bloqueaba (`Navbar` y `Sidebar` ponían `overflow: hidden` en el
`body`, que el iPhone no respeta; el selector de plato fijaba el `body` sin
contar ventanas anidadas y volvía con animación; el carrito, el checkout,
«Facturar» y `ui/Dialog`, nada); varios `Dialog` no tenían alto máximo y en
un celular bajo el botón quedaba fuera; en «Nueva orden» del celular los dos
botones de guardar quedaban debajo de la carta, fuera de la ventana; el
carrito no desplazaba la forma de pago ni las notas, así que con las alergias
abiertas «Continuar» se salía; el relleno que dejaba `/pedido` para la barra
no alcanzaba entre 768 y 1023 px (tableta vertical) y no contaba el pie de la
página; el aviso iba arriba en el celular; textos de 12 a 15 px en los campos
(el iPhone acerca la página al enfocarlos; «Nuevo gasto» y el editor del plato
fijaban 15 px); botones de 28 a 40 px; 19 tablas del panel sin caja que se
desliza.

**Hecho** (el patrón y los inventarios, en `docs/07`, «Celular y tableta»):
- **Bloqueo del fondo único:** `useScrollLock` (`lib/use-scroll-lock.ts`, la
  lógica en `lib/scroll-lock-pure.ts`), con contador para ventanas anidadas,
  la posición guardada, `scrollbar-gutter` en la PC y la vuelta sin animación.
  Lo trae `ui/Dialog` (12 componentes desde la revisión, con el cajón del
  panel) y lo llaman las 6 ventanas propias; las que el ancho esconde lo
  piden con `useOpenWhileShown`. `useBodyScrollLock` del selector de plato se
  borró.
- **`ui/Dialog`:** alto máximo `--ojo-dialog-max-h` (92 % del alto visible,
  `dvh`), desplazamiento propio y la barra de inicio del iPhone libre en la
  hoja. «Nueva orden» pasa a `Dialog` (foco, Esc y título para el lector de
  pantalla) con el pie del total y los botones siempre a la vista, y sus
  textos a `admin.new_order.*`; «Nuevo gasto» e «Inventario → Nuevo item»
  tienen pie fijo.
- **Carrito y pago:** el carrito desplaza líneas, forma de pago y notas, y
  deja el total y «Continuar» en un pie fijo (en el celular y en el carrito
  pegado de escritorio, que ya no pasa del alto de la pantalla); el checkout
  lleva «Continuar al pago» y «Confirmar pedido» con el total en un pie fijo
  (`CheckoutFooter`). Los botones de cantidad del carrito tienen nombre.
- **Zona segura:** `viewportFit: "cover"` y `--ojo-safe-*` en las barras de
  arriba (web y panel), la barra «Abrir pedido», los pies, las hojas, los
  cajones y el `body`.
- **Toque y campos** (solo con `pointer: coarse` o bajo 768 px): 44 px de alto
  (44 × 44 en los botones de solo icono) y campos de 16 px, desde
  `globals.css`; nada cambia en la PC.
- **Tablas:** `components/admin/TableScroll.tsx` en las 16 que no se
  deslizaban: si la tabla no cabe, la caja es una región con el nombre de esa
  tabla que se enfoca con Tab; si cabe, nada. Las otras 34 ya tenían su caja;
  quedan tres a propósito (una en línea y dos hojas para imprimir).
- **Aviso y barra:** el aviso va abajo en todos los tamaños, encima de la
  barra, y publica su alto; la página reserva barra + aviso al final y
  `scroll-padding-bottom` evita que lo enfocado quede debajo; la barra se
  aparta mientras se escribe en un campo (`useEditingField`).
- **Panel en tableta vertical:** bajo 1024 px el menú es un cajón con barra
  arriba (antes, a 820 px el menú fijo se comía 256 px de ancho). No toca las
  pestañas de las secciones.

**Pruebas:** `tests/unit/celular-tableta.test.ts` (42 casos: el bloqueo con un
doble del documento, los cortes de ancho, cuándo se desliza una tabla, qué
campos apartan la barra y guardias sobre el código: ventanas, ventanas que el
ancho esconde, enlaces del cajón, tablas, medidas, el carrito pegado y la
alternativa sin `:has()`). `tests/e2e/celular-tableta.spec.ts` (desde el
20-oct, en cuatro teléfonos, 320 × 568, 360 × 800, 390 × 844 y 430 × 932,
porque el dueño pidió «cualquier teléfono, no un modelo»; en 820 × 1180 y
1180 × 820, táctiles, y en 1366 × 768 con ratón; sin esperas fijas): sin desplazamiento lateral en inicio, carta, `/pedido`,
Órdenes, Caja e Inventario; el aviso no tapa las cuatro tarjetas del tipo ni
la barra (centro y cuatro bordes); al final de `/pedido` ni la barra ni el
aviso tapan el pie; el selector de plato, el carrito, «Nueva orden» y el cajón
del panel dejan el fondo quieto (rueda incluida, sin nada que desplazar) y,
después de comprobar que la página bajó, la devuelven a su altura; la rueda
baja la carta de «Nueva orden»; «Agregar», «Continuar al pago», «Confirmar
pedido» (sin confirmar), «Guardar (preparando)», «Cobrar y guardar» y
«Agregar» de Inventario caben enteros en la pantalla; el carrito pegado no
queda bajo el aviso ni se mueve con el pago abierto; con puntero táctil (las
tres medidas) campos de 16 px y botones de 44 px, y con ratón conservan su
tamaño; la barra y el aviso se apartan al escribir la dirección; el menú del
celular, la hoja del carrito y el cajón se cierran al girar y liberan el
fondo; el cajón es una ventana con foco, Esc y retorno del foco, y «Mi ficha»
y el logo lo cierran y abren la página nueva arriba. `pedidos.spec` y
`mapa.spec` ubican «Nueva orden» por su título de ventana, y
`cerrar-sesion.spec` el cajón por su nombre («Administración»). No crean
datos.

**Revisión adversaria (2026-10-15):** 14 hallazgos (0 altos, 3 medios y 11
bajos), todos corregidos:
- **Medios.** (CT-01) El bloqueo dependía solo de `open`, y el menú del
  celular, la hoja del carrito y el cajón se esconden por ancho: al girar el
  iPhone o agrandar la ventana con uno abierto, la ventana desaparecía y la
  página quedaba congelada. Ahora bloquean con `useOpenWhileShown` (media
  query del mismo corte, `lib/breakpoints-pure.ts`) y se cierran al cruzarlo.
  (CT-02) «Mi ficha» y el logo del cajón no lo cerraban: el bloqueo seguía
  durante la navegación y al liberar llevaba la página nueva a la altura de la
  anterior. Todo enlace del cajón lo cierra, el cajón se cierra con cualquier
  cambio de ruta y el bloqueo no vuelve a la altura vieja si la ruta cambió.
  (CT-03) El alto máximo del carrito pegado no descontaba el aviso de
  bienvenida: en una tableta horizontal, «Continuar al pago» quedaba debajo
  del aviso. `--ojo-cart-max-h` resta `--ojo-notice-space`.
- **Bajos.** (CT-04) El `overflow: hidden` en el `body` hacía saltar fuera de
  la pantalla lo pegado (comprobado en Chromium: el carrito pasaba de 96 px a
  −1404 px); va solo en el `<html>`. (CT-05) El cajón pasa a `ui/Dialog`
  (variante `drawer`). (CT-06) El aviso se aparta mientras se escribe, como la
  barra. (CT-07) Alternativa sin `:has()` con la marca `data-order-bar-page`.
  (CT-08) La hoja del carrito deja libre la zona segura de los lados.
  (CT-09) `TableScroll` es región y parada de Tab solo si la tabla no cabe,
  con un nombre propio por tabla (`label` obligatorio; la clave genérica
  `admin.table_scroll.label` se borró y entra
  `admin.accounting.generate.entry_lines`) y sin bordes redondeados.
  (CT-10) El JSDoc de `CheckoutFooter` ya no promete el pie a la vista con el
  teclado abierto, y la regla de 44 px pesa 0 de verdad (el `:not()` también
  va en `:where()`). (CT-11 a CT-14) La e2e: sin esperas fijas, selectores
  por rol y nombre, restauraciones que primero comprueban que la página bajó
  (un relleno alarga las páginas del panel), la rueda comprueba su efecto, la
  revisión de «tapado» mira el centro y los cuatro bordes, y la rama
  `pointer: coarse` se prueba en las tabletas, con el caso inverso en la PC.
  Una parte de CT-14 no se sostenía: con Playwright 1.64 y Chromium,
  `hasTouch: true` **sí** hace que se cumpla `(pointer: coarse)`, y el
  `Emulation.setEmulatedMedia` con `pointer` que proponía la revisión no
  tiene efecto (probado con una página mínima); por eso la prueba usa
  `hasTouch` y lo confirma antes de medir.

**20-oct, al juntarla con `main` (la 2.2 ya publicada) y correr
`npm run ci:local`:** todo en verde (SQL, `verify:schema` 2080/2080 y build)
salvo 13 de 201 e2e, todas de esta fila o de la 2.2, que nunca habían corrido
juntas. Cuatro eran fallas reales y quedaron arregladas:
- Inventario y Menú se deslizaban de lado hasta 430 px: su grilla sin
  columnas se estiraba a la tarjeta más larga (374 px). Ahora `grid-cols-1`.
- En 320 px la barra de arriba del panel se pasaba 3 px: ahí muestra solo el
  emblema.
- Un enlace del cajón abría la página nueva bajada 76 px, con el título bajo
  la barra fija: el cajón se cierra antes de que cambie la ruta, el fondo
  volvía a la altura vieja y Next.js bajaba la página nueva. Ahora el enlace
  llama a `forgetScrollPosition()`.
- En 320 × 568 el aviso de bienvenida tapaba «A domicilio» y «Reserva»: en
  pantallas de 40rem de alto o menos, la barra «Abrir pedido» se aparta
  mientras se ve el aviso.

Las otras tres eran de las pruebas: en la PC hay dos «Ordenar» en la barra (el
del menú y el botón dorado); en tableta, Playwright subía la página para
hacer clic en «Nueva orden» bajo la barra fija antes de medir el bloqueo
(ahora `dispatchEvent`); y con el cajón, Configuración en tableta vertical
vuelve a filas (`pestanas.spec`).

**Antes de publicar:**
1. ~~Correr las e2e en `npm run ci:local`~~ (hecho el 20-oct; arriba).
2. Mirar en el iPhone del dueño: el aviso abajo, la barra que se aparta al
   escribir, el carrito y el checkout con el teclado abierto, «Nueva orden» y
   la tableta vertical del panel.
3. Revisar a ojo en una tableta táctil las pantallas densas del panel: con
   44 px por botón las filas de chips y de tablas crecen.

**Queda pendiente:** el editor del plato (`MenuItemForm`, otra rama) todavía
no bloquea el fondo ni tiene pie fijo; los cuadros cortos del panel
(confirmación, sucursales, reautenticación) desplazan su contenido entero en
vez de tener pie fijo; el teclado del iPhone puede tapar el pie de una hoja
(no se mide `visualViewport`); el menú del celular, la hoja del carrito, el
checkout, «Facturar» y la contraseña temporal bloquean el fondo pero todavía
no atrapan el foco ni cierran con Esc (pasan a `ui/Dialog` cuando se partan,
regla F2); no se prueba en Firefox ni en WebKit.

#### 3.1 · El envío al SRI, automático e inmediato al cobrar (2026-10-15, rama `fase/sri-inmediato`; en producción desde el PR #99, 20-oct)

**Texto de la fila, decidido por el dueño:** «Base del envío: automático e
inmediato al cobrar. El reloj automático queda de respaldo cada minuto (hoy,
cada 5) y reintenta como máximo cada 15 minutos (hoy, hasta cada 6 horas).
Toda venta cobrada se factura sola, también a consumidor final (hoy no). Si
una venta no se puede facturar, queda a la vista como "Venta cobrada sin
comprobante". Permisos nuevos "ver facturas" y "enviar facturas"; la base de
datos impide que quien cobra en caja envíe.» El envío automático sale solo al
confirmarse el pago. Es la pieza P1 del diseño técnico del bloque 3 (las
siguientes: 3.2 Gerencia → Facturación, 3.3 y 3.4 cobrar con comprobante y
revertir con motivo, 3.5 cancelar y corregir). Decisión D44.

**Hecho** (detalle en `docs/02`, «Envío inmediato al SRI», `docs/22` §3.1,
§3.2, §3.8 y §4.4, y `docs/03`, «Factura automática e inmediata al cobrar»):
- **Migración `20261016010000`:** los permisos `invoices.view` e
  `invoices.send` (área `invoices`, ningún rol del sistema los trae);
  `electronic_invoices.claimed_until`, `sent_at` y `rejected_at`; el origen y
  el actor de cada intento; la tabla `uninvoiced_sales` con su resolución
  automática; `orders_auto_invoice` v2 (toda venta cobrada, salvo canceladas
  y la semilla) con el envío inmediato (`sri_dispatch_now` → `jobs_post`, una
  petición de `pg_net` por transacción); la cola sin duplicados
  (`sri_claim_invoices`, `sri_due_invoices` v2 y `record_invoice_result` v3
  monotónica); `sri_retry_delay` con tope de 15 minutos; la separación de
  funciones (`invoice_send_allowed`, `sri_send_authorize` v2,
  `sri_queue_authorize`, `prepare_invoice` v4 y `save_role`, que rechaza un
  rol que junte «enviar facturas» con cobrar o con la caja); la lectura con
  `invoices.view`; y `sri-dispatch` cada minuto con `cron.alter_job`.
- **Edge Function `sri-invoices`:** reserva cada factura de una en una,
  justo antes de tocarla (`process_queue` hasta 10; `send` responde «se está
  enviando» si otro proceso la tiene), suma `send_pending` («enviar todo lo
  pendiente»: hasta unos 25 s, `{processed, remaining, stalled}`), anota el
  origen y quién lo pidió en cada intento, «no se pudo firmar» vuelve a la
  cola con espera, y `retryDelayMinutes` con tope de 15 (`queue.ts`, puro, con
  sus pruebas).
- **Textos:** las etiquetas de los dos permisos y del área (Gerencia →
  Roles), la tarea `sri-dispatch` («respaldo») y «Cada minuto» en
  Configuración → Automatizaciones (es y en a mano; los otros cinco, copia del
  inglés).
- **Pruebas:** `scripts/sql/verificar-sri.sql` §6–§8 y
  `verificar-automatizaciones.sql` §3, corridas en el Supabase local dentro de
  una transacción deshecha sobre la migración (también la migración dos veces
  seguida); seis mutantes (tope de 6 horas, reserva que no mira lo reservado,
  resultado no monotónico, solo con datos de factura, una petición por cobro,
  cancelar que no resuelve) detectados. `verify:schema` §8o: los casos de 3.1
  escritos (sin correr; abajo). Unitarias: `sri-xml.test.ts` (las gemelas TS ↔
  SQL de la espera y de los orígenes, `queue.ts`), `automatizaciones.test.ts`
  (cada minuto) y `roles-y-permisos.test.ts` (33 claves y las áreas).

**`verify:schema` §8o, casos nuevos (escritos, sin correr):** sin RUC el cobro
no falla y deja la venta sin comprobante; cuatro cobros simultáneos se
facturan solos sin huecos; la factura 07 de un cobro queda en la cola; el
tope a consumidor final (igual pasa; un centavo más, venta sin comprobante
con el mensaje del tope) y `add_billing_to_order` + `prepare_invoice` la
resuelven; el rol mixto se rechaza, el encargado de caja con «enviar
facturas» por otro rol recibe `forbidden` (RPC y Edge Function, también
`send_pending`), «ver facturas» lee facturas y ventas sin comprobante y no
envía, el empleado no lee nada; tras 8 cortes la espera es de 15 minutos;
`sent_at`, el origen «manual» y el actor; un intento tardío no saca a la
factura de autorizada; dos `process_queue` a la vez no toman la misma
factura; y `send_pending` responde `{processed, remaining}`. Se ajustaron los
casos viejos que cobraban y luego llamaban a `prepare_invoice` (ahora la
factura sale sola): las cuatro simultáneas, el tope, el decreto del 8 % y la
mesa de H27 (nace sin cobrar).

**Publicado el 20-oct (PR #99), con P2.** Lo que pedía esta lista: (1) `ci:local`
completo (ver la fila 3.3); (2) en producción `module_facturacion` está encendido
por la entidad de pruebas del SRI y la entidad del restaurante no tiene emisor:
sus ventas cobradas quedan como «venta cobrada sin comprobante», sin enviar nada
(desde el 11-oct no hay ventas reales en el sistema, solo pruebas); (3) el dueño
respondió el 15-oct que no hay otra caja (`docs/39` §5); (4) migración y función
desplegadas seguidas, a las 16:47. El texto original:

**Antes de publicar:**
1. `npm run ci:local` en verde (B10: trae migración, SQL y Edge Function).
2. **Lectura de producción, con permiso del dueño:** ¿`module_facturacion`
   está encendido? Si lo está, desde esta migración **cada cobro** numera una
   factura de pruebas que queda en cola (sin firma real, un intento cada 15
   minutos). Conviene apagarlo hasta la firma real (fila 9.4) o decidirlo con
   el dueño.
3. Pregunta al dueño (bloque 3, pregunta 1): ¿el local ya factura con otra
   caja, el Facturador SRI o un talonario? Si sí, facturaría dos veces.
4. **Orden: primero la migración, después la Edge Function `sri-invoices`.**
   La función nueva llama a `sri_claim_invoices` y `sri_queue_authorize`, que
   no existen sin la migración. La vieja sigue andando con la migración nueva
   (no manda el origen y no reserva, así que mientras tanto puede haber un
   envío doble), así que el hueco entre los dos pasos debe ser corto.

**Revisión adversaria (9 hallazgos: 0 altos, 4 medios, 5 bajos; todos
corregidos en la misma migración, que no está en producción):**
- **P1-01 (medio) · la semilla se eximía por un dato del navegador.** La marca
  `client_ref` de la semilla la acepta `create_order` de cualquiera, y la
  semilla la necesita así (crea los pedidos web como invitado:
  `scripts/sembrar-demo.mjs` y `lib/demo/run.ts`), así que rechazarla en
  `create_order` rompería la semilla. Ahora `orders_auto_invoice` exige
  además señales del servidor: el cobro lo registra el dueño (`is_admin()`)
  al crear el pedido ya cobrado, o en el mismo cambio que le fija su fecha
  real (`created_at`, que solo el dueño cambia; lo hace `finalPatch`).
  «Cobrar» del panel nunca cambia la fecha: un pedido con la marca puesta a
  mano se factura (lo cobre el dueño, el personal o nadie con sesión).
- **P1-02 (medio) · reactivar un pedido cobrado no lo facturaba.** El
  disparador mira también el estado (`AFTER INSERT OR UPDATE OF
  payment_status, status`, con `WHEN (new.payment_status = 'pagada')`) y la
  función sigue al pasar de `cancelada` a otro estado con el pago en
  `pagada`: factura, o reabre la venta sin comprobante.
- **P1-03 (medio) · la reserva no cubría la tanda.** La Edge Function reserva
  de una en una, justo antes de procesarla (cada paso renueva los 2
  minutos), y mira el estado antes de firmar: una autorizada o anulada nunca
  vuelve a salir (`canSend` en `queue.ts`). Se corrigió el «nunca» de
  `docs/22` y `supabase/README`: la garantía vale mientras la reserva esté
  vigente.
- **P1-04 (medio) · sin tiempo límite al SRI.** Recepción y autorización
  cortan a los 20 s (`SRI_TIMEOUT_MS` en `soap.ts`) y el intento queda como un
  corte con su espera («El SRI no respondió en 20 s»); el correo por HTTP
  también corta a los 20 s (`EMAIL_TIMEOUT_MS`) y su fallo ya no se anota
  como un corte del SRI. Dos llamadas caben en la reserva (prueba unitaria).
- **P1-05 (bajo) · el envío inmediato no apuntaba a su factura.**
  `sri_dispatch_now(factura)` manda `invoice_ids`; el firmador la reserva
  primero y solo ella sale con origen «cobro»; el resto de la tanda, como la
  cola de respaldo («reloj»).
- **P1-06 (bajo) · `send_pending` no terminaba.** Una tanda se para tras un
  corte (`stalled: true`) y `remaining` cuenta solo lo que se puede enviar
  ahora (`due` de `sri_queue_authorize`, que además lista primero eso). La
  cola tampoco empieza otra factura pasados 20 s (`QUEUE_BUDGET_MS`, por debajo
  de los 30 s que espera `pg_net`).
- **P1-07 (bajo) · «Facturar» con factura.** Órdenes trae los comprobantes
  del pedido (número y estado; la RLS solo los da a quien ve facturas) y, con
  factura, muestra «Factura 001-… · estado» en vez del botón (3.2 lo pasa a
  la cabecera).
- **P1-08 (bajo) · errores silenciosos.** Si la base no puede reservar, la
  respuesta es `server_error` («No se pudo reservar la factura…») y no «se
  está enviando»; si no guarda un resultado, queda en el registro de la
  función (solo el código); `FORBIDDEN` lleva `message`.
- **P1-09 (bajo) · la prueba del tope de 50 no podía fallar.** Siembra 61
  facturas y comprueba 10 por defecto y 50 de tope; un caso nuevo vence la
  reserva de la segunda de una tanda y comprueba que vuelve a la cola.
- **Pruebas:** `verificar-sri.sql` §6–§8 con los casos nuevos (la factura en
  la petición, la reserva vencida, nunca una autorizada, `due` y el orden de
  «enviar todo lo pendiente», la semilla con y sin señales del servidor,
  cobrar-cancelar-reactivar), corrido en el Supabase local dentro de una
  transacción deshecha, con la migración dos veces seguidas; nueve mutantes
  (la marca sola exime, solo `is_admin` sin la fecha, el disparador solo del
  cobro, la función sin reactivar, la petición sin su factura, `due` que
  cuenta lo que espera, la lista sin orden, sin tope de 50 y la reserva que
  entrega una autorizada) detectados. `verify:schema` §8o (escritos, sin
  correr): «Cobrar» de un pedido con la marca lo factura y el cobro de la
  semilla no; cobrar, cancelar y reactivar reabre la venta sin comprobante;
  `send_pending` con `remaining`, `stalled` y una segunda vuelta que no
  repite. Unitarias: tiempo límite, `cutOutcome`, `canSend`, `dispatchIds`,
  `fillTrigger`, `keepGoing`, la reserva frente a dos tiempos límite, el
  correo colgado y `salesInvoiceOf`.
- **Funciones redefinidas otra vez** (para quien rebase encima):
  `orders_auto_invoice`, `sri_dispatch_now` (ahora con `p_invoice uuid`; se
  borra la versión sin parámetros), `sri_queue_authorize` y el disparador
  `trg_orders_auto_invoice`. `create_order` no cambia.

**Queda (siguientes piezas):** Gerencia → Facturación con la lista, «Emitir
comprobante» y «Descartar» (3.2), que es donde la venta cobrada sin
comprobante se ve en el panel; hoy solo está en la base. El cobro con
comprobante (pedir los datos por encima del tope antes de cobrar), revertir
con motivo y bloquear el PATCH directo del cobro (3.3 y 3.4: hecho en la
rama `fase/cobro-con-huella`, abajo). La purga de
`cron.job_run_details` (con el reloj cada minuto, unas 525 000 filas al año;
`docs/08`).

#### 3.2 · Gerencia → Facturación electrónica (2026-10-20, rama `fase/gerencia-facturacion`)

**Qué pidió el dueño (fila 3.2):** ver en un solo lugar, en Gerencia, qué
facturas salieron al SRI, cuáles faltan y cuáles hay que corregir, con el
color de su urgencia; las ventas cobradas sin comprobante; y un botón para
mandar lo pendiente. Es la pieza P3 del diseño técnico del bloque 3
([`docs/39`](../39-bloque-3-sri-y-cancelaciones.md)).

**Hecho** (detalle en `docs/22` §4.5 y `docs/02`, «Gerencia → Facturación
electrónica»):
- **Migración `20261016030000`:** `invoices_list` (6 grupos, filtros en la
  URL, conteos, de 50 en 50, la urgencia y los últimos 10 intentos),
  `invoice_urgency` (interna; 5 y 60 minutos, 24 h para corregir con rojo a
  las 6, 24 h una solicitud), `order_invoice_badge` (número y estado para
  todo el personal, sin datos del comprador), `dismiss_uninvoiced_sale` y
  `prepare_uninvoiced`; notas de crédito, descartar solicitudes y datos de
  factura pasan a quien puede enviar al SRI (`invoice_send_allowed`), y la
  nota de crédito sale en el acto.
- **Pantalla `/admin/gerencia/facturacion`:** la abren el dueño, «ver
  facturas» o «enviar al SRI» (la base vuelve a decidir: la caja recibe
  `forbidden`). «Confirmar envío al SRI» manda de tanda en tanda hasta 100
  facturas por clic y aclara que no es una aprobación previa.
- **Órdenes:** sin «Facturar» ni la prop `billing`; la etiqueta de la
  factura en la cabecera de la tarjeta. **Configuración → Facturación:** sin
  la lista de facturas ni las notas de crédito, con un enlace.
- **Textos:** `admin.invoicing.*` y `admin.management.nav.invoicing` (es y en
  a mano; los otros cinco idiomas en `copia_en`).
- **Pruebas:** `ci:local` completo en verde (11/11 pasos; e2e 206/206 con la
  nueva `facturacion-gerencia.spec.ts`), `verify:schema` 2181/2181 (3 casos
  nuevos en §8o y 5 filas en la matriz) y `npm run check` (1049 unitarias, 7
  nuevas en `facturacion-gerencia.test.ts`).

**Decisión tomada al construir:** la lista también la ve quien puede enviar
al SRI aunque no tenga «ver facturas» (la pestaña se abre con cualquiera de
los dos y quien envía tiene que ver qué falta); a la caja no, aunque tenga
«enviar» por otro rol.

**Antes de publicar:** `ci:local` completo (B10, trae migración); respaldo;
aplicar la migración **antes** que la web (la web nueva pide
`order_invoice_badge`, y sin ella Órdenes da error).

#### 3.3 + 3.4 · Cobrar con comprobante; revertir con motivo, permiso y contraseña (2026-10-15, rama `fase/cobro-con-huella`; en producción desde el PR #99, 20-oct)

**Lo que decidió el dueño** (filas 3.3 y 3.4, R35; respuestas del 15-oct,
tarde):
- todos, también el dueño, dejan rastro al revertir un cobro: quién fue, con
  su contraseña confirmada hace menos de 5 minutos, y un motivo de la lista;
- sin aviso al cliente;
- autoriza solo el dueño, hasta que asigne el permiso en Gerencia → Roles;
- la reserva se factura al cobrarla, y el cuadro advierte que a consumidor
  final no se anula.

Es la pieza P2 del diseño técnico del bloque 3, sobre la rama de 3.1
(`fase/sri-inmediato`). Decisión D45.

**Hecho** (detalle en `docs/03`, «Cobrar y revertir», y `docs/02`):
- **Migración `20261016020000`:**
  - el permiso `payments.refund`;
  - el catálogo `order_action_reasons`, con los motivos de todas las acciones
    del bloque, y `order_events.reason_code`;
  - `confirm_payment` (el comprobante, el tope de consumidor final leído de
    la configuración y la factura en la misma transacción, con su número);
  - `revert_payment` (motivo, permiso, `recent_password_auth` y nunca con
    factura);
  - el guardián `orders_action_guard` (por PATCH nadie cambia el cobro,
    tampoco el dueño; la semilla queda exenta solo con la marca más el
    dueño que fija la fecha real en el mismo cambio, la regla de
    `orders_auto_invoice`);
  - `log_order_event` v4;
  - `get_payment_options` v2 (`invoicing_on`, `final_consumer_cap`);
  - `create_order` con la sección 3b (`billing_required`).
- **Panel:**
  - el cuadro «Cobrar» en Órdenes (y en el historial, que abre la misma
    tarjeta) y en «Nueva orden» al cobrar en caja: forma de pago,
    consumidor final o factura, el tope, el aviso de que a consumidor final
    no se anula y el de la reserva;
  - «Revertir pago» con motivo, nota y quién autoriza (`AuthorizeFields`,
    `withAuthorizer` en un cliente aparte; el código, si la cuenta tiene
    app);
  - un pedido con factura dice su número y no ofrece «Revertir» ni
    «Facturar»;
  - la bitácora nombra «Revirtió un cobro» con su motivo.
- **Web:** el primer paso del checkout no deja elegir consumidor final por
  encima del tope (`checkout.billing_required_over_cap`, siete idiomas a
  mano).
- **Pruebas corridas:**
  - `scripts/sql/verificar-reautenticacion-pedidos.sql` (nueva, en
    `suite.json`) y los humos, en el Supabase local dentro de una
    transacción deshecha sobre las migraciones de P1 y P2 (la de P2 dos
    veces seguidas, también sobre las correcciones de 3.1 en `bb79bba`); ocho mutantes detectados;
  - `verificar-sri`, `-inventario`, `-ordenes-historial`, `-personalizacion`
    y `-automatizaciones`, en verde con P2;
  - unitarias nuevas `motivos`, `authorize` y `cobro`; `roles-y-permisos`
    con 34 claves y `errores-sql` con los códigos nuevos.
- **Migrados a las RPC** (cobraban o revertían por PATCH): `verify:schema`
  §5 (`paid_at`), Marketing H19 y H20, §8l (el permiso temporal), §8n (el
  cobro en efectivo con turno), §8o (`pay` y la clienta con factura), G06 y
  §8z; las e2e `ordenes.spec.ts` (revertir desde el historial) y
  `envios.spec.ts`. Los scripts SQL ya cambian `orders` como postgres y no
  pasan por el guardián. La semilla de demostración no cambia: su
  `finalPatch` ya fija la fecha real junto con el cobro.
- **Nuevos, escritos sin correr:** `verify:schema` §8u2 (la contraseña de 6
  minutos, la sesión firmada que no existe, la cerrada, los motivos, el
  evento y la bitácora, la semilla y el PATCH normal en 403), los casos
  nuevos de §8l, §8n y §8o (el tope en el borde, `has_invoice` y el 10 % de
  servicio) y la e2e `cobro.spec.ts`.

**Revisión adversaria de P2 (20-oct, 12 hallazgos, todos corregidos en la
rama; las dos migraciones se editaron en su lugar porque no están en
producción):**
- **P2-01:** `client_ref` ya no cambia por la API (el guardián mira también
  esa columna y la rechaza antes de la exención de la semilla), y la
  exención exige que el pedido no tenga factura. `orders.created_by` no
  entra en la regla: la semilla web se crea como invitado (sin autor) y el
  dueño puede cambiar esa columna por PATCH, así que no probaría nada.
- **P2-02:** sin INSERT directo en `orders` ni `order_items` (se borran las
  policies del dueño y se revoca INSERT a `anon` y `authenticated`). Nada del
  repositorio lo usaba.
- **P2-03:** `verificar-reautenticacion-pedidos.sql` siembra en cada
  transacción el emisor, el establecimiento y el punto de emisión
  (`pg_temp.billing_ready`, copiada de `verificar-sri.sql`: `ci:local` pasa
  cada archivo por la entrada estándar de psql, donde `\ir` no encuentra el
  archivo compartido).
- **P2-04:** `cobro.spec.ts` siembra con las RPC del dueño lo que necesita
  para facturar y lo deja como estaba (lo que el dueño no puede borrar, con
  service_role y el secreto local, como `rrhh.spec`); la CI corre las e2e con
  un solo worker (`playwright.config.ts`).
- **P2-05:** 13 y 10 nueves no valen como cédula ni RUC de una factura con
  datos (`is_valid_billing_id` y `lib/validation.ts`; D23 sigue: sin
  provincia ni algoritmo para el RUC).
- **P2-06:** una sola regla del tope: `sri_invoice_amount` calcula el importe
  de la factura con la cuenta de `prepare_invoice` (con el recargo de
  servicio); la usan `create_order` (sobre las líneas que ya calculó),
  `confirm_payment` y el cuadro (`sri_order_invoice_amount`). La venta de
  48 USD con el 10 % pide los datos en el acto.
- **P2-07:** el cuadro «Cobrar» de la tarjeta lee `get_charge_rule` (el tope
  de la sucursal del pedido y el importe de su factura); la web y «Nueva
  orden» siguen con el de la principal.
- **P2-08:** `prepare_invoice` bloquea el pedido antes de mirarlo.
- **P2-09:** los campos de quien autoriza no se guardan en el navegador de la
  caja (`autoComplete` `off` y `new-password`, `name` propio, sin gestores de
  contraseñas) y una línea pide no guardarla (`admin.orders.authorize.no_save`,
  español e inglés a mano, los otros cinco con la copia del inglés).
- **P2-10:** `create_order` 3b exime solo la semilla del dueño; la semilla web
  reintenta con los datos de factura de prueba (`DEMO_TEST_BILLING`, el RUC
  `1790000000001` de la suite) cuando la base se los pide.
- **P2-11:** R35 queda en 🟨 en `docs/23` hasta tener `ci:local` en verde.
- **P2-12:** `recent_password_auth` dice en su comentario y en `docs/02` que
  depende de `BYPASSRLS`, y el §1 del SQL lo comprueba antes de todo.
- **Pruebas nuevas, escritas sin correr** (sin base en esta corrección): el
  §5 del SQL y los casos nuevos de §2 y §4; en `verify:schema`, §8o
  reescrito (el borde con el importe, 13 nueves, el 10 % de servicio pidiendo
  los datos; cancelar y reactivar pasan al caso sin RUC) y §8u2 (`client_ref`
  y el INSERT en 403); la matriz §4b con `get_charge_rule`,
  `sri_invoice_amount` y `sri_order_invoice_amount`; las unitarias `cobro`,
  `authorize`, `validation-y-errores` y `demo-run`.

**Publicado el 20-oct (PR #99), con 3.1.** Respaldo `antes-sri-p1-p2`; reaplicar
las dos migraciones sobre la base local de la corrida no cambió ninguna función,
política ni trigger (era la versión final, y son idempotentes); `postgres` tiene
`BYPASSRLS` en producción; migraciones a las 16:47, `sri-invoices` enseguida y la
web a las 16:49. El texto original:

**Antes de publicar:**
1. Publicar antes 3.1 (`fase/sri-inmediato`): esta rama va encima.
2. `npm run ci:local` en verde (B10), sobre un Supabase local con las dos
   migraciones aplicadas de nuevo (`supabase db reset`): la revisión de P2
   las editó en su lugar, y una base que ya tenía la versión anterior no las
   vuelve a correr sola.
3. **Orden: la migración antes que la web.** Con la web vieja y la base
   nueva, «Cobrar» de la tarjeta falla con 403 (el PATCH ya no pasa). Con la
   web nueva y la base vieja, las RPC no existen. El hueco tiene que ser
   corto, o aplicar la migración y desplegar la web en seguida.
4. Comprobar en producción, como en la fila 2.5, que `postgres` tiene
   `BYPASSRLS` (`recent_password_auth` lee `auth.sessions`; sin eso, nadie
   revierte).

**Queda:**
- La etiqueta de la factura en la cabecera de la tarjeta para todo el
  personal (`order_invoice_badge`, 3.2). Hoy la tarjeta lee la factura por
  RLS: solo el dueño y quien tiene `invoices.view` ven el número; a los demás
  la base les responde `has_invoice` al intentar revertir.
- Cancelar con motivo y la devolución (3.5, P4), que también es la salida de
  un pedido facturado que hay que devolver.
- PayPhone (3b) usará `order_mark_paid`.
- Lo que deja la revisión de P2 (para decidir con el dueño): la semilla web
  sigue naciendo como invitado, así que la marca la puede poner el público
  al crear un pedido. Ese pedido, mientras no tenga factura, lo puede cobrar
  o revertir la sesión del dueño por PATCH junto con una fecha nueva (la
  exención de la semilla), sin factura ni bitácora. Hace falta que alguien
  cree el pedido con la marca a propósito. Cerrarlo del todo pide marcar la
  semilla del lado del servidor (una columna que solo pone `create_order`
  del dueño, con la semilla web creada por el dueño).

#### Pestañas que no se esconden (fila 2.2, 2026-10-15, en producción desde el PR #94)

**Pedido del dueño (plan del 14-oct, fila 2.2):** «Pestañas que no se
esconden, en las 8 secciones que tienen pestañas … y en las subpestañas de
RRHH y de Finanzas avanzadas. En PC y tableta bajan a otra fila (máximo 2
filas en laptop y 3 en tableta). En el celular, un selector con la lista
completa. Configuración en 4 grupos … Lo mismo para los filtros de Órdenes.»

**Hecho** (detalle y reparto en `docs/07`, «Pestañas del panel»; sin
migración, la base no cambia):
- Un componente compartido, `components/admin/SectionTabs.tsx`, con lo puro
  en `lib/section-tabs-pure.ts`. Lo usan las barras de Activos,
  Configuración, Contabilidad, Finanzas, Gastos, Gerencia, Marketing y RRHH,
  las subpestañas de RRHH (Anual y salidas, Declaraciones), los periodos del
  Contraste de Finanzas y los filtros de Órdenes (que pasan de botones a
  enlaces con `aria-current`). Siguen saliendo solo las pestañas que abren
  los permisos de la persona, como antes.
- Configuración en cuatro grupos: El negocio (Negocio, Operación, Envíos) ·
  Cobros y facturas (Pagos, Facturación) · Clientes (Marketing, Datos y
  retención) · Sistema (Módulos, Seguridad, Idiomas, Integraciones,
  Automatizaciones). Con títulos en la PC y `optgroup` en el celular.
- Textos `admin.tabs.*`, `admin.config.groups.*`, `admin.expenses.nav.*` y
  `admin.finance.compare_modes.*` (es y en a mano; los otros cinco con
  `copia_en`). Gastos y los periodos del Contraste dejan de tener sus
  nombres escritos en el código; `i18n:check` suma `SectionTabs`,
  `FinanzasNav`, `GastosNav`, `AssetsNav` y `AccountingNav`.
- De paso: el horario de Configuración → Negocio hacía que la página se
  desplazara de lado en el celular (las dos horas no cabían en la fila); las
  horas bajan a su propia fila.
- «Finanzas avanzadas» no tiene subpestañas propias: sus pantallas
  (Resultados, Platos, Flujo, Presupuesto, Proyección, Hogar) son pestañas de
  Finanzas; las únicas subpestañas de Finanzas son los periodos del
  Contraste.

- **Decisión propia (a confirmar con el dueño):** en una tableta en
  vertical (768 a 820 px, con el menú lateral) los grupos de Configuración
  ocupaban 4 o 5 filas, más que su tope de 3; ahí Configuración usa el
  selector, como el celular (consulta de contenedor: filas solo si la barra
  mide 36rem o más). Las demás barras siguen en filas (3 o menos, medido).
  Con la 2.1 (20-oct) el menú es un cajón bajo `lg`: la tableta en vertical
  deja a la barra todo el ancho y Configuración vuelve a filas.

**Pruebas:** `tests/unit/pestanas.test.ts` y `tests/e2e/pestanas.spec.ts`
(390×844, 820×1180, 1024×768 y 1280×800); axe sigue en verde.

**A tener en cuenta:** el selector nace deshabilitado hasta que la página
termina de cargar (como los botones de acceso, `useHydrated`); los filtros
de Órdenes ahora son enlaces y anuncian `aria-current` en vez de
`aria-pressed`.

**Pruebas en la base de la laptop (commit aparte en la misma rama):** las
corridas de `npm run ci:local` de 2.2 tropezaron con lo que dejan las e2e en
la base local que dura (en la CI la base es nueva): `verify:schema` §5 con
el Rack en 1 (sale `out_of_stock`; ahora la suite lo sube a 30 mientras
corre y lo devuelve al final) y `verificar-contabilidad.sql`, cuya
generación del día (tandas de 150) no llegaba a la nómina ni al reembolso
por los turnos de caja de las e2e del día (ahora esos bloques sacan también
la caja, las compras, los gastos y los movimientos de inventario dentro de
su transacción). Detalle en `docs/08`, «Una base que dura». Queda un
pendiente del mismo tipo: `pedidos.spec` pide un Rack desde el panel y cada
corrida gasta dos; con el stock de la laptop en 0 falla. El 2026-10-15 se
repuso a 30 con `adjust_stock` como el admin local (deja su movimiento de
ajuste); conviene que esa prueba use un plato sin receta, como ya hace
`verify:schema` §5b. Otro: en una corrida, `finanzas-modales.spec` no borró
sus 1001 pedidos de febrero de 2025 (su `finally` no revisa la respuesta
del DELETE); la conservación de la corrida siguiente los anonimizó a
«Cliente» y `verify:schema` §8k los encontró sin sucursal ni canal. Se
borraron a mano de la base local (febrero de 2025, total 1, sin sucursal ni
canal); conviene que esa prueba revise el borrado y lo reintente. Y la
propia suite dejaba dos pedidos por corrida (los de §8r, anonimizados al
suprimir al cliente de prueba): con 92 acumulados desde el 13-oct,
`ordenes.spec` (H33) fallaba; la limpieza ahora los borra por id y lo
comprueba, y los 92 se borraron de la base local. Dos localizadores de las
e2e de pestañas (`pestanas.spec` y la pestaña Caja en `ordenes.spec`) miran
solo lo visible, por la copia oculta del streaming.

#### Mapa por sectores (2026-10-15, rama `fase/mapa-sectores`, sin publicar)

**Pedido del dueño (15-oct):** «No me sale el mapa por sectores… sería
bueno que el filtro de arriba se muestre en el mapa por persona, sectores,
plato y demás… veo el mapa pero no muestra la información».

**Diagnóstico** (el del 15-oct en producción, reproducido en el Supabase
local con 342 domicilios de la semilla y 0 con sector): había 326
domicilios de la semilla de demostración (R37) y ninguna fila en
`order_delivery`; la semilla se sembró el 11-oct sin pin (su carga no tenía
`location` y el mapa de entregas estaba apagado), así que Marketing →
Sectores no tenía qué pintar y no lo decía.
Los filtros de la barra sí llegaban a `fetchSalesByZone`; lo que se perdía,
en todas las pestañas de Marketing, era la persona, el plato y el sector que
venían por la dirección: el formulario no los llevaba y aplicar los borraba
(y mientras tanto filtraban sin verse).

**Hecho** (detalle en `docs/15`, «Estado (2026-10-15) · mapa por sectores»,
`docs/02`, «Mapa por sectores», y `docs/31` §3):
- **Migración `20261015110000`** (expand, sobre la `20261015100000` de 2.5):
  - regla k **sobre personas** (k pedidos de k clientes distintos) en
    `mkt_sales_by_zone`, `mkt_zone_stats` y `mkt_explore` (también con el
    filtro «sector», que en H20 no tenía regla k);
  - `mkt_sales_by_zone` no acepta persona ni sector, cuenta los totales solo
    de los sectores con cifras y devuelve `delivery_orders` (domicilios con o
    sin ubicación), `frequent_min`, `program_on` y, por sector, los clientes
    del programa (con consentimiento vigente, H19) frecuentes frente a
    ocasionales, cada grupo en 0 o en k o más;
  - `mkt_explore` no cruza persona con sector;
  - `demo_set_delivery_locations` y `demo_clear_delivery_locations` (solo el
    admin, solo domicilios de invitado con la marca de la semilla; quitar
    exige la lista de ids). Lista blanca S12, matriz §4b y tipos
    regenerados (la revisión no cambió ninguna firma).
- **Panel:**
  - un aviso en vez de un mapa mudo (`SectorsNotice`): ningún sector llega a
    la regla k (sin decir cuántos domicilios), el tipo deja fuera los
    domicilios, los filtros no dejan ningún domicilio, el mapa de entregas
    apagado (con el enlace a Configuración → Módulos), domicilios sin
    ubicación o ninguno; con sectores con cifras y el mapa de entregas
    apagado, solo una nota;
  - los filtros del mapa como chips sobre él, cada uno con su × y «Quitar
    filtros» (mismo rango y misma métrica); la persona y el sector de la
    dirección no se mandan al mapa, y la página lo dice con un enlace para
    quitarlos;
  - cada pestaña muestra como campo lo que filtra sus cifras
    (`ChoiceFilter`): «Plato» en Platos, Días y horas, Explorador, Clientes y
    Sectores; «Persona» en Clientes y en el Explorador (con el programa
    encendido); «Sector» en el Explorador. Si la lista no trae lo elegido,
    queda como «… elegido». Lo que una pestaña no usa ya no viaja oculto al
    aplicar;
  - el detalle del sector (`ZoneDetail`) al tocarlo en el mapa o en la
    comparativa: la fila se anuncia con `aria-expanded`, alterna, y al cerrar
    el foco vuelve a la fila o al mapa; Sectores entra en la revisión de axe;
  - el mapa se acerca a los sectores con cifras; los tipos de pedido de la
    barra ya no salen como `para_llevar`. Textos `admin.marketing.filters.*`
    y `admin.marketing.sectors.*` (es y en a mano; los otros cinco con
    `copia_en`).
- **Semilla:** los domicilios web llevan el pin de su invitado
  (`lib/demo/locations.ts`: Carcelén, Ponceano, Comité del Pueblo, El
  Condado, Calderón, Cotocollao, Pomasqui y Kennedy, 2 o 3 puntos base cada
  uno, desvío de hasta 0,0012°, Carcelén el más pesado) y la dirección nombra
  ese barrio; si la base rechaza el pin por la zona de entrega (DR22), el
  pedido se crea sin él; `demo:sembrar` avisa con el mapa de entregas apagado
  y refresca los agregados por sector (también `demo:borrar`). El generador
  da los mismos pedidos que antes: el barrio es una sola tirada, como el
  sector de antes. `lib/demo/run.ts` se partió (`order-payload.ts`) para
  seguir bajo 300 líneas.
- **`npm run demo:ubicaciones`** (`scripts/demo-ubicaciones.mjs`): local por
  defecto, `--allow-remote` para la base de `.env.local`, `--plan`,
  `--deshacer` (por id, con las mismas llaves) y `--semilla`; idempotente;
  refresca los agregados al final.

**Cómo reconoce un pedido de demostración sin tocar uno real:** (1) la
`client_ref` con el prefijo de la semilla, la misma marca con la que
`demo:borrar` borra; (2) a domicilio y de invitado (sin cuenta); (3) si
conserva el teléfono, tiene que ser el de un invitado de la semilla
(`demoGuests(semilla)` regenera los 48 invitados; con otra semilla,
`--semilla=`). Un pedido anonimizado (sin teléfono) queda solo con (1) y (2)
y su pin sale de su id. La base vuelve a exigir (1) y (2) al poner y al
quitar, y nunca pisa una ubicación que ya existe. `--deshacer` arma la lista
de ids con las tres llaves y la manda en lotes de 1000; quita la ubicación
de demostración, la haya puesto el script o la semilla nueva (no hay cómo
distinguirlas, y las dos son de demostración). En el Supabase local: 342 de
342 domicilios de la semilla reconocidos y ubicados en 8 sectores; la segunda
corrida no cambió nada; `--deshacer` quitó los 342 por id y se volvieron a
poner.

**Revisión adversaria (dos revisores, 10 hallazgos: 1 alto, 5 medios y 4
bajos), todos corregidos:**
- **Alto, perfilar sin consentimiento:** «frecuentes frente a nuevos»
  reconocía a invitados por el teléfono y a cuentas sin consentimiento, aun
  con el programa apagado (choca con R3 de `docs/31`, con `docs/32` y con la
  política publicada). Ahora cuenta solo a los clientes del programa, con su
  consentimiento vigente y sus pedidos posteriores a darlo
  (`mkt_person_orders`), solo con el programa encendido, y se llama «clientes
  del programa». `verify:schema`: un invitado que pide 3 veces no cuenta; tres
  miembros del local: 0 y 3, luego 1 y 2 sin separar, luego 3 y 0; el retiro
  cuenta al instante. Queda para la revisión LOPDP (`docs/31` §4).
- **Medio, k contaba pedidos y no personas:** un sector con 3 pedidos de un
  solo cliente (o el de la «Persona» elegida) mostraba todas sus cifras, y el
  reparto podía dar grupos de 1 o 2. Ahora k pedidos de k clientes distintos
  en el mapa, la comparativa y el Explorador; el mapa no acepta persona;
  cada grupo del reparto en 0 o en k o más.
- **Medio, el sector daba la cifra de uno con menos de k:** los totales y el
  aviso contaban todos los domicilios con sector, también con el filtro
  «sector». Ahora el mapa no acepta sector, los totales suman solo los
  sectores con cifras y el aviso no da la cifra; el Explorador con el filtro
  «sector» pide k pedidos de k clientes por fila.
- **Medio, el detalle mostraba cifras y avisaba que eran de menos de k
  clientes:** resuelto por la regla k sobre personas.
- **Medio, filtros que seguían sin verse en otras pestañas:** los campos
  ocultos de la barra se quitaron; cada pestaña muestra como campo lo que
  usa. E2e: el plato elegido en Sectores se ve en Platos y aplicar lo
  conserva.
- **Medio, el aviso culpaba a los filtros cuando faltaba la ubicación:**
  ahora solo si con los filtros no queda ningún domicilio. Unitaria y e2e (un
  domicilio sin pin con un filtro que cumple da `no_location`).
- **Bajo, `--deshacer` borraba por marca:** ahora por id, con las mismas
  llaves, y la base exige la lista, el tipo domicilio y el invitado.
- **Bajo, el plato de la dirección que la lista no trae se perdía al
  aplicar:** queda como «Plato elegido» (e2e).
- **Bajo, huecos en las pruebas:** `delivery_orders` exacto con un pedido
  para llevar en la ventana; persona con el programa encendido; el caso de
  producción en la e2e; `personOption` recorta de verdad a 3 dígitos.
- **Bajo, accesibilidad:** `aria-expanded` en vez de `aria-pressed`, la fila
  alterna, el foco vuelve al cerrar y Sectores entra en `accesibilidad.spec`.

**Decisiones:**
- **«Frecuentes frente a ocasionales» solo entre los clientes del programa**
  (opción A de la revisión): es lo que el dueño pidió y lo que el
  consentimiento de H19 cubre («contar cuántas veces has venido»). «Nuevos»
  no se puede saber: no se mira antes del consentimiento ni se guarda el
  teléfono más de 90 días. Con el programa apagado (hoy en producción), el
  detalle lo dice y no separa a nadie.
- **El teléfono, solo como umbral de la regla k:** contarlo hace la regla más
  estricta (tres pedidos de un mismo número son una persona) y nunca sale de
  la base. Pasados los 90 días los invitados ya no tienen teléfono y sus
  pedidos viejos cuentan como personas distintas (`docs/31` §3).
- **El mapa no se filtra por persona ni por sector:** la persona diría en qué
  sector vive alguien (no está en el consentimiento ni en el texto del
  checkout) y el sector daba la cifra de uno chico; el detalle de cada sector
  ya viene en la respuesta del mapa. La comparativa (`mkt_zone_stats`) cuenta
  las personas en vivo sobre los pedidos que la vista tenía al refrescarse.
- Sin cifras que pintar, el mapa no se dibuja: va el aviso.
- Las direcciones de lo ya sembrado en producción nombran barrios de todo
  Quito (La Carolina, Cumbayá…) y el pin cae en el norte; solo coinciden las
  de Carcelén y El Condado. Es dato de demostración y ninguna pantalla pone
  la dirección junto al mapa de Sectores; una semilla nueva ya sale
  coherente.
- El script solo pone la ubicación: no toca el total ni la tarifa de envío
  de lo ya sembrado. En una semilla nueva, `create_order` calcula la tarifa
  por distancia como para cualquier cliente (DR22).
- Las dos funciones de demostración viven en la base de producción porque
  el script escribe con la sesión del admin, como la semilla, y nunca con
  `service_role`. **Pendiente:** retirarlas con una migración cuando se borre
  la demostración.

**Pruebas:** unitarias `sectores-mapa.test.ts` (filtros del mapa sin persona
ni sector, chips, el aviso que culpa a los filtros solo sin domicilios, y el
detalle con la regla k y los grupos del programa), `marketing-personas.test.ts`
(`personOption` recorta la cédula) y `demo-ubicaciones.test.ts` (pin
determinista, barrio, plan del script y los ids de `--deshacer`),
`demo-plan.test.ts` y `demo-run.test.ts`; `verify:schema` §9, «Mapa por
sectores» y «Ubicaciones de demostración» (arriba y en `docs/02`) y la matriz
§4b; e2e `marketing-sectores.spec.ts` (con datos: chips, detalle desde la
tabla que alterna y devuelve el foco, un filtro de canal que deja el aviso y
«Quitar filtros», y el detalle que sigue los filtros: con el día del primer
pedido, Carcelén queda bajo k y su detalle no da cifras; sin datos: el mapa
de entregas apagado y encendido, y domicilios sin pin con y sin filtro;
entre pestañas: el plato viaja y se ve, «Plato elegido», la persona y el
sector no filtran el mapa),
`accesibilidad.spec.ts` (Sectores) y `rutas-panel.spec.ts`.
`npm run check` en verde (105 archivos y 873 pruebas unitarias; ESLint sin
errores, Prettier, secretos, `i18n:check` y `knip`) y `npm run ci:local --
--seguir` en verde en sus 11 pasos sobre el código final: privilegios 564 =
564 de la lista blanca, las 17 pruebas SQL, el candado de la IA,
`verify:schema` 2079/2079, el build y las e2e 120/120 (13 min 55 s en
total). Las ubicaciones de demostración, en el Supabase local: 342 domicilios de la semilla en 8
sectores (Carcelén 92, Calderón 91, Ponceano 52, El Condado 41, Pomasqui 30,
Cotocollao 16, Comité del Pueblo 13 y Kennedy 7), 53 de ellos (anonimizados
o de más de 90 días) sin coordenadas; `--deshacer` quitó los 342 por id y la
corrida siguiente los volvió a poner; una tercera no cambió nada. Con la
regla k sobre personas, Marketing → Sectores con los últimos 90 días muestra
7 sectores con cifras (Calderón 78 pedidos, Carcelén 75, Ponceano 40, El
Condado 33, Pomasqui 27, Cotocollao 11 y Comité del Pueblo 8; cada uno con 3
clientes distintos o más); con el programa de clientes apagado, el detalle
de Carcelén lo dice en vez de separar clientes.

**Antes de publicar** (con permiso del dueño, en este orden):
1. **Respaldo** local de producción (`antes-mapa-sectores`; `docs/08`).
2. **La migración `20261015110000`** (va después de `20261015100000`). Es
   expand y las firmas no cambian, pero la web publicada nota tres cosas
   hasta que se publique la nueva: un sector necesita 3 pedidos de 3
   clientes distintos (no solo 3 pedidos); sus totales cuentan solo los
   sectores con cifras; y si la dirección trae persona o sector, el mapa da
   el aviso de error en vez de cifras (el Explorador también, si cruza
   persona con sector). Conviene publicar la web enseguida.
3. **La web** (fusionar el PR: Vercel publica `main`).
4. **Ubicaciones de demostración en producción:**
   `npm run demo:ubicaciones -- --allow-remote --plan` (solo cuenta; se
   espera «por ubicar: 326» y «con un teléfono que no es de la semilla: 0»;
   si no es 0, se sembró con otra semilla y va `--semilla=`) y después
   `npm run demo:ubicaciones -- --allow-remote` (toma el correo y la
   contraseña de `.env.local` o los pregunta, y pide el código de la app
   autenticadora).
5. **Comprobar** en el panel: Marketing → Sectores con los últimos 90 días
   pinta sectores del norte; tocar Carcelén en el mapa o en la tabla abre su
   detalle; el canal «Local (panel)» deja el aviso y «Quitar filtros» lo
   quita.

Para deshacer las ubicaciones: `npm run demo:ubicaciones -- --allow-remote --deshacer`
(y `npm run demo:borrar -- --allow-remote` sigue borrando todo lo sembrado,
con sus ubicaciones).

#### 2.5 · Configuración → Automatizaciones y reautenticación fuerte (2026-10-15, rama `fase/automatizaciones-2`, sin publicar)

**Pedido del dueño:** ver todas las tareas automáticas, qué hacen, cuándo
corren y cómo les fue; solo él las pausa o les cambia la hora; cambiar una
automatización o un valor legal (como el IVA) pide su contraseña, el código
de su app (de hace menos de 5 minutos) y un motivo, queda en la bitácora y
lo exige la base.

**Hecho** (detalle en `docs/02`, «Automatizaciones y reautenticación
fuerte»; operación en `docs/08`, «Automatizaciones»; control en `docs/30`
§8.1):
- **Migración `20261015100000`:** `automation_catalog()` (las 14 tareas de
  pg_cron: 8 legales que no se pausan, 3 del negocio y 3 de marketing),
  `automation_schedule_ok`, `recent_strong_auth` (aal2, un `amr` con
  contraseña y TOTP de los últimos 5 minutos y, desde la revisión, que el
  código venga de la app más vieja de la persona con más de 24 horas),
  `reauth_required()`, `list_automations` y `set_automation` (dueño,
  motivo, `cron.alter_job` y la bitácora `automation.updated`); y la misma
  reautenticación en los valores legales: `save_tax_rate_period` y
  `delete_tax_rate_period` (el IVA, con motivo) y `platform_param_decide`
  (la consola).
- **El IVA no es un parámetro de G07:** vive en `tax_rate_periods` (H25) y
  lo cambia el dueño en Configuración → Facturación, así que la exigencia va
  en esas dos funciones además de la consola. Ningún flujo automático cambia
  un valor legal (el vigilante nunca aprueba), así que no hay puerta para
  `service_role`.
- **Panel:** pestaña Configuración → Automatizaciones (solo el dueño, como
  toda Configuración): las tareas por grupo con su hora de Quito, la próxima
  corrida, la última (✓/✗, hora y el mensaje de la base si falló), el estado
  y los botones que la base permite; las tres de fuera de la base (los dos
  respaldos nocturnos y el vigilante) solo informativas. Un cuadro único
  (`StrongAuthDialog`) pide motivo, contraseña y código, vuelve a entrar con
  la contraseña, pasa el código y recién llama a la RPC; si la cuenta no
  tiene la app, lleva a Seguridad. Lo usan también la tarifa de IVA y la
  consola de la plataforma. La bitácora muestra la hora de antes y la de
  ahora en hora de Quito, el nombre de la tarea y el motivo. Textos en
  `admin.config.automations.*` y `admin.strong_auth.*` (español e inglés a
  mano, `copia_en` en los otros cinco).
- **Revisión adversaria (12 hallazgos confirmados, corregidos el mismo día
  en la misma rama):**
  - **SA-1 (alto):** la reautenticación se cumplía con una app que registrara
    un intruso (con una sesión robada, o con la contraseña de una cuenta sin
    app). Ahora `recent_strong_auth` (SECURITY DEFINER, `search_path` vacío,
    sin EXECUTE para la API) exige que la sesión del JWT exista y la haya
    subido a aal2 la app TOTP más vieja de la persona, registrada hace más de
    24 horas. Una app recién registrada espera 24 horas (el cuadro lo avisa).
  - **SA-2 (medio):** el IVA también bajaba por la categoría del plato (REST
    directo o `save_menu_item_tax`), el régimen (`save_legal_entity`) y el
    catastro turístico (`save_sri_issuer`). Las tres piden ahora la
    reautenticación y el motivo cuando el valor cambia, con bitácora de antes
    y después, y el trigger `menu_items_tax_guard` cierra el PATCH directo.
    En el panel, el mismo cuadro aparece solo si la base lo pide (la
    categoría en Configuración → Facturación, el emisor ahí mismo, el
    régimen en Gerencia → Sucursales, después de confirmar lo de las
    declaraciones).
  - **REAUTH-01/02:** el cuadro reautenticaba en el cliente del navegador: si
    el código fallaba, todas las pestañas quedaban en aal1 y «Salir» ya no
    cerraba la sesión de antes. Ahora va en un cliente aparte, en memoria,
    que se cierra al terminar.
  - **REAUTH-03 y el bucle de la consola:** un cambio de más del 20 % se
    confirma en el mismo cuadro, y rechazar pide el motivo ahí mismo.
  - **REAUTH-04:** sin red, el cuadro ofrece volver a comprobar en vez de
    decir «activa tu app».
  - **SA-3 (bajo):** Facturación no se apaga con comprobantes de producción
    en cola para el SRI (si no, `sri-dispatch` quedaba sin efecto).
  - **El resto:** la limpieza de la e2e con su propio tiempo y sin errores
    callados; la prueba unitaria lee el catálogo y las reglas de la ÚLTIMA
    migración que los define, sin cifra fija; «Cambiar hora» no deja
    confirmar la misma hora; S15 de `docs/00` pasa a 🟡 y `docs/30` §8.1 dice
    lo que de verdad cubre.
- **Revisión de la corrección (un revisor aparte, 4 hallazgos, corregidos):**
  - §8o de `verify:schema` iba a fallar siempre: el tope de consumidor final
    quedaba un centavo por debajo de los pedidos del decreto (antes lo
    devolvía a 50 el `save_sri_issuer` del catastro, que ya no se usa ahí).
  - En los 5 minutos después de entrar al panel con el código, la sesión del
    navegador ya es fuerte: cambiar la categoría, el catastro o el régimen
    caía en «Escribe el motivo» sin campo para escribirlo. Ahora, sin
    motivo, esas tres responden `reauth_required` y el panel abre el cuadro.
  - La espera de 24 horas se podía cumplir en silencio: un intruso registra
    una segunda app, la deja envejecer con la del dueño puesta y después
    quita la del dueño. La base no ve cuándo se quita un factor (Supabase
    Auth lo borra), así que no se cuenta desde ahí; en cambio el panel lo
    hace visible: aviso en todas las pantallas cuando la cuenta tiene más de
    una app (`ExtraFactorsBanner`), Seguridad las lista con su fecha y deja
    quitar la que sobra (`MfaExtraFactors`; la de arriba es la más vieja) y
    el cuadro también lo avisa. La documentación ya no promete una ventana
    de 24 horas «en la que el dueño ve que su app ya no está».
  - Mover una sucursal a otra entidad legal (una nueva nace con cualquier
    régimen) sigue sin reautenticación: queda escrito como pendiente con su
    límite (facturar con esa entidad pide sus datos de emisor y una firma de
    ese RUC).
- **Pruebas:** `scripts/sql/verificar-automatizaciones.sql` (9 bloques, en
  `scripts/sql/suite.json`; siembra las sesiones y las apps en
  `auth.sessions` y `auth.mfa_factors`, el único lugar donde se prueba el
  caso que sí cumple), `verify:schema` §8u, §8o, §8q y la matriz §4b (una
  sesión firmada en aal2 sin la app del dueño no alcanza; el decreto y el
  catastro de la prueba de la factura se siembran con `service_role`),
  `automatizaciones.test.ts` (conversión cron ↔ Quito, la próxima corrida,
  el catálogo y las reglas de la última definición frente a `messages`, la
  diferencia con Quito y las 24 horas), `reautenticacion.test.ts` (el cliente
  aislado con clientes falsos: la sesión del navegador no se toca),
  `bitacora.test.ts` y la e2e `automatizaciones.spec.ts` (con una app real
  recién registrada: el código malo no toca la sesión del panel y la base no
  cambia la hora). Las pruebas SQL de RRHH y del vigilante simulan la sesión
  con la reautenticación de ese momento y la app sembrada.
- **Verificado en el worktree** (2026-10-15, después de la revisión): la
  migración (dos veces, por la idempotencia) y las pruebas SQL dentro de una
  transacción deshecha contra el Supabase local: `verificar-automatizaciones`
  (9 de 9 bloques), `verificar-rrhh`, `verificar-vigilante` y otros 12
  archivos de la suite pasan; `verificar-ia-semanal.sql` falla por una
  restricción de otra rama que ya tiene la base local
  (`ai_runs_reserva_owner_check`, de `fase/ia-topes`), no por esta
  migración, que no toca `ai_runs`. Veinte mutantes de la migración (sin
  exigir aal2, sin «la más vieja», sin las 24 horas, sin mirar la sesión,
  sin el usuario de la sesión, sin `not_after`, sin el trigger o sin su
  rama de INSERT, sin la bandera, sin la reautenticación del plato, del
  régimen o del emisor, dejar pasar sin motivo en cualquiera de los tres,
  sin el largo del motivo del régimen, sin el catastro o sin la licencia
  turística, sin la cola del SRI o contando las de pruebas): los veinte los
  atrapa la prueba SQL. Privilegios contra la lista blanca dentro de la
  misma transacción (solo difieren funciones de otras ramas que ya tiene la
  base local, como `fase/ia-topes`), `typecheck`, `lint` (6 avisos, los de
  antes), `format:check`, 101 archivos de unitarias (795 pruebas),
  `i18n:check`, `dead-code` y el escaneo de secretos. **Sin correr entonces**
  (corrieron después del rebase, en el punto siguiente): `verify:schema`
  (§8u, §8o, §8q), las e2e, el build y `types:gen` (los tipos nuevos se
  habían escrito a mano con el formato del generador).
- **Rebase sobre `main` y verificación completa** (2026-10-15, rama
  `fase/automatizaciones-2`): la rama se rebasó sobre `main` (con 1.8, 2.3 y
  el arreglo de Caja) y la migración pasó de `20261015070000` a
  `20261015100000`, después de `20261015090000`, sin cambiar su contenido.
  Ninguna migración de `main` posterior a la base de la rama
  (`20261015060000`, `20261015080000`, `20261015090000`) redefine las
  funciones que reescribe 2.5: `save_tax_rate_period` y `save_menu_item_tax`
  y `save_sri_issuer` (vigentes de H25), `delete_tax_rate_period` (H26),
  `platform_param_decide` (G08), `save_legal_entity` (G14a) y
  `set_module_switch` (G16a) son esas versiones más lo de 2.5, comparadas
  línea por línea; tampoco suman tareas de pg_cron al catálogo. En el
  Supabase local, las tres de `main` ya estaban con los mismos cuerpos que sus
  archivos; la `20261015100000` se aplicó dos veces (idempotente) y
  `npm run types:gen` no cambió nada. `npm run check` en verde (6 avisos de
  lint, los de antes; 103 archivos de unitarias, 844 pruebas) y
  `npm run ci:local -- --seguir` en verde de punta a punta: privilegios
  562/562 iguales a la lista blanca, SQL 17/17 (con
  `verificar-ordenes-historial.sql` y `verificar-automatizaciones.sql`),
  `verify:schema` 2055/2055, el build y las e2e 118/118, sin reintentos (con
  `automatizaciones.spec`, `mfa.spec` y `gerencia-clientes.spec`, que corren
  una tras otra, registran su app y la quitan: al final el admin local no
  tiene ninguna y la exigencia de MFA queda apagada). La primera corrida dio
  117/118: `contenido-semana` chocó con el cupo de 5 guiones de la semana que
  habían dejado corridas anteriores en la base local; se arregló la prueba
  (fila 1.8, «Queda») y la segunda corrida pasó entera.

**Antes de publicar** (con permiso del dueño, en este orden, seguido y en
horario sin uso):

0. **Antes de empezar:** que la app autenticadora del dueño en producción
   tenga más de 24 horas (si la registró hoy, se espera). Sin eso, después
   de publicar no podrá cambiar ninguna automatización ni nada que mueva el
   IVA; el desarrollador, lo mismo para aprobar valores legales.
1. **Respaldo** local de producción (`antes-automatizaciones`, como los
   anteriores; `docs/08`, «Respaldo nocturno de la base»).
2. **Comprobación de solo lectura** en el SQL Editor (entra como `postgres`,
   que queda como dueño de `recent_strong_auth` y con cuyos permisos lee las
   tablas de Auth, porque es `SECURITY DEFINER`):

   ```sql
   select has_table_privilege('postgres', 'auth.sessions', 'select')
          and has_table_privilege('postgres', 'auth.mfa_factors', 'select') as lee,
          (select rolbypassrls from pg_roles where rolname = 'postgres') as salta_rls,
          (select count(*) = 5 from information_schema.columns
            where table_schema = 'auth' and table_name = 'sessions'
              and column_name in ('id', 'user_id', 'aal', 'factor_id', 'not_after')) as sesiones,
          (select count(*) = 5 from information_schema.columns
            where table_schema = 'auth' and table_name = 'mfa_factors'
              and column_name in ('id', 'user_id', 'factor_type', 'status', 'created_at')) as factores;
   ```

   Las cuatro deben dar `true`. El permiso de lectura (`lee`) ya se comprobó
   en producción el 15-oct; faltan las otras tres: `auth.sessions` y
   `auth.mfa_factors` tienen RLS encendida (en el Supabase local sí, con
   dueño `supabase_auth_admin` y sin policies para `postgres`), así que
   `postgres` necesita además `BYPASSRLS` (en el local lo tiene). Sin eso la
   función no vería ninguna fila y **ninguna reautenticación pasaría**, sin
   error: siempre `reauth_required`. Y como PL/pgSQL no revisa las columnas
   hasta que corre, una versión de Auth sin alguna de ellas fallaría recién
   al primer cambio. Si algo da `false`, no se sigue.
3. **La migración `20261015100000`** (SQL Editor o `supabase db push`; va
   después de `20261015090000`, la última aplicada). Enseguida, de solo
   lectura:
   `select pg_get_userbyid(proowner), prosecdef, proconfig from pg_proc where oid = 'public.recent_strong_auth(int)'::regprocedure;`
   debe dar `postgres`, `true` y, en `proconfig`, el `search_path` vacío
   (`search_path=""`; en el Supabase local da exactamente eso).
4. **Enseguida la web** (fusionar el PR: Vercel publica `main`). **Los dos
   pasos van seguidos** porque cada mitad sola rompe algo: con la base nueva
   y la web vieja, la tarifa de IVA, la consola, la categoría de un plato, el
   régimen y el catastro piden una reautenticación que la web vieja no hace
   (responden `reauth_required` y no cambian nada; es lo menos grave, por eso
   va primero la base); con la web nueva y la base vieja fallarían la
   pestaña nueva y el borrado de un decreto (cambió su firma). Si después
   Facturación dice que no encuentra `delete_tax_rate_period`, recargar el
   esquema de PostgREST (`notify pgrst, 'reload schema'`).
5. **Prueba con el dueño:** Configuración → Automatizaciones muestra las 14
   tareas; pausar y reanudar una de marketing (`zone-stats-daily`) con su
   motivo, su contraseña y su código deja dos filas en Gerencia → Bitácora.
   Si con la app vieja y el código bueno responde «reauth_required», volver
   al paso 2.

**Queda:**
- **La cuenta de plataforma necesita su propia app:** hoy la app solo se
  registra en Configuración → Seguridad, que es del dueño; si la cuenta de
  plataforma no es la del dueño, no tiene dónde registrarla para aprobar
  valores legales.
- **Pasos del dueño en el dashboard de Supabase (producción, no se tocaron):**
  (1) pedir la contraseña actual al cambiarla y encender «Secure password
  change»; (2) encender los avisos de seguridad por correo: contraseña
  cambiada, app autenticadora agregada y quitada (`docs/08`, «Configuración
  pendiente en Supabase»; `docs/30` §11 punto 11). Con eso, el camino que
  queda contra la reautenticación (registrar una segunda app con una sesión
  robada, dejarla envejecer 24 horas y quitar la del dueño) llega también por
  correo, además del aviso que ya muestra el panel.
- **`supabase/config.toml` local sin tocar:** los mismos ajustes en la pila
  local podrían romper e2e que hoy pasan (los avisos gastan el límite de
  correos `email_sent = 2` por hora; pedir la contraseña actual podría
  frenar el cambio desde el enlace de recuperación de
  `/actualizar-contrasena`) y las e2e no se pudieron correr en esta sesión;
  se encienden después de probarlos con `npm run ci:local`.
- **Sin reautenticación todavía (decisión del dueño):** los plazos de
  conservación (Configuración → Datos, `set_app_setting`), el tope de
  consumidor final y el recargo de servicio del emisor (`save_sri_issuer`) y
  mover una sucursal a otra entidad legal (`save_branch`, que también cambia
  el régimen que usa la factura: una entidad nueva nace con cualquier
  régimen sin reautenticación; para que el SRI autorice facturas de esa
  sucursal hacen falta los datos de emisor y una firma de ese RUC, por eso
  queda como riesgo bajo). Se suman igual si el dueño lo pide.
- Opcional: que la pantalla marque `sri-dispatch` «sin efecto» cuando
  Facturación está apagada (sin cola no pierde nada).
- Purgar `cron.job_run_details` (crece unas 105 000 filas al año por
  `sri-dispatch`); hoy nadie lo hace.

#### 1.7 · Tarjeta en el local, formas de pago por tipo y reservas que sí pasan (2026-10-15, en producción: PR #83)

**Hecho** (detalle en `docs/03`, «Formas de pago del público» y «Cambios
de 1.7», `docs/02` y D42 de `docs/09`):
- la web deja de ofrecer «Tarjeta (próximamente)»: la tarjeta se cobra en
  el local con el datáfono, para la mesa y para llevar;
- la regla de formas de pago del público vive en `create_order`
  (`payment_not_allowed`, `receipt_required`); el dueño la ajusta con tres
  interruptores en Configuración → Pagos (tarjeta en el local encendida;
  efectivo al retirar y contra entrega apagados);
- la reserva web ya no salta el paso de pago: transferencia con
  comprobante, siempre con platos y con el tope de 50 personas en la
  pantalla; mientras no llegue el anticipo del 50 % (fila 4.3) paga el
  total;
- la migración `20261015050000` no está aplicada en producción. Se llamaba
  `20261015010000` y se renombró para aplicarse después de `20261015040000`,
  la del tope de la IA, que se publica antes.

**Revisión del 15-oct** (21 hallazgos confirmados para esta rama, todos
aplicados; los textos legales, como pendiente):
- **La fecha y el teléfono se revisan antes de pagar** (flujo-1): la
  reserva arranca sin fecha, el campo tiene `min` y `max` y la web solo
  continúa entre 60 minutos y 90 días desde ahora
  (`lib/reservation-window-pure.ts`); `CheckoutSheet` lo revisa otra vez
  antes de mostrar los datos bancarios. El teléfono, de 7 a 15 dígitos y
  hasta 30 caracteres (`isValidPhone`, `phone_invalid`).
- **Bitácora por interruptor** (aud-1, txt-2): `trg_audit_payment_settings`
  pasa a ser por fila (`audit_payment_settings()`):
  `config.payment_option_switched` con la forma y `{enabled}`;
  `config.payment_updated` solo si cambia la cuenta; nada si no cambió nada.
  Gerencia → Bitácora nombra la forma con su texto traducido.
- **Comprobante** (rcpt-1): la base exige una URL con la forma del bucket,
  no el archivo; el personal verifica el pago. Documentado en `docs/03`, en
  la tabla de errores y en el comentario de la migración.
- **Seguimiento y Mis pedidos** (flujo-2): la reserva pagada por
  transferencia muestra su pago («Pago en verificación», «Pago confirmado»)
  y su nota; la tarjeta pendiente dice «Pagas en el local».
- **Accesibilidad** (a11y-1, flujo-5): los interruptores de Pagos y de
  Módulos se anuncian con el nombre de lo que controlan; en la reserva, tocar
  «Personas» o el número ya no resta una persona (el grupo ya no es un
  `<label>`).
- **Textos** (txt-3): la reserva tiene su propio aviso de transferencia («te
  avisaremos y tendremos tus platos listos a la hora»), en los 7 idiomas a
  mano, igual que los otros textos públicos nuevos (fecha, teléfono,
  seguimiento).
- **Pruebas** (pr-1 a pr-6): la limpieza de `verify:schema` borra de
  `receipt_cleanup_queue`, por su ruta exacta, los comprobantes inventados
  que la anonimización y la supresión encolan, y comprueba que no quede
  ninguno; §5d prueba 0, 51 y «muchos» personas y la bitácora por
  interruptor; §8l, una reserva pendiente del encargado de caja (un par que
  el público no tiene con ningún interruptor); `pagos.spec` exige el admin
  en las dos pruebas que crean pedidos, borra el pedido y el comprobante
  subido, y enciende «Tarjeta en el local» si una base que dura la tenía
  apagada (y la apaga al final); `demo:sembrar` se detiene antes de escribir
  si la tarjeta en el local está apagada.
- **Documentación** (doc-1 a doc-5): `docs/28` §3.4 en pasado y citando por
  símbolo; esta tabla y D42 en vez de «bloque 4 del plan»; el árbol de
  `supabase/README` con la migración de G02b; D2 y «Cambios de 1.7» con el
  stock que una reserva retiene hasta su fecha; el comentario de
  `DEFAULT_PAYMENT_OPTIONS` apunta a `lib/payment-options-pure.ts`.

**«Nueva orden» a pedido** (presupuesto de JavaScript de H33):
`/admin/ordenes` quedó en 264 kB de 265 con «Facturar» a pedido (rama
`fase/ia-arreglo`), y 1.7 toca este modal. El botón queda en la página y el
formulario (`components/admin/order/NewOrderPanel.tsx`: las tarjetas de
mesa, reserva y domicilio, la carta, las líneas, el cliente frecuente y sus
servicios) se descarga con `next/dynamic` la primera vez que se abre (y se
adelanta al apuntar o enfocar el botón), con una caja de carga propia para
no suspender la página. Después queda montado y cerrar solo lo oculta: lo
escrito sigue ahí al volver a abrir, como antes. Sus textos fijos pasan a
`admin.orders.*` (DR4; español e inglés a mano, `copia_en` en los otros
cinco) y la X de cerrar tiene nombre. Sin medir aquí: el tamaño lo dice
`rendimiento.spec` sobre un build.

**Queda:**
- **Los términos del servicio contradicen 1.7** (flujo-4, txt-1; no se
  tocaron a propósito: los cambian el dueño y el abogado, subiendo
  `PRIVACY_VERSION` con el flujo de reaceptación). En `legal.terms`, en los
  7 idiomas: «Reservas» dice que los platos son opcionales y no nombra el
  pago previo; «Precios y pago» no nombra la tarjeta en el local con
  datáfono ni el efectivo al retirar o contra entrega; «Cancelaciones» solo
  prevé que cancele el local, y desde 1.7 la reserva web paga el total por
  adelantado. Las tres cláusulas van en la fila 9.1, y qué se devuelve si el
  cliente cancela o no llega lo decide el dueño. **Avisar al dueño antes de
  desplegar 1.7.**
- **El stock de una reserva queda apartado hasta su fecha** (doc-4): con
  recetas reales puede dar `out_of_stock` a pedidos de días anteriores. Va
  con la fila 4.4; no se cambió la lógica de stock.
- **La anticipación mínima de 60 minutos es provisional**
  (`RESERVATION_MIN_LEAD_MINUTES`): la decide el dueño.
- `pedidos.spec` también deja sus pedidos (lo mismo que pr-2 arregló en
  `pagos.spec`); no es de 1.7 y queda para cuando se toque ese archivo.
- **Hecho en local el 2026-10-15**, sobre la pila (`npm run ci:local --
  --seguir` en `fase/pagos-y-reservas-3`, contra el Supabase local): la
  migración aplicada dos veces sin error después de `20261015040000` y los
  tipos sin cambios; `verify:schema` 2000/2000 (con §5d y §8l); el build; y
  las 109 e2e, entre ellas `pagos.spec`, `rendimiento.spec` (con
  `/admin/ordenes`) y las que abren «Nueva orden» (`pedidos`, `clientes`,
  `mapa`, `personal`, `roles`). `20261015050000` no redefine ninguna función
  de `20261015040000`; sí `create_order` (la de H28 más el bloque de las
  formas de pago, sin quitar nada) y `audit_business_change` (sin la rama
  de `payment_settings`, que pasa a `audit_payment_settings`). Queda: en
  producción, después de `20261015040000`, con respaldo previo y en horario
  sin uso (toca `create_order`).

#### 1.8 · IA: topes (2026-10-15, en producción: PR #85)

**Por qué.** El dueño fijó 1 USD por semana (hasta 1,50; en producción con
1.4) y **6 USD por mes**, los dos en Configuración. Faltaban el mensual,
saber por qué se frenó la IA (una semana «fallido» del lunes decía «Sin
propuestas (ver nota del lote)» sin ninguna nota) y el hallazgo IA-TOPE-01
de la revisión final: la sesión del dueño (o un XSS en el panel) podía
cerrar a costo 0 la reserva de la Edge Function, y el costo real de esa
llamada nunca entraba en el tope.

**Hecho** (detalle en `docs/02`, «Los topes de la IA», y `docs/16` §8 y
§11):
- **La base** (migración `20261015060000`): el tope mensual
  `ai_monthly_budget_usd` (6 de fábrica; `ai_monthly_cap_max` = 6;
  `validate_app_setting` de 0 a 6, número JSON); lo gastado del mes por el
  mes calendario de Quito (`ai_spent_this_month`), con la misma regla que la
  semana, que pasa a vivir en `ai_spent_since`; `ai_reserve` frena por el
  semanal o el mensual y dice cuál (`cap`; el mensual si se pasan los dos);
  `ai_runs.note` (hasta 300), que `ai_log_run` valida y guarda también al
  cerrar una reserva; `ai_runs.reserved_by` (la sesión que la abrió:
  `ai_reservation_owner`, el `session_id` del token o `service_role`), y
  solo esa sesión cierra la reserva; `ai_budget_status` y `ai_week_input`
  con `month_cap` y `month_spent`. Las cinco funciones internas nuevas van
  en la lista blanca y en la matriz §4b.
- **La IA** (`lib/ai` y su espejo de Deno): la cuenta local mira también el
  mes (`createBudget` con `MonthlyBudget`; `prepareWeek` lo arma con lo que
  manda la base); el tope de la base llega con cuál frenó (`BudgetExceeded`
  `monthly` o `weekly`); y toda corrida que se frena o no sirve lleva su
  motivo a `ai_runs.note`: el tope (local o de la base), el paso que no
  empieza por tiempo, la reescritura que se salta por tiempo
  (`logSkippedStep`, sin costo), un fallo del proveedor, una respuesta fuera
  del esquema, la falta de clave y la semana que queda «fallido» sin llamar
  a la IA (sin publicaciones, datos personales en el tablero o un resumen
  que no se pudo leer; también sin costo). `ledger.ts` la recorta a 300
  (`RUN_NOTE_MAX_CHARS`, por caracteres como `char_length`). El correo de la
  semana suma el gasto del mes y `npm run ai:week` lo imprime.
- **El panel:** Marketing → Contenido dice «Gasto de la IA esta semana: X de
  Y · este mes: A de B» y, junto al estado de la semana, «Por qué se detuvo
  la IA (fecha): motivo» de la **última** corrida de la semana (si la última
  salió bien o sigue en curso, nada; si es una reserva de hace más de 10
  minutos, que la corrida se cortó sin anotar su costo), con la fecha y los
  montos en el idioma del panel; si la nota no se puede leer, falta solo
  esa línea (`marketing.contenido.nota` en el registro). Configuración →
  Marketing tiene el campo del tope mensual (de 0 a 6, con centavos; los
  topes de ese formulario pasan a `lib/ai-settings-pure.ts`, porque
  `competition-pure.ts` pasaba de 300 líneas) y muestra y guarda solo los
  campos que la base devolvió (`aiSettingsFrom`). Configuración →
  Integraciones ya no dice que la clave de Claude sirve para traducir (y
  `docs/08` tampoco). Seis textos `admin.*`, en español e inglés a mano y
  en `copia_en` en los otros cinco idiomas.
- **Pruebas:** `verificar-ia-semanal.sql` §5 (nueva; las reservas que §4
  inserta a mano llevan dueño); `verificar-candado-ia.mjs` reserva lo que
  queda del tope más cercano (semanal o mensual); `verify:schema` §8w y la
  matriz; la unitaria nueva `ia-topes` y las ampliadas `ia-registro`,
  `ia-tiempo`, `ia-semanal`, `ia-datos`, `contenido` y `contenido-gasto`; y
  una segunda prueba en la e2e `contenido-semana` (6,01 rechazado con el
  mensaje de la base, el mensual en 0, el freno visible en Contenido y de
  vuelta a 6; borra sus corridas frenadas y limpia las simuladas también del
  mes).

**Revisión** (2026-10-15, dos revisores: 1 hallazgo medio y 6 bajos, todos
corregidos en un commit aparte, en la misma migración porque no se había
publicado):
- **(medio)** Una semana «fallido» que no llega a llamar a la IA (el cron
  del lunes con el tablero vacío, datos personales en el tablero o un resumen
  que no se pudo leer) no dejaba ninguna fila en `ai_runs`: Contenido decía
  «Sin propuestas (ver nota del lote)» sin nota, justo lo que la fila venía a
  arreglar. Ahora `runWeeklyBrief` anota ese motivo como un paso sin costo
  (`brief.ts`; si la base no responde, el motivo de eso se suma a la nota).
  La nota de los datos personales dice dónde están, nunca el dato.
- La reserva se ataba al **usuario**: con un XSS en el panel, la sesión del
  dueño podía cerrar a costo 0 la reserva de `npm run ai:week`, que entra
  con la misma cuenta, y su costo real no entraba en el tope. Ahora es de la
  **sesión**: `ai_reservation_owner()` toma el `session_id` del token (cada
  inicio de sesión de Supabase Auth tiene el suyo y lo conserva al
  refrescar), validado como uuid; sin él, el usuario o el rol.
- Una reserva huérfana (la función murió a mitad de una llamada) quedaba
  como la última corrida de la semana, sin nota y para siempre: Contenido
  ahora dice que esa corrida se cortó sin anotar su costo y que cuenta a su
  peor caso (los 10 minutos son los de `ai_spent_since`; una unitaria lee la
  migración y los compara).
- Con la web publicada antes que la migración, el formulario de la IA se
  trababa en el mensual («Clave de configuración desconocida.») y no
  guardaba el plazo, el margen ni el correo. Ahora muestra y guarda solo lo
  que la base devolvió (`aiSettingsFrom`); si la lectura falla, no ofrece
  valores de fábrica que pisen los reales (regla C11).
- La fecha de la nota del freno salía siempre en español: ahora la fecha y
  los montos de Contenido van en el idioma del panel (`getLocale`).
- Pruebas que no fallaban: la unitaria del tope de la base ahora exige que
  la cuenta local del mes suba con lo que devuelve `ai_log_run`, y la e2e
  compara la línea del gasto entera con los cuatro montos de
  `ai_budget_status` (el mes en 0).

**Verificado en local** después de la revisión (sin tocar producción ni la
API de Anthropic):
- la migración aplicada dos veces sin error y los tipos regenerados
  (`ai_runs.note`, `ai_runs.reserved_by` y las cinco funciones);
- `npm run check`: 100 archivos de unitarias, 777 pruebas, ESLint sin
  errores, Prettier, secretos, i18n (7 idiomas, 4269 claves) y knip en
  verde;
- `verify:schema` 2018/2018 con las Edge Functions servidas (ninguna sección
  omitida; §8w con una segunda sesión del dueño) y privilegios 554/554
  iguales a la lista blanca;
- las 15 pruebas SQL de `suite.json` (en `verificar-ia-semanal.sql`, §1 se
  omite sin pg_net y §2 a §5 pasan); 13 mutantes de la migración (sin el
  mensual, el semanal primero, el mes o la semana en UTC, cualquiera cierra
  una reserva, la reserva sin dueño, la reserva del usuario y no de la
  sesión, el `session_id` sin validar, la nota sin validar o sin guardar al
  cerrar, `ai_budget_status` o `ai_week_input` sin el mes, 6,01 aceptado),
  todos detectados;
- `verificar-candado-ia.mjs` en verde, y en rojo con el candado quitado o
  movido después de leer lo gastado;
- el espejo de Deno al día y los tipos de `ai-weekly` en verde;
- el build y las e2e `contenido-semana` (las dos), `contenido`, `marketing`,
  `configuracion`, `clientes` y `rutas-panel`, con las Edge Functions
  servidas: 14/15 a la primera. La que falló pidió un guion y la base
  respondió el cupo («Ya se escribieron los guiones de esta semana.»): los 5
  de la semana los habían gastado corridas locales anteriores (la base local
  se reutiliza; en la CI es nueva). Con esos guiones de prueba borrados,
  `contenido-semana` pasó 2/2;
- `npm run ai:eval -- --simulado`: 3 casos listos, 0 USD (el resultado se
  borró).

**Para publicar** (con permiso del dueño, en este orden):
1. la migración `20261015060000`, fuera del lunes 06:00–06:10 y sin una
   corrida de la IA en curso: es de expansión (la `ai-weekly` publicada abre
   y cierra sus reservas con `service_role`, y la web de hoy ignora los
   campos nuevos), pero una reserva abierta antes de aplicarla no la cierra
   nadie (queda a su peor caso) y la restricción de dueño quedaría sin
   validar;
2. `supabase functions deploy ai-weekly` (las notas, también la de la semana
   sin publicaciones, y el mes en la cuenta local y en el correo);
3. la web (Vercel publica `main`). Si saliera antes de la migración no se
   rompe nada: faltarían la línea del gasto, la nota y el campo del mensual,
   y el formulario guardaría lo demás.

**Queda:**
- `npm run ai:week` usa su propia clave del entorno: en ese camino el tope
  depende del costo que reporta el propio script (IA-TOPE-01 protege la
  clave de Vault, la de la Edge Function); desde la revisión, el panel ya no
  puede cerrarle sus reservas, porque son de otra sesión;
- el panel muestra solo la nota de la última corrida de la semana; las
  anteriores quedan en `ai_runs`;
- los seis textos nuevos del panel siguen en inglés en fr, it, de, pt y zh
  (`copia_en`);
- sigue pendiente lo que pidió el dueño para cambiar un tope (credenciales y
  motivo); el cambio ya queda en Gerencia → Bitácora
  (`config.setting_changed`);
- la e2e nueva pone el mensual en 0 unos segundos: va en el mismo archivo
  que la otra prueba que llama a la IA para no cruzarse con ella cuando la CI
  corre con varios workers;
- la e2e `contenido-semana` dejaba en la semana el guion que escribe (la
  semana no se borra por la API) y en la laptop, con la base reutilizada, la
  sexta corrida de la misma semana chocaba con el cupo de 5 guiones (pasó en
  el `ci:local` de 2.5). **Resuelto el 2026-10-15 en la rama de 2.5:** la
  prueba borra al final, con `service_role` (solo en local y en la CI), el
  guion que escribió; los cinco que habían dejado las corridas anteriores se
  borraron a mano de la base local.

#### 1.9 · CI barata y `npm run ci:local` (2026-10-15, en `main`: PR #82)

**Por qué.** GitHub Actions (repositorio privado gratis) da 2 000 minutos al
mes y se acabaron el 13-oct: del 10 al 13-oct hubo 77 PR y cada PR y cada
push a `main` corrían la revisión pesada (~16 min). La cuenta quedó en «Usage
blocked» hasta el 1-nov y el dueño no quiere pagar. Pidió: la rápida en cada
PR, la pesada solo a pedido, nada por cambios de documentos, con caché;
devolver a GitHub el respaldo nocturno y el vigilante, y un solo comando que
repita la pesada en la laptop.

**Hecho en la rama** (detalle en `docs/08`, «Calidad y CI»):
- `.github/workflows/ci.yml`: la rápida (`check`, ~3 min) en cada PR; un
  push a `main` ya no corre nada (`main` solo recibe PR que ya la pasaron:
  repetirla al fusionar gastaba la mitad de los minutos; GitHub no lo impone
  sin protección de rama, es regla de trabajo); la pesada (`schema`) solo con
  la etiqueta `ci-completa` en el PR o con «Run workflow» (su casilla `e2e`
  deja fuera el build y Playwright, ~12 de los ~16 min); nada corre si el
  cambio solo toca `docs/`, `.md`, `graphify-out/` o `.graphifyignore` (los
  `.md` de `ai/`, `CLAUDE.md` y `AGENTS.md` sí cuentan); caché de
  `.next/cache` (solo la reusan las corridas siguientes del mismo PR). Un job
  saltado (otra etiqueta, «Run workflow») lleva otro nombre, calculado con la
  condición de su `if`, para que su check «skipped» no tape uno en rojo.
  Sin caché de Chromium: sin corridas en `main` casi nunca acertaba y el
  ahorro era de segundos.
- La lista de pruebas SQL vive solo en `scripts/sql/suite.json`: la leen la
  CI y `ci:local`. Al rebasar sobre G02b entró `verificar-cajas-y-arbol.sql`
  (después de `verificar-acceso-en-vivo.sql`, el orden de G02b); el paso de
  la CI lee la lista a una variable y falla si viene vacía (con `bash -e`, un
  fallo dentro de la lista de un `for` daba verde sin ninguna prueba).
- Al rebasar sobre `fase/ia-arreglo` (`fase/ci-barata-3`, que va después de
  la IA): el candado del tope de la IA (`scripts/verificar-candado-ia.mjs`,
  dos sesiones a la vez; no es un `.sql`, así que no va en `suite.json`)
  queda como paso propio del job `schema`, después de las pruebas SQL, y
  como paso `candado` de `ci:local`, con el psql del contenedor
  (`PSQL_DOCKER`, que ya no se hereda de la terminal). Ninguna otra prueba
  SQL toca `ai_runs`: correrlo al final no cambia lo que prueba.
- `npm run ci:local` (`scripts/ci-local.mjs` y `scripts/ci-local-pure.mjs`):
  la pesada en la laptop, paso por paso, con cronómetro y resumen; se niega
  si `supabase status` no es de la máquina.
- `scripts/verificar-privilegios.mjs` acepta `DB_CONTAINER` (el psql del
  contenedor): en la laptop no hay psql. Deja fuera, además de las de
  trigger, las funciones de event trigger: en producción existe
  `public.rls_auto_enable()`, la que instala Supabase para su event trigger
  `ensure_rls` (activa RLS en tablas nuevas), que no se llama por la API y
  aparecía como diferencia (lo que anota «EN PRODUCCIÓN · H25–H27 e
  Integraciones», «se excluye de la revisión de privilegios», ya es cierto).
- `respaldo.yml` y `vigilante.yml` sin cambios de lógica: vuelven solos el
  1-nov. Sus comentarios dicen cuántos minutos gastan y que mientras tanto el
  respaldo corre en la laptop (fila 1.2).
- lint-staged pasa Prettier también a los `.md` de la raíz, porque un cambio
  solo de documentación ya no corre la CI.
- `docs/00` v1.36 (la 1.35 es de G02b): B10 pasa a 🟡 (la pesada depende de
  pedirla) y todo PR con migración o cambio de SQL la pasa antes de
  fusionarse. `CLAUDE.md` y `AGENTS.md` (idénticos) dicen que la suite y las
  e2e corren en la pesada a pedido o con `npm run ci:local`, con permiso
  explícito en local.
- Pruebas: `tests/unit/ci-local.test.ts` (opciones, plan, la guardia de «solo
  esta máquina», la lista SQL única y que la CI no la lea en silencio vacía,
  los disparadores sin push a `main`, el filtro de rutas, el nombre de los
  jobs saltados y la misma CLI en la CI, `generar-tipos` y `ci-local`).

**Verificado al escribirlo:** la unitaria nueva y la suite unitaria completa,
ESLint, Prettier, el escaneo de secretos y la sintaxis de los tres workflows.
Tras rebasar sobre G02b y aplicar la revisión (2026-10-15): `typecheck`,
`lint`, `format:check`, las 617 unitarias, `i18n:check`, `dead-code`, el
escaneo de secretos y el YAML de los tres workflows.
**Verificado de punta a punta el 2026-10-15** con `npm run ci:local --
--seguir`, tres veces sobre la pila completa (`fase/pagos-y-reservas-3`: la
IA, 1.9 y 1.7), contra el Supabase local que dura y con las Edge Functions
ya servidas. Antes de la primera, `verificar-contabilidad.sql` ya fallaba en
esa base por los activos que deja la e2e (arreglado en esta rama, `docs/36`
§8). Las dos primeras corridas pasaron los diez primeros pasos y se
tropezaron en las e2e con cuatro pruebas que no eran de 1.9, todas
arregladas: `marketing.spec` (la aserción de Sectores que la IA reescribió
sin el filtro de lo visible; el arreglo va en `fase/ia-arreglo`),
`gerencia-clientes.spec` (buscaba al cliente de la CI, que la suite elimina
antes), `contenido.spec` (la compra que la corrida anterior dejó
«Comprada») y, una vez, `finanzas-avanzadas.spec` (la copia oculta del
streaming, «En observación»); el porqué está en `docs/08`, «Una base que
dura» y «El cliente de prueba no llega a las e2e». La tercera, sobre el
código final: «Todo en verde (11 pasos)» en 11 min 46 s: tipos al día;
privilegios 549/549; las 15 pruebas SQL de `suite.json`; el candado;
`verify:schema` 2000/2000; el build; y las 109 e2e, ninguna con
reintento.
**Sin verificar:** `ci.yml` en GitHub (no hay minutos hasta el 1-nov), y con
él que GitHub evalúe el nombre calculado de un job saltado; el paso del
vigilante (`--con-vigilante`), que no se corrió en la laptop a propósito:
deja detecciones y una alerta de prueba en una base que dura, y
`verificar-vigilante-corrida.sql` solo vale en una base nueva; y
`verificar-privilegios.mjs` contra producción (la exclusión de
`rls_auto_enable()` sale del hallazgo anotado en «EN PRODUCCIÓN · H25–H27 e
Integraciones» y de que toda función de event trigger se declara `returns
event_trigger`; no se corrió allí).

**Queda:**
- crear la etiqueta una vez (`gh label create ci-completa …`, `docs/08`);
- el 1-nov, comprobar la primera corrida de la rápida, una pesada a pedido,
  el respaldo y el vigilante, y que con otra etiqueta los checks saltados
  salgan como «Rápida (no corre en esta corrida)» y «Pesada (no corre en esta
  corrida)»;
- decidir si la tarea local del respaldo se apaga o queda como segunda copia.

#### 2.3 · Órdenes de hoy e historial (2026-10-15, en producción: PR #86; el arreglo de Caja, PR #87)

**Por qué.** El dueño pidió que Órdenes muestre solo lo de hoy y que el
historial sea de quien deba verlo. Órdenes no filtraba por fecha y «Ver
órdenes más antiguas» servía de historial, de 50 en 50, a todo el que tenía
`orders.view` (Caja y Empleado incluidos).

**Hecho** (detalle en `docs/03`, «Cambios de 2.3», y `docs/02`, «Órdenes de
hoy e historial»):
- **La base** (migración `20261015080000`): el permiso `orders.history` («Ver
  el historial de órdenes»), en el rol Contabilidad; la regla
  `order_visible_without_history` (creado o cambiado en el día de Órdenes,
  abierto o reserva que viene) en las policies de lectura de `orders`,
  `order_items`, `order_events` y `order_delivery`; el día de Órdenes,
  `orders_day_start`, que cambia a las 06:00 de Quito;
  `orders.state_changed_at` con su disparador (sin ella, cobrar o cerrar un
  pedido abierto de ayer lo dejaba fuera de la policy de lectura y Postgres
  rechazaba el cambio); tres índices parciales; y `track_orders` (v1), que
  ya nada llamaba, sin EXECUTE. Las funciones de la regla no llevan `set
  search_path` a propósito (se incrustan y usan los índices; `docs/02` y S4
  de `docs/00`).
- **Órdenes** muestra lo de hoy, lo abierto de días anteriores con su fecha
  («Del 14 oct») y las reservas que vienen; «Ver más órdenes» pagina dentro
  de eso y «Ver el historial completo» aparece solo con `orders.history`.
  Un pedido de cualquier día se abre por su id (`?pedido=<uuid>`), con la
  tarjeta abierta y sus acciones.
- **Gerencia → Órdenes** (pestaña nueva, `orders.history`): el historial con
  filtros por fechas, estado, tipo y nombre del cliente en la dirección
  (`lib/order-history-pure.ts`, regla S11), de 50 en 50; la lista no
  muestra datos de contacto (es de la pantalla: el permiso lee la fila
  entera) y cada fila abre su pedido en Órdenes («Abrir», con `orders.view`
  o el dueño). Las pestañas de estado son las mismas de Órdenes
  (`applyOrdersFilter`, compartido).
- **De paso:** quien ve a los clientes (`customers.view`, G06) ya entra a
  Gerencia; una unitaria exige que todo permiso de una pestaña de Gerencia
  abra Gerencia. `customers.export` solo ya no abre Clientes.
- **Semilla de demostración:** fija `state_changed_at` con la fecha del
  pedido; si no, el día que se siembra Órdenes mostraría todo lo sembrado
  como «cambiado hoy».
- 55 textos `admin.*` (es y en a mano; `copia_en` en los otros cinco, salvo
  tres traducidos a mano); sale `admin.orders.load_older`.

**Revisión de 2.3** (dos revisores, 9 hallazgos: 1 alto, 2 medios y 6
bajos; el alto y uno de los medios son el mismo; todos corregidos en el
segundo commit de la rama, con la migración editada en su lugar porque no
se aplicó fuera de la base local):
- **Alto/medio — lo cerrado de días anteriores se había quedado sin
  pantalla,** ni para el dueño: Órdenes ya no lo listaba y el historial era
  de solo lectura, así que pagar al motorizado los envíos de la semana,
  revertir un cobro de ayer, facturar, reactivar o eliminar no tenían dónde
  hacerse. Arreglo: `SingleOrderView` (`?pedido=<uuid>`, `loadAdminOrder`,
  sin la regla del día; la base decide y valida), «Abrir» en cada fila del
  historial y en «Últimas órdenes» del inicio (sin prefetch: cada fila es
  otro pedido), cuyo «Ver todas» lleva al historial. E2e: el dueño revierte
  el cobro de un pedido de 2024 y paga al motorizado un envío de 2024, los
  dos desde el historial; el encargado de caja no abre por id un pedido
  viejo.
- **Medio — §8z no probaba la entrega, los cambios del plato,
  `orders.history` sin `orders.view` ni la sucursal** (y N98 los daba por
  probados). `scripts/sql/verificar-ordenes-historial.sql` (nueva, en
  `suite.json`): dos sucursales, cinco tablas, el empleado, un rol con
  `orders.history` sin `orders.view` en cada sucursal, Contabilidad y el
  dueño, en una transacción que se deshace. Se probaron 12
  mutantes de las policies y de la regla: los 9 que abren
  algo se detectan; los 3 que solo le quitan la regla repetida a una hija
  son equivalentes (su subconsulta sobre `orders` ya pasa por la policy de
  `orders`), así que el escenario del hallazgo (coordenadas de domicilios
  viejos por `order_delivery`) no se daba; queda escrito en `docs/02`.
- **Bajo — el corte de las 00:00 partía el turno de la noche:** a las 00:10
  la base le escondía al personal un pedido cerrado a las 23:50 y revertir
  o reactivar no llegaba (0 filas, «Este pedido cambió en otra pantalla»).
  `orders_day_start(t)` reemplaza a `quito_today_start()` (que nunca salió
  de la base local; se borró a mano allí): el día cambia a las 06:00
  (`ORDERS_DAY_CHANGE_HOUR`, comparada con la migración por una unitaria).
  La marca «Del 14 oct» y los indicadores siguen por día de calendario.
  Prueba: los bordes de la función (00:10, 05:59:59, 06:00…) en la prueba
  SQL y en §8z, que además pide a la base el inicio del día para sus bordes.
- **Bajo — el seguimiento por enlace:** `docs/03` lo ponía entre las
  funciones «con sus propios permisos», pero `track_orders_v2` responde a
  quien tenga el uuid, sin límite de antigüedad. Corregidos `docs/02`, `03`
  y `06`; `track_orders` (v1), que nada llamaba, sale de la API.
- **Bajo — «sin datos de contacto» era de la pantalla,** no del permiso:
  `orders.history` lee la fila entera por la API (como antes `orders.view`).
  Queda escrito así en la migración, `docs/02`, `docs/03`, el texto de la
  pestaña y el CHANGELOG.
- **Bajo — «Ver más órdenes» volvió al inglés** en fr, it, de, pt y zh: se
  restauran a mano esa traducción, «Ver órdenes más antiguas» (la de antes)
  y la pestaña «Órdenes» de Gerencia, y salen de `messages/pendientes`.
- **Bajo — con solo `customers.export` se entraba a Clientes y se veía un
  error** (la base no le lista los requerimientos y escondía el botón de
  exportar): Clientes y Gerencia se abren con `customers.view`; unitaria
  con un rol que solo exporta.
- **Bajo — el historial paginaba solo por `created_at`:** con la semilla
  (pedidos al minuto) se saltaban pedidos con la misma hora en el borde.
  Órdenes y el historial ordenan por hora e id, el cursor lleva los dos
  (`<hora>_<id>`; una dirección vieja sigue valiendo) y cada consulta pide
  una fila de más (la última página ya no sale vacía; una página siguiente
  vacía dice «No hay más órdenes»). E2e: H33 con un empate en el borde y el
  historial con 52 pedidos y un empate, pulsando «Ver órdenes más antiguas»
  con los filtros puestos.
- **De paso, una e2e de 2.3 que podía fallar sola:** en la primera corrida
  de la revisión, «Órdenes muestra hoy y lo abierto» pasó al reintento
  («strict mode violation»: dos `orders-scope`). Órdenes se refresca sola
  (Realtime) y, mientras llega el streaming, React puede tener una copia
  oculta; `ordenes.spec` y la prueba nueva de `envios.spec` buscan ahora
  solo lo visible (`:visible`), como ya hacía la del encargado de caja.
  Repetida tres veces seguidas (15 de 15), sin reintentos. En la corrida
  siguiente le pasó lo mismo a `contenido.spec` (Marketing → Contenido,
  `weekly-brief`), que se arregló igual (3 de 3 repetida). Las dos fallaron
  en la primera página después de entrar al inicio, que con 2.3 enlazaba
  cada pedido de «Últimas órdenes» con su propio prefetch; esos enlaces y
  los del historial van ahora sin prefetch.
- **De paso, una prueba que dependía de la base local:**
  `verificar-contabilidad.sql` §2 y §4 borran los pedidos de la base dentro
  de su transacción, como §1: en la base que dura, «hoy» juntaba más de 150
  orígenes de las pruebas del día y «generar hoy» no llegaba a la nómina
  (falló en la primera corrida de esta revisión; en la CI la base es nueva).

**Verificado en local** (sin tocar producción), el 2026-10-15, después de la
revisión:
- la migración aplicada dos veces sin error y los tipos regenerados
  (`orders_day_start`); de los 1 884 pedidos de la base local, 163 cumplen
  la regla, y `EXPLAIN` sigue mostrando la regla incrustada con los cuatro
  índices (`BitmapOr`);
- `npm run check`: 101 archivos de unitarias, 797 pruebas, ESLint sin
  errores (las 6 advertencias de siempre), Prettier, secretos, i18n (7
  idiomas, 4323 claves) y knip en verde;
- `npm run ci:local -- --seguir`: «Todo en verde (11 pasos)» en 13 min 13 s
  con las Edge Functions servidas: tipos al día; privilegios 556/556 iguales
  a la lista blanca; las 16 pruebas SQL de `suite.json` (con
  `verificar-ordenes-historial.sql`); el candado de la IA; `verify:schema`
  2033/2033 (con §8z); el build; y las 115 e2e en un worker, ninguna con
  reintento (entre ellas las cinco de `ordenes.spec`, las dos de
  `envios.spec`, `rutas-panel` con `?pedido=`, `accesibilidad`, `contenido`,
  `roles`, `rendimiento`, `pedidos` y `caja`). Las dos corridas anteriores
  de la revisión: la primera con `verificar-contabilidad.sql` en rojo y un
  reintento en `ordenes.spec`, la segunda en verde con un reintento en
  `contenido.spec` (los tres, arreglados arriba).

**Para publicar** (con permiso del dueño, en este orden):
1. la migración `20261015080000`, con respaldo previo y en horario sin uso
   (cambia las policies de lectura de pedidos, como G03). La web publicada
   sigue funcionando: el personal sin historial ve solo lo de hoy y el dueño
   ve todo como antes; la web publicada ya no llama a `track_orders` (v1);
2. la web (Vercel publica `main`). **Al revés se rompe:** Órdenes pide la
   columna calculada, que sin la migración no existe, y quedaría vacía con el
   aviso de error; `npm run demo:sembrar` también la necesita. Si Órdenes
   muestra el aviso justo después de la migración, recargar el esquema de
   PostgREST (`notify pgrst, 'reload schema'`).

**Queda:**
- exportar el historial a CSV (era opcional; no se hizo);
- **decisiones del dueño:** si el seguimiento por enlace (`track_orders_v2`)
  deja de responder por pedidos viejos (por ejemplo, después de los 30 días
  que el navegador los recuerda), y si Contabilidad debe dejar de ver el
  contacto de los pedidos del historial (sería servir el historial por una
  RPC con solo esas columnas y quitar el brazo `orders.history` de las
  policies; entonces solo el dueño abriría la tarjeta de un pedido viejo).
  La hora del cambio de día (06:00) se decidió aquí: si el local llega a
  cerrar más tarde, se cambian la constante y la migración;
- **hallazgo previo de G05, arreglado el 2026-10-15 (migración
  `20261015090000`):** con `module_caja` encendido (en producción desde el
  14-oct), el encargado de caja no podía cobrar ni revertir un cobro en
  efectivo desde la tarjeta del pedido: `trg_orders_cash_session` ponía
  `cash_session_id` antes de que `trg_orders_staff_guard` comparara las
  columnas, y el guardián lo rechazaba. El disparador pasa a llamarse
  `trg_orders_turno_de_caja` y corre después del guardián (orden
  alfabético). Prueba en §8n: el encargado cobra y revierte desde la
  tarjeta con el turno anotado solo, y escribir `cash_session_id` a mano
  sigue rechazado (falla sin la migración: «cobro 403»);
- los 52 textos de 2.3 que siguen en inglés en fr, it, de, pt y
  zh (`copia_en`).

### RRHH y nómina · bloque 11b (2026-10-13, rama `fase/rrhh`, en curso)

- **G07 (parámetros legales):**
  - migración `20261013020000`, con 66 parámetros versionados (88 con los de
    G10 y G13) y la consola en `/admin/plataforma` (solo el desarrollador);
    una corrección desde el mismo día reemplaza la versión (`superseded`) y
    aprobar es todo o nada;
  - permisos de RRHH y nómina para todo el negocio; nadie da ni quita un
    permiso, ni suspende o cambia la contraseña de una cuenta, fuera de su
    alcance (D31);
  - pruebas en `verificar-rrhh.sql` §1, §4i y §4j, y `verify:schema` §8q.
- **G09 (ficha del empleado):**
  - migración `20261013030000`, con los tres niveles, las cargas, la región
    laboral y el cantón de los feriados, la confidencialidad y el
    autoservicio;
  - validaciones de la ley con mensajes claros, el IR con otros empleadores
    por año, y lo propio (D35): nadie cambia lo que mueve su propio pago; sin
    una cédula conocida, la base no deja cambiar fichas (falla cerrada);
  - RRHH → Personal y Mi ficha;
  - pruebas en `verify:schema` §8r, `verificar-rrhh.sql` y la e2e `rrhh.spec`.
- **G10 (documentos del empleado):**
  - migración `20261013040000` y Edge Function `employee-documents`, con el
    bucket privado sin policies;
  - abrir pide motivo, deja huella y dura 60 s;
  - liberación manual del dueño (D30);
  - pruebas en §8r, unitarias y la e2e;
  - **al publicar:** desplegar `employee-documents` y el `receipt-cleanup`
    nuevo.
- **G11 (horarios, marcaciones y novedades):**
  - migración `20261013050000`: turnos, marcaciones (sin cruces) y novedades
    (quién paga según el tipo) con la clasificación de horas al minuto;
  - la jornada se cuenta por día y por semana (con la semana entera), con los
    topes de adolescentes y de la lactancia; feriados nacionales y locales;
  - RRHH → Horarios y el botón de marcar en Mi ficha;
  - pruebas: casos de libro en `verificar-rrhh.sql` §3 y §3b, §8r y la e2e.
- **G12 (nómina mensual):**
  - migración `20261013060000`: nóminas, roles, rubros con su fórmula y
    ajustes; cálculo en SQL con los parámetros vigentes;
  - flujo borrador → revisada → aprobada → cerrada, con cuatro ojos; nada
    avanza si cambió algo después de calcular (la huella mira a las personas
    del mes, las sucursales, las nóminas anteriores y las versiones legales
    de esos días), con bloqueos o con avisos legales sin confirmar;
  - décimos acumulados pagados en el último mes de su periodo aunque la
    persona pase a mensual; IR con otros empleadores del año; multas y
    faltantes de caja solo con reglamento interno;
  - RRHH → Nómina, roles de pago para imprimir y «Mis roles de pago».
- **G13 (liquidaciones, vacaciones y utilidades):**
  - migración `20261013070000`: salidas con su liquidación según la causa y
    cuatro ojos (D34: solo lo propio de la salida), saldo de vacaciones,
    utilidades con el salario digno, y el acta para imprimir;
  - RRHH → Anual y salidas, «Registrar salida» en la ficha y «Mis
    vacaciones»;
  - quien sale pierde el panel al registrar la salida (vuelve si se
    cancela) y, con la salida pagada, puede reingresar;
  - pruebas: los casos de libro exactos en `verificar-rrhh.sql` §5 a §8 y la
    e2e.
- **Revisiones adversariales** (con verificador independiente):
  - **primera:** 60 hallazgos, corregidos;
  - **segunda:** 45 hallazgos (39 confirmados y 6 descartados por ser
    decisiones documentadas) más 16 de su crítico, todos corregidos;
  - **tercera** (G07 a G13 completos): 51 confirmados y 1 dudoso, más 7 de
    su crítico, todos corregidos (detalle en `docs/21`, G12);
  - cada corrección tiene la prueba que falla si se quita (§3b, §4g a §4j y
    §8a a §8f), comprobado con mutantes: 32 de 33 en la segunda y 47 de 48
    en la tercera hacen fallar la suite; el que sobrevive lo cubre una
    segunda defensa.
- **Pruebas en local:** `verify:schema` 1155/1155, `verificar-rrhh.sql` (20
  tandas), `npm run check`, `npm run build` y la e2e de RRHH y de las rutas
  del panel.
- **Pendiente:**
  - **del contador** (`docs/25` §8): el 10 % de servicio, el ajuste IPCEG de
    Galápagos, la fracción de año del desahucio, el proporcional del D14, la
    base del tope del salario digno y los demás valores provisionales;
  - la simulación con los casos de libro antes de aprobar un valor legal
    (G07);
  - el aviso de la cuota de mayores de 40 (falta el porcentaje, pregunta 33);
  - el job de purga de las nóminas y liquidaciones de más de 7 años
    (`docs/02`, conservación; el plazo ya es el parámetro
    `payroll_record_retention_years`);
  - **del abogado:** la ventana de la mejor remuneración (pregunta 38);
  - DR35 (libro diario);
  - **del contador:** las casillas del RDEP de la liquidación (pregunta 39),
    el tipo de pago de Salarios en Línea (pregunta 40), el plazo de las
    novedades del IESS (pregunta 41), el cambio de régimen con 103 hechos
    (pregunta 44) y los décimos que cruzan de región o de RUC en Salarios
    en Línea (pregunta 45);
  - **del abogado:** el traslado a otro RUC (pregunta 42) y si los 15 + 15
    días de la consignación son hábiles (pregunta 43).
  - los parámetros del IR de cada año (tabla, fracción básica y canasta)
    antes de su primera nómina: G07 trae los de 2026. Sin ellos, la nómina
    y el anexo de ese año se detienen con un error claro (nunca usan 0).
- **G14a (calendario de obligaciones y declaraciones):**
  - migración `20261013080000`: el calendario por RUC desde la fecha de
    inicio (D36), con las fechas de la ley como parámetros; las obligaciones
    de los eventos; «hecho» con comprobante; el 103 y el cuadre del IESS con
    cuatro ojos; recordatorios sin datos personales (D37);
  - Edge Functions `compliance-files` y `compliance-reminders`;
    `employee-documents` usa ahora el mismo `_shared/private-files.ts`, y
    `receipt-cleanup` borra también los comprobantes descartados;
  - RRHH → Declaraciones;
  - revisión adversarial: 45 hallazgos confirmados (fechas, declaraciones,
    seguridad y pantalla), todos corregidos con su prueba (§9b);
  - pruebas: `verificar-rrhh.sql` §9 y §9b, `verify:schema` §8r y §4b
    (1321/1321 en local), e2e.
- **El crítico de la revisión de G14a** (8 hallazgos, todos corregidos con
  su prueba en `verificar-rrhh.sql` §9c y comprobados con mutantes; D39):
  - quién tuvo personal sale de los roles y de la historia de sucursales
    (los traslados ahora tienen fecha), no de la ficha de hoy; un traslado a
    otro RUC es salida en uno y entrada en el otro;
  - el régimen rige desde el ejercicio que se dice; la primera
    configuración no deja historia; el dueño corrige la historia en
    Declaraciones → Ajustes;
  - lo que el sistema retira revive si vuelve a corresponder, y un aviso de
    cambio de sueldo no se borra;
  - la planilla del IESS avisa las novedades del mes; nace «pagar o
    consignar la liquidación»; el calendario ya no manda el sueldo ni la
    causa de cada aviso; el 103 se rotula semestral con el régimen del
    ejercicio; y las fechas que faltaban tienen prueba;
  - de paso: mover la fecha de inicio con muchas obligaciones ya no se cae
    por el tamaño de la bitácora, y Salarios en Línea toma el RUC de cada
    rol.
- **G14b (anexo RDEP, 107 y Salarios en Línea):**
  - migración `20261013090000`: los datos del IR por año, el anexo con cada
    casilla, el 107, las filas del CSV con el encabezado del portal y el
    archivo armado por `compliance-files` con motivo y huella (D38);
  - Declaraciones → «Anexo RDEP y 107» y «Salarios en Línea», y «Mis
    formularios 107» en Mi ficha;
  - pruebas: `verificar-rrhh.sql` §10 y §10b, unitarias del XML (XSD), el
    ZIP y el CSV, y la de punta a punta del archivo en local.
- **La revisión adversarial de G14b** (46 hallazgos confirmados y 7 de su
  crítico, todos corregidos con su prueba en `verificar-rrhh.sql` §9d, §10c
  y §10d, comprobadas con mutantes; D38 y D39 ampliadas):
  - **el archivo** es el de lo aprobado: recalcular o devolver lo borra,
    presentar lo pide, lo presentado se entrega tal cual y su huella es la
    de los bytes (en la codificación del ejemplo del portal);
  - **lo sensible:** sin `hr.sensitive` las filas llegan sin lo de salud,
    leerlas deja huella y por REST no se lee nada con los módulos apagados;
  - **el anexo:** bloquea sin lo de antes del sistema, guarda lo de otros
    empleadores por año, une el desglose del SRI-GP con la ficha, reparte
    bien un traslado entre RUC, usa el IPCEG en Galápagos, deja corregir
    después de presentar y numera los establecimientos por RUC;
  - **Salarios en Línea:** la jornada del periodo, la liquidación por el
    RUC y la región del día de la salida y en el periodo de sus fechas, y
    bloquea lo que el sistema no vio (meses antes del sistema, décimos que
    cruzaron de región o de RUC); el código sectorial se pone en RRHH →
    Personal → Cargos;
  - **la historia:** un traslado a otro RUC rige el día 1 y no cae en meses
    cerrados, su fecha se corrige, la nómina usa la sucursal del mes y la
    liquidación la del día de la salida; los avisos del calendario se
    recalculan y no se quedan con sueldos viejos;
  - **el panel:** los enlaces conservan el registro, el calendario lleva a
    las declaraciones anuales, el 107 se abre desde la fila del anexo y
    generar el archivo ya no se queda colgado;
  - **del contador:** el cambio de régimen con 103 hechos (pregunta 44) y
    los décimos que cruzan de región o de RUC y los meses antes del sistema
    en Salarios en Línea (pregunta 45).
  - verificado en local: `verificar-rrhh.sql` completo, 50 mutantes muertos,
    `verify:schema` 1456/1456, privilegios (391 funciones), e2e de RRHH y
    Personal, y el archivo de punta a punta con la Edge Function (el anexo
    presentado se baja idéntico; el CSV en UTF-8 con la huella de sus bytes).
- **G16a (contabilidad, el núcleo; rama `fase/contabilidad`):**
  - migración `20261013110000`: el libro diario de partida doble por RUC
    (DR35 decidido, D41, `docs/36`): plan de cuentas provisional con 48 roles
    del sistema, asientos y líneas que no cambian al aprobarse (B14), cuatro
    ojos (salvo el dueño), meses que cierran en orden con números sin huecos
    y se reabren solo el último, y lo por clasificar que no deja cerrar;
  - Contabilidad en el panel: Resumen, Asientos (lista, detalle, aprobar de a
    varios, editor con la suma en vivo, reversión), Libro diario, Mayor,
    Balance de comprobación (con CSV e impresión), Plan de cuentas y
    Periodos; el módulo `module_contabilidad` queda apagado;
  - pruebas: `verificar-contabilidad.sql` §1 (en la CI), la matriz §4b,
    unitarias y la e2e `contabilidad.spec`;
  - **G16b (hecho, 2026-10-13):** migración `20261013120000`: el IVA por
    línea en una sola función (`order_tax_lines`, con `prepare_invoice` v3),
    el gemelo SQL de `amountOnDay`, el motor de diferencias y los
    generadores de ventas, caja, compras, gastos, motorizados, nómina,
    salidas y utilidades, la corrida diaria (`accounting-daily`), la
    simulación sin escribir, clasificar, los estados financieros, las
    conciliaciones y el cierre del ejercicio; en el panel: Generar/Simular
    en el Resumen, el origen de cada automático, Clasificar en Plan de
    cuentas, Estados financieros, Conciliaciones y el cierre del ejercicio
    en Periodos. Probado en local: `verificar-contabilidad.sql` §1–§10 (los
    casos de libro al centavo: 777,27 · 681,13 · 556,94 · 17,00 · 3,10 ·
    12,50 · 8 % turismo · caja −1,50 · gastos de octubre), privilegios (449
    funciones), unitarias (gemelo de gastos) y la e2e;
  - **del contador:** las preguntas 46 a 50 de `docs/25` §8.
- **G03b (acceso en vivo, hecho el 2026-10-14, rama
  `fase/pulido-acceso-en-vivo`):** el dueño probó dar y quitar roles y vio
  que los módulos solo cambiaban al recargar. Migración `20261014010000`:
  `panel_access_signals` (un contador por persona, solo su fila por RLS,
  publicada en Realtime), `bump_panel_access` y disparadores en
  `staff_roles`, `temporary_grants`, `role_permissions`, `staff_members` y
  `profiles.role`; `my_permissions` devuelve `next_change_at`. Panel:
  `PanelAccessWatcher` escucha la señal, adelanta el menú y, si la pantalla
  actual se cerró, lleva a la primera que sí abre (`routeAfterAccessChange`).
  En producción el 2026-10-14 (PR #78, merge `0249f63`, migración aplicada
  con respaldo local antes-g03b); probado antes en local: `roles.spec` y
  `verify:schema` (1926 verificaciones).
  Probado en local: `verificar-acceso-en-vivo.sql` §1–§4, `verify:schema`
  §8l, `acceso-en-vivo.test.ts` y `roles.spec.ts` sin recargar.
- **G02b (cajas y árbol, hecho el 2026-10-14, rama
  `fase/g02b-cajas-y-arbol`; todavía no en producción):** el dueño probó
  Sucursales y pidió borrar una caja mal creada, que la bitácora diga cuál
  fue, armar el árbol de la cadena sin tanta vuelta y que todo el panel
  pregunte antes de borrar (pedido «confirmaciones» del 14-oct).
  - Migración `20261014030000` (siete funciones, sin DDL ni datos):
    `delete_cash_register` (solo una caja que nunca se usó: sin turnos, sin
    punto de emisión del SRI, sin asientos; nunca la web ni la única caja
    activa de una sucursal abierta; si tiene historial el mensaje dice las
    causas y pide renombrarla o desactivarla), `move_org_unit` y
    `move_branch` (solo mueven; si el destino es el actual devuelven
    `unchanged` sin escribir ni registrar), y `save_cash_register`,
    `save_org_unit`, `delete_org_unit` y `save_branch` con la misma lógica de
    G02 más dos guardas (la única caja `pos` activa de una sucursal abierta
    tampoco se desactiva; un nivel que es alcance de roles del personal no se
    borra) y la bitácora con nombres (`name`, `branch`, `kind`, `parent`,
    `active`, `renamed_from`, `from`, `to`; cinco acciones nuevas).
  - Gerencia → Sucursales: cada caja es un chip que abre su ventana
    (`RegisterChips`, `RegisterDialog`: cambiar el nombre, activar o
    desactivar con pregunta, borrar con pregunta de peligro; tocar el chip ya
    no la apaga al instante). El árbol de la cadena es un tablero de bloques
    con solo el nombre (`OrgTreeBoard`, `OrgTreeBlock`, `OrgBranchLeaf`, sin
    librería): un nivel o una sucursal se mueve arrastrando con el ratón o
    con «Mover» y un toque en el destino (celular y teclado, con
    `aria-live`), los destinos que harían un ciclo van deshabilitados
    (`canMoveUnit` y `orgForest` en `lib/branches-pure.ts`; la base lo
    vuelve a comprobar) y cada movimiento y cada borrado piden confirmación;
    crear y editar niveles y crear sucursales van en ventanas emergentes
    sobre `Dialog` (`OrgUnitDialog`, con «Agregar sucursal en este nivel» y
    «Borrar este nivel»; `BranchCreateDialog`); cerrar una sucursal
    (`BranchCard`) pregunta.
  - Gerencia → Bitácora dice cuál: `AuditDetail` y `AuditTarget`
    (`components/admin/audit/`) sobre `auditDetailParts` (`lib/audit-pure.ts`)
    pintan el nombre en «Sobre qué» (el UUID queda en `title`) y
    «activa/desactivada», «antes «X»», «en Matriz», el tipo, «debajo de Y» o
    «arriba de todo» y «de → a» con los estados traducidos.
  - **Un solo cuadro de confirmación para todo el panel:** `useConfirm`
    (`lib/use-confirm.ts`, lo puro en `lib/confirm-pure.ts`) y
    `ConfirmProvider` sobre `components/ui/Dialog` (props nuevas `role` y
    `describedBy`; `role="alertdialog"`, «No, volver» primero y con el foco,
    el botón que confirma dice lo que hace), montado en el layout del panel.
    Los 31 `confirm` del navegador del panel (29 en `components/admin`, 2 en
    `lib/order-flow`) pasan por el cuadro y 17 acciones que borraban,
    descartaban, terminaban o cerraban con un solo clic (nivel, permiso,
    RRHH, facturación, activos, caja, consultas guardadas, modelo 3D,
    comprobantes) ahora preguntan; 45 archivos usan `useConfirm`. Regla F2 de
    `docs/00` ✅ (v1.35) con `tests/unit/confirmaciones.test.ts`. 14 specs
    cambian `page.on("dialog")` por `acceptConfirms(page)` o
    `acceptConfirmIfShown` (`tests/e2e/helpers.ts`, que también gana
    `session` y `rpcAs`).
  - Textos: 60 claves nuevas en español e inglés a mano y en inglés con
    `copia_en` en los otros cinco idiomas (`admin.confirm`, las cajas, el
    tablero, la bitácora y la pregunta de cada pantalla; el espacio nuevo
    `admin.data` para las dos preguntas de `/admin/datos`); se corrige el
    texto de `branch.org_kind_created` («Creó un tipo de nivel del árbol») y
    se quita la clave huérfana `delete_unit`.
  - Probado en local: `npm run check` (579 unitarias, entre ellas
    `confirmaciones`, `bitacora`, `sucursales` y `funciones-publicas`; i18n
    con 4242 claves; knip), `verify:schema` 1938/1938 (§8k ampliada con las
    cajas y el árbol, dentro de `CAN_TOUCH_SHARED`), el SQL
    `verificar-cajas-y-arbol.sql` §1–§5 y los tipos regenerados contra el
    Supabase local (`delete_cash_register`, `move_branch`, `move_org_unit`).
    Las e2e (`sucursales.spec.ts` ampliada, `sucursales-arbol.spec.ts` nueva,
    `accesibilidad.spec.ts` con la pantalla y los 14 specs migrados) quedan
    pendientes de correr en la CI.
  - Pendientes que deja G02b:
    - `AccountPanel` (web pública) sigue con `window.confirm` y
      `clientes.spec.ts` con `page.once("dialog")` para «Eliminar cuenta»; si
      alguien monta el `ConfirmProvider` en la web, ese spec se migra junto;
    - `DataRetentionPanel` y la página `/admin/datos` siguen con textos fijos
      salvo las dos preguntas (DR4);
    - quedan copias de la cadena `FIELD` fuera de `branches`
      (`CertificateCard`, `ProductionCard`, `TaxPeriodsCard`,
      `TemporaryGrantsPanel`, `SessionsPanel`, `StaffRow`, entre otros):
      unificarlas en `accounting/ui`;
    - los hermanos del árbol van por nombre; ordenarlos a mano (`sort_order`
      en `org_units`, otra migración) solo si el dueño lo pide;
    - el arrastre con el ratón se prueba a mano (la e2e principal usa
      «Mover» + toque; la segunda prueba de `sucursales-arbol.spec.ts`
      arrastra en Chromium y, si resulta frágil en la CI, pasa a
      `test.fixme`);
    - **avisar al dueño antes del despliegue:** desde G02b no puede
      desactivar ni borrar la única caja activa de una sucursal abierta (el
      mensaje le pide crear o activar otra antes), y tocar un chip de caja
      abre su ventana en vez de activarla o desactivarla.
  - Al pasar a producción: migración con respaldo previo (como G03b, en
    horario sin uso: toca `save_branch` y `save_cash_register`, que el panel
    usa en vivo), y borrar cualquier dato de prueba que se cree.
- **Fase 2 · cerrar sesión y mapa (hecho el 2026-10-15, rama
  `fase/pulido-salir-y-mapa`, sobre G02b):** el administrador no veía
  «Cerrar sesión» porque el menú lateral (13 secciones, ~987 px) no se
  desplazaba: ahora la lista se desplaza (`min-h-0 overflow-y-auto`) y la
  cabecera y el pie quedan fijos. Botón «Salir» redondo (`SignOutIcon`)
  junto a tema e idioma en la barra superior del panel en el celular y en
  la web pública con sesión; `signOutThisDevice` (`lib/services/session.ts`)
  cierra solo este aparato (`scope: "local"`). Mapa: MapLibre 6 calcula su
  worker con `import.meta.url` y, empaquetado por Turbopack, salía vacío:
  el navegador cargaba `/pedido` como worker («Worker failed to load») y el
  mapa quedaba sin calles (visto con Playwright contra producción el
  2026-10-14, con `module_mapa` ya encendido). `scripts/copiar-maplibre.mjs`
  copia el worker y el código compartido a `public/maplibre/` (prebuild y
  predev, en .gitignore), `lib/maplibre-loader.ts` llama `setWorkerUrl`
  antes de crear el mapa en los tres mapas, y `proxy.ts` deja esos
  archivos fuera de la sesión y de la CSP de página. Pruebas: `mapa.spec`
  exige el worker de `/maplibre/` y ningún «Worker failed to load»;
  `cerrar-sesion.spec` (laptop, celular y web pública).
- **Fase 2 · los formularios de acceso esperan a hidratar (2026-10-15, rama
  `fase/login-antes-de-cargar`):** la prueba de pedidos a domicilio en
  producción mostró que tocar «Ingresar» antes de que React tomara la página
  hacía el envío nativo del formulario: recargaba `/login` y perdía lo
  escrito, sin aviso. `lib/use-hydrated.ts` (`useSyncExternalStore`: falso en
  el servidor, verdadero al hidratar) deja el botón de envío deshabilitado en
  el HTML del servidor en login, registro, recuperar y actualizar
  contraseña. `tests/e2e/acceso-antes-de-cargar.spec.ts` lo exige en el HTML
  y que se habilite al cargar (falla sin el arreglo).
- **Fase 2 · CORS de `ai-weekly` y `sources-collect` (2026-10-15, rama
  `fase/cors-funciones`):** al publicar la IA, el preflight (`OPTIONS`) de
  las dos funciones respondía 405 en producción: el navegador no mandaba
  el POST, así que «Preparar la semana», el guion, la variante (Marketing →
  Contenido) y «Recolectar ahora» (Competencia) fallaban en el panel
  publicado desde H23b y H24. El lote del lunes no se veía afectado: lo
  llama pg_cron desde el servidor. En la pila local Kong contesta el
  preflight, por eso las e2e pasaban. `_shared/cors.ts` (las cabeceras y
  `preflight`) en las dos funciones, y `tests/unit/funciones-cors.test.ts`
  comprueba que toda función que la web invoca contesta el preflight
  (falla sin el arreglo). Las otras siete ya respondían 200.
- **Fase 2 · arreglo de la IA (hecho el 2026-10-15, rama
  `fase/ia-arreglo`; migración `20261015040000`; en producción: PR #81):**
  toda corrida real de la IA semanal fallaba con un 400, porque
  `lib/ai/anthropic.ts` forzaba la herramienta (`tool_choice: {type:
  "tool"}`) y Claude Opus 5.5 no lo admite. Ahora (detalle en `docs/16` §8):
  `tool_choice` `auto`, la herramienta con `strict: true` y su nombre en el
  prompt; `tool-schema.ts` manda el esquema estricto (`additionalProperties:
  false`, sin mínimos, máximos ni largos), corrige las mayúsculas de los
  valores de lista y valida la respuesta contra el original; sin la
  herramienta o fuera del esquema, un reintento (`<paso>_reintento` en
  `ai_runs`); tope de tokens → «Respuesta cortada», sin reintento. Esfuerzo
  por paso (`output_config.effort`: `low` en resumen, crítico y reescritura;
  `medium` en guion y variante) y `max_tokens` de 8 000 a 10 000 para el
  pensamiento. Hora límite de 130 s en `ai-weekly` (la función se corta a
  los 150): no empieza lo que no cabe, corta la llamada que se pasa
  (anotando su peor caso) y, si no alcanza, salta la reescritura, que pasa a
  ser opcional (la semana queda «listo» con las propuestas que ya pasaron el
  crítico). Una **revisión del mismo día** (13 hallazgos, `docs/16` §8)
  cambió:
  - **el respaldo ante negativas**: sin `fallbacks` del proveedor (hacía dos
    intentos cobrados en una sola llamada, sin pasar por los topes: una
    llamada podía costar ~1,8 veces su peor caso y la semana pasarse del
    tope); ahora `run-step.ts` repite la llamada negada una vez en el modelo
    de respaldo (`cyber` → Opus 4.8, lo demás → Opus 5; `<paso>_respaldo`),
    con su propio peor caso y solo si cabe;
  - **el peor caso**: un solo intento al precio del modelo que se llama, con
    la entrada estimada a 2,5 caracteres por token más 1 000 por las
    herramientas (una cota estimada, no medida: falta medirla con
    `count_tokens`);
  - **el tope en la base** (migración): `ai_reserve` aparta el peor caso de
    cada llamada bajo un candado y solo si cabe con lo de todas las
    invocaciones; lo gastado es el de la semana real de Quito
    (`ai_spent_this_week`); `ai_log_run` cierra la reserva con el costo real
    y la duración (`ai_runs.duration_ms`); el tope va de 0 a 1,50 USD
    (`validate_app_setting`, `ai_weekly_cap`; Configuración acepta
    centavos); `npm run ai:week` usa `ai_budget_status` y la misma reserva;
    si no se puede anotar, el paso se detiene;
  - **los reenvíos**: solo lo que seguro no se cobró (429, 5xx, 529 o un
    `fetch` que no conectó); una conexión que se cae después de mandar, o un
    200 ilegible, se anota a su peor caso y no se repite; los scripts de
    Node cortan cada llamada a los 240 s;
  - **las instrucciones**: cada prompt del sistema cierra con
    `TOOL_DELIVERY_RULE` (el «responde solo con JSON» de las skills es el
    contenido; se entrega con la herramienta); los textos de `ai/` no se
    tocaron;
  - **la variante**: antes de gastar mira que quepan ella y su crítico; el
    panel distingue el tope de una variante floja;
  - **ante la duda, frena**: un tope o un gasto NaN, infinito o negativo no
    deja llamar, y un conteo de tokens inválido se anota a su peor caso.
  Probado en local: `tsc` (también `ai-weekly` con un tsconfig temporal),
  ESLint, Prettier, la migración con `verificar-ia-semanal.sql` (§1 a §4) en
  una transacción deshecha en el Supabase local, y todas las unitarias (93
  archivos, 639 pruebas; nuevas `ia-paso`, `ia-respaldo`, `ia-tiempo`,
  `ia-anthropic`, `ia-herramientas` e `ia-costos`, con el proveedor falso
  en `ia-proveedor-falso.ts`; `ia-privacidad` salió de `ia-lote`).
  `lib/database.types.ts` se editó a mano con las funciones y la columna
  nuevas (la CI lo compara con `supabase gen types`). Pendientes:
  - **desplegar antes del lunes 19-oct a las 06:00** (con permiso del dueño),
    **primero la migración `20261015040000` y después**
    `supabase functions deploy ai-weekly`: la función nueva llama a
    `ai_reserve`, y sin la migración cada paso se detiene sin gastar; la
    función vieja sí funciona con la migración aplicada;
  - la primera corrida real dirá el tiempo y el costo de verdad (`ai_runs`,
    con `duration_ms`): con ellos se confirman los esfuerzos, los
    `max_tokens` (el del crítico podría bajar) y la estimación de tokens;
  - **riesgo abierto del tiempo:** el resumen con su crítico cabe en los 130
    s, la reescritura casi nunca (y cada lunes la gramática del modo estricto
    compila en frío); la salida de fondo (una llamada por invocación con el
    estado en la base, el plan Pro o la API de lotes) espera aprobación;
  - alinear las secciones «Formato de salida» de las skills de `ai/` con los
    esquemas de las herramientas, en un PR de skill con la evaluación
    corrida (§9 de `docs/16`);
  - sigue pendiente el tope mensual y la nota del freno en `ai_runs` (pedido
    del 14-oct), y el cambio del tope con credenciales, motivo y bitácora
    que pidió el dueño. El mensual y la nota están hechos en la fila 1.8
    (rama `fase/ia-topes`, arriba); el cambio con credenciales y motivo sigue
    pendiente.
- **Fase 2 · segunda revisión de la IA (hecho el 2026-10-15, rama
  `fase/ia-arreglo`; se editó la misma migración `20261015040000`, que
  todavía no está en producción):** una revisión adversaria confirmó 20
  hallazgos sobre el arreglo anterior; se corrigieron todos los altos y
  medios y los bajos razonables (detalle en `docs/16` §8 y §11 y
  `docs/02`, «El tope de la IA en la base»):
  - **los montos (M1, PD-01, alto):** `ai_reserve` y `ai_log_run` pasaban
    el monto por `try_numeric` (6 decimales como mucho) antes de redondear,
    y los precios de la caché (0,20 y 6,25 por millón) dan 7 u 8: el
    respaldo casi nunca podía reservar, y un `critico_2`, un reintento o un
    guion con lectura de caché se pagaba y se perdía, con la reserva a su
    peor caso toda la semana. Ahora `ai_usd_ceil` (interna) acepta un número
    JSON con cualquier cantidad de decimales y lo anota hacia arriba a 4, y
    el cliente manda 6 decimales como mucho (`ledgerUsd`);
  - **rehacer una semana lista (EF-1, alto):** si la corrida forzada falla,
    no se guarda encima (`keepsReadyWeek` en la función y en `npm run
    ai:week`; la función responde el error con su motivo) y `ai_save_week`
    no deja pasar de «listo» a «fallido» (`invalid_state`, en el upsert);
  - **el tiempo (IA-API-01/EF-3, medio; EF-4, bajo):** ninguna llamada
    empieza sin el mínimo de su paso (`minStartMs`), también la primera y el
    respaldo; el resumen, la reescritura y la variante dejan el del crítico;
    la hora límite se cuenta desde que arrancó el worker (`edgeDeadline`;
    en la pila local, por petición);
  - **el candado (PD-02, medio):** `scripts/verificar-candado-ia.mjs` (en
    la CI, después de `verificar-ia-semanal.sql`) abre dos sesiones a la
    vez y falla si se quita `pg_advisory_xact_lock` o si se mueve después
    de leer lo gastado (probado con las dos mutaciones); §4 mira además que
    la reserva tome el candado;
  - **los bajos:** el panel muestra el gasto de la semana real y el tope
    recortado (`ai_budget_status`; M2, EF-7); las negativas antes de
    cualquier salida que el proveedor no cobra (`cyber`, `general_harms`,
    sin categoría) se anotan con costo 0 (IA-API-02); los lectores y el
    juicio de la respuesta son un solo contrato (IA-API-03); la negativa
    sin categoría también va al respaldo (IA-API-04, sin el «fallback
    credit»); el guion dice por qué no lo hubo (EF-2) y `ai:week` se
    detiene ante un tope o un fallo del registro (EF-6); la variante y la
    reescritura reservan con su crítico y cada intento le deja lugar (EF-5,
    PD-06); §4 prueba el lunes 00:00 de Quito (PD-03); unitarias del
    registro y de los cierres al fallar (`ia-reserva`, `ia-registro`;
    PD-04, con `lib/ai/ledger.ts`, que ahora comparten la función y
    `ai:week`); la prueba del peor caso dice lo que comprueba (PD-05); y
    `verify:schema` §8w recorre por la API `ai_budget_status` →
    `ai_reserve` → `ai_log_run` (PD-07).
  Probado en local (sin tocar producción ni la API de Anthropic): la
  migración aplicada dos veces sobre el Supabase local y los tipos
  regenerados (solo cambia `ai_usd_ceil`); `npm run check` (95 archivos de
  unitarias, 668 pruebas; nuevas `ia-reserva` e `ia-registro`);
  `verify:schema` 1977/1977 con las Edge Functions servidas;
  `verificar-ia-semanal.sql` §2 a §4 (§1 se omite sin `pg_net` en la base
  local) y `verificar-ia-datos.sql`; `verificar-candado-ia.mjs`, que además
  falló como debía con el candado quitado y con el candado después de leer
  lo gastado; el build y las e2e `contenido-semana` (ahora mira la línea del
  gasto de la semana), `marketing` y `configuracion` (9/9); y `npm run
  ai:eval -- --simulado` (3 casos listos, 0 USD). Pendientes:
  - **desplegar antes del lunes 19-oct a las 06:00**, con permiso del
    dueño y en el mismo orden: primero la migración `20261015040000`
    (ahora también con `ai_usd_ceil` y `ai_save_week`), después
    `supabase functions deploy ai-weekly`;
  - **sin hacer, a propósito:** el «fallback credit» del respaldo (beta
    `fallback-credit-2026-07-01`; abarata ~0,03–0,07 USD la escritura de
    caché de un respaldo, que es raro, y exige mandar el cuerpo idéntico:
    no vale el riesgo antes del lunes); mirar en dinero el resumen más su
    crítico antes de rehacer una semana lista (frenaría rehacerla aunque
    quepa con lo que de verdad cuesta; con EF-1 la semana ya no se pierde);
    usar la duración de la llamada anterior para el crítico (la del resumen
    sobreestima la del crítico: se usan mínimos fijos por paso); y la
    reserva del crítico de la variante consumida en la base por partes
    (pide que `ai_log_run` cierre una reserva en dos): queda una ventana de
    milisegundos entre que se anota la variante y se reserva su crítico;
  - **calibrar con la primera corrida real** (`ai_runs.duration_ms` y los
    tokens): los mínimos de tiempo (60/30/45 s), la estimación de 2,5
    caracteres por token (medir con `count_tokens`, que no se cobra) y los
    `max_tokens`;
  - los largos de `script_outline` (2 000) y `why` (1 200) juntos todavía
    no están en el esquema: una lista muy larga haría fallar el guardado
    (resuelto en la segunda ronda, abajo: se recortan al guardar).
- **Fase 2 · segunda ronda de la revisión de la IA (hecho el 2026-10-15, rama
  `fase/ia-arreglo`; se editó otra vez la migración `20261015040000`, que
  sigue sin estar en producción):** dos revisores encontraron 5 hallazgos en
  la corrección anterior (1 medio y 4 bajos); se corrigieron los cinco
  (detalle en `docs/16` §8 y §11 y `docs/02`):
  - **un largo de más tumbaba el lunes (medio):** el ejemplo «Buena 1» de
    `ai/examples.md`, que va en el prompt del estratega, trae un `best_time`
    de 85 caracteres, y el esquema pedía 60. El modo estricto no hace cumplir
    los largos: el juicio rechazaba la respuesta entera y el reintento del
    resumen casi nunca cabe en los 130 s, así que la semana quedaba
    «fallido» con el resumen pagado. Ahora los largos de texto (título,
    gancho, momento, cada línea del resumen y el texto de la publicación del
    guion) se anuncian en la descripción del campo y no rechazan la
    respuesta: `fitText` los recorta al largo de la base al guardar
    (`proposalRow`; también las líneas del esquema y del porqué juntas y las
    tres del resumen). Una propuesta sin título se descarta sola, y
    `TOOL_DELIVERY_RULE` dice que los largos del esquema mandan sobre los
    ejemplos. Esto cierra también el pendiente de arriba;
  - **Contenido sin el gasto (bajo):** si `ai_budget_status` falla (por
    ejemplo, la web publicada antes que la migración), la página ya no queda
    «degradada»: falta solo la línea del gasto y el error queda en el
    registro (`logError`);
  - **la parte del crítico en una reserva huérfana (bajo):** va en su propia
    columna (`ai_runs.followup_usd`); `ai_log_run` la suelta al cerrar y
    `ai_spent_this_week` la cuenta solo sus primeros 10 minutos. Antes una
    variante huérfana dejaba ≈ 0,48 USD apartados toda la semana en vez de
    ≈ 0,24, y una reescritura ≈ 0,52 en vez de ≈ 0,29;
  - **la línea del gasto vieja (bajo):** «Preparar la semana», el guion y la
    variante vuelven a leer la página también cuando fallan (pudieron
    gastar);
  - **el motivo real cuando un reintento no cabe (bajo):** el mensaje dice
    por qué falló el intento anterior («El intento anterior falló: …») y
    cada intento que no sirvió deja su motivo en los registros de la
    función; `docs/16` §8 aclara que el reintento del resumen solo cabe si
    el primer intento tardó unos 40 s o menos.
  Probado en local (sin tocar producción ni la API de Anthropic): la
  migración aplicada dos veces y los tipos regenerados (solo cambia
  `ai_runs.followup_usd`); `npm run check` (96 archivos de unitarias, 677
  pruebas; nueva `contenido-gasto`); `verify:schema` 1977/1977 con las Edge
  Functions servidas (§8w reserva también la parte del crítico);
  `verificar-ia-semanal.sql` §2 a §4 (§1 se omite sin `pg_net`; la §4i
  nueva falló como debía con la parte del crítico contada siempre y con la
  parte del crítico sin contar), `verificar-ia-datos.sql` y
  `verificar-candado-ia.mjs`; el build y las e2e `contenido-semana`,
  `contenido`, `marketing` y `configuracion` (10/10: en la primera corrida
  falló `contenido` porque en la base local la compra de su semana de
  prueba, 2025-01-06, ya estaba «comprada» desde corridas del 12 y el
  13-oct; con esa semana de prueba borrada pasó; la variante de
  `contenido-semana` ya reserva con `followup_usd` por la Edge Function); y
  `npm run ai:eval -- --simulado` (3 casos listos, 0 USD). Pendientes:
  - **desplegar antes del lunes 19-oct a las 06:00**, con permiso del
    dueño y en este orden: la migración `20261015040000` (ahora también con
    `ai_runs.followup_usd`), `supabase functions deploy ai-weekly` y la web
    (Vercel publica `main`) **después** de la migración, como pide la regla
    de despliegue de `docs/28` §3.20;
  - acortar el `best_time` de «Buena 1» en `ai/examples.md` en el PR de
    skills, con la evaluación corrida (§9 de `docs/16`; usa la API real);
  - siguen la ventana de milisegundos de la variante (EF-5) y la
    calibración de los mínimos de tiempo con la primera corrida real.
- **Fase 2 · verificación conjunta de G02b, «cerrar sesión y mapa» y la IA
  (2026-10-15, en la laptop contra el Supabase local; GitHub sin minutos):**
  `npm run check` (639 unitarias), `verify:schema` 1972/1972, privilegios
  iguales a la lista blanca, las pruebas SQL de la CI y las 106 e2e con las
  Edge Functions servidas. Tres e2e estaban viejas y nadie lo vio porque la
  CI no corre desde el 13-oct: `idiomas.spec` seguía exigiendo una CSP
  pública sin `'wasm-unsafe-eval'`, que H29 agregó para Draco; `marketing.spec`
  buscaba el aviso «se activa en la fase H20», que H20 reemplazó por la página
  de Sectores (desde el 2026-10-15 mira solo la copia visible de
  `sectors-page`: el streaming deja otra oculta y el modo estricto de
  Playwright fallaba con las dos, como ya evitaba `marketing-sectores.spec`); y
  `contenido-semana.spec` dependía de lo gastado en la semana,
  que ahora es la semana real de Quito: en una base local reutilizada, las
  corridas simuladas de otras pruebas llenaban el tope. Ahora la prueba borra
  primero las simuladas de esta semana con `service_role` (solo en local y en
  la CI). `/admin/ordenes` pasaba su presupuesto de JavaScript inicial (266 kB
  de 265): el formulario de «Facturar» (`OrderInvoiceForm`) se descarga al
  abrirlo, como los modales de Finanzas, y quedan 264. Pendientes:
  - el margen quedó en 1 kB: cargar «Nueva orden» a pedido (se hace con la
    fila 1.7, que toca ese modal);
  - `verificar-contabilidad.sql` falla en una base local con un activo fijo
    cargado (cerrar septiembre encuentra la depreciación en borrador): la
    prueba debe aislarse de los activos que ya existan. **Hecho el
    2026-10-15 en `fase/ci-barata-3`:** los bloques que cierran meses (§1,
    §2, §7 y §8) borran, dentro de su transacción que se deshace, los meses
    de depreciación, las bajas y los cierres de activos de la base, como ya
    hacían con los libros y los datos operativos (`docs/08`, «Una base que
    dura»).
- **H24 (IA-E, fuentes oficiales, hecho el 2026-10-13, rama
  `fase/h24-fuentes-oficiales`):** migración `20261013230000`: Integraciones
  admite `youtube` (clave de API) y `meta` (token + ID de la cuenta de
  Instagram de negocio), `source_runs`, `collector_targets`,
  `collector_upsert_posts` (la misma URL se actualiza) y
  `collector_record_run` (solo `service_role`), `jobs_dispatch` con
  `sources-collect` (solo con alguna clave) y el job de los lunes a las
  05:30 de Quito. Edge Function `sources-collect` (YouTube: canal → subidas →
  videos; Instagram: Business Discovery; sin clave, simulado en local y
  «sin clave» en producción) y `integrations` con las dos pruebas de
  conexión nuevas. Panel: dos tarjetas en Configuración → Integraciones y
  «Fuentes oficiales» con «Recolectar ahora» y la última corrida por red en
  Marketing → Competencia. Probado en local: `verificar-fuentes.sql` (§4
  con pg_net solo en producción), `verify:schema` §8y, unitarias
  (`fuentes-oficiales`, con respuestas grabadas) y las e2e `fuentes`,
  `competencia`, `configuracion` y `rutas-panel`. En producción el
  2026-10-13 (PR #77, migración aplicada con respaldo local antes-h24,
  `functions deploy sources-collect integrations`). Queda que el dueño
  cargue las claves (YouTube; app de Meta con su cuenta de negocio); TikTok
  sigue con la captura asistida.
- **H23b (IA-D, la automatización del lote semanal, hecho el 2026-10-13,
  rama `fase/h23b-ia-semanal`):** migración `20261013220000`: las RPC de H22
  aceptan al dueño o a `service_role` (`ai_actor_allowed`), `ai_week_input` y
  `ai_proposal_context` (solo `service_role`), `ai_add_proposal` con
  `variant_of` y cupo (`ai_quotas`: 5 guiones y 3 variantes por semana),
  `ai_notify_email` validado, `jobs_dispatch` con `ai-weekly` (no despierta
  si la semana ya está lista) y el job de los lunes a las 06:00 de Quito.
  Edge Function `ai-weekly` (token de Vault o sesión del dueño; `run`,
  `script`, `variant`; la clave de la IA desde Integraciones; sin clave,
  simulado en local y «fallido» con motivo en producción; aviso por
  Integraciones → Correo). `lib/ai/weekly.ts` comparte la orquestación con
  `npm run ai:week`; `anthropic.ts` pasa a `fetch` (sin SDK); espejo para
  Deno (`npm run ai:espejo`, `ai-espejo.test`). Panel: «Preparar la semana
  ahora», «Escribir guion» y «Pedir variante» en Marketing → Contenido; el
  correo de avisos en Configuración → Marketing. Probado en local:
  `verificar-ia-semanal.sql` (la parte de pg_net solo donde está instalado),
  `verify:schema` §8w, unitarias (`ia-semanal`, `ai-espejo`) y las e2e
  `contenido-semana`, `contenido`, `competencia`, `configuracion` y
  `rutas-panel` con `supabase functions serve`. En producción el
  2026-10-13 (PR #76, migración aplicada con respaldo local antes-h23b,
  `functions deploy ai-weekly`). Queda que el dueño cargue la clave de la IA
  en Integraciones (y el correo de avisos, si lo quiere).
- **H29 (visor 3D con vista despiezada, piloto, hecho el 2026-10-13, rama
  `fase/visor-3d`):** migración `20261013210000`: `menu_item_models` (un
  GLB por plato con los desplazamientos de sus capas; lectura pública por
  `current_tenant_id()`), el bucket público `menu-models` (solo GLB, 1,5 MB;
  sube y borra el dueño o `menu.manage` con la ruta exacta) y las RPC
  `save_menu_item_model` y `delete_menu_item_model` (auditadas). Web: el
  selector muestra el plato en 3D cuando tiene modelo (React Three Fiber,
  carga diferida; Draco desde `/public/draco` y `'wasm-unsafe-eval'` en la
  CSP pública), «Ver qué lleva» despieza y los cambios de ingredientes
  esconden o muestran su capa; sin WebGL queda la lista de ingredientes;
  con movimiento reducido la vista despiezada es estática. Panel: «Modelo
  3D» en el editor del plato y la clave de capa de cada ingrediente.
  Probado en local: `verify:schema` §8v, unitarias (`visor-3d`, `csp`) y
  las e2e `visor-3d.spec`, `personalizacion.spec`, `csp.spec`,
  `rendimiento.spec` y `rutas-panel.spec`. En producción el 2026-10-13
  (PR #75, migración y bucket aplicados con respaldo local antes-h29). Queda
  que el dueño aporte los modelos de las 7 hamburguesas con una malla por
  ingrediente (H30; `docs/14`).
- **H28 (personalización por ingredientes en 2D, hecho el 2026-10-13, rama
  `fase/personalizacion`):** migración `20261013200000`:
  `menu_item_components` y `component_allergens` (qué viene incluido, qué se
  quita, agrega o pide extra, con precio extra, insumo y alérgenos),
  `order_item_modifiers` y `order_items.modifiers_label`, `create_order` con
  `modifiers` por línea (precio y stock recalculados por componente; lo que
  manda el cliente se ignora; `invalid_modifier` con el motivo),
  `order_tax_lines` y `track_orders_v2` con la etiqueta, y
  `save_menu_item_components` (el editor). Web: el selector del plato ofrece
  los ingredientes con `module_personalizacion`, el carrito y el seguimiento
  muestran los cambios; panel: el editor del plato ganó los ingredientes
  (`MenuItemForm` partido) y cocina ve «sin Lechuga · + Huevo». Probado en
  local: `verificar-personalizacion.sql` §1–§3, `verify:schema` §8u,
  unitarias y la e2e `personalizacion.spec`. En producción el 2026-10-13
  (PR #74, migración aplicada con respaldo local antes-h28). Queda que el
  dueño cargue los ingredientes de las 7 hamburguesas y encienda el módulo
  (DR27 y DR29).
- **H35 y H36 (Finanzas 2 y 3: resultados, platos, flujo, presupuesto,
  proyección, hogar y sus pantallas, hechos el 2026-10-13, rama
  `fase/finanzas-2`):** migración `20261013190000`: `finance_pnl` (el estado
  de resultados de gestión por mes con el IVA de la factura y el costo de
  ventas de H34), `finance_dish_margin`, `finance_cashflow`,
  `finance_budgets` + `save_budget` + `finance_budget_report` (presupuesto vs
  real y punto de equilibrio), `finance_projection` (8 semanas por día de la
  semana con banda) y `finance_household`. Panel: seis pestañas nuevas en
  Finanzas con CSV. `docs/38` es el documento de cálculo (fórmulas y el caso
  de junio de 2025). Probado en local: `verificar-finanzas.sql` §1–§7,
  `verify:schema` §8t, unitarias y las e2e `finanzas-avanzadas.spec` y rutas.
  En producción el 2026-10-13 (PR #73, respaldo local antes-h35). Queda que
  el dueño reconozca las cifras de 3 platos en Finanzas → Platos.
- **H34 (Finanzas 1: movimientos de inventario y costo promedio, hecho el
  2026-10-13, rama `fase/finanzas-1`):** migración `20261013180000`:
  `inventory_movements` (compra, venta, ajuste, merma, devolución, apertura,
  con costo, saldo y promedio), `avg_cost` por insumo, `inventory_apply`
  como única puerta (compras, `create_order`, cancelar, reactivar y borrar
  pedidos), `adjust_stock` (ajuste a la cantidad real o merma con motivo),
  `inventory_movements_list`, `inventory_valuation`, el origen
  `inventory_day` de los libros (método perpetuo) y la apertura de cada
  insumo con stock al último precio de compra. Panel: el lápiz de la
  cantidad guarda ajustes o mermas, cada insumo muestra su costo promedio y
  su valor, el inventario valorado en la cabecera y la pantalla
  /admin/inventario/movimientos con filtros y CSV. Probado en local:
  `verificar-inventario.sql` §1–§3, `verify:schema` §8s, unitarias y las
  e2e de inventario y rutas. En producción el 2026-10-13 (PR #72, respaldo
  local antes-h34; 38 aperturas, 0 descuadres). El consumo por componente
  entra con H28.
- **G06 (Gerencia → Clientes y requerimientos de autoridad, hecho el
  2026-10-13, rama `fase/gerencia-clientes`):** migración `20261013170000`:
  `customers_search` y `customer_record` (la ficha a partir de los pedidos
  propios, con huella y motivo; lo por persona solo con consentimiento),
  `authority_requests` y `data_disclosures` (el registro de comunicaciones,
  solo inserción), las RPC de registrar, decidir, exportar (solo los
  titulares y el periodo pedidos, con huella SHA-256) y entregar (con la
  huella), y el oficio en el bucket privado `authority-requests` con su Edge
  Function (`receipt-cleanup` borra lo descartado). Decidir, exportar y
  entregar exigen el segundo factor. Panel: Gerencia → Clientes (buscar,
  ficha, oficios con sus acciones y entregas); la bitácora gana los grupos
  Clientes y Autoridades. Probado en local: `verify:schema` §8r, unitarias
  (`customers-pure`) y la e2e `gerencia-clientes.spec` (con la app de MFA).
  En producción el 2026-10-13 (PR #71, respaldo local antes-g06, Edge
  Functions `authority-requests` y `receipt-cleanup`). H18 (política v2 con
  el apartado de comunicaciones a autoridades, `docs/32`) sigue siendo del
  dueño.
- **H20 (Marketing III: sectores y mapa coloreado, hecho el 2026-10-13):**
  migración `20261013160000`: la vista materializada `zone_daily_stats` con
  su cron, `mkt_sales_by_zone` (el GeoJSON por sector con todos los filtros
  y la regla k ≥ 3), `mkt_zone_stats`, `mkt_refresh_zone_stats` y la
  dimensión «sector» del Explorador. Panel: Marketing → Sectores con el mapa
  de MapLibre coloreado por ingreso, pedidos o ticket (cinco tramos por
  cuantiles con los tokens `--ojo-zone-1…5`, aptos para daltonismo, en los
  dos temas), el detalle al tocar un sector, la comparativa por sector con
  CSV y «Actualizar ahora». Probado en local: `verify:schema` §9, unitarias
  (`zones-pure`) y la e2e `marketing-sectores.spec`. En producción el
  2026-10-13 (PR #70). La prueba completa de R10 (día, hora, plato, categoría, tipo,
  canal, persona y sector en el Explorador) queda cubierta con H19 + H20.
- **H19 (Marketing II: clientes frecuentes, hecho el 2026-10-13):** migración
  `20261013150000`: `mkt_person_orders` (solo con consentimiento vigente y
  solo lo posterior a darlo), `mkt_customer_insights`,
  `mkt_top_customers_by_item` y `mkt_customer_weekday_regularity`; el filtro
  y la dimensión «persona» del Explorador; el umbral
  `mkt_frequent_min_orders` en Configuración → Marketing. Panel: Marketing →
  Clientes gana el análisis (quién pide qué, quién compra cada plato, quién
  viene casi siempre el mismo día) con los filtros de las otras pestañas y
  CSV sin cédula. Probado en local: `verify:schema` §9 (consentimiento,
  retiro, pedido anterior, cliente rechazado, módulo apagado), unitarias y
  la e2e `marketing-clientes.spec`. En producción el 2026-10-13 (PR #69);
  H18 (la política v2 y encender `module_clientes`) sigue siendo del dueño.
- **G15a y G15b (activos fijos, hechos y publicados el 2026-10-13, PR #68):**
  migraciones `20261013130000` y `20261013140000` (`docs/37`): el registro
  de bienes con su calendario de depreciación contable y deducible
  (`asset_schedule`, los casos de libro al centavo: cocina 56,25/47,50 con
  420 por año de recuperación; POS 33,33/33,00 y 12,00 en el mes 37), el
  saldo de apertura, el cierre de cada mes en orden (un bien registrado tarde
  se pone al día), lo congelado, las categorías con su clase fiscal (R30);
  las bajas con cifras congeladas, los documentos en bucket privado con la
  Edge Function `asset-documents` (y `receipt-cleanup` los borra a los 7
  años), el cierre del ejercicio con el impuesto diferido por bien, los
  reportes (movimiento, conciliación, bajas, 1,5 por mil), la toma física con
  etiquetas QR, y los asientos en borrador del libro diario (depreciación del
  mes, baja, diferido). Panel: Activos fijos con seis pestañas. Probado en
  local: `verificar-activos.sql` §1–§2, privilegios (481), unitarias, e2e y
  rutas del panel. **Del contador:** las preguntas 14 a 16 y 51 a 54 de
  `docs/25` §8. Publicado el 2026-10-13 (respaldo local, migraciones y las
  Edge Functions `asset-documents` y `receipt-cleanup`).
- **G08 (vigilante normativo):** migración `20261013100000`; el trabajo
  de GitHub Actions y la Edge Function `legal-watch` (D40); la bandeja en
  /admin/plataforma; `verificar-vigilante.sql`, la corrida de la CI con un
  Registro Oficial sintético, `verify:schema` §8x y unitarias. De paso, G07
  reconoce los montos escritos como en las normas (12.208).
  - **Revisión adversarial de G08 (2026-10-13):** 55 hallazgos confirmados
    y 14 del crítico, todos corregidos (detalle en `docs/21` G08 y D40
    corregida en `docs/09`). Verificado en local: `verificar-vigilante.sql`
    §1–§10, la corrida con los archivos de prueba tres veces (la detección
    exacta, los dos señuelos sin nada, la edición cuyo PDF no baja avisada a
    la tercera, la fuente caída), `verify:schema` 1471/1471 con §8x
    corriendo de verdad, privilegios (395 funciones), `npm run check` (497
    pruebas) y `npm run build`.
- **Al publicar:** desplegar las Edge Functions `employee-documents`,
  `compliance-files`, `compliance-reminders`, `receipt-cleanup` y
  `legal-watch`, y cargar el rol de plataforma del desarrollador por SQL:

  ```sql
  insert into platform_admins
  select id from auth.users where email = '<correo del desarrollador>';
  ```

### G05b · Alertas de caja (2026-10-13, rama `fase/g05b-alertas-caja`)

- **Migración `20261013010000`:**
  - `order_events` guarda la forma de pago, el total y el turno, y registra
    el cambio de forma de pago (`metodo`);
  - `cash_voids` (interna), `cash_alerts`, `cash_voids_report` y
    `review_cash_alert`;
  - versiones nuevas de `submit_cash_count` y `my_cash_context`.
- **Panel (Gerencia → Caja, `finance.view`):**
  - las alertas, con su revisión;
  - las anulaciones en efectivo de los últimos 30 días, por persona;
  - los ajustes de la alerta (solo el dueño).
- **Conteo ciego:** el cajero solo ve «Turno cerrado».
- **Pruebas:**
  - `verify:schema` §8n (760/760 en local);
  - e2e `caja.spec` y `rutas-panel`.
- **Regla S7** de `docs/00` (v1.33): seis eventos, con foto.
- **Contabilidad completa:** ingresos, gastos, nómina de varios tipos y
  personal. El dueño cargará documentación y una revisión legal; un abogado
  de su confianza puede dar el aval.
- **Rediseño (DR30):** maquetas entregadas el 2026-10-13 en el escritorio del
  dueño («El Ojo del Amo - Ajustes visuales (DR30).html»: dorado del tema
  claro, grises del texto de apoyo, enlaces subrayados, Privacidad/Términos
  del pie y el `h1` sin JavaScript, con contrastes medidos); esperan su
  decisión punto por punto.
- **Idiomas:**
  - hay textos sin traducir;
  - «al cambiar de idioma las facturas no cargaron» (falta saber en qué
    pantalla);
  - al crear un plato quiere escribir solo en español y que se traduzca solo
    (MenuItemForm de H28, más la traducción automática con la clave de IA).

### Gerencia, RRHH, nómina y activos fijos (diseñados el 2026-10-09; en marcha desde el «ahora sí» del 2026-10-12)

El dueño pidió (R18–R33) un solo login, personal con permisos limitados y MFA,
sucursales en árbol con caja, clientes para las autoridades, RRHH con nómina y
declaraciones, vigilancia normativa con alerta al desarrollador, activos fijos
y venta por módulos. Todo está en `docs/25` (pedidos, decisiones del dueño, ley
verificada con fuentes y diseño) y en `docs/21` como fases **G01–G15**: bloque
3b (Gerencia básica, 13 sesiones), G06 (clientes), bloque 11b (RRHH y nómina,
21) y 11c (activos, 4). Las ocho investigaciones de respaldo viven en
`docs/investigacion/gerencia/`. El dueño dio el «ahora sí» el 2026-10-12:
el avance está en los bloques de arriba. Decisiones que quedan abiertas:
DR33–DR37 (`docs/21` §6).

---

## Deuda técnica conocida

| Qué | Dónde | Gravedad |
| --- | --- | --- |
| `delivery_fee` existe pero no se calcula | `create_order` | Media — los domicilios no cobran envío; se resuelve en H17 (DR22) |
| Cédulas sin cifrar en reposo | `profiles.cedula`, `orders.billing_id` | Media — protegidas por RLS y cifrado de disco; H16 solo cifra (HMAC) la cédula del programa de clientes frecuentes. Riesgo aceptado provisional en `docs/00` hasta que el dueño responda DR40; recomendación: cifrarlas con H25 |

Ya cerrado y fuera de la tabla: los modales de finanzas piden RPC desde H31a
(antes sumaban filas en el navegador y el de rango cortaba en 500);
`PurchaseForm` y `ProductionPanel` usan
`register_purchase` y `set_recipe` desde la Fase 2, `startOfWeek()` ya no
calcula `dayEC` y el bucket `payment-receipts` es privado desde H14 (URL
firmada para el admin).

---

## Trampas que ya costaron tiempo

1. **`lib/supabase/server.ts` en un Client Component** rompe el build de
   Vercel. Por eso existe `finance-pure.ts` ([D9](../09-decisiones.md)).
2. **`--ojo-black` es crema en tema claro.** No es un error de nombres
   ([D11](../09-decisiones.md)).
3. **La conexión directa a Postgres es IPv6.** Usar el pooler
   `aws-1-ca-central-1` ([doc 08](../08-entorno-y-despliegue.md)).
4. **`create_order` no lanza excepciones.** Revisar `error` **y**
   `result.ok` ([D6](../09-decisiones.md)).
5. **Git en esta máquina se autentica como `ojodelamo`** para todo. Los repos
   personales de `Mundrack` fallarán al hacer push.
6. **`purchases.total` es columna generada.** No insertarla.
7. **GitHub Actions tiene 2 000 minutos al mes** (repositorio privado
   gratis). Se acabaron el 13-oct con la pesada en cada PR: desde la fila 1.9
   corre a pedido (`ci-completa`, «Run workflow» o `npm run ci:local`,
   `docs/08`).
