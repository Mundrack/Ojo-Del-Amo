# 39 · Bloque 3 de la fase 2 · Diseño técnico

SRI automático e inmediato, Gerencia → Facturación electrónica, cobro con
comprobante, R35 y cancelar/corregir pedidos. Base: `main` en `eb2490a` (PR #90).
Escrito el 2026-10-15 para que otro agente lo implemente sin volver a investigar.
Las rutas son relativas al repo. «vigente» = el cuerpo de la migración más
reciente que redefine la función.

> **Estado al 15-oct (pausa):**
> - **P1** está hecha y revisada en `fase/sri-inmediato` (`bb79bba`).
> - **P2** está hecha en `fase/cobro-con-huella` (`ebd26e1`), con su revisión pendiente de corregir.
> - **P3 a P6** están sin empezar.
>
> Las dos ramas cambiaron algunos detalles respecto de este diseño, y cada una los anota en el `docs/10` de su rama. Por ejemplo, la exención de la semilla: hacen falta la marca, el dueño y un `created_at` nuevo en el mismo cambio. Los nombres de las secciones de `verify:schema` también pueden diferir: «§8w» ya existe.
>
> Ante una diferencia, **manda el código de esas ramas**. La §5 manda sobre todo lo anterior.

---

## 1. Estado actual y huecos

**SRI**
1. `prepare_invoice(uuid)`: el cuerpo vigente está en `20261013120000_g16b_asientos_automaticos.sql:98`. Solo la ejecuta `is_admin()` o una transacción marcada con `ojo.invoice_auto`. Las líneas salen de `order_tax_lines` (vigente en `20261013200000_h28`). El tope de consumidor final (`sri_issuer_settings.final_consumer_cap`) se compara con subtotal + IVA + propina. Los rechazos `P0001` vuelven como `invalid_state`.
2. `orders_auto_invoice()` (`20261012200000_h26_sri_envio.sql:295`) es un constraint trigger diferido (`trg_orders_auto_invoice`, AFTER INSERT/UPDATE OF `payment_status`). **Hueco:** solo factura cuando `billing_type = 'factura'`, así que la venta a consumidor final nunca se factura sola. Cuando falla, solo hace `raise warning` y no queda nada a la vista. **Tampoco despacha**: espera al reloj.
3. El reloj es `sri-dispatch` con `*/5 * * * *` (H26:222), que llama a `jobs_dispatch('sri-invoices')`. El cuerpo vigente de `jobs_dispatch` está en `20261013230000_h24:293`: hace `net.http_post` con `jobs_base_url` y `jobs_dispatch_token` de Vault, y sin esos secretos no hace nada (así pasa en local). En `automation_catalog()` (`20261015100000_automatizaciones.sql:82`) la tarea es `legal`, no se pausa y es `fixed`; la lee `EVERY_N_MINUTES` en `lib/automations-pure.ts:45`.
4. `sri_retry_delay` (H26:38) espera 1, 2, 4… minutos hasta 360. Su gemela es `retryDelayMinutes` en `supabase/functions/sri-invoices/soap.ts:144` (MAX 360).
5. `sri_due_invoices` (H26:152) arma la cola sin reservar las filas. **Hueco:** si el reloj, un envío manual y un despacho inmediato corren a la vez, la misma factura se firma y se manda dos veces (el XML firmado se sobrescribe y sale correo doble).
6. `record_invoice_result`: el cuerpo vigente está en `20261012210000_h27_sri_ride_y_produccion.sql:184`. **Hueco:** no es monotónico, y un intento tardío puede pasar una factura `autorizada` a `firmada`. Los intentos quedan en `electronic_invoice_attempts (at, service, outcome, messages)`, sin origen ni actor.
7. `sri_send_authorize(uuid)` (H26:50) es solo del dueño. La Edge Function `supabase/functions/sri-invoices/index.ts` la usa para `send`, `resend` y `process_queue` (con un id cero para la cola, l.398–424). La cola sale de `sri_due_invoices` (l.428). Contra el SRI simulado (`sri-simulado/index.ts`) se elige el escenario por el nombre del comprador («SRI CAIDO», «SRI DEVUELVE»).
8. Las notas de crédito están en `20261012220000_h27_notas_de_credito.sql`. Solo se emite una por factura, por el total (índice `electronic_invoices_one_credit_note_uidx`, l.48). `credit_note_requests` las crea el trigger `orders_credit_note_request` (l.83) al cancelar o reembolsar, y queda `bloqueada` si la factura fue a consumidor final. `issue_credit_note` y `dismiss_credit_note_request` son solo del dueño.
9. RLS de `electronic_invoices`, `_lines`, `_attempts`, `credit_note_requests` y del bucket `invoices`: el dueño, y el cliente sus propias facturas. **No hay permisos «ver facturas» ni «enviar facturas»**, y nada separa a quien cobra de quien envía.
10. En pantalla, Configuración → Facturación (`app/admin/(panel)/configuracion/facturacion/page.tsx`) muestra `CreditNotesCard` y `InvoicesCard` (`components/admin/config/billing/`, con las últimas 20, leídas en `lib/sri.ts`). En Órdenes, «Facturar» está en `components/admin/order-card/OrderCardActions.tsx:123` → `OrderInvoiceDialog`/`OrderInvoiceForm` → `add_billing_to_order` (dueño, H27 l.38) + `prepare_invoice` + `sendInvoice`.

**Cobro, reversión y cancelación**

11. «Cobrar», «Verificar pago» y «Revertir pago» (`OrderCardActions.tsx:79-101`) son un **PATCH directo**: `setOrderPaid` en `lib/services/order-admin.ts`, a través de `lib/order-flow/use-order-card.ts`. La única regla la pone `orders_staff_guard` (G03, `20261012150100:299`): el personal necesita `payments.confirm` y **el dueño no pasa por el guardián**. **Hueco:** se revierte sin motivo, aunque el pedido tenga factura. Se cobra sin elegir el comprobante, y a consumidor final por más de 50 USD la factura falla en silencio.
12. «Cancelar» (`OrderCardActions.tsx:114`, `updateOrderStatus`) es otro PATCH, permitido **en cualquier estado** y sin motivo. `order_status_guard` (vigente en `20261013180000_h34:485`) devuelve todo el stock (`inventory_apply … 'devolucion'`) aunque la comida ya se haya cocinado.
13. `orders_cash_session` (G05 l.126; desde `20261015090000` el disparador se llama `trg_orders_turno_de_caja`) pone `cash_session_id` y lo quita cuando el pago deja de ser `pagada`. `cash_expected` (G05 l.171) es fondo + `sum(o.total)` de lo `pagada` del turno ± movimientos (el `refund` resta). Solo se usa al contar o cerrar el turno: un turno cerrado guarda `expected_cash`.
14. `log_order_event` (vigente en `20261013010000_g05b:34`) registra `estado`, `pago` y `metodo`, y guarda en cada evento la forma de pago, el total y el turno. `order_events.event` es texto libre de hasta 40 caracteres y no tiene columna de motivo. `cash_voids` y `cash_alerts` (G05b) cuentan las anulaciones en efectivo.
15. El inventario está en H34: `inventory_movements.kind` tiene un CHECK con `compra, venta, ajuste, merma, devolucion, apertura`. `inventory_apply` es la única puerta. `adjust_stock` hace la merma manual, sin pedido. `acct_inventory_day_target` (H34:1209) suma `venta, merma, ajuste, devolucion` al costo de ventas.
16. Contabilidad: `acct_order_target` (G16b:551). Si el pedido está pagado, va al debe la forma de pago y al haber las ventas y el IVA, que salen de la factura autorizada de producción o de `order_tax_lines`. Si está cobrado y cancelado, va a `customer_refunds_payable`. Si está `reembolsada` en efectivo con el turno ya cerrado, va caja contra valores por devolver; si no, se revierte. **Hueco:** a consumidor final, una factura autorizada que se cancela revierte el IVA de los libros aunque el comprobante siga vigente ante el SRI. El rol `sales_returns` existe y no se usa. El motor detecta los cambios por `order_events` y `electronic_invoices` (`acct_generate_core`, H34:1354-1384).
17. Finanzas: `daily_points` (`20261009210000`) y `finance_*` (H35, `20261013190000`) suman `orders.total` con `status <> 'cancelada'`. Las mermas salen de `inventory_movements.kind = 'merma'`.
18. Permisos: el catálogo está en `permissions` (G03 l.30, más `orders.history` en `20261015080000:48`), con 31 claves que `tests/unit/roles-y-permisos.test.ts:95` espera. Las etiquetas son `admin.permissions.keys.<grupo>.<nombre>` y las áreas `admin.permissions.areas.*`. Las pestañas están en `lib/gerencia-sections.ts` y `lib/panel-sections-pure.ts:68`. `has_tenant_permission(key)` está en `20261013020000_g07:152`.
19. Reautenticación: `recent_strong_auth(300)` (`20261015100000:221`) exige `aal2` + contraseña + **TOTP de la app más vieja, con más de 24 h**. En el panel, `lib/services/strong-auth.ts` (cliente aislado en memoria) y `StrongAuthDialog`. Sirve para el dueño, no para un gerente sin app autenticadora.
20. La semilla de demostración (`lib/demo/order-payload.ts`, `finalPatch`) fija estado y cobro **por PATCH como dueño**. Sus pedidos se reconocen por `client_ref` entre `de300000-d3a0-4000-8000-000000000000` y `…ffffffffffff` (`20261015110000:469`). **Retirada el 28-oct (F-18, migración `20261028017000`):** la base ya no exime esos pedidos y el sembrador salió del repo; lo reemplaza `demo:operacion`.
21. Pruebas: `verify:schema` §8o (`scripts/verificar-esquema.mjs:7721`, SRI con el simulado), §8l (roles), §8n (caja) y §8z (Órdenes), donde unos 12 casos cobran o cancelan por PATCH (l.3237, 7147-7164, 7470-7482, 7572-7591, 8207, 8505, 11222-11350, 11540). También `scripts/sql/verificar-sri.sql`, `verificar-contabilidad.sql`, `verificar-inventario.sql` y `verificar-automatizaciones.sql` (§3 compara el catálogo con `cron.job`). En e2e: `facturacion.spec.ts` (solo la firma), `caja.spec.ts` y `ordenes.spec.ts:286`, que revierte un cobro con el botón.

---

## 2. Decisiones técnicas

**D-a · Envío inmediato: el trigger diferido + pg_net, y el reloj de respaldo.**
`orders_auto_invoice` v2 corre al final de la transacción del cobro y numera con `prepare_invoice`. Si sale bien, llama a `sri_dispatch_now()`, que es `jobs_dispatch('sri-invoices')` una sola vez por transacción (con el GUC local `ojo.sri_dispatched`).
- `net.http_post` solo encola una fila en `net.http_request_queue` dentro de la transacción: el worker de pg_net la manda **después del commit**, en 1 o 2 s. Si el cobro se revierte, no sale nada. Ninguna llamada HTTP queda dentro del cobro.
- Se descarta «cola + cron» sola, porque deja hasta 60 s de atraso con la regla de transmisión inmediata. También que el navegador llame a la función: el cajero no puede enviar (SoD) y la pestaña se puede cerrar.
- El reloj pasa a `*/1 * * * *` y sigue de respaldo. Se usa `*/1` para no tocar el parser `EVERY_N_MINUTES`. Se cambia con `cron.alter_job(jobid, schedule)` si existe, para no perder `active`.
- La espera entre reintentos queda en `least(2^(n-1), 15)` minutos.
- **Reserva de filas:** `sri_claim_invoices(p_limit, p_ids, p_force)` (solo `service_role`) hace `update … set claimed_until = now() + 2 min` sobre un `select … for update skip locked`. La Edge Function procesa solo lo que reservó.
- `record_invoice_result` v3 es monotónico (nunca sale de `autorizada` ni de `anulada`) y libera la reserva al terminar.
- **En local no hay firma ni secretos de Vault.** `jobs_dispatch` no hace nada y la factura queda `pendiente`. La suite sigue llamando a la Edge Function (como hoy) y `verificar-sri.sql` comprueba que el cobro encoló la petición en `net.http_request_queue`. Opcional: `ci:local` siembra `jobs_base_url = http://kong:8000/functions/v1` y el token, para que la e2e vea «Autorizada» sin tocar nada.
- **Sin firma vigente** (producción, hasta la fila 9.4), la factura queda en cola como un corte (`transient`) y aparece «Por enviar» en rojo.

**D-b · «Venta cobrada sin comprobante» es una fila, no un cálculo.**
- Tabla `uninvoiced_sales`, una por pedido. Columnas: `order_id` (PK, FK on delete cascade), `tenant_id`, `branch_id`, `error`, `message` (≤300), `attempts`, `first_failed_at`, `last_attempt_at`, `resolved_at`, `resolution` (`facturada|cancelada|descartada`), `resolved_by` y `note`.
- La escribe `orders_auto_invoice` cuando `prepare_invoice` devuelve `ok:false`, en la misma transacción, después del subbloque que se deshizo. Se guarda el `message` real, por ejemplo «Completa el RUC…» o «A consumidor final se factura hasta 50…».
- Se resuelve sola: un trigger AFTER INSERT en `electronic_invoices` (`doc_type '01'`) la marca `facturada`. Si el pedido pasa a `cancelada`, `pendiente` o `reembolsada`, queda `cancelada`.
- No se reintenta sola, porque la fecha de emisión sería otra. Se emite a mano desde Gerencia. «Descartar» lleva motivo, por ejemplo «facturada en el Facturador SRI».
- No se crea fila con el módulo apagado, para pedidos de la semilla ni para pedidos cancelados.

**D-c · Un solo camino para el dinero: RPC; el PATCH queda bloqueado.**
- Trigger nuevo `trg_orders_action_guard`, BEFORE UPDATE OF `status, payment_status, payment_method`. Corre primero por orden alfabético y **solo mira `current_user = 'authenticated'`, el dueño incluido**. Las RPC `SECURITY DEFINER` corren como `postgres` y no pasan por él, que es el mismo patrón de `orders_staff_guard`.
- Rechaza con 42501: `→ pagada`, `pagada → pendiente`, `→ reembolsada` y (desde P4) `→ cancelada`. También rechaza el cambio de `payment_method` si el pedido tiene factura.
- Exime los pedidos de la semilla (`is_demo_order(o)`, solo `is_admin()`). `orders_auto_invoice` tampoco los factura. (Ya no: F-18 quitó la exención y la función el 28-oct.)
- El avance de cocina por PATCH sigue igual.
- Así «Cobrar pide confirmación», R35 y «cancelar con motivo» los exige la base, y la regla de los 50 USD vive en un solo lugar (`confirm_payment` y `create_order`, con el helper `sri_buyer_required(branch, total)`).

**D-d · Autorización: la contraseña de quien autoriza, de hace menos de 5 minutos.**
- `recent_password_auth(p_max_age_seconds int default 300)` es interna, `SECURITY DEFINER` y con `search_path ''`. Valida la forma de los claims como 2.5: en `amr` hay un `password` con `timestamp` de hace ≤ N s (60 s de margen por los relojes) y la sesión `session_id` existe en `auth.sessions`, es del mismo `sub` y no venció. **No pide TOTP ni que la app tenga 24 h**: eso queda para los valores legales del dueño (S15).
- Si la cuenta exige `aal2` (`admin_mfa_required` o `staff_mfa_required`), `is_admin()` y `staff_permission_ok()` ya la exigen, y el cuadro pide también el código.
- Respuesta única: `password_reauth_required()` → `{ok:false, error:'password_required', message:'Confirma con la contraseña de quien autoriza (vale 5 minutos).'}`.
- En el panel, `lib/services/authorize.ts` → `withAuthorizer({email, password, code?}, action)`. Reúsa el cliente aislado de `strong-auth.ts`: se mueven `closeIsolated` y `authFailure` a `lib/services/isolated-auth.ts`. Hace `signInWithPassword`. Si `getAuthenticatorAssuranceLevel()` pide `aal2` y no hay código, devuelve `needs_code`. Llama a la RPC **con el JWT de quien autoriza** y cierra esa sesión.
- La RPC revisa el permiso de `auth.uid()`, que es quien autoriza, y guarda `requested_by` (el `user_id` de la sesión del panel; se valida que sea del personal o el dueño) solo como dato.
- Así, en una caja compartida, el gerente escribe su correo y su contraseña sin tocar la sesión del cajero.

**D-e · Motivos: un catálogo en tabla.**
- `order_action_reasons(code text pk, action text check in ('cancel','revert','void','remake','courtesy','removal'), sort_order, needs_note bool)`. Es global, lo siembran las migraciones (como `permissions` y `ledger_roles`), RLS `select to authenticated using (true)` y nadie escribe.
- `order_reason_ok(action, code, note)` es interna. `other` exige una nota de 3 a 300 caracteres.
- Se usa tabla y no enum porque cada acción tiene su propia lista y una unitaria compara los códigos de la migración con `admin.orders.reasons.<code>`.
- Semilla:
  - cancel: `customer_request, duplicate, out_of_stock, payment_not_received, no_show, entry_error, other`;
  - revert: `marked_by_mistake, transfer_not_received, duplicate_charge, wrong_method, other`;
  - void: `restaurant_error, customer_left, unpaid_left, duplicate, other`;
  - remake: `wrong_dish, defective, quality, other`;
  - courtesy: `service_recovery, regular_customer, promotion, guest, other`;
  - removal: `rejected_replacement, defective_not_replaceable, out_of_stock_after_payment, other`.
- `order_events` suma `reason_code`. `log_order_event` v4 lo lee del GUC local `ojo.order_reason` y la nota de `ojo.order_reason_note`, que solo ponen las RPC.

**D-f · Permisos y separación de funciones.**
- Permisos nuevos:
  - `invoices.view` («Ver facturas electrónicas»), área nueva `invoices`;
  - `invoices.send` («Enviar al SRI y emitir notas de crédito»), área `invoices`;
  - `payments.refund` («Revertir cobros y devolver dinero»), área `orders`;
  - `orders.adjust` («Anular en preparación, corregir platos y dar cortesías»), área `orders`.
- Ningún rol del sistema los recibe: los tiene el dueño, y él arma un rol «Gerente» en Gerencia → Roles.
- `invoices.*` valen para todo el negocio (`has_tenant_permission`, como contabilidad, D31).
- SoD: `invoice_send_allowed()` (interna) = `is_admin()` o (`invoices.send` y **ninguna** sucursal en `permission_branches('payments.confirm')` ni en `permission_branches('cash.operate')`). La mira cada acción de envío o emisión, así que cubre también los permisos temporales. `save_role` (vigente en G03:399) rechaza un rol que junte `invoices.send` con `payments.confirm` o `cash.operate`.

**D-g · Dinero: una regla para devoluciones, merma, cortesía y nota de crédito.**
- El total del pedido **sí se ajusta** cuando se quita un plato. Las líneas cambian o se borran con su foto en `order_adjustments`. Así Finanzas, márgenes y `daily_points` quedan bien sin reescribir 10 consultas.
- Cada devolución es una fila de `order_refunds`: `amount`, `method`, `kind full|item`, `origin_session_id`, `cash_movement_id`, `credit_note_request_id`, `reason_code`, `authorized_by`, `requested_by`, `provider_ref` (para PayPhone) y `at`.
- **Caja** (`order_refund_record`, interna):
  - en efectivo, con `module_caja` y el turno del cobro todavía **abierto**: sin movimiento. `cash_expected` baja solo, porque el pedido pasa a `reembolsada` o porque `total` bajó;
  - si el turno está cerrado o no hubo turno: un movimiento `refund` en el turno abierto de quien autoriza, en esa sucursal (`cash_movements.order_refund_id`). Al personal sin turno se le responde `cash_session_required`; el dueño sin turno queda sin movimiento;
  - transferencia o tarjeta: sin movimiento.
- **Cancelación cobrada:** `status cancelada` + `payment_status reembolsada`, que es el marcador existente (alertas de G05b, solicitud de nota de crédito y libros).
- **Contabilidad** (`acct_order_target` v2/v3, sin origen nuevo: el motor ya lo ve por el evento):
  - lo devuelto por un movimiento posterior (R_mov) va al debe de la forma de pago y al haber de `customer_refunds_payable`. El movimiento `refund` ya salda esa cuenta contra Caja;
  - con factura autorizada de producción, ventas e IVA = factura − notas de crédito autorizadas, y la diferencia con lo que quedó cobrado va al debe de `sales_returns`. Es la pérdida de consumidor final: el IVA sigue declarado, como en la factura.
  - En una cancelación cobrada a consumidor final, la venta y el IVA de la factura se conservan y `sales_returns` lleva el total.
- **Merma:** el stock no vuelve. Cada insumo del pedido o del plato pasa por `devolucion` (+q) y luego `merma` (−q), con `order_id` y el motivo, en orden de `id` (invariante 3). El saldo no cambia, Finanzas cuenta la merma (H35) y el costo de ventas no se mueve.
- **Cortesía:** línea `order_items.line_kind = 'cortesia'` a 0 USD y movimiento `kind 'cortesia'` (se amplía el CHECK). Descuenta stock, entra al costo de ventas y `order_tax_lines` la excluye, porque no se factura.
- **Nota de crédito:** con datos de comprador, siempre por solicitud (`credit_note_requests`) que emite quien tiene `invoices.send`. Parcial desde P6. A consumidor final queda `bloqueada` con la explicación, y la devolución es pérdida.

**D-h · Reservas y PayPhone.**
- Una reserva se factura cuando se confirma su pago, como pidió el dueño: al verificar la transferencia.
- A consumidor final no se puede anular. El cuadro de cobro de una reserva lo advierte y propone pedir los datos (pregunta 2).
- Cancelarla mientras está en `nueva` es el caso (a): devuelve el stock y, si estaba pagada, registra la devolución. `order_refunds` es por monto, así que sirve para el anticipo de 4.3.
- El cobro va por `order_mark_paid(order, method, actor, provider_ref)`, interna y compartida por `confirm_payment`. El 3b la usará desde la función de PayPhone con `service_role`: mismo trigger, misma factura y mismo envío inmediato.
- `create_order` exige al público los datos de factura por encima del tope (`billing_required`) cuando Facturación está encendida, porque con PayPhone nadie confirma el cobro a mano.

---

## 3. Piezas, en orden

Orden: P1 → P2 → P3 → P4 → P5 → P6. P3 necesita P1. P4 necesita P2 (motivos, autorización, guardián, `payments.refund`). P5 necesita P4. P6 necesita P5 y P3.

En cada pieza: tipos regenerados (`npm run types:gen`), `scripts/funciones-publicas.json` + matriz §4b en el mismo commit (S12), `npm run check` y `npm run build`, y `ci:local` en verde antes de fusionar (B10). Los textos del panel van en es + en a mano; los otros cinco idiomas, como `copia_en` en `messages/pendientes`.

### P1 · 3.1 Base del envío: toda venta cobrada, inmediata, sin duplicados

- **Migración `20261016010000_sri_envio_inmediato.sql`**:
  - **Permisos:** `invoices.view` (sort 40) e `invoices.send` (41), área `invoices`.
  - **Columnas:** `electronic_invoices` suma `claimed_until`, `sent_at` (primera respuesta de recepción) y `rejected_at` (primera `devuelta` o `no_autorizada`). `electronic_invoice_attempts` suma `origin text check in ('cobro','reloj','manual','reintento')` y `actor uuid`.
  - **Tabla `uninvoiced_sales`** (D-b), con RLS de lectura para `(select has_tenant_permission('invoices.view'))`.
  - **Funciones** (cuerpos copiados de los vigentes):
    - `sri_retry_delay` v2 (tope 15);
    - `sri_due_invoices` v2 (excluye lo reservado);
    - `record_invoice_result` v3 (monotónico, `sent_at`, `rejected_at`, `origin`, libera `claimed_until`);
    - `prepare_invoice` v4 (lo pueden llamar el dueño, el flag o `invoice_send_allowed()`; sigue numerando con `for update`);
    - `orders_auto_invoice` v2 (cualquier `billing_type`; salta los cancelados y la semilla; si sale bien, `sri_dispatch_now()`; si falla, upsert en `uninvoiced_sales`);
    - `sri_send_authorize(uuid)` v2 (dueño o `invoice_send_allowed()`);
    - `sri_queue_authorize()` nueva (authenticated: la cola y «enviar todo lo pendiente»);
    - `sri_claim_invoices(int, uuid[], boolean)` (`service_role`);
    - `sri_dispatch_now()` e `invoice_send_allowed()` (internas);
    - el trigger `uninvoiced_sales_resolve` en `electronic_invoices` y en `orders`.
  - **Policies:** se suma `invoices.view` en `electronic_invoices`, `_lines`, `_attempts`, `credit_note_requests` y en `storage.objects` del bucket `invoices`.
  - **Cron:** `sri-dispatch` → `*/1 * * * *` con `cron.alter_job`; se actualiza la descripción de `automation_catalog()` y `admin.config.automations.jobs.sri-dispatch` («cada minuto, de respaldo»).
- **Edge `sri-invoices`:**
  - `process_queue` reserva hasta 10;
  - acción nueva `send_pending` (JWT + `sri_queue_authorize`, `p_force = true`): repite tandas hasta unos 25 s y devuelve `{processed, remaining}`;
  - `send` reserva su id; si otro proceso lo tiene, responde «en proceso»;
  - `record()` pasa `origin` y `actor`;
  - `retryDelayMinutes` MAX 15.
- **Lista blanca y matriz:** `sri_queue_authorize` (anon `denied`, cliente `forbidden`, dueño `runs`) y `sri_claim_invoices` (`[]`, solo `service_role`).
- **`verify:schema` §8o:**
  1. Un pedido a consumidor final de 12 USD cobrado deja su factura 07 `pendiente` sin «Facturar».
  2. Uno de 60 USD a consumidor final cobrado por el dueño deja una fila en `uninvoiced_sales` con el mensaje del tope. `prepare_invoice`, después de `add_billing_to_order`, la resuelve.
  3. Sin RUC configurado, cobrar no falla y deja la fila.
  4. Dos `process_queue` simultáneos dan un solo intento de recepción por factura.
  5. `record_invoice_result` con `firmada` sobre una autorizada no cambia el estado.
  6. Un cajero con `invoices.send` y `payments.confirm` recibe `forbidden` en `send`; un rol propio con solo `invoices.view` lee `electronic_invoices` y `uninvoiced_sales` por REST y su `send` es `forbidden`; el empleado no lee ninguna de las dos.
  7. `next_attempt_at − now() ≤ 15 min` tras 8 cortes, con el simulado «SRI CAIDO» y `attempts` sembrado.
- **SQL:**
  - `verificar-sri.sql`: el cobro inserta en `net.http_request_queue` dentro de la transacción (con Vault sembrado y deshecho); un pedido rechazado no; la reserva con `skip locked`; el tope de 15;
  - `verificar-automatizaciones.sql` §3: el horario nuevo.
- **Unitarias:**
  - `sri-xml.test`: `retryDelayMinutes` igual a `sri_retry_delay`;
  - `automatizaciones.test`;
  - `roles-y-permisos.test`: 33 claves.
- **Docs:**
  - `docs/22` §3.1, §3.2 («Cuándo se emite»: toda venta cobrada), §3.8 y §4.4;
  - `docs/02` («Envío inmediato»);
  - `docs/03` (reemplazar «Cambios de H26»: ya no «Un pedido a consumidor final no se factura solo»);
  - `docs/09` D44;
  - `docs/10`;
  - `supabase/README` (cron).

### P2 · 3.3 + 3.4 Cobrar con comprobante; revertir con motivo, permiso y contraseña

Van juntas porque comparten el guardián, el catálogo de motivos y el bloqueo de «Revertir» cuando hay factura.

- **Migración `20261016020000_cobro_y_reversion.sql`**:
  - **Permiso:** `payments.refund`.
  - **Catálogo:** `order_action_reasons` con todas las acciones de D-e (P4 a P6 las usan) y `order_events.reason_code`.
  - **Funciones internas:**
    - `recent_password_auth` y `password_reauth_required`;
    - `order_reason_ok`;
    - `sri_buyer_required(branch, total)` = módulo encendido y total > `final_consumer_cap`;
    - `is_demo_order` (borrada con F-18, 28-oct);
    - `order_mark_paid`.
  - **`confirm_payment(p jsonb)`**: `{order_id, from:'pendiente', payment_method?, billing:{type, id, name, email, address}}`.
    - Revisa, en orden: `forbidden` (sin `payments.confirm` en la sucursal); `invalid_state` (cancelado o ya pagado); `invalid_billing_id` (validado como `add_billing_to_order`); `billing_required` («Esta venta pasa de 50 USD: escribe la cédula o el RUC del cliente.»); `cash_session_required`.
    - Escribe los `billing_*` solo si no hay factura.
    - Devuelve `{ok, number?, invoice_status?}`.
  - **`revert_payment(p jsonb)`**: `{order_id, reason_code, note}`.
    - Revisa: `forbidden` (sin `payments.refund`; el dueño pasa); `password_required`; `invalid_input` (motivo); `has_invoice` («Este pedido ya tiene factura 001-…: no se revierte el cobro; cancela con devolución o quita el plato.»); `invalid_state`.
    - Deja `pendiente`, el evento `pago` con `reason_code` y la bitácora `orders.payment_reverted`.
  - **Trigger `orders_action_guard`** (D-c), con la exención de la semilla. El cancelar todavía no se bloquea (eso es P4).
  - **`log_order_event` v4.**
  - **`get_payment_options` v2** suma `invoicing_on` y `final_consumer_cap`.
  - **`create_order`**: el cuerpo de `20261015050000` con la sección 3b después de `invalid_total` y antes de reservar stock: `billing_required` cuando el pedido llega pagado del panel o es del público, el comprobante es consumidor final y `sri_buyer_required`.
- **Lista blanca y matriz:**
  - `confirm_payment` y `revert_payment`: anon `denied`, cliente `forbidden`, dueño `runs`;
  - las internas, `[]`;
  - `get_payment_options` sigue en `runs` para los tres.
- **Pantallas** (≤300 líneas cada una; ninguna confirmación con `window.confirm`):
  - `components/admin/order-card/ChargeDialog.tsx`: consumidor final o con datos, precargado con lo del pedido; por encima del tope, con datos obligatorio; aviso «A consumidor final no se anula»; en reservas, el aviso de D-h;
  - `RevertPaymentDialog.tsx`: motivo de la lista y nota;
  - `components/admin/AuthorizeFields.tsx`: correo de quien autoriza (precargado con el de la sesión), contraseña y código si hace falta;
  - `OrderCardActions` y `use-order-card` usan `lib/services/payments.ts` (`confirmPayment`, `revertPayment`); `setOrderPaid` se borra;
  - «Revertir» con factura muestra la nota en vez del botón;
  - `NewOrderModal`: el bloque de comprobante cuando «cobra en caja»;
  - web: `CheckoutSheet` exige los datos por encima del tope.
- **Claves:**
  - `admin.orders.charge.*`, `admin.orders.revert.*`, `admin.orders.authorize.*`, `admin.orders.reasons.*`;
  - `admin.permissions.keys.payments.refund`, `admin.permissions.areas.invoices`, `admin.permissions.keys.invoices.{view,send}`;
  - en la web pública, `checkout.billing_required_over_cap` (siete idiomas a mano);
  - `billing_required`, `has_invoice` y `password_required` en la lista de `errores-sql.test` (T7).
- **`verify:schema`:**
  - §5: `paid_at` lo fija la base, ahora con `confirm_payment`;
  - §8l: el cajero cobra con `confirm_payment`, su `revert_payment` es `forbidden` y su PATCH a `pagada` o `pendiente` da 403; el dueño también da 403 por PATCH;
  - §8n: lo mismo en efectivo, con turno;
  - §8o: tope a 50,00 (pasa) y 50,01 (`billing_required`), y `has_invoice`;
  - §8u2 (nuevo): `revert_payment` sin contraseña reciente, con una de 6 minutos y con un JWT de una sesión cerrada → `password_required`; con contraseña de ahora y el permiso → ok, con el `reason_code` en `order_events`;
  - la semilla: el dueño hace PATCH de un pedido demo → ok, y de uno normal → 403;
  - los ~12 casos de PATCH de §1 se migran a las RPC.
- **SQL:** `verificar-reautenticacion-pedidos.sql` (nuevo, en `suite.json`) con las formas del JWT, como el §1 de automatizaciones.
- **e2e `cobro.spec.ts`:**
  - cobrar 12 USD a consumidor final;
  - 60 USD pide cédula y rechaza seguir sin ella;
  - el cajero revierte: el dueño autoriza con su contraseña y código (`totp.ts`), y una contraseña mala muestra el mensaje;
  - un pedido con factura no ofrece «Revertir».
  - Se ajustan `ordenes.spec.ts:286` y `envios.spec`.
- **Unitarias:** `motivos.test` (migración = `messages`), `authorize.test` (cliente aislado con dobles, `needs_code`) y `roles-y-permisos.test` (34 claves).
- **Docs:**
  - `docs/03` («Cobrar y revertir», invariante 10: el cobro y su reversión solo por RPC);
  - `docs/02`;
  - `docs/00`: S16 nueva (autorización con contraseña) y S7 (`reason_code`);
  - `docs/06`;
  - `docs/23` R35 ✅;
  - `docs/09` D45;
  - `docs/10`.

### P3 · 3.2 Gerencia → Facturación electrónica

> **Hecha el 20-oct** en la rama `fase/gerencia-facturacion` (estado y verificación en `docs/10`, fila 3.2). Cambios al construir: la migración no trae las urgencias como gemelas en TypeScript (la pantalla usa las de la base; la prueba unitaria compara los plazos y los niveles con este diseño); la lista también la ve quien puede enviar al SRI; la nota de crédito sale al SRI en el acto ya en P3 (aquí estaba para P6).

- **Migración `20261016030000_gerencia_facturacion.sql`**:
  - **`invoices_list(p jsonb)`** (`invoices.view` o el dueño): filtros `group` (`por_enviar|enviadas|autorizadas|rechazadas|sin_comprobante|notas`), `from`, `to`, `q` (número o comprador) y `environment`; cursor `<created_at>_<id>` de 50 en 50; conteos por grupo. Por fila, `urgency` y `deadline_at` de `invoice_urgency()` (interna) y los intentos (`at`, `service`, `outcome`, `origin`).
  - **Plazos** (constantes con nombre, gemelas en `lib/invoicing-pure.ts`):
    - pendiente, firmada o recibida: `info` hasta 5 min, `warn` hasta 60 y `danger` después;
    - devuelta o no autorizada: `rejected_at` + 24 h, `danger` cuando faltan menos de 6 h;
    - sin comprobante: siempre `danger`;
    - solicitud de nota de crédito pendiente: `warn`, y `danger` a las 24 h;
    - informativo, para facturas con datos: «se anula en línea hasta el día 7 del mes siguiente».
  - **`order_invoice_badge(o orders)`**: columna calculada `SECURITY DEFINER` que devuelve solo `{number, status, doc}` o `{status:'sin_comprobante'}`, sin datos del comprador. Va en la lista blanca como `authenticated`, con su porqué (un uuid no se adivina; ver `track_orders_v2`) y `skip:§8o` en la matriz.
  - `issue_credit_note`, `dismiss_credit_note_request` y `add_billing_to_order` v2: dueño o `invoice_send_allowed()`.
  - **`dismiss_uninvoiced_sale(p)`** (`invoices.send`, motivo) y **`prepare_uninvoiced(p:{order_ids[≤50]})`**.
- **Pantallas:**
  - `app/admin/(panel)/gerencia/facturacion/page.tsx` y `lib/invoicing.ts`, lectura de servidor con `rowsOrDegraded`;
  - `components/admin/gerencia/invoicing/`: `InvoicesTable`, `InvoiceFilters`, `InvoiceAttempts`, `ConfirmSendButton` («Confirmar envío al SRI»: repite `send_pending` mientras quede algo y muestra el avance; explica que no es una aprobación previa), `UninvoicedSales` («Emitir comprobante», con datos si pasa del tope, y «Descartar»), `CreditNotes` (se mudan `CreditNotesCard` y `CreditNoteForm`);
  - los tonos por token (`--ojo-ok`, `--ojo-warn`, `--ojo-danger`, `--ojo-info`);
  - `GERENCIA_SECTIONS` suma `{key:'invoicing', slug:'facturacion', permissions:['invoices.view','invoices.send']}`, y `PANEL_SECTIONS.management` suma esos dos permisos;
  - en Configuración → Facturación salen `InvoicesCard` y `CreditNotesCard` y queda un enlace;
  - en Órdenes se borran `OrderInvoiceDialog` y `OrderInvoiceForm` y la prop `billing`; entra `OrderInvoiceBadge` en `OrderCardHeader` (`ORDER_FIELDS` pide `invoice_badge:order_invoice_badge`).
- **Claves:** `admin.management.nav.invoicing` y `admin.invoicing.*`; la urgencia en `admin.invoicing.urgency.*`.
- **`verify:schema` §8o:**
  - la lista por grupo y con filtros;
  - Contabilidad sin `invoices.view` → `forbidden`;
  - la etiqueta: el empleado ve número y estado y nunca `buyer_id`;
  - `prepare_uninvoiced` la resuelve;
  - descartar sin motivo → `invalid_input`;
  - `send_pending` con tres pendientes devuelve `remaining: 0` y tres autorizadas (con el simulado).
- **e2e `facturacion-gerencia.spec.ts`:**
  - el dueño ve una por enviar en ámbar, «Confirmar envío al SRI» la deja autorizada y abre el XML y el RIDE;
  - una venta sin comprobante → «Emitir comprobante»;
  - Configuración ya no lista facturas;
  - Órdenes muestra «Factura 001-…» y no «Facturar»;
  - un rol con `invoices.view` no ve el botón.
  - Se agrega la ruta a `rutas-panel` y `accesibilidad`.
- **Docs:** `docs/22` §4 (lo que se mudó), `docs/02`, `docs/07`, `docs/10`.

### P4 · 3.5 (a)(b) Cancelar con motivo, anular con autorización y devoluciones completas

> **Hecha el 20-oct** en la rama `fase/cancelar-y-anular` (estado en `docs/10`). Cambios al construir, con las respuestas del dueño de §5: también «Cancelar» sin cobro pide motivo y contraseña (R35 para todos); un pedido cobrado se anula solo con la devolución (anular sin devolver dejaría el dinero sin venta); en efectivo con el turno del cobro cerrado, la devolución sale de un turno abierto de quien pide o de quien autoriza (sin uno, no se devuelve; desde P4b, solo el de quien pide, con su sesión); `cash_voids` v2 y `acct_order_target` v2 **quedan para P6**: el asiento actual ya maneja «reembolsada» (con el turno abierto se anula; con el turno cerrado, el anticipo por devolver y el «refund» lo salda), y la devolución de una factura a consumidor final como gasto «Cortesías y pérdidas de servicio» (respuesta 4) entra con las notas parciales. El entregado y cobrado no se anula: lo resuelve «Quitar con devolución» (P6). La prueba del efectivo y los turnos está en `scripts/sql/verificar-cancelar.sql`.

- **Migración `20261016040000_cancelar_y_anular.sql`**:
  - **Permiso:** `orders.adjust`.
  - **Columnas en `orders`:** `cancel_kind` (`cancel|void`), `cancel_reason_code`, `cancelled_by`.
  - **Tabla `order_refunds`** (D-g), con RLS de lectura para el dueño, `finance.view` o `invoices.view`, y `cash_movements.order_refund_id`.
  - **`cancel_order(p)`**: `{order_id, from_status, reason_code, note}`.
    - Solo en `nueva` (si no, `invalid_state`: «La cocina ya empezó: usa Anular con autorización.»).
    - Sin cobro: `orders.update_status`.
    - Cobrado: `payments.refund` + `password_required`, `order_refund_record(full)` y `reembolsada`.
    - El stock vuelve por `order_status_guard`.
  - **`void_order(p)`**: `{order_id, reason_code, note, refund?:bool}`.
    - En `preparando`, `motorizado` o `retirada`, y en `entregado` solo sin cobro (`unpaid_left`).
    - `orders.adjust` + contraseña; con `refund`, además `payments.refund`.
    - Mueve a merma (D-g) y fija `stock_restored_at = now()` en el mismo UPDATE, así `order_status_guard` no devuelve nada.
  - **Internas:** `order_refund_record`, `cash_voids` v2 (suma los `order_refunds` en efectivo sin movimiento) y `acct_order_target` v2 (D-g: R_mov desde `order_refunds`; con factura de consumidor final, `sales_returns`).
  - **`orders_action_guard` v2:** PATCH `→ cancelada` prohibido; no se reactiva un `void` ni un `reembolsada`.
- **Lista blanca y matriz:** `cancel_order` y `void_order` (anon `denied`, cliente `forbidden`, dueño `runs`); las internas, `[]`.
- **Pantallas:**
  - `CancelOrderDialog.tsx` (motivo; si está cobrado, el bloque de devolución con `AuthorizeFields` y el aviso de la nota de crédito o de la pérdida);
  - `VoidOrderDialog.tsx`;
  - `OrderCardActions` muestra «Cancelar» solo en `nueva` y «Anular con autorización» en los demás estados activos;
  - el detalle muestra el motivo y la devolución.
- **Claves:** `admin.orders.cancel.*`, `admin.orders.void.*`, `admin.permissions.keys.orders.adjust`.
- **`verify:schema` (§8w nuevo, solo local):**
  - cancelar en `preparando` → `invalid_state`;
  - en `nueva` sin motivo → `invalid_input`;
  - con motivo, el stock vuelve exacto;
  - una cancelación cobrada en efectivo con el turno abierto deja `cash_expected` sin el pedido y ningún movimiento;
  - con el turno cerrado, el movimiento `refund` en el turno de quien autoriza;
  - anular deja el saldo de stock igual, con `devolucion` y `merma` por insumo, y no se reactiva;
  - la solicitud de nota de crédito queda `pendiente` con datos y `bloqueada` a consumidor final;
  - el PATCH `cancelada` da 403 (también al dueño).
- **SQL:**
  - `verificar-contabilidad.sql` §4b: una cancelación cobrada a consumidor final, facturada en producción, conserva ventas 14,78 e IVA 2,22 con `sales_returns` 17,00; la devolución por un turno posterior deja `customer_refunds_payable` en 0;
  - `verificar-inventario.sql`: los movimientos de la anulación.
- **e2e `cancelar.spec.ts`:**
  - cancelar con motivo;
  - en preparación solo se ofrece «Anular»;
  - anular con la contraseña del dueño → la merma en Inventario → Movimientos;
  - una cancelación cobrada aparece en Gerencia → Caja.
- **Unitarias:** `roles-y-permisos.test` (35 claves) y `confirmaciones.test` (los cuadros nuevos usan `Dialog`).
- **Docs:**
  - `docs/03` (reemplazar «Stock al cancelar»; la tabla por estado; invariante 11: no se cancela desde que empieza la preparación salvo «Anular»);
  - `docs/04`, `docs/36` §5 (filas nuevas), `docs/02`, `docs/09` D46, `docs/10`.

### P5 · 3.5 (d)(e) Corregir plato y agregar cortesía

- **Migración `20261016050000_corregir_y_cortesia.sql`**:
  - **Tabla `order_adjustments`:** `kind remake|courtesy|removal`, `order_item_id`, `item_snapshot jsonb`, `quantity`, `amount`, `reason_code`, `note`, `authorized_by`, `requested_by`, `refund_id`, `credit_note_request_id`, `status` (`pendiente|entregado`, para rehacer), `created_at` y `closed_at`. RLS como `order_items`.
  - **Columna** `order_items.line_kind` (`normal|cortesia`).
  - **CHECK de `inventory_movements.kind`:** drop/add con `cortesia`; también `inventory_apply` v2 y `acct_inventory_day_target` v2.
  - **Internas:** `order_line_stock_needs(menu_item, variant, modifiers, qty)` usa la receta vigente y la regla de los modificadores de H28. Se saca de `create_order` sin cambiarlo: una prueba compara los dos (C2).
  - **`correct_order_item(p)`**: `{order_id, item_id, quantity, reason_code, note}`.
    - En `preparando`, `motorizado`, `retirada` o `entregado`; `orders.adjust` + contraseña.
    - La merma es la receta de las unidades a rehacer.
    - El pedido vuelve a `preparando` y queda el `remake` pendiente.
    - La factura no cambia.
  - **Trigger** `orders_close_remakes` (AFTER UPDATE OF `status`): al pasar a `motorizado`, `retirada` o `entregado`, los cierra.
  - **`add_courtesy_item(p)`**: `{order_id, menu_item_id, variant, quantity, reason_code, note}`. En cualquier estado activo; `orders.adjust` + contraseña. Línea a 0, stock `cortesia` en orden de id, y lo suma a `stock_consumed` para que una cancelación posterior lo devuelva.
  - **Evento** `ajuste` en `order_events`, para que el motor contable lo vea.
  - **`finance_pnl` y `finance_dish_margin` v2:** «Cortesías» aparte (costo de los movimientos `cortesia`), y las líneas `cortesia` fuera de las unidades vendidas.
- **Pantallas:**
  - `OrderItemActions.tsx` (por línea: «Corregir plato» y, en P6, «Quitar»);
  - `CorrectItemDialog.tsx`, `CourtesyDialog.tsx` (un `select` de la carta activa y su variante);
  - `OrderCardDetails` muestra «Rehacer: 1× … (motivo)» y «Cortesía»;
  - el inventario muestra el tipo `cortesia`.
- **Claves:** `admin.orders.correct.*`, `admin.orders.courtesy.*`; `admin.inventory.kinds.cortesia`.
- **`verify:schema` §8w:**
  - rehacer en `nueva` → `invalid_state`;
  - corregir 1 de 2 deja la merma de una receta, el pedido en `preparando`, y la factura y el total iguales;
  - entregar cierra el `remake`;
  - una cortesía sin contraseña → `password_required`;
  - con contraseña, la línea va a 0 y el stock baja;
  - `order_tax_lines` no la incluye;
  - una cortesía sobre un pedido no preparado, al cancelar, devuelve el stock.
- **SQL:** `verificar-finanzas.sql` (cortesías aparte en resultados y margen) y `verificar-inventario.sql`.
- **e2e `corregir.spec.ts`:** corregir un plato entregado → vuelve a En preparación con «Rehacer» → «Entregado» lo cierra; la cortesía se ve a 0 y en Finanzas.
- **Docs:** `docs/03`, `docs/04`, `docs/05`/`docs/38` (cortesías), `docs/36`, `docs/02`, `docs/10`.

### P6 · 3.5 (f) Quitar plato con devolución y nota de crédito parcial

- **Migración `20261016060000_quitar_plato_y_nc_parcial.sql`**:
  - **`remove_order_item(p)`**: `{order_id, item_id, quantity, reason_code, note}`.
    - Desde `preparando`, con el pedido cobrado; `orders.adjust` + `payments.refund` + contraseña.
    - Baja la cantidad y el subtotal de la línea, o la borra con su foto en `order_adjustments`.
    - Baja `orders.subtotal` y `orders.total`, mueve a merma lo que se cocinó y llama a `order_refund_record(item)`.
    - Con factura y datos autorizada, una `credit_note_requests` con `cause 'item_removed'`, `amount` y `lines` (`[{line_no, quantity}]`); a consumidor final, `bloqueada`.
  - **`credit_note_requests`** suma `amount`, `lines` y la causa nueva.
  - **`issue_credit_note` v3:**
    - acepta `lines` (parcial) y copia de la factura solo esas líneas, prorrateadas por cantidad;
    - recalcula `subtotal`, `tax_total`, `total` y `totals_by_rate`;
    - se borra `electronic_invoices_one_credit_note_uidx` y un trigger impide que la suma de notas pase el total de la factura;
    - al emitir, `sri_dispatch_now()`.
  - **`acct_order_target` v3:** ventas = factura − notas autorizadas, y `sales_returns` por la diferencia (D-g).
  - Un pedido con ajustes o con factura de producción no se borra (`restore_stock_on_delete` lo rechaza con mensaje).
- **Edge:** sin cambios en el XML. `buildDocumentXml` ya arma la nota de crédito desde `lines` y los totales; se prueba con XSD.
- **Pantallas:** `RemoveItemDialog.tsx` (cantidad, motivo, autorización, la forma de devolver y el aviso «nota de crédito» o «pérdida, sin nota»); la nota parcial en Gerencia → Facturación.
- **Claves:** `admin.orders.remove_item.*`.
- **`verify:schema`:**
  - quitar 1 de 2 baja el total exacto;
  - con turno abierto, `cash_expected` baja; con turno cerrado, el movimiento;
  - la nota parcial autorizada en el simulado, con `valorModificacion` igual a la suma;
  - una segunda nota que pasa el total → rechazo;
  - a consumidor final, sin nota de crédito.
- **SQL:** `verificar-contabilidad.sql`, con los dos casos de libro (con nota de crédito y a consumidor final con pérdida) y la conciliación del IVA = facturas − notas.
- **Unitarias:** `sri-xml.test` (nota de crédito parcial contra `notaCredito_V1.1.0.xsd`).
- **e2e:** quitar un plato de un pedido con factura y datos → la nota en Gerencia → emitir → autorizada.
- **Docs:** `docs/22` §2.7 y §5.3 (notas parciales hechas), `docs/36`, `docs/03` (invariante 12: el total solo baja por `remove_order_item`), `docs/02`, `docs/00`, `docs/10`.

---

## 4. Riesgos y preguntas abiertas

**Riesgos**
- **Facturación encendida en producción.** Si `module_facturacion` está encendido hoy, desde P1 **cada cobro** numera una factura de pruebas que queda en cola cada 15 minutos, sin firma. Hay que revisarlo con una lectura de producción, con permiso, antes de publicar P1, y apagarlo hasta la fila 9.4 si conviene.
- **El PATCH bloqueado** rompe los casos de la suite y las e2e que cobran o cancelan por REST, y los scripts SQL que usan `pg_temp.as_user`. Se migran en la misma pieza (lista en §1.21).
- **`recent_password_auth` necesita `BYPASSRLS` para `postgres`**, como 2.5: sin eso responde siempre falso y ninguna corrección pasa. Se comprueba como en `docs/10`, fila 2.5, «Antes de publicar».
- **Las pruebas con módulos encendidos crean facturas de pruebas** en otras secciones. La limpieza borra por id con `delete_test_invoice`.

**Preguntas** (todas se pueden construir con el valor por defecto entre paréntesis):
1. **Dueño (pregunta 7):** ¿el local ya factura con otra caja, el Facturador SRI o un talonario? Con P1, toda venta cobrada se factura sola, y facturar en los dos lados duplica. (Valor por defecto: este sistema factura todo; «Descartar» deja constancia de lo facturado aparte.)
2. **Contador (8b y 8c):** una reserva pagada por adelantado a consumidor final, ¿se factura al cobrar o al consumirse? Al cobrar no se puede anular si después se cancela. (Valor por defecto: al cobrar, con aviso en el cuadro.)
3. **Dueño (R35):** ¿el dueño también da motivo y contraseña, y se avisa al cliente? (Valor por defecto: motivo y contraseña para todos; sin aviso, porque no hay correo transaccional.)
4. **Contador:** una devolución sin nota de crédito, ¿va a `sales_returns` con el IVA declarado? Las cortesías y las mermas de un pedido, ¿van al costo de alimentos o a un gasto de atención o promoción? (Valor por defecto: los roles actuales; el contador reasigna la cuenta.)
5. **Dueño:** ¿quién autoriza? (Valor por defecto: solo él tiene `orders.adjust` y `payments.refund`; crea el rol «Gerente», y un gerente que cobra en caja no envía al SRI.)
6. **Dueño:** «Corregir plato», ¿solo rehace el mismo plato, o también lo cambia por otro de otro precio? (Valor por defecto: el mismo plato. Otro plato es «Quitar con devolución» más un pedido nuevo.)

---

## 5. Respuestas del dueño (15-oct, tarde) · mandan sobre lo anterior

1. **Otra caja:** no hay. Hoy las facturas se cargan a mano, y por eso se hace esto. Este sistema factura todo. «Descartar» queda solo para casos raros, como una venta facturada a mano mientras dure la transición.
2. **Reserva a consumidor final:** se factura **al cobrarla**, como pide el valor por defecto. El cuadro de cobro de una reserva advierte que a consumidor final no se anula y ofrece pedir los datos.
3. **R35 y toda acción sensible:** **todos, también el dueño**, dejan rastro de quién lo hizo, con su contraseña y un motivo de la lista. Vale para revertir un cobro, cancelar, anular, corregir, dar una cortesía y quitar con devolución. Sin aviso al cliente.
4. **Devoluciones sin nota de crédito, cortesías y mermas de un pedido:** «es como cortesía y punto: ya es un gasto que se acepta si se da».
   - Contabilidad: la devolución a consumidor final sin nota **no va a `sales_returns`**. Va a una cuenta de gasto «Cortesías y pérdidas de servicio», y la venta y el IVA de la factura se quedan como se declararon.
   - La cortesía va a esa misma cuenta, al costo. La merma de un pedido (anular en preparación, corregir plato) también es pérdida, al costo de sus insumos.
   - Si no existe un `ledger_role` adecuado, se crea uno en la migración, con su cuenta en el plan provisional. El contador puede reasignarla.
5. **Quién autoriza:** solo el dueño, hasta que alguien tenga el rol asignado en Gerencia → Roles. Es el valor por defecto.
6. **«Corregir plato»:** se rehace **solo el mismo plato**, pero hay que registrar **cuál plato salió mal** (la línea del pedido y el motivo) para costearlo como pérdida.
   - Ese dato tiene que llegar a Finanzas (pérdidas), a **RRHH/nómina** y a **Marketing**, cada uno como corresponde:
     - **Finanzas:** costo de la pérdida por día, plato y motivo.
     - **RRHH:** errores por turno y por persona como **información**, por ejemplo quién lo preparó según `order_events` o el turno de cocina. **Nunca como descuento automático del sueldo**, porque los descuentos por errores tienen reglas estrictas en el Código del Trabajo y deben confirmarse con el abogado.
     - **Marketing:** platos con más correcciones o devoluciones, como señal de calidad, solo con datos agregados.
   - Se diseña en P5. Lo de RRHH y Marketing puede ser una pieza P5b si no cabe en P5.
7. **Anticipo de reserva (15-oct, 21:30):** el dueño prefiere facturar solo cuando se completa el pago total. Está pendiente del contador (pregunta 8c), porque la norma puede exigir facturar el anticipo al cobrarlo. Hoy no aplica: la reserva paga el total. En el bloque 4, la regla se elige con una opción del negocio y por defecto queda lo que diga el contador.
8. **«Huella» confirmada:** significa el registro de quién lo hizo, con contraseña y motivo, no la huella dactilar.
9. **Reserva cancelada o cliente que no llega (15-oct):** el cliente escribe por WhatsApp y se resuelve a mano: se devuelve el dinero o se cambia la fecha. El sistema registra la devolución con «Cancelar» o «Quitar con devolución», con motivo, y no devuelve nada solo.

## 6. Respuestas del dueño (20-oct, noche) · mandan sobre §5

Las dio al revisar P4 y la revisión adversaria (PR #108). La discusión de los
botones y los casos están en
`docs/dueno/negocio/flujo-del-pedido-y-botones.md`; las fallas, en `docs/41`.

1. **R1 · Pagado y en cocina, no se devuelve:** «una vez que colocamos cobrar
   y ya está en cocina no devolvemos el dinero porque ya se usa». Cambia D-g
   y P4: un pedido cobrado que la cocina empezó no se anula con devolución
   por decisión del cliente; sigue su camino y, si no se retira, se cierra
   como venta. **Pendiente:** si la falla es del restaurante y no se puede
   rehacer (P5), la ley del consumidor puede obligar a devolver
   (investigación en `docs/investigacion/sri/devoluciones-y-anticipos.md`).
2. **R2 · Antes de la cocina, sí se devuelve:** «si no se está preparando ahí
   sí se devuelve el dinero porque no se ha hecho nada aún».
3. **R3 · Devolución en dos pasos con un responsable directo:** la caja pide
   (con su sesión y su turno abierto) y el gerente autoriza; «siempre viendo
   quién qué cosa». Resuelve las dos decisiones abiertas del PR #108: el
   efectivo sale del turno de quien pide (dato del servidor, no del
   navegador) y nadie autoriza su propia devolución, salvo el dueño.
4. **R4 · El anticipo no se factura:** «cuando es anticipo no se factura, se
   hará una vez que la cuenta esté terminada». **Reemplaza la respuesta 2 de
   §5 y resuelve la 7:** una reserva se factura una sola vez, al cerrarse.
   Falta confirmar que la norma lo permite (la misma investigación) y luego
   con el contador (8c).
5. **R5 · Cuenta de pérdidas configurable:** «las pérdidas van a la cuenta del
   restaurante, pero eso se puede configurar en configuraciones». Va con la
   función contable nueva «Cortesías y pérdidas de servicio» (respuesta 4 de
   §5), que se elige en Contabilidad → Plan de cuentas.
6. **R6 · Nada se borra:** «nunca se debe de eliminar nada, solo ya no
   mostrar, y siempre quede un registro de todo». Sin «Eliminar» en los
   pedidos ni borrado por la API; gastos anulados con motivo; platos e
   insumos archivados. Los datos personales se siguen anonimizando al
   vencer su plazo (LOPDP), sin borrar el registro.
7. **R7 · No tocar lo que tiene comprobante** (hecho en el PR #108).
8. **Mermas:** «me parece correcto», sin cambios.
9. **Consumidor final:** «según lo que investigues, pero bien investigado».
10. **Más adelante:** un cambio para el flujo del cliente al pedir (6.1), que
    el dueño dirá al revisar ese flujo.

**Lo que dijo la investigación (20-oct, noche;
`docs/investigacion/sri/devoluciones-y-anticipos.md`, con citas):**

- **Consumidor final:** desde el 1-ene-2026 (Res. NAC-DGERCGC25-00000014)
  esa factura no se anula ni admite nota de crédito, ni pidiendo la cédula
  después. El bloqueo de H27 se queda. Si se devuelve, la venta y el IVA
  quedan declarados y lo devuelto no se resta del impuesto a la renta: va a
  «Cortesías y pérdidas de servicio» como gasto no deducible. Para evitarlo,
  se piden los datos al cobrar lo que todavía se puede devolver.
- **R4 es legal con condiciones:** comer en el local es un servicio (LRTI
  art. 61: se factura al prestarlo, si el local lo elige siempre y lo deja
  escrito); una sola factura por el total al consumir; el anticipo es un
  pasivo hasta entonces. Domicilio y retiro son dudosos: se siguen facturando
  al cobrar. Falta la regla del anticipo que el local se queda.
- **R1 vale si se avisa antes de cobrar** (LODC art. 45), y si la falla es
  del restaurante hay que devolver (art. 75). P4b ya devuelve en ese caso.
- **Para el contador** (11 preguntas en el informe): entre ellas, si las
  cortesías son «autoconsumo» con comprobante e IVA (afecta a P5).

## 7. P4b · Devolución en dos pasos (hecha el 20-oct, noche)

Rama `fase/devolucion-dos-pasos`, migración `20261016047000`. El detalle
está en `docs/03` («Devolución en dos pasos») y `docs/02`. Resumen:

- **Paso 1, la caja** (`request_refund`), con su sesión. **Paso 2, otra
  persona** (`decide_refund`), con su contraseña: autoriza o rechaza con
  nota. El dueño puede hacer las dos cosas.
- **R1 y R2 en la base:** antes de la cocina se cancela con devolución.
  Después, solo con la falla nuestra o un duplicado, y lo usado queda como
  merma; si el cliente se va, no se devuelve.
- **El pedido queda en pausa** mientras se decide. Si al autorizar ya no
  vale, la solicitud queda vencida.
- **Pantalla:** `RefundDialog` (los dos pasos en un cuadro), la marca
  «DEVOLUCIÓN PEDIDA» y «Revisar devolución» en la tarjeta.
- **Fuera de P4b:**
  - el aviso de la tarea de vencidos en el panel (F-16b);
  - la cuenta de pérdidas (R5);
  - «nada se borra» (R6);
  - los botones nuevos (esperan el OK del dueño);
  - el aviso de la política antes de cobrar;
  - una lista de devoluciones pendientes en Gerencia.

## 8. P5 · Corregir un plato y dar una cortesía (hecha el 21-oct)

Rama `fase/corregir-y-cortesia`, migración `20261016050000`. El detalle está
en `docs/03` («Corregir un plato y dar una cortesía») y `docs/02`. En qué se
apartó del diseño de §3:

- **La cortesía, desde la preparación** (no en «nueva») y, ya servida, solo
  en el local. Así sus insumos no entran en `stock_consumed`: una anulación
  posterior no los devuelve como costo de ventas (la cortesía ya se hizo).
- **`order_adjustments` lleva `order_id` y `tenant_id`**, y no lleva
  `requested_by`: en el flujo de un paso la base solo ve a quien autoriza.
- **También cambian** `order_tax_lines` (la cortesía no se factura),
  `acct_generate_core` (un día con solo cortesías), `inventory_movements_list`
  (el filtro «cortesia») y `acct_order_target` (una reserva rehecha no vuelve
  a anticipo).
- **F-45:** las policies viejas dejaban al dueño cambiar o borrar líneas de
  un pedido por la API; se quitaron.
- **P5b (21-oct, PR #119):** las pérdidas por día, plato, motivo y turno
  (Finanzas → Pérdidas, con la nota de RRHH) y la calidad por plato
  (Marketing → Platos), como pidió la respuesta 6 de §5.

## 9. P6a · Quitar un plato con devolución (hecha el 21-oct) y lo que falta de P6b

Rama `fase/quitar-plato`, migración `20261016060000`. El detalle está en
`docs/03` («Quitar un plato con devolución»). Se apartó del diseño de §3 por
las reglas del 20-oct:

- **En dos pasos (R3)**, con `refund_requests` de tipo `removal`: la caja
  pide (`request_item_removal`) y otra persona autoriza (`decide_refund`
  v4). El diseño de §3 era una RPC de un paso con `order_refund_record`, que
  ya no existe desde P4b.
- **R1 y R2:** antes de la cocina, cualquier motivo (se sumó
  «customer_request» a `removal`); después, no por arrepentimiento.
- **R6:** la línea quitada entera no se borra: queda «quitada» a 0.
- **F-24 cerrada:** con factura autorizada en producción la venta y el IVA
  se quedan y lo devuelto a consumidor final es pérdida, también en una
  devolución completa.

**P6b · la nota de crédito parcial: hecha el 21-oct** (PR #123, migración
`20261016120000`; el detalle está en `docs/02` y `docs/22` §5.3). Resolvió
lo que encontró la investigación del 21-oct:

1. **Qué línea de la factura es cada plato.** Hoy nada lo guarda:
   `order_tax_lines` numera por orden de creación. P6b suma `order_item_id`
   a `electronic_invoice_lines` (lo llena `prepare_invoice`).
2. **Varias notas por factura.** El índice
   `electronic_invoices_one_credit_note_uidx` y
   `credit_note_requests_open_uidx` permiten una sola; P6b los cambia por un
   disparador que impide que la suma de las notas pase el total de la
   factura.
3. **`issue_credit_note` v3** emite por solicitud (no por factura), con sus
   líneas y totales prorrateados; la cancelación posterior pide una nota por
   lo que queda.
4. **El XML** ya acepta cualquier línea (`buildCreditNoteXml`); falta la
   prueba con una nota parcial contra `notaCredito_V1.1.0.xsd`.
5. **Probarlo de verdad** solo se puede con el SRI simulado: el RUC de
   pruebas del autor no tiene notas de crédito habilitadas (docs/10).

Cómo quedó: 1) `prepare_invoice` guarda el plato de cada línea desde
`order_tax_lines`; 2) un disparador cuida la suma; 3) `issue_credit_note`
v3 emite por solicitud y lo último de cada línea va exacto; 4) la nota
parcial valida contra el XSD; 5) `verify:schema` la autoriza en el SRI
simulado y `verificar-quitar.sql` 5) prueba el camino entero, también los
libros. Las facturas de antes de P6b siguen bloqueadas para quitar un
plato (no saben qué línea es cada uno).

## 10. 3b · La tarjeta en línea con PayPhone (3b.1 en el PR #126, construida apagada)

Fuentes: docs.payphone.app («Botón de pago por redirección», «Reversar
pago»), consultadas el 21-oct-2026. Plan del dueño: filas 3b.1 a 3b.3 y 9.3.

### Lo que dice PayPhone

- **Preparar:** `POST https://pay.payphonetodoesposible.com/api/button/Prepare`
  con `Authorization: Bearer <token>`. Montos en **centavos** (enteros).
  `amount = amountWithoutTax + amountWithTax + tax + service + tip`.
  Obligatorios: `amount`, `clientTransactionId` (único, nuestro),
  `responseUrl`. Útiles: `storeId`, `reference`, `currency` (`USD`),
  `cancellationUrl`, `lang`, `timeZone` (-5). Responde `paymentId`,
  `payWithCard` y `payWithPayPhone` (las URL del formulario).
- **Volver:** PayPhone manda al cliente a `responseUrl?id=<int>&clientTransactionId=<nuestro>`.
- **Confirmar:** `POST /api/button/V2/Confirm` con `{id, clientTxId}`.
  Responde `statusCode` (3 aprobada, 2 cancelada), `transactionStatus`,
  `transactionId`, `authorizationCode`, `amount` (centavos), `cardBrand`,
  `cardType`, `lastDigits`, `clientTransactionId`, `message`…
- **Plazos:** si no se confirma en **5 minutos**, PayPhone la **reversa
  sola**. El formulario vence a los **10 minutos**.
- **Anular:** `POST /api/Reverse` con `{id}` (o `/api/Reverse/Client` con
  `{clientId}`). Solo **el mismo día, hasta las 23:59** (hora de Ecuador) y
  con el mismo token. Responde `true`, o `{message, errorCode}` (20 = no
  existe).

### Reglas (las hace cumplir la base)

1. Apagado por defecto: `payment_settings.card_online = false`. Solo se
   enciende con la integración «payphone» guardada (token y `storeId`).
2. Solo **domicilio y para llevar** (nunca reserva ni mesa: decisión del
   dueño, plan §1). `create_order` acepta `payment_method = 'tarjeta'` con
   `online_payment = true` solo ahí y con `card_online` encendido.
3. **A PayPhone solo van el monto y un número opaco** (`clientTransactionId`
   aleatorio, no el id del pedido), nunca nombre, cédula ni teléfono.
4. **Nadie marca «pagado» a mano** un pedido de tarjeta en línea: solo la
   confirmación de PayPhone, verificada en el servidor (monto, moneda y
   estado), con `order_mark_paid` y la referencia de PayPhone. Cobrarlo en
   caja da `invalid_state`.
5. **Un pago aprobado se registra una sola vez** (idempotente por
   `clientTransactionId`), aunque el cliente recargue la página de regreso.
6. **Anular el cobro** es una devolución (R3): pasa por la devolución en dos
   pasos (P4b). Al autorizarla el mismo día, el sistema llama a «Reverse»;
   después de ese día, la devolución se hace por transferencia, como hoy.
7. **Un pedido sin pagar en línea vence** (4.2): la tarea de vencidos lo
   anula pasados 20 minutos (el formulario dura 10 y la confirmación 5).

### Piezas

- **Tabla `online_payments`:** pedido, `client_tx_id` único, monto en
  centavos, estado (`preparado`, `aprobado`, `cancelado`, `anulado`,
  `error`), `provider_tx_id`, autorización, marca, tipo y últimos 4 de la
  tarjeta, mensaje, fechas. RLS: la lee quien ve el pedido; nadie escribe
  por la API (solo sus funciones). Nada se borra (R6).
- **Funciones (solo `service_role`):** `online_payment_prepare(order,
  client_ref)` (valida que el pedido es de quien lo pide: el `client_ref`
  del navegador), `online_payment_confirm(jsonb)` y
  `online_payment_reversed(jsonb)`.
- **Edge Function `payphone`:** `prepare` (llama a Prepare con el token de
  Vault), `confirm` (llama a Confirm y registra), `reverse` (desde la
  devolución autorizada). En la pila local y la CI, **`payphone-simulado`**
  responde como PayPhone (como `sri-simulado`).
- **Web:** «Tarjeta en línea» en domicilio y para llevar cuando está
  encendida; después de crear el pedido, redirige a `payWithCard`; la página
  de regreso `/pago/payphone` confirma y lleva al seguimiento.
- **Panel:** la tarjeta del pedido muestra «Pagado en línea · Visa crédito ·
  aut. 123456 · ••••4242». Configuración → Pagos: el interruptor (solo con
  la integración guardada). Configuración → Integraciones: token y `storeId`.
- **Factura:** forma de pago de tarjeta (código del SRI de tarjeta de
  crédito o débito según `cardType`).

### Lo que espera al dueño

Las claves (token y `storeId`) en Integraciones, el dominio propio (PayPhone
solo funciona en el dominio registrado), la «notificación externa», la
política nueva (9.1/9.2) y la pregunta d) al contador (retenciones y
comisión de PayPhone).

### Hecho en 3b.1 (PR #126, migración `20261016160000`)

- La base: el interruptor `card_online` (con su guardia), `orders.online_payment`,
  `online_payments`, `create_order` v17, `confirm_payment` v2, las tres
  funciones del pago, la tarea de vencidos (20 minutos) y el seguimiento.
- Las Edge Functions `payphone` y `payphone-simulado`, y `integrations` con la
  prueba del token.
- Pruebas: `verificar-tarjeta-en-linea.sql` y `verify:schema` §8p-bis (de
  punta a punta con el simulado: las claves, el interruptor, el pedido, el
  formulario, la confirmación y el seguimiento).
- 3b.3 se hizo después (PR #127, abajo).

### Hecho en 3b.2 (PR #127, sin migración)

- **La web:** «Tarjeta en línea» en domicilio y para llevar cuando está
  prendida (`allowedPayments`); viaja como «tarjeta» con `online_payment`.
  Al confirmar, el teléfono guarda el `client_ref` (`lib/online-payment.ts`)
  y va al formulario de PayPhone; si no abre, al seguimiento.
- **La vuelta:** `/pago/payphone` confirma con la Edge Function y lleva al
  pedido; si no se completó, dice por qué (`errors.*`) y deja volver.
- **El seguimiento:** «Pago con tarjeta pendiente» y «Pagar con tarjeta»
  (solo desde el teléfono que pidió) mientras siga pendiente y sin un pago
  aprobado; avisa que a los 20 minutos se anula solo.
- **El panel:** el interruptor en Configuración → Pagos (la base pide las
  claves), la tarjeta de PayPhone en Integraciones (token y Store ID,
  probados con PayPhone) y «en línea (PayPhone)» en la tarjeta del pedido.
- Pruebas: `tarjeta-en-linea.test.ts` y `tarjeta-en-linea.spec.ts` (de punta
  a punta con el simulado).

### Hecho en 3b.3 (PR #127, migración `20261016170000`)

- **Anular el cobro en línea va por la devolución en dos pasos (R3).** Al
  autorizar una devolución (cancelar, anular o revertir) de un pedido pagado
  en línea, el panel le pide a la Edge Function `payphone` que lo anule en
  PayPhone, con la sesión de quien autorizó. `online_payment_reverse_info`
  solo responde a esa persona, y solo por el total y el mismo día (hasta las
  23:59 de Ecuador). Si no se puede, el panel dice que se devuelva por
  transferencia. Quitar un plato es una parte del total: siempre por
  transferencia.
- **La factura:** con tarjeta en línea, `prepare_invoice` v6 usa el tipo de
  tarjeta que aprobó PayPhone (crédito 19, débito 16); si no lo sabe, el de
  Configuración → Facturación.
- Pruebas: `verificar-tarjeta-en-linea.sql` 5) y `verificar-sri.sql` 9).

### F-140 (25-oct, migración `20261027250000`)

- **La anulación ya no depende de la pestaña de quien autoriza.** Al
  autorizarse la devolución del total de hoy, la base deja la anulación
  debida; la tarea `payphone-reverse` (cada 5 minutos, sin pausa) la
  reintenta con la acción `reverse_pending` de la Edge Function hasta el fin
  del día o 12 intentos, y la tarjeta del pedido dice si está pendiente o si
  hay que devolver por transferencia.
- Prueba: `verificar-tarjeta-en-linea.sql` 6).

