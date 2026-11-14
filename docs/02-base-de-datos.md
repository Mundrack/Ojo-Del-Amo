# 02 · Base de datos

Proyecto Supabase de producción: **`pbfzrteqrbbbzzordvgp`** · región
`us-east-1` (Estados Unidos), desde el 4-nov-2026 (D122). El anterior,
`ewsjwcqnklixhgfstrix` (`ca-central-1`), queda de respaldo de 2 a 4 semanas,
sin datos que conservar, y después se pausa o se borra.
Esquema versionado en `supabase/migrations/`; catálogo inicial en
`supabase/seed.sql`; procedimiento operativo en `supabase/README.md`.

## Cómo conectarse

La "direct connection" (`db.<ref>.supabase.co:5432`) **solo resuelve por
IPv6**. Desde una red sin IPv6 se usa el pooler:

```
postgresql://postgres.pbfzrteqrbbbzzordvgp:<password>@<host del Session pooler>:5432/postgres
```

El host del pooler de `us-east-1` se copia de Dashboard → Connect →
«Session pooler» (el del proyecto anterior era
`aws-1-ca-central-1.pooler.supabase.com`).

Los caracteres especiales de la contraseña van URL-encoded. La contraseña
**nunca** se escribe en el repositorio ni en el chat.

## Cómo se recrea desde cero

Aplicar en orden los archivos de `supabase/migrations/` y luego
`seed.sql`. Son idempotentes y no destructivos. Detalle en
[`supabase/README.md`](../supabase/README.md).

> **Historia:** el esquema original nunca estuvo versionado; se reconstruyó
> desde el código y se parchó con migraciones v2…v8 (hoy en el historial de
> git). El 2026-10-07 el dueño eliminó aquel proyecto y se creó este, con el
> esquema consolidado y las correcciones de la auditoría ya incorporadas.

## Tipos enumerados

Los conjuntos cerrados del esquema original son `enum` (antes `text + CHECK`,
que admitía valores legacy). PostgREST los expone como texto, así que el
código TypeScript no cambia. Los estados que llegaron después (sucursales,
facturas, nóminas y los demás desde G02) nacieron como `text` con un `CHECK` de
sus valores, que la base hace cumplir igual (27-oct, F-225; `docs/46` §5.1).

| Tipo | Valores |
| --- | --- |
| `profile_role` | `cliente`, `admin`, `personal` (G03) |
| `order_type` | `restaurante`, `domicilio`, `reserva`, `para_llevar` |
| `order_status` (cocina) | `nueva`, `preparando`, `motorizado`, `retirada`, `entregado`, `cancelada` |
| `payment_status` (pago) | `pendiente`, `pagada`, `reembolsada` |
| `payment_method` | `efectivo`, `tarjeta`, `transferencia`, `pendiente` |
| `billing_type` | `consumidor_final`, `factura` |
| `expense_scope` / `expense_frequency` | `restaurante`, `hogar` / `unico`, `semanal`, `mensual`, `anual` |
| `allergen` | gluten, lácteos, huevo, frutos secos, maní, soya, pescado, mariscos, sésamo, apio, mostaza, sulfitos y, desde D129 (migración `20261105130000`), piña (`pina`) y ajo (`ajo`). El tope de alergias por línea (`create_order` v33) y por cuenta (`save_my_allergens` v2) es el número de valores del tipo (`cardinality(enum_range(null::public.allergen))`), ya no 12 fijo |

## Tablas

### `profiles`
Extiende `auth.users`; la crea el trigger al registrarse (o `ensure_my_profile`, si
faltó) y nunca la API (F-238). `role` vive aquí.
`email` único (case-insensitive). `cedula` con formato de 10 o 13 dígitos y,
desde la Fase 4, validada en `guard_profile` con `is_valid_billing_id`: la
cédula por algoritmo (módulo 10) y el RUC solo por formato desde la
migración `20261009200000` (el SRI no publica un algoritmo para todos los
RUC, `docs/22` §2.4). El rol y el correo los protege el mismo trigger.
`consent_version` / `consent_at` registran qué versión de la política de
privacidad aceptó la persona y cuándo; la fecha la fija siempre el servidor.

### `menu_categories`
Catálogo **normalizado** de categorías (`key`, `label`, `sort_order`).
`menu_items.category` es clave foránea a esta tabla. `translations jsonb`
(`{"en": {"name": "…"}}`, validado por `is_translations`) guarda el nombre
en otros idiomas; el seed carga el inglés. La web lee hoy los nombres de
`messages/*.json` (lista fija en código); la columna prepara las categorías
dinámicas (docs/20). Desde 6.1, `is_addon` (sale en «Agrégale») y
`reservation_only` (solo en reservas grandes); ver «El pedido guiado».

### `menu_items`
La carta. Lectura pública **solo de platos activos**. Restricción
`price_or_variants`: un plato tiene precio fijo **o** variantes con precio,
nunca ninguno de los dos. `(category, name)` único. `is_alcohol` marca las
bebidas que requieren aviso de mayoría de edad. `variants` sigue siendo
`jsonb` (candidata a normalizar cuando la carta lo requiera).
`translations jsonb` (`{"en": {"name", "description", "combo_description",
"availability_note"}}`, validado por `is_translations`: idioma con forma
`xx` o `xx-YY`, campos `snake_case`, textos de hasta 600 caracteres) guarda
los textos en otros idiomas; las columnas base son el español y el respaldo
cuando falta una traducción. Se edita desde el panel (docs/20). Desde la
fila 2.4, `translations_auto` dice qué traducción hizo el traductor y cuál
corrigió el dueño, y `translation_pending` qué plato espera al traductor
(sección «Traducción al guardar el plato»). Desde 6.1, `also_regular` y
`variant_title` (sección «El pedido guiado»). `description` y, desde B7,
`combo_description` llegan hasta 600 caracteres (`menu_items_desc_len`,
`menu_items_combo_len`). Desde D90 (migración `20261030040000`),
`target_batch` (el objetivo de producción) lo cambia el dueño o quien tiene
`inventory.manage`: el disparador `menu_items_target_guard` rechaza al
resto por REST (42501), también al crear un plato con objetivo.

### `menu_item_allergens`
Alérgenos por plato (N:M). Lectura pública. Se cambian solo con
`save_menu_item_allergens` (dueño o `menu.manage`, F-54): en una
transacción, validados y con el antes y el después en la bitácora. Nadie la
escribe directo por la API.

### `inventory_items`
Materia prima. `name` único (el autocompletado de compras depende de ello).
`quantity` y `min_quantity` en `numeric(12,3)`, nunca negativos. `image_url`
(H05b, 500 caracteres como máximo): foto del ingrediente en el bucket
`menu-images`, para la personalización por ingredientes (H28). Desde D90
(migración `20261030040000`), un insumo se archiva solo con `quantity` en 0
(`inventory_item_archive_guard` v2); archivado no se ajusta ni entra en una
receta nueva, y el inventario valorado lo deja fuera. Desde D117 (migración
`20261104120000`), `quantity` y `avg_cost` son la caché del **total del
negocio**: la suma de las sucursales (`inventory_stock`) y su promedio
ponderado; `min_quantity` es el mínimo del insumo, que vale para cada sucursal.

### `inventory_stock` (D117)
El stock de cada insumo en cada sucursal: clave `(inventory_item_id,
branch_id)`, `quantity numeric(12,3)` (nunca negativa), `avg_cost` (el costo
promedio de esa sucursal), `min_quantity` (el mínimo propio de la sucursal;
nulo = rige el del insumo) y `updated_at`. La escriben solo `inventory_apply`
(la única puerta), el alta de un insumo con stock (a la principal) y
`set_stock_minimum`; el guardián `inventory_quantity_guard` rechaza un
UPDATE de la cantidad o el promedio que no venga de ahí. RLS: lee la sesión que
ve el inventario de esa sucursal (`inventory_view_branches()`: el dueño, todas;
el personal, las de `inventory.view`, `inventory.manage` o `finance.view`);
nadie escribe por la API.

### `recipes`
Qué consume **una** unidad de cada plato. `quantity_needed numeric(12,3)`
(misma escala que el inventario para no acumular redondeos). Un plato sin
filas aquí no tiene control de stock (decisión D3).

### `purchases`
Compras de materia prima. `total` es **columna generada**. Desde D117,
`branch_id` (obligatoria; por omisión, la principal): la sucursal a cuyo stock
entra la compra y donde se asienta; las anteriores y las del hogar, la principal. `inventory_item_id`
enlaza con el ítem al que se sumó la compra (lo rellena `register_purchase`).
Desde H05 (migración `20261009210000`): `scope` (`restaurante` u `hogar`; una
compra del hogar nunca toca el inventario ni `daily_points`) y `stock_applied`
(si la compra sumó al inventario; `NULL` en las compras anteriores, porque no
se puede saber). Una compra no se borra: se anula con `void_purchase`
(R6b-2). Desde D89 (migración `20261030040000`), `register_purchase` v6
valida `purchased_at` (de hoy hacia atrás hasta el primer día del mes en
curso o 7 días, lo que sea más antiguo, en días de Quito; la bandera
`ojo.purchase_backfill` solo vale para las sesiones de mantenimiento) y, si
la compra va ligada a un insumo, su unidad; y deja `purchases.registered` en
la bitácora.

### `orders`
El pedido. `status` (cocina) y `payment_status` (pago) son **independientes**.
Todos los textos tienen longitud máxima; `billing_id` con formato de cédula/RUC;
`payment_receipt_url` debe ser una URL del bucket de este proyecto (`is_receipt_url`;
`attach_order_receipt` desde B6.1 y `create_order` desde F-85 exigen además que el archivo exista, sea
de la última hora y no esté en otro pedido ni pago: `receipt_claim` y `receipt_in_use`); una reserva exige
`reservation_at`. `stock_consumed` guarda lo descontado y `stock_restored_at`
si ya se devolvió (ver [03 · Pedidos](03-pedidos.md)). Desde la Fase 4:
`consent_version` / `consent_at` (consentimiento del cliente; NULL en pedidos
del admin y en los anteriores), `allergy_notes` (dato de salud, solo con
`health_consent_at`: lo exige el constraint `orders_allergy_needs_consent`) y
`anonymized_at` (cuándo se retiraron los datos de contacto). Desde H06b
(migración `20261010090000`): `client_ref` (clave de idempotencia que genera el
navegador; índice único parcial `orders_client_ref_key`: si la misma clave
llega dos veces, `create_order` devuelve el pedido existente; desde la
revisión de P2 de 3.3 no cambia por la API después de crear el pedido,
`orders_action_guard`), el teléfono se
guarda normalizado (solo dígitos, de 7 a 15), la dirección es obligatoria en
domicilio (constraint `orders_domicilio_address_chk`, creado `NOT VALID`
hasta revisar los datos viejos; los pedidos anonimizados quedan exentos) y
`paid_at` / `payment_verified_at` los fija el trigger
`trg_orders_payment_timestamps`, nunca el navegador. Desde H11a (migración
`20261010230000`): `created_by` guarda el admin que registró el pedido desde
el panel; en esos pedidos `customer_id` es NULL (el admin no es el cliente) y
en los del público `created_by` es NULL, para no duplicar el vínculo personal
que la anonimización limpia. La migración corrigió el historial a partir del
actor del evento `creado`. Desde H16 (migración `20261011080000`):
`loyalty_member_id` → `loyalty_members` (`on delete set null`); solo lo fija
`create_order` cuando el admin vincula a un miembro con el consentimiento
`cliente_frecuente` vigente y `module_clientes` encendido. Si no, se ignora.
Desde 2.3 (migración `20261015080000`): `state_changed_at`, cuándo cambió
por última vez el estado, el cobro o la forma de pago (la fija un disparador;
ver «Órdenes de hoy e historial»). Desde F-136 (migración `20261027450000`):
`service_charge`, el servicio en el local (restaurante y reserva), ya sumado
en `total`; sección «El 10 % de servicio va en el pedido». Desde D95
(migración `20261030110000`): `items_revision`, la revisión de los platos
(0 al nacer, no negativa), que sube el disparador `orders_items_revision_bump`
cada vez que cambia lo que la cocina prepara y que la tarjeta manda en la
precondición del paso de cocina; nadie la escribe por la API (sección «El
orden de la cocina en la base y la revisión de los platos»).

### `order_items`
Líneas con precio y nombre **congelados**. Cantidad 1–99. Desde 6.1, lo de
«Agrégale» es una línea hija (`parent_item_id`) y cada línea puede llevar
las alergias de quien la come (`allergens`); sección «El pedido guiado».
Desde D95, cada línea nueva o cambiada (salvo lo que es solo dinero:
`prepaid`, `unit_price`, `subtotal`) sube `orders.items_revision` de su
pedido (disparador `trg_order_items_revision`).

### `order_events`
Pista de auditoría con ocho eventos (la columna `event` es texto de 1 a 40
caracteres, `order_events_event_len`, sin una lista cerrada en la base): `creado` lo escribe
`create_order`; `estado`, `pago` y `metodo` (cambio de forma de pago,
G05b), el trigger `log_order_event` (con actor, fecha y de qué a qué);
`eliminado`, el trigger `log_order_delete`; `anonimizado`,
`anonymize_old_orders`; `ajuste`, las RPC que cambian las líneas o el stock
de un pedido (con su nota); y `comprobante`, `attach_order_receipt` cuando la
captura llega después (6.4). La lee el dueño y, desde G03, el personal con
`orders.view` de su sucursal (desde 2.3, solo los pedidos de la regla del día;
policy `order_events_select_admin_or_staff`). Nadie la escribe por la API:
desde D51 (`20261029110000`) `anon` y `authenticated` solo tienen SELECT; la
escriben los disparadores y las RPC `SECURITY DEFINER`.
Desde 3.4 suma `reason_code` (el motivo de la lista, `order_action_reasons`,
con CHECK de forma `^[a-z_]{1,40}$`), que con su nota en `note` escribe
`log_order_event` v4 solo cuando lo pone una RPC (revertir un cobro, desde
P4c con `decide_refund`; desde P4, cancelar y anular) con los GUC locales
`ojo.order_reason` y `ojo.order_reason_note`; un cambio por la API no los trae.
**Sin clave foránea a `orders` a propósito**: debe sobrevivir al borrado de la
fila que audita. Hoy `log_order_delete` guarda el nombre del cliente en `note`
y ninguna función LOPDP lo limpia: se corrige en H11 (hallazgo seguridad-bd-4
de `docs/26`).

### `receipt_cleanup_queue`
Rutas de comprobantes pendientes de borrar del bucket. La llenan
`delete_my_account`, `discard_receipt` y `anonymize_old_orders` (Supabase
prohíbe borrar objetos de Storage desde SQL) y, con `receipts_enqueue_orphans`,
las capturas que nadie usó en 24 horas: la llaman `receipts_pending` (la
limpieza diaria) y, desde F-367 (migración `20261030175000`),
`jobs_dispatch('receipt-cleanup')` antes de decidir si la despierta. Solo el
admin la lee y la procesa desde **Panel → Datos personales**, que borra los
archivos por la API y marca `processed_at` con `mark_receipts_removed`
(desde F-373, migración `20261030135000`: deja `data.receipts_removed` en la
bitácora); la Edge Function `receipt-cleanup` hace lo mismo cada día con
`receipts_mark_removed`. **Nadie la escribe por REST:** sin INSERT, UPDATE ni
DELETE para `public`, `anon` ni `authenticated`, y su única policy es de
lectura para el dueño (`receipt_cleanup_admin_select`); la escriben las
funciones `SECURITY DEFINER` y `service_role` (la Edge Function
`receipt-cleanup`). `anon` tampoco tiene SELECT desde D106 (F-374).

### `expenses`
Gastos recurrentes y únicos; `bill_day` para día de pago fijo. Ver
[05 · Finanzas](05-finanzas.md). Desde F-330 (migración `20261030040000`),
`expenses_amount_pos` pide `amount > 0`; y desde D91, `end_expense` v4 no
deja que el último día de un gasto del local mueva días de un mes que
Contabilidad ya cerró.

### `tenants`, `business_profile` y `business_hours` (H07)
`tenants` nace con una sola fila (DR12): `current_tenant_id()` la devuelve y
toda tabla nueva lleva `tenant_id default current_tenant_id()`; el alta de
negocios llega en H38. `business_profile` (una fila por negocio): nombre
comercial, razón social, RUC (13 dígitos, validado por `is_valid_billing_id`
en la RPC), dirección (línea, sector, ciudad, provincia, país, código),
`phones text[]` (de 1 a 3), WhatsApp, correo de privacidad, año de apertura,
redes, `lat`/`lng` (las dos o ninguna) y `hours_confirmed` (el horario solo
sale en el JSON-LD de Google cuando el dueño lo confirma). `business_hours`:
una fila por día (`weekday` 0 = domingo), `opens_at`/`closes_at` o `closed`.
Desde D123 (migración `20261104170000`) el horario manda en los pedidos y
las reservas de la web (ver «Los pedidos de la web, solo dentro del
horario»): un cierre igual o anterior a la apertura es del día siguiente y
sin ninguna fila no se frena nada. Desde D125 (migración `20261105100000`)
`business_hours_exceptions` guarda la decisión de un feriado (ver «Los
feriados, uno por uno»).
Las tres tablas tienen RLS: anon no las lee, el admin solo las lee por
policy y **nadie las escribe por REST** (`revoke insert, update, delete …
from authenticated`): la única escritura es `update_business_profile(jsonb)`,
que valida antes de castear; la web lee por `get_public_business_profile()`.
La fila del negocio se insertó en la migración `20261010190000` con lo que
ya era público en `lib/legal.ts`; `BUSINESS` queda como respaldo hasta H31b.

### `retention_runs` (H08)
Una fila por corrida de la conservación: `source` (`cron` o `manual`),
inicio y fin, `ok`, plazos usados, pedidos tocados, comprobantes encolados,
reservas sin contacto (`reservations_anonymized`, desde F-373; nula en las
corridas anteriores) y `error`. La escriben `run_scheduled_retention()` y, a través de ella,
`anonymize_old_orders`; el admin solo la lee (RLS); nadie la escribe por REST.

### `app_settings`
Configuración operativa clave/valor (solo admin), desde la Fase 1 del plan.
Claves de hoy (se cambian con la RPC `set_app_setting`, que desde H07 valida
cada clave y su valor con `validate_app_setting`; una clave desconocida o un
valor fuera de rango devuelve `invalid_input`). **Desde D55 (migración
`20261029170000`) solo por ahí:** `authenticated` solo la lee, y solo el
dueño (policy `app_settings_admin_select`); sin INSERT, UPDATE ni DELETE, un
PATCH, POST o DELETE de PostgREST da 42501 también al dueño. La escriben
`set_app_setting` y las funciones internas `SECURITY DEFINER` que guardan su
propia marca (`refresh_zone_daily_stats`), y `service_role` (pruebas):

- `rate_limits_disabled_until`: la suite de verificación pausa los límites de
  intentos con una fecha de caducidad; si vence o no existe, los límites rigen.
  Desde D79 (migración `20261029330000`) ponerle una fecha por
  `set_app_setting` pide la reautenticación fuerte y el motivo (volver a null,
  no): la suite la pausa escribiendo la fila con `service_role` y la reactiva
  con `set_app_setting` y null.
- `privacy_version` (H06b): versión vigente de la política de privacidad.
  `create_order` y `guard_profile` rechazan una aceptación anterior
  (`consent_outdated`) y, desde D81 (migración `20261029345000`), también una
  que no se publicó: solo vale la vigente. Debe coincidir con `PRIVACY_VERSION` de `lib/legal.ts`:
  lo comprueba `tests/unit/verificar-esquema-guard.test.ts` (con la última
  migración que la siembra) y la suite de verificación. H07 la expone en
  Configuración → Datos. Nació en `2026-10-09`; desde D122 (migración
  `20261104160000`) es `2026-11-04`, la que dice que los servidores están en
  Estados Unidos. La migración solo la avanza: no pisa una igual o posterior.
- `closed_on_holidays` (D123, `validate_app_setting` v23, booleano; sin la
  fila, apagado): encendido, la web no recibe pedidos ni reservas para un
  feriado nacional o del cantón de la sucursal (`is_holiday` con
  `holiday_scope`). Se cambia en Configuración → Negocio. Desde D125 es el
  valor por omisión: un feriado con su decisión en
  `business_hours_exceptions` sigue la suya.
- `abandoned_new_days` (3) y `abandoned_other_days` (7) (H06b, DR39): a partir
  de cuántos días `anonymize_old_orders` cancela un pedido que nadie cerró.
  Rango 1–60.
- `admin_mfa_required` (false) (H09, DR14): con `true`, `is_admin()` exige
  además que la sesión esté en nivel `aal2` (contraseña + código de la app).
  Se enciende desde Configuración → Seguridad solo con una app ya registrada;
  se apaga desde el panel o, si el dueño perdió el celular, desde el SQL
  Editor (`docs/08`). Solo acepta `true` o `false`. Desde D56 (migración
  `20261029180000`) apagarla, y también `staff_mfa_required`, pide la
  reautenticación fuerte y el motivo (`setting_needs_strong_auth` v2);
  encenderla no.
- `contact_retention_days` (90) y `billing_retention_years` (7) (H07): los
  plazos de conservación. `anonymize_old_orders` los lee de aquí cuando se
  llama sin argumentos (así lo hace el panel); `get_public_business_profile()`
  los expone para la política de privacidad. Rangos 30–3650 y 7–20 (el de
  facturación, de 1–20 a 7–20 desde F-368, migración `20261030130000`: el
  mínimo es el plazo legal de la factura, `docs/22` §2.8). Se editan
  en Configuración → Datos y retención. Desde D64 el de contacto también lo
  lee la tarea diaria `contact_retention_daily`, y el de facturación, la
  cédula de «Cobrar» (`billing_buyer_lookup` v2).
- `loyalty_consent_version` (fecha AAAA-MM-DD), `loyalty_window_months` (24,
  rango 6–36) y `mkt_k_min` (3, rango 3–20) (H16): versión del texto del
  consentimiento de clientes frecuentes, ventana del programa (DR23) y
  mínimo de personas para mostrar un número agregado (lo usan H19 y H20). Se
  editan en Configuración → Marketing.
- `order_sounds` (6.8): `{tones: {<estado>: <tono>}, voice}`, el tono de
  cada estado del seguimiento (`preparing`, `on_the_way`,
  `ready_for_pickup`, `delivered`, `cancelled` y `paid`; un id corto de la
  lista de fábrica o `ninguno`) y si una voz lo dice. Sin la clave suenan
  los de fábrica (`lib/order-sounds-pure.ts`). El público la lee solo con
  `get_order_sounds()`. Se edita en Configuración → Avisos.
- `demo_operacion_lote` (B5, **solo la base local**): el lote del sembrador
  de datos de prueba (`npm run demo:operacion`, `docs/08`): el rango, la
  semilla, el resumen y lo que el borrado necesita para dejar la base como
  estaba (el inventario, la numeración del SRI y los ajustes de libros y
  Activos de antes, los turnos y las cuentas y recetas que puso). La escribe
  el sembrador por `INSERT` directo como `postgres` (`set_app_setting` no la
  conoce y el panel no la toca; `trg_audit_app_setting` deja su fila) y la
  borra `--borrar`. Sin migración: en producción no existe.

### `rate_limits`
Contadores por `(scope, key, bucket)` para el límite de intentos en Postgres.
Sin policies: solo la escribe la función `SECURITY DEFINER` `rate_limit_hit`.
Se limpia sola (filas de más de un día).

### `payment_settings`
Una sola fila (`id = 1`) con los datos para transferencias: banco, tipo y
número de cuenta, titular, cédula del titular (opcional), correo y la bandera
`show_holder_id`. Solo el admin la lee; el público recibe lo
necesario por `get_payment_settings()`, que omite la cédula cuando
`show_holder_id = false`. Los datos bancarios **ya no viven en el código**
(hallazgos SEC-04 y DAT-04). Desde H07 se editan en Configuración → Pagos por
`update_payment_settings(jsonb)` (DR11: con una cuenta personal, `show_holder_id`
apagado). Desde D55 (migración `20261029170000`) **solo por las RPC**:
`authenticated` solo la lee (policy `payment_settings_admin_select`, el
dueño) y no tiene INSERT, UPDATE ni DELETE; antes, con la policy FOR ALL, un
PATCH directo cambiaba la cuenta sin la validación de la RPC (F-335). Desde
1.7 (migración `20261015050000`) la misma fila guarda las formas de pago que
la web ofrece al público: `card_on_site` (tarjeta en el
local, con el datáfono, para la mesa y para llevar; nace en `true`),
`cash_on_pickup` (efectivo al retirar; `false`) y `cash_on_delivery`
(efectivo contra entrega; `false`). El público las lee con
`get_payment_options()` y el dueño las cambia con
`update_payment_options(jsonb)`; las aplica `create_order` (`docs/03`,
«Formas de pago del público»). Desde D82 (migración `20261029345000`), que la
fila exista es lo que dice que hay cuenta para transferir: sin ella
`get_payment_options` da `transfer = false`, la web no ofrece la
transferencia y `create_order` y `create_reservation` se la rechazan al
público.

> La tabla `reservations` del esquema anterior **se eliminó**: ningún archivo
> la usaba; las reservas son `orders` con `order_type = 'reserva'`.

## Seguridad: RLS

Todas las tablas tienen RLS. Las policies usan `(select auth.uid())` y
`(select public.is_admin())` para evaluarse una vez por consulta.

| Tabla | anon | cliente | admin |
| --- | --- | --- | --- |
| `menu_categories` | leer | leer | todo |
| `menu_item_allergens` | leer | leer | leer (cambiarlos, solo con `save_menu_item_allergens`, F-54) |
| `menu_items` | leer activos | leer activos | todo |
| `profiles` | — (sin privilegio desde D106) | leer/editar el suyo (rol y correo protegidos por trigger) | leer, editar y borrar (crear solo `handle_new_user` y `ensure_my_profile`, F-238) |
| `orders` | — (sin ningún privilegio desde D51) | leer los suyos | leer; por la API cambiar **solo `status`** (D51); crear solo con `create_order`; no borrar |
| `order_items` | — (sin privilegio desde D106) | leer los suyos | leer (las líneas las cambian solo las RPC, F-45) |
| `order_events` | — (sin privilegio desde D106) | — | leer (nadie la escribe por la API desde D51) |
| `inventory_items`, `recipes`, `purchases`, `expenses`, `receipt_cleanup_queue` | — (sin privilegio desde D106) | — | todo |
| `inventory_stock` (D117) | — | — | leer (la escriben solo las funciones del inventario) |
| `app_settings`, `payment_settings` | — | — | leer; escribir solo por RPC (`set_app_setting`, `update_payment_settings`, `update_payment_options`; D55). El público usa `get_payment_settings()` y, desde 1.7, `get_payment_options()` |
| `tenants`, `business_profile`, `business_hours` | — (el público usa `get_public_business_profile()` y `current_tenant_id()`) | — | leer; escribir solo por `update_business_profile()` |
| `business_hours_exceptions` (D125) | — | — | leer; escribir solo por `save_holiday_hours()` |
| `retention_runs` | — | — | leer (la escribe `run_scheduled_retention()`) |
| `rate_limits` | — | — | — (solo funciones `SECURITY DEFINER`) |

**El personal (G03) no tiene columna en la tabla:** lee y escribe según sus
permisos, sucursal por sucursal. Con `orders.view` lee los pedidos, sus líneas
y su pista (`order_events`) de su sucursal, dentro de la regla del día (2.3);
con `orders.update_status` (y `orders.view`, porque el UPDATE solo alcanza
las filas que ve) cambia el estado por la policy
`orders_update_admin_or_staff`, que también admite a quien tiene
`payments.confirm`: `orders_staff_guard` pide `orders.update_status` para el
estado, y desde D51 el estado es lo único que se cambia por la API (el cobro
va por sus RPC). Las tablas de gastos, compras, inventario, recetas y carta
tienen policies «por permiso» (DR34): `expenses`, leer las del
restaurante con `finance.view` o `expenses.manage` y crearlas con
`expenses.manage`; `purchases`, leer las del restaurante con `finance.view`,
`expenses.manage`, `inventory.view` o `inventory.manage`; `inventory_items`,
leer con `inventory.view`, `inventory.manage`, `finance.view`, `menu.manage` o
`expenses.manage`, y crear y cambiar con `inventory.manage`; `recipes`, leer
con `inventory.view`, `inventory.manage` o `finance.view`; `menu_items`, leer,
crear y cambiar con `menu.manage`; y `menu_categories`, cambiar con
`menu.manage`. Lo del hogar queda solo del dueño.

**Nadie inserta pedidos directamente**: la única vía es `create_order`. Desde
la revisión de P2 de 3.3 (migración `20261016020000`) tampoco el dueño: sin
policy de INSERT y sin el privilegio para `anon` y `authenticated`.

**Por la API, a un pedido solo se le cambia el estado** (D51, migración
`20261029110000`): `authenticated` tiene UPDATE solo en `orders.status`
(privilegio por columna) y `anon`, ningún privilegio sobre `orders`. Un PATCH
de cualquier otra columna da 42501 «permission denied for table orders» a
todos, también al dueño; lo demás lo escriben las RPC `SECURITY DEFINER`
(«Por la API solo cambia el estado de un pedido», abajo).

**Nadie crea perfiles directamente** (F-238, migración `20261028016000`): los
crean `handle_new_user` al registrarse y `ensure_my_profile` si faltó, siempre
con el correo de Auth. Igual que con los pedidos, sin policy de INSERT y sin
el privilegio para `anon` y `authenticated`, también para el dueño.

**`anon` no escribe ninguna tabla** (D55, F-350, migración `20261029170000`):
sin INSERT, UPDATE ni DELETE en ninguna tabla ni vista de `public`; la web
escribe solo por funciones `SECURITY DEFINER` (`create_order`,
`discard_receipt`, `reserve_receipt_upload`…). Hasta ahí siete tablas
(`expenses`, `inventory_items`, `menu_categories`, `menu_items`, `profiles`,
`receipt_cleanup_queue`, `recipes`) se los daban y solo la RLS los frenaba.
SELECT se queda y lo gobierna la RLS de cada tabla. Los privilegios por
omisión de `postgres` en `public` tampoco se los dan a las tablas nuevas
(como `20261027200000` con TRUNCATE y compañía); `verify:privileges` falla si
una tabla nace sin RLS, si `anon` puede escribir una tabla o si esos
privilegios por omisión vuelven a darle escritura. Desde D106 (migración
`20261030170000`) `anon` no tiene nada sobre las secuencias de `public` ni
SELECT en una tabla que ninguna policy de lectura le abre (eran 8, con cero
filas por la RLS), y los privilegios por omisión tampoco se los dan a lo
nuevo: una tabla que lee la web nace con su policy para `anon` y `grant
select … to anon`.

El personal (G03) lee `orders` y sus hijas de su sucursal con `orders.view`;
desde 2.3, sin `orders.history` solo lo de hoy, lo abierto y las reservas que
vienen (`order_visible_without_history`, «Órdenes de hoy e historial»).
Desde B6.6 las policies ya no tienen el brazo de `orders.history`: el
historial completo se lee por la vista **`order_history`** (solo sus
columnas, sin contacto; solo lectura), y la fila entera de un pedido viejo la
lee solo el dueño («Las decisiones chicas del flujo»).

## Funciones (RPC)

| Función | Quién | Qué hace |
| --- | --- | --- |
| `create_order(jsonb, jsonb)` | anon, authenticated | Crea pedidos: valida, recalcula precios, reserva stock. Límites: 10 intentos/min y 40/h por IP, 10/h por teléfono, 5 pedidos sin pagar por teléfono en 24 h y, desde H06b, un tope global de 120 pedidos públicos por 10 minutos (ninguno aplica al admin). Idempotente por `client_ref`; exige teléfono (7–15 dígitos) en domicilio y reserva, dirección en domicilio, reserva a menos de 90 días, correo de factura válido y la versión vigente de la política (`consent_outdated`; desde D81, ni una anterior ni una que no se publicó). Desde 1.7, al público solo le acepta las formas de pago que la web ofrece para su tipo (`payment_not_allowed`) y la transferencia con comprobante (`receipt_required`); desde D82, la transferencia solo con la cuenta guardada |
| `order_hours_status(jsonb)` | anon, authenticated | D123: el horario de una sucursal para la web y el panel, solo lectura. `p = {branch_id?, at?}` (sin `branch_id`, la principal; el público solo una abierta con `web_orders`, el personal cualquiera abierta; `at` de ahora a 90 días, validado antes de castear). Devuelve `{ok, branch_id, at, state: open \| closed \| no_hours, closes_at, next_open_at, reason, day}` o `invalid_input`. La regla la aplican `create_order` y `create_reservation` |
| `branch_hours_state(uuid, timestamptz)` / `order_hours_check(uuid, timestamptz, boolean)` | — (internas, sin EXECUTE para public, anon ni authenticated) | D123: si la sucursal atiende en un instante (hora de Quito, franjas que pasan la medianoche, feriados con `closed_on_holidays`) y el rechazo `closed_now` o `reservation_closed` con su mensaje y `next_open_at`. Las leen `create_order`, `create_reservation` y `order_hours_status`. Desde D125, `branch_hours_state` v2 toma la decisión de cada feriado (`business_hours_exceptions`) antes que `closed_on_holidays` |
| `menu_weekdays_text(smallint[])` | — (interna, sin EXECUTE para public, anon ni authenticated) | D126: los días de `available_weekdays` como se dicen, de lunes a domingo («los sábados y domingos», «todos los días»), para el mensaje `item_not_on_day` de `create_order` |
| `holiday_hours_list()` | admin (`is_admin()` dentro; EXECUTE solo para authenticated) | D125: los feriados de los próximos 12 meses del calendario de las sucursales abiertas, con la decisión de cada uno (`mode` default, open o closed, sus horas, lo que pasa ese día y el horario de ese día de la semana), `default_closed` y `calendar_missing_from` (el primer día sin el calendario cargado) |
| `save_holiday_hours(jsonb)` | admin (`is_admin()` dentro; EXECUTE solo para authenticated) | D125: la decisión de un feriado, `{day, mode: default \| open \| closed, opens, closes, note}`. Solo un feriado del calendario de alguna sucursal abierta, de hoy a 12 meses; valida la fecha y las horas antes de castear; `default` borra la fila; deja `config.holiday_hours_saved` con el antes |
| `track_orders_v2(uuid[])` | anon, authenticated | Seguimiento público por link (H06b): `{ok:true, orders}` con solo campos seguros; máx. 20 ids; 60 consultas/min por IP → `{ok:false, error:'rate_limited'}`. Responde a quien tenga el uuid, sin permiso (no pasa por la regla de 2.3); desde B6.6, solo pedidos de los últimos 30 días (una reserva, desde su fecha). `track_orders(uuid[])` (devuelve `[]` al superar el límite) existe todavía, pero desde la revisión de 2.3 sin EXECUTE para anon ni authenticated: ya nada la llamaba |
| `get_payment_settings()` | anon, authenticated | Datos para transferir; omite la cédula del titular si `show_holder_id = false` |
| `get_payment_options()` | anon, authenticated | 1.7: `{card_on_site, cash_on_pickup, cash_on_delivery}` de `payment_settings`; sin fila, los valores por defecto (`true`, `false`, `false`). Lo que la web ofrece al público; `create_order` la usa para decidir. Después suma `invoicing_on`, `final_consumer_cap`, `card_online`, `service_charge_pct` y, desde D82, `transfer` (si hay cuenta guardada) |
| `discard_receipt(text)` | anon, authenticated | Encola en `receipt_cleanup_queue` un comprobante subido cuyo pedido fue rechazado por `create_order` (solo rutas del bucket, que existan en Storage —`not_found` si no, H06b—, no referenciadas por ningún pedido, 20/min por IP) |
| `set_app_setting(text, jsonb)` | admin | Cambia una clave de `app_settings`; desde H07 valida clave y valor con `validate_app_setting` (interna). Desde D55, la única escritura de la tabla por la API |
| `get_public_business_profile()` | anon, authenticated | Datos públicos del negocio (H07): nombre, razón social y RUC, dirección, teléfonos, WhatsApp, correo de privacidad, año, redes, ubicación, horario, plazos de conservación y versión de la política. Lista blanca de campos |
| `update_business_profile(jsonb)` | admin | Única escritura de `business_profile` y `business_hours`: valida textos, RUC (13 dígitos + algoritmo), teléfonos (7–15 dígitos), correo, año, enlaces https, coordenadas y los siete días del horario |
| `update_payment_settings(jsonb)` | admin | Escribe la cuenta de `payment_settings` (desde D55, con `update_payment_options`, lo único que la escribe por la API): banco, tipo, número (6–20 dígitos), titular, cédula o RUC válidos, correo y `show_holder_id`. Desde D56 (v2), cambiar banco, tipo, número, titular o cédula de una cuenta ya guardada pide `reason` (3–300) y `recent_strong_auth()` (`reauth_required`) y deja `config.payment_account_changed` enmascarado; el correo y `show_holder_id`, no. Desde D97 (v3, `20261030130000`) también la primera cuenta, con `first: true` y `from` nulo en la bitácora |
| `update_payment_options(jsonb)` | admin | 1.7: enciende o apaga `card_on_site`, `cash_on_pickup` y `cash_on_delivery` (solo las claves que lleguen, cada una `true` o `false`; cualquier otra clave o valor → `invalid_input`). Sin la fila de la cuenta responde `not_configured`; si sale bien devuelve las tres como quedaron |
| `current_tenant_id()` | anon, authenticated | Negocio actual (DR12); lo evalúan los DEFAULT y las policies con el rol que escribe |
| `request_ip_headers()` | admin | Diagnóstico (H06b, DR41): devuelve las cabeceras de IP de la propia petición y lo que `client_ip()` resolvió, para confirmar en producción qué cabecera llega |
| `rate_limit_hit(text, text, int, int)` / `rate_limits_active()` / `client_ip()` | internas, sin grant público | Límite de intentos por ventana. Desde H06b `client_ip()` toma la IP que pone el proxy, no la que escribe el cliente: `cf-connecting-ip` (Cloudflare), luego `x-real-ip`, luego el **último** valor de `x-forwarded-for`, si no `unknown` |
| `register_purchase(jsonb, bool)` | admin | Compra + suma relativa al inventario en una transacción; con `scope = 'hogar'` nunca toca el inventario (H05). Desde D128 (v8), en la unidad de compra del insumo suma la cantidad por `purchase_factor` al precio entre el factor, y congela el factor en `purchases.stock_factor` |
| `delete_purchase(uuid)` | interna (R6b-2) | Ya no es de la API: queda para el mantenimiento. Las compras se anulan con `void_purchase` |
| `void_purchase(uuid, text)` | admin, `expenses.manage` o `inventory.manage` (DR34; el hogar, solo el dueño) | R6b-2: anula una compra con su motivo; devuelve su stock como compra en negativo (sin bajar de 0), desde D58 al precio de la compra y deshaciendo su aporte al costo promedio, y deja «purchases.voided» en la bitácora |
| `void_expense(uuid, text)` / `end_expense(uuid, date)` | admin o `expenses.manage` (DR34; el hogar, solo el dueño) | R6b-2: anula un gasto fijo con su motivo, o fija su último día. Las dos dejan el `scope` del gasto en la bitácora (`end_expense`, desde D60) |
| `mkt_archive_query(uuid, bool)` | admin | R6b-2: archiva o restaura una consulta guardada del explorador |
| `household_purchase_totals(date, date)` | admin | Compras del hogar por día (zona Ecuador), para la meta personal de finanzas. Solo el dueño (F-150); a los demás, vacía |
| `set_recipe(uuid, int, jsonb)` | admin | Receta completa de un plato en una transacción |
| `daily_points(date, date)` | admin, `finance.view` o `expenses.manage` (por dentro) | Por día (zona Ecuador), agregados en SQL: ingresos sin el 10 % por el día de la venta, lo cobrado de ellos (con lo que ya pagó el anticipo de las cuentas sin cobrar, D71), las compras **del restaurante**, los pedidos, el IVA incluido (D72, `finance_vat_between`) y la nómina aprobada o cerrada del mes prorrateada por día (D72; solo con `finance_guard`: con `expenses.manage` sola llega en 0). Migración `20261029290000` |
| `orders_kpis()` | el dueño u `orders.view` (por dentro) | D50 (F-260, `20261029120000`): las cifras de la cabecera de Órdenes, día calendario de Quito. Conteos (`active`, `unpaid`, `paid_count_today`) de lo que la lista deja ver; con `finance_guard`, `sales_today` (la de `daily_points`) y `collected_today` (la de `finance_cashflow` más el 10 %; desde D73, `20261029290000`, también lo cobrado hoy que después se devolvió, con `order_cash_collected` y `order_service_collected`), si no null. El cliente y los demás, `forbidden` |
| `finance_sales_heatmap(text, text, jsonb)` | el dueño o `finance.view` (por dentro, `finance_guard`) | D49 (`20261030010000`): Finanzas → Cuándo vendo. Las ventas sin el 10 % (`order_net_sale`) por día de la semana de Quito × hora de la venta (`order_sale_at`), con `orders`, `avg_ticket`, `weeks` (cuántas veces cae ese día en el rango) y `per_week`; filtros `branch_id`, `order_type` y `channel` (`orders.channel`); `hours` del horario del negocio y `branches` para el filtro; hasta 400 días; `invalid_input` con su mensaje. La suma de sus celdas es la de `daily_points` (`revenue`). El cliente y los demás, `forbidden` |
| `finance_range_breakdown(date, date)` | el dueño o `finance.view` (por dentro, `finance_guard`, desde DR34: `20261027600000`) | Modal de desglose de Finanzas (H31a, `20261011180000`): ingresos, pedidos, reparto por tipo y por forma de pago y compras de stock del rango, con la misma definición que `daily_points`; máximo 400 días (`MAX_RANGE_DAYS`); `{ok:false, error, message}` ante cualquier rechazo |
| `finance_day_detail(date)` | el dueño o `finance.view` (por dentro, `finance_guard`, desde DR34: `20261027600000`) | Modal del día (H31a): cada pedido no cancelado (hora, nombre, mesa, tipo, pago, estado y total; sin teléfono, dirección, factura ni alergias) y las compras del restaurante |
| `export_my_data()` | cliente | Acceso y portabilidad: su cuenta (correo, alta, último ingreso), perfil, pedidos con ítems y eventos de auditoría (LOPDP). Se descarga desde **Mi cuenta** |
| `delete_my_account()` | cliente | Anonimiza sus pedidos (también alergias y notas por ítem), encola el borrado de sus comprobantes y elimina su cuenta (LOPDP). Se ejecuta desde **Mi cuenta** |
| `ensure_my_profile()` | cliente | F-238 (`20261028016000`): crea el perfil que le falta a la propia cuenta si `handle_new_user` no pudo (como `cliente`, con el correo de Auth); si ya existe no cambia nada. `{ok:true, created}`. Un correo que ya está en otro perfil o de más de 254 caracteres choca igual: `internal_error` con WARNING y la cuenta sigue sin perfil. La llama `/mis-pedidos` cuando no encuentra el perfil |
| `anonymize_old_orders(int, int)` | admin | Botón «Aplicar ahora» (**Panel → Datos personales**): exige admin y delega en `run_scheduled_retention('manual', …)`. Sin argumentos usa los plazos de Configuración |
| `run_scheduled_retention(text, int, int)` | interna, sin grant público | La política de conservación en un solo lugar (H08): cancela abandonados (DR39), retira el contacto a los N días, la facturación a los N años, encola comprobantes y registra la corrida en `retention_runs`. La llama el job `retention-monthly` de pg_cron como `postgres`. Desde la v15 (D63, `20261029240000`) el contacto lo retira `anonymize_expired_contact`; desde la v16 (F-373, `20261030135000`) la fila y el JSON cuentan también las reservas que perdieron el contacto (`reservations_anonymized`) |
| `anonymize_expired_contact(int, text)` | interna, sin grant público | D63 (F-273): la regla única del contacto vencido. A los N días del pedido, **cerrado o no** (la cuenta de una reserva abierta, también desde su fecha), retira teléfono, dirección, referencia, notas, alergias y su permiso, el comprobante (a la cola), las alergias y notas de las líneas y los motivos escritos a mano; quedan montos, fechas, estado y cobro. Lo abierto que la regla de los abandonados todavía anula sola (nuevo sin cobrar ni comprobante fuera de una reserva; en la cocina sin cobrar ni anticipo) espera esa anulación, que no toca lo anonimizado. La llaman `run_scheduled_retention` y `contact_retention_daily`; con un plazo menor que 30 días lanza `22023` |
| `contact_retention_daily()` | interna, sin grant público | D64 (F-274): la tarea `contact-retention-daily` (cada día, 03:15 de Quito). Avisa por negocio, una vez al día, de los cobrados de días pasados que nadie marcó «Entregado» y corre `anonymize_expired_contact` con el plazo de Configuración. `{ok, contact_anonymized, receipts_queued, paid_open_notified}` |
| `get_retention_status()` | admin | Última corrida, comprobantes en cola y si el job mensual existe (Configuración → Datos) |
| `mark_receipts_removed(bigint[])` | admin | F-373 (`20261030135000`): marca como borrados del bucket de 1 a 200 comprobantes de la cola (Panel → Datos personales, después de borrarlos por la API de Storage) y deja `data.receipts_removed`; `{ok, marked}`. La única escritura de `receipt_cleanup_queue` por la API |
| `is_valid_cedula(text)` / `is_valid_billing_id(text)` / `ruc_mod11_ok(text, int[])` | internas, sin grant público | Cédula por módulo 10; RUC solo por formato (13 dígitos, establecimiento distinto de 000) desde `20261009200000`, porque el SRI no publica algoritmo para sociedades ni extranjeros (`docs/22` §2.4). `ruc_mod11_ok` quedó sin uso y no se borra. Las usan `create_order`, `guard_profile` y `handle_new_user` |
| `is_receipt_url(text)` / `app_storage_host()` | authenticated (sin anon desde `20261010150000`) | Único lugar con el host del proyecto; validan que un comprobante sea del bucket propio. Desde D122 (`20261104160000`) el host es el de `pbfzrteqrbbbzzordvgp`, con los mismos atributos (`sql`, `immutable`) y permisos; en la pila local lo cambian `app-local.mjs host-local` y `respaldar-local.mjs --restaurar`. Los evalúa el CHECK `orders_receipt_url_fmt` con el rol de quien escribe la fila (el admin), por eso conservan EXECUTE para `authenticated` |
| `is_translations(jsonb)` | anon, authenticated (`immutable`) | Valida la forma de `translations` en `menu_items` y `menu_categories` (constraint `*_translations_shape`, corre con el rol que escribe) |
| `is_admin()` | anon, authenticated | `SECURITY DEFINER` para evitar recursión de RLS; la evalúan las policies con el rol que consulta. Desde H09: con `app_settings.admin_mfa_required = true` solo es verdadero si `auth.jwt()->>'aal'` es `aal2`; así la base entera (policies y RPC) rechaza a un admin que no puso el código, no solo el panel |
| `receipt_path(text)`, `try_uuid/try_int/try_numeric/try_timestamptz` | internas, sin grant público (`20261010150000`) | Ruta del objeto a partir de la URL; conversión segura: NULL en vez de excepción. Solo las llaman funciones `SECURITY DEFINER` |

Toda función `SECURITY DEFINER` fija `search_path = public` y hace
`revoke all … from public` + `grant` explícito. **Supabase concede EXECUTE a
`anon` y `authenticated` sobre toda función nueva de `public`**, así que
revocar a `public` no basta: desde la migración `20261009170000` las
funciones internas (`rate_limit_hit`, `rate_limits_active`, `client_ip`, los
validadores de cédula/RUC) no las ejecuta ni anon ni authenticated, y las RPC
que exigen sesión no las ejecuta anon. `is_admin()` sí conserva el permiso:
la evalúan las policies de RLS como el usuario que consulta.

Desde H06c la lista completa de **quién ejecuta qué** vive en
`scripts/funciones-publicas.json` (regla S12 de `docs/00`): la CI la compara
con el catálogo real (`scripts/verificar-privilegios.mjs`, con
`has_function_privilege`) y con las migraciones y la matriz rol × función del
script de verificación (`tests/unit/funciones-publicas.test.ts`). Al
escribirla aparecieron siete helpers puros que seguían abiertos a anon y
authenticated; la migración `20261010150000` les retiró EXECUTE, salvo a los
dos que evalúa el CHECK de `orders` (solo pierden anon). Desde F-85,
`tests/unit/tipos-de-la-base.test.ts` comprueba sin base que
`lib/database.types.ts` nombra las mismas funciones que la lista (el
generador de tipos también lista las internas).

### Marketing (H11, migración `20261011000000`)

Sin tablas nuevas. Cinco RPC `SECURITY DEFINER` que exigen `is_admin()` y
devuelven `{ok:true, data}` o `{ok:false, error, message}`:
`mkt_sales_by_item`, `mkt_sales_heatmap`, `mkt_weekday_patterns`,
`mkt_item_affinity` (todas `(p_from text, p_to text, p_filters jsonb)`) y
`mkt_prep_suggestion(p_date text)`. Qué cuenta como venta se define una
sola vez en la interna `mkt_orders` (pedidos no cancelados por fecha de
creación en America/Guayaquil, como `daily_points`); el canal es «local» si
`created_by` no es nulo. `mkt_filters_error` valida fechas (rango ≤ 400
días) y filtros antes de castear; `try_date` es el helper de fecha. Ninguna
lee ni devuelve `billing_*` ni datos de contacto (prueba unitaria). Las
claves `prep_window_weeks` (2–26) y `prep_percentile` (50–95) de
`app_settings` parametrizan la sugerencia de preparación
(Configuración → Operación).

### Explorador de consultas (H12, migración `20261011020000`)

`mkt_explore(p_from, p_to, p_dimensions text[], p_metrics text[], p_filters)`
arma la consulta con una **lista blanca**: cada dimensión (`day`, `week`,
`month`, `weekday`, `hour`, `item`, `category`, `order_type`, `channel`) y
cada métrica (`orders`, `units`, `revenue`, `avg_ticket`) se traduce a una
expresión SQL fija escrita en la función; el texto del usuario se compara
contra la lista y, si no está, `invalid_input` (también «persona», «sector»,
`billing_id` o una inyección). Los filtros pasan por `mkt_filters_error` y
los parámetros viajan con `USING`. Límites: 3 dimensiones, 4 métricas, 400
días y 500 filas (`truncated`). Devuelve `{ok, data:[{<dimensión>…,
<métrica>…}], dimensions, metrics, truncated, sample}`; las filas van por la
primera dimensión si es de tiempo y, si no, por la primera métrica.
`mkt_explore_error` (interna) valida dimensiones y métricas; la prueba
unitaria `explorer-pure.test.ts` comprueba que la lista del navegador es la
misma. `revenue` es la suma de las líneas (`order_items.subtotal`), igual al
total del pedido mientras no se cobre envío.

`mkt_saved_queries` guarda consultas con nombre (`name` único por negocio sin
distinguir mayúsculas, fechas opcionales, `dimensions`, `metrics`, `filters`;
RLS: el admin lee y borra; anon nada; **insertar y editar solo por**
`mkt_save_query`, que valida igual que `mkt_explore` y limita a 50 por
negocio, con `duplicate_name` y `too_many`). `tenant_id` por defecto (DR12).

### Interruptores por módulo (H14, migración `20261011040000`)

`module_switches` (`tenant_id`, `key`, `enabled`, `updated_at`,
`updated_by`): un interruptor por módulo y por negocio (regla 13) para
`module_mapa`, `module_clientes`, `module_envios`, `module_facturacion` y
`module_personalizacion`; nacen **apagados** y cada fase enciende el suyo al
cerrar. RLS: el admin solo lee; **nadie escribe por REST**: la única
escritura es `set_module_switch(key, enabled)` (admin, lista cerrada de
claves; desde 2.5 no apaga `module_facturacion` mientras haya comprobantes
de producción en cola para el SRI: `invalid_state`). `get_module_switches()` (anon y authenticated) devuelve solo los
booleanos para la web y el panel. `is_module_enabled(key)` es interna
(revocada a anon y authenticated): las RPC de cada módulo la consultan y
responden `{ok:false, error:'module_disabled'}` si está apagado. La misma
migración pasa el bucket `payment-receipts` a **privado** (D17 cerrada).

### Ubicación de entrega (H15a, migraciones `20261011060000` y `20261011060100`)

**PostGIS** instalado en el esquema `extensions`. `delivery_zones`: las 65
parroquias del DMQ (DR18; 32 urbanas y 33 rurales) desde OpenStreetMap
(ODbL, `supabase/data/`), con `code` (`relation/<id>`), `name`, `kind`,
`active` (cobertura) y `geom` (`MultiPolygon`, 4326, índice GiST); solo el
admin la lee; se carga por migración. `order_delivery`: una fila por pedido a
domicilio con ubicación (`order_id` pk → `orders` en cascada), `lat` y `lng`
redondeadas a 4 decimales (~11 m, las dos o ninguna), `source`
(`gps`/`pin`/`search`), `accuracy_m`, `zone_id`, `cell_id` (celda de 0,005°,
~550 m), `distance_km` (si el dueño cargó el pin del local) y
`coords_cleared_at`. RLS: el admin y el personal con `orders.view` en la
sucursal leen (hasta D76, también el titular del pedido; desde F-275 el
titular recibe su entrega, sin el motorizado ni su costo, por
`export_my_data`); nadie escribe por REST (la escribe `create_order`). `delivery_location_info`
(interna) valida y ubica un punto; `delivery_zone_for` (anon y authenticated,
detrás de `module_mapa`, 60 consultas por minuto por IP) devuelve solo el
nombre de la zona y la distancia para el mapa del checkout (H15b).
`clear_old_delivery_coords` (interna) borra las coordenadas pasados
`contact_retention_days`; la llama el job `delivery-coords-daily` de pg_cron
(03:30 de Ecuador). `export_my_data` incluye la entrega de cada pedido.

### Clientes frecuentes (H16, migración `20261011080000`)

Todo detrás de `module_clientes`, que sigue **apagado** hasta H18 (política
v2). `customer_consents`: consentimientos opcionales por finalidad
(`cliente_frecuente` o `contacto_promociones`); el titular es una cuenta
(`profile_id`) o un miembro del local (`member_id`), nunca los dos;
`text_version`, `granted_at` (hora del servidor), `withdrawn_at`, `channel`
(`web` o `local`) y `recorded_by`. Una finalidad vigente por titular (índices
únicos parciales). **Solo se agregan filas:** el trigger
`trg_customer_consents_guard` rechaza cualquier cambio salvo `withdrawn_at`,
una sola vez y solo desde la RPC de retiro (marca `app.consent_withdraw` de la
transacción), y rechaza el borrado directo; deja pasar las cascadas de la base
(borrar la cuenta, el miembro, o `recorded_by` a null al borrar un admin).
`loyalty_members`: miembros del programa registrados en el local, con
`name`, `cedula_hmac` (HMAC-SHA256 de la cédula del programa con la clave
`loyalty_hmac_key` de **Supabase Vault**, que la migración genera en la base),
`cedula_last3` (para mostrarla enmascarada), `recorded_by` y `withdrawn_at`.
Ninguna función ni pantalla de la app devuelve esa clave: sale de la base solo
dentro de los respaldos, cifrada con age (R38, F-185, `docs/08`), salvo las
carpetas de antes de publicar que quedaron en claro en la laptop hasta el
28-oct (F-234). Quién más la puede leer (la llave privada de age, la URL de la
base) y cuándo se rota está en `docs/30` §8.2.
La cédula del programa **nunca se guarda en
claro** ni se cruza con `billing_id` o `profiles.cedula`. RLS de las dos
tablas: el titular lee sus consentimientos, el admin lee todo; nadie escribe
por REST. RPC: `set_my_consent(purpose, granted)` (cuenta con sesión; dar
exige el módulo, retirar se puede siempre), `register_loyalty_member` (admin,
módulo encendido, cédula válida y formulario firmado),
`find_loyalty_member(cedula)` (admin; devuelve el miembro enmascarado solo con
el consentimiento vigente) y `withdraw_member_consent(member_id, purpose)`
(admin; retirar el programa desvincula sus pedidos al momento). Internas:
`loyalty_cedula_hmac` y `unlink_old_loyalty`, que desvincula los pedidos más
viejos que `loyalty_window_months`; la llaman el job `loyalty-unlink-daily`
(03:45 de Ecuador) y `anonymize_old_orders`. El registro web manda las dos
casillas en los metadatos del signUp (`loyalty_optin`, `promotions_optin`):
`strip_auth_user_metadata` las quita de Auth y `handle_new_user` las convierte
en consentimientos. `export_my_data` incluye los consentimientos de la cuenta;
`delete_my_account` los borra en cascada. El guardián como postgres se prueba
en la CI con `scripts/sql/verificar-guardian-consentimientos.sql`.

### Envíos asistidos (H17, migración `20261011100000`)

Todo detrás de `module_envios`, que sigue **apagado** hasta publicar la
política v1.1 y la prueba del dueño. `delivery_drivers`: motorizados de
confianza (DR20) con `alias`, `phone` (solo dígitos, único por negocio),
`active`, `permission_at` (cuándo el admin confirmó su permiso),
`deactivated_at` (`active` y `deactivated_at` van juntos por CHECK),
`created_by`. RLS: solo el admin lee; nadie escribe por REST. Columnas nuevas
en `order_delivery`: `driver_id` (→ `delivery_drivers`, `on delete set
null`), `dispatched_at`, `delivered_at`, `driver_cost` (0–1000) y
`driver_paid_at`; `source` deja de ser obligatoria cuando no hay coordenadas
(un pedido sin pin también se despacha). RPC (admin): `save_delivery_driver(p)`
(alta con permiso o edición), `set_driver_active(id, active)` (desactivar se
puede siempre), `dispatch_order`, `mark_driver_paid` y `delivery_costs(from,
to)` (costo, pagado, pendiente y por motorizado; no cambia `daily_points`).
Desde D94 (F-268, migración `20261030105000`) `dispatch_order` no pisa un
viaje registrado (`invalid_state` con el motorizado) y deja
`orders.dispatched` en la bitácora, y `mark_driver_paid` deja
`orders.driver_paid` u `orders.driver_unpaid`.
Interna: `purge_inactive_drivers`, que borra los desactivados hace más de
`driver_retention_days` (30, provisional hasta la revisión LOPDP); la llama el
job `delivery-drivers-daily` (03:50 de Ecuador). `clear_delivery_on_anonymize`
ahora también desvincula al motorizado (el costo y las fechas se quedan:
contabilidad sin datos personales). `export_my_data` entrega el despacho sin
`driver_id`, `driver_cost` ni `driver_paid_at`. Claves nuevas de
`app_settings`: `driver_retention_days` (7–365) y `delivery_message_template`
(10–500 caracteres, solo los marcadores `{codigo}`, `{direccion}`,
`{referencia}`, `{mapa}`, `{monto}` y `{pago}`). El plazo con fechas simuladas
se prueba en la CI con `scripts/sql/verificar-plazo-motorizados.sql`.

### Tarifa de envío por distancia (DR22, migración `20261012100000`)

Decidida por el dueño el 2026-10-12. Funciona así:
- **Cómo se mide:** en línea recta, desde el pin del local
  (`business_profile.lat/lng`) hasta el pin de entrega.
- **Los tramos:** `app_settings.delivery_fee_tiers`, una lista ordenada de
  `{up_to_m, fee}`. Son hasta 20, con metros enteros de 1 a 50 000 y precio de
  0 a 100 con dos decimales; la lista vacía apaga la tarifa. Por defecto
  vienen los del dueño: 100 m $0, 300 m $1 y 400 m $2.
- **Más allá del último tramo:** lo decide `delivery_fee_beyond`, que vale
  `whatsapp` (sin tarifa, como antes) o `reject`.
- **Validación:** `delivery_fee_tiers_error`, interna, desde
  `validate_app_setting`.

Lo que cambia en la base:
- **Interna nueva:** `delivery_fee_quote(distance_km)` devuelve `quoted` (con
  fee y tramo), `beyond` (con mode), `off` o `no_distance`.
- **`delivery_zone_for`** agrega `fee_status`, `fee` y `fee_mode` para mostrar
  la tarifa en el checkout.
- **`create_order`** hace lo siguiente:
  - con ubicación válida, suma la tarifa a `total` (`subtotal` sigue siendo
    solo los platos) y la guarda en `delivery_fee`;
  - con `reject`, responde `out_of_delivery_range` al público. El admin puede
    pasar igual;
  - acepta `p_order.delivery_fee` **solo del admin**, de 0 a 100.
- **Columna nueva `orders.delivery_fee_source`:** `tarifa`, `manual` o NULL.
  NULL significa que no hay tarifa y se acuerda por WhatsApp.
- **`delivery_costs`** agrega `charged`: lo cobrado por los envíos
  despachados, para ver el margen contra `cost`.

Sin ubicación (por ejemplo, con `module_mapa` apagado), sin pin del local o
sin tramos, todo sigue como antes. Se prueba en `verify:schema` §8c-bis.

### Bitácora (G01, migración `20261012120000`)

**`audit_log`.** Guarda las acciones sensibles del negocio:
- **qué guarda:** quién (`actor` = `auth.uid()`, sin llave foránea a
  propósito: si se borra la cuenta, se conserva quién fue), cuándo, qué
  acción (`modulo.verbo`) y sobre qué registro (`target_type`, `target_id`),
  más un `detail` mínimo (hasta 2 kB);
- **qué nunca guarda:** contenidos sensibles;
- **solo se agregan filas:** el trigger `trg_audit_log_immutable` rechaza
  UPDATE y DELETE incluso al dueño de la tabla. Lo único que borra es el
  plazo;
- **RLS:** solo el admin lee, y nadie escribe por REST.

**Funciones:**
- `log_audit(action, target_type, target_id, detail)` es interna y es la única
  forma de escribir;
- `audit_log_list(p)` es del admin, con filtros `actor`, `action` (prefijo),
  `from`, `to` y `before` (cursor por id), de 50 en 50;
- `purge_old_audit_log()` es interna: plazo de 5 años, job `audit-log-monthly`
  (día 1 a las 03:20 de Ecuador).

**Lo que se registra desde ya, por triggers:**
- cambios de rol (`profile.role_changed`);
- interruptores de módulos (`config.module_switched`);
- ajustes de `app_settings` (`config.setting_changed`): hasta F-373 solo la
  clave; desde la migración `20261030135000`, con el valor de antes y el de
  ahora (`{from, to}`), salvo el correo de avisos de la IA («***») y un valor
  de más de 600 caracteres («[…]»). Ningún valor de la tabla es un secreto
  (D29);
- ficha del negocio (`config.business_updated`);
- datos para transferencias (`config.payment_updated`): desde 1.7, solo al
  crear la fila o si cambia algo de la cuenta; desde D56, cambiar la cuenta
  ya guardada deja además `config.payment_account_changed` (lo anota
  `update_payment_settings`, no un trigger) con el motivo y el antes y el
  después enmascarados; desde D97, también la primera, con `first: true` y
  sin «antes»;
- formas de pago de la web (`config.payment_option_switched`, desde 1.7): una
  fila por interruptor que cambió, con la clave como destino y `{enabled}`;
- anonimizaciones manuales (`data.anonymize_manual`);
- desde F-323 (migración `20261030045000`), lo que cambia de un plato
  (`menu_items.price_changed`, `variants_changed`, `combo_price_changed`,
  `visibility_changed` e `inventory_items.target_changed`, una fila por
  campo con el antes y el después) y el alta de un gasto
  (`expenses.created`, con su `scope`), solo desde la API: las sesiones
  directas sin claims no dejan fila (ver «La huella del plato, del alta de
  un gasto y de los permisos de un rol»);
- desde F-373 (migración `20261030135000`), los comprobantes de la cola
  marcados como borrados (`data.receipts_removed`, con cuántos y sus ids; lo
  anota `mark_receipts_removed`).

Las entradas y salidas ya las registra Supabase Auth. Pruebas en
`verify:schema` §8j.

### Sucursales y cajas (G02, migración `20261012140000`)

Dos ejes que se unen en la sucursal y en la caja (`docs/25` §6.1).

**Lo fiscal:**
- **`legal_entities`** es cada RUC, con `keeps_books` (obligado a llevar
  contabilidad), `regime` (general, RIMPE emprendedor o RIMPE negocio
  popular) e `is_default`.
- La predeterminada copia la razón social y el RUC de `business_profile`, y el
  trigger `sync_default_legal_entity` la mantiene igual. Esos dos datos se
  siguen editando en Configuración → Negocio.

**El árbol de la cadena:**
- **`org_unit_kinds`** son los niveles: País, Ciudad, Zona y los que se creen
  con «crear nueva opción», R30.
- **`org_units`** tiene `path` `ltree`, que calcula un trigger.
- No admite ciclos: un nivel no puede colgar de uno de sus descendientes.
- Al moverlo, los descendientes se mueven con él. Desde G02b se mueve con
  `move_org_unit` (debajo de otro nivel o arriba de todo); si el destino es
  el de hoy, devuelve `unchanged` sin escribir ni registrar nada.
- Un nivel se borra solo si no tiene niveles ni sucursales debajo y, desde
  G02b, si ningún rol del personal lo tiene como alcance
  (`staff_roles.org_unit_id`): el mensaje pide cambiarlos antes.

**Sucursales y lo que cuelga de ellas:**
- **`branches`:** estado `planned`, `active`, `temporarily_closed` o `closed`.
  Se cierran, nunca se borran. La principal (`is_default`) no se cierra.
- **`cash_registers`:** `pos` o `web`, una sola web por sucursal, que no se
  desactiva ni se borra. Desde G02b una caja `pos` se borra solo si nunca se
  usó: sin turnos (`cash_sessions`), sin punto de emisión del SRI
  (`sri_emission_points`) y sin asientos (`journal_lines`); si tiene historial,
  el mensaje dice las causas y las dos salidas: cambiarle el nombre o
  desactivarla. La única caja `pos` activa de una sucursal abierta (`active`)
  no se desactiva ni se borra: la factura del local la necesita. Y al revés:
  una sucursal pasa a `active` solo si tiene una caja `pos` activa
  (`save_branch` responde `invalid_state`, «Activa una caja de la sucursal
  antes de abrirla»); la principal no se ve afectada porque nunca sale de
  `active`. Mover una sucursal a otro nivel (`move_branch`) tampoco escribe ni
  registra si el destino es el actual, y `save_branch` solo cambia
  `org_unit_id` si la clave viene en `p` (ausente = se conserva, `null` = sin
  nivel): la ficha con Sucursales apagado no la manda y no desengancha la
  sucursal del árbol.
- **`branch_permits`:** LUAE, turismo, bomberos, sanitario u otro, con
  vencimiento.

**Permisos:** RLS solo deja leer al admin, y nadie escribe por REST.

**Escrituras (admin, con bitácora `branch.*`):**
- `save_legal_entity` (desde 2.5, cambiar el régimen de una entidad que ya
  existe pide la reautenticación fuerte y un motivo, después de
  `needs_confirmation`: el régimen mueve el IVA de la factura);
- `create_org_unit_kind`, `save_org_unit` y `delete_org_unit` (solo vacío y
  sin roles con alcance en él);
- `move_org_unit` (G02b): solo cuelga un nivel de otro o lo deja arriba de
  todo; exige `module_sucursales`;
- `save_branch`: una nueva exige `module_sucursales` y nace con «Caja
  principal» y «Web»; pasar a `active` exige una caja `pos` activa; sin la
  clave `org_unit_id` conserva el nivel;
- `move_branch` (G02b): solo cuelga una sucursal de un nivel o la deja sin
  nivel; exige `module_sucursales`;
- `save_cash_register` (crea, renombra y activa o desactiva, con la guarda de
  la única caja activa) y `delete_cash_register` (G02b, solo una caja que
  nunca se usó);
- `save_branch_permit` y `delete_branch_permit`.

Las tres funciones nuevas de G02b (`delete_cash_register(p_id uuid)`,
`move_org_unit(p jsonb)` y `move_branch(p jsonb)`) van como las demás:
`security definer` con `search_path` fijo, `is_admin()` primero, `revoke all …
from public, anon` y `grant execute … to authenticated` (lista blanca S12 en
`scripts/funciones-publicas.json` y matriz §4b de `verify:schema`: anon
`denied`, cliente `forbidden`). La migración `20261014030000` reemplaza además
`save_cash_register`, `save_org_unit`, `delete_org_unit` y `save_branch` con la
misma lógica de G02 y solo las guardas y la bitácora nuevas; no tiene DDL ni
datos.

**Bitácora con nombres (G02b):** el `detail` de `branch.*` guarda `name` y,
según la acción, `branch` (la sucursal de la caja), `kind` y `parent` (tipo y
padre del nivel; `parent` nulo = arriba de todo), `active`, `renamed_from` (el
nombre anterior al renombrar) y `from` → `to` (los padres o niveles al mover,
nulo = arriba de todo o sin nivel; los estados al cambiar el de una sucursal).
Acciones nuevas: `branch.cash_register_created`, `branch.cash_register_deleted`,
`branch.org_unit_created`, `branch.org_unit_moved` y `branch.moved`. Gerencia →
Bitácora pinta el nombre en «Sobre qué» (el id queda en `title`) y el resto con
`AuditDetail` sobre `auditDetailParts` (`lib/audit-pure.ts`, puro y con
unitarias): «activa» o «desactivada», «antes «X»», «en Matriz», el tipo,
«debajo de Y» o «arriba de todo», y «de → a» con los estados traducidos.

`default_branch_id()` es interna.

**Pedidos:**
- `orders.branch_id` (→ `branches`) y `orders.channel` (`dine_in`,
  `takeaway`, `delivery` o `web`) los pone `create_order`.
- Los 1 815 pedidos viejos se rellenaron con la Matriz. El canal se dedujo
  así: «web» si no lo creó el personal; si lo creó, según el tipo.
- `branch_id` es `NOT NULL` desde 8.2 (migración `20261016140000`, el
  «contract»): si no llega, la base pone la principal
  (`default_branch_id()`). Prueba: `verificar-cajas-y-arbol.sql` 6).

**Módulos nuevos (apagados):** `module_sucursales`, `module_caja`,
`module_rrhh`, `module_declaraciones` y `module_activos`.

**Pruebas:** `verify:schema` §8k (desde G02b, dentro de `CAN_TOUCH_SHARED`:
la única caja activa de la sucursal principal no se desactiva; una caja nueva
se crea y se borra, la web no, y la bitácora dice cuál; mover un nivel rechaza
el ciclo, lo sube arriba de todo y repetido devuelve `unchanged`; la principal
cuelga de un nivel y vuelve) y `scripts/sql/verificar-cajas-y-arbol.sql` §1–§5
como postgres en la CI (borrar cajas, guardar cajas, mover niveles, borrar un
nivel con roles de alcance, mover la sucursal, abrir una sucursal sin caja
activa, guardar la ficha sin `org_unit_id` y los privilegios de las tres
funciones nuevas).

### Roles y permisos (G03, migraciones `20261012150000` y `20261012150100`)

La base decide qué puede hacer cada persona del panel (`docs/25` §4b y §6.2).
`profiles.role` suma el valor **`personal`** (cuenta del personal); el dueño
sigue siendo `admin` y tiene todo.

**Tablas:**
- **`permissions`:** el catálogo fijo, 22 claves por área (`orders.view`,
  `orders.create`, `orders.update_status`, `payments.confirm`, `cash.operate`,
  `cash.grant_temporary`, `staff.manage`, `audit.view`…). Lo lee cualquier
  sesión; no se amplía desde el panel.
- **`roles`:** por negocio. Los del sistema (`system_key`: `hr`, `accounting`,
  `cashier`, `employee`) nacen con sus permisos y no se editan; los propios
  se crean con «crear nueva opción» (R30).
- **`role_permissions`:** qué permisos tiene cada rol.
- **`staff_roles`:** persona, rol, alcance (todas las sucursales, una
  sucursal o un nodo del árbol, nunca ambos) y vigencia (`starts_on`,
  `ends_on`).
- **`temporary_grants`:** el permiso temporal de caja (`orders.create`,
  `payments.confirm`, `orders.update_status` o `cash.operate`) en una
  sucursal, con inicio, fin (hasta 31 días), motivo y quién lo dio.

**RLS:** nadie escribe por REST. `roles` y `role_permissions` los leen el
dueño y quien tiene `staff.manage`; `staff_roles` y `temporary_grants`, la
propia persona y el dueño.

**Las preguntas a la base** (conservan EXECUTE para `authenticated` porque
las usan las policies):
- `permission_branches(key)`: las sucursales donde la sesión tiene ese
  permiso, sumando roles vigentes (por alcance) y permisos temporales
  vigentes. El dueño, todas.
- `has_permission(key, branch default null)`: sí o no, en una sucursal o en
  alguna.
- `my_permissions()`: la lista para armar el menú del panel.
  Desde G03b trae también `next_change_at`: el próximo momento en que un
  rol o un permiso temporal de la persona empieza o vence por reloj (los
  roles van por día de Quito; los temporales, por hora), para que el panel
  vuelva a preguntar justo entonces.
- `staff_permission_ok()` (interna): la cuenta es del personal y, con
  `app_settings.staff_mfa_required` encendido, la sesión es `aal2` (R21).

**Acceso en vivo (G03b, migración `20261014010000`):** cuando cambian los
permisos de una persona, su navegador se entera sin recargar.
- **`panel_access_signals`:** una fila por persona con un contador `version`.
  No guarda ni publica ningún permiso: solo «algo cambió». RLS: cada persona
  lee su fila (`user_id = auth.uid()`); nadie escribe por REST.
- `bump_panel_access(user)` (interna, revocada a todos): sube el contador.
  La llaman los disparadores `trg_staff_roles_access` (asignar, cambiar o
  quitar un rol), `trg_temporary_grants_access` (dar o quitar un permiso
  temporal), `trg_role_permissions_access_ins/_del` (editar los permisos de
  un rol avisa a todas las personas que lo tienen; por sentencia, con la
  tabla de transición), `trg_staff_members_access` (estado y primera
  contraseña) y `trg_profiles_access` (el rol del perfil).
- La tabla está publicada en `supabase_realtime`; el panel se suscribe a su
  propia fila (`PanelAccessWatcher`) y vuelve a preguntar `my_permissions`.
  La base sigue decidiendo cada lectura: esto es solo para que el menú y las
  pestañas se actualicen al instante y la persona no se quede en una
  pantalla que ya no abre.

**Escrituras** (cada una con bitácora `staff.*`; nadie da permisos que no
tiene ni se los da a sí mismo, `holds_all_permissions`):
- `save_role` y `delete_role` (solo propios y sin asignar), con `staff.manage`;
- `assign_staff_role` (por `user_id` o por correo) y `revoke_staff_role`,
  con `staff.manage`. Solo el dueño convierte una cuenta de cliente en
  cuenta del personal;
- `grant_temporary_permission` y `revoke_temporary_permission`, con
  `cash.grant_temporary` en esa sucursal;
- `staff_access_overview()`: quién tiene qué rol, con las sucursales y los
  niveles del árbol para elegir el alcance (`staff.manage`).

**Pedidos:**
- Las policies de lectura de `orders`, `order_items`, `order_events` y
  `order_delivery` piden `orders.view` en la sucursal del pedido
  (`= any(permission_branches('orders.view'))`); el cliente sigue viendo
  los suyos. Desde 2.3 suman `orders.history` (todo lo de la sucursal) y,
  sin él, la regla de lo de hoy («Órdenes de hoy e historial»). Desde D76
  (F-275, `20261029305000`) lo interno del pedido (`order_adjustments`,
  `order_delivery` y `order_item_modifiers`) lo leen solo el dueño y el
  personal con `orders.view` (la regla de `order_events`): el cliente lee
  su pedido y sus platos, y sus coordenadas le llegan por `export_my_data`.
- La de actualización de `orders` deja pasar al personal, y el trigger
  `orders_staff_guard` (`SECURITY INVOKER`) le limita las columnas: el
  estado con `orders.update_status` y el cobro con `payments.confirm`, en
  esa sucursal.
- `orders.paid_by` guarda quién confirmó el cobro (`orders_payment_timestamps`).
- `create_order`: el personal con `orders.create` registra pedidos como el
  panel, solo en sus sucursales, y registrar uno pagado pide
  `payments.confirm`.

`audit_log_list` acepta también a quien tiene `audit.view`
(`audit_log_can_view`, interna). Pruebas en `verify:schema` §8l. Desde F-152
(migración `20261027270000`) quien no es el dueño ve solo la de su área y lo
que hizo él mismo (ver «La bitácora, cada uno la de su área»).

### Cuentas del personal (G04, migración `20261012170000`)

**`staff_members`:** quién tiene credenciales del panel (`docs/25` §5.1).
- Guarda `user_id`, nombre, cédula (única por negocio), correo, teléfono,
  `status` (`pending`, `active`, `suspended` o `terminated`),
  `must_change_password`, fechas de alta y de baja, `created_by`,
  `terminated_by` y el último restablecimiento.
- **La contraseña no se guarda en ninguna tabla.** `pending_assignment`
  solo guarda el rol pedido mientras Auth crea la cuenta.
- RLS: la propia persona lee su ficha; leen todas quienes tienen
  `staff.manage`, `staff.reset_password` o `hr.view`. Nadie escribe por REST.
- Las fichas no se borran: quedan como registro laboral, aunque la cuenta de
  Auth se elimine (`user_id` pasa a null).

**`staff_permission_ok()` (versión G04):** una ficha que no está `active`, o
que todavía tiene la contraseña temporal, anula todos los permisos de la
persona. Suspender corta el acceso en la base al instante.

**Funciones:**
- `staff_account_authorize(action, p)`: la llama la Edge Function con el JWT
  de quien pide.
  - Valida el permiso: `staff.manage` para alta, suspensión, reactivación y
    baja; `staff.reset_password` y la regla `staff_can_reset` para
    restablecer, porque contabilidad solo restablece a los encargados de
    caja.
  - Valida la entrada: cédula con `is_valid_cedula`, correo no usado y rol
    que quien pide también tiene.
  - Suspender y dar de baja cambian la ficha ahí mismo. La baja también
    termina los roles y los permisos temporales.
- `staff_account_complete(action, member, user, actor)`: solo `service_role`.
  Cierra la acción después de Auth:
  - vincula la cuenta, la pasa a `personal` y le asigna el rol pedido (desde
    F-238, si la cuenta no tiene perfil lanza: el alta se deshace y la Edge
    Function intenta borrar la cuenta de Auth, todavía sin revisar si lo
    logró);
  - marca o baja `must_change_password`;
  - deja la bitácora con `actor` explícito.
- `save_staff_member(p)`: corrige el nombre, la cédula o el teléfono
  (`staff.manage`).
- `staff_can_reset(user)` es interna.

Bitácora: `staff.account_created`, `staff.account_suspended`,
`staff.account_reactivated`, `staff.account_terminated`,
`staff.password_reset`, `staff.password_changed` y `staff.member_updated`.
Pruebas en `verify:schema` §8m.

### Turnos de caja (G05, migración `20261012180000`)

Todo detrás de `module_caja`, que está apagado.

**Tablas** (RLS: lee quien abrió el turno y quien tiene `finance.view`; nadie
escribe por REST):
- **`cash_sessions`:** el turno.
  - Guarda caja, sucursal, quién lo abrió, fondo inicial y `status`
    (`open` o `closed`).
  - Al cerrar se llenan `expected_cash`, `counted_cash` y `difference`. Antes
    del conteo, **el esperado no existe en ninguna fila**.
  - También guarda `forced`, `needs_review` y la revisión (quién, cuándo y
    nota).
  - Una sola sesión abierta por caja y una por persona (índices únicos
    parciales).
- **`cash_movements`:** `in`, `out`, `withdrawal` o `refund`, siempre con
  motivo. Sobre `cash_approval_threshold` queda `needs_approval` hasta que
  otra persona lo autoriza o lo rechaza.
- **`cash_counts`:** los conteos ciegos, hasta dos por turno.

**Ajustes del dueño** (`app_settings`, `validate_app_setting` versión G05):
`cash_default_float` (50), `cash_approval_threshold` (50) y
`cash_difference_threshold` (5). No hay montos fijos en el código.

**Pedidos:** `orders.cash_session_id`.
- Lo pone la función `orders_cash_session` (disparador
  `trg_orders_turno_de_caja`, que corre después de `trg_orders_staff_guard`
  por orden alfabético; migración `20261015090000`) cuando un cobro en efectivo del
  panel pasa a `pagada`; si el cobro se revierte, lo quita.
- Con el módulo encendido, el personal sin turno abierto en esa sucursal no
  puede cobrar en efectivo:
  - `create_order` responde `cash_session_required`;
  - el cambio directo desde la tarjeta lo rechaza el trigger con P0001.
- El dueño queda exento.

**Funciones:**
- `open_cash_session`: `cash.operate` en la sucursal.
- `register_cash_movement`: solo en el turno propio.
- `decide_cash_movement`: otra persona, con `cash.supervise` (desde F-154; antes,
  `cash.grant_temporary`).
- `submit_cash_count`:
  - no deja contar con movimientos por autorizar;
  - desde D93 (F-259, migración `20261030100000`) cierra aunque haya pedidos
    sin cobrar del turno: pasan al siguiente, los cobra quien los cobre (en
    su turno) y el cierre los cuenta y los anota (`open_tabs` en la
    respuesta; `open_tabs` y `open_tab_ids` en la bitácora). Hasta D93 no
    dejaba contar con ellos;
  - si cuadra o es el segundo intento, cierra;
  - si no, dice cuántos intentos quedan y nada más.
- `close_cash_session`: cierre forzado por otra persona con
  `cash.supervise` (desde F-154), contando ella misma. Siempre va a revisión.
- `review_cash_session`: `finance.view`. Nadie revisa su propio turno, salvo
  el dueño.
- Lecturas:
  - `my_cash_context` trae el turno propio sin el esperado, las cajas y lo
    que espera autorización (desde D118 §2, cada fila dice si deja lo
    esperado del turno bajo 0, solo a quien autoriza);
  - `cash_sessions_overview` trae la revisión de los últimos 60 días;
  - `temporary_grants_overview` trae los permisos temporales de G03.
- Internas: `cash_expected`, `cash_setting`, `cash_open_tabs`,
  `cash_open_tab_ids` (D93: la lista; `cash_open_tabs` es su cuenta) y
  `cash_close`.

Los faltantes se registran, pero **no** se descuentan del sueldo (CT art. 44,
`docs/25` §5.2). Bitácora `cash.*`. Pruebas en `verify:schema` §8n.

### Facturación electrónica · emisor, numeración y clave (H25, migración `20261012190000`)

Detalle técnico y fuentes en `docs/22`; la decisión, en D27. Todo detrás de
`module_facturacion` (apagado) y solo en el ambiente de pruebas (1):
producción se habilita en H27.

**Configuración** (RLS: solo el dueño; escrituras por RPC con bitácora `sri.*`):
- **`sri_issuer_settings`:** una fila por entidad legal. Guarda nombre
  comercial, dirección de la matriz, contribuyente especial, agente de
  retención, ambiente, catastro turístico y LUAF, 10 % de servicio, tope de
  consumidor final (50), código de la tarjeta (16 o 19), RUC del proveedor,
  el correo remitente de respaldo y el de la copia oculta al restaurante
  (`sender_email`, `copy_email`; desde D77 los edita el panel) y días de
  aviso de la firma. El RUC, la razón social, el régimen y la contabilidad
  vienen de `legal_entities`.
- **`sri_establishments`:** uno por sucursal, con el código de 3 dígitos.
- **`sri_emission_points`:** uno por caja, ambiente y tipo (01 factura, 04
  nota de crédito), con `next_sequential`.
  - El código y el secuencial inicial quedan fijos cuando el punto ya emitió.
    Desde D77 (migración `20261029320000`) se fijan los cuatro (pruebas y
    producción, factura y nota de crédito) y la vista
    `sri_emission_point_status` dice si cada uno emitió.
  - La web tiene su propio punto (su caja `web` de G02).
- **`tax_rate_periods`:** tarifas por fecha. Arranca con 15 % (código 4); el
  8 % de un decreto es `tourism_only`. Desde D78 cada periodo lleva un par
  de la Tabla 17 y no se cruza con otro del mismo tipo.
- **`menu_items.sri_code`** (hasta 25 caracteres) y **`menu_items.tax_category`**
  (`general`, `zero`, `not_subject` o `exempt`): el plato guarda la categoría,
  no el porcentaje.
- **`sri_signing_certificates`:** solo metadatos de la firma (titular,
  emisor, serie, huella, vencimiento y RUC del certificado). El `.p12` y su
  clave están en **Vault**.

**Facturas:**
- **`electronic_invoices`:**
  - `order_id` único con `on delete set null`: borrar el pedido no borra la
    factura;
  - `access_key char(49)` única, estados de `pendiente` a `anulada`;
  - copias congeladas del emisor (`issuer`) y del comprador;
  - totales por tarifa, `sri_messages`, rutas del XML y del RIDE;
  - `keep_until` de 7 años en producción; desde D101 (F-372), en pruebas, la
    emisión más el plazo del contacto (90 días por omisión).
- **`electronic_invoice_lines`:** precio sin IVA con 6 decimales; base e IVA
  por línea a 2 decimales.
- **`electronic_invoice_attempts`:** la bitácora de envíos de H26.
- RLS: el dueño todo y el cliente sus propias facturas.
- El trigger `electronic_invoices_keep` impide borrar una de producción antes de
  `keep_until`.

**Funciones:**
- `prepare_invoice(order_id)` (dueño):
  - pedido cobrado y sin factura;
  - emisor, establecimiento y el punto de emisión de la caja del cobro (la web,
    la suya);
  - comprador 04 (RUC), 05 (cédula) o 07 (consumidor final, con tope);
  - forma de pago 01, 20, 16 o 19;
  - secuencial con `select … for update` sobre la fila del punto, nunca una
    `SEQUENCE`;
  - código numérico al azar y dígito con `sri_access_key_check_digit`;
  - tarifa con `sri_tax_rate`;
  - el envío de DR22 va como una línea con IVA general.
- `save_sri_issuer`, `save_sri_establishment`, `save_sri_emission_point`,
  `save_tax_rate_period`, `save_menu_item_tax` y `delete_test_invoice` (solo
  del ambiente 1), todas del dueño. Desde 2.5 (migración `20261015100000`)
  `save_tax_rate_period` pide además la reautenticación fuerte y un motivo,
  y también `save_menu_item_tax` cuando cambia la categoría de IVA y
  `save_sri_issuer` cuando cambian el catastro turístico o su licencia; la
  categoría solo cambia por `save_menu_item_tax` (trigger
  `menu_items_tax_guard`). Detalle abajo, «Automatizaciones y
  reautenticación fuerte».
- La firma:
  - `sri_certificate_authorize` (dueño, con el JWT);
  - `store_signing_certificate` y `signing_certificate_for` (solo
    `service_role`; Vault);
  - `remove_signing_certificate` (dueño; borra los secretos).
- `delete_my_account` (versión H25) desvincula las facturas, las conserva y
  avisa (`invoices_kept`, `invoices_notice`). Desde F-369 (lote 2b, sin
  migración) «Mi cuenta» muestra ese aviso tal cual (`deletionNotice` de
  `lib/account-deletion-pure.ts`) y el texto de la tarjeta lo dice antes, en
  los 7 idiomas. `export_my_data` (versión H25) las incluye.

Pruebas:
- `verify:schema` §8o: numeración concurrente sin huecos, tope, decreto,
  visibilidad, exportación, borrado de cuenta y de pedido;
- `scripts/sql/verificar-sri.sql`: dígito verificador, tarifas y
  conservación, como postgres;
- `tests/unit/sri.test.ts`: la gemela en TypeScript con las mismas claves.

### Facturación electrónica · envío al SRI (H26, migración `20261012200000`)

La Edge Function `sri-invoices` arma el XML 1.1.0, lo firma, lo envía a
recepción y consulta la autorización (`docs/22` §3). En la base queda:

- **Bucket privado `invoices`:** guarda el XML firmado (`<ambiente>/<clave>-firmado.xml`)
  y el autorizado (`<ambiente>/<clave>.xml`). Escribe solo `service_role` y el
  dueño los lee (enlaces firmados).
- **Funciones:**
  - `sri_send_authorize(invoice)`: el dueño pide un envío con su JWT.
  - Solo `service_role` (el firmador):
    - `invoice_for_signing(invoice)`: los datos del XML;
    - `record_invoice_result(invoice, p)`: el resultado de cada paso, con el
      estado, los mensajes del SRI y el intento en
      `electronic_invoice_attempts`;
    - `sri_due_invoices(limit)`: la cola.
  - `sri_retry_delay(n)` (interna): ante un corte o «en proceso», espera 1,
    2, 4… minutos hasta 6 horas (desde 3.1, hasta 15 minutos). Es gemela de
    `retryDelayMinutes`.
- **Factura automática:** `orders_auto_invoice`, un trigger de restricción
  diferido al final de la transacción.
  - En H26, un pedido con `billing_type = 'factura'` que quedaba cobrado se
    facturaba solo, con el módulo encendido. **Desde 3.1, toda venta
    cobrada** y con envío inmediato (abajo, «Envío inmediato al SRI»).
  - `prepare_invoice` (versión H26) lo acepta porque la transacción va
    marcada con `ojo.invoice_auto`, que un cliente no puede fijar por la API.
  - Un fallo no impide el cobro: en H26 quedaba para «Facturar» a mano; desde
    3.1 queda como «venta cobrada sin comprobante».
- **Despertador de tareas** (también lo pendiente de H08):
  - `jobs_dispatch(función)` llama con `pg_net` a una Edge Function, con la
    URL base y el token guardados en Vault (`jobs_base_url`,
    `jobs_dispatch_token`). Sin ellos no hace nada.
  - La función compara el token con `jobs_token_ok` (solo `service_role`).
  - Hay dos jobs:
    - `sri-dispatch`, cada 5 minutos (desde 3.1, cada minuto y de
      respaldo), si hay facturas en la cola;
    - `receipt-cleanup-daily`, una vez al día, si hay comprobantes por
      borrar. Usa `receipts_pending` y `receipts_mark_removed`, solo
      `service_role`.
- `delete_tax_rate_period` (dueño): borra un decreto del 8 % mal cargado; la
  tarifa general no se borra. Desde 2.5 es `delete_tax_rate_period(p_id,
  p_reason)` y pide la reautenticación fuerte y el motivo.
- Bitácora: `sri.invoice_authorized`, `sri.invoice_rejected` y
  `sri.tax_period_deleted`.

Pruebas: `verify:schema` §8o (con el SRI simulado: autorizada, SRI caído y
reintento, devuelta, limpieza de comprobantes) y `tests/unit/sri-xml.test.ts`
(XSD oficial, firma verificada, SOAP).

### Envío inmediato al SRI, toda venta cobrada y sin duplicados (fila 3.1, migración `20261016010000`)

Lo decidió el dueño (fila 3.1 del plan de la fase 2, D44): envío automático e
inmediato **solo al confirmarse el pago**, toda venta cobrada se factura, lo
que no se pueda queda a la vista, y quien cobra en caja no envía.

- **Permisos** `invoices.view` («Ver facturas electrónicas», orden 40) e
  `invoices.send` («Enviar al SRI y emitir notas de crédito», 41), área
  `invoices`. Valen para todo el negocio (`has_tenant_permission`) y no los
  recibe ningún rol del sistema.
- **Columnas nuevas:**
  - `electronic_invoices.claimed_until` (la reserva de quien la envía; null =
    libre), `sent_at` (la primera respuesta de recepción, RECIBIDA o
    DEVUELTA: la prueba de que se transmitió) y `rejected_at` (la primera
    devolución o no autorización; desde ahí corren las 24 horas para
    corregirla);
  - `electronic_invoice_attempts.origin` (`cobro`, `reloj`, `manual` o
    `reintento`; null en los de antes) y `actor` (quién pidió el envío
    manual). Índice parcial `electronic_invoices_queue_idx` sobre lo que
    falta enviar.
- **Tabla `uninvoiced_sales`** («venta cobrada sin comprobante»): una fila por
  pedido (`order_id` PK, FK con `on delete cascade`), con `tenant_id`,
  `branch_id`, `error` y `message` (el de la base, hasta 300), `attempts`,
  `first_failed_at`, `last_attempt_at`, `resolved_at`, `resolution`
  (`facturada`, `cancelada` o `descartada`), `resolved_by` y `note`. RLS: la
  lee quien tiene `invoices.view` (el dueño también); nadie escribe por REST.
  Sin datos personales.
  - La escribe `orders_auto_invoice` cuando `prepare_invoice` responde
    `ok:false`, con su `error` y su `message` (por ejemplo «A consumidor final
    se factura hasta 50.00 dólares…» o «Completa el RUC…»). No se reintenta
    sola (la fecha de emisión sería otra).
  - Se resuelve sola (`uninvoiced_sales_resolve`, en `electronic_invoices`
    AFTER INSERT y en `orders` AFTER UPDATE OF status, payment_status):
    `facturada` al nacer la factura del pedido; `cancelada` si el pedido se
    cancela o su cobro vuelve a `pendiente` o pasa a `reembolsada`. Si se
    vuelve a cobrar y falla otra vez, se reabre con un intento más.
  - No se crea con el módulo apagado, para la semilla de demostración ni
    para un pedido cancelado. Al reactivar un pedido cobrado, si sigue sin
    poder facturarse, se reabre con un intento más. (Desde F-18,
    `20261028017000`, la semilla ya no se salta nada: ver abajo.)
- **`orders_auto_invoice` v2** (trigger diferido `trg_orders_auto_invoice`,
  desde la revisión de 3.1 `AFTER INSERT OR UPDATE OF payment_status, status`
  con `WHEN (new.payment_status = 'pagada')`, que se evalúa en el acto): toda
  venta cobrada, con cualquier comprobante, y también al **reactivar** un
  pedido cobrado (de `cancelada` a otro estado con el pago en `pagada`). Lee
  el pedido como quedó al final de la transacción (pudo cancelarse o
  borrarse después del cobro). Si factura, llama a `sri_dispatch_now` con el
  id de la factura; si no, deja la venta sin comprobante. Ni el envío ni la
  fila pueden hacer fallar el cobro (cada uno en su bloque con
  `raise warning`).
  - **La semilla de demostración** no se factura, pero su marca
    (`client_ref` entre `de300000-d3a0-4000-8000-000000000000` y
    `…ffffffffffff`) la manda el navegador y `create_order` la acepta de
    cualquiera (la semilla crea los pedidos web como invitado). Por eso solo
    exime con señales del servidor: el cobro lo registra el dueño
    (`is_admin()`) al crear el pedido ya cobrado, o en el mismo `UPDATE` que
    le cambia `created_at` (lo que hace `finalPatch` de la semilla; solo el
    dueño cambia esa columna). «Cobrar» del panel nunca cambia la fecha: un
    pedido con la marca puesta a mano, cobrado por el dueño, el personal o
    sin sesión, se factura. **Desde F-18** (migración `20261028017000`) esta
    excepción ya no existe: todo pedido cobrado con la marca se factura.
- **Envío inmediato:** `sri_dispatch_now(factura)` (interna) despierta a
  `sri-invoices` una sola vez por transacción (GUC local
  `ojo.sri_dispatched`) con `{action: process_queue, origin: cobro,
  invoice_ids: [factura]}`: el firmador reserva esa factura antes que el
  resto de la cola y solo ella lleva el origen `cobro` (el resto de la tanda,
  y las de otros cobros de la misma transacción, salen como `reloj`).
  `jobs_post(función, cuerpo)` (interna, nueva) es la petición de `pg_net`
  con la URL y el token de Vault, y la usa también `jobs_dispatch` (mismo
  cuerpo de H24). `net.http_post` encola en `net.http_request_queue` dentro de
  la transacción y el worker de `pg_net` la manda después del commit: si el
  cobro se deshace, no sale nada. Sin los secretos de Vault (la pila local)
  no hace nada.
- **La cola sin duplicados:**
  - `sri_claim_invoices(limite, ids, forzar)` (solo `service_role`): reserva
    hasta 50 facturas que nadie tiene (10 por defecto), con `for update skip
    locked`, por 2 minutos. `ids` limita a esas; `forzar` no espera el
    próximo intento y, con ids, toma también una devuelta o no autorizada (la
    corrigió una persona); una autorizada o anulada, nunca. Con el módulo
    apagado no reserva nada. La Edge Function reserva **de una en una**,
    justo antes de procesarla: una reserva en grupo vencía antes de llegar a
    las últimas de la tanda (revisión de 3.1).
  - `sri_due_invoices` v2 no ve lo reservado.
  - `record_invoice_result` v3: **monotónica** (una autorizada o anulada no
    vuelve atrás: el intento tardío queda en la bitácora y responde
    `ignored: true`), guarda `sent_at`, `rejected_at`, el origen y el actor,
    valida antes de castear (los booleanos se comparan como JSON) y libera
    la reserva al terminar (`release`, un corte o un estado final); si la
    factura sigue avanzando, la extiende.
  - `sri_retry_delay` v2: 1, 2, 4, 8 y 15 minutos de tope (antes, 6 horas;
    el exponente ya no desborda el cast del intento 33).
- **Quién envía (separación de funciones):**
  - `invoice_send_allowed()` (interna) = el dueño, o `invoices.send` y
    **ninguna** sucursal en `permission_branches('payments.confirm')` ni en
    `permission_branches('cash.operate')` (también un permiso temporal o dos
    roles separados). `invoice_send_denied()` es su respuesta única
    (`forbidden`, con el porqué).
  - La piden `sri_send_authorize` v2 (que suma `module_disabled` y devuelve
    `actor`), `sri_queue_authorize()` (nueva, `authenticated`: la cola y
    «enviar todo lo pendiente», con cuántas faltan (`pending`), cuántas se
    pueden enviar ahora (`due`: libres y sin espera por un intento anterior)
    y las 50 libres, primero las que se pueden enviar ahora) y
    `prepare_invoice` v4.
  - `save_role` rechaza (`invalid_input`) un rol que junte `invoices.send`
    con `payments.confirm` o `cash.operate`.
- **Lectura con `invoices.view`:** policies nuevas en `electronic_invoices`,
  `electronic_invoice_lines`, `electronic_invoice_attempts`,
  `credit_note_requests` y en `storage.objects` del bucket `invoices` (solo el
  XML autorizado y el RIDE de las facturas del negocio). Las del dueño y del
  cliente siguen igual.
- **El reloj:** `sri-dispatch` pasa a `*/1 * * * *` con `cron.alter_job`, que
  conserva si está activa (si no existía, se crea); `automation_catalog()`
  la describe como respaldo.

Pruebas: `scripts/sql/verificar-sri.sql` §6 (el cobro encola la petición
dentro de la transacción y se va con ella si se deshace; una venta que no se
facturó no despierta al firmador; dos cobros, una petición con
`origin = cobro`), §7 (la reserva, el próximo intento, la devuelta, el módulo
apagado, monotónica, `sent_at` y `rejected_at`, el origen y el actor, la
validación y el tope de 15 minutos) y §8 (la venta sin comprobante y cómo se
resuelve); `verificar-automatizaciones.sql` §3 (el horario); `verify:schema`
§8o y la matriz §4b; `tests/unit/sri-xml.test.ts` (las gemelas TS ↔ SQL).

### Cobrar con comprobante y revertir con motivo y autorización (filas 3.3 y 3.4, migración `20261016020000`)

Lo decidió el dueño (filas 3.3 y 3.4 del plan de la fase 2, R35, D45). El
cobro y su reversión van **solo por RPC**; por la API nadie, tampoco el
dueño, cambia `orders.payment_status`. Todos dejan rastro al revertir: quién
autorizó, con su contraseña de los últimos 5 minutos, y un motivo de la
lista. Sin aviso al cliente. Detalle de las reglas en `docs/03`, «Cobrar y
revertir».

- **Permiso** `payments.refund` («Revertir cobros y devolver dinero», área
  `orders`, orden 31). Ningún rol del sistema lo recibe: lo tiene el dueño y
  él lo da en Gerencia → Roles.
- **Tabla `order_action_reasons`** (global, como `permissions`):
  - columnas: `action` (`cancel`, `revert`, `void`, `remake`, `courtesy`,
    `removal`), `code` (`^[a-z_]{1,40}$`), `sort_order` y `needs_note`;
  - PK `(action, code)`, porque `other` y `duplicate` se repiten;
  - la siembra la migración con los motivos de todas las acciones del
    bloque 3 (P4 a P6 usan las suyas); desde D61 (`20261029230000`),
    `entry_error` («Error al registrar el pedido») está también en `void`
    y en `removal`, y desde D62 `wrong_dish` («Salió otro plato») en
    `removal` (abajo, «La orden y el plato registrados por error»);
  - RLS: la lee `authenticated` (`using (true)`) y nadie escribe por REST;
    sin datos personales.
- **Columna** `order_events.reason_code` (arriba, `order_events`).
- **Funciones internas** (sin EXECUTE para la API):
  - `recent_password_auth(segundos = 300)`, `SECURITY DEFINER` con
    `search_path` vacío: en `amr` una entrada `password` con `timestamp`
    numérico de hace menos de la ventana (60 s de margen hacia el futuro), y
    la sesión del JWT (`session_id`, un uuid) existe en `auth.sessions`, es
    de la misma persona y no venció. Valida la forma antes de castear, como
    `recent_strong_auth`. Su respuesta única es `password_reauth_required()`
    (`password_required`).
    **Lo que necesita de la base** (revisión de P2, P2-12): por ser
    `SECURITY DEFINER`, lee `auth.sessions` con los permisos de su dueño,
    `postgres` (quien aplica la migración, por el SQL Editor o
    `supabase db push`). Esa tabla es de `supabase_auth_admin` y tiene RLS
    encendida sin policies para `postgres`, así que `postgres` necesita
    SELECT **y** `BYPASSRLS` (en el Supabase local tiene las dos). Sin
    `BYPASSRLS` la función no ve ninguna sesión y responde siempre falso, sin
    error: nadie revierte un cobro y el panel solo repite «Confirma con la
    contraseña…». `verificar-reautenticacion-pedidos.sql` §1 lo comprueba
    antes de todo; en producción, `docs/10` («Antes de publicar» de 3.3 y
    3.4), como en la fila 2.5.
  - `order_reason_ok(acción, código, nota)`: el código es de la lista de
    esa acción; con `needs_note`, una nota de 3 a 300 caracteres.
  - `sri_final_consumer_cap(sucursal)`: el tope de su entidad legal en
    `sri_issuer_settings` (sin emisor, el valor por defecto de la columna).
  - `sri_invoice_amount(sucursal, líneas, envío)` (revisión de P2, P2-06):
    el importe que sumaría la factura, con la cuenta de `prepare_invoice`
    (la base de cada línea como `order_tax_lines`, su IVA, el envío como
    servicio con IVA general y el recargo de servicio de la entidad legal
    sobre la suma de las bases). `create_order` la usa con las líneas que ya
    calculó; `sri_order_invoice_amount(pedido)`, con las de `order_items` y
    la tarifa de envío del pedido. `verificar-reautenticacion-pedidos.sql` §5
    compara su resultado con el total de la factura emitida. Desde F-136
    (`20261027450000`) ya no suma el servicio: la base y el IVA salen de
    `sri_lines_totals` y el servicio es el del pedido.
  - `sri_buyer_required(sucursal, importe)`: Facturación encendida e
    importe de la factura > tope. Antes de la revisión de P2 comparaba
    `orders.total`, que no lleva el recargo de servicio: una venta de 48 USD
    con el 10 % pasaba a consumidor final y su factura (52) fallaba después.
  - `is_valid_billing_id(p)` (redefinida, P2-05): la cédula por algoritmo y
    el RUC por formato (D23), y además nunca las identificaciones de
    consumidor final (13 y 10 nueves).
  - `billing_required_response(sucursal, público)`: la respuesta única
    `billing_required`, con el tope escrito como se lee (50 o 50,50).
  - `order_mark_paid(pedido, forma, referencia)`: la marca de cobrado (solo
    un pedido pendiente y no cancelado) que comparten `confirm_payment` y,
    en 3b, PayPhone. La referencia queda como nota del evento.
- **Funciones para `authenticated`:**
  - `is_demo_order(client_ref)`: pura; ¿es la marca de la semilla? Sola no
    exime de nada (la manda el navegador). **Borrada en F-18**
    (`20261028017000`).
  - `order_has_invoice(pedido)`, `SECURITY DEFINER`: sí o no, sin datos del
    comprador.
  - Las dos las consultaba el guardián, que corre como `authenticated`; desde
    F-18, solo `order_has_invoice`.
- **RPC:**
  - `confirm_payment(p)`: `payments.confirm` en la sucursal (el dueño pasa),
    el comprobante (consumidor final o con datos, validados como
    `add_billing_to_order`) y el tope. Pasa a inmediato el disparador
    diferido de la factura (`set constraints … immediate`) y devuelve su
    `number` o el `invoice_message` de la venta sin comprobante. Desde F-249
    (v5, migración `20261028021000`), con `expected_total` no cobra un total
    distinto del que vio la caja (`invalid_state` con el total nuevo). Desde
    F-262 (v6, D75, migración `20261029300000`), con `expected_due` no cobra
    si lo que falta (total − `order_advance_applied`) ya es otro.
  - `revert_payment(p)`: con el JWT de quien autoriza; `payments.refund` (el
    dueño pasa), `recent_password_auth`, el motivo, nunca con factura
    (`has_invoice`). Deja el evento «pago» con el motivo y
    `orders.payment_reverted` en la bitácora (con `requested_by`, la cuenta
    del panel, solo si es del personal o el dueño).
- **`get_payment_options` v2** suma `invoicing_on` y `final_consumer_cap` (de
  la sucursal principal: la de la web y la de «Nueva orden»).
- **`get_charge_rule(pedido)`** (revisión de P2, P2-07; `authenticated`): para
  el cuadro «Cobrar» de un pedido guardado, `{invoicing_on,
  final_consumer_cap, invoice_amount, buyer_required}` con el tope de la
  entidad legal de la sucursal **del pedido** (el que aplica
  `confirm_payment`) y el importe de su factura. El dueño o
  `payments.confirm` en esa sucursal; el cliente recibe `forbidden`.
- **`billing_buyer_lookup(p_id)`** (28-oct, migración `20261028019000`;
  `authenticated`): para el mismo cuadro, en la tarjeta y en «Nueva orden»,
  con «Factura con datos», el nombre, el correo y la dirección de la última
  venta cobrada con factura de esa cédula o ese RUC exactos en el negocio
  (desde la v2, D64: mientras la facturación se conserva, y si no facturó
  aquí, el nombre y el correo de su cuenta de cliente). El dueño o
  `payments.confirm`; detalle en «Los datos de la factura por la cédula, al
  cobrar».
- **`create_order`**: el cuerpo de 1.7 con la sección 3b, después de calcular
  el total y antes de reservar stock. `billing_required` cuando el pedido es
  del público o llega cobrado del panel, a consumidor final y el importe de
  la factura (`sri_invoice_amount`) pasa del tope. Solo queda fuera la
  semilla de demostración **del dueño** (revisión de P2, P2-10): la marca del
  público o del personal ya no exime. Desde F-18 (`20261028017000`) tampoco
  la del dueño: no queda nadie fuera.
- **Sin INSERT directo en `orders` ni en `order_items`** (revisión de P2,
  P2-02): se borran las policies `orders_insert_admin` y
  `order_items_insert_admin` y se revoca INSERT a `anon` y `authenticated`.
  El dueño también crea pedidos solo con `create_order`, que es
  `SECURITY DEFINER`; los scripts SQL insertan como `postgres`.
- **El guardián `orders_action_guard`** (`trg_orders_action_guard`, `BEFORE
  UPDATE OF status, payment_status, payment_method, client_ref`):
  - `SECURITY INVOKER`, como `orders_staff_guard`: solo mira
    `current_user = 'authenticated'`, el dueño incluido;
  - rechaza con 42501 todo cambio de `client_ref` (revisión de P2, P2-01:
    la marca de la semilla solo la pone `create_order`), antes de la
    exención de la semilla;
  - rechaza con 42501 todo cambio de `payment_status` y el de
    `payment_method` de un pedido con factura;
  - exime la semilla de demostración solo con la regla de
    `orders_auto_invoice`: la marca (`is_demo_order`), el dueño y la fecha
    real (`created_at`) en el mismo cambio, y desde la revisión de P2 solo
    si el pedido no tiene factura; la marca sola, no. `orders.created_by` no
    entra en la regla: la semilla web se crea como invitado (sin
    `created_by`) y el dueño puede cambiar esa columna por PATCH. **Desde
    F-18** (`20261028017000`) no exime a nadie;
  - corre después de `trg_order_status_guard` («order_» va antes que
    «orders_»): si rechaza, se deshace la sentencia entera, también el stock;
  - la cocina por PATCH sigue, y cancelar también hasta la pieza P4.
- **`log_order_event` v4**: el cuerpo de G05b con `reason_code` y la nota en
  los eventos `estado` y `pago`.

- **`prepare_invoice`** (migración `20261016010000`, revisión de P2, P2-08)
  bloquea el pedido (`for update`) antes de mirarlo, como `confirm_payment` y
  `revert_payment`: una reversión a la vez espera o ve la factura.

Pruebas:
- `scripts/sql/verificar-reautenticacion-pedidos.sql`: `BYPASSRLS`, las
  formas del JWT, el tope (también la marca de la semilla del público y del
  personal, y las identificaciones de consumidor final), la reversión, el
  guardián (`client_ref`, la semilla con factura, el INSERT por la API) y el
  importe de la factura con el recargo de servicio y el tope de otra
  sucursal. Siembra en cada transacción el emisor que necesita (revisión de
  P2, P2-03);
- `verify:schema` §5, §8l, §8n, §8o, §8u2 y §8z, y la matriz §4b;
- `tests/unit/motivos.test.ts`, `cobro.test.ts`, `authorize.test.ts` y
  `validation-y-errores.test.ts` (`demo-run.test.ts` se retiró con el
  sembrador R37, F-18).

### Gerencia → Facturación electrónica (fila 3.2, migración `20261016030000`)

La pestaña de Gerencia que reúne lo que salió al SRI, lo que falta y lo que
hay que corregir (P3 del diseño `docs/39`; pantalla en `docs/22` §4.5). Sin
tablas nuevas: funciones sobre `electronic_invoices`, sus intentos,
`credit_note_requests` y `uninvoiced_sales`.

- **`invoice_urgency(kind, status, since, now)`** (interna): `{level,
  deadline_at}` con `ok`, `info`, `warn` o `danger`. Por enviar o sin
  respuesta: `info` hasta 5 min, `warn` hasta 60 y `danger` después;
  devuelta o no autorizada: `deadline_at` = `rejected_at` + 24 h y `danger`
  cuando faltan menos de 6 h; venta sin comprobante: siempre `danger`;
  solicitud de nota de crédito: `warn` y `danger` a las 24 h (bloqueada,
  `info`). Sin EXECUTE para nadie: la usa `invoices_list`.
- **`invoices_list(p)`** (`authenticated`): `p = {group, from, to, q,
  environment, cursor}`, con `group` en `por_enviar | enviadas | autorizadas
  | rechazadas | sin_comprobante | notas`. El dueño, `invoices.view` o
  `invoice_send_allowed()` (la caja no); a los demás, `forbidden`. Valida
  antes de usar (fechas con `try_date`, ambiente 1 o 2, búsqueda de hasta 100
  caracteres sin comodines, cursor `<instante>_<uuid>`): lo inválido es
  `invalid_input`. Devuelve `{rows, next_cursor, counts}` de 50 en 50; cada
  factura con su número, estado, urgencia, si ya tiene nota de crédito y sus
  últimos 10 intentos.
  - **v3 (migración `20261028018000`, pedido del dueño del 28-oct: las
    fechas a la vista):** cada factura o nota de crédito trae además
    `authorized_at`, `authorization_number` (en el esquema offline, la clave
    de acceso de 49 dígitos) y `rejected_at` (la primera vez que quedó
    devuelta o no autorizada; no se borra al reenviarla). Cada solicitud de
    nota de crédito trae, en `invoice`, `issue_date`, esas tres y `attempts`
    (los últimos 10 intentos de su factura, con la forma y el límite de las
    filas de facturas). Su `created_at` ya era cuándo se canceló o se
    reembolsó el pedido, o se aprobó quitar el plato: la base crea la
    solicitud en ese momento (`orders_credit_note_request`,
    `order_remove_item`). Copia la v2 de P6b y solo suma esas líneas; firma,
    permisos, filtros y conteos no cambian.
- **`order_invoice_badge(o orders)`** (`authenticated`, columna calculada
  `invoice_badge`): `{number, status, doc}` de la factura de venta o
  `{status: 'sin_comprobante'}`, del negocio de quien llama. Sin datos del
  comprador: Órdenes la pide para todo el personal que ve el pedido.
- **`issue_credit_note`, `dismiss_credit_note_request` y
  `add_billing_to_order` v2:** el dueño o `invoice_send_allowed()` (antes,
  solo el dueño); `add_billing_to_order` además se limita a los pedidos del
  negocio. La nota de crédito sale al SRI en el acto (`sri_dispatch_now`).
- **`dismiss_uninvoiced_sale(p)`** (`authenticated`): `{order_id, note}` con
  motivo de 3 a 300 caracteres; deja la venta `descartada` con `resolved_by`
  y `note`. Una ya resuelta → `not_found`.
- **`prepare_uninvoiced(p)`** (`authenticated`): `{order_ids}` de 1 a 50.
  Cada venta pendiente pasa por `prepare_invoice` (la regla del cobro: tope
  de consumidor final, emisor, caja); lo que falla sigue pendiente con un
  intento más y el mensaje nuevo, y lo emitido sale al SRI en el acto.
  Responde `{issued, results:[{order_id, ok, number | error, message}]}`.

Pruebas: `verify:schema` §8o (tres casos de 3.2) y la matriz §4b;
`tests/unit/facturacion-gerencia.test.ts` (grupos y niveles iguales a los de
la base, plazos, filtros de la URL y la pestaña);
`tests/unit/facturacion-fechas.test.ts` (la v3 es la v2 más los campos
nuevos y nada más, con los mismos permisos, y `sriAnswer`, lo que muestra la
pantalla); `tests/e2e/facturacion-gerencia.spec.ts`.

### Cancelar con motivo y anular con autorización (fila 3.5, P4, migración `20261016040000`)

Lo decidió el dueño (R35 y respuestas del 15-oct, `docs/39` §5): todos,
también el dueño, cancelan o anulan con un motivo de la lista y la contraseña
de quien autoriza. Reglas completas en `docs/03`, «Cancelar y anular».

- **Permiso** `orders.adjust` («Anular, corregir y dar cortesías», área
  `orders`, orden 32). Ningún rol del sistema lo trae.
- **Columnas de `orders`:** `cancel_kind` (`cancel` | `void`, con su CHECK),
  `cancel_reason_code` y `cancelled_by`. Null en las cancelaciones de antes.
- **Tabla `order_refunds`** (RLS; lectura para el dueño, `finance.view` o
  `invoices.view` del negocio; nadie escribe por la API): `order_id`, `kind`
  (`full`; P6 suma la parcial), `amount`, `method`, `cash_session_id` (el
  turno del cobro), `cash_movement_id` (el «refund» de otro turno, si el del
  cobro ya cerró), `reason_code`, `note`, `authorized_by` y `requested_by`.
- **`cancel_order(p)`** (`authenticated`; el cliente, `forbidden`):
  `{order_id, reason_code, note, requested_by}`. Solo en «nueva» (si no,
  `invalid_state`: «La cocina ya empezó: usa «Anular con autorización».»).
  Sin cobro, `orders.update_status`; cobrado, `payments.refund` y la
  devolución completa. Siempre `recent_password_auth()`.
- **`void_order(p)`** (`authenticated`; el cliente, `forbidden`):
  `{order_id, reason_code, note, refund, requested_by}`. En `preparando`,
  `motorizado`, `retirada` y, sin cobro, `entregado`. `orders.adjust`; cobrado,
  además `payments.refund` y `refund: true` (sin devolución, `invalid_input`).
  Por insumo, `inventory_apply` registra la devolución y la merma (el saldo
  no cambia) y fija `stock_restored_at` en el mismo UPDATE. Desde D61
  (`void_order` v8), con `entry_error` solo el dueño y sin merma: lo
  descontado vuelve como devolución.
- **Internas:** `order_refund_record(orders, reason, note, requester)` (la
  devolución y, con el turno del cobro cerrado, el movimiento «refund»
  aprobado en un turno abierto de quien pide o de quien autoriza; sin uno,
  `invalid_state`) y `order_requester(p)`. **P4b las reemplazó**
  (`order_refund_execute`; el turno es el de quien pide, con su sesión).
- **`orders_action_guard` v2** (también mira `cancel_kind`,
  `cancel_reason_code` y `cancelled_by`): el PATCH a «cancelada» da 403
  (también al dueño), las columnas de la cancelación no se tocan y un pedido
  anulado o «reembolsada» no se reactiva.

Pruebas: `verify:schema` §8w (cuatro casos), §7, §8n, §8o y 2.3 migrados a
las RPC (lo que imita el estado de antes de P4 se siembra con service_role) y
la matriz §4b; `tests/e2e/cancelar.spec.ts`; `roles-y-permisos.test.ts` (35
permisos).

### Anular a tiempo lo que no se paga (fila 4.2, migración `20261016045000`)

Hasta 4.2, un pedido nuevo sin pagar solo se anulaba el día 1 de cada mes
(la conservación mensual) y hasta entonces dejaba su stock apartado.

- **`cancel_expired_unpaid()`** (interna, sin EXECUTE para nadie): cancela
  los pedidos en «nueva» sin pagar que pasaron `abandoned_new_days` de
  Configuración → Datos (las reservas cuentan desde su fecha), de a 200 por
  corrida (`for update skip locked`). Deja `cancel_kind = 'cancel'` y
  `cancel_reason_code = 'payment_not_received'` en el pedido, y el motivo con
  la nota del plazo en su evento (como `cancel_order` de P4); el trigger
  devuelve el stock.
- **Tarea `unpaid-expiry`** cada 15 minutos, en el catálogo como «negocio»,
  pausable y de horario fijo. En `ci:local` y en la CI se pausa al empezar
  (sembraría cancelaciones a mitad de las pruebas).
- **`run_scheduled_retention` v2** usa esa misma función para los nuevos sin
  pagar y sigue cancelando lo que se quedó en la cocina
  (`abandoned_other_days`).

Pruebas: `scripts/sql/verificar-pedidos-vencidos.sql` (qué se cancela y qué
no, el motivo, la tarea y el catálogo) y `tests/unit/automatizaciones.test.ts`.

### Revisión adversaria de P4 y 4.2 (migración `20261016046000`)

Un revisor (con personal de permisos acotados, en una base local) encontró
2 fallas altas, 3 medias y 6 bajas. La migración redefine:

- **`orders_action_guard` v3:** por la API nadie regresa un pedido a «nueva»
  desde la cocina (sí reactivar un cancelado), y la exención de la semilla no
  cancela un cobrado ni pone «reembolsada».
- **`orders_stock_guard`** (trigger nuevo `trg_orders_stock_guard`, BEFORE
  UPDATE OF `stock_consumed`, `stock_restored_at`): 42501 para el rol
  `authenticated` (también el dueño). `UPDATE OF` mira lo que trae el PATCH,
  así `order_status_guard` sigue fijando `stock_restored_at`.
- **`cancel_order` v2:** también rechaza (`invalid_state`) si el historial
  (`order_events`, creado o estado) muestra que la cocina empezó; un cobrado
  en 0 se cancela sin devolución.
- **`void_order` v2:** un cobrado que se entregó alguna vez no se anula; la
  devolución de lo usado entra al `avg_cost` vigente (la merma sale igual, el
  valor no cambia); en 0, sin devolución.
- **`order_refund_record` v2:** el movimiento «refund» con `created_by` =
  quien autoriza.
- **`cash_voids` v2:** una devolución cuenta una vez (se omite la
  cancelación del mismo instante que el «reembolsado» y el «refund» ligado a
  `order_refunds`).
- **`cancel_expired_unpaid` v2:** sin comprobante (`payment_receipt_url is
  null`), desde el último cambio de estado (`state_changed_at`), en tandas de
  25.
- **`run_scheduled_retention` v3:** lo que se quedó en la cocina solo se
  cancela si no se cobró.

Pruebas: `verify:schema` §8w (un caso más), `verificar-cancelar.sql` (bloque
5, con personal) y `verificar-pedidos-vencidos.sql` (bloque 5).

### Devolución en dos pasos (P4b, migración `20261016047000`)

Reglas R1 a R3 del dueño (`docs/39` §6; `docs/03` «Devolución en dos
pasos»). Cierra F-09 y F-16c de `docs/41`.

- **Tabla `refund_requests`:** cada devolución pedida.
  - Columnas: `kind` (`cancel` antes de la cocina, `void` después), `amount`,
    `method`, `reason_code`, `note`, `cash_session_id` (de dónde sale el
    efectivo), `requested_by` y `requested_at`, `status` (`pendiente`,
    `autorizada`, `rechazada` o `vencida`), `decided_by`, `decided_at`,
    `decision_note` y `refund_id` (→ `order_refunds`).
  - Una sola pendiente por pedido (índice único parcial).
  - RLS de lectura: el dueño, quien la pidió, `payments.refund` en su
    sucursal o `finance.view`. Nadie escribe por la API.
- **`request_refund(p)`** (paso 1, la caja) y **`decide_refund(p)`** (paso 2,
  con `withAuthorizer`; nadie decide lo que pidió, salvo el dueño).
- **Internas** (sin EXECUTE):
  - `order_kitchen_started` y `order_was_delivered` (el estado o el
    historial);
  - `order_void_waste` (la merma por insumo, compartida con `void_order`);
  - `order_refund_execute` (la fila de `order_refunds` y, con el turno del
    cobro cerrado, el «refund» a nombre de quien pidió y aprobado por quien
    autoriza).
- **`cancel_order` v3 y `void_order` v3:** solo sin cobro (o en 0). Un
  cobrado responde `refund_request_required`, o la regla R1 si el cliente se
  fue con la cocina empezada.
- **Trigger `trg_orders_refund_hold`** (BEFORE UPDATE OF `status`): con una
  devolución pendiente, el pedido solo pasa a «cancelada». Corre para todos,
  también las RPC.
- **`order_refund_request(orders)`:** columna calculada para la tarjeta, solo
  para el personal y sin montos.
- **`cash_close` v2:** bloquea el turno (`for update`) antes de calcular lo
  esperado, y no cierra dos veces.
- **Se borran** `order_refund_record` y `order_requester`: los reemplazan
  `order_refund_execute` y la sesión de quien pide.

Pruebas:
- `verificar-cancelar.sql`, bloques 1 a 8: los turnos; personal con permisos
  acotados; quien pide no autoriza; R1; la pausa; el rechazo; la solicitud
  vencida y el doble cierre.
- `verify:schema` §8w: la API, la marca de la tarjeta, la pausa y R1 con
  merma.
- e2e `cancelar.spec.ts`: el cuadro de dos pasos.

### Revisión adversaria de P4b (migración `20261016048000`)

Un revisor (Sonnet, con personal de permisos acotados) no halló nada grave en
lo nuevo; sí 3 fallas medias y varias bajas en rutas laterales (F-29 a F-41
de `docs/41`). La migración define o redefine:

- **`order_in_my_tenant(uuid)`** (interna): el pedido es del negocio de quien
  llama, con el criterio de `add_billing_to_order`.
- **`register_cash_movement` v2:** sin «refund»; una devolución sale de un
  pedido, en dos pasos.
- **`cash_voids` v3:** un «reembolsado» cuenta a nombre de
  `order_refunds.requested_by`.
- **`request_refund` v2 y `decide_refund` v2:**
  - el negocio de quien llama;
  - quien pidió puede retirar (rechazar con nota), nunca autorizar;
  - vence si cambian el total o la forma de pago;
  - `cash_alert_check` de quien pidió;
  - un toque al pedido (`set status = status`) al pedir, rechazar o vencer,
    para que Realtime avise a las otras pantallas.
- **`order_refund_request` v2:** solo para quien ve el pedido
  (`orders.view` en su sucursal, o el dueño) y del mismo negocio. La nota de
  quien pidió solo va a quien decide.
- **`revert_payment` v2:** `invalid_state` con una devolución pendiente.

Pruebas: `verificar-cancelar.sql` bloque 9 (a a g); `verify:schema`, la
alerta de caja sin «refund» a mano.

### Los botones, revertir en dos pasos y nada se borra (P4c, migración `20261016049000`)

- **`orders_action_guard` v4:** deshacer una cancelación solo los primeros 30
  minutos (`state_changed_at`).
- **R6:** sin la policy `orders_delete_admin`; `revoke delete on orders from
  anon, authenticated`.
- **`refund_requests.kind`** suma `revert`. **`orders_refund_hold` v2:** solo
  pausan `cancel` y `void`.
- **`request_revert(p)`** (paso 1) y **`decide_refund` v3** (decide también
  `revert`: el cobro vuelve a «pendiente»).
- **`revert_payment` v3:** solo avisa (`revert_request_required`).
- **`cash_voids` v4:** «cobro_revertido» en efectivo, a nombre de quien pidió.
- **`order_can_undo(orders)`:** columna calculada para la tarjeta.

Pruebas:
- `verificar-reautenticacion-pedidos.sql` bloque 3: revertir en dos pasos.
- `verificar-cancelar.sql` 9d: revertir con una devolución pedida.
- `verify:schema`: `revertCharge` y §8u2 en dos pasos, y la matriz.
- e2e:
  - `cancelar.spec.ts`: «Más», «Cancelar pedido» y «Deshacer cancelación»;
  - `cobro.spec.ts` y `ordenes.spec.ts`: revertir en dos pasos.
- Las pruebas limpian sus pedidos con service_role (`deleteTestOrders`).

### Nada se borra sin dejar registro (P4d, migración `20261016049500`)

- **`audit_row_delete()`** (trigger AFTER DELETE): la foto completa de la
  fila en `audit_log` (acción `<tabla>.deleted`, `detail.row`), con quién y
  cuándo.
- **Tablas que la llevan:** gastos, compras, platos, categorías, insumos,
  competidores, consultas guardadas, roles, cajas, unidades, permisos de
  sucursal, facturas de prueba, modelos 3D y periodos de IVA.
- **Fuera, a propósito:**
  - lo que las funciones rehacen solas (asientos, nómina, recetas), que
    sería ruido;
  - las tablas con datos personales (perfiles, motorizados, RRHH), que
    siguen sus propias reglas de conservación.
- La bitácora se conserva 5 años (`purge_old_audit_log`).

Prueba: `verificar-cancelar.sql` bloque 10d.

### La cuenta de pérdidas y los avisos de las tareas (R5 y F-16b, migración `20261016049700`)

**R5, la cuenta de pérdidas:**
- La función contable **`service_losses`** («Cortesías y pérdidas de
  servicio», gasto) tiene su cuenta **5.3.05** en el plan provisional:
  `acct_seed_chart` v2 agrega solo lo que falta y la migración la corre para
  cada negocio.
- El dueño o el contador la cambian en Contabilidad → Plan de cuentas →
  cuentas por función.
- **`acct_inventory_day_target` v2:** la merma con `order_id` va a
  `service_losses`, y lo demás, al costo de ventas.
- Según la investigación, es un gasto no deducible en el régimen general.
  Lo confirma el contador.

**F-16b, los avisos de las tareas:**
- **Tabla `automation_notices`:** `jobname`, `ref_id`, `message` y
  `created_at`. La lee solo el dueño (RLS).
- La escriben `cancel_expired_unpaid` v3 y `run_scheduled_retention` v4
  cuando no pueden con un pedido, y desde F-336 `jobs_dispatch` v11 cuando
  una tarea tiene trabajo y no puede despertar su función (D78, migración
  `20261029325000`).
- **`list_automations` v2** trae `notices` (las 5 más nuevas de los últimos
  7 días) y `notices_total`, y Configuración → Automatizaciones las muestra.

Prueba: `verificar-perdidas.sql`.

### La reserva se factura al consumirse (R4, migración `20261016049800`)

- **`orders_auto_invoice` v3:** una reserva cobrada no se factura; se
  factura una sola vez, por el total, cuando pasa a «entregado».
- **El anticipo en los libros:** la función contable **`customer_advances`**
  («Anticipos de clientes», pasivo) tiene su cuenta **2.1.16**
  (`acct_seed_chart` v3). `acct_order_target` v2 manda ahí una reserva
  cobrada y sin entregar; al entregarla, pasa a ventas e IVA.
- Domicilio, retiro y restaurante se siguen facturando al cobrar.

Prueba: `verificar-reserva-factura.sql`.

### Corregir un plato y dar una cortesía (P5, migración `20261016050000`)

- **`order_items.line_kind`** (`normal` o `cortesia`). F-45: sin las
  policies `order_items_update_admin` ni `order_items_delete_admin`, y sin
  UPDATE ni DELETE para `anon` y `authenticated`.
- **Tabla `order_adjustments`:** `order_id`, `order_item_id`, `kind`
  (`remake` o `courtesy`; P6 suma `removal`), `item_snapshot` (sin la nota
  de la línea), `quantity`, `cost`, `reason_code`, `note`, `authorized_by`,
  `status` (`pendiente`, `entregado` o `cancelado`). RLS: la lee el dueño o
  el personal con `orders.view` en la sucursal del pedido, con la regla de
  lo de hoy (desde D76, F-275; antes, quien leyera el pedido, el cliente
  incluido: el costo, la nota y quién autorizó); nadie escribe por la API. `trg_orders_close_adjustments` cierra
  lo pendiente al salir, entregarse o cancelarse el pedido. Desde D95 cada ajuste nuevo sube
  `orders.items_revision` de su pedido (`trg_order_adjustments_revision`).
- **RPC:** `correct_order_item(p)` y `add_courtesy_item(p)`, para el
  personal (`orders.adjust` y `recent_password_auth`). Internas:
  `order_line_stock_needs(línea, cantidad)` (la regla de `create_order`) y
  `order_take_stock` (la merma o la cortesía, en orden de id).
- **El tipo de movimiento `cortesia`:** `inventory_movements_kind_check`,
  `inventory_apply` v2 e `inventory_movements_list` v2.
- **Contabilidad:** `acct_inventory_day_target` v3 (la cortesía, a
  `service_losses`), `acct_generate_core` v2 (un día con solo cortesías
  también entra) y `acct_order_target` v3 (una reserva rehecha después de
  entregarse sigue siendo venta: `order_was_delivered`).
- **La factura y Finanzas:** `order_tax_lines` v3 deja fuera la cortesía;
  `finance_pnl` v2 trae `courtesies`; `finance_dish_margin` y
  `finance_budget_report` v2 no la cuentan como vendida.

Prueba: `verificar-ajustes.sql`.

### Los montos de un pedido (F-47, migración `20261016050500`)

`trg_orders_amounts_guard` (BEFORE UPDATE OF `subtotal`, `total`,
`delivery_fee`, `delivery_fee_source`; desde 3b `online_payment` y desde F-136
`service_charge`) rechaza con 42501 los cambios del rol
`authenticated`, también del dueño: antes el dueño podía cambiar por la API
el total de un pedido, aunque estuviera facturado. Los montos los calculan
las RPC (`create_order` y, desde P6, quitar un plato con devolución). Mismo
patrón que `orders_stock_guard`.

Prueba: `verificar-ajustes.sql` bloque 4.

### Quitar un plato con devolución (P6a, migración `20261016060000`)

- **Tablas:** `order_items.line_kind` suma `quitada`; `refund_requests`
  suma el tipo `removal` con `order_item_id` y `quantity`; `order_refunds`
  suma el tipo `partial`; `order_adjustments` suma `removal`, `amount`,
  `refund_request_id` y el estado `aplicado`. `order_action_reasons` suma
  «customer_request» en `removal` (R2).
- **RPC:** `request_item_removal(p)` (paso 1, la caja). Internas:
  `order_removal_blocker(orders)` (la factura que lo impide) y
  `order_remove_item(orders, refund_requests)` (el stock, la línea, el
  total y el ajuste). Desde D62 `order_remove_item` también recibe lo
  pedido sin guardar (`remove_unpaid_item`, sin cobro: el ajuste con
  `amount` y `service_share` en 0 y el evento «(sin cobrar)»).
- **Versiones nuevas:** `decide_refund` v4 (tipo `removal`),
  `order_refund_execute` v2 (devolución parcial), `cash_voids` v5
  («plato_quitado»), `order_refund_request` v3 (el plato y cuántos, sin
  montos) y `acct_order_target` v4 (la devolución parcial y F-24).

Prueba: `verificar-quitar.sql`.

### El stock y la venta de una reserva, el día del evento (4.4, migración `20261016070000`)

- **`orders.stock_deferred`:** la reserva todavía no descontó sus
  ingredientes. Lo fija `create_order` para las reservas con receta.
- **`order_status_guard` v3:** al salir de «nueva», descuenta lo de las
  líneas `normal` (`order_line_stock_needs`), hasta donde alcance; lo que
  falta queda como evento `ajuste` del pedido.
- **`orders_staff_guard`:** suma `stock_consumed` y `stock_deferred` a lo
  que el personal puede ver cambiar al avanzar el estado (lo fija
  `order_status_guard` en el mismo UPDATE). El guardián no mira quién los
  cambió; desde D51 (`20261029110000`) ningún PATCH los alcanza, porque por la
  API solo se cambia `status` (F-265).
- **`order_sale_at(orders)`** (interna): la fecha de la reserva, o la del
  pedido. La usan `finance_vat_between`, `finance_pnl`, `finance_dish_margin`,
  `finance_budget_report` y `finance_projection`.
- **Desde D51 (migración `20261029110000`, F-265):** por la API nadie apaga
  `stock_deferred` (el privilegio por columna deja cambiar solo `status`; el
  disparador lo sigue cambiando al empezar la reserva, porque Postgres mira el
  privilegio sobre las columnas del SET) y una reserva con insumos por
  descontar no nace en un estado de cocina desde la API (`orders_birth_guard`).
- **Desde D53 (migración `20261029130000`, F-255): `order_status_guard` v6**,
  igual a la v5 salvo la condición de esta rama. `create_order` decide
  `stock_deferred` al reservar, con las recetas de ese momento: una reserva
  hecha antes de que su plato tuviera receta nacía sin aplazar y sin
  `stock_consumed`, y la rama solo descontaba lo aplazado, así que nunca
  descontaba nada. Ahora la rama también corre si el pedido es una reserva
  (o la cuenta de una reserva), no descontó nada (`stock_consumed` nulo) y la
  cocina la **empieza** (`old.status` «nueva», o «cancelada» al reactivarla):
  descuenta con las recetas de ese día. Si el plato sigue sin receta no hay
  nada que descontar y queda como antes. Solo al empezar: lo que faltó
  entonces queda en su evento `ajuste` y se corrige con un ajuste, y servirla
  o volverla a la cocina no vuelve a descontar (por eso las 5 cuentas de
  prueba ya servidas de la base del dueño quedan como están). Los pedidos
  que no son reserva no cambian. `create_order` no cambia.

Prueba: `verificar-reserva-stock.sql` (desde D53, §5: con la receta cargada después de reservar la
cocina descuenta al empezar y, cancelada, vuelve; sin receta no descuenta, tampoco al servirla ni al
volver a la cocina cuando la receta ya llegó; lo que faltó al empezar no se descuenta al servir; sin la
migración falla §5a y con la condición sin «solo al empezar», §5b y §5c), la unitaria
`reserva-descuenta-en-cocina.test.ts` (la v6 es la v5 con la condición nueva, y nada más) y, desde
D51, `verificar-columnas-protegidas.sql` §4 y §5.

### Las pérdidas y la calidad por plato (P5b, migración `20261016080000`)

- **`finance_losses(desde, hasta)`** (dueño o `finance.view`): lo rehecho,
  las cortesías y lo quitado (`order_adjustments`) por tipo, plato, motivo y
  turno (mañana, tarde y noche por la hora de Quito), y la merma de los
  pedidos anulados por motivo. Desde D119 (v2, `20261104140000`), lo
  devuelto va sin el 10 % de servicio (`amount − service_share`), como el
  flujo de caja.
- **`mkt_dish_quality(desde, hasta, filtros)`** (solo admin): cuántas veces
  se rehízo o se quitó cada plato, solo agregados.
- **Vista `order_items_sold`** (las líneas `normal`, `security_invoker`):
  las ocho funciones de Marketing que leían `order_items` la usan para no
  contar las cortesías ni los platos quitados como venta.

Prueba: `verificar-perdidas-reporte.sql`.

### La foto de lo borrado (F-49, migración `20261016090000`)

`audit_row_delete` v2 guarda la foto **completa** de cada fila borrada en la
tabla nueva **`deleted_rows`** (sin tope de tamaño; RLS: solo la lee el
dueño; nadie escribe por la API) y en `audit_log` una versión que cabe en sus
2000 bytes: si no entra, quita primero los campos más grandes y los anota en
`omitted`, con `deleted_row` apuntando a la completa. Antes, borrar un plato
con sus traducciones completas fallaba (F-49).

Prueba: `verificar-borrado.sql`.

### Los platos y los insumos se archivan (R6b-1, migración `20261016100000`)

- **`archived_at`** en `menu_items` e `inventory_items`; sin DELETE para
  `anon` y `authenticated` (tampoco el dueño). La fecha la fija la base
  y no se reescribe.
- **`trg_menu_item_archive_guard`:** un plato archivado queda con
  `is_active = false` (no se ve ni se vende).
- **`trg_inventory_item_archive_guard`:** un insumo que está en la receta o
  en los cambios de un plato vigente no se archiva; la base dice en cuáles.
- **`register_purchase` v4:** comprar un insumo archivado lo vuelve a la
  lista.
- Las listas del panel, el selector de compras y el de ingredientes no
  muestran lo archivado, ni la cola de traducción ni Configuración →
  Idiomas (lo archivado no gasta IA); los movimientos y Finanzas sí lo
  cuentan (su historia sigue).

Prueba: `verificar-archivar.sql`.

### Los gastos y las compras se anulan; competidores y consultas se archivan (R6b-2, migración `20261016110000`)

- **Nada de esto se borra por la API**, tampoco el dueño: `expenses`,
  `purchases`, `competitors` y `mkt_saved_queries` no tienen DELETE para
  `anon` ni `authenticated`. Los gastos no se cambian por la API (solo se
  crean) y las compras solo pasan por `register_purchase` y `void_purchase`.
- **Gastos:** `voided_at`, `voided_by` y `void_reason` (de 3 a 300
  caracteres). `end_expense` fija el último día (lo anterior queda en
  Finanzas); `void_expense` anula con motivo. Un gasto creado por la API nace
  vigente (`trg_expense_void_guard`). `expense_amount_between` vale 0 para un
  gasto anulado, así que sale de `finance_pnl`, el flujo de caja, el hogar,
  los presupuestos y los borradores contables; lo contabilizado se revierte
  con la fecha de la anulación desde D70 (F-284; antes se quedaba).
- **Compras:** las mismas tres columnas. `void_purchase` devuelve el stock
  como una compra en negativo (F-51: antes, como ajuste, era costo; desde
  D58, al precio de la compra y deshaciendo su aporte al promedio), y la
  compra anulada sale de `daily_points`, `finance_pnl`, `finance_cashflow`,
  `finance_day_detail`, `finance_range_breakdown`, lo del hogar y la
  clasificación contable. `acct_purchase_target` la trata como borrada: si
  estaba aprobada en los libros, `acct_generate_core` la revierte con lo
  guardado.
- **Competidores:** `archived_at`; `trg_competitor_archive_guard` pone la
  fecha y la deja en pausa (la recolección solo toma las activas);
  `competitor_board_rows` no muestra lo archivado. Sus publicaciones se
  guardan.
- **Consultas guardadas:** `archived_at` y `mkt_archive_query`;
  `mkt_save_query` cuenta el tope de 50 solo con las vigentes y avisa si el
  nombre es de una archivada.
- La bitácora nombra las acciones nuevas («expenses.voided»,
  «expenses.ended», «purchases.voided») y los grupos de lo borrado con su
  foto (P4c).

Prueba: `verificar-anular.sql` (7 bloques; el 7.º, la reversión contable).

### La nota de crédito parcial (P6b, migración `20261016120000`)

- **`electronic_invoice_lines.order_item_id`:** el plato del pedido de cada
  línea (null en el envío y en las facturas de antes de P6b);
  `order_tax_lines` lo devuelve y `prepare_invoice` lo guarda.
  **`modifies_line_no`:** en una nota, la línea de la factura que acredita.
- **`credit_note_requests`:** `amount`, `lines` (`[{order_item_id,
  quantity}]`) y `refund_request_id`; la causa nueva «item_removed» la deja
  `order_remove_item` al quitar un plato de un pedido con factura con datos.
  Sigue habiendo una sola solicitud abierta de cancelación o reembolso por
  factura (`credit_note_requests_open_full_uidx`); las de platos, varias.
- **Varias notas por factura:** se quitaron
  `electronic_invoices_one_credit_note_uidx` y
  `credit_note_requests_open_uidx`; `trg_credit_note_sum_guard` impide que
  la suma de las notas (sin las anuladas ni las no autorizadas) pase la
  factura, sin propina.
- **`issue_credit_note` v3:** por solicitud (`request_id`) o por factura
  (`invoice_id`, todo lo que queda). Prorratea por cantidad y lo último de
  cada línea va exacto. Una nota por todo lo que quedaba cierra también las
  demás solicitudes abiertas de la factura.
- **`orders_credit_note_request`:** cancelar o reembolsar después de una
  nota parcial pide una por lo que queda; reactivar el pedido descarta solo
  esa (las de los platos siguen).
- **`order_removal_blocker` v2:** con datos del cliente ya no bloquea, salvo
  en una factura de antes de P6b.
- `invoices_list` devuelve el monto de cada solicitud. La contabilidad ya
  restaba todas las notas autorizadas (`acct_order_target`).

Prueba: `verificar-quitar.sql` 5) y la nota parcial de `verify:schema` en el
SRI simulado.

### Los alérgenos de un plato, de una vez (8.2, F-54, migración `20261016130000`)

- **`save_menu_item_allergens(p_menu_item_id, p_allergens)`:** reemplaza los
  alérgenos del plato en una transacción; si algo falla, quedan los de
  antes. Valida cada valor contra el tipo `allergen` antes de convertirlo
  (`invalid_input`), quita los repetidos y, si la lista cambió, deja en la
  bitácora el antes y el después (`menu_items.allergens_saved`). Dueño o
  `menu.manage`, como `save_menu_item_components`.
- **`menu_item_allergens`:** sin la policy `allergens_admin_write` ni
  INSERT, UPDATE o DELETE para anon y authenticated; la carta la sigue
  leyendo.

Prueba: `verificar-personalizacion.sql` 4) y `verify:schema` §8u-ter.

### Los avisos del pedido (6.7 y 6.8, migración `20261016150000`)

- **`validate_app_setting` v15:** la clave `order_sounds` (arriba, en
  `app_settings`). La lista de estados que suenan se repite en
  `SOUND_EVENTS` y `sonidos-pedido.test.ts` compara las dos.
- **`get_order_sounds()`** (anon y authenticated): devuelve esa clave, o
  `{}`. Es lo único de `app_settings` que lee el público.

Prueba: `verificar-avisos.sql`.

### La tarjeta en línea con PayPhone (3b.1, migración `20261016160000`)

- **`payment_settings.card_online`** (apagado): solo se prende con la
  integración `payphone` guardada (`trg_payment_settings_card_online`,
  también por PATCH). `get_payment_options` da `card_online` solo con el
  interruptor y las claves; `update_payment_options` v2 lo acepta y
  `audit_payment_settings` lo anota.
- **`integration_secrets`:** el proveedor `payphone` (el token en Vault y
  `config.store_id`); `integration_input_error` v3 valida su forma.
- **`orders.online_payment`:** lo pone `create_order` v17 (solo el público,
  en domicilio y para llevar, con `card_online`); nadie lo cambia por la
  API (`orders_amounts_guard` v2).
- **`online_payments`:** cada intento (el número opaco `client_tx_id`, el
  monto en centavos, el estado y lo que respondió PayPhone). La lee quien
  ve el pedido; solo la escriben sus funciones.
- **`online_payment_prepare`, `online_payment_confirm` y
  `online_payment_voided`** (solo `service_role`, Edge Function `payphone`).
  Confirmar aprobado y con el monto exacto cobra con `order_mark_paid`; si
  no cuadra o el pedido ya no se cobra, pide anularlo en PayPhone.
- **`confirm_payment` v2:** la caja no «cobra» con tarjeta un pedido en
  línea. **`cancel_expired_unpaid` v4:** lo anula a los 20 minutos sin
  pago. **`track_orders_v2` v3:** `online_payment` y `online_status`.

Prueba: `verificar-tarjeta-en-linea.sql` y `verify:schema` §8p-bis.

### Anular el cobro en línea (3b.3, migración `20261016170000`)

- **`online_payment_reverse_info(p)`** (authenticated): para quien acaba de
  autorizar la devolución (`refund_requests.decided_by`), el cobro en línea
  aprobado del pedido, si es por el total y del mismo día; si no,
  `manual_refund` con el porqué. La usa la Edge Function `payphone`
  (acción `reverse`) con la sesión de quien llama.
- **`prepare_invoice` v6:** la forma de pago de una venta con tarjeta en
  línea sale del tipo de tarjeta de PayPhone (crédito 19, débito 16).

Pruebas: `verificar-tarjeta-en-linea.sql` 5) y `verificar-sri.sql` 9).

### Los avisos con el teléfono bloqueado (6.9, migración `20261016200000`)

Web Push sin dependencias, construido apagado. El cliente toca «Avisarme
cuando avance» en el seguimiento; si el negocio lo encendió, el navegador se
suscribe y cada cambio del pedido llega aunque el teléfono esté bloqueado
(en iPhone, con la web abierta desde la pantalla de inicio).

- **`push_vapid`** (una fila, sin API): la clave pública VAPID de la
  plataforma; la privada vive en Vault (`push_vapid_private`). Las genera la
  Edge Function `push-order` (acción `setup`, con la sesión del dueño) y las
  guarda `push_store_keys` (service_role), una sola vez.
- **`app_settings.push_notifications = {enabled}`**: el interruptor;
  `validate_app_setting` v16 lo deja prender solo con las claves y el correo
  de privacidad del negocio (el contacto `sub` de VAPID).
- **`push_subscriptions`** (RLS, sin API): el pedido, el endpoint, `p256dh`,
  `auth`, los textos del aviso en el idioma del teléfono y sus cuentas
  (`sent_count`, `failures`). Termina con «entregado» o «cancelado», con 404
  o 410 del servicio, tras 5 fallas seguidas o en la conservación mensual
  (`run_scheduled_retention` v6, paso f); al terminar quedan la fila y sus
  cuentas, sin el endpoint ni las claves (`push_subscriptions_live`).
- **`get_push_config()`** (público): `{enabled, public_key}`.
  **`save_push_subscription(p)`** (público): un pedido abierto, el endpoint
  de un servicio de push conocido (`push_endpoint_ok`: FCM, Mozilla, Apple,
  WNS; en la pila local también `push-simulado`), las claves con su forma,
  los textos de los eventos del seguimiento (hasta 120 caracteres), hasta 3
  teléfonos por pedido y 20 intentos por hora y conexión.
  **`get_push_status()`** (dueño): `{keys, contact, switched, live}`.
- **`orders_push_notify`** (AFTER UPDATE OF status, payment_status): con
  teléfonos suscritos y el interruptor encendido, `jobs_post('push-order', …)`
  con el cambio; pg_net lo manda al confirmar la transacción. La función
  decide el evento con la regla del sonido del seguimiento
  (`_shared/push-events.ts`), lee `push_targets`, cifra (RFC 8291) y firma
  (VAPID, RFC 8292) con Web Crypto (`_shared/webpush.ts`) y anota cómo le fue
  con `push_result`.

Pruebas: `verificar-avisos-push.sql`, `webpush.test.ts` (el ejemplo del RFC
8291, byte a byte), `avisos-push.test.ts`, `verify:schema` §8p-ter (de punta
a punta con el servicio simulado) y `avisos-push.spec.ts`.

### El pedido guiado (6.1, parte A-2, migración `20261017010000`)

Lo que la base necesita para el pedido paso a paso de `docs/42`:

- **`branches.table_count`** (1 a 200, 9 por defecto) y **`branches.web_orders`**
  (la principal, encendida): cuántas mesas tiene cada local y cuáles reciben
  pedidos de la web. `orders_table_range` pasa a 1–200; el tope de cada
  local lo revisa `create_order`.
- **`menu_categories.is_addon`** (Extras y Porciones) y
  **`menu_categories.reservation_only`** (la categoría nueva
  `especiales_reserva`, la primera). Son públicas como la tabla: la web las
  lee con cada plato (`menu_categories(is_addon,reservation_only)` en la
  consulta de la carta).
- **`menu_items.also_regular`** («también en la carta normal») y
  **`menu_items.variant_title`** (el título de las opciones, de 1 a 30;
  vacío = «Tamaño»).
- **`order_items.parent_item_id`** (lo de «Agrégale», unido a su plato; con
  índice y `on delete cascade`) y **`order_items.allergens allergen[]`** (las
  alergias de quien come ese plato). Es dato de salud: el disparador
  **`trg_orders_clear_line_allergens`** (AFTER UPDATE OF `health_consent_at`)
  las borra de todas las líneas cuando el pedido pierde su permiso de salud;
  su función no se llama por la API. Desde D63 (`20261029240000`) la
  conservación además las vacía al plazo directamente, también en un pedido
  que nunca tuvo la fecha del permiso (F-248, F-272), donde el disparador no
  corre.
- **`app_settings.reservation_specials_min_people`** (20): desde cuántas
  personas una reserva ve los especiales; `validate_app_setting` v17 lo deja
  entre 2 y 50.
- **`get_guided_config()`** (público, solo lectura): los locales abiertos
  con `web_orders` (nombre, dirección, mesas, cuál es el principal) y
  `specials_min_people`. Desde la v2 (F-338, migración `20261029340000`)
  también `contact_retention_days`, el plazo de Configuración → Datos (90
  sin ajuste, la expresión de `get_public_business_profile`) que dice la
  casilla del permiso de salud de la web y del panel.
- **`create_order` v18**: ver `docs/03`, «El pedido guiado».
- **El primer especial**: «Parrillada de pollo» (papas cocinadas o fritas,
  4,50; `variant_title` «Papas»), si no está.

**A domicilio, el local más cercano (pedido del dueño, 22-oct, migración
`20261017050000`).**

- **`branches.lat` y `branches.lng`** (`numeric(9,6)`, los dos o ninguno,
  `branches_location_chk`): el punto de cada local en el mapa. Los marca el
  dueño en Gerencia → Sucursales con **`set_branch_location(p)`** (solo
  admin; vacío lo quita; queda en la bitácora).
- **`delivery_origin(p_lat, p_lng, p_branch)`** (interna): el local que
  entrega y la distancia en línea recta (km).
  - Sin `p_branch`, elige el más cercano entre los abiertos con
    `web_orders`. El principal sin punto propio usa el pin del negocio
    (`business_profile`), así que con un solo local todo sigue igual.
  - Con `p_branch`, mide desde ese local.
  - `many` dice si el público tiene más de un local.
- **`delivery_zone_for` v3**: la distancia y la tarifa salen de ese local, y
  nombra el local (`branch`) si hay más de uno.
- **`create_order` v20**: a domicilio con ubicación, el pedido del público
  va al local más cercano (el `branch_id` que mande se ignora). El del
  personal queda en su local. La tarifa y `order_delivery.distance_km` se
  miden desde el local que entrega.
- Pruebas: `verificar-domicilio-cercano.sql`.

**El panel (A-3, migración `20261017020000`).** `save_branch` v3 guarda
`table_count` (1 a 200) y `web_orders` solo si vienen, y la principal
siempre recibe los pedidos de la web (`invalid_state`): la web sin local
elegido va a ella. La bitácora anota los dos. «Reserva grande desde» se
guarda con `set_app_setting` y las marcas de la carta (`is_addon`,
`reservation_only`, `also_regular`, `variant_title`) con las policies de
siempre (`menu_categories_admin_write`, `menu_items_admin_all`).

Pruebas: `verificar-pedido-guiado.sql` (§1 mesas y locales, §2 «Agrégale»,
§3 alergias por plato, §4 especiales, §5 configuración y permisos, §6
`save_branch`) y `pedido-guiado.test.ts`.

### El cierre de un mes con más de 150 orígenes (F-79, migración `20261023100000`)

`acct_before_close` (interna, la llama `acct_set_period_status` al cerrar)
recorre el mes por tandas de 150 con el cursor de `acct_generate_core` hasta
el final, con un tope de 20 tandas (3 000 orígenes): antes hacía una sola y,
como la lista trae siempre los turnos, movimientos de caja, compras, gastos,
envíos y días de inventario del mes aunque ya estén aprobados, ningún mes
real (400 a 600 orígenes) cerraba. Misma firma y permisos (`revoke … from
public, anon, authenticated`). Pruebas: `verificar-sembrador-contabilidad.sql`
§7 y `verificar-contabilidad.sql`.

### La cola de traducción en el servidor (B7.1, migración `20261025010000`)

El porqué y el flujo están en `docs/20` («La cola de traducción en el
servidor»). Se publica con el motor del navegador (`browser_free`): con él
nada de esto corre y todo sigue como en la fila 2.4.

- **Ajustes** (`validate_app_setting` v20): `translation_engine`
  (`browser_free` | `ai`; sin fila, `browser_free`) y
  `ai_translation_monthly_cap_usd` (0 a 0,50; sin fila, 0,50). Las funciones
  que los leen recortan lo que llegue: una escritura directa por la policy de
  `app_settings` no sube el tope ni cambia el motor a otra cosa.
- **`is_translations` v2**: el nombre del campo admite cifras después de la
  primera letra (`^[a-z_][a-z0-9_]{0,39}$`, más amplio que el de antes: todo
  lo guardado sigue valiendo). Así caben `variant_title` y `opt_<clave>`, el
  nombre de cada opción (si la clave trae guiones o tildes, `opt_` y su
  huella; no `variant_<clave>`, que chocaría con `variant_title` si una opción
  se llamara «title»).
- **`menu_items.translate_name boolean not null default false`**: la casilla
  «nombre común» (Q-B7.3). Solo con ella se traduce el nombre del plato.
  `translation_item_sources(p_item jsonb)` recibe la fila como jsonb (no
  `menu_items`): una función de la fila sería para PostgREST una columna
  calculada más del plato.
- **`translation_jobs`** (RLS sin policies; sin privilegios para anon ni
  authenticated): `entity` (`menu_item`, `menu_item_component`,
  `menu_category`), `entity_id`, `field`, `source_text` (1 a 600, recortado),
  `source_fingerprint` (md5 de campo y texto; clave única con entidad y
  campo: el mismo español no se encola dos veces), `status` (`pending`,
  `running`, `done`, `failed`, `skipped`), `attempts` (hasta 3), `last_error`,
  `source_lang` (el idioma en que venía, según la IA) y sus fechas.
- **Encolar** (solo con claims de la API y el motor `ai`):
  `menu_items_translation_queue` (BEFORE INSERT y UPDATE OF `name`,
  `description`, `combo_description`, `availability_note`, `variant_title`,
  `variants`, `translate_name`, `translations`, `translations_auto` y
  `archived_at`) encola cada campo que en algún idioma está `missing` o
  `stale` (los estados de `fieldState` del panel, en
  `translation_field_state`), quita las traducciones automáticas cuyo español
  ya no existe (lo manual se queda), deja de lado lo pendiente de un español
  viejo o de una opción quitada y fija `translation_pending` = hay trabajos
  abiertos. Un plato archivado suelta lo suyo.
  `menu_item_components_translation_queue` y
  `menu_categories_translation_queue` (AFTER) encolan el nombre si le falta
  algún idioma (la categoría, también cuando cambia). `translation_enqueue`
  vuelve a la cola el mismo español ya hecho, saltado o fallido.
- **La huella**: `translation_fingerprint` es la FNV-1a de 32 bits del panel
  (`sourceFingerprint`) sobre el texto recortado como `trim()`
  (`translation_clean`): la base y el panel escriben y entienden las mismas
  marcas en `translations_auto`.
- **La Edge Function** (`service_role`; B7.2): `translation_jobs_claim(p_limit)`
  toma hasta 200 (40 por defecto) con `skip locked`, devuelve lo trabado más
  de 15 minutos y salta lo de algo borrado; cada trabajo va con el nombre de
  su plato. `translation_apply(p)` recibe `{items: [{job_id, source_lang,
  spanish, translations}]}` y aplica cada uno por su lado
  (`translation_apply_dish`, `_component`, `_category`), con la fila
  bloqueada antes que el trabajo (el mismo orden que el guardado del panel):
  solo si el español sigue igual (TR-12 por contenido), sin pisar `manual`,
  `legacy` ni `done`, lo que no llegó o pasa de 3 veces el largo del español
  queda «no se pudo» (la huella sin texto) y la columna se ajusta a 8 000
  como `fitColumn`. Si `source_lang` no es `es`, el español va a la columna
  (si cabe en su tope) y el original queda en `translations.<idioma>` como
  `manual`, con la fila `menu_items.translation_normalized` en la bitácora.
  Al final, cada plato tocado queda pendiente solo si le quedan trabajos.
  `translation_job_fail(p)` devuelve trabajos a la cola (al tercer intento,
  `failed`; con `count_attempt = false`, sin gastar el intento: el tope o la
  clave que falta). Lo que escribe `translation_apply` no vuelve a encolar
  ni a marcar (`ojo.translation_apply`, también en
  `mark_menu_item_translation_pending` v2).
- **Encender y apagar**: el disparador `app_settings_translation_engine`
  encola lo que falta al pasar a `ai` (sin tocar los platos) y, al volver a
  `browser_free`, deja de lado lo pendiente: el panel retoma por
  `translation_pending`.
- **El gasto**: `ai_translation_cap()`, `ai_translation_spent_this_month()`
  (el paso `translate` y los suyos, `translate_reintento`…, por el mes de
  Quito) y **`ai_reserve` v3**, que frena esos pasos primero por su tope
  (`cap: 'traduccion'`); lo gastado en traducir cuenta también en el semanal
  y el mensual de la IA.
- **El despertador**: **`jobs_dispatch` v8** suma `translate` (solo con `ai`,
  algo en la cola y al menos 0,01 USD libres en los tres topes: con menos no
  cabe ni un lote y cada 5 minutos quedaría una corrida «tope» en `ai_runs`)
  y la tarea `translation-dispatch` (`*/5 * * * *`, fija y pausable) en
  **`automation_catalog` v4**. La despertada va a la Edge Function
  `translate` (B7.2, `docs/20`).
- **Para el panel** (authenticated, solo el dueño por dentro):
  `translation_queue_status()` (motor, pendientes, fallidos, hechos del mes,
  el último error, gasto y tope del mes) y `translation_retry_failed()`
  (`invalid_state` con `browser_free`).

Pruebas: `verificar-cola-traduccion.sql` (§1–§6, tres mutantes),
`verify:schema` §8u-bis2, la matriz §4b y `cola-traduccion.test.ts`. La
revisión adversaria ajustó varias de estas funciones (sección siguiente).

### La cola de traducción, después de la revisión adversaria (B7, migración `20261025020000`)

Un revisor (Sonnet) no halló nada grave en B7.1; sí 3 fallas medias y 4 bajas
(F-113 a F-119 de `docs/41`; F-120, del propio arreglo, antes del commit). La
migración redefine:

- **`ai_reserve` v4 y `ai_log_run` v6** (F-113): el paso tiene que cumplir
  `^[a-z][a-z0-9_]{0,39}$` («Translate» o «translate-x» no pasaban por el
  tope de la traducción) y la corrida que cierra una reserva conserva su paso
  («La corrida tiene que conservar el paso de su reserva.», `invalid_input`).
  Los grants, como antes: authenticated y service_role.
- **`translation_apply` v2** (F-114, F-116): recorre los trabajos por
  `entity`, `entity_id` y su orden en el lote (cada uno bloquea solo su fila
  y la marca final toca solo platos ya bloqueados: dos tandas a la vez no se
  traban); un idioma de origen que no es de la carta falla de una, sin
  reintentos («el texto parece estar en un idioma que la carta no maneja
  (%s): escríbelo en español»), y `translation_pending` solo se recalcula si
  el motor sigue en «ai».
- **`translation_apply_dish`, `_component` y `_category` v2** (F-114, F-115):
  pasan a español solo desde los seis idiomas de la carta, con un español que
  no sea el mismo con otras mayúsculas y de un largo entre un tercio y el
  triple del original (más 20 caracteres, `c_norm_ratio` y `c_norm_slack`);
  la fila de la bitácora guarda el `original`. La categoría llena solo los
  idiomas que le faltan: no pisa ni borra lo escrito a mano.
- **El disparador `menu_categories_translation_reset`** (BEFORE UPDATE OF
  `label`, definer como los de la cola; F-115): si cambia el nombre y la misma
  escritura no trae traducciones, quita los nombres viejos (la cola pone los
  nuevos).
- **`menu_items_combo_len`** (F-117): `combo_description` hasta 600, como
  `description`; se crea `not valid` y se valida si ningún plato lo incumple.
- **`menu_items_translation_queue` v2 y `translation_jobs_claim` v2**
  (F-118): archivar un plato deja de lado también los trabajos de sus
  ingredientes, y la toma los salta.
- **`translation_compact` v2** (F-119): lo que no es un objeto pasa igual y
  el CHECK lo rechaza (antes se volvía `{}` y vaciaba las traducciones).

Queda como está: los recorridos de la cola no filtran por negocio (hoy hay
uno solo; `docs/13`).

Pruebas: `verificar-cola-traduccion.sql` §7 (a a g) y cuatro mutantes más (la
v3 de `ai_reserve`, la categoría de B7.1, `translation_compact` de B7.1 y el
disparador como invoker).

### El historial de las propuestas de la IA (B8.2, migración `20261026010000`)

El porqué y cómo se usa están en `docs/16` (§4 y §10). Antes, rehacer la
semana borraba lo que no se había decidido, lo que la rúbrica rechazaba no
quedaba en ningún lado y el guion tenía una sola versión (R6: nada se borra
sin registro).

- **`proposal_versions`** (nueva; RLS `proposal_versions_admin_select`: solo
  el dueño la lee; `authenticated` tiene solo `select`, `anon` nada y nadie
  la escribe por la API): una fila por versión de una propuesta (`kind =
  'proposal'`) o de su guion (`'script'`), con la foto completa de lo que el
  equipo edita (`content`), quién la escribió (`author`: `ia` o `equipo`, y
  `created_by`) y `unique (proposal_id, kind, version)`. La 1 es de la IA y
  cada edición agrega la siguiente. Una propuesta o un guion de antes de esta
  migración recibe su 1 (la foto de antes, con su fecha) en su primera
  edición, o cuando la IA vuelve a escribir el guion.
- **`marketing_proposals`** gana `run_id` (→ `ai_runs`: la llamada que la
  escribió, solo si es del negocio, de la semana y del paso de su origen),
  `origin` (`resumen`, `reescritura` o `variante`; las variantes de antes
  quedan `variante` y el resto `resumen`), `ai_rejected_reason` (hasta 500;
  solo en una `descartada`), `superseded_at` (solo en `propuesta` o
  `descartada`), `edited_at/by`, `chosen_at/by`, `published_at` y
  `ai_label_confirmed` (lo usa B8.6). Estado nuevo: `enviada`.
  **`proposal_scripts`** gana `edited_at/by`.
- **`ai_save_week` v5**: rehacer la semana marca `superseded_at` en lo no
  decidido y en lo rechazado de la corrida anterior (ya no borra). Las
  propuestas salen del resumen o de la reescritura (las variantes entran
  por `ai_add_proposal`). `rejected` (hasta 20 por corrida) entra como
  `descartada` con su motivo; una mal formada se salta sin frenar la semana
  (`rejected_skipped` en la respuesta). Una propuesta inválida deshace todo:
  nada queda reemplazado a medias.
- **`ai_insert_proposal` v2** (interna; firma nueva con `p_origin` y
  `p_rejected_reason`, la de tres argumentos se borra): la versión 1 de cada
  propuesta.
- **`ai_add_proposal` v2**: la variante, con `origin = 'variante'`.
- **`ai_edit_proposal(p_id, p)`** y **`ai_edit_script(p_proposal_id, p)`**
  (nuevas; `authenticated`, solo `is_admin()` por dentro). Validan antes de
  leer: título de 1 a 200, gancho hasta 300, guion hasta 2000, horario hasta
  60, porqué hasta 1200, esfuerzo, un formato de la lista de la IA y un plato
  de la carta sin archivar; en el guion, de 1 a 30 escenas con sus cinco
  campos, texto hasta 2200, hasta 30 hashtags y duración de 1 a 600.
  - `version` es opcional: si no es la de ahora, `invalid_state` (otra
    pantalla la cambió).
  - Sin cambios no hay versión.
  - Lo publicado, descartado, reemplazado o rechazado no se edita
    (`invalid_state`).
  - Cada cambio deja su versión y su fila en la bitácora:
    `marketing.proposal_edited` o `marketing.script_edited`, con los campos.
- **`ai_decide_proposal` v2**: de propuesta a aprobada o descartada; de
  aprobada a enviada, publicada o descartada; de enviada a publicada o
  descartada. Lo reemplazado y lo rechazado no se deciden («Esa propuesta es
  del historial: ya no se decide.»). Guarda `chosen_at/by` al aprobar y
  `published_at` al publicar.
- **`ai_save_script` v3**: bloquea la propuesta, conserva el guion de antes
  como versión 1 y cada guion de la IA es una versión nueva (deja de estar
  «editado»).
- Internas, sin EXECUTE para nadie: `ai_proposal_snapshot`,
  `ai_script_snapshot` y `ai_add_version`.

Pruebas: `verificar-ia-historial.sql` (§1 a §5 y doce mutantes: once los
atrapa la suite y uno el CHECK de reemplazadas), `verificar-ia-semanal.sql` §3
(rehacer ya no borra), `verify:schema` §8w y §4b, e `ia-historial.test.ts`.

### El guion con sus prompts de imagen y video (B8.4, migración `20261026020000`)

Para mandar una propuesta a Gemini (B8.6 y B8.7) o copiar su prompt, el
guion trae tres prompts de imagen y uno de video (`docs/16` §8). Las reglas
fijas (personas inventadas y adultas, sin testimonios, el plato real sin
cambiar, sin marcas ajenas, sin texto en la imagen) **no se guardan**: las
pone el código al usarlos (`lib/ai/media-rules.ts`), así ninguna edición las
quita.

- **`proposal_scripts`** gana `image_prompts` (jsonb, una lista de hasta 3
  `{scene_index, prompt}`; CHECK de tipo y largo) y `video_prompt` (de 1 a
  1500 caracteres, o null).
- **`ai_script_prompts_error(p_scenes, p_images, p_video)`** (interna, sin
  EXECUTE para nadie): devuelve el motivo si un prompt de imagen no es un
  objeto con su escena (que exista en el guion) y un texto de 1 a 1000
  caracteres, si hay más de 3, o si el de video no es un texto de 1 a 1500; si
  no, null. Mira el tipo antes de leer cada valor.
- **`ai_script_snapshot` v2**: la foto de cada versión lleva los prompts.
- **`ai_save_script` v4**: valida y guarda los prompts; una Edge Function que
  todavía no los manda deja la lista vacía y el video en null.
- **`ai_edit_script` v2**: el dueño también corrige `image_prompts` y
  `video_prompt`, y los prompts se validan contra las escenas que quedan
  (quitar una escena no deja un prompt apuntando a ella).

Pruebas: `verificar-ia-historial.sql` §6, `ia-guion.test.ts` y la matriz §4b.

### Google como proveedor y los topes por proveedor (B8.5, migración `20261026030000`)

La tabla de topes y el porqué están en `docs/16` §11 («Configuración → IA y
los topes por proveedor»). La migración se armó tomando la versión vigente de
cada función que cambia (`npm run sql:vigente`) y aplicándole solo el cambio.

- **`integration_secrets_provider_check`** acepta `google`.
  **`integration_input_error` v4**: la clave de Google (Gemini) y la de
  YouTube se validan por su largo (20 a 200) y sus caracteres, no por la forma
  «AIza» (Google no la documenta, B8.1); la Edge Function las prueba antes de
  guardarlas.
- **`ai_runs.provider`** (`anthropic` de fábrica, o `google`): un CHECK exige
  que lo de Google sea un paso de medios (`imagen` o `video`, con sus
  reintentos). Índice `ai_runs_provider_idx`.
- **`ai_spent_since(p_from, p_provider = 'anthropic', p_step = null)`**
  (interna; reemplaza a la de un argumento): lo gastado de un proveedor (null =
  todos) y de un paso con sus reintentos, con la regla de siempre (la parte
  del crítico de una reserva, solo 10 minutos). `ai_spent_this_week`,
  `ai_spent_this_month` y `ai_translation_spent_this_month` cuentan solo
  Claude; nuevas `ai_image_spent_this_week`, `ai_video_spent_this_month` y
  `ai_total_spent_this_month` (todo).
- **Topes de los medios** (internas): `ai_image_weekly_cap_max()` 0,50 y
  `ai_video_monthly_cap_max()` 4, inmutables; `ai_image_weekly_cap()` (sin
  valor, su máximo) y `ai_video_monthly_cap()` (sin valor, 0), recortados.
- **`ai_reserve` v5**: con `provider = 'google'` frena con el tope de las
  imágenes (`cap: 'imagenes_semanal'`) o del video (`'video_mensual'`), bajo
  el mismo candado, sin mirar los de Claude; lo de Claude, como antes.
- **`ai_log_run` v7**: guarda el proveedor de lo que no tenía reserva; la que
  cierra una reserva conserva su paso y su proveedor («La corrida tiene que
  conservar el paso y el proveedor de su reserva.»).
- **`ai_budget_status` v3**: los cuatro de antes más `translation_*`,
  `image_*`, `video_*` y `total_month_spent`.
- **`ai_recent_stops(p_limit)`** (authenticated, solo `is_admin()`): los
  últimos frenos (`tope` o `fallido` con su nota), de 1 a 50.
- **`validate_app_setting`**: `ai_image_weekly_budget_usd` (0 a 0,50),
  `ai_video_monthly_budget_usd` (0 a 4), `ai_video_mode` (`copiar_prompt` o
  `api`) y `ai_image_size` (`1K` o `2K`), sembrados con 0,50, 0,
  `copiar_prompt` y `1K`.

Pruebas: `verificar-ia-semanal.sql` §7, `configuracion-ia.test.ts`,
`integraciones.test.ts` (`checkGoogleAi` y las de YouTube, Meta y PayPhone),
`ia-datos.test.ts`, la matriz §4b y la e2e `configuracion-ia.spec.ts`.

### Las imágenes con IA (B8.6, migración `20261026040000`)

El flujo y el porqué están en `docs/16` §8 («Las imágenes con IA») y §14. La
Edge Function es `supabase/functions/ai-media/`.

- **`proposal_media`** (nueva; RLS `proposal_media_admin_select`: solo
  `is_admin()` de su negocio; `revoke all` de `public`, `anon` y
  `authenticated` y solo `select` para `authenticated`): cada imagen pedida
  (el video llega en B8.7) con su escena, su prompt (copiado del guion al
  pedir), su estado (`pedido` → `generando` → `listo` o `fallido`), su archivo
  (`storage_path`, `mime`, `bytes`; un CHECK exige archivo y tipo en lo
  `listo`), el modelo, el costo y la corrida (`run_id`, de Google), el motivo
  de un fallo, la casilla «El plato se ve igual al real» (`looks_real` con
  quién y cuándo), el descarte (R6: `discarded_at/by` y `discard_reason` de 3 a
  300) y `file_removed_at` (la conservación borró el archivo; la fila queda).
- **Bucket privado `marketing-media`** (50 MB; PNG, WebP, JPEG y MP4): policy
  `marketing_media_admin_select` (el dueño firma y lee solo la carpeta de su
  negocio: la primera carpeta es el `tenant_id`). Sin policies de escritura:
  sube y borra la Edge Function con la clave de servicio. La ruta es
  `negocio/propuesta/pedido.png`. Desde D88 (migración `20261030035000`), el
  dueño sube el video hecho solo a la ruta que reservó la base
  (`marketing_media_admin_insert`; abajo, «El video subido»).
- **`ai_request_media(p_proposal_id, p_kind, p_scene_index)`**
  (authenticated, solo `is_admin()`): por ahora solo `imagen` (desde D88, v2
  con `p_mode`: también reserva la subida del video hecho); la propuesta
  bloquea (dos pedidos a la vez no pasan juntos el cupo) y tiene que estar
  `aprobada` o `enviada`, con un plato con foto y la escena con prompt; hasta
  3 activas (`quota`; lo fallido y lo descartado no cuentan). Bitácora
  `marketing.media_requested`.
- **Lo de la Edge Function** (solo `service_role`): `ai_media_context(p_id)`
  toma un pedido una sola vez (pasa a `generando`) y devuelve el prompt, la
  foto del plato, el tamaño de Configuración → IA y la semana de la
  propuesta; `ai_media_finish(p)` lo cierra `listo` (el archivo tiene que
  llamarse `negocio/propuesta/pedido.(png|webp|jpg|mp4)`; la corrida, de
  Google y del negocio) o `fallido` con su motivo; `ai_media_fail_stale()`
  pasa a `fallido` lo pedido o generando hace más de 15 minutos.
- **Lo del dueño** (authenticated, solo `is_admin()`):
  `ai_media_mark_real(p_id, p_value)` (solo lo `listo`),
  `ai_discard_media(p_id, p_reason)` (lo `listo` o `fallido`; motivo de 3 a
  300) y `ai_confirm_label(p_id)` (la etiqueta «Hecho con IA» de una propuesta
  elegida sin publicar). Bitácora `marketing.media_confirmed`,
  `marketing.media_discarded` y `marketing.label_confirmed`. La interna
  `ai_media_editable(p_id)` devuelve bloqueado el medio que todavía se toca
  (sin descartar, de una propuesta sin publicar).
- **La conservación** (solo `service_role`, la usa `receipt-cleanup` desde
  B8.8): `ai_media_to_remove(p_limit)` (de 1 a 200; lo descartado a los 7 días
  y lo demás a los 90, lo más viejo primero) y `ai_media_mark_removed(p_ids)`.
- **`ai_decide_proposal` v3**: marcar `publicada` con imágenes listas sin
  descartar exige la casilla en cada una y la etiqueta confirmada
  (`invalid_input` con lo que falta), y agrega al final del texto de la
  publicación «Hecho con IA: imágenes generadas a partir de la foto real del
  plato.» una sola vez, dentro de los 2200 caracteres (recorta el texto, no la
  línea). Sin imágenes, como antes.

Pruebas: `verificar-ia-medios.sql` (6 bloques y 18 mutantes atrapados),
`ia-medios.test.ts`, la matriz §4b, `verify:schema` §8f y §8w, y la e2e
`contenido-medios.spec.ts`.

### Nada de lo que escribe la IA se pierde (D85; F-343, F-345; migración `20261030020000`)

El porqué está en `docs/09` D85 y el flujo en `docs/16` §7 y §8. Hasta aquí
el esquema estricto de la IA cobraba el pilar, el CTA, la razón de negocio,
la métrica de éxito y la nota de calidad, y nadie los guardaba; `ai_runs`
tenía el costo de cada llamada, no lo que se mandó ni lo que volvió; y
`ai_media_to_remove` borraba a los 90 días también lo publicado.

- **`marketing_proposals`** gana `pillar` (≤ 120), `cta` (≤ 300),
  `business_reason` (≤ 600), `success_metric` (≤ 300), `platforms` (`text[]`,
  vacío por defecto; CHECK `marketing_proposals_platforms_check`: solo
  `instagram`, `tiktok`, `facebook` y `youtube`, hasta 4) y `post_text` (el
  texto listo para pegar, ≤ 2 200, el tope del caption del guion).
  **`weekly_briefs`** gana `data_quality_note` (≤ 600) y **`proposal_media`**,
  `source_photo_url` (≤ 600: la foto del plato con que se pidió). Las filas
  anteriores quedan con `platforms = '{}'` y los textos en null.
- **`ai_run_io`** (nueva): por corrida de `ai_runs` (`run_id` pk, en
  cascada), `tenant_id`, `payload_json` (lo enviado: el paso, el modelo, el
  esfuerzo, el tope de tokens, la herramienta, el largo del sistema y el
  prompt tal como viajó), `response_json` (lo que volvió: el modelo, los
  intentos con sus tokens y los argumentos de la herramienta, la negativa o
  el motivo del final; cada texto pasado por `maskPersonalData`),
  `created_at` y `expires_at` (180 días; CHECK `expires_at > created_at`).
  Índices por `tenant_id` y `expires_at`. RLS `ai_run_io_admin_select`: solo
  `is_admin()` de su negocio y mientras no vence; `revoke all` de `public`,
  `anon` y `authenticated` y solo `select` para `authenticated`. No guarda
  datos personales: el tablero sale limpio de `buildPayload` (`sanitizeText`)
  y el del resumen pasa además por `personalDataIn`; en lo que vuelve se
  tapan los correos y los números largos; la base rechaza un correo.
- **`ai_save_run_io(p jsonb)`** (`SECURITY DEFINER`, `search_path` fijo;
  revocada de `public`, `anon` y `authenticated`, solo `service_role`: la Edge
  Function `ai-weekly`): valida la forma antes de convertir (un objeto con
  `run_id` uuid, `payload` objeto, `response` objeto o vacío; hasta 1 MB por
  lado → `invalid_input`), exige una corrida del negocio ya anotada (otra, la
  de otro negocio o una `reserva` → `not_found`), rechaza un correo en
  cualquier texto como red de seguridad (`invalid_input`), **borra lo vencido**
  (la conservación vive aquí, no en `jobs_dispatch` ni en
  `run_scheduled_retention`) y no duplica (`on conflict do nothing`).
  Devuelve `{ok, run_id, expires_at}`.
- **Versiones** (las firmas y los permisos, iguales): `ai_proposal_snapshot`
  v2 y `ai_insert_proposal` v2 con las seis columnas (las redes que no son de
  la lista o lo que no es una lista no entran; sin repetidos, en el orden de
  la IA); `ai_save_week` v6 con `data_quality_note` (texto de hasta 600 o
  nada); `ai_proposal_context` v2 con las seis (el guion y la variante saben
  la red); `ai_edit_proposal` v2 con el formato `historia` y `post_text`
  (hasta 2 200; `platforms` no se edita todavía); `ai_media_context` v2 anota
  `source_photo_url` al tomar el pedido (si después cambia la foto del plato,
  queda la que se usó); `ai_media_to_remove` v2 con la regla de la pregunta
  52: lo descartado, a los 7 días del descarte; lo publicado (la propuesta en
  `publicada`) y todo video, a los 365; lo demás, a los 90 (ajusta D46).

Pruebas: `verificar-ia-io.sql` (6 bloques; sin la migración falla en el
primero), `verificar-ia-medios.sql` §6b, la matriz §4b, `ia-io.test.ts`,
`ia-propuesta-red.test.ts`, `contenido-io.test.ts` y la e2e
`contenido-medios.spec.ts`.

### Marketing cuenta lo vendido por la fecha de venta (D86; F-341, F-342; migración `20261030025000`)

Marketing (`mkt_orders`) contaba los pedidos por `created_at` y Finanzas →
Platos (`finance_dish_margin`, desde F-211) por `order_sale_at` (una reserva,
el día de la reserva): para el 1 al 28 de octubre el dueño veía 1 115 platos
y 7 056,65 en Marketing y 1 105 y 7 055,65 en Finanzas. Además
`ai_week_input` sumaba `order_items` entero (cortesías y platos quitados).

- **`mkt_orders_by_sale(p_from, p_to, p_filters)`** (nueva, interna, `sql
  stable`, `search_path` fijo; revocada de `public`, `anon` y
  `authenticated`): el cuerpo de `mkt_orders` con `public.order_sale_at(o)`
  en los dos cortes del rango y en el día y la hora de los filtros.
- **`mkt_sales_by_item` v3** (el ranking de Marketing → Platos y su
  `sample.orders`) y **`ai_week_input` v4** (las ventas del lote de la IA,
  ahora de `order_items_sold`) la usan. `mkt_orders` no cambia: «Días y
  horas», el Explorador, la afinidad, la calidad por plato, los clientes y
  los sectores siguen por la hora en que se hizo el pedido (pregunta 47).

Prueba: `verificar-ia-datos.sql`, bloque D86 (sin la migración falla).

### La limpieza diaria se despierta por todo lo que borra (B8.8 y F-124, migración `20261026050000`)

- **`jobs_dispatch` v9**: para `receipt-cleanup` mira también
  `asset_documents_to_remove`, `authority_files_to_remove` y
  `ai_media_to_remove`. Antes solo despertaba a la Edge Function si había
  comprobantes, facturas vencidas, documentos del personal o comprobantes de
  obligaciones por borrar: los documentos de los activos y los oficios de
  autoridad (que la función sí borra) esperaban para siempre si no había nada
  más (F-124). Lo demás, igual.
- **`automation_catalog` v5**: la descripción de «Archivos vencidos» nombra las
  imágenes con IA (la misma que `messages/es.json`).
- La Edge Function `receipt-cleanup` borra los archivos de `marketing-media`
  con `ai_media_to_remove` y `ai_media_mark_removed` (la fila queda).
- **`jobs_dispatch` v12** (F-367, migración `20261030175000`): antes de
  decidir, encola las capturas de `payment-receipts` que nadie usó en 24
  horas con `receipts_enqueue_orphans` (la misma regla que
  `receipts_pending`; `on conflict (path) do nothing`) y mira también
  `invoice_orphan_files`, los XML y RIDE de facturas de prueba que ya no
  existen. Las dos cosas las borraba la Edge Function, pero el despertador no
  las miraba: si no había nada más que borrar, esas capturas y esos archivos,
  con los datos del comprador, esperaban para siempre, aunque «Archivos
  vencidos» promete borrar «las capturas de pago que nadie usó en 24 horas».
  Sin el despertador en Vault, la tarea deja también por ellas el aviso de
  F-336, y las capturas esperan en la cola con el motivo `sin_usar`. Lo
  demás, igual.

Pruebas: `verificar-ia-medios.sql` §7 (dos mutantes: la versión vieja y la
nueva sin las imágenes) y `ia-medios.test.ts` (la limpieza llama a las
funciones de la conservación). Desde F-367, `verificar-indices-rangos-y-permisos.sql`
§5: sin la clave del despertador y sin nada más por borrar, una captura sin
usar de hace dos días y el archivo de una factura de prueba sin factura dejan
cada uno el aviso de `receipt-cleanup-daily` (la captura, en la cola con
`sin_usar`), y con pg_net y las dos claves la captura despierta a
`receipt-cleanup`; sin la migración fallan los cuatro bloques, y mueren tres
mutantes (sin encolar, sin las facturas de prueba y encolando después de
decidir).

### El precio de la carta, mayor que 0 en la base (B9.1, regla B12; migración `20261027010000`)

- **`menu_item_price_guard`** (disparador BEFORE INSERT o UPDATE de `price` y
  `variants` en `menu_items`): el precio, si lo hay, mayor que 0 («El precio
  del plato tiene que ser mayor que 0.»); las variantes, una lista de objetos
  con su nombre (1 a 30 caracteres) y un precio numérico («Cada variante
  necesita un nombre (hasta 30 caracteres) y un precio.») mayor que 0 («El
  precio de cada variante tiene que ser mayor que 0.»). Mira la forma antes de
  castear. El error es de negocio (P0001, HTTP 400): el panel muestra el
  mensaje tal cual.
- **`menu_items_price_pos`** pasa a `price is null or price > 0` (respaldo del
  disparador), NOT VALID y validada solo si ningún plato tiene precio 0.
- Antes, la base aceptaba un plato a 0 (que `create_order` descartaba con «ya
  no está disponible») y una variante con el precio como texto hacía fallar
  `create_order` para todo pedido con ese plato (F-125).

Pruebas: `verificar-menu.sql` (3 bloques; tres mutantes atrapados, dos por la
restricción de respaldo) y `verify:schema` (el PATCH a 0 del dueño).

### Una devolución sin decidir vence a las 72 horas (B9.1, F-35; migración `20261027020000`)

- **`refund_requests_expire()`** (interna; la corre pg_cron como postgres):
  las solicitudes `pendiente` de más de 72 horas pasan a `vencida` (el estado
  ya existía: lo usa `cash_close`), con `decided_at` y la nota «Venció sin
  decisión en 72 horas…»; toca el pedido para Realtime (como `decide_refund` al
  rechazar) y deja `orders.refund_expired` en la bitácora, sin persona. Hasta
  200 por corrida, con `skip locked`.
- **Tarea `refund-expiry`** cada 15 minutos, «negocio», se pausa (como
  `unpaid-expiry`); **`automation_catalog` v6** con su fila («Devoluciones sin
  decidir», el mismo texto de `messages/es.json`).

Pruebas: `verificar-cancelar.sql` §11 (dos mutantes atrapados: vencer sin
mirar la edad y sin la bitácora), `verificar-automatizaciones.sql` y
`automatizaciones.test.ts` (las tareas fijas).

### El historial de pg_cron no crece sin fin (B9.1, migración `20261027060000`)

- **`purge_cron_history()`** (interna; la corre pg_cron como postgres): borra
  de `cron.job_run_details` las corridas de más de 30 días, salvo la última de
  cada tarea (Configuración → Automatizaciones la muestra; una tarea mensual
  quedaría sin ella). Con `sri-dispatch` cada minuto, el historial sumaba
  ~525 000 filas al año.
- **Tarea `cron-history-weekly`** los domingos a las 09:40 UTC (04:40 en
  Quito), «negocio», se pausa; **`automation_catalog` v7** con su fila
  («Historial de las tareas»).

Pruebas: `verificar-purga-cron.sql` (los `runid` van a mano: postgres no usa la
secuencia de pg_cron en Supabase) y la matriz §4b.

### S15 completa: los ajustes sensibles piden la reautenticación fuerte (B9.1, migración `20261027070000`)

Respuestas del dueño a Q-B9.3 y Q-B8.4 (sí). La regla está en `docs/00` S15.

- **`setting_needs_strong_auth(p_key, p_old, p_new)`** (interna): los plazos de
  conservación (`contact_retention_days`, `billing_retention_years`,
  `driver_retention_days`) siempre que cambian; los topes de la IA (Claude por
  semana y por mes, la traducción, las imágenes y el video) solo al subirlos
  (sin valor guardado, el primero cuenta como subida). Bajar un tope frena el
  gasto y nunca espera. Desde D56 (`20261029180000`) también apagar la
  exigencia del código y desde D79 (`20261029330000`) ponerle una fecha a
  `rate_limits_disabled_until` (apagar los límites de intentos del público;
  volver a null, no).
- **`set_app_setting` v3 `(p_key, p_value, p_reason default null)`**: la firma
  de dos argumentos se borra; PostgREST y el SQL que la llaman con dos siguen
  andando. Valida primero (un valor fuera de rango sigue siendo
  `invalid_input`); con un cambio sensible, sin motivo o sin
  `recent_strong_auth()` responde `reauth_required`, y con los dos guarda y
  deja `config.sensitive_setting_changed` con el antes, el después y el
  motivo (además del `config.setting_changed` de siempre).
- **`save_sri_issuer` v3**: el recargo de servicio y el tope de consumidor
  final se suman al catastro y la licencia (sin fila, los de fábrica: 0 % y
  50 USD); la bitácora lleva su antes y su después.
- **`save_branch` v4**: mover una sucursal a otra entidad legal pide lo mismo
  (`p.reason`); la bitácora lleva la entidad de antes y la nueva.
- El panel: `useStrongSettings` (Configuración → Datos, Envíos e IA) y
  `BranchCard` abren `StrongAuthDialog` cuando la base responde
  `reauth_required`, y repiten con el cliente aislado.

Pruebas: `verificar-reautenticacion-ajustes.sql` (5 bloques; seis mutantes
atrapados), `verificar-automatizaciones.sql` 8d (ahora guarda el emisor con su
tope y su recargo actuales), `verify:schema` (el tope con la sesión débil pide
la reautenticación; la prueba lo fija con service_role) y la e2e
`configuracion-ia.spec.ts` (subir el tope abre el cuadro).

### Un pedido de otro negocio no existe para quien llama (B9.1, F-37; migración `20261027080000`)

`is_admin()` vale para todos los negocios y estas funciones saltan la RLS:
con el id de un pedido de otro negocio, su dueño podía cancelarlo, anularlo,
cobrarlo, facturarlo, corregirlo o despacharlo. Primera tanda (lo que mueve
dinero, stock o estados): **`cancel_order`, `void_order`, `confirm_payment`,
`add_courtesy_item`, `correct_order_item`, `prepare_invoice`,
`dispatch_order`, `get_charge_rule`, `reopen_order`, `close_not_picked_up`,
`attach_order_receipt`, `mark_driver_paid` y `demo_clear_delivery_locations`
(borrada en F-18)** llaman a `order_in_my_tenant` y responden `not_found` antes de cualquier
cambio; **`order_has_invoice`** responde false. Ya lo hacían pedir y decidir
devoluciones (P4b), `add_billing_to_order`, `save_push_subscription` y
`dismiss_uninvoiced_sale`; `revert_payment` ya no toca pedidos. Hoy hay un
solo negocio: importa para la plantilla (`docs/34`). CREATE OR REPLACE
conserva los permisos.

Pruebas: `verificar-pedidos-del-negocio.sql` (un segundo negocio con su
entidad, su sucursal y un pedido: diez llamadas dan `not_found` y el pedido no
cambia; sin la migración la prueba falla en la primera; con un pedido propio,
las llamadas pasan de esa revisión) y la lista de las funciones (13 desde F-18).

**Segunda tanda (migración `20261027090000`):** las RPC que reciben un plato,
una cuenta o una reserva en lugar del pedido. Las de reservas ya filtraban por
`reservations.tenant_id`, salvo **`add_order_items`** (agregar platos a una
cuenta): leía la cuenta y su reserva por id. `create_order` ya frenaba los
platos (la sucursal de otro negocio no existe para él), pero antes de llegar
ahí `add_order_items` reabría la reserva cerrada del otro negocio, y sus
mensajes decían si la cuenta existía y en qué estado. Ahora responde
`not_found` («Esa cuenta no existe.») apenas lee la reserva, antes de
cualquier cambio. `order_receipt_missing` es security invoker (lo filtra la
RLS) y `online_payment_reverse_info` solo sirve devoluciones ya autorizadas
por quien llama. Prueba: el bloque 3 de `verificar-pedidos-del-negocio.sql`
(una reserva cerrada de otro negocio con su cuenta: `not_found` y la reserva
queda igual; con la versión anterior la prueba falla porque la reabre).

### El orden de los bloqueos en las cuentas de una reserva (B9.1, F-69; migración `20261027100000`)

Cobrar (`confirm_payment`), agregar platos (`add_order_items`), registrar y
verificar pagos, mover, juntar y cancelar cuentas bloquean primero la reserva
y después los pedidos. **`cancel_order`, `void_order` y `decide_refund`**
tomaban el pedido y, si era la última cuenta sin cobrar, el cierre automático
(`trg_orders_close_reservation`) tomaba después la reserva: con alguien que ya
la tenía y esperaba ese pedido (agregar platos a la misma cuenta), Postgres
cortaba a uno (deadlock); y con el cobro de otra cuenta a la vez, ninguno veía
cerrada la otra y la reserva quedaba abierta. Ahora las tres bloquean primero
la reserva de la cuenta (si la tiene), con la misma consulta que el cobro.
CREATE OR REPLACE conserva los permisos.

Pruebas: `verificar-reservas.sql` §16 (las cuatro funciones toman la reserva
antes que el pedido; tres mutantes atrapados) y
`scripts/verificar-bloqueo-reservas.mjs`, con dos sesiones a la vez (paso
`candado` de `npm run ci:local` y su paso en la CI): una tiene la reserva y
pide el pedido mientras la otra cancela la última cuenta; con la versión
anterior, `deadlock detected`; con la migración, la cuenta queda cancelada y
la reserva cerrada. Siembra una reserva, dos pedidos y un dueño de prueba y
los borra al final.

### El orden global de los bloqueos del inventario (B9.1, F-16a; migración `20261027110000`)

`create_order`, la reactivación de un pedido y el arranque de la cocina
bloquean los insumos en orden de id. La tarea de vencidos
(`cancel_expired_unpaid`, cada 15 minutos) cancelaba hasta 25 pedidos en una
transacción y devolvía el stock pedido por pedido: con un pedido que devolvía
el insumo B y otro el A, la tarea tomaba B y después A, al revés que un pedido
nuevo con los dos, y Postgres cortaba a uno (si era el del cliente, su pedido
fallaba). Ahora:

- **`cancel_unpaid_batch(p_orders uuid[], p_notes text[])`** (nueva, interna,
  sin EXECUTE para nadie): cancela la tanda que eligió la tarea, cada pedido
  con su nota y el motivo `payment_not_received`; bloquea los pedidos, después
  los insumos de todos en orden de id, y recién entonces devuelve el stock. Lo
  que no puede cancelar queda en `automation_notices` (F-16b). Con las listas
  vacías o de distinto largo no hace nada.
- **`cancel_expired_unpaid` v7**: elige la tanda y la nota de cada pedido como
  antes (los mismos filtros, el mismo orden y los mismos textos) y se la pasa a
  `cancel_unpaid_batch`. Las reservas siguen igual (sus cuentas aplazan el
  stock hasta que empieza la cocina: no devuelven nada).
- **`order_status_guard` v5**: al cancelar un pedido, bloquea sus insumos en
  orden de id antes de devolverlos (antes dependía del orden de las llaves de
  `stock_consumed`).

Pruebas: `verificar-perdidas.sql` §5 (la tanda cancela con su nota y devuelve
el stock; la tarea le pasa la nota de siempre; las dos funciones bloquean los
insumos antes de devolverlos; tres mutantes atrapados) y
`scripts/verificar-bloqueo-stock.mjs`, con dos sesiones a la vez (paso
`candado`): un pedido nuevo tiene el insumo bajo y pide el alto mientras la
tarea cancela dos pedidos que los devolvían al revés. Con la tanda sin el
bloqueo ordenado, `40P01 / deadlock detected` y la tanda cancela uno de dos;
con la migración, los dos quedan cancelados y su stock de vuelta. Siembra dos
insumos y dos pedidos y los borra al final. Las tres pruebas con dos sesiones
comparten `scripts/dos-sesiones.mjs` (solo el Supabase local, un psql por
sesión y los avisos por candados de `pg_locks`).

### Finanzas e Inventario con permisos (B9.1, DR34, primera parte; migración `20261027120000`)

El dueño confirmó la tabla de `docs/25` §6.2 (Q-B9.1): Contabilidad ve
Finanzas y el inventario (sus roles del sistema ya tenían `finance.view` e
`inventory.view`). Las funciones de Finanzas de H35 ya pasaban por
`finance_guard`; las de antes pedían `is_admin()`:

- **`daily_points`, `household_purchase_totals`, `finance_day_detail`,
  `finance_range_breakdown` y `delivery_costs`**: el dueño o quien ve las
  finanzas (`finance_guard`: `finance.view` en todo el negocio). Los demás
  reciben `forbidden` o una lista vacía, como antes.
- **`inventory_valuation` e `inventory_movements_list`**: también quien lleva
  el inventario (`inventory.manage`), no solo quien lo ve.
- **`set_recipe`**: el dueño o quien lleva el inventario.
- **Policies nuevas** (se suman a las `*_admin_all`, que siguen): lectura de
  `expenses` (`finance.view` o `expenses.manage`), `purchases` (Finanzas, las
  del local y las del hogar; el inventario, solo las del local: las del hogar
  son gastos personales del dueño; desde F-150, migración `20261027260000`,
  nadie más que el dueño lee el hogar), `inventory_items` y `recipes`
  (`inventory.view`, `inventory.manage` o `finance.view`); alta y cambio de
  insumos para `inventory.manage` (la cantidad y el costo siguen cambiando
  solo por movimientos, `inventory_quantity_guard`; borrar sigue siendo del
  dueño). `inventory_movements_read` suma `inventory.manage` y `finance.view`.
  Estas cuatro tablas todavía no tienen `tenant_id` (un solo negocio,
  `docs/34`), como sus policies de siempre.

En el panel, Finanzas e Inventario pasan a `staff: true`
(`lib/panel-sections-pure.ts`); sin `inventory.manage` la pantalla del
inventario no muestra «Nuevo insumo», «Objetivos y recetas» ni los botones de
cada insumo. Inicio, Datos personales y Configuración siguen del dueño por la
tabla. Pruebas: `verificar-permisos-finanzas-inventario.sql` (5 bloques: con y
sin el permiso, ver y llevar el inventario, el cliente; seis mutantes
atrapados), `roles-y-permisos.test.ts` y la e2e `roles.spec.ts` (Contabilidad
ve Finanzas y el inventario sin sus botones).

**Segunda parte (migración `20261027130000`): la Carta y los Gastos del
local.** Ningún rol del sistema las administra, pero sus permisos existían
para los roles propios de cada negocio y no abrían nada:

- **La carta (`menu.manage`):** policies para ver todos los platos (también
  los apagados y archivados), crearlos y cambiarlos (`menu_items`), cambiar
  categorías (`menu_categories`), ver los componentes apagados, subir, ver y
  borrar las fotos de `menu-images` (con la misma forma de nombre que la del
  dueño) y leer los insumos. Sus RPC (alérgenos, componentes y modelos 3D) ya
  lo aceptaban desde G03. Las policies van aparte de las públicas porque
  `has_tenant_permission` no se otorga a `anon`. Borrar un plato y su
  impuesto (`save_menu_item_tax`, de Facturación, con reautenticación fuerte)
  siguen del dueño.
- **Los gastos del local (`expenses.manage`):** `end_expense`, `void_expense`,
  `register_purchase` y `void_purchase` (las compras, también
  `inventory.manage`); el alta directa de un gasto, por policy; `daily_points`
  (Gastos suma con esto las compras del mes); y la lectura de los insumos. **El
  hogar sigue siendo del dueño:** sus gastos y compras no existen para los
  demás (las RPC responden `not_found` o `forbidden` y las policies de lectura
  y alta piden `scope = 'restaurante'`); Finanzas lo sigue viendo entero con
  `finance.view`, como `finance_household`.
- En el panel, la Carta y Gastos pasan a `staff: true`; la pestaña Hogar solo
  se muestra al dueño (`expenseTabsFor`) y su página responde «sin permiso» a
  los demás.

Marketing sigue del dueño: gasta la IA y analiza a los clientes, y la tabla no
lo da a nadie. Pruebas: `verificar-permisos-carta-gastos.sql` (4 bloques;
ocho mutantes atrapados) y `roles-y-permisos.test.ts`.

### Las lecturas del dueño miran el negocio de la fila (B9.3, F-127; migración `20261027140000`)

La auditoría final, parte 1 (`docs/historial/auditoria-final-1-rls.md`), encontró 25 policies de
lectura en tablas con `tenant_id` que abrían por `is_admin()` (o por la fila propia) sin mirar el
negocio. Se rehicieron con su mismo texto (el que deparsa Postgres) dentro de
`tenant_id = current_tenant_id() and (…)`, como las de los presupuestos o los movimientos de
inventario. Hoy no cambia lo que se ve (un solo negocio, y `current_tenant_id()` es el más viejo);
queda listo para H37/H38. Las 37 tablas sin `tenant_id` (F-128) son el trabajo de H37/H38
(`docs/34`). Prueba: `verificar-policies-del-negocio.sql` (la consulta de la auditoría da cero
filas; con un segundo negocio, el dueño del primero no ve sus avisos ni sus interruptores).

### La conservación limpia las notas escritas a mano y bloquea el stock en orden (B9.3, F-126 y F-16a; migración `20261027150000`)

`run_scheduled_retention` v10. **F-126:** con el contacto del pedido vencido, vacía las notas de
los eventos que escribió una persona (con actor: el motivo de «Otro motivo», el de una
devolución), que pueden llevar el nombre del cliente; las del sistema quedan. **F-16a:** el paso 0
cancela en una transacción los pedidos abandonados en la cocina y cada uno devuelve su stock;
ahora bloquea primero los pedidos y después los insumos de todos en orden de id, como
`cancel_unpaid_batch` (la regla de `docs/03`). Prueba: el bloque 6 de
`verificar-pedidos-vencidos.sql` (sin la migración, falla en las notas).

### Lo que se registra cobrado y lo que se anula con una captura por verificar (B9.3, F-129, F-134 y F-135; migración `20261027160000`)

Auditoría final, parte 2 (dinero). `create_order` v22: al registrar, el personal y el dueño dejan
el pedido pendiente o pagado (`reembolsada` no entra: sale solo de `decide_refund`), y el pagado
pide efectivo, tarjeta o transferencia (F-129); con el mapa encendido y tramos de tarifa, el
público manda su ubicación a domicilio (F-135). `void_order`: una transferencia sin cobrar con su
captura se anula solo con «Se fue sin pagar» (`unpaid_left`); si no, `receipt_unverified`
(F-134, como F-40 en `cancel_order`). Prueba: `verificar-auditoria-dinero.sql` §1–§3 (sin la
migración, §1 falla: la caja creaba pedidos «reembolsada»).

### La forma de pago de un cobrado y lo que deja abierto un turno (B9.3, F-130 y F-138; migración `20261027170000`)

`orders_action_guard` v8: la forma de pago de un pedido cobrado no cambia por la API (F-130:
cobrado en efectivo, pasado a «tarjeta» y devuelto, el turno dejaba de esperar ese dinero sin
que saliera del cajón); se revierte el cobro en dos pasos y se cobra de nuevo. `cash_open_tabs` v2:
las cuentas de una reserva y las reservas para otro momento no cuentan como «sin cobrar» del turno
(F-138: la caja no podía cerrar; desde D93 ningún pedido sin cobrar impide cerrar: pasa al turno
siguiente, ver «La mesa sin cobrar pasa al turno siguiente»). Prueba:
`verificar-auditoria-dinero.sql` §4 y §5.

### El anticipo que falta de una reserva (B9.3, F-132; migración `20261027180000`)

`reservation_advance_expected` v2 usa la base de `reservation_apply_advance`: las líneas pedidas al
reservar de las cuentas sin cobrar ni cancelar (todo o la mitad), menos lo que el anticipo ya pagó
de ellas. Antes sumaba toda cuenta sin cancelar: con una cobrada en el local, la captura del
anticipo pedía de más y quedaba dinero verificado sin plato. En una reserva recién hecha da lo
mismo que `create_reservation`. Prueba: `verificar-auditoria-dinero.sql` §6 (100, 40 y 0; antes
100, 100 y 50).

### El pago en línea de un intento reemplazado (B9.3, F-131; migración `20261027190000`)

`online_payment_confirm` v2 (PayPhone, listo y apagado): un intento «reemplazado» que llega
aprobado ya cobró la tarjeta. Si el pedido sigue sin cobrar, vale ese intento y los otros abiertos
quedan reemplazados; si no, `needs_reverse` (la Edge Function lo anula). Antes se ignoraba
(`repeated`): tarjeta cobrada y pedido sin cobrar. Bloquea el pedido antes que el pago, como
`online_payment_prepare`. Prueba: `verificar-auditoria-dinero.sql` §7.

### Sin TRUNCATE para la API (B9.3, F-121; migración `20261027200000`)

Supabase otorga a `anon` y `authenticated` todos los privilegios de cada tabla nueva de `public`
(los privilegios por defecto de postgres), y las migraciones solo quitaban la escritura. Quedaban
TRUNCATE (que se salta RLS), REFERENCES, TRIGGER y MAINTAIN en 137 tablas y vistas para
`authenticated` y en 15 para `anon`. La migración los revoca de todas las tablas, vistas, vistas
materializadas y tablas foráneas de `public` (menos las de una extensión) y de los privilegios por
defecto, así las tablas que cree postgres desde ahora ya no los dan. No cambia lo que la API usa
(SELECT y la escritura que cada tabla tenía). `scripts/verificar-privilegios.mjs` falla si vuelve
uno (regla S12 de `docs/00`).

### Finanzas → Hogar, solo del dueño (B10.1, F-149; migración `20261027210000`)

DR34 dejó el hogar (sus gastos y compras) solo para el dueño, pero `finance_household` seguía con
`finance_guard()`: quien tenía `finance.view` (Contabilidad) leía el gasto del hogar de cada mes.
Ahora exige `is_admin()` («El hogar es solo del dueño.»), con los mismos permisos de antes
(authenticated). La pantalla devuelve «sin permiso» a los demás y su pestaña no se les muestra
(`financeTabsFor`, como `expenseTabsFor` en Gastos). Las otras funciones de Finanzas ya filtraban
`scope = 'restaurante'`. Prueba: `verificar-finanzas.sql` bloque 6 (Contabilidad lee el estado de
resultados y no el hogar; con la versión anterior falla) y `roles-y-permisos.test.ts`.

### El hogar tampoco se lee desde Finanzas (B9.3, F-150; migración `20261027260000`)

F-149 cerró `finance_household`, pero la auditoría del panel (parte 6) encontró tres puertas más
para `finance.view`: `expenses_read_by_permission` y `purchases_read_by_permission` le dejaban leer
los gastos y las compras del hogar («Finanzas lo ve entero», `20261027130000`), y
`household_purchase_totals` (con `finance_guard`) le daba las compras del hogar por día, que el
Resumen de Finanzas mostraba en «Hogar» y en el desglose. Ahora las dos policies dan a quien ve las
finanzas, administra los gastos o ve el inventario solo `scope = 'restaurante'`, y
`household_purchase_totals` exige `is_admin()` (a los demás les devuelve una lista vacía). El dueño
sigue leyendo todo por `expenses_admin_all` y `purchases_admin_all`. En el Resumen, el bloque «Hogar»
y la línea del hogar del desglose se muestran solo al dueño. Prueba:
`verificar-permisos-finanzas-inventario.sql` §1 (con las policies anteriores falla: «ok ok ok ok ok»)
y §6 (el dueño sí lee el hogar).

### La bitácora, cada uno la de su área (B9.3, F-152; migración `20261027270000`)

`docs/25` §6.2 dice que RRHH y Contabilidad ven «la de su área», pero `audit_log_list` daba todas las
filas a quien tuviera `audit.view`. Ahora cada fila tiene un área según su acción
(`audit_action_area(text)`, interna e inmutable: lo que va antes del primer punto, que en las fotos
de lo borrado es la tabla) y `audit_areas_for_me()` (interna) dice qué áreas abren los permisos de
quien llama en todo el negocio:

| Área | Acciones | La abren |
| --- | --- | --- |
| `hr` | `hr.*`, `employee_leaves`, `employee_termination_lines`, `work_shifts` | `hr.manage`, `hr.sensitive` |
| `payroll` | `payroll.*`, `payroll_adjustments`, `payroll_runs`, `profit_sharing_runs` | `hr.manage`, `payroll.review`, `payroll.approve` |
| `staff` | `staff.*`, `profile.*`, `roles` | `staff.manage` |
| `accounting` | `accounting.*`, `journal_entries`, `journal_source_accounts` | `accounting.*` |
| `assets` | `assets.*` | `assets.*` |
| `finance` | `expenses`, `purchases` (sin las del hogar) y, desde D60, `expense` (las filas viejas del rubro) | `finance.view`, `expenses.manage` |
| `cash` | `cash.*` | `finance.view`, `cash.operate` |
| `invoices` | `sri.*`, `electronic_invoices`, `tax_rate_periods` | `invoices.view`, `invoices.send`, `accounting.view` |
| `orders` | `orders.*`, `reservation.*` | los permisos del área `orders` |
| `inventory` | `inventory_items` | `inventory.view`, `inventory.manage` |
| `menu` | `menu.*`, `menu_items`, `menu_categories`, `menu_item_models` | `menu.manage` |
| `marketing` | `marketing.*`, `mkt_saved_queries`, `competitors` | `marketing.view` |
| `customers` | `customers.*`, `account.*` | `customers.view` |

Lo demás (configuración, integraciones, sucursales y cajas, parámetros legales, datos, autoridades y
cualquier acción nueva) queda solo para el dueño: una acción sin área nace cerrada. Los gastos y las
compras del hogar (`scope` «hogar» en el detalle o en la foto y, desde D60, también el gasto o la
compra del destino) también (DR34, F-150). `hr.view` no
abre la bitácora de RRHH: es la vista del equipo por sucursal (D31) y la bitácora no se parte por
sucursal. Cada uno ve además lo que hizo él mismo; el detalle de RRHH y nómina se sigue ocultando como
en G09. Prueba: `verificar-bitacora-por-area.sql` (el dueño, RRHH, Contabilidad, un rol propio con
solo `audit.view` y alguien sin el permiso; con la versión anterior falla en RRHH).

### RRHH administra las cuentas operativas (B9.3, F-153; migración `20261027280000`)

La tabla del dueño (`docs/25` §6.2) dice que RRHH crea y da de baja las cuentas, restablece las
contraseñas de empleados y encargados de caja y da el permiso temporal de caja, pero la regla de D31
(«nadie da más de lo que tiene») se lo impedía. Internas nuevas: `operational_permission_keys()`
(`orders.view`, `orders.create`, `orders.update_status`, `payments.confirm`, `cash.operate`) y
`staff_roles_all_operational(uuid)` (la persona tiene al menos un rol vigente o futuro y todos son
operativos). Cambian:

- `staff_account_authorize('create')` y `assign_staff_role`: si todos los permisos del rol son
  operativos, basta `staff.manage` en ese alcance; si no, la regla de antes
  (`holds_permissions_in_scope` con los permisos del rol).
- `staff_can_reset`: además de lo de antes, quien tiene `staff.manage` restablece la contraseña de
  quien solo tiene roles operativos, si cubre sus sucursales (`covers_staff_member` sin permisos).
- `grant_temporary_permission`: pide `cash.grant_temporary` en la sucursal y ya no tener el permiso
  que se da (la lista de permisos temporales ya era solo operativa); nadie se lo da a sí mismo.

Prueba: `verificar-rrhh-cuentas-operativas.sql` (RRHH, Contabilidad y `staff.manage` de una sucursal;
antes de la migración falla en RRHH) y `verificar-rrhh.sql` g13sec-8, que ahora pide que un rol
operativo se dé en la propia sucursal y no en otra, y que uno con `payments.refund` siga prohibido.

### Supervisar la caja es otro permiso (B9.3, F-154; migración `20261027290000`)

`cash.grant_temporary` («dar permisos temporales de caja», del rol RRHH) también autorizaba las salidas
grandes, cerraba el turno de otra persona y veía los turnos abiertos y lo pendiente: RRHH controlaba
dinero que no es de su área. Permiso nuevo `cash.supervise` («supervisar la caja», área `cash`):
`decide_cash_movement`, `close_cash_session`, la lista de lo pendiente de `my_cash_context` y los
turnos abiertos de `cash_sessions_overview` lo piden en esa sucursal. `cash.grant_temporary` queda
para `grant_temporary_permission`, `revoke_temporary_permission` y `temporary_grants_overview`. Ningún
rol del sistema lo trae (el dueño lo tiene); los roles propios que tenían `cash.grant_temporary` lo
reciben en la migración, para no cambiarles nada. Prueba: `verificar-caja-supervision.sql` (antes de
la migración falla: RRHH autorizaba y cerraba).

### «Eliminar mi cuenta» es solo de los clientes (B9.3, F-155; migración `20261027300000`)

`delete_my_account` frenaba al dueño con `is_admin()`, que da false sin el segundo factor (`aal1`)
cuando el dueño lo exige: con solo su contraseña, alguien borraba la cuenta del dueño. Y cualquiera
del personal borraba la suya por la API, con su rastro en la nómina, la caja y la bitácora (el panel
no lo ofrece: `/mis-pedidos` lo manda a `/admin`). Ahora mira el rol del perfil: la del dueño no se
borra desde aquí y las del personal las da de baja el dueño o RRHH en Gerencia → Personal (los
registros laborales se conservan). Lo de los clientes no cambia. Las pruebas que crean cuentas del
personal las borran con la API de administración de Auth (`deleteTestAccount` en `verify:schema` y en
`tests/e2e/helpers.ts`). Prueba: `verificar-borrar-mi-cuenta.sql` (antes de la migración falla: el
dueño sin el segundo factor borraba su cuenta).

### Contabilidad ve de la ficha solo los datos de nómina (B9.3, F-156; migración `20261027310000`)

La tabla del dueño (`docs/25` §6.2) dice «Ficha del empleado: Contabilidad, solo datos de nómina»,
pero el rol traía `hr.view` y las policies se abrían con `payroll.*`: leía la dirección, el teléfono,
el correo, el estado civil, el origen y la fecha de nacimiento de cada empleado, la discapacidad de
sus cargas, la nota de cada permiso y la cédula y el teléfono de todo el personal. Cambia:

- el rol Contabilidad del sistema deja `hr.view` (`payroll.approve` le abre Personal, Nómina, Anual y
  Declaraciones);
- `employees_overview` v2: fecha de nacimiento, origen, estado civil, género, dirección, correo y
  teléfono solo para `hr.manage` o `hr.view` de esa sucursal; la nómina ve la identidad, el cargo, las
  fechas, la edad, las cargas contadas y el sueldo;
- policies: `employees_read` (la propia persona o `hr.view` de la sucursal), `employee_dependents_read`
  (la propia o `hr.manage`) y `employee_leaves_read` (la propia, `hr.view` de la sucursal o
  `hr.manage`) ya no se abren con `payroll.*`; la app las lee por funciones definer;
- `staff_members_select`: quien solo restablece contraseñas ve a quienes atiende (`staff_can_reset`,
  que ahora ejecuta `authenticated` porque la llama la policy) y a sí mismo.

Prueba: `verificar-ficha-solo-nomina.sql` (antes de la migración falla: Contabilidad veía la
dirección) y `verify:schema` §8 (contabilidad ve el sueldo, no la fecha de nacimiento ni la dirección).

### Lo propio no se decide con datos que la persona cambia (B9.3, F-157; migración `20261027320000`)

La regla «nadie toca su propia ficha, sus ajustes, su salida ni su sueldo» (D35) reconocía la ficha
propia por `my_known_cedulas`: la cédula del perfil, que la persona cambia en «Mi cuenta», y la de su
cuenta del personal, que `save_staff_member` dejaba cambiar a quien tiene `staff.manage` también en la
suya. Con otra cédula, su ficha dejaba de ser «suya». Ahora `my_known_cedulas` v2 toma la cédula de
la cuenta del personal y la de las fichas vinculadas a la cuenta (`employees.user_id`, que pone
RRHH), no la del perfil; sin ninguna, todo cuenta como propio (como antes) y `own_employee_refusal`
v2 dice cómo vincular la ficha. `save_staff_member` v2: nadie cambia su propia cuenta del personal, y
la de otra persona pide cubrirla (`covers_staff_member`) o, si no se activó, `staff.manage` en el
alcance asignado. Prueba: `verificar-ficha-propia.sql` (antes de la migración falla: con otra cédula
en el perfil su ficha dejaba de ser propia) y `verificar-rrhh.sql` g13sec-2 y D35 con el aviso nuevo.

### Un permiso de una sucursal no abre las otras (B9.3, F-158; migración `20261027330000`)

Varias lecturas preguntaban `has_permission(clave)` sin sucursal («¿lo tiene en alguna?») y luego
daban las filas de todas: con `finance.view` o `staff.manage` en una sola sucursal se veían los turnos
de caja, las alertas y anulaciones, las asignaciones de roles y las cuentas del personal de las demás.
Latente (hoy hay una sucursal). Ahora: `cash_sessions_select` (el turno propio o `finance.view` en su
sucursal); `cash_alerts_select` (`finance.view` en todo el negocio: la alerta es de una persona);
`cash_sessions_overview` v3 (cada turno y sus cifras con `finance.view` en su sucursal, o abierto con
`cash.supervise` ahí); `cash_voids_report` v2 (cada anulación por su sucursal; las personas y las
alertas, con `finance.view` en todo el negocio); `staff_access_overview` v2 (las asignaciones del
alcance que se cubre); `staff_members_select` (con `staff.manage`, las cuentas que se cubren:
`staff_member_in_scope`, nueva, que la policy llama con los permisos de quien consulta). La bitácora
ya pide los permisos de cada área en todo el negocio (F-152). Prueba: `verificar-sucursal-por-fila.sql`
(antes de la migración falla: un rol de la matriz veía todo de la otra sucursal).

### Un permiso temporal programado y revocado no llega a valer (B9.3, F-159; migración `20261027340000`)

`revoke_temporary_permission` ponía `ends_at = greatest(starts_at + 1 s, now())`: a uno que todavía
no empezaba le quedaba un segundo de vigencia al llegar su inicio. Ahora, si no empezó, se borra y su
ventana queda en la bitácora (`staff.temporary_revoked` con `before_start`); si ya empezó, termina
ahora, como antes. Prueba: `verificar-rrhh-cuentas-operativas.sql` §4 (antes de la migración falla:
el programado seguía).

### La nómina: la tabla oficial del IR 2026 y la jornada parcial (revisión a detalle, F-199 y F-206; migración `20261027610000`)

- **F-199:** la tabla del IR 2026 sembrada en g07 (indexada desde 2025, provisional) difería en 5 valores
  de la oficial (Resolución NAC-DGERCGC25-00000043, 2.º Supl. RO 194 del 30-dic-2025). La versión oficial,
  con su fuente y su texto, reemplaza a la provisional del mismo día como lo hace `platform_param_decide`:
  la vieja queda `superseded`, las nóminas cerradas guardan su copia y cada negocio recibe el aviso
  (`legal_param_notices`) de recalcular las abiertas.
- **F-206:** parámetro nuevo `part_time_max_weekly_hours` (36, Acuerdo MDT-2018-0135; provisional hasta el
  contador): `save_employee` rechaza una jornada entre ese tope y la completa (40). El aviso de
  `termination_compute` ya no dice «13 meses de los últimos 12».

Prueba: `verificar-nomina-revision.sql` (2 bloques; sin la migración fallan); `verificar-rrhh.sql` limpia,
dentro de cada bloque, los avisos de cambios legales que ya trae la base.

### Finanzas: el punto de equilibrio, la proyección y el día de una reserva (revisión a detalle, F-209 a F-213; migración `20261027600000`)

La revisión a detalle que pidió el dueño (`docs/dueno/informes/revision-2026-10-25/`) encontró, en
Finanzas, fallas que no necesitaban su decisión:

- **F-209 y F-213:** `finance_budget_report` v4: los costos del mes del punto de equilibrio suman las
  pérdidas (`losses`: mermas, cortesías y ajustes) y los platos necesarios van al precio sin IVA
  (`avg_unit_price_net` = precio promedio × ventas netas / ventas; `avg_unit_price` sigue con IVA).
- **F-210:** `finance_projection` v3 no suma `service_charge`.
- **F-211:** `daily_points` v7, `finance_range_breakdown` v3, `finance_day_detail` v3 y la parte de
  Finanzas de `acct_reconciliation` v4 cuentan la venta por `order_sale_at` (la reserva, el día de la
  reserva), como `finance_pnl` y `finance_projection`; el detalle del día y la conciliación, sin el
  servicio.
- **F-208** es de TypeScript: la meta del Resumen toma las compras del mes de `daily_points`
  (`DayPoint.purchases`) en vez de deducirlas.

Prueba: `verificar-finanzas.sql` §4 (con la merma) y §8 a §10 (sin la migración fallan: 46 platos en vez
de 53, la proyección con el servicio y la reserva el día que se hizo); `finanzas-resumen.test.ts`
(F-208) y `finanzas-lib.test.ts`.

### La cuenta sin perfil y su reparación (F-238, ARQ-15 de `docs/11`; migración `20261028016000`)

`handle_new_user` atrapa cualquier error para que el registro nunca falle (`docs/06`), así que una cuenta
podía nacer sin su fila en `profiles`. Fallaba cerrado (sin perfil no hay rol ni panel), pero «Mi
cuenta» no aparecía, un alta del personal respondía bien sin pasar la cuenta a `personal` y la
reparación que `docs/06` llamaba «reparable» no existía.

- **`handle_new_user` v5:** el perfil se crea con `on conflict (id) do nothing` y se va
  `when unique_violation then null`: solo «el perfil ya existe» pasa en silencio; cualquier otro error
  (también un correo repetido en `profiles_email_key`) deja su WARNING. El registro sigue sin fallar.
  Suma su `comment on function`.
- **`staff_account_complete` v2:** justo después del UPDATE del perfil, si no encontró la fila lanza
  `La cuenta … no tiene perfil`. La llamada se deshace entera (la ficha sigue `pending`, sin
  `user_id`) y la Edge Function `staff-accounts`, que ya lo hacía ante cualquier error, intenta borrar
  la cuenta de Auth y cierra con `abort` («No quedó ninguna cuenta»). La Edge Function no cambia y
  todavía no revisa el resultado de ese borrado: si Auth falla justo ahí, la cuenta queda creada sin
  perfil ni ficha y hay que borrarla a mano en Supabase → Authentication. Desde F-332 (lote 2b, sin
  migración) también revisa el cierre al **restablecer** la contraseña: si `staff_account_complete`
  no lo cierra (sin `must_change_password` ni `staff.password_reset`), responde `server_error` y no
  entrega la temporal, que solo vivió en la memoria de la función (nadie la conoce); quien la pidió la
  restablece otra vez. Las tres acciones que llaman a `staff_account_complete` revisan su resultado.
- **`ensure_my_profile()`** (nueva; solo `authenticated`): crea el perfil de la propia cuenta como
  `cliente`, con el correo de `auth.users` y sin consentimiento (la persona lo da en «Mi cuenta» o al
  pedir, con su hora), bajo el mismo permiso temporal del guardián que usa `handle_new_user`; si ya
  existe no cambia nada. Responde `{ok:true, created}`, `forbidden` sin sesión, `not_found` si la
  cuenta ya no existe e `internal_error` (con WARNING) ante cualquier otro error. `/mis-pedidos`
  (`loadMyProfile`) la llama una vez cuando la lectura del perfil no falla pero no trae fila, y vuelve
  a leer con su propio `signal`: Next memoriza los GET iguales de un mismo render y, sin él, la
  relectura recibía la copia de la primera respuesta, vacía.
- **No todo se repara:** un correo que ya está en otro perfil (`profiles_email_key`; por ejemplo, el
  viejo de una cuenta que lo cambió en Auth, porque nada copia ese cambio al perfil) o de más de 254
  caracteres (`profiles_email_len`) choca igual en `ensure_my_profile`. Responde `internal_error`, deja
  su WARNING y `/mis-pedidos` su `logError` «mis-pedidos.perfil»; la cuenta sigue sin perfil (falla
  cerrado) hasta que alguien lo revise a mano. Repararlo sin el correo pide una decisión registrada.
- **Nadie crea perfiles por la API:** la policy `profiles_insert_own` (`20261007100300`) dejaba a una
  cuenta sin perfil crearse uno por REST, y `guard_profile` en el INSERT mira el rol y la cédula, no el
  correo. El perfil podía nacer con un correo ajeno libre (Gerencia → Roles y el alta del personal
  confían en `profiles.email`) y el 409 de `profiles_email_key` decía si un correo ya tenía cuenta. Se
  borra la policy y se revoca INSERT a `anon` y `authenticated`, como con los pedidos en la revisión de
  P2: un INSERT por la API responde 403 (42501) antes de mirar el correo. Leer y editar el propio
  perfil no cambia.
- Firmas y permisos de `handle_new_user` y `staff_account_complete` no cambian.

Prueba: `verificar-registro-con-perfil.sql` (sin la migración falla: la función no existe, el alta
sin perfil respondía ok, `handle_new_user` callaba `unique_violation` y el INSERT directo creaba el
perfil o respondía `23505`); su §6 fija que el correo repetido no se repara solo. `verify:schema` §8
prueba el 403 de un INSERT por REST (sin la migración, 409) y `perfil-reparado.test.ts`, que la
relectura de `loadMyProfile` trae el perfil en la misma carga. La matriz §4b, `funciones-publicas.json`
y `lib/database.types.ts` suman `ensure_my_profile`.

### La semilla R37 sale de la base (F-18; migración `20261028017000`)

La semilla de demostración R37 (`demo:sembrar`) creaba pedidos con una marca en `client_ref`
(`de300000-d3a0-4000-8000-…`) que manda el navegador, y el dueño les fijaba después estado, cobro y
fecha por PATCH. Para eso la base le daba tres excepciones atadas a esa marca. La decisión de F-18
(`docs/41`): «quitar de la base la exención de la semilla R37 y retirar su sembrador; B5
(`demo:operacion`) la reemplaza»; B5 escribe como `postgres` y sin disparadores, así que no usa
ninguna. La migración copia las versiones vigentes y quita solo las líneas de la excepción:

- **`orders_action_guard` v10** (la de `20261027620000` sin el bloque R37): al dueño, en un pedido
  sin factura con la marca y un `created_at` nuevo en el mismo PATCH, ya no le salta nueve reglas
  (cobrar sin «Cobrar», revertir sin los dos pasos, reactivar un pedido anulado, devuelto, juntado
  con otra cuenta o cancelado hace más de 30 minutos, cancelar sin motivo, escribir la cancelación a
  mano, volver la cocina atrás, marcar «No retirado» y cambiar la forma de pago de un cobrado).
- **`orders_auto_invoice` v5** (la de `20261027360000` sin `c_demo_min`/`c_demo_max` ni el salto):
  el pedido con la marca que el dueño crea ya cobrado o cobra con la fecha nueva se factura (o, en
  producción con Facturación apagada, queda en «Ventas sin comprobante» con `module_disabled`).
- **`create_order` v26** (la de F-85, `20261028010000`, sin `and not (v_is_owner and
  public.is_demo_order(v_client_ref))`): el dueño también recibe `billing_required` por encima del
  tope de consumidor final. El comentario de la función ya no dice que la semilla queda fuera.
- **Se borran** `is_demo_order(uuid)` y las ayudas de las ubicaciones de la semilla,
  `demo_set_delivery_locations(jsonb)` y `demo_clear_delivery_locations(uuid[])` (las llamaba
  `scripts/demo-ubicaciones.mjs`); salen de `funciones-publicas.json`, de `lib/database.types.ts` y
  de la matriz §4b.
- Antes de cambiar nada exige `receipt_claim(text)` y `receipt_in_use(text)` (la `create_order` que
  copia las llama). Firmas y permisos no cambian; ningún dato cambia: un pedido que ya tenga la marca
  sigue las reglas de cualquiera.

Pruebas: `verificar-semilla-r37-fuera.sql` (un invitado crea pedidos con la marca y cada PATCH del
dueño con la fecha nueva cae por su regla, con su mensaje; con «Cobrar», el pedido web se factura en
la caja «Web»; el del dueño creado ya cobrado se factura, o pide los datos sobre el tope; en el
ambiente 2 con Facturación apagada queda sin comprobante; ningún objeto del catálogo nombra la marca
ni esas funciones), `verificar-reautenticacion-pedidos.sql` §2 y §4, `verificar-sri.sql` §8,
`verify:schema` (3.1, 3.3 y que las tres funciones ya no existen) y las unitarias
`f18-semilla-fuera.test.ts` (cada cuerpo nuevo es el anterior sin esas líneas) y `cobro.test.ts`.

### La captura vale lo mismo al crear que al subirla después (B9.1, F-85; migración `20261028010000`)

`create_order` y `create_reservation` solo miraban la forma de la URL de la captura (`is_receipt_url`,
desde 1.7): una URL inventada o un archivo ya usado entraban al crear y se saltaban el bloqueo de la
cocina. Decisión de F-85: la regla de `attach_order_receipt` (B6.1) vale también al crear.

- **`receipt_claim(url)`** (interna, sin EXECUTE para la API; corre con los permisos de quien la
  llama): el archivo existe en `payment-receipts` y es de la última hora; si no, devuelve
  `{ok:false, error:'receipt_not_found', message}`. Si sí, toma el candado del archivo hasta el final de
  la transacción (`pg_advisory_xact_lock`, la misma llave que ya usaba `attach_order_receipt`) y
  devuelve null.
- **`receipt_in_use(url)`** (interna): la captura ya está en un pedido (`orders.payment_receipt_url`) o
  en un pago de reserva (`reservation_payments.receipt_url`).
- **`attach_order_receipt` v3:** la misma regla, ahora desde las dos de arriba; responde lo mismo y en
  el mismo orden.
- **`create_order`** (sección 3c, después de las demás validaciones y antes de reservar stock) y
  **`create_reservation` v3** (antes de escribir nada): con captura, de quien sea, `receipt_claim` y
  `receipt_in_use` (`in_use`, con los mensajes de `attach_order_receipt`). Un reintento con la misma
  `client_ref` (DR42) que esperó el candado devuelve lo que ya existe: el pedido, por el manejador de
  la carrera (`unique_violation`), y la reserva, con su resumen.
- Firmas, permisos y el resto de las tres funciones no cambian; los comentarios de `create_order` y
  `create_reservation` suman F-85 (el de `attach_order_receipt` sigue igual: desde B6.1 ya dice la regla
  del archivo).

Prueba: `verificar-comprobante-despues.sql` §9 (sin la migración falla); `verificar-reservas.sql` y
`verificar-domicilio-cercano.sql` crean su captura en `storage.objects`; `verify:schema` sube de verdad
cada captura de `transfer()` (las borra al terminar) y §5e prueba crear con una URL sin archivo y con
una captura ya ligada; la matriz §4b, `funciones-publicas.json` y `lib/database.types.ts` suman las
dos internas (el paso «tipos» de `ci:local` compara los tipos con los que genera la base y, sin base,
`tipos-de-la-base.test.ts` comprueba que nombran las mismas funciones que la lista blanca); la e2e
`reservas-panel.spec.ts` sube la captura de su reserva. La carrera de dos llamadas a la vez necesita
dos sesiones y no tiene prueba propia.

### Los datos de la factura por la cédula, al cobrar (pedido del dueño del 28-oct; migración `20261028019000`; v2 `20261029240000`, D64)

Pedido del dueño del 28-oct («pongo su cédula y debería de autocompletarse los demás campos
automáticamente»): en el cuadro «Cobrar», con «Factura con datos», una cédula (10 dígitos) o un RUC
(13) completos y válidos traen el nombre, el correo y la dirección de la última factura de ese
comprador en el negocio. El panel llena solo lo que la caja no escribió en ese cuadro (un campo vacío
o el nombre que trae el pedido) y avisa que se revisen (`docs/03`, «Cobrar y revertir»).

- **`billing_buyer_lookup(p_id)`** (`authenticated`; `SECURITY DEFINER`, `search_path = public`):
  devuelve `{ok:true, found:false}` o `{ok:true, found:true, name, email, address}` (el correo y la
  dirección pueden venir en null). En orden:
  - **Quién:** el permiso que cobra, como `confirm_payment`: el dueño o `payments.confirm` en alguna
    sucursal. Un cliente con sesión recibe `forbidden`; `anon` no tiene EXECUTE.
  - **Validar antes de usar:** solo dígitos, 10 o 13, y `is_valid_billing_id` (la cédula por
    algoritmo, el RUC por formato, nunca las de consumidor final); si no, `invalid_billing_id`. Solo
    la identificación exacta: sin prefijos ni búsquedas parciales, así que no sirve para listar
    compradores.
  - **Tope:** `rate_limit_hit('billing_lookup_staff', auth.uid(), 60, 600)`, 60 consultas por persona
    en 10 minutos (la clave se guarda como HMAC, F-184); pasado el tope, `rate_limited`. Va después de
    validar: recorrer cédulas exige que sean válidas, y una mal escrita no gasta el cupo de la caja.
  - **De dónde:** la fila más reciente (`created_at`) de `orders` del negocio de quien llama (el
    criterio de `add_billing_to_order`: la sucursal del pedido es del negocio) con
    `billing_type = 'factura'`, ese `billing_id`, `billing_name` no nulo y **cobrada**
    (`payment_status = 'pagada'`). Un pedido web sin pagar lo puede mandar cualquiera con la cédula
    de otra persona y un correo ajeno: no llega a la caja como sugerencia.
  - **Mientras la facturación se conserva** (v2, D64: respuesta del dueño del 30-oct; migración
    `20261029240000`): las ventas de los últimos `billing_retention_years` años (7 por omisión),
    aunque la conservación ya les haya retirado el contacto (`anonymized_at`): el paso c deja el
    nombre, el correo y la dirección de una factura, que no son contacto, y el paso d los borra a
    los años de facturación; la consulta no reusa la de más de ese plazo aunque el paso d todavía
    no haya corrido. La v1 descartaba todo lo anonimizado, así que dejaba de reusar la factura a los
    90 días del contacto. Busca en todas las sucursales del negocio, aunque la caja no vea esos
    pedidos por la RLS (el dueño, 30-oct: «es lo que se debe hacer»); `delete_my_account` borra los
    datos de factura de sus pedidos (`billing_id` y `billing_name` en null), que ya no coinciden.
  - **La cuenta del cliente** (v2, D64): si esa identificación no facturó aquí, el perfil de cliente
    (`role = 'cliente'`) cuya `cedula` es exactamente esa y que tiene nombre, el más reciente: su
    nombre y su correo, con la dirección en null (la cuenta no la guarda). Nunca una cuenta del
    personal; la factura gana a la cuenta. Las cuentas son de la plataforma, que hoy tiene un solo
    negocio; con varios por sesión (H37/H38) esta rama pedirá el vínculo de la cuenta con el
    negocio. La web ya usa la cédula de la cuenta para llenar sus facturas.
  - **Bitácora:** cada consulta válida deja `sri.billing_lookup` (área Facturación) con el pedido o
    la cuenta de donde salieron los datos, si los hubo (`target_type` `order` o `profile`), y
    `{found, source: invoice | account, kind: cedula | ruc, id_masked}` (sin `source` si no
    encontró nada): la identificación con solo sus 3 últimos dígitos a la vista (como los clientes
    frecuentes, H16), nunca completa.
- **Por qué no `electronic_invoices`:** sus `buyer_*` se copian del pedido al preparar la factura
  (`prepare_invoice`), incluyen las facturas del ambiente de pruebas y no existen cuando la
  facturación electrónica está apagada. La fuente es la que escribe la caja, con un solo criterio de
  conservación.
- **Índice parcial `orders_billing_id_lookup_idx`** `(billing_id, created_at desc) where
  billing_type = 'factura' and billing_id is not null`: la búsqueda exacta, la más reciente primero,
  sin recorrer la tabla. Desde la v2, **`profiles_cedula_lookup_idx`** `(cedula) where cedula is not
  null` sirve la rama de la cuenta.
- La matriz §4b de `verify:schema`, `funciones-publicas.json` y `lib/database.types.ts` suman la
  función.

Prueba: `verificar-datos-por-cedula.sql` (`anon` sin EXECUTE; un cliente recibe `forbidden`; una
identificación inválida o un prefijo, `invalid_billing_id`; la coincidencia exacta trae la venta
cobrada más reciente; lo sin cobrar y lo de otro negocio no se ven; desde D64 la factura ya
anonimizada sí, la de más de los años de facturación no, y la cuenta del cliente sin dirección,
nunca la del personal ni una sin nombre (§3 y §5); la bitácora no guarda la identificación completa;
el tope corta en la consulta 61 y las inválidas no cuentan), la unitaria `billing-lookup-pure.test.ts`
(cuándo se consulta y que nunca se pise lo que escribió la caja) y `conservacion-diaria.test.ts` (la
v2 es la v1 con su cambio, y nada más).

### Agregar platos a un ticket sin cobrar (F-247, pedido del dueño del 28-oct; migración `20261028021000`)

Pedido del dueño del 28-oct: una orden guardada con «Guardar sin cobrar» (el ticket de una mesa que
sigue pidiendo) admite más platos y se cobra una sola vez al final (`docs/03`, «La orden del panel
va a la cocina y el ticket admite más platos»). Hasta aquí solo la cuenta de una reserva recibía
platos (`add_order_items`). F-246, del mismo día (la orden cobrada al crearla nacía «Entregado»), fue
solo de TypeScript y no toca la base.

- **`order_items_blocker(o orders)`** (interna: sin EXECUTE para `public`, `anon` ni `authenticated`;
  `SECURITY DEFINER`, `STABLE`, `search_path = public`; espeja a `order_removal_blocker`): por qué
  una orden no admite más platos, con el mensaje para el personal, o null si sí. Mira en este orden:
  cancelada; cobrada (`payment_status` distinto de `pendiente`); la cuenta de una reserva (va por
  `add_order_items`); que no sea `restaurante` ni `para_llevar`; fuera de la cocina (en mesa admite
  `nueva`, `preparando` y `entregado`; para llevar, `nueva` y `preparando`); con tarjeta en línea
  (`online_payment`); con su comprobante o su plazo de transferencia (`payment_receipt_url` o
  `receipt_deadline_at`); anonimizada. Es la única regla: la usan las tres de abajo.
- **`order_accepts_items(o orders)`** (`authenticated`; definer, `STABLE`, `search_path` fijo; espeja
  a `order_delivered_paid`): la columna calculada de la tarjeta de Órdenes
  (`accepts_items:order_accepts_items` en `lib/admin-orders.ts`). true solo si la regla no frena la
  orden, quien mira es el dueño o tiene `orders.create` en la sucursal de la orden y la orden es de
  su negocio (`order_in_my_tenant`); al público y a los clientes, false. Mira primero la regla, que
  no lee tablas y descarta casi todas las órdenes del día (ya cobradas).
- **`append_order_items(p)`** (`authenticated`; definer, `search_path` fijo; valida antes de
  castear): `p = {order_id, items, health_consent?}`, con `items` en la forma de `p_items` de
  `create_order` (`cartToItems`). En orden: sin `orders.create` en ninguna sucursal (y sin ser el
  dueño), `forbidden` («Solo el personal agrega platos.»); sin un objeto con al menos una línea,
  `invalid_input`; una orden que no existe o de otro negocio, `not_found`; sin `orders.create` en la
  sucursal de la orden, `forbidden`; después bloquea la orden (`for update`) y, si la regla la frena,
  responde `invalid_state` con su mensaje. Si no, llama a `create_order` en modo agregar como
  `add_order_items` (`ojo.append_order` antes y vacío después), con un `p_order` armado desde la
  misma orden (nombre, teléfono, tipo, forma de pago, sucursal, mesa, datos de factura y el
  `health_consent` de `p`): los precios, el stock, los cambios de ingredientes, «Agrégale», las
  alergias, los especiales de reserva y el servicio siguen en un solo lugar. Responde lo que
  responde `create_order` (`{ok, order_id, total, added, items, appended}`, o `out_of_stock`,
  `item_not_available` y los demás rechazos). Con ok deja `orders.items_added` en la bitácora con
  `{items, added, previous_total, total}`: cuentas y montos, sin nombres ni teléfono. La acción es
  `orders.*`, como las demás de los pedidos: `audit_action_area` la pone en el área `orders` (el
  contrato decía `order.items_added`, y el prefijo `order` caía en `owner`, que solo ve el dueño).
- **`create_order` v27** (la v26 de F-18 con tres cambios): en modo agregar (`ojo.append_order`)
  acepta también una orden que no es de una reserva, solo del personal (si no, `forbidden`) y si
  `order_items_blocker` no la frena (si no, `invalid_state` con su mensaje). Es defensa en
  profundidad: `append_order_items` ya lo miró, y la cuenta de una reserva sigue con su camino y su
  mensaje. Y en ese modo la sección 2 (el estado y el cobro que fija el personal) no corre: de
  `p_order` no se toma el estado ni el cobro. Lo demás no cambia: la orden se bloquea primero y los
  insumos después, por id; el servicio es el del tipo de la orden (solo `restaurante` y `reserva`);
  el stock se descuenta con el id de la orden (movimiento `venta`) y suma a su `stock_consumed`; queda
  el evento `ajuste`; una orden servida vuelve a `preparando` (`order_status_guard` lo deja pasar en
  una orden que no es de una reserva, y `orders_action_guard` no mira lo que hace la función). El
  tercer cambio es F-248: el UPDATE del modo agregar suma `health_consent_at =
  coalesce(health_consent_at, case when v_line_allergens then now() end)`. Una línea agregada con
  alergias (que ya pedía el permiso de salud) deja la fecha del permiso si la orden no la tenía; sin
  ella, `trg_orders_clear_line_allergens` (que solo corre cuando la fecha pasa a null) no borraba esas
  alergias en la conservación ni en «Borrar mi cuenta». Vale también para `add_order_items`. Las
  firmas y los permisos no cambian; el comentario suma F-247 y F-248.
- **`confirm_payment` v5** (la de `20261027080000` con dos cambios, F-249): acepta
  `p.expected_total`, el total que vio quien cobra, validado con `try_numeric` antes de castear (si no
  es un número, `invalid_input`). Con la fila ya bloqueada y después de mirar que siga sin cobrar, si
  `round(expected_total, 2)` no es el `total` de la orden responde `invalid_state` con el total nuevo
  («El total cambió mientras cobrabas: ahora suma X USD. Revísalo y vuelve a cobrar.») y no cobra.
  Sin `expected_total`, como antes. Desde F-247 el total de un ticket sin cobrar cambia con
  «Cobrar» abierto; la tarjeta manda el total que muestra (`lib/services/payments.ts`). La firma y
  los permisos no cambian.
- La matriz §4b de `verify:schema` y `funciones-publicas.json` suman las tres funciones;
  `lib/database.types.ts` también, la interna incluida (el generador la lista y
  `tipos-de-la-base.test.ts` lo pide). La bitácora suma la acción `orders.items_added`.

Pruebas: `verificar-agregar-platos-ticket.sql` (§1 permisos, forma, negocio y sucursal; §2 agregar a
un ticket en mesa: el total por las líneas más su servicio, la línea, el stock con el id de la orden,
el ajuste y la bitácora sin nombres en el área `orders`, y para llevar sin servicio; §3 lo servido
vuelve a la cocina; §4 cada motivo de la regla con su mensaje y sin cambiar nada; §5 `out_of_stock` e
`item_not_available` sin nada a medias; §6 la columna calculada; §7 `add_order_items` sigue igual y
`create_order` frena el ticket cobrado y a quien no es del personal; §8 `confirm_payment` con el total
viejo, con uno que no es número, con el nuevo y sin él; §9 lo agregado con alergias pide el permiso,
deja su fecha y se borra al retirarlo) y la unitaria `agregar-platos-ticket-sql.test.ts` (el cuerpo
de `create_order` es el de F-18 con esos tres cambios y el de `confirm_payment` el de antes con
`expected_total`, y nada más, con los mismos códigos de error; los permisos; el orden de las
revisiones; que `append_order_items` no escribe por su cuenta; y que su acción cae en el área de
Órdenes).

### Las funciones de disparador, sin EXECUTE para la API (F-226; migración `20261027640000`)

Doce funciones de disparador de `public` (`audit_app_setting`, `guard_profile`, `set_updated_at` y otras)
conservaban el EXECUTE que Supabase da por defecto a `anon` y `authenticated`. No se podían llamar fuera
de su disparador, pero la regla de CLAUDE.md pide revocar toda función interna. La migración las revoca
a `public`, `anon` y `authenticated`; Postgres revisa ese permiso al crear el disparador, no al
dispararse, así que siguen corriendo para quien edita por la API (como las otras 73, ya revocadas).
`verificar-privilegios.mjs` sigue dejando fuera las de disparador; las cuida
`verificar-disparadores-sin-api.sql`.

### Las decisiones del dueño en Finanzas: la nómina en los números y los rubros de los gastos (F-212, F-214; migración `20261027630000`)

- **F-212** (los sueldos viven solo en RRHH): `finance_pnl` v6 suma `payroll` (el costo del empleador de
  las nóminas aprobadas o cerradas del mes) y `depreciation` (la depreciación contable de Activos; desde
  D69, `finance_pnl` v7, por el periodo de Activos en que se reconoció), y
  aparte `other_income` (los anticipos retenidos de las reservas) y `result`. `finance_budget_report` v6
  cuenta la nómina y la depreciación con los costos del mes. `finance_payroll_estimate()` da la última
  nómina para la meta del Resumen.
- **F-214** (rubros fijos): `expenses.category` (arriendo, servicios, honorarios, publicidad,
  mantenimiento, impuestos u otros; los sueldos no), con una primera clasificación por el nombre;
  `set_expense_category(p)` lo cambia (quien administra los gastos o el dueño; el hogar, solo el dueño),
  con huella en la bitácora (desde D60, `expenses.category_changed` con el `scope`; antes
  `expense.category_changed`). `finance_pnl` trae el rubro de cada gasto.

Prueba: `verificar-finanzas.sql` §11 y §12; `gastos-rubros.test.ts`, `finanzas-resumen.test.ts` y la e2e
`gastos-menu.spec.ts` (el aviso de sueldo, el rubro y la agenda del mes).

### La segunda revisión de B11.5: lo devuelto no se reparte otra vez y la reserva cerrada con saldo se ve (F-219 a F-223; migración `20261027620000`)

- **F-219:** `orders_action_guard` no reactiva la cuenta de una reserva que no está abierta (antes, solo
  la de una cancelada) y `reservation_apply_advance` reparte lo verificado menos lo devuelto y lo
  retenido.
- **F-220:** la policy `reservations_select` deja ver la reserva **cerrada** con saldo
  (`advance_unused` > 0) a quien tiene `payments.refund` o `payments.confirm` en su sucursal; la lista la
  trae aparte («Cerradas con anticipo sin resolver»).
- **F-221:** `cancel_reservation` y `cancel_reservation_account` miran lo que queda del anticipo.
- **F-222:** si `create_order` falla, `add_order_items` deja la reserva cerrada como estaba.
- **F-223:** retener el saldo de una reserva atendida deja `reservation.leftover_retained` en la
  bitácora; la cuenta 4.2.04 se llama «Anticipos retenidos de reservas» (`acct_seed_chart` y las cuentas
  que conservaban el nombre sembrado).

Prueba: `verificar-anticipo-revision.sql` bloques 11 a 15 (sin la migración fallan).

### La revisión de B11.5: el anticipo en los libros, la reserva usada a medias y lo demás (F-187 a F-198; migración `20261027590000`)

Una revisión independiente de B11.5 encontró 12 fallas (una alta). La migración las cierra:

- **F-187 (alta):** `journal_source_postings_source_type_check` acepta `reservation_refund` y
  `reservation_retained` (antes la devolución y lo retenido nunca llegaban a los libros y la generación
  los contaba como errores). `acct_reconciliation` v3 resta del cobrado del mes lo devuelto del anticipo.
- **F-188:** `acct_reservation_refund_target` v2: por transferencia, «Anticipos de clientes» contra
  **Bancos**; en efectivo, contra «Valores por devolver» (lo salda su movimiento de caja).
- **F-189:** `reservation_advance_unused(reserva)` (interna) = lo verificado − lo devuelto − lo ya
  retenido − lo que pagó el anticipo en las cuentas cobradas. La devolución y «No llegó» usan ese saldo:
  las cuentas cobradas se quedan, las sin cobrar se cancelan, y la reserva queda **cerrada** si alguna
  cuenta se cobró (cancelada si no). También sirven en una reserva **cerrada** a la que le quedó
  anticipo sin usar. `reservation_money_blocker` v2 ya no frena por una cuenta cobrada, solo por una sin
  cobrar empezada en la cocina o una transferencia por verificar. La ficha lo lee con el campo
  calculado `advance_unused(reservations)` (null a quien no cobra ni autoriza en su sucursal) y el
  cierre diario avisa también de las reservas cerradas con saldo (90 días).
- **F-190:** `requested_by` y `decided_by` con `on delete set null` (retirar la cuenta del ex personal no
  falla).
- **F-191:** columna `reservations.advance_refund_closed_at`: `reschedule_reservation` v2 la fija si
  cambia la fecha cuando ya no se devolvía; la política vive en `reservation_refund_policy(reserva,
  motivo)` (interna) y se mira al pedir (es cuando el cliente la pide).
- **F-193:** `decide_reservation_refund` v2 valida `approve` (booleano) y deja que quien pidió retire su
  pedido (rechazado, con nota).
- **F-194:** `reservation_cancel_accounts` v2 pone en 0 el `prepaid` de las cuentas canceladas;
  `track_orders_v2` dice `devuelto` o `retenido`; `order_can_undo` v3 no ofrece reactivar la cuenta de
  una reserva que ya no está abierta.
- **F-195:** `reservations_closeout_daily` v2 deja ventas sin comprobante solo si se van a facturar
  (Facturación encendida o el emisor en producción).
- **F-196:** `reservation_lock_accounts` (interna) bloquea las cuentas, en orden, antes de mirarlas.
- **F-197:** la conservación (`run_scheduled_retention`) y `delete_my_account` borran las notas de las
  devoluciones del anticipo; `delete_my_account` además quita lo escrito a mano en sus pedidos
  (eventos, devoluciones, ajustes y la bitácora), como la conservación (F-126, F-183).
- **F-198:** `finance_cashflow`: el anticipo entra el día que se verificó (aunque después se devuelva) y
  lo devuelto sale el día que se autorizó (`refunds`, en el día y en el total).

Prueba: `verificar-anticipo-revision.sql` (10 bloques; sin la migración falla en el primero) y
`verificar-anticipo-devolucion.sql` al día (6 bloques); `reservas-panel.test.ts` y la e2e
`reservas-panel.spec.ts` (9 pruebas).

### El anticipo de una reserva: devolverlo en dos pasos, retenerlo si no llega y cerrar lo pasado (B11.5, F-162; migración `20261027580000`)

La política (Q-B11.3, provisional hasta el abogado): devolución total hasta 48 horas antes
(`reservation_refund_hours` en `app_settings`, 48 si no está); después, y si el cliente no llega, el
anticipo se queda, salvo que la causa sea del restaurante (motivos `out_of_stock`, `entry_error` o
`duplicate`).

- **Tabla nueva `reservation_refund_requests`** (`reservation_id`, `amount`, `method` efectivo o
  transferencia, `reason_code`, `note`, `cash_session_id`, `requested_by`, `status` pendiente,
  autorizada, rechazada o vencida, `decided_by`, `decision_note`, `cash_movement_id`): una pendiente por
  reserva. RLS: la leen el dueño y quien cobra o autoriza devoluciones en su sucursal; se escribe solo por
  las RPC.
- **Columnas nuevas** `reservations.advance_retained` (≥ 0) y `advance_retained_at`.
- **`request_reservation_refund(p)`** (quien cobra o el dueño): todo el anticipo
  (`reservation_advance_net`: verificado menos devuelto) de una reserva abierta sin cuentas cobradas ni
  empezadas ni transferencias por verificar (`reservation_money_blocker`); en efectivo, del turno abierto
  de quien pide; la política responde `policy`.
- **`decide_reservation_refund(p)`** (otra persona con `payments.refund`, o el dueño, con la contraseña
  de quien autoriza): rechazada, con nota; autorizada, el efectivo sale del turno (`cash_movements`,
  «refund») y la reserva y sus cuentas se cancelan con el motivo (`reservation_cancel_accounts`). Si algo
  cambió, queda vencida.
- **`close_no_show_reservation(p)`** (quien autoriza devoluciones o el dueño, con contraseña): pasada la
  hora, sin cuentas cobradas ni empezadas, cancela las cuentas con el motivo `no_show` y retiene el
  anticipo.
- **`reservations_closeout_daily()`** (tarea `reservations-closeout-daily`, 05:00 de Quito, de negocio):
  las cuentas cobradas y no entregadas de días pasados van a «Ventas sin comprobante» (error
  `reserva_sin_entregar`), las reservas pasadas sin cerrar dejan un aviso al día y las devoluciones
  pedidas hace más de 72 horas vencen.
- **Libros:** `acct_reservation_refund_target` (fuente `reservation_refund`): «Anticipos de clientes»
  contra «Valores por devolver»; en efectivo, su movimiento de caja salda el pasivo, como en los pedidos.
  `acct_reservation_retained_target` (fuente `reservation_retained`): «Anticipos de clientes» contra
  «Anticipos retenidos» (rol `retained_advances`, cuenta **4.2.04**, otros ingresos).
- **Finanzas:** `finance_cashflow` no cuenta el anticipo de una reserva devuelta (como un pedido
  cancelado).

Prueba: `verificar-anticipo-devolucion.sql` (6 bloques; sin la migración falla), `reservas-panel.test.ts`
y la e2e `reservas-panel.spec.ts` (pedir y autorizar).

### La ficha de un cliente se abre con motivo y buscar deja huella (B9.3, F-186; migración `20261027570000`)

`customer_record` v2 responde `invalid_input` sin un motivo de al menos 3 letras (antes lo dejaba
vacío, aunque «Gerencia → Clientes» lo pedía); con él, la bitácora lo guarda como siempre.
`customers_search` v2 (ahora volatile) deja `customers.searched` en la bitácora con cuántos encontró y
por qué dato buscó (nombre o correo, teléfono, cédula), sin el texto buscado. Que la cocina, la caja y
la contabilidad lean el contacto de los pedidos de hoy queda como riesgo aceptado (R31 de `docs/30`).
Prueba: `verificar-clientes-con-motivo.sql` y la e2e `gerencia-clientes.spec.ts`.

### El correo propio no apunta a la propia máquina ni a una red interna (B9.3, F-185; migración `20261027560000`)

`integration_input_error` aceptaba cualquier servidor SMTP con forma de nombre: «Probar conexión» servía
para sondear puertos de la máquina o de la red interna de la nube. Ahora rechaza `localhost`,
`*.localhost`, `*.internal` y las IP de loopback, privadas y link-local (también la de los metadatos de
la nube); el nombre de la pila local (`inbucket`) sigue valiendo. En la misma revisión (parte 7), sin
cambios de esquema: la función `payphone` vuelve solo a los sitios de `SITE_ORIGINS` (secreto de la
función; sin él, el publicado) y confirma con tope por IP (`rate_limit_hit`, 30 cada 10 minutos);
`config.toml` declara `asset-documents`; y `respaldo-extras.sql` y `docs/08` dicen que el respaldo lleva
**todos** los secretos de Vault. Prueba: `verificar-correo-sin-red-interna.sql` y `payphone.test.ts`.

### Los topes de intentos no guardan el teléfono ni la IP en claro (B9.3, F-184; migración `20261027550000`)

`rate_limits.key` guardaba en claro los dígitos del teléfono del cliente (`order_phone_hour`) y la IP de
cada tope, y lo de más de un día solo se borraba al azar. La migración crea la llave
`rate_limit_hmac_key` en Vault (ninguna función ni pantalla de la app la devuelve; sale de la base solo
dentro de los respaldos, en `extras.sql` con todos los secretos de Vault, cifrada con age: R38, F-185,
`docs/08`; las carpetas de antes de publicar que quedaron en claro hasta el 28-oct traen los secretos
que había ese día, F-234; quién más la puede leer y cuándo se rota, en `docs/30` §8.2) y
`rate_limit_key(texto)` (interna): el HMAC de la clave
(sin la llave, su SHA-256, nunca el texto). `rate_limit_hit` v2 guarda y cuenta con esa clave, así
que el tope cuenta igual; las claves que ya estaban se convirtieron. `run_scheduled_retention` v13 (paso
e-bis) borra cada mes lo de más de un día. Prueba: `verificar-topes-sin-datos-en-claro.sql`.

### Los motivos escritos a mano también se van con el contacto (B9.3, F-183; migración `20261027540000`)

F-126 borraba la nota escrita por el personal en los eventos del pedido, pero el mismo texto (que puede
nombrar al cliente) seguía en la bitácora y en las devoluciones y los ajustes. `run_scheduled_retention`
v12, al anonimizar un pedido (paso c), borra `refund_requests.note` y `decision_note`,
`order_refunds.note` y `order_adjustments.note`, y tacha su bitácora con `audit_redact_free_text`
(interna: con la marca de F-165, el texto de `reason`, `note` y `decision_note` pasa a «[retirado por
conservación]»; lo demás de la fila no cambia); al anonimizar una reserva (paso c-bis), tacha la suya.
Prueba: `verificar-motivos-en-conservacion.sql` (sin la migración falla).

### Los archivos de una factura de prueba borrada también se van (B9.3, F-182; migración `20261027530000`)

`delete_test_invoice` borra la fila, pero el XML, el XML firmado y el RIDE quedaban en el bucket
`invoices` con los datos del comprador (en la base local, 268 archivos de facturas que ya no existían).
`invoice_orphan_files(límite)` (definer, solo `service_role`) da los archivos del ambiente de pruebas
(`1/<clave de acceso>.xml`, `-firmado.xml` y `.pdf`) de más de un día cuya factura ya no existe, por la
clave de acceso y no por las rutas guardadas (un archivo de una factura que existe nunca se toca); la
limpieza diaria (`receipt-cleanup`) los borra del bucket y lo cuenta en `invoiceOrphans`. Producción
nunca: sus facturas se purgan a los 7 años con sus archivos. Prueba:
`verificar-archivos-de-facturas-de-prueba.sql` y la limpieza corrida en la pila local.

### Un cliente frecuente que se retira o que no vuelve se borra (B9.3, F-181; migración `20261027520000`)

`loyalty_members` no tenía cómo borrarse (latente: el módulo de clientes está apagado). Al retirar el
consentimiento «cliente_frecuente», `withdraw_member_consent` v2 cambia el nombre a «Cliente retirado» y
la cédula a una huella al azar y «000»; `unlink_old_loyalty` v2 hace lo mismo («Cliente sin actividad»)
con quien no tuvo pedidos en la ventana del programa (`loyalty_window_months`, 24) y lo saca del
programa. Queda la prueba del consentimiento en `customer_consents`. La migración limpió también lo
retirado antes, y la tarea «Plazo de clientes frecuentes» de Automatizaciones lo dice. Prueba:
`verificar-clientes-frecuentes-borrado.sql`.

### Las reservas también van en «Mis datos» y en «Eliminar mi cuenta» (B9.3, F-180; migración `20261027510000`)

- **`delete_my_account` v5:** las reservas de la cuenta quedan como las deja la conservación
  («Cliente eliminado», sin teléfono ni notas, cuentas «Cuenta n», pagos sin nota ni captura, sin
  `customer_id`), las capturas de sus pagos van a la cola de borrado y los pedidos de sus cuentas se
  anonimizan con los demás; devuelve `reservations_anonymized`. Antes quedaban el titular, su teléfono,
  las notas (que pueden decir una alergia) y los nombres de las cuentas.
- **`export_my_data` v8** trae `reservations`, cada una con sus cuentas y sus pagos (sin quién del
  personal los registró o verificó ni el turno de caja).
- **`run_scheduled_retention` v11:** el paso c-bis alcanza toda reserva cuya fecha pasó el plazo de
  contacto, también la que sigue «abierta» porque nadie la cerró (F-162 trata su dinero, en B11.5).

Prueba: `verificar-reservas-en-mis-datos.sql` (sin la migración falla).

### A los 5 años de la salida también se retira la cuenta del panel (B9.3, F-179; migración `20261027500000`)

`hr_anonymize_expired` v2: de las fichas que anonimiza (5 años desde la salida), `staff_members` de
la persona (salida) queda «Persona anonimizada», sin cédula, teléfono ni asignación pendiente y con
un correo `anonimizado-…@anonimizado.invalid`; su cuenta de Auth se borra como en `delete_my_account`
(con ella su perfil, sus roles, sus permisos temporales y sus sesiones; los pedidos que registró quedan
sin la persona). No se borra la cuenta del dueño ni una cuenta del panel que RRHH reactivó. Devuelve
también `accounts`. Antes el nombre, la cédula, el correo y el teléfono seguían en `staff_members`,
`profiles` y `auth.users`. Prueba: `verificar-cuenta-ex-personal.sql` (con la versión anterior falla) y
`verificar-rrhh-conservacion.sql` §1.

### Las capturas de pago se suben a un lugar reservado, con tope (B9.3, F-174; migración `20261027490000`)

La policy `receipts_insert_anyone` dejaba a cualquiera, también sin sesión, subir archivos de 5 MB al
bucket `payment-receipts` sin límite, y nada borraba los que nunca se ligaron a un pedido (R11 de
`docs/30`). Un contador dentro de la policy no sirve: Storage prueba el permiso en una transacción que
se deshace y escribe el archivo después como superusuario (se comprobó en la pila local).

- **Tabla nueva `receipt_upload_slots`** (`path`, `created_at`, `expires_at`): las rutas reservadas.
  RLS encendida, sin policies ni privilegios para anon y authenticated (como `rate_limits`).
- **`reserve_receipt_upload(tipo)`** (anon y authenticated): valida el tipo (JPG, PNG, WEBP o PDF),
  da la ruta `AAAA-MM-DD/<uuid de 32>.<ext>` (el día de Quito) y la reserva 15 minutos. Topes con
  `rate_limit_hit`: el público, 10 por hora por conexión (`client_ip`) y 120 por hora entre todos; el
  personal, 120 por hora por persona (la caja del local no comparte el tope de la conexión).
- **La policy** pide además `receipt_slot_ok(name)`: la ruta reservada y vigente.
- **`receipts_pending` v2** (la limpieza diaria, `receipt-cleanup`) llama antes a
  `receipts_enqueue_orphans()` (interna): encola con el motivo `sin_usar` las capturas de más de 24
  horas que ningún pedido ni pago de reserva usa, y borra las rutas reservadas de hace más de un día.
  La tarea «Archivos vencidos» de Automatizaciones lo dice.

Prueba: `verificar-capturas-con-tope.sql` (sin la migración falla), `verify:schema` §3 (sin reservar
no se sube) y la e2e `retencion.spec.ts`.

### Quien confirma los cobros ve los comprobantes de su sucursal (B9.3, F-160; migración `20261027350000`)

El bucket privado `payment-receipts` solo se leía con `is_admin()` (`receipts_select_admin`, Fase 4).
Desde G03 el encargado de caja confirma los cobros por transferencia, pero «Ver comprobante» siempre
le fallaba. Policy nueva `receipts_select_staff`: el personal lee un comprobante si es de un pedido o
de un pago de reserva de una sucursal donde tiene `payments.confirm` (`receipt_visible_to_staff`, que
la policy llama con los permisos de quien consulta). Un archivo suelto sigue siendo solo del dueño.
Índices parciales `orders_payment_receipt_url_idx` y `reservation_payments_receipt_url_idx`. En el
panel, el enlace se muestra solo a quien confirma cobros, y `refreshPublicMenu` (la caché de la
carta) acepta también a quien tiene `menu.manage`. Prueba: `verificar-comprobantes-caja.sql` (antes de
la migración falla: la caja no leía el suyo).

### Con Facturación apagada en producción, la venta no se pierde (B9.3 SRI, F-161; migración `20261027360000`)

`orders_auto_invoice` salía sin rastro con el módulo apagado, y `set_module_switch` lo dejaba apagar en
producción sin reautenticarse ni dar motivo: las ventas cobradas quedaban sin factura ni aviso, también
al volver a encenderlo. `orders_auto_invoice` v3: con el módulo apagado y el emisor de la sucursal del
pedido en producción (ambiente 2), la venta queda en `uninvoiced_sales` (`module_disabled`) para
emitirla a mano; en pruebas o sin emisor, nada (apagado es «todavía no se factura»).
`set_module_switch(text, boolean, text)` v3 (se quitó la firma de dos argumentos): apagar Facturación
con un emisor en producción pide la reautenticación fuerte y el motivo (S15, `reauth_required`) y deja
`sri.billing_switched_off`. Configuración → Módulos abre el cuadro de la reautenticación. Prueba:
`verificar-facturacion-apagada.sql` (antes de la migración fallan §1 y §3).

### Una nota de crédito rechazada y ya reemplazada no se reenvía (B9.3 SRI, F-163; migración `20261027370000`)

El tope de las notas (`credit_note_sum_guard`, al insertar) no cuenta las rechazadas: con la nota 1
`no_autorizada`, la nota 2 acredita la factura entera. Pero `sri_send_authorize` y
`sri_claim_invoices` con `force` dejaban reenviar la nota 1 y `record_invoice_result` no vuelve a mirar
el tope: autorizadas las dos, la factura quedaba acreditada dos veces. `credit_note_fits(uuid)`
(interna): la nota cabe si, con las demás de esa factura que siguen en pie, no pasa de lo facturado.
`sri_send_authorize` v2 responde `invalid_state` y `sri_claim_invoices` v2 no la reclama. Prueba:
`verificar-nota-reemplazada.sql` (antes de la migración falla: la nota reemplazada se reenviaba).

### Los cambios críticos del emisor piden la reautenticación fuerte (B9.3 SRI, F-164; migraciones `20261027380000` y `390000`)

S15 decía que no faltaba ningún caso, pero sin reautenticarse se podía pasar la facturación a
producción, quitar la firma, cambiar el RUC y la razón social del negocio (los copia
`sync_default_legal_entity` a la entidad legal del emisor) y cambiar lo que sale en cada factura del
emisor. Ahora `enable_sri_production` (después de validar la lista de control),
`remove_signing_certificate(uuid, text)` (se quitó la firma de un argumento),
`update_business_profile` (solo cuando cambian el RUC o la razón social ya puestos) y
`save_sri_issuer` (también nombre comercial, matriz, contribuyente especial, agente de retención y
código de pago con tarjeta; la primera vez, no) piden `recent_strong_auth()` y el motivo y dejan el
antes y el después en la bitácora (`sri.production_enabled`, `sri.certificate_removed`,
`config.legal_identity_changed`, `sri.issuer_saved`). Configuración → Facturación (producción y la
firma) y → Negocio abren `StrongAuthDialog`. Complemento (`20261027390000`): el disparador
`trg_signing_certificate_vault_cleanup` borra los secretos de Vault de una firma borrada por cualquier
camino. Prueba: `verificar-sri-s15.sql` (antes de la migración falla: nada pedía reautenticarse);
`verificar-reautenticacion-ajustes.sql` y `verificar-automatizaciones.sql` ajustados; `verify:schema`
arma sus escenarios del RUC y del emisor con service_role; la e2e `facturacion.spec.ts` comprueba que
quitar la firma pide reautenticarse.

### La foto de una factura borrada no guarda al comprador (B9.3 SRI, F-165; migración `20261027400000`)

`audit_row_delete` copiaba la fila entera a `deleted_rows` y una foto a la bitácora (5 años): al purgar
una factura a los 7 años (`purge_invoice`) o borrar una de prueba (`delete_test_invoice`), el nombre,
la cédula o RUC, el correo y la dirección del comprador sobrevivían a la purga. `audit_row_delete` v3
quita `buyer_id`, `buyer_name`, `buyer_email` y `buyer_address` de la foto de `electronic_invoices`
(con la marca `buyer_redacted`; la clave de acceso, el número y los totales quedan).
`audit_log_immutable` v2 sigue sin aceptar cambios, salvo esa tachadura (`ojo.audit_redact`, que solo
la migración enciende) y solo en el detalle. Las fotos de antes se tacharon en la misma migración.
Prueba: `verificar-factura-borrada-sin-comprador.sql` (antes de la migración falla).

### El texto del comprador no rompe el XML y una factura rechazada se emite de nuevo (B9.3 SRI, F-166 y F-167; migración `20261027410000`)

Un salto de línea en el nombre o la dirección del comprador (la API lo acepta) pasaba tal cual a la
factura y el XML no cumple el esquema del SRI: la factura quedaba devuelta o no autorizada con el
secuencial gastado, y en producción no había salida (no se borra ni se cambia). Ahora:

- `xml_safe_text(text)` (interna, inmutable): una sola línea, sin tabuladores ni lo que el XML no admite
  (U+FFFE, U+FFFF, controles). `prepare_invoice` la usa en el nombre, la dirección y el correo del
  comprador y en la descripción de cada línea.
- `reissue_invoice(uuid, text)` (el dueño o quien envía facturas, con motivo): una factura de
  producción `devuelta` o `no_autorizada` pasa al estado nuevo `reemplazada` (sin pedido: el pedido queda
  en la columna nueva `replaced_order_id`) y se prepara otra para el pedido con el siguiente secuencial;
  `sri.invoice_reissued` en la bitácora. Si la nueva no sale, se deshace todo. La reemplazada no
  vuelve a cambiar (`record_invoice_result` la trata como cerrada), no se reenvía (`sri_send_authorize`)
  ni entra en la cola. Facturación muestra «Emitir de nuevo» en las rechazadas de producción.
- F-167: `prepare_invoice` no factura a mano una reserva todavía no servida (R4, como
  `orders_auto_invoice`).

Prueba: `verificar-factura-reemitida.sql` (antes de la migración fallan §1, §3 y §4).

### Una nota de crédito sin solicitud la emite solo el dueño (B9.3 SRI, F-168; migración `20261027430000`)

D-g (`docs/39`) dice que una nota de crédito con datos de comprador va «siempre por solicitud», pero
`issue_credit_note` aceptaba una factura suelta de cualquiera con `invoices.send`: quien factura podía
acreditar cualquier factura autorizada sin que el pedido cambiara. Ahora el camino sin solicitud
(`invoice_id`) es solo del dueño (`forbidden` con el aviso); el personal emite las que piden un plato
quitado o un pedido cancelado o reembolsado. En Facturación, el botón de la nota directa se muestra
solo al dueño. Prueba: `verificar-nota-sin-solicitud.sql` (antes de la migración falla).

### No se quita un plato de un pedido con la factura no autorizada (B9.3 SRI, F-169; migración `20261027440000`)

`order_removal_blocker` frenaba las facturas pendientes, firmadas, recibidas o devueltas, pero no las no
autorizadas: el plato se quitaba y se devolvía sin pedir la nota de crédito, y la factura podía
reenviarse por el total de antes. Ahora también la frena, con un aviso que dice esperar la autorización
o emitirla de nuevo (F-166). Prueba: `verificar-quitar-con-rechazada.sql` (con la versión anterior
falla).

### El 10 % de servicio va en el pedido, solo en el local (F-136; migraciones `20261027450000` a `480000`)

Decisión del dueño del 25-oct: el servicio lo pagan los pedidos que se comen en el local (restaurante y
reserva); para llevar y a domicilio, no. Antes la factura sumaba el recargo del emisor y el pedido no
(se cobraba menos de lo facturado); el recargo estaba en 0.

- **Columnas nuevas:** `orders.service_charge` (numeric(12,2), 0 por defecto, ≥ 0), ya sumado en
  `total`, y `order_adjustments.service_share` (la parte del servicio de lo quitado).
- **Internas** (definer, `search_path` fijo, sin EXECUTE por la API): `service_charge_pct(sucursal)`
  (el del emisor, 0 sin emisor); `sri_lines_totals(sucursal, líneas, envío)` (la base y el IVA por
  línea, la cuenta de `prepare_invoice`; de ella salen `sri_invoice_amount`, que ya no suma servicio, y
  el servicio); `order_lines_service(sucursal, tipo, líneas)` (el % sobre la suma de las bases, solo
  `restaurante` y `reserva`) y `order_service_share(pedido, plato, porciones, monto)` (la parte de unas
  porciones, en proporción a su base; si sale todo, todo el servicio).
- **`create_order`** lo calcula y lo suma (también al agregar a una cuenta abierta; desde F-261,
  `20261029300000`, al agregar lo recalcula sobre todas las líneas de la orden); el tope de
  consumidor final mide la factura más el servicio y la respuesta trae `service_charge`.
  `sri_order_invoice_amount` suma el del pedido.
- **Quitar un plato:** `request_item_removal` pide el plato más su parte; `decide_refund` la calcula
  otra vez y la compara (`20261027460000`: antes lo daba por vencido); `order_remove_item` baja el
  subtotal, el servicio y el total, y la nota de crédito pedida es solo por el plato. Juntar cuentas y
  pasar un plato (`merge_reservation_accounts`, `move_reservation_item`) llevan el servicio con los
  platos. El anticipo de una reserva no lo cubre: se paga en la mesa.
- **Factura:** `prepare_invoice` pone como propina el servicio del pedido, sin recalcularlo.
- **Libros:** `acct_order_target` lo acredita a `service_charge_payable` (pasivo; cuenta **2.1.17
  «Servicio por distribuir al personal»**, que `acct_seed_chart` suma a cada negocio); no es venta.
- **Finanzas:** `daily_points`, `finance_pnl`, `finance_range_breakdown` y `finance_cashflow` cuentan
  los ingresos, lo cobrado y el flujo sin el servicio. La caja sí lo espera en el cajón.
- **La web avisa:** `get_payment_options` v4 trae `service_charge_pct` (`20261027470000`) y «Tu
  pedido» dice que en el local se suma, sobre el precio sin IVA.
- **Nadie lo cambia a mano:** `orders_amounts_guard` y su disparador vigilan también
  `service_charge` (`20261027480000`), como los demás montos (F-47).

El reparto al personal (nómina) queda con el contador (`docs/25`). Prueba:
`verificar-servicio-en-mesa.sql` (7 bloques: el total en mesa y para llevar, la factura, quitar y
aprobar, los libros y Finanzas, sin IVA, el aviso y el 42501) y `tests/unit/cobro.test.ts`.

### Cobrado y ya entregado: la tarjeta no ofrece cancelar (F-93; migración `20261027220000`)

El dueño decidió (Q-B6.10, 25-oct) que un pedido cobrado que pasó por «Entregado» no se devuelve ni se
anula aunque vuelva a la cocina; la base ya lo rechazaba (`request_refund`, `void_order` y
`decide_refund` miran `order_was_delivered`, que sigue interna). La columna calculada
`order_delivered_paid(orders)` (definer, `search_path` fijo, solo `authenticated`; el público y los
clientes reciben false, como `order_can_undo`) le dice a la tarjeta que no ofrezca «Cancelar
pedido». Prueba: `verificar-decisiones-del-flujo.sql` §6 y §7, y `cancelar.spec.ts`.

### Las salidas del turno se suman y el fondo se compara (F-137; migración `20261027230000`)

Respuesta del dueño del 25-oct. `register_cash_movement` v3 bloquea el turno y, si una salida o un
retiro no pasa el umbral por sí solo (`cash_approval_threshold`, 50 de fábrica), lo suma con las
salidas y los retiros del turno que no se rechazaron: si el total pasa el umbral, pide autorización
(`needs_approval`; la respuesta trae `summed`). Las entradas siguen por su monto y las devoluciones
nacen de un pedido. Nueva columna `cash_sessions.float_gap`: `open_cash_session` v2 anota el fondo
menos lo contado al cerrar el turno anterior de la misma caja (null si no hubo) y lo devuelve;
`cash_close` v3 deja «Por revisar» un turno con `float_gap` distinto de 0, aunque cuadre, y
`cash_sessions_overview` v2 lo da a quien ve finanzas. Prueba: `verificar-caja-retiros.sql` (§1 la
suma, que antes de la migración falla; §2 el fondo). Desde D118 §2 (`20261104135000`), una salida que
dejaría lo esperado bajo 0 también pide autorización (ver su sección).

### Recetas por variante y del combo (F-133; migración `20261027240000`)

Respuesta del dueño del 25-oct: cada variante con su receta y, si no tiene, la del plato.
`recipes` suma `variant_key` (la clave de `menu_items.variants`; null = la receta del plato) e
`is_combo` (lo que agrega el combo, uno por plato y sin variante: `recipes_combo_without_variant`);
la llave única pasa de (plato, insumo) al índice `recipes_line_key` (plato, variante, combo,
insumo). `order_items.variant_key` guarda la clave de cada línea desde `create_order` v22. Dos
funciones internas: `menu_variant_key(plato, clave o etiqueta, etiqueta)` y
`recipe_lines_for(plato, variante, combo)`, la única regla, que usan `create_order` v22 (el stock,
paso 4), `order_line_stock_needs` v2, `add_courtesy_item` (la variante de la cortesía),
`finance_dish_margin` (el costo de cada línea vendida con su variante y su combo; el de la unidad,
el promedio de sus variantes), `inventory_coverage_rows` (cada plato una vez) y, desde D48,
`inventory_production_possible`. `set_recipe` v4
recibe en cada fila `variant_key` y `combo`, valida que la variante sea del plato y que el combo
exista, y reemplaza todas las recetas del plato. Prueba: `verificar-recetas-variantes.sql` (§1
guardar, §2 el stock por línea, §3 Finanzas → Platos; antes de la migración falla) y la matriz
§4b.

### Platos agotados al elegir (pedido del dueño del 28-oct; migraciones `20261028020000`, `20261029100000` y `20261029340000`)

En «Nueva orden» del panel, un plato sin stock se descubría recién al guardar o cobrar
(`out_of_stock` de `create_order`). Ahora el panel lo marca «Agotado» mientras se eligen los platos
(`docs/03`, «Qué hace, en orden») y, desde F-244 (parte web, 29-oct), también la carta de la web.

- **`menu_portions_available()`** («las porciones de la carta que alcanzan ahora»; `authenticated`;
  `SECURITY DEFINER`, `STABLE`, `search_path = public`): devuelve
  `{ok:true, portions: {<menu_item_id>: {base, combo?, variants?: {<clave>: {base, combo?}}}}}`. Por
  cada plato activo, sin archivar y con alguna fila en `recipes`, las porciones enteras que salen
  del inventario de este momento sin variante (`base`), en combo (`combo`, solo si el plato tiene
  `combo_extra_price`) y con cada variante con clave. Cada número es el mínimo, sobre los insumos de
  la receta, de `floor(inventory_items.quantity / quantity_needed)`; null = sin límite (esa opción
  no tiene receta). Un plato sin receta no sale (no tiene límite).
- **La misma regla que `create_order`:** la receta de cada opción sale de
  `recipe_lines_for(plato, menu_variant_key(plato, clave, null), combo)` (F-133), sumando por
  insumo (el mismo insumo puede estar en la receta y en el combo) y sin los insumos en 0, como el
  paso 4 (`having sum(needed) > 0`). Con `numeric(12,3)` en las dos columnas, el corte es el mismo
  que `quantity < needed`.
- **Nunca agota lo que `create_order` aceptaría:** a cada insumo se le resta lo que la caja puede
  quitar («sin …», H28: componentes activos, incluidos y que se pueden quitar, con su insumo, la
  regla de `order_item_modifiers_error`), **solo con el módulo de personalización encendido**
  (v2, `20261029100000`, F-252): apagado, `create_order` rechaza todo cambio de ingredientes
  (`invalid_modifier`) y el insumo cuenta entero, la misma condición
  (`is_module_enabled('module_personalizacion')`). Si el insumo que falta se quita entero, el plato no sale
  agotado y `create_order` decide al guardar según lo que se quitó. Lo que se agrega («con …»,
  «extra») no entra: lo revisa `create_order`.
- **Solo informa:** `create_order` no cambia y decide al guardar. El panel no pone tope en una
  reserva (su stock se descuenta el día que la cocina la empieza, 4.4).
- **Una sola regla para el panel y la web (v3, F-244 web, migración `20261029340000`):** el
  cálculo de arriba vive en la interna **`menu_portions_compute()`** (`SECURITY DEFINER`, `STABLE`,
  `search_path = public`, sin EXECUTE para `public`, `anon` ni `authenticated`): una fila por
  opción (`menu_item_id`, `variant_key`, `combo`, `portions`), con los CTE de la v2 tal cual y la
  condición de la personalización en un CTE en lugar de una variable. `menu_portions_available()`
  v3 conserva el control y la salida de la v2 y lee de ahí (en la base del dueño, la misma salida
  para sus 60 platos con receta; ≈ 13 ms).
- **`menu_sold_out()`** («qué platos de la carta están agotados»; `anon` y `authenticated`;
  `SECURITY DEFINER`, `search_path = public`): `{ok:true, sold_out:[<menu_item_id>…]}`, los
  platos de `menu_portions_compute()` cuyas opciones sin combo dan todas 0 porciones (con
  variantes, solo las variantes; null no agota): el criterio de `dishSoldOut` del panel. Sin
  cantidades. Quien no es el dueño tiene un tope de 60 lecturas por minuto por IP
  (`rate_limit_hit('sold_out_ip_min', client_ip(), 60, 60)`, como `delivery_zone_for`):
  `rate_limited`. La carta pública está en la caché de Next, así que la web la lee en el
  navegador al llegar a la carta y después de un `out_of_stock`; fuera de una reserva marca la
  tarjeta «Agotado» y, si el plato llega por un enlace, la hoja lo dice y no deja agregarlo. En
  la base del dueño, el 29-oct, 17 de sus 60 platos con receta salían agotados. Con ella, `anon`
  ejecuta 20 funciones (19 `SECURITY DEFINER`; la otra sigue siendo `is_translations`).
- Pruebas: `verificar-platos-agotados.sql` §6 (permisos, la regla caso por caso contra lo que
  marcaría el panel, la personalización, solo las variantes, null y el tope por IP; sin la
  migración falla), `web-agotado-sql.test.ts` (la regla escrita una sola vez) y la matriz §4b.
- **Quién:** el control del personal de `create_order` (`is_admin()` o `has_permission('orders.create')`);
  el resto recibe `forbidden`. `anon` y `public` sin EXECUTE. Solo devuelve porciones: ni nombres de
  insumos ni cantidades. `menu_items` no tiene `tenant_id` (DR12, un negocio por base), igual que en
  `create_order`.
- La matriz §4b de `verify:schema`, `funciones-publicas.json` y `lib/database.types.ts` suman la
  función.

Pruebas: `verificar-platos-agotados.sql` (§1 permisos: `anon` y `public` sin EXECUTE, un cliente y
un personal sin `orders.create` reciben `forbidden`, el dueño y quien registra pedidos la leen; §2
las porciones de la base, cada variante y el combo son las de `create_order`: una más es
`out_of_stock` y justo esas se crean; §3 null sin receta propia, y sin receta, archivado o inactivo
el plato no sale; §4 un insumo que la caja puede quitar no agota el plato y `create_order` acepta
«sin …») y la unitaria `menu-portions.test.ts` (la porción de una línea, lo que va en la
orden contra lo que queda y que la reserva nunca se bloquea).

### Por la API solo cambia el estado de un pedido (D51; F-264, F-265, F-276 y la parte de F-241; migración `20261029110000`)

La revisión E3 del 29-oct encontró que, con la sesión del dueño, un PATCH a `orders` cambiaba sin
guardián, sin evento y sin bitácora el turno de caja (también hacia uno cerrado), la sucursal, el
tipo, el canal, la captura y su plazo, la fecha de la reserva, el cliente, los consentimientos, el
permiso de salud, la marca de anonimizado, `created_at` y `state_changed_at` (F-241, F-264); que
el personal apagaba `stock_deferred` de una reserva y la cocina la empezaba sin descontar (F-265); y
que `order_events` daba INSERT, UPDATE y DELETE a `anon` y `authenticated` (F-276). El único PATCH
del panel es el del estado (`lib/services/order-admin.ts`) y las 32 funciones que escriben `orders`
y las 13 que escriben `order_events` son `SECURITY DEFINER` de `postgres` (verificado el 29-oct).

- **`orders`:** `anon` sin ningún privilegio (la web crea con `create_order` y sigue sus pedidos con
  `track_orders_v2`); `authenticated` conserva SELECT (las pantallas y Realtime) y cambia **solo
  `status`** (`grant update (status)`). Un PATCH de otra columna, o del estado junto con otra, da
  42501 «permission denied for table orders» a todos, también al dueño, antes de cualquier
  disparador. El PATCH del estado sigue con su policy de UPDATE y sus guardianes
  (`orders_staff_guard`, `orders_action_guard`, `order_status_guard`). Los disparadores
  `SECURITY DEFINER` que cambian `NEW` (`order_status_guard` fija `stock_consumed` y
  `stock_deferred`, `orders_cash_session` el turno) no necesitan el privilegio: Postgres lo mira
  sobre las columnas del SET. `orders_staff_guard`, `orders_amounts_guard`, `orders_stock_guard` y
  las ramas de `orders_action_guard` que miran otras columnas quedan como defensa en profundidad.
- **`order_events`:** sin INSERT, UPDATE ni DELETE para `public`, `anon` y `authenticated`; la
  escriben `log_order_event`, `log_order_delete`, `order_status_guard` y las RPC, todas
  `SECURITY DEFINER`. La lectura del personal (`order_events_select_admin_or_staff`) no cambia.
- **`orders_birth_guard()`** (disparador BEFORE INSERT `trg_orders_birth_guard`; `SECURITY INVOKER`,
  `search_path = public`, sin EXECUTE para `public`, `anon` ni `authenticated`): con claims
  (`auth.uid()` no nulo: la API, directo o por una RPC con la sesión de quien llama), una reserva
  con insumos por descontar (`stock_deferred` sin `stock_consumed`, lo que fija `create_order`) no
  nace en `preparando`, `motorizado`, `retirada` ni `entregado`: P0001 «Una reserva nace «Nueva»: la
  cocina la empieza el día del evento.». Es el segundo camino de F-265 (`create_order` acepta del
  personal el estado inicial; el panel no lo manda para una reserva, que va por
  `create_reservation`). `create_order` atrapa el error con su `when others` y responde
  `internal_error` (el mensaje del disparador queda en su WARNING): nada se crea ni se descuenta.
  Una reserva sin insumos por descontar sí puede nacer en la cocina, y las sesiones sin claims
  (migraciones, semillas, restauración) no pasan por aquí. Desde la v2 (D118 §1, `20261104136000`),
  con `module_envios` encendido, tampoco nace en `motorizado`, `retirada` ni `entregado` un
  domicilio que registra la sesión que llama (`created_by = auth.uid()`, como lo pone
  `create_order`): P0001, y `create_order` responde `internal_error` (ver la sección de D118 §1).
- **Las fechas de las pruebas** (`verify:schema`, e2e) se mueven con `service_role`; para
  `state_changed_at`, con el `sub` del dueño (la excepción de `orders_state_changed_at`, que por la
  API ya no se alcanza).
- Sin funciones de la API nuevas: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Pruebas: `verificar-columnas-protegidas.sql` (§1 el cobro no pasa a otro turno, tampoco a uno
cerrado, y lo esperado no cambia; §2 dieciocho PATCH de otras columnas, también junto con el
estado, dan 42501 al dueño y a la caja; §3 la cocina sigue con la precondición de la tarjeta y deja
su evento; §4 `stock_deferred` no se apaga y el stock baja al empezar la reserva; §5 la reserva
con insumos no nace en la cocina desde la API, sí sin claims, y lo demás sigue; §6 los privilegios
de `orders` y `order_events`; §7 las RPC `SECURITY DEFINER` siguen escribiendo; sin la migración
fallan §1, §2, §4, §5 y §6). Cambian, citando D51: `verificar-auditoria-dinero.sql` §4 y
`verificar-reautenticacion-pedidos.sql` §4 (la forma de pago de un pedido sin cobrar tampoco cambia
por la API), `verificar-decisiones-del-flujo.sql` §2 y `verificar-semilla-r37-fuera.sql` §1 (el
mensaje es el del privilegio cuando el PATCH toca otra columna que el estado), y en
`verify:schema` la lectura de `orders` por `anon` (42501), las fechas de los pedidos de prueba y la
alerta «cambio de pago» (ahora al cobrar con otra forma de pago).

### El orden de la cocina en la base y la revisión de los platos (D52 y D95; F-263, F-267; migración `20261030110000`)

Con `orders.update_status`, o con la sesión del dueño, un PATCH de `status` saltaba pasos, ponía un
estado de otro tipo o retrocedía: `orders_action_guard` v10 no tenía el orden por tipo, que vivía
solo en la tarjeta (`nextKitchen`).

- **`order_kitchen_next(p_status order_status, p_type order_type) → order_status`** (`SQL`, `STABLE`
  porque el cast del enum lo es, `search_path = public`; EXECUTE para `authenticated`, no para
  `public` ni `anon`): el paso siguiente de la cocina por tipo, la tabla de la tarjeta como un solo
  literal JSON (`nueva` → `preparando`; `preparando` → `entregado` en mesa y reserva, `retirada`
  para llevar, `motorizado` a domicilio; `retirada` y `motorizado` → `entregado`; de `entregado` y
  `cancelada`, `null`). No lee datos. La ejecuta `authenticated` porque la llama
  `orders_action_guard`, que es `SECURITY INVOKER` y en el PATCH corre como quien lo manda (como
  `order_has_invoice`).
- **`orders_action_guard` v11:** la v10 (`20261028017000`) con un bloque más, después de la regla de
  «Volver a la cocina» (F-46) y antes de la de `not_picked_up_at`: con `current_user =
  'authenticated'`, un cambio de estado que no sale de `cancelada` y no es el paso siguiente da P0001
  («La cocina va en orden: un pedido para llevar pasa de «Preparando» a «Lista para retirar», no a
  «Entregada»…»; sin paso siguiente, «Un pedido entregado ya no cambia de estado desde aquí…»). Las
  reglas de la v10 siguen igual, con su 42501, y van antes; deshacer una cancelación lo sigue
  decidiendo `order_status_guard`. El disparador no cambia (las mismas columnas). Las RPC
  `SECURITY DEFINER` y `service_role` no pasan por aquí.
- Suma una función de la API: `funciones-publicas.json` (`authenticated`) y la matriz §4b de
  `verify:schema` (anon `denied`; cliente y dueño `runs`). `lib/database.types.ts` la lleva escrita
  a mano (como A3, A8 y A9) hasta regenerarse con la migración aplicada.
- **D95 (F-267): `orders.items_revision`** (`integer not null default 0 check (>= 0)`; nace sin
  UPDATE para `authenticated`, que desde D51 solo cambia `status`): la revisión de los platos. La
  sube **`orders_items_revision_bump()`** (disparador; `SECURITY DEFINER`, `search_path = public`,
  sin EXECUTE para `public`, `anon` ni `authenticated`) en `trg_order_items_revision` (AFTER
  INSERT OR UPDATE ON `order_items`, por fila) y `trg_order_adjustments_revision` (AFTER INSERT ON
  `order_adjustments`, por fila): una línea nueva o cambiada, salvo lo que es solo dinero (`prepaid`,
  `unit_price`, `subtotal`) o una escritura sin cambios, y todo ajuste nuevo (rehacer, cortesía,
  plato quitado); si una línea pasa a otro pedido, sube los dos. El UPDATE de `orders` que hace
  no cambia `state_changed_at` ni deja evento: los tres disparadores de `orders` sin lista de
  columnas (`orders_staff_guard`, `orders_state_changed_at`, `orders_payment_timestamps`) la dejan
  como estaba y ninguno con lista mira `items_revision`. Sin DELETE: ninguna función borra líneas ni
  ajustes de un pedido; se van con el pedido entero. La tarjeta la manda en la precondición del
  PATCH de la cocina (`.eq("items_revision", …)`, `updateOrderStatus`): si otra pantalla cambió los
  platos, 0 filas y el aviso «cambió en otra pantalla». Cada cambio de platos reescribe la orden,
  así que Realtime avisa al panel. Una migración que reescriba muchas líneas sube la revisión de
  cada pedido: si no hace falta, se escribe con `session_replication_role = replica`.
  `lib/database.types.ts` lleva la columna a mano hasta regenerarse.

Pruebas: `verificar-columnas-protegidas.sql` §8 (las 24 celdas y quién la ejecuta; la caja y el dueño
en los 4 tipos × 5 estados × 4 destinos: el paso siguiente pasa y deja su evento, los saltos dan
P0001 con su texto y el pedido no cambia, y volver a «Nueva» o a la cocina siguen con su 42501; un
PATCH sin cambio, `reopen_order`, `close_not_picked_up` y deshacer una cancelación siguen; un «No
retirado» no vuelve a «Lista para retirar» ni se cierra dos veces) y
`tests/unit/orden-de-la-cocina.test.ts` (la tabla de la base y `nextKitchen`, celda por celda; la
v11 es la v10 con su bloque y nada más; la columna, el disparador y lo que manda el panel). Para
D95, §9 (crear y agregar suben la revisión; con la vieja la cocina no marca «Entregada», con la
nueva sí y el paso no la sube; cobrar, lo que es solo dinero y una escritura sin cambios no la
suben; un rehacer, una cantidad y pasar una línea, sí, sin evento; nadie la escribe por la API y
borrar un pedido sigue) y `tests/unit/cocina-con-la-revision.test.ts`. Cambian, citando D52, cuatro pruebas que saltaban pasos
con una sesión de la API: `verify:schema` §4 y §H15a (el estado con `service_role`, junto con la
fecha) y §8z (para llevar pasa por «Lista para retirar»), y la e2e `cancelar.spec.ts`.

### «Ventas de hoy» y «Cobrado hoy» en la cabecera de Órdenes (D50; F-260; migración `20261029120000`)

«Ingresos hoy» de Órdenes no era la cifra de Inicio ni la de Finanzas: `loadOrdersKpis` sumaba
`total` (con el 10 % de servicio) de lo pagado desde las 00:00 por `paid_at`, por PostgREST (tope de
1 000 filas). El 28-oct, en la base del dueño: Órdenes 933,50 y Finanzas 134,35.

- **`order_net_sale(orders)`** (interna; `SECURITY INVOKER`, `IMMUTABLE`, `search_path = public`;
  sin EXECUTE para `public`, `anon` ni `authenticated`): lo vendido de un pedido sin el servicio,
  `total − service_charge` (F-136), en un solo lugar. **`daily_points` v8** la usa en sus dos sumas
  y por lo demás es la v7; antes de dejarla así se comparó la v7 con la v8 en la base del dueño del
  1-ene-2020 al 31-dic-2027 (2 922 días, 94 con ventas, 26 382,40): igual día por día.
- **`orders_kpis()`** (`authenticated`; `SECURITY DEFINER`, `STABLE`, `search_path = public`; sin
  EXECUTE para `public` ni `anon`): `{ok, day, active, unpaid, paid_count_today, sales_today,
  collected_today, service_collected_today}`, el día calendario de Quito (00:00 a 00:00; la lista
  corta a las 06:00).
  - **Quién:** `has_permission('orders.view')`, lo mismo que abre la pantalla (el dueño, o
    `orders.view` en alguna sucursal); los demás, `forbidden`. No `has_tenant_permission`: con dos
    sucursales dejaría sin cifras a la caja que tiene el permiso en una sola.
  - **Los conteos** (`active`, `unpaid`, `paid_count_today`) son de lo que la lista le deja ver a
    quien llama, la policy `orders_select_own_admin_or_staff` sin el brazo del cliente: el dueño,
    todo; el personal, su sucursal con `order_visible_without_history`. `active` y `unpaid` son las
    pestañas «Activas» y «Sin pagar» (`ACTIVE_OR`, `KITCHEN_OPEN`; `admin-orders-pure.test.ts`
    compara la lista de estados con la función); `paid_count_today`, lo cobrado hoy (no cancelado,
    `coalesce(paid_at, created_at)` en el día).
  - **El dinero**, solo con `finance_guard()` (el dueño o `finance.view` en todo el negocio, quien
    ya ve Finanzas entera) y sobre todos los pedidos, como Finanzas: `sales_today` = Σ
    `order_net_sale` de lo no cancelado con `order_sale_at` en el día (= `daily_points(hoy,
    hoy).revenue`); `collected_today` = Σ (`total` − `order_advance_applied`) de lo cobrado hoy más
    los anticipos verificados hoy, **con** el 10 % (la caja lo recibe); `service_collected_today` =
    el 10 % de esos cobros, así `collected_today − service_collected_today` =
    `finance_cashflow(hoy, hoy).inflow`. Sin `finance_guard()`, los tres son null. No se filtran
    por la regla de la lista, que corta a las 06:00: la pista de la cifra dice «igual que
    Finanzas».
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman las
  dos funciones.

Con los datos del 28-oct de la base del dueño, la cabecera habría dicho «Ventas de hoy» 134,35 (la
de Finanzas) y «Cobrado hoy» 933,50 (37 cobros por 693,00 más 240,50 de anticipos, sin servicio: el
`inflow` del flujo de ese día).

Prueba: `verificar-finanzas.sql` §13 (con lo que haya hoy en la base, lo sembrado da 100 vendido, 74
cobrado, 2 de servicio, 3 cobros, 4 activas y 4 sin pagar; la cifra entera es la de `daily_points` y
la del flujo para el dueño y para Contabilidad; la caja de una sucursal no ve el dinero ni lo de la
otra; RRHH, sin `orders.view`, y un cliente reciben `forbidden`). Sin la migración falla, y también
con la cifra vieja (`total` por `paid_at`), con la guardia `has_tenant_permission` o sin el filtro de
sucursal en los conteos.

### «Pasar platos» lleva el permiso de salud con las alergias (F-272; migración `20261029140000`)

`move_reservation_item` v3 pasaba el plato con sus alergias (`order_items.allergens`), pero la fecha
del permiso de salud (`orders.health_consent_at`) solo la ponía cuando el pedido de la cuenta que
recibe nacía ahí, y la tomaba de una cuenta del grupo con notas de alergias **y** permiso. Si la
cuenta ya tenía pedido sin permiso, o el suyo nacía en un grupo sin notas (las alergias solo en los
platos), el plato quedaba con alergias en un pedido sin permiso, y `trg_orders_clear_line_allergens`
(que borra las de un pedido cuyo permiso se retira) ya no las borraba: ni la conservación ni
«Borrar mi cuenta». Latente: en la base del dueño no había ninguna línea así.

- **`move_reservation_item` v4**, igual a la v3 salvo un bloque antes de mover el plato y la línea
  entera que se mueve con sus alergias. Si el plato trae alergias y la cuenta que lo recibe no
  tiene permiso (ya tenía pedido, o el suyo acaba de nacer), toma el de la cuenta que lo pasa, con
  sus notas: `health_consent_at = coalesce(health_consent_at, …)` y `allergy_notes =
  coalesce(allergy_notes, …)`, la regla de `merge_reservation_accounts`. Si tampoco la que lo pasa
  lo tiene (`create_order` no guarda alergias sin permiso: solo pasaría con una línea que dejó la
  v3), el plato pasa sin sus alergias y la cuenta que lo recibe anota un evento `ajuste` sin decir
  cuáles eran. Un plato sin alergias no lleva el permiso. Los permisos y la firma no cambian.
- La restricción en `order_items` («con alergias, el pedido debe tener permiso») queda para
  después de la corrida completa: `merge_reservation_accounts` mueve las líneas antes de copiar el
  permiso, así que tendría que ser un disparador diferido.

Prueba: `verificar-reservas.sql` §14e (la cuenta que ya tenía pedido y la que nace al recibir el
plato toman el permiso; un plato sin alergias no lo lleva; al retirarlo, las alergias que pasaron
se borran) y §14f (sin permiso en ninguna, el plato pasa sin sus alergias y con su aviso); la
unitaria `pasar-platos-permiso.test.ts` (la v4 es la v3 con el bloque, y nada más). Sin la
migración falla §14e; con la regla del plan (solo la cuenta que ya tenía pedido), su paso b; sin
la rama de «ninguna tiene permiso», §14f.

### La configuración solo por RPC y `anon` sin escritura de tabla (D55; F-333, F-335, F-350; migración `20261029170000`)

La revisión E5 del 29-oct encontró que `app_settings` y `payment_settings` tenían una policy FOR
ALL para el dueño (`app_settings_admin_all`, `payment_settings_admin_all`) y que `authenticated`
conservaba INSERT, UPDATE y DELETE: con un PATCH, POST o DELETE de PostgREST, la sesión del dueño
(o una robada) cambiaba un ajuste o la cuenta bancaria sin `set_app_setting` ni
`update_payment_settings`, es decir sin la validación, sin la reautenticación fuerte (S15) y sin
el motivo en la bitácora; un DELETE no dejaba fila y un texto en `admin_mfa_required` apagaba la
exigencia del código (`is_admin()` solo la pide con `true`). Y que `anon` conservaba escritura de
tabla en siete tablas por los privilegios por omisión de `postgres` (`anon=arwd`), frenada solo por
la RLS (F-350, que amplía F-276). El panel solo lee las dos tablas; las cuatro funciones que las
escriben y 18 de las 19 que ejecutaba `anon` (19 de las 20 desde F-244 web, `menu_sold_out`) son
`SECURITY DEFINER` (la otra, `is_translations`, no escribe), y ninguna función `SECURITY INVOKER` escribe esas siete tablas (verificado el 29-oct).

- **`app_settings` y `payment_settings`:** `authenticated` sin INSERT, UPDATE ni DELETE y una sola
  policy, FOR SELECT con `is_admin()` (`app_settings_admin_select`, `payment_settings_admin_select`),
  como `module_switches`. Las escriben `set_app_setting`, `update_payment_settings`,
  `update_payment_options` y `refresh_zone_daily_stats` (todas `SECURITY DEFINER`) y
  `service_role`. Sus disparadores (bitácora, motor de traducción, tarjeta en línea, `updated_at`)
  no cambian. Un comentario en cada tabla lo dice.
- **`anon`:** sin INSERT, UPDATE ni DELETE en ninguna tabla ni vista de `public` (el privilegio de
  tabla y, con él, el de cada columna); en la base del dueño cambió justo en las siete. SELECT se
  queda.
- **Privilegios por omisión:** `alter default privileges for role postgres in schema public revoke
  insert, update, delete on tables from anon`. Los de `supabase_admin` no se alcanzan desde
  `postgres` y solo rigen lo que crea la plataforma; los de las secuencias y el SELECT los cerró
  D106 (abajo).
- **`scripts/verificar-privilegios.mjs`** suma tres puertas: una tabla de `public` sin RLS (en
  producción la enciende el event trigger `ensure_rls`; la base local no lo tiene), una tabla que
  `anon` pueda escribir (de la tabla o de una columna; `ANON_WRITE_ALLOWED` vacía) y los privilegios
  por omisión de `postgres` con escritura para `anon`.
- Sin funciones nuevas ni firmas cambiadas: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Prueba: `verificar-reautenticacion-ajustes.sql` §6 (el dueño con la reautenticación fuerte, como
lo haría PostgREST, no inserta, cambia ni borra ninguna de las dos tablas, tampoco un texto en
`admin_mfa_required`: siete escrituras con `insufficient_privilege`; lee las dos y guarda por
`set_app_setting`; un cliente no las ve; sin la migración falla §6) y `verify:schema` (el dueño
recibe 42501 al PATCH de `app_settings` y al DELETE de `payment_settings`, y `set_app_setting`
sigue guardando; dos limpiezas que borraban con la sesión del dueño pasan a `service_role`,
citando D55). Sin la migración, `verify:privileges` falla en las siete tablas y en los privilegios
por omisión.

### `anon` no recibe nada por omisión: ni secuencias ni lectura sin policy (D106; F-374; migración `20261030170000`, §1 y §2)

D55 cerró la escritura de `anon` y dejó dos cosas. Los privilegios por omisión de `postgres` en
`public` le daban `anon=rwU` a cada secuencia nueva (las 11 de la base, todas de columnas
`identity always`) y SELECT a cada tabla nueva: `anon` tenía SELECT en 14 tablas, y en 8 ninguna
policy lo incluía a él ni a PUBLIC (`expenses`, `inventory_items`, `order_events`, `order_items`,
`profiles`, `purchases`, `receipt_cleanup_queue`, `recipes`), así que la RLS le daba cero filas y
el privilegio sobraba (F-374 lo vio en la cola de comprobantes). Una columna identity no exige
privilegio sobre su secuencia al rol que inserta (sonda con rollback del 3-nov) y `anon` no inserta
nada desde D55; nada lee esas 8 tablas con la clave pública (el panel y la cuenta del cliente lo
hacen con sesión, la carta pública no las incluye y el tiempo real escucha `orders` y
`panel_access_signals`).

- **Secuencias:** ninguna secuencia de `public` le da nada a `anon` ni a PUBLIC (un bucle sobre
  todas, sin las de extensiones) y `alter default privileges for role postgres in schema public
  revoke all on sequences from anon`. `authenticated` y `service_role` no cambian.
- **Lectura:** `anon` pierde SELECT (de la tabla y de cada columna) en toda tabla de `public` donde
  ninguna policy permisiva de lectura (SELECT o ALL) lo incluye a él o a PUBLIC; en la base del
  dueño, justo las 8. Las 6 de la carta (`menu_items`, `menu_categories`, `menu_item_allergens`,
  `menu_item_components`, `menu_item_models`, `component_allergens`) lo conservan. Y `alter default
  privileges for role postgres in schema public revoke select on tables from anon`: **una tabla que
  lea la web nace con su policy para `anon` y `grant select … to anon`** en la misma migración.
- **`scripts/verificar-privilegios.mjs`** suma tres puertas: una secuencia de `public` con algo para
  `anon`, una tabla que `anon` pueda leer sin una policy de lectura para él o para PUBLIC (sin lista
  de excepciones: la excepción es la propia policy) y los privilegios por omisión de `postgres` en
  `public` con SELECT en las tablas o algo en las secuencias para `anon`.
- Para `anon`, leer una de esas 8 tablas por PostgREST da 42501 en vez de «200 y cero filas», como
  `orders` desde D51. Sin funciones nuevas: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Prueba: `verificar-indices-rangos-y-permisos.sql` §1 (ninguna secuencia de `public` ni los
privilegios por omisión le dan algo a `anon`, tampoco una secuencia nueva, y `anon` no lee una) y §2
(ninguna tabla le da SELECT sin una policy de lectura, tampoco una nueva; las 8 le dan 42501 y
`authenticated` las sigue leyendo; la carta se sigue leyendo); sin la migración fallan las dos, y
mueren cinco mutantes (sin revocar las secuencias, sin su privilegio por omisión, sin el de las
tablas, revocando también donde hay policy y revocando también a `authenticated`). `verify:schema`
§1 pide desde D106 42501 a `anon` en 7 de esas tablas (antes «200 y cero filas»), citando la
decisión. Contra la base del dueño de hoy, `verify:privileges` falla con justo las 11 secuencias,
las 8 tablas y los dos privilegios por omisión; con la migración, en una sesión que se deshace, no
queda nada.

### CHECK de rango e índices de las claves foráneas (D105; F-359 y F-358; migración `20261030170000`, §3 y §4)

B4 y B5 de `docs/00` decían ✅ sin serlo: 123 de las 295 columnas numéricas no generadas de `public`
no tenían CHECK (F-359) y 158 de las 334 claves foráneas no tenían un índice que empezara por sus
columnas (F-358). Antes de escribir los CHECK se leyó, función por función, el código que escribe
cada columna, y se miraron en la base del dueño sus mínimos y máximos.

- **CHECK `<tabla>_<columna>_range`** en las 78 columnas con rango: la factura, la nota de crédito y
  sus líneas (montos, cantidades y precios `>= 0`, tarifa de 0 a 100, número de línea desde 1); la
  nómina (`payroll_slips`: días pagados de 0 a 31, lo ganado, lo que grava, la retención y los
  totales; `payroll_lines`: posición y cantidad); las liquidaciones (las dos remuneraciones, los
  totales, la base, la cantidad y la posición de cada línea); las utilidades y el salario digno
  (`profit_sharing_runs` y `profit_sharing_lines`: días, cargas, repartos, el tope y la
  compensación); `cash_alerts.amount`; `order_item_modifiers.price_delta` (el precio del extra o 0);
  `order_adjustments.service_share` (`order_service_share` o `greatest(…, 0)`); los contadores
  (`rate_limits.hits`, `push_subscriptions`, `online_payments.reverse_attempts`,
  `panel_access_signals.version` desde 1, `retention_runs`, `data_disclosures`,
  `authority_requests`); el orden de las listas (`sort_order` de ocho tablas, desde 0) y
  `journal_counters.fiscal_year` (de 2000 a 2100, como `asset_counts` y `asset_year_closes`). Entran
  NOT VALID y se validan con protección: una base con filas fuera de rango deja la restricción NOT
  VALID con un WARNING en vez de cortar la cadena (en la del dueño, todas quedan validadas).
- **Sin CHECK, con su porqué (D105):** lo que admite negativo por diseño (`payroll_slips.net` y
  `employee_terminations.net`; `payroll_slips.employer_cost` y `payroll_lines.amount`, por la
  liquidación de los décimos de D68; `cash_sessions.difference` y `float_gap`;
  `inventory_movements.total_cost`; `order_events.total`; `order_item_modifiers.quantity_delta`),
  las 11 identity, `online_payments.provider_tx_id` y, para el ciclo siguiente, las 24 de activos e
  impuesto diferido.
- **Índice `<tabla>_<columnas>_idx`** en cada clave foránea de `public` que no tenga uno que empiece
  por sus columnas, salvo las `tenant_id → tenants` (un solo negocio por base, que nadie borra): la
  regla se aplica sobre el catálogo al migrar (102 en la base del dueño, listados en la cabecera de
  la migración; también alcanza las del lote 2a). Sin `concurrently`, dentro de la transacción.
- En el editor de un plato, el campo «Orden» lleva `min={0}`, como los demás números del editor: un
  número negativo ahora lo rechaza la base (23514, «Alguno de los datos no cumple las reglas…»).

Prueba: `verificar-indices-rangos-y-permisos.sql` §3 (cada uno de los 78 CHECK es el de D105 y está
validado, comparado con el mismo CHECK sobre una columna del mismo tipo; ninguna otra columna
numérica queda sin CHECK y sin su porqué; un valor fuera de rango no entra en las tablas con filas,
también sin disparadores) y §4 (ninguna clave foránea sin índice, salvo `tenant_id`; los de F-358,
con su nombre). Sin la migración fallan las dos; mueren seis mutantes. Ensayo con rollback sobre la
base del dueño (3-nov): las 93 suites que se pueden preparar, iguales con y sin la migración salvo la
nueva, y la base igual antes y después.

### Finanzas: cada cifra cuadra con la base (D119; lote 6, frente r2; migraciones `20261104140000` y `20261104145000`)

La revisión de Finanzas del 4-nov armó un escenario de 16 pedidos (octubre y noviembre de 2026,
con IVA general) en ensayos con rollback y comparó cada cifra con el cálculo a mano. Solo cambia
lo que se lee; las tres funciones de la API conservan `revoke … from public, anon` y
`grant … to authenticated` (guardia `finance_guard`), y la interna, `revoke … from public, anon,
authenticated`.

- **`finance_vat_between` v3** = v2 (`20261016070000:954`) con el envío a la tarifa general **sin**
  la de turismo, como la factura (`order_tax_lines`). Con el registro de turismo y una tarifa de
  turismo vigente, un domicilio de 10,00 + 2,00 daba 0,89 de IVA en Finanzas y 1,00 en la factura.
- **`finance_pnl` v10** = v9 (`20261103124000:114`) con el costo de ventas (movimientos `venta` y
  `devolucion`) por la fecha de la venta del pedido (`order_sale_at`) y, sin pedido, por la del
  movimiento. Devolver en noviembre un pedido de octubre lo sacaba de las ventas de octubre, pero su
  costo se quedaba ahí y la devolución bajaba el costo de noviembre. La devolución sale del mes de la
  venta al costo de su venta (la última `venta` de ese pedido e insumo, la regla de
  `inventory_apply`); lo que volvió de más o de menos (`order_void_waste` y `order_remove_item`
  devuelven al promedio del día antes de la merma) queda en el mes de la devolución (la CTE
  `cogs_parts`, materializada una vez para todos los meses).
- **`finance_cashflow` v8** = v7 (`20261029290000:263`): cada gasto del restaurante se reparte por
  día con lo acumulado en su mes (desde el primer día del rango) menos lo acumulado hasta el día
  anterior, así el mes suma lo de `expense_amount_between` (100 al mes daba 99,90 en noviembre y
  100,13 en octubre); el ritmo diario es el neto **sin** esos gastos (van enteros en el por pagar;
  antes se restaban dos veces en el saldo proyectado) y `trend_days` dice cuántos días promedia.
- **`finance_losses` v2** = v1 (`20261016080000:28`) con lo devuelto sin el 10 % de servicio
  (`amount − service_share`), en el tipo, el plato, el motivo y los errores por turno, como el flujo
  de caja (D73).

Prueba: `verificar-finanzas.sql` §21 (a: con turismo, el IVA del 12-jun es el de la factura de O3,
0,94; b: un pedido de junio devuelto hoy deja junio en 51,50 y 12,50 de costo, y el costo del mes en
curso no baja; c: un gasto de 100 al mes da 100,00 en el flujo de junio y de julio y 50,00 en la
quincena, lo de `expense_amount_between`; d: el ritmo de junio es −0,20 en 28 días, sin el arriendo,
y con tres días promedia tres; f: un pedido de junio anulado hoy con merma después de que el
promedio subió a 4,00 deja junio en 51,50 y 12,50 de costo, y el mes en curso baja 1,50 de costo y
suma 4,00 de merma) y `verificar-perdidas-reporte.sql` §4 (un plato quitado de 11,00 con
1,00 de servicio: 10,00 en las cuatro cifras). Sin la migración fallan los seis bloques (ensayo con
rollback del 4-nov sobre la base del dueño). `finanzas-cada-cifra-sql.test.ts` cuida que cada
función sea la anterior con su cambio y nada más, con sus permisos; como pide D83,
`estados-claros-sql.test.ts` pasa a fijar el lugar de la v9 de `finance_pnl` en la cadena. En
`verificar-sembrador-finanzas.sql`, la fórmula del costo de ventas (§1) y la de lo devuelto (§4)
siguen la regla nueva (D119).

La segunda migración (`20261104145000`) lleva Platos sin IVA, como toda utilidad desde D72:

- **`finance_sale_tax_lines(desde, hasta)`** (nueva, interna: `revoke … from public, anon,
  authenticated`; `SECURITY DEFINER` con `search_path`): cada línea vendida del rango y el envío de
  cada pedido (`order_item_id` null), con lo cobrado (`amount`), su base sin IVA y su IVA con la regla
  de la factura; son las CTE de `finance_vat_between` v3, línea por línea.
- **`finance_vat_between` v4**: la suma por día de `finance_sale_tax_lines` (la misma cifra; la regla,
  en un solo lugar).
- **`finance_dish_margin` v5** = v4 (`20261027240000:1298`) con `price_ex_vat` (el precio entre
  1 + la tarifa de hoy del local principal, como `inventory_production_possible`) y `revenue_ex_vat`
  (lo de cada línea menos su IVA: las ventas netas de Resultados); el margen, su % y la contribución
  salen de esas dos. `price` y `revenue` siguen con IVA. El costo sigue siendo el de la receta al
  costo promedio de hoy.

Prueba: `verificar-finanzas.sql` §21e (con IVA general, 8,70 de precio sin IVA, 6,20 de margen,
71,3 %, 43,47 vendidos sin IVA, que con el envío sin IVA dan las ventas netas de Resultados, 44,77, y
30,97 de contribución; `finance_vat_between` es la suma de las líneas) y §2, que desde D119 espera
las cifras sin IVA con la tarifa vigente (en RIMPE, las de siempre). Sin la migración fallan §2 (en
cualquier régimen, porque falta `price_ex_vat`) y §21e. En `verificar-recetas-variantes.sql` §3 la
contribución sale de `revenue_ex_vat`, y la prueba falla si falta (`is distinct from` y la clave
no nula). `finanzas-cada-cifra-sql.test.ts` cuida la cadena y los
permisos; la función nueva está en `scripts/funciones-publicas.json` y en la matriz §4b.

### Las sucursales, bien separadas (D116; lote 5; migración `20261104110000`)

`module_sucursales` está encendido en la base del dueño y Gerencia → Sucursales ya deja abrir
otra; la revisión del frente (ensayos con rollback con una segunda sucursal y una segunda entidad)
encontró lo que todavía se mezclaba entre sucursales. Hoy la base del dueño tiene una sola sucursal
y ningún empleado: casi todo era latente.

- **`my_order_branches()`** (nueva; `authenticated`; el cliente recibe `forbidden`): `branches`, las
  sucursales abiertas donde la sesión registra pedidos (el dueño, todas; el personal, las de
  `permission_branches('orders.create')`), con `table_count`, `service_charge_pct` y
  `final_consumer_cap`, la principal primero; y `history`, el id y el nombre de las del historial
  de Gerencia → Órdenes: las mismas que deja leer la vista `order_history` (el dueño, todas; el
  personal, las de `permission_branches('orders.history')`; `orders.view` no abre el historial), en
  cualquier estado. Solo lectura; la llaman el dueño, `orders.create` u `orders.history`. «Nueva
  orden» la usa para elegir la sucursal y manda ese `branch_id` a `create_order`,
  `create_reservation` y `quote_service_charge` (antes no mandaba ninguno: todo iba a la
  principal, y quien tenía `orders.create` solo en otra recibía `forbidden`); Gerencia → Órdenes,
  `history` para mostrar y filtrar la sucursal (con `orders.view` en otra sucursal, ese filtro
  habría ofrecido una sucursal que la vista no le muestra).
- **`get_guided_config()` v3:** cada sucursal trae su `service_charge_pct` y su
  `final_consumer_cap` (la v2 solo daba los de la principal, por `get_payment_options`). La web los
  usa para la sucursal elegida en mesa, retiro y reserva; a domicilio rige el de la principal.
  `get_payment_options` no cambia de firma (D116, «Descartado»).
- **`save_branch` v5:** con `module_facturacion` encendido, no crea una sucursal abierta (nace «por
  abrir»), ni la abre, ni le da la web, ni la cambia de entidad estando abierta sin lo que su
  factura necesita: el RUC y el emisor de su entidad, su establecimiento y el punto de emisión
  (`01`, del ambiente del emisor) de cada caja «pos» activa y, si recibe la web, de su caja «Web»
  (`branch_invoicing_gap(p_branch, p_entity, p_web)`, interna; lo que busca `prepare_invoice`).
  Pasar a `closed`, `temporarily_closed` o `planned` no se puede con reservas abiertas, pedidos sin
  terminar o sin cobrar (sin `reservation_account_id`, que cuentan con su reserva) o turnos de caja
  abiertos en ella: `invalid_state` con `open_reservations`, `open_orders` y `open_shifts`. Mover
  de entidad con un código de establecimiento que ya existe en la de destino responde `duplicate`
  antes de la reautenticación, y el `update` captura `unique_violation`. **Queda abierto** (D116,
  «Pendiente»): la regla se revisa al abrir, al dar la web y al mover; `save_cash_register` sigue
  creando o activando una caja «pos» en una sucursal ya abierta sin su punto de emisión, y
  encender Facturación con sucursales abiertas tampoco la revisa. Exigirla en
  `save_cash_register` dejaría sin salida al panel: Gerencia → Sucursales crea cada caja activa
  (`RegisterChips.tsx`) y Configuración → Facturación solo lista las cajas activas
  (`lib/sri.ts`), y el punto de emisión se carga sobre una caja que ya existe. Mientras tanto, la
  venta de esa caja responde en `prepare_invoice` «La caja de este pedido no tiene punto de
  emisión» y queda sin comprobante.
- **`review_cash_session`:** el `update` pide además `has_permission('finance.view', branch_id)`
  (como `cash_sessions_select`, F-158): un turno de otra sucursal es `not_found`.
  **`review_cash_alert`:** `has_tenant_permission('finance.view')`, como `cash_alerts_select`.
- **`acct_inventory_day_target` v4:** cada salida de un pedido va a la sucursal del pedido si es de
  la entidad de la principal; lo que no tiene pedido (los ajustes) y lo de una sucursal de otra
  entidad, a la principal, como en la v3. `food_inventory` sale de la principal por la suma (cada
  sucursal se redondea aparte; el asiento cuadra). El `state` (`cogs`, `loss`, `method`) no cambia
  de forma. Con una sola sucursal, las líneas son las de la v3.
- **`employee_hours_detail` v3:** el ámbito de feriados (`holiday_scope`) se toma cada día con
  `employee_branch_on(p_employee, v_day)` (antes, uno solo con `employees.branch_id`, la de hoy);
  el día siguiente de una marcación que pasa la medianoche se mide en el mismo lugar.
  **`calculate_payroll` v3:** las regiones del décimo cuarto, los feriados locales que guarda en
  `params` y sus avisos (lista que falta, F-297 sin cantón y Galápagos) salen de
  **`payroll_month_branches(p_tenant, p_from, p_to)`** (interna), las sucursales donde estuvo el
  personal en el mes, día por día con su historia.
- **`order_history`:** suma `branch_id` y `branch_name` al final (`create or replace view` solo
  agrega columnas); vuelve a quedar de solo lectura (`revoke all … from public, anon,
  authenticated`; `grant select … to authenticated`).
- `funciones-publicas.json`, la matriz §4b de `verificar-esquema.mjs` y `lib/database.types.ts`
  suman las tres funciones nuevas y las dos columnas de la vista.

Prueba: `verificar-sucursales-separadas.sql` (1, «Nueva orden» tiene las sucursales de
`orders.create`, la cotización sale con la sucursal y el historial de quien tiene `orders.history`
en la principal y `orders.view` en otra es solo la principal; 2, la web da el servicio y el tope de cada
sucursal; 3, con Facturación encendida no se abre sin establecimiento ni puntos de emisión ni
recibe la web sin el de su caja «Web»; 4, no se cierra con una reserva, un pedido o un turno
abiertos; 5, mover con el código ya usado da `duplicate`; 6, revisar un turno o una alerta pide el
permiso donde está la fila; 7, el costo de ventas va a la sucursal del pedido dentro de la entidad
del stock; 8, el 7-dic en la matriz es descanso obligatorio para quien hoy está en otra sucursal,
y su nómina de diciembre guarda `local_holidays@EC-sierra-quito` y no avisa que la otra sucursal
no tiene cantón); sin la migración fallan los ocho. Sobre la migración, con `calculate_payroll`
v2 falla solo el 8 (en 8c), y con un historial que sumara `orders.view`, solo el 1. `tests/unit/sucursales-separadas-sql.test.ts` cuida que cada
función copiada sea la anterior con su cambio. Cuatro pruebas existentes cambian citando D116
(`verificar-cajas-y-arbol.sql` §5, `verificar-reautenticacion-ajustes.sql` §4,
`verificar-ordenes-historial.sql` §3 y, al integrar el lote 5, `verificar-pedido-guiado.sql` §6). Ensayo con rollback sobre la base del dueño (4-nov): con y
sin la migración dan lo mismo `verificar-cajas-y-arbol`, `verificar-reautenticacion-ajustes`,
`verificar-sucursal-por-fila`, `verificar-nomina-revision`, `verificar-ordenes-historial`,
`verificar-caja-supervision`, `verificar-rol-general`, `verificar-perdidas`,
`verificar-inventario`, `verificar-anular`, `verificar-ajustes`,
`verificar-activos`, `verificar-sembrador-contabilidad`, `verificar-contabilidad` y
`verificar-rrhh` (esta, con la principal sin cantón, como en una base nueva). `verificar-pedido-guiado` y `verificar-decisiones-del-flujo` se detienen igual con y
sin ella por los datos de la base del dueño (stock y turno de caja): sus bloques siguientes no se
ensayaron; los cubre la corrida sobre una base nueva. Al integrar el lote 5 se ensayaron bloque por bloque
(sin `ON_ERROR_STOP`): el §6f de `verificar-pedido-guiado` fallaba solo con la migración (con
Facturación encendida, como en la base del dueño, dar la web a otra sucursal pide el punto de
emisión de su caja «Web») y el §6 apaga Facturación en su bloque, como `verificar-cajas-y-arbol`
§5; los demás bloques dan lo mismo con y sin ella.

### El stock por sucursal (D117; lote 6; migraciones `20261104120000` y `20261104125000`)

Hasta D116 había una sola cantidad por insumo para todo el negocio (D-2 de `docs/29`): una venta
en una sucursal descontaba del stock de todas y una sucursal de otro RUC vendía lo que había
comprado la principal. Desde D117 cada sucursal lleva su stock y su costo promedio. Con una sola
sucursal todo da exactamente lo de antes (ensayo con y sin las dos migraciones, el 4-nov).

**Migración A (`20261104120000`, los saldos y lo que los mueve).**
- **`inventory_stock`** (nueva, ver Tablas), con RLS y lectura por la sucursal de la fila. El
  stock de hoy pasa entero a la principal (`insert … select … on conflict do nothing`), solo
  para el insumo que todavía no tiene ningún saldo: aplicada otra vez, un insumo con stock solo en
  otra sucursal no recibe su total de nuevo en la principal (lo duplicaría).
- **`inventory_movements.branch_id`** (obligatoria; default `default_branch_id()`, que Postgres
  evalúa una vez: no reescribe la tabla ni pasa por `trg_inventory_movements_immutable`; todo el
  historial queda en la principal) y **`transfer_id`** (une las dos patas de un traslado; CHECK
  `(kind = 'traslado') = (transfer_id is not null)`); `kind` suma `traslado`. La policy
  `inventory_movements_read` pasa a la sucursal de la fila (`inventory_view_branches()`). Índices
  `(branch_id, inventory_item_id, at desc, id desc)` y `(transfer_id)`.
- **`purchases.branch_id`** (obligatoria; default la principal).
- **`inventory_apply` v4** (10 argumentos; la firma de 8 se borra y las llamadas de 8 siguen
  resolviendo): bloquea el insumo (el orden global de F-16a) y después su fila de la sucursal,
  aplica las fórmulas de la v3 al saldo y al promedio de esa sucursal, escribe la caché del total
  (Σ cantidades y Σ q·promedio / Σ q; en 0, el promedio de la sucursal que se movió) bajo
  `ojo.stock_cache` y anota la sucursal en el movimiento (`balance_after` y `avg_cost_after` son
  los de la sucursal). Sin `p_branch` (mantenimiento y pruebas), la del pedido, la de la compra o la
  principal. Un `traslado` entra exactamente a su costo, aunque sea 0. No inventa saldos: lo que
  se carga sin disparadores (una semilla en modo replica) siembra también sus filas de
  `inventory_stock`. **`inventory_branch_quantity(p_item, p_branch)`** (interna) da el saldo de una
  sucursal; quien decide con él bloquea el insumo **en una sentencia propia** y lo lee en la
  siguiente (la sentencia que espera un bloqueo solo refresca la fila bloqueada, no
  `inventory_stock`: leería el saldo de antes de la venta que se confirmó mientras esperaba).
- **`inventory_item_lifecycle` v2:** el alta con stock deja su fila y su apertura en la principal.
  **`inventory_stock_cache_sync`** (disparador nuevo `after update of quantity, avg_cost` de
  `inventory_items`): un cambio del total hecho con `ojo.stock_move` fuera de `inventory_apply`
  (las semillas y las suites) se aplica a la principal; si el total no cubre lo de las demás,
  `check_violation`.
- **`create_order` v30:** lee y descuenta el stock de la sucursal del pedido (la receta es la misma
  en todas) y, al agregar platos, la sucursal es la de la orden (no la que diga `p_order`).
- **Lo demás de un pedido, en su sucursal:** `order_status_guard` v7 (cancelar, reactivar, la
  reserva al empezar en la cocina), `reservation_defer_stock` v2, `restore_stock_on_delete` v3,
  `order_take_stock` v2 (cortesías y platos rehechos), `order_void_waste` v3 y
  `order_remove_item` v5 (la devolución previa a la merma, al promedio de la sucursal del pedido).
- **Compras:** `register_purchase` v7 (`p.branch_id`, del negocio y no cerrada; el permiso
  `expenses.manage` o `inventory.manage` en esa sucursal; la del hogar, la principal),
  `void_purchase` v4 (el permiso y el saldo, en la sucursal de la compra) y `delete_purchase` v3
  (las dos bloquean el insumo con `perform … for update` y leen el saldo después).
- **`adjust_stock` v3:** `p.branch_id` (por omisión, la principal; no cerrada), el permiso allí, la
  diferencia contra su saldo y el insumo bloqueado **antes** de leerlo, en otra sentencia (parte 19:
  una venta que se cruzaba dejaba otra cifra que la contada). **`set_stock_minimum(p)`** (nueva,
  `authenticated`): el mínimo propio de una sucursal, de 0 a menos de 10^9 (`numeric(12,3)`) y en
  una sucursal no cerrada, validado antes de guardar (`invalid_input`);
  `inventory_items.branch_minimum_set` en la bitácora.
- **`transfer_stock(p)`** (nueva, `authenticated`): `{item, from_branch, to_branch, quantity,
  reason}`; el dueño o `inventory.manage` en las dos; misma entidad legal (si no, `invalid_state`:
  es una venta entre empresas); destino no cerrado; motivo de 3 a 300; sale del origen a su
  promedio y entra al destino con ese costo (dos movimientos `traslado` con el mismo
  `transfer_id`); `inventory_items.transferred` en la bitácora; `{ok, transfer_id, from_balance,
  to_balance, unit_cost}`.
- **`save_branch` v6:** no pasa a «cerrada» con stock (`invalid_state` con `stocked_items`).

**Migración B (`20261104125000`, las lecturas y los libros).**
- **Agotado por sucursal:** `menu_portions_compute(p_branch)` (la regla; la firma sin argumentos
  queda y le pasa `null`, el total), `menu_sold_out()` v2 (`sold_out`, la principal, más
  `by_branch` de las abiertas con pedidos de la web; `menu_sold_out_ids`, interna) y
  `menu_portions_available()` v4 (`portions`, la principal, más `by_branch` donde la sesión
  registra pedidos; `menu_portions_map`, interna). Las firmas públicas no cambian.
- **`inventory_production_possible(p_weeks, p_branch)`** y **`inventory_coverage_rows(p_weeks,
  p_branch)`** (las firmas de un argumento quedan y pasan `null`, «todas»): con sucursal, su
  stock, sus pedidos, su mínimo y (la producción) el IVA de su entidad; sin ella, «todas». La
  compra sugerida de «todas» es la suma de lo que le falta a cada sucursal abierta.
- **`inventory_valuation` v4** (Σ cantidad × promedio de cada sucursal que la sesión ve, más
  `branches`) e **`inventory_movements_list` v4** (`p.branch`; cada fila con `branch_id`,
  `branch` y `transfer_id`; acepta `traslado`).
- **`my_inventory_branches()`** y **`inventory_branch_stock(p)`** (nuevas, `authenticated`): las
  sucursales del selector de Inventario y el catálogo con lo de una sucursal (la pantalla lo usa con
  dos o más sucursales a la vista y siempre para quien no ve todo el negocio: `inventory_items` solo
  la lee quien tiene el permiso en todo el negocio).
- **`my_purchase_branches()`** (nueva, `authenticated`): las sucursales de «Nueva compra», `{ok,
  branches: [{id, name, is_default}]}`: las no cerradas donde la sesión tiene `expenses.manage` o
  `inventory.manage` (el dueño, todas), la regla de `register_purchase` v7, que la vuelve a validar.
  Con dos o más, Gastos → Stock deja elegir a cuál entra la compra; con una, va a esa.
- **Los libros:** `acct_inventory_day_target` v5 (un origen por día y por entidad: `YYYY-MM-DD`
  para la de la principal, como siempre, y `YYYY-MM-DD:<entidad>` para otra; el costo va a la
  sucursal del pedido si es de la misma entidad que la del movimiento y, si no, a la del
  movimiento; `food_inventory` por sucursal del movimiento; el traslado suma 0 en la entidad),
  `acct_generate_core` v10 (enumera esos orígenes y cuenta los traslados) y
  `acct_purchase_target` v3 (la compra en su sucursal y en la entidad de esa sucursal; la v4 de
  D120 se arma sobre ella, D121). Con el historial (todo en la principal) dan los asientos de
  antes.
- `funciones-publicas.json`, la matriz §4b de `verificar-esquema.mjs` y `lib/database.types.ts`
  suman lo nuevo (los tipos salieron del generador de la CLI, pg-meta v0.100.0, con las dos
  migraciones aplicadas dentro de una transacción que se deshizo; sin ellas, el mismo generador da
  byte a byte el archivo de antes).

Prueba: `verificar-stock-por-sucursal.sql` (0, la migración; 1, con una sucursal, las cifras de la
v3 y el asiento de la v4; 2, cada sucursal vende, compra, ajusta y anula sobre su stock y el
traslado conserva el total; 3, agotado, porciones, valoración, libro, producción y compra
sugerida por sucursal; 4, el asiento por sucursal y por entidad; 5, las reglas del traslado; 6,
los permisos y la RLS por sucursal; 7, no se cierra con stock; 8, la puerta de mantenimiento; 9,
el mínimo de una sucursal y las sucursales de «Nueva compra»); sin las migraciones falla en el 0, y
con un `create_order` que lee el total o un traslado sin la regla de la entidad falla el 2 o el 5.
`verificar-bloqueo-stock.mjs` suma dos sesiones: un ajuste a lo contado mientras se confirma una
venta deja lo contado (ensayado en un Postgres desechable con las funciones reales: leyendo el
saldo en la misma sentencia que bloquea quedaba 9; bloqueando y leyendo después, 10); su siembra
sin disparadores pone también los saldos de la principal. `tests/unit/stock-por-sucursal-sql.test.ts`
cuida que cada función copiada sea la anterior con su cambio. Cambian, citando D117,
`verificar-pedido-guiado.sql` §1 y `verificar-domicilio-cercano.sql` (la sucursal nueva recibe el
stock de la Limonada: una nueva empieza en 0) y las unitarias que fijaban la vigente (pasan a su
lugar en la cadena). Ensayo con rollback sobre la base del dueño (4-nov), una sesión por suite:
con las migraciones pasan, entre otras, `verificar-inventario`, `verificar-anular`,
`verificar-ajustes`, `verificar-perdidas`, `verificar-finanzas`, `verificar-cancelar`,
`verificar-quitar`, `verificar-registrada-por-error`, `verificar-contabilidad`,
`verificar-permisos-finanzas-inventario`, `verificar-sucursales-separadas`,
`verificar-produccion-posible`, `verificar-compra-en-piezas` y `verificar-pedidos-vencidos`.

### Con Envíos encendido, un domicilio sale por el despacho (D118 §1; lote 6; migraciones `20261104130000` y `20261104136000`)

La revisión del frente de órdenes (ensayo J3 con rollback sobre la base del dueño) encontró que,
con `module_envios` encendido, el Encargado de caja pasaba un domicilio de «Preparando» a «En
camino» con el botón de cocina: la página solo le daba el contexto del despacho al dueño, así que
su tarjeta seguía ofreciendo «Enviar con motorizado» (el PATCH). El domicilio salía sin viaje y
después nadie lo registraba: `dispatch_order` respondía `invalid_state` (el pedido ya no estaba en
«nueva» ni «preparando»), `mark_driver_paid` `not_found` y `delivery_costs` no contaba el envío ni
lo cobrado por él.

- **`orders_action_guard` v12:** la v11 (`20261030110000`) con un bloque antes del de D52: por la
  API, con `module_envios` encendido, un domicilio no pasa de `preparando` a `motorizado`, tampoco
  el dueño (**P0001**: «Con Envíos asistidos encendido, un domicilio sale a «En camino» con el panel
  de envío del administrador, que registra el motorizado y el costo.»). `dispatch_order` es
  `SECURITY DEFINER` y el guardián no la mira: el despacho sigue igual. Con Envíos apagado nada
  cambia, y los saltos a `motorizado` desde otro estado siguen con el texto de D52. El interruptor
  se lee con `get_module_switches()`, que `authenticated` ya ejecuta: `is_module_enabled` es interna
  y el guardián es `SECURITY INVOKER`. El disparador y los permisos no cambian.
- **`orders_birth_guard` v2** (migración `20261104136000`, de la verificación del frente): el
  guardián solo mira los UPDATE, y `create_order` (`SECURITY DEFINER`) acepta del dueño y del
  personal con `orders.create` el estado inicial: con Envíos encendido, el Encargado de caja creaba
  por la API un domicilio que nacía en «motorizado» o «entregado», sin viaje, y después
  `dispatch_order` ya no lo registraba. La v2 es la v1 (D51) con un bloque al final: con
  `module_envios` encendido, un domicilio que registra la sesión que llama (`created_by =
  auth.uid()`, lo que `create_order` pone justo cuando acepta el estado) no nace en `motorizado`,
  `retirada` (de ahí pasa a `entregado` por la API) ni `entregado`: **P0001** «Con Envíos asistidos
  encendido, un domicilio nace «Nueva» o «Preparando»: sale a «En camino» con el panel de envío del
  administrador, que registra el motorizado y el costo.». `create_order` no cambia (el frente de
  stock por sucursal la redefine): lo atrapa con su `when others` y responde `internal_error`, sin
  crear el pedido ni descontar nada; el panel siempre lo manda en «Preparando». Sin sesión, sin
  autor (las ventas históricas que siembran algunas suites con la sesión del dueño puesta) o con
  Envíos apagado, nada cambia. El disparador y los permisos no cambian.
- **La tarjeta:** la página lee el interruptor para todos (`loadDispatchState`, `lib/dispatch.ts`)
  y el botón de cocina sale de `cardKitchenStep` (`order-card-meta.ts`): con Envíos encendido, un
  domicilio en «Preparando» no lo tiene. El dueño ve el panel de envío; el personal, el aviso
  `admin.dispatch.owner_only`. Si el panel del dueño no se pudo leer (los motorizados),
  `dispatchState` lo marca `degraded` y `dispatchView` le muestra el error de carga
  (`admin.dispatch.load_failed`), no el aviso del personal.

Prueba: `verificar-envio-por-el-despacho.sql` (1, con Envíos encendido ni la caja ni el dueño lo
pasan a «En camino» por la API, sin cambio, evento ni viaje, y desde «Nueva» sigue el texto de D52;
2, el dueño despacha, la caja lo entrega, el pago al motorizado se registra y `delivery_costs`
cuenta el viaje y lo cobrado; 3, con Envíos apagado la caja lo pasa a «En camino» con el botón; 4,
los otros tipos siguen su paso y un PATCH sin cambio de estado pasa; 5, con Envíos encendido ni la
caja ni el dueño crean con `create_order` un domicilio en camino, listo ni entregado, el disparador
lo frena con su texto, y siguen nacer «Nueva» o «Preparando», otro tipo en la cocina, la semilla
sin sesión o sin autor y, con Envíos apagado, el domicilio en camino); sin `20261104130000` falla
el 1 y sin `20261104136000` el 5. Mueren dos mutantes del guardián (el interruptor leído al revés y
la regla solo para el dueño) y cuatro del disparador (sin «retirada», sin el interruptor, solo con
`auth.uid()` y solo con `created_by`). `tests/unit/envio-por-el-despacho.test.ts` cuida que la v12
sea la v11 con su bloque, que la tarjeta use el interruptor para todos y lo que muestra
(`dispatchState`, `dispatchView`); `tests/unit/domicilio-no-nace-en-camino.test.ts`, que la v2 del
disparador sea la v1 con su bloque; e2e en `envios.spec.ts` con una cuenta del Encargado de caja.
`verificar-columnas-protegidas.sql` §8 apaga Envíos dentro de su transacción (su tabla es la de
Envíos apagado; la base del dueño lo tiene encendido) y `orden-de-la-cocina.test.ts` fija el lugar
de la v11 en la cadena (D83), las dos citando D118. Ensayo con rollback sobre la base del dueño
(4-nov, bloque por bloque y sin `ON_ERROR_STOP`): con y sin la migración dan lo mismo
`verificar-columnas-protegidas` (con su §8 nuevo), `verificar-domicilio-no-vuelve`,
`verificar-plazo-motorizados`, `verificar-cancelar`, `verificar-decisiones-del-flujo` y
`verificar-reservas` (estas dos fallan igual con y sin ella por los datos de la base del dueño: el
turno de caja y la cuenta bancaria del anticipo). Con `20261104136000` (y las dos de D118 ya en la
transacción), dan lo mismo con y sin ella esas seis y también `verificar-contabilidad`,
`verificar-finanzas`, `verificar-finanzas-calor`, `verificar-factura-reemitida`,
`verificar-ordenes-historial`, `verificar-ajustes`, `verificar-auditoria-dinero`,
`verificar-reautenticacion-pedidos`, `verificar-domicilio-cercano` (estas dos últimas con los
mismos errores de datos de la base del dueño), `verificar-agregar-platos-ticket`,
`verificar-pedidos-vencidos`, `verificar-sucursales-separadas` y `verificar-pedidos-del-negocio`.

### Una salida mayor que lo que el turno debería tener se autoriza (D118 §2; lote 6; migraciones `20261104135000` y `20261104137000`)

`register_cash_movement` v3 (F-137) revisaba el monto (mayor que 0, hasta 100000) y el umbral de
aprobación, también sumado con las salidas y los retiros del turno, pero no lo comparaba con lo que el
turno debería tener: con 42,00 esperados, un retiro de 45 pasaba sin autorización y `cash_expected`
quedaba en -3,00 (ensayo I5 del revisor del lote 6). El conteo es ciego y la pantalla manda el monto
sin tope.

- **`register_cash_movement` v4:** la v3 con un bloque después de la suma de F-137, con el turno ya
  bloqueado: una salida o un retiro que no pide autorización por el umbral y que dejaría
  `cash_expected(turno)` bajo 0 la pide (`needs_approval`). No se rechaza: el cajón puede tener
  efectivo sin registrar; lo decide quien autoriza (`decide_cash_movement`).
  Mientras espera, `cash_expected` no lo cuenta, como a toda salida por autorizar. La respuesta no
  dice cuánto hay (`summed` sigue en false); la bitácora suma `over_expected`. Las entradas y las
  devoluciones no cambian; los permisos tampoco. Desde aquí tiene comentario.
- **La pantalla del turno:** `admin.management.cash.approval_hint` lo dice, sin el monto.
- **`my_cash_context` v4** (migración `20261104137000`, de la verificación del frente: quien
  autoriza no sabía por qué se le pedía): la v3 (F-154, `20261027290000`) con un dato más en cada
  fila de `approvals`, `over_expected`: true si es una salida o un retiro que, autorizado ahora,
  dejaría `cash_expected(turno)` bajo 0. Se calcula al leer (cuenta lo que entró y salió después
  de registrarlo). La lista solo la recibe quien tiene `cash.supervise` en esa sucursal y nunca
  trae lo de quien llama: la caja sigue sin el dato ni lo esperado. `ApprovalsPanel` lo dice con
  `admin.management.cash.approval_over_expected`. Los permisos no cambian; desde aquí tiene
  comentario.

Prueba: `verificar-caja-retiros.sql` §3 (con 20 de fondo, un retiro de 15 no pide nada; una salida
de 10 pide autorización sin decir cuánto hay, lo esperado sigue en 5 y la bitácora anota
`over_expected`; desde la verificación, un retiro de 6 también la pide; hasta 0 y las entradas, no;
autorizada por el dueño, cuenta) y §4 (con 60 de fondo y cuatro movimientos por autorizar, quien
autoriza ve `over_expected` en la salida de 61 y no en el retiro de 55, la salida de 60, que deja
justo 0, ni la entrada de 70; autorizado el retiro, la de 60 también; la caja no recibe el dato).
Sin `20261104135000` falla el §3 y sin `20261104137000` el §4. Mueren cinco mutantes: `<=` en vez de
`<` y la regla también para las entradas (en las dos funciones) y la regla solo para las salidas
(el retiro del §3). `tests/unit/salida-mayor-que-la-caja.test.ts` y
`tests/unit/quien-autoriza-ve-la-caja.test.ts` cuidan que cada versión sea la anterior con su
cambio. Ensayo con rollback sobre la base del dueño (4-nov): con y sin las migraciones dan lo mismo
`verificar-caja-supervision`, `verificar-mesa-al-turno-siguiente`, `verificar-cancelar`,
`verificar-cajas-y-arbol` y `verificar-caja-cuenta-eliminada`.

### Solo la compra que sumó al stock entra al inventario de los libros (D120; lote 6; migración `20261104150000`)

La revisión de Contabilidad con la carta real (4-nov) encontró que, con el método perpetuo, una
compra ligada a un insumo sin «Sumar automáticamente al inventario» (`register_purchase` guarda
el `inventory_item_id` con `stock_applied = false`, D89) iba a «Inventario de alimentos y
bebidas» (1.1.06) aunque al stock no entrara nada. El costo de ventas del día
(`acct_inventory_day_target`) solo saca lo que salió del stock, así que ese monto se quedaba en
el activo para siempre, y Finanzas lo restaba como gasto (`finance_pnl`, `purchases_expensed`:
`stock_applied` ≠ true; `docs/38` §2).

- **`acct_purchase_target` v4** (interna; `revoke … from public, anon, authenticated`): la v3 de
  D117 (la compra en su sucursal y en la entidad de esa sucursal) con un solo cambio,
  `food_inventory` solo con el método perpetuo, un insumo y `stock_applied is true`; al integrar
  el lote 6 se armó sobre la v3 con una fusión a tres vías (D121). Lo demás va a la cuenta elegida
  o a `cost_of_sales_food` (5.1.01), como antes. Una compra anterior a
  H05 (`stock_applied` NULL) cuenta como no sumada, igual que en Finanzas. El `state` (`item`,
  `total`, `method`) no cambia de forma.
- **Lo ya aprobado no se toca:** si una compra así ya estaba aprobada en 1.1.06, la
  reclasificación (5.1.01 al debe y 1.1.06 al haber) nace en borrador en la siguiente generación
  que cubra el día de la compra o el de su registro (`acct_generate_core` v10 de D117, como la v9,
  elige las compras por `purchased_at` o `created_at`): al generar ese mes desde Contabilidad → Resumen o al cerrarlo
  (`acct_before_close`, solo el mes que se cierra). La tarea diaria (`acct_generate_scheduled`)
  genera desde su última corrida menos un día, así que sola no la ve. Va con la fecha de la
  compra; si ese mes ya cerró, ese rango se genera a mano y va al primer día abierto con su aviso
  (`acct_sync_source` v2, D102). Antes de aplicarla en producción, la consulta de solo lectura de
  D120 (`docs/09`) dice qué meses generar. Sin tablas, columnas ni datos nuevos. En la base local
  del dueño no cambia nada: 0 compras.

Prueba: `verificar-contabilidad.sql` §18 (perpetuo, marzo de 2025: 10 kg a 2,00 que suman, 5 kg a
0,24 del mismo insumo que no suman, una compra anterior a H05 de 3,00 y una venta de 2 kg; cada
compra va a su cuenta; con todo aprobado, 1.1.06 = 16,00 = la suma de los movimientos del insumo
y 5.1.01 = 8,20 = costo de ventas + mermas + compras no inventariadas de `finance_pnl`) y
`tests/unit/compra-sin-stock-sql.test.ts` (la v4 es la v3 de D117 con su cambio, y sigue interna);
§19 (D121) prueba las dos reglas juntas en una sucursal de otra entidad. Ensayo
con rollback sobre la base del dueño (4-nov): sin la migración §18 falla en 18a (la compra que no
sumó iba a `food_inventory`); con ella, pasa. Otro ensayo con rollback (4-nov) probó la
reclasificación de lo aprobado con la v2, con marzo de 2025 cerrado: generar abril no la ve;
generar marzo la deja el 01/04/2025 con el aviso de D102, y la consulta de D120 da ese mes antes y
nada después.

### La producción pasa a `pbfzrteqrbbbzzordvgp`: el host de los comprobantes y la política 2026-11-04 (D122; migración `20261104160000`)

El 4-nov-2026 el dueño decidió que la producción sea el proyecto `pbfzrteqrbbbzzordvgp`
(`us-east-1`, Postgres 17). El anterior (`ewsjwcqnklixhgfstrix`, `ca-central-1`) queda de
respaldo sin datos que conservar (0 pedidos y 0 facturas).

- **`app_storage_host()`** devuelve `https://pbfzrteqrbbbzzordvgp.supabase.co`, con los atributos
  de la versión de `20261007100100` (`language sql immutable`, sin `security definer`) y los
  mismos permisos: `create or replace` conserva los privilegios y la migración repite el
  `revoke execute … from public, anon` de `20261010150000` (authenticated la sigue ejecutando,
  porque la evalúan los CHECK con el rol que escribe). Lleva un comentario con D122. Sin el
  cambio, en el proyecto nuevo `is_receipt_url` rechazaba toda captura de transferencia. Los
  CHECK (`orders_receipt_url_fmt`, `reservation_payments_receipt`) no se vuelven a validar: no
  cambia ninguna fila. En la pila local `app-local.mjs host-local` y `respaldar-local.mjs
  --restaurar` la vuelven a poner con el host local, como después de un `db reset`.
- **`app_settings.privacy_version`** sube a `2026-11-04` (D7, D81): el texto dice que los
  servidores de Supabase están en Estados Unidos (región `us-east-1`), no en Canadá. Con
  `insert … on conflict do update … where` la versión solo avanza: no pisa una igual o
  posterior. El cambio queda en la bitácora (`config.setting_changed`, de `2026-10-09` a
  `2026-11-04`). `PRIVACY_VERSION` de `lib/legal.ts` sube en el mismo commit; mientras el
  código y la base no coincidan, la web responde `consent_outdated` (D81), así que la base y el
  despliegue que apunta al proyecto nuevo van en la misma ventana (`docs/08`, «Publicar en un
  proyecto nuevo»).

Prueba: `tests/unit/produccion-en-pbfz.test.ts` (sin la migración y los textos fallan 19 de sus
20 casos) y `verificar-esquema-guard.test.ts` (la última migración que siembra la versión =
`PRIVACY_VERSION` = la de `verify:schema`). Ensayo con rollback sobre la base del dueño (4-nov,
255 migraciones): el host pasa a pbfz con la misma ACL (`authenticated`, `service_role`, sin
`anon`), `is_receipt_url` acepta la URL de pbfz y rechaza la del proyecto anterior y la local, la
versión pasa a `2026-11-04` con una fila en la bitácora, una segunda corrida no cambia nada
(`INSERT 0 0`), con una versión posterior no la toca, y el SQL de `host-local` la devuelve al
host local con los mismos permisos.

### Los pedidos de la web, solo dentro del horario (D123; migración `20261104170000`)

Hasta aquí `create_order` no miraba el horario de Configuración → Negocio (`business_hours`): la
web recibía pedidos a cualquier hora. Desde D123 el público pide solo dentro del horario, en hora
de Quito; el dueño y el personal con `orders.create` registran siempre (el panel avisa).

- **`branch_hours_state(sucursal, instante)`** (interna): `open` con `closes_at`, `closed` con
  `reason` (`hours` o `holiday`) y `next_open_at` (null si no abre en 14 días), o `no_hours` si el
  negocio no tiene ninguna fila de horario (no se frena nada: un negocio nuevo no queda apagado).
  Un cierre igual o anterior a la apertura es del día siguiente (18:00 a 02:00; 00:00 a 00:00 es
  el día entero), como en `finance_sales_heatmap`; la franja es del día en que abre, y las franjas
  que se encadenan (24 horas seguidas) se siguen hasta el cierre. Con `closed_on_holidays`, la
  franja que abre en un feriado nacional o del cantón de la sucursal no cuenta.
- **`order_hours_check(sucursal, instante, ¿reserva?)`** (interna): null si atiende; si no,
  `{ok:false, error, message, next_open_at}`: `closed_now` («Estamos cerrados. Abrimos hoy a las
  18:00.», o el del feriado) o `reservation_closed` (el horario de ese día o cuándo abre).
- **`order_hours_status(p)`** (anon y authenticated): la lectura de la web (la carta, el pedido
  guiado) y del panel (el aviso de «Nueva orden»). Ver la tabla de funciones.
- **`validate_app_setting` v23:** la clave `closed_on_holidays` (true o false).
- **`create_order` v31:** copia exacta de la v30 (`20261104120000:380`) con un bloque, 3b-bis,
  después de las demás validaciones y antes de la captura y del stock: si quien llama no es el
  dueño ni el personal con `orders.create`, y el pedido no es la cuenta de una reserva
  (`create_reservation` ya juzgó su hora) ni platos que se agregan a una orden (solo el personal
  puede: `add_order_items` y `append_order_items` responden `forbidden` al público), juzga la
  sucursal que lo atiende (a domicilio, la que eligió `delivery_origin`) a la hora de ahora, o a
  la hora reservada si es una reserva directa. Un pedido fuera del horario no toma la captura ni
  toca el inventario.
- **`create_reservation` v5:** copia exacta de la v4 (`20261029345000:1207`) con el mismo juicio
  para el público, por la hora reservada, antes de la captura y de escribir nada.

La regla vive en la base: vale también por la API con la clave publicable aunque alguien se salte
la pantalla. Sin horario cargado (ninguna fila) no se frena nada; **con el horario que siembra
`20261010190000`** (lunes de 18:00 a 22:00, los demás días de 12:00 a 22:00) **el bloqueo actúa
apenas se aplique la migración**, así que el dueño revisa el horario en Configuración → Negocio
antes de publicarla. Las suites que crean pedidos de la web a cualquier hora abren el local todo el
día dentro de su transacción (`pg_temp.open_all_day()`), `verify:schema` lo abre mientras corre y
lo devuelve en la limpieza, y la corrida e2e hace lo mismo en `global-setup.ts` (solo contra el
Supabase local).

Prueba: `scripts/sql/verificar-horario-de-pedidos.sql` (§1–§7: instantes fijos, medianoche,
feriados, mensajes, `create_order` y `create_reservation` con el reloj de verdad, el personal, por
la API con los roles `anon` y `authenticated`, sin horario, y los permisos), las unitarias
`horario-de-pedidos.test.ts` y la e2e `horario-de-pedidos.spec.ts`. Ensayo con rollback sobre la
base del dueño (4-nov, 256 migraciones, a las 22:10 de Quito, con el local cerrado): la suite
nueva en verde con la migración; sin ella fallan §4b, §4i, §5a y §7a (el pedido y la reserva
fuera del horario entran). Las 25 suites que crean pedidos o reservas, y `verificar-cancelar`,
dan lo mismo con la migración que la versión anterior sin ella, también con el local cerrado los
siete días (`verificar-reservas` se para en §1a en las dos, por la carta sembrada del dueño).

### Compras por paquete (D128; migración `20261105120000`)

La dueña (5-nov): el queso se usa en lonjas y se compra en paquetes; el té helado se usa en
cucharadas y se compra en fundas. Hasta aquí una compra ligada a un insumo iba en su unidad (D89).

- **`inventory_items.purchase_unit text` y `purchase_factor numeric(12,4)`:** la unidad de compra
  y cuántas unidades del insumo trae. Checks: `inventory_items_purchase_unit_check` (las dos o
  ninguna; la unidad, de 1 a 30 caracteres y distinta de `unit`) e
  `inventory_items_purchase_factor_range` (mayor que 0, hasta 100 000). Las escribe el panel por
  REST como el mínimo (`updateInventoryPurchaseUnit`, con la RLS de siempre).
- **`purchases.stock_factor numeric(12,4) not null default 1`** (`purchases_stock_factor_range`):
  el factor con que entró la compra. La API solo lee `purchases`: lo fija `register_purchase`.
- **`register_purchase` v8:** en la unidad de compra, al stock entra la cantidad por el factor y
  al costo el precio entre el factor; el total (cantidad × precio) y el asiento no cambian. En otra
  unidad, `invalid_unit` con las dos («se compra en paquete (12 lonja cada uno) o en lonja»).
- **`void_purchase` v5 y `delete_purchase` v4:** devuelven la cantidad por `stock_factor`.

Prueba: `verificar-gastos-y-compras.sql` §5 (2 paquetes de 12 suman 24 a 0,50 y la compra vale
12,00; anular después de cambiar el factor devuelve 24; el borrado de mantenimiento, lo que
entró; los checks), `compras-por-paquete.test.ts` (las tres son la anterior con sus bloques, y lo
que anticipa «Nueva compra») y `stock-por-sucursal-sql.test.ts`, que encadena la v7, la v4 y la
v3 a esta (D128). Ensayo con rollback en la base del dueño (5-nov, 259 migraciones; dos veces,
idempotente) y aplicada en ella con respaldo antes.

### Platos de ciertos días, cambios sin costo y el stock por línea (D126, D127, F-488; migración `20261105110000`)

La dueña (5-nov): el Yaguarlocro se vende solo sábados y domingos, y en las hamburguesas quitar el
tocino deja poner un queso más sin pagar (y al revés).

- **`menu_items.available_weekdays smallint[]`** (D126): los días en que se vende (0 = domingo,
  como `extract(dow)` y `business_hours`); null = todos. Check
  `menu_items_available_weekdays_check`: null o de 1 a 7 días entre 0 y 6 (una lista vacía no
  vale: «todos» es null). La lee la web (anon) con el resto del plato y la escribe el editor del
  plato (`draftToPayload`, «Días en que se vende»).
- **`menu_item_components.swap_group text`** (D127): el grupo de cambio sin costo, en minúsculas,
  números y guion bajo (`menu_item_components_swap_group_check`, hasta 30); null = sin grupo. Lo
  escribe `save_menu_item_components` v3, que lo normaliza (minúsculas, sin espacios de más) y lo
  valida antes de guardar (`invalid_input` con el nombre del ingrediente).
- **`menu_weekdays_text(días)`** (interna): el texto de los días para el mensaje.
- **`create_order` v32:** la v31 con tres bloques (ver `docs/03`, «Platos de ciertos días…»): el
  público no pide un plato fuera de su día (`item_not_on_day`; el día de la reserva o hoy en Quito;
  el dueño y el personal pasan); dentro de un grupo, cada quitar deja en 0 un agregar o extra del
  mismo grupo, el más caro primero (`price_delta` 0 en `order_item_modifiers`); y el stock se suma
  primero por línea e insumo (F-488), como `order_line_stock_needs`.

Prueba: `verificar-carta-por-dias.sql` (§1–§3: la columna y el texto, el pedido de hoy del
público, por la API con `anon`, del dueño y del personal, y las reservas por el día reservado),
`verificar-personalizacion.sql` §5–§6 (sin el arreglo de la v32, §6a falla: comprobado contra la
v31 en la base del dueño el 5-nov, el pedido no descontaba nada), §8u-quater y §4b de
`verify:schema`, y las unitarias `platos-por-dia-sql.test.ts` (la v32 y la v3 son la anterior con
sus bloques) y `platos-por-dia-y-cambios.test.ts`. Ensayo con rollback en la base del dueño (5-nov,
258 migraciones; dos veces, idempotente) y aplicada en ella con respaldo antes.

### Los feriados, uno por uno (D125; migración `20261105100000`)

La dueña (5-nov): «en algunos feriados abrimos y en otros no». Hasta D123 había un solo
interruptor (`closed_on_holidays`) para todos.

- **`business_hours_exceptions`:** una fila por feriado decidido (`tenant_id`, `day`, `closed`,
  `opens_at`, `closes_at`, `note` de hasta 200, `updated_by`, `updated_at`), con el mismo check
  que `business_hours` (abierto lleva sus dos horas) y `unique (tenant_id, day)`. RLS: la lee solo
  el administrador (`business_hours_exceptions_admin_select`); `anon` y `authenticated` no tienen
  ningún privilegio de escritura; `updated_by` lleva su índice (B5). En el vaciado total queda en
  «conservar», como `business_hours`.
- **`branch_hours_state` v2:** el horario de cada día de la ventana sale, en este orden, de la
  fila del feriado (si el día es feriado en la sucursal, `is_holiday` con `holiday_scope`), de
  `closed_on_holidays` (un feriado sin fila) o de `business_hours`. Una fila de un día que dejó de
  ser feriado (el calendario se corrigió) no cuenta. El calendario se mira solo si algo depende
  de él (el valor por omisión encendido o una fila en la ventana). `day` suma `exception` (`open`,
  `closed` o null); `holiday` sigue diciendo que el feriado cierra ese día, así que los mensajes
  de `order_hours_check` no cambian, y un feriado abierto trae su horario (el de la reserva fuera
  de hora dice «ese día atendemos de 10:00 a 15:00»).
- **`holiday_hours_list()` y `save_holiday_hours(jsonb)`:** ver la tabla de funciones. Las dos
  son `SECURITY DEFINER` con `search_path = public`, sin EXECUTE para `public` ni `anon`.
- **Configuración → Negocio:** debajo de «Cerrar en los feriados», la lista con «Como los demás
  feriados», «Abrimos» (las dos horas de `HoursRangeInputs`, las mismas del horario de la semana)
  o «Cerramos», y lo que pasa ese día (`HolidayHoursSection` y `HolidayHoursRow`; lo puro en
  `lib/holiday-hours-pure.ts`).
- Las siete suites con `pg_temp.open_all_day()` también borran las decisiones dentro de su
  transacción (la base nueva no trae ninguna).

Prueba: `verificar-horario-de-pedidos.sql` §8 (instantes fijos de diciembre de 2026: cerrado por
su decisión con el valor por omisión apagado, abierto con su horario con el valor por omisión
encendido y pasada la medianoche, los mensajes, la fila de un día que no es feriado, la del
cantón; la lista y el guardado con un feriado de prueba a 20 días de hoy en un cantón inventado,
solo el administrador, los rechazos antes de castear, `default` borra y la bitácora), §4b de
`verify:schema` (la matriz: `anon` denegado, el cliente `forbidden`) y §7e (`anon` no lee la
tabla), y `feriados-uno-por-uno.test.ts`. Ensayo con rollback en la base del dueño (5-nov, 257
migraciones; dos veces seguidas en la misma transacción: idempotente) y aplicada en ella con
respaldo antes.

### Apagar la exigencia del código y cambiar la cuenta bancaria piden la reautenticación fuerte (D56; F-334, F-335; migración `20261029180000`)

Con una sesión del dueño en aal2 sin reautenticación reciente (lo que S15 quiere frenar: una sesión
robada o abierta), `set_app_setting` apagaba `admin_mfa_required` (y desde ahí bastaba la
contraseña: `is_admin()` solo pide aal2 con el interruptor en `true`) y `staff_mfa_required`, y
`update_payment_settings` cambiaba la cuenta donde transfieren los clientes con solo `is_admin()`,
sin motivo y con una bitácora sin el antes ni el después (sonda `modulos-web-marketing-config-3`).

- **`setting_needs_strong_auth` v2** (interna; la v1 más una rama): `admin_mfa_required` y
  `staff_mfa_required` la piden al apagarse (de `true` a otra cosa). Encenderlas o guardar `true`
  otra vez no. `set_app_setting` no cambia: pide el motivo y `recent_strong_auth()`
  (`reauth_required` si falta) y deja `config.sensitive_setting_changed` con el antes, el después y
  el motivo. Con la exigencia encendida, una sesión sin el código ni llega ahí: `is_admin()` va
  primero (`forbidden`).
- **`update_payment_settings` v2** (misma firma `p jsonb`; la v1 más dos bloques): tras las
  validaciones, la fila de antes bloqueada (`for update`); si ya había una cuenta y cambia el
  banco, el tipo, el número, el titular o su cédula (comparados ya normalizados, como se guardan),
  pide `p.reason` (3–300) y `recent_strong_auth()` y, si falta, responde `reauth_required` sin
  tocar nada. El correo, `show_holder_id` y la primera cuenta (sin fila) no la piden (la primera, desde
  D97, sí: más abajo). Tras guardar
  un cambio así deja **`config.payment_account_changed`** (destino `payment_settings`, `1`) con
  `{reason, from, to, holder_id_changed}`, donde `from` y `to` son `{bank, account_type,
  holder_name, account_last4}`: nunca el número entero ni la cédula. El disparador
  `audit_payment_settings` sigue dejando `config.payment_updated`.
- El panel: el interruptor de Configuración → Seguridad pasa por `useStrongSettings` y Pagos abre
  `StrongAuthDialog` (`updatePaymentSettingsStrong`) cuando la base responde `reauth_required`. La
  bitácora pinta la cuenta de antes y la de ahora (`auditDetailParts`).
- `rate_limits_disabled_until` (F-351) no entró aquí: `verify:schema` la usaba con la sesión del
  dueño en toda la corrida. Entró con D79 (`20261029330000`, más abajo).
- Sin funciones nuevas ni firmas cambiadas: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Prueba: `verificar-reautenticacion-ajustes.sql` §7 (con la exigencia encendida, la sesión sin el
código recibe `forbidden`; en aal2 sin reautenticación, `reauth_required`; la fuerte sin motivo
también; con motivo se apaga y queda en la bitácora; encenderla y guardar `true` no la piden; lo
mismo con la del personal) y §8 (la primera cuenta, el correo y `show_holder_id` no la piden; cada
dato de la cuenta con la sesión débil, `reauth_required` y la fila intacta; con un motivo corto,
`invalid_input`; con todo, se guarda y la bitácora no tiene el número entero ni la cédula); sin la
migración fallan §7 y §8, y también con cuatro mutantes (encender la pide, la primera cuenta la
pide, el correo la pide, el número entero en la bitácora). `reauth-mfa-y-cuenta.test.ts` cuida que
las v2 sean las v1 con sus bloques, y nada más. Cambian, citando D56: `verify:schema` §7f y §8l y su
limpieza final apagan la exigencia con `service_role` (y §7f suma «sin la reautenticación fuerte
responde `reauth_required`»), y la e2e `mfa.spec.ts` ve que apagarla abre el cuadro y la apaga con
`service_role`.

### La bitácora decide «hogar» por el registro (D60; F-315; migración `20261029190000`)

`audit_log_list` le escondía a quien no es el dueño una fila del hogar solo si el detalle traía
`scope = 'hogar'` (o la foto de lo borrado). `end_expense` no lo guardaba: Contabilidad
(`audit.view` + `finance.view`) leía el nombre y el monto de un gasto del hogar que el dueño
terminaba (sonda `modulos-inventario-gerencia-1`, paso a3). Y `set_expense_category` anotaba
`expense.category_changed`, en singular, que caía en el área del dueño: Contabilidad no veía los
cambios de rubro ni del local. La bitácora no se corrige (`audit_log_immutable`), así que el filtro
decide mirando el registro.

- **`audit_log_list` v5** (la v4 con la condición ampliada): además del `scope` del detalle o de la
  foto, esconde la fila si su destino es un gasto (`target_type` `expenses` o `expense`) o una
  compra (`purchases` o `purchase`) del hogar, con el id leído por `try_uuid` (valida antes de
  convertir; la lista de Contabilidad tarda lo mismo, ≈ 10 ms en la base local). Cubre las filas
  viejas que no guardaron el `scope`. Lo borrado ya no tiene registro y sigue decidiéndose por su
  foto.
- **`end_expense` v3**: `expenses.ended` guarda `scope` en el detalle.
- **`set_expense_category` v2**: anota **`expenses.category_changed`** sobre `expenses` (como las
  otras tres de los gastos), con `scope` en el detalle. **`audit_action_area` v2** pone también
  `expense` (las filas viejas) en el área `finance`.
- Los comentarios de `end_expense`, `void_expense` y `void_purchase` decían «Solo admin»; desde
  DR34 también pueden `expenses.manage` (y, en las compras, `inventory.manage`), y el hogar es
  solo del dueño (F-363).
- Sin funciones nuevas ni firmas ni permisos cambiados: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian. `lib/audit-actions-pure.ts` suma la acción con su texto.

Prueba: `verificar-bitacora-por-area.sql` §6 (con las funciones reales: el dueño termina y cambia el
rubro de un gasto del hogar y de uno del local; Contabilidad y un rol propio con `audit.view` +
`expenses.manage` ven solo las del local, la del rubro en el área de finanzas; las filas viejas sin
`scope` de un gasto o una compra del hogar tampoco se ven, y la vieja en singular del local sí). Sin
la migración falla §6, y también con cinco mutantes (sin buscar el gasto, sin buscar la compra, sin
`expense` en finanzas, `end_expense` sin el `scope`, el rubro en singular).
`bitacora-hogar-por-registro.test.ts` cuida que cada función sea la anterior con su cambio, y nada
más. No cambió ninguna prueba existente.

### Anular una compra deshace su aporte al costo promedio (D58; F-316; migración `20261029200000`)

`void_purchase` sacaba el stock con `inventory_apply(…, 'compra', −cantidad, null, …)`, y en toda
salida `inventory_apply` deja el costo y el promedio como estaban: el promedio que había movido la
compra anulada se quedaba. 10 kg a 1,00 más una compra mal escrita de 10 kg a 30,00 daban 15,50, y
anulada seguía en 15,50: los 10 kg valían 155,00 en vez de 10,00 y lo que se vendiera después salía
más caro (sonda `modulos-inventario-gerencia-2`, paso f3).

- **`inventory_apply` v3** (la v2 con una rama): una salida de tipo `compra` con costo mayor que 0
  sale a ese costo y deja `avg_cost = greatest((saldo × promedio − q × costo) / (saldo − q), 0)`;
  con saldo 0 el promedio no cambia. Con costo nulo o 0 sigue como antes, igual que la entrada (una
  compra a 0 no movió el promedio al entrar). Las demás salidas (ventas, mermas, ajustes,
  cortesías) no cambian. Solo `void_purchase` manda una `compra` en negativo (verificado el
  29-oct en las funciones vigentes y en las suites).
- **`void_purchase` v3** (la v2 con una palabra): pasa `v_p.unit_price` como costo de esa salida.
  El movimiento muestra el valor que se deshace (q × precio); no es costo de ventas (F-51).
- Si parte del insumo ya se usó al promedio inflado, el costo de ventas de esos días se quedó con la
  diferencia y el saldo puede valer menos que su costo real; si la cuenta da negativa, el promedio
  queda en 0 (el piso; `avg_cost` no acepta negativos).
- Sin funciones nuevas ni firmas ni permisos cambiados: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Prueba: `verificar-anular.sql` §4 (aserción nueva: 5 a 1,00 + 3 a 2,00 dan 1,375 y, anulada la
compra, vuelve a 1,000 con la salida a 2,00 y −6,00) y §4b (el caso de la fila: vuelve a 1,00 y
10,00; «ya se usó una parte»: quedan 5 y el promedio en 0; sin stock que quede, no cambia; una
compra a 0 no lo mueve; una merma con costo sale al promedio). Sin la migración falla §4, y también
con cinco mutantes (la condición del plan, que con una compra a 0 subía el promedio; sin piso, que
hace fallar la anulación; `void_purchase` sin el precio; la rama para toda salida con costo; sin el
caso del saldo 0, que divide por cero). `anular-compra-promedio.test.ts` cuida que las v3 sean las
v2 con su cambio, y nada más. No cambió ninguna prueba existente.

### El rol general para el contador y el gasto del mes de los décimos en una sola función (D54; F-298; migración `20261029210000`)

El contador pidió la nómina del mes en una hoja, una fila por persona y una columna por rubro (N8).
`payroll_run_detail` ya trae cada rubro, pero el mes en que se paga un décimo acumulado (noviembre el
D13; julio o febrero el D14) el rol trae lo pagado (`d13_accumulated`) y no la provisión, mientras el
costo del empleador sí suma el D13 del mes: con las líneas solas no cuadra (F-298), y la regla que lo
resuelve vivía adentro de `acct_payroll_target`.

- **`payroll_slip_month_costs(uuid)`** (interna; `SECURITY DEFINER`, `STABLE`, `search_path =
  public`; sin EXECUTE para `public`, `anon` ni `authenticated`): `(d13, d14, reserve_fund)`, el
  gasto del mes de un rol. **La regla del décimo del mes vive aquí:** el D13 es el del rol
  (`d13_monthly`), el provisionado (`d13_provision`) o, el mes del pago del acumulado, `round(ganado /
  12, 2)`; los fondos, `reserve_fund_monthly + reserve_fund_iess`; el D14, lo que queda del costo
  del empleador (`employer_cost − ganado − (aporte patronal + IECE + SECAP + vacaciones) − D13 −
  fondos`). Un rol que no existe no devuelve filas.
- **`acct_payroll_target` v2:** la v1 de G16b con esas tres cifras tomadas de la función, y nada más
  (`rol-general.test.ts`); las dos comprobaciones contra G12 (el D14 que escribió el rol y el cuadre
  de cada rol) siguen. Antes de dejarla así, un ensayo con rollback sobre la base del dueño comparó
  la v1 y la v2 en las doce nóminas de 2026 de nueve personas sintéticas (100 roles): el mismo
  asiento, texto por texto.
- **`payroll_run_export(jsonb)`** (`authenticated`; `SECURITY DEFINER`, `search_path = public`;
  sin EXECUTE para `public` ni `anon`): `{run_id, reason}` → `{ok, run: {id, period, status,
  calculated_at}, generated_at, slips}`, cada rol como `payroll_slip_json` más `month_costs`, por
  apellido y nombre. Con `payroll_read_guard` (`payroll.review` o `payroll.approve`, el módulo y el
  acuerdo de confidencialidad); el motivo, de 5 a 200 caracteres (`invalid_input`); la nómina, del
  negocio (`not_found`); en cualquier estado, salvo **vieja** (la condición de `stale` de
  `payroll_run_detail`; una cerrada nunca lo está) o sin roles (`invalid_state`). Cada descarga deja
  `payroll.run.exported` en la bitácora con el mes, el estado, el motivo y cuántos roles, sin
  cédulas ni nombres; lo rechazado no deja nada.
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman las dos
  funciones nuevas.

El panel arma el CSV con esto (`lib/payroll-csv-pure.ts`, `PayrollCsvButton` en RRHH → Nómina): las
52 columnas de `docs/dueno/informes/revision-2026-10-29/excel-del-contador.md` §10.3 (55 desde D68,
abajo), «;», coma decimal, UTF-8 con BOM y las celdas de texto con `csvSafeText` (S17).

Prueba: `verificar-rol-general.sql` §1 (el SBU de agosto: 40,17 / 40,17 / 40,15 y 681,13, también
acumulado con los fondos al IESS; el mesero de diciembre: 46,19 / 40,17 / 46,17 y 777,27; cada uno
de los 100 costos se arma con sus piezas), §2 (noviembre: 441,83 pagados, sin provisión, 40,17 de
gasto y 640,98; julio: 281,17 de D14 y 40,17; quien pasó a mensual; quien sale el mes del pago; el
gasto del asiento de noviembre es el costo), §3 (gemela: la regla escrita otra vez, rol por rol, y el
asiento de cada nómina con lo mismo), §4 (quién, el motivo, `not_found`, vieja, sin roles, RRHH y
contabilidad, borrador y cerrada, el orden, los permisos de las funciones) y §5 (la bitácora). Sin
la migración falla, y también con diez mutantes (el D14 sin los fondos, sin la doceava parte, sin
los fondos del IESS, sin «vieja», sin la bitácora, sin el orden, el motivo de 3, solo
`payroll.review`, EXECUTE para `anon`, sin roles). `verificar-contabilidad.sql` §2,
`verificar-rrhh.sql` y la sonda `nomina-3` dan lo mismo con y sin la migración.

### Contabilidad según la norma (D68 a D70; F-277 a F-280, F-284, F-289 a F-292; migraciones `20261029270000`, `20261029275000` y `20261029278000`)

Lote 1 de los arreglos del 30-oct: lo que la revisión E4a encontró en los libros frente a la norma
(NIC 19 para la nómina) y frente a la operación. Cada función se volvió a crear desde su versión
vigente con su cambio, y nada más (lo cuidan las pruebas unitarias de cada migración); los permisos
no cambian.

**D68 · Las provisiones de la nómina se liquidan contra su pasivo** (F-278, F-279; `20261029270000`).
La regla del gasto del mes vive en G12 y las funciones contables solo la leen:

- **`payroll_calculate_slip` v2** (G12) escribe en el rol, del lado del empleador:
  `vacation_taken`, las vacaciones gozadas que paga el empleador (sueldo × días / 30, con la parte
  del empleador de una novedad mixta; las vacaciones solo las paga el empleador, `leave_payers`), que
  salen de la provisión 2.1.11; y, el mes del pago de un décimo acumulado (y el de quien pasó a
  mensual con meses provisionados), `d13_settlement` / `d14_settlement` = lo pagado − lo
  provisionado en el periodo (con `d1x_provision` de las nóminas cerradas del periodo; puede ser
  negativo, por centavos). `employer_cost` = lo ganado − lo gozado + el gasto del mes de los décimos
  (en el rol, provisionado o la liquidación) + los fondos + lo patronal. La liquidación no es
  `d1x_provision`: `mdt_dataset` y `employee_earnings_months` leen esa línea como «mes aprovisionado
  sin pagar».
- **`payroll_slip_month_costs` v2** (interna): `(d13, d14, reserve_fund, vacation_taken)`, la suma de
  las líneas del rol (`d13_monthly + d13_provision + d13_settlement`, igual el D14, los fondos y lo
  gozado). Cambió de forma: la migración la borra y la crea (`payroll_run_export` la serializa con
  `to_jsonb`, así que `month_costs` trae la cifra nueva).
- **`acct_payroll_target` v3** (interna): 5.2.01 por lo ganado − lo gozado y 2.1.11 por lo gozado −
  la provisión del mes (una línea neta); 2.1.09 y 2.1.10, con la fórmula de la v2, bajan el mes del
  pago por lo provisionado. La guarda compara `employer_cost` con sus piezas; un rol de la v1 del mes
  del pago de un acumulado (sin su liquidación) se rechaza («revisa G12»). En la base del dueño y en
  producción no hay nóminas.
- **`acct_termination_target` v2** (interna): cada décimo sale de su provisión por lo provisionado en
  los meses que paga la liquidación (`meta.from`/`meta.to` de sus líneas, que deja
  `termination_compute`; leídas con `try_date`) y las vacaciones por lo provisionado menos lo gozado
  desde el ingreso; solo nóminas cerradas del RUC de la salida. La diferencia es gasto (5.2.04, 5.2.05,
  5.2.07). Sin fechas (una línea escrita a mano), lo pagado es gasto.

Prueba: `verificar-contabilidad.sql` §2d, §2f (15 días de vacaciones: 440,13 y el asiento 661,05) y
§2g (dos personas de enero de 2025 a julio de 2026: el pago de noviembre deja 2.1.09 en cero, el alza
del SBU llega al gasto de julio y de la salida, y la salida deja las tres provisiones en cero);
`verificar-rol-general.sql` §1-§4 (las vacaciones de J, noviembre 40,13 y 640,94, julio 40,15, quien
pasó a mensual −0,02, el registro del MDT sin meses por pagar, la gemela de la regla); y
`provisiones-de-nomina.test.ts`. Sin la migración fallan, y también con nueve mutantes.
`verificar-rrhh.sql` y `verificar-nomina-revision.sql` pasan sin cambios.

**D69 · Lo comparable compara lo mismo** (F-277, F-291, F-292; `20261029275000`):

- **`acct_reconciliation` v5** (API, `accounting.view`): en ventas, `sales.books` es el dinero (los
  roles `cash_on_hand`, `bank`, `card_receivables` y `unidentified_receipts`, por cuenta) de los
  asientos aprobados de la familia `sales` del mes (pedidos, pagos, devoluciones y retenidos de los
  anticipos), no el de la apertura, los retiros, los depósitos, los pagos ni los asientos manuales;
  `sales.refund_movements` (nuevo) es lo devuelto por la caja en el mes: `order_refunds` con
  movimiento de caja (de otro turno) y `reservation_refund_requests` autorizadas en efectivo, que lo
  cobrado ya resta y los libros sacan por los asientos de caja. En nómina, `payroll.books` son 5.2.01
  a 5.2.07 de los asientos de las nóminas (`auto_key` `payroll:<nómina>:<fecha>`), que con D68 suman
  el costo del empleador; `payroll.other_books` (nuevo), los demás gastos de personal (salidas,
  utilidades, salario digno, lo clasificado a mano). Una cuenta con dos roles se cuenta una vez.
- **`finance_pnl` v7** (API, Finanzas): `depreciation` por el periodo de Activos en que se
  reconoció (`asset_depreciation_lines.period_id` → `depreciation_periods.period`), como
  `acct_depreciation_target`, y no por `schedule_period`: en la base del dueño, julio y agosto de
  2026 pasan de 753,74 y 753,74 a 742,91 y 764,57 (la línea de 10,83 programada para julio está en
  el periodo de agosto), lo mismo que los libros.
- **`acct_order_target` v7** (interna): la rama «cancelada» acredita `customer_refunds_payable` por
  el total menos el anticipo aplicado; el anticipo sigue en 2.1.16 y el asiento cuadra.

Prueba: `verificar-contabilidad.sql` §10 (la venta de 11,50 frente a los 55,00 de antes; lo devuelto
por la caja, 2,00 + 3,00, sin el anticipo por transferencia ni el de otro mes), §2g (la nómina de
noviembre de 2025, marzo y julio de 2026 cuadra con el costo y la salida va aparte, 5,01) y §3 (la
reserva cancelada con 10,00 de anticipo: 13,00 y −13,00); `verificar-finanzas.sql` §11 (la
depreciación va por su periodo; la línea de la prueba vieja tiene su periodo de junio);
`contabilidad-norma.test.ts`. Sin la migración fallan, y también con ocho mutantes.

**D70 · Los libros siguen a la operación y no se desarman** (F-284, F-280, F-290, F-289;
`20261029278000`):

- **F-284, el gasto fijo anulado:** `acct_expense_target` v2 (interna) devuelve `null` para un gasto
  anulado, como `acct_purchase_target` con la compra anulada (R6b-2); `acct_source_target` v6
  (interna) le da como fecha del cambio la de su anulación; `acct_generate_core` v8 (interna) recorre
  los gastos anulados que quedaron en los libros (el cron genera un solo día y su mes ya pasó) y no
  recorre los meses de un gasto anulado. Lo aprobado se revierte con la fecha de la anulación (o el
  primer día abierto). `void_expense` v3 lo dice en su mensaje.
- **F-280, el método de inventario:** `acct_save_settings` v2 (API, solo el dueño) no lo cambia con
  asientos aprobados (`invalid_state`, como la fecha de inicio); sin método en la llamada, se queda el
  que hay (antes pasaba a periódico). El panel deshabilita el método con asientos aprobados.
- **F-290, el rol retirado:** `ledger_roles.retired_at` (columna nueva; `tips_payable` retirado el
  30-oct). `acct_generate_core` v8 no exige un rol retirado; `acct_overview` v4 (API) no lo lista en
  `unmapped_roles`; `acct_chart` v2 (API) lo trae solo si ya tenía cuenta, con `retired`.
- **F-289, TRUNCATE:** `acct_no_truncate()` (función de disparador, interna) y los disparadores
  `<tabla>_no_truncate` (`before truncate … for each statement`) en `journal_entries`,
  `journal_lines`, `journal_source_postings`, `journal_source_accounts`, `journal_counters` y
  `accounting_periods`, como `payroll_no_truncate`. El vaciado total (`scripts/sql/vaciado-total.sql`)
  apaga los disparadores de TRUNCATE de lo que vacía y la restauración del respaldo corre en modo
  replica: no cambian.

Prueba: `verificar-contabilidad.sql` §8 (anulado al 10-jun-2025 con la clasificación de antes, la
generación de hoy lo revierte con esa fecha: `expenses_payable D 500.00 · account:5.3.02 H 500.00`;
generar otra vez no crea otra reversión), §11 (el método), §12 (TRUNCATE en los seis libros) y §13
(el rol retirado: generar, el Resumen y el plan de cuentas); `contabilidad-norma.test.ts`. Sin la
migración fallan, y también con once mutantes. Las tres migraciones del lote se aplican dos veces
seguidas sin error (idempotentes).

### La nómina confirmada con la ley (D114 y D115; F-202, F-204, F-294; migraciones `20261104100000` y `20261104105000`)

Frente del 4-nov-2026: dos investigaciones independientes leyeron las normas y solo cambió lo que
las dos leen igual, con confianza alta o media y fuente oficial (`docs/09` D114 y D115; lo demás
quedó en `docs/dueno/informes/revision-2026-10-29/preguntas.md`, sección H). Cada función se volvió
a crear desde su versión vigente con su cambio, y nada más; los permisos no cambian.

**D114 · `20261104100000_nomina_confirmada_con_la_ley.sql`.**

- **Parámetros (G07):**
  - `work_suspension_days` 2026: la versión con el **jueves 30-abr** (D.E. 354, 4-abr-2026; RO 3.er
    Supl. 258, 6-abr-2026) reemplaza a la del mismo día (la anterior queda `superseded`), aprobada,
    provisional y con el aviso a cada negocio: 2-ene, 30-abr, 26-jun y 20-nov.
  - `reserve_fund_pct`: el mismo 8,33, ahora **no provisional** (página de fondos de reserva del IESS;
    CT arts. 196 y 201), versión nueva del mismo día con su aviso.
  - Citas corregidas **en su lugar**, sin versión nueva (D65 descartó una versión solo para la cita),
    solo si la cita sigue siendo la sembrada y con la anterior en `decision_note`: `holidays` y
    `local_holidays` (CT art. 65), `max_consecutive_work_days` (CT art. 50 y MDT-2026-059 art. 3),
    `temporary_contract_surcharge_pct` (CT art. 17, RO Supl. 351 de 2010),
    `ir_personal_expense_caps` e `ir_personal_expense_rebate_pct` (LRTI, art. innumerado tras el
    art. 10) e `ir_disability_exemption_table` (la ley de 2012 está derogada).
  - Nuevos: `iess_sick_waiting_months` (6) e `iess_maternity_waiting_months` (12, provisional: el
    reglamento histórico del IESS dice 9), de la LSS art. 107; `sick_uninsured_employer_pct` (50) y
    `sick_uninsured_max_months` (2), del CT art. 42 num. 19.
- `payroll_monthly_remuneration(empleado, fecha)` (interna): el sueldo de la ficha más el recargo del
  eventual u ocasional de un mes completo; la regla que G12 tenía escrita para proyectar el IR, ahora
  en un solo lugar.
- `payroll_calculate_slip` v3: **enero no lleva retención del IR** (RLRTI art. 104, D.E. 876) y el
  impuesto del año se reparte desde febrero (en 11 meses para quien trabaja todo el año); lo presunto
  de los meses previos al sistema no cuenta enero (diciembre, con enero a noviembre fuera del
  sistema, presume 10/11 y no 11/12). En enero, con impuesto, el rol avisa.
- `employee_dependents_count` v2: para el SRI, un hijo sin discapacidad cuenta **todo el año en que
  cumple 21 y ningún mes del año en que cumple 22** (RLRTI art. 34; F-202).
- `employee_protected_status` v2: también protege a quien tiene una carga con discapacidad (Ley
  Orgánica de las Personas con Discapacidad, art. 56; F-204).
- `termination_compute` v3: la remuneración de referencia es la **última mejor**: la del último mes
  completo con rol o la del mes de la salida (`payroll_monthly_remuneration`), la mayor, con una nota
  (precedente de la Corte Nacional, triple reiteración n.º 2, RO Supl. 745, 17-feb-2025).
- `save_employee_leave` v2: avisa, sin bloquear, si una enfermedad que deja días al IESS o una
  maternidad empiezan antes del tiempo de espera del IESS en este trabajo (desde
  `employee_payroll.iess_affiliated_on`, o el ingreso): sin esos aportes paga el empleador (50 % hasta
  2 meses al año en la enfermedad; la remuneración completa en la maternidad).

**D115 · `20261104105000_formulario_107_de_salida.sql`.** `sri_107_exit_days` = 30 (RLRTI art. 96);
la cita de `sri_107_deadline` pasa a la LRTI art. 50, en su lugar; `compliance_kinds` suma
`sri_107_exit` (SRI, de un evento, comprobante opcional, sin declaración); `compliance_dates` v3 le
da la salida más esos días, sin traslado, y `compliance_employee_sync` v2 la crea con cada salida
(no con un traslado a otro RUC). El nombre del correo está en `compliance-reminders` (`text.ts`).

Prueba: `verificar-nomina-revision.sql` §8 a §14 y §12b (sin las migraciones fallan los ocho: 30-abr
como 8 h ordinarias, 68,02 de IR en enero, el hijo de 22 contado, la carga sin protección, 482 en
vez de 600, 482 en vez de 650,70 para el eventual sin roles, ningún aviso de espera y la obligación
desconocida; también con dos mutantes del IR de enero y dos del recargo del eventual: en 0 dentro de
`payroll_monthly_remuneration`, o fuera de la proyección del IR, 76,04 en vez de 94,21).
§4 acepta la lista de D114 y `verificar-rrhh.sql` §4b pasa de 68,02 / 23,02 / 176,68 a 74,21 /
25,12 / 182,87 (lo presunto en 10/11), citando D114. `nomina-confirmada-con-la-ley.test.ts` cuida
que cada función sea la anterior con su cambio y que sigan internas. Las dos migraciones se aplican
dos veces seguidas sin error (idempotentes).

### Contabilidad recontra revisada (D102, D104; F-281, F-282, F-286; migraciones `20261030160000` y `20261030165000`)

Lote 2b de los arreglos (3-nov), con la segunda revisión de la contabilidad contra la norma
(`docs/dueno/informes/revision-2026-10-30/contabilidad-segunda-revision.md`). Cada función se volvió a
crear desde su versión vigente con su cambio, y nada más (`contabilidad-recontra.test.ts`); los
permisos no cambian: las dos de la API, `revoke … from public, anon` y `grant … to authenticated`; la
interna, `revoke … from public, anon, authenticated`. Sin tablas ni columnas nuevas. D102 no cambia
datos; D104 traslada en cada negocio la cuenta existente del rol `depreciation_expense` (5.2.11 →
5.4.01) y crea 5.4 si falta (ver abajo).

**D102 · El ejercicio se cierra completo y en orden:**

- **`acct_close_year` v2** (API, `accounting.close`): el saldo de cada cuenta de resultados incluye los
  asientos de cierre ya aprobados del ejercicio (la v1 los dejaba fuera), así que lo que arma es lo
  que falta cerrar: con uno aprobado, el memo dice «Cierre del ejercicio AAAA (complemento)»; sin nada
  que cerrar, `invalid_state` «El cierre del ejercicio AAAA ya está completo…» (la v1 respondía
  `duplicate` «Ese ejercicio ya tiene su asiento de cierre» y no dejaba rehacerlo). Si lo que falta
  suma cero, no lleva la línea del resultado (una línea en cero viola el `check` de `journal_lines`).
  La bitácora (`accounting.year_closed`) suma `complement`.
- **`acct_set_period_status` v2** (API, `accounting.close`): al cerrar un mes, antes de pasarlo a
  borradores, `invalid_state` si la nómina del mes (`payroll_runs`, una por negocio) no está cerrada y
  tiene roles de ese RUC o ninguno todavía, o si hay salidas del mes (`employee_terminations`) en
  `draft` o `reviewed` de ese RUC (`snapshot.legal_entity_id` o `employee_entity_on`, como su
  asiento). En diciembre, al final: si `entity_keeps_books` del ejercicio y hubo nóminas cerradas con
  roles de ese RUC en el año, pide `profit_sharing_runs` del RUC y el ejercicio en `approved` o `paid`;
  y no cierra mientras alguna cuenta de resultados (`income`, `expense`) tenga saldo en lo aprobado del
  ejercicio, cuenta por cuenta (el mensaje dice cuántas y el resultado sin cerrar). Reabrir no cambia.
- **`acct_sync_source` v2** (interna): cuando `acct_first_open_day` mueve la fecha de un origen (su
  mes cerró o es anterior al inicio de los libros), el `state.warnings` del puente suma el aviso «Este
  origen es del DD/MM/AAAA, pero ese mes ya está cerrado en los libros: su asiento va el DD/MM/AAAA,
  el primer día abierto» (o «antes del inicio de los libros»); `acct_rebuild_entry_lines` lo junta en
  `journal_entries.warnings` y `acct_entry_detail` lo trae. Generar otra vez no lo repite.

Prueba: `verificar-contabilidad.sql` §15 (una venta de marzo aprobada y enero a noviembre de 2025
cerrados, para que el cierre y la puerta de diciembre se prueben con el ejercicio entero; sin
nóminas, diciembre pide solo el cierre; con nóminas y el RUC que lleva contabilidad, las utilidades,
y sin contabilidad no; el cierre de −810,57, con la venta de marzo; la venta tardía de 14,78 y su
complemento `account:4.1.01 D 14.78 ·
account:3.3 H 14.78`; el ingreso y el gasto tardíos de 10,00 que suman cero y su complemento sin la
línea del resultado; «ya está completo»; los tres cierres al final de la numeración y el balance sin
resultado abierto; enero de 2026 con su nómina en borrador, y con roles solo de otro RUC; febrero con
una salida en borrador, la de otro RUC aparte; la nómina de febrero cerrada con febrero cerrado nace
el 1-mar con su aviso) y `contabilidad-recontra.test.ts`. Sin la migración §15 falla, y también con
quince mutantes; dos de ellos, pedidos por la verificación adversaria, miran solo una parte del año
(la puerta de diciembre con el saldo de diciembre, que cae en §15f, y el cierre con los saldos del
último mes, que cae en §15e). `sembrar-operacion.sql` arma y aprueba el cierre del ejercicio antes
de cerrar un diciembre.

**D104 · La depreciación en su propio grupo** (`20261030165000`):

- **`asset_seed_accounts` v2** (interna): siembra 5.4 «Depreciaciones y amortizaciones» (`expense`,
  `operating_expense`, sin movimientos, sin rol) y 5.4.01 «Depreciación de propiedad, planta y equipo»
  con el rol `depreciation_expense`, en lugar de 5.2.11 bajo 5.2 «Gastos de personal»; recorre la lista
  en orden de código (la madre antes que la hija) y solo asigna el rol a la fila que lo tiene.
- **Datos (un `do` idempotente):** en cada negocio cuyo `depreciation_expense` está en una cuenta 5.2.11
  hija de 5.2 y sin 5.4.01, esa cuenta pasa a `code = '5.4.01'` con madre 5.4 (que se crea si falta; si
  5.4 ya recibe movimientos o no es de gasto, no se toca). `ledger_accounts_guard` lo permite; las
  `journal_lines` no cambian (apuntan por `account_id`).

Prueba: `verificar-contabilidad.sql` §16 (el rol en 5.4.01 bajo 5.4 de gasto y sin movimientos, sin
5.2.11; `asset_seed_accounts` otra vez no cambia el plan; `acct_statements` la suma en los gastos de
su sección). Sin la migración falla, y también con dos mutantes.

### Activos y Contabilidad: estados claros (lote 4, frente p3; migración `20261103123000`)

Revisión visual del 3-nov. Solo cambia lo que se lee: ningún asiento, línea de depreciación ni monto
guardado. Sin tablas ni columnas nuevas; las funciones de la API conservan `revoke … from public, anon`
y `grant … to authenticated`, y la interna nueva se revoca `from public, anon, authenticated`.

**Activos → Reportes en el primer ejercicio** (el sistema de la base del dueño deprecia desde julio de
2026):

- **`asset_year_ready(p_year int) returns boolean`** (interna, `STABLE`, `search_path = public`):
  el primer mes del sistema está puesto y diciembre del ejercicio está cerrado en
  `depreciation_periods`. Es la regla de `asset_close_year`, en un solo lugar.
- **`asset_reports` v2** (API, `assets.view`) = v1 (`20261013140000:651`) más `months_expected` (los
  meses del ejercicio desde `greatest(start_period, 1-ene)`: 6 si empezó en julio, 12 si empezó antes;
  0 si el ejercicio es anterior o falta el primer mes), `first_period` (ese primer mes o `null`),
  `year_ready` y `opening_at` (el 31-dic anterior o, en el ejercicio en que empieza el sistema, el día
  antes de su primer mes). `dep_open` se toma a `opening_at` (`asset_balances(opening_at)`, los bienes
  disponibles hasta ese día y no dados de baja al 1-ene): suma el saldo de apertura de un bien que
  entró entre el 1-ene y ese día, cuyo costo ya iba en `additions`; la v1 lo dejaba fuera y
  `dep_close` de su clase no daba la acumulada de `asset_balances` al 31-dic (ni el neto, la base
  municipal). Un bien dado de baja entre el 1-ene y `opening_at` (una baja de antes de D91, que hoy
  `asset_dispose` rechaza) sigue en `dep_open`, como en la v1: su costo va en `cost_open` y en
  `disposals_cost`, y la acumulada que congeló la baja (apertura más los meses que el sistema le
  llegó a cerrar, que van en `dep_charge`) en `dep_disposed`.
- **`asset_close_year` v2** (API, `assets.close`) = v1 (`20261013140000:557`) con
  `asset_year_ready` y el mensaje «Primero cierra la depreciación de AAAA hasta diciembre.» (la v1
  decía «los doce meses de AAAA»).

Prueba: `verificar-activos.sql` §3 (primer mes en julio de 2025 con un bien de 2024, uno de marzo y
uno de septiembre: 0 de 6 meses y `opening_at` 30-jun; con julio a noviembre cerrados el cierre pide
diciembre y no habla de doce meses; con diciembre, 6 de 6, `year_ready` y el cierre pasa; «Dep.
inicial» del bien de marzo es su apertura y su clase cierra con la acumulada al 31-dic; el neto del
movimiento es la base municipal; 2024 no espera meses y 2026 espera 12; §3g: un bien dado de baja en
abril sin meses cerrados y otro de mayo registrado con julio a noviembre cerrados, cada uno en «Dep.
inicial» y en «Bajas», y su clase cierra con la acumulada al 31-dic de los que siguen) y
`activos-reportes.test.ts`. Sin la migración falla §3a, y también con tres mutantes (`dep_open` al
31-dic, el mensaje de doce meses, `months_expected` siempre 12); con `dep_open` sin las bajas de
antes de `opening_at` falla §3e, y si además se sacan del cargo y de «Bajas», §3g.

**Contabilidad → Plan de cuentas → «Clasificar gastos, movimientos de caja y compras»:**

- **`acct_classification_list` v3** (API, `accounting.view`) = v2 (`20261016110000:634`) con
  `jsonb_agg(x.j order by x.k desc, x.at desc)` en `cash_movements` y `purchases`: lo que no tiene
  cuenta va primero (del más nuevo al más viejo) y después lo clasificado, como ya hacía `expenses`. La
  v2 elegía bien las 300 filas en el subselect, pero la agregación ordenaba el boolean «sin cuenta» de
  menor a mayor y los dejaba al final (en la base del dueño, dos entradas de octubre detrás de unas 130
  filas; el Resumen manda ahí a clasificarlas).

Prueba: `verificar-contabilidad.sql` §17 (un movimiento clasificado más nuevo que dos sin cuenta, y lo
mismo con tres compras: el orden es sin cuenta nuevo, sin cuenta viejo, clasificado). Sin la migración
falla §17a; con la de las compras sin el cambio, §17b.

### Finanzas: una sola proyección y la depreciación sin cerrar (D111; lote 4, frente p3; migración `20261103124000`)

Revisión visual del 3-nov. Solo cambia lo que se lee; las dos funciones conservan
`revoke … from public, anon` y `grant … to authenticated` (guardia `finance_guard`).

- **`finance_projection` v4** = v3 (`20261027600000:240`) más `actual_ex_vat` (lo real del mes menos
  el IVA incluido hasta el corte, `finance_vat_between`, la regla de `daily_points` y `finance_pnl`),
  `projected_ex_vat` (eso más, por cada día que falta, el promedio sin IVA de su día de la semana) y
  `avg_ex_vat` en cada día de `by_weekday`. Las cifras con IVA (`actual`, `projected`, `low`, `high`,
  `avg`, `sd`) no cambian. D111: la meta de Finanzas → Resumen usa `projected_ex_vat`.
- **`finance_pnl` v9** = v8 (`20261029290000:420`) más `depreciation_pending` por mes: el mes terminó
  (hora de Quito), `asset_settings.start_period` es ese mes o anterior, hay un bien que no es terreno
  disponible hasta el fin del mes y sin baja antes de su inicio, y no hay `depreciation_periods` de ese
  mes. Ninguna cifra cambia; Resultados lo avisa.

Prueba: `verificar-finanzas.sql` §19 (junio de 2025 con IVA general: 44,77 sin IVA, las ventas netas de
Resultados y la suma de `daily_points` sin IVA; en el mes en curso, lo que resta cada día de la semana
es el IVA promedio de `daily_points` y lo proyectado sin IVA es lo real sin IVA más esos promedios) y
§20 (Activos desde junio de 2025: un terreno solo no avisa; con una cocina, junio cerrado no, julio sin
cerrar sí, mayo no, el mes en curso no). Sin la migración falla §19a; mueren cuatro mutantes (el
promedio sin restar el IVA, lo proyectado con el patrón con IVA, sin excluir el terreno, sin mirar el
periodo cerrado). `estados-claros-sql.test.ts` cuida que las cinco funciones de las dos migraciones
del frente sean la anterior con su cambio y nada más, con sus permisos; como pide D83, el bloque de
D84 de `contabilidad-norma.test.ts` pasa a fijar el lugar de la v8 de `finance_pnl` en la cadena
(`sameButChangesThen`) y la vigente la cuida la prueba nueva.

### «Producción posible» en Inventario y el mínimo efectivo en las compras sugeridas (D48; F-307, F-322; migración `20261029220000`)

«Con el stock actual podrías generar…» de Finanzas → Resumen se calculaba en TypeScript
(`stockProjection`): cada plato como si todo el stock fuera suyo, y la suma. Con insumos compartidos
contaba la misma papa varias veces (la prueba esperaba 25 donde lo posible era 20; con la base del
dueño, 589,85), con el precio con IVA, sin las recetas de variante ni de combo, y leía la carta con
la RLS de quien miraba: el dueño y Contabilidad veían cifras distintas (F-307). Pedido 5a del dueño:
pasa a Inventario con una cifra que sí se puede lograr.

- **`inventory_production_possible(p_weeks int default 8)`** (`authenticated`; `SECURITY DEFINER`,
  `STABLE`, `search_path = public`; sin EXECUTE para `public` ni `anon`). La guardia de
  `inventory_valuation`: el dueño, `inventory.view`, `inventory.manage` o `finance.view` (la tarjeta
  de Finanzas); los demás, `forbidden`. Todos ven la misma cifra. `p_weeks` de 1 a 12.
  1. **Los platos:** activos, sin archivar y con receta del plato (`recipe_lines_for(plato, null,
     false)`).
  2. **La mezcla:** lo vendido de esos platos desde `hoy − 7 × semanas` hasta ayer (día de Quito, por
     `order_sale_at`, sin canceladas, líneas `normal`: las ventas de Finanzas), por plato, variante
     (`menu_variant_key`, también las líneas viejas con solo la etiqueta) y combo; el peso de cada
     opción son sus porciones. Sin ventas en la ventana, partes iguales entre los platos
     (`fallback_equal_shares`).
  3. **Lo que pide cada opción:** `recipe_lines_for(plato, variante, combo)` (la receta de la
     variante o la del plato, y la del combo). Un insumo archivado cuenta como sin stock. Una opción
     que hoy no alcanza para una porción entera sale de la mezcla (`sample.unavailable_portions`).
  4. **Agotamiento:** se vende la mezcla de lo que queda hasta que se acaba un insumo (`t =
     min(queda / lo que pide una porción de la mezcla)`); los platos que lo usan salen y los demás
     siguen en la misma proporción, hasta que no queda ninguno. Cada vuelta acaba al menos un insumo.
     Las porciones no dependen de si quien quería un plato agotado pide otro o se va.
  5. **A porciones enteras sin pasar del stock:** el entero de abajo de cada opción y, de la mayor
     fracción a la menor (y de la más vendida a la menos), una más si todavía alcanza.
  6. **Sin IVA:** el precio de `create_order` (la variante; sin variante, el plato o el promedio de
     sus variantes; más `combo_extra_price` en combo) ÷ (1 + tarifa/100), con `sri_tax_rate` de la
     categoría del plato, hoy, el régimen del local principal y su catastro turístico (la regla de
     `order_tax_lines` y `finance_vat_between`); sin tarifa vigente, 0 %.
  Devuelve `{ok, weeks, sample: {from, to, portions, unavailable_portions, fallback_equal_shares},
  achievable: {portions, net}, first_to_run_out: {id, name, unit, quantity}, days_covered, dishes:
  [{id, name, possible_alone, achievable, unit_price_net, net}]}`: `first_to_run_out` es el primer
  insumo que se acaba (en un empate, por nombre); `days_covered`, los días hasta entonces al ritmo de
  venta de esos platos (null sin ventas); `possible_alone`, lo de «Agotado»
  (`menu_portions_available`, la receta del plato); `unit_price_net`, el promedio de lo alcanzable
  (sin porciones, el de la carta); los platos, de la venta más alta a la más baja. 70 ms con la base
  del dueño.
- **`inventory_coverage_rows` v3 (F-322):** `min_quantity` es el **mínimo efectivo**, el mayor entre
  el manual y la receta del plato × su objetivo de los platos activos (la regla de `computedMinimums`
  y `effectiveMinimum` de `lib/inventory-pure.ts`, con la que Inventario colorea), y la compra
  sugerida lo completa; sin insumos archivados, y `dishes` sin platos ocultos. Marketing → Compras
  (`mkt_inventory_coverage`) y el lote semanal de Contenido salen de aquí. Antes, un insumo con 1 kg
  y un objetivo de 20 porciones de 0,16 kg estaba «Bajo» en Inventario y Compras sugería 0, y uno
  archivado salía con su mínimo.
- **`inventory_coverage_rows` v4 (D109, migración `20261103120000`):** la compra sugerida de lo que
  se cuenta por piezas (`unit` en `unidad`, `botella`, `paquete` o `docena`, las unidades de conteo
  de `lib/purchase-catalog.ts`) es entera y hacia arriba, `ceil(round(falta, 3))`: el redondeo previo
  evita que el ruido de la división (3/7 × 14 = 6,00000000000000000002 en `numeric`) sume una pieza.
  Lo que se pesa o se mide (kg, g, litro, ml u otra unidad) sigue con tres decimales. Lo que falta se
  calcula una vez en un `lateral`; la cobertura, la demanda, la tendencia, el orden y los permisos no
  cambian. Antes, «Comprar 59,571 unidad» de pan; ahora 60. Prueba: `verificar-compra-en-piezas.sql`
  (sin la migración falla con «sugiere 5.600 y debía 6»).
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman
  `inventory_production_possible`.

Con la base del dueño (29-oct): la cifra vieja, 589,85 (43 platos, 131 porciones sumando máximos);
la nueva, **160,85 sin IVA** (42 porciones; el régimen es RIMPE negocio popular, IVA 0 %): 864 de
las 2 352 porciones vendidas en 8 semanas son de platos que hoy no alcanzan para una porción (hay 10
insumos en cero), y Papas (0,40 kg) se acaba primero, en ≈ 0,2 días. Ningún insumo pasa de su stock con lo alcanzable, y
cada opción queda a menos de una porción de su parte de la mezcla (43,04 porciones antes de
redondear).

Prueba: `verificar-produccion-posible.sql` (en `suite.json`) §1 (el caso de la prueba vieja: «si
solo» 3 y 2, 1 Rack y 2 Hamburguesas, 15,00, nunca 25 ni más de 20), §1b (acabado un insumo, los
platos que no lo usan siguen), §2 (3 : 1 da 3 Rack y 1 Hamburguesa y 56 días; 12 semanas; sin
canceladas ni cortesías), §3 (variante, combo, archivado y oculto), §4 (11,50 con el 15 % → 10,00),
§5 (quién: el dueño, `inventory.view`, `inventory.manage` y `finance.view` ven lo mismo; los
demás, `forbidden`; `anon` no la ejecuta; las semanas), §6 (F-322: 3,2 → 2,2; el manual 4 → 3; sin
archivados) y §7 (la invariante con cinco platos que comparten tres insumos: nunca pasa del stock ni
de «si solo», y «si solo» es lo de `menu_portions_available`). Sin la migración falla, y también con
quince mutantes (la suma de máximos, la regla del plan, una sola vuelta, sin redondeo, sin la receta
de la variante, sin el combo, con IVA, sin `finance.view`, con archivados, con canceladas, la
ventana, EXECUTE para `anon`, y en F-322 el mínimo manual, los insumos archivados y el objetivo de un
plato oculto). `verificar-inventario.sql`, `verificar-recetas-variantes.sql`, `verificar-finanzas.sql`,
`verificar-ia-datos.sql`, `verificar-platos-agotados.sql`, `verificar-permisos-finanzas-inventario.sql`
y `verificar-archivar.sql` siguen en verde con la migración.

### La orden y el plato registrados por error (D61, D62; F-253, F-254, F-256; migración `20261029230000`)

Desde F-246 toda orden de «Nueva orden» nace «preparando»: `cancel_order` no la cancela y
`void_order` → `order_void_waste` mandaba a merma todo lo descontado aunque nadie hubiera cocinado
(F-253). Un plato agregado por error a un ticket sin cobrar no tenía salida (F-254). Decisiones del
dueño del 29-oct y del 30-oct (`docs/09`, D61 y D62; reglas completas en `docs/03`).

- **`order_action_reasons`:** la migración vuelve a sembrar la lista entera (`on conflict (action,
  code) do update`) con tres filas más: `('void', 'entry_error', 5)`, `('removal', 'entry_error', 4)`
  y `('removal', 'wrong_dish', 5)`, sin nota obligatoria; los códigos y sus textos ya existían en
  `cancel` y en `remake`.
- **`order_void_waste` v2** (interna): con `entry_error` lo descontado vuelve como `devolucion` al
  costo con que salió la venta (`unit_cost` nulo, como al cancelar), con el motivo «Pedido registrado
  por error», sin merma, y devuelve `false`. Con otro motivo, como la v1.
- **`order_remove_item` v4** (interna): con `entry_error` no hay merma aunque la cocina haya empezado
  (la devolución dice «Plato registrado por error»). Recibe lo pedido también sin guardar (`p_req.id`
  nulo, desde `remove_unpaid_item`): el ajuste `removal` guarda `amount` y `service_share` en 0 (son
  lo devuelto: Finanzas → Pérdidas suma `amount` como dinero devuelto y `acct_order_target` resta
  `service_share` de lo devuelto), `refund_request_id` nulo, y el evento «ajuste» dice «Quitado N×
  plato (sin cobrar)» con el motivo en `reason_code`.
- **`void_order` v8:** con `entry_error`, solo el dueño (`is_admin()`; el personal recibe
  `forbidden` aunque tenga `orders.adjust`); R1 lo acepta (cobrado, `refund_request_required`) y su
  mensaje lo nombra («…o se registró por error», conserva «no se devuelve el dinero»).
- **`request_refund` v4:** R1 acepta `entry_error` (la misma lista y el mismo mensaje).
- **`decide_refund` v7:** aprobar una devolución o un plato quitado con `entry_error` y la cocina
  empezada lo hace solo el dueño (`forbidden` a quien tiene `payments.refund`); retirarla o
  rechazarla, como siempre. La nota de crédito sigue por `orders_credit_note_request` (pendiente con
  datos, bloqueada a consumidor final, F-24).
- **`remove_unpaid_item(p jsonb)`** (`authenticated`; `SECURITY DEFINER`, `search_path = public`; sin
  EXECUTE para `public` ni `anon`). `p = {order_id, item_id, quantity, reason_code, note}`. En orden:
  sin sesión o sin perfil del personal, `forbidden`; `p` que no es objeto, `invalid_input`; el pedido
  (`try_uuid`, `order_in_my_tenant`), `not_found`; el motivo, solo `entry_error` o `wrong_dish` con
  `order_reason_ok('removal', …)`, `invalid_input`; bloquea la orden; `entry_error` con
  `order_kitchen_started` y sin `is_admin()`, `forbidden`; sin el dueño ni `orders.adjust` en la
  sucursal, `forbidden`; cancelada o cobrada, `invalid_state` con su mensaje; `order_items_blocker`
  (la regla de «Agregar platos», F-247), `invalid_state` con el suyo; `wrong_dish` sin la cocina
  empezada, `invalid_state`; la línea (bloqueada, `normal`), `not_found`; la cantidad (`try_int`, de 1
  a `quantity`), `invalid_input`; la orden sin platos, `invalid_state`; `recent_password_auth()`,
  `password_required`. Arma lo pedido como `refund_requests%rowtype` sin insertarlo (el monto, el plato
  más `order_service_share`) y llama a `order_remove_item`: bloquea los insumos por id, baja la línea,
  `subtotal`, `service_charge` y `total` (el UPDATE avisa a la tarjeta por Realtime). Bitácora
  `orders.item_removed_unpaid` (área Órdenes) con la línea, cuántos, el monto, el motivo, `waste` y el
  total antes y después. Responde `{ok, order_id, removed, amount, waste}`. Sin dinero: ni
  `refund_requests`, ni `order_refunds`, ni caja, ni nota de crédito (una orden sin cobrar no tiene
  factura).
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman
  `remove_unpaid_item`; `AUDIT_ACTIONS` suma `orders.item_removed_unpaid`.

Lo que no cambia: las firmas y los permisos de las cinco funciones que ya existían, `cancel_kind`
(`void`: no hay «Deshacer»), la nota de crédito y los libros de una devolución, y los datos (la
migración no toca pedidos ni inventario).

Prueba: `verificar-registrada-por-error.sql` (en `suite.json`) §0 (permisos y motivos), §1 (sin
cobrar: el personal con `orders.adjust` recibe `forbidden`, la contraseña vieja `password_required`
y el dueño anula sin merma, sin «Deshacer»), §2 (la guardia: otro motivo sigue a merma), §3 (cobrada
al crearla: R1 con otro motivo, la caja pide, el gerente no aprueba pero sí rechaza, el dueño
aprueba), §4 (con factura: la nota de crédito bloqueada a consumidor final y pendiente con datos), §5
(`remove_unpaid_item`: quién con cada motivo, la forma, el error de registro sin merma, «Salió otro
plato» con merma, lo último, lo cobrado, la contraseña, la regla de agregar y una orden «nueva»), §6
(cobrada, el plato por error en dos pasos) y §7 (cobrada, «Salió otro plato» en dos pasos). Sin la
migración fallan todos los bloques menos §2, y la suite detecta 16 mutantes. Las unitarias
`registrada-por-error-sql.test.ts` (cada función es la anterior con sus cambios, y nada más; el orden
de las comprobaciones de la RPC nueva; la siembra) y `registrada-por-error.test.ts` (el espejo del
panel y los textos). Con la migración siguen en verde `verificar-cancelar`, `-quitar`,
`-quitar-con-rechazada`, `-reservas`, `-agregar-platos-ticket`, `-servicio-en-mesa`,
`-decisiones-del-flujo`, `-pedidos-del-negocio`, `-bitacora-por-area`, `-auditoria-dinero`,
`-perdidas`, `-perdidas-reporte`, `-reautenticacion-pedidos`, `-ajustes`, `-tarjeta-en-linea`,
`-comprobante-despues`, `-anticipo-devolucion` y `-motivos-en-conservacion`.

### Corregir la forma de pago de un cobro, con o sin factura (D100; F-256; migración `20261030150000`)

Con Facturación encendida todo cobro sale con su factura, y una forma de pago mal anotada no tenía
arreglo: el PATCH lo rechaza `orders_action_guard` (D51, F-130) y revertir responde `has_invoice`.
Respuesta del dueño a la pregunta 3 (30-oct): «como diga la ley», fácil y con la seguridad primero.
La norma y los casos, en `docs/22` §2.7; las reglas de la caja y de la tarjeta, en `docs/03`.

- **`refund_requests`:** el tipo `payment_fix` (`refund_requests_kind_check`) y la columna
  `new_method text` (efectivo, tarjeta o transferencia; `refund_requests_new_method_check`). El CHECK
  `refund_requests_payment_fix_check` exige la forma correcta solo en ese tipo y distinta de
  `method` (la del cobro al pedirla). `reason_code` es `wrong_method` («Me equivoqué de forma de
  pago», de la lista de revertir) y `note`, qué pasó (3 a 300). `cash_session_id` es el turno que se
  afecta: el del cobro (tiene que seguir abierto) o, si pasa a efectivo, el turno abierto de quien
  pide.
- **`credit_note_requests.cause`** suma `payment_fix`: la nota de crédito por el total de una factura
  que se reemplazó (pendiente) o, a consumidor final, la solicitud bloqueada con la regla del SRI.
- **`sri_payment_code(p_order, p_method, p_card_code)`** y **`sri_invoice_payments(p_order,
  p_payment, p_total, p_card_code)`** (internas): el código de la Tabla 24 (efectivo 01, transferencia
  20, tarjeta el tipo que aprobó PayPhone o el de la configuración) y el reparto con el anticipo de
  una reserva (`payments` de 2 a 6 formas o nulo con una sola), sacados tal cual de
  `prepare_invoice` v10 para que la factura del cobro y la corrección usen la misma regla.
- **`order_payment_fix_case(o)`** (interna): `no_invoice` (sin factura de venta, o anulada),
  `invoice_pending`, `invoice_rejected` (devuelta o no autorizada), `invoice_in_flight` (firmada,
  recibida o con `claimed_until` vigente), `invoice_authorized` (con datos) o
  `invoice_final_consumer`.
- **`order_payment_fix_apply(o, r)`** (interna, la llama `decide_refund`): bloquea la factura de
  venta y mira su caso con ella bloqueada; en camino al SRI, `P0001` y nada cambia. Si la factura ya
  dice la forma correcta (el anticipo de la reserva pagó todo con otra), el caso es
  `invoice_unchanged`. Cambia `orders.payment_method` y `cash_session_id` (en efectivo, el turno de
  la solicitud; en otra forma, ninguno: `orders_cash_session` solo corre al cambiar
  `payment_status`) con el motivo en `ojo.order_reason`. Por enviar, devuelta o no autorizada: la
  misma fila con `payment_code`/`payments` nuevos, `status = 'pendiente'`, `next_attempt_at = now()`
  y `claimed_until` nulo (mismo número y misma clave; la Edge Function la firma de nuevo desde la
  fila), un intento `service = 'correccion'` (origen `manual`, quien autorizó) y `sri_dispatch_now`.
  Autorizada con datos: si el ambiente del emisor ya no es el de la factura o ya hay una nota por
  revisar de la factura entera, `P0001`; si no, la vieja queda autorizada con `order_id` nulo y
  `replaced_order_id` (como `reissue_invoice`), `prepare_invoice` saca la nueva (con
  `ojo.invoice_auto`), se comprueba que va al mismo comprador (si el pedido ya no tiene sus datos,
  `P0001`), queda la solicitud `payment_fix` pendiente por el total, un intento `correccion` en la
  vieja y el envío inmediato de la nueva. A consumidor final: una solicitud `payment_fix` bloqueada
  con la nota del SRI (una sola por factura). Devuelve `{case, from, to, invoice_id, number,
  new_invoice_id, replaced_number, credit_note_request_id}`.
- **`request_payment_fix(p jsonb)`** (`authenticated`; `SECURITY DEFINER`, `search_path = public`; sin
  EXECUTE para `public` ni `anon`). `p = {order_id, new_method, note}`. En orden: sin sesión o sin
  perfil del personal, `forbidden`; `p` que no es objeto, `invalid_input`; el pedido (`try_uuid`,
  `order_in_my_tenant`), `not_found`; bloquea la reserva de la cuenta y el pedido; sin el dueño ni
  `payments.confirm` o `payments.refund` en la sucursal, `forbidden`; la forma (de la lista y
  distinta) y la nota, `invalid_input`; no cobrado o cancelado, sin dinero, en línea o con otra
  solicitud pendiente, `invalid_state`; la factura en camino al SRI, `invalid_state`; el turno del
  cobro cerrado, `invalid_state`; a efectivo sin turno abierto (Caja encendida, no el dueño),
  `cash_session_required`. Inserta la solicitud, toca el pedido (Realtime) y deja
  `orders.payment_fix_requested`. Responde `{ok, request_id, kind, case, from, to}`.
- **`decide_refund` v8** = v7 (`20261029230000`, D61) con tres cambios: `v_fix`; el aviso del turno
  cerrado dice, en una corrección, si es el del cobro (va con el contador) o el de quien la pidió;
  y la rama `payment_fix` antes de la de `revert`: `order_payment_fix_apply` dentro de un bloque que
  atrapa `P0001` (responde `invalid_state` y la solicitud sigue pendiente), la solicitud autorizada,
  `cash_alert_check` de quien pidió si salía de efectivo y `orders.payment_fixed` con lo que hizo.
  Quién decide, la contraseña de hace menos de 5 minutos, rechazar y retirar, como siempre.
- **`log_order_event` v4:** el evento `metodo` guarda `reason_code` y, si una RPC puso el motivo, la
  nota después de «X → Y» (`cash_voids` sigue buscando «efectivo →» al inicio).
- **`order_refund_request` v4:** suma `new_method` en una corrección. **`cash_voids` v6:** el cambio
  de forma de pago de una corrección autorizada es de quien la pidió (como el cobro revertido).
- **`prepare_invoice` v11** = v10 con los dos ayudantes y la «factura ya emitida» solo de venta
  (`doc_type = '01'`, como el índice único): la nota de crédito de una factura reemplazada conserva
  el pedido. **`issue_credit_note` v5** = v4 con `order_id = coalesce(order_id, replaced_order_id)`.
- `funciones-publicas.json` y la matriz §4b de `verify:schema` suman las cinco; `AUDIT_ACTIONS`,
  `orders.payment_fix_requested` y `orders.payment_fixed`; `lib/database.types.ts`,
  `request_payment_fix`.

Lo que no cambia: con factura el cobro no se revierte (`request_revert` sigue en `has_invoice`), el
PATCH de la forma de pago sigue rechazado (también al dueño), el comprador de una factura no se
corrige desde aquí y la migración no toca datos.

Prueba: `verificar-corregir-cobro.sql` (en `suite.json`) §0 (permisos y CHECK), §1 (quién, la forma
y los estados), §2 (sin factura y con Caja: los dos pasos, el turno que sigue a la forma, el turno
cerrado, las alertas a nombre de quien pidió), §3 (por enviar: la misma factura con su clave, el
envío inmediato, la que ya decía la forma, la cuenta de una reserva con anticipo), §4 (devuelta, no
autorizada y en camino), §5 (autorizada con datos: factura nueva, nota de crédito por el total que
conserva el pedido, otra corrección después; y lo que no cambia nada: el comprador, la nota por
revisar, el ambiente), §6 (consumidor final) y §7 (permisos al decidir, rechazar, retirar, vencer,
el PATCH y `has_invoice`). Sin la migración falla; atrapa 14 mutantes. Las unitarias
`corregir-cobro-sql.test.ts` (cada función es la anterior con sus cambios, y nada más) y
`corregir-cobro.test.ts` (la tarjeta y los textos); `registrada-por-error-sql.test.ts` fija la v7
de `decide_refund` en la cadena (D83).

### Las facturas de pruebas caducan y los requerimientos buscan por cédula o RUC (D101; F-372, F-371; migración `20261030155000`)

- **D101 (F-372):** una factura o nota de crédito del ambiente de pruebas nace con `keep_until` =
  emisión más el plazo del contacto de un pedido (`invoice_test_keep_until`, interna:
  `contact_retention_days`, 90 por omisión; trigger `trg_electronic_invoices_test_keep`, `before
  insert`, solo si viene nulo). Las de producción siguen con sus 7 años y su trigger de
  conservación. **`invoices_expired` v2** y **`purge_invoice` v2** (solo `service_role`) miran
  `keep_until` en los dos ambientes; la bitácora `sri.invoice_purged` dice el ambiente. La
  limpieza diaria (`receipt-cleanup`, sin cambios) borra los archivos y después la fila, con sus
  líneas, intentos y solicitudes. La migración llena `keep_until` en las de pruebas que no lo
  tienen (no borra nada).
- **F-371:** **`authority_subject_data` v2** (firma nueva con `p_identification`; la vieja se
  borra) halla también los pedidos por `digits_only(orders.billing_id)` y los comprobantes de sus
  pedidos, la factura reemplazada de uno de ellos (`replaced_order_id`) y los emitidos a su
  `buyer_id` en el periodo (del negocio de quien exporta), con `doc_type`, `buyer_id_type` e
  `invoices_count`. **`authority_subjects_error` v2** acepta la clase `ruc` (13 dígitos).
  **`authority_request_export` v2:** la cédula y el RUC buscan por esa identificación; sin cuenta, el
  titular se halla solo si aparece en un pedido o un comprobante del periodo.

Prueba: `verificar-sri.sql` §4 (crece: la de pruebas nace con su plazo, la vencida se purga con sus
líneas y su bitácora, la vigente no; las de la base ya vencidas pasan a mañana dentro del bloque) y
`verificar-requerimientos-identificacion.sql` (en `suite.json`); la unitaria
`facturas-de-prueba-y-requerimientos.test.ts`.

### Finanzas e Inicio con una sola regla (D71, D72, D73; F-258, F-283, F-304, F-305, F-310; migración `20261029290000`)

La revisión E5 encontró que las cifras de dinero no decían lo mismo en todas las pantallas: el
«Pendiente» del Inicio contaba como por cobrar lo que ya pagó el anticipo de una reserva (F-310); la
utilidad, el margen, la meta y la salud usaban las ventas con IVA y no restaban la nómina de RRHH,
que Resultados sí resta (F-304, F-305); el flujo de caja borraba hacia atrás lo devuelto de un
pedido, que desaparecía del día en que se cobró y no salía el día de la devolución (F-258, el gemelo
de F-198); y Resultados no restaba las liquidaciones ni las utilidades, que Contabilidad lleva a
5.2.08–5.2.10, mientras el flujo no tenía ningún sueldo (F-283).

- **Tres internas** (`SECURITY DEFINER`, `STABLE`, `search_path = public`; sin EXECUTE para
  `public`, `anon` ni `authenticated`):
  - **`order_refund_service(order_refunds)`**: el 10 % de servicio dentro de una devolución. La del
    pedido entero devuelve su `total`, con el servicio, y anularlo no cambia `service_charge`: es
    ese; la de un plato, el `service_share` que guardó `order_remove_item` en su ajuste
    (`order_adjustments` por `refund_requests.refund_id`; sin ajuste, 0).
  - **`order_service_collected(orders)`**: el 10 % que entró con el cobro: `service_charge` más el
    servicio de cada plato quitado después (quitar un plato baja `service_charge`).
  - **`order_cash_collected(orders)`**: lo que entró a la caja por el pedido el día del cobro:
    `order_net_sale − order_advance_applied` más lo devuelto después al quitar un plato, sin su
    servicio. A una cuenta con una parte pagada por el anticipo no se le devuelve ni se le quita
    nada desde Órdenes (`request_refund` y `request_item_removal` responden `reservation_advance`:
    se resuelve desde la reserva), así que lo que restó el anticipo no cambia después.
- **`daily_points` v9** (cambia el tipo de retorno: `drop function` y `create function`; los mismos
  permisos): igual a la v8 salvo `collected`, que suma lo cobrado entero y, de las cuentas sin
  cobrar, lo que ya pagó el anticipo (D71: la regla del por cobrar del flujo; los dos `coalesce`
  evitan un null el día con anticipo y sin cobros), y dos columnas: `vat`, el IVA incluido en las
  ventas del día con `finance_vat_between` (la regla de la factura, la de Resultados), y `payroll`,
  el costo del empleador de las nóminas aprobadas o cerradas cuyo periodo es el mes (la consulta de
  `finance_pnl`) ÷ los días del mes: el mes entero suma el costo exacto. La nómina sale solo con
  `finance_guard()` (el dueño o `finance.view`); con `expenses.manage` sola, que lee esta función
  para las compras del mes, llega en 0.
- **`orders_kpis` v2**: `collected_today` = Σ (`order_cash_collected` + `order_service_collected`)
  de lo cobrado hoy, ahora también si después se devolvió entero (`reembolsada`), más los anticipos
  verificados hoy; `service_collected_today` = Σ `order_service_collected`. D50 sigue valiendo:
  `collected_today − service_collected_today = finance_cashflow(hoy, hoy).inflow`.
- **`finance_cashflow` v7**: lo cobrado de un pedido (`order_cash_collected`) queda el día que entró
  también si después se devolvió entero o se le quitó un plato; cada devolución de un pedido
  (`order_refunds`) sale el día que se autorizó, sin el 10 % que nunca entró como ingreso
  (`order_refund_service`), junto a las del anticipo (F-198) en `refunds`; la nómina cerrada sale
  por su neto el último día de su mes (la fecha del asiento de `acct_payroll_target`) en la columna
  nueva `payroll`, como estimación: el pago real, el IESS y las retenciones no se registran (F-216).
  `outflow`, `net`, el saldo y los totales la incluyen; por cobrar, por pagar, el ritmo y la
  proyección no cambian de fórmula.
- **`finance_pnl` v8** (sobre la v7 de D69, `20261029275000`: D84): la línea `settlements` («Salidas y
  utilidades», después de la nómina), que
  `operating_total`, `operating_result` y `result` incluyen: el desahucio y las indemnizaciones de
  las liquidaciones aprobadas o pagadas, por su fecha de salida (la lista de conceptos de
  `acct_termination_target`: `desahucio`, `dismissal_indemnity`, `ineffective_dismissal_indemnity`,
  `disability_indemnity` y `vacation_art74_surcharge`), y la participación de utilidades y el
  salario digno aprobados o pagados, al 31-dic de su ejercicio (como `acct_profit_sharing_target`).
  Los décimos y las vacaciones de una liquidación no entran: salen de sus provisiones, ya contadas
  en el costo del empleador de cada nómina; desde D68, lo que la provisión no cubre va al gasto en los
  libros y aquí no se resta (F-366, lo decide el contador). `finance_budget_report` (el punto de
  equilibrio) todavía no suma `settlements`.
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` (escritos a
  mano hasta que se aplique y se corra `npm run types:gen`) suman las tres internas; los tipos de
  `daily_points` ganan `payroll` y `vat`.

Con la base del dueño (ensayo del 30-oct, dentro de una transacción que se deshizo): `daily_points`
de junio a octubre de 2026 da lo mismo día por día (ventas y cobrado 26 382,40: toda venta está
cobrada y ninguna cuenta sin cobrar tiene anticipo), IVA 0,00 (RIMPE negocio popular) y nómina 0. El
flujo del 1-jul al 29-oct pasa de 26 382,40 a 26 690,80 de entradas y de 0,00 a 308,40 de
devoluciones: los 12 pedidos devueltos enteros (190,15) y los 12 platos quitados (118,25) vuelven a
su día de cobro y salen el día de su devolución, que en esa base fue el mismo, así que en los 23 días
que cambian el neto queda igual (4 655,06 en total). Resultados de julio a octubre no cambia (las 4
liquidaciones están anuladas y no hay utilidades). Tiempos con 400 días: `daily_points` de 34 a
≈ 70 ms y `finance_cashflow` de 0,64 a 0,85 s (en otra corrida, de 0,86 a 1,1–1,6 s, con otros
ensayos a la vez); `orders_kpis`, 9 ms.

Prueba: `verificar-finanzas.sql` §14 (la cuenta de 20 con 10 de anticipo: el cobrado sube 10 más lo
cobrado entero y el «Pendiente» sube 10, igual que el por cobrar), §15 (con IVA general, el IVA de
junio es el de Resultados, 6,73, y el del día 10, 2,61; las ventas siguen con IVA), §16 (la nómina
cerrada de junio suma 1 000 en el mes y 100 en tres días; el borrador no; con `expenses.manage`, las
compras sí y la nómina en 0), §17 (cobrados ayer y devueltos hoy: la entrada de ayer no cambia, hoy
salen 60 sin el 10 % y «Cobrado hoy» − el 10 % sigue siendo el flujo, también con un plato quitado el
mismo día del cobro) y §18 (la nómina cerrada sale el 30-jun por su neto, 724,40, y la aprobada sin
cerrar no; Resultados resta el desahucio aprobado, 100, y no los décimos ni las vacaciones ni una
liquidación en borrador, y 250 de utilidades al 31-dic). Sin la migración fallan las cinco, y
también con doce mutantes (la nómina sin la guardia, prorrateada por los días del rango o la
aprobada en el flujo; la devolución con el 10 %; el 10 % de hoy sin el del plato quitado o el
«Cobrado hoy» del plan; el plato quitado que no vuelve a su día; el neto sin la nómina; las salidas
con las provisiones, en borrador o fuera del resultado; el cobrado sin el anticipo).
`verificar-sembrador-finanzas.sql` §2a cambia citando D73: su fórmula del flujo suma lo devuelto en
su día de cobro y comprueba las devoluciones día por día (sin la migración fallan 4 días de marzo).
`verificar-anticipo-revision.sql`, `verificar-reservas.sql`, `verificar-columnas-protegidas.sql`,
`verificar-servicio-en-mesa.sql`, `verificar-permisos-finanzas-inventario.sql`,
`verificar-permisos-carta-gastos.sql`, `verificar-ajustes.sql`, `verificar-anticipo-devolucion.sql`,
`verificar-anular.sql`, `verificar-reserva-stock.sql` y `verificar-quitar.sql` siguen en verde con
la migración.

### «Cobrar» cobra el total que vio la caja (D74, D75; F-257, F-261, F-262; migración `20261029300000`)

«Nueva orden» → «Cobrar» mostraba y confirmaba los platos sin el 10 % de servicio mientras
`create_order` cobraba con él, y `create_order` cobrado no recibía el total que vio la caja (el
hueco que F-249 cerró en la tarjeta; latente con el servicio en 0, F-257). Al agregar platos a un
ticket el servicio se redondeaba por tanda (F-261). Y en la cuenta de una reserva F-249 comparaba el
total, no lo que falta: un pago del anticipo registrado con «Cobrar» abierto dejaba cobrar el monto
viejo (F-262). La regla del servicio no es «subtotal × %» (como decía el plan de arreglos):
`order_lines_service` lo calcula sobre la base sin IVA de cada línea, con la tarifa de su
`tax_category` y el régimen del emisor; con el 15 % esa fórmula daría un total que la base
rechazaría siempre. Por eso la pantalla le pregunta a la base.

- **`quote_service_charge(p_order_type, p_lines, p_branch default null)`** (`authenticated`;
  `SECURITY DEFINER`, `STABLE`, `search_path = public`; sin EXECUTE para `public` ni `anon`): el
  servicio de unas líneas con la regla de `create_order`. Solo el personal: sin sesión o sin ser el
  dueño ni tener `orders.create`, `forbidden`; con `orders.create` en otra sucursal, `forbidden`
  («No tienes permiso para registrar pedidos en esa sucursal.»). Valida antes de castear, con los
  topes y los códigos de `create_order`: el tipo (`invalid_order_type`), la lista
  (`empty_cart`), 50 líneas (`too_many_items`), cada cantidad de 1 a 99 (`invalid_quantity`), el
  plato como uuid y el subtotal como número ≥ 0 (`invalid_input`). La sucursal es la indicada (del
  negocio y abierta; si no, `invalid_input`) o la principal, la de los pedidos del panel.
  `p_lines = [{menu_item_id, quantity, subtotal}]`, cada porción de «Agrégale» como su propia línea
  (como las líneas hijas de `create_order`). Devuelve `{ok, branch_id, order_type,
  service_charge_pct, service_charge}`. No escribe nada: el total lo decide `create_order`.
- **`create_order` v28** (la v27 de `20261028021000` con dos cambios, y nada más): (a) F-261, en
  modo agregar (`ojo.append_order`: el ticket y la cuenta de una reserva) el servicio es
  `order_lines_service` de **todas** las líneas de la orden (las de `order_items`, también las
  quitadas, que valen 0, más las nuevas) menos el que ya tenía; la escritura de la sección 5 suma
  esa diferencia y la orden queda con el servicio de todo, con un solo redondeo. (b) F-257, solo el
  pedido que el panel registra cobrado (`v_is_admin`, sin modo agregar, sin cuenta de reserva y
  `payment_status = 'pagada'`) con `expected_total`: lo valida con `try_numeric` (si no,
  `invalid_input` «El total del cobro no tiene el formato esperado.») y, si `round(expected_total,
  2)` no es platos + envío + servicio, responde `invalid_state` con el total de la base (el mismo
  mensaje de F-249) antes de reservar stock o escribir. Sin `expected_total`, la web, la API y lo
  que no llega cobrado, como antes. No suma códigos de error; la firma, los permisos y el
  comentario (que suma F-257 y F-261) siguen.
- **`confirm_payment` v6** (la v5 de `20261028021000` con `expected_due`, y nada más): justo
  después de mirar `expected_total` (F-249), con la reserva y el pedido ya bloqueados, valida
  `expected_due` con `try_numeric` (`invalid_input` «Lo que falta cobrar no tiene el formato
  esperado.») y, si no es `total − order_advance_applied(pedido)`, responde `invalid_state` («Lo
  que falta cobrar cambió mientras cobrabas: ahora falta X USD. Revísalo y vuelve a cobrar.») y no
  cobra. Sin él, como antes.
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman
  `quote_service_charge`.

En la pantalla (`docs/03`): «Nueva orden» cotiza antes de abrir «Cobrar» y manda
`expected_total`; el cuadro guarda el total con que se abrió, avisa si cambia (F-266) y en una
cuenta de reserva manda `expected_due`. Prueba: `verificar-agregar-platos-ticket.sql` §10 (F-261:
6,25 + 6,25 con el 15 % dan 1,09 en dos tandas, como en una; por tandas daban 1,08), §11 (F-257:
con el total del cuadro se crea cobrado; con el total sin servicio, `invalid_state` y nada creado
ni descontado; un texto, `invalid_input`; sin él, sin cobrar o para llevar, como antes) y §12
(`quote_service_charge`: permisos, quién, otra sucursal, la forma y que da el servicio del ticket
creado con las mismas líneas); `verificar-reservas.sql` §17 (F-262); y
`tests/unit/cobro-total-que-vio-la-caja-sql.test.ts` (las copias son las anteriores con sus
cambios, y nada más). Sin la migración fallan §10, §11, §12 y §17, y también con cinco mutantes
(sin F-261, sin F-257, sin F-262, `quote_service_charge` sin el permiso de la sucursal y con la
fórmula del plan). Revertir: una migración nueva con la v27 de `create_order`, la v5 de
`confirm_payment` y sin `quote_service_charge`; no cambia datos.

### El panel en vivo se entera de los pagos y el cliente no lee lo interno de su pedido (D76; F-270, F-275; migración `20261029305000`)

El panel en vivo escucha solo `orders` (`RealtimeOrders`, desde H33). El pago al motorizado
(`mark_driver_paid`, en `order_delivery`) y los pagos del anticipo de una reserva
(`register_reservation_payment`, `verify_reservation_payment` y la captura que llega por
`attach_order_receipt`, en `reservation_payments` y `order_items.prepaid`) no escribían `orders`: el
panel no se enteraba hasta otro cambio o una recarga (F-270). Y el cliente leía por la API de su
propio pedido lo interno: `order_adjustments` (el costo, la nota del personal y quién autorizó),
`order_delivery` (lo que se paga al motorizado) y `order_item_modifiers` (el insumo y la cantidad de
la receta) (F-275).

- **`orders_touch(p_ids uuid[])`** (interna: sin EXECUTE para `public`, `anon` ni `authenticated`;
  `SECURITY DEFINER`, `search_path = public`): `update orders set state_changed_at =
  state_changed_at` sobre esos pedidos. Reescribe la fila sin cambiar ningún valor y Realtime entrega
  el UPDATE. `state_changed_at` no está en la lista de columnas de ningún disparador de `orders`, y
  los tres que corren en todo UPDATE la dejan como estaba: `orders_staff_guard` sale porque la
  función corre como su dueño, `orders_state_changed_at` reafirma el valor de antes y
  `orders_payment_timestamps` reafirma `paid_at` y lo demás.
- **`reservation_touch_orders(p_reservation uuid)`** (interna, igual): `orders_touch` sobre los
  pedidos de las cuentas de la reserva. Quien la llama ya tiene la reserva bloqueada (F-69).
- **Las cuatro con el toque** (cada una es la vigente con esa línea, y nada más; la firma y los
  permisos no cambian; el comentario suma D76): `mark_driver_paid` v3 (la v2 de `20261027080000`;
  toca la orden **antes** de escribir la entrega, en el mismo orden de candados que el cambio de
  estado, cuyo disparador `mark_delivery_delivered` escribe la entrega después de la orden; si el
  pedido existe pero no tiene despacho, la toca igual y responde `not_found`, sin cambiar nada; desde D94
  la v4 suma su bitácora, ver «Un domicilio que ya salió no vuelve a la cocina»);
  `register_reservation_payment` v2 y `verify_reservation_payment` v2 (las v1 de `20261017030000`;
  después de `reservation_apply_advance`, también al rechazar); `attach_order_receipt` v4 (la v3 de
  `20261028010000`; solo en la rama de la cuenta de una reserva, después de su bitácora: la rama
  del pedido ya escribe `orders`).
- **Policies:** `order_adjustments_select` y `order_item_modifiers_read` piden lo de
  `order_events_select_admin_or_staff`: el dueño, o `orders.view` en la sucursal del pedido y lo
  que Órdenes muestra hoy (`order_visible_without_history`); en `order_adjustments`, que tiene
  `tenant_id`, el dueño lee los de su negocio (F-127, `verificar-policies-del-negocio.sql` §1).
  `order_delivery_owner_select` se
  elimina; quedan `order_delivery_admin_select` y `order_delivery_staff_select`. El cliente sigue
  leyendo su pedido y sus platos (`orders`, `order_items`, `track_orders_v2`) y recibe su entrega
  por `export_my_data` (sin el motorizado ni su costo). Ningún código del cliente leía esas tablas;
  `verify:schema` y las e2e las leen como el dueño. Los privilegios de tabla no cambian.
- «Mis pedidos» (`lib/my-account.ts`) pide columnas, no `*` (minimización).
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman las
  dos internas.

Las columnas internas de `orders` que el cliente todavía lee de su propio pedido por la API
(`stock_consumed`, `created_by`, `paid_by`, `cash_session_id` y otras) no cambian: RLS filtra filas
y no columnas, y quitarle SELECT por columna a `authenticated` dejaría sin ellas al panel (el
personal es el mismo rol); pide una vista o una RPC para «Mis pedidos» (queda anotado en la
fila de F-275 de `docs/41`). Prueba: `verificar-reservas.sql` §18 (verificar y registrar un pago del anticipo, la
captura que llega después y el pago al motorizado dejan otra versión de la fila, otro `ctid`, con
los mismos valores; un pedido que no existe no toca nada), `verificar-ordenes-historial.sql` §4 (de
un pedido web de hoy, el cliente lee el pedido y sus platos y nada más, y su entrega por
`export_my_data`; el empleado y el dueño, todo; solo `orders.history`, nada) y
`tests/unit/avisos-en-vivo-y-lectura-del-cliente.test.ts` (las copias son las anteriores con el
toque, las internas, las policies y las columnas de «Mis pedidos»). Sin la migración fallan §18 y
§4, y también con nueve mutantes (el toque vacío, el toque que cambia un valor, cada función sin su
toque, y cada tabla abierta otra vez al titular). Revertir: una migración nueva que recree las tres
policies de antes y las versiones anteriores de las cuatro funciones; no cambia datos.

### Facturación: el emisor en producción, el correo y las tarifas (D77 y D78; F-311 a F-314; migración `20261029320000`)

La revisión del flujo completo del SRI (29-oct) encontró que Configuración → Facturación no servía
en producción (F-311), que guardar el emisor borraba el remitente y la copia (F-312), que una tarifa
por fecha aceptaba un porcentaje con el código de otra y periodos cruzados (F-313) y que el RUC del
proveedor, que sale en cada factura, se cambiaba sin la reautenticación fuerte (F-314). Las firmas
y los permisos de las tres funciones no cambian.

- **`save_sri_emission_point` v2** (D77): cuatro claves opcionales, una por ambiente y tipo
  (`c_keys`: `next_sequential` 1-01, `credit_next_sequential` 1-04,
  `production_next_sequential` 2-01 y `production_credit_next_sequential` 2-04), cada una un entero
  de 1 a 999 999 999 validado antes de convertir; **la que no viene no se toca** (en la v1, sin
  `next_sequential` volvía a 1). Primero bloquea (`for update`, como `prepare_invoice` al numerar)
  y revisa los cuatro puntos de la caja: si uno que ya emitió cambiaría su código o su secuencial,
  responde `invalid_state` («Ese punto de emisión ya emitió comprobantes (producción, factura)…») y
  no cambia ninguno; la v1 ya había cambiado los anteriores del bucle cuando respondía así. Los que
  no emitieron se actualizan, y los que faltan nacen con su número (o 1). La bitácora
  `sri.emission_point_saved` suma `sequentials` con lo que vino.
- **`save_sri_emission_point` v3** (D130, migración `20261105140000`, 5-nov): con una app
  autenticadora verificada en la cuenta, fijar o cambiar el código o un secuencial (también la
  primera vez, cuando la caja no tiene sus cuatro puntos) pide `recent_strong_auth()` y un motivo
  de 3 a 300 caracteres (`reauth_required`; el panel abre el cuadro, como en el emisor); si no
  cambia nada, no se pide, y sin app autenticadora, como antes. Va después de revisar lo que ya
  emitió y antes de escribir; la bitácora suma `changed` y `reason`. Prueba:
  `verificar-sri-s15.sql` §11 (sin la migración falla §11a) y
  `numero-de-factura-con-reauth.test.ts`.
- **F-490 y F-491** (migración `20261105150000`, 5-nov, de la revisión adversaria del lote):
  `order_item_modifiers_error` v2 cuenta los cambios repetidos por el ingrediente convertido
  (`try_uuid(x->>'component_id') = c.id`), no por el texto: con la v1, el mismo id en mayúsculas
  dejaba quitar dos veces y llevarse dos extras gratis en un grupo de cambio (D127). Y
  `profile_allergens_count` pasa de 12 a 14, para que la cuenta guarde las que ya acepta
  `save_my_allergens` v2 (D129). Prueba: `verificar-personalizacion.sql` §8 y
  `verificar-alergias-cuenta.sql` §6 (las dos fallan sin la migración).
- **Vista `sri_emission_point_status`** (D77): cada punto de emisión con `emitted` (si ya tiene
  comprobantes). `security_invoker`: la RLS de `sri_emission_points` y de `electronic_invoices` es
  la de quien lee (hoy, Configuración → Facturación, el dueño). Solo lectura: `revoke all … from
  public, anon, authenticated` y `grant select` a `authenticated` (S12). El panel deja de adivinar
  «ya emitió» con `next_sequential > 1`.
- **`save_sri_issuer` v5** (D77): `sender_email` y `copy_email` se validan como un correo simple (la
  regla de `add_billing_to_order` y sin `< > " ( ) , ; : [ ] \`, la de F-175; hasta 254) y se
  guardan en minúsculas; los que el JSON no trae se conservan y vacíos se borran (la v4 los dejaba en
  NULL en cada guardado del formulario). No piden la reautenticación. **`provider_ruc` entra en la
  lista de F-164:** cambiarlo o borrarlo pide `recent_strong_auth()` y el motivo, y
  `sri.issuer_saved` guarda `provider_ruc_from` y `provider_ruc_to`; si el JSON no lo trae, se
  conserva.
- **`save_tax_rate_period` v3** (D78): el par porcentaje–código de la Tabla 17 (`c_table17`: 0 → 0 %,
  2 → 12 %, 3 → 14 %, 4 → 15 %, 5 → 5 %, 8 → 8 %, 10 → 13 %), el código 8 solo y siempre en un
  periodo `tourism_only`, y sin cruces con otro periodo del mismo tipo (`daterange … &&`, con un
  candado del negocio). La excepción es el cambio de la tarifa vigente: un periodo nuevo **sin fin**
  cierra el día anterior la vigente sin fin que empezó antes; uno **con fin** que cae dentro de ella
  se rechaza (cerrarla dejaría sin tarifa los días de después). `sri.tax_period_saved` suma `code`,
  `tourism_only` y `closed_previous` (los ids cerrados).
- Sin funciones nuevas: `funciones-publicas.json` y la matriz §4b no cambian. `lib/database.types.ts`
  suma la vista, escrita a mano con la forma del generador (`types:gen` la rehace al aplicar la
  migración).

Prueba: `verificar-sri-s15.sql` §7 (el RUC del proveedor pide reautenticarse y queda en la
bitácora; sin la clave no se toca), §8 (el remitente y la copia se conservan, se borran vacíos, se
validan y quedan en minúsculas, sin reautenticarse), §9 (los cuatro secuenciales; lo que no viene y
lo que emitió no cambian; si uno no puede, ninguno; la vista dice cuál emitió) y §10 (la Tabla 17,
el 8 % solo turístico, sin cruces, el cambio de la general y la tarifa que toma la factura). Sin la
migración fallan las cuatro, y también con dieciocho mutantes (cada uno por su aserción). Ensayo
con rollback sobre la base del dueño (30-oct): la suite y veintidós vecinas (`verificar-sri.sql`,
`verificar-reautenticacion-ajustes.sql`, `verificar-reautenticacion-pedidos.sql`,
`verificar-facturacion-apagada.sql`, `verificar-factura-reemitida.sql`,
`verificar-servicio-en-mesa.sql`, `verificar-reservas.sql`, `verificar-contabilidad.sql`,
`verificar-produccion-posible.sql`, las de notas de crédito, quitar, la reserva y la tarjeta en
línea, entre otras) en verde, con la base igual antes y después. `verificar-automatizaciones.sql`
§8d falla en la base del dueño con y sin la migración, por su `luaf_until` puesto (la prueba es de
base nueva; con esa fecha en nulo, pasa con y sin la migración, aunque la base del dueño tiene
`provider_ruc` puesto); sus otros bloques pasan. Desde el 3-nov, con la firma del SRI que la base
del dueño cargó ese día a las 17:21 UTC, `verificar-sri-s15.sql` §5 también falla allí con y sin
la migración (pasar a producción y quitar la firma ya no responden «not_configured» ni
«not_found»; F-365): los bloques §1 a §5 son de base nueva.

### El despertador sin su clave avisa (D78; F-336; migración `20261029325000`)

`jobs_post` busca en Vault `jobs_base_url` y `jobs_dispatch_token` y, si falta alguno, devuelve
false sin llamar a nadie; `jobs_dispatch` (void) terminaba bien, pg_cron anotaba «succeeded» y
Configuración → Automatizaciones decía «salió bien» aunque la tarea no hiciera nada. En la base
local del dueño falta el token: el reloj del SRI corría «bien» cada minuto con dos facturas en cola
que nunca salían.

- **`jobs_dispatch` v11** (misma firma; `revoke all … from public, anon, authenticated`, como la
  v10): las salidas tempranas «sin trabajo» no cambian; la rama de PayPhone ya no tiene su propio
  envío y hay uno solo al final (`reverse_pending` para PayPhone, `process_queue` para las demás).
  Si había trabajo y `jobs_post` devolvió false, deja un aviso en `automation_notices` en la tarea
  de pg_cron que la llama (`sri-invoices` → `sri-dispatch`, `receipt-cleanup` →
  `receipt-cleanup-daily`, `compliance-reminders` → `compliance-daily`, que la llama por
  `compliance_daily()`, `ai-weekly` → `ai-weekly`, `sources-collect` → `sources-weekly`,
  `translate` → `translation-dispatch` y `payphone` → `payphone-reverse`), con un texto fijo y
  **uno cada 20 horas por tarea**: las diarias corren cada 24 horas justas y, con 24, el aviso de
  ayer taparía el de hoy por milisegundos.
- `list_automations` v2 y la tarjeta de la tarea ya muestran los avisos (F-16b): no hay cambio en
  el panel ni claves de texto nuevas (el aviso lo escribe la base en español, como los demás).
- `sri_dispatch_now` no cambia (corre dentro del cobro; el reloj avisa en menos de un minuto). El
  token no se crea en la base del dueño mientras prueba el SRI a mano (pregunta 52).

Prueba: `verificar-automatizaciones.sql` §10 (sin el token y con trabajo, la limpieza diaria deja
un aviso; otra corrida al rato no lo repite; la del día siguiente sí; Configuración →
Automatizaciones lo muestra; sin trabajo no avisa; con la dirección y el token despierta a su
función sin avisar; sin la migración falla) y `automatizaciones.test.ts` (cada función que
despierta tiene su tarea, la que de verdad la llama en pg_cron, y existe en el catálogo). Cinco
mutantes mueren, uno de ellos el aviso cada 24 horas del plan. Ensayo con rollback sobre la base
del dueño, con la migración `20261029320000` delante: la suite (salvo §8, por los datos del dueño,
como sin las migraciones) y veintiséis suites más en verde, con la base igual antes y después.

### Apagar los límites de intentos pide la reautenticación fuerte y Contabilidad no recibe el texto de Postgres (D79, D83, F-351 y F-360; migración `20261029330000`)

Una sesión del dueño en aal2 sin reautenticación reciente le ponía una fecha a
`rate_limits_disabled_until` con `set_app_setting` y, hasta esa hora, `rate_limits_active()` apagaba
los límites de intentos del público (`create_order`, el seguimiento, los comprobantes): con una
sesión robada se apagaba la defensa contra la fuerza bruta de toda la web (F-351). Y
`acct_generate_core` guardaba el `sqlerrm` de cualquier fallo en la lista de errores que
Contabilidad ve en el Resumen y en el aviso del cierre del mes: un error imprevisto (una FK, un
null) le llegaba al contador como texto de Postgres en inglés, contra C6 (F-360).

- **`setting_needs_strong_auth` v3** (interna; la v2 más una rama): ponerle una fecha a
  `rate_limits_disabled_until` (cualquiera, también una ya pasada) la pide; volver a null no.
  `set_app_setting` no cambia: pide el motivo y `recent_strong_auth()` (`reauth_required` si falta)
  y deja `config.sensitive_setting_changed` con el antes, el después y el motivo.
- **`acct_generate_core` v9** (interna; la v8 de D70, `20261029278000`, con su bloque de excepción
  cambiado; D83): conserva lo de D70 (los gastos fijos anulados que quedaron en los libros se
  revierten, los roles retirados no se exigen) y cada
  error de `errors[]` lleva `code` (el sqlstate), y su `message` es el del error si es P0001 (los
  propios de los libros, ya redactados: una tarifa de IVA que falta, una nómina que no cuadra) o,
  si no, «No se pudo generar el asiento de este origen (código …): avisa al desarrollador.». El
  `sqlerrm` de lo imprevisto va al registro del servidor (`raise warning`, con el mismo tope de
  50). Los mensajes propios que se lanzan con otro código (los guardianes de un asiento aprobado
  usan `check_violation`) también llevan el texto propio: si la generación los toca, es un error
  del sistema. Ningún asiento, cuenta ni monto cambia; lo leen el Resumen (`SyncError.code` en
  `lib/accounting-auto-pure.ts`), `acct_before_close` («el primero: …») y `last_sync_result`.
- `verify:schema`: `pauseLimits` pausa los límites escribiendo la fila de `app_settings` con
  `service_role` (PATCH con `return=representation`: la suite comprueba que cambió una fila) y los
  reactiva como antes, con `set_app_setting` y null, que no pide la reautenticación y deja la fila
  en null. La aserción del principio cambia por D79: la sesión del dueño sin la reautenticación
  recibe `reauth_required`, y `service_role` pausa. Sin `SUPABASE_JWT_SECRET` (o fuera del
  Supabase local) la suite no puede pausar y lo dice: en esa aserción y, desde la verificación
  del 3-nov, con un aviso («⚠ D79») en cada pausa o reactivación que no se aplicó.
- Sin funciones nuevas ni firmas cambiadas: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Prueba: `verificar-reautenticacion-ajustes.sql` §9 (la sesión débil, la aal2 sin reautenticación y
la fuerte sin motivo reciben `reauth_required` y los límites siguen encendidos; con todo se apagan,
`rate_limits_active()` da false y la bitácora tiene el antes, el después, el motivo y quién; volver
a null no la pide; una fecha ya pasada sí) y `verificar-contabilidad.sql` §14 (con `acct_sync_one`
reemplazada dentro de la transacción: un 23503 llega con el texto propio y su código, también al
cierre del mes, sin «violates»; un P0001 llega tal cual). Sin la migración fallan §9 («una sesión
débil apagó los límites», `{"ok": true}`) y §14 (llegó el texto de Postgres); §14 era el 11)
de esta rama y se renumeró porque D70 ya usaba del 11 al 13.
`reauth-limites-de-intentos.test.ts` y `asientos-sin-sqlerrm.test.ts` cuidan que cada función sea
la anterior con su cambio y nada más (ocho mutantes); desde D83, la anterior de `acct_generate_core`
es la v8 de D70, y `contabilidad-norma.test.ts` fija que esa v8 va justo antes de esta. Ensayada con
rollback sobre la base del dueño (201 migraciones, más las tres de D68 a D70 antes de esta): las dos
suites en verde, con los bloques 11) a 13) de D70, y la foto de las funciones y del ajuste, igual
antes y después.

### «Cuándo vendo»: el mapa de calor de ventas de Finanzas (D49; pedido 5b; migración `20261030010000`)

El único mapa día × hora era Marketing → Días y horas (`mkt_sales_heatmap`): solo el dueño, en
unidades, por `created_at` y con el canal deducido de `created_by`. Finanzas cuenta lo vendido sin el
10 % por la fecha y la hora de la venta (F-211, D50) y lo ve también quien tiene `finance.view`; un
mapa con otra cifra que el Resumen y el Diario volvería a abrir la falla de F-211 y F-260.

- **`finance_sales_heatmap(p_from text, p_to text, p_filters jsonb default '{}')`**
  (`authenticated`; `SECURITY DEFINER`, `STABLE`, `search_path = public`; sin EXECUTE para `public`
  ni `anon`). La guardia de `finance_pnl` (`finance_guard`: el dueño o `finance.view` en todo el
  negocio); los demás, `forbidden` antes de validar. Valida antes de castear: fechas `AAAA-MM-DD`
  (`try_date`), la final no antes de la inicial, hasta 400 días contando los dos extremos (como
  `MAX_RANGE_DAYS` y `parseDateRange`), `p_filters` un objeto con solo `branch_id` (una sucursal de
  este negocio, `try_uuid`), `order_type` (los cuatro del enum) y `channel` (los cuatro de
  `orders.channel`: `dine_in`, `takeaway`, `delivery`, `web`); si no, `invalid_input` con su
  mensaje (`Filtro desconocido: <clave>`, `La sucursal no es válida.`, …). `p_filters` null es «sin
  filtros».
- **Las celdas:** los pedidos no cancelados cuya `order_sale_at` cae en la ventana de días de Quito
  de `daily_points` (`[desde 00:00, hasta + 1 00:00)` en `America/Guayaquil`), agrupados por
  `extract(dow)` (0 = domingo, como `business_hours`) y `extract(hour)` de esa hora en Quito:
  `revenue = round(Σ order_net_sale, 2)`, `orders`, `avg_ticket = round(revenue / orders, 2)`,
  `weeks` (los días del rango con ese día de la semana) y `per_week = round(revenue / weeks, 2)`.
  Solo vienen las celdas con ventas. **Invariante:** Σ `revenue` de las celdas = Σ
  `daily_points.revenue` del rango, y Σ `orders` = Σ `orders_count`. Es la cifra con el IVA
  incluido (lo que pagó el cliente): la de «Ingresos» del Resumen y del Diario; desde D72 la
  utilidad, el margen y la meta del Resumen usan las ventas sin IVA (`revenue − vat`), que no son
  esta cifra. Un pedido con `channel` null
  (la columna lo admite; G02 los rellenó y la base del dueño no tiene ninguno) solo sale sin el
  filtro de canal.
- **Lo demás de la respuesta:** `{ok, from, to, days, hours: {from, to, source}, weekdays: [{weekday,
  weeks}], cells, total_revenue, total_orders, branches: [{id, name}], filters}`. `hours` es el eje
  que sugiere el horario (`business_hours` del negocio sin los días cerrados: la menor hora de
  apertura y la mayor de cierre; un cierre a la misma hora o antes de la apertura, pasada la
  medianoche, llega a las 23; sin horario, `{0, 23, 'default'}`); la pantalla lo ensancha si hay
  ventas fuera, así que ninguna venta se esconde. `branches` son las sucursales del negocio sin las
  planificadas, la predeterminada primero (la tabla y `business_hours` solo las lee el dueño por
  RLS; la RPC las da a quien ve Finanzas).
- `funciones-publicas.json`, la matriz §4b de `verify:schema` y `lib/database.types.ts` suman
  `finance_sales_heatmap`.
- **El calendario del mes** (la segunda vista de la pestaña, 3-nov) no suma ninguna función: lee
  `daily_points` del primero al último día del mes (`revenue` y `orders_count` de cada día) y, al
  tocar un día, `finance_day_detail`, que cuenta los mismos pedidos (no cancelados, por
  `order_sale_at`, sin el 10 %). `finance_day_detail` usa `finance_guard`; `daily_points` deja
  pasar además `expenses.manage` (DR34), pero la sección de Finanzas solo la abre el dueño o
  `finance.view` (`lib/panel-sections-pure.ts`).

Con la base del dueño (3-nov, 217 migraciones con el lote 1 aplicado; ensayo con rollback): en las 8
semanas del 9-sep al 3-nov (el rango por omisión de ese día), 13 656,15 en 621 pedidos y 62 celdas,
igual que `daily_points` v9; del 1-jul al 3-nov, 26 398,90 y 1 244 pedidos, también igual (con
`daily_points.vat` en 0,00), y los cuatro canales de `orders.channel` suman el total. Cinco pedidos
(81,50) caen fuera del horario de 12 a 22 (a las 0 y a las 11 h) y salen en el mapa. La celda más
alta: el sábado a las 19 h, 1 327,30 en 40 pedidos (165,91 por semana). Tarda unos 30 ms. (El
30-oct, antes del lote 1, el mismo ensayo también cuadraba con `daily_points` v8.)

Prueba: `verificar-finanzas-calor.sql` (en `suite.json`, suite propia para no tocar
`verificar-finanzas.sql`) §1 (martes 12 h = 40,00 en 2 pedidos sin el 10 %, 10,00 por semana; viernes
23:30 de Quito = 11,50 aunque en UTC sea sábado y esté fuera del horario; la reserva cuenta el 3 de
julio a las 20 h; la cancelada nunca; Σ celdas = `daily_points`), §2 (tipo, canal, sucursal —una
segunda con su venta, una planificada fuera de la lista y la de otro negocio rechazada— y catorce
rechazos con su mensaje; 400 días sí, 401 no), §3 (el eje del horario) y §4 (quién: el dueño y
`finance.view` ven lo mismo; un empleado, quien solo administra gastos —a quien `daily_points` sí deja
pasar—, un cliente y sin sesión, `forbidden`; `anon` no la ejecuta). Sin la migración falla, y
también con dieciocho mutantes, el 30-oct y otra vez el 3-nov sobre la base con el lote 1
(`created_at`, el total con el 10 %, sin la guardia, 401 días, la
hora de UTC, EXECUTE para `anon`, los días cerrados en el eje, sin el filtro de canal, de tipo o de
sucursal, con las canceladas, la sucursal de otro negocio, «por semana» fijo, el cierre pasada la
medianoche, las planificadas en la lista, las claves sin revisar, el canal `local` de Marketing y las
semanas mal contadas).

### El perfil de marca con pantalla (D87; F-344; migración `20261030030000`)

`marketing_profile` (H21) no tenía editor: en la base del dueño tenía 0 filas y el lote semanal
mandaba como perfil la plantilla de `ai/business-profile.md`, con «[sector]» y otros corchetes. Y la
sesión del dueño la escribía por REST (policy `marketing_profile_admin_all`, FOR ALL;
`authenticated` con INSERT, UPDATE y DELETE): sin validación, sin la reautenticación fuerte y sin
bitácora, la puerta que D55 cerró para la configuración.

- **Columnas nuevas** (`add column if not exists`, nacen vacías): `niche text` (CHECK
  `marketing_profile_niche_check`, 1–500), `active_networks jsonb not null default '[]'` (las redes
  en las que publica el negocio: `instagram`, `tiktok`, `facebook`, `youtube`, en ese orden; Facebook
  entra aquí y no en `competitors`) y `signature_dishes jsonb not null default '[]'` (hasta 5
  `{menu_item_id, name, why}`; el nombre se copia de la carta al guardar). Los CHECK de tipo
  (`…_networks_check`, `…_dishes_check`) exigen arreglos.
- **D55 para la tabla:** `marketing_profile_admin_all` se cambia por
  `marketing_profile_admin_select` (FOR SELECT, `is_admin()` y el negocio); `revoke all … from
  public, anon, authenticated` y solo `grant select … to authenticated`.
- **`marketing_text_list(p_value jsonb, p_items int, p_min int, p_max int)`** (interna, `IMMUTABLE`;
  sin EXECUTE para `public`, `anon` ni `authenticated`): limpia una lista de textos (sin espacios a
  los lados, de `p_min` a `p_max` caracteres, sin repetir sin mirar mayúsculas, hasta `p_items`);
  `null` o un JSON `null` dan `[]` y lo demás que no sirva, `null`.
- **`update_marketing_profile(p jsonb)`** (`authenticated`; `SECURITY DEFINER`, `search_path =
  public`; sin EXECUTE para `public` ni `anon`): solo el dueño (`forbidden`). Valida cada campo por
  su tipo antes de leerlo (`invalid_input` con el campo en el mensaje): la voz `{adjectives (hasta 3,
  2–30), example_yes, example_no (hasta 200)}`, `audience` (2000), `niche` (500), `pillars` (6 ×
  2–80), `never_say` (10 × 2–120), `goals` (5 × 3–160), `active_networks` (solo las cuatro, sin
  repetir, guardadas en su orden), `signature_dishes` (5, cada `menu_item_id` un plato sin archivar,
  sin repetir, `why` hasta 160) y `team_note` (300, se guarda como `team = [{note}]`). Bloquea la fila
  (`for update`) y compara: **sin cambios devuelve `{ok:true, changed:[]}` sin escribir y sin pedir
  nada**. Con cambios pide `p.reason` (un texto de 3–300: un objeto, un arreglo, un número o un
  booleano es `invalid_input` antes de leerlo) y `recent_strong_auth()` siempre (no solo en un caso,
  como `set_module_switch`; el modelo es D56) y, si falta, responde `reauth_required`. Guarda
  (`insert … on conflict (tenant_id) do update`, con `updated_by`) y deja
  **`marketing.profile_updated`** (destino `marketing_profile`, el negocio) con `{reason, changed}`.
  Devuelve `{ok:true, changed}`.
- `ai_week_input` no cambia: ya manda la fila entera (`to_jsonb(mp)` sin el negocio ni las fechas),
  así que las columnas nuevas llegan solas al lote, al guion y a la variante. El lote no manda al
  modelo los `menu_item_id` y limpia los textos (`profileForModel`, `lib/ai/payload.ts`); con el
  perfil vacío manda la nota «perfil vacío» y `data_quality.profile = "vacio"`.
- `funciones-publicas.json`, la matriz §4b, `lib/database.types.ts` (las tres columnas y las dos
  funciones) y `scripts/ai-semana.mjs` (lee las columnas nuevas) cambian en el mismo commit.

Prueba: `verificar-perfil-de-marca.sql` (en `suite.json`) §1 (el dueño con la reautenticación
fuerte no inserta, no cambia ni borra la tabla por la API, la lee; el personal con `marketing.view`
no la ve y `anon` recibe 42501), §2 (el personal recibe `forbidden`; 27 entradas que no sirven
responden `invalid_input` antes de pedir nada y sin escribir, también tipos cambiados que antes
fallarían al leerlos; con cambios, la sesión débil o sin motivo recibe `reauth_required`, y un motivo
de 2 caracteres o uno que no es texto (objeto, arreglo, número o booleano), `invalid_input` aunque la
sesión sea fuerte; con los dos guarda las redes en su orden, los platos con el nombre
de la carta y la bitácora con el motivo y lo que cambió; guardar lo mismo con la sesión débil
responde `ok` sin escribir la bitácora; un cambio dice solo ese campo y vaciarlo todo deja la voz en
`{}`) y §3 (`ai_week_input` manda el nicho, las redes y los platos, sin el negocio ni quién lo
guardó). Sin la migración falla §1, y sin la comprobación del tipo del motivo (la verificación del
3-nov) falla §2. `marketing-perfil.test.ts` cuida la nota, la regla de «lleno»,
la limpieza para el modelo y que un perfil lleno al máximo quepa en el tope por llamada.

### Las fichas de la competencia (D87; migración `20261030032000`)

`competitors` (H21) solo guarda de cada cuenta vigilada el nombre, la red y el usuario: la IA no
sabía en qué sector está un competidor, qué cocina tiene, a qué precios vende ni con qué rating. La
ficha la escribe el dueño a mano, con lo que ve: sin búsqueda web, sin scraping y sin IA (DR24).

- **`competitor_profiles`** (una fila por cuenta, `competitor_id` es la clave y referencia a
  `competitors` con `on delete cascade`; `tenant_id`): `sector` y `cuisine` (1–120),
  `price_range` (`bajo`, `medio`, `alto`), `typical_price_usd numeric(8,2)` (0–500, el precio
  típico de un plato principal), `signature_dishes jsonb` (arreglo de `{name, price_usd}`),
  `delivery_apps jsonb` (arreglo de textos: lo que el dueño ve, sin lista cerrada),
  `rating numeric(2,1)` (1–5) con `rating_source` (`google`, `tripadvisor`, `facebook`,
  `instagram`, `otro`; CHECK `competitor_profiles_rating_pair_check`: van juntos) y
  `rating_count` (≥ 0, solo con rating: `competitor_profiles_count_needs_rating_check`),
  `positioning` (1–300), `notes` (1–1000; **no van a la IA**), `observed_on date` (por omisión hoy
  en Quito), `updated_at` y `updated_by`. RLS: `competitor_profiles_admin_select` (FOR SELECT,
  `is_admin()` y el negocio); `revoke all … from public, anon, authenticated` y solo `grant
  select … to authenticated`: por la API se lee, no se escribe (como D55). En
  `vaciado-total.sql` va con `competitors` en «vaciar».
- **`save_competitor_profile(p jsonb)`** (`authenticated`; `SECURITY DEFINER`, `search_path =
  public`; sin EXECUTE para `public` ni `anon`): solo el dueño (`forbidden`). La cuenta tiene
  que ser de este negocio (`not_found`), de la competencia (una propia: `invalid_input`) y sin
  archivar (`invalid_state`). Valida cada campo por su tipo antes de leerlo (`invalid_input` con
  el campo en el mensaje): textos con sus largos, el rango y la fuente de sus listas, precios de 0
  a 500 con hasta dos decimales, hasta 10 platos con nombre (1–80) y precio opcional sin repetir,
  hasta 5 apps de 2–40 distintas (`marketing_text_list`), rating de 1 a 5 con un decimal junto a su
  fuente, opiniones enteras de 0 a 10 000 000 solo con rating, y el día en que se vio (AAAA-MM-DD,
  nunca futuro en Quito; vacío = hoy). Una ficha sin ningún dato no se guarda. Bloquea la fila y
  compara: **sin cambios devuelve `{ok:true, changed:[]}` sin escribir**; si no, guarda (`insert …
  on conflict (competitor_id) do update`) y deja **`marketing.competitor_profile_saved`** (destino
  `competitor`, la cuenta) con `{name, changed}`. Sin reautenticación: la ficha describe al otro,
  no cambia lo que publica la marca.
- **`ai_week_input(date)` v5** = la v4 de D86 (`20261030025000`: los platos por la fecha de venta y
  solo lo vendido) entera más la clave
  `competitor_profiles`: las fichas de las cuentas activas, de la competencia y sin archivar del
  negocio, las 20 vistas más hace poco, ordenadas por nombre y red, con nombre, red, sector, cocina,
  precios, platos, apps, rating, opiniones, fuente, cómo se presenta y el día; **sin las notas**.
  Mismos permisos (solo `service_role`); su comentario junta los de D86 y D87. El frente u2 del
  lote 2a (D86, `20261030025000`, que ordena antes) también la cambiaba desde la v3: al integrar el
  lote 2a (3-nov) esta se armó sobre la suya con una fusión a tres vías de los cuerpos (D83, D84),
  así que conserva sus dos líneas (`mkt_orders_by_sale` y `order_items_sold`) más las fichas;
  `competencia-perfil.test.ts` y `cadena-lote2a.test.ts` fallan si la pisa. La Edge Function `ai-weekly` no cambia: pasa todo a
  `prepareWeek`, que entrega las fichas a `buildPayload` (`competitorsForModel`, `lib/ai/competitors.ts`: hasta 8, desde la integración del lote 2a, con 5
  platos y 5 apps, y los textos limpios). `scripts/ai-semana.mjs` lee las mismas fichas con la
  sesión del admin.
- `funciones-publicas.json`, la matriz §4b, la lista de tablas que `anon` no lee (§8f),
  `lib/database.types.ts` (la tabla y la función) y `lib/audit-actions-pure.ts` cambian en el
  mismo commit.

Prueba: `verificar-fichas-competencia.sql` (en `suite.json`) §1 (el dueño lee y no inserta, no
cambia ni borra por la API; el personal con `marketing.view` no ve filas; `anon`, 42501), §2 (el
personal recibe `forbidden`; 42 entradas que no sirven responden `invalid_input` sin escribir,
también tipos cambiados; una cuenta propia, una archivada, una que no existe y la de otro negocio
no se guardan; guardar limpia los textos y deja la bitácora con lo que cambió; lo mismo otra vez no
escribe; sin fecha queda la de hoy en Quito) y §3 (`authenticated` no ejecuta `ai_week_input`;
`service_role` recibe solo la ficha de la cuenta activa de la competencia de este negocio, sin
notas, y todas las claves de la v3). Sin la migración falla §1; ocho mutaciones de la migración
(sin el filtro de propias, sin la fecha futura, la tabla con escritura, sin el chequeo de propias,
las notas en el lote, sin «sin cambios», sin `is_admin` y sin el negocio) las atrapa la suite.
`competencia-perfil.test.ts` cuida las gemelas del formulario, la limpieza para el modelo, el tope
por llamada con el perfil y las fichas al máximo, que la v4 sea la definición anterior de
`ai_week_input` en el orden de las migraciones más la clave nueva (antes de la verificación del
3-nov comparaba con la v3 fija), y que Marketing siga abierto solo al dueño, el mismo que la RLS
deja leer las fichas y la RPC deja guardarlas.

### El video subido y la etiqueta según lo que hay (D88; migración `20261030035000`)

Hasta aquí `ai_request_media` rechazaba todo video, el bucket `marketing-media` no dejaba subir
nada por la API y `ai_decide_proposal` v3 agregaba la línea de las imágenes con cualquier medio
listo. El video por la API de Google sigue apagado (`docs/16` §8, «El video subido»): el dueño
sube el video hecho, sin costo.

- **`proposal_media.made_with_ai boolean not null default true`** (`add column if not exists`):
  si el medio se hizo con IA; las imágenes generadas, siempre; un video subido, lo que declara el
  dueño. CHECK `proposal_media_upload_check`: lo de `model = subido` es video, sin escena, con
  costo 0 y sin corrida.
- **`ai_request_media(p_proposal_id, p_kind, p_scene_index default null, p_mode default
  generado)` v2** (`authenticated`; `SECURITY DEFINER`, `search_path = public`; la de tres
  argumentos se quita con `drop function`): la imagen, igual que la v1 (con sus mensajes); un
  modo que no existe, una imagen `subido` o un video `generado` (la API apagada) responden
  `invalid_input` con su motivo, y un video con escena también. El video `subido`: la propuesta
  bloquea y tiene que estar elegida sin publicar; pide el guion (`invalid_state`), no la foto;
  pasa a `fallido` lo colgado (`ai_media_fail_stale`) y admite un video activo (`quota`); guarda
  `kind video`, `model subido` y el prompt del video del guion (o el título); deja
  **`marketing.video_requested`** y devuelve `{ok, id, path}` con `negocio/propuesta/pedido.mp4`.
- **`ai_media_upload_allowed(p_name text)`** (`authenticated`, `STABLE SECURITY DEFINER`): `true`
  solo si quien sube es el dueño y la ruta es exactamente la de un video `subido` en `pedido` de
  su negocio, de una propuesta elegida sin publicar. La usa la policy
  **`marketing_media_admin_insert`** (`storage.objects`, FOR INSERT a `authenticated`, bucket
  `marketing-media`); sin policies de UPDATE ni DELETE (borra la conservación, con la clave de
  servicio).
- **`ai_media_mark_uploaded(p_id uuid, p_made_with_ai boolean)`** (`authenticated`; `SECURITY
  DEFINER`): solo el dueño; bloquea la propuesta y después el medio (el orden de
  `ai_decide_proposal`); lee el objeto de `storage.objects` en la ruta esperada y su `metadata`
  (`mimetype`, y `size` validado como número antes de castear). `video/mp4` de 1 a 52 428 800
  bytes con la propuesta todavía elegida: `listo`, con ruta, tipo, peso, `made_with_ai` y costo
  0, y **`marketing.media_uploaded`**. Si no llegó, no sirve o la propuesta ya no está elegida:
  `fallido` con su motivo (el cupo queda libre en el acto) y, si el archivo llegó, descartado con
  ese motivo para que lo borre la conservación (R6); responde `invalid_state` con el mensaje.
- **`ai_label_line(p_images boolean, p_video boolean)`** (interna, `IMMUTABLE`; sin EXECUTE para
  `public`, `anon` ni `authenticated`): la línea «Hecho con IA» de las imágenes (la de la v3), la
  del video o la de los dos; `null` si nada es IA. Su gemela es `aiLabelLine`.
- **`ai_decide_proposal` v4** = la v3 (`20261026040000`) con el bloque de publicar cambiado: todo
  medio listo sin descartar pide la casilla (con una imagen sin ella, el mensaje de la v3 tal cual;
  si solo falta el video, el suyo); la etiqueta se pide solo si algo listo es IA, y la línea de
  `ai_label_line` se agrega una vez, dentro de los 2200 caracteres. Mismos permisos.
- La conservación (`ai_media_to_remove`) no cambia aquí (F-345). `funciones-publicas.json` (la
  clave nueva de `ai_request_media` y las tres funciones), la matriz §4b, `lib/database.types.ts`
  y `lib/audit-actions-pure.ts` cambian en el mismo commit; la Edge Function `ai-media` no cambia
  (llama con tres argumentos con nombre).

Prueba: `verificar-ia-video-subido.sql` (en `suite.json`) §1 (pedir: el personal recibe
`forbidden`; el video sin modo o `generado`, la imagen `subido`, el video con escena y un modo o
tipo que no existe, `invalid_input`; sin guion o publicada, `invalid_state`; bien, la ruta, la
fila y la bitácora; el segundo, `quota`; la imagen sigue pidiéndose; lo colgado deja su lugar),
§2 (la ruta: el dueño sí, también con la propuesta «Enviada»; otro pedido, otra extensión, otra
carpeta de negocio, otra carpeta y el personal no; publicada la propuesta, la ruta reservada se
cierra; la de un video que espera su archivo en otro negocio, tampoco se abre; `anon` no la
ejecuta; la policy deja subir al dueño solo a su ruta; cerrado el pedido, la ruta se cierra), §3
(cerrar: el video de otro negocio, aunque su archivo esté, no se toca y sigue esperando; sin
archivo, fallido sin ruta; un PNG, 52 428 801 bytes, un tamaño que no es
número y 0 bytes, fallido y descartado, y la conservación lo encuentra a los 7 días; bien, listo
con 0 USD, lo declarado y la bitácora; no se cierra dos veces; publicada entre la reserva y el
cierre, fallido), §4 (publicar: el video del equipo pide la casilla y no la etiqueta ni la línea;
el video con IA, la etiqueta y su línea; imágenes y video, el mensaje de la v3 si falta la imagen,
el del video si falta el video y una sola línea, la de los dos) y §5 (`ai_label_line` interna y
el CHECK de lo subido). Sin la migración falla §1, y la suite atrapa las catorce mutaciones del
frente y las cinco de la verificación del 3-nov (entre ellas, la ruta sin el estado de la
propuesta, la ruta sin el negocio y el cierre sin el negocio, que antes sobrevivían). Quitar solo
`superseded_at is null` es un mutante equivalente: el CHECK `marketing_proposals_superseded_check`
no deja `superseded_at` en una propuesta aprobada o enviada. Con la migración,
`verificar-ia-medios.sql` sigue en verde sin tocarla.

### Gastos e inventario con sus reglas en la base (D89 a D91; F-317, F-318, F-323, F-324 a F-327 y F-330; migración `20261030040000`)

La revisión E5 encontró reglas de dinero y de stock que decidía el navegador o nadie: una compra con
cualquier fecha y en cualquier unidad, un ajuste que baja el stock sin motivo, un insumo archivado
con stock (el valor del inventario no cuadraba entre pantallas) que todavía entraba en una receta,
el objetivo de producción cambiado por REST por quien solo lleva la carta, un gasto terminado con
una fecha que sacaba de Finanzas meses que Contabilidad ya cerró y un gasto en 0 por la API. El
lote 1 no cambió ninguna de estas funciones; cada una se volvió a crear desde su versión vigente.

- **`register_purchase` v6** (D89, la v5 de `20261027130000` con tres bloques): la fecha va, en
  días de Quito, de hoy hacia atrás hasta el primer día del mes en curso o 7 días, lo que sea más
  antiguo (`invalid_date`, con la ventana en el mensaje); una sesión que no es la API
  (`session_user <> 'authenticator'`: la semilla, el sembrador, las suites) carga compras
  históricas con `ojo.purchase_backfill = 'on'`. Ligada a un insumo (elegido, hallado por su
  nombre o sin sumar al stock), va en su unidad (`invalid_unit`). Y deja `purchases.registered`
  con el nombre, la cantidad, la unidad, el precio, el total, la fecha, si sumó al stock y el
  `scope` (D60 esconde el hogar a quien no es el dueño).
- **`adjust_stock` v2** (D90): todo ajuste que baja la cantidad lleva motivo de 3 a 300
  caracteres, como la merma (`c_min_reason`); un insumo archivado no se ajusta (`invalid_state`).
- **`set_recipe` v5** (D90): un insumo archivado no entra en una receta (con su nombre en el
  mensaje) y la receta deja `inventory_items.recipe_saved` (el plato, cuántas filas y hasta 15
  ingredientes de 40 caracteres; el detalle cabe en los 2 kB de `audit_log`).
- **`inventory_item_archive_guard` v2** (D90): archivar, o nacer archivado, pide `quantity` en 0
  (P0001 con lo que queda).
- **`inventory_valuation` v3** (D90): sin los archivados en el total, el conteo, los «sin costo» y
  la lista: Stock (`stockValue`) y Movimientos dan la misma cifra. Desde el 4-nov
  `stockValue` también redondea como esta función, al final de la suma y no insumo por insumo
  (con cantidades de 3 decimales la diferencia llegaba a 2 centavos).
- **`menu_items_target_guard`** (D90; de disparador, sin EXECUTE para nadie): antes de crear un
  plato o de cambiar su `target_batch`, pide `is_admin()` o `inventory.manage` (42501); como
  `guard_menu_item_tax`, deja pasar las sesiones directas sin claims.
- **`end_expense` v4** (D91): en un gasto del restaurante, cambiar el último día no mueve días entre
  el inicio de los libros y el fin del último mes cerrado en `accounting_periods` de la entidad de
  la sucursal por omisión (la de `acct_expense_target`), aunque el módulo esté apagado. El último
  día va desde ese fin y un gasto que terminó dentro de lo cerrado no cambia; el hogar no mira los
  cierres.
- **`expenses_amount_pos`** (F-330): `check (amount > 0)`; si hubiera gastos en 0, nace NOT VALID y
  no los toca (en la base local del dueño no hay ninguno, 30-oct).
- Sin funciones nuevas de la API ni firmas ni permisos cambiados (cada una reemite su `revoke` de
  `public, anon, authenticated`, su `grant` a `authenticated` y su comentario, F-363):
  `funciones-publicas.json`, la matriz §4b y `lib/database.types.ts` no cambian.
  `lib/audit-actions-pure.ts` suma las dos acciones con su texto; `errores-sql.test.ts`, los dos
  códigos del panel.

Prueba: `verificar-gastos-y-compras.sql` (nueva; la fecha, la unidad, el último día y el monto),
`verificar-inventario.sql` §4 (el motivo al bajar, archivar en 0, el archivado fuera de las
recetas, de los ajustes y del valor), `verificar-permisos-carta-gastos.sql` §5 (el objetivo) y
`verificar-bitacora-por-area.sql` §7 (las dos huellas y su área). Sin la migración fallan las
cuatro, y también con 14 mutantes, uno por regla. `gastos-inventario-sql.test.ts` cuida que cada
función sea la anterior con su cambio, y nada más. Cambian, por D89 a D91: `verificar-finanzas.sql`,
`verificar-inventario.sql` §3 y el sembrador (la bandera), `verificar-anular.sql` §4b y
`verificar-archivar.sql` §3 (el motivo y el cero), la e2e `inventario.spec.ts` y
`bitacora-hogar-por-registro.test.ts` (la regla de D83). Ensayada con rollback sobre la base del
dueño (217 migraciones): las suites del bloque en verde y la foto de solo lectura, igual antes y
después.

### La huella del plato, del alta de un gasto y de los permisos de un rol (F-323; migración `20261030045000`)

`docs/25` §3, punto 7, pide bitácora para todo lo sensible, y la revisión E5 encontró que no
dejaban fila el cambio de precio, de variantes, del combo, de la visibilidad o del objetivo de un
plato (REST, con disparador de auditoría solo al borrar), el alta de un gasto (REST, y `expenses`
no tiene autor) ni los permisos que se agregan o quitan de un rol. La compra y la receta ya dejan
la suya desde `20261030040000`.

- **`menu_items_audit_changes`** (de disparador, `security definer` porque nadie escribe la
  bitácora por la API; sin EXECUTE para nadie) + el disparador `menu_items_audit_changes`,
  `after update … when (…)`: una fila por campo que cambió, con el nombre del plato y el antes y el
  después como texto, como los pinta la pantalla (`menu_items.price_changed`, `variants_changed`,
  `combo_price_changed`, `visibility_changed` con `visible`/`hidden`, e
  `inventory_items.target_changed`, en el área de Inventario por D90). No es `update of`: así ve lo
  que cambia un disparador `before` (archivar un plato lo oculta en `menu_item_archive_guard`).
  Las variantes van en hasta 600 caracteres por lado; si el detalle pasara de 1 800 bytes (el
  límite de `audit_log` es 2 000), van solo `from_count` y `to_count`: la bitácora nunca frena el
  cambio. Un `update` que deja el mismo valor no deja fila.
- **`expenses_audit_insert`** (de disparador, `security definer`) + el disparador `after insert`:
  `expenses.created` con quién (`auth.uid()`), el nombre, el monto, la frecuencia, las fechas, el
  día de pago, el rubro y el `scope` (D60 esconde el hogar a quien no es el dueño). Las notas no
  entran.
- **`save_role` v4** (la v3 de `20261016010000` con su cambio): `staff.role_saved` guarda además
  el nombre del rol y qué permisos se agregaron (`added`) y quitaron (`removed`); si no cupieran
  en 1 800 bytes, solo `added_count` y `removed_count`. La bitácora los muestra con el nombre de
  cada permiso (`admin.permissions.keys.*`).
- Qué sesiones dejan fila: las de la API (el panel, las funciones con el JWT de quien llama, la
  llave de servicio). Las sesiones directas sin claims (las migraciones, la semilla, un respaldo
  que se restaura, el SQL Editor) no, como las que dejan pasar `guard_menu_item_tax` y
  `menu_items_target_guard`: son de mantenimiento y quien entra así puede todo. El sembrador corre
  en `replica` y tampoco las dispara. El borrado sigue anotándose siempre (`audit_row_delete`, R6).
- Sin funciones nuevas de la API: `funciones-publicas.json`, la matriz y `lib/database.types.ts` no
  cambian; `save_role` reemite su `revoke` (con `authenticated`), su `grant` y su comentario
  (F-363). `lib/audit-actions-pure.ts` suma las seis acciones con su texto y `lib/audit-pure.ts`
  traduce la visibilidad y los permisos.

Prueba: `verificar-bitacora-por-area.sql` §8 (cada campo del plato y su área, archivar, el mismo
valor sin fila, las variantes que no caben, el gasto con su `scope` y lo que ve Contabilidad, la
sesión directa sin filas, el rol con lo agregado y lo quitado, y un rol de 60 permisos con solo los
conteos). Sin la migración falla, y también con 10 mutantes, uno por regla; uno de ellos (anotar
también las sesiones directas) lo atrapa §6, que siembra gastos sin claims.
`gastos-inventario-sql.test.ts` cuida que `save_role` sea la v3 con su cambio y los disparadores,
su sesión y sus permisos; `bitacora-huella-dinero.test.ts`, cómo los pinta la pantalla. Ensayada
con rollback sobre la base del dueño (217 migraciones), con la `20261030040000` antes: las suites
que tocan los platos, los gastos y los roles (`verificar-menu`, `verificar-borrado`,
`verificar-archivar`, `verificar-platos-agotados`, `verificar-recetas-variantes`,
`verificar-produccion-posible`, `verificar-cola-traduccion`, `verificar-traducciones`,
`verificar-permisos-carta-gastos`, `verificar-inventario`, `verificar-anular`,
`verificar-gastos-y-compras` y `verificar-finanzas`) quedan igual que sin ella, y `verificar-rrhh`
da los mismos dos fallos de la base del 3-nov (F-365) con y sin ella.

### La baja desde el primer mes abierto y el tope del avalúo (D91, D92; F-320, F-321; migración `20261030048000`)

Ninguna de las dos funciones la cambió el lote 1; cada una se volvió a crear desde su v1 con su
cambio, y nada más.

- **`asset_dispose` v2** (D91, la v1 de `20261013140000` con un chequeo): en un bien que deprecia,
  una baja con fecha de un mes que `depreciation_periods` ya cerró, o de antes de
  `asset_settings.start_period`, responde `invalid_state` con el primer mes abierto (o el inicio
  del sistema: saldo de apertura) en el mensaje. Antes se aceptaba y congelaba el valor en libros de
  `asset_balances()`, que suma todas las líneas cerradas, también las posteriores a la baja.
- **`asset_schedule` v2** (D92, la v1 de `20261013130000` con su cambio): `v_over_cap` (vehículo con
  avalúo mayor que `legal_num('dep_vehicle_value_cap', fecha de disponibilidad)`) se calcula una
  vez y solo ese caso deja el deducible en 0, como la LRTI art. 10 num. 18 vigente (R.O. 461-S,
  20-XII-2023). Un vehículo bajo el tope de antes de 2023 deduce como los demás bienes de antes de
  2023 (sin diferido). El parámetro no cambia.
- Sin funciones nuevas ni firmas cambiadas: `asset_dispose` reemite su `revoke` (con
  `authenticated`) y su `grant`, `asset_schedule` sigue interna, y las dos llevan su comentario
  (F-363).

Prueba: `verificar-activos.sql` §1 (dos camionetas de 2022, bajo y sobre el tope) y §2 (la baja de
febrero con enero a marzo cerrados y la de un bien de antes del sistema). Sin la migración fallan,
y también con 5 mutantes; `gastos-inventario-sql.test.ts` cuida que cada función sea la v1 con su
cambio. Ensayada con rollback sobre la base del dueño (217 migraciones, con la A y la B antes):
`verificar-activos.sql` y `verificar-sembrador-activos.sql` en verde.

### La primera cuenta bancaria pide la reautenticación fuerte y el plazo de facturación no baja de 7 años (D97, F-335, F-368; migración `20261030130000`)

D56 dejó fuera de la reautenticación fuerte la primera cuenta bancaria (sin fila guardada) hasta
que el dueño decidiera; respondió que también la pide (pregunta 37 del PDF, D97). Y
`validate_app_setting` dejaba bajar `billing_retention_years` hasta 1 año, aunque la factura se
conserva al menos 7 por obligación tributaria (`docs/22` §2.8): con 1 a 6, el paso d de
`run_scheduled_retention` le quitaba al pedido sus datos de facturación antes de tiempo y la
cédula de «Cobrar» dejaba de reusarlos (D64) (F-368).

- **`update_payment_settings` v3** (misma firma `p jsonb`; la v2 con cinco cambios): `v_had`
  guarda si había cuenta; sin ella, `v_strong` es `true` y guardar la primera pide `p.reason`
  (3–300) y `recent_strong_auth()` (`reauth_required` sin escribir nada si falta). Su
  `config.payment_account_changed` lleva `first` (`true` en la primera), `from` nulo en la
  primera y `holder_id_changed` falso en la primera (`v_had and …`). El correo y
  `show_holder_id` de una cuenta ya guardada siguen sin pedirla. La Bitácora pinta «primera
  cuenta» (`auditDetailParts`).
- **`validate_app_setting` v22** (la v21 con solo la rama de `billing_retention_years`): de 7 a
  20 años, con el mensaje «El plazo de facturación va de 7 a 20 años: la factura se conserva al
  menos 7 años por obligación tributaria.». `run_scheduled_retention` conserva su piso de 1 para
  los argumentos explícitos (las suites simulan plazos cortos como `postgres`): el piso es del
  ajuste que edita el panel. Configuración → Datos lee sus topes de `RETENTION_LIMITS`
  (`lib/retention-pure.ts`, antes copiados en el formulario) y el campo de facturación dice por
  qué no baja de 7. No cambia datos: un valor guardado menor que 7 (en la base local del dueño es
  7) queda hasta que se guarde otro.
- Sin funciones nuevas ni firmas cambiadas: `funciones-publicas.json`, la matriz §4b y
  `lib/database.types.ts` no cambian.

Prueba: `verificar-reautenticacion-ajustes.sql` §8a (la primera cuenta con la sesión débil y con
la fuerte sin motivo recibe `reauth_required` y la tabla sigue vacía; con todo se guarda y la
bitácora lleva `first`, `from` nulo, los últimos 4 dígitos, sin el número entero ni la cédula
y sin «otra cédula») y `verificar-cola-y-ajustes-con-bitacora.sql` §1 (6 y 1 dan `invalid_input`
con el mensaje de la base antes de la reautenticación; 7 a 20 pasan la validación, 21 no). Sin la
migración fallan §8a («la primera cuenta no pidió la reautenticación», `{"ok": true}`) y §1 (6
pasaba la validación); tres mutantes de §8a también fallan (sin `v_had and`, sin `first` y con
la primera sin pedirla). `primera-cuenta-con-reauth.test.ts` cuida que la v3 sea la v2 con sus
cinco cambios y nada más, y `plazo-de-facturacion-minimo.test.ts` que cada tope de Configuración
→ Datos sea el de la base. Cambian, citando D97: `reauth-mfa-y-cuenta.test.ts` (la v2 va justo
después de la v1), `verify:schema` (siembra la cuenta con `service_role` cuando falta) y la e2e
`tarjeta-en-linea.spec.ts` (`insertTestRow`).

### La cola de comprobantes por la base, la bitácora de los ajustes con su valor y la conservación que cuenta las reservas (D97, F-373, F-346 b; migración `20261030135000`)

Datos personales → «Borrar de Storage» marcaba `receipt_cleanup_queue` con un UPDATE desde el
navegador: la policy `receipt_cleanup_admin_all` (FOR ALL) se lo permitía a la sesión del dueño (D55
solo cerró `anon`) y no quedaba rastro de qué se borró; un DELETE quitaba de la cola un comprobante
que nunca se borraba. `config.setting_changed` guardaba solo la clave (G01: «la clave, nunca el
valor»), así que el dueño no veía qué cambió. `retention_runs` no contaba las reservas que el paso
c-bis deja sin contacto. Y la descripción de `loyalty-unlink-daily` decía «más de 24 meses» aunque
la tarea lee `loyalty_window_months` (6 a 36) (F-346 b).

- **`mark_receipts_removed(p_ids bigint[])`** (nueva, `SECURITY DEFINER`, solo `authenticated`): el
  dueño (`is_admin`), de 1 a 200 ids sin nulos (si no, `invalid_input` sin tocar nada), marca
  `processed_at` de los que seguían pendientes, deja `data.receipts_removed` con `{count, ids}` (sin
  las rutas) y responde `{ok, marked}`. El panel la llama por tandas de 50 y revisa `error` y `ok`
  (`deleteQueuedReceipts`); el `message` de la base se muestra tal cual.
- **`receipt_cleanup_queue`:** sin INSERT, UPDATE ni DELETE para `public`, `anon` y `authenticated`;
  la policy pasa a FOR SELECT del dueño (`receipt_cleanup_admin_select`). No cambia quién la llena:
  las funciones `SECURITY DEFINER` de `postgres` y `service_role` (`receipt-cleanup`, con
  `receipts_pending` y `receipts_mark_removed`).
- **`audit_app_setting` v2** (disparador): `config.setting_changed` lleva `{from, to}` (en un INSERT,
  `from` nulo). Ningún valor de `app_settings` es un secreto (las claves van a Vault, D29); el correo
  de avisos de la IA, de una persona del equipo, queda como «***», y un valor de más de 600
  caracteres (el lote de la semilla de demostración) como «[…]». Los sensibles siguen además en
  `config.sensitive_setting_changed` con el motivo. La Bitácora pinta el antes y el después de los
  dos (`auditDetailParts`): números, «encendido/apagado», textos y objetos resumidos a 60
  caracteres.
- **`retention_runs.reservations_anonymized`** (nueva, nula en las corridas de antes, `>= 0`) y
  **`run_scheduled_retention` v16** (la v15 con esa cuenta en la fila y en el JSON, y nada más):
  Configuración → Datos y «Aplicar ahora» la muestran.
- **`automation_catalog` v13** (la v12 con solo esa descripción): «…los pedidos que pasaron el plazo
  del programa (Configuración → Marketing)…»; `messages/es.json` repite el texto exacto.
- `funciones-publicas.json` y la matriz §4b suman `mark_receipts_removed`; `lib/database.types.ts`
  suma la función y la columna (a mano, sin aplicar la migración).

Prueba: `verificar-cola-y-ajustes-con-bitacora.sql` §2 (un cliente no marca; nulo, vacío, con un nulo
o de 201 dan `invalid_input`; el dueño marca dos de tres y la bitácora tiene quién, cuántos y los
ids, sin las rutas; repetir marca 0; como `authenticated` el dueño no actualiza, borra ni inserta
la cola, 42501, pero la lee, y un cliente no), §3 (un número, el correo enmascarado en tres pasos,
una clave nueva sin «antes» y un valor largo como «[…]») y §4 (una reserva de hace 400 días: la
corrida la cuenta en su JSON y en su fila). Sin la migración fallan los tres (cada bloque por
separado), y también cuatro mutantes (sin el revoke de la tabla, sin enmascarar, sin `is_admin` y
sin la cuenta en la fila). `cola-de-comprobantes-y-bitacora.test.ts` cuida la forma de la migración,
que `run_scheduled_retention` y `automation_catalog` sean las anteriores con su cambio y nada más, y
que el servicio no escriba la tabla; `bitacora.test.ts` suma los valores de los ajustes y la cuenta
de comprobantes. Cambian, citando D97: `verify:schema` borra sus filas de prueba de la cola con
`service_role` (la sesión del dueño ya no puede) y el doble de `servicios-datos.test.ts` imita la
RPC en vez del UPDATE de la tabla (y suma el `{ok:false}` de la base).

### La bitácora sin el ruido de las automatizaciones (D110; migración `20261103121000`)

`refresh_zone_daily_stats` (la tarea del mapa de sectores de cada madrugada y, por
`mkt_refresh_zone_stats`, el botón «Actualizar ahora» de Marketing → Sectores) guarda la hora en
`app_settings.zone_stats_refreshed_at`, y `audit_app_setting` dejaba por eso «Cambió un ajuste ·
zone_stats_refreshed_at» cada vez, mezclado con los ajustes del dueño (31 filas en su base al 4-nov:
8 de la tarea, con actor nulo, que la bitácora muestra como «Sistema», y 23 del botón, con quien lo
pulsó). La v3 deja de anotar las dos.

- **`audit_app_setting` v3** (disparador) = v2 (`20261030135000`) con `c_machine_keys` (hoy solo
  `zone_stats_refreshed_at`): esas claves no se anotan. Lo demás igual (el correo de la IA como
  «***», el tope de 600 caracteres, la firma y los permisos). Las filas que ya existen se quedan.

Del lado de la pantalla (sin migración, D110): toda acción que escriben las migraciones tiene su
texto y su grupo (`lib/audit-actions-pure.ts` y `lib/audit-actions-back-office-pure.ts`;
`bitacora-acciones-de-la-base.test.ts` lee las migraciones y falla si aparece una sin texto), «Sobre
qué» nombra el módulo, la corrida, la cuenta del sistema, la factura y la sucursal (`lib/audit.ts`
las busca con los permisos de quien mira) y la foto de lo borrado (`<tabla>.deleted`) del mismo
instante y el mismo id se junta con la fila de su función cuando las dos caen en la misma página
(si la pareja queda partida entre dos páginas, se ven las dos; D110). `audit_log_list` no cambia.

Prueba: `verificar-textos-legibles.sql` §1 (la marca no deja fila; `mkt_k_min` sí) y
`textos-legibles-sql.test.ts` (la v3 es la v2 con su cambio y nada más). Sin la migración falla §1.

### Los textos que escribe la base, legibles (D110; migración `20261103122000`)

- **`compliance_overview` v2** = v1 (`20261013080000`) con `holiday_cantons` (los cantones con
  feriados locales aprobados, `{region, canton}`, la subconsulta de `employees_overview`) y, en cada
  RUC, `current_regions` (las regiones de sus sucursales abiertas). RRHH → Declaraciones → Ajustes
  ofrece el cantón del domicilio en una lista (por región, con su nombre: «Quito») y «Calcular» del
  décimo cuarto propone la región de hoy, no la primera en orden alfabético de `regions` (que trae
  también la historia).
- **`tax_certificate` v2** = v1 (`20261013090000`) con un mensaje por caso: sin año, `invalid_input`
  «Elige el año.»; con un `employee_id` que no es un id, «Elige la persona.»; y sin ficha propia
  (Mi ficha de quien no es empleado), `not_found` «No tienes una ficha de empleado en este negocio.».
  Antes los tres decían «Elige la persona y el año.».
- **`reservations_closeout_daily` v3** = v2 (`20261027590000`) con el aviso en singular cuando hay
  una sola reserva («Hay 1 reserva … márcala «Entregado», ciérrala …»).

Firmas y permisos, iguales (`tax_certificate` y `compliance_overview` quedan revocadas también de
`authenticated` antes del `grant execute … to authenticated`). Prueba: `verificar-textos-legibles.sql`
§2 a §4 y `textos-legibles-sql.test.ts` (cada una es la anterior con su cambio y nada más). Sin la
migración fallan §2, §3 y §4. Ensayo con rollback sobre la base del dueño (237 migraciones), con las
dos migraciones: la suite nueva en verde, y `verificar-anticipo-devolucion`,
`verificar-anticipo-revision`, `verificar-cola-y-ajustes-con-bitacora` y `verificar-rrhh` (esta con
las sucursales sin cantón y los módulos apagados, como la CI) dan lo mismo con y sin ellas.

### La anulación en PayPhone no depende del navegador (F-140; migración `20261027250000`)

`online_payments` suma `reverse_due_at`, `reverse_attempts` y `reverse_error`. Un disparador en
`refund_requests` (`refund_requests_online_reverse`) deja la anulación debida al autorizarse la
devolución del total de hoy (cancelar, anular o revertir) de un cobro en línea aprobado, como
`online_payment_reverse_info`. La tarea `payphone-reverse` (cada 5 minutos, legal y sin pausa; en
el catálogo de Automatizaciones) llama a `jobs_dispatch('payphone')`, que despierta a la Edge
Function con el token de Vault solo si `online_payments_reverse_due` (service_role) trae algo: el
mismo día de Ecuador y menos de 12 intentos (`online_reverse_max_attempts`). La acción
`reverse_pending` de `payphone` llama a Reverse y anota cada intento con `online_payment_voided` v2
(el bueno saca el cobro de la cola; el fallido suma un intento y su motivo). La columna calculada
`order_online_reverse` (solo el personal) le dice a la tarjeta «pendiente» o «failed» (otro día o
los intentos agotados: se devuelve por transferencia). PayPhone sigue apagado. Prueba:
`verificar-tarjeta-en-linea.sql` §6 (antes de la migración falla) y
`verificar-automatizaciones.sql` (la tarea nueva, fija y sin pausa).

### Los restos de las reservas por cuentas (B6.7, migración `20261024040000`)

El detalle de negocio está en `docs/03` («Los restos de las reservas por
cuentas»); la fórmula del flujo de caja, en `docs/38` §4.

- **`reschedule_reservation(p jsonb)`** (authenticated; `orders.create` en la
  sucursal o el dueño): `reservations.reserved_at` y `orders.reservation_at`
  de sus cuentas vivas, en la ventana de `create_reservation`
  (`invalid_reservation`), si la cocina no empezó ninguna
  (`order_kitchen_started`); un evento `ajuste` por pedido y la bitácora
  `reservation.rescheduled` (con las horas de Quito y las exactas).
- **`cancel_reservation_account(p jsonb)`** (authenticated;
  `orders.update_status` y `recent_password_auth`, R35): cancela el pedido de
  una cuenta (motivo de la lista `cancel`) y llama a
  `reservation_apply_advance`. Responde `refund_request_required` si lo
  verificado menos lo aplicado a cuentas cobradas pasa lo pedido al reservar
  en las otras cuentas sin cobrar; `invalid_state` con una transferencia por
  verificar, una cuenta cobrada o empezada, sin pedido o la última con
  pedido. Bitácora `reservation.account_cancelled`.
- **`merge_reservation_accounts(p jsonb)`** (authenticated; `orders.create`):
  pasa todas las líneas del pedido de una cuenta (`order_items.order_id`, con
  su `prepaid` y sus `order_item_modifiers`) al de otra, suma el subtotal, el
  total y `stock_consumed`, toma las alergias del grupo si la que recibe no
  tenía, y cancela la primera con `cancel_reason_code = 'account_merged'`,
  total 0 y `stock_consumed = '{}'` (no hay stock que devolver). Las reglas de
  `move_reservation_item`: misma reserva, las dos sin cobrar, misma etapa de
  cocina, sin cortesías, ajustes ni devoluciones. Bitácora
  `reservation.accounts_merged`.
- **`finance_cashflow` v3**: entradas = (total − Σ `prepaid`) de lo cobrado
  por `paid_at` + `reservation_payments` verificados por `verified_at`
  (`advances` por día y en total); `receivable` resta Σ `prepaid`.
- **`orders_push_notify` v3**: la cuenta juntada (`account_merged`) no avisa
  «Cancelado». **`order_can_undo` v2** no la ofrece para deshacer y
  **`orders_action_guard` v7** la rechaza por la API (F-101).
- **`reservation_defer_stock(p_order uuid)`** (interna) y
  **`move_reservation_item` v2** (F-100): una cuenta de reserva aplaza su
  stock (`stock_deferred`) solo si nació con platos con receta. Si dos cuentas
  sin empezar con distinto estado se mezclan (pasar o juntar), las dos pasan
  a aplazar: lo descontado vuelve con un movimiento «devolución» y
  `stock_consumed` queda vacío hasta que la cocina empieza. Entre dos cuentas
  que descuentan al momento, `move_reservation_item` lleva lo descontado con
  el plato también antes de empezar.

Pruebas: `verificar-reservas.sql` §10–§14, `verificar-sembrador-finanzas.sql`
§2 y la matriz §4b.

### Las decisiones chicas del flujo (B6.6, migración `20261024035000`)

Q-B6.4 a Q-B6.7 del plan de cierre («sí» del dueño); el detalle de negocio
está en `docs/03` («Las decisiones chicas del flujo»).

- **Volver a la cocina con motivo (F-46).** `order_action_reasons` admite la
  acción `reopen` (CHECK rehecho con su nombre y la siembra completa, con
  `status_by_mistake`, `items_missing` y `other`). **`reopen_order(p jsonb)`**
  (authenticated): un pedido `entregado`, `retirada` o `motorizado` vuelve a
  `preparando` con el motivo (`order_reason_ok`), con `orders.update_status`
  en su sucursal o el dueño; el motivo llega al evento por `ojo.order_reason`
  (como `cancel_order`) y a la bitácora (`orders.reopened`). Un «No
  retirado» no vuelve. Desde D94 (F-268, `reopen_order` v3) un domicilio
  en `motorizado` o `entregado` tampoco (ver «Un domicilio que ya salió no
  vuelve a la cocina»).
- **`orders.not_picked_up_at`** y **`close_not_picked_up(p jsonb)`**
  (authenticated): un `para_llevar` cobrado, en `preparando` o `retirada`,
  sin devolución pedida, pasa a `entregado` con la marca y el motivo
  `not_picked_up` en su evento (R1: la venta cuenta); bitácora
  `orders.not_picked_up`.
- **`orders_action_guard` v6**: por la API nadie, tampoco el dueño, regresa a
  `preparando` un pedido entregado, listo o en camino, ni cambia
  `not_picked_up_at`. **`trg_orders_action_guard`** se rehace con esa columna
  en su lista (`BEFORE UPDATE OF …`): sin ella el disparador no corría y el
  dueño, a quien `orders_staff_guard` no frena, la cambiaba.
- **La foto de los borradores (F-52).** **`audit_row_delete_private()`**
  (trigger, sin EXECUTE para nadie) guarda la fila completa en `deleted_rows`
  —un asiento con sus `lines`, una nómina con sus `slips` y los rubros de
  cada uno, un reparto de utilidades con sus `lines`— y en `audit_log` solo
  `{deleted_row: id}` (la bitácora la lee también `audit.view`). Disparadores
  `trg_audit_delete_private_<tabla>` (BEFORE DELETE) en `journal_entries`
  (solo `origin = 'manual'`: los automáticos los rehace
  `acct_rebuild_entry_lines`), `payroll_runs`, `profit_sharing_runs`,
  `payroll_adjustments`, `employee_termination_lines` (solo
  `source = 'manual'`: las calculadas las rehace `termination_calculate`),
  `employee_leaves`, `work_shifts`, `journal_source_accounts` e
  `integration_secrets` (la fila no trae la clave: `secret_id` y `last4`).
  Sin foto: lo creado y borrado en la misma transacción (`created_at =
  now()`) y el borrador del cierre del ejercicio (`family = 'closing'`, lo
  rehace `acct_close_year`), F-97.
- **`run_scheduled_retention` v9**, paso h (en su propio bloque): borra de
  `deleted_rows` la foto de lo de RRHH vencido: las ausencias con
  `health_record_retention_years`; nóminas, ajustes, utilidades, líneas de
  salidas y turnos con `payroll_record_retention_years`; nunca la de una
  persona con un documento retenido por un juicio (`employee_on_legal_hold`,
  como `hr_anonymize_expired`; F-98).
- **`orders_push_notify` v2**: cerrar como «No retirado» no manda el aviso
  «Entregado» (F-95).
- **`reopen_order` y `close_not_picked_up`** miran el permiso antes de buscar
  el pedido y, para el personal, `order_visible_without_history` (F-94).
- **Vista `order_history`** (`security_barrier`, con los permisos de su
  dueño): `id`, `created_at`, `customer_name`, `order_type`, `status`,
  `payment_status`, `payment_method`, `total`, `reservation_at`,
  `people_count`, `table_number`, `not_picked_up_at` e `items` (jsonb con
  nombre, variante, cantidad y cambios). Su filtro: el dueño, o la sucursal
  en `permission_branches('orders.history')`. **Solo lectura:** `revoke all
  … from public, anon, authenticated` y `grant select` a authenticated; en
  Supabase nacía con INSERT, UPDATE y DELETE para los dos y, al ser
  actualizable con los permisos de su dueño, quien tenía el historial habría
  cambiado pedidos sin las policies (F-92). `verificar-privilegios.mjs` falla
  si una vista de `public` se puede escribir.
- **Policies sin el brazo de `orders.history`**:
  `orders_select_own_admin_or_staff`, `order_items_select_own_admin_or_staff`,
  `order_events_select_admin_or_staff`, `order_delivery_staff_select` y
  `reservations_select` (las de las hijas siguen mirando el pedido).
- **`track_orders_v2` v6**: 30 días desde el pedido (una reserva, desde su
  fecha; `greatest(created_at, reservation_at)`) y `not_picked_up`.

Pruebas: `verificar-decisiones-del-flujo.sql` (§1–§6),
`verificar-ordenes-historial.sql` §2–§3, `verificar-avisos-push.sql` §3e,
`verify:schema` §8z y §4b, y `verificar-privilegios.mjs`.

### Las alergias en la cuenta, apagadas (6.5, B6.3, migración `20261024030000`)

Quien tiene cuenta puede guardar sus alergias para que el pedido guiado las
marque en cada plato. Es un dato de salud: nace apagado y lo enciende la
política nueva (9.2) en Configuración → Datos.

- **`profile_allergens`** (una fila por cuenta: `allergens allergen[]` de 1 a
  14 desde F-491, el tamaño del tipo con la piña y el ajo; eran 12; `consented_at`, `updated_at`; cuelga de `auth.users` con on delete
  cascade). No va en `profiles` porque el dueño lee todos los perfiles: aquí
  la RLS deja leer solo la propia fila (ni el personal ni el dueño leen las
  ajenas) y nadie escribe por la API.
- **`app_settings.allergens_in_account_enabled`** (`validate_app_setting`
  v19, booleano; sin la fila, apagado) y `allergens_in_account_enabled()`
  (interna).
- **`get_my_allergens()`**, **`save_my_allergens(p jsonb)`** (de la lista,
  sin repetir, y con la autorización expresa cada vez: `consent_required`;
  sin alergias, las olvida; la bitácora anota que cambió, no cuáles) y
  **`forget_my_allergens()`** (revocar: borra en el acto, también apagado).
  Apagado, leer y guardar responden `feature_off` (con `has_saved`, para
  que Mi cuenta ofrezca borrar lo guardado antes).
- **`export_my_data` v7** las incluye; **`run_scheduled_retention` v8** las
  borra a los 24 meses sin pedidos ni cambios.
- La web: «Mis alergias» en Mi cuenta (`AccountAllergies`) y el plato que
  abre con ellas marcadas (`DishSheet`, solo en la web: en «Nueva orden» del
  panel no van las de quien atiende).

Pruebas: `verificar-alergias-cuenta.sql` (§1–§5), `alergias-cuenta.test.ts`
y la e2e `alergias-cuenta.spec.ts` (encendido solo durante la prueba, F-73).

### El comprobante después (6.4, B6.1, migración `20261024010000`)

La transferencia del público ya no exige la captura para crear el pedido o la
reserva; se sube después desde el seguimiento (reglas y por qué en
`docs/03`, «El comprobante después»). Lo nuevo en la base:

- **Columnas.** `orders.receipt_deadline_at` y
  `reservations.receipt_deadline_at`: hasta cuándo el público puede subir la
  captura (solo la web sin captura las tiene).
- **`app_settings`.** `receipt_deadline_hours_order` (1 a 12, 2 por omisión)
  y `receipt_deadline_hours_reservation` (2 a 72, 24): `validate_app_setting`
  v18 y Configuración → Datos. `receipt_deadline_hours(p_kind)` las lee
  (interna).
- **`create_order` v21.** El público por transferencia sin captura entra con
  su plazo (2 horas; 24 si es reserva) y la respuesta lo trae. **`create_reservation`
  v2.** La web reserva sin captura: sin pago del anticipo, con su plazo de 24
  horas y como mucho 3 reservas esperando por teléfono (`too_many_unpaid`).
- **`attach_order_receipt(p jsonb)`** (anon y authenticated): liga una
  captura recién subida (que exista en `payment-receipts`, de la última hora
  y de nadie más) a un pedido por transferencia sin cobrar, sin cancelar y
  sin captura, o crea el pago del anticipo por verificar de la cuenta de una
  reserva de la web; deja el evento `comprobante`; 5 intentos por hora por
  pedido y 10 por minuto por conexión.
- **`order_receipt_missing(orders)`**: la regla «sin captura no hay cocina».
  La usa `order_status_guard` v4 (`P0001`, `detail = 'receipt_missing'`) y es
  la columna calculada `receipt_missing` de la tarjeta de Órdenes (EXECUTE
  solo authenticated; corre con los permisos de quien la llama, F-87).
- **Internas de los plazos y el anticipo** (revisión adversaria, F-82 a
  F-84): `order_receipt_deadline(orders)` (el plazo y, si se reactivó, otro
  desde ese cambio), `reservation_receipt_deadline(uuid)` (el plazo y, tras
  un rechazo, otro desde el rechazo) y `reservation_advance_expected(uuid)`
  (todo o la mitad de las cuentas sin cancelar).
- **`cancel_expired_unpaid` v6**: anula al vencer `receipt_deadline_at` (la
  reserva sin captura, a su plazo y no 24 horas antes de la fecha) y conserva
  su lógica de reservas.
- **`cancel_order` v5** (F-40): un pedido con su captura sin verificar se
  cancela sin cobrar solo con `payment_not_received` (si no,
  `receipt_unverified`).
- **`track_orders_v2` v5**: `has_receipt` (sin la URL) y `receipt_deadline_at`
  (el plazo efectivo); en la reserva, `advance_online`, `advance_expected` y
  su `receipt_deadline_at`.
- La policy del bucket `payment-receipts` no cambia (`docs/03` dice por qué).

Pruebas: `verificar-comprobante-despues.sql` (§1–§8; §8, la revisión
adversaria), `verificar-reservas.sql` §2e y `verify:schema` §5d y §5e.

### Las reservas por cuentas (6.1, parte B-1, migración `20261017030000`)

Cada cuenta de una reserva es **un pedido propio** (`orders`): su cobro, su
factura, su caja, sus libros y su cocina son los de siempre. Lo nuevo:

- **`reservations`**: el local, el día y la hora (`reserved_at`), las
  personas (1 a 50), el titular (`holder_name`, `holder_phone`, y
  `customer_id` si reservó con su cuenta), el plan del anticipo
  (`advance_plan`: `total`, `mitad` o `ninguno`, este solo del panel), el
  estado (`abierta`, `cerrada` o `cancelada`, con quién, cuándo y el
  motivo), el canal (`web` o `panel`), la `client_ref` (única por negocio:
  el mismo intento no crea dos), las notas, **`seen_at`/`seen_by`** (la
  pestaña Reservas titila hasta que alguien la abre) y `closed_at`.
- **`reservation_accounts`**: las cuentas, con su nombre (1 a 40, sin
  repetir) y su orden (1 a 20 desde `20261017040000`: la web crea hasta 8 y
  el panel agrega hasta 20 al dividir la cuenta). Una cuenta sin platos no
  tiene pedido: nace con el primero.
- **`reservation_payments`**: «Pagos de la reserva». Monto, forma
  (`efectivo`, `transferencia` o `tarjeta`), comprobante (`is_receipt_url`),
  estado (`por_verificar`, `verificado`, `rechazado` o `devuelto`), el turno
  de caja si fue efectivo, la nota, quién lo registró, quién lo verificó y
  el motivo si se rechazó.
- **`orders.reservation_account_id`** (único): el pedido de cada cuenta.
- **`order_items.preordered`** (pedido al reservar) y
  **`order_items.prepaid`** (lo que el anticipo ya pagó de esa línea; entre
  0 y su subtotal).
- **`electronic_invoices.payments`**: de 2 a 6 formas de pago `{code,
  total}` cuando la factura de una cuenta lleva el anticipo y lo de ahora;
  vacío, una sola por el total, como antes.

Las tres tablas tienen RLS y solo se leen, con la misma regla de `orders`
(2.3): el dueño, quien tiene `orders.history` en esa sucursal y, con solo
`orders.view`, lo vigente (abiertas, las que vienen y lo que cambió hoy);
las cuentas y los pagos, por la reserva. El cliente no las lee: su
seguimiento va por `track_orders_v2` (revisión de B, F-62). Nadie las
escribe por la API: anon no tiene nada y authenticated solo `select`. La
conservación las deja anónimas pasado el plazo de contacto
(`reservations.anonymized_at`, F-70). Todo pasa por estas funciones:

| Función | Quién | Qué hace |
| --- | --- | --- |
| `create_reservation(p_reservation, p_accounts)` | anon y authenticated | Valida (cuentas, fecha, personas, titular, teléfono, local, anticipo) y crea la reserva, sus cuentas y el pedido de cada cuenta con platos, en una transacción. El público: todo o la mitad por transferencia con comprobante (`por_verificar`); el personal (`orders.create`): también «todavía no paga», y lo pagado ahora con `payments.confirm` (el efectivo, en su turno). Idempotente por `client_ref`; los intentos se cuentan una vez. |
| `add_order_items(p)` | personal con `orders.create` | Agrega platos a una cuenta de una reserva abierta: se suman a su pedido (si estaba servido vuelve a la cocina) o nace el pedido de una cuenta vacía. Nunca a una cuenta cobrada. |
| `add_reservation_account(p)` | personal con `orders.create` | Dividir la cuenta al llegar (`20261017040000`): agrega una cuenta sin platos a una reserva no cancelada, con un nombre que no se repite, hasta 20. |
| `rename_reservation_account(p)` | personal con `orders.create` | Cambia el nombre de una cuenta sin cobrar (sin repetir otro); su pedido lo toma si llevaba el de la cuenta. |
| `move_reservation_item(p)` | personal con `orders.create` | Pasa un plato (`line_kind = 'normal'`, sin cortesía, cambio ni devolución), o algunas porciones, a otra cuenta sin cobrar de la misma reserva. Lo pagado (`prepaid`) va con el plato en proporción; si la cocina ya empezó, lo descontado pasa de un `stock_consumed` al otro sin mover el inventario. Las dos cuentas en la misma etapa de cocina; ninguna se queda sin platos; el pedido de una cuenta vacía nace en esa etapa. Bloquea la reserva antes que los pedidos (F-69). Desde F-272 (v4, `20261029140000`), un plato con alergias lleva el permiso de salud de la cuenta que lo pasa a la que no lo tenía. |
| `register_reservation_payment(p)` | `payments.confirm` | Un pago hecho en el local, verificado al registrarse, hasta lo que falta del anticipo. |
| `verify_reservation_payment(p)` | `payments.confirm` | Verifica (se reparte en los platos) o rechaza, con motivo de 3 a 300, la transferencia de la web. |
| `mark_reservation_seen(p_reservation)` | `orders.view` | La primera persona que abre la reserva la marca vista. |
| `cancel_reservation(p)` | `orders.update_status`, con motivo y la contraseña reciente | Cancela una reserva sin dinero verificado: sus cuentas abiertas se cancelan y las transferencias por verificar se rechazan. Con anticipo verificado responde `refund_request_required`. |
| `order_advance_applied`, `order_reservation_locked`, `reservation_apply_advance`, `reservation_summary`, `acct_reservation_payment_target` | internas | Lo pagado de un pedido; si la cuenta se resuelve desde la reserva (algo pagado, o platos pedidos al reservar con un anticipo verificado o por verificar); el reparto; la respuesta de la reserva; el asiento del pago. |

**`create_order` v19** recibe la cuenta en ajustes locales de la
transacción que solo ponen estas funciones (`ojo.reservation_account`,
`ojo.reservation_preorder` y `ojo.append_order`; por la API no llegan): la
cuenta de una reserva no cuenta intentos ni pide comprobante por su cuenta
(van en la reserva), nace sin forma de pago (`pendiente`: se elige al
cobrarla en el local) y al agregar en el local no mira la ventana de la
fecha. Sigue siendo la única vía para crear pedidos y líneas.

**El disparador `trg_orders_close_reservation`** (AFTER UPDATE OF
`payment_status, status`) cierra la reserva cuando ninguna de sus cuentas
con pedido sigue pendiente y al menos una pagó, al cobrar o al cancelar una
cuenta (F-61); agregar platos a una cuenta sin cobrar de una reserva cerrada
la vuelve a abrir. Su función no se llama por la API. `orders_action_guard`
protege `orders.reservation_account_id` (su disparador mira esa columna) y
no reactiva la cuenta de una reserva cancelada (F-67).

**Lo que cambia en el dinero** (ver `docs/03`, «Las reservas por cuentas»):
`cash_expected`, la contabilidad (`reservation_payment` como fuente nueva,
`acct_order_target`, `acct_reconciliation`), `prepare_invoice`,
`invoice_for_signing`, `confirm_payment` y `get_charge_rule`; las guardas de
`cancel_order`, `void_order`, `request_refund`, `request_revert` y
`request_item_removal` (`reservation_advance`); `cancel_expired_unpaid`,
`run_scheduled_retention`, `discard_receipt` y `track_orders_v2`.

Pruebas: `verificar-reservas.sql` (§1 la web crea, §2 lo que no se acepta,
§3 verificar y registrar, §4 agregar en el local, §5 cobrar con caja,
libros, factura y cierre, §6 cancelar, §7 tareas, seguimiento y permisos),
la matriz §4b de `verify:schema` y `sri-xml.test.ts`/`sri-ride.test.ts`
(dos formas de pago).

### Contabilidad, el núcleo (G16a, migración `20261013110000`)

El libro diario de partida doble, por RUC y con líneas por sucursal
(`docs/36`, D41). Módulo `module_contabilidad`, apagado; permisos
`accounting.view`, `accounting.manage`, `accounting.approve` y
`accounting.close` (área `accounting`, para el rol Contabilidad), todos para
todo el negocio (D31).

- **`ledger_roles` (global, sin `tenant_id`):** los 48 roles del sistema
  (caja, bancos, ventas con IVA, IVA por pagar, sueldos, IESS…), con el tipo
  de cuenta que piden y si son «por clasificar». Solo los cambian las
  migraciones; los lee cualquier sesión. Desde D70, `retired_at`: un rol
  retirado no se exige ni se ofrece (`tips_payable`, F-290).
- **`ledger_accounts`:** el plan de cuentas de cada negocio, en árbol (código
  numérico con puntos, tipo, sección del estado financiero). El sembrado
  (`acct_seed_chart`, 63 cuentas) es provisional. Un trigger cuida que una
  madre no reciba movimientos, que el tipo de una cuenta con movimientos no
  cambie y que una con saldo o con un rol no se desactive.
- **`ledger_role_accounts`:** la cuenta de cada rol (del tipo que pide, hoja y
  activa; un trigger lo exige).
- **`accounting_settings`:** desde cuándo se llevan los libros (el primer día
  de un mes; vacío: no se aprueba nada), el método de inventario y cuándo se
  validó el plan. Los cambia el dueño (`acct_save_settings`); la fecha y,
  desde D70 (F-280), el método no cambian después del primer asiento
  aprobado.
- **`journal_entries` y `journal_lines`:** el asiento (fecha, ejercicio,
  número al cerrar el mes, familia, origen manual o automático con su clave,
  glosa, estado, quién lo armó, cambió y aprobó, la reversión) y sus líneas
  (cuenta, rol, debe o haber —nunca los dos—, sucursal, centro de costo,
  caja). Triggers: lo aprobado no cambia ni se borra, ni como `postgres`,
  salvo el número (`ojo.acct_numbering`) y quién lo revierte
  (`ojo.acct_reversal`); las líneas de un aprobado tampoco (B14).
- **`accounting_periods` y `journal_counters`:** los meses cerrados de cada RUC
  y el último número de cada ejercicio (`acct_number_period`, con
  `select … for update`).
- **`journal_source_postings` y `journal_source_accounts`:** el puente de G16b
  entre lo que pasó y su asiento (sin FK al origen, D16) y la cuenta elegida
  para un gasto, un movimiento de caja o una compra.
- **RLS:** todas se leen con `accounting.view`, el acuerdo de
  confidencialidad y el módulo encendido (`accounting_module_enabled`, la
  única función de contabilidad que la policy puede llamar); nadie escribe
  por REST. `journal_counters` no se lee. Desde D70 (F-289), los libros no
  se vacían con TRUNCATE (`acct_no_truncate`).
- **RPC:** `acct_overview`, `acct_chart`, `acct_save_account`,
  `acct_set_role_account`, `acct_save_settings`, `acct_save_manual_entry`
  (de 2 a 200 líneas; si no cuadra se guarda con aviso), `acct_delete_draft`,
  `acct_approve_entries` (cuadra, mes abierto, desde el inicio, cuentas
  activas y cuatro ojos: devuelve los aprobados y los rechazados con su
  motivo), `acct_reverse_entry` (solo de un manual aprobado),
  `acct_set_period_status` (cerrar en orden, sin borradores ni saldo por
  clasificar; reabrir solo el último, con motivo), y las lecturas
  `acct_entries_list` (de 50 en 50), `acct_entry_detail`, `acct_journal`,
  `acct_ledger` y `acct_trial_balance`. Bitácora: `accounting.*`.
- **Pruebas:** `scripts/sql/verificar-contabilidad.sql` §1 y la matriz §4b.
  Con G16b, §1 vacía los datos operativos dentro de su transacción (cerrar
  un mes ahora pasa a borradores lo que hubo en él).

### Contabilidad, los asientos automáticos (G16b, migración `20261013120000`)

Lo que pasó en el negocio se vuelve asiento en borrador, que contabilidad
aprueba (`docs/36` §5). Nada se escribe por REST.

- **`order_tax_lines(pedido, fecha)`:** el IVA por línea de un pedido, una
  sola regla (C2) para la factura y los libros. `prepare_invoice` v3 la usa
  (sin tarifa vigente, la factura falla con un mensaje en vez de un error).
- **`expense_amount_between(gasto, desde, hasta)`:** el gemelo SQL de
  `amountOnDay` (`lib/finance-pure.ts`), sumado y redondeado a 2.
- **El motor:** `acct_sync_source` compara lo que debería haber de un origen
  (`acct_*_target`: pedido, motorizado, movimiento de caja, cierre de turno,
  compra, gasto del mes, nómina cerrada, salida, utilidades) con lo ya
  aprobado (`journal_source_postings` de asientos `posted`) y deja la
  diferencia en el borrador que toca (`acct_upsert_auto_entry`, una clave
  por familia, sucursal y día); `acct_rebuild_entry_lines` arma las líneas
  por rol, sucursal, caja y lado, una vez por borrador al final de la
  corrida (`acct_sync_one` devuelve los borradores tocados y los arma al
  momento solo cuando se le llama suelta). Un cambio después de aprobar nace el día
  del cambio; una reclasificación, el día del hecho; lo borrado se revierte
  con lo guardado; `acct_first_open_day` manda al primer mes abierto.
- **La generación:** `acct_generate_core(desde, hasta, cursor, tope)` enumera
  los orígenes del rango (lo cobrado, cambiado, despachado, movido, cerrado,
  comprado, devengado, cerrado de nómina, aprobado de G13 o clasificado en
  esos días), lo pendiente (siempre) y lo borrado que quedó en los libros;
  no mira los eventos de un pedido borrado que nunca estuvo en los libros ni
  un pedido cuyo asiento se aprobó después de su último cambio (eventos y
  facturas). Un origen que falla no tumba la corrida: va a la lista
  `errors[]` (hasta 50) con `source_type`, `source_id`, `code` (el sqlstate) y
  `message`, que es el propio del error si es P0001 o, para lo imprevisto,
  «No se pudo generar el asiento de este origen (código …): avisa al
  desarrollador.»; el texto de Postgres solo va al registro del servidor
  (`raise warning`; F-360, migración `20261029330000`). Con
  un bloqueo por negocio (`pg_advisory_xact_lock`). Por tandas: con `tope`
  procesa hasta esa cantidad de orígenes (en orden) después del `cursor`
  («tipo:id») y devuelve `next` si queda más, porque en producción cada
  consulta del panel se corta a los 8 s (`authenticated`). `acct_generate`
  (manual, `accounting.manage`) procesa 150 por llamada y el panel vuelve a
  llamar con `after` hasta que no quede (la auditoría, al terminar);
  `acct_generate_scheduled` (pg_cron `accounting-daily`, 09:15 UTC = 04:15
  de Quito, desde el día anterior a la última corrida hasta ayer, sin tope;
  guarda `accounting_settings.last_synced_at` y `last_sync_result`) y
  `acct_before_close` (redefinida: antes de cerrar un mes pasa a borradores
  lo que falte; desde F-79, migración `20261023100000`, por tandas de 150
  hasta el final, con un tope de 20; si algo falló o el mes tiene más de
  3 000 orígenes, no cierra y lo dice). `acct_preview` simula hasta un mes y una tanda (`partial` cuando
  había más) dentro de un bloque que se deshace (un `raise` con SQLSTATE
  propio) y devuelve los asientos como quedarían, sin escribir nada; sin
  fecha de inicio usa el primer día del mes.
- **Clasificar:** `acct_classify_source` (gasto fijo, movimiento de caja o
  compra → cuenta, en `journal_source_accounts`) y vuelve a pasar el origen
  al momento; `acct_classification_list` (lo de los últimos 120 días).
- **Reportes:** `acct_statements` (resultados del rango y situación al
  cierre, por sección; `balanced`), `acct_reconciliation` (ventas, caja por
  caja registradora frente al último conteo, IVA frente a facturas, nómina,
  motorizados, Finanzas y lo por clasificar; desde D69, cada fila compara lo
  mismo de los dos lados y dice aparte lo que no entra) y `acct_close_year` (el
  borrador del cierre al 31 de diciembre con enero a noviembre cerrados y
  diciembre abierto). `acct_entry_detail` trae los orígenes de un automático
  (sin datos personales) y `acct_overview` lo que dejó la última corrida y
  lo que espera clasificación.
- Roles nuevos (G16a, sin publicar): `severance_expense`,
  `profit_sharing_expense`, `dignified_wage_expense` y
  `profit_sharing_payable`, con sus cuentas 5.2.08 a 5.2.10 y 2.1.15;
  `acct_seed_chart` agrega lo que falte sin tocar lo del contador.
- Pruebas: `scripts/sql/verificar-contabilidad.sql` §2 a §10 (`docs/36` §8)
  y la matriz §4b.

### Formas de pago por tipo de pedido (1.7, migración `20261015050000`)

> Fila 1.7 del plan de la fase 2 del dueño (`docs/10`, «Fase 2 del
> dueño»). El local tiene datáfono: la tarjeta se cobra en el local, nunca
> en línea. La regla completa y su porqué están en `docs/03`, «Formas de
> pago del público», y la decisión en D42 (`docs/09`).

- `payment_settings` suma `card_on_site boolean not null default true`,
  `cash_on_pickup boolean not null default false` y `cash_on_delivery
  boolean not null default false`, con su comentario.
- **Bitácora por fila** (revisión de 1.7, aud-1): el trigger de G01
  `trg_audit_payment_settings` era por sentencia y anotaba todo cambio como
  `config.payment_updated` («Editó los datos para transferencias»), también
  un interruptor y también guardar lo mismo. Pasa a `for each row` con
  `audit_payment_settings()` (`security definer`, `search_path` fijo, sin
  EXECUTE para public, anon ni authenticated): `config.payment_updated` al
  crear la fila o si cambió algo fuera de los interruptores y de
  `updated_at`; `config.payment_option_switched` por cada interruptor que
  cambió, con `target_type = 'payment_option'`, la clave como `target_id` y
  `{enabled}` (el patrón de `audit_module_switch`); nada si no cambió nada.
  `audit_business_change()` queda solo para `business_profile`.
- `get_payment_options()` (`stable`, `security definer`, anon y
  authenticated): las tres opciones; sin fila, los valores por defecto.
- `update_payment_options(p jsonb)` (`security definer`, solo
  authenticated; por dentro solo `is_admin()`): valida antes de castear
  (solo las tres claves, cada una `'true'`/`'false'` como booleano JSON o
  texto; `{}` → `invalid_input`), exige la fila de la cuenta
  (`not_configured`, «Primero guarda los datos de la cuenta bancaria.»),
  actualiza solo lo que llega y devuelve `{ok:true}` con las tres como
  quedaron. Ante un error inesperado, `raise warning` e `internal_error`.
- `create_order`: el cuerpo de H28 (`20261013200000`) copiado tal cual, con
  la sección 1b-quater para el público (`not v_is_admin`), después de
  validar el carrito y antes de bloquear stock: la tabla de formas por tipo
  (`payment_not_allowed`, con mensaje propio para la reserva y para
  `pendiente`) y el comprobante obligatorio en la transferencia
  (`receipt_required`). Mismos grants (anon y authenticated) y comentario
  con «Desde 1.7…». El comprobante obligatorio es una URL con la forma del
  bucket (`is_receipt_url`): la base no comprobaba que el archivo existiera
  (desde F-85, migración `20261028010000`, sí: la regla de
  `attach_order_receipt`), y el pago queda «pendiente» hasta que el personal
  lo verifica (`docs/03`).
- **Pruebas:** `verify:schema` §5d (también el tope de 1 a 50 personas y la
  bitácora por interruptor) y §8l (el encargado de caja registra un
  domicilio en efectivo y una reserva pendiente), la matriz §4b,
  `scripts/funciones-publicas.json` y `formas-de-pago.test.ts`; la migración
  se probó en una transacción deshecha contra el Supabase local con 48 casos
  (cada tipo × forma, sin fila, los interruptores, el dueño y el cajero,
  privilegios), antes de la bitácora por fila.
- La migración se llamaba `20261015010000`; se renombró para aplicarse
  después de `20261015040000` (tope de la IA), que se publica antes.

### La versión vigente y la transferencia con cuenta (D81 y D82, migración `20261029345000`)

> Bloque E6b-Web de la revisión E5 (29-oct): F-339 y F-349 (`docs/41`); las
> decisiones, en `docs/09`.

- **D81:** `create_order` v29 y `guard_profile` v4 son la v28 de D74 (`20261029300000`; D84)
  y la v3 (`20261010090000`) con `<>` en lugar de `<`: el público acepta
  solo `consent_version = app_settings.privacy_version`. Antes, una versión
  futura (`2999-12-31`) quedaba en `orders.consent_version` o en el perfil.
  El código sigue `consent_outdated`; el mensaje dice «cambió» o «no es la
  vigente». `create_reservation` pasa por `create_order`. El alta del perfil
  (`handle_new_user`) no pasa por `guard_profile` y sigue sin compararla.
- **D82:** `get_payment_options` v5 = v4 + `transfer` (`ps.id is not null`).
  `create_order` v29, dentro de la sección 1b-quater del público, rechaza la
  transferencia sin cuenta (`payment_not_allowed`: «Por ahora no recibimos
  transferencias por la web…», o el del anticipo si es una reserva) antes de
  escribir nada. `create_reservation` v4 hace lo mismo para el anticipo,
  justo después de exigir la transferencia (las cuentas de la reserva las
  crea `create_order` con `ojo.reservation_account`, que no mira las formas
  de pago). El dueño y el personal registran cualquier forma.
- Firmas, permisos y lo demás, iguales; los comentarios suman D81 y D82, y
  `guard_profile` recibe el suyo y un `revoke` explícito (su ACL no cambia).
- La base nueva de las pruebas trae una cuenta de prueba (`0000000001`) que
  ponen la CI y `ci:local`, no `supabase/seed.sql` (D82; `docs/08`).
- **Pruebas:** `verificar-pedido-guiado.sql` §8 y §9 (sin la migración
  fallan), `verify:schema` (la versión `2999-12-31` en `create_order` y en el
  PATCH del perfil: como postgres `guard_profile` no corre, por
  `session_user`) y `web-terminos-y-transferencia-sql.test.ts` (cada función
  es la anterior con su cambio, y nada más). Ensayo con rollback sobre la
  base del dueño: §1, §4-§9 en verde (§2 y §3 fallan igual sin la migración,
  por su stock: F-333), las suites que crean transferencias iguales con la
  cuenta de prueba, y el perfil con un cliente de verdad.

### La mesa sin cobrar pasa al turno siguiente (D93; F-259; migración `20261030100000`)

Con Caja encendida, una mesa (o cualquier pedido del panel) que la cajera dejó sin cobrar al
cambio de turno no la dejaba contar: `submit_cash_count` v2 respondía «Tienes pedidos sin cobrar
ni cancelar: ciérralos antes de contar la caja.», y cancelarla no existe para una orden de «Nueva
orden», que nace en la cocina (F-246, F-253). El dueño eligió lo recomendado (respuesta 4 del
30-oct): la mesa pasa al turno siguiente y la cobra quien la cobre. El turno de quien cobra ya lo
pone la base: `orders_cash_session` (`trg_orders_turno_de_caja`) asigna el cobro en efectivo a la
sesión abierta de quien cobra en esa sucursal y `cash_expected` suma por esa sesión.

- **`cash_open_tab_ids(p_session uuid)`** (interna nueva: sin EXECUTE para `public`, `anon` ni
  `authenticated`; `SECURITY DEFINER`, `search_path = public`): los pedidos que la persona
  registró en su turno (en su sucursal, desde que lo abrió) y siguen sin cobrar ni cancelar, sin
  las cuentas de una reserva ni las reservas para otro momento (F-138), en el orden en que se
  crearon. Es la regla de `cash_open_tabs` v2 con los ids.
- **`cash_open_tabs` v3:** su cuenta (`cardinality`). Ya no bloquea nada: es el aviso de Mi turno
  (`my_cash_context.session.open_tabs`, igual que antes).
- **`submit_cash_count` v3:** la v2 (`20261013010000`) sin el bloqueo por pedidos sin cobrar, y
  nada más. El movimiento esperando autorización sigue sin dejar contar.
- **`cash_close` v4:** la v3 (`20261027230000`) que lee la lista con el turno ya bloqueado y suma
  `open_tabs` a su respuesta y `open_tabs` y `open_tab_ids` a la bitácora
  (`cash.session_closed` o `cash.session_forced`, área Caja). La lista lleva hasta 20 ids:
  `audit_log.detail` no pasa de 2000 bytes (`audit_log_detail_check`) y 47 ids ya no cabrían; la
  cuenta va entera. `submit_cash_count` devuelve `open_tabs` (solo resta `difference` y
  `needs_review`) y el cierre forzado (`close_cash_session`) también.
- El panel: Mi turno muestra siempre cómo contar y, si hay pedidos sin cobrar, «Pedidos sin
  cobrar: N. No impiden cerrar: pasan al turno siguiente…»; el aviso del cierre propio y el del
  forzado dicen cuántos pasaron (`closed_blind_tabs`, `force_closed_tabs`), y Gerencia →
  Bitácora lo muestra en la fila del cierre («pedidos sin cobrar que pasaron al turno siguiente:
  N», `auditDetailParts`).
- Sin columnas nuevas: la lista de turnos (`cash_sessions_overview`) no dice cuántos pasaron; está
  en la bitácora del cierre. Permisos y firmas, iguales; `funciones-publicas.json` y la matriz §4b
  suman la interna. `lib/database.types.ts` no cambia (ninguna firma de la API cambió).
- **Pruebas:** `verificar-mesa-al-turno-siguiente.sql` (§1 la cajera A cierra con la mesa abierta
  y la cajera B la cobra en su turno; §2, guardia, la cobra quien la cobre; §3 el cierre forzado;
  §4, guardia, el movimiento por autorizar sigue frenando; §5 qué pedidos pasan; §6 permisos):
  sin la migración fallan §1, §3, §5 y §6, y fallan donde deben once mutantes de la regla y del
  cierre. `tests/unit/mesa-al-turno-siguiente-sql.test.ts`: cada función es la anterior con su
  cambio, y nada más, y los textos. `verificar-auditoria-dinero.sql` §5 sigue igual (cuenta la
  mesa y no la reserva).
- **Revertir:** una migración nueva con `submit_cash_count` v2, `cash_close` v3 y `cash_open_tabs`
  v2; no cambia datos.

### Un domicilio que ya salió no vuelve a la cocina (D94; F-268; migración `20261030105000`)

Tras «Volver a la cocina», despachar otra vez un domicilio pisaba el primer viaje: `dispatch_order`
v2 hacía `insert … on conflict (order_id) do update` y reemplazaba el motorizado, el costo, la
entrega y el pago (también en los libros, `acct_driver_cost_target`), sin bitácora; y
`order_delivery` tiene una fila por pedido. El dueño respondió (pregunta 6, 30-oct) que un
domicilio despachado no vuelve a la cocina: se entrega lo que se pidió.

- **`reopen_order` v3:** la v2 (`20261027080000`) que, después de la comprobación de estado,
  responde `invalid_state` («Este domicilio ya salió con el motorizado: no vuelve a la cocina. Lo
  que falte o salió mal va en una orden nueva.») a un domicilio en `motorizado` o `entregado`,
  también al dueño. Va por el tipo y el estado, no por `order_delivery`: con Envíos apagado «En
  camino» lo da el botón de cocina y no hay despacho registrado. Un domicilio en `retirada` (un
  estado que la cocina no le da) no salió y sigue la regla de siempre.
- **`dispatch_order` v3:** la v2 que, con el pedido ya bloqueado y antes de mirar el estado,
  responde `invalid_state` si el pedido tiene un viaje (`order_delivery.dispatched_at`): «Este
  domicilio ya salió con «alias»: el viaje registrado (motorizado, costo, entrega y pago) no se
  cambia.». El `on conflict` solo completa la fila sin viaje (la del pin, H15a: `where
  d.dispatched_at is null`) y, si no escribió nada, lanza una excepción (cinturón: nunca pisa un
  viaje). Deja `orders.dispatched` (área Órdenes) con `driver_id` y `driver_cost`, **sin el
  alias**: la bitácora se guarda 5 años y no se corrige, y un motorizado desactivado se borra a
  los 30 días (`delivery-drivers-daily`, DR20).
- **`mark_driver_paid` v4:** la v3 de D76 que, después de escribir el pago, deja
  `orders.driver_paid` u `orders.driver_unpaid` (`{paid}`); sin despacho sigue siendo
  `not_found`, sin bitácora. Conserva el orden de D76 (el negocio, el toque de la orden y la
  entrega).
- La tarjeta no ofrece «Volver a la cocina» en un domicilio que ya salió
  (`canReopenToKitchen`, `lib/reopen-pure.ts`; la base lo vuelve a exigir), y las tres acciones
  nuevas tienen su texto en la bitácora (`lib/audit-actions-pure.ts`).
- Firmas y permisos, iguales (`revoke … from public, anon` y `grant … to authenticated`; las tres
  siguen llamando a `order_in_my_tenant`); `lib/database.types.ts` no cambia.
- **Lo que queda abierto:** «Corregir un plato» (`correct_order_item`) todavía pasa a
  `preparando` un domicilio en camino o entregado; con Envíos encendido esa orden ya no tiene
  botón de cocina ni de envío (pasaba lo mismo antes de D94 con «Volver a la cocina»). Queda como
  hallazgo para su propio frente.
- **Pruebas:** `verificar-domicilio-no-vuelve.sql` (§1 el despacho deja su bitácora y en camino no
  vuelve; §2 entregado, tampoco; §3 el pago al motorizado; §4 vuelto a «Preparando» por otro
  camino, el viaje no se pisa; §5 con Envíos apagado; §6 a §8, guardias): sin la migración fallan
  §1 a §5 y fallan donde deben diez mutantes. `verificar-decisiones-del-flujo.sql` §1 (desde D94
  los casos de «Volver a la cocina» van con una mesa, un para llevar y una reserva, y §1f prueba
  el domicilio) y `tests/unit/domicilio-no-vuelve.test.ts` (cada función es la anterior con su
  cambio, y nada más; la regla de la tarjeta). `avisos-en-vivo-y-lectura-del-cliente.test.ts` fija
  el lugar de la v3 de `mark_driver_paid` en la cadena (D83, D84).
- **Revertir:** una migración nueva con `reopen_order` v2 y `dispatch_order` v2
  (`20261027080000`) y `mark_driver_paid` v3 (`20261029305000`); no cambia datos.

### Automatizaciones y reautenticación fuerte (2.5, migración `20261015100000`)

> Fila 2.5 del plan de la fase 2 del dueño (`docs/10`, «Fase 2 del
> dueño»): Configuración → Automatizaciones muestra todas las tareas
> automáticas (qué hacen, cuándo corren en hora de Quito, cómo les fue la
> última vez) y solo el dueño las pausa o les cambia la hora. Cambiar una
> automatización, algo que mueve el IVA o un valor legal pide su
> contraseña, el código de su app autenticadora (la más vieja de la cuenta,
> con más de 24 horas) de hace menos de 5 minutos y un motivo, y queda en la
> bitácora. **Lo exige la base**, no la pantalla (`docs/30` §8.1). Corregida
> el mismo día tras una revisión adversaria (12 hallazgos, `docs/10`).

- **`automation_catalog()`** (`immutable`, interna, sin EXECUTE para nadie
  de la API): una fila por tarea de pg_cron con `jobname`, título y
  descripción en español (iguales a `admin.config.automations.jobs.*` de
  `messages/es.json`, lo exige `tests/unit/automatizaciones.test.ts`),
  `category` (`legal`, `negocio` o `marketing`), `pausable`, la forma de
  horario (`schedule_kind`: `daily`, `weekly`, `monthly` o `fixed`) y el
  orden. Las 21 tareas de hoy (con `contact-retention-daily`, D64):

  | Tarea | Tipo | Se pausa | Horario (UTC → Quito) |
  | --- | --- | --- | --- |
  | `sri-dispatch` | legal | no | `*/1 * * * *` desde 3.1 (antes `*/5`; fijo y de respaldo: cada cobro ya envía su factura en el acto) |
  | `payphone-reverse` | legal | no | `*/5 * * * *` desde F-140 (fijo: devuelve el dinero del cliente) |
  | `retention-monthly` | legal | no | día 1, 08:00 → 03:00 |
  | `contact-retention-daily` | legal | no | 08:15 → 03:15, desde D64 (F-274): el contacto vencido de los pedidos, cerrados o no, y el aviso de los cobrados sin cerrar |
  | `delivery-coords-daily` | legal | no | 08:30 → 03:30 |
  | `loyalty-unlink-daily` | legal | no | 08:45 → 03:45 |
  | `delivery-drivers-daily` | legal | no | 08:50 → 03:50 |
  | `receipt-cleanup-daily` | legal | no | 09:10 → 04:10 |
  | `audit-log-monthly` | legal | no | día 1, 08:20 → 03:20 |
  | `legal-watch-purge-monthly` | legal | no | día 1, 08:50 → 03:50 |
  | `unpaid-expiry` | negocio | sí | `*/15 * * * *` desde 4.2 (fijo: se pausa, no cambia de hora) |
  | `refund-expiry` | negocio | sí | `*/15 * * * *` desde B9.1 (fijo, como `unpaid-expiry`) |
  | `reservations-closeout-daily` | negocio | sí | 10:00 → 05:00, desde B11.5 |
  | `translation-dispatch` | negocio | sí | `*/5 * * * *` desde B7.1 (fijo) |
  | `cron-history-weekly` | negocio | sí | domingo 09:40 → domingo 04:40, desde B9.1 |
  | `accounting-daily` | negocio | sí | 09:15 → 04:15 |
  | `compliance-daily` | negocio | sí | 13:00 → 08:00 |
  | `legal-watch-checks-daily` | negocio | sí | 11:30 → 06:30 |
  | `zone-stats-daily` | marketing | sí | 09:00 → 04:00 |
  | `sources-weekly` | marketing | sí | lunes 10:30 → lunes 05:30 |
  | `ai-weekly` | marketing | sí | lunes 11:00 → lunes 06:00 |

  Toda tarea nueva de pg_cron entra al catálogo en su misma migración: la
  prueba unitaria compara el catálogo con los `cron.schedule` de las
  migraciones y `scripts/sql/verificar-automatizaciones.sql` §3 con
  `cron.job`.
- **`automation_schedule_ok(tipo, horario)`** (`immutable`, interna): la
  forma estricta de un cron en UTC por tipo, con números sin ceros a la
  izquierda y sin listas, rangos, pasos ni nombres (`daily` = `M H * * *`,
  `weekly` = `M H * * D`, `monthly` = `M H D * *` con D de 1 a 28). Un
  mensual tampoco puede caer el día 1 entre 00:00 y 04:59 UTC (en Quito
  sería el último día del mes anterior). Las expresiones son las de
  `CRON_PATTERNS` en `lib/automations-pure.ts` y la prueba unitaria compara
  el texto.
- **`recent_strong_auth(p_max_age_seconds int default 300)`** (`stable`,
  **`security definer`** con `search_path` vacío, interna: ni anon ni
  authenticated la ejecutan; solo la llaman las RPC que la exigen).
  Verdadera solo si se cumplen las dos mitades:
  - **el JWT:** `aal = 'aal2'` y el arreglo `amr` trae un
    `{method: 'password'}` y un `{method: 'totp'}` con `timestamp` (segundos
    desde 1970) de hace menos de N segundos. Valida la forma antes de
    castear (sin claims, claims que no son JSON, `amr` que falta o no es
    arreglo, entradas sin `method` de texto o sin `timestamp` numérico, `sub`
    o `session_id` que no son uuid no cuentan); acepta hasta 60 s en el
    futuro por los relojes y nunca una ventana mayor a una hora. Refrescar
    el token no cambia esos tiempos: una sesión vieja no se vuelve fuerte
    sola;
  - **la app del dueño (revisión adversaria, SA-1):** la sesión del JWT
    (`session_id`) existe en `auth.sessions`, es del mismo `sub`, está en
    `aal2` y no venció (`not_after`); su `factor_id` (el factor que la subió
    a `aal2`) es un TOTP `verified` de esa persona, **el más viejo** de sus
    factores verificados (por fecha y, si empatan, por id) y registrado hace
    **más de 24 horas** (`c_factor_min_age_hours`, la misma cifra que
    `FACTOR_MIN_AGE_HOURS` de `lib/strong-auth-pure.ts`, comparada en
    `automatizaciones.test.ts`). Así, una segunda app que registre un intruso
    con una sesión robada no sirve; y una sesión cerrada (sin fila) tampoco,
    aunque su JWT no haya vencido. Lo que queda: la edad se cuenta desde el
    registro, así que una segunda app puede envejecer 24 horas con la del
    dueño puesta y servir en cuanto se quite la del dueño; el panel lo hace
    visible (aviso en todas las pantallas con más de una app,
    `ExtraFactorsBanner`; lista y botón para quitarla en Seguridad,
    `MfaExtraFactors`; aviso en el cuadro) (`docs/30` §8.1).
  - **lo que necesita de la base:** por ser `SECURITY DEFINER`, lee
    `auth.sessions` y `auth.mfa_factors` con los permisos de su dueño,
    `postgres` (quien aplica la migración, por el SQL Editor o
    `supabase db push`). Esas dos tablas son de `supabase_auth_admin` y
    tienen RLS encendida sin policies para `postgres`, así que `postgres`
    necesita SELECT **y** `BYPASSRLS` (en el Supabase local tiene las dos).
    Sin `BYPASSRLS` la función no ve ninguna fila y responde siempre falso,
    sin error: ninguna reautenticación pasaría. La comprobación de solo
    lectura para producción está en `docs/10`, fila 2.5, «Antes de publicar».

  Cómo lo cumple el panel (`lib/services/strong-auth.ts`): en un cliente de
  Supabase **aparte y en memoria** (`lib/supabase/isolated-client.ts`: sin
  cookies, sin refresco, sin canal entre pestañas), `signInWithPassword` con
  el correo de la sesión (sesión nueva, `amr` con `password` de ahora, aal1)
  y luego `mfa.challenge` + `mfa.verify` con la app más vieja de la cuenta
  (`amr` con `totp`, aal2 y ese `factor_id`); llama a la RPC con ese cliente
  y al final cierra su sesión (`signOut` local) y lo desarma. La sesión del
  navegador no se toca, salga bien o mal.
- **`reauth_required()`** (`immutable`, interna): la respuesta única
  `{ok:false, error:'reauth_required', message}` de toda RPC que exige la
  reautenticación; el mensaje dice también que una app registrada hace
  menos de 24 horas todavía no sirve.
- **`list_automations()`** (`stable`, `security definer`, authenticated;
  por dentro solo `is_admin()`): `{ok:true, data:[…]}` con cada tarea del
  catálogo, su `schedule` (UTC) y `active` de `cron.job` (las del propio
  usuario `postgres` y de esta base), `exists` y la última corrida de
  `cron.job_run_details` (`status`, `start_time`, `end_time` y `message`
  recortado a 300 caracteres; un solo recorrido con `distinct on`). Una
  tarea de pg_cron fuera del catálogo sale al final como `other`, sin
  botones. Sin pg_cron: `not_configured`.
- **`set_automation(p jsonb)`** (`security definer`, authenticated; por
  dentro solo `is_admin()`): `{jobname, action: 'pause' | 'resume' |
  'schedule', schedule?, reason}`. En orden: `forbidden`;
  `reauth_required` (`reauth_required()`) si `recent_strong_auth()` no se
  cumple;
  `invalid_input` por el pedido, el motivo (de 3 a 300 caracteres) o un
  horario que no tiene la forma de su tipo; `not_found`; `invalid_state`
  si se pausa una legal, se cambia la hora de `sri-dispatch`, se pausa lo
  pausado, se reanuda lo activo o se «cambia» a la misma hora. Toma un
  candado de la transacción por tarea (`pg_advisory_xact_lock`: `postgres`
  no tiene UPDATE sobre `cron.job`, así que no admite `for update`), cambia
  con `cron.alter_job` y registra `automation.updated` (`cron_job`, el
  `jobname`, `{action, before:{schedule, active}, after:{…}, reason}`) en
  el mismo bloque: si algo falla, `internal_error` y no queda ni el cambio
  ni la fila.
- **Valores legales con reautenticación** (las funciones vigentes,
  copiadas y con la exigencia nueva después de comprobar quién llama):
  - `save_tax_rate_period(p)` (H25): `reauth_required` y el motivo
    (`p.reason`, de 3 a 300) en la bitácora `sri.tax_period_saved`;
    además `tourism_only` se valida antes de castear (antes, un valor que
    no era booleano daba un error de Postgres en vez de `invalid_input`);
  - `delete_tax_rate_period(p_id uuid, p_reason text default null)` (H26):
    la firma suma el motivo (se retira la de un argumento) y la bitácora
    `sri.tax_period_deleted` guarda la tarifa, sus fechas y el motivo;
  - `platform_param_decide(p)` (G07/G08): `reauth_required` para aprobar y
    para rechazar. El motivo ya se pedía: rechazar exige la nota y aprobar
    acepta un borrador con base legal obligatoria y su evidencia; la
    bitácora (`legal.param_approved` y `legal.param_rejected`) guarda
    `reason` (la nota o, sin nota, la base legal del borrador).
  Ningún flujo automático cambia un valor legal (el vigilante solo guarda
  detecciones y nunca aprueba, `docs/08`; las funciones ya exigían una
  persona), así que no hay puerta para `service_role`.
- **Lo demás que cambia el IVA de la factura (revisión adversaria, SA-2).**
  `order_tax_lines` → `sri_tax_rate` decide la tarifa con la categoría del
  plato, el régimen de la entidad legal y el catastro turístico, además de
  `tax_rate_periods`. Cambiar cualquiera de los tres pide la misma
  reautenticación y un motivo, **solo cuando el valor cambia** (guardar lo
  demás sigue igual), antes de escribir nada. Sin motivo responden
  `reauth_required` aunque la sesión ya sea fuerte (los 5 minutos después de
  entrar al panel con el código): el panel guarda primero como siempre y, con
  esa respuesta, abre el cuadro que pide el motivo, la contraseña y el código;
  un motivo de menos de 3 caracteres (o más de 300) es `invalid_input`:
  - `save_menu_item_tax(p)` (H25): lee el plato (`not_found` sin escribir);
    si `tax_category` cambia, `reauth_required` y el motivo; registra
    `sri.dish_tax_saved` con el código de antes y el de ahora y, si cambió
    la categoría, `from`, `to` y `reason` (antes no dejaba rastro);
  - trigger **`menu_items_tax_guard`** (`guard_menu_item_tax`, BEFORE INSERT
    o UPDATE OF `tax_category`): la policy `menu_items_admin_all` deja al
    dueño escribir la carta por REST, así que por la API un plato nuevo nace
    en `general` y la categoría no cambia sin la bandera de transacción
    `ojo.menu_item_tax`, que solo pone `save_menu_item_tax` (el patrón de
    `ojo.bypass_profile_guard`). Responde 42501. Una sesión directa sin
    claims de la API (migraciones, semilla, SQL Editor, restaurar un
    respaldo, pg_cron) no pasa por el trigger, como en `guard_profile`;
  - `save_legal_entity(p)` (G14a): si cambia el régimen de una entidad que
    ya existe, `reauth_required` y el motivo **después** de
    `needs_confirmation` (el panel confirma primero lo de las declaraciones
    y pide la contraseña y el código una sola vez); el motivo entra en
    `branch.legal_entity_saved`, que ya guardaba el régimen de antes y el de
    ahora. «Lleva contabilidad» y una entidad nueva siguen igual;
  - `save_sri_issuer(p)` (H25): `tourism_registry` se valida antes de
    castear; si cambian el catastro o `luaf_until`, `reauth_required` y el
    motivo, y `sri.issuer_saved` guarda el antes, el después y el motivo
    (antes iba vacía).
  No cubiertos (decisión del dueño, `docs/10`): mover una sucursal a otra
  entidad legal (`save_branch`; una entidad nueva nace con su régimen sin
  reautenticación, y facturar con ella pide sus datos de emisor y una firma
  de ese RUC), el tope de consumidor final y el recargo de servicio
  (`save_sri_issuer`) y los plazos de conservación (`set_app_setting`).
- **Facturación no se apaga con comprobantes en cola (SA-3).**
  `jobs_dispatch('sri-invoices')` y `sri_due_invoices` no envían nada con
  `module_facturacion` apagado, así que `set_module_switch` responde
  `invalid_state` al apagarlo mientras haya comprobantes de producción
  (ambiente 2) `pendiente`, `firmada` o `recibida`. Los de pruebas no
  frenan.
- **Riesgo conocido:** una migración futura que vuelva a programar una
  tarea con `cron.unschedule` + `cron.schedule` (el patrón de hoy) pisa la
  hora o la pausa que eligió el dueño. Quien la escriba debe conservar
  `schedule` y `active` de `cron.job` o avisarlo.
- **Pruebas:** `scripts/sql/verificar-automatizaciones.sql`, con las
  sesiones y las apps sembradas en `auth.sessions` y `auth.mfa_factors` (§1
  la reautenticación: cada forma del JWT y del factor, de la app recién
  registrada a una segunda más nueva; §2 cada forma de horario; §3 el
  catálogo frente a `cron.job`, sin cifra fija; §4 la lista; §5 los cambios
  con su bitácora, y el código de una app recién registrada; §6 la tarifa de
  IVA; §7 la consola; §8 la categoría del plato con el trigger, el régimen y
  el catastro; §9 Facturación con comprobantes en cola; todo deshecho y
  probado con 20 mutantes de la migración); `verify:schema` §8u (sin
  reautenticación, vieja, solo con contraseña o firmada en `aal2` sin la app
  del dueño → `reauth_required` y la tarea no cambia), §8o (lo mismo para la
  tarifa, el catastro y el plato, el PATCH directo a la categoría → 403; el
  decreto y el catastro de la prueba de la factura se siembran con
  `service_role`) y §8q (la consola no aprueba sin la app del dueño); la
  matriz §4b y `scripts/funciones-publicas.json`; unitarias
  `automatizaciones.test.ts` (catálogo y reglas leídos de la última
  definición), `reautenticacion.test.ts` (el cliente aislado con clientes
  falsos) y `bitacora.test.ts`; e2e `automatizaciones.spec.ts` (con una app
  real recién registrada). Las pruebas SQL de RRHH y del vigilante simulan
  la sesión con la reautenticación de ese momento y la app sembrada
  (`pg_temp.as_user`).

### Fuentes oficiales (H24, migración `20261013230000`)

> IA-E (`docs/16` §5, `docs/21` H24). Sin scraping: YouTube por su API de
> datos v3 e Instagram por Business Discovery de Meta, con las claves que el
> dueño carga en Integraciones (Vault, regla S14). Solo métricas y texto
> público de marcas; nunca el texto de los comentarios ajenos. TikTok sigue
> con la captura asistida (su API de investigación exige aprobación).

- `integration_secrets.provider` admite `youtube` (clave de API, `AIza…`,
  39 caracteres) y `meta` (token de larga duración de 30 a 600 caracteres
  más `ig_user_id`, el ID numérico de la cuenta de Instagram de negocio
  propia, en `config`); `integration_input_error` y
  `store_integration_secret` se redefinen con ellos.
- `source_runs`: cada corrida del recolector por red (`platform`,
  `status` ok | fallido | sin_clave, cuentas, traídas, nuevas, actualizadas,
  nota ≤ 300, `triggered_by` cron | manual). RLS: lee el dueño; escribe
  solo `collector_record_run`.
- `collector_targets(p_platform)` (solo `service_role`): las cuentas
  activas de la red y la ventana: los últimos 8 días del calendario de
  Ecuador, hasta 25 publicaciones por cuenta.
- `collector_upsert_posts(p)` (solo `service_role`): guarda en
  `competitor_posts` lo traído (hasta 500 por llamada); la misma URL se
  **actualiza** (métricas nuevas; el texto solo si viene), lo inválido o de
  otra red se salta y se cuenta; las cuentas que recibieron publicaciones
  quedan `source = 'api'`. Las etiquetas (`topic`, `hook_type`, `tone`)
  quedan vacías: las sugiere la captura asistida (DR24).
- `collector_record_run(p)` (solo `service_role`): anota la corrida.
- `jobs_dispatch` conoce `'sources-collect'` y no la despierta sin alguna
  clave de `youtube` o `meta`; job `sources-weekly` `30 10 * * 1` (05:30 de
  Quito, media hora antes del lote de la IA).
- La Edge Function `sources-collect`: token de Vault o JWT del dueño;
  `run` (`process_queue` = `run`) con `platform` opcional. Sin clave: en la
  pila local corre el recolector simulado (dos publicaciones deterministas
  por cuenta, texto «(simulado)»); en producción la corrida queda
  `sin_clave`.
- **Pruebas:** `scripts/sql/verificar-fuentes.sql` (CI; §1 el job, §2 la
  validación de las claves, §3 `service_role` lee cuentas y ventana, el
  upsert por URL, lo inválido se salta, la cuenta queda `api`, la corrida se
  anota; §4 el despertador sin claves, donde hay pg_net), `verify:schema`
  §8y y la matriz §4b, unitarias (`fuentes-oficiales`: respuestas grabadas
  de YouTube e Instagram, duraciones, ventana, recorte, simulado) y la e2e
  `fuentes.spec`.

### IA semanal automática (H23b, migración `20261013220000`)

> IA-D (`docs/16` §8, `docs/21` H23). El lote de H22 corre en la Edge
> Function `ai-weekly` con `service_role` (regla S14: la clave de la IA vive
> en Vault, cargada por el dueño en Integraciones); pg_cron la despierta los
> lunes a las 11:00 UTC (06:00 de Quito) por `jobs_dispatch`, y el dueño
> puede adelantarla desde Marketing → Contenido.

- `ai_actor_allowed()`: el dueño (`is_admin()`) o `service_role`
  (`auth.role()`). Con esa guarda se redefinen `ai_log_run`, `ai_save_week`
  y `ai_save_script` (mismo cuerpo; `grant execute` también a
  `service_role`).
- `ai_insert_proposal(p_brief, p, p_variant_of)` (interna): el alta de una
  propuesta con su validación; la usan `ai_save_week` y `ai_add_proposal`
  (desde B8.2 lleva además `p_origin` y `p_rejected_reason`).
- `marketing_proposals.variant_of`: de qué propuesta salió una variante
  pedida a mano. `ai_add_proposal(p)`: la variante entra como propuesta nueva
  de la misma semana; corta en el cupo (`ai_quotas()`: 5 guiones y 3
  variantes por semana) y rechaza una original de otra semana.
- `ai_week_input(p_week_start)` (solo `service_role`): todo lo que el lote
  lee de una semana en una llamada: el tablero con `caption_public`
  (`competitor_board_rows`), las ventas por plato (`mkt_orders`), la
  cobertura (`inventory_coverage_rows`), el perfil, el tope y el gasto, la
  semana existente, los cupos usados, el correo de avisos y el nombre del
  negocio. `ai_proposal_context(p_proposal_id)` (solo `service_role`): una
  propuesta y su semana, para el guion o la variante.
- `ai_notify_email` (`app_settings`, validado: un correo o vacío): a quién
  avisar cuando la semana queda lista. El correo sale por Integraciones →
  Correo (`sendTextMail`), sin datos personales.
- `jobs_dispatch` conoce `'ai-weekly'` y no despierta la función si la
  semana en curso ya está `listo` (idempotencia también en el despertador);
  job `ai-weekly` `0 11 * * 1`.
- La Edge Function: token de Vault (`x-dispatch-token`, `jobs_token_ok`) o
  el JWT del dueño (`is_admin`); acciones `run` (`process_queue` = `run`;
  `force` rehace una semana lista), `script` y `variant`. Sin clave de IA: en
  la pila local corre el proveedor simulado; en producción la semana queda
  `fallido` con el motivo y `ai_runs` registra `sin_clave`.
- **Pruebas:** `scripts/sql/verificar-ia-semanal.sql` (CI; §1 el job y el
  despertador —la parte de pg_net solo donde está instalado—, §2 el correo
  validado, §3 `service_role` lee y guarda, cupo de variantes, rehacer
  conserva lo decidido, anon no), `verify:schema` §8w y la matriz §4b,
  unitarias (`ia-semanal`, `ai-espejo`) y la e2e `contenido-semana.spec`.

### El tope de la IA en la base (arreglo del 2026-10-15, migración `20261015040000`)

> Fase 2 · arreglo de la IA (`docs/16` §8 y §11). Antes cada invocación de
> `ai-weekly` leía lo gastado una vez y seguía en memoria: el cron del lunes y
> un botón, o dos guiones seguidos, podían pasar juntos el tope; y lo gastado
> se contaba por la semana a la que se anotó cada corrida, así que un guion de
> una propuesta vieja salía del saldo de esa semana vieja.

- `ai_runs.status` admite **`reserva`** y `ai_runs.duration_ms` (entero ≥ 0
  o null) guarda cuánto tardó cada llamada; índice `(tenant_id, created_at)`.
  `ai_runs.followup_usd` (numeric(10,4), 0 por defecto; segunda ronda de la
  revisión): el peor caso del crítico que sigue a una variante o a una
  reescritura, apartado con su reserva; solo puede ser mayor que 0 en una
  fila `reserva` (`ai_runs_followup_check`).
- `ai_weekly_cap_max()` (interna, inmutable): **1,50 USD**, el máximo que fijó
  el dueño. `ai_weekly_cap()` (interna): `ai_weekly_budget_usd` recortado de 0
  a ese máximo (sin valor, 1 USD). `validate_app_setting` acepta el tope solo
  de 0 a 1,50.
- `ai_spent_this_week()` (interna): lo gastado en la **semana real de Quito**
  (`created_at` desde el lunes 00:00 de Quito), corridas y reservas abiertas,
  sin importar a qué `week_start` se anotaron. `week_start` queda para el
  informe por semana del panel. La parte del crítico de una reserva abierta
  cuenta solo sus primeros 10 minutos (más que un worker de 150 s o una
  llamada de `npm run ai:week` de 240 s): la de una reserva huérfana no deja
  apartado toda la semana un crítico que nunca corrió.
- `ai_usd_ceil(p_value jsonb)` (interna, inmutable; revisión del mismo día):
  un monto en USD como número JSON con **cualquier cantidad de decimales**,
  redondeado hacia arriba a 4 (como `ai_runs.cost_usd`); null si no es un
  número de 0 a 100. Mira el tipo antes de convertir y el rango antes de
  multiplicar. Antes los montos pasaban por `try_numeric`, que corta en 6
  decimales: un costo con lectura de caché (0,20 por millón) o el peor caso
  del respaldo (escritura a 6,25) tienen 7 u 8 y daban `invalid_input`.
- `ai_reserve(p)` (dueño o `service_role`): antes de cada llamada a la IA,
  con `pg_advisory_xact_lock` por negocio, suma lo gastado y, solo si el peor
  caso cabe en el tope, inserta una fila `reserva` con ese costo
  (`ai_usd_ceil`); si no cabe, `{ok:false, error:'tope'}` sin escribir. Las
  reservas se miran y se anotan de a una. La variante y la reescritura
  reservan junto con el peor caso de su crítico, que va aparte en
  `followup_usd` (opcional en `p`; número JSON, hacia arriba a 4): el tope se
  mira con las dos partes.
- `ai_log_run(p)` acepta `reservation_id` (cierra esa reserva con el paso, el
  modelo, los tokens, el costo real y el estado; una reserva se cierra una
  sola vez: después responde `not_found`) y `duration_ms`; no abre reservas
  (el estado `reserva` solo lo pone `ai_reserve`). El costo se anota hacia
  arriba (`ai_usd_ceil`) y `week_spent` es ahora lo de la semana real. Al
  cerrar, pone `followup_usd` en 0 (el crítico reserva lo suyo al llamar). Si
  la función muere a mitad de una llamada, la parte de la llamada queda a su
  peor caso (no se sabe cuánto cobró el proveedor) y la del crítico deja de
  contar a los 10 minutos.
- `ai_save_week(p)` ya no pisa una semana `listo` con una corrida `fallido`:
  responde `{ok:false, error:'invalid_state'}` y la semana queda con su
  resumen y sus propuestas sin decidir (rehacerla y fallar por el tope, el
  tiempo o la IA la dejaba vacía). La condición va en el `on conflict … do
  update … where` del upsert, así dos guardados a la vez no la saltan; de
  `fallido` a `listo` sí se pasa.
- `ai_week_input` devuelve `cap` = `ai_weekly_cap()` y `spent` =
  `ai_spent_this_week()`. `ai_budget_status()` (dueño o `service_role`): el
  tope y lo gastado, para `npm run ai:week` y para la línea «Gasto de la IA
  esta semana» de Marketing → Contenido.
- **Pruebas:** `verificar-ia-semanal.sql` §3 (una corrida fallida no pisa
  la semana lista) y §4 (tope de 0 a 1,50 y recorte de un valor viejo; la
  reserva toma el candado; la segunda reserva choca con el tope; lo gastado
  es el de la semana real, desde el lunes 00:00 de Quito; el cierre con el
  costo real y la duración, una sola vez; montos de 7 y 8 decimales hacia
  arriba a 4; la parte del crítico cuenta para el tope, se suelta al cerrar y
  en una reserva huérfana deja de contar a los 10 minutos; anon no reserva); `scripts/verificar-candado-ia.mjs` (CI: dos
  sesiones a la vez, la segunda espera el candado y choca con el tope; falla
  si se quita `pg_advisory_xact_lock` o si se mueve después de leer lo
  gastado); `verify:schema` §8w (el ciclo `ai_budget_status` → `ai_reserve`
  → `ai_log_run` por la API con la sesión del dueño) y la matriz §4b; las
  unitarias `ia-reserva`, `ia-registro`, `ia-respaldo` e `ia-costos`.

### Los topes de la IA: el mensual, la nota del freno y quién abrió la reserva (fila 1.8, migración `20261015060000`)

> Fase 2, fila 1.8 del plan del dueño (`docs/16` §8 y §11): 1 USD por semana
> (hasta 1,50, desde `20261015040000`) y **6 USD por mes**, los dos en
> Configuración → Marketing; que el dueño sepa por qué se frenó la IA; y el
> hallazgo IA-TOPE-01 de la revisión final: la sesión del dueño podía cerrar
> a costo 0 una reserva abierta por la Edge Function, y el costo real de esa
> llamada nunca entraba en el tope. La revisión de la fila (2026-10-15) ató
> la reserva a la sesión y no al usuario: el panel tampoco cierra la de `npm
> run ai:week`, que entra con la misma cuenta.

- `app_settings` `ai_monthly_budget_usd` (sembrada en 6 si no existe).
  `ai_monthly_cap_max()` (interna, inmutable): **6 USD**, el máximo que fijó
  el dueño. `ai_monthly_cap()` (interna): el valor recortado de 0 a ese
  máximo (sin valor, 6). `validate_app_setting` acepta el mensual solo como
  número JSON de 0 a 6 («El tope mensual de la IA va de 0 a 6 dólares.»); un
  texto, un negativo o 6,01 no entran.
- `ai_spent_since(p_from)` (interna): la regla de lo gastado en un solo lugar
  (corridas y reservas abiertas con `created_at` desde `p_from`; la parte del
  crítico de una reserva abierta, solo sus primeros 10 minutos; sin `p_from`
  lanza un error, nunca devuelve un gasto inventado). `ai_spent_this_week()`
  la llama desde el lunes 00:00 de Quito (el mismo resultado que antes) y
  `ai_spent_this_month()` (interna, nueva) desde el día 1 a las 00:00 de
  Quito (05:00 UTC): el **mes calendario de Quito**, que puede empezar en
  medio de una semana.
- `ai_reserve(p)`: con el mismo candado, mira primero el mensual y después el
  semanal; si la llamada (más la parte de su crítico) no cabe en alguno,
  `{ok:false, error:'tope', cap:'mensual'|'semanal', message, week_spent,
  month_spent}` sin escribir («Se pasaría el tope mensual: llevado X + hasta Y
  > Z USD.»). Si se pasan los dos dice el mensual, que no se libera el lunes.
  Si cabe, devuelve también `month_spent`.
- `ai_reservation_owner()` (interna): de quién es una reserva, la **sesión**
  del token y no el usuario: el `session_id` que Supabase Auth pone en cada
  inicio de sesión (y conserva al refrescar el token), validado como uuid
  (`try_uuid`); si el token no es de una sesión, el usuario
  (`auth.uid()`) o, sin usuario, el rol (`service_role`, la Edge Function).
  Así el panel del dueño y `npm run ai:week`, que entran con la misma cuenta,
  son dueños distintos. La usan `ai_reserve` al abrir y `ai_log_run` al
  cerrar: la regla en un solo lugar.
- `ai_runs.reserved_by` (texto de 1 a 64, null en lo que no fue reserva):
  `ai_reservation_owner()` de quien abrió la reserva (sin llave foránea, como
  `marketing_proposals.decided_by`). Se guarda en `ai_reserve` y se conserva
  al cerrar. `ai_runs_reserva_owner_check`: toda fila `reserva` tiene dueño;
  se agregó `not valid` y se valida en la misma migración si no queda ninguna
  reserva abierta de antes (si queda, sigue sin validar: esa reserva no la
  cierra nadie y se queda a su peor caso, del lado seguro del tope).
- `ai_runs.note` (texto de 1 a 300, null por defecto): por qué la corrida se
  frenó o no sirvió (un tope, el paso que no empieza por tiempo, la
  reescritura que se salta por tiempo, un fallo del proveedor, una respuesta
  fuera del esquema, la falta de clave, y la semana que queda «fallido» sin
  llamar a la IA: con datos personales en el tablero, del que la nota dice
  dónde y nunca el dato, o con un resumen que no se pudo leer, anotada sin
  costo), legible para el dueño. Desde F-03 (migración `20261016190000`) la
  semana sin publicaciones no falla: `weekly_briefs.status` = 'sin_datos' y
  su paso en `ai_runs` = 'omitido' (`ai_save_week` v4 y `ai_log_run` los
  aceptan; 'sin_datos' tampoco pisa una semana lista), y el panel no lo
  muestra como freno. Marketing → Contenido
  muestra la de la **última** corrida de la semana, si la tiene; si la última
  es una reserva de hace más de 10 minutos (la de `ai_spent_since`: la
  función murió a mitad de una llamada y nadie la cierra), dice que la
  corrida se cortó sin anotar su costo y que cuenta a su peor caso
  (`lib/content-pure.ts`, `lastRunNote` y `RESERVATION_ALIVE_MS`).
- `ai_log_run(p)` acepta `note` (texto o null; sin espacios a los lados,
  vacía es sin nota; de más de 300 o de otro tipo, `invalid_input` con «La
  nota de la corrida es un texto de hasta 300 caracteres.»; el cliente la
  recorta antes, `RUN_NOTE_MAX_CHARS` de `lib/ai/ledger.ts`) y la guarda
  también al cerrar una reserva. **Una reserva solo la cierra la sesión que
  la abrió:** el `update` exige `reserved_by = ai_reservation_owner()`; otra
  sesión, aunque sea del mismo dueño, recibe `not_found` y la reserva sigue a
  su peor caso. Devuelve también `month_spent`. La Edge Function y `npm run
  ai:week` abren y cierran cada reserva con la misma sesión, así que no
  cambia nada para ellas. Límite conocido: `npm run ai:week` usa su propia
  clave del entorno; en ese camino el tope depende de lo que reporta el
  propio script (la clave de Vault, la de la Edge Function, sí queda
  protegida). Lo que ya no puede pasar es que el panel, con la misma cuenta,
  le cierre a costo 0 la reserva al script mientras corre.
- `ai_budget_status()` y `ai_week_input()` devuelven también `month_cap` y
  `month_spent`. Mismas firmas y mismos permisos en todas las funciones
  redefinidas (copian el cuerpo de `20261015040000` y cambian solo lo
  dicho).
- **Pruebas:** `verificar-ia-semanal.sql` §5 (el mensual de 0 a 6, recortado y
  de fábrica; frena aunque quepa la semana, con `cap`; los dos pasados →
  mensual; lo del mes antes de la semana cuenta solo en el mes; los bordes
  del día 1 y del lunes a las 00:00 de Quito, 3 horas y 1 segundo antes; la
  nota validada y guardada al cerrar; service_role y el dueño no cierran la
  reserva del otro, ni otra sesión del mismo dueño (mismo `sub`, otro
  `session_id`); sin `session_id`, o con uno que no es un uuid, cuenta el
  usuario; toda reserva tiene dueño; probada con 13 mutantes de la
  migración, todos detectados); `scripts/verificar-candado-ia.mjs` reserva
  lo que queda del tope más cercano (semanal o mensual); `verify:schema` §8w
  (por la API: ni service_role ni una segunda sesión del dueño cierran la
  reserva de la primera, que queda a su `session_id`; el mes en
  `ai_budget_status`, 6,01, texto y negativo rechazados, la nota) y la matriz
  §4b con las cinco funciones internas nuevas; las unitarias `ia-topes`,
  `ia-registro`, `ia-tiempo`, `contenido` y `contenido-gasto`; y la e2e
  `contenido-semana` (el tope mensual en Configuración, la línea del gasto
  con los cuatro montos de `ai_budget_status` y el freno en Contenido).

### Órdenes de hoy e historial (fila 2.3, migración `20261015080000`)

Decisión del dueño (fila 2.3 del plan de la fase 2; `docs/03`, «Cambios de
2.3»): Panel → Órdenes es la pantalla del día y el historial completo es un
permiso aparte, que la base hace cumplir. Expand + cambio de policies de
pedidos; no reescribe filas.

**Permiso nuevo `orders.history`** («Ver el historial de órdenes», área
`orders`, `sort_order` 30): lo tiene el rol del sistema Contabilidad (y el
dueño, que tiene todo); Encargado de caja y Empleado no. Al sumarlo a un rol,
el disparador de G03b avisa en vivo a quienes lo tienen.

**`orders.state_changed_at`:** cuándo cambió por última vez `status`,
`payment_status` o `payment_method`. La fija el disparador
`trg_orders_state_changed_at` (`orders_state_changed_at()`, BEFORE UPDATE);
nace vacía y cuenta desde la migración. El personal no la escribe: el
disparador va después de `trg_orders_staff_guard` por orden alfabético
(«staff» < «state»), así el guardián ve lo que mandó el personal y rechaza
la columna (42501). El dueño sí puede fijarla (corregir, o la semilla de
demostración con la fecha real del pedido). Existe porque Postgres revisa la
**fila nueva** de un UPDATE contra la policy de lectura de quien la cambia
(cuando el UPDATE lee columnas, como hace PostgREST): sin ella, cobrar o
cerrar un pedido abierto de ayer lo sacaba de la regla y la base rechazaba
el cambio («new row violates row-level security policy»).

**La regla, en un solo lugar:**
- `orders_day_start(p_at timestamptz)`: el inicio del día de Órdenes que
  contiene `p_at`, las 00:00 de Quito del día de `p_at − 6 h`. El día cambia
  a las **06:00**, no a medianoche (revisión de 2.3): con el corte a las
  00:00, a las 00:10 la base escondía al personal un pedido cerrado a las
  23:50 y su corrección no llegaba (el UPDATE con `WHERE id` no encontraba la
  fila: 0 filas, sin error). `IMMUTABLE` (solo `timezone` y `date_trunc` sobre
  `timestamp`); recibe la hora para poder probar los bordes, y la regla le
  pasa `now()`. Las 6 horas son `ORDERS_DAY_CHANGE_HOUR` de
  `lib/admin-orders-pure.ts`; una unitaria las compara.
- `order_visible_without_history(o orders)`: true si el pedido se creó o
  cambió (`state_changed_at`) en el día de Órdenes de ahora, sigue abierto
  (no cancelado y en cocina —`nueva`, `preparando`, `motorizado`,
  `retirada`— o sin pagar; la misma «activa» de Órdenes) o es una reserva
  para ese día o después, en cualquier estado. Nunca NULL. Toma la fila
  entera: también es columna calculada de PostgREST, y Panel → Órdenes
  filtra con `order_visible_without_history=eq.true`.
- Las dos son SQL `SECURITY INVOKER` y **sin `set search_path`, a
  propósito**: con SET Postgres no las incrusta (inline) y cuestan una
  llamada por fila (medido en local con 92 800 filas: 622 ms con SET y 93 ms
  incrustada); incrustadas, el planificador usa los índices de abajo
  (`BitmapOr`). No dependen del search_path: cada operador va como
  `operator(pg_catalog.…)`, cada función con su esquema y cada valor con su
  tipo `public.…`. `authenticated` conserva EXECUTE porque las policies las
  evalúan con su rol (como `permission_branches`); anon no.

**Índices:** `orders_state_changed_at_idx` (parcial, sin nulos),
`orders_open_created_idx` (parcial: las abiertas, por `created_at desc`) y
`orders_reservation_at_idx` (parcial: las reservas). Con
`orders_created_at_idx`, cada brazo de la regla tiene el suyo.

**Policies de lectura** (las vigentes de G03 más la regla):
- `orders_select_own_admin_or_staff`: el cliente, lo suyo; el dueño, todo;
  `orders.history`, todo lo de su sucursal (también sin `orders.view`);
  `orders.view`, lo de su sucursal que cumple la regla. La policy da la
  **fila entera**: que Gerencia → Órdenes no liste teléfono, dirección ni
  factura es de la pantalla (`HISTORY_FIELDS`), no del permiso. Con
  `orders.history`, la API devuelve esas columnas de los pedidos de la
  sucursal, como antes `orders.view` se las daba a todo el personal; servir
  el historial por una RPC con solo esas columnas (y quitar el brazo
  `orders.history` de las policies) queda como mejora posible si el dueño
  quiere que Contabilidad no vea el contacto (`docs/10`).
- `order_items_select_own_admin_or_staff`, `order_events_select_admin_or_staff`
  y `order_delivery_staff_select`: lo mismo, mirando el pedido
  (`order_events` sigue sin abrirse al cliente). `order_item_modifiers_read`
  no cambió en 2.3: preguntaba por la fila de `order_items`, que ya pasa por la
  regla. Desde D76 (F-275, `20261029305000`) pide la regla de `order_events`
  (el dueño u `orders.view` y lo de hoy), igual que `order_adjustments_select`;
  y `order_delivery_owner_select` ya no existe: el cliente no lee los cambios
  de sus platos, los ajustes ni la entrega.
  Que las hijas repitan la regla es para quien lea la policy: su subconsulta
  sobre `orders` ya pasa por la policy de `orders`, así que quitársela a una
  sola no abre nada (comprobado con mutantes); lo que abriría es que una hija
  dejara de mirar el pedido, y eso sí lo detecta la prueba SQL.
- La de UPDATE, `orders_staff_guard` y los demás disparadores no cambian.
  Las funciones que suman pedidos (`daily_points`, `finance_*`, `mkt_*`,
  `acct_*`, `cash_*`, `create_order`…) son `SECURITY DEFINER`, piden sus
  propios permisos y no pasan por estas policies (`mkt_orders`, la única no
  definer que lee pedidos, es interna).
- **El seguimiento por enlace tampoco pasa por la regla, y no pide
  permiso:** `track_orders_v2` responde a quien tenga el uuid (nombre,
  platos, total, estado y forma de pago; nunca contacto ni factura), sin
  límite de antigüedad. Quien vio el id en Órdenes puede seguir leyendo ese
  pedido por ahí después del día; no abre pedidos que nunca vio. Limitarlo
  (por ejemplo, a los 30 días que el navegador recuerda un pedido) es
  decisión del dueño (B6.6: 30 días, `track_orders_v2` v6). La v1, `track_orders`, sale de la API en esta misma
  migración (sección 6): ya nada la llamaba.

**Pruebas:** `verify:schema` §8z (solo local: un empleado, un encargado de
caja, Contabilidad y un rol propio con finanzas sin historial; el día de
Órdenes a las 00:10; la regla como columna calculada con el borde del
inicio del día, que pide a la base; lo que lee cada uno, también platos y
eventos; cobrar, entregar y cancelar pedidos abiertos de ayer; el personal
no escribe `state_changed_at`; `finance_pnl` igual para el dueño y para el
rol sin historial) y la matriz §4b con las dos funciones y `track_orders`
negada a los tres; `scripts/sql/verificar-ordenes-historial.sql` (los bordes
de `orders_day_start`; con dos sucursales, lo que leen de `orders`,
`order_items`, `order_item_modifiers`, `order_events` y `order_delivery` el
empleado, un rol con `orders.history` sin `orders.view` en cada sucursal,
Contabilidad y el dueño; detecta los mutantes que dejan a una hija sin
mirar el pedido, piden `orders.view` al historial, lo sacan de su sucursal o
mueven la hora del cambio de día); unitarias `ordenes-historial` (también
compara «abierta» y las 6 horas con la migración) y `roles-y-permisos` (31
permisos).

### Traducción al guardar el plato (fila 2.4, migración `20261015120000`)

> El plato se traduce solo al guardarlo en una computadora; en el celular
> queda pendiente (`docs/20`, última sección). Idempotente y no destructiva:
> no cambia ninguna traducción existente.

- `menu_items.translations_auto jsonb not null default '{}'` (constraint
  `menu_items_translations_auto_shape`, `is_translations`): por idioma y
  campo, la huella del español del que salió cada traducción automática o
  `manual` si el dueño la corrigió (una corrección no se pisa). Sin marca =
  anterior a 2.4, se respeta. La huella la calcula el panel
  (`lib/translate/menu-batch.ts`); desde B7.1 también la base, con la misma
  fórmula (`translation_fingerprint`), para la cola en el servidor.
- `menu_items.translation_pending boolean not null default false`: el plato
  tiene español sin traducir. La enciende el disparador
  `menu_items_translation_pending` (`mark_menu_item_translation_pending`,
  BEFORE INSERT y UPDATE OF `description`, `combo_description`,
  `availability_note`): al crear un plato con alguno de esos textos y cuando
  cambian, aunque el cliente mande `false` en la misma escritura. El nombre
  queda en español y no la enciende. Las sesiones sin claims de la API
  (migraciones, semilla, restauración) no pasan por aquí, como
  `guard_menu_item_tax`. La apaga el traductor del panel en una escritura que
  no toca el español y con `updated_at` como condición. Los platos que ya
  existían quedan en `false`.
- `save_menu_item_components(p)` (cuerpo de H28 con estos cambios; mismos
  grants): si una fila no trae `translations` (o trae `null`) se conservan
  las del mismo ingrediente cuando conserva su nombre, o las de un
  ingrediente del plato con el mismo nombre (sin mayúsculas ni espacios de
  más); un ingrediente renombrado pierde las suyas; un objeto, incluido
  `{}`, las reemplaza. Antes `coalesce(r->'translations', '{}')` las borraba
  en cada guardado del editor. Desde la revisión adversaria valida **todas**
  las filas en una primera pasada y recién después escribe (TR-08): como la
  función devuelve `{ok:false}` en vez de lanzar, antes una fila mala dejaba
  escritas las anteriores. Y nada llega sin validar a un cast o a un check
  (TR-09): las casillas (`default_included`, `removable`, `addable`,
  `is_active`) antes del `::boolean`; los alérgenos tienen que ser una lista
  de textos del enum (`null` vale como lista vacía y uno repetido cuenta una
  vez, antes chocaba con la clave primaria); la clave de capa con la misma
  expresión del check de la tabla; la cantidad dentro de `numeric(12,3)`.
  Todo eso es `invalid_input` con el nombre del ingrediente, no un error 500.
- La carta pública lee `menu_items` con `*`, así que recibe las dos columnas
  nuevas; `lib/menu-loader.ts` las quita antes de cachear para que no viajen
  en el HTML. **Decisión (revisión TR-15): se dejan legibles por la API.**
  No son datos personales (dicen qué traducción corrigió el dueño y qué
  plato espera al traductor). Cerrarlas con permisos por columna no alcanza:
  la policy `menu_items_select_public` también es de `authenticated` (los
  clientes con cuenta), y revocar a ese rol le quitaría la columna al
  dueño; con `anon` solo, `select=*` dejaría de funcionar y cada columna
  futura nacería invisible para la carta. La alternativa limpia (una tabla
  aparte, solo del panel por RLS) obliga a guardar en dos tablas con la
  condición de `updated_at`, es decir, una RPC: no se justifica por estas
  dos marcas.
- **Pruebas:** `scripts/sql/verificar-traducciones.sql` (en la suite: las
  traducciones de los ingredientes sobreviven por id y por nombre, renombrar
  las quita, `null` conserva, `{}` borra, la forma mala y la casilla «x» se
  rechazan, una fila mala no deja escrita la anterior, alérgenos que no son
  lista y una clave de capa fuera del check son `invalid_input`, alérgenos
  `null` o repetidos valen; el plato nuevo con descripción nace pendiente,
  uno sin textos no, desmarcar sin tocar el español queda, el nombre y el
  precio no marcan, un aviso nuevo sí aunque llegue `false`, la semilla sin
  claims no marca y `translations_auto` valida su forma; guardar con el
  `updated_at` leído escribe y con uno viejo no; con el cuerpo de
  `05d6b08` falla «una fila inválida dejó escrita la anterior» y con el de
  H28, «la lechuga perdió su traducción»), `verify:schema` §8u-bis (lo mismo
  por la API, más la condición de `updated_at` con el valor tal como lo
  devuelve PostgREST) y las unitarias `traducir-al-guardar`,
  `traducir-revision` y `translate-carta`.

### Visor 3D · el modelo de un plato (H29, migración `20261013210000`)

> R15, piloto (`docs/14`, `docs/21` H29). El 3D es una capa sobre H28: cada
> malla del GLB se llama como el `layer_key` de un ingrediente, y quitar el
> ingrediente esconde su capa. Sin modelo, sin WebGL o con
> `module_personalizacion` apagado la carta sigue igual que antes.

- `menu_item_models`: un modelo por plato (`menu_item_id` único): `path`
  (`modelos/<uuid>.glb`, con `check`), `size_kb` (1–1536), `layer_offsets`
  (`{"<layer_key>": {"x", "y", "z"}}`: hacia dónde se separa cada capa al
  despiezar; sin entrada, cada capa sube según su orden en el archivo),
  `created_by` y fechas. RLS: `select` para anon y authenticated por
  `current_tenant_id()`; `insert`, `update` y `delete` revocados: solo por
  las RPC.
- Bucket `menu-models` (público, 1,5 MB, `model/gltf-binary` o
  `application/octet-stream`): policies sobre `storage.objects` para subir,
  listar y borrar solo al dueño o a `menu.manage`, y solo con la ruta exacta
  `modelos/<uuid>.glb` (como las fotos de la carta). La lectura es por URL
  pública (`/storage/v1/object/public/menu-models/…`) con caché de un año:
  cada modelo nuevo tiene una ruta nueva.
- `save_menu_item_model(p)`: dueño o `menu.manage`; valida el plato, la
  ruta, el peso y la forma de `layer_offsets`; inserta o reemplaza
  (`on conflict`) y devuelve `previous_path` para que el panel borre el
  archivo anterior después, cuando la base ya apunta al nuevo.
  `delete_menu_item_model(p)` quita la fila y devuelve la ruta. Las dos
  auditan (`menu.model_saved`, `menu.model_removed`) y son solo de
  `authenticated` (revocadas a `public` y `anon`).
- La carta pública (`lib/menu-loader.ts`) embebe
  `menu_item_models(path,size_kb,layer_offsets)` en cada plato; el selector
  muestra el visor solo si el plato tiene modelo y el módulo de
  personalización está encendido.
- **Pruebas:** `verify:schema` §8v (anon lee `menu_item_models` y no
  escribe; una ruta fuera de `modelos/<uuid>.glb` o más de 1,5 MB se
  rechaza; quitar sin modelo da `not_found`; el bucket es público, de 1,5 MB
  y solo GLB) y la matriz; unitarias (`visor-3d`: desplazamientos, capas
  escondidas, validación del archivo; `csp`); la e2e `visor-3d.spec`.

### Personalización por ingredientes (H28, migración `20261013200000`)

> R15, base del 3D (`docs/14`, `docs/21` H28). Detrás de
> `module_personalizacion`: con el módulo apagado la carta no ofrece cambios
> y `create_order` rechaza cualquier `modifiers` (`invalid_modifier`).

- `menu_item_components`: los ingredientes de un plato que el cliente puede
  quitar, agregar o pedir extra: `name`, `layer_key` (la malla del GLB, para
  H29), `default_included`, `removable`, `addable`, `extra_price` (0–999),
  `max_extra` (0–3 porciones extra de un incluido), `inventory_item_id` y
  `quantity_needed` (por unidad del plato, como la receta: agregar descuenta
  stock, quitar no lo descuenta), `sort_order`, `translations` (`is_translations`,
  como la carta) e `is_active`. `component_allergens` (N:M con el enum
  `allergen`). RLS: el público lee los activos; se escribe solo por la RPC.
- `order_item_modifiers`: lo que cada línea cambió, con `name`, `action`
  (add | remove | extra), `price_delta`, `inventory_item_id` y
  `quantity_delta` congelados (`component_id` queda en null si el
  ingrediente se borra después). `order_items.modifiers_label` («sin
  Lechuga · + Huevo · extra Queso») para cocina, el seguimiento público
  (`track_orders_v2`) y la descripción de la línea de la factura
  (`order_tax_lines`).
- `create_order` (el cuerpo de H34 con este cambio): acepta
  `p_items[i].modifiers = [{component_id, action}]` (hasta 10 por línea);
  `order_item_modifiers_error` valida cada uno contra el plato (que exista y
  esté activo; quitar solo lo incluido y removible; agregar solo lo opcional y
  agregable; extra solo de lo incluido y hasta `max_extra`; sin repetidos ni
  quitar y extra a la vez; desde su v2, F-490 y la migración `20261105150000`,
  los repetidos se cuentan por el ingrediente convertido con `try_uuid`, así
  que el mismo id en mayúsculas es el mismo ingrediente); el precio unitario es el del plato o la variante,
  más el combo, **más Σ `extra_price` de los add/extra** (lo que mande el
  cliente se ignora); el stock suma la receta y los deltas de los
  componentes con insumo (`having > 0`), dentro del mismo bloqueo ordenado;
  `modifiers_label` y las filas de `order_item_modifiers` se escriben en la
  misma transacción (el id de cada línea nace en la CTE).
- `save_menu_item_components(p)`: el editor del panel (dueño o
  `menu.manage`) reemplaza la lista en una transacción (hasta 30; valida
  nombre, precios, extras, insumo, alérgenos y traducciones; borra lo que no
  viene) y deja `menu.components_saved` en la bitácora. Desde la fila 2.4
  (`20261015120000`) una fila sin `translations` conserva las que tenía el
  ingrediente en vez de borrarlas, y todas las filas se validan antes de
  escribir la primera: una inválida devuelve `invalid_input` sin guardar
  nada (todo o nada).
- Lo que no cambia: las variantes (Normal/Doble/Triple) siguen siendo
  variantes (DR27, pasarlas a modificadores, es decisión del dueño) y los
  alérgenos del plato siguen en `menu_item_allergens`; la carta recalcula los
  que quedan con los cambios en el selector (`effectiveAllergens`).
- **Pruebas:** `scripts/sql/verificar-personalizacion.sql` (con el módulo
  apagado se rechaza; 8,00 + 1,00 + 0,75 = 9,75 × 2 = 19,50 con el precio del
  cliente ignorado; la etiqueta y los tres modificadores guardados; quitar
  lechuga no la descuenta, agregar huevo sí, el extra de queso suma al de la
  receta; cancelar devuelve; cada cambio inválido con su mensaje; la
  descripción de la factura; el editor reemplaza y valida; sin
  `menu.manage` no se edita), `verify:schema` §8u y la matriz, unitarias
  (`personalizacion`) y la e2e `personalizacion.spec` (el admin arma el
  plato, un invitado pide sin lechuga y con huevo, cocina lo ve).

### Finanzas avanzadas · resultados, platos, flujo, presupuesto y proyección (H35, migración `20261013190000`)

> Finanzas 2 (`docs/17`, `docs/21` H35; las fórmulas y el caso de libro en
> `docs/38`). Todo se calcula en SQL. Son RPC de solo lectura en vez de vistas
> con `security_invoker` porque el permiso `finance.view` no es RLS de las
> tablas base (el personal no lee `orders` por la API); `finance_guard`
> deja pasar al dueño o a `finance.view`, y a `expenses.manage` para guardar
> presupuestos.

- `finance_pnl(desde, hasta)` (hasta 13 meses): por mes, las ventas por
  canal (sin el envío), el cobro de envíos, el IVA incluido
  (`finance_vat_between`: la regla de la factura por línea y día, con
  `sri_tax_rate`; desde D119 el envío siempre con la tarifa general, como la
  factura), las ventas netas, el costo de ventas desde
  `inventory_movements` (ventas menos devoluciones; desde D119 por la fecha
  de la venta del pedido, también la devolución al costo de su venta, y lo
  que volvió de más o de menos, por la fecha de la devolución), el margen
  bruto y su %,
  los gastos del restaurante prorrateados (`expense_amount_between`, el
  gemelo de `amountOnDay`) con su detalle, las compras no inventariadas
  (`stock_applied` ≠ true), las mermas, los ajustes, los motorizados, la
  nómina (F-212), las salidas y utilidades (`settlements`, D73: el
  desahucio y las indemnizaciones de las liquidaciones aprobadas o pagadas
  por su fecha de salida, y la participación de utilidades y el salario
  digno aprobados o pagados al 31-dic de su ejercicio), la depreciación y el
  resultado operativo. Mira los pedidos por su fecha y con lo no cobrado:
  es el de gestión, no el contable de `docs/36`.
- `finance_dish_margin(desde, hasta)`: por plato activo o vendido, el precio
  (o el promedio de sus variantes), el costo de la receta al promedio de
  cada insumo, el margen y su %, las unidades e ingreso del rango, el costo
  de lo vendido y la contribución; marca los platos sin receta o con insumos
  sin costo. Desde D119 (v5, `20261104145000`), el margen, su % y la
  contribución sin IVA (`price_ex_vat`, `revenue_ex_vat`).
- `finance_cashflow(desde, hasta)` (hasta 400 días): por día, las entradas
  por forma de pago y **fecha de cobro** (desde D73 también lo cobrado que
  después se devolvió: la entrada no se borra), las salidas por compras,
  gastos (el día de cobro o prorrateados), motorizados pagados, devoluciones
  (las del anticipo, F-198, y las de los pedidos el día que se autorizaron,
  sin el 10 %, D73) y la nómina cerrada por su neto el último día de su mes
  (`payroll`, estimada, D73), el neto y el saldo acumulado; más por cobrar
  (pedidos vivos sin cobrar), por pagar a 30 días (gastos que vencen y
  motorizados sin pagar), el ritmo diario de los últimos 28 días y el saldo
  proyectado a 30 días. Desde D119 (v8, `20261104140000`) los gastos del mes
  suman lo de Resultados (sin redondear día por día) y el ritmo no lleva los
  gastos del restaurante, que van enteros en el por pagar (`trend_days`: los
  días que promedia).
- `finance_budgets` (RLS: lectura con `finance.view`; nada por la API):
  un monto por mes y rubro (`sales`, `cogs`, `expenses`, `purchases`,
  `delivery`, `waste`). `save_budget(p)` lo guarda o reemplaza;
  `finance_budget_report(mes)` compara con lo real del estado de resultados
  y calcula el punto de equilibrio (costos fijos ÷ margen bruto %, en
  dólares y en platos al precio unitario medio).
- `finance_projection(mes)`: lo real hasta el corte más el promedio por día
  de la semana de las 8 semanas anteriores por los días que faltan, con la
  banda de ± 1 desviación; desde D111 (v4, `20261103124000`), también sin IVA
  (`actual_ex_vat`, `projected_ex_vat`), la que usa la meta del Resumen.
- `finance_household(desde, hasta)`: por mes, los gastos y compras del
  hogar frente al resultado operativo (ETI-07).
- **Pruebas:** `scripts/sql/verificar-finanzas.sql` (el caso de junio de
  2025 de `docs/38`: el estado de resultados línea por línea con el IVA
  6,73; el margen 7,50 y la contribución 37,50; el flujo con entradas 51,50
  y salidas 377,00; el presupuesto que se reemplaza y el equilibrio en
  453,67 y 46 platos; la proyección de un mes cerrado y de uno futuro; el
  hogar 215; un empleado sin `finance.view` no lee ni guarda),
  `verify:schema` §8t y la matriz, unitarias (`finanzas-avanzadas`) y la e2e
  `finanzas-avanzadas.spec`.

### Movimientos de inventario y costo promedio (H34, migración `20261013180000`)

> Finanzas 1 (`docs/17`, `docs/21` H34, `docs/04`). Cada cambio de stock es
> un movimiento con su costo; `inventory_items.quantity` es la caché del
> saldo y `avg_cost` el costo promedio ponderado vigente.

- `inventory_movements` (solo se agregan filas; el borrado de un insumo se
  lleva los suyos en cascada): `kind` compra | venta | ajuste | merma |
  devolucion | apertura, `quantity` (+ entrada / − salida), `unit_cost`,
  `total_cost`, `balance_after`, `avg_cost_after`, `purchase_id` y
  `order_id` sin FK (D16), `reason`, `actor`, `at`. RLS de lectura para el
  dueño, `inventory.view` o `finance.view`; nada se escribe por la API.
- `inventory_apply(item, kind, qty, unit_cost, order, purchase, reason, at)`
  es la única puerta que mueve el stock (interna): una entrada con costo
  mueve el promedio (`(saldo × promedio + cantidad × costo) / saldo nuevo`;
  sin costo, o en 0, entra al promedio y no lo mueve); una salida sale al
  promedio vigente, salvo la de una compra anulada con precio, que sale a ese
  precio y le quita su aporte al promedio (D58, v3); una devolución vuelve al
  costo con el que salió la venta de ese pedido. Nunca deja el saldo negativo (`out_of_stock`). El trigger
  `inventory_quantity_guard` rechaza el UPDATE directo de `quantity` o
  `avg_cost`; `inventory_item_lifecycle` registra la apertura de un insumo
  que nace con stock y deja pasar la cascada al borrarlo.
- Por ahí pasan `register_purchase` (compra al precio de la compra, con el
  insumo que nace vacío si no existía), `delete_purchase` (ajuste al
  promedio con la compra anotada, sin bajar de 0), `create_order` (venta
  por insumo con el pedido anotado; el cuerpo es el de G05 con ese cambio),
  `order_status_guard` (cancelar devuelve, reactivar vuelve a vender) y
  `restore_stock_on_delete`.
- `adjust_stock(p)`: el ajuste a la cantidad real (`kind` ajuste, por la
  diferencia) o la merma (`kind` merma, lo perdido, con motivo), para el
  dueño o `inventory.manage`. Desde D90, también el ajuste que baja la
  cantidad lleva motivo de 3 a 300 caracteres, y un insumo archivado no se
  ajusta. `inventory_movements_list(p)` (insumo, tipo, desde, hasta; 200 por
  página) e `inventory_valuation()` (stock × promedio por insumo y el total;
  desde D90, sin los archivados).
- **Libros (G16b):** el origen `inventory_day` (`acct_inventory_day_target`)
  pasa el costo de ventas del día —ventas y mermas menos devoluciones y
  ajustes hacia arriba, al costo de cada movimiento— al Costo de alimentos
  contra el Inventario, **solo con el método perpetuo**
  (`accounting_settings.inventory_method`); con el periódico las compras ya
  van al costo y no se genera nada.
- **Apertura:** cada insumo con stock y sin movimientos recibió su
  movimiento de apertura al último precio de compra conocido (o 0; el panel
  avisa «sin costo conocido»).
- **Pruebas:** `scripts/sql/verificar-inventario.sql` (10 a 2,00 y 10 a
  3,00 dan 2,50; la compra sin precio no mueve el promedio; la venta sale a
  2,50 y la devolución vuelve a 2,50 aunque el promedio haya subido a 3,25;
  merma y ajuste con motivo; borrar compras; el saldo es la suma de los
  movimientos; el UPDATE directo y la edición de movimientos se rechazan;
  cancelar, reactivar y borrar un pedido; el asiento del día con el
  perpetuo y nada con el periódico), `verify:schema` §8s y la matriz, y las
  unitarias `inventario-movimientos`.

### Gerencia → Clientes y requerimientos de autoridad (G06, migración `20261013170000`)

> R22 (`docs/21` G06, `docs/25` §5.1, `docs/06`). Permisos `customers.view`
> (ver) y `customers.export` (registrar, decidir, exportar y entregar); el
> dueño los tiene todos. Decidir, exportar y entregar exigen además el
> segundo factor (`aal2` en el JWT), lo revisa `customers_guard`.

- `customers_search(p)`: clientes registrados (`profiles.role = 'cliente'`)
  por nombre, correo, teléfono (7+ dígitos) o cédula exacta; hasta 50.
  `customer_record(p)`: la ficha a partir de lo que ya existe por el
  contrato (datos, consentimientos, pedidos y montos, por sucursal, día y
  hora, los últimos 20); deja la huella `customers.record_opened` con el
  motivo. Los platos favoritos solo con el consentimiento `cliente_frecuente`
  vigente, con los pedidos posteriores a darlo y dentro de
  `loyalty_window_months` (DR23); sin él, `favorites` es `null`.
- `authority_requests`: cada oficio (autoridad, número, fundamento, fecha,
  plazo, alcance, `subjects` [{kind: email|cedula|phone|account, value}],
  periodo), `status` registered → approved|rejected → delivered, quién y
  cuándo lo decidió, el archivo del oficio (`file_*`, bucket privado
  `authority-requests` sin policies, estados none/uploading/pending_scan/
  clean/deleted como G10) y la última exportación (`last_export_sha256`,
  `last_exported_at`, titulares hallados y pedidos). RLS: lectura con
  `customers.view`; nada se escribe por la API.
- `data_disclosures`: el registro de comunicaciones (reglamento LOPDP
  art. 23): a quién se entregó, por dónde (oficio, correo, presencial,
  sistema), cuándo, con la huella SHA-256 del archivo y el conteo de
  titulares y pedidos. Solo se agregan filas (trigger `assets_immutable`);
  `request_id` con `on delete restrict`.
- RPC: `authority_requests_list()` (con `can_export`, `can_release` y
  `mfa`), `authority_request_save` (registrar o corregir mientras está
  registrado; `authority_subjects_error` valida los titulares),
  `authority_request_decide` (MFA; un rechazo lleva motivo),
  `authority_request_export` (MFA; solo lo aprobado: por cada titular lo
  que `authority_subject_data` encuentra dentro del periodo —cuenta, pedidos
  con líneas y entrega, facturas; desde F-371 también por la cédula o el RUC
  de la factura— sin lo interno del negocio: stock, quién
  cobró, costo del motorizado; devuelve el JSON como texto y su huella
  `sha256(...)`, que queda en la fila y en la bitácora `authority.exported`),
  `authority_request_deliver` (MFA; exige la huella de la última
  exportación, inserta en `data_disclosures` y pasa a delivered). El oficio:
  `authority_file_prepare` / `_finalize_authorize` / `_finalize`
  (service_role) / `_release` (dueño, interino hasta DR37) / `_open`
  (motivo y huella), y `authority_files_to_remove` / `_mark_removed` para
  `receipt-cleanup`. Ayudantes internos: `customers_guard`, `digits_only`.
- Bitácora: `customers.record_opened`, `authority.request_registered`,
  `request_updated`, `request_approved`, `request_rejected`, `exported`,
  `delivered`, `file_uploaded`, `file_rejected`, `file_released`,
  `file_opened`.
- **Pruebas:** `verify:schema` §8r (un empleado sin `customers.view` y un
  cliente no buscan; la ficha deja huella con el motivo; registrar no exige
  MFA y una cédula de 3 dígitos se rechaza; decidir y exportar con `aal1`
  dan `mfa_required`; con `aal2` la exportación trae solo el pedido del
  periodo del titular hallado, sin lo interno, y su huella coincide; la
  entrega exige la huella y queda en `data_disclosures`, que nadie edita ni
  borra; un oficio decidido no se edita; el oficio solo admite PDF, JPEG o
  PNG y no se abre antes de liberarlo), unitarias (`customers-pure`) y la
  e2e `gerencia-clientes.spec` (ficha con motivo, oficio aprobado con el
  segundo factor, exportación limitada, entrega y bitácora).

### Marketing III · sectores y mapa coloreado (H20, migración `20261013160000`)

> R8 y R12, y la dimensión «sector» de R10 (`docs/15`). Solo el administrador.
> Nunca puntos individuales: un sector con menos de k pedidos (`mkt_k_min`,
> mínimo 3) sale sin cifras; desde el mapa por sectores (abajo), k pedidos
> de k clientes distintos.

- `zone_daily_stats`: vista materializada por día y sector (pedidos, ingreso,
  minutos hasta la entrega, costo del motorizado, tarifa cobrada), con índice
  único para refrescar sin bloquear; sin `SELECT` para `anon` ni
  `authenticated` (no admite RLS). `refresh_zone_daily_stats` (interna; la
  llama el cron `zone-stats-daily`, 09:00 UTC = 04:00 de Quito, y guarda
  `zone_stats_refreshed_at` en `app_settings`) y `mkt_refresh_zone_stats`
  (a pedido, admin).
- `mkt_sales_by_zone(desde, hasta, filtros)`: el mapa en vivo con los
  filtros de Marketing (día, hora, tipo, canal, plato y categoría; desde el
  mapa por sectores, sin persona ni sector): un GeoJSON simplificado (`ST_Simplify`, ~50 m) de cada parroquia
  con ingreso, pedidos, ticket, minutos hasta la entrega, costo del
  motorizado frente a la tarifa, platos más pedidos y hora pico; `hidden` y
  `k`. `mkt_zone_stats(desde, hasta)`: la comparativa desde la vista.
- `mkt_filters_error` admite el filtro `zone`; `mkt_explore_error` y
  `mkt_explore` la dimensión `zone` (solo pedidos con sector; `having` con k
  por sector).
- **Pruebas:** `verify:schema` §9 (3 pedidos en un sector salen y 2 en otro
  no; anon y un cliente no leen la vista ni la RPC; la comparativa refrescada
  a pedido; el Explorador con la misma regla).

### Mapa por sectores: aviso, detalle, regla k sobre personas y ubicaciones de demostración (pedido del 15-oct, migración `20261015110000`)

> `docs/15`, «Estado (2026-10-15)», y `docs/31` §3. Solo el administrador
> (`is_admin()`, como todo Marketing). Expand: versiones nuevas de
> `mkt_sales_by_zone`, `mkt_zone_stats` y `mkt_explore` (cada una desde su
> cuerpo vigente, el de H20) y dos funciones nuevas; no cambia tablas ni
> reescribe filas.

- **Regla k sobre personas** (la de H20 contaba solo pedidos, y un sector
  con 3 pedidos de un solo cliente mostraba lo que gastó, qué pidió y a qué
  hora): un sector muestra cifras con k pedidos (`mkt_k_min`, mínimo 3) **de
  k clientes distintos**. El cliente se reconoce por `p:<cuenta>`, `m:<ficha
  del programa del local>` o `t:<teléfono en dígitos>` (`digits_only`, como
  lo guarda `create_order`); un pedido sin ninguna de las tres cuenta como
  una persona. La clave y el número de personas solo sirven de umbral: no
  salen de ninguna función. Después de los 90 días la conservación borra el
  teléfono de los invitados y sus pedidos cuentan como personas distintas
  (`docs/31` §4). La aplican las tres:
  - `mkt_sales_by_zone`: `shown` y todas las cifras del sector.
  - `mkt_zone_stats`: un sector sale en la comparativa solo con k pedidos de
    k clientes; las personas se cuentan en vivo sobre los pedidos que la
    vista tenía al refrescarse (`zone_stats_refreshed_at`, validada antes de
    castear), para que uno de hoy no sume personas a cifras que todavía no lo
    incluyen.
  - `mkt_explore`: con la dimensión **o el filtro** `zone`, cada fila
    necesita k pedidos de k clientes (con el filtro, H20 no tenía regla k).
- `mkt_sales_by_zone(desde, hasta, filtros)` (el cuerpo de H20, más):
  - **no acepta** los filtros `person` ni `zone` (`invalid_input`): con la
    persona, el mapa diría en qué sector vive alguien; con el sector, los
    totales daban la cifra exacta de un sector con menos de k. El detalle
    de cada sector ya viene en la respuesta.
  - `totals` y `sample` cuentan solo los sectores con cifras; `hidden`, los
    sectores con pedidos que no llegan a la regla k (sin decir cuáles).
  - `delivery_orders`: los domicilios del rango con los filtros, con o sin
    ubicación. La página lo usa para decir «no hubo domicilios» o «ninguno
    tiene ubicación» en vez de un mapa mudo.
  - por sector, `customers_frequent` y `customers_occasional`: **los clientes
    del programa**, con el consentimiento `cliente_frecuente` vigente y solo
    sus pedidos posteriores a darlo (`mkt_person_orders`, H19), que pidieron
    al sector, con `mkt_frequent_min()` pedidos o más en el rango
    (frecuentes) o con menos (ocasionales). Un invitado o una cuenta sin
    consentimiento no cuenta nunca (R3 de `docs/31`; la primera versión los
    reconocía por el teléfono). Solo con `module_clientes` encendido
    (`program_on` en la respuesta) y solo si cada grupo tiene 0 o al menos k
    personas y entre los dos llegan a k; si no, los dos son null.
    `frequent_min` va arriba, para el texto del panel.
  - ni nombres, ni teléfonos, ni direcciones, ni coordenadas, ni claves de
    cliente: solo conteos y los polígonos de las parroquias.
- `mkt_explore`: persona y sector no se cruzan, ni como dimensión ni como
  filtro (`invalid_input`, antes de mirar si el programa está encendido).
- `demo_set_delivery_locations(p_rows jsonb)`: hasta 500 filas
  `{order_id, lat, lng}`. A cada domicilio de la semilla de demostración que
  no tiene ubicación (o solo tiene datos del despacho de H17) le pone `lat`,
  `lng` (4 decimales), `source = 'pin'`, la zona, la celda y la distancia de
  `delivery_location_info`, la misma función que usa `create_order`. Solo
  pedidos con `client_ref` entre `de300000-d3a0-4000-8000-000000000000` y
  `…-ffffffffffff` (la marca de la primera semilla R37, hoy `DEMO_CLIENT_REF_PREFIX`
  de `lib/demo/rng.ts`; `demo:borrar`, que borraba con ella, se retiró el
  28-oct con F-18), `order_type = 'domicilio'` y sin `customer_id`; los demás cuentan
  como `skipped` y no se tocan. Un pedido anonimizado o más viejo que
  `contact_retention_days` queda sin coordenadas (`coords_cleared_at`), como
  lo dejarían `clear_old_delivery_coords` y el disparador de H15a. Valida
  cada fila antes de castear (`try_uuid`, `try_numeric`); un punto fuera de
  la cobertura cuenta como `rejected`. Devuelve `{ok, inserted, skipped,
  rejected}`; correrla dos veces no cambia nada.
- `demo_clear_delivery_locations(p_order_ids uuid[])`: la lista es
  obligatoria (null → `invalid_input`; regla B13, borrar por id) y de hasta
  5000. Solo a los domicilios de invitado con la marca de la semilla: borra
  la fila si no tiene datos del despacho y, si los tiene, solo la ubicación.
  Devuelve `{ok, deleted, cleared}`.
- Las dos de demostración: `SECURITY DEFINER`, `search_path = public`,
  `revoke` a `public` y `anon`, `grant` a `authenticated` (la función exige
  el admin). Las llamaba `scripts/demo-ubicaciones.mjs` (`npm run
  demo:ubicaciones`); ninguna pantalla. **Se retiraron en F-18** (migración
  `20261028017000`) junto con la semilla R37.
- **Pruebas:** `verify:schema` §9, «Mapa por sectores» (la regla k sobre
  personas en el mapa, la comparativa y el Explorador, también con el filtro
  de sector; los totales solo de los sectores con cifras; `delivery_orders`
  exacto; el mapa rechaza persona y sector; el Explorador no los cruza; cada
  filtro de la barra cambia el mapa; ningún dato personal en la respuesta; un
  invitado sin consentimiento nunca cuenta; tres miembros del local con
  consentimiento en un sector lejano: 0 y 3, luego 1 y 2 sin separar, luego 3
  y 0; el retiro del consentimiento cuenta al instante; con el programa
  apagado no se separa a nadie) y «Ubicaciones de demostración» (desde
  F-18, que las dos funciones ya no existen, y cada punto base de la
  demostración con su desvío cae en su parroquia); la matriz §4b; el H20
  de §9 usa un cliente distinto por pedido; las unitarias
  `sectores-mapa.test.ts`, `marketing-personas.test.ts` y
  `demo-ubicaciones.test.ts`; las e2e `marketing-sectores.spec.ts` y
  `accesibilidad.spec.ts` (Sectores con axe).

### Marketing II · clientes frecuentes (H19, migración `20261013150000`)

> R7 (quién pide qué, con su permiso), R9 por persona y la dimensión
> «persona» de R10. Solo el administrador; solo con `module_clientes`
> encendido; solo quienes tienen vigente el consentimiento
> `cliente_frecuente` y solo sus pedidos posteriores a `granted_at` (sin
> perfilamiento hacia atrás; DR23 lo aplica `unlink_old_loyalty`).

- `mkt_person_orders(desde, hasta, filtros)` (interna): los pedidos del
  rango con persona (`p:<cuenta web>` o `m:<miembro del local>`), su nombre
  y, para un miembro, los últimos tres dígitos de la cédula (nunca van al
  CSV). `mkt_people_guard` (admin, filtros, módulo) y `mkt_frequent_min`
  (el umbral `mkt_frequent_min_orders` de Configuración → Marketing, 2–50).
- `mkt_customer_insights`: por persona, pedidos, ingreso, ticket, pedidos
  por mes, primer y último pedido, frecuente o no, día y hora preferidos y
  sus tres platos (hasta 100). `mkt_top_customers_by_item`: los diez platos
  más pedidos (o el de los filtros) con sus tres compradores.
  `mkt_customer_weekday_regularity`: día preferido, su porcentaje y las
  semanas en que vino; regular = frecuente y 60 % o más en un mismo día.
  Contrato de H11: `{ok, data, sample}` o `{ok:false, error, message}`.
- `mkt_filters_error` admite el filtro `person`; `mkt_explore_error` y
  `mkt_explore` la dimensión `person` (con el módulo apagado,
  `module_disabled`); `validate_app_setting` valida el umbral.
- **Pruebas:** `verify:schema` §9 (sin consentimiento nadie aparece; un
  pedido anterior al consentimiento no cuenta; al retirarlo desaparece al
  instante; un cliente recibe `forbidden`; apagado, `module_disabled`).

### Activos fijos (G15a y G15b, migraciones `20261013130000` y `20261013140000`)

> Guía completa en `docs/37`. Módulo `module_activos` (apagado); permisos
> `assets.view`, `assets.manage` y `assets.close` (el rol Contabilidad los
> trae). RLS de lectura por `assets.view`; se escribe solo por RPC.

- **Tablas:** `asset_settings` (primer mes del sistema, tarifa del diferido,
  umbral), `asset_categories` (clase fiscal y vida útil sugerida; las nueve de
  arranque las siembra `asset_seed_categories`), `fixed_assets` (código
  `AF-0001` generado, costo, residual, revalúo, vida útil, disponible para
  uso, componentes, estado), `asset_events` (solo inserción),
  `depreciation_periods` y `asset_depreciation_lines` (por bien y mes del
  calendario: contable, deducible, permanente, temporaria, acumulados; únicas
  por bien y mes), `asset_disposals` (cifras congeladas), `asset_documents`
  (bucket privado `asset-documents` sin policies), `asset_year_closes` y
  `deferred_tax_ledger`, `asset_counts` y `asset_count_items`. Triggers
  `assets_immutable` (B14) y `asset_counts_guard`.
- **Parámetros legales (G07):** `dep_vehicle_value_cap` (35 000) y
  `asset_record_retention_years` (7), más las versiones 2016–2025 de los
  cuatro topes (mismas tasas, provisionales).
- **El cálculo:** `asset_first_period`, `asset_cap_pct` (el tope de la clase
  en una fecha), `asset_schedule(bien)` (el calendario completo: línea recta
  al centavo, deducible hasta el tope, diferencias y recuperación),
  `asset_balances(hasta)` (apertura + meses cerrados). Desde D92 (migración
  `20261030048000`) solo un vehículo con avalúo sobre el tope deduce 0; y
  desde D91, `asset_dispose` no acepta una baja de un mes ya cerrado ni de
  antes del primer mes del sistema (ver «La baja desde el primer mes
  abierto y el tope del avalúo»).
- **RPC del panel:** `asset_overview`, `asset_list`, `asset_detail`,
  `asset_period_lines`, `asset_reports`, `asset_count_detail` (lectura);
  `asset_save`, `asset_category_save`, `asset_settings_save`, `asset_dispose`,
  `asset_count_start/scan/close`, `asset_document_prepare/
  finalize_authorize/release/open/discard` (`assets.manage`, salvo liberar:
  el dueño); `asset_close_month` y `asset_close_year` (`assets.close`).
  `asset_document_finalize`, `asset_documents_to_remove` y
  `asset_documents_mark_removed` solo para `service_role` (la Edge Function
  `asset-documents` y `receipt-cleanup`).
- **Los libros (G16):** roles `ppe_cost`, `accumulated_depreciation`,
  `depreciation_expense` y `deferred_tax_expense` con sus cuentas (1.2.01,
  1.2.03, 5.2.11, 5.5.02; `asset_seed_accounts`; desde D104, el gasto de
  depreciación es 5.4.01 bajo 5.4, migración `20261030165000`); `acct_depreciation_target`
  y `acct_asset_event_target`; `acct_source_target` y `acct_generate_core`
  redefinidas con los orígenes `depreciation_period` y `asset_event`
  (`disposal:<bien>`, `deferred:<cierre>`).
- **Pruebas:** `scripts/sql/verificar-activos.sql` §1 y §2 (CI).

### Vigilante normativo (G08, migración `20261013100000`)

Las fuentes oficiales, lo que se vio de cada una y lo que se detectó. Lo
escribe solo la Edge Function `legal-watch` (con el token de Vault
`legal_watch_token`) y la base misma (pg_cron); lo lee solo el rol de
plataforma. Nunca toca las versiones de G07: el desarrollador teclea el
valor y lo aprueba.

- **`legal_sources`:** las 13 fuentes (Registro Oficial, SRI, Ministerio de
  Trabajo, IESS e INEC) con su cadencia y su salud: la última revisión, la
  última buena, las fallas seguidas, cuántos elementos trajo, el último
  error, desde cuándo falla (`failing_since`) o dejó de traer elementos
  (`shape_since`): una alerta por episodio. `doc_hosts`: los hosts de sus
  documentos (los PDF del Registro Oficial están en la Corte Constitucional).
- **`legal_source_snapshots`:** lo que se vio de una fuente: la huella
  SHA-256 (de los bytes o de la lista ordenada de elementos, para que el
  HTML que cambia solo no haga ruido), los elementos y lo que se sacó (el
  IPC de un mes). Las que no respaldan nada se borran a los 400 días
  (`purge_legal_watch_snapshots`, pg_cron mensual).
- **`legal_change_detections`:** lo detectado, deduplicado por la norma, la
  regla y el año (`norm:MTDH-2026-022:sbu_fija:2027`; la misma norma vista
  en el Registro Oficial y en el ministerio es una sola fila con sus
  fuentes, y una norma nueva que cita otra no se pierde dentro de ella). Si
  llega con otro valor (una fe de erratas), se actualiza, se reabre y se
  vuelve a avisar; al sumar una vista se completa lo que faltaba (claves,
  extracto, página, huella). `suggested_key` dice a qué clave se refiere el
  valor sugerido y `provisional` si lo es (la canasta). Tipos:
  norma nueva, dato inesperado (no cuadra con lo que se deduce), evento
  esperado que no llegó, fuente caída y cambio de fórmula. Lleva las claves
  de G07 que podrían cambiar, el valor actual, el que sugiere una regla (no
  vinculante), desde cuándo rige, el extracto (sin correos ni cédulas) con
  su página, la huella y la copia privada del documento, la validación, el
  impacto (solo agregados), el estado (`new`, `triaged`, `dismissed`,
  `converted`) y el issue del aviso. Las detecciones se conservan: son la
  historia de la base legal.
- **`legal_expected_events`:** lo que debería salir cada año y desde qué
  fecha su ausencia es una alerta (el SBU del año siguiente, la tabla del
  IR, el IPC de noviembre, la canasta de enero, los sectoriales, el salario
  digno y los feriados). Se cumple como dice `satisfied_by`: una versión
  APROBADA de cada clave; una detección que el desarrollador revisó (o con
  su copia comprobada); o la foto de su fuente (`source_id`) con el dato
  leído. Si ya se detectó o hay un borrador, el aviso lo dice (otra clave) y
  el del estado anterior se cierra.
- **`legal_parameter_versions.detection_id`:** la versión recuerda de qué
  detección salió.
- **Bucket privado `legal-evidence`:** la copia de los documentos que dieron
  una detección (`<fuente>/<sha256>.<ext>`), sin policies; la Edge Function
  comprueba la huella, el tipo real y el tamaño.
- **Funciones del vigilante** (solo `service_role`, por la Edge Function):
  `legal_watch_token_ok`, `legal_watch_sources` (la revisada hace más tiempo
  primero, lo pendiente de reintentar y el contexto de las validaciones: la
  fracción básica al 31 de diciembre de cada año y el IPC leído, solo
  números), `legal_watch_source_result` (valida lo extraído; tres fallas
  seguidas dan `broken:<fuente>:<día>`, un índice sin elementos
  `shape:<fuente>:<día>`, un documento ilegible `unread:<fuente>:<md5>`; al
  volver, la alerta se cierra con `legal_watch_close_health`),
  `legal_watch_record` (valida cada detección: el enlace de un host oficial
  con `legal_watch_url_ok`, las fuentes del catálogo, nunca la copia; «ya
  conocido» solo con una versión aprobada que empieza ese mismo día; pone
  la clave, el valor vigente, el impacto nacional y la severidad: lo que
  mueve la nómina, trae su valor y rige en 15 días o ya rige es crítico; un
  feriado o el IVA de un feriado en 30 días, al menos alto),
  `legal_watch_evidence_expected` (sin foto ni detección con esa huella no
  se sube copia), `legal_watch_evidence_stored`,
  `legal_watch_evidence_path`, `legal_watch_pending_alerts` (también lo ya
  avisado, para comprobar su issue), `legal_watch_mark_alerted` (pide la
  dirección de un issue y solo marca lo pendiente) y
  `legal_watch_scheduled_checks`.
- **Lo que revisa la base sola** (pg_cron `legal-watch-checks-daily`,
  06:30 de Quito): `legal_watch_coverage_gaps` (cada clave de
  `payroll_param_keys()`, y el décimo cuarto y los feriados locales donde
  hay personal, sin valor en los próximos 45 días: medio, alto a 21 días,
  crítico a 7; si ya falta, la fecha del hueco no cambia cada día; lo que
  ya se cubrió se cierra solo) y `legal_watch_expected_missing` (con
  `legal_watch_business_day`: el IPC sale el décimo día hábil). Una
  detección que sube de severidad se vuelve a avisar; lo descartado sigue
  descartado.
- **El aviso en cada negocio:** `legal_watch_payroll_alerts`
  (`authenticated`, con `payroll.review` o `payroll.approve`): los valores
  legales que faltan, para RRHH → Nómina (cada copia de la plantilla lo ve
  aunque nadie mire GitHub).
- **La consola** (`authenticated` con el rol de plataforma por dentro):
  `platform_watch_overview` (todo lo abierto, sin tope, y las últimas 200
  cerradas; los conteos y las versiones de cada detección) y
  `platform_detection_decide` (revisar solo lo nuevo, descartar con nota lo
  nuevo o revisado, reabrir solo lo descartado, que vuelve a avisar; con
  `expected_status`, otra pestaña no lo pisa; lo convertido ya no cambia).
  `platform_param_draft` acepta `detection_id`: la clave tiene que ser una
  de las que la detección señala, un borrador por clave y ámbito (la
  detección queda revisada hasta que todas tienen el suyo), un monto con
  hasta dos decimales, el valor entero en la evidencia y, si la regla
  sugirió uno para esa clave, ese mismo o una justificación.
  `platform_param_decide` (redefinida en G08): rechazar el borrador de una
  detección la devuelve a revisada; un cambio de más del 20 % frente a la
  versión anterior (aunque ya haya terminado) pide confirmarlo.
- **G07, de paso:** `legal_value_in_text` reconoce el valor escrito como lo
  publica una norma de Ecuador (12.208; 1.035,47) y lo busca entero (48 no
  está en «482,00»).
- Bitácora: `legal.detection_*`.

Pruebas:
- `scripts/sql/verificar-vigilante.sql`: la deduplicación (norma, regla y
  año), la escalada y la fe de erratas, la cobertura (el 15 y el 26 de
  diciembre de 2026 con los valores de arranque, la clave estable cuando ya
  falta y el cierre al cubrirse), el SBU 2027 que no llegó (una detección
  cualquiera no lo apaga; el borrador avisa aparte; aprobado se cierra), el
  IPC solo de su fuente y con número, el décimo día hábil, la salud por
  episodio, el documento ilegible, lo que llega con el token, pasar a
  borrador (dos claves, rechazar, cambio grande frente al año anterior), las
  transiciones de la bandeja y que nada toque las versiones de G07.
- CI: el vigilante con los archivos de prueba (`tests/fixtures/vigilante`:
  un Registro Oficial sintético en PDF) tres veces, y
  `verificar-vigilante-corrida.sql` comprueba la detección exacta, que no
  se duplica, la copia del PDF, el señuelo y la fuente caída.
- `verify:schema` §8x: el token, quién lee la bandeja y descartar con nota.
- Unitarias: `vigilante.test.ts` (texto, normas, montos, reglas),
  `vigilante-aviso.test.ts` (el aviso, las validaciones, las fuentes) y
  `vigilante-evidencia.test.ts`.

### Anexo RDEP, formulario 107 y Salarios en Línea (G14b, migración `20261013090000`)

Lo que se presenta una vez al año (o por periodo de décimos y de
utilidades), con las nóminas cerradas y el mismo flujo de cuatro ojos de
G14a. El archivo lo arma la Edge Function `compliance-files` con los datos
congelados al calcular (D38); subirlo al portal lo hace la persona.

- **`employee_tax_years`:** por persona y año, el desglose de la proyección
  de gastos personales (SRI-GP: vivienda, salud, educación, alimentación,
  vestimenta y turismo) y lo de antes del sistema con este empleador (lo
  ganado, otros ingresos gravados, el aporte, los décimos, los fondos y lo
  retenido). La guarda RRHH (`save_employee_tax_year`, lo propio otra
  persona, D35). No cambia si la versión más nueva del anexo de ese año
  está aprobada o presentada (una corrección en borrador sí deja). El total
  de gastos de la ficha (G09) es la suma del desglose cuando el desglose
  trae algo (vacío, no lo toca). Cuando la ficha pasa al año siguiente, lo
  de otros empleadores y la proyección del año que termina quedan en su
  fila (un trigger) y el anexo de ese año los lee de ahí; del año en curso
  de la ficha, lo de otros empleadores es el de la ficha. La lee
  `employee_tax_year_detail`.
- **Las reglas del IR, compartidas con la nómina** (G12):
  `ir_exemptions` (tercera edad o discapacidad, la mayor) e
  `ir_personal_expense_rebate` (la rebaja con el tope en canastas por las
  cargas del SRI). Ni la nómina ni el anexo repiten la regla.
- **`rdep_dataset(RUC, año)`:** una fila por persona con cada casilla del
  «Esquema RDEP 2023»:
  - de los roles cerrados del año en ese RUC (`slip_legal_entity`): lo que
    aporta al IESS (el sueldo, las horas, los recargos y los bonos) en
    sueldos, lo gravado que no aporta en sobresueldos, y los décimos, los
    fondos de reserva pagados en el rol, el aporte y lo retenido;
  - lo de la liquidación pagada: los décimos en su casilla, las vacaciones
    como gravadas y el desahucio y las indemnizaciones como «otros ingresos
    que no son renta gravada» (PROBABLE, pregunta 39 de `docs/25` §8);
  - las utilidades y el salario digno pagados ese año;
  - lo de antes del sistema (`employee_tax_years`), en el RUC donde la
    persona empezó el año; el SRI-GP y lo de los otros RUC del negocio
    (como otro empleador) en el RUC donde terminó, que retuvo con el año
    completo; y lo de otros empleadores del año (la ficha si sigue en ese
    año; si no, su fila);
  - el impuesto con la misma tabla, exoneraciones y rebaja de la nómina.

  Bloquea si el RUC no es de la matriz (13 dígitos, termina en 001), si
  falta una nómina cerrada del año en un mes con personal, si alguien tuvo
  meses del año en ese RUC antes de su primer rol sin cargar lo de antes
  del sistema (aunque sea cero), si falta el desglose del SRI-GP de quien
  tiene gastos o no coincide con la proyección de la ficha, si la sucursal
  de la persona en ese RUC no tiene código de establecimiento del SRI (el
  código es por RUC: `sri_establishments.legal_entity_id`, único con el
  código), si un pasaporte pasa de 13 caracteres o si falta un dato
  sensible que el anexo pide (sin decir cuál: la identificación de la
  persona sustituida o un porcentaje de discapacidad bajo el mínimo de la
  tabla). Avisa si lo retenido no cuadra con el impuesto del año. En
  Galápagos, el tope de la rebaja se multiplica por el IPCEG.
- **Salarios en Línea:** `compliance_templates` guarda la primera línea del
  CSV de ejemplo que el contador baja del portal (el encabezado no se
  publica fuera; `save_compliance_template`, contabilidad) y cómo venía
  escrito (`encoding`: UTF-8, con BOM o sin ella, o Windows-1252): el
  archivo sale igual. `mdt_dataset` arma las filas del décimo tercero, del
  décimo cuarto (por región) y de las utilidades:
  - los días y el valor, de los roles cerrados con el RUC y la región de
    cada rol (`mdt_slip_in_scope`) y de las líneas de la liquidación que van
    a ese registro (`mdt_termination_lines`: el RUC y la región del día de
    la salida, y el periodo que dicen sus fechas); las utilidades, de su
    corrida aprobada;
  - la jornada, la del último rol del periodo (en utilidades, la de su
    línea), con aviso si cambió dentro del periodo;
  - si mensualiza, la discapacidad, el género y el tipo de pago
    (acreditación si la ficha tiene cuenta, PROBABLE).

  Bloquea sin el encabezado, sin el género o sin un RUC de 13 dígitos; sin
  el código sectorial si el encabezado trae la columna de ocupación; y si
  el archivo saldría con lo que el sistema no vio: meses del periodo antes
  del sistema, «décimos de meses anteriores», o un décimo acumulado que se
  pagó en otro RUC, otra región u otro periodo (pregunta 45 de `docs/25`
  §8). Esos registros se hacen en el portal con el contador.
- **Las declaraciones nuevas** (`sri_rdep` y los tres registros del
  ministerio) tienen `has_filing`: se calculan por año
  (`compliance_annual_start`: el periodo que termina ese año, con el mes de
  inicio de los parámetros), con la región en el décimo cuarto, y pasan por
  revisar, aprobar, presentar y cerrar como el 103.
- **El archivo:**
  - `compliance_filing_export` (con permiso de nómina, sobre una aprobada o
    presentada) entrega las filas congeladas, el encabezado del portal y el
    nombre; pide un motivo y deja huella (`payroll.filing.exported`);
  - la Edge Function arma el XML del RDEP (validado con el esquema) y lo
    comprime, o el CSV, y guarda su huella SHA-256 y su contenido con
    `compliance_filing_store_file` (solo `service_role`). La huella es la
    de los bytes que se descargan. Una celda con comas, comillas, saltos de
    línea o que empieza con = + - @ no se escribe;
  - recalcular o devolver una declaración borra el archivo guardado (era de
    otros datos), y marcarla presentada exige el archivo de lo aprobado
    (`compliance_kinds.has_file`); un registro del ministerio se presenta
    desde que abre su ventana;
  - presentada, la exportación entrega el archivo guardado tal cual (la
    Edge Function lo comprueba con su huella), aunque después cambien el
    encabezado del portal, el RUC o el armado.
- **Lo sensible:** `compliance_filing_detail` quita de las filas lo de salud
  (la discapacidad, la enfermedad catastrófica, la persona a quien se
  sustituye) a quien no tiene `hr.sensitive`, y leer las filas deja huella
  (`payroll.filing.rows_read`). El archivo sí lo lleva (lo pide la ley) y
  generarlo pide motivo. El 107 no lleva la cédula de la persona
  sustituida. Por REST, el calendario y las declaraciones solo se leen con
  RRHH y Declaraciones encendidos (`compliance_modules_enabled`, que solo
  dice sí o no).
- **El formulario 107:** `tax_certificate` devuelve la fila congelada del
  anexo vigente de cada RUC que le pagó (`rdep_current_filing`: aprobado,
  presentado o cerrado). RRHH o contabilidad, el de cualquiera (queda en la
  bitácora); cada persona, el suyo (ficha ligada a su cuenta).
  `my_tax_certificates` da los años para Mi ficha, de la versión vigente
  (la misma que abre el 107).

Pruebas:
- `verificar-rrhh.sql` §10: cada casilla del anexo con un caso de libro
  (sueldo, sobresueldos, utilidades, décimos, fondos, aporte, gastos,
  base, impuesto y rebaja con las mismas funciones de la nómina), los
  bloqueos, el flujo con motivo y huella, el archivo que solo guarda
  `service_role` y no cambia presentado, y el 107 de la persona y no de la
  caja; §10b: el periodo de lo anual, las filas de Salarios en Línea, el
  encabezado y el género, y los datos del IR propios.
- `tests/unit/archivo-declaracion.test.ts` (el ZIP del RDEP con su huella,
  el CSV, los errores), `rdep-xml.test.ts` (el XML contra el XSD oficial,
  con su huella), `mdt-csv.test.ts` y `zip-anexo.test.ts`.
- e2e `rutas-panel.spec.ts`: las vistas nuevas y los dos 107.

### Calendario de obligaciones y declaraciones (G14a, migración `20261013080000`)

Ninguna entidad (SRI, IESS, Ministerio de Trabajo) tiene una API pública
para esto (`docs/25` §5.5). El sistema calcula las fechas, prepara los
resúmenes, guarda la evidencia y recuerda; presentar, firmar y pagar lo
hacen las personas. Todo detrás de `module_rrhh` y `module_declaraciones`
(apagados por defecto).

- **Parámetros nuevos** (16, G07): las reglas de las fechas.
  - **SRI:** el día del 103 por el noveno dígito del RUC (PROBABLE), los
    contribuyentes especiales, Galápagos, el RDEP por dígito, el 107, la
    proyección de gastos personales y el traslado cuando cae en descanso o
    feriado.
  - **IESS:** el día de pago de la planilla y su traslado (provisional), el
    aviso de entrada y los días hábiles de las novedades.
  - **Ministerio de Trabajo:** los meses para el registro en el SUT, las
    ventanas de registro de los décimos (el D14 por región) y de las
    utilidades, y el plazo del pedido de los décimos.

  La fecha límite del pago de utilidades es de G13.
- **`legal_entities.domicile_region` y `domicile_canton`:** el domicilio
  tributario de cada RUC: Galápagos vence el día 28, y los feriados locales
  mueven los plazos del SRI.
- **`legal_entity_tax_history`:** el régimen (general o RIMPE) y «lleva
  contabilidad» rigen por ejercicio, y `legal_entity_tax_profile(RUC,
  fecha)` da los de cada periodo: cambiar el régimen no rehace el 103 ni las
  utilidades de años pasados.
  - **Desde qué ejercicio:** `save_legal_entity` (G02, redefinida aquí)
    pide desde cuándo rige el cambio (`tax_since`): vacío, el ejercicio de
    hoy (uno futuro se anota en enero, porque el régimen de hoy también lo
    usa la facturación); `always`, una corrección. Un trigger guarda lo
    anterior hasta el 31 de diciembre del año antes.
  - **La primera configuración no deja historia**
    (`legal_entity_tax_first_config`): sin régimen elegido y sin nada del
    103 ni de las utilidades hecho o presentado, vale para todos los
    ejercicios.
  - **Confirmar:** si el cambio pasa el 103 de mensual a semestral (o al
    revés) con declaraciones pendientes, la base pide confirmar diciendo
    cuántas salen del calendario. «Siempre fue así» con historia corrige
    desde el primer ejercicio sin historia y lo dice antes de confirmar.
  - **Con un 103 hecho no se cambia:** pasar de general a RIMPE (o al
    revés) no se anota para un ejercicio con un 103 ya hecho o presentado
    (pregunta 44 de `docs/25` §8); la primera configuración tampoco, si las
    utilidades de G13 ya están aprobadas o pagadas. Después de un cambio, el
    calendario reciente se pone al día (`compliance_resync_recent`).
  - **El dueño corrige la historia** (`save_entity_tax_history`: «hasta el
    ejercicio AAAA rigió tal régimen», o quitar ese tramo), con motivo y en
    la bitácora (`branch.tax_history_saved`); lo pendiente de esos
    ejercicios se recalcula.
  - `entity_keeps_books(RUC, año)` (G13 la define con la ficha del RUC y
    G14a con la historia) la usan las utilidades de G13 y las del
    calendario.
- **`compliance_kinds`:** el catálogo de la ley, el mismo para todos (22
  obligaciones del empleador, con el pedido de décimos de quien ingresa y
  pagar o consignar la liquidación: 15 días para pagarla directo y 15 más
  para consignarla en línea, el parámetro `liquidation_payment_days`; desde
  `20261029258000`, D67, el pago de la compensación del salario digno,
  `dignified_wage_payment`, hasta el 31 de marzo con
  `dignified_wage_payment_deadline`; desde `20261104105000`, D115, el
  formulario 107 de quien sale, `sri_107_exit`, a los `sri_107_exit_days`
  de la salida).
  Cada una dice:
  - la entidad (`sri`, `iess`, `mdt` o `employer`);
  - si es mensual, anual o de un evento;
  - si pide el comprobante para marcarla hecha;
  - si tiene una declaración con cuatro ojos;
  - su base legal.
- **`compliance_settings`:** una fila por negocio, con:
  - `start_on`: desde cuándo el sistema lleva el calendario (D36: lo de
    antes no se inventa; sin fecha no se genera nada);
  - `email_reminders`: si salen los correos.
- **`compliance_obligations`:** cada obligación de cada RUC, con:
  - su periodo, la ventana del ministerio (`opens_on`), la fecha nominal y
    la que rige después del traslado (`due_on`);
  - cómo salió la fecha (`rule`: los parámetros, el dígito y el traslado);
  - el estado (`pending`, `done` o `not_applicable`), con la fecha, la
    referencia, la nota y el comprobante.

  Las de un evento llevan la persona (ingreso, salida, traslado o cambio
  de sueldo) y los datos del evento al crearse (`event`: el sueldo nuevo y
  el anterior, la causa de la salida…), que usa solo la hoja de datos (deja
  huella); el calendario no los manda. `auto_retired` marca el «no aplica»
  que puso el sistema: si vuelve a corresponder, revive. Una clave única
  impide duplicados.
- **`compliance_filings`:** el resumen del 103 y el cuadre de la planilla
  del IESS.
  - **Flujo:** `draft → reviewed → approved → filed → closed`; quien revisó
    no aprueba.
  - **Contenido:** los totales sin datos personales, los bloqueos, los
    avisos, lo declarado según el comprobante y la diferencia, la huella de
    lo que la mueve y la versión.
  - **Presentada ya no cambia** (`compliance_filing_lock`). Una corrección
    es otra versión (`supersedes_id`, con motivo).
  - Las filas por persona (cédula y montos) van en
    `compliance_filing_payloads`, sin policies: solo por RPC.
- **`compliance_receipts` y el bucket privado `compliance-receipts`:**
  - el mismo camino de G10: Edge Function `compliance-files` (con
    `_shared/private-files.ts`), sin ninguna policy en el bucket;
  - el tipo real por los primeros bytes, sin los metadatos de las fotos,
    con huella SHA-256;
  - quedan «en revisión» hasta que el dueño los libera (D30); se abren con
    motivo y huella por 60 s;
  - descartar pide motivo; lo que respalda algo marcado o presentado no se
    descarta, y uno que ya fue evidencia (`used_at`) lo descarta solo el
    dueño;
  - `receipt-cleanup` borra los descartados y las subidas que quedaron a
    medias más de un día, nunca lo que una obligación o declaración usa.
- **RLS:** las tablas se leen con un permiso de nómina para todo el negocio
  y el acuerdo de confidencialidad; nadie escribe por REST, y nada se vacía
  con TRUNCATE (`payroll_no_truncate`).
- **Las fechas** (internas):
  - `is_business_day` y `add_business_days`: sin fines de semana ni los
    feriados nacionales y locales del domicilio;
  - `compliance_shift`: el traslado del SRI (al siguiente día hábil si
    sigue en el mes; si no, al último hábil) y el del IESS;
  - `compliance_window` y `legal_digit_value`: lo que depende del dígito;
  - `compliance_dates`: la fecha de cada obligación con su regla. Los
    parámetros de plazos se leen el día en que se cumple la obligación (el
    siguiente al fin del periodo, o el 1 de enero del año en que vence): un
    calendario nuevo que rige desde enero ya cuenta para lo que vence en
    enero. Si la fecha se movió con una regla de traslado provisional, la
    fecha también es provisional;
  - `holidays_loaded`: sin la lista de feriados de ese año, la fecha avisa
    que puede moverse.
- **El calendario** (internas):
  - **quién tuvo personal** (`entity_has_staff`, `entity_accumulates`): los
    roles dicen qué RUC pagó cada mes y en qué región (copiados en el rol);
    sin rol, la historia de cada persona (`staff_spans`: sus contratos,
    `employee_contracts`, cruzados con su historia de sucursales). Nunca la
    ficha de hoy: un traslado o un reingreso no borra lo que se debe de
    antes (`employee_entity_on` y `employee_branch_on` dan el RUC y la
    sucursal de una fecha);
  - `compliance_sync` genera las obligaciones de un rango. Es idempotente,
    cuenta lo que vence desde `start_on` y solo para los RUC con personal en
    el periodo (lo que vence al empezar el año, con personal ese día). El
    103 es semestral con el RIMPE que regía, y las utilidades y la
    compensación del salario digno (D67) aplican si ese ejercicio llevaba
    contabilidad. También vuelve a calcular los eventos
    del lapso (el RUC o los feriados pudieron llegar después). Lo pendiente
    que ya no corresponde se borra (`compliance_retire`); si tiene un
    comprobante (aunque esté subiendo o descartado) o una declaración, queda
    «no aplica» como retiro del sistema y revive si vuelve a corresponder
    (`compliance_upsert`). Un aviso de cambio de sueldo no se borra nunca
    (solo nace con el cambio), y lo que está en los cuatro ojos no se
    retira solo;
  - `compliance_employee_sync` crea, mueve o retira las obligaciones de cada
    persona: el aviso de entrada, el registro en el SUT y el pedido de
    décimos al ingresar; el aviso de salida, el acta en el SUT y pagar o
    consignar la liquidación al salir (hecho al pagarla); y en un traslado
    a otro RUC dentro del contrato, el aviso de salida en uno y la entrada y
    el registro en el otro (PROBABLE, pregunta 42 de `docs/25` §8). El RUC
    y los feriados de cada evento son los de esa fecha. Conserva lo de los
    contratos anteriores. Si la ficha ya tiene la fecha del aviso, del
    registro o del pedido, la obligación nace hecha; corregir la fecha de
    ingreso la mueve. Las llaman los triggers de `employees`,
    `employee_payroll` y `employee_terminations`; el aviso de cambio de
    sueldo se cuenta desde que rige (`employee_payroll.salary_since`), en
    el RUC de ese día;
  - `compliance_daily` es el job de las 08:00 de Quito: sincroniza y
    despierta los recordatorios.
- **RPC** (con `compliance_guard`: un permiso de nómina para todo el
  negocio, los dos módulos y el acuerdo):
  - **lecturas:** `compliance_overview`, `compliance_calendar` (un año o un
    rango de hasta 400 días; también lo vencido) y
    `compliance_obligation_detail`;
  - **«hecho»:** `compliance_mark_done` guarda la fecha (desde que abre la
    ventana; lo que declara un periodo, después de que termina), la
    referencia, la nota y el comprobante, que es obligatorio en las que lo
    piden. Lo que tiene declaración se da por hecho al presentarla (cuatro
    ojos); presentado por fuera, lo marca contabilidad con una nota. Marcar
    el aviso de entrada o el registro en el SUT llena la fecha de la ficha si
    está vacía. `compliance_set_status` registra «no aplica» o «reabrir»,
    siempre con motivo, y no sobre lo que respalda una declaración en curso
    o presentada;
  - **ajustes** (contabilidad o el dueño): `save_compliance_settings`
    (desde 2018 y hasta hoy; adelantarla lo hace el dueño, y si quita
    obligaciones pendientes pide confirmar diciendo cuántas; genera lo de
    hoy al instante), `save_compliance_entity` (el domicilio de un RUC) y
    `save_entity_tax_history` (la historia del régimen, solo el dueño);
  - **hoja de datos:** `compliance_data_sheet` reúne lo que pide cada aviso
    a mano en el portal, sin datos de más, con la sucursal y el RUC de ese
    día;
  - **comprobantes:** `compliance_receipt_prepare`,
    `compliance_receipt_finalize_authorize`, `compliance_receipt_release`
    (solo el dueño), `compliance_receipt_open` y
    `compliance_receipt_discard`. `compliance_receipt_finalize`,
    `compliance_receipts_to_remove` y `compliance_receipts_mark_removed`
    son solo de `service_role`;
  - **declaraciones:**
    - `compliance_filing_calculate` (RRHH) arma el 103 o el cuadre del IESS
      con las nóminas cerradas del RUC (`compliance_withholding_dataset`,
      `compliance_iess_dataset`). Cada rol cuenta en el RUC que lo pagó
      (copiado en el rol, `slip_legal_entity` de G12). Una nómina sin cerrar
      bloquea si ese mes hubo personal (`compliance_runs_blockers`). Las
      vacaciones de una liquidación y las utilidades pagadas en el periodo
      se avisan (son ingreso gravado). La planilla avisa las novedades del
      mes de cada persona (lo pagado además del sueldo y los días sin
      sueldo, que se registran en el portal del IESS; pregunta 41). Un
      borrador se recalcula con su periodo guardado;
    - `compliance_filing_advance`: revisar, aprobar, presentar (con la
      fecha, el número y el comprobante; liga la obligación si faltaba),
      cerrar, devolver o descartar una corrección en borrador;
    - `compliance_filing_correct`: una corrección del mismo periodo, como
      otra versión. La presentada se ve «reemplazada» recién cuando la
      corrección se presenta;
    - `compliance_filings_list` y `compliance_filing_detail`.
- **Recordatorios** (D37):
  - salen a 7, 3 y 1 días, una sola vez por umbral
    (`compliance_reminders_sent`);
  - van al dueño y a quien tiene nómina para todo el negocio, con la regla
    de D31 (`compliance_reminder_recipients`, `user_covers_tenant`);
  - sale un mensaje por persona (nadie ve el correo de los demás); con que
    salga a alguien, el aviso queda mandado, y el resultado queda en
    `compliance_settings` (`compliance_reminders_record`) para la pantalla,
    que también dice si hay un correo configurado;
  - sin datos personales: el tipo, el RUC, la fecha y cuántas personas;
  - los manda la Edge Function `compliance-reminders`, que despierta
    `jobs_dispatch` (versión G14a) solo si hay algo que avisar
    (`compliance_reminders_pending`, `compliance_reminders_due`,
    `compliance_reminders_mark_sent`).
- Bitácora: `payroll.compliance.*`.

Pruebas:
- `scripts/sql/verificar-rrhh.sql` §9, con RUC sintéticos:
  - **las fechas oficiales:** el RDEP por dígito con sus traslados, el 103
    con un feriado y con un sábado, los especiales y Galápagos, el RIMPE,
    la planilla del IESS que cae en domingo, las ventanas del ministerio por
    dígito y por región, los 3 días término con un feriado, y la fecha
    provisional sin la lista de feriados del año;
  - **sin fecha de inicio no se genera nada** (D36);
  - **los eventos:** ingreso, salida (y su cancelación) y cambio de sueldo;
    «hecho» llena la ficha y la ficha marca «hecho»;
  - **la casilla:** ya hecha no se vuelve a marcar, y reabrir y «no aplica»
    piden motivo;
  - **el calendario del año:** idempotente, sin nada de antes del inicio;
    el cambio a RIMPE y de vuelta;
  - **el comprobante obligatorio;**
  - **el 103 y el cuadre del IESS con cuatro ojos:** la nómina que cambia
    después de calcular; presentada con número y comprobante, que no cambia
    ni se borra (ni por SQL), y su corrección como otra versión;
  - **los recordatorios,** una sola vez por umbral;
  - **quién no ve nada,** por RPC y por REST.
- §9c (el crítico de la revisión): el traslado entre dos RUC (lo de antes
  se queda, el otro no recibe meses sin personal, salida y entrada, la hoja
  de datos de ese día, una corrección desde el ingreso), la región que
  cambia, el reingreso, la primera configuración y el régimen desde el
  ejercicio de hoy, «siempre fue así», la confirmación y la corrección de
  la historia por el dueño, lo retirado que revive (y lo que marca una
  persona, no), el aviso de sueldo que no se borra, las novedades del IESS,
  pagar o consignar, el calendario sin los datos del evento y las fechas
  que faltaban. Cada corrección se comprobó con un mutante.
- `verify:schema` §8r: el inicio lo fija contabilidad, el calendario sale
  con sus obligaciones y un comprobante sube por la función. Además: el
  archivo falso se rechaza, se abre solo liberado por el dueño, con motivo
  y por 60 s, la caja no entra, nadie lista el bucket y el descartado se
  borra. La matriz §4b suma las 49 funciones.
- `tests/unit/declaraciones.test.ts`.
- e2e `rrhh.spec.ts`: la fecha de inicio, el calendario y el pago de
  sueldos marcado hecho; `rutas-panel.spec.ts`: las cuatro vistas y la hoja.

### Liquidaciones, vacaciones y utilidades (G13, migración `20261013070000`)

- **Tablas** (RLS de lectura: RRHH y contabilidad con el acuerdo de
  confidencialidad y el permiso de nómina **para todo el negocio**; nadie
  escribe por REST):
  - `employee_terminations`: la salida de una persona, con la fecha, el
    aviso de la renuncia, la causa (`resignation`, `mutual_agreement`,
    `unjustified_dismissal`, `ineffective_dismissal`, `disability_dismissal`,
    `other`) y su nota, las opciones (décimos del periodo anterior ya
    pagados, vacaciones negadas, remuneración de referencia a mano con nota
    y entre límites), la copia de los datos de la persona, cómo estaban la
    ficha y su cuenta del panel antes (para cancelar), el tiempo de
    servicio, la remuneración de referencia y la mejor, los totales, la
    versión de cada parámetro legal, los avisos, la huella de los datos
    (`inputs_fingerprint`) y el flujo `draft → reviewed → approved → paid`
    (o `cancelled`). Una sola abierta por ficha (en borrador, revisada o
    aprobada, `employee_terminations_open_uidx`); las pagadas y las
    canceladas quedan en la historia;
  - `employee_termination_lines`: un rubro por fila con su fórmula; los
    calculados se reemplazan al recalcular y los manuales (otro ingreso o un
    descuento con la autorización escrita) se conservan;
  - `profit_sharing_runs` y `profit_sharing_lines`: las utilidades de un RUC
    y un ejercicio, con la utilidad líquida y de dónde sale, el 10 % por
    días y el 5 % por cargas, el salario digno con su tope y, por persona,
    los días, las cargas, lo que le toca y la compensación;
  - `employee_payroll.vacations_settled_until`: hasta cuándo las vacaciones
    están al día (lo de antes del sistema);
  - tipo de documento nuevo de G10: `comprobante_finiquito`.
- **Bloqueo** (`g13_lock_guard` y `payroll_no_truncate`):
  - una salida no se borra (se cancela) y solo da los pasos del flujo;
  - fuera del borrador cambian solo el estado y la firma de cada paso (ni
    montos, ni parámetros, ni rubros, ni quién revisó);
  - una pagada o cancelada no cambia;
  - unas utilidades fuera del borrador no se borran;
  - nada se vacía con TRUNCATE.
- **Cálculo** (internas, sin EXECUTE para nadie; los valores salen de G07):
  - `days_360`: la suma de los días comerciales de la nómina
    (`payroll_day_units`: 30 por mes, el 31 no cuenta y febrero completa
    30), así la liquidación y la nómina cuentan igual;
  - `employee_earnings_months`: lo ganado por mes. Sale del rol (cada rol
    vale por sí mismo, con las fechas de ingreso y salida de su copia) o se
    estima con la ficha hasta la fecha de salida. Dice el RUC de cada mes,
    los días sin sueldo y si el mes solo aprovisiona (décimos acumulados);
  - `unpaid_leave_units`: los días sin sueldo de un periodo;
  - `employee_vacation_balance`: por año de servicio, da:
    - los días con derecho: 15, más uno por año desde el sexto (los
      adolescentes, los de su edad);
    - los devengados;
    - los gozados: las novedades de vacaciones, del año más antiguo al más
      nuevo. Con «al día hasta» a mitad de un año, lo gozado después en ese
      año sí se descuenta;
    - su valor: lo ganado / 24. Los años «al día» no necesitan lo ganado.

    `employee_vacation_balance_safe` es la versión para las listas: si
    falta un parámetro, ese saldo sale `unavailable` sin tumbar la lista;
  - `termination_compute`: la liquidación según la causa. Por D34 lleva
    **solo lo propio de la salida**; el último mes va en la nómina de G12.
    - **Rubros:**
      - los décimos acumulados proporcionales **desde su último pago en
        cualquier nómina**, y los del periodo anterior si no vencieron ni se
        pagaron;
      - las vacaciones no gozadas y las proporcionales, con el recargo del
        art. 74 si se negaron;
      - el desahucio: 25 % por año; la fracción de año es un parámetro
        provisional;
      - el despido intempestivo (art. 188);
      - el despido ineficaz: 12 remuneraciones (CT art. 195.3), más la
        indemnización general;
      - el despido de una persona con discapacidad (o de quien mantiene a
        una, desde D114): 18 × la mejor remuneración mensual de todo el
        tiempo de servicio, más la general.
    - **La remuneración de referencia** (desde `20261104100000`, D114): la
      última mejor, la del último mes completo con rol o la del mes de la
      salida (sueldo de la ficha y recargo del eventual,
      `payroll_monthly_remuneration`), la mayor, con una nota (precedente
      de la Corte Nacional, RO Supl. 745, 17-feb-2025); se corrige a mano
      con nota.
    - **Avisos:** lo estimado, el periodo de prueba, el aviso corto o
      faltante de la renuncia, la jubilación patronal, un despido durante la
      maternidad o la lactancia (CT art. 195.1: sería ineficaz), lo que la
      nómina cerrada del mes ya pagó de más y lo que va al formulario 107.
    - **La protección por discapacidad** solo se nombra a quien tiene
      `hr.sensitive`, y queda en la bitácora
      (`termination_sensitive_hint`). Los demás reciben un aviso neutro;
  - `termination_inputs_fingerprint` y `profit_sharing_inputs_fingerprint`:
    la huella de lo que mueve cada cálculo. Mira la ficha, el sueldo, los
    datos de discapacidad, las novedades, el contenido de los roles (no sus
    identificadores, que cambian al recalcular la nómina), las cargas y las
    versiones legales de esas fechas (las utilidades, desde D67, también el
    plazo de la compensación y el estado y la fecha de pago de las corridas
    del ejercicio anterior del mismo RUC). Si cambia, no se revisa, aprueba
    ni paga sin recalcular;
  - `profit_sharing_compute`:
    - los días de cada persona, mes a mes y según el RUC de su rol:
      comerciales, menos las licencias sin sueldo, por la jornada de ese
      mes;
    - el 10 % por días y el 5 % por cargas (por días si nadie tiene cargas,
      PROBABLE);
    - el residuo de centavos, a quien más recibe;
    - la compensación del salario digno, con lo ganado en ese RUC más,
      desde `20261029255000` (D67), las utilidades del ejercicio anterior
      que ese RUC pagó en el año (MDT-2026-087, art. 5 e; la regla «pagado
      en el año» del RDEP), no las de la misma corrida; `sd_components`
      guarda cuánto (`profit_share`) y de qué ejercicio
      (`profit_share_year`). Con compensación, avisa si no consta ese pago y
      el plazo de `dignified_wage_payment_deadline` (31 de marzo, antes que
      las utilidades). Tiene tope: si pasa, se prorratea y cuadra al
      centavo.
- **Flujo** (RPC; cada paso deja huella). **Lo propio lo registra otra
  persona**, también recalcular la salida o quitarle una línea.
  - `save_termination` (`hr.manage` y `payroll.review`): registra la salida
    sin fechas futuras.
    - Valida las opciones y la nota de la causa
      (`termination_options_error`).
    - Pone la ficha como salida, con la retención de
      `employee_record_retention_years`.
    - **Deja sin permisos la cuenta del panel**
      (`termination_lock_account`): suspende la cuenta del personal o
      termina sus roles, como la baja de G04.
    - Calcula. Si una nómina desde el mes de salida está revisada o
      aprobada, hay que devolverla primero. Mover la fecha a través de un
      mes bloqueado no se puede. Si esa nómina ya está cerrada, avisa que le
      pagó de más; queda en los avisos y se descuenta en la liquidación con
      su autorización.
  - `simulate_termination`: la liquidación sin guardar nada (hasta un año
    adelante), con el aviso de la renuncia.
  - `calculate_termination`, `save_termination_line` y
    `delete_termination_line`: solo en borrador.
  - `advance_termination`:
    - revisar (RRHH);
    - aprobar (contabilidad): quien revisó no aprueba, y los cambios legales
      de la fecha de salida deben estar confirmados;
    - pagar: con la fecha y la referencia, sin números de cuenta, y la huella
      se vuelve a mirar;
    - devolver, con motivo.

    Revisar y aprobar piden la huella al día y que esté cerrada la nómina
    que paga los décimos acumulados de la persona.
  - `cancel_termination`: en borrador o revisada. La ficha y su cuenta del
    panel vuelven a como estaban (`termination_unlock_account`).
  - `rehire_employee` (`hr.manage`): quien salió (sin una salida abierta)
    vuelve como activo con una fecha de ingreso después de la salida
    anterior, que queda en la historia.
  - `save_vacation_settlement` (`hr.manage`): «al día hasta».
  - `create_profit_sharing_run`, `calculate_profit_sharing`,
    `advance_profit_sharing_run` y `delete_profit_sharing_run`: el mismo
    flujo con cuatro ojos.
    - Un ejercicio que no ha terminado es una simulación: se calcula, pero
      no se revisa.
    - Aprobar pide los cambios legales del ejercicio confirmados
      (`profit_sharing_param_keys`).
- **Lecturas:**
  - `terminations_overview`: con el plazo del acta en el SUT y si ya está
    subida;
  - `termination_detail`: con `stale`, la nómina del mes, el acta y el
    comprobante de G10, y la cuenta del panel. Trae también las fechas
    límite del acta y de las utilidades, y los avisos legales pendientes;
  - `vacation_balances_overview`: los días, con `hr.view` de la sucursal; el
    valor, solo con permiso de nómina. La fecha, hasta un año antes o
    después;
  - `my_vacation_balance`: lo propio, sin los avisos internos;
  - `profit_sharing_runs_overview` y `profit_sharing_run_detail` (con los
    avisos legales pendientes).
- **Parámetros nuevos** (18):
  - las indemnizaciones por despido ineficaz y por discapacidad;
  - la fracción de año del desahucio y el proporcional del D14
    (provisionales);
  - las vacaciones de adolescentes y la edad que las separa;
  - el recargo del art. 74 y los años de vacaciones acumulables;
  - la jubilación patronal;
  - las fechas límite de los décimos (el D14 por región) y la del pago de
    las utilidades;
  - el tope del salario digno (provisional);
  - los 15 días del acta en el SUT, el aviso de la renuncia y el periodo de
    prueba.

Pruebas:
- `scripts/sql/verificar-rrhh.sql`:
  - **§5, casos de libro:**
    - `docs/25` §5.3: 2.470,25, con cada rubro;
    - desahucio proporcional: 2.500,38;
    - despido ineficaz: 8.254,25;
    - renuncia: 1.024,25;
    - discapacidad: 11.146,25;
    - menos de un año: 120,50; más de 3 años: 6.060,00;
    - la frontera de 3 años: 1.446 / 1.928;
    - el tope de 25 sueldos con las vacaciones al día;
    - un adolescente: 117,82;
    - el saldo de vacaciones: 0 / 15 días = 241,00 / 3,75 días = 60,25;
  - **§6:**
    - registrar la salida: la ficha queda cerrada con su retención;
    - la huella que pide recalcular, los cuatro ojos y el bloqueo;
    - pagar, y cancelar: la ficha vuelve;
    - las utilidades de un RUC de prueba, con su huella y sus cuatro ojos:
      sin contabilidad, 0; con ella, 1.015,87 / 285,71 / 198,42; salario
      digno, 570,20 / 526,00 / 142,55 (desde D67: sin una corrida de 2025
      pagada en 2026, el ingreso no lleva utilidades; antes, 240,29 a una
      sola persona);
  - `verificar-nomina-revision.sql` §6 (D67): el ingreso lleva las
    utilidades de 2025 pagadas en 2026 (7.529,80 y 270,20; con las de la
    misma corrida eran 420,20), sin ellas o pagadas fuera del año da 570,20
    y avisa, el plazo del 31 de marzo y la huella que cambia al pagarlas;
    §6b, la obligación del calendario (vence el 31-mar, solo para el RUC con
    contabilidad, antes que el pago de las utilidades);
  - **§7:** la salida propia, un mes revisado o cerrado, la lista de
    vacaciones con alguien sin parámetros, `hr.view` sin el valor, el saldo
    propio y el REST cerrado a quien no es de nómina;
  - **§8a a §8f (tercera revisión):**
    - **8a:** dar y quitar respeta el alcance; la consola no deja valores a
      medias ni días sin valor; las cédulas del personal, con el acuerdo;
    - **8b:** lo propio también sin ficha del personal, al poner la cédula
      propia en otra ficha, al borrar una línea o recalcular la propia
      salida; sin una cédula conocida, nada (falla cerrada); quién registra
      salidas y el reingreso;
    - **8c:** los décimos desde su último pago (aunque la nómina del pago no
      esté cerrada y aunque cambie la región), las opciones validadas, el
      bloqueo del flujo, la huella por contenido, la fecha que cruza una
      nómina cerrada, los avisos sin datos de salud, la maternidad, la mejor
      remuneración y los días comerciales;
    - **8d:** las utilidades por mes y por RUC (quien se muda reparte sus
      días), con la jornada de cada mes, el salario digno de quien salió, el
      tope exacto y la simulación del año en curso que no avanza;
    - **8e:** la huella de la nómina mira la primera semana completa y lo que
      se imprime; los valores legales y sus avisos, solo los que aplican;
    - **8f:** lo del crítico: un hijo cuenta desde que nace y hay una sola
      pareja, la cuenta de quien sale, el «al día hasta» a mitad de año, los
      avisos legales de una liquidación, el aviso de la renuncia al simular
      y la conservación del acta y del comprobante.
- e2e `rrhh.spec.ts`: simular y registrar una salida, ver su liquidación y
  el acta, y los saldos de vacaciones.

### Nómina mensual (G12, migración `20261013060000`)

- **Tablas** (RLS de lectura: RRHH y contabilidad con el acuerdo de
  confidencialidad y el permiso **para todo el negocio**; cada persona, solo
  su propio rol y solo de nóminas cerradas; nadie escribe por REST):
  - `payroll_runs`: una por mes y negocio (`unique (tenant_id, period)`),
    con su estado `draft → reviewed → approved → closed`, la versión de cada
    parámetro legal usado (`params`: id, valor, si es provisional y desde
    cuándo rige; por región o cantón como `clave@EC-sierra`, y los feriados
    del día siguiente como `holidays@next`), los avisos, lo que impide
    revisarla (`blockers`), la huella de lo que la mueve
    (`inputs_fingerprint`) y quién y cuándo calculó, revisó, aprobó y cerró;
  - `payroll_slips`: el rol de cada persona, con una copia de sus datos al
    calcular (`snapshot`: nombre, identificación, cargo, sucursal, contrato,
    región, empleador, RUC y el `legal_entity_id` que pagó, que lee
    `slip_legal_entity` para las utilidades y las declaraciones aunque la
    sucursal cambie de RUC), los días pagados, lo ganado (base del IESS),
    la base del IR, la retención, los totales, el neto, el costo para el
    empleador, sus avisos y sus `blockers`;
  - `payroll_lines`: un rubro por fila (`concept`, `side` = `income`,
    `deduction` o `employer`), con la cantidad, el valor y la fórmula con
    la que salió;
  - `payroll_adjustments`: bonos, anticipos, descuentos autorizados por
    escrito, multas y faltantes de caja (`shortfall`), y décimos de meses
    que no pasaron por el sistema (`decimos_prior`), solo en borrador y solo
    de quien entra en la nómina;
  - `legal_entities.internal_regulation_approved_on`: la fecha en que el
    ministerio aprobó el reglamento interno de cada RUC (sin ella no hay
    multas ni descuentos de faltantes, CT art. 44). La fija
    `set_internal_regulation` (`hr.manage`).
- **Bloqueo** (`payroll_lock_guard` y `payroll_no_truncate`, triggers):
  fuera del borrador no se insertan, cambian ni borran roles, rubros ni
  ajustes; una nómina que salió del borrador no se borra; una fila no se
  muda de nómina, de rol ni de persona; nada se vacía con TRUNCATE; y una
  cerrada no cambia, ni siquiera por SQL interno (`check_violation`).
- **Mes bloqueado:** `payroll_period_locked(desde, hasta)` reemplaza el de
  G11. Con la nómina del mes revisada, aprobada o cerrada, no se registran ni
  borran marcaciones ni novedades a mano en esas fechas, ni cambia una fecha
  de ingreso que las toque. Marcar desde el panel no depende de la nómina:
  una marcación nueva la vuelve vieja (se devuelve y se recalcula) y una
  abierta impide revisarla; así ninguna hora se pierde.
- **Cálculo** (funciones internas, sin EXECUTE para nadie):
  - **días:** `payroll_day_units` (el mes comercial de 30: el 31 no cuenta
    y el último día de febrero completa hasta 30) y `payroll_paid_units`
    (cada día menos la parte que no paga el empleador: IESS, sin sueldo o la
    parte del IESS de una mixta; la mayor si hay dos novedades ese día; la
    lactancia nunca descuenta, es una jornada más corta);
  - **mínimo legal:** si el sueldo de la ficha es menor que el SBU
    proporcional a la jornada, el rol lo marca y la nómina no se revisa;
    `raise_salaries_to_minimum` (`hr.manage`; con una nómina, también
    `payroll.review`) sube esas fichas al mínimo y recalcula; si el cálculo
    falla, no cambia nada; nadie se sube su propio sueldo (y sin una cédula
    conocida no se usa, D35);
  - **ingresos de la base del IESS:** el sueldo por los días; el recargo
    del contrato eventual u ocasional (provisional); las horas del mes de
    G11 en minutos exactos, con el valor hora = sueldo / (divisor ×
    jornada / horas semanales): suplementarias, de madrugada y
    extraordinarias con sus recargos, y el recargo nocturno sobre las
    ordinarias; y los bonos (todo de G07);
  - **aporte personal** sobre lo ganado;
  - **décimo tercero** = lo ganado / 12 y **décimo cuarto** = SBU ×
    jornada × días / 30 / 12. Mensuales, o acumulados con el pedido escrito
    de la persona: entonces se provisionan y se **pagan en el último mes de
    su periodo** (el D13, de diciembre a noviembre con `d13_period_start_month`;
    el D14, según la región), antes de su fecha límite; ese mes el rol trae
    también la liquidación de la provisión (`d13_settlement` /
    `d14_settlement` = lo pagado − lo provisionado, el gasto del mes; D68):
    - lo provisionado se paga ese mes aunque la persona haya pasado después a
      mensual; el D14, desde el último pago (si cambió la región, los
      calendarios no se cruzan), mirando hasta 12 meses antes del periodo,
      no antes del ingreso;
    - quien sale ese mes no lo cobra en el rol: va en su liquidación (G13),
      con aviso;
    - antes de pagar, las nóminas del periodo deben estar cerradas (si no,
      bloquea); los meses sin nómina en el sistema avisan;
  - **fondos de reserva** desde el mes 13, por los días pagados desde el
    aniversario; en el rol o al IESS según la ficha;
  - **lo patronal:** aporte, IECE y SECAP, y la provisión de vacaciones =
    lo ganado / 24; los días de vacaciones gozadas que paga el empleador van
    en `vacation_taken` (sueldo × días / 30), que sale de esa provisión
    (D68);
  - **costo del empleador** (`employer_cost`, el gasto del mes; D68): lo
    ganado − lo gozado + el gasto del mes de los décimos + los fondos + lo
    patronal;
  - **multas y faltantes de caja:** solo con reglamento interno aprobado y,
    juntos, hasta `fine_cap_pct` de lo ganado (se prorratean si pasan).
- **Retención del IR** (proyección del año trabajado):
  - lo cerrado aquí con su valor real; este mes con lo que de verdad ganó;
    los meses que faltan y los que no pasaron por el sistema con el sueldo
    de la ficha (un bono no se repite); más lo ganado con otros empleadores
    menos su aporte al IESS (`ir_other_income` − `ir_other_iess`, formulario
    107);
  - los datos del IR de la ficha valen para su año (`ir_year`): en otro año
    no se usan y el rol lo avisa;
  - menos las exoneraciones de G07 (tercera edad; discapacidad o sustituto,
    con la tabla provisional); vale la mayor;
  - impuesto con `payroll_income_tax` menos la rebaja de los gastos
    personales con el tope en canastas según las cargas del SRI;
  - lo ya retenido: lo de aquí, lo de otros empleadores
    (`ir_other_withheld`) y, de los meses previos al sistema, lo que este
    empleador debía retener (presunto). Lo que falta se reparte en los meses
    que quedan; quien sale lo liquida en su último mes (si se retuvo de más,
    avisa: lo recupera con el formulario 107);
  - **enero no lleva retención** (desde `20261104100000`, D114; RLRTI art.
    104): el rol de enero da 0 y, si hay impuesto, lo avisa; desde febrero el
    impuesto del año se reparte en los meses que quedan (11 para quien
    trabaja todo el año), y lo presunto de los meses previos al sistema no
    cuenta enero;
  - si otro empleador paga más (`ir_withholding_agent` = false), aquí no se
    retiene (la norma vigente de esa regla está por verificar: pregunta de
    la sección H de `preguntas.md`, D114).
- **Huella** (`payroll_inputs_fingerprint`; de la ficha de nómina mira el
  contenido que mueve el pago, no la hora en que se guardó): las marcaciones y las
  novedades desde 7 días antes del mes, porque la primera semana se cuenta
  completa (con la hora en que se marcó la salida desde el panel), **las
  personas que entran en el mes**
  (sus fichas, sueldos, cargas y datos del IR), los ajustes, los
  reglamentos, lo que se imprime en el rol (la razón social y el RUC, el
  nombre de la sucursal y el cargo), las sucursales (región, RUC y cantón),
  las nóminas de los 12 meses anteriores (el IR y los décimos leen las
  cerradas) y las versiones legales de los días del mes
  (`legal_versions_signature`, solo de los ámbitos que usa el negocio,
  `legal_scope_in_use`; los feriados del día siguiente, solo si una
  marcación pasa la medianoche del último día; desde `20261029250000`, también
  las suspensiones de jornada del año, `work_suspension_days`, D66). Si cambia
  algo después de calcular, la nómina no se revisa, aprueba ni cierra sin
  recalcular. `payroll_params_changed` compara también las claves por región o
  cantón y los feriados del día siguiente.
- **Flujo** (RPC; cada paso deja huella en la bitácora):
  - `create_payroll_run` (`payroll.review`): abre un mes que ya empezó y lo
    calcula; **si el cálculo falla, no queda nada** (no hay borradores
    huérfanos);
  - `calculate_payroll`: solo en borrador, con la fila de la nómina
    bloqueada; guarda los parámetros y la huella; si falta un parámetro
    legal (o la lista de feriados del día siguiente cuando una marcación
    pasa la medianoche del último día) responde `not_configured` con su
    nombre y deja la nómina sin calcular. Avisa Galápagos (IPCEG), el 10 % de
    servicio cobrado en el mes por sucursal (el reparto espera al contador),
    las nóminas anteriores sin cerrar, los cantones sin su lista de feriados
    locales, desde `20261029250000` (F-297) cada sucursal con personal y sin
    cantón cuando su región tiene feriados locales cargados para el mes
    (sus feriados locales se pagarían como días normales; con nada que
    elegir, no avisa), y las marcaciones del mes anterior que llegaron después
    de revisar su nómina. Guarda también la versión de las suspensiones de
    jornada del año si hay una (`work_suspension_days@EC`, D66; sin ella no
    hay suspensiones y no se bloquea); los avisos legales pendientes se leen
    en vivo (`payroll_pending_notices` suma esa clave);
  - `delete_payroll_run`: solo un borrador;
  - `save_payroll_adjustment` y `delete_payroll_adjustment`: con la nómina
    bloqueada y recalculando; si el cálculo falla, el ajuste no queda; nadie
    registra ni borra un ajuste de su propio pago, y lo borrado queda en la
    bitácora (persona, tipo y valor);
  - `advance_payroll_run`: `review` (RRHH: calculada, con roles y sin
    bloqueos), `approve` (contabilidad; **quien revisó no aprueba**) y
    `close` (contabilidad, cuando el mes ya terminó); ninguno avanza si
    cambió algo después de calcular, y `approve` y `close` tampoco con avisos
    legales sin confirmar. `return` vuelve a borrador con motivo (nunca una
    cerrada).
- **Lecturas:** `payroll_runs_overview` (con los RUC y su reglamento),
  `payroll_run_detail` (con `stale`, `below_minimum`, los avisos legales
  pendientes, el nombre de cada parámetro y el de la persona de cada
  ajuste), `payslip_detail` (RRHH y contabilidad, o la persona si está
  cerrada) y `my_payslips`. `payroll_slip_is_own_closed` es la pregunta de sí
  o no que usa la policy de los roles: la persona no puede leer
  `payroll_runs`. Desde D54, `payroll_run_export` (el rol general para el
  contador, con motivo y bitácora; ver su sección). Desde D99 (3-nov, sin
  cambio de esquema; F-299, F-301), la tabla de la nómina muestra también
  `income_total` («Total de ingresos») y el rol impreso, junto a cada rubro
  de horas, su `quantity`: los dos leen el rol de `payroll_slip_json`, como
  el rol general.
- **Ayudantes internos:** `payroll_param_keys`, `payroll_inputs_fingerprint`,
  `legal_versions_signature`, `payroll_params_changed`,
  `payroll_pending_notices` (sobre `legal_pending_notices`, que también usan
  la liquidación y las utilidades: los avisos de esas claves y fechas sin
  confirmar, sin los de una versión ya reemplazada; desde D66 con
  `work_suspension_days`, que no entra en `payroll_param_keys` porque su
  falta no bloquea la nómina), `payroll_read_guard`,
  `payroll_slip_json` y, desde D54, `payroll_slip_month_costs` (el gasto del
  mes del D13, el D14 y los fondos de un rol; la usan el asiento y el rol
  general).
- **No hace todavía:** el reparto del 10 % de servicio (falta que el
  contador confirme que sigue vigente) ni el ajuste de Galápagos con el
  IPCEG (avisa).

Pruebas (`scripts/sql/verificar-rrhh.sql`, como postgres y todo deshecho;
cada regla corregida tiene la prueba que falla si se quita, comprobado con
mutantes):
- **4a:** el mesero de `docs/25` §5.3 (554,30 / 634,45 / 777,27, y cada
  rubro), solo con el SBU (556,94 / 681,13) y con los décimos acumulados
  (476,60 / 681,13);
- **4b:** el IR (68,02; 23,02 con gastos personales; 176,68 con un bono;
  68,03 con lo ganado y retenido por el empleador anterior; 0 si otro
  empleador paga más), el recargo eventual (168,70) y el sueldo bajo el SBU
  que bloquea;
- **4c:** novedades en días comerciales (febrero sin sueldo: 0; del 15 al
  28: 14, aunque haya una novedad duplicada; maternidad mixta: 7,5 días y
  120,50; del 16 al 31 de marzo: 15) y los fondos del mes del aniversario
  con una licencia después (21,41);
- **4d:** el D14 acumulado de la Sierra en julio (482,00) y el D13 en
  noviembre (482,00);
- **4e:** el flujo por las RPC con usuarios simulados (creación atómica,
  parámetros guardados, ajustes, multas, neto negativo, cambios después de
  calcular, mes revisado, cuatro ojos, avisos legales, lo que ve la persona,
  la cerrada que no cambia ni se vacía);
- **4f:** un permiso de nómina de una sola sucursal no abre la nómina;
- **4g:** 20 minutos suplementarios (1,00), la multa con tope (48,20) y sin
  reglamento, los décimos anteriores, la mixta sin porcentaje, la lactancia
  que no descuenta, el D14 de la Costa en febrero, lo acumulado al pasar a
  mensual (200,83 y 40,17), quien sale en el mes de pago y el IR al salir
  con meses cerrados (696,59) y con exoneraciones (0);
- **4h:** el mínimo y «subir al mínimo», el reglamento futuro, la ficha
  cambiada después de revisar, el motivo para devolver, el mes revisado, la
  revisada que no se borra, el aviso legal que frena la aprobación, cerrar
  mayo vuelve vieja junio, la región y un feriado de mitad de mes también,
  el cierre antes de fin de mes, los feriados del 1 de enero, el ajuste sin
  rol y Galápagos;
- **4i:** RRHH de una sucursal sin nómina ni fichas, `hr.view` de una
  sucursal sin lo de la otra, nadie da permisos más allá de su alcance,
  nadie toca lo de su propio pago y «subir al mínimo» sin permiso de
  nómina;
- **4j:** lo del crítico: marcar después de revisar, la huella de quienes
  entran, el ajuste propio y la bitácora de lo borrado, la cédula propia,
  los datos de la ficha con mensaje, el contrato juvenil, la jornada de
  quien ya cumplió 18, el faltante de caja, los meses sin cerrar, el D14 al
  cambiar de región, la lista de feriados locales que falta, el IR de otro
  año, el permiso temporal, la bitácora y corregir un valor legal desde su
  mismo día.
- `verify:schema` §8r: el flujo hasta aprobada con usuarios reales (cuatro
  ojos, la persona no ve su rol antes de cerrar, nadie se liga su propia
  cuenta ni cambia una ligada sin `staff.manage`, la fecha de ingreso no
  entra a un mes revisado), y al final se devuelve y se borra: la suite no
  deja nóminas, y sus fichas quedan como salidas.
- e2e `rrhh.spec.ts`: abrir y calcular un mes, revisarlo, el botón de
  aprobar deshabilitado para quien revisó, el rol general en CSV (D54: con
  motivo, BOM y 55 columnas desde D68, `rol-general-AAAA-MM-revisada.csv`) y
  los roles impresos; desde D99, «Total de ingresos» en la tabla (F-299).

### Horarios, marcaciones y novedades (G11, migración `20261013050000`)

- **Tablas** (RLS de lectura: la propia persona, o con el acuerdo de
  confidencialidad y `hr.view` de su sucursal (si no ve la ficha, no ve sus
  marcaciones), o `hr.manage` o un permiso de nómina para todo el negocio;
  nadie escribe por REST):
  - `work_shifts`: turnos planeados, de hasta 16 h;
  - `time_entries`: marcaciones sin biometría, `panel` (el botón) o
    `manual` (RRHH, con motivo y huella de quién corrigió); una sola
    abierta por persona, de hasta 24 h, y **dos de la misma persona no se
    cruzan** (restricción de exclusión); `clocked_out_at` guarda cuándo se
    marcó la salida desde el panel;
  - `employee_leaves`: vacaciones, permisos, maternidad, paternidad,
    lactancia, enfermedad, calamidad y licencia sin sueldo, con quién paga
    (`empleador`, `iess`, `mixto` con `employer_pct`, `sin_pago`) según el
    tipo (`leave_payers`; el primero es la omisión del formulario y de
    `save_employee_leave`: para la enfermedad, desde `20261029250000`, el
    reparto `iess`, D65) y **sin diagnóstico**.
- **Clasificación** (internas, sin EXECUTE para nadie), por minuto y en
  hora de Ecuador:
  - `classify_interval`: los minutos de UNA marcación sabiendo cuánto se
    trabajó antes ese día y cuánto le queda de jornada ordinaria a la
    semana. Ordinarias hasta esos topes (de ellas, nocturnas las de la franja
    de G07); lo que pasa es suplementario, y de madrugada con otro recargo;
    los días de descanso de la persona, los feriados y las jornadas
    suspendidas por decreto son extraordinarias. El día del turno es el de la
    entrada: una noche que cruza la medianoche es un solo turno;
  - `is_holiday(día, ámbito)`: los feriados nacionales más los locales del
    cantón de la sucursal (`local_holidays`, ámbito `EC-región-cantón`);
  - `is_non_working_day(día, ámbito)` (F-294, D66, migración
    `20261029250000`): `is_holiday` o una jornada suspendida por decreto
    (`work_suspension_days`, G07; sin versión cargada, ninguna). La usan
    `classify_work_hours` y `employee_hours_detail`: lo trabajado ese día
    lleva el recargo del 100 %, como en un feriado (el criterio del
    Ministerio del Trabajo del 1-jul-2026). Los plazos siguen con
    `is_holiday` e `is_business_day` (G14a): una suspensión no los mueve;
  - `classify_work_hours`: una marcación sola (sin el resto del día), para
    pruebas y consultas sueltas;
  - `employee_hours_detail(empleado, desde, hasta)`: las marcaciones de una
    persona en orden, **sumando todas las del día** (un turno partido de
    almuerzo y cena es un solo día) y las de la semana de lunes a domingo
    (también los días de la semana que caen en el mes anterior). Los topes
    salen de G07: la jornada diaria (la eficiente, con `efficient_daily_hours`;
    menos para un adolescente o durante la lactancia) y la semanal (las horas
    pactadas en una jornada parcial; menos para un adolescente). Lo que cae
    fuera de la relación laboral queda sin minutos;
  - `employee_month_hours(empleado, mes)`: las horas para mostrar, los
    **minutos** exactos para pagar (se suman minutos y se redondea una sola
    vez), los avisos (topes de suplementarias al día y a la semana, mirando
    la semana entera aunque empiece el mes anterior; un adolescente que
    trabajó de noche o con horas suplementarias) y lo que impide revisar la
    nómina (`blockers`: marcaciones antes del ingreso, en días de
    vacaciones, licencia o enfermedad, en un permiso sin sueldo, abiertas o
    que se cruzan). Las de después de la salida solo avisan y no se pagan
    (la salida ya se registró). Un cargo de confianza (CT art. 58): todo es
    ordinario;
  - `minutes_to_hours`: minutos a horas con dos decimales.
- **Días de descanso:** `employee_payroll.rest_days` (ISO, por defecto
  sábado y domingo). Un restaurante abre el fin de semana: si alguien
  descansa otros días (horario especial, CT art. 52), su sábado es
  ordinario. `save_employee_rest_days` (`hr.manage`) acepta uno o dos días
  y avisa si no son sábado y domingo o si no son seguidos.
- **Marcar:** `clock_in_out()` abre o cierra la marcación de la propia
  ficha activa con la hora de la base (`now()`); una abierta de más de 24 h
  no se cierra sola (la corrige RRHH) y una que se cruza con otra responde
  `{ok:false}`. `my_clock_status()` dice si hay una abierta y las horas del
  mes (solo lo propio).
- **RRHH** (`hr.manage`, con `rrhh_guard`; **lo que mueve el pago propio lo
  registra otra persona**, `is_own_employee`):
  - `save_time_entry`: marcación a mano o corrección, siempre con motivo,
    dentro de la relación laboral, sin cruzarse con otra y fuera de un mes
    con la nómina ya revisada o cerrada (`payroll_period_locked`; G12 la
    completa);
  - `save_work_shift` / `delete_work_shift`: avisa si quedan más días
    seguidos que `max_consecutive_work_days` (pide autorización del
    Ministerio de Trabajo);
  - `save_employee_leave` / `delete_employee_leave`: dentro de la relación
    laboral y fuera de un mes bloqueado; quién paga depende del tipo
    (vacaciones, paternidad, lactancia y calamidad, el empleador; licencia
    sin sueldo, nadie; maternidad, mixta; permiso, el empleador o nadie;
    enfermedad, el IESS (el reparto, la omisión desde D65), el empleador o
    mixta; sin elegir, el primero de `leave_payers`); dos novedades no se cruzan
    (la lactancia sí, porque es una jornada más corta); una mixta pide la
    parte del empleador (la maternidad toma `maternity_employer_pct`); la
    enfermedad que paga el IESS **se parte sola** (los primeros
    `sick_employer_days` los paga el empleador, como «mixto» con
    `sick_employer_pct` si ese parámetro baja de 100); el documento de respaldo es
    de la misma persona (los de salud piden `hr.sensitive`); avisa si la
    paternidad no tiene los `paternity_leave_days` y, desde
    `20261104100000` (D114), si una enfermedad que deja días al IESS o una
    maternidad empiezan antes de `iess_sick_waiting_months` o
    `iess_maternity_waiting_months` desde la afiliación en este trabajo
    (LSS art. 107: sin esos aportes paga el empleador); borrar deja en la
    bitácora qué se borró.
- **`employee_schedule_overview`:** el mes de una persona (marcaciones con
  sus horas en el contexto del día y la semana, turnos, novedades con la
  parte del empleador, totales con avisos y bloqueos, la parte de la
  maternidad vigente, los días de enfermedad que paga el empleador y su parte
  (`sick_employer_days` y `sick_employer_pct`, desde D65: la etiqueta del
  reparto en el formulario) y quién puede pagar cada tipo), para ella misma o
  para quien puede leer RRHH.

Pruebas:
- `scripts/sql/verificar-rrhh.sql` §3: una noche que cruza la medianoche,
  una jornada de 12 h desde las 14:00, un sábado, el 9 de octubre, la
  jornada de 4 días, el descanso de lunes y martes, un turno partido, una
  semana de 48 h, la semana que cruza el mes, la jornada parcial, un
  adolescente, la lactancia, la suma por minutos, lo que cae fuera de la
  relación o en vacaciones, el tope diario de suplementarias, el cargo de
  confianza, y las novedades por la RPC.
- §3b (segunda revisión): marcaciones que se cruzan, la abierta que bloquea,
  la atascada de más de 24 h y la hora de salida del panel; quién paga cada
  novedad; la lactancia sobre otra novedad; el permiso sin sueldo con
  marcaciones; el documento ajeno; la salida; el tope semanal de un
  adolescente; el aviso semanal (también con la semana que cruza el mes) y
  los feriados locales de Quito.
- `scripts/sql/verificar-nomina-revision.sql` §3 (D65): una enfermedad de 10
  días sin elegir quién paga se reparte (3 días el empleador, 7 el IESS; 23
  días pagados, 369,53) y la pantalla recibe los días; §4 (D66): el 20-nov-2026
  es no laborable para las horas (8 h = 32,13 de extraordinarias) y hábil para
  los plazos, y la nómina guarda la versión y pide confirmarla.
- `verify:schema` §8r: la persona marca y ve su marcación abierta (con su
  propia ficha, sin fechas fijas), RRHH corrige con motivo en un mes que
  ninguna nómina usa, avisos de paternidad y de días seguidos, y la caja no
  ve los horarios.
- e2e `rrhh.spec.ts`: una marcación a mano de 14:00 a 02:00 en RRHH →
  Horarios.

### Documentos del empleado (G10, migración `20261013040000`)

- **Bucket privado `employee-documents`:**
  - PDF, JPEG o PNG de hasta 10 MB;
  - **sin ninguna policy**: nadie lo lista ni lo lee por la API;
  - toda subida y toda apertura pasan por la Edge Function
    `employee-documents`, que pregunta antes a la base con el JWT de quien
    llama.
- **`employee_document_types`:** tipo, sensibilidad (`normal` o `health`),
  base legal y plazo (`termination_5y`, `relationship_3y`, `vacancy_90d`,
  `payroll_7y`: el acta de finiquito y su comprobante se conservan como la
  nómina).
  - Ocho del sistema: contrato, adenda, finiquito, hoja de vida, título,
    certificado médico, discapacidad y otro.
  - Los de salud piden `hr.sensitive` (`document_type_perm`).
  - `save_document_type` crea uno propio, siempre de expediente.
- **`employee_documents`:** la ficha de cada archivo.
  - La ruta no lleva datos personales: `<tenant>/<empleado>/<tipo>/<uuid>`.
  - Guarda la huella SHA-256, el estado (`uploading`, `pending_scan`,
    `clean`, `infected`, `deleted`), la vigencia y la retención legal.
  - Del certificado médico: fechas, días y si el IESS lo validó, **nunca el
    diagnóstico**.
  - RLS: solo metadatos, con el permiso del tipo y el acuerdo de
    confidencialidad.
- **Flujo:**
  - `employee_document_prepare` (como quien llama) arma la fila, y la
    función da una URL firmada para subir;
  - `employee_document_finalize_authorize` permite revisar el archivo, y la
    función mira el tipo real por los primeros bytes, quita los metadatos de
    las fotos (EXIF, XMP, IPTC y textos PNG) y calcula la huella;
  - `employee_document_finalize` (solo `service_role`) lo deja en revisión,
    o lo descarta si el tipo no coincide;
  - `employee_document_release` (solo el dueño, interino hasta el
    antivirus, D30) lo libera con una nota;
  - `employee_document_open` pide un motivo, deja huella
    (`hr.document_opened`) y devuelve la ruta. La función firma 60 segundos
    y responde solo la ruta relativa (`signed_path`).
- **`employee_document_hold`:** la retención legal suspende el borrado.
- **`employee_document_discard`:** descarta un archivo, salvo que tenga
  retención legal.
- **Borrado:**
  - `employee_documents_to_remove` y `employee_documents_mark_removed`
    (solo `service_role`) entregan los descartados y los vencidos. Los plazos
    son parámetros legales provisionales (G07), hasta el reglamento de la
    SPDP: terminación + 5 años, salud + 3 años, pruebas de pago + 7 años y
    vacante + 90 días;
  - los borra `receipt-cleanup`;
  - `jobs_dispatch` (versión G10) la despierta también por ellos.

Pruebas:
- `verify:schema` §8r:
  - la subida por la función;
  - un archivo falso rechazado;
  - el certificado médico sin fechas, rechazado;
  - contabilidad sin `hr.sensitive` no sube salud;
  - no se abre antes de liberar;
  - RRHH no libera; el dueño sí;
  - se abre con motivo y huella (60 s);
  - la caja no abre;
  - nadie lista el bucket ni lo lee directo;
  - la retención frena el descarte.
- `tests/unit/documentos-empleado.test.ts`: los primeros bytes, los
  metadatos del JPEG y del PNG, y la huella.
- e2e `rrhh.spec.ts`: subir un PDF, liberarlo y abrirlo.

### Ficha del empleado (G09, migración `20261013030000`)

- **Tres niveles con RLS distinta:**
  - **`employees`:** el registro del Código del Trabajo (art. 42.7). Lo ve
    quien tiene `hr.view` en esa sucursal o un permiso de nómina, y la
    persona su propia ficha. Se guarda la cédula o el pasaporte, la fecha de
    nacimiento, el estado civil, el cargo, la sucursal, las fechas, la
    dirección y el contacto.
  - **`employee_payroll`:** sueldo, contrato, jornada (con la eficiente),
    décimos y fondos de reserva (mensual o acumulado, con la fecha del pedido
    escrito), IESS y SUT, cargo de confianza, 10 % de servicio, banco con los
    últimos 4 dígitos, y el impuesto a la renta del año `ir_year`: gastos
    personales, lo ganado con otros empleadores, su aporte al IESS y lo que
    ya retuvieron (`ir_other_income`, `ir_other_iess`, `ir_other_withheld`) y
    si este negocio es el agente de retención (`ir_withholding_agent`). Lo
    ven `payroll.review`, `payroll.approve`, `hr.manage` y la propia persona.
  - **`employee_sensitive`:** discapacidad (con porcentaje y si es
    sustituto), enfermedad catastrófica, la cuenta completa y el récord
    policial verificado (solo sí o no, la fecha y quién). **Nadie la lee por
    REST** (sin `select` para `authenticated`): `read_employee_sensitive`
    pide `hr.sensitive` y un motivo, y deja huella (`hr.sensitive_read`).
    Nunca se guarda un diagnóstico. La marca `catastrophic_illness` cubre la
    enfermedad catastrófica, rara o huérfana **del trabajador o de una de sus
    cargas**: es la casilla única del formulario SRI-GP («trabajador o sus
    cargas familiares con discapacidad, enfermedades catastróficas, raras o
    huérfanas») y con ella `ir_personal_expense_rebate` toma el tope de 100
    canastas (`ir_personal_expense_caps`, la fila −1). No se marca carga por
    carga: el SRI pide una sola casilla, y llevarlo por carga sumaría datos
    de salud de terceros (minimización, LOPDP) que `save_employee_dependents`
    borra al reemplazar la lista (F-295; prueba en
    `verificar-nomina-revision.sql` §5).
- **Datos que agregó G14:** `employees.gender` (M o F, lo pide el CSV de
  Salarios en Línea), `employee_payroll.salary_since` (desde cuándo rige el
  sueldo: el aviso al IESS se cuenta desde ahí; «subir al mínimo» pone el
  mes de la nómina) y, en los datos sensibles, la identificación de la
  persona con discapacidad a quien sustituye (`substituted_id_type`,
  `substituted_id`; el anexo RDEP la pide).
- **Los cambios de sucursal con fecha (`employee_branch_history`):** hasta
  qué día estuvo cada persona en cada sucursal, con el RUC y la región que
  la sucursal tenía entonces (la vigente es la de la ficha). Al cambiar de
  sucursal, `save_employee` pide desde cuándo (`branch_since`; vacío, hoy):
  lo anterior queda hasta el día antes, y con la fecha de ingreso es una
  corrección. Un cambio no va antes del último. Si una sucursal pasa a otro
  RUC o cambia de región, quien trabajó en ella estuvo hasta ayer con lo
  anterior (un trigger), y el cambio queda con su fecha en
  `branch_assignment_changes`. Sin policies: solo por RPC. El calendario de
  G14a decide con esto quién tuvo personal en un mes pasado; la nómina
  (G12) usa la sucursal de cada mes y la liquidación (G13) la del día de la
  salida (`employee_branch_on`, `employee_entity_on`). Las reglas del
  traslado (revisión de G14b):
  - a otro RUC rige el día 1 de un mes (la nómina no parte un mes entre dos
    empleadores);
  - no cae en meses con la nómina revisada o cerrada (los roles mandan,
    D39), ni antes de un cambio de RUC o de región de la sucursal nueva;
  - con la misma sucursal y una fecha, corrige la del último traslado
    (`hr.branch_since_corrected` en la bitácora);
  - quien todavía no ingresa corrige su sucursal (vale para todo el
    contrato), y un reingreso va después de la salida anterior.
- **`employee_dependents`:** el parentesco, la fecha y la discapacidad.
  `employee_dependents_count(empleado, fin, fecha)` aplica las dos
  definiciones de la ley (un hijo cuenta desde que nace, sin fechas futuras,
  y hay una sola pareja: cónyuge o conviviente):
  - **utilidades:** cónyuge o conviviente, hijos menores de 18 e hijos con
    discapacidad;
  - **SRI:** además los padres, e hijos hasta el año en que cumplen 21
    (todo ese año y ningún mes del año en que cumplen 22; RLRTI art. 34,
    desde `20261104100000`, D114).
- **Sucursales:**
  - `branches.labor_region` (`sierra`, `amazonia`, `costa`, `insular`):
    `labor_scope(sucursal)` da el ámbito de los parámetros legales (el
    calendario del décimo cuarto; Galápagos tiene su IPCEG);
  - `branches.holiday_canton` (por ejemplo `quito`): con la región forma el
    ámbito de los feriados locales (`holiday_scope`, `EC-sierra-quito`);
  - los cambia `set_branch_labor_region` (`hr.manage`).
- **`job_positions`:** los cargos, con «crear nueva opción»
  (`save_job_position`) y el código sectorial del ministerio (13 dígitos,
  validado en la base): se pone en RRHH → Personal → Cargos
  (`save_job_position` con `id`, con huella), y crear un cargo con un nombre
  que ya existe no le borra el código.
- **`confidentiality_agreements`:**
  - `has_confidentiality()` y `accept_confidentiality()`;
  - la versión vigente está en `app_settings.confidentiality_version`;
  - sin acuerdo, el personal no lee fichas (LOPDP art. 47.10); el dueño es
    el responsable y no firma consigo mismo.
- **Lo propio** (D35): `is_own_employee(ficha)` dice si la ficha es de quien
  está en sesión: ligada a su cuenta o con una de sus cédulas conocidas
  (`my_known_cedulas`: la de su cuenta del personal y la de su perfil,
  `is_own_id_number`). **Falla cerrada:** sin ninguna cédula conocida, toda
  ficha cuenta como propia. Lo que mueve el pago propio (la ficha, las
  cargas, los datos sensibles, las marcaciones a mano, las novedades, los
  ajustes, la salida) lo registra otra persona de RRHH o el dueño; la
  respuesta es la misma (`own_employee_refusal`), salvo que falte la cédula:
  entonces pide registrarla.
- **`save_employee` (`hr.manage`)** valida en la base, con mensajes claros
  (y un `check_violation` inesperado también responde `{ok:false}`):
  - la cédula por módulo 10, el teléfono, el correo, la dirección, las horas
    (hasta la semana legal), el sueldo y los valores del IR (sin
    negativos);
  - el sueldo no menor que el SBU proporcional a la jornada, con el SBU que
    rige **hoy** (al subir en enero, las fichas se actualizan);
  - por debajo de `min_work_age` no; un adolescente, con su edad de hoy, como
    máximo las horas de G07; el contrato juvenil, entre sus edades;
  - la propia ficha no (tampoco una nueva con la propia cédula, ni otra
    ficha a la que se le pone la cédula propia); la cuenta
    ligada debe ser del personal del negocio; **nadie se liga su propia
    cuenta** y cambiar una cuenta ya ligada es de quien administra el
    personal (`staff.manage`);
  - los décimos acumulados piden la fecha del pedido escrito (avisa si no
    cae en los días de G07); pasar de acumulados a mensuales avisa cuándo se
    paga lo provisionado;
  - una fecha de ingreso que toca un mes con la nómina ya revisada o
    cerrada no cambia; una ficha nueva en meses cerrados avisa;
  - el año de los datos del IR lo indica RRHH (guardar otro dato no lo
    cambia).

  La bitácora guarda el cambio de cuenta y el de sueldo, jornada o contrato.
  Devuelve avisos (la cuota de discapacidad, adolescentes). La guarda común
  es `rrhh_guard`: el permiso **para todo el negocio**
  (`has_tenant_permission`), el módulo y el acuerdo.
- **Autoservicio:**
  - `my_employee_record` (lo propio, para descargar);
  - `request_employee_correction` (con el plazo de la LOPDP,
    `data_rights_response_days`);
  - `answer_employee_request` (`hr.manage`).
- **`employees_overview`:** la pantalla según el permiso. El sueldo solo
  llega con permiso de nómina; trae el cantón de cada sucursal, los
  cantones con feriados locales cargados y si quien mira puede registrar
  salidas (`can_terminate`: fichas y nómina).
- **Personal y bitácora** (versiones de G04 y G03 con D31): la ficha del
  personal (`staff_members`) con `hr.view`, `staff.manage` o
  `staff.reset_password` pide el acuerdo, y con `hr.view`, ese permiso para
  todo el negocio; `audit_log_list` no muestra el detalle de RRHH y
  nómina (sueldos, ajustes, motivos) a quien no puede ver esos datos (lo
  sensible, con `hr.sensitive`).
- **Permiso nuevo `hr.manage`** (llevar las fichas), para el rol RRHH.
- **Todo con `module_rrhh`**, apagado por defecto.

Pruebas:
- `verify:schema` §8r:
  - sin el acuerdo no se escribe;
  - la cédula, el SBU que rige hoy, la edad y el pedido de los décimos
    acumulados se validan;
  - ligar la cuenta queda en la bitácora;
  - las cargas salen 2 para utilidades y 4 para el SRI;
  - el gerente (`hr.view`) ve a la persona sin su sueldo;
  - contabilidad ve el sueldo;
  - la caja no ve nada;
  - la salud solo con `hr.sensitive` y con huella;
  - cada quien ve lo suyo;
  - la región cambia el décimo cuarto;
  - cambiar la cuenta ligada sin `staff.manage` no se puede.
- `scripts/sql/verificar-rrhh.sql`: Quito y Galápagos, las cargas con
  edades límite, y en §4i y §4j lo propio, los permisos por sucursal, la
  ficha del personal, la bitácora, el contrato juvenil, la jornada de quien
  ya cumplió 18 y los datos que se validan con mensaje.
- e2e `rrhh.spec.ts`: alta desde el panel, y el décimo cuarto pasa de agosto
  a marzo al cambiar la región.

### Parámetros legales con vigencia (G07, migración `20261013020000`)

- **`legal_parameters`:** el catálogo (110 claves en la base del dueño el 3-nov:
  66 de G07, 4 de conservación de G10, 18 de G13, 17 de las fechas de G14a,
  `dep_vehicle_value_cap` de G15a, `asset_record_retention_years` de G15b,
  `part_time_max_weekly_hours` de `20261027610000` y las dos de abajo). Cada
  una dice qué es, de qué forma (`number`, `percent`, `money`, `table`,
  `dates` o `json`) y qué cálculos afecta. Entre otras: el SBU, las tasas del
  IESS, el IECE y el SECAP, los recargos, las jornadas, los décimos, las
  vacaciones, las indemnizaciones, las utilidades, el salario digno, la
  canasta, la tabla del impuesto a la renta, los feriados nacionales y
  locales, las edades y los topes de depreciación.
- **Claves del frente «La nómina como dice la ley» (30-oct):**
  `work_suspension_days` (migración `20261029250000`, D66): las jornadas
  suspendidas por decreto, nacional (`EC`), una versión por año, con la de
  2026 (2-ene, 26-jun y 20-nov); y `dignified_wage_payment_deadline`
  (`20261029255000`, D67): el plazo de la compensación del salario digno,
  «03-31» del año siguiente al ejercicio, desde 2016. Las dos versiones nacen
  aprobadas y **provisionales** (el texto de los D.E. 249 y 507 no se leyó;
  la fecha del salario digno la fija el acuerdo de cada año), con su base
  legal, su enlace al PDF, su extracto y el aviso a RRHH y contabilidad de
  cada negocio (`legal_param_notices`).
- **Claves del frente «La nómina confirmada con la ley» (4-nov):** desde
  `20261104100000` (D114), la versión 2026 de `work_suspension_days` trae
  también el jueves 30-abr (D.E. 354; sigue provisional por lo trabajado el
  20-nov), `reserve_fund_pct` deja de ser provisional, siete citas se
  corrigieron en su lugar (la anterior queda en `decision_note`) y nacen
  `iess_sick_waiting_months`, `iess_maternity_waiting_months` (provisional),
  `sick_uninsured_employer_pct` y `sick_uninsured_max_months`; desde
  `20261104105000` (D115), `sri_107_exit_days` (30 días, RLRTI art. 96) y la
  cita de `sri_107_deadline` es la LRTI art. 50.
- **`legal_parameter_versions`:**
  - **datos:** valor, ámbito (`EC`, una región como `EC-sierra`, o un
    cantón como `EC-sierra-quito` para los feriados locales), vigencia, base
    legal, enlace, extracto, huella SHA-256 de la evidencia y justificación;
  - **estado:** `draft`, `approved`, `rejected` o `superseded` (reemplazada
    por una corrección desde su mismo día), más la marca `provisional`;
  - **sin cruces:** dos versiones aprobadas de la misma clave y ámbito no se
    cruzan (`exclude using gist`, con `btree_gist`);
  - **lectura:** cualquier sesión la lee, porque la ley es pública; los
    borradores solo los ve el desarrollador.
- **`legal_param(clave, fecha, ámbito)`, `legal_param_full` y `legal_num`:**
  - resuelven de lo particular a lo general (`EC-insular` → `EC`);
  - `legal_num` da un error claro si falta un valor, nunca 0.
- **`platform_admins` e `is_platform_admin()`:**
  - el rol de plataforma (el desarrollador);
  - sin acceso por la API: se carga por SQL controlado.
- **La consola** (`platform_param_draft`, `platform_param_decide` y
  `platform_params_overview`, solo el desarrollador):
  - el valor tecleado debe aparecer en el extracto de la norma, o se
    justifica por escrito (`legal_value_in_text`);
  - desde 2.5 (migración `20261015100000`), aprobar o rechazar pide la
    reautenticación fuerte de los últimos 5 minutos (`recent_strong_auth`:
    contraseña y código de la app más vieja de la cuenta, registrada hace
    más de 24 horas); teclear un borrador no;
  - un cambio de más del 20 % pide confirmar;
  - al aprobar se cierra la versión anterior la víspera y se avisa a cada
    negocio (`legal_param_notices`);
  - un borrador que empieza el **mismo día** que una aprobada la reemplaza
    (queda `superseded`): así se corrige un valor mal escrito o se confirma
    uno provisional desde su primer día. Las nóminas cerradas guardan la
    versión vieja en su copia; las abiertas piden recalcular;
  - aprobar es **todo o nada**: si la versión se cruza con otra, la anterior
    no queda cortada ni reemplazada; y una corrección que termina antes que
    la que reemplaza no se aprueba (dejaría días sin valor, `gap`).
- **`confirm_legal_notice`:** RRHH (`payroll.review`) y contabilidad
  (`payroll.approve`) confirman el aviso (puede ser la misma persona si
  tiene los dos permisos: los cuatro ojos están en la aprobación de la
  nómina). Sin las dos confirmaciones, la nómina del mes no se aprueba ni se
  cierra (G12).
- **Permisos para todo el negocio (D31):**
  - `has_tenant_permission(clave)`: los permisos de RRHH y de nómina
    (`hr.manage`, `hr.sensitive`, `payroll.review`, `payroll.approve`) valen
    para todo el negocio: un rol asignado solo a una sucursal (G03) no los
    abre. `hr.view` sí se usa por sucursal;
  - **nadie da más de lo que tiene, ni en un alcance mayor que el suyo:**
    `holds_permissions_in_scope(claves, sucursal, unidad)` pide cada permiso
    en todas las sucursales del alcance. Con ella, en versiones de G03 y
    G04: `save_role` pide `staff.manage` y los permisos del rol para todo el
    negocio (cambiar un rol cambia lo que pueden todos los que lo tienen);
    `assign_staff_role` y la creación de cuentas
    (`staff_account_authorize`) piden los permisos del rol y `staff.manage`
    en el alcance que se asigna; `grant_temporary_permission` pide el
    permiso en esa sucursal. Solo cuentan los roles permanentes
    (`role_permission_branches`, sin los permisos temporales), y un nodo del
    árbol sin sucursales pide el permiso para todo el negocio;
  - **quitar también respeta el alcance:** `revoke_staff_role`, suspender,
    reactivar o dar de baja una cuenta y cambiarle la contraseña
    (`staff_can_reset`) piden cubrir a esa persona: sus sucursales y sus
    permisos (`covers_staff_member`); `delete_role`, `staff.manage` para
    todo el negocio.
- **Valores de arranque:**
  - son los de `docs/25` §5, verificados el 2026-10-09;
  - lo PROBABLE o DUDOSO entra como `provisional`: el divisor 240, el IECE y
    el SECAP, el 8,33 % de los fondos de reserva, el SBU de 2024 y 2025, la
    tabla del IR 2026 (indexada desde 2025), el IPCEG, los feriados 2026 y
    el feriado local de Quito 2026 (el 7 de diciembre, por la regla de
    traslados);
  - la primera revisión de G11 y G12 agregó 13 claves (la franja nocturna,
    la jornada de lactancia, la parte del empleador en la maternidad y en la
    enfermedad, el recargo de los contratos temporales, las exoneraciones del
    IR, el tope de las multas y los días para pedir los décimos);
  - la segunda agregó 12, para que **ningún valor legal quede escrito en el
    código**: la jornada eficiente, la paternidad, el inicio del periodo del
    D13, los días seguidos sin autorización, la mayoría de edad y la edad
    mínima para trabajar, los feriados locales, la cuota de personas con
    discapacidad (desde cuántos trabajadores y qué porcentaje), el plazo de
    la LOPDP para responder y las edades del contrato juvenil.
- Bitácora: `legal.param_drafted`, `legal.param_approved` (con la versión
  cerrada o la reemplazada), `legal.param_rejected` y
  `legal.notice_confirmed`.

Pruebas:
- `scripts/sql/verificar-rrhh.sql` §1 (en la CI; las comparaciones fallan
  aunque la llamada salga bien por error, con `is distinct from`):
  - la lectura por fecha y por ámbito, y el error cuando falta un valor;
  - el solape rechazado;
  - la consola cerrada a otra persona;
  - la evidencia obligatoria;
  - el cierre de la versión anterior y el aviso;
  - la confirmación de un cambio de más del 20 %;
  - y en §4j, la corrección desde el mismo día.
- `verify:schema` §8q: el admin del negocio recibe `forbidden`. Con el rol
  de plataforma dado por un token local de `service_role`, el valor nuevo
  rige desde su fecha y RRHH confirma el aviso.
- §4i y §4j: nadie da permisos en un alcance mayor que el suyo y el permiso
  temporal de caja se da en la propia sucursal.

### Alertas de caja · anulaciones en efectivo y faltantes repetidos (G05b, migración `20261013010000`)

- **`order_events` guarda una foto del pedido** en cada evento:
  `payment_method`, `total` y `cash_session_id`.
  - Hay un evento nuevo, **`metodo`**: el cambio de forma de pago, con la
    nota `efectivo → transferencia`. Antes no se registraba, y un cobro en
    efectivo pasado a otra forma de pago salía de la caja sin rastro.
  - `log_order_event` ahora también se dispara con `payment_method`.
  - `log_order_delete` guarda la foto.
- **`cash_voids(desde)` (interna):** lo que sale de lo que «debería» haber
  en la caja. Son los pedidos en efectivo:
  - cancelados;
  - marcados reembolsados;
  - borrados;
  - cambiados a otra forma de pago.

  También las devoluciones en caja (`cash_movements.kind = 'refund'`). Los
  eventos de antes de G05b se completan con el pedido.
- **`cash_alerts`:** una alerta abierta por persona y tipo:
  - **`voids`:** N anulaciones en D días;
  - **`shortages`:** N cierres con faltante en D días, aunque cada uno quede
    bajo el umbral de revisión.

  N y D son `cash_alert_count` (3) y `cash_alert_days` (7) en `app_settings`,
  validados en `validate_app_setting` (versión G05b).
  - La abre o la suma `cash_alert_check`, desde tres triggers: el evento del
    pedido, la devolución en caja y el cierre con faltante.
  - Las anulaciones del dueño (`profiles.role = 'admin'`) no abren alerta.
  - RLS: solo `finance.view`.
  - Bitácora: `cash.alert` y `cash.alert_reviewed`.
- **`cash_voids_report(p)` (`finance.view`):** las anulaciones de los
  últimos N días (hasta 180), el resumen por persona y las alertas.
  - **v3** (migración `20261103126000`, revisión visual del 3-nov): cuando
    la cuenta de la persona ya no existe (las de las pruebas, o la del ex
    personal que `hr_anonymize_expired` retira a los 5 años), `person` es
    null en vez de «—» y `person_deleted` es true en las anulaciones, el
    resumen por persona y las alertas; el panel escribe «Cuenta eliminada»
    (o «Sin persona registrada» si la fila no tenía persona) en su idioma,
    con `personText` de `lib/cash-pure.ts`. Lo demás, como la v2. Prueba:
    `verificar-caja-cuenta-eliminada.sql` (sin la migración falla §1).
- **`review_cash_alert(p)` (`finance.view`):** se revisa con una nota; nadie
  revisa su propia alerta, salvo el dueño.
- **Conteo ciego más estricto:**
  - `submit_cash_count` (versión G05b) ya no devuelve al cajero la
    diferencia ni si va a revisión;
  - `my_cash_context` solo da `difference_threshold` al dueño o a
    `finance.view`.
  - Con el umbral y la diferencia a la vista, se podía sacar de a poco bajo
    el umbral sin que nadie lo note.

Pruebas:
- `verify:schema` §8n:
  - el cajero no ve el umbral ni la diferencia;
  - cancelar, cambiar a transferencia y devolver en caja abren su alerta;
  - el faltante también abre alerta;
  - las anulaciones del dueño no abren alerta;
  - el cajero no ve el informe ni lo revisa; el dueño sí.
- `tests/e2e/caja.spec.ts`: el cierre no muestra la diferencia, y el dueño
  ve las alertas, las anulaciones y sus ajustes.

### Integraciones · claves de servicios externos en Vault (migración `20261012230000`)

- **`integration_secrets`:** una fila por proveedor.
  - `anthropic`: la clave de la IA.
  - `email`: el correo de salida. `config` dice el modo (`smtp` con el correo
    propio, o `resend` con un dominio propio), el remitente y el servidor.
  - El valor vive en Vault (`secret_id`). La fila guarda los últimos 4
    caracteres y la última prueba de conexión (`check_ok`, `check_note`,
    `checked_at`).
  - RLS: solo el dueño la lee; nadie escribe por REST.
- **La Edge Function `integrations` guarda y prueba:**
  - valida con `integration_input_error` (interna);
  - prueba la conexión con el proveedor (Anthropic lista modelos, Resend
    revisa el dominio, SMTP inicia sesión);
  - si el proveedor rechaza la clave, no la guarda;
  - si conecta, o si no hubo red, la guarda con `store_integration_secret`
    (solo `service_role`).
  - «Probar conexión» usa `integration_for` y `record_integration_check`
    (solo `service_role`).
- **`remove_integration_secret(provider)` (dueño)** borra el secreto y la
  fila.
- `sri-invoices` lee el correo de salida con `integration_for('email')`; el
  secreto `RESEND_API_KEY` de la función queda como respaldo.
- Bitácora: `integration.secret_set` (el modo y si conectó, nunca el valor) e
  `integration.secret_removed`.

Pruebas:
- `verify:schema` §8p:
  - solo el dueño guarda;
  - el formato se valida;
  - el SMTP local conecta;
  - el panel nunca ve el valor;
  - el cliente no lee ni quita.
- `verify:schema` §8o: la nota de crédito se reenvía por el SMTP configurado.
- `tests/unit/integraciones.test.ts`: las pruebas de conexión y el envío
  SMTP.
- `tests/e2e/integraciones.spec.ts`: el dueño guarda su correo, ve
  «Conectada» y lo quita.

### Facturación electrónica · notas de crédito (H27, migración `20261012220000`)

- **La nota de crédito vive en `electronic_invoices`** con `doc_type = '04'`:
  - `modifies_invoice_id` apunta a la factura que modifica (`on delete set
    null`, porque la factura puede purgarse antes);
  - `modified_number` y `modified_issue_date` son copias congeladas de esa
    factura, y `reason` es el motivo (3 a 300 caracteres);
  - un check exige los tres en toda nota de crédito.
- **`order_id` deja de ser único para todo comprobante:**
  - un índice único parcial lo mantiene único para las facturas (`01`);
  - otro deja una sola nota de crédito por factura (`modifies_invoice_id`).
- **`credit_note_requests`:** las solicitudes que el dueño revisa.
  - Las crea el trigger `orders_credit_note_request` cuando un pedido
    facturado pasa a `cancelada` o su pago a `reembolsada`.
  - Si la factura fue a consumidor final queda `bloqueada`, con la
    explicación (docs/22 §2.4).
  - Si el pedido se reactiva, la solicitud abierta se descarta sola.
  - Solo hay una abierta por factura. RLS: solo el dueño la lee; nadie
    escribe por REST.
- **`issue_credit_note(p)` (dueño):** emite la nota por el total de una
  factura autorizada y con motivo.
  - Rechaza la factura a consumidor final y la segunda nota de una factura.
  - El número (codDoc 04, misma caja y ambiente) y la clave de acceso se
    toman recién aquí: una solicitud descartada no deja huecos.
  - Copia las líneas y las tarifas de la factura, también la del 8 %.
  - La propina no entra: el esquema 1.1.0 de la nota de crédito no la tiene.
- **`dismiss_credit_note_request(id)` (dueño)** descarta una solicitud
  abierta.
- **`sri_issuer_snapshot` (interna)** da los datos del emisor a la fecha.
- **Versión nueva de `invoice_for_signing`**, con el tipo, la factura
  modificada y el motivo.
- Bitácora: `sri.credit_note_prepared` y `sri.credit_note_dismissed`.

Pruebas:
- `verify:schema` §8o: cancelar un pedido facturado, emitir la nota (motivo
  corto rechazado, una sola por factura, nunca a consumidor final), enviarla
  al SRI simulado y recibirla autorizada, con su RIDE y su correo.
- `scripts/sql/verificar-sri.sql`: la solicitud, el bloqueo de consumidor
  final, el descarte al reactivar y la unicidad.
- `tests/unit/sri-xml.test.ts`: el XML valida contra el XSD oficial
  `notaCredito_V1.1.0.xsd`, también firmado.
- `tests/unit/sri-ride.test.ts`: el RIDE dice «NOTA DE CRÉDITO» y trae la
  factura que modifica y el motivo.

### Facturación electrónica · RIDE, correo, conservación y producción (H27, migración `20261012210000`)

- **`electronic_invoices.emailed_at` y `email_note`:** si el correo con el XML
  y el RIDE salió, o por qué no (por ejemplo, «sin proveedor de correo
  (DR25)»).
- **`ride_path`:** el RIDE (PDF) que arma `sri-invoices` al autorizar.
- **Storage:** el cliente lee los archivos de **sus** facturas
  (`invoices_select_own`), con enlaces firmados desde Mis pedidos.
- **`add_billing_to_order(p)` (dueño):** datos de factura para un pedido del
  local.
  - Valida la cédula o el RUC por formato (D23), el nombre y el correo.
  - No cambia un pedido que ya tiene factura: eso se corrige con una nota de
    crédito.
- **Conservación de 7 años** (desde D101, también las de pruebas a su plazo):
  - `invoices_expired(limit)` y `purge_invoice(id)` son solo `service_role`;
  - la Edge Function `receipt-cleanup` borra los archivos de las facturas
    vencidas y después la fila (con `ojo.invoice_purge`, que el
    trigger de conservación respeta);
  - `jobs_dispatch` (versión H27) despierta la limpieza también por ellas.
- **`enable_sri_production(p)` (dueño):** pasa al ambiente 2 solo con:
  - la lista de control completa (`docs/22` §5.3);
  - el nombre del contador que lo aprobó;
  - `PRODUCCION` escrito;
  - una firma vigente;
  - el punto de emisión de la web en producción.
- **Versiones nuevas** de `record_invoice_result` (RIDE y correo),
  `invoice_for_signing` (lo ya hecho y el remitente) y `jobs_dispatch`.
- Bitácora: `sri.billing_added`, `sri.production_enabled` y
  `sri.invoice_purged`.

Pruebas:
- `verify:schema` §8o:
  - el RIDE generado;
  - el correo en Mailpit con los dos adjuntos, y el reenvío;
  - los datos de factura de un pedido del local;
  - producción rechazada sin la lista completa;
  - la clienta abre su RIDE.
- `scripts/sql/verificar-sri.sql`: la purga solo toca lo vencido, con fechas
  simuladas.
- `tests/unit/sri-ride.test.ts`: los campos del Anexo 2, el PDF y el
  transporte del correo.

### Datos del módulo de IA (H21, migración `20261011120000`)

Las tablas de `docs/16` §10, todas con `tenant_id` y RLS de admin con
`tenant_id = current_tenant_id()`; anon no tiene privilegios. **Captura
asistida** (el admin escribe por REST; los CHECK validan): `competitors`
(nombre, red `instagram`/`tiktok`/`youtube`, usuario único por red, `is_own`
para las cuentas propias, `source`, `active`) y `competitor_posts` (enlace
`https://` único, formato, fecha, vistas, likes, comentarios, compartidos,
guardados, texto público y las etiquetas `topic`, `hook_type` y `tone` de las
listas cerradas de `ai/skills/competitor-analysis`). Nunca se guardan datos de
quienes comentan. **Para el lote semanal** (H22 y H23 las escriben; el admin
lee): `marketing_profile` (el «perfil del negocio» de `docs/16`, renombrado
para no confundirlo con `business_profile` de H07; desde D87 con pantalla, solo
lectura por la API y escritura con `update_marketing_profile`), `weekly_briefs`,
`marketing_proposals`, `proposal_scripts`, `purchase_recommendations` y
`ai_runs`. **Cálculos (se leen, no se guardan):** `post_engagement` (interna;
Instagram `likes + 3·comentarios + 0,1·vistas`, TikTok `likes +
3·comentarios + 2·compartidos + 2·guardados + 0,05·vistas`, YouTube `likes +
3·comentarios + 0,05·vistas`), `competitor_board_rows` (interna) y
`mkt_competitor_board(from, to)` (admin): el outlier es engagement mayor que
la media más 2 desviaciones de la misma cuenta en las 8 semanas que terminan en
`to`, y con menos de 5 publicaciones no se decide. `inventory_coverage_rows`
(interna) y `mkt_inventory_coverage(weeks)` (admin): demanda diaria según
`orders.stock_consumed` (lo que cada pedido descontó de verdad), días de
cobertura, cantidad sugerida = demanda × (7 + `purchase_lead_days` +
`purchase_safety_days`) + mínimo − stock, tendencia (últimas 2 semanas frente a
las 2 anteriores, ±15 %), confianza (días con ventas) y platos que lo usan.
Desde F-322 (`20261029220000`) el mínimo es el efectivo (el mayor entre el
manual y la receta × el objetivo de los platos activos), sin insumos archivados
ni platos ocultos.
Claves nuevas de `app_settings`: `ai_weekly_budget_usd` (0–50, un solo lugar
para el tope de la IA; desde `20261015040000`, de 0 a 1,50; desde
`20261015060000` lo acompaña el mensual, `ai_monthly_budget_usd`, de 0 a 6), `purchase_lead_days` (1–30) y
`purchase_safety_days` (0–30); los dos días se editan en Configuración → Operación desde D98
(F-340; antes en Configuración → IA), con los mismos topes y sin migración. Los cálculos exactos con datos de ejemplo se
prueban en la CI con `scripts/sql/verificar-ia-datos.sql`.

### Lote semanal de IA (H22, migración `20261011140000`)

Tres RPC de escritura para el lote (`npm run ai:week`), que entra con la
sesión del admin, nunca con service_role: `ai_log_run(p)` anota cada llamada
al proveedor (paso, modelo, tokens, costo en USD, estado `ok`/`fallido`/`tope`)
apenas ocurre y devuelve lo gastado en la semana; `ai_save_week(p)` guarda en
una transacción el resumen, la evidencia, hasta 5 propuestas y las compras
sugeridas de una semana (exige que empiece en lunes; rehacerla reemplaza solo
las propuestas sin decidir y las compras sin marcar; desde B8.2 las
propuestas reemplazadas se marcan, no se borran); `ai_save_script(p)`
guarda el guion de una propuesta **aprobada**. Las tres son solo de admin por
dentro y devuelven `{ok:false, error, message}` ante cualquier rechazo.

**Decisiones del equipo (H23a, migración `20261011160000`):**
`ai_decide_proposal(id, decision, reason)` pasa una propuesta de `propuesta` a
`aprobada` o `descartada` y de `aprobada` a `publicada` o `descartada`, con
`decided_by`; descartar exige un motivo de 3 a 500 caracteres
(`decline_reason`, que alimenta la retro mensual de las skills) y un estado
que ya cambió responde `invalid_state` (desde B8.2, con el estado `enviada`;
ver «El historial de las propuestas de la IA»). `ai_mark_purchase(id, status)` marca
una compra sugerida como `comprada`, `descartada` o de nuevo `sugerida`.

## Triggers

| Trigger | Tabla | Función | Para qué |
| --- | --- | --- | --- |
| `on_auth_user_strip_metadata` | `auth.users` (BEFORE INSERT y UPDATE de `raw_user_meta_data`) | `strip_auth_user_metadata` | Minimización (H06c, `20261010160000`; desde H16 también las casillas `loyalty_optin` y `promotions_optin`): quita teléfono y cédula de los metadatos antes de escribirlos, también cuando GoTrue los reescribe al confirmar el correo; en el INSERT los deja en una variable de la transacción para el trigger siguiente. Nunca lanza |
| `on_auth_user_created` | `auth.users` (AFTER INSERT) | `handle_new_user` | Crea el perfil **siempre como `cliente`** con el teléfono y la cédula que dejó el trigger anterior, y copia el consentimiento del registro; desde H16, con `module_clientes` encendido, convierte las casillas opcionales en filas de `customer_consents`. Antes limpiaba los metadatos con un UPDATE que GoTrue pisaba (hallazgo de §8b). Nunca hace fallar el registro; desde F-238 (`20261028016000`) crea el perfil con `on conflict (id) do nothing`, así que solo «el perfil ya existe» pasa en silencio y otro error deja un WARNING (lo repara `ensure_my_profile`, salvo un correo que ya está en otro perfil o de más de 254 caracteres, que choca igual) |
| `trg_guard_profile` | `profiles` | `guard_profile` | Impide auto-ascenso (INSERT y UPDATE) y cambio de correo (UPDATE; el INSERT no mira el correo y desde F-238 la API ya no inserta perfiles), valida la cédula por algoritmo y fija `consent_at` con la hora del servidor |
| `trg_order_status_guard` | `orders` | `order_status_guard` | Máquina de estados mínima + stock al cancelar/reactivar y el de la reserva al empezarla en la cocina (4.4; desde D53, también la que no aplazó porque su plato no tenía receta al reservar) |
| `trg_restore_stock_on_delete` | `orders` | `restore_stock_on_delete` | Devuelve stock si se borra un pedido activo |
| `trg_orders_payment_timestamps` | `orders` | `orders_payment_timestamps` | `paid_at` y `payment_verified_at` los fija el servidor al cambiar `payment_status` (H06b); lo que mande el navegador se ignora |
| `trg_orders_state_changed_at` | `orders` (BEFORE UPDATE, después de `trg_orders_staff_guard` por nombre) | `orders_state_changed_at` | 2.3: `state_changed_at` = ahora cuando cambian el estado, el cobro o la forma de pago; si no, se conserva. Solo el dueño la fija a mano; desde D51 (`20261029110000`), fuera de la API: por la API nadie escribe la columna |
| `trg_orders_birth_guard` | `orders` (BEFORE INSERT) | `orders_birth_guard` | D51 (F-265, `20261029110000`): con claims, una reserva con insumos por descontar (`stock_deferred` sin `stock_consumed`) no nace en un estado de cocina (P0001); las sesiones sin claims no pasan por aquí. Desde D118 §1 (`20261104136000`), con Envíos encendido, un domicilio que registra la sesión que llama (`created_by = auth.uid()`) no nace en `motorizado`, `retirada` ni `entregado` (P0001) |
| `trg_log_order_event` | `orders` | `log_order_event` | Auditoría de cambios |
| `trg_log_order_delete` | `orders` | `log_order_delete` | Registra el borrado (`eliminado`) con el total y el tipo; desde H11a ya no guarda el nombre del cliente |
| `trg_orders_clear_delivery` | `orders` (AFTER UPDATE OF `anonymized_at`) | `clear_delivery_on_anonymize` | H15a: cuando el pedido se anonimiza (`anonymize_old_orders`, `delete_my_account`) borra las coordenadas de `order_delivery` y deja zona y celda |
| `trg_orders_delivery_delivered` | `orders` (AFTER UPDATE OF `status`, al pasar a `entregado`) | `mark_delivery_delivered` | H17: fija `order_delivery.delivered_at` de un pedido despachado |
| `trg_customer_consents_guard` | `customer_consents` (BEFORE UPDATE y DELETE) | `customer_consents_guard` | H16: solo se fija `withdrawn_at`, una vez y desde la RPC de retiro; el borrado directo se rechaza y las cascadas pasan |
| `menu_items_tax_guard` | `menu_items` (BEFORE INSERT y UPDATE OF `tax_category`) | `guard_menu_item_tax` | 2.5 (SA-2): por la API, un plato nace en `general` y su categoría de IVA solo cambia con la bandera de `save_menu_item_tax` (reautenticación fuerte y motivo); 42501 si no. Las sesiones directas sin claims (migraciones, SQL Editor, restauración) no pasan por aquí |
| `menu_items_translation_pending` | `menu_items` (BEFORE INSERT y UPDATE OF `description`, `combo_description`, `availability_note`) | `mark_menu_item_translation_pending` | Fila 2.4: por la API, enciende `translation_pending` al crear un plato con esos textos y cuando cambian (aunque llegue `false`); el nombre no cuenta. Las sesiones directas sin claims no pasan por aquí, ni lo que escribe `translation_apply` (B7.1) |
| `menu_items_translation_queue` | `menu_items` (BEFORE INSERT y UPDATE OF los textos que se traducen, `translate_name`, `translations`, `translations_auto` y `archived_at`; corre después del anterior) | `menu_items_translation_queue` | B7.1, solo con el motor `ai` y claims de la API: encola lo que hay que traducir, quita lo automático sin español y fija `translation_pending` |
| `menu_item_components_translation_queue`, `menu_categories_translation_queue` | `menu_item_components` y `menu_categories` (AFTER INSERT y UPDATE OF el nombre y `translations`) | las del mismo nombre | B7.1: encolan el nombre si le falta algún idioma (la categoría, también al renombrarla) |
| `app_settings_translation_engine` | `app_settings` (AFTER INSERT y UPDATE OF `value`, solo `translation_engine`) | `app_settings_translation_engine` | B7.1: al encender la IA encola lo que falta; al apagarla deja de lado lo pendiente |
| `menu_categories_translation_reset` | `menu_categories` (BEFORE UPDATE OF `label`) | `menu_categories_translation_reset` | F-115: al renombrar una categoría quita sus nombres en otros idiomas (eran del nombre viejo), salvo que la misma escritura traiga traducciones |
| `trg_orders_action_guard` | `orders` (BEFORE UPDATE OF `status`, `payment_status`, `payment_method`, `client_ref`, `cancel_kind`, `cancel_reason_code`, `cancelled_by`, `reservation_account_id` y, desde B6.6, `not_picked_up_at`) | `orders_action_guard` | Lo que solo hacen las RPC: cobrar y revertir, cancelar y anular, volver a la cocina (F-46) y «No retirado»; también para el dueño. Desde D52 (`20261030110000`), además, por la API la cocina avanza solo al paso siguiente de su tipo (`order_kitchen_next`; P0001), y desde D118 (`20261104130000`), con Envíos encendido, un domicilio no pasa de «Preparando» a «En camino» (lo da `dispatch_order`; P0001). Solo corre con esas columnas: una columna nueva que controle una RPC se suma aquí |
| `trg_order_items_revision` | `order_items` (AFTER INSERT OR UPDATE, por fila) | `orders_items_revision_bump` | D95 (F-267, `20261030110000`): sube `orders.items_revision` del pedido de la línea (y del de antes, si la línea cambió de pedido); no con lo que es solo dinero (`prepaid`, `unit_price`, `subtotal`) ni con una escritura sin cambios. Sin DELETE |
| `trg_order_adjustments_revision` | `order_adjustments` (AFTER INSERT, por fila) | `orders_items_revision_bump` | D95: un plato rehecho, una cortesía o un plato quitado sube `orders.items_revision` de su pedido |
| `trg_audit_delete_private_<tabla>` | `journal_entries` (manuales), `payroll_runs`, `profit_sharing_runs`, `payroll_adjustments`, `employee_termination_lines` (manuales), `employee_leaves`, `work_shifts`, `journal_source_accounts`, `integration_secrets` (BEFORE DELETE) | `audit_row_delete_private` | F-52 (B6.6): la foto completa en `deleted_rows` y en la bitácora solo la referencia |
| `trg_*_updated_at` | varias | `set_updated_at` | Mantiene `updated_at` |

## Realtime y Storage

- Publicadas en `supabase_realtime`: **`orders` y `order_items`** (RLS también
  aplica a Realtime; desde H33 `RealtimeOrders.tsx` escucha solo `orders`, y
  desde D95 cada cambio de los platos de un pedido reescribe su orden, así
  que también llega por ahí) y,
  desde G03b, **`panel_access_signals`** (cada persona recibe solo su fila;
  `PanelAccessWatcher.tsx`).
- Bucket `payment-receipts`: **privado desde H14** (migración
  `20261011040000`, D17 cerrada): leer exige la policy del admin; el panel
  abre cada comprobante con una **URL firmada de 5 minutos**
  (`signedReceiptUrl` en `lib/services/orders.ts`, `ReceiptLink.tsx`). 5 MB,
  JPEG/PNG/WebP/PDF, subida del público restringida al patrón de ruta y,
  desde F-174, a una ruta que la base reservó con su tope
  (`reserve_receipt_upload`); el pedido guarda la misma referencia canónica
  (`is_receipt_url`) y `receipt_path` / `receiptPathFromUrl` sacan la ruta.
- Bucket `marketing-media` (B8.6, migración `20261026040000`): privado, 50 MB, PNG, WebP, JPEG y
  MP4; el dueño lee la carpeta de su negocio con URL firmada (5 minutos las miniaturas, una hora
  el video). Sube y borra la Edge Function con la clave de servicio y, desde D88, el dueño sube
  el video hecho solo a la ruta `negocio/propuesta/pedido.mp4` que reservó la base
  (`marketing_media_admin_insert` con `ai_media_upload_allowed`).
- Bucket `menu-images` (H05b, migración `20261009220000`): fotos de platos e
  ingredientes, **público para leer por URL**, 2 MB, WebP/JPEG/PNG. Subir,
  listar y borrar solo el admin, y solo con la ruta `platos/<uuid>` o
  `ingredientes/<uuid>`. Sin update: cada foto nueva tiene nombre nuevo y la
  anterior se borra al guardar el formulario.

## Conservación de datos personales (LOPDP, desde la Fase 4)

| Dato | Se conserva | Cómo se retira |
| --- | --- | --- |
| Coordenadas de entrega (`order_delivery.lat/lng/accuracy_m`, H15a) | `contact_retention_days` (90) desde el pedido | Job diario `delivery-coords-daily` y trigger al anonimizar; la zona y la celda se conservan |
| Motorizados desactivados (`delivery_drivers`, H17) | `driver_retention_days` (30, provisional, DR20) desde que se desactivan | Job diario `delivery-drivers-daily`; el despacho queda sin motorizado y con su costo |
| Vínculo de cliente frecuente (`orders.loyalty_member_id`, H16) | `loyalty_window_months` (24) desde el pedido | Job diario `loyalty-unlink-daily` y `anonymize_old_orders`; si se retira el consentimiento, al momento |
| Contacto del pedido: teléfono, dirección, referencia, notas, notas y alergias por ítem, alergias, comprobante | `contact_retention_days` (90) desde que se creó el pedido, **esté cerrado o no** (D63, F-273): uno cobrado que nadie marcó «Entregado» también lo pierde y sigue abierto, con montos, estado y cobro; la cuenta de una reserva abierta cuenta además desde su fecha. Lo que la regla de los abandonados todavía anula sola (nuevo sin cobrar ni comprobante; en la cocina sin cobrar ni anticipo) lo pierde ya anulado, porque esa anulación no toca lo anonimizado. Lo retira la tarea diaria `contact-retention-daily` (`15 8 * * *`, 03:15 de Quito) y también la mensual y «Aplicar ahora»: a lo sumo un día después del plazo (D64, F-274) | `anonymize_expired_contact` (migración `20261029240000`), que llaman `contact_retention_daily` y `run_scheduled_retention` (también por `anonymize_old_orders`: Panel → Datos personales → Aplicar ahora); el comprobante pasa a la cola y se borra del bucket; las alergias de las líneas se vacían ahí mismo, aunque el pedido no tenga la fecha del permiso (F-248, F-272) |
| Reservas: titular, teléfono, notas, nombres de las cuentas y notas y capturas de sus pagos (`reservations.holder_name`, `holder_phone`, `notes`; `reservation_accounts.name`; `reservation_payments.note`, `receipt_url`), 6.1 B | `contact_retention_days` (90) desde la fecha de la reserva (desde F-180, también la que sigue «abierta»); al momento con «Eliminar mi cuenta» | `run_scheduled_retention`, paso c-bis (revisión de 6.1 B, #13): el titular pasa a «Cliente» y cada cuenta a «Cuenta N»; las capturas, a la cola de borrado del bucket; desde F-373 la corrida las cuenta (`retention_runs.reservations_anonymized`). `delete_my_account` (F-180) hace lo mismo con «Cliente eliminado» |
| Motivos escritos a mano de un pedido o una reserva: la nota de sus eventos (F-126), de sus devoluciones (`refund_requests.note`, `decision_note`; `order_refunds.note`), de sus ajustes (`order_adjustments.note`) y el texto de su bitácora (`audit_log.detail` reason, note, decision_note) | Con el contacto del pedido o de la reserva | `anonymize_expired_contact` (el paso c que fue de `run_scheduled_retention`, D63) y `run_scheduled_retention`, paso c-bis (F-183): las notas se borran; en la bitácora, `audit_redact_free_text` deja «[retirado por conservación]» |
| Clientes frecuentes: nombre, huella y 3 últimos dígitos de la cédula (`loyalty_members`), H16 | Hasta que retire el consentimiento o hasta `loyalty_window_months` (24) sin pedidos | F-181: `withdraw_member_consent` («Cliente retirado») y `unlink_old_loyalty`, el job `loyalty-unlink-daily` («Cliente sin actividad»): la cédula pasa a una huella al azar y «000»; queda la prueba del consentimiento en `customer_consents` |
| Pedidos abandonados (nadie los cerró) | En `nueva` sin pagar, 3 días (`abandoned_new_days`; la tarea `unpaid-expiry`, cada 15 minutos, y la corrida mensual). En la cocina, en camino o listos, 7 días (`abandoned_other_days`, en la corrida mensual), solo si no se cobraron y no tienen anticipo aplicado. Las reservas cuentan desde su fecha. Uno cobrado que nadie cerró no se cancela: sigue abierto hasta que una persona lo cierre, pero al plazo pierde su contacto y sus alergias (D63), y cada mañana la tarea `contact-retention-daily` avisa de los cobrados de días pasados sin «Entregado». La conservación no adelanta el retiro del contacto de uno que estas anulaciones todavía alcanzan: no tocan lo anonimizado | `cancel_expired_unpaid` y `run_scheduled_retention` (paso 0) los cancelan (devuelven el stock) y entran en la retención de arriba (H06b, DR39, 4.2) |
| Nombre en pedidos de consumidor final | 90 días | Igual que el contacto (pasa a "Cliente") |
| Facturación: nombre, cédula/RUC, correo y dirección de factura | 7 años (normativa tributaria) | `anonymize_old_orders` |
| Montos, fechas y estados | Sin límite, sin datos personales | — (contabilidad) |
| Bitácora (`audit_log`: quién, por su id, qué acción y sobre qué registro; sin contenidos sensibles) | 5 años (propuesto, `docs/25` §6.4: ninguna norma fija uno) | `purge_old_audit_log` (tarea `audit-log-monthly`, el día 1 de cada mes) |
| Notas de los eventos de un pedido escritas por una persona (`order_events.note` con actor: el motivo de «Otro motivo», el de una devolución) | Como el contacto del pedido (arriba: 90 días desde que se creó, cerrado o no desde D63; F-126) | `anonymize_expired_contact` (antes `run_scheduled_retention`, paso c); las notas del sistema (sin actor) quedan |
| Claves de los topes de intentos (`rate_limits.key`: la IP, el teléfono del pedido, la cuenta del personal) | 1 día | Desde F-184 se guardan como HMAC (`rate_limit_key`, llave `rate_limit_hmac_key` de Vault), nunca en claro; `rate_limit_hit` borra lo de más de un día en una de cada 50 llamadas y `run_scheduled_retention` (paso e-bis) cada mes |
| Salud del personal: discapacidad, enfermedad catastrófica, cuenta bancaria, antecedentes, notas de las novedades, nacimiento y discapacidad de las cargas, fechas de un certificado médico ya borrado | 3 años desde la salida (`health_record_retention_years`) | `hr_anonymize_expired` (8.2), en la conservación mensual |
| Ficha del personal: nombres, cédula, contacto, cuenta del panel, banco, datos del impuesto a la renta, pedidos de corrección o copia | 5 años desde la salida (`employees.retention_until`, `employee_record_retention_years`) | `hr_anonymize_expired`: queda «Persona anonimizada» con `anonymized_at` y ya no se edita; del nacimiento queda el año. Desde F-179 también `staff_members` (sin cédula, teléfono ni correo real) y se borra la cuenta de Auth, con su perfil, roles y sesiones (no la del dueño ni una cuenta activa otra vez) |
| Nómina: roles con la copia de los datos de la persona (`payroll_slips.snapshot`), rubros y ajustes (G12) | 7 años desde el fin del periodo (`payroll_record_retention_years`; normativa tributaria y laboral, PROBABLE, `docs/25` §5.1) | `hr_anonymize_expired`: la copia queda sin nombres ni cédula (`snapshot.anonymized`) y los avisos de la nómina sin texto; los montos, los rubros y las firmas quedan (R6) |
| Liquidaciones (`employee_terminations` con la copia de los datos de la persona y sus rubros) y utilidades (`profit_sharing_*`), G13 | 7 años desde la salida o el fin del ejercicio (como la nómina; PROBABLE, `docs/25` §5.1) | `hr_anonymize_expired`: la copia de los datos y la nota de la causa de la salida |
| Suscripción a los avisos con el teléfono bloqueado (el endpoint y las claves del navegador), 6.9 | Hasta el último aviso del pedido (entregado o cancelado), un 404 o 410 del servicio o 5 fallas; si quedara viva, la conservación mensual | `push_result` y `run_scheduled_retention`: quedan la fila y sus cuentas, sin el endpoint ni las claves |
| Alergias guardadas en la cuenta (`profile_allergens`, 6.5/B6.3; dato de salud, nace apagado) | Finalidad: marcarlas en los pedidos de esa persona, con su autorización expresa. 24 meses sin pedidos ni cambios (propuesto, como los clientes frecuentes; lo confirma el abogado) | Al revocar en Mi cuenta («Borrar mis alergias», en el acto y también apagado), al eliminar la cuenta (cascade) y `run_scheduled_retention` v8 (`retention_runs.allergen_profiles_deleted`) |
| Foto de un borrador de RRHH borrado (`deleted_rows`: nómina, ajuste, utilidades, línea de una salida, ausencia, turno), F-52/B6.6 | Lo que su dato: la de una ausencia, 3 años (`health_record_retention_years`); las demás, 7 (`payroll_record_retention_years`) desde que se borró | `run_scheduled_retention` v9, paso h (si falta un parámetro legal, avisa y sigue) |
| Lo que se le mandó a la IA y lo que volvió (`ai_run_io`, D85): por diseño **sin datos personales** (el tablero sale limpio de `buildPayload` y el del resumen pasa además por `personalDataIn`; en la respuesta, los correos y los números de 7 o más dígitos se tapan; la base rechaza un correo) | 180 días desde que se guardó | `ai_save_run_io` borra lo vencido en cada guardado y la policy ya no lo deja ver al vencer; cae en cascada con su corrida de `ai_runs` |
| Cuenta y perfil | Mientras la cuenta exista | `delete_my_account` desde Mi cuenta |

### RRHH: lo vencido se anonimiza (8.2, migración `20261016180000`)

Con R6 (nunca borrar, dejar registro) lo vencido de RRHH no se borra: se
quitan los datos que identifican a la persona y quedan los montos, las fechas
y las firmas de cada paso. Los plazos son los parámetros legales (G07).

- **`hr_anonymize_expired()`** (sin sesión, revocada a todos): la llama
  `run_scheduled_retention` v5 en su propio bloque (si falla, avisa en
  `automation_notices` y lo de los pedidos sigue) y cuenta lo hecho en
  `retention_runs.hr_anonymized`
  (`{health, employees, slips, terminations, profit_lines}`).
  Configuración → Datos lo muestra.
- **Un documento retenido por un juicio** (`employee_documents.legal_hold`,
  `employee_on_legal_hold`) detiene todo lo de esa persona, como ya detenía
  el borrado de sus archivos (G10).
- **`hr_anonymized_snapshot(p)`**: la copia sin `first_names`,
  `last_names` ni `id_number` («Persona anonimizada»), con
  `anonymized: true`.
- **Los candados** (`payroll_lock_guard` v2, `g13_lock_guard` v2) dejan
  pasar solo ese cambio (la copia, la nota de la causa y los avisos de la
  nómina) y solo dentro de la conservación (`ojo.retention`, que la API no
  puede fijar).
- **`employee_anonymized_guard`**: una ficha anonimizada no cambia, ni su
  nómina, lo sensible, las cargas, los pedidos ni las novedades; en la
  ficha pasa solo el cargo y la sucursal (los cambian otras tablas).

Prueba: `scripts/sql/verificar-rrhh-conservacion.sql`.

Los plazos viven en `lib/legal.ts` (`CONTACT_RETENTION_DAYS`,
`BILLING_RETENTION_YEARS`) y en la política de privacidad. La ejecución es
manual desde el panel y, desde H08, **automática el día 1 de cada mes a las
03:00 de Ecuador** (`cron.schedule('retention-monthly', '0 8 1 * *', …)`,
pg_cron trabaja en UTC). La lógica vive en `run_scheduled_retention()` (sin
`is_admin()`, revocada a todos: solo la llaman el job y el botón) y cada
corrida deja una fila en `retention_runs`; Configuración → Datos la muestra por
`get_retention_status()`. **El contacto de los pedidos, además, cada día**
(D64): la tarea `contact-retention-daily` (03:15 de Quito) corre la misma
regla, `anonymize_expired_contact`, sin fila en `retention_runs` (cada pedido
deja su evento `anonimizado`; la corrida se ve en Configuración →
Automatizaciones). Los comprobantes de `receipt_cleanup_queue` no se
borran desde SQL: el job los encola y el botón «Borrar de Storage» del panel
los borra (la Edge Function programada llega en H26).

### Conservación diaria del contacto (D63, D64; migración `20261029240000`)

F-273: un pedido cobrado que nadie marcó «Entregado» (desde F-246 toda orden
del panel nace «Preparando») guardaba para siempre su contacto y sus
alergias, porque la conservación solo limpiaba lo entregado o cancelado.
F-274: el contacto vencido solo se retiraba el día 1 de cada mes. Y la
cédula de «Cobrar» dejaba de reusar una factura cuando la conservación le
retiraba el contacto al pedido, aunque la factura se conserva 7 años (D64,
respuesta del dueño del 30-oct).

- **`anonymize_expired_contact(p_contact_days, p_source)`** (interna,
  `SECURITY DEFINER`, `search_path = public`, sin EXECUTE para la API): el
  bloque a–c de `run_scheduled_retention` v14, movido. Elige los pedidos sin
  `anonymized_at` creados hace más de `p_contact_days` días que estén
  cerrados o, si siguen abiertos, cuya fecha de venta (`order_sale_at`: la de
  la reserva, o la del pedido) también pasó el plazo: la cuenta de una
  reserva abierta conserva su contacto y sus alergias hasta su fecha más el
  plazo (se reserva hasta con 90 días y la fecha se puede mover). De los
  abiertos deja los que la regla de los abandonados todavía anula sola: un
  pedido nuevo sin cobrar ni comprobante fuera de una reserva
  (`cancel_expired_unpaid`) y uno en la cocina sin cobrar ni anticipo (el
  paso 0). Esas anulaciones no tocan lo anonimizado: si la conservación se
  adelantara, el pedido quedaría abierto para siempre con su stock; así se
  anula y pierde el contacto ya cancelado (en la corrida mensual, en la
  misma corrida). De esos pedidos encola el comprobante, retira el contacto
  (el nombre pasa a «Cliente» salvo factura), vacía las notas **y las
  alergias** de las líneas (también sin fecha de permiso: F-248, F-272), los
  motivos escritos a mano y el texto libre de la bitácora, y deja el evento
  `anonimizado`. Valida el plazo antes de usarlo (menos de 30 días: `22023`).
  Devuelve `{contact_anonymized, receipts_queued}`.
- **`run_scheduled_retention` v15:** la v14 con el bloque a–c reemplazado por
  la llamada; los conteos de `retention_runs` salen de su respuesta.
- **`contact_retention_daily()`** (interna, la tarea `contact-retention-daily`,
  `15 8 * * *`, legal y sin pausa): lee `contact_retention_days` (90 por
  omisión); si fuera menor que 30, avisa y no retira nada. Antes de limpiar
  deja en `automation_notices`, por negocio y una vez cada 20 horas, cuántos
  pedidos cobrados de días pasados (en Quito; la reserva, desde su fecha)
  nadie marcó «Entregado», cuenten o no ya anonimizados. Después corre
  `anonymize_expired_contact` en su propio bloque: si falla, avisa y
  devuelve `internal_error`. Devuelve `{ok, contact_anonymized,
  receipts_queued, paid_open_notified}`.
- **`billing_buyer_lookup` v2:** reusa la factura mientras se conserva
  (`billing_retention_years`), aunque el pedido ya no tenga contacto, y si
  esa identificación no facturó aquí, el nombre y el correo de la cuenta de
  cliente que la tiene (índice `profiles_cedula_lookup_idx`); detalle en
  «Los datos de la factura por la cédula, al cobrar».
- **`automation_catalog` v12:** la fila de la tarea, después de
  `retention-monthly`.

Quedan los montos, las fechas, el estado y el cobro: nada impide marcar
«Entregado» o cancelar a mano un pedido anonimizado (ningún guarda ni RPC
de cierre mira `anonymized_at`; solo las anulaciones automáticas de los
abandonados lo miran, y por eso lo que ellas alcanzan espera), y «Agregar
platos» ya no se le ofrece (`order_items_blocker`, F-247). Pruebas:
`verificar-pedidos-vencidos.sql` §7 y §8, `verificar-datos-por-cedula.sql`
§3 y §5 y `conservacion-diaria.test.ts` (cada función es la anterior con su
cambio, y nada más; y la regla de quién espera, la misma que la de las
anulaciones). Datos personales cuenta «con contacto por retirar» con la
fecha de venta de la regla (`expiredContactOr` de `lib/retention-pure.ts`):
lo que retira «Aplicar ahora», que antes anula los abandonados.

## Invariantes

1. Precios, estados y dueño del pedido los escriben **solo** `create_order` y las RPC; por la API, desde D51, solo se cambia el estado (`status`), también el dueño.
2. `inventory_items.quantity` nunca es negativo (constraint).
3. `stock_consumed` + `stock_restored_at` son la verdad de lo reservado; no se editan a mano.
4. `purchases.total` es generada; `menu_categories` debe contener la categoría antes de insertar un plato.
5. RLS activo en toda tabla nueva; toda FK con índice; todo texto público con longitud máxima.
6. Cambios de esquema solo por migración en `supabase/migrations/`.
7. **Ningún dato de salud sin autorización:** `allergy_notes` exige
   `health_consent_at` (constraint) y `create_order` rechaza alergias sin
   `health_consent`.
8. **La fecha del consentimiento la decide el servidor** (`now()` en
   `create_order`, `handle_new_user` y `guard_profile`), nunca el navegador.
9. **Una policy de lectura que deja de ver filas también frena los UPDATE**
   que las sacan de su alcance: Postgres revisa la fila nueva contra ella.
   Por eso toda regla de «lo que ve el personal» que dependa del estado
   tiene que seguir viendo lo que el personal acaba de cambiar (2.3:
   `state_changed_at`), y se prueba cambiando un pedido de días anteriores
   (`verify:schema` §8z).
10. **Toda vista de `public` solo se lee** (B6.6, F-92): en Supabase nace con
    INSERT, UPDATE y DELETE para `anon` y `authenticated`, y una vista simple
    es actualizable con los permisos de su dueño, sin las policies de sus
    tablas. Se crea con `revoke all … from public, anon, authenticated` y
    `grant select` a quien la lee; `verificar-privilegios.mjs` lo comprueba.
