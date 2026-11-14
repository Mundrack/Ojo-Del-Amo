# Explorador «inventario» (plan maestro, 29-oct madrugada)

> Informe de solo lectura de un agente Fable/Opus del flujo de planificación. Lo que dice se verifica antes de darlo por hecho (plan, §14.6).


# Inventario del sistema · El Ojo del Amo (scout «inventario», solo lectura)

**Raíz del repositorio:** `C:\Users\mateo\WORK SPACE\OjoDelAmo\Ojo-Del-Amo`. Todas las rutas de código de este informe son relativas a esa raíz (como en `docs/`). Rama `fase/cierre-post-sri`, HEAD `e07e78a`.

## 0. Cómo se hizo y sus límites

- **Solo lectura.** No toqué el repo, no entré a ninguna base y no corrí nada pesado. Las Edge Functions las leí con `git show`/`git grep HEAD` (nunca el árbol de trabajo). No abrí el Excel del contador: solo menciono los nombres de sus hojas, que vienen en la orden.
- **RPC por pantalla:** un script recorrió las importaciones de cada `page.tsx`/`layout.tsx` y juntó las funciones SQL que nombran los archivos que llaman de verdad (`.rpc(` o `functions.invoke(`). Trabaja **por archivo**: si una página importa `lib/services/sri.ts`, aparecen todas las RPC de ese módulo. Por eso, abajo, los nombres están revisados a mano, módulo por módulo.
- **Lista de funciones vigentes:** `npm run sql:vigente -- --lista` da **849** funciones `public.*`. `scripts/funciones-publicas.json` tiene **764** entradas: 19 para `anon+authenticated`, 343 solo `authenticated` y 402 internas.
- **Lo que no pude verificar:** el estado de los interruptores `module_*` en la base local del dueño y los datos sembrados. Todo eso queda marcado *(sin verificar)*.
- **F-247 está a medio hacer en el árbol de trabajo** (no lo toqué):
  - archivos nuevos: `components/admin/order-card/{AppendItemsDialog,AppendItemsLines}.tsx`, `append-items-pure.ts`, `use-append-items.ts`, `components/admin/order/panel-menu-action.ts`, `lib/order-flow/use-panel-{dish,lines}.ts`, la migración `20261028021000`, `verificar-agregar-platos-ticket.sql` y 2 unitarias;
  - modificados: `OrderCard*`, `PanelOrderPanel`, `docs/02`, `docs/03`, `messages/*`, `suite.json`, `funciones-publicas.json`, `cobro.spec.ts` y otros.

### Cifras

| Cosa | Cantidad | Fuente |
| --- | --- | --- |
| Páginas públicas | 12 (+ `/ingreso`, `/api/health`, `/api/csp-report`, sitemap, robots, manifest) | `app/(public)`, `app/` |
| Páginas del panel | 90 `page.tsx` (+ `error`, `loading`, `not-found` y el catch-all `[...rest]`) | `app/admin/(panel)` |
| Componentes / lib | 500 / 349 archivos con seguimiento | `components/`, `lib/` |
| Migraciones | 190 (la última es `20261028021000`, sin commit) | `supabase/migrations` |
| Edge Functions | 17 reales + 3 simuladas (`payphone-simulado`, `push-simulado`, `sri-simulado`) | `git ls-tree HEAD supabase/functions` |
| Tareas pg_cron | 21 | `cron.schedule` en las migraciones |
| Pruebas unitarias | 167 `*.test.ts` (2 sin seguimiento, de F-247) | `tests/unit` |
| Pruebas e2e | 71 specs (~370 casos con los proyectos de Playwright, según `docs/10`) | `tests/e2e` |
| Suites SQL | 94 `verificar-*.sql`: 93 en `suite.json` (con la de F-247) y 1 aparte (`vigilante-corrida`) | `scripts/sql/suite.json` |
| `verify:schema` | ~50 secciones (§1–§9, 4b, 5b–5e, 7b–7f, 8b–8z) | `scripts/verificar-esquema.mjs` |

---

## 1. Mapa del panel: menú, permisos e interruptores

**Menú lateral:** `components/admin/Sidebar.tsx:55-69`. Lo que abre cada sección está en `lib/panel-sections-pure.ts:22-117`; la columna `staff: false` quiere decir «solo el dueño».

| Sección | Ruta | Permisos que la abren | Personal |
| --- | --- | --- | --- |
| Inicio | `/admin` | `finance.view` | no (el personal va a su primera sección, `panelHome`) |
| Órdenes | `/admin/ordenes` | `orders.view` | sí |
| Menú (carta) | `/admin/menu` | `menu.manage` | sí |
| Inventario | `/admin/inventario` | `inventory.view`, `inventory.manage` | sí |
| Gastos | `/admin/gastos` | `expenses.manage` | sí (el hogar, solo el dueño) |
| Finanzas | `/admin/finanzas` | `finance.view` | sí (el hogar, solo el dueño) |
| Marketing | `/admin/marketing` | `marketing.view` | no |
| Datos personales | `/admin/datos` | `customers.view` | no |
| Gerencia | `/admin/gerencia` | 11 permisos (bitácora, personal, caja, finanzas, clientes, historial, facturas) | sí |
| RRHH | `/admin/rrhh` | `hr.view`, `hr.manage`, `payroll.review`, `payroll.approve` | sí (pide además el acuerdo de confidencialidad en la base) |
| Contabilidad | `/admin/contabilidad` | `accounting.view` | sí (+ confidencialidad) |
| Activos | `/admin/activos` | `assets.view` | sí |
| Configuración | `/admin/configuracion` | `settings.manage` | no |

**Rutas que no están en el menú:**
- `/admin/mi-ficha`, con `/rol` y `/107`: enlace al pie del menú.
- `/admin/plataforma`: consola del desarrollador; es 404 para cualquier otra persona (`plataforma/page.tsx:22-23`).
- Redirecciones: `/admin/compras` → `/admin/gastos/stock`, `/admin/gastos` → `/stock`, `/admin/finanzas/periodos` → `/comparativo`, `/admin/login` → login único, `/ingreso` (G01).

**Pestañas de cada módulo:**
- Gerencia: `lib/gerencia-sections.ts:20-50` — bitácora, sucursales, roles, personal, caja, clientes, órdenes (historial), facturación.
- RRHH: `lib/rrhh-sections.ts:22-32` — fichas, documentos, horarios, nómina, anual, declaraciones.
- Contabilidad: `lib/contabilidad-sections.ts:22-32` — resumen, asientos, libro diario, mayor, balance, estados, conciliaciones, plan de cuentas, periodos.
- Activos: `lib/activos-sections.ts:20-27` — resumen, bienes, depreciación, reportes, toma física, ajustes.
- Marketing: `lib/marketing-sections.ts:15-27` — resumen, platos, días y horas, explorador, clientes, competencia, compras, sectores, contenido.
- Finanzas: `lib/finance-advanced-pure.ts:12-23` — resumen, comparativo, diario, resultados, platos, pérdidas, flujo, presupuesto, proyección, hogar.
- Gastos: `lib/expenses-pure.ts:10-14` — stock, restaurante, hogar.
- Configuración: `lib/config-sections.ts:34-51`, 14 pestañas en 4 grupos:
  - negocio: negocio, operación, envíos;
  - cobros: pagos, facturación;
  - clientes: marketing, datos, avisos;
  - sistema: módulos, seguridad, idiomas, integraciones, IA, automatizaciones.

**Interruptores de módulo** (`lib/modules-pure.ts:6-34`; se leen con `get_module_switches` y se cambian con `set_module_switch`, que pide reautenticación). La base los hace cumplir con `is_module_enabled()`, `accounting_module_enabled()` y `compliance_modules_enabled()` (estas dos van en policies armadas con `execute format`).

| Interruptor | Fase | Dónde lo lee el TypeScript |
| --- | --- | --- |
| `module_mapa` | H15b | `/pedido` (`GuidedOrder.tsx:64`), Nueva orden (`PanelStepData.tsx:28`), Config → Envíos, Marketing → Sectores |
| `module_envios` | H17 | Órdenes (`lib/dispatch.ts:20`), Config → Envíos, `DeliveryCostsCard` |
| `module_clientes` | H18 | `/registro:67`, `LoyaltyConsents`, Marketing → Clientes y Explorador, Nueva orden |
| `module_facturacion` | H27 | Config → Facturación (y la base: factura al cobrar) |
| `module_personalizacion` | H28 | `DishSheet.tsx:100` |
| `module_sucursales` | G02 | Gerencia → Sucursales |
| `module_caja`, `module_rrhh`, `module_declaraciones`, `module_activos`, `module_contabilidad` | G05, G09, G14, G15a, G16a | Solo la base: la pantalla muestra el aviso que llega con el error (`AccountingNotice.tsx:17-19`, `RrhhNotice`…) |

Según `docs/dueno/manual/README.md`, en la laptop del dueño **Caja, Contabilidad, Activos y RRHH estaban apagados** cuando se tomaron las capturas. Hay que confirmarlo antes de revisar esos módulos *(sin verificar en la base)*.

**Permisos que la base revisa** (`has_*permission('…')`, 34 claves):

`accounting.{approve,close,manage,view}`, `assets.{close,manage,view}`, `audit.view`, `cash.{grant_temporary,operate,supervise}`, `customers.{export,view}`, `expenses.manage`, `finance.view`, `hr.{manage,sensitive,view}`, `inventory.{manage,view}`, `invoices.{send,view}`, `marketing.view`, `menu.manage`, `orders.{adjust,create,update_status,view}`, `payments.{confirm,refund}`, `payroll.{approve,review}`, `staff.{manage,reset_password}`.

Aparte están `orders.history` y `settings.manage`, que salen en el catálogo y en `order_visible_without_history`.

**Edge Functions y quién las llama:**

| Función | Desde la app | Desde la base (cron o pg_net) | Prueba unitaria |
| --- | --- | --- | --- |
| `sri-invoices` | `lib/services/sri.ts:123,151` | `sri-dispatch` (cada minuto) y `sri_dispatch_now` | `sri-xml`, `sri-ride`, `sri-recepcion`, `integraciones` |
| `sri-certificate` | `lib/services/sri.ts:186` | — | `sri` (resumen), `sri-firma-p12` (`_shared/p12`) |
| `payphone` | `lib/services/orders.ts:64,91`, `order-adjust.ts:130` | `payphone-reverse` | `payphone` |
| `push-order` | `lib/services/push.ts:47` | disparadores | `avisos-push`, `webpush` |
| `ai-weekly` | `lib/services/content.ts:92` | `ai-weekly` (lunes 06:00) | `ia-*` (lib/ai, espejada en `_shared/ai`) |
| `ai-media` | `lib/services/content.ts:135` | — | `ia-medios` |
| `sources-collect` | `lib/services/competition.ts:87` | `sources-weekly` | `fuentes-oficiales` |
| `translate` | `lib/services/translation.ts:50` | `translation-dispatch` | `translate-*`, `traducir-textos` |
| `staff-accounts` | `lib/services/staff-accounts.ts:17` | — | `cuentas-del-personal` |
| `employee-documents` | `lib/services/rrhh-documents.ts:24` | — | solo `_shared/files` |
| `compliance-files` | `lib/services/compliance.ts:33` | — | `rdep-xml`, `mdt-csv`, `zip-anexo`, `archivo-declaracion` |
| `compliance-reminders` | — | `compliance-daily` | solo `text` |
| `asset-documents` | `lib/services/asset-documents.ts:26` | — | **ninguna propia** |
| `authority-requests` | `lib/services/customers.ts:34` | — | **ninguna propia** |
| `integrations` | `lib/services/integrations.ts:19` | — | `integraciones` (`check`) |
| `legal-watch` | `lib/services/legal-params.ts:45` y `scripts/vigilante.mjs` | — | `vigilante-evidencia` |
| `receipt-cleanup` | — | `receipt-cleanup-daily` | lo lee `ia-medios` |

**Las 21 tareas pg_cron:** `accounting-daily`, `ai-weekly`, `audit-log-monthly`, `compliance-daily`, `cron-history-weekly`, `delivery-coords-daily`, `delivery-drivers-daily`, `legal-watch-checks-daily`, `legal-watch-purge-monthly`, `loyalty-unlink-daily`, `payphone-reverse`, `receipt-cleanup-daily`, `refund-expiry`, `reservations-closeout-daily`, `retention-monthly`, `sources-weekly`, `sri-dispatch`, `translation-dispatch`, `unpaid-expiry`, `zone-stats-daily`. Se ven en Config → Automatizaciones (`list_automations`, `set_automation`, que pide reautenticación fuerte).

---

## 2. Módulo por módulo

### 2.1 Órdenes (panel) — LO MÁS DETALLADO

**Rutas:**
- `/admin/ordenes`, con estas pestañas:
  - `?estado=` (activas y demás);
  - `?antes=<hora>_<id>`: paginación de 50;
  - `?pedido=<uuid>`: un pedido, con `SingleOrderView`;
  - `?estado=reservas&reserva=<uuid>`.
- El historial está en `/admin/gerencia/ordenes`.

**Página:** `app/admin/(panel)/ordenes/page.tsx`:
- KPI en las líneas 82-96 y 124-151;
- «Nueva orden» solo con `orders.create` (línea 112);
- despacho solo para el dueño (línea 87).

**Componentes:**
- `OrderCard.tsx` y `order-card/`: `OrderCardHeader`, `OrderCardDetails`, `OrderCardLines`, `OrderCardActions`, `OrderMoreMenu` y `OrderCardDialogs`.
- Cuadros de la tarjeta: `ChargeDialog` + `ChargeBillingFields`, `RefundDialog`, `RemoveItemDialog`, `CorrectItemDialog`, `CourtesyDialog`, `KitchenFixDialog`, `OrderAdjustDialog`, `AuthorizedDialog`, `ReasonFields`, `OrderInvoiceBadge`. Se suma `AppendItemsDialog` (F-247).
- Lista y filtros: `OrdersFilter`, `finance/DayPickerButton`, `RealtimeOrders`.
- Nueva orden: `NewOrderModal` → `order/guided/{PanelOrderPanel,PanelMenu,PanelStepData,PanelStepCharge}` y `order/AdminMenuList`.
- Reservas: `reservations/*` (21 archivos). Despacho: `dispatch/DispatchPanel`.

**Lógica del cliente:**
- `lib/order-flow/*` (18 hooks: `use-order-card`, `use-charge-rule`, `use-billing-rule`, `use-buyer-lookup`, `use-authorizer`, `use-panel-order`, `use-menu-portions`…);
- `lib/admin-orders(.ts|-pure.ts)`, `lib/order-payload-pure.ts` (F-246: `buildAdminOrderPayload`), `lib/refund-pure.ts`, `lib/order-reasons-pure.ts`, `components/admin/order-card/order-card-meta.ts`.

**Lecturas:**
- `loadAdminOrders` y `loadOrdersKpis` (`lib/admin-orders.ts:136-168`, conteos REST sobre `orders`);
- columnas calculadas `order_visible_without_history`, `order_accepts_items`, `order_delivered_paid`, `order_invoice_badge`, `order_refund_request`, `order_receipt_missing`;
- `countUnseenReservations` (`lib/admin-reservations.ts`), `loadMenu`, `loadDispatchContext`.

**Acciones:**
- Estado de cocina: **PATCH REST** con precondición (`lib/services/order-admin.ts:20-30`), cuidado por los disparadores `order_status_guard` y `trg_orders_action_guard`.
- Cobro: `confirm_payment` (`lib/services/payments.ts`) y `billing_buyer_lookup` (F-245).
- `lib/services/order-adjust.ts`: `cancel_order`, `void_order`, `request_refund`, `decide_refund`, `request_revert`, `request_item_removal`, `correct_order_item`, `add_courtesy_item`, `reopen_order`, `close_not_picked_up`, `append_order_items` (F-247), `create_order` (Nueva orden).
- `lib/services/authorize.ts`: la contraseña de quien autoriza, con `recent_password_auth`.
- Captura de pago: `lib/services/receipts.ts`. Envíos: `lib/services/delivery.ts` (`dispatch_order`…). Reservas: `reservation-panel.ts` y `reservation-refund.ts`. Tarjeta en línea: Edge `payphone`.

**Interruptores:** `module_caja` (el efectivo del personal exige turno), `module_facturacion` (factura al cobrar), `module_envios` (despacho) y `module_mapa`.

**Tareas:** `unpaid-expiry` (vencidos cada 15 min, `cancel_expired_unpaid`), `refund-expiry`, `payphone-reverse` y `sri-dispatch`.

**Docs:** `docs/03` (1 910 líneas, con 19 invariantes en `docs/03:1886-1910`), `docs/39` (P1–P6), `docs/42`, `docs/28` §3.3–3.5 (está vieja, ver §4), `docs/dueno/manual/ordenes.md`, `docs/dueno/negocio/flujo-del-pedido-y-botones.md`.

**Pruebas:**
- e2e:
  - `ordenes.spec` (5): paginación, historial, revertir;
  - `cobro.spec` (4, con el caso F-247 en el árbol);
  - `cancelar.spec` (3), `corregir.spec` (1), `quitar.spec` (1), `pedidos.spec` (3);
  - `nueva-orden-guiada.spec` (2), `envios.spec` (2), `facturacion-gerencia.spec` (1);
  - `celular-tableta`, `pestanas`, `rendimiento` (tope de JS del panel: **265 kB**, `rendimiento.spec.ts:16-20`).
- Unitarias: `admin-orders-pure`, `cobro`, `motivos`, `authorize`, `nueva-orden-guiada`, `ordenes-historial`, `order-flow-pure`, `reservas-panel`, `billing-lookup-pure`, `comprobante-despues`, `agregar-platos-ticket(-sql)`.
- SQL:
  - `cancelar` (789 líneas), `ajustes`, `quitar`, `quitar-con-rechazada`, `reautenticacion-pedidos` (834);
  - `pedidos-vencidos`, `pedidos-del-negocio`, `decisiones-del-flujo`, `comprobante-despues`, `capturas-con-tope`, `servicio-en-mesa`;
  - `ordenes-historial`, `platos-agotados`, `datos-por-cedula`, `agregar-platos-ticket`, `semilla-r37-fuera`, `auditoria-dinero`, `sembrador-tickets`, `borrado`.
- `verify:schema` §5–§7, 5b–5e, 8e, 8u2, 8w, 8z.

**Qué revisar (semilla):**

*A. Estados y transiciones*
1. Para cada tipo (restaurante, para llevar, domicilio, reserva), que `nextKitchen` (`order-card-meta.ts:84-93`) coincida con la máquina de estados de `order_status_guard`, incluso cuando alguien manda un PATCH a mano. Pedir saltos y regresos inválidos (`docs/03` invariante 17).
2. El PATCH de estado (`order-admin.ts`) con dos pantallas a la vez: el aviso «stale» y que no se pise el cambio de la otra.
3. Sin captura no hay cocina: transferencia sin comprobante, plazo de 2 h (24 h la reserva); F-85, la captura se reclama con `receipt_claim` o `receipt_in_use`.
4. F-246: una orden de «Nueva orden» nace en «preparando», se cobre o no al crearla (`lib/order-payload-pure.ts`).
5. F-247 (en curso): «Agregar platos» solo según `order_items_blocker`, en el orden de motivos de `docs/03:1787-1862`. Probar la concurrencia (otra caja cobra entre medio), el doble clic (no tiene clave de idempotencia, límite documentado) y el servicio del 10 %.
6. Cancelar (solo en «nueva») y anular (desde la preparación): motivo y contraseña de quien autoriza, también el dueño. Ver cómo queda el stock: se devuelve o va a merma.
7. Devolución en dos pasos (P4b): el pedido queda en pausa, sin cocina, hasta que se decide; `refund-expiry`.
8. Revertir el cobro: solo sin factura, en dos pasos, con un motivo de la lista; «deshacer» dura 30 minutos (`order_can_undo`).
9. Quitar un plato (P6a): deja al menos una unidad, la nota de crédito parcial (P6b), F-169 (factura no autorizada) y el servicio proporcional.
10. Corregir un plato y dar una cortesía (P5): la cortesía va a $0 y no se factura; la merma va a 5.3.05.
11. «Volver a la cocina» con motivo y «No retirado» (B6.6). F-93: un pedido cobrado y entregado no se devuelve.
12. `unpaid-expiry` cada 15 minutos: nunca anula lo que tiene captura ni lo cobrado.

*B. Cobro*
1. El cuadro «Cobrar»:
   - forma de pago; consumidor final o factura con datos;
   - el tope de USD 50 se mide con `sri_invoice_amount` (con el 10 % y los centavos del IVA por línea).
2. F-245: la cédula trae los datos del comprador. Revisar quién puede (`payments.confirm`), el tope de intentos, la huella en la bitácora y que no muestre datos de otro negocio.
3. Con `module_caja`, el efectivo del personal exige turno (`cash_session_required`); el dueño cobra sin turno.
4. Al cobrar sale la factura (`orders_auto_invoice`) o queda la «venta cobrada sin comprobante». Quien cobra no envía al SRI. La reserva se factura al entregarse (R4).
5. La tarjeta en línea (PayPhone) está construida y apagada: revisar que no se ofrezca.

*C. Lo que muestra la pantalla (verificado en el código)*
1. «Ingresos de hoy» = suma de `total` de los pedidos pagados desde las 00:00 (`lib/admin-orders.ts:146-165`).
   - `total` **incluye el 10 % de servicio**, que según `docs/03` (F-136) y `docs/05` no es ingreso.
   - **No descuenta `order_advance_applied`** de las cuentas de reserva (invariante 14).
   - Hay que compararla con Finanzas y con el Inicio *(los montos dobles, por verificar con datos)*.
2. «Hoy» no es lo mismo en toda la pantalla: los KPI usan `startOfDay()`, que corta a las 00:00 (`lib/utils.ts:149-152`), y la lista corta a las 06:00 (`ORDERS_DAY_CHANGE_HOUR`, `lib/admin-orders-pure.ts:34`).
3. «Sin pagar» y «Activas» cuentan pedidos de cualquier fecha (H33). Hay que decidir si eso es lo que se quiere.
4. El personal solo ve su sucursal (`order_visible_without_history`). Probarlo con un pedido de días anteriores (invariante 9).
5. El presupuesto de JS: `docs/10` midió Órdenes en 264 kB el 22-oct, con tope de 265. Después se sumaron F-244, F-245 y F-247, así que hay que volver a medir con `rendimiento.spec`.

*D. Enlaces con otros módulos*
- Stock: `stock_consumed` y `stock_restored_at`.
- Caja: `cash_expected`, con los anticipos y el 10 %.
- Contabilidad: `acct_order_target` y los `acct_reservation_*_target`.
- Finanzas: `daily_points` por `order_sale_at`.
- Marketing: no cuenta cortesías ni platos quitados.
- Bitácora: `order_events` y `audit_log`.

*E. Pendientes de `docs/41`*
- P1: F-18, F-244, F-245, F-246, F-247.
- P2: F-241.
- P3: F-36, F-38, F-95, F-139.

### 2.2 Reservas (web y panel)

**Rutas:**
- `/pedido`: pasos `StepReservation`, `StepAccounts`, `StepAdvance`;
- `/admin/ordenes?estado=reservas`: `ReservationsView`, `ReservationList`, `ReservationDetail`, `ReservationAccounts`, `ReservationPayments`;
- Nueva orden, para reservas por teléfono.

**Datos y acciones:**
- `create_reservation` (`lib/services/reservations.ts`).
- `reservation-panel.ts`: `add_order_items`, `add_reservation_account`, `rename_reservation_account`, `move_reservation_item`, `merge_reservation_accounts`, `cancel_reservation(_account)`, `reschedule_reservation`, `register_reservation_payment`, `verify_reservation_payment`, `mark_reservation_seen`.
- `reservation-refund.ts`: `request_reservation_refund`, `decide_reservation_refund`, `close_no_show_reservation`.
- Tarea `reservations-closeout-daily`.

**Docs:** `docs/42`, `docs/03:1375-1757`, `docs/dueno/manual/reservas.md`.

**Pruebas:**
- e2e: `reservas-panel.spec` (6), `reservas-cuentas.spec` (1), `nueva-orden-guiada.spec`.
- Unitarias: `reservas-cuentas`, `reservas-panel`.
- SQL: `reservas` (1 734 líneas), `reserva-factura`, `reserva-stock`, `anticipo-devolucion`, `anticipo-revision`, `reservas-en-mis-datos`; `scripts/verificar-bloqueo-reservas.mjs` (dos sesiones, CP-19).

**Qué revisar:**
1. El anticipo (50 % o 100 %) se reparte en los platos (`prepaid`) y se cuenta una sola vez (invariante 14) en la caja, los libros, la factura y el flujo.
2. Hasta 20 cuentas; juntar, pasar un plato, cancelar una cuenta suelta.
3. Especiales desde 20 personas; el stock se descuenta cuando la cocina empieza (4.4); la venta cuenta el día del evento.
4. «No llegó»: el anticipo se retiene (`acct_reservation_retained_target`). Devolverlo va en dos pasos, con la política provisional de 48 h. El cierre diario.
5. Las preguntas 55 (contador) y 56 (abogado) de `docs/25`, y 8c (cómo se factura el anticipo).

### 2.3 Web pública: portada, carta, pedido guiado, seguimiento, Mis pedidos, cuenta

| Ruta | Componentes | Datos y RPC |
| --- | --- | --- |
| `/` | `Hero`, `Philosophy`, `Specialties`, `Categories`, `Story`, `CtaOrder`, `seo/RestaurantJsonLd` | `loadMenu` (REST `menu_items`), `getBusiness` |
| `/menu` | `MenuBrowser`, `MenuItemImage` | `loadMenuResult`, con respaldo `lib/menu-fallback.ts` |
| `/pedido` | `public/guided/*` (35: `GuidedOrder` y los pasos `StepType`, `StepMenu`, `StepTable`, `StepPickup`, `StepDelivery`, `StepReservation`, `StepAccounts`, `StepAdvance`, `StepBilling`, `StepPayment`, `StepReview`, `StepConfirm`; `DishSheet`, `DishAllergies`, `BurgerLayers`…), `order/DeliveryMapPicker`, `checkout/ReceiptUploader` | `create_order`, `create_reservation`, `get_guided_config`, `get_payment_options`, `get_payment_settings`, `delivery_zone_for`, `delivery_fee_quote`, `reserve_receipt_upload`, `attach_order_receipt`, `discard_receipt`, `get_my_allergens` |
| `/pedido/[id]` | `OrderTracker`, `tracking/*` (`TrackingTimeline`, `ReceiptBox`, `OnlinePayBox`, `ReservationAccountBox`, `SoundToggle`) | `track_orders_v2`, `get_order_sounds`, `get_push_config`, `save_push_subscription`; Edge `payphone`, `push-order` |
| `/pago/payphone` | `PayphoneReturn` | Edge `payphone` (apagado) |
| `/mis-pedidos` | `AccountPanel`, `AccountAllergies`, `LoyaltyConsents`, `GuestOrdersView`, `InvoiceDownload`, `LogoutButton` | `loadMyOrders`, `loadMyProfile` (`lib/my-account.ts`), `export_my_data`, `delete_my_account`, `save/forget_my_allergens`, `set_my_consent`, `withdraw_member_consent`, REST `profiles.update`; la URL firmada del RIDE/XML (bucket `invoices`) |
| `/login`, `/registro`, `/recuperar-contrasena`, `/actualizar-contrasena` | `ConsentChoices`, `register/RegisterPending` | Supabase Auth, `handle_new_user`, `ensure_my_profile` (F-238) |
| `/privacidad`, `/terminos` | `LegalDocument` | `messages/*` (`legal.*`), `lib/legal.ts:13-24` (`PRIVACY_VERSION` = 2026-10-09) |
| layout | `Navbar`, `Footer`, `WelcomeNotice`, `OrderNotificationsLazy` | — |

**Docs:** `docs/03`, `docs/42`, `docs/14`, `docs/15`, `docs/20`, `docs/24`.

**Pruebas:**
- e2e: `smoke` (23), `pedido-guiado` (5), `pagos` (4), `teclado` (4), `idiomas` (4), `csp` (4), `celular-tableta` (18), `seguimiento` (1), `cuenta` (1), `alergias-cuenta` (1), `mapa` (2), `tarjeta-en-linea` (1), `rutas` (7), `accesibilidad` (3), `rendimiento` (4).
- Unitarias: `pedido-guiado`, `cart-store`, `order-tracking`, `seguimiento-pasos`, `legal-consent-pure`, `formas-de-pago`, `tarifa-envio`, `mapa-entregas`, `traducciones-opciones`, `menu-respaldo`…
- SQL: `pedido-guiado`, `domicilio-cercano`, `alergias-cuenta`, `tarjeta-en-linea`, `registro-con-perfil`.

**Qué revisar:**
1. Los precios, el stock y la forma de pago los decide `create_order` (invariantes 1, 2 y 8).
2. «Agotado» **solo se ve en el panel**: `menu_portions_available` lo usa solo `PanelOrderPanel.tsx:19,58`. La web pública sigue pendiente (F-244, «la web, aparte»).
3. Los términos se aceptan una vez por teléfono (B6.2).
4. Alergias por plato con el permiso de salud.
5. Domicilio desde el local abierto más cercano, con la tarifa por tramos.
6. Seguimiento de 30 días; sonidos; push (apagado).
7. `InvoiceDownload`, que es una pieza pública, importa `lib/services/sri.ts`, el módulo de las acciones del SRI del panel (`components/public/InvoiceDownload.tsx:6`). Ver si conviene separar `invoiceFileUrl`.
8. Los T&C frente a lo que hace el sistema: ver §2.18.

### 2.4 Caja (Gerencia → Caja)

**Ruta y componentes:** `/admin/gerencia/caja` con `cash/{OpenShiftForm,ShiftView,ApprovalsPanel,SessionsPanel,TemporaryGrantsPanel,CashSettingsCard,CashAlertsPanel,CashVoidsPanel}`.

**Datos:**
- Lecturas (`lib/cash.ts:30`): `cash_sessions_overview`, `cash_voids_report`, `my_cash_context`, `temporary_grants_overview`.
- Acciones (`lib/services/cash.ts`): `open_cash_session`, `register_cash_movement`, `submit_cash_count`, `close_cash_session`, `review_cash_session`, `decide_cash_movement`, `review_cash_alert`, `grant/revoke_temporary_permission`.

**Interruptor:** `module_caja`.

**Docs:** `docs/25` §5.2 y §6, `docs/03:604-617`, `docs/dueno/manual/caja.md`.

**Pruebas:**
- e2e: `caja.spec` (1: turno completo). Unitaria: `turnos-de-caja`.
- SQL: `cajas-y-arbol`, `caja-retiros` (F-137), `caja-supervision` (F-154), `comprobantes-caja` (F-160), `acceso-en-vivo`. `verify:schema` §8n.

**Qué revisar:**
1. El conteo ciego y el fondo; las salidas y los retiros se suman (F-137).
2. Para cerrar, los pedidos del turno tienen que estar cobrados o cancelados.
3. Revisa otra persona (`cash.supervise`), salvo el dueño.
4. El permiso temporal y su revocación programada (F-159).
5. Alertas y anulaciones; `cash_expected` con los anticipos y el 10 %.
6. Los asientos de movimiento y de cierre (faltante o sobrante).
7. Dos cajas abiertas (F-36).
8. En la UI solo hay una e2e: aprobaciones, alertas y permisos temporales no tienen e2e.

### 2.5 Facturación electrónica (SRI)

**Rutas y componentes:**
- `/admin/configuracion/facturacion`: `billing/{IssuerForm,CertificateCard,EmissionPointsCard,TaxPeriodsCard,DishesTaxCard,ProductionCard,EntityPicker}`, con `?entidad=` para elegir la entidad legal.
- `/admin/gerencia/facturacion`: `gerencia/invoicing/*` (`InvoicesTable`, `UninvoicedSales`, `CreditNotes`, `CreditNoteForm`, `ReissueInvoiceButton`, `ConfirmSendButton`, `InvoiceSriAnswer`, `InvoiceAttempts`).
- En Órdenes, `OrderInvoiceBadge` y el cuadro «Cobrar». En `/mis-pedidos`, `InvoiceDownload`.

**Datos:**
- Lecturas: `loadBillingData` (`lib/sri.ts`, REST de `branches`, `legal_entities`, `sri_emission_points`, `tax_rate_periods`, `menu_items`) e `invoices_list` (`lib/invoicing.ts:29`).
- Acciones (`lib/services/sri.ts`): `save_sri_issuer`, `save_sri_establishment`, `save_sri_emission_point`, `save_tax_rate_period`, `delete_tax_rate_period`, `save_menu_item_tax`, `enable_sri_production`, `remove_signing_certificate`, `prepare_invoice`, `prepare_uninvoiced`, `issue_credit_note`, `reissue_invoice`, `dismiss_uninvoiced_sale`, `dismiss_credit_note_request`, `delete_test_invoice`, `add_billing_to_order`.
- Edge `sri-invoices` (cola, XML, SOAP, RIDE, correo) y `sri-certificate`. Tarea `sri-dispatch`.

**Interruptor:** `module_facturacion` (encendido en producción según `docs/10`).

**Docs:** `docs/22` (1 100 líneas), `docs/39`, `docs/dueno/manual/facturacion.md`.

**Pruebas:**
- e2e: `facturacion`, `facturacion-entidades`, `facturacion-gerencia`, `idiomas-panel`.
- Unitarias: `sri`, `sri-xml`, `sri-ride`, `sri-recepcion`, `sri-firma-p12`, `facturacion-fechas`, `facturacion-gerencia`, `billing-lookup-pure`.
- SQL: `sri`, `sri-s15`, `facturacion-apagada`, `factura-reemitida`, `factura-borrada-sin-comprador`, `nota-reemplazada`, `nota-sin-solicitud`, `quitar-con-rechazada`, `reserva-factura`, `archivos-de-facturas-de-prueba`, `sembrador-sri`, `datos-por-cedula`. `verify:schema` §8o.

**Qué revisar:**
1. La numeración y la clave de acceso de 49 dígitos.
2. El IVA por línea (F-172: P2, se verifica con las pruebas del SRI del dueño) y F-139 (centavos, riesgo aceptado).
3. La tarifa por fecha (15 % y el 8 % de turismo).
4. El 10 % va como propina; la reserva lleva dos formas de pago.
5. Los cambios críticos del emisor piden reautenticación (S15).
6. La firma vence el 2027-09-04.
7. La entidad de pruebas en producción se quita en S13.
8. El régimen del restaurante lo confirma el contador.
9. Correo: Config → Integraciones → correo.

### 2.6 Contabilidad — LO MÁS DETALLADO

**Rutas:** `/admin/contabilidad`, con `asientos` (`?nuevo=manual`), `libro-diario`, `mayor`, `balance`, `estados`, `conciliaciones`, `plan-de-cuentas`, `periodos` y `[seccion]`.

**Componentes:** `accounting/*` (22): `AccountingSummary`, `GeneratePanel`, `EntriesFilters`, `EntriesList`, `EntryDetailView`, `EntrySourcesList`, `ManualEntryEditor`, `JournalReport`, `LedgerReport`, `TrialBalanceReport`, `StatementsReport`, `ReconciliationPanel`, `ChartOfAccountsPanel`, `RoleAccountsPanel`, `SourceClassificationPanel`, `PeriodsPanel`, `CloseYearPanel`, `RangeForm`, `AccountingNotice`, `AccountingTabGate`.

**Datos:**
- Lecturas (`lib/accounting.ts`): `acct_overview`, `acct_chart`, `acct_entries_list`, `acct_entry_detail`, `acct_journal`, `acct_ledger`, `acct_trial_balance`, `acct_statements`, `acct_reconciliation`, `acct_classification_list`.
- Acciones (`lib/services/accounting.ts`): `acct_generate` (en tandas), `acct_preview` (simular), `acct_approve_entries`, `acct_delete_draft`, `acct_save_manual_entry`, `acct_reverse_entry`, `acct_set_period_status`, `acct_close_year`, `acct_save_account`, `acct_set_role_account`, `acct_classify_source`, `acct_save_settings`.
- Generadores (SQL): `acct_sync_source` con un `acct_*_target` por origen: `order`, `reservation_payment`, `reservation_refund`, `reservation_retained`, `cash_movement`, `cash_close`, `purchase`, `inventory_day`, `expense`, `driver_cost`, `payroll`, `termination`, `profit_sharing`, `depreciation`, `asset_event`.
- Tarea `accounting-daily` (04:15, `acct_generate_scheduled`).

**Interruptor y permisos:** `module_contabilidad` (nace apagado); `accounting.{view,manage,approve,close}`; acuerdo de confidencialidad (`AccountingNotice.tsx:17`).

**Docs:** `docs/36` (incluye los casos de libro en §5 y las pruebas en §8), `docs/05`, `docs/17:113-125`, `docs/25` §8 (preguntas 46–50), `docs/dueno/manual/contabilidad.md`, `docs/28` §3.19.

**Pruebas:**
- e2e: `contabilidad.spec` (**1**: asiento manual, libro diario, balance, estados, conciliaciones y simular).
- Unitaria: `contabilidad` (editor, árbol, CSV, meses, pestañas y el gemelo de `expense_amount_between`).
- SQL: `contabilidad` (1 213 líneas, §1–§10), `sembrador-contabilidad`, `perdidas` (R5), `auditoria-dinero`. `verify:schema` §4b.

**Qué revisar (semilla):**

*Puesta en marcha*
1. Encender el módulo; la fecha de inicio y el asiento de apertura (Periodos).
2. Plan validado; método de inventario (periódico o perpetuo).
3. Cada rol asignado a una hoja activa de su tipo: entre ellos 1.1.07 «IVA en compras» (`vat_credit`), 2.1.16 «Anticipos de clientes», 2.1.17 «Servicio por distribuir» y 5.3.05 «Cortesías y pérdidas».
4. Comparar el plan sembrado con el del contador (pregunta 46).

*Por origen (tabla de `docs/36` §5), con la operación sembrada*
1. **Ventas:** el IVA sale de `order_tax_lines`, la misma función que la factura; con factura autorizada en producción, de la factura. Revisar:
   - el centavo de redondeo y la tarifa del día;
   - «Ingresos por entrega»;
   - que el 10 % vaya al pasivo 2.1.17 y no a la venta.
2. **Reservas:** el anticipo va a 2.1.16 el día que se verifica; al consumirse pasa a Ventas e IVA. La devolución y lo retenido («No llegó»): ¿qué cuenta?
3. **Cobrado y cancelado** → «Valores por devolver». **Reembolsado**. **Plato quitado.** F-24: con factura autorizada, la venta se queda como se declaró menos sus notas de crédito.
4. **Caja:** entrada, salida (cuenta elegida o «por clasificar»), retiro (efectivo por depositar), devolución y cierre (faltante o sobrante). Que la cuenta Caja sea igual a lo contado.
5. **Compras:** periódico → Costo de alimentos; perpetuo → Inventario; contra «Compras por conciliar».
   - **Verificado:** `purchases` no tiene proveedor, RUC, número de factura, IVA ni sucursal (columnas en `lib/database.types.ts`). El rol `vat_credit` existe pero las compras no lo alimentan.
   - F-215 (P2) espera al contador: el IVA en régimen general, posibles retenciones y el ATS.
6. **Costo de ventas del día** (solo perpetuo, al costo promedio). Las mermas de pedidos y las cortesías van a 5.3.05.
7. **Gasto fijo:** se devenga el último día del mes con `expense_amount_between`, gemelo de `amountOnDay`; aprobado, queda congelado.
8. **Motorizados:** «Envíos a domicilio» contra «Motorizados por pagar», y su pago.
9. **Nómina** (`acct_payroll_target`): cuadra al centavo con el costo del empleador (777,27; 681,13; 556,94). Comparar su estructura con la hoja «ASIETO CONT.» del Excel del contador; el IVA o las tasas pueden ser distintos.
10. **Salida** (finiquito) y **utilidades** (31-dic).
11. **Activos:** depreciación, bajas e impuesto diferido (`acct_depreciation_target`, `acct_asset_event_target`).

*Control*
1. Cuatro ojos: el manual lo aprueba otra persona (el dueño puede aprobar lo suyo); el automático, cualquiera con `approve`.
2. Lo aprobado no cambia, ni como `postgres`; una corrección es otro asiento (reversión o diferencia).
3. Generar dos veces deja lo mismo. «Simular» no escribe nada.
4. Cierre de mes:
   - va en orden, sin borradores y sin saldo «por clasificar»;
   - la numeración queda sin huecos;
   - `acct_before_close` corre por tandas de 150, con un tope de 20 tandas y 3 000 orígenes (F-79);
   - solo se reabre el último mes, con motivo.
5. Cierre del ejercicio: las cuentas de resultados pasan al resultado del ejercicio.
6. El hogar nunca entra. Sin datos personales en los automáticos. Nada se escribe por REST.

*Reportes*
1. Libro diario (numerado en los meses cerrados, «provisional» en los abiertos), mayor (saldo inicial, por sucursal), balance (sumas iguales) y estados (Activo = Pasivo + Patrimonio + resultado sin cerrar).
2. El CSV usa «;» y coma decimal: abrirlo en Excel en español.
3. Las conciliaciones del mes con datos reales: ventas, caja, IVA (libros contra facturas autorizadas menos notas), nómina, motorizados, Finanzas contra Contabilidad y «por clasificar».

*El Excel del contador*
- **«ROL GRAL.»** ↔ `PayrollSlipsTable`: solo 6 columnas (persona, días, bruto, descuentos, neto, costo; `components/admin/rrhh/PayrollSlipsTable.tsx:36-43`) y **sin CSV ni Excel**.
- **«COMPROBANTE INDIVIDUAL»** ↔ `PayslipSheet`: se imprime o se guarda en PDF desde el navegador (`app/admin/(panel)/rrhh/nomina/imprimir/page.tsx`).
- **«ASIETO CONT.»** ↔ el asiento automático de nómina.

*Pendientes*
- F-215; preguntas 46–50; las formalidades del libro diario siguen DUDOSAS (`docs/36` §7).
- Cobertura delgada en la UI: generar, clasificar, asignar roles, cerrar el mes y cerrar el año solo se prueban en SQL.

### 2.7 RRHH y nómina (y Mi ficha)

**Rutas:**
- `/admin/rrhh`: fichas, con `EmployeesPanel` y `StaffSidePanels`.
- `documentos`; `horarios` (`TimeEntriesPanel`, `ShiftsAndLeavesPanel`, `RestDaysForm`).
- `nomina` (`PayrollRunsList`, `PayrollRunActions`, `PayrollSlipsTable`, `PayrollAdjustmentsPanel`, `InternalRegulationCard`, `PayrollLegalAlerts`) y `nomina/imprimir?nomina=|rol=`.
- `anual` (`?vista=vacaciones|utilidades`) y `anual/finiquito?salida=`.
- `declaraciones` (`?vista=retenciones|iess|ajustes|rdep|salarios`), `declaraciones/107`, `declaraciones/hoja`.
- `/admin/mi-ficha`, `/mi-ficha/rol`, `/mi-ficha/107`.

**Datos:**
- `lib/rrhh.ts`: `employees_overview`, `employee_documents_overview`, `employee_schedule_overview`, `my_clock_status`, `my_employee_record`.
- `lib/payroll.ts`: `payroll_runs_overview`, `payroll_run_detail`, `payslip_detail`, `my_payslips`, `legal_watch_payroll_alerts`.
- `lib/annual.ts`: salidas, utilidades y vacaciones.
- `lib/compliance.ts`: `compliance_calendar`, `compliance_overview`, `compliance_filings_list`, `compliance_filing_detail`, `compliance_data_sheet`, `tax_certificate`, `my_tax_certificates`.
- Acciones de `lib/services/rrhh.ts`:
  - nómina: `create_payroll_run`, `calculate_payroll`, `advance_payroll_run`, `delete_payroll_run`, `save/delete_payroll_adjustment`, `raise_salaries_to_minimum`;
  - fichas y horarios: `save_employee*`, `read_employee_sensitive`, `save_work_shift`, `save_time_entry`, `save_employee_leave`, `save_employee_rest_days`;
  - avisos y confidencialidad: `clock_in_out`, `confirm_legal_notice`, `accept_confidentiality`.
- Acciones de `annual.ts` y `compliance.ts`. Edge `employee-documents` y `compliance-files`.
- Cálculo en SQL: `payroll_calculate_slip`, `payroll_income_tax`, `classify_interval`, `employee_month_hours`, `termination_calculate`, `profit_sharing_compute`, `employee_vacation_balance`, `rdep_dataset`, `compliance_iess_dataset`, `mdt_termination_lines`.
- Los parámetros legales están en `legal_parameter_versions` (G07).

**Interruptores y permisos:** `module_rrhh` y `module_declaraciones`; `hr.view`, `hr.manage`, `hr.sensitive`, `payroll.review`, `payroll.approve`; confidencialidad.

**Docs:** `docs/25` §5.3–5.5 (tabla de la ley 2026 y casos de libro), `docs/investigacion/gerencia/nomina-{2026,casos-especiales,declaraciones}.md`, `docs/47` (EIPD), `docs/dueno/manual/rrhh.md`, `docs/dueno/informes/revision-2026-10-25/`.

**Pruebas:**
- e2e: `rrhh.spec` (6): ficha y décimo cuarto por región, documentos, horas suplementarias, nómina (quien revisa no aprueba), salida y declaraciones.
- Unitarias: `rdep-xml`, `mdt-csv`, `zip-anexo`, `archivo-declaracion`, `declaraciones`, `declaraciones-anuales`, `documentos-empleado`, `cuentas-del-personal`, `rrhh-conservacion`. **No hay** unitarias para `lib/payroll-pure.ts`, `lib/rrhh-pure.ts` ni `lib/annual-pure.ts`.
- SQL: `rrhh` (5 349 líneas, §1–§10), `nomina-revision`, `rrhh-conservacion`, `rrhh-cuentas-operativas`, `ficha-solo-nomina`, `ficha-propia`, `cuenta-ex-personal`. `verify:schema` §8r. Casos CP-22 y CP-35.

**Qué revisar (cada nómina y cada tipo):**
1. Los parámetros vigentes contra la fuente oficial:
   - SBU 482; IESS 9,45 % y 11,15 %; IECE y SECAP 0,5 % (DUDOSO);
   - fondos de reserva 8,33 % desde el mes 13;
   - décimos mensuales por defecto, con el 14.º por región;
   - valor hora = sueldo / 240 (PROBABLE); recargos del 25, 50 y 100 %;
   - vacaciones; utilidades 15 % (10 por días, 5 por cargas); salario digno;
   - tabla del IR 2026 (F-199, migración `20261027610000`); jornada parcial de hasta 36 h (F-206).
2. Confirmar el aviso de la tabla del IR antes de aprobar una nómina (`docs/10`).
3. Los casos de libro: neto 634,45 y costo 777,27; con el SBU, 556,94 y 681,13; liquidación por despido 2.470,25.
4. Los tipos de `docs/25` §5.4:
   - parcial, eventual (+35 %), juvenil, menor de edad;
   - discapacidad (exoneración del IR), Galápagos (IPCEG, DUDOSO);
   - maternidad, paternidad, lactancia, enfermedad (los 3 primeros días al 50 o al 100 %, DUDOSO);
   - más de un empleador.
5. El flujo: crear → calcular → revisar → aprobar (cuatro ojos) → cerrar. Los candados y la «nómina vieja» si cambian sus datos.
6. Los ajustes: los errores se muestran y no se descuentan (pendiente del dueño).
7. Lo que se descarga para el contador:
   - el rol general **no tiene CSV ni Excel** y en pantalla tiene 6 columnas;
   - el rol individual se imprime o se guarda en PDF;
   - hay RDEP en XML (XSD 2023), el 107, el CSV de Salarios en Línea y el acta de finiquito;
   - el IESS es solo un cuadre, sin archivo oficial.
8. F-200 a F-205 (P2) y F-99.
9. Horarios: los cruces de medianoche y los feriados. Mi ficha (marcar entrada y salida) **no tiene e2e** (solo el humo de rutas).

### 2.8 Finanzas

**Rutas:** `/admin/finanzas` (resumen), `comparativo`, `diario`, `resultados`, `platos`, `perdidas`, `flujo`, `presupuesto`, `proyeccion`, `hogar` (solo el dueño).

**Componentes:** `finance/summary/{MonthSections,OverviewSections,FinanceAtoms}`, `finance/advanced/*`, `finance/modal/*`, `DeliveryCostsCard`, `ClickableDayStat`, `ClickableRangeStat`.

**Datos:**
- `lib/finance.ts`: `daily_points`, `finance_payroll_estimate`, y `fetchStockProjection` / `fetchExpenseBreakdown`, que leen tablas por REST y calculan en TypeScript.
- `lib/finance-advanced.ts`: `finance_pnl`, `finance_dish_margin`, `finance_cashflow`, `finance_budget_report`, `finance_projection`, `finance_household`, `finance_losses`.
- `lib/services/finance.ts`: `finance_day_detail`, `finance_range_breakdown`. `finance-budgets.ts`: `save_budget`. `delivery.ts`: `delivery_costs`.

**Docs:** `docs/05` (definiciones y meta), `docs/17`, `docs/38` (fórmulas y caso de junio de 2025), `docs/dueno/manual/finanzas.md`.

**Pruebas:**
- e2e: `finanzas-avanzadas` (1), `finanzas-modales` (1), `pestanas`. Diario y Resumen solo pasan por el humo de rutas.
- Unitarias: `finance-pure`, `finanzas-{lib,modales,periodos,resumen,avanzadas}`. **No hay** prueba de `stockProjection`.
- SQL: `finanzas`, `perdidas-reporte`, `sembrador-finanzas`, `permisos-finanzas-inventario`. `verify:schema` §8i y §8t.

**Qué revisar (el punto 5a está verificado en el código):**
1. **«Con el stock actual podrías generar…»** (`OverviewSections.tsx:170-233`, `lib/finance.ts:201-224`, `lib/finance-totals-pure.ts:107-154`):
   - a) Suma cada plato **como si todo el stock fuera solo para él** (líneas 116-139): los insumos compartidos se cuentan varias veces y el «potencial» total sale inflado.
   - b) No filtra los platos ocultos (`is_active`) ni los archivados (`archived_at`): la consulta de `lib/finance.ts:206` trae toda la carta.
   - c) Ignora los platos que solo tienen recetas por variante o de combo (líneas 118-121).
   - d) Usa el precio promedio de las variantes, con IVA.
   - e) No revisa `.error` de sus cuatro consultas (líneas 204-219). Si la base falla, muestra «Configura recetas…» en vez de un aviso de error, lo que choca con la regla C11.
   - f) Al personal con `finance.view` le muestra «Gasto mensual hogar» (línea 184) sin la puerta `access.admin`. La policy de F-150 (`20261027260000…sql:22-27`) le devuelve solo lo del local, así que verá $0 y una «cobertura (restaurante + hogar)» que no es cierta.
   - g) `monthlyBurn` (`lib/finance-pure.ts:18-28`) no mira `end_date` ni `start_date`. Gastos → Restaurante usa `runningExpenses` (`gastos/restaurante/page.tsx:22-23`), así que **el «Gasto mensual restaurante» de Finanzas y la meta del mes (`finanzas/page.tsx:53`) pueden no coincidir con Gastos** cuando un gasto ya terminó.
   - h) La «cobertura» no incluye la nómina (desde F-212 los sueldos no van en Gastos).
   - Decidir si el bloque va en Inventario, en Finanzas o en los dos (§3, pregunta 2).
2. `fetchExpenseBreakdown` (`lib/finance.ts:109-130`) ignora el error de `expenses` y, si falla, devuelve ceros sin marcar `degraded`.
3. **El mapa de calor (5b) no existe en Finanzas.** El de Marketing (`components/admin/marketing/Heatmap.tsx`, RPC `mkt_sales_heatmap`) cuenta unidades y pedidos por día × hora y **exige `is_admin()`** (migración `20261016080000…:682`). Uno de Finanzas necesitaría su propia RPC con permiso de finanzas y el mismo criterio de ingresos de `daily_points`: fecha de venta y sin el 10 %.
4. Las definiciones (ingresos ≠ cobrado; el hogar nunca resta) deben verse igual en Inicio, Órdenes, Finanzas y la conciliación de Contabilidad.
5. La meta = fijos + nómina + stock proyectado, × 1,3 o × 1,5 (F-207 sobre el costo). `fetchPayrollEstimate` da 0 si falla, sin avisar (decisión documentada en F-212).
6. El flujo de caja con los anticipos el día que se verifican; el punto de equilibrio; la proyección por día de la semana; el hogar solo para el dueño (F-149 y F-150).

### 2.9 Gastos

**Rutas:** `/admin/gastos/{stock,restaurante,hogar}`.

**Componentes:** `ExpenseForm`, `ExpenseList`, `ExpenseRow`, `ExpenseMonthAgenda`, `ExpenseEndDialog`, `VoidReasonDialog`, `PurchaseForm`, `PurchaseRow`, `PurchaseInventoryPicker`.

**Datos:**
- `lib/services/expenses.ts`: `listExpenses`, la inserción **REST** de `expenses` (línea 98), `end_expense`, `void_expense`, `set_expense_category`, `household_purchase_totals`.
- `lib/services/purchases.ts`: `register_purchase` y `void_purchase`.
- Las páginas crean el cliente de Supabase ellas mismas (`gastos/*/page.tsx`), a diferencia del patrón de cargadores en `lib/`.

**Docs:** `docs/05:61-90`, `docs/04` («Cómo entra el stock»), `docs/dueno/manual/gastos.md`.

**Pruebas:**
- e2e: `compras` (1), `gastos-menu` (1), `pedidos`. Unitarias: `gastos-anulados`, `gastos-rubros`.
- SQL: `anular` (R6b-2), `permisos-carta-gastos`. `verify:schema` §7c.

**Qué revisar:**
1. La frecuencia y el día de pago; terminar o anular un gasto (R6b-2).
2. Los rubros (F-214); el aviso de «parece un sueldo».
3. La compra suma stock y su anulación deja de ser costo (F-51).
4. El hogar solo para el dueño; la coherencia con Finanzas (§2.8, punto 1g).
5. Compras sin proveedor ni IVA (§2.6).

### 2.10 Inventario y recetas

**Rutas:** `/admin/inventario` («Objetivos y recetas») y `/admin/inventario/movimientos` (`?tipo=`).

**Componentes:** `inventory/*` (13): `InventoryOverview`, `InventoryForm`, `InventoryRow`, `QuantityEditor`, `MinimumEditor`, `ProductionPanel`, `ProductionDishRow`, `DishRecipes`, `RecipeEditor`, `RequirementsTable`, `MovementsTable`, `MovementsCsvButton`.

**Datos:**
- `lib/inventory.ts`: `inventory_valuation`, `inventory_movements_list` y REST de `inventory_items`, `menu_items`, `recipes`.
- `lib/services/inventory.ts`: inserción REST de un insumo (línea 34), cambio de `min_quantity` y `archived_at` (líneas 75 y 92), `adjust_stock` y `set_recipe`.
- Importador: `npm run recetas:importar`.

**Docs:** `docs/04`, `docs/17`, `docs/38` §1, `docs/dueno/manual/inventario.md`, `docs/dueno/guias/recetas.md`.

**Pruebas:**
- e2e: `inventario` (1). Movimientos solo pasa por el humo.
- Unitarias: `inventario`, `inventario-movimientos`, `recetas-importar`, `menu-portions`.
- SQL: `inventario`, `recetas-variantes` (F-133), `archivar`, `platos-agotados`, `reserva-stock`. `verify:schema` §6 (concurrencia) y §8s. Además `scripts/verificar-bloqueo-stock.mjs`.

**Qué revisar:**
1. El libro de movimientos con su costo promedio; ajuste contra merma (con motivo).
2. Los 5 niveles de alerta; el mínimo efectivo (el mayor entre el manual y el de las recetas).
3. Las recetas por variante y la del combo; en producción `recipes` está vacía (bloqueante en `docs/10`).
4. Archivar, no borrar; comprar un insumo archivado lo desarchiva.
5. Tres lugares hablan de qué comprar y se pisan: Inventario (alertas), Marketing → Compras (cobertura) y Contenido → `PurchaseList` (la IA). Decidirlo junto con el punto 5a.

### 2.11 Carta (menú), personalización 3D y traducción del plato

**Ruta:** `/admin/menu`.

**Componentes:** `MenuItemForm` + `MenuItemFormFields`, `MenuItemPriceFields`, `MenuItemExtrasFields`, `MenuItemTranslationsFields`, `MenuItemComponentsEditor`, `ImageUploadField`, `ModelUploadField`, `MenuItemRow`, `MenuCategoryFlags`, `use-menu-item-editor`, `DishTranslationProvider`.

**Datos:**
- `lib/services/menu.ts`: inserción y cambios **REST** de `menu_items` (líneas 79-223: crear, editar, banderas, `is_active`, `archived_at`), `save_menu_item_allergens` y `save_menu_item_components`.
- `menu-models.ts`: `save_menu_item_model` y `delete_menu_item_model`.
- Traducción: `translation.ts` y Edge `translate`.

**Interruptor:** `module_personalizacion`.

**Docs:** `docs/04`, `docs/14`, `docs/20`, `docs/dueno/manual/menu.md`.

**Pruebas:**
- e2e: `gastos-menu`, `imagenes`, `personalizacion`, `visor-3d` (4), `traducir-al-guardar`, `traducir-en-servidor`, `idiomas`.
- Unitarias: `menu-images`, `personalizacion`, `visor-3d`, `traducir-*`, `translate-*`.
- SQL: `menu` (el precio en la base, B12), `archivar`, `borrado`, `personalizacion`, `traducciones`, `cola-traduccion`, `permisos-carta-gastos`. `verify:schema` §7d, §8u, §8u-bis, §8u-ter, §8v.

**Qué revisar:**
1. El precio, las variantes, los combos y «Agrégale».
2. Los alérgenos, que se guardan de una vez (F-54).
3. El IVA por plato (Configuración → Facturación).
4. Las fotos y el modelo GLB.
5. Las traducciones (que no pisen las manuales).
6. Las escrituras REST protegidas por policies y disparadores.

### 2.12 Activos fijos

**Rutas:** `/admin/activos`, con `bienes` (`?nuevo=1`, `bienes/[id]`), `depreciacion` (`?mes=`), `reportes`, `toma-fisica` (`?etiquetas=all`) y `ajustes`.

**Componentes:** `assets/*` (21).

**Datos:**
- `lib/assets.ts`: `asset_overview`, `asset_list`, `asset_detail`, `asset_period_lines`, `asset_reports`, `asset_count_detail`.
- `lib/services/assets.ts`: `asset_save`, `asset_category_save`, `asset_settings_save`, `asset_dispose`, `asset_close_month`, `asset_close_year`, `asset_count_start`, `asset_count_scan`, `asset_count_close`.
- Edge `asset-documents`.

**Interruptor:** `module_activos`.

**Docs:** `docs/37`, `docs/dueno/manual/activos.md`.

**Pruebas:**
- e2e: `activos` (1). Unitaria: `activos` (no hay para `assets-pure` ni `assets-reports-pure`).
- SQL: `activos`, `sembrador-activos`.

**Qué revisar:**
1. El calendario contable y el deducible; el cierre en orden.
2. Las bajas y el impuesto diferido; los asientos.
3. La toma física con QR.
4. Las decisiones del contador (`docs/37` §8).

### 2.13 Gerencia: bitácora, sucursales, roles, personal, clientes y oficios, historial

| Pestaña | Ruta | Datos y acciones | Pruebas |
| --- | --- | --- | --- |
| Bitácora | `/admin/gerencia` | `audit_log_list` (`lib/audit.ts:17`), `AuditFiltersForm`, `AuditDetail` | unitaria `bitacora`; SQL `bitacora-por-area`; sin e2e propia |
| Sucursales | `/sucursales` | REST de `branches`, `cash_registers`, `legal_entities`, `org_units`, `branch_permits`; `save_branch`, `save_cash_register`, `save_legal_entity`, `save_org_unit`, `move_*`, `delete_*`, `set_branch_location`, `save_branch_permit`; `module_sucursales` | e2e `sucursales`, `sucursales-arbol`; unitaria `sucursales`; SQL `cajas-y-arbol`, `sucursal-por-fila` |
| Roles | `/roles` | REST de `roles` y `permissions`, `staff_access_overview`; `save_role`, `delete_role`, `assign_staff_role`, `revoke_staff_role` | e2e `roles`; unitaria `roles-y-permisos`; `verify:schema` §8l |
| Personal | `/personal` | `staff_members`, `has_confidentiality`; Edge `staff-accounts`, `save_staff_member` | e2e `personal`; unitaria `cuentas-del-personal`; SQL `rrhh-cuentas-operativas`; `verify:schema` §8m |
| Caja | `/caja` | ver §2.4 | — |
| Clientes | `/clientes` | `customers_search`, `customer_record` (con motivo, F-186), `authority_request_*`, Edge `authority-requests` | e2e `gerencia-clientes`; unitaria `customers-pure`; SQL `clientes-con-motivo`; `verify:schema` §8r (G06) |
| Órdenes (historial) | `/ordenes` | vista `order_history` (`lib/order-history.ts:36`) | e2e `ordenes`; SQL `ordenes-historial`; `verify:schema` §8z |
| Facturación | `/facturacion` | ver §2.5 | — |

**Docs:** `docs/25`, `docs/06`, `docs/dueno/manual/gerencia.md`.

**Qué revisar:**
1. La bitácora, cada área la suya (F-152).
2. Un permiso de una sucursal no abre las otras (F-158).
3. La cuenta nueva del personal: contraseña temporal, MFA y bloqueo.
4. Los oficios de autoridad (DR40 y F-239 pendientes).
5. El historial sin datos de contacto.

### 2.14 Marketing e IA (punto 5c)

**Rutas:** `/admin/marketing`, con `platos`, `dias-horas`, `explorador`, `clientes`, `competencia`, `compras`, `sectores` y `contenido`.

**Componentes:** `marketing/*` (32) y `marketing/content/*` (11): `ProposalCard`, `ProposalActions`, `ProposalEditor`, `ScriptEditor`, `ProposalVersions`, `ProposalHistory`, `ProposalMedia`, `MediaTile`, `MediaDiscardForm`, `PurchaseList`, `PrepareWeekButton`.

**Datos:**
- `lib/marketing.ts`: todas las `mkt_*` (`sales_by_item`, `weekday_patterns`, `prep_suggestion`, `item_affinity`, `dish_quality`, `sales_heatmap`, `explore`, `customer_insights`, `top_customers_by_item`, `customer_weekday_regularity`, `competitor_board`, `inventory_coverage`, `sales_by_zone`, `zone_stats`).
- Competencia: `services/competition.ts` (inserciones REST de `competitors` y `competitor_posts`; Edge `sources-collect`).
- Contenido: `lib/content.ts` y `services/content.ts` (`ai_decide_proposal`, `ai_edit_proposal`, `ai_edit_script`, `ai_request_media`, `ai_discard_media`, `ai_confirm_label`, `ai_mark_purchase`; Edge `ai-weekly` y `ai-media`).
- Consultas guardadas (`mkt_save_query`, `mkt_archive_query`) y zonas (`mkt_refresh_zone_stats`).
- Configuración → IA: `ai_budget_status` y `ai_recent_stops`.

**Permisos:** solo el dueño; las `mkt_*` validan `is_admin()`.

**Docs:** `docs/16` (809 líneas), `ai/`, `docs/dueno/manual/marketing.md`.

**Pruebas:**
- e2e: `marketing` (4), `marketing-clientes`, `marketing-sectores` (3), `competencia`, `fuentes`, `contenido`, `contenido-semana` (3), `contenido-medios`, `configuracion-ia` (3).
- Unitarias: más de 20 `ia-*`, `contenido*`, `marketing-pure`, `explorer-pure`, `sectores-mapa`, `zones-pure`, `fuentes-oficiales`.
- SQL: `ia-datos`, `ia-semanal`, `ia-historial`, `ia-medios`, `fuentes`. `verify:schema` §8f–8h, §8w, §8y, §9. Además `verificar-candado-ia.mjs`.

**Qué revisar (verificado en el código, para 5c):**
1. **Competencia y nicho:**
   - `competitors` solo guarda nombre, usuario y red;
   - la recolección es YouTube y Meta por API más la captura asistida;
   - «la búsqueda web del modelo no se implementó» (`docs/16` §5);
   - no hay datos del nicho: precios, carta, zona, reseñas.
2. **Las imágenes enviadas y lo que vuelve:**
   - Claude no recibe imágenes; el tablero es solo texto (`lib/ai/payload.ts`).
   - Gemini recibe la foto real del plato (`lib/ai/gemini.ts:84-96`).
   - El panel muestra solo la miniatura que devuelve (`MediaTile.tsx:58`): `ProposalMediaItem` (`lib/content-media-pure.ts:9-21`) no guarda el prompt ni la foto de entrada.
3. **Video:** B8.7 (video por la API) queda para después del piloto. Claude no genera video; queda Gemini.
4. **La red social:** `Proposal` (`lib/ai/schemas.ts:78-92`) y `marketing_proposals` **no tienen campo de red ni de plataforma**. El guion trae `caption`, `hashtags`, prompts de imagen y de video, y duración (`lib/ai/script-schema.ts:42`).
5. **Los informes en PDF:** no existen. No hay librería de PDF en el runtime (`pdf-lib` es solo de desarrollo); el RIDE se arma en la Edge Function del SRI. `weekly_briefs` guarda 3 líneas y la evidencia.
6. Los topes de gasto: 1 USD por semana y 6 por mes (Configuración → IA). La clave del dueño falta (B7.7).
7. El formato de los números en tres tablas de Marketing (B7.7).

### 2.15 Envíos y mapa

**Rutas:**
- `/admin/configuracion/envios`: `DeliverySettingsForm`, `DriversPanel`, `FeeTiersForm`, `StorePinMap`.
- Órdenes: `DispatchPanel`. `/pedido`: `StepDelivery` y `DeliveryMapPicker`.
- Marketing → Sectores: `ZoneMap`, `ZoneTable`.

**Datos:** `dispatch_order`, `delivery_costs`, `mark_driver_paid`, `save_delivery_driver`, `set_driver_active`, `delivery_zone_for`, `delivery_fee_quote`. Tareas `delivery-coords-daily`, `delivery-drivers-daily`, `zone-stats-daily`.

**Interruptores:** `module_mapa` y `module_envios`.

**Docs:** `docs/15`, `docs/03:465-553`, `docs/33` (la política v1.1, que hace falta para encenderlo).

**Pruebas:**
- e2e: `envios` (2), `mapa` (2), `tarifa-envio` (3), `marketing-sectores`.
- Unitarias: `envios`, `mapa-entregas`, `tarifa-envio`, `ubicacion-entrega`.
- SQL: `plazo-motorizados`, `domicilio-cercano`. `verify:schema` §8c, §8c-bis, §8e.

**Qué revisar:**
1. El pin del local y los tramos reales (pendiente del dueño).
2. Las coordenadas se borran a los 90 días.
3. El costo del motorizado va aparte y no resta de la utilidad (DR22).

### 2.16 Clientes frecuentes (fidelización)

**Dónde está:** `/registro` (opciones de consentimiento), `/mis-pedidos` (`LoyaltyConsents`), Configuración → Marketing (`LoyaltySettingsForm`), Marketing → Clientes (`LoyaltyLookup`, `LoyaltyRegisterForm`) y Nueva orden.

**Datos:** `find_loyalty_member`, `register_loyalty_member`, `set_my_consent`, `withdraw_member_consent`; tarea `loyalty-unlink-daily`. La cédula del programa se guarda como HMAC.

**Interruptor:** `module_clientes` (encendido en producción según `docs/10`).

**Docs:** `docs/31`, `docs/32`.

**Pruebas:**
- e2e: `clientes` (2), `marketing-clientes`. Unitarias: `clientes-frecuentes`, `marketing-personas`.
- SQL: `guardian-consentimientos`, `clientes-frecuentes-borrado` (F-181). `verify:schema` §8d.

### 2.17 Datos personales y conservación (LOPDP)

**Rutas:**
- `/admin/datos` (`DataRetentionPanel`, `loadDataOverview`, `runRetentionNow` → `anonymize_old_orders`, `deleteQueuedReceipts`).
- `/admin/configuracion/datos` (`RetentionSettingsForm`, `RetentionStatusCard`, `AllergensInAccountSwitch`). **Hay dos pantallas para el mismo tema:** decidir si se unen o se explican.

**Tareas:** `retention-monthly`, `receipt-cleanup-daily`, `audit-log-monthly`, `cron-history-weekly`.

**Docs:** `docs/30`, `docs/31`, `docs/47`, `docs/dueno/manual/datos.md`.

**Pruebas:**
- e2e: `retencion` (1), `cuenta`. Unitaria: `servicios-datos`.
- SQL: `borrar-mi-cuenta`, `reservas-en-mis-datos`, `motivos-en-conservacion`, `topes-sin-datos-en-claro`, `purga-cron`, `limpieza-final`. `verify:schema` §7b y §8 (exportar y suprimir, columna por columna).

**Qué revisar:**
1. 90 días para el contacto y 7 años para la factura.
2. «Confirm email» y el SMTP propio (DR21).
3. Las cédulas sin cifrar en `profiles` y `orders` (riesgo aceptado).

### 2.18 Términos y condiciones (punto 8, verificado en `messages/es.json`, `legal.terms.sections`)

Los términos tienen 10 secciones: servicio, precios y pago, domicilio, reservas, cancelaciones, factura, alcohol, cuenta, alérgenos y cambios. **Lo que no coincide con el sistema de hoy:**

| Sección | Lo que dice hoy | Lo que no menciona |
| --- | --- | --- |
| «Precios y pago» | efectivo o transferencia | el 10 % de servicio en el local (F-136), la tarjeta en el local, el plazo de 2 h de la captura y la anulación de lo no pagado |
| «Reservas» | «se confirman por WhatsApp» | el anticipo (50 % o 100 %), las cuentas y la retención cuando la persona no llega |
| «Cancelaciones» | — | la política de devolución (R1, provisional de 48 h) |

La versión vigente es `PRIVACY_VERSION = "2026-10-09"`, la misma para la política y los términos. Desde DR43, los datos del responsable salen de la base (`lib/legal.ts:6-16`). Lo que debe decidir el dueño (el responsable y el correo) espera, y hay borradores en `docs/32` y `docs/33`.

### 2.19 Configuración (14 pestañas)

| Pestaña | Componentes | Datos |
| --- | --- | --- |
| Negocio | `BusinessProfileForm`, `BusinessHoursFields` | `update_business_profile` |
| Operación | `OperationSettingsForm` | `set_app_setting`, `validate_app_setting` |
| Envíos | ver §2.15 | — |
| Pagos | `PaymentSettingsForm`, `PaymentOptionsForm` | `update_payment_settings`, `update_payment_options` |
| Facturación | ver §2.5 | — |
| Marketing | `LoyaltySettingsForm` | — |
| Datos | ver §2.17 | — |
| Avisos | `OrderSoundsForm`, `PushSettingsCard` | `get_push_status`; Edge `push-order` |
| Módulos | `ModuleSwitches` | `set_module_switch` (con reautenticación) |
| Seguridad | `MfaEnrollCard`, `MfaExtraFactors` | — |
| Idiomas | `LanguagesPanel`, `LanguageRow`, `ServerTranslationCard` | `translation_engine`, `translation_queue_status`, `translation_retry_failed` |
| Integraciones | `EmailCard`, `SourceKeyCard` | Edge `integrations`, `remove_integration_secret` |
| IA | `AiKeyCard`, `AiSettingsForm`, `AiSpendCard` | — |
| Automatizaciones | `AutomationsPanel`, `ExternalAutomations` | — |

**Pruebas:**
- e2e: `configuracion` (4), `configuracion-ia` (3), `automatizaciones` (3), `avisos`, `avisos-push` (2), `integraciones`, `tarifa-envio` (3), `pagos` (4), `mfa`, `idiomas` (4).
- SQL: `automatizaciones`, `reautenticacion-ajustes`, `avisos`, `avisos-push`, `correo-sin-red-interna`.

**Qué revisar:** que cada valor tenga un rango que la base valide, que su texto de ayuda sea claro y que esté en el grupo correcto.

### 2.20 Plataforma (parámetros legales y vigilante)

**Ruta y componentes:** `/admin/plataforma`, solo el desarrollador (`is_platform_admin`). Componentes `platform/*`: `PlatformConsole`, `LegalParamsTable`, `LegalParamDraftForm`, `LegalWatchInbox`, `LegalWatchItem`, `LegalSourcesHealth`.

**Datos:** `platform_params_overview`, `platform_watch_overview`, `platform_param_draft`, `platform_param_decide`, `platform_detection_decide`. Edge `legal-watch`; `scripts/vigilante.mjs` y `.github/workflows/vigilante.yml`.

**Pruebas:**
- **Sin e2e**: no está en la lista de `rutas-panel.spec.ts:11-120`.
- Unitarias: `vigilante*` (4), `reautenticacion`. SQL: `vigilante` y `rrhh` §1. `verify:schema` §8q y §8x.

### 2.21 Transversal: acceso, MFA, sesión, i18n, SEO, seguridad, infraestructura

- **Panel:** `app/admin/(panel)/layout.tsx` (sesión, rol, `FirstPasswordScreen`, `AccountBlocked`, MFA aal2 con `MfaChallenge`, `ExtraFactorsBanner`, `PanelAccessWatcher`).
- **Proxy:** `proxy.ts` (CSP con nonce, sesión, `Content-Language`). Cabeceras en `next.config.ts`.
- **API:** `app/api/health` y `app/api/csp-report`.
- **Pruebas de esta parte:**
  - e2e: `login-unico` (4), `mfa`, `cerrar-sesion` (3), `csp` (4), `smoke` (23), `accesibilidad` (WCAG 2.2 AA), `teclado`, `celular-tableta`, `rendimiento`, `rutas-panel` (humo de todas las rutas del panel menos `/admin/plataforma`), `pestanas`, `acceso-antes-de-cargar`;
  - unitarias: `csp`, `csp-nonce`, `login-unico`, `reautenticacion`, `funciones-publicas`, `tipos-de-la-base`, `frontera-cliente`, `sin-supabase-en-pantalla`, `limite-lineas` (sin excepciones: `scripts/excepciones-max-lines.json` está vacía), `theme-contrast`, `i18n`, `mensajes-*`, `seo`, `health`;
  - `verificar-privilegios.mjs`; SQL `disparadores-sin-api` (F-226), `policies-del-negocio`, `pedidos-del-negocio`, `registro-con-perfil`.
- **La API para `anon`** son 19 funciones: `create_order`, `track_orders_v2`, `discard_receipt`, `reserve_receipt_upload`, `receipt_slot_ok`, `get_payment_settings`, `get_order_sounds`, `get_guided_config`, `create_reservation`, `get_payment_options`, `is_admin`, `is_translations`, `current_tenant_id`, `get_public_business_profile`, `get_push_config`, `save_push_subscription`, `delivery_zone_for`, `attach_order_receipt`, `get_module_switches`.
- **CI y local:** `.github/workflows/{ci,respaldo,vigilante}.yml` y `ci/jenkins/`. Los pasos de `ci:local` (`scripts/ci-local-pure.mjs:82-114`) son: funciones, tipos, usuarios, límites, privilegios, conservación, sql, candado, vigilante, esquema, carga, build y e2e.

---

## 3. Cobertura de pruebas delgada o nula

| Qué | Lo que hay | Lo que falta |
| --- | --- | --- |
| `/admin/plataforma` | SQL y unitarias | ninguna e2e; ni siquiera está en `rutas-panel.spec` |
| Mi ficha (marcar entrada y salida, mis roles, mi 107) | humo de rutas y SQL `ficha-propia` | ninguna e2e de los flujos |
| Contabilidad (UI) | 1 e2e | generar, clasificar, asignar roles, cerrar el mes y el año: solo SQL |
| Caja (UI) | 1 e2e | aprobaciones, permisos temporales, alertas y anulaciones |
| Activos | 1 e2e, 1 unitaria | `assets-pure` y `assets-reports-pure` sin unitarias |
| Finanzas → Resumen y Diario | humo de rutas | `stockProjection` sin unitaria; el bloque del stock sin e2e |
| Inventario → Movimientos | humo, unitaria, SQL | ninguna e2e |
| Gerencia → Bitácora | unitaria y SQL | ninguna e2e propia de filtros y detalle |
| RRHH: lógica de presentación | — | `payroll-pure`, `rrhh-pure`, `annual-pure` sin unitarias (el cálculo está en SQL y tiene muchas pruebas) |
| Órdenes: presentación | e2e y SQL | `refund-pure` y `audit-actions-pure` sin unitarias |
| Edge Functions | `_shared` | `asset-documents` y `authority-requests` sin unitaria propia; `employee-documents` y `compliance-reminders` solo con piezas compartidas |
| Web: «Agotado» | — | no existe (F-244 en la web), así que no hay prueba |

## 4. Deriva de documentación (verificada)

1. `docs/23` (6 menciones) y `docs/28` (8) citan `OrderFlow` y `CheckoutSheet`, que ya no existen (`git ls-files` no los encuentra).
   - `docs/28` (último commit: 15-oct) todavía marca como ⬜ «planificado» lo que ya está hecho: envíos (H17), MFA y cuentas, permisos, caja, factura, autoridades, parámetros y nómina.
2. `docs/10`, «Bloqueantes» punto 4, dice que `lib/legal.ts` tiene `null` el responsable. Desde DR43 ya no (`lib/legal.ts:6-16`).
3. `docs/05:52-55` dice que `startOfWeek()` tiene código muerto (`dayEC`). Ya no lo tiene (`lib/utils.ts:155-164`).
4. `docs/04:137-157` describe la proyección del stock, pero no dice que los insumos compartidos se cuentan varias veces ni lo de los platos archivados (§2.8, punto 1).

## 5. Semillas para «código que ya no se usa» y para la superficie de la API

- **Funciones SQL vigentes que no llama ningún cuerpo vigente, policy, disparador, cron, TypeScript ni Edge Function** (`scratchpad\inv\sql-sin-llamadores-vigentes.txt`):
  - `compliance_obligation_detail`: EXECUTE para `authenticated` y sin uso en la app; es superficie de API muerta.
  - `request_ip_headers`: `authenticated`, diagnóstico.
  - `delete_purchase`: interna, «para mantenimiento».
  - `track_orders`: guardada a propósito.
  - `classify_work_hours`: solo la usan las suites SQL; la nómina usa `classify_interval`.
  - Las demás de esa lista son disparadores o policies que se crean con `execute format`: falsos positivos.
- **Ramas y estado del repo para el paso 1:**
  - HEAD está 9 commits por delante de `origin/main` (`f78f0cd`, que es su ancestro); el `main` local (`4f1f2ca`) está atrasado;
  - hay **5 ramas locales sin fusionar por ascendencia**, todas del 15-oct: `fase/automatizaciones` (3 commits), `fase/ci-barata` (1), `fase/ci-barata-2` (2), `fase/pagos-y-reservas` (1) y `fase/pagos-y-reservas-2` (6). Por sus mensajes son versiones de antes del squash de 1.7, 1.9 y 2.5, que ya están en producción (la migración `20261015050000` y Automatizaciones existen). Hay que confirmarlo con su diff antes de descartarlas;
  - no hay stash ni otros worktrees.

## 6. Archivos de apoyo (scratchpad, para quien siga)

- `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\inv\rutas.txt`: cada página o layout con sus componentes directos, los archivos que llaman, las RPC, las Edge Functions y las tablas.
- `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\inv\rpc-por-archivo.txt`: cada archivo TypeScript con las funciones SQL que nombra.
- `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\inv\unit-deps.txt`, `...\inv\unit-inverse.txt` y `...\inv\e2e-rutas.txt`: las pruebas contra el código y las rutas que visitan.
- `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\sql-lista.txt`: las 849 funciones vigentes con su migración y su línea.
- `C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\inv\sql-sin-llamadores-vigentes.txt`: las candidatas a SQL sin uso (revisar a mano).
- Los scripts que las generan, todos de solo lectura, están en la misma carpeta `inv\`: `closure.mjs`, `map-rpc.mjs`, `tests-map.mjs`, `sql-sin-llamadores-2.mjs`.


## Preguntas abiertas

- ¿Qué interruptores module_* están encendidos hoy en la base local del dueño? El manual (docs/dueno/manual/README.md) dice que Caja, Contabilidad, Activos y RRHH estaban apagados cuando se tomaron las capturas; sin acceso a la base no lo pude confirmar, y hace falta saberlo antes de revisar esos módulos.
- Bloque «Con el stock actual podrías generar…»: ¿va en Finanzas, en Inventario (como pestaña) o en los dos? ¿Con qué definición? Hoy los insumos compartidos se cuentan varias veces, entran los platos ocultos y archivados, no salen los que solo tienen receta por variante, la «cobertura» no incluye la nómina y al personal le muestra el hogar en $0.
- Mapa de calor de Finanzas: ¿qué cifra (ingresos por día × hora, por día del mes, ticket promedio, gastos) y quién lo ve? El de Marketing es solo del dueño (mkt_sales_heatmap valida is_admin) y cuenta unidades y pedidos, no dinero.
- «Ingresos de hoy» en Órdenes: ¿debe excluir el 10 % de servicio y los anticipos de las reservas, como Finanzas, y cortar el día a las 06:00 como la lista en vez de a las 00:00?
- ¿Qué formato de nómina descargable necesita el contador? (CSV o Excel del rol general con una columna por concepto, como la hoja «ROL GRAL.»; el asiento; cada comprobante en PDF). Hoy el rol general tiene 6 columnas y no se descarga.
- ¿Las compras deben guardar proveedor, RUC, número de factura e IVA (crédito tributario, retenciones, ATS)? Lo responde el contador (F-215, preguntas 46–50 de docs/25 §8).
- Marketing: ¿qué redes maneja el negocio? ¿Se permite que la IA busque en la web a la competencia y al nicho (costo y la línea legal de docs/16 §5)? ¿Los informes se guardan como PDF generado o basta imprimir desde el navegador?
- Términos y condiciones: ¿quién es el responsable y qué correo atiende los reclamos? ¿Qué política de devolución y de anticipos rige (la de 48 h es provisional)? ¿Se mencionan ya el 10 % de servicio, el plazo de 2 h de la captura, la tarjeta en línea (apagada) y los avisos push (apagados)?
- Paso 1: las 5 ramas locales del 15-oct sin fusionar (fase/automatizaciones, fase/ci-barata, fase/ci-barata-2, fase/pagos-y-reservas, fase/pagos-y-reservas-2) parecen versiones de antes del squash de PR ya publicados. ¿Se pueden descartar después de comparar su diff con HEAD?
- F-247 está a medio hacer en el árbol de trabajo (migración 20261028021000 y sus archivos). ¿Entra en la rama única antes de empezar la revisión grande, o la revisión parte de HEAD (e07e78a)?

## Erratas (29-oct)

Comprobado en E8a contra el SQL vigente y la base local del dueño:

- **«`set_module_switch`, que pide reautenticación»:** la pide solo al apagar
  Facturación con un emisor en producción (`set_module_switch(text, boolean,
  text)`, `20261027360000`). Los demás interruptores no la piden.
- **«Las 21 tareas pg_cron»:** son 20 (`cron.job` y `automation_catalog`).
