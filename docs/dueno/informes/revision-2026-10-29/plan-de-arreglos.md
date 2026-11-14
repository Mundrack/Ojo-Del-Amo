# Plan de arreglos · E5b (29-oct-2026, 04:10)

> Lo escribió Fable 5.1 (planificación) a partir de `docs/41` F-251…F-301, de los
> informes `ordenes.md`, `contabilidad.md`, `nomina.md`, `excel-del-contador.md`,
> `parametros-2026.md` y `preguntas.md` (sección E), del plan maestro
> (`docs/dueno/planes/plan-maestro-2026-10-29.md` §1, §1c, §4.5, §8, §9, §11, §14)
> y del código vigente leído para cada arreglo (archivo:línea en cada sección y en
> el Anexo A). Lo ejecuta Opus 5.5, un arreglo por rama corta, uno a la vez.
> Nada de aquí se inventó: lo que no se pudo comprobar dice **por verificar** y
> trae el comando con el que el ejecutor lo comprueba antes de escribir.
>
> **Reloj:** congelamiento de `integracion/2026-10-29` el 30-oct a las **03:00**;
> corrida completa nº 2 (E11) a las 03:30, la última del encargo. Todo lo que
> deba quedar probado va fusionado antes de las 03:00. Lo que se construya
> después queda en ramas `fix/*` o `feat/*` pendientes de ciclo.
>
> La segunda pasada de este plan (los hallazgos de E5: facturación, finanzas,
> inventario, carta, gastos, activos, gerencia, web, marketing, configuración y
> lo transversal) se agrega al final (§8) cuando lleguen sus informes; aquí solo
> se dejan los temas del plan maestro que dependen de ella, sin inventar nada.

## 0. Resumen para Mateo (una página)

**Qué se arregla esta noche (antes de las 03:00) y por qué.**

1. **Nadie, ni tu sesión, cambia un pedido «por detrás».** Hoy un acceso
   directo a la base con tu cuenta podía cambiar el turno de caja, la
   sucursal, el tipo, el cliente, la captura o el permiso de salud de un
   pedido sin dejar rastro (F-264), y el personal podía apagar la marca de
   «stock aplazado» de una reserva para que la cocina la empiece sin descontar
   nada (F-265). Desde hoy, por la API **solo se cambia el estado** del pedido
   (lo único que las pantallas usan); todo lo demás va por las acciones del
   panel, que piden motivo y dejan bitácora. También se cierra la escritura
   directa de la pista de auditoría (F-276).
2. **La cabecera de Órdenes dice la verdad (F-260).** «Ingresos hoy» mostraba
   933,50 el 28-oct cuando Finanzas decía 134,35. Pasa a dos cifras con la
   misma definición que Finanzas: **«Ventas de hoy»** (sin el 10 % de
   servicio) y **«Cobrado hoy»** (lo que entró en caja hoy, con el 10 %).
3. **Una reserva descuenta sus insumos cuando la cocina la empieza, aunque la
   receta se haya cargado después de reservar (F-255).** Hoy esas reservas
   nunca descontaban nada. Las 5 cuentas de prueba que ya se sirvieron quedan
   como están hasta tu respuesta (pregunta 13).
4. **«Pasar platos» entre cuentas de una reserva lleva también el permiso de
   salud (F-272)**, para que las alergias nunca queden en una cuenta sin
   permiso ni sin plazo de borrado.
5. **Los archivos CSV que descargas ya no pueden traer fórmulas escondidas
   (F-288):** un nombre que empiece con «=» (lo pudo escribir un cliente en su
   perfil) se abre como texto, no como fórmula de Excel.
6. **Tus dos pedidos:** el **rol general** para el contador (un CSV con una
   fila por persona y una columna por rubro, con motivo y bitácora, como el
   RDEP) y la pestaña **«Producción posible»** en Inventario, con una cifra
   que sí se puede lograr (hoy Finanzas suma como si todo el stock fuera para
   cada plato a la vez).
7. Dos arreglos chicos de higiene: la corrida de pruebas ya no deja pausada la
   tarea «Pedidos sin pagar vencidos» (F-269) y se abre margen en el lint.

**Qué espera tu respuesta (nada frena el trabajo):** las preguntas 1–8 y
12–13 del PDF (orden registrada por error, plato agregado por error, cobro
con factura, mesa al cambio de turno, pedido cobrado sin cerrar, dos viajes
de motorizado, lo que no cuenta Finanzas, la cédula en «Cobrar», la tarea
pausada y las 5 cuentas sin stock) y las del contador (17–27). Mientras
tanto no se cambia nada de eso; queda documentado.

**Qué queda para después (en ramas pendientes de ciclo o esperando tu
decisión):** que la base exija el orden exacto de la cocina (F-263: toca 77
cambios de estado en 13 suites de prueba; no cabe sin arriesgar la corrida de
la madrugada), el total con el 10 % en «Nueva orden → Cobrar» (F-257), las
devoluciones en el flujo de caja (F-258), el mapa de calor, Marketing, lo de
Contabilidad que necesita al contador y lo de nómina que necesita decidir.
La lista completa, con su lugar en `docs/41`, está en §5.

## 1. El reloj y lo que cabe

- Son las **04:10 del 29-oct**. De las ~05:00 a las 03:00 del 30-oct hay
  **22 h de reloj y unas 20 h de ejecución**, de a un proceso pesado por vez
  (`npm run check` ≈ 80 s por rama; cada migración lleva ensayo con rollback,
  aplicación con `--confirmar`, registro y, si cambia una firma, `types:gen`).
- El plan maestro reparte en esa misma ventana E6a (6 h), E7a (5,5 h), E8a
  (3 h) y E9 (2,5 h): **17 h**. Este plan suma **≈ 15,3 h de arreglos +
  ≈ 2,2 h de orquestación** (7 migraciones, 3 `types:gen`, 8 `check`) =
  **≈ 17,5 h**. Con E8a y E9 completos no cabe. Por §1c del plan maestro cae
  primero la parte cosmética de E8a (las correcciones de documentación que
  tocan cada arreglo van **dentro** de su rama; la limpieza de archivos y
  `docs/00` fila por fila pasa a después de E11) y E9 queda parcial (la puerta
  de RLS, 0,75 h, sí; escáner y guardia de `servir-build` si sobra).
- Orden por gravedad (`docs/41`: Alta de dinero, stock, permisos o datos
  personales primero): A2 → A3 → A4 → A6 → A7 → E7a (A9 rol general, A8
  producción posible). Si a las 23:00 A8 no empezó, se construye solo su
  mínimo (§7, «corte»). Si a las 01:30 algo de la lista no empezó, no se
  empieza: se anota en `docs/41` como pendiente de ciclo.

## 2. Tabla maestra

Etapa: **E6a** = obligatorio antes de las 03:00; **E7a** = pedido concreto
antes de las 03:00; **E6b** = pendiente de ciclo (rama después de E11);
**decisión** = espera al dueño o al contador. Orden = orden de ejecución.
Horas = trabajo del ejecutor, sin la orquestación.

| Id | Cierra | Etapa | Orden | Horas | Riesgo (qué se puede romper → qué lo cuida) |
| --- | --- | --- | ---: | ---: | --- |
| A1 | Margen de ESLint (plan §8) | E6a | 1 | 0,5 | Nada funcional; `npm run check` |
| A2 | **F-264, F-265, F-276** (y F-241, que solo nombraba `created_at`/`state_changed_at`) | E6a | 2 | 3,0 | Las pruebas que «retrocedían la fecha» de un pedido con la sesión del dueño dejan de poder (≈ 9 en `verificar-esquema.mjs`, 9 en 4 specs e2e, 2 en suites SQL): se pasan a `service_role` citando D51. Si algo se me escapó, E11 lo muestra y `--solo sql` / `--solo esquema` (< 2 min) lo repiten. Suite nueva `verificar-columnas-protegidas.sql` |
| A3 | **F-260** (D50) y las 5 filas de documentación de la cabecera | E6a | 3 | 2,0 | La cifra cambia de significado: textos nuevos, manual, invariante SQL contra `daily_points`; e2e `ordenes.spec` solo mide «Activas» y «Sin pagar» (no cambia) |
| A4 | **F-255** (D53) | E6a | 4 | 1,25 | `order_status_guard` v6 (140 líneas, 5 versiones, cubierta por 3 suites); caso nuevo en `verificar-reserva-stock.sql`. Ninguna suite afirma lo contrario (verificado: §14a/§14d de `verificar-reservas.sql` siguen valiendo) |
| A6 | **F-288** (regla nueva de CSV) | E6a | 5 | 0,75 | `toCsv` y `csvField` cambian para texto que empieza con `= + @ \t \r` o `-` no numérico; las unitarias actuales (`marketing-pure.test.ts`, `contabilidad.test.ts`) no prueban esos casos → no cambian; se agregan |
| A7 | **F-272**, **F-269** (parte del script) | E6a | 6 | 1,25 | `move_reservation_item` v4 (240 líneas, 3 versiones; §14 de `verificar-reservas.sql` la cubre); `ci-local.mjs` devuelve `unpaid-expiry` a su estado |
| A9 | **F-298** y N8 (rol general CSV, D54); nace con F-288 resuelto | E7a | 7 | 2,5 | `acct_payroll_target` v2 usa la función nueva (misma regla; `verificar-contabilidad.sql` nómina y la gemela nueva lo cuidan); RPC nueva con motivo y bitácora; unitaria `rol-general-csv.test.ts`; paso en `rrhh.spec` |
| A8 | Pedido 5a del dueño (D48); hueco «`stockProjection` sin unitaria» | E7a | 8 | 4,0 (3,0 mínimo) | RPC + suite + pestaña nuevas: no tocan nada existente salvo, en la parte «plus», Finanzas → Resumen (`finanzas-lib.test.ts` cambia citando D48) |
| — | F-263 (D52, orden de la cocina) | E6b | — | 1,5 + clasificar 77 cambios de estado en 13 suites | Diseño en §5.3; no cabe sin arriesgar E11 |
| — | F-257, F-258, F-261, F-262, F-266, F-267, F-270, F-274, F-275 | E6b | — | §5 | Pedidos y Finanzas; cada uno con su suite |
| — | F-277, F-280, F-281, F-282, F-284, F-285, F-287, F-289, F-290, F-291, F-292, restos de API (`20261029030000`) | E6b | — | §5 | Contabilidad (apagada en la base del dueño) |
| — | F-293, F-295, F-296, F-297, F-299, F-300, F-301 | E6b | — | §5 | Nómina (sin nóminas en la base del dueño) |
| — | F-253, F-254, F-256, F-259, F-268, F-273, F-279, F-283, F-286, F-294 | decisión | — | — | Preguntas 1–8 y 18–26 del PDF |

## 3. Diseño de cada arreglo de E6a (verificado contra el código)

Reglas comunes a todos (CLAUDE.md «no negociables»; `docs/00` B1, B2, B7, B8,
S4, S12, C2, C5, C11, G3, T3): la seguridad vive en Postgres; migración nueva
idempotente y no destructiva con `revoke … from public, anon, authenticated` y
`grant` exacto; `docs/02` en el mismo commit; `scripts/funciones-publicas.json`
y la matriz §4b de `scripts/verificar-esquema.mjs` (`MATRIX`, línea 726) por
cada función nueva (`tests/unit/funciones-publicas.test.ts` exige las tres
cosas iguales); textos en `messages/es.json` y `en.json`; las pruebas no se
ajustan salvo por decisión registrada y citada (§9). Cada rama: `fix/<tema>`
desde `integracion/2026-10-29`, `npm run check` verde, fusión `--no-ff`, fila
de `docs/41` cerrada o mitigada por el orquestador.

### A1 · Margen de ESLint (0,5 h; rama `fix/eslint-margen`)

- **Por qué:** el tope es `--max-warnings=5` (`package.json`) y E1 contó 5
  avisos; cualquier aviso nuevo de A3, A8 o A9 rompería `check`.
- **Qué:** `npm run lint` (es el único «pesado» que corre el ejecutor aquí, 30–60
  s) lista los 5; se corrigen al menos dos de `react-hooks` (el plan §8 nombra
  `plataforma/page.tsx`, `ThemeToggle.tsx`, `PurchaseForm.tsx`,
  `GuestOrdersView.tsx`, `WelcomeNotice.tsx`; **por verificar** con la salida
  real). Sin tocar comportamiento: dependencias de `useEffect`/`useCallback`.
- **Pruebas:** `npm run check`. **Docs:** ninguna.

### A2 · Por la API solo cambia el estado de un pedido (3,0 h; `fix/columnas-protegidas`; migración `20261029010000_columnas_protegidas_de_orders.sql`)

**Cierra** F-264 (Alta), F-265 (Alta, los dos caminos), F-276 (Baja) y deja
cubierta F-241 (abierta: `created_at`/`state_changed_at`). **Decisión** D51
(§9; es la que ya está en `preguntas.md` sección E).

**Lo verificado que manda el diseño:**

- El único PATCH del panel sobre `orders` es `lib/services/order-admin.ts:17-30`:
  `update({ status: to }).eq("id").eq("status", from).select("id")`. Ningún
  otro archivo de `lib/`, `components/` ni `app/` hace `.from("orders").update`
  (grep). Las Edge Functions no tocan `orders` (informe `ordenes.md`, lente de
  permisos, por `git grep HEAD`).
- `orders_staff_guard` (`20261016070000:921`) sale con `is_admin()` (:934) y
  deja al personal `status, payment_status, payment_method, paid_at,
  payment_verified_at, paid_by, stock_restored_at, stock_consumed,
  stock_deferred` (:928-932). `orders_action_guard` (`20261028017000:57`),
  `orders_amounts_guard` (`20261027480000:13`) y `orders_stock_guard`
  (`20261016046000:386`) protegen columnas sueltas; ninguno protege
  `cash_session_id`, `branch_id`, `order_type`, `channel`,
  `payment_receipt_url`, `receipt_deadline_at`, `reservation_at`,
  `customer_id`, `consent_*`, `health_consent_at`, `allergy_notes`,
  `anonymized_at`, `loyalty_member_id`, `created_at`, `state_changed_at`,
  `notes`, `table_number`, `address`… (sondas de `ordenes.md`).
- Las 32 funciones que escriben `orders` son `SECURITY DEFINER` (`ordenes.md`,
  lente de permisos): corren como `postgres`, así que **un permiso por columna
  para `authenticated` no las toca**. `order_status_guard` (definer) cambia
  `stock_deferred`/`stock_consumed` dentro del disparador: los privilegios por
  columna se comprueban sobre las columnas del `SET` del UPDATE, no sobre lo
  que un trigger escribe en `NEW`. Por eso el arreglo que proponía el plan
  (sacar `stock_deferred` de `c_staff_columns`) sobraba y rompía 4.4 (sonda
  `ordenes-permisos-datos-7`); con el permiso por columna no hace falta.
- Policy de UPDATE `orders_update_admin_or_staff` (`20261012150100:339-345`):
  dueño, o la sucursal en `orders.update_status` o `payments.confirm`. Se queda.
- `orders` tiene SELECT y UPDATE para `anon` sin ninguna policy (relacl, informe)
  y solo `revoke delete` histórico (`20261016049000:104`). `order_events` tiene
  INSERT, UPDATE y DELETE para los dos roles; sus escrituras vienen de
  `log_order_event` (`SECURITY DEFINER`, `20261013010000`, trigger
  `trg_log_order_event` :70-72), `order_status_guard` (definer) y las RPC.
- Realtime: el panel (`components/RealtimeOrders.tsx:35`) y el cliente con
  cuenta (`components/public/OrderNotifications.tsx:111-118`, `UPDATE` sobre
  `orders` con filtro `customer_id`) solo necesitan SELECT, que no cambia.
- `create_order` acepta de un `is_admin` cualquier estado inicial
  (`20261028021000:792-794`); `create_reservation` nace `'nueva'`
  (`20261028010000:220`) pero también toma `p_order->>'status'` (:858). El
  panel manda `status: "preparando"` para todo tipo en `buildAdminOrderPayload`
  (`lib/order-payload-pure.ts:215-217`); las reservas del panel van por
  `create_reservation` (`lib/guided-order/use-reservation-submit.ts:22-61`).

**Qué cambia (SQL, en la migración):**

1. `revoke all on public.orders from anon;` (anon nunca lee ni escribe
   pedidos: la web usa `create_order` y `track_orders_v2`).
2. `revoke update on public.orders from authenticated; grant update (status) on
   public.orders to authenticated;` → el PATCH de estado sigue igual (RLS y
   guardianes incluidos); cualquier otra columna da `42501` «permission denied
   for table orders» para todos, también el dueño.
3. `revoke insert, update, delete on public.order_events from anon,
   authenticated;` (F-276; la lectura del personal por policy no cambia).
   Precondición que el ejecutor comprueba con una consulta de lectura antes de
   escribir: ninguna función **sin** `prosecdef` escribe en `order_events`
   (`select proname from pg_proc where prosrc ilike '%insert into
   public.order_events%' and not prosecdef` → vacío).
4. Disparador nuevo `orders_birth_guard` (`before insert`, `security invoker`,
   `set search_path = public`, revocado a los tres roles): si `auth.uid() is
   not null` (viene de la API, directo o por una RPC definer) y
   `new.order_type = 'reserva'` y `new.status in ('preparando','motorizado',
   'retirada','entregado')` y `new.stock_deferred` y `new.stock_consumed is
   null` → `raise exception 'Una reserva nace «Nueva»: la cocina la empieza el
   día del evento.' using errcode = 'P0001'`. Cierra el segundo camino de
   F-265 (sonda 4 §1) sin tocar `create_order`. Las semillas y la restauración
   (sin claims, `auth.uid()` nulo) no lo sienten.
   **Por verificar antes de escribirlo:** que el panel no cree reservas ya en
   cocina: `grep -n "status" lib/guided-reservation-pure.ts
   lib/guided-order/use-reservation-submit.ts`. Si mandara `'preparando'`
   para una reserva, el guardián igual va (es la invariante 4.4) y el payload
   de la reserva pasa a `'nueva'` (cambio chico en TS con su unitaria, citando
   D51); si no manda nada, no hay nada que cambiar.
5. Comentario en `orders_staff_guard` **no** se toca (sigue como defensa en
   profundidad; su comentario se corrige en la limpieza de E8a).

**Qué cambia (pruebas y fixtures), citando D51 en el commit:**

- `scripts/verificar-esquema.mjs`: ocho fixtures que retroceden fechas con
  `admin.token` pasan a `mintServiceRole()` (ya existe: líneas 327, 339, 8710,
  12436, 15155): líneas **4269-4272** (`created_at`, `state_changed_at`),
  **4322-4325**, **5123-5127**, **5670-5675**, **6407-6410**, **6601-6604**,
  **6924-6927**, **12912-12915** (`created_at`). El fixture **8540-8543**
  (la caja cambia `payment_method` por PATCH para que «anulado B» sea
  transferencia) pasa a crear el pedido ya con `payment_method:
  'transferencia'` en `pendingCash` (`create_order` lo acepta). La aserción
  **8596-8622** exige `kinds.has("cambio_de_pago")`, que hoy nace del evento
  `metodo` de ese PATCH: **por verificar** si `confirm_payment` deja el evento
  `metodo` al cobrar con otra forma de pago que la registrada (grep en
  `20261028021000:1284-1420` no lo muestra). Si sí, el fixture cobra en
  efectivo un pendiente por transferencia y la aserción se mantiene; si no, la
  alerta «cambio de pago» pierde su único camino por la API y la aserción se
  quita citando D51, con una fila nueva en `docs/41` (Baja): «la alerta
  `cambio_de_pago` ya no tiene disparador por la API».
  Las aserciones que esperan `403` por `payment_status`, `paid_at`,
  `client_ref`, `stock_restored_at`, `cash_session_id`, `notes` (4178, 7974,
  7981, 7986, 8035, 8451, 8828, 11893, 11898, 11907, 11957, 11961, 12442,
  14903) **siguen pasando** (ahora por privilegio, antes por guardián: mismo
  `42501`). Las de `status` solo (3901, 4075, 4318, 5119, 5857, 8030, 8040,
  11929, 12195, 14552-14699) no cambian.
- e2e, mismo cambio (fixtures con `service_role`, patrón de
  `tests/e2e/cobro.spec.ts:123-140`): `tests/e2e/ordenes.spec.ts` líneas
  **140-144, 224-226, 235-239, 315-319, 371-373, 444-448**;
  `tests/e2e/envios.spec.ts:178-181`; `tests/e2e/marketing-sectores.spec.ts:122-124`.
  Los PATCH de `status` de `cancelar.spec`, `corregir.spec` y `envios.spec:173`
  no cambian. Un helper compartido `serviceApi(request)` junto a `adminApi`
  evita copiar la firma del JWT cuatro veces (C2).
- Suites SQL (dos aserciones que daban por bueno que el dueño cambie la forma
  de pago de un pedido sin cobrar por PATCH): `verificar-auditoria-dinero.sql:232`
  y `verificar-reautenticacion-pedidos.sql:565-571`. Pasan a esperar
  `insufficient_privilege` también ahí (el comentario «la de uno sin factura,
  sí» cambia a «ninguna por la API; D51»). Las demás escrituras de columnas
  bajo `set local role authenticated` en las 13 suites ya esperan
  `insufficient_privilege` (lista en el Anexo A) o corren como `postgres`.
- Suite nueva `scripts/sql/verificar-columnas-protegidas.sql` (entra en
  `suite.json`): §1 el dueño con claims PATCH `cash_session_id` hacia un turno
  cerrado → `42501` y `cash_expected` no cambia; §2 `customer_id`,
  `health_consent_at`, `allergy_notes`, `anonymized_at`, `branch_id`,
  `order_type`, `payment_receipt_url`, `receipt_deadline_at`, `reservation_at`,
  `created_at` → `42501` para el dueño y para la caja; §3 la caja y el dueño
  cambian `status` con la precondición (`.eq`) y pasa; §4 la caja pone
  `stock_deferred = false` → `42501` y, al empezar la reserva, el stock baja
  (N3 cerrado); §5 `create_order` como caja con `order_type: 'reserva'` y
  `status: 'entregado'` → la excepción del guardián; §6 `anon` sin SELECT ni
  UPDATE en `orders` y sin escritura en `order_events`
  (`has_table_privilege`); §7 las RPC definer siguen escribiendo
  (`confirm_payment` cobra; `attach_order_receipt` guarda la captura).

**Docs en el mismo commit:** `docs/02` matriz RLS (línea 288: `orders` →
«leer los suyos» / «leer y cambiar solo `status`; crear con `create_order`»;
`order_events` sin escritura; nota de `orders_birth_guard` y del privilegio por
columna en la sección 4.4, líneas 1652-1660); `docs/03` invariante 7 (:1941,
«y por la API nadie lo cambia después»), 16 (:1950, la captura ya no entra por
PATCH), G03 (:592-595, «solo `status`»), nota en 4.4 (:1306-1312) sobre el
guardián de nacimiento; `docs/41` filas F-264, F-265, F-276, F-241; `docs/09`
D51; manual `ordenes.md` no cambia (ninguna pantalla lo hacía).

**Riesgo:** medio. Lo que se rompe si algo se escapó es una prueba, no la
app. Los tres pasos que lo cuidan: ensayo con rollback de la migración más la
suite nueva sobre la base del dueño (§10), `npm run check`, y E11; un fallo en
`sql`/`esquema`/`privilegios` se repite con `--solo` (< 2 min) sobre la base
nueva antes de restaurar.

### A3 · «Ventas de hoy» y «Cobrado hoy» (2,0 h; `fix/ordenes-kpis`; migración `20261029020000_orders_kpis.sql`)

**Cierra** F-260 (Media) y las filas de documentación de la cabecera
(`ordenes.md`, tabla de documentación). **Decisión** D50 (reservada por el
plan; definición en `preguntas.md` E).

**Lo verificado:** `loadOrdersKpis` (`lib/admin-orders.ts:136-168`) suma
`total` de lo pagado desde `todayStart` (= `startOfDay()`, 00:00 de Quito,
`page.tsx:83`) por `paid_at`, con el tope de 1 000 filas de PostgREST y
filtrado por RLS; `page.tsx:141-154` muestra «Ingresos hoy» solo con
`finance.view` y «Pagadas hoy» a todos. Finanzas: `daily_points`
(`20261027600000:24`) = `sum(total − service_charge)` por `order_sale_at`, día
de Quito, pedidos no cancelados; `finance_cashflow` (`20261027590000:1351`)
cuenta lo cobrado por `coalesce(paid_at, created_at)` como `total −
service_charge − prepaid` y el anticipo el día que se verifica. No existe un
helper SQL compartido para `total − service_charge` (ambas lo escriben a
mano). `order_sale_at(orders)` está revocado a `authenticated`
(`20261016070000:34`), así que una función `security invoker` no podría
llamarlo: la RPC va `security definer` y repite la visibilidad de la policy
`orders_select_own_admin_or_staff` (`20261024035000:442-447`):
`is_admin()`, o `branch_id = any(permission_branches('orders.view')) and
order_visible_without_history(o)`.

**Qué cambia (SQL):**

1. `order_net_sale(o public.orders) returns numeric` (`sql immutable`, `total −
   service_charge`, interna: revocada a los tres roles; fila en
   `funciones-publicas.json` con `roles: []` y en `MATRIX` como `order_sale_at`,
   línea 2438). `daily_points` se vuelve a crear igual que hoy con
   `public.order_net_sale(x)` en sus dos sumas (un solo lugar para la regla,
   C2). Si el ensayo mostrara cualquier diferencia en `verificar-finanzas.sql`
   §1/§10 o `verify:schema` §8i, se deja `daily_points` como está y la
   invariante del punto 3 cuida la igualdad.
2. `orders_kpis() returns jsonb` (`plpgsql stable security definer`,
   `search_path = public`; `revoke … from public, anon`; `grant … to
   authenticated`; `MATRIX`: `["orders_kpis", {}, "denied", "forbidden",
   "runs"]`). Guardia: `is_admin() or has_tenant_permission('orders.view')`,
   si no `{ok:false, error:'forbidden', message}`. Día = `(now() at time zone
   'America/Guayaquil')::date` (día calendario, como hoy y como dice `docs/03`
   :844-846; la lista corta a las 06:00 y la pista `scope_hint` lo explica).
   Devuelve `{ok, day, active, unpaid, sales_today, collected_today,
   paid_count_today, service_collected_today}` donde, sobre los pedidos
   visibles para quien llama (predicado de arriba):
   - `active` y `unpaid`: las mismas condiciones de hoy (`ACTIVE_OR` y «sin
     pagar y no cancelada», `lib/admin-orders-pure.ts:148`);
   - `sales_today` = `sum(order_net_sale(o))` de los no cancelados con
     `order_sale_at` en el día (la expresión de `daily_points`); `null` si
     quien llama no tiene `finance.view` (`finance_guard() is not null`);
   - `collected_today` = `sum(o.total − prepaid)` de los pagados no cancelados
     con `coalesce(paid_at, created_at)` en el día **más** los anticipos
     verificados hoy (`reservation_payments.status = 'verificado'`,
     `coalesce(verified_at, created_at)`), **con el 10 %** (decisión E: la
     caja sí lo recibe); `service_collected_today` = la suma de
     `service_charge` de esos pedidos, para la invariante; `null` sin
     `finance.view`;
   - `paid_count_today` = cuántos pedidos se cobraron hoy (la cifra «Pagadas
     hoy» de hoy).
3. Invariante en `verificar-finanzas.sql` (sección 13 nueva): para el dueño,
   `orders_kpis().sales_today = daily_points(hoy,hoy).revenue` y
   `collected_today − service_collected_today = finance_cashflow(hoy,hoy)->'inflow'`;
   para la caja sin `finance.view`, `sales_today is null` y `active`/`unpaid`
   solo de su sucursal; para un cliente, `forbidden`.

**Qué cambia (TS):** `lib/admin-orders.ts` → `loadOrdersKpis()` llama
`.rpc("orders_kpis")`, revisa `error` **y** `ok` (C5), marca `degraded` (C11)
y mapea a `OrdersKpis { active, unpaid, salesToday: number | null,
collectedToday: number | null, paidCountToday }`; `page.tsx:83` ya no manda
`todayStart`; `page.tsx:141-154`: tarjeta «Ventas de hoy»
(`testId="orders-stat-sales"`) y «Cobrado hoy» (`orders-stat-collected`, con
`paid_count_today` en la pista) solo con `finance.view`; «Activas» y «Sin
pagar» igual. Textos: `admin.orders.stats.sales_today`, `sales_today_hint`
(«Igual que Finanzas: por fecha de venta, sin el 10 % de servicio»),
`collected_today`, `collected_today_hint` («Lo que entró hoy en caja, con el
10 %; incluye anticipos verificados hoy»), en `es` y `en`; se quitan
`revenue_today`/`revenue_today_hint`/`paid_today` (es.json:7374-7375 y
en.json:7374-7375; `npm run i18n:check` lo vigila). Unitaria
`tests/unit/admin-orders-pure.test.ts`: el mapeo de la respuesta y el
`degraded` con `{ok:false}`. e2e `ordenes.spec.ts`: a su comprobación de
«Activas»/«Sin pagar» (líneas 169-176) se suma que `orders-stat-sales` sea
igual a `daily_points(hoy,hoy).revenue` leído por `api.rpc` como dueño.

**Docs:** `docs/03` (párrafo de indicadores, :844-846: las cuatro cifras y su
definición), `docs/05:28` (fila Ingresos: «igual en Órdenes»), `docs/38 §4`
(nota: «Cobrado hoy» de Órdenes = `inflow` + el 10 %), manual `ordenes.md:9-10`,
`docs/02` (RPC y helper), `docs/09` D50, `docs/41` F-260. `database.types.ts`
se regenera (`types:gen`, orquestador) tras aplicar la migración.

**Riesgo:** bajo-medio. La cifra cambia a ojos del dueño (es lo pedido); la
invariante la ata a Finanzas. Si `daily_points` se toca, la cuidan
`verificar-finanzas.sql` §1 y §10 y `verify:schema` §8i.

### A4 · La reserva descuenta en la cocina aunque la receta llegue después (1,25 h; `fix/reserva-descuenta-en-cocina`; migración `20261029110000_reserva_descuenta_en_cocina.sql`, primer imprevisto)

**Cierra** F-255 (Alta). **Decisión** D53 (§9). Lo que el dueño decide es solo
si ajusta el inventario de las 5 cuentas ya servidas (pregunta 13).

**Lo verificado:** `create_order` decide `v_defer` al crear (`20261028021000:996-998`):
solo una reserva **con** receta nace con `stock_deferred = true`; sin receta,
`stock_deferred = false` y `stock_consumed = null`. La rama 4.4 de
`order_status_guard` (`20261027110000:196`, bloque «4.4») solo descuenta
`if new.stock_deferred and new.stock_consumed is null and new.status in
(cocina)`. Resultado: la reserva sin receta al reservar **nunca** descuenta
(sonda `ordenes-dinero-stock-3`). `docs/03` 4.4 (:1306-1312) y `docs/02`
(:1652-1660) dicen que se descuenta «con los platos de ese momento».

**Por qué así y no «toda reserva nace aplazada»:** esa alternativa (un
`before insert`, o cambiar `v_defer` en `create_order`) cambia la regla
documentada de las cuentas de reserva: `verificar-reservas.sql` §14a
(:1536-1546) y §14d (:1649) afirman que **una cuenta que no aplaza descuenta al
momento lo que se le agrega** («Luis descuenta al momento y Ana aplaza») y
`add_order_items` depende de ello. Tocarlo obliga a copiar `create_order`
(1 080 líneas) y cambia esas suites. En cambio, ampliar la condición de la
cocina no cambia ningún caso existente: solo agrega descuento donde hoy no
pasa nada.

**Qué cambia (SQL):** `order_status_guard` v6, idéntica a la v5 salvo la
condición de la rama 4.4:
`if new.stock_consumed is null and (new.stock_deferred or new.order_type =
'reserva') and new.status in (…)`. Una reserva (o cuenta de reserva) que llega
a la cocina sin haber descontado nada descuenta con las recetas de ese día;
si no hay receta, `order_line_stock_needs` no devuelve nada y queda como hoy
(`stock_consumed` nulo). Los pedidos que no son reserva no cambian
(descuentan al crearse). El comentario de la función dice el porqué (F-255).

**Pruebas:** caso nuevo §5 en `verificar-reserva-stock.sql`: reservar un
plato sin receta (stock 10, `stock_deferred = false`), cargar la receta
(`set_recipe`, 3 por porción), la cocina la empieza como caja por PATCH de
`status` → stock 7, `stock_consumed = {insumo: 3}`, `stock_deferred = false`;
cancelarla después devuelve 3. Y el caso contrario: reserva sin receta que
empieza sin receta → stock igual y `stock_consumed` nulo. **No cambia ninguna
prueba existente** (verificado: `stock_deferred` solo aparece en
`sembrar-operacion.sql`, `verificar-reservas.sql` y
`verificar-reserva-stock.sql`; §1-§4 de esta y §14a-§14d de aquella prueban
reservas con receta o cuentas que ya descontaron, y el sembrador crea las
cuentas de reserva en «nueva» con `stock_deferred = true` (:1466-1476), así
que las e2e sobre datos sembrados no cambian de resultado).

**Docs:** `docs/03` 4.4 (:1306-1312, viñeta nueva: «si la receta se carga
después de reservar, igual se descuenta al empezar»), `docs/02` (:1652-1660,
`order_status_guard` v6), `docs/04:181` (reservas 4.4), `docs/41` F-255,
`docs/09` D53. Manual `reservas.md`: una línea.

**Riesgo:** bajo-medio (función de 140 líneas con 5 versiones; cubierta por
tres suites y el ensayo con rollback sobre la base del dueño, que tiene las 5
cuentas del caso: la sonda puede reproducir el antes/después sin guardar).

### A6 · Los CSV no ejecutan fórmulas (0,75 h; `fix/csv-sin-formulas`; sin migración)

**Cierra** F-288 (Media). Regla nueva para `docs/00` (§9, propuesta S17).

**Lo verificado:** `toCsv` (`lib/marketing-pure.ts:214-223`) y `csvField`
(`lib/inventory-pure.ts:244-247`) solo entrecomillan `;`, `"` y saltos;
`csvAmount` (`lib/accounting-reports-pure.ts:171-173`) devuelve «-1,50» para
negativos. Usan `toCsv`: los 4 reportes de Contabilidad, los 5 CSV de Finanzas
(`finanzas/{flujo,hogar,perdidas,platos,resultados}/page.tsx`), Marketing
(`CustomersTable`, `ExplorerTable`, `SalesTable`, `ZoneTable`) y el botón
`components/admin/marketing/CsvButton.tsx`; `csvField`, los movimientos de
inventario. El CSV del MDT (Edge, no se toca) rechaza esas celdas.

**Qué cambia:** una sola función `csvSafeText(s: string)` en
`lib/csv-pure.ts` (módulo puro nuevo, ≤ 40 líneas, JSDoc T5) que antepone `'`
cuando el texto empieza con `=`, `+`, `@`, tabulador o retorno de carro, o con
`-` seguido de algo que no es dígito, punto ni coma (así «-1,50» de `csvAmount`
y «-3» siguen siendo números). `toCsv` y `csvField` la aplican **solo a
valores de tipo `string`** (los `number` se escriben tal cual). Nada más
cambia: separador, comillas y BOM quedan.

**Pruebas:** `tests/unit/csv-pure.test.ts` (los seis prefijos, el negativo
formateado intacto, `=HYPERLINK(…)` neutralizado, una celda con `;` y `=`
a la vez); un caso en `marketing-pure.test.ts` («toCsv neutraliza») y en
`inventario-movimientos.test.ts`. Las unitarias actuales no cambian
(`marketing-pure.test.ts:106-115` y `contabilidad.test.ts:116` no prueban esos
prefijos).

**Docs:** `docs/00` (fila nueva S17 o nota en C-tabla: «todo CSV del panel pasa
por `csvSafeText`; el rol general nace con ella»), `docs/36 §6` (una línea),
`docs/41` F-288 cerrada; F-300 (coma decimal en Finanzas e Inventario) queda
en E6b con la recomendación de usar `csvAmount` cuando el contador confirme.

**Riesgo:** bajo. Prefijar con apóstrofo es la mitigación habitual de la
inyección de fórmulas; Excel muestra el apóstrofo en la barra, no en la celda.

### A7 · Pasar platos con el permiso de salud, y `ci:local` que no deja pausada la tarea (1,25 h; `fix/pasar-platos-permiso-y-unpaid-expiry`; migración `20261029120000_pasar_platos_con_permiso.sql`)

**Cierra** F-272 (Alta, latente) y la parte de script de F-269 (Baja; el
reanudar la tarea en la base del dueño es su decisión, pregunta 12).

**Lo verificado (F-272):** `move_reservation_item` (`20261027450000:1577`,
240 líneas, 3 versiones) copia `allergy_notes` y `health_consent_at` **solo
cuando crea** la cuenta destino (:155-169, tomándolos de cualquier cuenta de
la reserva con ambos); si la cuenta destino ya existe y no tiene permiso, la
línea con alergias llega sin permiso y `orders_clear_line_allergens` nunca la
limpia (sonda `ordenes-permisos-datos-6`). `merge_reservation_accounts`
(`20261027450000:1430`, :118-119) sí hace `coalesce(o.health_consent_at,
v_from.health_consent_at)`.

**Qué cambia (SQL):** `move_reservation_item` v4 = v3 más, antes de insertar
la línea en la cuenta destino existente: si la línea trae `allergens` no
vacíos y el destino tiene `health_consent_at is null`, `update orders set
health_consent_at = coalesce(health_consent_at, v_from.health_consent_at),
allergy_notes = coalesce(allergy_notes, v_from.allergy_notes) where id =
destino` (la misma regla de `merge_reservation_accounts`: una sola forma de
hacerlo). Si la cuenta origen tampoco tiene permiso (no debería: la
restricción `orders_allergy_needs_consent` lo impide), la línea se mueve sin
alergias y se anota un evento `ajuste` (como hace la rama de «sin stock»). La
restricción nueva en `order_items` que proponía la fila («con alergias, el
pedido debe tener permiso») **no** se hace esta noche: `create_order` inserta
las líneas antes de fijar el permiso (F-248, `coalesce(health_consent_at,
…)`) y un `CHECK` entre tablas exige un trigger cuyo orden con `create_order`
no se puede validar antes de E11; queda en E6b.

**Pruebas:** caso nuevo §14e en `verificar-reservas.sql`: cuenta A con
permiso y una línea con alergias, cuenta B sin permiso; `move_reservation_item`
→ B queda con `health_consent_at` de A y la línea con sus alergias; al retirar
el permiso de B se borran (como F-248). Ningún caso existente cambia.

**Lo verificado (F-269):** `scripts/ci-local.mjs:494-515` (`stepRateLimits`)
pausa `unpaid-expiry` con `cron.alter_job(…, active := false)` y nadie la
reanuda; el `finally` de la corrida (:829-832) solo para las funciones y borra
el cliente de prueba.

**Qué cambia (script, sin migración):** la pausa guarda el estado anterior
(`select active from cron.job where jobname = 'unpaid-expiry'`) en `ctx`, y el
`finally` lo devuelve (`cron.alter_job(…, active := <antes>)`) con una línea
en el resumen («unpaid-expiry: estaba activa; devuelta»). Las dos sentencias
SQL pasan a constantes nombradas en `scripts/ci-local-pure.mjs`
(`UNPAID_EXPIRY_PAUSE_SQL`, `UNPAID_EXPIRY_RESTORE_SQL`) con su unitaria en
`tests/unit/ci-local.test.ts` (el restore nombra la tarea y toma el valor
guardado). Nota en `docs/08` (tabla de pasos, fila `limites`). Lo que ya está
pausado en la base del dueño no se toca (pregunta 12).

**Docs:** `docs/03` invariante 15 (:1949: «…también al pasar un plato entre
cuentas»), `docs/02` (función), `docs/08`, `docs/41` F-272 y F-269.

**Riesgo:** bajo. La función es grande pero el cambio es un `update`
condicional con la regla ya probada en `merge_reservation_accounts`.

## 4. Agrupaciones, orden y archivos calientes

> **Renumeración del orquestador (29-oct, 04:20).** Las migraciones de esta
> noche van con versiones **mayores que la última aplicada** (`20261029100000`,
> F-252) y en el orden en que se aplican, para que `supabase migration up
> --local` las tome sin `--include-all` y la base nueva de E11 las corra en el
> mismo orden: A2 `20261029110000`, A3 `20261029120000`, A4 `20261029130000`,
> A7 `20261029140000`, A9 `20261029150000`, A8 `20261029160000` y la reserva
> desde `20261029170000`. Los prefijos reservados del plan maestro
> (`010000`–`090000`) quedan sin usar esta noche. Donde este plan dice otro
> número, manda esta nota.


**Orden de ejecución y de aplicación de migraciones** (uno a la vez, carril
único del orquestador):

| Paso | Rama | Migración | `types:gen` | `check` | Hora prevista |
| --- | --- | --- | --- | --- | --- |
| 1 | A1 `fix/eslint-margen` | — | — | 1 | 05:00–05:30 |
| 2 | A2 `fix/columnas-protegidas` | `20261029110000` | no (sin funciones de API nuevas) | 1 | 05:30–09:00 |
| 3 | A3 `fix/ordenes-kpis` | `20261029120000` | **sí** (`orders_kpis`, `order_net_sale`) | 1 | 09:00–11:30 |
| 4 | A4 `fix/reserva-descuenta-en-cocina` | `20261029130000` | no | 1 | 11:30–13:00 |
| 5 | A6 `fix/csv-sin-formulas` | — | — | 1 | 13:00–14:00 |
| 6 | A7 `fix/pasar-platos-permiso-y-unpaid-expiry` | `20261029140000` | no | 1 | 14:00–15:30 |
| 7 | A9 `feat/rol-general-csv` | `20261029150000` | **sí** | 1 | 15:30–18:30 |
| 8 | A8 `feat/produccion-posible` | `20261029160000` | **sí** | 1 | 18:30–23:30 |
| 9 | Reserva (si cabe, en este orden): F-293 (0,75 h), F-258 (1,5 h); E9 puerta de RLS (0,75 h) | — / `20261029140000` si hace falta | — | 1 por rama | 23:30–02:00 |
| — | **Congelamiento** | | | | 03:00 |

**Trampa de orden de versiones:** `20261029040000` (A8) se aplica **después**
de `110000`, `120000` y `130000`, y ya hoy `20261029100000` está aplicada antes
de `010000`–`030000`. `supabase migration up --local` aplica por defecto solo
las versiones mayores que la última registrada (**por verificar** con
`npx supabase@2 migration up --help`: la bandera `--include-all` las toma
todas); si no las toma, se aplica con `aplicar-lote.mjs --desde <v> --hasta <v>
--confirmar` y se registra a mano como en §4.2 paso 3 del plan maestro. El
orquestador anota en `ciclo-base-nueva.md` qué versiones tiene la base y
cuáles están registradas después de cada aplicación. Los prefijos reservados
`030000` (restos de API), `050000`–`090000` (E7b, E7c, F-244 web) **quedan
libres esta noche**; el plan maestro §4.5 recibe las tres filas nuevas
(`110000`, `120000`, `130000`) en el commit de A4.

**Archivos calientes y quién los toca (un solo agente a la vez; el orquestador
escribe `docs/41`, `docs/10` y la bitácora al cerrar cada rama):**

| Archivo | A2 | A3 | A4 | A6 | A7 | A9 | A8 |
| --- | :-: | :-: | :-: | :-: | :-: | :-: | :-: |
| `lib/database.types.ts` (solo `types:gen`) | | ✓ | | | | ✓ | ✓ |
| `scripts/funciones-publicas.json` | | ✓ | | | | ✓ | ✓ |
| `scripts/verificar-esquema.mjs` | ✓ fixtures | ✓ MATRIX | | | | ✓ MATRIX | ✓ MATRIX |
| `scripts/sql/suite.json` | ✓ | | | | | ✓ | ✓ |
| `messages/es.json`, `en.json` | | ✓ | | | | ✓ | ✓ |
| `docs/02` | ✓ | ✓ | ✓ | | ✓ | ✓ | ✓ |
| `docs/03` | ✓ | ✓ | ✓ | | ✓ | | |
| `docs/41` (orquestador) | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| `docs/09` (D51, D50, D53, D54, D48) | ✓ | ✓ | ✓ | | | ✓ | ✓ |
| `docs/00` (S17) | | | | ✓ | | | |
| `tests/e2e/*.spec.ts` | ✓ 4 specs | ✓ `ordenes` | | | | ✓ `rrhh` | ✓ `inventario` |

**Cuántos `npm run check`:** 8 (uno por rama) ≈ 11 min; más uno por rama de
reserva. **`types:gen`:** 3. **Ensayos con rollback:** 6 migraciones (una por
migración; A9 y A8 incluyen su suite nueva en el ensayo).

## 5. Lo que NO se hace esta noche y por qué (y dónde queda)

### 5.1 Decisiones del dueño (filas `decisión` en `docs/41`; preguntas del PDF)

| Falla | Pregunta | Mientras tanto |
| --- | --- | --- |
| F-253 orden registrada por error → todo a merma | 1 | `docs/03` y manual lo documentan (ya corregido en el informe) |
| F-254 plato agregado por error sin cobrar | 2 | manual: revisar antes de agregar |
| F-256 corregir un cobro con factura | 3 | en E6b se corrige al menos el aviso (`messages/es.json:3644` y en) |
| F-259 mesa abierta al cambio de turno | 4 | manual `caja.md:53` se corrige en E8a |
| F-273 cobrado que nadie cierra: contacto para siempre | 5 | `docs/02:6629-6632` y R29 de `docs/30` se corrigen en E8a |
| F-268 dos viajes de un domicilio | 6 | — |
| F-283 Finanzas sin salidas ni utilidades | 7 | — |
| F-274 (parte de la cédula) | 8 | el borrado diario y el filtro de `billing_buyer_lookup` van en E6b |
| F-279 vacaciones dos veces | 18 (contador) | — |
| F-286 5.2.11 bajo Gastos de personal | 24 (contador) | — |
| F-294 suspensiones de jornada 2026 | 21 (contador) | se carga con `platform_param_draft` cuando responda; antes de la nómina de noviembre |

### 5.2 Técnicos, pendientes de ciclo (E6b; ramas después de E11)

- **F-263 (D52, orden de la cocina).** Diseño: tabla de transiciones por tipo
  en `orders_action_guard` v11 para `authenticated` (la de `nextKitchen`,
  `components/admin/order-card/order-card-meta.ts:84-93`: `nueva→preparando`;
  `preparando→entregado` en mesa y reserva, `→retirada` en para llevar,
  `→motorizado` en domicilio; `retirada|motorizado→entregado`); lo demás solo
  por RPC (`reopen_order`, `close_not_picked_up`, `dispatch_order`) o ya
  rechazado; `create_order` del panel solo `nueva` o `preparando`. **Por qué no
  hoy:** las suites hacen 77 `update public.orders set status` y 13 de ellas
  corren como `authenticated` en algún tramo; seis saltan directo a
  `'entregado'` (`sembrar-operacion.sql`, `verificar-agregar-platos-ticket`,
  `verificar-ajustes`, `verificar-reserva-factura`, `verificar-reservas` ×6,
  `verificar-semilla-r37-fuera`), y `verificar-esquema.mjs` marca `entregado`
  desde `preparando` en pedidos para llevar (14699) y desde `nueva` en
  fixtures (4318, 5119). Hay que clasificar cada uno antes; no se puede probar
  antes de E11. Suite: la de columnas protegidas crece con §8.
- **F-257** total con el 10 % en «Nueva orden → Cobrar» y `expected_total` en
  `create_order` cobrado: toca `create_order` (1 080 líneas). Diseño: el
  cuadro muestra `subtotal + round(subtotal × pct, 2)` con `pct` de
  `get_charge_rule` (la misma regla de la base) y `create_order` recibe
  `expected_total` opcional que compara como `confirm_payment` v5 (F-249).
- **F-258** flujo de caja y devoluciones (gemelo de F-198): `finance_cashflow`
  v7 cuenta lo cobrado en su día aunque se devuelva después y suma
  `order_refunds` por fecha en `refunds`; caso en `verificar-finanzas.sql` §3;
  `docs/38 §4`.
- **F-261** servicio recalculado sobre todas las líneas al agregar (en
  `create_order` modo agregar); **F-262** `confirm_payment` compara también
  `total − order_advance_applied`; **F-266/F-267** congelar el total al abrir
  «Cobrar» y versión de la orden en la precondición (UI); **F-270** tocar la
  orden en `mark_driver_paid`, `register_reservation_payment`,
  `verify_reservation_payment`, `attach_order_receipt` (reservas); **F-274**
  borrado diario (`cron.schedule` nuevo en `automation_catalog`) y plazo en
  `billing_buyer_lookup`; **F-275** policies de `order_adjustments`,
  `order_delivery`, `order_item_modifiers` solo para el personal y «Mis
  pedidos» con columnas explícitas; **F-244 web** («Agotado» en la web,
  `20261029340000`, reservada como `20261029090000`; §8).
- **Contabilidad** (módulo apagado en la base del dueño; nada mueve dinero
  real hoy): F-277 conciliación por asientos de ventas y 5.2.01–5.2.07
  (`acct_reconciliation`, 148 líneas); F-280 bloquear el cambio de método con
  asientos aprobados; F-281/F-282 avisos y orden utilidades → cierre →
  diciembre; F-284 revertir el gasto anulado; F-285 sembrador; F-287 totales en
  el CSV de estados; F-289 `before truncate` en `journal_*` con
  `payroll_no_truncate` (patrón `20261013060000:234-253`); F-291 misma fecha de
  depreciación; F-292 anticipo en la rama cancelada. **Restos de API
  (`20261029030000`): no se usa esta noche.** Verificado: `request_ip_headers`
  lo prueba `verificar-esquema.mjs` §4893-4937 como diagnóstico del dueño
  (válido, solo admin por dentro); `compliance_obligation_detail` no lo llama
  ninguna pantalla (grep) pero su fila de la matriz (:1442) espera `runs` para
  el dueño; `revert_payment` solo responde `revert_request_required` y lo
  llaman `verificar-reautenticacion-pedidos.sql:427` y `verificar-esquema.mjs`
  §8001 y §8412. Revocarlos cambia pruebas por poco valor: va a E6b con esas
  tres pruebas ajustadas en el mismo commit. `tips_payable` (F-290): no hay
  columna «obligatorio» en `ledger_roles` (`acct_generate_core` exige cuenta
  para **toda** fila de `ledger_roles`); quitarlo pide una columna
  `retired_at` y filtrar en `acct_generate_core` (el motor) o borrar la fila
  del catálogo (destructivo, B2): decisión del contador (pregunta nueva) y E6b.
- **Nómina** (sin nóminas en la base del dueño): F-293 opción por omisión de
  «Enfermedad» en `LeaveForm.tsx:37-41` (hoy toma la primera de
  `leave_payers[kind]`): que para `sick` la omisión sea la que reparte y la
  etiqueta lo diga (`messages`), unitaria en `rrhh` — **primera de la reserva
  si sobra tiempo** (0,75 h); F-295 campo de enfermedad catastrófica en las
  cargas (dato de salud, `hr.sensitive`, `docs/02`); F-296 utilidades del
  ejercicio anterior y plazo 31-mar; F-297 aviso de sucursal sin cantón en
  `calculate_payroll`; F-299 «Total de ingresos» en `PayrollSlipsTable`; F-300
  `csvAmount` en Finanzas e Inventario; F-301 horas en `PayslipSheet`.

### 5.3 Lo que no se toca por regla

- **Edge Functions** (`supabase/functions`): ni se leen ni se editan fuera de
  E2/E11 (el `serve` del SRI de pruebas del dueño sigue arriba). Nada de este
  plan las necesita.
- **La base del dueño:** solo ensayos con rollback y aplicaciones con
  `--confirmar` tras respaldo (§10); ningún módulo se encienda; los datos de
  prueba (5 cuentas sin stock, gasto fijo «Sueldos», turnos e2e) no se tocan.
- **Producción:** nada. Los `humo-prod-*.mjs` de `herramientas-claude/` que
  hacen PATCH de otras columnas (`humo-prod-f47.mjs:34`, `humo-prod-cancelar.mjs`)
  dejarán de valer cuando A2 llegue a producción: nota en `docs/41` (Baja).

## 6. El rol general CSV para el contador (A9, E7a, 2,5 h; `feat/rol-general-csv`; migración `20261029130000_rol_general.sql`)

**Cierra** F-298 (Baja) y el hueco N8 («rol general descargable: no existe»).
**Decisión** D54 (§9): CSV con `;`, coma decimal y BOM; se descarga **con
motivo y bitácora** (recomendación 1 de `excel-del-contador.md` §13: lleva las
cédulas y los sueldos de todos); se permite en borrador y revisada con el
estado en el nombre y en una columna, y se bloquea si la nómina está «vieja»
(`stale`) (recomendación 3). Si el dueño o el contador prefieren otra cosa
(preguntas 17 y §13 del informe), se revierte el commit.

**Lo verificado:**

- `payroll_run_detail` (`20261013060000:1692`) devuelve cada rol con
  `payroll_slip_json` (:1679) = toda la fila de `payroll_slips` menos
  `tenant_id` más `lines` (`concept, side, quantity, amount, formula`); trae
  los 26 rubros, `taxable`, `snapshot` con RUC, sucursal, cargo, contrato,
  jornada (sonda `excel-descargables-1` §2). `PayrollSlip`
  (`lib/payroll-pure.ts:61-88`) no declara `taxable`, `terminated_on`,
  `contract_type`, `labor_scope`, `legal_entity_id`: se agregan al tipo (sin
  migración). El servidor lo carga con `loadPayrollRun` (`lib/payroll.ts:22-27`,
  `readRrhh`).
- Lo que falta (**F-298**): en el mes en que se paga un décimo acumulado, el rol
  trae `d13_accumulated` y no `d13_provision`, pero `employer_cost` suma el D13
  del mes. `acct_payroll_target` (`20261013120000:921`) lo resuelve con su
  regla: `v_d13 = d13_m, o d13_prov, o round(gross/12, 2)`; `v_fr = rf_m +
  rf_iess`; `v_d14 = employer_cost − gross − (iess_e + iece + secap + vac) −
  v_d13 − v_fr`, y revienta si no cuadra con lo escrito por G12. Calcularlo en
  el navegador duplicaría la regla (C2).
- Patrón de descarga con motivo: `compliance_filing_export`
  (`20261013090000:1164`): motivo de 5 a 200 caracteres, `log_audit(
  'payroll.filing.exported', …)` (`log_audit`, `20261012120000:71`), y el
  componente `components/admin/rrhh/filings/FilingFileBox.tsx` (motivo →
  `generateFilingFile` de `lib/services/compliance.ts:49` → `Blob` →
  `a.download`). Guardia de lectura de nómina: `payroll_read_guard()`
  (`20261013060000:1097`: `payroll.review` o `payroll.approve` con el acuerdo
  de confidencialidad y el módulo).
- Botones CSV: tres (`excel-del-contador.md` §10.4). El de
  `components/admin/marketing/CsvButton.tsx` descarga `toCsv` con BOM y texto
  `admin.marketing.csv`; ninguno pide motivo; la coma decimal la pone
  `csvAmount`, no el botón. **Reutilizar:** `toCsv` (ya con F-288 por A6),
  `csvAmount` y el patrón de `FilingFileBox`; **no** el botón de Marketing (no
  pide motivo y su texto es de otra sección).
- Textos: el espacio del panel de nómina es `admin.hr.payroll`
  (`messages/es.json:5422`), no `admin.rrhh` (el plan maestro §9.2 lo decía mal).
- e2e: `tests/e2e/rrhh.spec.ts:282-290` ya llega a `[data-testid="payroll-run"]`
  y hace clic en «Imprimir todos los roles».

**Qué cambia (SQL, `20261029130000`):**

1. `payroll_slip_month_costs(p_slip uuid) returns table (d13 numeric, d14
   numeric, reserve_fund numeric)` (`sql stable security definer`,
   `search_path = public`, interna: revocada a los tres roles; `roles: []`;
   `MATRIX` «denied» ×3): la regla exacta de `acct_payroll_target` (arriba),
   leída de `payroll_slips` + `payroll_lines`.
2. `acct_payroll_target` v2: dentro del `loop`, `v_d13`, `v_fr` y `v_d14` salen
   de `payroll_slip_month_costs(v_s.id)`; las dos comprobaciones (`raise` si
   no cuadra con G12 y `v_check <> 0`) se quedan tal cual. Una sola regla
   (C2), misma salida (lo prueba la gemela).
3. `payroll_run_export(p jsonb) returns jsonb` (`plpgsql security definer`,
   `search_path = public`; `revoke … from public, anon`; `grant … to
   authenticated`; `MATRIX`: `["payroll_run_export", { p: {} }, "denied",
   "forbidden", "runs"]`): guardia `payroll_read_guard()`; `run_id` por
   `try_uuid` y del tenant (`not_found`); motivo `btrim` de 5 a 200
   (`invalid_input`, «Escribe para qué descargas el rol general»); si la
   nómina está `stale` (misma expresión de `payroll_run_detail`) →
   `invalid_state` «Recalcula la nómina antes de descargarla»; devuelve
   `{ok, run: {id, period, status, calculated_at}, generated_at, slips: [
   payroll_slip_json(s.id) || {month_costs: {d13, d14, reserve_fund}} ]}`
   ordenados por apellido; `log_audit('payroll.run.exported', 'payroll_run',
   run_id, {reason, status, slips})`. Sin datos personales en la bitácora
   (solo el conteo).

**Qué cambia (TS):**

- `lib/payroll-csv-pure.ts` (puro, JSDoc): `buildPayrollCsv(slips, run,
  labels)` → `toCsv(headers, rows)` con las **52 columnas** de
  `excel-del-contador.md` §10.3 (RUC, sucursal, estado; apellidos, nombres,
  tipo e identificación; cargo, ingreso, salida, contrato, horas; sueldo de la
  ficha; días; sueldo del mes; recargo eventual; horas suplementarias ×2;
  madrugada ×2; descanso/feriado ×2; nocturnas ×2; bono; **ganado**; D13 rol y
  acumulado; D14 rol y acumulado; fondos en el rol; décimos previos; **total de
  ingresos**; aporte 9,45; base del IR; retención; anticipos, descuentos,
  multas, faltantes; **total de descuentos**; **neto**; patronal, IECE, SECAP;
  provisión D13, D14; fondos al IESS; provisión de vacaciones; **gasto D13 del
  mes**, **gasto D14 del mes** (de `month_costs`); **costo**). Montos con
  `csvAmount`; cantidades (días, horas) con dos decimales; fechas
  `AAAA-MM-DD`; una fila «TOTAL» y, con más de un RUC, una fila por RUC.
  Nombre: `rol-general-AAAA-MM-<estado>.csv`. Las celdas de texto pasan por
  `csvSafeText` dentro de `toCsv` (A6): el rol nace con F-288 resuelto.
- `lib/services/rrhh.ts`: `exportPayrollRun(runId, reason)` (misma forma que
  las demás RPC del archivo; revisa `error` y `ok`, C5).
- `components/admin/rrhh/PayrollCsvButton.tsx` (cliente, ≤ 120 líneas):
  campo de motivo (`FIELD`, `REASON_MIN/MAX` iguales a los de la RPC), botón
  «Descargar rol general (CSV)» (`data-testid="payroll-csv"`), llama la RPC,
  arma el CSV con `buildPayrollCsv`, descarga con BOM; muestra el `message`
  del servidor sin reescribirlo (C6/C7). Se monta en `PayrollRunActions.tsx`
  junto a «Imprimir todos los roles» (:97-104); el archivo queda < 300 líneas
  (hoy 215).
- `lib/payroll-pure.ts`: `PayrollSlip` gana `taxable`, `terminated_on`,
  `contract_type`, `labor_scope`, `legal_entity_id` y el tipo `MonthCosts`.
- Textos `admin.hr.payroll.csv.*` (`button`, `reason`, `reason_hint`,
  `file_prefix`, `columns.*` ×52, `total`, `total_by_ruc`) en `es` y `en`.

**Pruebas:**

- `scripts/sql/verificar-rol-general.sql` (en `suite.json`): §1 N-2 agosto
  mensual: `month_costs` = 40,17 / 40,17 / 40,15 y `employer_cost` 681,13; §2
  N-2 con décimos acumulados en noviembre: `d13_accumulated` 441,83, sin
  provisión, `month_costs.d13` = 40,17 y el costo cuadra; §3 gemela: para
  cada rol de una nómina cerrada, las líneas `payroll_d13`, `payroll_d14` y
  `payroll_reserve_fund` de `acct_payroll_target` son iguales a
  `month_costs` (vale también como prueba de la v2 del motor); §4 permisos:
  empleado sin `payroll.review` → `forbidden`; motivo corto →
  `invalid_input`; nómina `stale` → `invalid_state`; §5 bitácora: una fila
  `payroll.run.exported` con el motivo y el conteo, sin cédulas.
- `tests/unit/rol-general-csv.test.ts`: N-1 (mesero, diciembre) y N-2
  (mensual y acumulado) con los esperados de `excel-del-contador.md` §10.3;
  los cuatro controles por fila (ingresos = suma de ingresos; descuentos =
  suma; neto = ingresos − descuentos; costo = ganado + gasto D13 + gasto D14 +
  fondos rol e IESS + patronal + IECE + SECAP + vacaciones); fila TOTAL; coma
  decimal; una celda «=cmd» neutralizada; apellidos con `;` entre comillas.
- e2e `rrhh.spec.ts`: tras :290, escribir el motivo, esperar el
  `download` y comprobar el nombre `rol-general-….csv` y que la primera línea
  tenga 52 columnas.

**Docs:** `docs/02` (las dos funciones y la RPC, con la nota «la regla del
décimo del mes vive en `payroll_slip_month_costs`»), `docs/36 §5` (nómina:
una sola regla) y §6 (descargables), `docs/25` (lo descargable para el
contador), manual `rrhh.md` (sección «Descargar el rol general», «captura
pendiente»), `docs/09` D54, `docs/41` F-298 cerrada; `docs/43` CP nuevo (rol
general). El plan maestro §6.6 y §9.2 se corrigen (`admin.hr.payroll`, tres
botones, columnas que faltaban).

**Riesgo:** medio por tocar `acct_payroll_target` (motor contable, una
versión): lo cuidan la gemela §3, `verificar-contabilidad.sql` (nómina) y la
sonda `nomina-3` repetida como ensayo con rollback sobre la base del dueño
(Contabilidad se enciende solo dentro de la transacción). Si el ensayo
mostrara una diferencia en la v2, se deja la v1 y queda solo la gemela
(deuda C2 anotada en `docs/41`).

## 7. «Producción posible» (A8, E7a, 4,0 h; `feat/produccion-posible`; migración `20261029040000_inventory_production_possible.sql`)

**Pedido 5a del dueño; decisión D48** (reservada por el plan, §9): la cifra
«con el stock actual podrías generar…» deja de sumar máximos por plato
(infla) y pasa a una cifra **alcanzable** con la mezcla real de ventas; vive
en Inventario (dato de cocina) y Finanzas conserva la cobertura.

**Lo verificado:**

- `stockProjection` (`lib/finance-totals-pure.ts:107-154`) calcula cada plato
  como si todo el stock fuera para él y suma; usa solo la receta base
  (`!variant_key && !is_combo`), precio promedio de variantes **con IVA**, no
  filtra `is_active` ni `archived_at`, y la cobertura usa `monthlyBurn`.
  `fetchStockProjection` (`lib/finance.ts:201-224`) lee cuatro tablas por REST
  sin revisar `.error` (C11). Lo pinta `StockSection`
  (`components/admin/finance/summary/OverviewSections.tsx:170`, 15 filas) desde
  `finanzas/page.tsx:39-71`. La prueba `tests/unit/finanzas-lib.test.ts:239-265`
  espera **25** (Rack 3 × 5 + Hamburguesa 2 × 5) cuando con i1 = 10 e i2 = 3
  los dos platos no se pueden preparar a la vez.
- `recipe_lines_for(p_menu_item, p_variant_key, p_combo)` (`20261027240000:79`,
  interna, definer) es la única fuente de recetas (F-133): la de la variante si
  existe, si no la del plato, más lo del combo. Un insumo puede salir dos
  veces: quien la usa suma.
- Guardia de lectura de inventario: `inventory_valuation`
  (`20261027120000:237`): `is_admin() or inventory.view or inventory.manage or
  finance.view`, si no `{ok:false, error:'forbidden'}`. Mezcla de ventas:
  la vista `order_items_sold` (`20261016080000:19`, líneas `normal`), con
  `variant_key` en `order_items`; `inventory_coverage_rows(p_weeks)`
  (`20261027240000:1394`) acota `p_weeks` a 1–12 y usa `stock_consumed` de los
  pedidos no cancelados. Precio sin IVA: `sri_tax_rate(p_category, p_date,
  p_regime, p_tourism)` (`20261012190000:281`); la expresión exacta ya se usa
  en `finance_budget_report` (F-209, `verificar-finanzas.sql` §8): el ejecutor
  **la copia de ahí** (grep `sri_tax_rate(` en `20261027600000`/`630000`), no
  la reinventa. `menu_items` tiene `archived_at` (`20261016100000:21`) y
  `tax_category`.
- Pestañas: `buildSectionTabs` (`lib/section-tabs-pure.ts`) + `SectionTabs`,
  como `components/admin/GastosNav.tsx` (chips, `testId`). Inventario hoy no
  tiene barra: `app/admin/(panel)/inventario/layout.tsx` es solo `SectionGate`
  y Movimientos es un enlace en la cabecera (`inventario/page.tsx:60-65`).
  Textos en `admin.inventory.*` (`messages/es.json:3384`). e2e
  `tests/e2e/inventario.spec.ts:82` entra a `/admin/inventario`. El
  presupuesto de JS (`rendimiento.spec.ts:16-20`) mide la web, Órdenes y
  Finanzas: una pestaña de Inventario renderizada en el servidor no lo toca;
  si lleva algo de cliente, va con `next/dynamic`.

**Qué cambia (SQL, `20261029040000`):** `inventory_production_possible(p_weeks
int default 8) returns jsonb` (`plpgsql stable security definer`,
`search_path = public`; `revoke … from public, anon`; `grant … to
authenticated`; `MATRIX`: `["inventory_production_possible", { p_weeks: 8 },
"denied", "forbidden", "runs"]`). Guardia: la de `inventory_valuation`.
`p_weeks` acotado 1–12 como `inventory_coverage_rows`. Pasos, cada uno con su
CTE:

1. `dishes`: `menu_items` activos y no archivados con receta
   (`recipe_lines_for(m.id, null, false)` no vacío).
2. `sample`: líneas de `order_items_sold` de pedidos no cancelados con
   `order_sale_at` en las últimas `p_weeks` semanas (día de Quito), agrupadas
   por `(menu_item_id, variant_key)` → porciones vendidas; `share` =
   porciones / total. **Si no hay ventas en la ventana** (base nueva), reparto
   igual entre los platos del paso 1 y `fallback_equal_shares = true` en la
   respuesta (parte de D48).
3. `needs`: por `(plato, variante, insumo)` la suma de `recipe_lines_for(d.id,
   variant_key, false)` (la receta de la variante o la base).
4. `mix`: consumo por «porción de la mezcla» `c_i = Σ share × need_i`;
   `k = min_i floor(stock_i / c_i)` sobre insumos con `c_i > 0` y stock
   `inventory_items.quantity` (no archivados); `first_to_run_out` = el insumo
   del mínimo.
5. Por plato: `possible_alone` = `min_i floor(stock_i / need_i)` con la receta
   base (lo que hoy muestra Finanzas, para que el dueño entienda la
   diferencia); `achievable` = `floor(k × share)` sumado sobre sus variantes;
   `unit_price_net` = precio sin IVA (expresión de F-209); `net = achievable ×
   unit_price_net`.
6. Respuesta: `{ok, weeks, sample: {portions, from, to, fallback_equal_shares},
   achievable: {portions, net}, first_to_run_out: {id, name, unit, quantity},
   days_covered: achievable.portions / (sample.portions / (weeks × 7)) (null
   si no hay muestra), dishes: [{id, name, possible_alone, achievable,
   unit_price_net, net}] ordenados por net desc}`. Nunca `[]` cuando limita
   (C11): `{ok:false}`.

**Suite `scripts/sql/verificar-produccion-posible.sql`** (en `suite.json`),
con datos «PRUEBA ·» dentro de transacciones que se deshacen:
§1 el caso de la prueba actual (i1 = 10, i2 = 3; Rack = 2 × i1 + 1 × i2 a 5,00;
Hamburguesa = 4 × i1 a 4,00 y 6,00): sin ventas, reparto igual → `c_i1 = 3`,
`c_i2 = 0,5`, `k = 3`, alcanzable 1 + 1 = 2 porciones, `possible_alone` 3 y 2,
y el neto alcanzable **< 25** (la suma de máximos nunca); §2 con una muestra
3 Rack : 1 Hamburguesa → `k = 4`, Rack 3 y Hamburguesa 1 (i1: 3 × 2 + 1 × 4 =
10 ✓, i2: 3 ✓), `first_to_run_out` i1 e i2 empatan → el de menor stock
relativo; §3 un plato archivado queda fuera y un plato con receta por variante
usa la de la variante vendida; §4 precio con IVA general → `unit_price_net` =
precio / 1,15 (misma expresión que `finance_budget_report`); §5 permisos:
contabilidad con `inventory.view` → `ok`; empleado sin permiso →
`{ok:false, error:'forbidden'}`; cliente → `forbidden`; `p_weeks = 99` → 12.

**Pantalla (mínimo):** `components/admin/inventory/InventoryNav.tsx`
(`buildSectionTabs`, chips: «Stock» `/admin/inventario`, «Movimientos»
`/movimientos`, «Producción posible» `/produccion`; `testId="inventory-tabs"`)
montado en el `layout.tsx` de Inventario (el enlace de la cabecera a
Movimientos se quita: no duplicar navegación); página servidor
`app/admin/(panel)/inventario/produccion/page.tsx` que llama la RPC con
`rowsOrDegraded`-equivalente (`{ok:false}` → `LoadErrorAlert`, C11), tarjeta
con el total alcanzable sin IVA, el insumo que se acaba primero y los días que
cubre, la **nota** «Las porciones por plato no se suman: comparten insumos.
«Si solo…» es lo que saldría si todo el stock fuera para ese plato», tabla
(plato · si solo ese plato · alcanzable con la mezcla · precio sin IVA ·
venta alcanzable), nota de muestra (semanas, porciones, «sin ventas en la
ventana: reparto igual» cuando aplica) y enlace a Marketing → Compras. Textos
`admin.inventory.nav.*` y `admin.inventory.production.*` (es/en). Si el
componente de la tabla necesita cliente (ordenar), va con `next/dynamic`.
e2e `inventario.spec.ts`: la pestaña abre, muestra la nota y la tabla (o el
vacío «sin recetas»).

**Finanzas (parte «plus», 1 h; se corta si a las 23:00 A8 no empezó):**
`fetchStockProjection` y `stockProjection` **se borran** (código muerto tras
el cambio; `knip` en `check` lo exigiría igual); `lib/finance.ts` gana
`fetchProductionPossible()` (RPC, revisa `error`/`ok`, `degraded`);
`StockSection` muestra el neto alcanzable, «si solo…» ya no sale, enlaza a
Inventario → Producción posible y mantiene la cobertura con los mismos
denominadores de hoy (`monthlyBurn` restaurante y hogar; su arreglo de fechas
queda en «Pendiente de E5», §8). `tests/unit/finanzas-lib.test.ts:239-265`
(el 25) **se quita** citando D48 en el commit (regla «las pruebas no se
ajustan»: la suite SQL §1 la reemplaza, como dice `cobertura.md` del plan).
`docs/05` (fila «Proyección»), `docs/04:137` («Proyección: cuánto vale lo que
tengo» → remite a Producción posible), `docs/38`, manual `inventario.md` y
`finanzas.md` («captura pendiente»), `docs/09` D48, `docs/23` (trazar la RPC),
`docs/43` (CP nuevo).

**Riesgo:** bajo para el mínimo (todo nuevo, sin tocar lo existente); medio
para «plus» (Finanzas → Resumen y una prueba que se quita por decisión).

## 8. Pendiente de E5 (segunda pasada; sin inventar sus hallazgos)

Cuando lleguen `facturacion-sri.md`, `finanzas.md`, `gastos-inventario-carta.md`,
`activos.md`, `gerencia.md`, `marketing-ia.md`, `web-publica.md`,
`configuracion-datos.md`, `transversal-seguridad.md` y `cobertura.md`, se agrega
aquí una tabla maestra 2 con el mismo formato. Los temas del plan maestro que
dependen de esa revisión y por eso **no** están arriba:

- **`monthlyBurn` ignora `start_date`/`end_date` y los tres cargadores de
  Finanzas (`fetchStockProjection`, `fetchExpenseBreakdown`,
  `fetchPayrollEstimate`) sin `.error` ni `degraded`** (plan §7.2 y §8.1, ya
  verificado por el plan en `lib/finance-pure.ts:18-28` y `lib/finance.ts`).
  A8 «plus» retira `fetchStockProjection`; `monthlyBurn` y los otros dos se
  planifican con `finanzas.md` (misma rama, `finance-pure.test.ts` con un gasto
  con `end_date` pasada y uno con `start_date` futura).
- **«Agotado» en la web pública** (F-244 parte web; `20261029340000`,
  reservada como `20261029090000`; plan §8.2): función para `anon` sí/no por plato, insignia en `StepMenu`/`DishSheet`,
  e2e; `anon` pasa de 19 a 20 funciones (`docs/00` S12). Espera `web-publica.md`
  (W9) y es E6b.
- **Código muerto y limpieza** (plan §10 E8a): `lib/demo/*` salvo `recipes`,
  `locations`, `rng`; `supabase/borradores/`; exports solo de pruebas;
  `InvoiceDownload` → `invoiceFileUrl` propio; tres `CsvButton` → uno (lo
  necesita también A9: si E8a lo hace primero, A9 lo usa; si no, A9 crea el
  suyo y la unificación queda en E8a). Espera `limpieza.md` y la salida de
  `npx knip --production`.
- **Seguridad transversal** (plan §11 E9): puerta automática de RLS en
  `verificar-privilegios.mjs` (y la de «ninguna tabla da escritura a `anon`»
  que pide F-276, con lista de excepciones vacía: si E11 encuentra una tabla
  legítima, se agrega con su porqué), escáner de secretos ampliado, guardia de
  `servir-build`, `font-src` de la CSP (W10), `verify_jwt = false` en 12 Edge
  Functions (solo lectura por `git show HEAD:`). Espera
  `transversal-seguridad.md`; la puerta de RLS es la primera de la reserva (§4).
- Lo demás de E5 (SRI, carta, gastos, activos, gerencia, marketing,
  configuración, automatizaciones) entra con sus filas F-302… cuando existan.

## 9. Decisiones técnicas que este plan toma (el orquestador las numera en `docs/09` y las cita en cada commit)

| Id propuesto | Decisión | Por qué | Qué cambia de prueba | Cómo se revierte |
| --- | --- | --- | --- | --- |
| **D48** (reservado) | «Producción posible» no suma máximos: cifra alcanzable con la mezcla de ventas de las últimas 8 semanas (reparto igual si no hay ventas), en Inventario; Finanzas conserva la cobertura y enlaza | La suma de máximos cuenta varias veces los insumos compartidos (prueba actual: 25 cuando lo posible es menos) | `finanzas-lib.test.ts:239-265` se quita (solo en la parte «plus»); la suite SQL §1 la reemplaza | revertir el commit de A8 |
| **D50** (reservado) | Cabecera de Órdenes: «Ventas de hoy» = `daily_points` (fecha de venta, sin el 10 %); «Cobrado hoy» = lo cobrado hoy por `paid_at` + anticipos verificados hoy, **con** el 10 %; día calendario de Quito; misma visibilidad que la lista | Hoy la cifra no coincide con Inicio ni Finanzas (933,50 frente a 134,35 el 28-oct) | ninguna existente; invariante nueva en `verificar-finanzas.sql` §13 | revertir A3 |
| **D51** (nuevo) | Por la API a un pedido solo se le cambia `status` (permiso por columna); `anon` no lee ni escribe `orders`; `order_events` sin escritura por la API; una reserva no nace en un estado de cocina por la API | F-264/F-265/F-276; ninguna pantalla cambia otra columna; las 32 funciones que escriben son definer | Los fixtures que retrocedían fechas con la sesión del dueño pasan a `service_role` (`verificar-esquema.mjs` ×8 + 1; e2e ×9 en 4 specs); dos aserciones SQL (`auditoria-dinero:232`, `reautenticacion-pedidos:571`) esperan `insufficient_privilege`; quizá la aserción `cambio_de_pago` (§8596-8622, por verificar) | `grant update on orders to authenticated` en una migración nueva (no destructivo) |
| **D52** (nuevo, E6b) | La base exige el orden de la cocina de la tarjeta (`nextKitchen`) | F-263; decisión E de `preguntas.md` | 77 cambios de estado en 13 suites y fixtures de `verificar-esquema.mjs` por clasificar | — (no se construye hoy) |
| **D53** (nuevo) | Una reserva (o cuenta) que llega a la cocina sin haber descontado descuenta con las recetas de ese día, aunque la receta se haya cargado después de reservar | F-255; es lo que `docs/03` 4.4 prometía | ninguna (verificado) | revertir A4 (v5 de `order_status_guard`) |
| **D54** (nuevo) | El rol general se descarga en CSV (`;`, coma decimal, BOM, 52 columnas) **con motivo y bitácora**; se permite en borrador/revisada con el estado en el nombre; bloqueado si `stale`; el gasto del mes de los décimos sale de una sola función que también usa el asiento | N8 y F-298; recomendaciones 1–3 de `excel-del-contador.md` §13; C2 | ninguna existente | revertir A9 |
| **S17** (regla `docs/00`, nueva) | Todo CSV del panel neutraliza las celdas de texto que empiezan con `= + @`, tabulador, CR o `-` no numérico (prefijo `'`) | F-288; una fuente externa (el nombre del perfil web) llega a un CSV | ninguna existente | quitar `csvSafeText` |

Todas se escriben en `docs/09` con el formato de D44–D47 (contexto, decisión,
consecuencias, cómo se revierte) y quedan en el PDF de decisiones.

## 10. Cómo se verifica cada arreglo antes de fusionar

**Puerta:** la base del dueño ya está «restaurada y contada (B)» (E2, 02:16;
`pesado.lock`). Ningún `verify:schema`, suite completa ni e2e completa sobre
ella (F-106). Lo que sí, por arreglo y en este orden:

1. **Lectura cruzada antes de escribir:** el ejecutor abre `npm run
   sql:vigente -- <función>` de cada función que copia y resuelve los «por
   verificar» de su sección (A2: estado que manda el panel para una reserva y
   el evento `metodo` de `confirm_payment`; A3: nada; A8: la expresión de
   F-209; §4: `migration up --help`).
2. **Ensayo con rollback sobre la base del dueño** (solo el orquestador, carril
   único): `node ../herramientas-claude/sonda-rollback.mjs <archivo.sql>` con
   un archivo que concatena el cuerpo de la migración y las comprobaciones de
   la suite nueva (o, con el `psql` del contenedor, `begin; \i
   supabase/migrations/<v>.sql; \i scripts/sql/<suite nueva>.sql; rollback;`
   — las suites tienen sus propios `begin/rollback`: para el ensayo se usa la
   versión «plana» sin ellos o la sonda equivalente). Para A2 el ensayo
   reproduce además las sondas `ordenes-estados-concurrencia-2` y
   `ordenes-permisos-datos-1/-2` esperando ahora `42501`; para A4, la sonda
   `ordenes-dinero-stock-3` con las 5 cuentas; para A9, la sonda `nomina-3`
   (Contabilidad encendida dentro de la transacción) y el asiento igual al de
   hoy; para A3, `orders_kpis()` frente a `daily_points(hoy,hoy)` con los datos
   del dueño (la sonda `ordenes-dinero-stock-4` ya tiene las cifras del
   28-oct: 134,35 de ventas y 933,50 de cobros con 240,50 de anticipos).
   Resultado anotado en `sondas/arreglos-<id>.sql` y en la bitácora.
3. **Aplicar de verdad** (`aplicar-lote.mjs … --confirmar` o `migration up
   --local [--include-all]`, tras `git commit`, árbol limpio) y **registrar**
   la versión; respaldo antes solo si la migración cambia datos (ninguna de
   estas lo hace: son grants, triggers y funciones). `types:gen` donde la
   tabla del §4 lo marca; commit de `database.types.ts`.
4. **`npm run check`** (tsc, ESLint ≤ 5 avisos, Prettier, unitarias con
   cobertura, secretos, i18n, knip) en la rama; fusión `--no-ff`.
5. **Pruebas sueltas baratas contra la app servida** (opcional, si hay tiempo y
   la app local está servida con el build del ciclo): `node
   ../herramientas-claude/e2e-dev.mjs tests/e2e/ordenes.spec.ts` para A2/A3,
   `rrhh.spec.ts` para A9, `inventario.spec.ts` para A8. Las specs que A2
   cambió (fixtures con `service_role`) se corren así al menos una vez antes
   de las 03:00; una spec tarda minutos, no la media hora de la suite.
6. **Lo que queda para E11 (03:30):** la suite SQL completa sobre base nueva
   (las 93 + 3 nuevas: `verificar-columnas-protegidas`, `verificar-rol-general`,
   `verificar-produccion-posible`), `verify:schema` con los fixtures cambiados,
   `verify:privileges` (A2 cambia privilegios de dos tablas; A3, A8, A9 agregan
   funciones a la lista blanca), las 370+ e2e y las cuatro medidas de JS. Un
   fallo en `sql`, `esquema`, `privilegios`, `tipos`, `limites` o `build` se
   repite con `--solo <paso>` (< 2 min) sobre la base nueva antes de
   restaurar; un fallo de e2e se reproduce con `e2e-dev.mjs` sobre la spec. Lo
   que no se logre arreglar antes de restaurar queda en `docs/41` con su fila
   y se revierte el commit si bloquea el `validado/2026-10-30-ci-local`.

## Anexo A · Lo verificado para este plan (29-oct, 03:30–04:10; solo lectura)

- **Órdenes / A2:** `lib/services/order-admin.ts:17-30`; grep de
  `.from("orders")` + `.update(` en `lib/`, `components/`, `app/` (solo ese);
  `orders_staff_guard` (`20261016070000:921-951`), `orders_action_guard`
  (`20261028017000:57-156`), `orders_stock_guard` (`20261016046000:386-404`),
  `orders_amounts_guard` (`20261027480000:13-33`), `orders_cash_session`
  (`20261012180000:126-159`), `order_status_guard` (`20261027110000:196-333`);
  policies `20261024035000:442-475` y `20261012150100:333-346`; `revoke delete
  on public.orders` (`20261016049000:104`); `log_order_event` definer y
  `trg_log_order_event` (`20261013010000:60-72`); 61 `insert into
  public.order_events` en migraciones; Realtime
  (`components/RealtimeOrders.tsx:35-38`, `components/public/OrderNotifications.tsx:111-130`);
  `create_order` (`20261028021000:124`, :139-140, :792-794, :996-998, :1080),
  `create_reservation` (`20261028010000:220`, :858, :1127-1147),
  `buildAdminOrderPayload` (`lib/order-payload-pure.ts:203-235`),
  `use-reservation-submit.ts:22-61`; PATCH de `orders` en
  `scripts/verificar-esquema.mjs` (todas las líneas listadas en A2;
  `mintServiceRole` :327, :339, :8710, :12436, :15155; `MATRIX` :726-748;
  §8596-8622); e2e `ordenes.spec.ts` :44 (`adminApi`), :140-144, :224-226,
  :235-239, :315-319, :371-373, :444-448; `envios.spec.ts:173-181`;
  `marketing-sectores.spec.ts:122-124`; `cobro.spec.ts:123-140`; las 13 suites
  SQL con `set local role authenticated` y `update public.orders set` (lista
  por columna: `status` 77, `payment_status` 26, `payment_method` 7,
  `client_ref` 5, `receipt_deadline_at` 3, `total` 2, `reservation_at` 2,
  `online_payment` 2, `health_consent_at` 2, `created_at` 2, y uno de
  `subtotal`, `stock_restored_at`, `stock_consumed`, `state_changed_at`,
  `service_charge`, `reservation_account_id`, `not_picked_up_at`,
  `billing_type`); de ellas, bajo `authenticated` esperando éxito solo
  `verificar-auditoria-dinero.sql:232` y `verificar-reautenticacion-pedidos.sql:571`
  (las demás esperan `insufficient_privilege` o corren como `postgres`:
  `as_user` solo fija claims; `nobody()`/`reset role` devuelven a `postgres`).
- **A3:** `lib/admin-orders.ts:121-168`; `app/admin/(panel)/ordenes/page.tsx:70-163`;
  `lib/admin-orders-pure.ts:34, 148`; `daily_points` (`20261027600000:24-63`);
  `finance_cashflow` (`20261027590000:1351-1479`); `order_sale_at`
  (`20261016070000:34-35`, revocada a los tres roles);
  `order_visible_without_history` (`20261015080000:151-167`); `orders_day_start`
  (:128); `finance_guard` (`20261013190000:32`); `permission_branches`
  (`20261012150100:165`); `messages/es.json:7374-7375`, `en.json:7374-7375`;
  `tests/e2e/ordenes.spec.ts:86, 169-176`; `docs/05:28`; `docs/38 §4 (:114)`;
  manual `ordenes.md:9-10`.
- **A4:** `verificar-reserva-stock.sql` §1-§4 (notices :114, :137, :159, :191);
  `verificar-reservas.sql` §14a (:1536-1554), §14b, §14d (:1640-1656);
  `docs/03:1302-1324`; `docs/02:1652-1660`; `docs/04:181`.
- **A6:** `lib/marketing-pure.ts:214-223`; `lib/inventory-pure.ts:244-247`;
  `lib/accounting-reports-pure.ts:171-173`; `components/admin/marketing/CsvButton.tsx`;
  16 usuarios de `CsvButton`/`toCsv`; `tests/unit/marketing-pure.test.ts:106-115`;
  `tests/unit/contabilidad.test.ts:116`.
- **A7:** `move_reservation_item` (`20261027450000:1577`, 240 líneas, :155-178),
  `merge_reservation_accounts` (`20261027450000:1430`, :118-119);
  `scripts/ci-local.mjs:494-515, 769, 820-840`; `scripts/ci-local-pure.mjs:81`.
- **A9:** `payroll_slip_json` (`20261013060000:1679-1690`), `payroll_run_detail`
  (:1692-1743), `payroll_read_guard` (:1097-1107), `acct_payroll_target`
  (`20261013120000:921-1035`), `compliance_filing_export`
  (`20261013090000:1164…`), `log_audit` (`20261012120000:71`);
  `lib/payroll.ts:1-45`; `lib/payroll-pure.ts:55-95`;
  `components/admin/rrhh/PayrollRunActions.tsx` (215 líneas; :97-104);
  `components/admin/rrhh/filings/FilingFileBox.tsx:3-46`;
  `lib/services/compliance.ts:49-55`; `tests/e2e/rrhh.spec.ts:263-290`;
  `messages/es.json:5096, 5422`; `ledger_roles` (`20261013110000:95-130`) y
  el `v_missing` de `acct_generate_core`.
- **A8:** `lib/finance-totals-pure.ts:27-36, 107-154`; `lib/finance.ts:201-224`;
  `components/admin/finance/summary/OverviewSections.tsx:167-195`;
  `app/admin/(panel)/finanzas/page.tsx:39-71`;
  `tests/unit/finanzas-lib.test.ts:239-265`; `recipe_lines_for`
  (`20261027240000:79-100`); `inventory_valuation` (`20261027120000:237-257`);
  `inventory_coverage_rows` (`20261027240000:1394-1462`); `order_items_sold`
  (`20261016080000:19-23`); `sri_tax_rate` (`20261012190000:281`);
  `menu_items.archived_at` (`20261016100000:21`), `tax_category`;
  `order_items.variant_key`, `line_kind`; `lib/section-tabs-pure.ts`,
  `components/admin/GastosNav.tsx`; `app/admin/(panel)/inventario/{layout,page}.tsx`;
  `tests/e2e/inventario.spec.ts:33, 82`; `tests/e2e/rendimiento.spec.ts:14-22`;
  `messages/es.json:3384-3400`.
- **Restos de API:** `scripts/funciones-publicas.json:172-174` (`request_ip_headers`),
  :1904-1906 (`compliance_obligation_detail`), :2884-2886 (`revert_payment`);
  `verificar-esquema.mjs:1442, 2833, 4893-4937, 8001, 8412`;
  `verificar-reautenticacion-pedidos.sql:29, 392, 426-429`; grep sin usos en
  `lib/`, `components/`, `app/`.
- **Estado:** `supabase/migrations` solo tiene `20261029100000` del 29-oct; los
  prefijos `010000`–`090000` están libres; `docs/09` termina en D47;
  `docs/41` termina en F-301 y su prueba exige una fila de pendientes por
  cada abierta; `tests/unit/funciones-publicas.test.ts` exige lista =
  migraciones = matriz.

**Queda «por verificar» (el ejecutor lo resuelve antes de escribir):** el
`status` que manda el panel para una reserva (`lib/guided-reservation-pure.ts`);
si `confirm_payment` deja el evento `metodo` al cobrar con otra forma de pago;
la bandera `--include-all` de `supabase migration up` en la CLI 2.x; los 5
avisos reales de ESLint; la expresión exacta del precio sin IVA en
`finance_budget_report`; si alguna función **sin** `prosecdef` escribe en
`order_events` (consulta de lectura en A2).

## 11. Segunda pasada: los hallazgos de E5 (29-oct, 04:50)

> Lo escribió Fable 5.1 a partir de `docs/41` F-302…F-364 y de los informes
> `facturacion-finanzas.md`, `inventario-gerencia.md`, `web-marketing-config.md`,
> `transversal.md` y `cobertura.md`, con el SQL vigente (`npm run sql:vigente`),
> el código y **una sola consulta de solo lectura al catálogo** de la base local
> (privilegios de `anon`, `pg_default_acl`, RLS; 04:30). Las secciones 0–10 no
> se reescriben: lo que cambia de ellas está en §11.1. Lo que no se pudo
> comprobar dice **por verificar** con su comando. Las citas archivo:línea de
> todo esto están en el Anexo B (§11.6).

### 11.0 Resumen para Mateo (media página)

La revisión del resto de los módulos encontró **seis fallas graves** y varias
medianas. Esta noche entran las seis graves, en cinco arreglos y en este
orden de gravedad:

1. **Tu Configuración solo se cambia por las puertas de la base (B1).** Hoy tu
   sesión (o una robada) podía escribir la tabla de ajustes y la de la cuenta
   bancaria «por detrás», sin validación, sin tu contraseña y código y sin
   motivo (F-333, F-335). También se cierra que el público conserve permisos
   de escritura «de tabla» en siete tablas más (hoy la RLS los frena, F-350) y
   la base deja de darlos a toda tabla nueva. La prueba de privilegios aprende
   a vigilar las tres cosas.
2. **Apagar la exigencia del código de tu app y cambiar la cuenta bancaria
   piden contraseña, código y motivo (B2)**, como ya lo piden los plazos de
   conservación (F-334, F-335). La bitácora guarda el antes y el después de la
   cuenta, sin el número completo.
3. **La bitácora ya no le muestra a Contabilidad un gasto de tu hogar (B3,
   F-315):** decide qué es «hogar» mirando el gasto, no lo que cada función se
   acordó de anotar; y los cambios de rubro aparecen en el área de finanzas.
4. **Anular una compra deshace también su efecto en el costo promedio (B4,
   F-316):** 10 kg a 1,00 más una compra mal escrita de 10 kg a 30,00 daban un
   promedio de 15,50 que se quedaba para siempre al anularla; ahora vuelve a
   1,00.
5. **Un plato nuevo nace oculto y se muestra solo cuando sus alérgenos quedaron
   guardados (B5, F-319).** Si falla la segunda llamada, el plato queda oculto
   y el editor sigue con él para reintentar; nunca sale a la venta sin sus
   alérgenos.

**Lo que no cabe esta noche:** la pestaña **«Producción posible» (A8, tu
pedido 5a) pasa a la primera rama después de la corrida de la madrugada**: las
seis graves ocupan sus cuatro horas. Su diseño (§7) queda listo. El **rol
general CSV (A9)** sí entra, al final de la noche. El arreglo de «Fijos
mensuales» que cuenta gastos terminados (F-302) entra solo si sobra tiempo.

**Qué espera tu respuesta (nada frena el trabajo):** las preguntas 31–50 de
§11.4 (fecha y unidad de una compra, ajustes con motivo, baja de un activo en
mes cerrado, Inicio frente a Resumen, IVA y nómina en la utilidad, copia del
RIDE, producción del SRI, fecha en Marketing, datos de prueba en tu base…).
Las dos reglas nuevas de seguridad (B2) se hacen según la recomendación de los
informes; si no estás de acuerdo, se revierten (D56).

### 11.1 El reloj y lo que cambia de la primera pasada

- Son las **04:50**. La primera pasada ya suma **≈ 17,5 h desde las 05:00**
  (A1–A9 y A8, con orquestación) y el congelamiento sigue a las **03:00 del
  30-oct**. E5 agrega **≈ 8,0 h** de arreglos graves (B1–B5 con su
  orquestación). No caben las dos cosas: hay que sacar ≈ 5 h.
- **Qué cae y por qué (§1c del plan maestro: E6a nunca se sacrifica; de lo
  demás cae primero lo que no es una falla):** A8 «Producción posible» (4,0 h,
  pedido, no una falla) pasa a **E6b** (primera rama después de E11); su
  diseño (§7) sigue vigente y gana lo que dice F-307 (abajo). B6 (F-302,
  Media, 1,0 h) y B8 (F-353, Media, 0,75 h) quedan de **reserva**. La reserva
  vieja del §4 paso 9 cambia: la puerta de RLS de E9 ya va **dentro de B1**;
  F-293 (0,75 h) y F-258 (1,5 h) solo si sobra después de B6.
- **Por gravedad, las B van antes que A9** (Alta de permisos, dinero y datos
  personales frente a F-298 Baja + pedido): A9 empieza a las 23:30 y termina
  ≈ 02:15. Si el orquestador prefiere cumplir el §0 («tus dos pedidos») y
  adelanta A9 a las 20:00, lo que cae es **B5** (la única B sin migración: se
  puede fusionar después de E11 con `check` y la spec del menú en el ciclo
  siguiente). Lo dejo decidido como está en §11.3; la alternativa es esa.
- **Numeración de migraciones (cambia la nota del §4):** las B van desde
  `20261029170000` en el orden en que se aplican (B1 `170000`, B2 `180000`,
  B3 `190000`, B4 `200000`); como A9 se aplica **después** de ellas, su
  migración pasa de `150000` a **`20261029210000`** (y A8, cuando se haga,
  `220000`). Si el orquestador prefiere conservar `150000`, A9 se aplica con
  `aplicar-lote.mjs --desde --hasta --confirmar` y se registra a mano (§4,
  «trampa de orden»); la base nueva de E11 las corre por versión y el orden
  resultante es el mismo que el de aplicación solo con la renumeración.
- **F-307 frente a A8:** el diseño de §7 ya cumple lo que pide la fila
  (`recipe_lines_for`, platos activos y no archivados, precio sin IVA, una
  sola cifra para todos: la RPC es `security definer`, así que el dueño y el
  personal con `finance.view` ven lo mismo). Lo que falta se suma a la parte
  «plus» de A8 cuando se haga: en `StockSection` la cobertura se calcula
  contra **fijos del restaurante + nómina** (`fetchPayrollEstimate` ya está
  en la página) y la línea «Gasto mensual hogar» se muestra **solo al dueño**
  (hoy al personal le sale 0; sonda A2 de `facturacion-finanzas`). F-322
  (`inventory_coverage_rows` con el mínimo efectivo y sin archivados) queda
  atada a D48 en E6b.
- **F-354 frente a E8a:** borrar `lib/demo/*` y los validadores viejos baja la
  cobertura de `lib/` bajo el umbral (65,63 → 64,18 % en sentencias); la rama
  de limpieza de E8a nace **con las unitarias de lo puro vivo primero**
  (`finance-losses-pure`, `payroll-pure`, `rrhh-pure`, `annual-pure`,
  `accounting-auto-pure`) y el umbral no se toca (regla «las pruebas no se
  ajustan»). No es de esta noche.
- **F-350 frente a A2:** B1 cuenta con que A2 ya revocó `orders` y
  `order_events` a `anon` (§3 A2, puntos 1 y 3); B1 revoca las otras siete y
  los privilegios por omisión. La puerta nueva de `verify:privileges` (lista
  de excepciones vacía) **falla si B1 se fusiona antes que A2**: el orden de
  §11.3 lo cuida.
- **F-363 (comentarios SQL viejos «Solo admin»):** los `comment on function`
  de `end_expense` y `void_purchase` se corrigen en las migraciones de B3 y
  B4 (es donde se vuelven a crear); el de `void_expense` también en B3 (una
  línea). El resto de F-363 (docs/00, README, CHANGELOG, docs/README, docs/23…)
  es E8a. F-364 (el correo del admin en `README.md`) se quita en el commit de
  documentación de B1: una línea.
- **Lo que E5 confirma de la primera pasada sin cambiarla:** A3 (F-260) sigue
  igual; F-310 («Pendiente» del Inicio) usa la misma regla que D50 cuando se
  haga (E6b). A6 (F-288) sigue igual; el rol general nace con él. A7 igual.

**Tabla maestra 2** (mismo formato que §2; horas del ejecutor sin orquestación):

| Id | Cierra | Etapa | Orden | Horas | Riesgo (qué se puede romper → qué lo cuida) |
| --- | --- | --- | ---: | ---: | --- |
| B1 | **F-333** (camino directo), **F-335** (camino directo), F-350 (y amplía F-276), hueco «puerta de RLS» y «anon sin escritura» de E9 (plan §11.1); F-364 (una línea) | E6a | 7 | 1,5 | Ninguna pantalla escribe esas tablas directo (grep); las e2e ya limpian con `service_role`; **dos fixtures** de `verificar-esquema.mjs` (3843 y 13763) borran con la sesión del dueño → pasan a `mintServiceRole()` citando D55. Tres puertas nuevas en `verify:privileges`: si E11 encuentra una tabla legítima con escritura de `anon`, se agrega a la lista con su porqué |
| B2 | **F-334**, **F-335** (RPC) | E6a | 8 | 2,25 | `mfa.spec.ts` apaga la exigencia por la pantalla y por la API con una app recién registrada (< 24 h): con la regla nueva recibiría `reauth_required` y **dejaría la exigencia encendida para el resto de la suite** → el paso 4 y la limpieza pasan a `service_role` (D56) y la spec se corre sola con `e2e-dev.mjs` antes de fusionar. `verificar-esquema.mjs` 7f: cuatro apagados (4933, 8150, 8161, 15369) pasan a `service_role`; se agrega la aserción positiva. `update_payment_settings` conserva su firma (`p jsonb`): sin `types:gen` |
| B3 | **F-315** (las dos partes) y los comentarios SQL de F-363 | E6a | 9 | 1,25 | `audit_log_list` v2 (85 líneas, 1 versión) decide «hogar» por el registro; `verificar-bitacora-por-area.sql` siembra filas a mano (no cambia) y gana §6 con las funciones reales. `lib/audit-actions-pure.ts` gana `expenses.category_changed` con su texto (lo exige `bitacora.test.ts`) |
| B4 | **F-316** y el comentario SQL de `void_purchase` | E6a | 10 | 1,0 | `inventory_apply` v3 (60 líneas, 2 versiones) cambia **solo** la rama «salida de tipo `compra` con costo» (la que únicamente usa `void_purchase`); `create_order`, mermas, ajustes, cortesías y devoluciones siguen por las ramas de hoy. `verificar-anular.sql` §4 gana la aserción del promedio (hoy no la tiene) |
| B5 | **F-319** (y la nota B8 de F-363) | E6a | 11 | 0,75 | Solo TypeScript (`lib/services/menu.ts`, `use-menu-item-editor.ts`): el plato nace oculto y se muestra al final; las 7 specs que crean platos por el formulario terminan en el mismo estado. Sin migración: si el reloj aprieta, es la que se posterga (ver §11.3) |
| A9 | (§6, sin cambios; migración renumerada `210000`) | E7a | 12 | 2,5 | §6 |
| B6 | F-302 y F-328 (b) | reserva | 13 | 1,0 | `monthlyBurn(list, todayKey)` cambia de firma: 2 llamadas de `finance-pure.test.ts` agregan la fecha citando D57; `runningExpenses` usa la misma regla |
| B8 | F-353 | reserva | 14 | 0,75 | El escáner corre sobre **todo** el repositorio en `check`: cada patrón nuevo se prueba con `npm run scan:secrets` y se afina (nunca lista blanca); las RUC quedan para E6b |
| B9 | F-352 | fuera del congelamiento (`herramientas-claude/`, sin versionar) | — | 0,5 | No pasa por E11; se hace después de la corrida |
| — | A8 (pedido 5a, D48) y **F-307** | **E6b** (primera rama tras E11) | — | 4,0 | §7 más lo de §11.1 |
| — | F-303, F-304, F-305, F-306, F-308, F-309, F-310 | E6b / decisión | — | §11.4 | Finanzas e Inicio (preguntas 39–42) |
| — | F-311, F-312, F-313, F-314 | E6b / decisión | — | §11.4 | Facturación (preguntas 43–44) |
| — | F-317, F-318, F-320, F-321, F-322, F-323, F-324, F-325, F-326, F-327, F-328 (a), F-329, F-330, F-331, F-332 | E6b / decisión | — | §11.4 | Gastos, Inventario, Carta, Activos, Gerencia (preguntas 32–38) |
| — | F-336, F-337, F-338, F-339, F-340, F-341, F-342, F-343, F-344, F-345, F-346, F-347, F-348, F-349, F-351 | E6b / decisión | — | §11.4 | Web, Marketing, Configuración (preguntas 45–49) |
| — | F-354, F-355, F-356, F-357, F-358, F-359, F-360, F-361, F-362, F-363 (resto) | E8a / E8b / E9 resto | — | §11.4 | Limpieza, documentación, deuda |

### 11.2 Diseño de cada arreglo nuevo (verificado contra el código)

Rigen las reglas comunes de §3 (migración idempotente y no destructiva,
`revoke … from public, anon, authenticated` + `grant` exacto, `docs/02` en el
mismo commit, lista blanca = migraciones = matriz, textos en `es` y `en`, las
pruebas no se ajustan salvo por decisión citada). **Ninguna B crea una función
nueva ni cambia una firma**: no hay `types:gen` ni filas nuevas en
`funciones-publicas.json` ni en `MATRIX`.

#### B1 · Configuración solo por RPC y `anon` sin escritura de tabla (1,5 h; `fix/configuracion-solo-por-rpc`; migración `20261029170000_configuracion_solo_por_rpc.sql`)

**Cierra** F-333 (Alta, el camino directo), la parte directa de F-335 (Alta),
F-350 (Baja en `docs/41`; amplía F-276) y el hueco de E9 «puerta de RLS /
ninguna tabla da escritura a anon» (plan §11.1, §8 de este plan). **Decisión**
D55 (§11.5).

**Lo verificado que manda el diseño:**

- `app_settings` y `payment_settings` tienen una policy `for all to
  authenticated using (is_admin()) with check (is_admin())`
  (`app_settings_admin_all`, `20261008190000:26-29`; `payment_settings_admin_all`,
  `:143-146`) y `authenticated` conserva `INSERT, UPDATE, DELETE, SELECT` en las
  dos (catálogo local, 04:30). `module_switches` es el modelo contrario y ya
  probado: `revoke insert, update, delete … from authenticated` + policy solo
  `select` (`20261011040000:34-37`, `20261027140000:86-89`).
- Las escrituras legítimas son todas `SECURITY DEFINER`: `set_app_setting`
  (`20261027070000:50`), `update_payment_settings` (`20261010190000:444`),
  `update_payment_options`, y las Edge Functions con `service_role`. El panel
  solo **lee** las dos tablas (`lib/settings.ts:35, 112`, `lib/dispatch.ts:24`,
  `lib/personal-data.ts:33`); ningún `.from("app_settings"|"payment_settings")`
  con `insert/update/delete` en `lib/`, `components/`, `app/` (grep).
- Pruebas que escriben directo: en e2e **todas** con `service_role`
  (`tests/e2e/helpers.ts:215-229` `deleteTestRows`; `contenido-semana.spec.ts:118-128`;
  `configuracion-ia.spec.ts:22-37`; `avisos.spec.ts:32`;
  `traducir-en-servidor.spec.ts:107-112`; `tarjeta-en-linea.spec.ts:125`). En
  las 24 suites SQL que escriben `app_settings`/`payment_settings` (77
  sentencias) **ninguna corre bajo `set local role authenticated`** (recorrido
  del rol sentencia por sentencia; la única bajo `authenticated`,
  `verificar-reautenticacion-ajustes.sql:280` §5, ya espera el fallo). En
  `scripts/verificar-esquema.mjs` **dos** fixtures borran con `admin.token`:
  **3843** (`DELETE payment_settings?id=eq.1`) y **13763-13765** (`DELETE
  app_settings?key=eq.translation_engine`); la gemela de 12712 ya usa
  `mintServiceRole()`. El PATCH del cliente de 14833-14848 sigue cumpliendo
  (`status >= 400` o 0 filas).
- `anon` conserva escritura de tabla en `expenses` (INSERT), `inventory_items`
  (INSERT, UPDATE), `menu_categories`, `receipt_cleanup_queue`, `recipes`
  (INSERT, UPDATE, DELETE), `menu_items` (INSERT, UPDATE), `profiles` (UPDATE,
  DELETE), más `orders` y `order_events` (A2). Causa: `pg_default_acl` para
  `postgres` en `public` da `anon=arwd` a toda tabla nueva (la fila de
  `supabase_admin`, `anon=arwdDxtm`, no es alcanzable desde `postgres` y solo
  rige las tablas que crea la plataforma). RLS: 152 de 152 tablas. Precedente
  del `alter default privileges`: `20261027200000_sin_truncate_para_la_api.sql:39`.
- `scripts/verificar-privilegios.mjs` compara EXECUTE con la lista blanca,
  escritura en vistas y TRUNCATE/REFERENCES/TRIGGER/MAINTAIN (consultas
  `QUERY`, `VIEWS_QUERY`, `RELATIONS_QUERY`, líneas 43-90; `readCatalog`
  97-120). No mira INSERT/UPDATE/DELETE de tabla para `anon`, ni
  `relrowsecurity`, ni `pg_default_acl`.

**Qué cambia (SQL, en la migración):**

1. `revoke insert, update, delete on public.app_settings from authenticated;`
   `drop policy if exists app_settings_admin_all …; create policy
   app_settings_admin_select … for select to authenticated using ((select
   public.is_admin()));` Igual para `payment_settings`
   (`payment_settings_admin_select`). Los disparadores de las dos tablas
   (`20261012120000:216-222` y `20261025010000:694` en `app_settings`;
   `trg_audit_payment_settings`, `20261015050000:92-96`) siguen: ahora solo
   se disparan desde las RPC definer.
2. `revoke insert, update, delete on public.expenses, public.inventory_items,
   public.menu_categories, public.menu_items, public.profiles,
   public.receipt_cleanup_queue, public.recipes from anon;` (`orders` y
   `order_events` los hizo A2). El UPDATE del cliente a su propio perfil es de
   `authenticated` (policy + `guard_profile`), no de `anon`: no cambia.
3. `alter default privileges for role postgres in schema public revoke insert,
   update, delete on tables from anon;` (misma forma que el precedente de
   TRUNCATE). SELECT por omisión se queda: lo gobierna la RLS de cada tabla.
4. Comentarios en las dos tablas: «se escribe solo por `set_app_setting` /
   `update_payment_settings` y `update_payment_options`».

**Qué cambia (pruebas), citando D55:**

- `scripts/verificar-privilegios.mjs`: tres consultas y tres puertas nuevas,
  con el mismo `readCatalog` y el mismo formato de salida: **(a)** tablas de
  `public` (`relkind in ('r','p')`, sin dependencia de extensión) donde
  `has_table_privilege('anon', c.oid, 'INSERT, UPDATE, DELETE')` → falla salvo
  las de `ANON_WRITE_ALLOWED` (constante vacía; si E11 encuentra una legítima
  se agrega con su porqué, como ya decía §8); **(b)** tablas sin
  `relrowsecurity` → falla (la puerta de RLS de E9); **(c)**
  `pg_default_acl` con `defaclrole = 'postgres'`, `defaclnamespace =
  'public'`, `defaclobjtype = 'r'` cuyo `defaclacl::text` contenga
  `anon=…[awd]` → falla. Las tres se documentan en la cabecera del script.
- `scripts/verificar-esquema.mjs`: 3843 y 13763-13765 pasan a
  `token: mintServiceRole()`. Dos aserciones nuevas junto a 14833: el dueño
  (`admin.token`) hace `PATCH app_settings?key=eq.privacy_version` y `DELETE
  payment_settings?id=eq.1` → `status >= 400` (42501) y el valor sigue intacto;
  y `set_app_setting` sigue guardando (`ok: true`) un ajuste no sensible.
- `scripts/sql/verificar-reautenticacion-ajustes.sql` §6 nuevo (reusa
  `pg_temp.owner_session/strong/weak`): bajo `set local role authenticated`
  con los claims del dueño en aal2, `insert`, `update` y `delete` sobre
  `app_settings` y `payment_settings` → `insufficient_privilege`; con `reset
  role`, `set_app_setting('abandoned_new_days', '3')` → `ok`.
- Sobre la base del dueño, el ensayo con rollback (§10) repite las sondas
  `modulos-web-marketing-config-1.sql` y `modulos-transversal-1.sql`
  esperando ahora `42501`.

**Docs en el mismo commit:** `docs/02` (líneas 207-209: «solo por
`set_app_setting`»; matriz de la línea 290: `app_settings`, `payment_settings`
→ «leer; escribir solo por RPC»; nota de `anon` sin escritura de tabla y de
los privilegios por omisión), `docs/00` (S2: «la puerta (b) de
`verify:privileges` falla si una tabla nace sin RLS»; S12: «y ninguna tabla de
`public` da INSERT/UPDATE/DELETE a `anon`; los privilegios por omisión del
esquema tampoco»; S15: nota «las tablas de configuración no se escriben por la
API»), `docs/08` (paso `privilegios`: tres puertas), `docs/30` (una línea en
S15), `docs/09` D55, `docs/41` F-333 (parte directa), F-335 (parte directa),
F-350, F-276 (ampliada), F-364 (`README.md`: el correo del admin → «la cuenta
del dueño, fuera del repositorio»).

**Riesgo:** bajo-medio. Lo que se rompería es una prueba, no la app (las
pantallas ya van por RPC). Lo cuidan: el ensayo con rollback, `npm run check`,
`verify:privileges` con `--solo privilegios` (< 1 min) y E11. Si la puerta (a)
encontrara una tabla distinta de las nueve en la base nueva, se agrega a la
lista con su porqué o se revoca en una migración de reserva (`230000`).

#### B2 · Apagar la exigencia del código y cambiar la cuenta bancaria piden la reautenticación fuerte (2,25 h; `fix/reautenticacion-mfa-y-cuenta`; migración `20261029180000_reauth_mfa_y_cuenta_bancaria.sql`)

**Cierra** F-334 (Alta) y la parte de la RPC de F-335 (Alta). **Decisión**
D56. Es la recomendación de los dos informes («recomiendo sí para los tres»);
el dueño la confirma o la revierte (pregunta 31).

**Lo verificado:**

- `setting_needs_strong_auth(p_key, p_old, p_new)` (`20261027070000:24-40`,
  `sql immutable`, interna) solo cubre los tres plazos de conservación y
  subir los cinco topes de la IA. `set_app_setting` (`:50-98`) hace, en este
  orden: `is_admin` → clave válida → `validate_app_setting` → `select … for
  update` del valor viejo → `v_strong` → si fuerte, exige motivo **y**
  `recent_strong_auth()` (si no, `reauth_required()`) → upsert → bitácora
  `config.sensitive_setting_changed` con antes, después y motivo.
  `validate_app_setting` ya exige booleano para `admin_mfa_required` y
  `staff_mfa_required` (líneas 49-51 y 104-106 del vigente): el valor «texto»
  solo entraba por el camino directo, que B1 cierra.
- `is_admin()` (`20261010210000:63-75`) exige aal2 **solo** cuando el valor es
  exactamente `'true'::jsonb`. `recent_strong_auth()`
  (`20261015100000:221`): aal2, `amr` con contraseña y código de hace ≤ 300 s,
  sesión en `auth.sessions` subida a aal2 por un factor registrado hace ≥ 24 h.
  `reauth_required()` (`:304`).
- `update_payment_settings(p jsonb)` (`20261010190000:444-497`): `is_admin` →
  validaciones (banco, tipo, titular ≤ 80/40/120; cuenta `^[0-9]{6,20}$`;
  cédula/RUC con `is_valid_billing_id`; correo) → upsert de la fila 1 → `{ok}`.
  Sin motivo, sin reautenticación; el disparador `audit_payment_settings`
  (`20261015050000:67-96`) anota `config.payment_updated` con `detail {}`.
- UI: `components/admin/config/MfaEnrollCard.tsx:150-158` (282 líneas; el
  interruptor llama `setAppSetting("admin_mfa_required", next)` y muestra
  `failureMessage`); `PaymentSettingsForm.tsx:61-64` (120 líneas;
  `updatePaymentSettings(v)`). El patrón ya existe: `use-strong-settings.tsx`
  (`save(entries)` → `needsStrongAuth(res.result)` → `StrongAuthDialog` →
  `saveAppSettingsStrong`), `updateBusinessProfileStrong`
  (`lib/services/settings.ts:80-89`: `strongRpc(client, fn, { p: { ...p, reason } })`).
- Pruebas que apagan la exigencia **sin** reautenticación fuerte y hoy pasan:
  `scripts/verificar-esquema.mjs` 7f (`:4829-4940`): `mint("aal2")` (:4857) es
  un JWT con `amr` solo `totp` y sin fila en `auth.sessions`, así que
  `recent_strong_auth()` es falso **siempre** (lo documenta `:262-274`); el
  apagado de `:4931-4934` y el `finally` de `:15366-15372` responderían
  `reauth_required` y **la exigencia quedaría encendida para el resto de
  `verify:schema`** (la sesión real del admin es solo contraseña). Lo mismo con
  `staff_mfa_required` en `:8148-8151` y `:8160-8163`. El apagado con aal1 de
  `:4888-4892` espera `forbidden` y no cambia (`is_admin` va primero).
  `tests/e2e/mfa.spec.ts`: el paso 4 (`:141-144`) apaga por la pantalla con una
  app registrada minutos antes (< 24 h → `recent_strong_auth` falso) y espera
  el aviso «La exigencia de código quedó apagada»; `cleanupByApi`
  (`:31-80`, llamada en `afterAll` salvo `IS_OWNER_ADMIN`) apaga con
  `set_app_setting` y el token del dueño. Si cualquiera de los dos falla, **el
  admin de la CI queda con MFA exigida y el resto de la suite e2e cae**.
- `update_payment_settings` lo llaman con `admin.token` solo para **crear** la
  fila cuando no existe (`verificar-esquema.mjs:3749-3770` y `:12589-12600`;
  `tests/e2e/tarjeta-en-linea.spec.ts:72-80`) y con datos inválidos
  (`:4778-4792`, espera `invalid_input`). Ninguna suite SQL la llama (grep).
  Ninguna e2e edita la cuenta por la pantalla (`pestanas.spec`,
  `rutas-panel.spec` solo abren `/admin/configuracion/pagos`).

**Qué cambia (SQL):**

1. `setting_needs_strong_auth` v2: dos ramas más. `when p_key in
   ('admin_mfa_required', 'staff_mfa_required') then p_old = 'true'::jsonb and
   p_new is distinct from 'true'::jsonb` (**apagar** pide; encender y repetir
   `true` no). F-351 (`rate_limits_disabled_until`) **no** entra esta noche:
   `pauseLimits()` de `verificar-esquema.mjs:348-357` la usa con `admin.token`
   en toda la corrida y cambiarla pide revisar cada uso; queda en E6b con esa
   nota.
2. `update_payment_settings` v2 (misma firma `p jsonb`, se copia entera, 55
   líneas, 1 versión): tras las validaciones y antes del upsert, `select *
   into v_old from payment_settings where id = 1 for update`; si **existe** y
   cambia alguno de `bank`, `account_type`, `account_number`, `holder_name`,
   `holder_id` (comparados ya normalizados), entonces `v_reason :=
   btrim(p->>'reason')`; si `v_reason = ''` o `not recent_strong_auth()` →
   `reauth_required()`; si el motivo no mide 3–300 → `invalid_input` (el
   mismo texto de `set_app_setting`). Correo y `show_holder_id` no la piden.
   **La primera fila (no existe) no la pide** (D56; pregunta 31): así siguen
   pasando los tres fixtures que crean la cuenta cuando falta. Tras el upsert,
   si fue un cambio fuerte: `log_audit('config.payment_account_changed',
   'payment_settings', '1', {reason, from: {bank, account_type, holder_name,
   account_last4}, to: {…}})` — **sin** el número completo ni la cédula del
   titular. El disparador existente sigue dejando `config.payment_updated`.
3. Comentarios de las dos funciones con la regla nueva.

**Qué cambia (TS):**

- `lib/services/settings.ts`: `updatePaymentSettingsStrong(p, reason,
  credentials)` igual que `updateBusinessProfileStrong` (`p: { ...p, reason }`).
- `components/admin/config/PaymentSettingsForm.tsx`: tras `updatePaymentSettings(v)`,
  si `needsStrongAuth(res.result)` → `StrongAuthDialog` con `run={({reason,
  credentials}) => updatePaymentSettingsStrong(v, reason, credentials)}` y
  `onDone` → aviso y `router.refresh()`. Queda ≈ 160 líneas.
- `components/admin/config/MfaEnrollCard.tsx`: el interruptor pasa por
  `useStrongSettings(onSaved)` (`save([["admin_mfa_required", next]])`;
  `kind: "strong"` abre el cuadro; `saved` muestra `switch_on/off`). Si el
  archivo pasa de 300 líneas (hoy 282), el interruptor se extrae a
  `MfaRequirementSwitch.tsx`.
- `lib/audit-actions-pure.ts`: `"config.payment_account_changed"` en
  `AUDIT_ACTIONS` y su texto en `admin.management.audit.actions.config.*`
  (`es` y `en`; `bitacora.test.ts` lo exige; `auditDetailParts` enseña
  `from/to` como ya hace con otras acciones — **por verificar** si hace falta
  un caso para `account_last4`).
- Textos: `admin.config.payments.strong_summary` («Cambiar la cuenta donde te
  transfieren pide tu contraseña, el código y el motivo») en `es` y `en`.

**Qué cambia (pruebas), citando D56:**

- `scripts/verificar-esquema.mjs` 7f: antes del apagado de `:4931`, aserción
  nueva «apagar la exigencia con una sesión aal2 sin reautenticación fuerte
  responde `reauth_required` y el interruptor sigue encendido»; el apagado
  real (`:4931-4934`), el `finally` (`:15366-15372`) y los dos de
  `staff_mfa_required` (`:8148-8151`, `:8160-8163`) pasan a `rest("PATCH",
  "app_settings?key=eq.<clave>", { token: mintServiceRole(), body: { value:
  false } })` (service_role conserva sus grants y salta la RLS); la aserción
  «apagada la exigencia, la sesión real del admin vuelve a funcionar» mira
  solo `realAgain.json?.ok === true` y el `status` 2xx del PATCH.
- `tests/e2e/mfa.spec.ts`: el paso 4 cambia a **(i)** clic en el interruptor
  → se abre el cuadro de reautenticación (aserción del título de
  `admin.config.strong_settings.title`) → cerrar; **(ii)** apagar con
  `service_role` (`serviceRoleToken()` de `helpers.ts`, PATCH directo);
  **(iii)** recargar la página y quitar la app como hoy (`remove_blocked` solo
  sale con `required`). `cleanupByApi` apaga con el mismo PATCH. **Puerta
  obligatoria antes de fusionar B2:** `node ../herramientas-claude/e2e-dev.mjs
  tests/e2e/mfa.spec.ts` en verde **y** una consulta de solo lectura que
  confirme `admin_mfa_required = false` y `staff_mfa_required = false` al
  terminar; si no, E11 se cae entera.
- `scripts/sql/verificar-reautenticacion-ajustes.sql` §7 y §8 nuevos (con los
  ayudantes de la cabecera): §7 `admin_mfa_required` en `true` como postgres;
  sesión débil → `forbidden` (no es admin en aal2); sesión fuerte **sin
  motivo** → `reauth_required`; fuerte con motivo → `ok`, bitácora
  `config.sensitive_setting_changed` con `from true / to false / reason`;
  encender de nuevo con la débil → `ok` (encender no pide); igual para
  `staff_mfa_required`. §8 `update_payment_settings`: sin fila, la débil
  **crea** la cuenta (`ok`); cambiar el correo con la débil → `ok`; cambiar
  `account_number` con la débil → `reauth_required` y la fila intacta; con la
  fuerte sin motivo → `reauth_required`; con la fuerte y motivo → `ok` y una
  fila `config.payment_account_changed` cuyo `detail` **no contiene** el número
  completo ni `holder_id` (`position(... in detail::text) = 0`).
- Sobre la base del dueño: el ensayo con rollback repite la sonda
  `modulos-web-marketing-config-3.sql` esperando ahora `reauth_required` en
  a) y b).

**Docs:** `docs/00` S15 (tres casos nuevos: apagar la exigencia del código,
cambiar la cuenta bancaria; `rate_limits_disabled_until` queda anotado como
pendiente), `docs/02` (`update_payment_settings` v2, `setting_needs_strong_auth`
v2), `docs/30` (S15), manual `configuracion.md` (Seguridad y Pagos: «te pedirá
tu contraseña, el código y un motivo»), `docs/09` D56, `docs/41` F-334, F-335,
F-351 (nota «E6b: `pauseLimits` de `verificar-esquema.mjs`»).

**Riesgo:** medio, todo en las pruebas: el modo de falla es dejar la exigencia
encendida en la base de E11. Lo cuidan la puerta obligatoria de `mfa.spec`, el
`--solo esquema` (< 2 min) y que los apagados de fixture vayan por
`service_role` (no dependen de `recent_strong_auth`).

#### B3 · La bitácora decide «hogar» por el registro y los cambios de rubro caen en finanzas (1,25 h; `fix/bitacora-hogar-gastos`; migración `20261029190000_bitacora_hogar_por_registro.sql`)

**Cierra** F-315 (Alta, las dos partes) y la parte de comentarios SQL de
F-363. **Decisión** D60.

**Lo verificado:** `end_expense` (`20261027130000:210-247`) anota
`expenses.ended` con `{name, amount, frequency, from, to}` **sin `scope`**
(`:240-242`); `set_expense_category` (`20261027630000:39-66`) anota
`expense.category_changed` (singular, `:60`) sin `scope`; `audit_action_area`
(`20261027270000:38-80`) mapea `expenses` → `finance` pero no `expense` (cae
en `owner`); `audit_log_list` (`:121-205`) esconde el hogar solo si
`coalesce(detail->>'scope', detail->'row'->>'scope', '') = 'hogar'`
(`:179-180`); `void_expense` y `void_purchase` sí guardan `scope`. La bitácora
es inmutable por disparador (`audit_log_immutable`, `20261012120000:52-66`;
v2 `20261027400000:69`): **las filas viejas no se corrigen con un UPDATE**; por
eso el filtro tiene que decidir por el registro. `lib/audit-actions-pure.ts`
tiene `expenses.ended` (`:86`) y no tiene ninguna `category_changed`;
`bitacora.test.ts` exige un texto en `admin.management.audit.actions` por cada
acción de la lista. `verificar-bitacora-por-area.sql` (OK 1–5, `:100-127`)
siembra las filas a mano; `verificar-anular.sql:126` espera `expenses.ended`
(no cambia). Comentarios vigentes «Solo admin»: `20261016110000:103-104`
(`end_expense`), `:146` (`void_expense`), `:277-278` (`void_purchase`).

**Qué cambia (SQL):**

1. `end_expense` v3 = v2 + `'scope', v_e.scope` en el `detail` (una línea) y
   `comment on function` corregido («el dueño o `expenses.manage`; el hogar
   solo el dueño»).
2. `set_expense_category` v2 = v1 con la acción **`expenses.category_changed`**
   y `'scope', v_e.scope` en el `detail`.
3. `audit_action_area` v2 = v1 + `when 'expense' then 'finance'` (para las
   filas viejas en singular).
4. `audit_log_list` v2 (se copia entera, 85 líneas, 1 versión): la condición
   de `:179-180` pasa a `coalesce(a.detail->>'scope', a.detail->'row'->>'scope',
   (select e.scope from public.expenses e where a.target_type in ('expenses',
   'expense') and e.id::text = a.target_id), (select p.scope from
   public.purchases p where a.target_type = 'purchases' and p.id::text =
   a.target_id), '') <> 'hogar'`. Cubre las filas viejas sin `scope`
   (subconsulta correlacionada sobre la página ya filtrada: barata).
5. `comment on function public.void_expense(uuid, text)` corregido (una línea;
   la función no se toca).

**Qué cambia (TS):** `lib/audit-actions-pure.ts` gana
`"expenses.category_changed"`; textos
`admin.management.audit.actions.expenses.category_changed` («Cambió el rubro de
un gasto») en `es` y `en`.

**Pruebas:** `verificar-bitacora-por-area.sql` §6 nuevo con las funciones
reales: como dueño (claims), `end_expense` y `set_expense_category` sobre un
gasto **del hogar** → Contabilidad (rol con `audit.view` + `finance.view`) no
ve ninguna de las dos filas; sobre un gasto **del local** → ve las dos, la de
rubro en el área `finance`; y una fila vieja sembrada a mano como
`expense.category_changed` sin `scope` sobre el gasto del hogar → tampoco se
ve (prueba la decisión por el registro). Ninguna aserción existente cambia.

**Docs:** `docs/25 §6.2` («el hogar se decide por el registro»), `docs/02`
(cuatro funciones), `docs/41` F-315, F-363 (parte de comentarios), `docs/09`
D60.

**Riesgo:** bajo. `audit_log_list` cambia una condición; lo cuidan OK 1–5 y el
§6 nuevo, y el ensayo con rollback repite la sonda
`modulos-inventario-gerencia-1.sql` esperando 0 filas para Contabilidad.

#### B4 · Anular una compra deshace su aporte al promedio (1,0 h; `fix/anular-compra-promedio`; migración `20261029200000_anular_compra_promedio.sql`)

**Cierra** F-316 (Alta) y el comentario SQL de `void_purchase` (F-363).
**Decisión** D58.

**Lo verificado:** `void_purchase` (`20261027130000:130-204`) saca el stock
con `inventory_apply(item, 'compra', -least(stock, qty), null, null, id,
'Compra anulada: …', now())` (`:162-163`). En `inventory_apply`
(`20261016050000:436-492`) toda salida (`v_qty < 0`) deja `v_cost := avg_cost`
y `v_avg := avg_cost` (`:469-471`): el promedio que movió la compra se queda.
`verificar-anular.sql` §4 (`:154-193`) parte de 5 kg a 1,00, compra 3 kg a
2,00 (promedio 1,375) y anula: hoy comprueba stock, `daily_points`,
movimiento negativo de tipo `compra` y bitácora, **no el promedio** (v3 lo deja
en 1,000). Nadie más pasa una salida de tipo `compra` con costo: la rama nueva
es solo de `void_purchase`. Llaman `void_purchase`: `lib/services/purchases.ts`,
`components/admin/PurchaseRow.tsx` y tres suites (anular, bitácora por área,
permisos de carta y gastos), ninguna afirma el promedio después de anular.

**Qué cambia (SQL):**

1. `inventory_apply` v3 (se copia entera, 60 líneas): en la rama `v_qty < 0`,
   `if p_kind = 'compra' and p_unit_cost is not null then v_cost :=
   round(p_unit_cost, 4); v_avg := case when v_bal > 0 then
   greatest(round((coalesce(v_it.quantity, 0) * v_it.avg_cost + v_qty *
   v_cost) / v_bal, 4), 0) else v_it.avg_cost end; else` (lo de hoy) `end if`.
   El movimiento sale con `unit_cost` = precio de la compra y `total_cost`
   negativo a ese precio (Movimientos muestra el valor real que se deshace).
   Con saldo 0 el promedio no cambia (no hay nada que valorar). Con piso 0: si
   parte del insumo ya se vendió al promedio inflado, el costo de ventas de
   esos días ya se llevó la diferencia y el saldo restante vale 0 (caso «ya se
   usó una parte», documentado).
2. `void_purchase` v3 = v2 con `v_p.unit_price` como cuarto argumento (una
   palabra) y el `comment on function` corregido («el dueño, `expenses.manage`
   o `inventory.manage`…; deshace el stock y el promedio»).

**Pruebas:** `verificar-anular.sql` §4: tras anular, `avg_cost = 1.0000` y el
movimiento negativo con `unit_cost = 2` y `total_cost = -6`. §4b nuevo
(«ya se usó una parte»): 10 a 1,00 + 10 a 30,00 (15,50); ajuste −5; anular →
saldo 5, promedio 0 (piso) y `stock_short = false`. Y el caso de la fila:
10 a 1,00 + 10 a 30,00 → anular → promedio 1,0000 y valor 10,00. Ninguna
aserción existente cambia.

**Docs:** `docs/04` (invariante de F-51: «anular deshace el stock **y el
promedio**»), `docs/02` (dos funciones), manual `gastos.md` (una línea),
`docs/41` F-316, F-363 (comentario), `docs/09` D58.

**Riesgo:** bajo-medio por tocar `inventory_apply` (la usa todo el stock);
la rama nueva solo se alcanza con `p_kind = 'compra'`, cantidad negativa y
costo no nulo, que hoy nadie manda. Lo cuidan `verificar-anular.sql`,
`verificar-inventario*.sql`, `verificar-reserva-stock.sql` (todas pasan por
`inventory_apply`) y el ensayo con rollback repitiendo la sonda
`modulos-inventario-gerencia-2.sql` (promedio 15,50 → 1,00).

#### B5 · Un plato nuevo nace oculto hasta que sus alérgenos están guardados (0,75 h; `fix/plato-nuevo-con-alergenos`; sin migración)

**Cierra** F-319 (Alta, latente: hace falta que falle la segunda llamada) y la
nota de B8 en F-363. **Decisión** D59.

**Lo verificado:** `saveMenuItem` (`lib/services/menu.ts:117-141`) inserta el
plato por REST (`:133-136`, con `is_active` del borrador, `true` por omisión:
`lib/menu-item-draft-pure.ts:71`) y **después** llama
`save_menu_item_allergens` (`replaceAllergens`, `:95-108`). `setMenuItemActive`
(`:198-208`) ya existe. El editor (`components/admin/use-menu-item-editor.ts`)
recibe `mode: "create" | "edit"` y guarda `opened` (`:10`); en `save()`
(`:152-166`) pasa `null` como id en `create` y, si hay error, solo muestra el
aviso: un segundo clic **crearía otro plato**. `reloadAfterConflict(base)`
(`:43-48`) relee un plato por id y lo deja en `opened`. El público solo ve lo
activo (policy `menu_items_select_public`, informe web W9/§7.3). Siete specs
crean platos por el formulario (`gastos-menu.spec.ts:75` y seis más) y miran
el estado final, que no cambia. Ninguna unitaria importa `saveMenuItem`.

**Por qué así y no una RPC transaccional:** `menu_items` tiene columnas,
guardianes y disparadores propios (precio, IVA, archivo, traducción) que una
RPC `create_menu_item(p jsonb)` tendría que repetir o esquivar; no se valida
antes de E11. Nacer oculto cierra el modo de falla (nunca a la venta sin
alérgenos) con dos líneas de TypeScript y queda documentado como el resto de
B8 pendiente.

**Qué cambia (TS):**

- `saveMenuItem`: en la rama `create`, `insert({ ...payload, is_active: false })`;
  tras `replaceAllergens` sin error, si `payload.is_active` → `update({
  is_active: true }).eq("id", id)` (el mismo `.from("menu_items")`); el
  resultado gana `created: boolean` para que el editor sepa que el id ya
  existe aunque haya error. Si fallan los alérgenos, el plato queda **oculto y
  sin alérgenos**, y el error vuelve con el `id`.
- `use-menu-item-editor.ts`: estado `createdId`; `saveMenuItem(mode === "edit"
  && opened ? opened.id : createdId, …)`; si vuelve `error` con `id` y
  `created`, `setCreatedId(id)` + `reloadAfterConflict({ id } …)` para que el
  editor quede sobre ese plato (sigue oculto; el aviso dice que los alérgenos
  no se guardaron y que vuelva a guardar). Texto nuevo
  `admin.menu.editor.created_hidden` («El plato quedó oculto porque sus
  alérgenos no se guardaron: revisa y vuelve a guardar») en `es` y `en`.

**Pruebas:** no hay unitaria posible sin fingir el cliente de Supabase; la
cobertura real es `gastos-menu.spec.ts` («el plato nuevo aparece en /menu
enseguida», que sigue) y un CP nuevo en `docs/43` («alta con alérgenos: si
falla la segunda llamada, el plato no sale en /menu»). **Por verificar** con
`npm run check`: `knip` no marca nada y `tsc` acepta el `created` opcional.

**Docs:** `docs/00` B8 (nota: «el alta del plato sigue en dos llamadas, pero
nace oculto hasta guardar los alérgenos; F-319»), `docs/07` o la guía del
menú donde se describe el alta (**por verificar** con grep `saveMenuItem` en
`docs/`), manual `menu.md` (una línea), `docs/41` F-319, F-363 (nota B8),
`docs/09` D59, `docs/43` CP nuevo.

**Riesgo:** bajo. Dos `UPDATE` más por plato nuevo; el estado final es el de
hoy. Si el reloj aprieta, es la B que se posterga (sin migración, se fusiona
después de E11 con `check` y la spec del menú).

#### B6 · Los gastos terminados o futuros no cuentan en «Fijos mensuales» (1,0 h; `fix/gastos-vigentes`; sin migración; reserva)

**Cierra** F-302 (Media; el plan maestro §7.2 la pedía) y F-328 (b).
**Decisión** D57.

**Lo verificado:** `monthlyBurn(list)` (`lib/finance-pure.ts:18-28`) suma todo
sin mirar fechas; `isActiveOn(e, key)` (`:31-36`, privada) ya es la regla
correcta y la usa `amountOnDay`. `runningExpenses(rows, todayKey)`
(`lib/expenses-pure.ts:35-37`) quita anulados y terminados, **no** los que
empiezan después. Usuarios: `app/admin/(panel)/page.tsx:61-63` (Inicio, sin
fecha), `lib/finance-totals-pure.ts:141-142` (`stockProjection`, sin fecha; A8
«plus» la borra), `gastos/hogar/page.tsx:36`, `gastos/restaurante/page.tsx:23`,
`components/admin/ExpenseList.tsx:46`, `ExpenseMonthAgenda.tsx:15` (estas
cuatro ya pasan `runningExpenses(rows, today)`). Los cargadores ya excluyen
anulados (`lib/finance.ts:72, 116, 212`; `lib/dashboard.ts:50`). Pruebas:
`finance-pure.test.ts:75-88` (dos llamadas sin fecha, fixtures sin fechas),
`gastos-anulados.test.ts:32-36`.

**Qué cambia (TS):** `isActiveOn` se exporta como `isExpenseActiveOn`;
`monthlyBurn(list, todayKey)` (fecha **obligatoria**) suma solo
`!voided_at && isExpenseActiveOn(e, todayKey)`; `runningExpenses` usa la misma
función (C2: una sola regla de «gasto que corre hoy»). Los seis usuarios pasan
`toEcuadorDateKey(new Date())` (los cuatro de Gastos ya la tienen);
`stockProjection` gana `todayKey` como quinto parámetro y `fetchStockProjection`
lo pasa (si A8 «plus» ya la borró, no hay nada que tocar).

**Pruebas:** las dos llamadas de `finance-pure.test.ts:82, 86-87` agregan la
fecha (`"2026-10-29"`) citando D57 (los fixtures no tienen fechas: el valor
esperado no cambia); casos nuevos: un mensual con `end_date` pasada no suma, uno
con `start_date` futura no suma, el último día sí; `gastos-anulados.test.ts`
gana el caso del inicio futuro. `finanzas-lib.test.ts` (`stockProjection`): los
fixtures no tienen fechas; la llamada gana el parámetro (D57) o desaparece con
A8 «plus».

**Docs:** `docs/05:156-158` (nota: «fijos vigentes a la fecha»), `docs/41`
F-302 y F-328 (b), `docs/09` D57. Riesgo: bajo.

#### B8 · El escáner de secretos aprende las llaves que faltan y tiene prueba (0,75 h; `fix/escaner-secretos`; sin migración; reserva)

**Cierra** F-353 (Media) salvo las RUC. **Lo verificado:**
`scripts/escanear-secretos.mjs:15-39` (`PATTERNS`), `:43-44` (cédula), corre
sobre **todo** `git ls-files` en `npm run check` (`package.json:23, 45`) y sobre
lo tocado en el pre-commit (`:57`). **Qué cambia:** las constantes y una
función pura `scanText(text) → findings` pasan a `scripts/escanear-secretos-pure.mjs`
(el `.mjs` de arriba las importa) con los patrones nuevos:
`AGE-SECRET-KEY-1[0-9A-Z]{50,}`, `AIza[0-9A-Za-z_-]{35}`,
`\bgh[pousr]_[A-Za-z0-9]{36}\b`, `github_pat_[A-Za-z0-9_]{40,}`,
`\bre_[A-Za-z0-9]{8,}_[A-Za-z0-9]{16,}\b` (con `\b`: «measure_x_y» no
coincide), `\b[0-9]{8,10}:AA[A-Za-z0-9_-]{33}\b`; la regla de variables acepta
`export NOMBRE=`, `NOMBRE:` (YAML) y `*_API_KEY|*_TOKEN|*_SECRET|*_PASSWORD`
con los mismos marcadores de posición excluidos. **Las RUC no entran**: las
suites y semillas llevan RUC sintéticas de 13 dígitos junto a «RUC», y un patrón
las marcaría; queda en E6b con la pregunta de una lista de RUC de prueba.
**Pruebas:** `tests/unit/escanear-secretos.test.ts` con cadenas sintéticas (una
por patrón, más `measure_restaurante_hogar` y `GEMINI_API_KEY=<tu clave>` que
**no** deben coincidir). **Puerta:** `npm run scan:secrets` sobre el repositorio
en verde; un falso positivo se resuelve afinando el patrón, nunca con lista
blanca. **Docs:** `docs/00` S5 (patrones), `docs/41` F-353.

#### B9 · `servir-build` se niega a servir un build que no es del Supabase local (0,5 h; `herramientas-claude/app-local.mjs`, sin versionar; después de E11)

**Cierra** F-352 (Media). **Lo verificado:** `app-local.mjs:139-141` llama
`serve(ctx, "start")` sin mirar `.next/ci-local.json`; `scripts/ci-local-pure.mjs:39`
(`BUILD_MARKER`) y `:521-527` (`isLocalBuildMarker(marker, apiUrl,
buildIdMtimeMs)`) ya tienen la regla; `scripts/ci-local.mjs:693-706, 737` la
aplican. **Qué cambia:** `servir-build` importa `isLocalBuildMarker` y
`BUILD_MARKER` del repo, lee el marcador y el `mtime` de `.next/BUILD_ID` y, si
no cumple, termina con «ese build no se armó contra el Supabase local: corre
`npm run ci:local -- --solo build`». `docs/08` (fila de `servir-build`) lo
dice. No pasa por E11 (está fuera del repo): se hace **después** de la corrida.
La regla de CLAUDE.md/CONTRIBUTING («`npm run check` y `npm run build`») es la
pregunta 50.

### 11.3 Orden final de ejecución de esta noche (A + B)

Carril único del orquestador; horas de reloj con la orquestación (ensayo con
rollback, aplicación, `types:gen` donde toca, `check`, fusión). Lo que ya está
en marcha (A1, A2) no cambia.

| Paso | Rama | Migración | `types:gen` | Hora prevista | Si se atrasa |
| --- | --- | --- | --- | --- | --- |
| 1 | A1 `fix/eslint-margen` | — | — | 05:00–05:30 | — |
| 2 | A2 `fix/columnas-protegidas` | `20261029110000` | no | 05:30–09:00 | — |
| 3 | A3 `fix/ordenes-kpis` | `20261029120000` | **sí** | 09:00–11:30 | — |
| 4 | A4 `fix/reserva-descuenta-en-cocina` | `20261029130000` | no | 11:30–13:00 | — |
| 5 | A6 `fix/csv-sin-formulas` | — | — | 13:00–14:00 | — |
| 6 | A7 `fix/pasar-platos-permiso-y-unpaid-expiry` | `20261029140000` | no | 14:00–15:30 | — |
| 7 | **B1** `fix/configuracion-solo-por-rpc` | `20261029170000` | no | 15:30–17:30 | nunca cae (Alta; necesita a A2 fusionada) |
| 8 | **B2** `fix/reautenticacion-mfa-y-cuenta` | `20261029180000` | no | 17:30–20:00 | nunca cae (Alta); puerta: `mfa.spec` sola en verde |
| 9 | **B3** `fix/bitacora-hogar-gastos` | `20261029190000` | no | 20:00–21:30 | cae a E6b solo si a las 22:30 no empezó |
| 10 | **B4** `fix/anular-compra-promedio` | `20261029200000` | no | 21:30–22:30 | cae a E6b solo si a las 23:00 no empezó |
| 11 | **B5** `fix/plato-nuevo-con-alergenos` | — | — | 22:30–23:30 | **la primera que se posterga** si B4 termina después de las 23:15: pasa a rama `fix/*` pendiente de ciclo para que A9 empiece |
| 12 | A9 `feat/rol-general-csv` | **`20261029210000`** (renumerada) | **sí** | 23:30–02:15 | debe empezar antes de las 00:00; si no, pendiente de ciclo (su migración queda escrita) |
| 13 | Reserva, en este orden y solo si A9 terminó antes de la 01:30: B6 (1,0), B8 (0,75), F-293 (0,75) | — | — | hasta 02:30 | lo que no empezó a la 01:30 no empieza (§1) |
| — | **Congelamiento** | | | **03:00** | |
| — | Después de E11: B9 (0,5 h, fuera del repo), A8 (§7 + §11.1, `220000`) y los bloques de §11.4 | | | | |

**Qué cae, en orden:** A8 (ya cayó: E6b), F-258, F-293, B8, B6, luego B5
(pendiente de ciclo sin migración), luego A9. B1 y B2 no caen: son las dos de
permisos y dinero con una sesión robada como actor, y las dos cierran con una
migración chica. **Cuántos `check`:** 8 de la primera pasada + 5 (B1–B5) + A9
= 14 (≈ 19 min). **Ensayos con rollback:** 6 + 4. **`types:gen`:** 3 → 2
(A3, A9; A8 sale de la noche).

### 11.4 Lo que queda para después de E11 y lo que espera decisión

**Bloques (ramas después de la corrida; horas del ejecutor):**

| Bloque | Qué | Horas | Espera |
| --- | --- | ---: | --- |
| E6b-A8 | «Producción posible» (§7 + F-307: cobertura contra fijos + nómina, hogar solo al dueño) y F-322 (`inventory_coverage_rows` con el mínimo efectivo y sin archivados, D48) | 4,0 + 1,0 | nada (primera rama tras E11) |
| E6b-Finanzas | F-303 (Inicio con `buildDayPoints`/`financeSummary`), F-304 (sin IVA), F-305 (nómina en utilidad y salud), F-306 (salud renombrada o con caja), F-308 (Contraste con `pointsForRange`), F-309 (tres cargadores con `degraded` y aviso en Contraste), F-310 («Pendiente» con la regla de D50); B6 si no entró | 5,0 | preguntas 39–42 |
| E6b-Facturación | F-311 (ambiente real y número inicial de producción y notas), F-312 (copia del RIDE o quitar `copy_email`), F-313 (par tarifa-código y cruces), F-314 (RUC proveedor con reautenticación o decisión registrada) | 2,5 | preguntas 43–44 y la de F-172/propina del informe |
| E6b-Gastos e Inventario | F-317 (fecha de compra acotada), F-318 (unidad del insumo), F-323 (huella en precio, receta, compra y alta de gasto; permisos del rol), F-324 (último día no antes del primer mes abierto), F-325 (`target_batch` solo `inventory.manage`), F-326 (motivo en ajuste a la baja), F-327 (`set_recipe` sin archivados; archivar con stock 0), F-328 (a), F-329 (textos), F-330 (fechas en el formulario y `amount > 0`) | 6,0 | preguntas 32–37 |
| E6b-Activos | F-320 (deducible por tope), F-321 (baja en mes cerrado) | 1,5 | pregunta 38 (contador) |
| E6b-Gerencia | F-331 (borrar roles y fichas VERIF, cuentas `@ci.test`, AF-0008 como desecho; `verificar-esquema` borra sus roles en `finally`), F-332 (Edge `staff-accounts` revisa `done`; necesita ventana E2/E11) | 1,5 | pregunta 45 (dueño) |
| E6b-Web | F-337 (texto del envío con el mapa apagado), F-338 (plazo del permiso de salud desde la base), F-339 (`consent_version = privacy_version`), F-348 (`matcher` del proxy), F-349 (transferencia sin cuenta), F-244 web («Agotado», `20261029340000`; reservada como `20261029090000`) | 4,0 | preguntas 46, 49 |
| E6b-Marketing e IA | F-340 (días de compra a Operación y enlace), F-341 (`ai_week_input` con `order_items_sold`), F-342 (fecha en Platos), F-343 y F-344 (plan §9.4 puntos 1 y 2; ventana E2/E11 por el espejo), F-345 (365 días para lo publicado), F-336 (aviso «falta el token del despertador») | 7,0 | preguntas 47, 48 y las del §9.4 |
| E6b-Configuración | F-346 (textos con `job.schedule` y `loyalty_window_months`), F-347 (sin códigos internos, 7 idiomas), F-351 (`rate_limits_disabled_until` fuerte; `pauseLimits` con `service_role`) | 2,0 | nada |
| E8a limpieza | **primero** las unitarias de lo puro vivo (F-354), después `lib/demo/*` salvo `recipes/locations/rng`, `supabase/borradores/`, `OrderEvent`, los validadores viejos (F-356), gemelos de `sri-pure` y `legal-watch-*` a `tests/` (pregunta 51), `knip --production` con entradas `!` (F-355), F-361 (`audit:deps` en `check`), F-362 (textos de `lib/services` por claves), F-360 (`acct_generate_core` sin `sqlerrm` crudo; `menu.ts`/`menu-models.ts` con `friendlyError`), F-363 (docs/00 fila por fila, README, CHANGELOG, docs/README, docs/03, 07, 23, 01, 27, 05, 10, CONTRIBUTING; prueba de trazabilidad sobre la columna de código de docs/23) | 8,0 | pregunta 51 |
| E8b | F-357 (`lib/services/rpc.ts` tipado contra `database.types.ts`) | 4,0 | un ciclo completo detrás |
| E9 resto | B8 si no entró; B9; F-358 (índices de FK que crecen o B5 en amarillo con la lista), F-359 (CHECK ≥ 0 en montos de factura y nómina o B4 en amarillo); `pg_default_acl` de secuencias (`anon=rwU`, fuera del alcance de B1) | 3,0 | nada |

**Preguntas nuevas para el PDF** (siguen la numeración de `preguntas.md`,
que termina en 30; el orquestador las copia con la opción recomendada):

| N.º | Para | Falla | Pregunta concreta | Recomendación |
| ---: | --- | --- | --- | --- |
| 31 | dueño | F-334, F-335 | Esta noche apagar la exigencia del código y cambiar la cuenta bancaria **ya guardada** piden tu contraseña, el código y un motivo (D56). ¿De acuerdo? ¿La **primera** cuenta (cuando no hay ninguna) también debe pedirlos? | Sí a lo hecho; la primera también, en el siguiente ciclo |
| 32 | dueño | F-317 | ¿La fecha de una compra la eliges tú o la pone el sistema? Hoy acepta cualquiera, también futura o de un mes cerrado | Nunca futura; hacia atrás solo dentro del mes abierto (o 7 días); lo demás, con un ajuste y el contador |
| 33 | dueño | F-318 | ¿Se puede registrar una compra en otra unidad que la del insumo (por ejemplo «caja» para un insumo en kg)? Hoy suma la cantidad tal cual | Bloquearlo: manda la unidad del insumo hasta que existan conversiones |
| 34 | dueño | F-326 | ¿Todo ajuste que baja el stock lleva motivo, como la merma? Hoy entra sin motivo y cuenta como costo de ventas | Sí, de 3 a 300 caracteres |
| 35 | dueño + contador | F-324 | Terminar un gasto con fecha pasada saca esos meses de Finanzas, pero los libros aprobados no cambian. ¿El último día no puede ser anterior al primer mes abierto de Contabilidad? | Sí, igual que F-284 |
| 36 | dueño | F-325 | ¿Quien lleva la carta (`menu.manage`) puede cambiar el objetivo de producción de un plato? Hoy puede por la API | No: solo `inventory.manage` |
| 37 | dueño | F-327 | ¿Se puede archivar un insumo con stock? Hoy sí, y el valor del inventario no coincide entre Inventario y Movimientos | Pedir stock 0 antes (ajuste o merma) |
| 38 | contador | F-321 | Una baja fechada en un mes ya cerrado congela un valor en libros que incluye depreciación posterior. ¿Se rechaza (la baja va desde el primer mes abierto) o se calcula al mes anterior y se avisa? | Rechazar; lo anterior con un asiento del contador |
| 39 | dueño | F-303 | ¿La «Ganancia neta mes» del Inicio debe ser la misma cifra que la «Utilidad del mes» del Resumen (fijos vencidos hasta hoy, con los gastos únicos)? | Sí: misma regla y mismo nombre |
| 40 | dueño + contador | F-304 | ¿Utilidad, margen, meta «Cubrir los costos» y salud se calculan sin IVA, como Resultados y Presupuesto? Hoy no cambia nada (régimen RIMPE al 0 %) | Sí; «Ingresos» sigue con IVA |
| 41 | dueño | F-305 | ¿La utilidad y la ganancia neta restan la nómina del mes, como Resultados? Y el gasto fijo de 2 100 que parece sueldo (F-285) se quita al cerrar la primera nómina | Sí |
| 42 | dueño | F-306 | «Salud financiera» promete meses de caja pero divide el resultado de 60 días por los fijos. ¿La renombramos y explicamos, o la rehacemos con el saldo del Flujo de caja? | Renombrar ya; con caja cuando el Flujo tenga saldo inicial |
| 43 | dueño | F-311 | ¿El restaurante ya emitió facturas electrónicas desde otro sistema con algún punto (001-001…)? Si sí, hay que poder fijar el primer número de producción (hoy siempre 1) | Puntos nuevos; antes de producción, habilitar el número inicial del ambiente 2 |
| 44 | dueño | F-312 | ¿Quieres copia del RIDE al correo del restaurante? Hoy no existe y guardar el emisor borra remitente y copia | Sí, con un campo «copia» en Configuración → Facturación |
| 45 | dueño | F-331 | En tu base quedaron 8 roles y 8 fichas «VERIF», 18 cuentas `@ci.test` y el bien AF-0008 «POS e2e». ¿Los limpiamos (con respaldo antes)? | Sí: borrar por id los roles y fichas; AF-0008 de baja como «desecho» con la nota |
| 46 | dueño | F-336 | En tu base falta el token del despertador: 7 tareas (SRI cada minuto, limpieza LOPDP, recordatorios, IA, traducción) dicen «salió bien» sin hacer nada. ¿Lo creamos? | No mientras pruebas el SRI a mano; Automatizaciones avisará «en esta base no hace nada»; confirmar que en producción existe |
| 47 | dueño | F-342 | Marketing → Platos cuenta por fecha del pedido y Finanzas → Platos por fecha de venta (octubre: 1 115 frente a 1 105 platos). ¿Qué fecha quieres en Marketing? | La de venta en Platos; la del pedido solo en «Días y horas», con nota |
| 48 | dueño | F-340 | Los días de reposición y de margen de la compra sugerida están en Configuración → IA. ¿Los movemos a Configuración → Operación? | Sí, y arreglar el enlace de Marketing → Compras |
| 49 | dueño | F-349 | La web ofrece transferencia aunque no haya cuenta bancaria cargada (hoy, en tu base). ¿La web deja de ofrecerla sin cuenta y Configuración → Pagos avisa? | Sí |
| 50 | dueño | F-352 | En esta laptop `npm run build` a secas toma `.env.local` de producción. ¿La regla de CLAUDE.md y CONTRIBUTING pasa a «`npm run check` y `npm run ci:local -- --solo build`»? | Sí (B9 pone la guardia en `servir-build`) |
| 51 | dueño | F-355, F-356 | Los gemelos que solo usan las pruebas (`invoiceAmounts`, `isValidAccessKey`, fórmulas del vigilante): ¿se mueven a `tests/` o se nombran como oráculos en `docs/43`? Y `compliance_obligation_detail`, que nadie llama: ¿se quita o se conecta a Declaraciones? | Moverlos a `tests/`; quitar la RPC en el próximo ciclo |
| 52 | dueño | F-345 | Las imágenes con IA se borran a los 90 días aunque estén publicadas. ¿365 días para lo publicado y el video? | Sí (ya es pregunta del §9.4; se repite para el PDF) |

Las preguntas del informe de Facturación sobre F-172 y la propina en celcer,
las facturas 1194–1198 y el RUC proveedor (F-314) van tal cual al PDF para el
contador (sección C).

### 11.5 Decisiones técnicas (D55–D60) y reglas para `docs/00`

| Id | Decisión | Por qué | Qué cambia de prueba | Cómo se revierte |
| --- | --- | --- | --- | --- |
| **D55** | Las tablas de configuración (`app_settings`, `payment_settings`, como ya `module_switches`) no se escriben por la API: `authenticated` solo lee (policy `select` del dueño); toda escritura va por `set_app_setting`, `update_payment_settings`, `update_payment_options`. `anon` no tiene INSERT/UPDATE/DELETE en ninguna tabla de `public` y los privilegios por omisión del esquema (rol `postgres`) tampoco se los dan. `verify:privileges` falla si una tabla nace sin RLS, si `anon` escribe una tabla o si el `pg_default_acl` vuelve a darle escritura | F-333, F-335, F-350, F-276; una sesión robada del dueño saltaba validación, S15 y bitácora | `verificar-esquema.mjs` 3843 y 13763 → `service_role`; dos aserciones nuevas; §6 de la suite de reautenticación | `grant insert, update, delete … to authenticated` y volver la policy a `for all` en una migración nueva |
| **D56** | Apagar `admin_mfa_required` o `staff_mfa_required` (de `true` a otra cosa) y cambiar banco, tipo, número, titular o cédula de una cuenta bancaria **ya guardada** piden `recent_strong_auth()` y motivo (3–300); encender la exigencia, la primera cuenta y cambiar correo o «mostrar cédula» no; la bitácora guarda `config.payment_account_changed` con antes y después enmascarados (banco, tipo, titular, últimos 4 dígitos) | F-334, F-335; S15 ya lo pedía para cambios de menos riesgo | `verificar-esquema.mjs` 7f ×4 y staff ×2 → `service_role` + 1 aserción; `mfa.spec.ts` paso 4 y limpieza; §7–§8 nuevos | v1 de `setting_needs_strong_auth` y de `update_payment_settings` en una migración nueva |
| **D57** | «Gasto que corre hoy» es una sola regla (`isExpenseActiveOn`: `start_date ≤ hoy ≤ end_date`, no anulado) para Gastos, Finanzas e Inicio; `monthlyBurn` exige la fecha | F-302, F-328 (b); Gastos y Finanzas daban dos costos mensuales | 2 llamadas de `finance-pure.test.ts` agregan la fecha; `finanzas-lib.test.ts` igual si A8 «plus» no la borró | volver `todayKey` opcional |
| **D58** | Anular una compra deshace también su aporte al promedio: la salida va al precio de la compra y el promedio queda en `(saldo × promedio − q × precio) / (saldo − q)`, con piso 0; con saldo 0 el promedio no cambia; si parte ya se usó, el costo de ventas de esos días se quedó con la diferencia | F-316 | ninguna existente; aserción nueva en `verificar-anular.sql` §4 y §4b | `inventory_apply` v2 y `void_purchase` v2 |
| **D59** | Un plato nuevo nace oculto (`is_active = false`) y se muestra solo después de guardar sus alérgenos; si falla, queda oculto y el editor sigue sobre ese plato (no se crea otro) | F-319; el alta sigue siendo dos llamadas (B8 pendiente) | ninguna | revertir el commit |
| **D60** | La bitácora decide «hogar» por el registro (scope del gasto o la compra del destino) y no solo por lo que la función guardó; las acciones de gastos van en plural (`expenses.*`) y las viejas en singular se mapean a finanzas | F-315; `audit_log` es inmutable y las filas viejas no se corrigen | ninguna existente; §6 nuevo | `audit_log_list` v1 |

**Reglas para `docs/00` (en el commit de la rama que las cumple):** S2 gana la
puerta automática (B1); S12 se amplía a tablas y privilegios por omisión (B1);
S15 suma los tres casos (B1 nota, B2) y deja `rate_limits_disabled_until` como
pendiente; B8 anota el alta del plato (B5); S5 lista los patrones nuevos (B8).
Además de S17 (CSV, primera pasada), **no hace falta una regla nueva**: son
ampliaciones de las que existen. En E8a, cada fila con estado falso (C1, C9,
S10, S13, D1, D7, B4, B5, B12, F2, el encabezado y el historial) se corrige con
su fila en el historial (F-363).

### 11.6 Anexo B · Lo verificado para esta sección (29-oct, 04:20–04:50; solo lectura)

- **B1:** `20261008190000_fase1_rate_limits_y_datos_de_pago.sql:20-34, 138-152`;
  `20261011040000_h14_interruptores_y_comprobantes.sql:34-37`;
  `20261027140000_policies_del_negocio.sql:86-89`; `20261012120000_g01_bitacora.sql:216-222`;
  `20261025010000_cola_de_traduccion.sql:694`; `20261015050000_pagos_por_tipo_y_reservas.sql:54-100`;
  `20261027200000_sin_truncate_para_la_api.sql:39`; `lib/settings.ts:35, 112`,
  `lib/dispatch.ts:24`, `lib/personal-data.ts:33` (solo `select`); grep de
  `.from("app_settings"|"payment_settings")` en `lib/`, `components/`, `app/`;
  `tests/e2e/helpers.ts:208-229`; `tests/e2e/{avisos:32, configuracion-ia:22-37,
  contenido-semana:108-130, traducir-en-servidor:104-116, tarjeta-en-linea:60-80,
  118-128, alergias-cuenta:40, tarifa-envio:195}.spec.ts`;
  `scripts/verificar-esquema.mjs:235-236, 424-425, 639-672, 3740-3770,
  3838-3848, 12584-12600, 12708-12714, 13755-13770, 14828-14848`; las 24 suites
  SQL con escrituras a las dos tablas (recorrido del rol por sentencia; ninguna
  bajo `authenticated` salvo `verificar-reautenticacion-ajustes.sql:280`, que
  espera el fallo); `scripts/verificar-privilegios.mjs:1-130`; catálogo local
  (04:30): `pg_default_acl` de `public` (6 filas; `postgres|r|anon=arwd`),
  `role_table_grants` de `anon` (9 tablas) y de `authenticated` en
  `app_settings`/`payment_settings`/`module_switches`, `relrowsecurity` 152/152.
- **B2:** `setting_needs_strong_auth`, `set_app_setting`, `is_admin`,
  `validate_app_setting` (líneas 14-18, 49-51, 104-106 del vigente),
  `recent_strong_auth`, `reauth_required`, `update_payment_settings` por
  `sql:vigente`; `components/admin/config/MfaEnrollCard.tsx:8-11, 84-158` (282
  líneas); `PaymentSettingsForm.tsx:7-8, 61-64` (120); `use-strong-settings.tsx`
  (completo); `lib/services/settings.ts:1-125`; `lib/audit-actions-pure.ts:1-8,
  86, 173-175`; `tests/unit/bitacora.test.ts:1-40`; `messages/es.json:4266`
  (`admin.management.audit.actions.menu_items.allergens_saved`, la forma de las
  claves); `scripts/verificar-esquema.mjs:262-305 (mintSession, mintServiceRole),
  345-357 (pauseLimits), 4775-4800, 4829-4940, 8136-8166, 15360-15374`;
  `tests/e2e/mfa.spec.ts:17, 31-80, 90-144`; grep de `update_payment_settings`
  en `scripts/sql` (0) y de `configuracion/pagos` en `tests/e2e` (solo humo);
  `scripts/sql/verificar-reautenticacion-ajustes.sql:1-118, 280-288`.
- **B3:** `end_expense`, `set_expense_category`, `audit_action_area`,
  `audit_log_list` (líneas 32, 65-66 del vigente) por `sql:vigente`;
  `20261027270000_bitacora_por_area.sql:38, 83, 121, 179-180`;
  `20261012120000:44-66`; `20261027400000:13, 69`; `20261016110000:103-104,
  146, 277-278`; `scripts/sql/verificar-bitacora-por-area.sql:2, 100-127`;
  `scripts/sql/verificar-anular.sql:126`; grep de `category_changed` en `lib`,
  `tests`, `scripts` (0).
- **B4:** `void_purchase`, `inventory_apply` por `sql:vigente`
  (`20261027130000:130-204`, `20261016050000:436-493`);
  `scripts/sql/verificar-anular.sql:150-200`; grep de `void_purchase` (3 suites,
  `lib/services/purchases.ts`, `components/admin/PurchaseRow.tsx`) y de
  `avg_cost` en esa suite (solo `:155`).
- **B5:** `lib/services/menu.ts:95-141, 196-208`; `lib/menu-item-draft-pure.ts:28,
  71, 96, 120, 148`; `components/admin/use-menu-item-editor.ts:1-55 (firma
  :56), 140-180`; grep de `saveMenuItem` en `tests/unit` (0); specs que crean
  platos (`accesibilidad`, `gastos-menu:14, 75`, `idiomas`, `personalizacion`,
  `traducir-al-guardar`, `traducir-en-servidor`, `visor-3d`).
- **B6:** `lib/finance-pure.ts:1-90`; `lib/expenses-pure.ts:20-37`;
  `lib/finance-totals-pure.ts:100-115, 136-154`; `lib/finance.ts:6, 37, 72, 116,
  212`; `lib/dashboard.ts:50`; `app/admin/(panel)/page.tsx:50-66`;
  `app/admin/(panel)/gastos/{hogar:9-10, 36; restaurante:7-8, 23}/page.tsx`;
  `components/admin/ExpenseList.tsx:5-6, 46`; `ExpenseMonthAgenda.tsx:3, 15`;
  `tests/unit/finance-pure.test.ts:70-95`; `tests/unit/gastos-anulados.test.ts:20-45`.
- **B8 y B9:** `scripts/escanear-secretos.mjs` (completo); `package.json:16-24,
  45-57`; `../herramientas-claude/app-local.mjs:120-146`;
  `scripts/ci-local-pure.mjs:39, 516-527`; `scripts/ci-local.mjs:693-706, 737`.
- **Reloj y plan:** `plan-maestro-2026-10-29.md:156-162` (§1c); `preguntas.md`
  (numeración 1-30, secciones A-E); `decisiones.md`; `docs/09` termina en D47
  (D48-D54 reservadas o tomadas en §9).

**Queda «por verificar» (el ejecutor lo resuelve antes de escribir):** si
`auditDetailParts` necesita un caso para `account_last4` (B2); si `supabase
migration up --local` toma `210000` tras `200000` sin `--include-all` (igual
que en §4); qué documento describe el alta del plato para la nota de B5 (grep
`saveMenuItem` en `docs/`); que `knip` no marque `created` ni `isExpenseActiveOn`
(B5, B6); que ningún patrón nuevo del escáner coincida con el repositorio
(`npm run scan:secrets`, B8); el nombre exacto del archivo de `StrongAuthDialog`
para el título que afirma `mfa.spec` (B2).
