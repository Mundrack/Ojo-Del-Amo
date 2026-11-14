# Explorador «ordenes-contabilidad» (plan maestro, 29-oct madrugada)

> Informe de solo lectura de un agente Fable/Opus del flujo de planificación. Lo que dice se verifica antes de darlo por hecho (plan, §14.6).

*Explorador «órdenes-contabilidad» · solo lectura · 29-oct-2026*

# Órdenes, contabilidad y nómina: mapa, invariantes, hallazgos y el Excel del contador

**Cómo leer las marcas:**
- **[código]**: lo leí en el SQL o el TS vigente. Para las funciones SQL usé `node scripts/sql-vigente.mjs`, que solo lee `supabase/migrations`.
- **[docs]**: lo dice un documento y no lo volví a comprobar.
- **[no verificado]**: no lo pude comprobar sin base de datos.

**Límites de esta revisión:**
- No corrí ninguna prueba ni consulté ninguna base.
- No leí `supabase/functions` del árbol de trabajo; solo `git grep`/`git ls-tree` sobre `HEAD`.
- No toqué ningún archivo del repo.
- Las funciones de F-247 (migración `20261028021000`, en curso) las cito, pero no las auditú porque están cambiando.

---

## 0. Resumen ejecutivo

### Hallazgos nuevos (no están en `docs/41`)

| Id provisional | Gravedad | Qué pasa, en corto | Evidencia |
| --- | --- | --- | --- |
| **N1** | Media (decide el dueño) | Toda orden de «Nueva orden» nace en «preparando». Por eso **nunca se puede «Cancelar»**: una orden registrada por error solo se **anula**, con `orders.adjust` y contraseña, y **todos sus insumos se van a merma** aunque nadie cocinó nada. Si ya estaba cobrada, se rige por R1: no se devuelve, salvo que la falla sea del restaurante o la orden esté duplicada. F-246 extendió esto a las órdenes cobradas al crearlas. | `lib/order-payload-pure.ts:217` (antes de F-246: `paidNow ? "entregado" : "preparando"`, commit `e07e78a^`)<br>`order_kitchen_started` (`20261016047000:87`) toma `status <> 'nueva'` o el evento `creado` hacia preparando<br>`cancel_order` (`20261027100000:23`) responde «La cocina ya empezó»<br>`void_order` (`20261027160000:1041`) → `order_void_waste` (`20261016047000:116`) devuelve y da de baja como merma todo `stock_consumed`<br>Ni `docs/03` ni `docs/dueno/manual/ordenes.md` lo dicen |
| **N2** | Media (amplía F-241) | Con la sesión del dueño, un PATCH a `orders` puede cambiar columnas que no cuida ningún guardián:<br>• `cash_session_id`: mueve un cobro en efectivo a otro turno, incluso uno cerrado. Cambia `cash_expected` y la Caja por caja en los libros.<br>• `branch_id`: mueve la venta de sucursal y de RUC en los libros.<br>• `order_type`: reserva ↔ otro tipo. Cambia el anticipo diferido de `acct_order_target`, el stock aplazado y el servicio.<br>• `payment_receipt_url` y `receipt_deadline_at`: se salta `receipt_claim` / `receipt_in_use` (F-85) y «sin captura no hay cocina».<br>• `reservation_date`.<br>F-241 solo nombra `created_at` y `state_changed_at`. | `orders_staff_guard` sale temprano con `is_admin()` (`20261016070000_reserva_stock_el_dia.sql:921`)<br>Columnas de `trg_orders_action_guard` (`20261024035000:181-184`)<br>Columnas de `trg_orders_amounts_guard` (`20261027480000:36-39`)<br>Columnas de `trg_orders_stock_guard` (`20261016046000:410-413`)<br>`trg_orders_cash_session` solo corre `before insert or update of payment_status` (`20261012180000:161-163`)<br>Policy `orders_update_admin_or_staff` (`20261012150100:340`)<br>[código; probar con un ensayo que se deshace] |
| **N3** | Baja | Una persona del personal con `orders.update_status` o `payments.confirm` puede cambiar por PATCH `stock_deferred`. Si lo pasa a `false` en una reserva, la cocina la empieza y **no descuenta sus insumos**: `order_status_guard` solo descuenta si `stock_deferred` es true y `stock_consumed` es nulo. | `stock_deferred` está en `c_staff_columns` de `orders_staff_guard`<br>`trg_orders_stock_guard` solo mira `stock_consumed` y `stock_restored_at`<br>`order_status_guard` (`20261027110000:196`, rama 4.4)<br>[código; probar] |
| **N4** | Media (pregunta al contador) | La **provisión de vacaciones (2.1.11) nunca se libera cuando la persona goza sus vacaciones**. Solo baja en una salida. Cada mes se provisiona `bruto/24` (5.2.07) y los días de vacaciones se pagan como sueldo normal (5.2.01): el gasto queda contado dos veces (≈1/24 del bruto al año) y el pasivo crece sin tope. Finanzas (F-212) suma `employer_cost`, que incluye esa provisión. Es el gemelo contable de F-200. | `acct_payroll_target` (`20261013120000:921`) solo acredita `vacation_provision`<br>`acct_termination_target` (`…:1040`) es el único que la debita<br>`employee_leaves.paid_by` nace 'empleador' (`20261013050000:109`), así que `payroll_paid_units` paga esos días<br>El Excel del contador hace lo mismo (`AO = (K+R)/24` cada mes) |
| **N5** | Baja (limpieza) | El rol `tips_payable` («2.1.13 Propinas y 10 % por distribuir») se siembra y **es obligatorio**: `acct_generate_core` no genera si un rol no tiene cuenta. Pero ningún asiento lo usa desde que F-136 creó «2.1.17 Servicio por distribuir al personal». Quedan dos pasivos del «10 %» y uno está muerto. | `git grep tips_payable` → solo semillas y `ledger_roles` (`20261013110000:126`; `acct_seed_chart` en `20261027620000:614`) |
| **N6** | Baja (diseño) | Compras y gastos fijos van siempre a la **sucursal principal y su RUC**: `acct_purchase_target` y `acct_expense_target` usan `default_branch_id()`. Además `purchases` y `expenses` no tienen `branch_id`. Con dos sucursales o dos RUC, los libros por sucursal o por RUC salen mal. Hoy hay una sola. | `20261016110000:744`; `20261013120000:861`; `20261007100100_tablas.sql:180` |
| **N7** | Baja (pregunta al contador) | Las multas de nómina van a **otros ingresos** (4.2.03). El Excel del contador las lleva a un **pasivo** («MULTAS», 2010516). | `acct_payroll_target` (clave `other_income_fines`) |
| **N8** | Media (pedido del dueño) | **No hay un «rol general» descargable** (CSV o XLSX con todas las personas y todos los rubros), como el Excel del contador. Hoy hay: roles para imprimir (PDF desde el navegador), el libro diario y otros reportes en CSV, el RDEP en XML, el CSV de Salarios en Línea, el 107 y hojas de datos. | §3.5 |
| **N9** | Media (si el negocio lo usa) | El sistema no tiene **«IESS asumido»**: el empleador paga el aporte personal. El Excel sí lo tiene. Tampoco está en la lista de F-205. | `payroll_adjustments_kind_check` (`20261013060000:134`); no hay columna ni rubro |
| **N10** | Baja | El gasto de personal junta sueldo, horas extra, recargos y bonos en una sola cuenta (5.2.01, `payroll_salaries`). El Excel los separa en 510101, 510108, 510107 y 510109. | `acct_payroll_target` |
| **N11** | Riesgo de calendario | El SBU 482 se sembró con `applies_to = null`. Una nómina de enero de 2027 usaría **482 sin avisar** si nadie aprueba el SBU 2027. En cambio, la tabla del IR, la fracción básica y la canasta terminan el 31-12-2026, así que esa nómina **falla con un mensaje** hasta que se aprueben las de 2027 (es por diseño, G07/G08). | Semillas de `20261013020000:514-516, 547-548, 572-585` |

### Ya registrado y sigue abierto

- F-200 a F-205 (nómina).
- F-215: el IVA de las compras no se separa y no hay datos del proveedor.
- F-216: los pagos de las deudas no se registran solos (solo el manual).
- F-241: `created_at` y `state_changed_at` del dueño.
- F-139 y F-172: centavos del IVA por línea (riesgo aceptado).
- La revisión del 25-oct (`docs/dueno/informes/revision-2026-10-25/README.md`) ya probó con números el rol, los décimos, los fondos, la liquidación y las utilidades: dan lo de ley.

### El Excel en tres frases

- Es una nómina de **otra empresa, en Excel**, con 3 hojas: rol general, asiento con reparto por proyectos y comprobante individual.
- Las **tasas coinciden con el sistema**: 9,45 % personal, 12,15 % patronal (= 11,15 + 0,5 IECE + 0,5 SECAP), 21,6 % en total, SBU 482, divisor 240, ×1,5 y ×2.
- **No calcula el IR, el recargo nocturno, la jornada parcial ni la proporción de los fondos.** Tiene **errores probables**: viáticos dentro de la base del IESS, 21,6 % escrito fijo en una fórmula, un borde de 31 días y bases que no coinciden entre sí. Con el SBU puro, el sistema da 556,94 de neto y 681,13 de costo; el Excel da 556,96 y 681,15 (§4.5).

---

## 1. Órdenes

### 1.1 Mapa de flujos

Versión vigente de cada función según `sql:vigente`. Las secciones son títulos de `docs/03-pedidos.md`.

| # | Flujo | Entrada (UI / lib) | Funciones SQL (migración vigente) | Sección de `docs/03` | Pruebas de hoy |
| --- | --- | --- | --- | --- | --- |
| 1 | Pedido web (cliente o invitado) | `components/public/guided/GuidedOrder.tsx` (`useOrderSubmit`)<br>`lib/services/orders.ts:205`<br>`lib/services/receipts.ts` | `reserve_receipt_upload` → Storage<br>→ `create_order` (vigente en `20261028021000`, F-247 en curso; la anterior es la de F-18, `20261028017000`)<br>→ `track_orders_v2`<br>Después: `attach_order_receipt`, `discard_receipt`<br>`get_payment_options` | «La solución: create_order»<br>«El contrato de la respuesta»<br>«Formas de pago del público (1.7)»<br>«El recorrido completo del cliente»<br>«El pedido guiado (6.1 A-2)»<br>«El comprobante después (6.4)»<br>«Seguimiento sin cuenta» | `verify:schema` §5, §5b–§5e y §6 (20 pedidos contra 10 unidades)<br>`verificar-pedido-guiado.sql`<br>`verificar-comprobante-despues.sql`<br>`verificar-capturas-con-tope.sql`<br>e2e `pedido-guiado`, `pagos`, `pedidos`<br>unitarias `order-flow-pure`, `pedido-guiado`, `comprobante-despues`, `order-tracking` |
| 2 | «Nueva orden» del panel | `components/admin/NewOrderModal.tsx`<br>`components/admin/order/guided/PanelOrderPanel.tsx`<br>`lib/order-flow/use-panel-order.ts`<br>`lib/order-payload-pure.ts:217` (`status: "preparando"`, F-246) | `menu_portions_available` (`20261028020000:43`)<br>→ `create_order` (o `create_reservation`) | «Quién llama a create_order»<br>«Platos agotados al elegir»<br>«La orden del panel va a la cocina… (F-246 y F-247)» | `tests/unit/cobro.test.ts`<br>`verificar-platos-agotados.sql`<br>e2e `nueva-orden-guiada.spec.ts` |
| 3 | Cobro | `components/admin/order-card/ChargeDialog.tsx`<br>`lib/services/payments.ts:61`<br>`lib/services/billing-lookup.ts` | `get_charge_rule` (`20261027080000:922`)<br>`billing_buyer_lookup` (`20261028019000:51`, F-245)<br>`confirm_payment` (vigente en `20261028021000:1284`)<br>→ `order_mark_paid` (`20261016020000:494`)<br>→ disparador `orders_cash_session`<br>→ disparador diferido `orders_auto_invoice`, pasado a inmediato<br>→ `prepare_invoice` (`20261027450000:1809`)<br>→ `sri_dispatch_now` | «Cobrar y revertir (3.3 y 3.4)»<br>«Factura automática e inmediata al cobrar»<br>«El 10 % de servicio en el local» | `verificar-reautenticacion-pedidos.sql`<br>`verificar-semilla-r37-fuera.sql`<br>`verificar-datos-por-cedula.sql`<br>`verificar-servicio-en-mesa.sql`<br>`verify:schema` §5, §8o, §8u2<br>e2e `cobro.spec.ts` |
| 4 | Factura al cobrar y ventas sin comprobante | Automático; Gerencia → Facturación | `orders_auto_invoice`<br>`prepare_invoice`<br>`sri_invoice_amount` (`20261027450000:105`)<br>`sri_final_consumer_cap` (`20261016020000:311`)<br>`prepare_uninvoiced` (`20261016030000:606`)<br>`orders_credit_note_request` (`20261016120000:463`) | «Factura automática…» y `docs/22` | `verificar-sri.sql`<br>`verificar-sri-s15.sql`<br>`verificar-facturacion-apagada.sql`<br>`verificar-reserva-factura.sql`<br>`verificar-factura-reemitida.sql`<br>`verificar-nota-*.sql`<br>e2e `facturacion*.spec` |
| 5 | Estados de cocina | Tarjeta (PATCH de `status` con `.eq` del estado actual)<br>`lib/services/order-adjust.ts` (`reopen_order`, `close_not_picked_up`) | Disparadores:<br>• `order_status_guard` (`20261027110000:196`)<br>• `orders_action_guard` (`20261028017000:57`)<br>• `orders_staff_guard`<br>• `orders_refund_hold`<br>• `orders_state_changed_at`<br>Funciones: `reopen_order` y `close_not_picked_up` (`20261027080000:971/1040`) | «Stock al cancelar, reactivar o borrar»<br>«Las decisiones chicas del flujo (B6.6)» | `verificar-decisiones-del-flujo.sql`<br>`verificar-ordenes-historial.sql`<br>`verify:schema` §7 y §8z<br>e2e `cancelar.spec`, `ordenes.spec` |
| 6 | Cancelar, anular, devolver en dos pasos y revertir | `lib/services/authorize.ts:103-112`: lista de las RPC que se llaman con el JWT de quien autoriza<br>`lib/services/order-adjust.ts` | `cancel_order` (`20261027100000:23`)<br>`void_order` (`20261027160000:1041`) → `order_void_waste`<br>`request_refund` → `decide_refund` (`20261027460000:15`) → `order_refund_execute`<br>`request_revert` → `decide_refund` (tipo revert)<br>`refund_requests_expire` (72 h)<br>`revert_payment` queda como **resto**: solo responde `revert_request_required`, conserva EXECUTE para `authenticated` y ningún cliente la llama | «Cobrar y revertir»<br>«Cancelar y anular (3.5, P4)»<br>«Devolución en dos pasos (P4b)»<br>«Los botones de la tarjeta… (P4c)» | `verificar-cancelar.sql`<br>`verificar-anular.sql`<br>`verificar-pedidos-vencidos.sql`<br>`verify:schema` §8w<br>e2e `cancelar.spec` |
| 7 | Quitar un plato | «Más» → «Quitar un plato» | `request_item_removal` (`20261027450000:1204`)<br>→ `decide_refund` (removal) → `order_remove_item`<br>`order_removal_blocker` | «Quitar un plato con devolución (P6a)» | `verificar-quitar.sql`<br>`verificar-quitar-con-rechazada.sql` |
| 8 | Corregir un plato y dar una cortesía | «Más» | `correct_order_item` (`20261027080000:520`)<br>`add_courtesy_item` (`20261027240000:1159`)<br>→ `order_take_stock`, `order_adjustments` | «Corregir un plato y dar una cortesía (P5)» | `verificar-ajustes.sql`<br>`verificar-reautenticacion-ajustes.sql`<br>`verificar-perdidas*.sql` |
| 9 | Reservas por cuentas y anticipo | `lib/services/reservations.ts`<br>`lib/services/reservation-panel.ts`<br>`lib/services/reservation-refund.ts` | `create_reservation` (`20261028010000:1264`)<br>`add_reservation_account`, `add_order_items` (`20261027620000:399`)<br>`move_reservation_item`, `merge_reservation_accounts`<br>`cancel_reservation(_account)`, `reschedule_reservation`<br>`register/verify_reservation_payment`, `reservation_apply_advance`<br>`request/decide_reservation_refund`<br>`close_no_show_reservation`<br>`reservations_closeout_daily`, `reservations_close_when_paid` | «Las reservas por cuentas»<br>«La reserva descuenta su stock el día…»<br>«Los restos…»<br>«El anticipo de una reserva…» | `verificar-reservas.sql`<br>`verificar-reserva-stock.sql`<br>`verificar-anticipo-devolucion.sql`<br>`verificar-anticipo-revision.sql`<br>`verificar-alergias-cuenta.sql`<br>`scripts/verificar-bloqueo-reservas.mjs` (dos sesiones; en la CI y en `ci:local`)<br>e2e `reservas-panel`, `reservas-cuentas` |
| 10 | Turnos de caja | `lib/cash.ts`; Gerencia → Caja | `open_cash_session` (`20261027230000:29`)<br>`close_cash_session` (`20261027290000:73`)<br>`cash_close` (`20261027230000:150`)<br>`cash_expected` (`20261017030000:1890`)<br>`register_cash_movement`, `decide_cash_movement`<br>`cash_voids`, `cash_open_tabs`<br>Disparador `orders_cash_session` | «Cambios de G05, turnos de caja» | `verificar-cajas-y-arbol.sql`<br>`verificar-caja-retiros.sql`<br>`verificar-caja-supervision.sql`<br>`verificar-comprobantes-caja.sql`<br>e2e `caja.spec`<br>unitaria `turnos-de-caja` |
| 11 | Domicilio y motorizados | `lib/services/delivery.ts` | `delivery_fee_quote` y `delivery_origin` (dentro de `create_order`)<br>`dispatch_order` (`20261027080000:861`)<br>`mark_driver_paid` | «H15a», «H17», «DR22» | `verificar-domicilio-cercano.sql`<br>`verificar-plazo-motorizados.sql`<br>`verify:schema` §8c y §8e<br>e2e `envios`, `tarifa-envio` |
| 12 | Comprobante de transferencia | `lib/services/receipts.ts` | `reserve_receipt_upload`, `receipt_claim`, `receipt_in_use`<br>`attach_order_receipt` (`20261028010000:70`)<br>`order_receipt_missing`<br>`cancel_expired_unpaid` (`20261027110000:85`) → `cancel_unpaid_batch` | «Formas de pago del público»<br>«El comprobante después»<br>«Anular a tiempo lo que no se paga» | `verificar-comprobante-despues.sql` §1–§9<br>`verificar-capturas-con-tope.sql`<br>`verify:schema` §3 y §5e |
| 13 | Tarjeta en línea (construida y apagada) | Edge Function `payphone` (en HEAD) | `online_payment_prepare` (`20261016160000:1292`)<br>`online_payment_confirm` (`20261027190000:17`)<br>`online_payment_voided`, `online_payments_reverse_due` (`20261027250000`)<br>→ `order_mark_paid`; `order_online_reverse` | «Tarjeta en línea (3b)» y `docs/39` §10 | `verificar-tarjeta-en-linea.sql`<br>unitaria `payphone.test.ts` |
| 14 | Agregar platos a un ticket sin cobrar (F-247, en curso) | `components/admin/order-card/AppendItemsDialog.tsx` (sin seguimiento) | `append_order_items`, `order_items_blocker`, `order_accepts_items` | «La orden del panel va a la cocina… (F-247)» | `verificar-agregar-platos-ticket.sql`<br>unitarias `agregar-platos-ticket*.test.ts` |

### 1.2 Las invariantes de `docs/03` y cómo se prueban hoy

| # | Invariante | Pruebas que la cuidan [docs + `suite.json`] |
| --- | --- | --- |
| 1 | `create_order` es la única vía para crear pedidos; nadie inserta por la API | `verify:schema` §2 y §8u2 (INSERT → 403)<br>`verificar-reautenticacion-pedidos.sql`<br>`revoke insert` en `20261016020000:1733` [código] |
| 2 | No se confía en el precio, el total ni el estado que manda el cliente | `verify:schema` §5 |
| 3 | Todo bloqueo de inventario va ordenado por id | `verify:schema` §6<br>`scripts/verificar-bloqueo-stock.mjs` y `verificar-bloqueo-reservas.mjs` (CI: `.github/workflows/ci.yml:219-229`; `ci-local.mjs:107-108`)<br>Prueba de carga `scripts/carga/create-order.mjs`<br>[código: recorrí las 19 funciones que bloquean insumos; los bloqueos de varias filas llevan `order by id` y los de una fila son de un solo insumo] |
| 4 | Se verifica que todo alcance antes de escribir | §5 y §6; `verificar-ajustes.sql` (`order_take_stock`); `verificar-agregar-platos-ticket.sql` |
| 5 | El cliente revisa `error` **y** `result.ok` | Convención; unitarias `errores-sql` y `validation-y-errores` |
| 6 | `stock_restored_at` marca si el stock ya volvió | `verify:schema` §7; `verificar-cancelar.sql` |
| 7 | Un pedido del admin nunca lleva `customer_id` | `verify:schema` §5 (H11a) |
| 8 | La forma de pago del público la decide `create_order` | §5d; unitarias `formas-de-pago` y `order-flow-pure`; e2e `pagos.spec` |
| 9 | Lo que ve el personal sin historial sale de una sola función (`order_visible_without_history`) | §8z; `verificar-ordenes-historial.sql`; unitaria `ordenes-historial` |
| 10 | El cobro y su reversión van solo por RPC | `verificar-reautenticacion-pedidos.sql`; `verificar-semilla-r37-fuera.sql`; §8o y §8u2; e2e `cobro.spec` |
| 11 | Cancelar y anular van solo por RPC | `verificar-cancelar.sql`; `verificar-anular.sql`; §8w; e2e `cancelar.spec` |
| 12 | Las líneas solo las cambian las RPC | `verificar-ajustes.sql` 3 (F-45); `verificar-quitar.sql`; `verificar-reservas.sql` |
| 13 | Los montos los calcula la base (`trg_orders_amounts_guard`) | `verificar-servicio-en-mesa.sql`; F-47 en `verificar-ajustes.sql` |
| 14 | El anticipo se cuenta una sola vez | `verificar-reservas.sql` §10–§14; `verificar-anticipo-*.sql`; `verificar-sembrador-finanzas.sql` §2 |
| 15 | «Agrégale» va en líneas propias y las alergias solo con el permiso de salud | `verificar-pedido-guiado.sql`; `verificar-alergias-cuenta.sql` |
| 16 | Sin captura no hay cocina | `verificar-comprobante-despues.sql`; §5e; e2e `pagos.spec` |
| 17 | «Volver a la cocina» y «No retirado» van solo por RPC | `verificar-decisiones-del-flujo.sql`; e2e `cancelar.spec` |
| 18 | El historial se lee por `order_history` y las vistas solo se leen | `verificar-ordenes-historial.sql`; `scripts/verificar-privilegios.mjs` |
| 19 | Una orden cobrada nunca recibe más platos | `verificar-agregar-platos-ticket.sql` (F-247, en curso) |

**Huecos que estas pruebas no cubren** [código]:
- **N2**: ninguna prueba hace un PATCH del dueño sobre `cash_session_id`, `branch_id`, `order_type` ni `payment_receipt_url`.
- **N3**: ninguna prueba hace un PATCH del personal sobre `stock_deferred`.
- **N1**: ninguna prueba cancela una orden del panel recién creada. La de F-246 solo revisa el TypeScript (`cobro.test.ts`).

**Para comprobar N2 y N3 sin riesgo:** una transacción que se deshace, con `set local role authenticated` y `request.jwt.claims`, como hacen las suites SQL. Puede ir en la próxima `ci:local` sobre base nueva o como ensayo que se deshace. Un ejemplo: PATCH de `cash_session_id` de un cobro hacia un turno cerrado y medir `cash_expected` antes y después.

### 1.3 Documentación desactualizada en `docs/03`

1. **La invariante 10 (línea 1901)** todavía dice que la reversión va por `revert_payment` con contraseña. Desde P4c (líneas 1212-1214) va en dos pasos: `request_revert` y luego `decide_refund`.
2. **La tabla de «Cancelar y anular» (línea 1085)** dice, para `entregado cobrado`: «Nada todavía … llega en P6». P6a ya existe, y Q-B6.10 decidió que no se devuelve.
3. **El párrafo «Pendiente antes de facturar en producción (9.4)… hoy la venta sale de los libros. Va con P6» (líneas 1097-1102)** ya no vale: `acct_order_target` vigente aplica F-24 y deja la pérdida en `service_losses`.
4. **`docs/36` §5 no tiene** los asientos de:
   - los pagos del anticipo (`reservation_payment`);
   - la devolución y lo retenido del anticipo (`reservation_refund` / `reservation_retained`, B11.5);
   - el servicio en 2.1.17 (F-136);
   - la depreciación y las bajas (`depreciation_period`, `asset_event`; están solo en `docs/37`).

---

## 2. Contabilidad

**Notas generales:**
- Es un módulo vendible: `module_contabilidad`, apagado por defecto.
- Lleva un libro por RUC y líneas por sucursal.
- Los asientos automáticos usan **roles**, no códigos de cuenta. Cada negocio asigna su cuenta a cada rol: `ledger_role_accounts` (`docs/36` §2).

### 2.1 El plan de cuentas sembrado

`acct_seed_chart` está en `20261027620000_anticipo_revision_2.sql:570` y tiene 6 versiones. Solo agrega lo que falta.

| Grupo | Cuentas (código · rol) |
| --- | --- |
| **1.1 Activo corriente** | 1.1.01 Caja `cash_on_hand`<br>1.1.02 Efectivo por depositar<br>1.1.03 Bancos<br>1.1.04 Tarjetas por cobrar<br>1.1.05 Anticipos a empleados<br>1.1.06 Inventario A&B<br>**1.1.07 IVA en compras: ningún asiento la usa (F-215)**<br>1.1.90 Cobros por identificar<br>1.1.91 Caja por clasificar |
| **1.2 Activo no corriente** | 1.2.01 PP&E; los roles de activos los siembra `asset_seed_accounts` (G15)<br>1.2.02 Impuesto diferido |
| **2.1 Pasivo corriente** | 2.1.01 Proveedores<br>2.1.02 Compras por conciliar<br>2.1.03 Gastos por pagar<br>2.1.04 Motorizados<br>2.1.05 IVA ventas<br>2.1.06 Retenciones del IR en relación de dependencia<br>2.1.07 IESS por pagar<br>2.1.08 Sueldos por pagar<br>2.1.09 D13 por pagar<br>2.1.10 D14 por pagar<br>2.1.11 Provisión de vacaciones<br>2.1.12 Descuentos de nómina<br>**2.1.13 Propinas y 10 %: sin uso (N5)**<br>2.1.14 Valores por devolver<br>2.1.15 Participación de trabajadores<br>2.1.16 Anticipos de clientes<br>**2.1.17 Servicio por distribuir (F-136)** |
| **3 Patrimonio** | 3.1 Capital<br>3.2 Resultados acumulados<br>3.3 Resultado del ejercicio |
| **4 Ingresos** | 4.1.01 Ventas con tarifa general<br>4.1.02 Ventas con tarifa 0 %<br>4.1.03 Ventas no objeto o exentas<br>4.1.04 Envío<br>4.1.09 (−) Devoluciones en ventas<br>4.2.01 Sobrantes de caja<br>4.2.02 Impuesto diferido<br>4.2.03 Multas<br>4.2.04 Anticipos retenidos |
| **5 Costos y gastos** | 5.1.01 Costo A&B<br>5.2.01–5.2.10 personal: sueldos; aporte patronal; IECE+SECAP; D13; D14; fondos de reserva; vacaciones; indemnizaciones; participación; salario digno<br>5.3.01 Gastos por clasificar<br>5.3.02 Envíos<br>5.3.03 Faltantes de caja<br>5.3.04 Redondeo<br>5.3.05 Cortesías y pérdidas<br>5.5.01 Pérdida o ganancia en venta de activos |

### 2.2 Los asientos automáticos

El motor es `acct_sync_source` (`20261013120000:421`). Cada origen pasa por `acct_source_target` (`20261027580000:538`).

| Origen (`source_type`) | Función (migración) | Al debe | Al haber | Fecha |
| --- | --- | --- | --- | --- |
| Venta cobrada (`order`) | `acct_order_target` (`20261027450000:2047`) | Caja (con su caja), Bancos, Tarjetas o Cobros por identificar, por `total − anticipo aplicado`<br>Anticipos de clientes, por lo aplicado | Ventas según la tarifa (`acct_revenue_role`)<br>Envío<br>IVA ventas<br>**2.1.17 servicio** (no es venta)<br>Redondeo, con aviso si pasa de 0,05 | Día del cobro (`paid_at`); un cambio posterior entra el día del cambio |
| Reserva cobrada sin entregar (R4) | Ídem | La forma de pago | Anticipos de clientes; la venta y el IVA entran al entregarla | Ídem |
| Factura autorizada en producción y nota de crédito (F-24) | Ídem | Las líneas de la factura menos las NC autorizadas<br>Lo devuelto sin NC: `service_losses` (consumidor final) o `sales_returns` | — | — |
| Cancelada o reembolsada | Ídem | Valores por devolver<br>Si el turno ya se contó, Caja y Valores por devolver | — | Día del cambio |
| Pago del anticipo (`reservation_payment`) | `acct_reservation_payment_target` (`20261017030000:1920`) | Caja o Bancos | Anticipos de clientes | — |
| Devolución del anticipo (`reservation_refund`) | `…_refund_target` (`20261027590000:567`) | Anticipos de clientes | Bancos (si fue transferencia) o Valores por devolver | — |
| Anticipo retenido (`reservation_retained`) | `…_retained_target` (`20261027580000:500`) | Anticipos de clientes | 4.2.04 Anticipos retenidos | — |
| Motorizado despachado (`driver_cost`) | `acct_driver_cost_target` | 5.3.02 Envíos | 2.1.04 Motorizados | Despacho |
| Movimiento de caja | `acct_cash_movement_target` | Entrada: Caja | La cuenta elegida, por clasificar o efectivo por depositar | Día del movimiento |
| Cierre de turno | `acct_cash_close_target` | Faltante: 5.3.03 | Sobrante: 4.2.01; la contrapartida es Caja | Día del cierre |
| Compra (`purchase`) | `acct_purchase_target` (`20261016110000:744`) | **Total** a Costo A&B (método periódico), Inventario (perpetuo) o la cuenta elegida | 2.1.02 Compras por conciliar | Día de la compra; **sucursal principal (N6); sin IVA aparte (F-215)** |
| Gasto fijo (`expense`) | `acct_expense_target` (`20261013120000:861`) | La cuenta elegida o 5.3.01 | 2.1.03 Gastos por pagar | Último día del mes; sucursal principal |
| Costo de ventas del día (`inventory_day`, solo método perpetuo) | `acct_inventory_day_target` (`20261016050000:550`) | 5.1.01 Costo<br>5.3.05 merma y cortesías (R5) | 1.1.06 Inventario | — |
| Nómina cerrada (`payroll_run`) | `acct_payroll_target` (`20261013120000:921`) | 5.2.01 bruto<br>5.2.02 11,15 %<br>5.2.03 IECE+SECAP<br>5.2.04 D13<br>5.2.05 D14<br>5.2.06 fondos<br>5.2.07 vacaciones | 2.1.08 neto<br>2.1.07 (personal + patronal + IECE + SECAP + fondos al IESS)<br>2.1.06 IR<br>1.1.05 anticipos<br>2.1.12 descuentos<br>**4.2.03 multas (N7)**<br>5.3.03 faltantes<br>2.1.11 provisión de vacaciones<br>2.1.09 y 2.1.10 provisiones de décimos | Último día del mes; **falla si un rol no cuadra con `employer_cost`** |
| Salida (`termination`) | `acct_termination_target` (`…:1040`) | 2.1.09 / 2.1.10 / 2.1.11 (las provisiones)<br>5.2.08 indemnizaciones<br>5.2.01 lo demás | 2.1.12 descuentos<br>2.1.08 neto | Día de la salida |
| Utilidades (`profit_sharing`) | `acct_profit_sharing_target` (`…:1099`) | 5.2.09 y 5.2.10 | 2.1.15 | 31 de diciembre |
| Depreciación (`depreciation_period`) y bajas o impuesto diferido (`asset_event`) | `20261013140000:1092/1135` | Gasto de depreciación<br>Pérdida o ganancia<br>Activo por impuesto diferido | Depreciación acumulada<br>Costo<br>Ingreso por impuesto diferido | — |

**Lo que no se registra solo** (F-216; ver `docs/dueno/manual/contabilidad.md`):
- los pagos de sueldos, IESS, IR, IVA y proveedores;
- las comisiones de tarjeta y de banco;
- el reparto del 10 % (2.1.17);
- los préstamos y los retiros del dueño;
- el IR del negocio.

**Tampoco hay** (es diseño, no error) [código]:
- una cuenta por cobrar a clientes: una venta se reconoce al **cobrar** (pregunta 48 de `docs/25` §8);
- la declaración de IVA (104) ni el ATS: `compliance_filing_*` solo cubre IESS, 103, RDEP, 107 y MDT.

### 2.3 Reglas que valen para todos los asientos

- **El IVA de una venta** sale de `order_tax_lines` (`20261016120000:100`): la misma regla que la factura, con el precio sin IVA a 6 decimales y la base y el IVA redondeados por línea.
- **La tarifa** sale de `sri_tax_rate` (`20261012190000:281`) y `tax_rate_periods`, con la semilla «15 % desde 2024-04-01, Decreto Ejecutivo 198» (`:37-39`). Con RIMPE Negocio Popular, la tarifa es 0.
- **Los casos de libro** de `docs/36` §5 (17,00 / 14,78 / 2,22 y otros) se prueban en `verificar-contabilidad.sql` §3.
- **Cuatro ojos y lo aprobado no cambia** (`docs/36` §3): los asientos automáticos nacen en borrador y los aprueba `accounting.approve`.
- **Un cambio después de aprobar** nace como asiento de diferencia; lo aprobado no se toca.

### 2.4 Meses, ejercicio, libros y reportes

- **El cron `accounting-daily`** corre a las 04:15. «Generar borradores» trabaja por tandas de 150 (`acct_generate_core`, `20261027580000:594`; `acct_generate_scheduled`). Se niega si algún rol no tiene cuenta (por eso N5 importa).
- **Antes de cerrar un mes** (`acct_before_close`, `20261023100000:22`) pasa lo pendiente a borradores.
- **Cerrar o reabrir un mes** (`acct_set_period_status`, `20261013110000:1301`): numera sin huecos, y solo se reabre el último mes cerrado, con motivo.
- **El cierre del ejercicio** (`acct_close_year`, `20261013120000:1874`) lleva todas las cuentas de resultados a **3.3** como borrador. Pasar 3.3 a 3.2 se hace a mano.
- **Los reportes:**
  - `acct_journal` (libro diario), `acct_ledger` (mayor), `acct_trial_balance` (balance de comprobación), `acct_statements` (estados financieros), `acct_reconciliation` (conciliaciones: ventas, caja, IVA, nómina, motorizados, Finanzas frente a Contabilidad, lo por clasificar; `20261027600000:299`), `acct_overview`;
  - CSV con «;» y coma decimal (`lib/accounting-reports-pure.ts:171`);
  - pantallas en `app/admin/(panel)/contabilidad/{libro-diario,mayor,balance,estados,conciliaciones,periodos,plan-de-cuentas,asientos}`.

### 2.5 Pruebas

- `scripts/sql/verificar-contabilidad.sql` (1 213 líneas, en `suite.json`):
  - §1 el núcleo;
  - §2 la nómina (777,27 / 681,13 / 556,94), una salida y las utilidades;
  - §3 las ventas;
  - §4 los cambios después de aprobar;
  - §5 generar dos veces;
  - §6 el hogar;
  - §7 la caja (−1,50);
  - §8 los gastos;
  - §9 el motorizado;
  - §10 los reportes.
- `verificar-sembrador-contabilidad.sql`: seis semanas sembradas; los meses cierran; la Caja es igual a lo contado; ventas más IVA es igual a lo cobrado.
- `verificar-finanzas.sql` §1–§12, con F-209 a F-214.
- `verificar-anticipo-*.sql` y `verificar-activos.sql`.
- Unitaria `tests/unit/contabilidad.test.ts` y e2e `tests/e2e/contabilidad.spec.ts` (un asiento manual).
- **Ninguna prueba cubre** N4 (vacaciones gozadas frente a la provisión), N5 ni N6.

---

## 3. Nómina (RRHH)

### 3.1 El flujo

1. `create_payroll_run` (`20261013060000:1278`).
2. `calculate_payroll` (`:1109`), que llama a `payroll_calculate_slip` (`:596`) por cada persona.
3. `advance_payroll_run` (`:1550`) mueve la nómina por sus estados:
   - borrador → revisada, con `payroll.review`;
   - revisada → aprobada, con `payroll.approve` y **otra persona** (el dueño puede hacer uno de los dos pasos, no los dos);
   - aprobada → cerrada.
4. La nómina cerrada no cambia: `payroll_lock_guard`.
5. Después vienen el asiento (§2.2) y las declaraciones: `compliance_iess_dataset` (`20261013080000:2683`), `compliance_withholding_dataset` (`:2612`), RDEP, 107 y MDT.
6. Los ajustes del mes (`payroll_adjustments`) solo pueden ser: `bonus`, `advance`, `discount`, `fine`, `shortfall` o `decimos_prior` (`20261013060000:134`).

### 3.2 Qué calcula y cómo

Todo está en `payroll_calculate_slip`, `20261013060000_g12_nomina_mensual.sql`. Las líneas son de esa migración. Cada rubro se redondea a centavos.

| Rubro | Fórmula en el código | Línea |
| --- | --- | --- |
| Días pagados | Mes comercial de 30: `payroll_day_units`; el último día del mes completa los 30 y febrero suma 3 (`:276`)<br>Se restan las novedades pagadas por el IESS, sin pago o mixtas (`payroll_paid_units`, `:295`) | 708-716 |
| Mínimo legal | Bloquea si `sueldo < SBU × horas/40` | 724-733 |
| Sueldo | `sueldo × días / 30` | 736-739 |
| Recargo de contrato eventual u ocasional | `SBU × factor × días/30 × 35 %` | 740-747 |
| Horas suplementarias | `sueldo × h × 1,5 / (240 × factor)` | 753-770 |
| De 24:00 a 06:00 y fines de semana o feriados | `× 2` | 753-770 |
| Recargo nocturno | `× 0,25`, solo el recargo | 753-770 |
| **Bruto** | Sueldo + recargos + horas + bono: es la base del IESS, del D13, de los fondos y de las vacaciones | — |
| Aporte personal | `bruto × 9,45 %` | 787-790 |
| Décimo tercero | `bruto / 12`, mensual o acumulado de diciembre a noviembre; el acumulado se paga en el rol de noviembre | 796-841 |
| Décimo cuarto | `SBU × factor × días/30 / 12`, mensual o acumulado por región: se paga en julio en la Sierra y en febrero en la Costa | 846-911 |
| Fondos de reserva | Desde el mes 13: `bruto × 8,33 % × días desde el aniversario / días pagados`; van en el rol o al IESS | 914-928 |
| Impuesto a la renta | Ver la explicación debajo de la tabla | 940-999 |
| Multas y faltantes | Solo con reglamento interno aprobado; juntos, hasta el 10 % de lo ganado (CT art. 44) | 1013-1034 |
| Lo que paga el empleador | 11,15 % + IECE 0,5 % + SECAP 0,5 % del bruto, y la provisión de vacaciones `bruto/24` | 1041-1048 |
| Costo del empleador | `bruto + D13 + D14 + fondos + patronal + IECE + SECAP + vacaciones` | 1081 |

**Cómo calcula el impuesto a la renta:**
1. Base: `bruto − IESS`.
2. Proyecta el año sumando:
   - lo ya cerrado;
   - este mes real;
   - el sueldo de la ficha por los meses que faltan y los que no pasaron por el sistema;
   - lo ganado con otros empleadores.
3. Resta la exoneración mayor: tercera edad o discapacidad (`ir_exemptions`).
4. Aplica la tabla (`payroll_income_tax`, `:312`).
5. Resta la rebaja del 18 % de los gastos personales, hasta el tope en canastas según las cargas del SRI (`ir_personal_expense_rebate`, `:561`). En Galápagos multiplica por el IPCEG.
6. Divide lo que falta pagar para los meses que quedan; si la persona sale, va todo ese mes.

**Las cargas familiares** (`employee_dependents_count`, `20261013030000:472`):
- **Para el SRI:** cónyuge o conviviente, padre, madre e hijos de 21 años o menos (`<= 21`) o con discapacidad.
- **Para las utilidades:** cónyuge o conviviente e hijos menores de 18 o con discapacidad.
- No guardan fechas (F-201) ni ingresos propios (F-205).

**Los casos de libro (aritmética comprobada por mí):**
- Mesero: bruto 554,30 = 482 + 30,13 + 32,13 + 10,04; IESS 52,38; D13 46,19; D14 40,17; fondos 46,17; **neto 634,45**; patronal 61,80; IECE 2,77; SECAP 2,77; vacaciones 23,10; **costo 777,27**.
- Solo el SBU: **neto 556,94; costo 681,13.**
- IR con 2 000 al mes: 816,28 al año → 68,02 al mes; con 3 000 de gastos personales, 23,02.
- Todos están en `scripts/sql/verificar-rrhh.sql` §4a y §4b (líneas 606-700).

### 3.3 Dónde viven los parámetros y sus valores

Todo valor legal vive en `legal_parameter_versions`, con su vigencia, su base legal y la marca `provisional`. Se lee con `legal_param` / `legal_num` (`20261013020000:103-136`). Solo el desarrollador lo cambia (`platform_param_draft` / `platform_param_decide`).

| Clave | Valor vigente en el repo | Base que cita el repo | ¿Provisional? |
| --- | --- | --- | --- |
| `sbu` | 482 desde 2026-01-01, **sin fecha de fin** | Acuerdo MDT-2025-195 | no |
| `hour_divisor` | 240 | Práctica; MDT-2026-087, disposición general 2.ª | **sí** |
| `weekly_hours` / `daily_hours` / `efficient_daily_hours` / `part_time_max_weekly_hours` | 40 / 8 / 10 / 36 | CT art. 47; MDT-2026-059; MDT-2018-0135 (vigencia PROBABLE) | 36: **sí** |
| Recargos (`night`, `supplementary`, `late_night`, `extraordinary`) | 25 / 50 / 100 / 100 % | CT arts. 49, 55 y 65 (el feriado, PROBABLE) | no |
| `iess_personal_pct` / `iess_employer_pct` | 9,45 / 11,15 | Tabla de tasas del IESS | no |
| `iece_pct` / `secap_pct` | 0,5 / 0,5 | Prensa; el proyecto de ley del SECAP no está aprobado | **sí** |
| `reserve_fund_pct` / `reserve_fund_from_month` | 8,33 / 13 | CT arts. 196-201 | 8,33: **sí** |
| `d13_period_start_month`; `d14_period_start_month` | 12; 8 en la Sierra y la Amazonía, 3 en la Costa y Galápagos | CT arts. 111 y 113; MDT-2023-140 | no |
| `vacation_divisor` / días / días extra | 24 / 15 / +1 desde el 6.º año, máximo 15 | CT arts. 69-71 | no |
| `temporary_contract_surcharge_pct` | 35 | CT art. 17 | **sí** |
| `fine_cap_pct` | 10 | CT art. 44 lit. b | no |
| `maternity_employer_pct` / `sick_employer_days` / `sick_employer_pct` | 25 / 3 / 100 | CT art. 153; LSS; pronunciamiento de 2025 | 25 y 100: **sí** |
| `ir_table` 2026 | 0–12 208 al 0 % … desde 109 956: 24 572 + 37 % (oficial) | Res. NAC-DGERCGC25-00000043, 2.º Supl. RO 194 (F-199, `20261027610000:22-62`, con URL del SRI) | no |
| `ir_basic_fraction` | 12 208 (solo 2026) | La misma resolución | no |
| `family_basket` | 821,80 (solo 2026) | INEC, enero de 2026 | no |
| `ir_personal_expense_rebate_pct` / `ir_personal_expense_caps` | 18 %; 7/9/11/14/17/20 canastas; 100 con discapacidad o enfermedad catastrófica | Ley Orgánica de Simplificación y Progresividad Tributaria | no |
| `ir_senior_age` / `fractions`; `ir_disability_*` | 65 / 1; máximo 2 fracciones; tabla 60/70/80/100 | LRTI art. 9 num. 12; reglamento de la ley de 2012 | tabla: **sí** |
| `holidays` 2026 y `local_holidays` de Quito | 11 fechas; 7-dic | LOSEP art. 25 y régimen de traslados | **sí** |
| `dignified_wage` | 506,99 (2025) | MDT-2026-087 | no |
| Salida | Desahucio 25 %<br>Despido 3, o 1 por año hasta 25<br>Ineficaz 12<br>Discapacidad 18<br>Prueba 90 días<br>Aviso de renuncia 15 días | CT; Ley Orgánica de las Personas con Discapacidad de 2025, art. 56 | fracción del desahucio: **sí** |
| Utilidades | 10 % / 5 %; pago 15-abr | CT arts. 97 y 105 | — |

Las semillas están en `20261013020000:513-711`, `20261013070000:52-100`, `20261013080000:60-115` (calendario) y `20261027610000`.

### 3.4 Salida, vacaciones y utilidades

- **`termination_compute`** (`20261027610000:466`) calcula:
  - D13 y D14 proporcionales y pendientes;
  - vacaciones no gozadas y proporcionales, con el recargo del art. 74;
  - desahucio;
  - indemnización por despido, despido ineficaz y despido de una persona con discapacidad;
  - avisos: periodo de prueba, menor de edad, aviso de renuncia y jubilación patronal.
- **El saldo de vacaciones** sale de `employee_vacation_balance` (`20261013070000:523`).
- **Las utilidades** salen de `profit_sharing_compute` (`…:1951`), con el salario digno.
- **Abiertos:** F-200, F-201, F-203 y F-204.

### 3.5 Qué puede descargar o imprimir el dueño

| Qué | Dónde | Formato |
| --- | --- | --- |
| Roles de pago, todos o uno | `app/admin/(panel)/rrhh/nomina/imprimir/page.tsx` → `components/admin/rrhh/PayslipSheet.tsx`, una hoja por persona | **Imprimir o guardar en PDF desde el navegador** |
| Tabla en pantalla de la nómina | `components/admin/rrhh/PayrollSlipsTable.tsx`: persona, días, bruto, descuentos, neto y costo, cada rubro con su fórmula | Solo en pantalla |
| Acta de finiquito | `rrhh/anual/finiquito` (`SettlementSheet.tsx`) | Imprimir |
| Formulario 107 | `rrhh/declaraciones/107`; cada empleado en `mi-ficha/107` | Imprimir |
| Hojas de avisos al IESS y al MDT | `rrhh/declaraciones/hoja` (`compliance_data_sheet`) | Imprimir |
| Anexo RDEP | `FilingFileBox.tsx` → Edge Function `compliance-files` (`HEAD:supabase/functions/compliance-files/rdep.ts`, «Esquema RDEP 2023») | XML comprimido |
| Salarios en Línea (D13, D14, utilidades) | Ídem (`mdt-csv.ts`) | CSV |
| Libros (incluye el asiento de la nómina) | Contabilidad | CSV con «;» |
| **Rol general (todas las personas × todos los rubros)** | **No existe (N8)** | — |

### 3.6 Pruebas de la nómina

- `scripts/sql/verificar-rrhh.sql` (5 349 líneas):
  - §1 G07;
  - §2 región y cargas;
  - §3 horas;
  - §4 nómina: casos de libro, IR, décimos acumulados, cuatro ojos y permisos;
  - §5–§8 liquidación, salida y utilidades;
  - §9–§10 declaraciones, RDEP y MDT.
- `verificar-nomina-revision.sql`: la tabla oficial del IR (F-199) y la jornada parcial de 36 horas (F-206).
- `verificar-rrhh-conservacion.sql`, `verificar-ficha-*.sql` y `verificar-contabilidad.sql` §2.
- e2e `tests/e2e/rrhh.spec.ts`, con 6 pruebas: alta, documentos, horarios, nómina impresa, salida y declaraciones.
- Unitarias `rdep-xml`, `declaraciones*` y `archivo-declaracion`. **No hay unitarias del cálculo**: vive en SQL.
- La revisión del 25-oct dejó `docs/dueno/informes/revision-2026-10-25/revision-nomina.sql`.

### 3.7 Hallazgos de nómina

- **Siguen abiertos:** F-200 a F-205.
- **Nuevos de esta revisión:** N4, N8, N9, N10 y N11 (§0).
- **`employee_dependents_count`** cuenta al hijo de exactamente 21 años (`<= 21`). Si el texto oficial dice «menores de 21», sobraría un año. Es la pregunta 3 del informe del 25-oct.

---

## 4. El Excel del contador (`borrador.xlsx`)

**Cómo lo leí:**
- Con `openpyxl` y `python -I`, con scripts fuera de la carpeta del archivo:
  - `…\scratchpad\excel-contador\scripts\scout_oc_estructura.py` (solo tipos de celda);
  - `…\scout_oc_rotulos.py` (rótulos filtrados por vocabulario y fórmulas sin constantes);
  - `…\scout_oc_celdas.py`, `…\scout_oc_codigos.py` y `…\scout_oc_refs.py`.
- **Aquí no copio ningún nombre, cédula ni monto de una persona.**
- Contiene datos personales reales: filas 13-14 y filas 85-87, estas fuera del área de impresión.

### 4.1 Hoja «ROL GRAL.»

**La forma de la hoja:**
- 92 × 67 celdas; área de impresión D1:AM43; paneles fijos en E4; columna Y oculta.
- Encabezados en las filas 9-11 (la fila 9 numera las columnas).
- Filas de personas: 13-41. En esta copia hay 2 llenas.
- Totales en la fila 42.
- Fecha de corte: **E3 = 30 de agosto de 2026** (el día 30).
- Constantes: **X12 = 482 (SBU)**, **AS12 = 12,15 % (patronal)**, AC11 = 9,45 %.
- Las marcas SI/NO de H, I y J tienen validación de lista (H1:H2).

| Col. | Rótulo | Fórmula (fila 13) |
| --- | --- | --- |
| A | Días no trabajados (salida) | Se escribe a mano |
| B | Sueldo | Se escribe a mano |
| C | Días trabajados | `=IF(($E$3-G13)>30,30,($E$3-G13)+1)-A13` |
| G | Fecha de ingreso | — |
| H / I / J | MENSUALIZA DÉCIMOS / **ASUMISMO IESS** / MENSUALIZA FONDOS (SI o NO) | — |
| K | Sueldos | `=(B/30)*C` |
| L–N / O–Q | Horas extra 50 % / 100 %: horas × valor | En las filas de datos el **valor por hora se escribe a mano** (0). Solo la fila 87, una plantilla, tiene `=(B/240)*50%+(B/240)` y `=(B/240)*100%+(B/240)` |
| R | Total horas extra | `=N+Q` |
| S / T / U / Y (oculta) | Bono / **Viáticos** / Otros ingresos / Transporte | Se escriben a mano |
| V | Fondos de reserva mensuales | `=IF(J="si",IF(($E$3-G)>365,(K+R+S+T+U)/12,0),0)` |
| W | D13 mensual | `=ROUND(IF(H="SI",(K+R+U+S+T)/12,0),2)` |
| X | D14 mensual | `=ROUND(IF(H="si",(($X$12/12)/30)*C,0),2)` |
| Z | Total ingresos | `=K+R+U+V+W+X+S+T+Y` |
| AC | IESS personal | `=IF($I="NO",(K+R+S+T+U)*9.45%,0)` (9,45 % **escrito fijo** y sin redondear) |
| AD | Impuesto a la renta | **Se escribe a mano: el Excel no lo calcula** |
| AE / AF | Préstamo hipotecario / quirografario del IESS | Se escriben a mano |
| AG / AH / AI | Anticipo de la 1.ª quincena / anticipo / préstamos | Se escriben a mano |
| AJ / AK | (Alimentación / Multas: así los nombran el asiento y el comprobante; **la hoja no les pone rótulo**) | Se escriben a mano |
| AL | Total descuentos | `=SUM(AA:AK)`; **suma AA y AB, que no tienen rótulo** |
| AM | Total a recibir | `=Z-AL` |
| AO | Provisión de vacaciones | `=(K+R)/24`; **no incluye bono ni otros ingresos** |
| AP | Provisión de fondos | `=IF(V>1,0,IF(($E$3-G)>365,(K+R+S+T+U)/12,0))` |
| AQ / AR | Provisión de D13 / D14 | `=IF(W>0,0,(K+R+U+S+T)/12)` / `=IF(X>0,0,(X12/12)/30*C)` |
| AS | Aporte patronal | `=(K+R+S+T+U)*$AS$12` (12,15 %, sin redondear) |
| AT | IESS asumido | `=(K+R+S+T+U)*21.6%-(AS+AC)` (21,6 % **escrito fijo**) |
| AU | Peso de la persona | `=K/$K$42`: su parte de los sueldos |
| AV–BA | % de la persona en cada proyecto (hasta 6) | BB avisa «REVISAR» si no suman 100 % |
| BD–BI / BJ | Peso por proyecto = `%proyecto × AU` / suma | — |

### 4.2 Hoja «ASIETO CONT.» (el asiento de la nómina)

**La forma de la hoja:**
- Columnas: C código, D detalle, E parcial, F debe, G haber.
- I–N reparten cada línea por proyecto con los pesos de I9:N9 (`='ROL GRAL.'!BD42…BI42`) y `ROUND`.
- O verifica («OK» o «REVISE») y P guarda la diferencia de redondeo, que **no se asienta**: el reparto es analítico.
- G43 = `F40-G40` (cuadre).
- Las filas 1-2 y U2:U6 son cálculos auxiliares que **nada usa**. Además J2:N2 dividen para una suma que **excluye** el primer proyecto.

| Lado | Cuenta (código y nombre) | Origen |
| --- | --- | --- |
| Debe | 510101 Sueldos | K42 |
| Debe | 510108 Horas extras | R42 |
| Debe | 510107 Bono **y también** viáticos (T42) | S42 y T42 |
| Debe | 510109 Otros ingresos **y también** transporte (Y42) | U42 y Y42 |
| Debe | 510203 IESS asumido | AT42 |
| Debe | 510202 Gasto fondos de reserva | V42 + AP42 |
| Debe | 510301 Gasto décimo tercero | ROUND(W42+AQ42) |
| Debe | 510302 Gasto décimo cuarto | AR42 + X42 |
| Debe | 510201 Gasto aporte patronal (12,15 %) | AS42 |
| Debe | 510303 Gasto vacaciones | AO42 |
| Haber | (sin código ni rótulo) | AA42, AB42 |
| Haber | 2010507 IESS por pagar | AC42 + AS42 + AT42 |
| Haber | 2010503 Impuesto a la renta | AD42 |
| Haber | 2010514 / 2010515 Préstamos hipotecario y quirografario | AE42 / AF42 |
| Haber | 1010602 Anticipo de la 1.ª quincena | AG42 |
| Haber | 1010601 Anticipo empleados **y también** préstamos | AH42 y AI42 |
| Haber | 1010603 Alimentación | AJ42 |
| Haber | 2010516 Multas | AK42 |
| Haber | 2010511 Sueldos por pagar | AM42 |
| Haber | 2010517 / 2010518 / 2010519 Provisión de 13.º / 14.º / vacaciones | AQ42 / AR42 / AO42 |
| Haber | 2010520 Fondos de reserva por pagar | AP42 |

**La lógica cuadra por construcción.** Como el neto ya resta los descuentos, debe = haber:

`K+R+S+T+U+Y+V+W+X+AT+AP+AQ+AR+AS+AO`

Las diferencias posibles son solo de centavos, porque redondea en unas celdas y no en otras. **No hay IVA en ningún lado:** es una nómina.

### 4.3 Hoja «COMPROBANTE INDIVIDUAL»

- Es el rol de una persona: `VLOOKUP($A$1,'ROL GRAL.'!D:AM, n, FALSE)`, donde A1 es el número de la persona.
- Trae ingresos, descuentos y «A recibir», y G21, G35 y G39 lo comparan con el rol general (VERDADERO o FALSO).
- Tiene un segundo bloque igual (filas 51-93) y la firma «Recibí conforme».
- **Problemas de rótulo:**
  - en el lado de **ingresos** aparecen «GASTO FONDOS DE RESERVA», «GASTO DECIMO TERCER» y «GASTO DECIMO CUARTO»;
  - el aporte personal se llama «IESS POR PAGAR».

### 4.4 Comparación con el sistema

**Coincide:**
- Las tasas: 9,45 %; 12,15 % = 11,15 + 0,5 + 0,5; 21,60 % en total. Coinciden con la regla 21 de `docs/investigacion/gerencia/nomina-2026.md`, que es PROBABLE en IECE y SECAP.
- El SBU 482, el D14 = `SBU/12 × días/30`, el divisor 240, los recargos ×1,5 y ×2, la provisión de vacaciones de 1/24 y el D13 = 1/12 de lo ganado.
- Décimos y fondos mensuales o acumulados, con su provisión.
- El asiento: los gastos por concepto contra Sueldos por pagar, IESS por pagar, retenciones, anticipos y provisiones.

**Difiere:**

| Tema | Excel | Sistema |
| --- | --- | --- |
| Fondos de reserva | 1/12 (8,333 %) y el mes **entero** apenas pasan 365 días | 8,33 % desde el mes 13, en proporción a los días desde el aniversario |
| Base de las vacaciones | `(K+R)/24` | `bruto/24`, que incluye bono y recargos |
| Bases del IESS, D13 y fondos | Incluyen **viáticos (T)** y otros ingresos; excluyen transporte | No existen viáticos ni transporte; el bono aporta |
| Patronal | Una sola cuenta del 12,15 % | 5.2.02 (11,15 %) y 5.2.03 (IECE + SECAP) |
| Fondos no mensualizados | 2010520 «Fondos de reserva por pagar» | 2.1.07 IESS por pagar, porque se pagan en la planilla |
| Multas | Pasivo 2010516 | Otros ingresos 4.2.03 (N7) |
| Redondeo | Muchas celdas sin redondear | Cada rubro a centavos |
| Reparto | Por proyecto, con el peso del sueldo | Por sucursal |

**Lo que le falta al sistema frente al Excel:**
- «IESS asumido» (N9).
- Rubros que no aportan: viáticos, transporte y alimentación (F-205).
- Préstamos del IESS y préstamos de la empresa en cuotas (F-205).
- Cuentas de gasto separadas para horas extra y bonos (N10).
- Un **rol general descargable** (N8).
- El reparto por proyecto no aplica a un restaurante.

**Lo que le falta al Excel frente al sistema:**
- Cálculo del IR: proyección, gastos personales, exoneraciones y otros empleadores.
- Recargo nocturno, el 100 % de 24:00 a 06:00 y la clasificación desde las marcaciones.
- Jornada parcial: D14 y mínimo proporcionales.
- Periodos regionales del D14 acumulado.
- Fondos en proporción a los días.
- Control del mínimo legal.
- Tope del 10 % de las multas y el reglamento interno.
- Novedades del IESS (enfermedad y maternidad).
- Recargo del 35 % de los contratos eventuales.
- Cuatro ojos y nómina cerrada que no cambia.
- RDEP, 107, Salarios en Línea, liquidación, utilidades y saldo de vacaciones.

**Lo que se ve mal en el Excel** (para revisar con el contador; no afirmo la ley):
1. **Viáticos en la base del IESS, del D13, de los fondos y del patronal.** La investigación del repo (regla 22, PROBABLE) dice que los viáticos ocasionales **no** aportan (LSS art. 11, CT art. 95).
2. **El borde de 31 días en C:** quien entró 30 días antes de E3 recibe `30+1 = 31` días. Además el resultado depende de que E3 sea el día 30; en febrero se pagarían 28.
3. **Fondos de reserva:** el mes completo apenas pasan 365 días, sin proporción; 365 días no son «el mes 13» en un año bisiesto; 1/12 en vez de 8,33 %.
4. **`AP` usa `V>1` en vez de la marca J:** si los fondos mensuales dan entre 0 y 1, se provisionan además de pagarse.
5. **Constantes escritas fijas:** 21,6 % en AT y 9,45 % en AC, aunque existen AS12 y AC11. Si cambia el patronal, AT deja de dar 0 y aparece un «IESS asumido» falso.
6. **Bases distintas entre sí:** la de vacaciones (K+R) no es la del IESS ni la de los décimos (K+R+S+T+U).
7. **Columnas sin rótulo:** AA y AB se restan en el neto y se acreditan en el asiento sin cuenta (G23 y G24); AJ y AK no tienen rótulo en el rol.
8. **Un mismo código para cosas distintas:** 510107 (bono y viáticos), 510109 (otros y transporte), 1010601 (anticipo y préstamos).
9. **Cosas manuales:** el valor de la hora extra en las filas de datos y el IR.
10. **Rangos distintos:** AT42 suma hasta la fila 40 y las demás hasta la 41.
11. **El comprobante dice «GASTO…»** en los ingresos de la persona.
12. **Restos fuera del área de impresión:** las filas 85 (solo valores) y 87 (plantilla) conservan datos reales de una persona; las filas 1-2 del asiento no se usan.
13. **La columna de transporte está oculta** pero suma al total y al asiento.

### 4.5 Ejemplo con números redondos

Solo el SBU 482, 30 días, décimos y fondos mensuales, la persona paga su IESS. Lo reproduje con aritmética exacta.

| | Neto | Costo del empleador |
| --- | ---: | ---: |
| **Sistema** | 556,94 | 681,13 |
| **Excel** | 556,96 | 681,15 |

La diferencia sale de:
- **Fondos:** 482/12 = 40,1667 en el Excel, contra 482 × 8,33 % = 40,15 en el sistema.
- **Redondeo:** el IESS de 45,549 sin redondear y el patronal de 58,563 contra 53,74 + 2,41 + 2,41.

Con viáticos, bonos o un ingreso a mitad de mes, la diferencia crece (puntos 1, 3 y 6 de §4.4).

---

## 5. Parámetros oficiales que la fase de ejecución debe verificar en línea

No afirmo valores nuevos. La columna «Repo» es lo que hoy está sembrado y la fuente que el repo cita. Hay que verificar en el texto oficial y anotar la URL y la fecha.

| # | Parámetro | Repo (valor · fuente citada) | Dónde se usa | Fuente oficial a mirar |
| --- | --- | --- | --- | --- |
| 1 | SBU 2026 y SBU 2027 | 482 · MDT-2025-195 · **sin fecha de fin** (N11) | Mínimo, D14, recargo de eventuales, Salarios en Línea | Registro Oficial; MDT/MTDH (`legal_watch_sources`, `20261013100000:48-69`) |
| 2 | Tasas del IESS: personal, patronal, IECE, SECAP | 9,45 / 11,15 / 0,5 / 0,5 · tabla del IESS; **IECE y SECAP provisionales** | `payroll_calculate_slip`, `acct_payroll_target`, planilla | `iess.gob.ec/…/Tasasdeaportacion.pdf`; resoluciones C.D.; ley del SECAP |
| 3 | Base de aportación: qué rubros aportan (bonos, viáticos, transporte, alimentación, IESS asumido) | Regla 22 de `nomina-2026.md` (viáticos: PROBABLE) | `v_gross` | LSS art. 11; CT art. 95 |
| 4 | Fondos de reserva: 8,33 % o 1/12, y la proporción de días | 8,33 · **provisional** | Rol, liquidación | CT arts. 196-201; IESS |
| 5 | Divisor de la hora | 240 · **provisional** | Horas extra y recargos | MDT-2026-087 o la norma vigente |
| 6 | Jornada parcial (36 h) y jornada eficiente (10 h) | MDT-2018-0135 (**provisional**) y MDT-2026-059 | `save_employee`, `classify_work_hours` | MDT |
| 7 | Tabla del IR 2026 y la de 2027; fracción básica | La de 2026 ya está verificada (F-199, con URL del SRI) · la de 2027 falta | `payroll_income_tax`, RDEP | SRI (resolución de diciembre de 2026) |
| 8 | Canasta familiar básica para 2027: ¿CFBC nueva o la anterior? | 821,80 (enero de 2026) | Tope de gastos personales | INEC; criterio del SRI |
| 9 | Rebaja de gastos personales (18 %) y topes en canastas; definición de cargas (edad «hasta 21», ingresos propios) | 18 %; 7/9/11/14/17/20/100 | `ir_personal_expense_rebate`, `employee_dependents_count` | LRTI y reglamento; SRI |
| 10 | Exoneraciones por tercera edad y discapacidad (tabla 60/70/80/100) | **Provisional** (reglamento de 2012) | `ir_exemptions` | Reglamento de la Ley Orgánica de las Personas con Discapacidad de 2025 |
| 11 | Recargos (25/50/100/100) y el pago del feriado | CT 49, 55, 65 (feriado: PROBABLE) | Horas | CT codificado |
| 12 | D13 y D14: periodos, fechas límite y ventanas de registro | CT 111 y 113; MDT-2023-140 | Rol, Salarios en Línea, calendario | MDT |
| 13 | Vacaciones (15, +1, 24, art. 74, 3 años) | CT 69-76 | Rol, saldo, liquidación | CT |
| 14 | Maternidad (25 % del empleador), enfermedad (3 días al 100 %), paternidad 15, lactancia 6 h | 25 y 100: **provisionales** | Novedades | LSS; IESS; CT 152-155 |
| 15 | Recargo de contratos eventuales (35 %) | **Provisional** | Rol | CT art. 17 |
| 16 | Salida: desahucio (fracción de año), despido, ineficaz, discapacidad 18, jubilación patronal | Fracción y `d14_proration`: **provisionales** | `termination_compute` | CT 185-195, 216; Ley Orgánica de las Personas con Discapacidad de 2025, art. 56 |
| 17 | Utilidades (10/5, 15-abr) y salario digno de 2026 (sale en 2027) | 506,99 es de 2025 | `profit_sharing_compute` | MDT |
| 18 | Feriados de 2026 y 2027, y el local de Quito | **Provisionales** | Horas, calendario | Decretos de traslado |
| 19 | Plazos de declaración: 103 por noveno dígito, RDEP, 107, gastos personales; planilla del IESS el 15; aviso de entrada 15 días; novedades 3 días; registro en el SUT 1 mes; finiquito 15 días; pago o consignación 30 | 103 y 30: **provisionales** | `compliance_*` | Calendario del SRI 2026; LSS art. 73; MDT-2025-053 |
| 20 | Esquema RDEP (XSD 2023) y encabezado del CSV de Salarios en Línea | Edge Function `compliance-files` | Archivos | SRI, formularios; portal del MDT (no es público, pregunta 13) |
| 21 | IVA 15 % y 8 % en feriados (con catastro turístico) | Decreto Ejecutivo 198 (2024); los decretos se cargan a mano | `tax_rate_periods`, `order_tax_lines` | SRI; decretos |
| 22 | Tope de consumidor final (50 USD) | Reglamento de Comprobantes de Venta art. 19 num. 1 (D.E. 586) (`docs/22:88`) | `sri_final_consumer_cap` | SRI |
| 23 | Régimen del restaurante (RIMPE Negocio Popular o general; obligado a llevar contabilidad) | Pendiente del contador (`docs/10:586`) | IVA 0 %, 103 semestral, si hay utilidades | SRI (RUC) |
| 24 | 10 % de servicio (Acuerdo 00365 de 2006): vigencia, reparto, si aporta al IESS | DUDOSO | 2.1.17, nómina | MDT; Registro Oficial |
| 25 | Salarios sectoriales 2026 (comisión de turismo y alimentación) | DUDOSO, sin tabla | El mínimo solo mira el SBU | MDT |
| 26 | Activos: topes de depreciación 5/10/20/33 %, tope de vehículos 35 000, tarifa del diferido 25 %, base del 1,5 por mil | RLRTI art. 28 (reforma 2026); COOTAD 553 | G15 | SRI; COOTAD |

---

## 6. Método, límites y archivos de trabajo

**Archivos que dejé en el scratchpad** (sin datos personales):
- **Funciones SQL vigentes del repo:** `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\scout-oc\`:
  - `funciones.txt`: el catálogo de las 849 funciones vigentes;
  - `f_*.sql`, `a_*.sql`, `l_*.sql`, `o_*.sql`: los cuerpos;
  - `excel_estructura.txt`: solo los tipos de celda del Excel.
- **Scripts del Excel:** `…\scratchpad\excel-contador\scripts\scout_oc_*.py`.

**Una nota de transparencia:**
- Una sonda de consola mostró algunos montos chicos de una fila de persona: la fila 85, fuera del área de impresión.
- No quedaron en ningún archivo y no aparecen en este informe.

**Lo que no verifiqué:**
- **No verificado:** N2 y N3 en una base real; el efecto de N4 en los saldos; que F-247 quede como lo describe `docs/03` (está en curso).
- **No corrí ninguna suite.** Las que cito están en `scripts/sql/suite.json` y en la CI.


## Preguntas abiertas

- Dueño: desde H13b y ahora con F-246, toda orden de «Nueva orden» nace en «preparando». ¿Cómo quieres deshacer una orden registrada por error? Hoy solo se anula: pide permiso, contraseña y motivo, y todos sus insumos quedan como merma. Opciones: que nazca «nueva» y la cocina la tome, una ventana corta de «deshacer creación» que devuelva el stock, o un motivo de anulación «registrada por error, no se preparó» que devuelva los insumos.
- Dueño o desarrollador: ¿se amplía F-241 para que nadie, tampoco la sesión del dueño, cambie por PATCH cash_session_id, branch_id, order_type, payment_receipt_url, receipt_deadline_at o reservation_date de un pedido, y todo pase por RPC? También: sacar stock_deferred de las columnas que el personal puede cambiar (N3).
- Contador: cuando la persona goza sus vacaciones, ¿cómo se libera la provisión 2.1.11? Hoy el sistema y tu Excel provisionan 1/24 cada mes y además pagan esos días como sueldo (gasto doble). Va junto con F-200 (pagar 1/24 de lo ganado).
- Contador: ¿los viáticos, el transporte, la alimentación y los bonos aportan al IESS y entran en la base del D13, de los fondos de reserva y de las vacaciones? Tu Excel mete los viáticos en el IESS y en los décimos; la investigación del repo (regla 22, PROBABLE) dice que los viáticos ocasionales no aportan.
- Contador: fondos de reserva, ¿8,33 % o 1/12? ¿Se pagan en proporción a los días desde el aniversario (sistema) o el mes completo apenas pasan 365 días (Excel)?
- Contador: la base de la provisión de vacaciones, ¿todo lo ganado (sistema: bruto/24) o solo sueldo y horas extra (Excel: (K+R)/24)?
- Contador: las multas descontadas en el rol, ¿son otros ingresos (sistema, 4.2.03) o un pasivo (Excel, 2010516)? Es la pregunta 49 de docs/25.
- Contador o dueño: ¿el negocio necesita «IESS asumido» (el empleador paga el 9,45 %), préstamos hipotecario y quirografario del IESS, préstamos de la empresa en cuotas, pensión alimenticia, y viáticos o transporte que no aportan? Hoy no existen (N9 y F-205).
- Contador: ¿quieres el gasto de personal separado por tipo (sueldos, horas extra, bonos, otros) en cuentas propias, como en tu Excel, o basta 5.2.01?
- Contador o dueño: ¿en qué formato quieres descargar la nómina? Hoy no hay un rol general en CSV ni XLSX (N8). ¿Con las mismas columnas de tu ROL GRAL.?
- Contador: ¿cuál es el régimen del restaurante (RIMPE Negocio Popular o general) y si está obligado a llevar contabilidad? De eso depende el IVA de ventas y de compras (F-215), la frecuencia del 103, si hay utilidades, y si hacen falta el 104 y el ATS, que el sistema no tiene.
- Desarrollador: ¿se elimina o se reutiliza el rol tips_payable (2.1.13), que está duplicado con 2.1.17 y es obligatorio aunque nadie lo use (N5)? ¿Y el resto revert_payment, que solo responde revert_request_required?
- Contador: el 10 % de servicio en 2.1.17, ¿cómo y cuándo se reparte al personal? ¿Aporta al IESS? ¿Va fuera del rol, como dice el Acuerdo 00365 (DUDOSO)? Hoy no hay asiento de pago.
- Fase de ejecución: probar N2 y N3 con una transacción que se deshace (set local role authenticated y request.jwt.claims), en la próxima ci:local sobre base nueva o como ensayo deshecho en la base local; nunca con la suite completa sobre la base del dueño.
- Fase de ejecución: en diciembre de 2026, cargar y aprobar el SBU 2027, la tabla del IR 2027 con su fracción básica, la canasta que use el SRI y los feriados de 2027 antes de la primera nómina de enero (N11). El SBU 482 no tiene fecha de fin y se usaría sin aviso.
- Desarrollador: ¿se dejan las compras y los gastos siempre en la sucursal principal (N6), o se les agrega sucursal o RUC antes de vender a negocios con varias sucursales?
- Documentación: actualizar docs/03 (invariante 10 con la reversión en dos pasos, la tabla de Cancelar y anular, el párrafo «Pendiente 9.4», y la consecuencia de F-246 en cancelar) y la tabla de asientos de docs/36 (anticipos, B11.5, 2.1.17, activos).

## Erratas (29-oct)

Comprobado en E8a contra el SQL vigente y la base local del dueño:

- **N2:** la columna es `reservation_at` (`orders` no tiene
  `reservation_date`) y el disparador se llama `trg_orders_turno_de_caja`
  (renombrado en `20261015090000`; ejecuta `orders_cash_session`). D51 cerró
  N2 con el privilegio por columna (`20261029110000`).
- **N3:** no es «Baja»: toca el stock (Alta en la escala de `docs/41`). Y no
  basta `orders.update_status` o `payments.confirm`: hace falta también
  `orders.view`, porque el UPDATE solo alcanza las filas que se ven (sonda
  `ordenes-permisos-datos-2`). D51 lo cerró (F-265).
- **§2.2, «Nómina cerrada»:** 2.1.09 y 2.1.10 no van siempre al haber. En el
  mes del pago de un décimo acumulado van al debe, por lo pagado menos el
  décimo del mes, que no siempre es lo provisionado (`acct_payroll_target`;
  F-278).
- **§4.5:** en el costo del empleador también entra la provisión de
  vacaciones sin redondear (20,0833 en el Excel frente a 20,08). El desglose
  exacto: neto +0,017667 (fondos +0,016667 e IESS +0,001); costo +0,023
  (fondos +0,016667, patronal +0,003 y vacaciones +0,003333).
