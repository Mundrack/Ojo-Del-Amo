# 46 · Arquitectura C4 y diseño de datos

> **Estado (27-oct-2026, tarde):** fuente de las figuras de la sección 7.1 de la
> tesis (paso E2 de `docs/dueno/planes/plan-tesis-2026-10-27.md`). Todo se
> comprobó contra la base local (182 migraciones, la última `20261027630000`)
> y el código de la rama `fase/b9-cierre`. Las cifras cambian casi a diario: se
> vuelven a medir el día de la entrega con los comandos de la §6.

## 1. Cómo leer este documento

- Hay una sección por nivel de C4: contexto (§2), contenedores (§3),
  componentes (§4) y código (§5: datos, estados y secuencias).
- Las figuras no viven en el repositorio. Están en
  `../herramientas-claude/tesis/diagramas/` (al lado del repo, en
  `WORK SPACE/OjoDelAmo`). Aquí está la fuente de cada una y el comando que la
  rehace (§6). Las PNG finales están en `salida-tesis-final/`, y
  `salida-tesis-final/figuras-arquitectura.json` lista sus títulos.
- El contenedor crítico es la base de datos, no el frontend: la seguridad, el
  dinero, el stock y los estados se deciden en Postgres (D1 de `docs/09`;
  `docs/01`, «El punto más importante»).
- El patrón se nombra como lo que es: **una aplicación web con la lógica en la
  base de datos** (RLS, funciones `SECURITY DEFINER` y Edge Functions para lo
  externo). Las Edge Functions son funciones sueltas que hablan con un servicio
  externo; no se describen como microservicios.
- Toda figura cabe a 16 cm de ancho y 21,5 cm de alto en una hoja A4 con la
  letra del cuerpo en 8 pt o más (regla de `render.mjs` y del plan de la
  tesis). Si no cabía, se partió en dos en vez de achicarla.

## 2. Nivel 1 · Contexto

El sistema de gestión de El Ojo del Amo con sus cuatro tipos de personas
(cliente, dueño, personal y motorizado) y los sistemas externos: Supabase
(donde corre), Vercel (donde se aloja), el SRI, PayPhone, el proveedor de
correo, OpenFreeMap y el servicio de IA. Tiene el mismo contenido que la
figura del anteproyecto del 22-oct; el 27-oct se redibujó para que se lea
impresa.

- Fuente: `bonito/t2-c4-contexto.json` · PNG: `salida-tesis-final/t2-c4-contexto.png`.
- La versión del anteproyecto (`bonito/c4-contexto.json`) quedaba en 6,2 pt
  a 16 cm (5,5 pt la más chica). La nueva, con menos columnas, queda en
  8,5 pt (7,6 pt la más chica). Un script comparó las dos: los mismos nodos,
  etiquetas, tecnologías y flechas.

## 3. Nivel 2 · Contenedores

Dos contenedores Next.js 16 (web pública y panel), Auth, Storage, la base de
datos Postgres y las Edge Functions (Deno). El navegador habla directo con
Supabase: no hay un servidor propio que toque datos (`docs/01`). La figura es
la del anteproyecto; lo único que cambió por dentro es lo que muestra el nivel
3 (20 Edge Functions, no 18).

- Fuente: `bonito/t2-c4-contenedores-a.json` · PNG: `salida-tesis-final/t2-c4-contenedores-a.png`.
- Se redibujó el 27-oct como el nivel 1 (8,5 pt; 7,6 pt la más chica), con el
  mismo contenido que `bonito/c4-contenedores-a.json`. La de la alternativa B
  (Odoo), que va en la comparación de soluciones, es
  `bonito/t2-c4-contenedores-b.json`.

## 4. Nivel 3 · Componentes de la base de datos

Va en dos figuras para que se lea:

- **3a · Dentro de Postgres** (`bonito/t7-c4-l3a-postgres.json` →
  `salida-tesis-final/t7-c4-l3a-postgres.png`): quién llama (web, panel, Edge
  Functions), la puerta de la API y las familias de funciones y disparadores.
- **3b · Edge Functions y servicios externos** (`bonito/t7-c4-l3b-edge.json` →
  `salida-tesis-final/t7-c4-l3b-edge.png`): quién despierta a cada grupo de
  funciones y con qué servicio habla.

### 4.1 La puerta de la API

- **PostgREST** recibe cada pedido del navegador con la clave pública (`anon`)
  o el JWT de la sesión (`authenticated`). Corre en su propio contenedor de
  Supabase; las reglas viven dentro de Postgres.
- **RLS:** las 152 tablas de `public` tienen RLS, con 166 policies.
- **GRANT (lista blanca):** `scripts/funciones-publicas.json` dice quién
  ejecuta cada función por la API, y coincide con el catálogo de la base local
  (comprobado el 27-oct, sin una diferencia). De las 759 funciones que no son
  de disparador: 19 las llama `anon` (y `authenticated`), 341 solo
  `authenticated` y 399 son internas (las llaman otras funciones, los
  disparadores, `pg_cron` o una Edge Function con `service_role`).
- **Seguridad de las funciones:** 725 de las 844 son `SECURITY DEFINER` y
  todas fijan `search_path` (0 sin él).

### 4.2 Las familias de funciones y disparadores

Conteo del 27-oct con `bonito/familias-l3.mjs` (§6). Una función cae en la
primera familia cuyo patrón coincide con su nombre; un disparador se cuenta en
la familia de la tabla en la que vive.

| Familia (en la figura) | Funciones | `SECURITY DEFINER` | De disparador | Las llama `anon` | Solo con sesión | Internas | Disparadores |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pedidos y cobros (con reservas, envíos y avisos) | 129 | 113 | 13 | 13 | 50 | 53 | 25 |
| Carta e inventario (recetas, compras y stock) | 28 | 24 | 9 | 0 | 11 | 8 | 20 |
| Facturación SRI | 58 | 50 | 8 | 0 | 21 | 29 | 7 |
| Caja y turnos | 25 | 25 | 4 | 0 | 15 | 6 | 4 |
| Contabilidad | 64 | 63 | 5 | 0 | 23 | 36 | 7 |
| RRHH y nómina | 136 | 127 | 7 | 0 | 66 | 63 | 32 |
| Marketing e IA (con la traducción) | 109 | 61 | 7 | 0 | 36 | 66 | 4 |
| Derechos LOPDP (conservación, derechos y autoridades) | 42 | 39 | 4 | 1 | 20 | 17 | 3 |
| Auditoría (bitácora, `order_events`, `deleted_rows`) | 18 | 16 | 11 | 0 | 1 | 6 | 2 |
| Finanzas y gerencia (activos, obligaciones, vigilante) | 145 | 139 | 5 | 0 | 65 | 75 | 17 |
| Plataforma (negocio, sucursales, permisos, módulos, tareas, utilidades) | 90 | 68 | 12 | 5 | 33 | 40 | 28 |
| **Total** | **844** | **725** | **85** | **19** | **341** | **399** | **149** |

Las reglas exactas, copiadas de `familias-l3.mjs` (se aplican en orden y la
primera que coincide manda; la de tablas sirve para contar los disparadores):

```js
const REGLAS_FUNCION = [
  ['auditoria', /^(audit_|log_audit$|log_order_event$|log_order_delete$|purge_old_audit_log$)/],
  ['lopdp', /^(anonymize_old_orders|run_scheduled_retention|get_retention_status|delete_my_account|export_my_data|hr_anonymize|authority_|customer_consents_guard|customers_|customer_record|withdraw_member_consent|set_my_consent|forget_my_allergens|get_my_allergens|save_my_allergens|clear_old_delivery_coords|clear_delivery_on_anonymize|unlink_old_loyalty|purge_inactive_drivers|employee_anonymized_guard|employee_on_legal_hold|receipts_enqueue_orphans|receipts_mark_removed|receipts_pending|discard_receipt|my_known_cedulas|orders_clear_line_allergens)/],
  ['caja', /^cash_|^review_cash_|^(open_cash_session|close_cash_session|submit_cash_count|register_cash_movement|decide_cash_movement|my_cash_context|save_cash_register|delete_cash_register|grant_temporary_permission|revoke_temporary_permission|temporary_grants_overview|order_events_cash_alert|orders_cash_session)$/],
  ['sri', /^(sri_|invoice|invoices_|prepare_invoice|prepare_uninvoiced|record_invoice_result|issue_credit_note|credit_note|reissue_invoice|delete_test_invoice|dismiss_credit_note_request|dismiss_uninvoiced_sale|uninvoiced_sales_resolve|enable_sri_production|signing_certificate|store_signing_certificate|remove_signing_certificate|save_sri_|save_tax_rate_period|delete_tax_rate_period|electronic_invoices_keep|purge_invoice|order_tax_lines|order_invoice_badge|order_has_invoice|orders_auto_invoice|orders_credit_note_request|service_charge_pct|xml_safe_text|add_billing_to_order|billing_required_response|is_valid_billing_id)/],
  ['contabilidad', /^(acct_|accounting_|journal_|ledger_|entity_keeps_books)/],
  ['rrhh', /(employee|payroll|payslip|termination|profit_sharing|vacation|_leave|work_shift|time_entry|clock_|classify_work_hours|rrhh|tax_year|tax_certificate|rehire|raise_salaries|^ir_|unpaid_leave|days_360|confidentiality|job_position|document_type|rest_days|own_employee|is_own_id_number|slip_legal_entity|^mdt_|^rdep_|leave_payers|g13_lock|labor_scope|labor_region|entity_accumulates|entity_has_staff|^age_on$|^calculate_|^advance_(payroll|termination|profit)|minutes_to_hours|classify_interval|^cancel_termination|^my_payslips|^my_vacation|^my_clock)/],
  ['marketing', /^(ai_|mkt_|collector_|competitor_|post_engagement|loyalty|find_loyalty_member|register_loyalty_member|translation_|app_settings_translation_engine|menu_.*translation|mark_menu_item_translation_pending|refresh_zone_daily_stats)/],
  ['gerencia', /^(finance_|daily_points|save_budget|household_|expense_|end_expense|void_expense|set_expense_category|asset|compliance_|save_compliance|legal_(?!entity)|platform_|confirm_legal_notice|holiday|is_holiday|is_business_day|add_business_days|holidays_loaded|entity_holiday_scope|purge_legal_watch_snapshots)/],
  ['inventario', /(inventory|recipe|purchase|stock|^menu_item|^save_menu_item_|^delete_menu_item_|^menu_variant_key$|^guard_menu_item_tax$)/],
  ['pedidos', /^(create_order|create_reservation|add_order_items|order_|orders_|cancel_(order|expired_unpaid|unpaid_batch|reservation)|void_order|confirm_payment|revert_payment|request_(refund|revert|item_removal|reservation_refund)|decide_(refund|reservation_refund)|refund_requests_|reopen_order|close_not_picked_up|close_no_show_reservation|dispatch_order|mark_delivery_delivered|mark_driver_paid|track_orders|attach_order_receipt|reserve_receipt_upload|receipt_|is_receipt_url|reservation|reschedule_reservation|merge_reservation_accounts|move_reservation_item|rename_reservation_account|add_reservation_account|mark_reservation_seen|verify_reservation_payment|register_reservation_payment|online_|payment_settings_card_online_guard|get_payment_options|update_payment_options|get_payment_settings|update_payment_settings|get_charge_rule|add_courtesy_item|correct_order_item|delivery_|save_delivery_driver|set_driver_active|get_order_sounds|get_guided_config|rate_limit|client_ip|request_ip_headers|is_demo_order|demo_|advance_unused|push_|save_push_subscription|get_push_|allergens_in_account_enabled)/],
  ['plataforma', /.*/],
];

const REGLAS_TABLA = [
  ['auditoria', /^(audit_log|deleted_rows|order_events)$/],
  ['lopdp', /^(retention_runs|authority_requests|customer_consents|data_disclosures|receipt_cleanup_queue|receipt_upload_slots|profile_allergens)$/],
  ['caja', /^(cash_|temporary_grants$)/],
  ['sri', /^(electronic_invoice|sri_|credit_note_requests|uninvoiced_sales|tax_rate_periods)/],
  ['contabilidad', /^(journal_|ledger_|accounting_)/],
  ['rrhh', /^(employee|payroll_|profit_sharing_|time_entries|work_shifts|job_positions|confidentiality_agreements)/],
  ['marketing', /^(ai_runs|marketing_|proposal_|weekly_briefs|competitor|mkt_|source_runs|loyalty_members|translation_jobs)/],
  ['gerencia', /^(finance_|expenses$|asset_|fixed_assets|depreciation_|deferred_tax|compliance_|legal_(?!entities$|entity))/],
  ['inventario', /^(inventory_|recipes$|purchases$|purchase_recommendations$|menu_|component_allergens$)/],
  ['pedidos', /^(orders$|order_|reservation|refund_requests$|online_payments$|delivery_|push_|payment_settings$)/],
  ['plataforma', /.*/],
];
```

### 4.3 Tareas programadas y Edge Functions

- **pg_cron** tiene 21 tareas en las migraciones desde D64 (la 21.ª,
  `contact-retention-daily`, retira cada día el contacto vencido; migración
  `20261029240000`). En la base local la de pedidos vencidos está pausada
  (se pausa desde Configuración → Automatizaciones). Las horas de `cron.job` están en UTC: `accounting-daily`
  a las 09:15 UTC son las 04:15 de Quito.
- **pg_net** despierta a 8 Edge Functions: siete por `jobs_dispatch` (desde
  `pg_cron`) y `push-order` por el disparador `orders_push_notify`; además
  `sri_dispatch_now` llama a `sri-invoices` al cobrar. La petición sale después
  del commit y lleva el token de Vault (`jobs_post`).
- Las Edge Functions escriben en la base solo con RPC de `service_role`
  (`sri_claim_invoices`, `record_invoice_result`, `store_signing_certificate`…);
  la clave de servicio vive solo en ellas (regla S14).

| Grupo (figura 3b) | Edge Function | Quién la llama | Servicio externo |
| --- | --- | --- | --- |
| Facturación SRI | `sri-invoices` | `pg_net` al cobrar, `pg_cron` cada minuto y el panel | SRI (SOAP), correo (SMTP 465 o Resend); guarda XML y RIDE en Storage |
| Facturación SRI | `sri-certificate` | el dueño desde el panel | ninguno: valida el `.p12` y lo guarda en Vault |
| Pago con tarjeta | `payphone` | el navegador del cliente (sin sesión, con `client_ref`) y `pg_cron` cada 5 minutos | PayPhone (construido, apagado) |
| Avisos al teléfono | `push-order` | el disparador `orders_push_notify` y el dueño | servicios Web Push (construido, apagado) |
| IA y competencia | `ai-weekly` | `pg_cron` los lunes y el dueño | Anthropic; correo de aviso |
| IA y competencia | `ai-media` | el dueño | Google Gemini |
| IA y competencia | `translate` | `pg_cron` cada 5 minutos (solo con el motor `ai`) y el dueño | Anthropic |
| IA y competencia | `sources-collect` | `pg_cron` los lunes y el dueño | YouTube Data API y Meta (Instagram) |
| Archivos privados | `employee-documents`, `asset-documents`, `compliance-files`, `authority-requests` | el panel, con el JWT de quien pide (la base decide) | ninguno: URL firmadas de Storage |
| Archivos privados | `receipt-cleanup` | `pg_cron` cada día | ninguno: borra en Storage |
| Cuentas y claves | `staff-accounts` | el panel | ninguno: Auth de Supabase |
| Cuentas y claves | `integrations` | el dueño | prueba la clave con su proveedor y la guarda en Vault |
| Avisos legales | `compliance-reminders` | `pg_cron` cada día y el dueño | correo, sin datos personales (D37) |
| Avisos legales | `legal-watch` | el vigilante de GitHub Actions (token) y la consola | ninguno: guarda fuentes y evidencias |
| Simuladores | `sri-simulado`, `payphone-simulado`, `push-simulado` | solo la pila local y la CI | reemplazan al SRI, a PayPhone y a Web Push |

## 5. Nivel 4 · Código: datos, estados y secuencias

### 5.1 Modelo entidad-relación

Los ER se **generan desde la base local** con `mermaid/er-desde-bd.mjs`, que lee
`pg_catalog` en una transacción de solo lectura (§6.3). La configuración
(`mermaid/fuentes/t7-er.config.json`) elige las tablas y las pocas columnas que
llevan una regla de negocio; el script agrega la clave primaria y las FK, y saca
la cardinalidad de la FK real. Si una tabla o columna cambia de nombre, el
script falla en vez de dibujar algo viejo.

Cómo se leen:

- Línea continua: FK real. Línea punteada: vínculo sin FK, a propósito
  (`journal_source_postings.source_id` apunta a orígenes de varias tablas).
- `||` la FK es NOT NULL; `|o` admite NULL. `o|` del lado de la hija: la
  columna es única (también un índice único parcial «WHERE col IS NOT NULL»);
  si no, `o{`.
- Una FK hacia una tabla que no está en la figura se marca `FK` y dice a dónde
  apunta (`→ cash_sessions`).
- El dinero es `numeric` con su precisión (`numeric(10,2)` en pedidos,
  `numeric(12,2)` en caja, nómina y facturas, `numeric(14,2)` en el libro). Los
  estados son `enum` en el esquema original (9 tipos, como `order_status`) y
  `text` con `CHECK` en lo nuevo («CHECK, 8 valores»).
- Se omite `tenant_id` (lo llevan 114 de las 152 tablas; las 38 del esquema
  original, como `orders` y `menu_items`, llegan al negocio por `branches`).

Un ER de 150 tablas no se lee, así que van dos del núcleo y cinco por módulo.

**Núcleo 1: negocio, pedido y stock.** `tenants → legal_entities → branches →
orders → order_items`, y `inventory_items → recipes → menu_items →
order_items`. `orders.client_ref` es único (idempotencia, DR42) y
`stock_consumed` guarda lo descontado para devolverlo igual (D7).

Fuente: `mermaid/fuentes/t7-er-nucleo-venta.mmd` · PNG: `salida-tesis-final/t7-er-nucleo-venta.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 30
    rankSpacing: 40
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  inventory_items ||--o{ recipes : "inventory_item_id"
  recipes }o--|| menu_items : "menu_item_id"
  branches ||--o{ orders : "branch_id"
  menu_items |o--o{ order_items : "menu_item_id"
  orders ||--o{ order_items : "order_id"
  order_items |o--o{ order_items : "parent_item_id"
  tenants ||--o{ legal_entities : "tenant_id"
  legal_entities ||--o{ branches : "legal_entity_id"

  tenants {
    uuid id PK
  }
  legal_entities {
    uuid id PK
    uuid tenant_id FK
  }
  branches {
    uuid id PK
    uuid legal_entity_id FK
    text status "CHECK, 4 valores"
  }
  orders {
    uuid id PK
    uuid branch_id FK
    order_type order_type
    order_status status
    payment_status payment_status
    payment_method payment_method
    numeric(10,2) total "lo fija la base"
    jsonb stock_consumed "lo descontado"
    uuid client_ref UK "idempotencia"
  }
  order_items {
    uuid id PK
    uuid order_id FK
    uuid menu_item_id FK
    uuid parent_item_id FK
    integer quantity "1 a 99"
    numeric(10,2) unit_price "congelado"
    text line_kind "CHECK, 3 valores"
  }
  menu_items {
    uuid id PK
    numeric(10,2) price "> 0"
    jsonb variants
  }
  recipes {
    uuid id PK
    uuid menu_item_id FK
    uuid inventory_item_id FK
    numeric(12,3) quantity_needed "> 0"
  }
  inventory_items {
    uuid id PK
    numeric(12,3) quantity ">= 0"
    numeric(14,4) avg_cost
  }
```

**Núcleo 2: cobro, factura y libro diario.** La factura y el asiento cuelgan de
la entidad legal (el RUC), no de la sucursal. Una factura `01` por pedido
(índice único parcial `electronic_invoices_order_invoice_uidx`); las notas de
crédito `04` aparte. El pedido llega al libro por `journal_source_postings`
(sin FK).

Fuente: `mermaid/fuentes/t7-er-nucleo-cobro.mmd` · PNG: `salida-tesis-final/t7-er-nucleo-cobro.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 30
    rankSpacing: 40
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  orders ||--o{ online_payments : "order_id"
  legal_entities ||--o{ electronic_invoices : "legal_entity_id"
  orders |o--o{ electronic_invoices : "order_id · una 01 por pedido"
  legal_entities ||--o{ journal_entries : "legal_entity_id"
  journal_entries ||--o{ journal_source_postings : "entry_id"
  journal_source_postings }o..|| orders : "source_id, sin FK"

  legal_entities {
    uuid id PK
  }
  orders {
    uuid id PK
    payment_status payment_status
    payment_method payment_method
    numeric(10,2) total
  }
  online_payments {
    uuid id PK
    uuid order_id FK
    integer amount_cents
    text status
  }
  electronic_invoices {
    uuid id PK
    uuid order_id FK
    uuid legal_entity_id FK
    char(2) doc_type "01 o 04"
    bigint sequential "sin huecos"
    char(49) access_key UK
    text status "CHECK, 8 valores"
    numeric(12,2) total
  }
  journal_source_postings {
    uuid id PK
    uuid entry_id FK
    text source_type "CHECK, 15 valores"
    text source_id "sin FK"
    integer revision
  }
  journal_entries {
    uuid id PK
    uuid legal_entity_id FK
    integer number "al cerrar el mes"
    text status "draft, posted"
  }
```

**Reservas por cuentas con anticipo.** Cada cuenta es un pedido (`orders_one_per_account`,
único parcial: `o|`). El anticipo vive en `reservation_payments` y lo verificado
se reparte en `order_items.prepaid`.

Fuente: `mermaid/fuentes/t7-er-reservas.mmd` · PNG: `salida-tesis-final/t7-er-reservas.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 28
    rankSpacing: 34
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  reservation_accounts |o--o| orders : "reservation_account_id"
  orders ||--o{ order_items : "order_id"
  reservation_refund_requests }o--|| reservations : "reservation_id"
  reservations ||--o{ reservation_payments : "reservation_id"
  reservations ||--o{ reservation_accounts : "reservation_id"

  reservations {
    uuid id PK
    timestamptz reserved_at
    smallint people_count "1 a 50"
    text advance_plan "total, mitad, ninguno"
    text status "abierta, cerrada, cancelada"
    numeric(12,2) advance_retained
  }
  reservation_accounts {
    uuid id PK
    uuid reservation_id FK
    smallint position "1 a 20"
    text name
  }
  orders {
    uuid id PK
    uuid reservation_account_id FK
    payment_status payment_status
    numeric(10,2) total
  }
  order_items {
    uuid id PK
    uuid order_id FK
    numeric(10,2) subtotal
    boolean preordered "pedido al reservar"
    numeric(12,2) prepaid "<= subtotal"
  }
  reservation_payments {
    uuid id PK
    uuid reservation_id FK
    uuid cash_session_id FK "→ cash_sessions"
    numeric(12,2) amount
    payment_method method
    text status "CHECK, 4 valores"
  }
  reservation_refund_requests {
    uuid id PK
    uuid reservation_id FK
    uuid cash_session_id FK "→ cash_sessions"
    numeric(12,2) amount
    text method "efectivo, transferencia"
    text status "CHECK, 4 valores"
  }
```

**Caja y turnos.** Un turno por caja abierta (índices únicos parciales
`cash_sessions_one_open_per_register` y `..._per_person`). El cobro en efectivo
entra al turno por `orders.cash_session_id`; la devolución puede salir de otro
turno (`order_refunds.cash_session_id`).

Fuente: `mermaid/fuentes/t7-er-caja.mmd` · PNG: `salida-tesis-final/t7-er-caja.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 30
    rankSpacing: 40
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  cash_movements |o--o{ order_refunds : "cash_movement_id"
  orders ||--o{ order_refunds : "order_id"
  cash_sessions |o--o{ orders : "cash_session_id"
  cash_sessions ||--o{ cash_movements : "session_id"
  cash_counts }o--|| cash_sessions : "session_id"
  cash_registers ||--o{ cash_sessions : "cash_register_id"

  cash_registers {
    uuid id PK
    uuid branch_id FK "→ branches"
    text kind "pos, web"
  }
  cash_counts {
    uuid id PK
    uuid session_id FK
    integer attempt "1 o 2"
    numeric(12,2) counted
  }
  cash_sessions {
    uuid id PK
    uuid cash_register_id FK
    text status "open, closed"
    numeric(12,2) expected_cash
    numeric(12,2) counted_cash
    numeric(12,2) difference
  }
  cash_movements {
    uuid id PK
    uuid session_id FK
    text kind "CHECK, 4 valores"
    numeric(12,2) amount
    uuid approved_by "otra persona"
  }
  orders {
    uuid id PK
    uuid cash_session_id FK
    payment_method payment_method
    numeric(10,2) total
  }
  order_refunds {
    uuid id PK
    uuid order_id FK
    uuid cash_session_id FK "→ cash_sessions"
    uuid cash_movement_id FK
    text kind "full, partial"
    numeric(12,2) amount
  }
```

**Contabilidad.** Partida doble (`journal_lines`: debe o haber, nunca los dos,
por `CHECK`), numeración sin huecos por ejercicio (`journal_counters`), meses
que cierran (`accounting_periods`) y una corrección como otro asiento
(`reversal_of`, único).

Fuente: `mermaid/fuentes/t7-er-contabilidad.mmd` · PNG: `salida-tesis-final/t7-er-contabilidad.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 30
    rankSpacing: 40
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  accounting_periods }o--|| legal_entities : "legal_entity_id"
  legal_entities ||--o{ journal_entries : "legal_entity_id"
  ledger_accounts ||--o{ journal_lines : "account_id"
  journal_entries ||--o{ journal_lines : "entry_id"
  journal_counters }o--|| legal_entities : "legal_entity_id"
  journal_entries ||--o{ journal_source_postings : "entry_id"

  accounting_periods {
    uuid legal_entity_id PK, FK
    date period PK
    text status "open, closed"
  }
  journal_counters {
    uuid legal_entity_id PK, FK
    smallint fiscal_year PK
    integer last_number "sin huecos"
  }
  legal_entities {
    uuid id PK
  }
  journal_entries {
    uuid id PK
    uuid legal_entity_id FK
    uuid reversal_of FK "asiento que corrige"
    integer number "al cerrar el mes"
    text origin "auto, manual"
    text status "draft, posted"
    uuid approved_by "cuatro ojos"
  }
  ledger_accounts {
    uuid id PK
    uuid parent_id FK "cuenta madre"
    text code
    text type "CHECK, 5 valores"
    boolean is_postable "solo las hojas"
  }
  journal_lines {
    uuid id PK
    uuid entry_id FK
    uuid account_id FK
    numeric(14,2) debit "debe o haber"
    numeric(14,2) credit ">= 0"
  }
  journal_source_postings {
    uuid id PK
    uuid entry_id FK
    text source_type "CHECK, 15 valores"
    text source_id "sin FK"
    integer revision
  }
```

**RRHH y nómina.** La ficha (`employees`) con su contrato (`employee_payroll`,
1 a 1) y sus cargas; cada nómina mensual (`payroll_runs`, con los parámetros
congelados) tiene un rol por persona (`payroll_slips`) y cada rubro con su
fórmula (`payroll_lines`).

Fuente: `mermaid/fuentes/t7-er-rrhh.mmd` · PNG: `salida-tesis-final/t7-er-rrhh.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 30
    rankSpacing: 40
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  employee_payroll |o--|| employees : "employee_id"
  employee_dependents }o--|| employees : "employee_id"
  employees ||--o{ payroll_slips : "employee_id"
  payroll_runs ||--o{ payroll_slips : "run_id"
  payroll_slips ||--o{ payroll_lines : "slip_id"
  employees ||--o{ payroll_adjustments : "employee_id"
  payroll_runs ||--o{ payroll_adjustments : "run_id"

  employee_dependents {
    uuid id PK
    uuid employee_id FK
    text relationship
    boolean disability
  }
  employee_payroll {
    uuid employee_id PK, FK
    numeric(12,2) base_salary "> 0"
    text contract_type "CHECK, 5 valores"
    numeric(5,2) hours_per_week "hasta 40"
  }
  employees {
    uuid id PK
    uuid branch_id FK "→ branches"
    date hired_on
    text status "active, terminated"
  }
  payroll_runs {
    uuid id PK
    date period
    text status "CHECK, 4 valores"
    jsonb params "congelados"
  }
  payroll_adjustments {
    uuid id PK
    uuid run_id FK
    uuid employee_id FK
    text kind "CHECK, 6 valores"
    numeric(12,2) amount
  }
  payroll_slips {
    uuid id PK
    uuid run_id FK
    uuid employee_id FK
    numeric(12,2) gross
    numeric(12,2) net
    numeric(12,2) employer_cost
  }
  payroll_lines {
    uuid id PK
    uuid slip_id FK
    text concept
    text side "CHECK, 3 valores"
    numeric(12,2) amount
    text formula "cómo se calculó"
  }
```

**Facturación electrónica (SRI).** La firma, 1 a 1 con la entidad legal, guarda
solo el id del secreto de Vault. El secuencial sale de
`sri_emission_points.next_sequential` en la misma transacción (único por punto
y secuencial); la cola usa `next_attempt_at` y la reserva `claimed_until`. Una
venta cobrada que no se pudo facturar queda en `uninvoiced_sales` (1 a 1).

Fuente: `mermaid/fuentes/t7-er-sri.mmd` · PNG: `salida-tesis-final/t7-er-sri.png`

```mermaid
---
config:
  elk:
    nodePlacementStrategy: SIMPLE
  er:
    entityPadding: 4
    nodeSpacing: 30
    rankSpacing: 40
    minEntityWidth: 80
---
erDiagram
  %% Generado por er-desde-bd.mjs desde la base local (última migración 20261027630000) el 2026-10-27.
  %% No se edita a mano: se cambia la configuración y se vuelve a generar.
  direction TB
  sri_establishments ||--o{ sri_emission_points : "establishment_id"
  legal_entities |o--o{ sri_establishments : "legal_entity_id"
  legal_entities ||--o| sri_signing_certificates : "legal_entity_id"
  electronic_invoices ||--o{ electronic_invoice_attempts : "invoice_id"
  electronic_invoices ||--o{ electronic_invoice_lines : "invoice_id"
  sri_emission_points ||--o{ electronic_invoices : "emission_point_id"
  orders |o--o{ electronic_invoices : "order_id · una 01 por pedido"
  orders ||--o| uninvoiced_sales : "order_id"

  legal_entities {
    uuid id PK
  }
  sri_signing_certificates {
    uuid legal_entity_id PK, FK
    uuid p12_secret_id "en Vault"
    date expires_on
  }
  sri_establishments {
    uuid id PK
    uuid branch_id FK "→ branches"
    uuid legal_entity_id FK
    char(3) code "3 dígitos"
  }
  sri_emission_points {
    uuid id PK
    uuid establishment_id FK
    uuid cash_register_id FK "→ cash_registers"
    smallint environment "pruebas o producción"
    bigint next_sequential "sin huecos"
  }
  orders {
    uuid id PK
    payment_status payment_status
  }
  electronic_invoices {
    uuid id PK
    uuid order_id FK
    uuid legal_entity_id FK "→ legal_entities"
    uuid emission_point_id FK
    uuid modifies_invoice_id FK "la que corrige (04)"
    char(2) doc_type "01 o 04"
    bigint sequential
    char(49) access_key UK
    text status "CHECK, 8 valores"
    timestamptz next_attempt_at "cola"
    timestamptz claimed_until "reserva de 2 min"
  }
  electronic_invoice_lines {
    uuid invoice_id PK, FK
    integer line_no PK
    numeric(14,6) quantity
    numeric(14,6) unit_price
    numeric(12,2) tax_value
  }
  electronic_invoice_attempts {
    uuid id PK
    uuid invoice_id FK
    text service
    text outcome
    text origin
  }
  uninvoiced_sales {
    uuid order_id PK, FK
    text error
    text resolution
  }
```

### 5.2 Estados del pedido

Un pedido tiene **dos estados que van por separado**: el de cocina
(`orders.status`) y el del cobro (`orders.payment_status`). Las figuras muestran
lo que se puede hacer y, en rojo, las salidas que la base rechaza. «\*» quiere
decir que la misma transición sale también de otros estados (tabla de abajo).
Se comprobó contra el SQL vigente de `order_status_guard`
(`20261027110000_orden_global_del_stock.sql`), `orders_action_guard`
(`20261027620000_anticipo_revision_2.sql`), `orders_refund_hold`,
`orders_staff_guard`, `order_receipt_missing` y las RPC que cambian estados.
Desde D52 (30-oct) `orders_action_guard` es la v11
(`20261030110000_orden_de_la_cocina_en_la_base.sql`): por PATCH la cocina
avanza solo al paso siguiente de su tipo (`order_kitchen_next`). La figura de
abajo ya lo dice; el PNG de la tesis se rehace desde ella.

Fuente: `mermaid/fuentes/t7-estados-pedido.mmd` · PNG: `salida-tesis-final/t7-estados-pedido.png`

```mermaid
---
config:
  state:
    nodeSpacing: 30
    rankSpacing: 40
---
stateDiagram-v2
  %% Estado de cocina del pedido (orders.status), verificado contra el SQL
  %% vigente el 2026-10-27: order_status_guard (20261027110000_orden_global_del_stock),
  %% orders_action_guard (20261027620000_anticipo_revision_2), orders_refund_hold
  %% (20261016049000), order_receipt_missing (20261024010000), cancel_order,
  %% void_order, decide_refund, reopen_order, close_not_picked_up, dispatch_order,
  %% cancel_expired_unpaid y create_order. «*»: también desde otros estados
  %% (la tabla completa y los rechazos están en docs/46 §5).
  direction TB
  state "La base lo rechaza" as rechazo
  [*] --> nueva : create_order
  nueva --> preparando : cocina
  preparando --> motorizado : dispatch_order*
  preparando --> retirada : cocina
  motorizado --> entregado : cocina
  retirada --> entregado : cocina o no retirado
  entregado --> preparando : reopen_order*
  nueva --> cancelada : cancel_order o vencido
  preparando --> cancelada : void_order*
  cancelada --> nueva : deshacer*
  nueva --> rechazo : sin comprobante, o un salto por PATCH (D52)
  preparando --> rechazo : otro estado que su paso, por PATCH (D52)
  entregado --> rechazo : cualquier estado por PATCH
  cancelada --> rechazo : a otro estado
  classDef rechazo fill:#fdecea,stroke:#b42318,stroke-width:2px,color:#7a1c12
  class rechazo rechazo
```

Fuente: `mermaid/fuentes/t7-estados-cobro.mmd` · PNG: `salida-tesis-final/t7-estados-cobro.png`

```mermaid
---
config:
  state:
    nodeSpacing: 30
    rankSpacing: 40
---
stateDiagram-v2
  %% Estado del cobro del pedido (orders.payment_status), verificado contra el SQL
  %% vigente el 2026-10-27: create_order (20261027450000_servicio_en_mesa),
  %% confirm_payment y order_mark_paid, online_payment_confirm (PayPhone),
  %% request_revert y decide_refund (20261027460000) y orders_action_guard
  %% (20261027620000). Devolver deja el pedido en «cancelada» en el mismo cambio.
  direction TB
  state "La base lo rechaza" as rechazo
  [*] --> pendiente : create_order
  [*] --> pagada : create_order del panel
  pendiente --> pagada : confirm_payment o PayPhone
  pagada --> pendiente : revertir en dos pasos
  pagada --> reembolsada : devolver en dos pasos
  pendiente --> rechazo : cobrar por PATCH
  pagada --> rechazo : revertir con factura
  reembolsada --> rechazo : reactivar o cobrar
  classDef rechazo fill:#fdecea,stroke:#b42318,stroke-width:2px,color:#7a1c12
  class rechazo rechazo
```

Quién hace cada transición:

| Transición | Quién |
| --- | --- |
| → `nueva` (o un estado de cocina, si lo registra el panel) | `create_order` |
| `nueva` → `preparando` → `retirada` → `entregado` | la cocina por PATCH (`orders.update_status`), solo al paso siguiente de su tipo (D52, `order_kitchen_next`) |
| `nueva` o `preparando` → `motorizado`\* | `dispatch_order` (domicilio), o la cocina por PATCH desde `preparando` |
| `retirada` o `preparando` → `entregado` | la cocina por PATCH (desde `preparando`, solo en mesa y reserva) o `close_not_picked_up` («No retirado», para llevar cobrado) |
| `entregado`, `retirada` o `motorizado` → `preparando`\* | `reopen_order` con motivo (desde D94, no un domicilio en `motorizado` o `entregado`); también `correct_order_item`, `add_courtesy_item` y `add_order_items` |
| `nueva` → `cancelada` | `cancel_order` (motivo y contraseña), `cancel_expired_unpaid` (vencido), la devolución en dos pasos o las RPC de las reservas (cancelar, juntar cuentas) |
| `preparando`, `motorizado`, `retirada` o `entregado` → `cancelada`\* | `void_order` (sin cobrar; todo lo descontado va a merma, se haya cocinado o no) o la devolución en dos pasos |
| `cancelada` → `nueva` o `preparando`\* | «Deshacer» por PATCH, en 30 minutos |
| `pendiente` → `pagada` | `confirm_payment` o `online_payment_confirm` (PayPhone), ambos por `order_mark_paid` |
| `pagada` → `pendiente` | `request_revert` y `decide_refund` (dos personas) |
| `pagada` → `reembolsada` (y `cancelada` a la vez) | `request_refund` y `decide_refund` |

Lo que la base rechaza:

| Intento | Quién lo rechaza | Código |
| --- | --- | --- |
| Pasar a la cocina una transferencia de la web sin cobrar y sin captura (o la cuenta de una reserva web sin anticipo) | `order_status_guard` con `order_receipt_missing` | P0001, `receipt_missing` |
| Salir de `cancelada` a `motorizado`, `retirada` o `entregado` | `order_status_guard` | P0001 |
| Reactivar si no alcanza el stock | `order_status_guard` | P0001 |
| Deshacer pasados 30 minutos, o un pedido anulado, devuelto, juntado con otra cuenta o de una reserva cerrada | `orders_action_guard` | 42501 |
| Por PATCH: cancelar, volver a `nueva` después de empezar, volver a `preparando` desde `entregado`, `retirada` o `motorizado`, tocar `not_picked_up_at` | `orders_action_guard` | 42501 |
| Por PATCH: cualquier otro cambio de estado que no sea el paso siguiente de su tipo (saltar un paso, un estado de otro tipo, salir de `entregado`) | `orders_action_guard` v11 con `order_kitchen_next` (D52) | P0001 |
| Por PATCH: cambiar `payment_status`, o la forma de pago de un pedido cobrado o facturado | `orders_action_guard` | 42501 |
| Cambiar de estado (salvo a `cancelada`) con una devolución pedida | `orders_refund_hold` | P0001 |
| Personal sin `orders.update_status` o `payments.confirm` en la sucursal del pedido | `orders_staff_guard` | 42501 |
| Revertir un cobro con factura | `request_revert` (`has_invoice`); si la factura llega después, `decide_refund` deja vencer la solicitud | — |

`orders_action_guard` y `orders_staff_guard` son `SECURITY INVOKER` y solo
miran a `authenticated` (el PATCH); las RPC, que corren como dueñas de la
función, pasan por sus propias reglas. Desde D52 (30-oct, migración
`20261030110000`) la base sí tiene la tabla de transiciones de la cocina,
la misma de la tarjeta (`order_kitchen_next`): por PATCH, salir de
`entregado` o saltar un paso da P0001 con su texto. Y desde D51 (29-oct, migración
`20261029110000`) un PATCH que toque cualquier columna que no sea `status`
da 42501 antes que los guardianes, porque `authenticated` solo tiene UPDATE
en esa columna.

Las dos dimensiones juntas:

| Cocina \ cobro | `pendiente` | `pagada` | `reembolsada` |
| --- | --- | --- | --- |
| `nueva` | inicio normal; se cancela o vence | registrado ya cobrado; cancelar es devolver en dos pasos | no existe |
| cocina empezada | se anula (merma) | se devuelve solo por falla del local o duplicado (R1) | no existe |
| `entregado` | se anula («Se fue sin pagar») | no se anula ni se devuelve | no existe |
| `cancelada` | se deshace en 30 minutos | solo con total 0 | estado final, no se reactiva |

### 5.3 Secuencias

**create_order desde el navegador.** El navegador manda el carrito sin precios,
totales ni estados, con una `client_ref` por intento. La función, en una sola
transacción: devuelve el mismo pedido si la `client_ref` ya existe; aplica los
límites de intentos; valida antes de escribir; toma los precios de
`menu_items`; bloquea los insumos `FOR UPDATE` en orden de id; y, si algo no
alcanza, responde `out_of_stock` sin escribir nada. Un rechazo es un JSON con
`ok: false` y HTTP 200 (D6). Una reserva no aparta el stock: se descuenta el
día en que la cocina la empieza (4.4). Fuentes: `lib/order-flow/use-order-submit.ts`,
`lib/services/orders.ts`, `lib/services/receipts.ts` y `create_order`
(`20261027450000_servicio_en_mesa.sql`).

Fuente: `mermaid/fuentes/t7-secuencia-create-order.mmd` · PNG: `salida-tesis-final/t7-secuencia-create-order.png`

```mermaid
---
config:
  themeCSS: ".sequenceNumber { font-size: 15px; font-weight: bold; }"
  sequence:
    actorFontSize: 16
    messageFontSize: 16
    noteFontSize: 16
    boxMargin: 5
    messageMargin: 20
    actorMargin: 30
    width: 118
    wrap: false
---
sequenceDiagram
  %% create_order desde el navegador, verificado el 2026-10-27 contra
  %% lib/order-flow/use-order-submit.ts, lib/services/orders.ts y receipts.ts
  %% y el SQL vigente de create_order (20261027450000_servicio_en_mesa),
  %% recipe_lines_for, inventory_apply y log_order_event.
  autonumber
  participant N as Navegador
  participant A as PostgREST
  participant F as create_order
  participant T as Tablas
  Note over N,A: si es transferencia: reserva<br/>la ruta y sube la captura
  N->>A: rpc create_order
  Note over N,A: sin precios, totales<br/>ni estados, con client_ref
  A->>F: con el rol del JWT
  Note over A,F: solo si la lista<br/>blanca lo permite
  Note over F: client_ref repetido:<br/>devuelve el mismo pedido<br/>límites de intentos<br/>valida forma, consentimiento,<br/>fecha, ubicación y pago
  F->>T: precios y recetas
  F->>T: insumos FOR UPDATE por id
  alt falta un insumo
    F-->>A: ok false, out_of_stock
  else alcanza todo
    F->>T: descuenta e inserta
    Note over F,T: orders, order_items,<br/>inventory_movements y<br/>el evento «creado»
    F-->>A: ok true, order_id, total
  end
  A-->>N: HTTP 200 con el JSON
  alt error de red u ok false
    N->>A: discard_receipt
    Note over N: muestra el message<br/>de la base tal cual
  else ok true
    Note over N: guarda el id y abre<br/>el seguimiento
  end
```

**Cobro, factura, SRI y correo.** Va en dos partes. En la primera todo pasa en
la transacción del cobro: `confirm_payment` marca el pedido pagado, el
disparador `orders_auto_invoice` (diferido, que `confirm_payment` vuelve
inmediato) llama a `prepare_invoice`, que bloquea el pedido y el punto de
emisión, toma el secuencial sin huecos y arma la clave de 49 dígitos; si no se
puede facturar, la venta queda «sin comprobante» y el cobro sigue. La llamada a
`sri-invoices` queda en la cola de `pg_net` y sale después del commit. Una
reserva se factura al entregarse (R4), no al cobrar su anticipo.

Fuente: `mermaid/fuentes/t7-secuencia-cobro-sri.mmd` · PNG: `salida-tesis-final/t7-secuencia-cobro-sri.png`

```mermaid
---
config:
  themeCSS: ".sequenceNumber { font-size: 15px; font-weight: bold; }"
  sequence:
    actorFontSize: 16
    messageFontSize: 16
    noteFontSize: 16
    boxMargin: 5
    messageMargin: 20
    actorMargin: 30
    width: 118
    wrap: false
---
sequenceDiagram
  %% Cobro y factura (parte 1 de 2: la transacción del cobro), verificado el
  %% 2026-10-27 contra el SQL vigente de confirm_payment (20261027080000),
  %% order_mark_paid (20261016020000), orders_auto_invoice (20261027360000),
  %% prepare_invoice (20261027450000), sri_dispatch_now y jobs_post (20261016010000).
  autonumber
  participant C as Caja
  participant P as confirm_payment
  participant D as Disparador
  participant N as pg_net
  C->>P: rpc confirm_payment
  Note over C,P: con el JWT de quien cobra
  Note over P: permiso, estado, forma de pago,<br/>tope de consumidor final y turno
  P->>D: order_mark_paid: pagada
  Note over D: orders_auto_invoice llama a<br/>prepare_invoice: bloquea el pedido<br/>y el punto de emisión, toma el<br/>secuencial y arma la clave de 49
  alt no se puede facturar
    Note over D: venta cobrada sin comprobante<br/>(uninvoiced_sales), el cobro sigue
  else factura pendiente
    D->>N: sri_dispatch_now: en cola
  end
  P-->>C: ok, número de la factura
  Note over P,N: al confirmar la transacción, pg_net llama a sri-invoices<br/>con el token de Vault, si el cobro se deshace no sale nada
```

En la segunda, `sri-invoices` reserva la factura (`FOR UPDATE SKIP LOCKED`, dos
minutos), lee la firma de Vault por RPC, firma el XML (XAdES-BES), lo manda a
recepción y consulta la autorización **una vez por corrida**. Si el SRI no
responde o la factura sigue «en proceso», vuelve a la cola con espera de 1, 2,
4 y 8 minutos, como máximo 15 (`sri_retry_delay`). Ya autorizada, arma el RIDE,
guarda XML y RIDE en el bucket privado `invoices` y los manda al comprador si
dejó su correo. Fuentes: `supabase/functions/sri-invoices/` (`index.ts`,
`soap.ts`, `email.ts`), `_shared/smtp.ts`, `sri_claim_invoices`,
`record_invoice_result` y `sri_retry_delay`.

Fuente: `mermaid/fuentes/t7-secuencia-sri-correo.mmd` · PNG: `salida-tesis-final/t7-secuencia-sri-correo.png`

```mermaid
---
config:
  themeCSS: ".sequenceNumber { font-size: 15px; font-weight: bold; }"
  sequence:
    actorFontSize: 16
    messageFontSize: 16
    noteFontSize: 16
    boxMargin: 5
    messageMargin: 20
    actorMargin: 30
    width: 118
    wrap: false
---
sequenceDiagram
  %% Factura al SRI y al comprador (parte 2 de 2: fuera de la transacción),
  %% verificado el 2026-10-27 contra supabase/functions/sri-invoices (index.ts,
  %% soap.ts, email.ts, queue.ts), _shared/smtp.ts y el SQL vigente de
  %% jobs_dispatch, sri_claim_invoices (20261027370000), signing_certificate_for,
  %% record_invoice_result (20261027410000) y sri_retry_delay (20261016010000).
  autonumber
  participant P as Postgres
  participant E as sri-invoices
  participant S as SRI
  participant M as Correo
  P->>E: pg_net o pg_cron
  Note over P,E: el reloj de respaldo<br/>pasa cada minuto
  E->>P: sri_claim_invoices
  Note over P,E: reserva de 2 minutos,<br/>FOR UPDATE SKIP LOCKED
  E->>P: signing_certificate_for
  Note over E: firma de Vault, XML 1.1.0<br/>firmado XAdES-BES y guardado
  E->>S: validarComprobante
  alt DEVUELTA
    S-->>E: DEVUELTA y mensajes
    E->>P: record_invoice_result
  else RECIBIDA
    E->>S: autorizacionComprobante
    S-->>E: AUTORIZADO
    E->>P: record_invoice_result
    Note over E: RIDE en PDF, XML y<br/>RIDE en Storage privado
    E->>M: XML y RIDE al comprador
    Note over E,M: SMTP 465 o Resend
  end
  Note over P,S: DEVUELTA o NO AUTORIZADO: se corrige y se reenvía<br/>sin respuesta o EN PROCESO: vuelve a la cola<br/>con espera de 1, 2, 4 y 8 hasta 15 min
```

## 6. Cómo se rehacen las figuras

Hace falta el Supabase local levantado (`npx supabase start` en el repo;
contenedor `supabase_db_Ojo-Del-Amo`) y el Chromium de Playwright del repo. Las
consultas a la base son **solo de lectura** (`begin read only`). No usan
`.env.local`, que apunta a producción. Se corre una figura a la vez.

### 6.1 Conteos del nivel 3

```bash
cd "../herramientas-claude/tesis/diagramas"
node bonito/familias-l3.mjs bonito/familias-l3.json
```

Lee `npm run sql:vigente -- --lista` (844 funciones según las migraciones),
`scripts/funciones-publicas.json` y el catálogo local (`pg_proc`, `pg_trigger`)
y escribe la tabla de la §4.2. Las cifras de la §4.1:

```sql
select count(*) filter (where c.relrowsecurity), count(*)
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'p');          -- 152 de 152
select count(*) from pg_policies where schemaname = 'public';      -- 166
select count(*), count(*) filter (where p.prosecdef)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public';                                      -- 844 y 725
select count(*) from cron.job;                                     -- 20
```

### 6.2 C4 niveles 1 a 3

```bash
node bonito/bonito.mjs bonito/t2-c4-contexto.json salida-tesis-final/t2-c4-contexto.png
node bonito/bonito.mjs bonito/t2-c4-contenedores-a.json salida-tesis-final/t2-c4-contenedores-a.png
node bonito/bonito.mjs bonito/t7-c4-l3a-postgres.json salida-tesis-final/t7-c4-l3a-postgres.png
node bonito/bonito.mjs bonito/t7-c4-l3b-edge.json salida-tesis-final/t7-c4-l3b-edge.png
```

`bonito.mjs` sumó el 27-oct opciones que no cambian las figuras viejas (se
comprobó que L1 y L2 salen idénticas, byte a byte): `letra` (escala la letra),
el tipo `componente`, íconos nuevos, saltos de línea y la etiqueta del grupo
abajo. Los dos primeros comandos rehacen las PNG de L1 y L2 idénticas, byte a
byte (comprobado el 27-oct).

### 6.3 Los ER desde la base local

```bash
node mermaid/er-desde-bd.mjs mermaid/fuentes/t7-er.config.json mermaid/fuentes
```

Escribe `mermaid/fuentes/t7-er-*.mmd` y `er-desde-bd.resumen.json` (cada FK
con NOT NULL, único y ON DELETE). Las consultas, tal cual:

```sql
-- columnas
select c.relname, a.attname, a.attnum, format_type(a.atttypid, a.atttypmod), a.attnotnull
  from pg_attribute a join pg_class c on c.oid = a.attrelid join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'p') and a.attnum > 0 and not a.attisdropped;
-- claves primarias
select c.relname, a.attname
  from pg_index i join pg_class c on c.oid = i.indrelid join pg_namespace n on n.oid = c.relnamespace
  join pg_attribute a on a.attrelid = c.oid and a.attnum = any (i.indkey)
 where i.indisprimary and n.nspname = 'public';
-- claves foráneas: columnas, NOT NULL, ON DELETE y si son únicas (también el índice parcial «IS NOT NULL»)
select con.conname, hija.relname, madre.relname, mn.nspname,
       (select string_agg(a.attname, ',' order by k.o) from unnest(con.conkey) with ordinality k(num, o)
          join pg_attribute a on a.attrelid = con.conrelid and a.attnum = k.num),
       (select bool_and(a.attnotnull) from unnest(con.conkey) k(num)
          join pg_attribute a on a.attrelid = con.conrelid and a.attnum = k.num),
       con.confdeltype,
       exists (select 1 from pg_index i where i.indrelid = con.conrelid and i.indisunique
                 and (select array_agg(x order by x) from unnest(i.indkey::int2[]) x)
                     = (select array_agg(y order by y) from unnest(con.conkey) y)
                 and (i.indpred is null or pg_get_expr(i.indpred, i.indrelid) ~* '^\(?\w+ IS NOT NULL\)?$'))
  from pg_constraint con
  join pg_class hija on hija.oid = con.conrelid join pg_namespace hn on hn.oid = hija.relnamespace
  join pg_class madre on madre.oid = con.confrelid join pg_namespace mn on mn.oid = madre.relnamespace
 where con.contype = 'f' and hn.nspname = 'public';
-- columnas únicas (para «UK»)
select c.relname, a.attname, coalesce(pg_get_expr(i.indpred, i.indrelid), '')
  from pg_index i join pg_class c on c.oid = i.indrelid join pg_namespace n on n.oid = c.relnamespace
  join pg_attribute a on a.attrelid = c.oid and a.attnum = i.indkey[0]
 where i.indisunique and not i.indisprimary and i.indnatts = 1 and n.nspname = 'public';
-- listas cerradas de los CHECK (para «CHECK, N valores»)
select c.relname, pg_get_constraintdef(con.oid)
  from pg_constraint con join pg_class c on c.oid = con.conrelid join pg_namespace n on n.oid = c.relnamespace
 where con.contype = 'c' and n.nspname = 'public';
```

### 6.4 Las figuras Mermaid (ER, estados y secuencias)

```bash
node mermaid/render.mjs mermaid/fuentes salida-tesis-final --solo t7-
```

Renderiza de a una con el Chromium sin ventana y escribe `medidas.json` (copia
en `medidas-arquitectura.json`, porque otras figuras de la tesis comparten la
carpeta): el ancho, el alto y la letra impresa a 16 cm. Los estados y las
secuencias se escribieron a mano en `mermaid/fuentes/t7-estados-*.mmd` y
`t7-secuencia-*.mmd`, con el SQL y el código que verifican en su comentario.

En las figuras de `bonito.mjs` la letra impresa se calcula así: puntos por px =
el menor entre 453,5 / ancho y 623,6 / alto (16 × 22 cm); con `letra: 1.1` y
760 px de ancho, la descripción (15,4 px) sale en 9,2 pt y la línea de
tecnología (13,75 px) en 8,2 pt.

## 7. Qué cambió desde el anteproyecto del 22-oct

- **Edge Functions:** 20, no 18 (17 de producción y 3 simuladores para la pila
  local y la CI). Nuevas desde entonces: `translate` y `ai-media`.
- **Migraciones:** 182 archivos (el anteproyecto decía 110). En producción
  sigue la de `20261016170000`; lo demás está en local, sin publicar.
- **Tablas y policies:** 152 de 152 con RLS y 166 policies (eran 146 y 150).
- **Funciones:** 844, 725 `SECURITY DEFINER` y 85 de disparador (eran 727 y
  647). Lista blanca: 759 entradas (19 para `anon`, 341 solo con sesión, 399
  internas); el Anexo A del plan de la tesis anotaba 719.
- **Postgres 17** en la base local y en `supabase/config.toml`.
- **Traducción en el servidor:** cola `translation_jobs` y la Edge Function
  `translate`; el motor de fábrica sigue siendo el gratuito del navegador y la
  IA espera la clave del dueño.
- **Pipeline:** `npm run ci:local` en la laptop (GitHub Actions sin minutos
  desde el 13-oct).
- **Figuras nuevas:** C4 nivel 3 en dos partes, siete ER generados desde la
  base (el del anteproyecto se dibujó a mano), los estados del pedido y tres
  secuencias.

## 8. Lo que la documentación dice distinto del SQL (27-oct)

Encontrado al dibujar; manda el SQL. **Corregido el mismo 27-oct** (F-225 y F-226 de `docs/41`): cada documento dice ahora lo que hace el SQL, B3 de `docs/00` pasó a 🟡, y la migración `20261027640000` revoca el EXECUTE de las doce funciones de disparador. La lista queda como registro de lo que se encontró.

- `docs/03`, al inicio: dice que la versión vigente de `create_order` es la de
  `20261016020000`; es la de `20261027450000_servicio_en_mesa.sql`.
- `docs/03`, «Stock al cancelar…»: dice que entre los estados activos el admin
  «puede moverse libremente». Por PATCH, `orders_action_guard` rechaza volver a
  `nueva` después de empezar y volver a `preparando` desde `entregado`,
  `retirada` o `motorizado`. Y el «un anulado o devuelto no se reactiva» lo
  aplica `orders_action_guard`, no `order_status_guard`.
- `docs/03`, «Factura automática…»: dice que una reserva se factura al
  verificar la transferencia; `orders_auto_invoice` la factura al pasar a
  `entregado` (R4), como dice la misma `docs/03` en 4.4.
- `docs/22` §3.2: el firmador no consulta en un bucle de hasta 24 horas;
  consulta una vez por corrida y la factura vuelve a la cola con espera
  creciente (tope 15 minutos). También guarda el XML firmado antes de mandarlo.
- `docs/22` §3.1: dice que el correo va por API HTTP porque SMTP no sirve; hoy
  sale por SMTP en el puerto 465 (el correo del dueño) o por Resend.
- `docs/22` §3.7: falta el estado `reemplazada`; el `CHECK` de
  `electronic_invoices` tiene 8.
- `docs/01`, «Stack»: dice Postgres 15; es 17. Y dice que la única ruta de API
  es la de la CSP; también está `app/api/health`.
- `docs/02`, «Tipos enumerados»: `profile_role` tiene también `personal`. Y
  «los conjuntos cerrados son enum»: solo hay 9 enums; los estados nuevos son
  `text` con `CHECK`. Lo mismo contradice B3 de `docs/00` (marcada ✅) y P4 de
  `docs/29` §1.
- `docs/29` §1, P2: dice que ninguna tabla tiene `tenant_id`; lo tienen 114 de
  152.
- Observación: 12 funciones de disparador conservan EXECUTE para `anon` (por
  ejemplo `set_updated_at` y `guard_profile`). No se pueden llamar por la API
  (PostgREST no ejecuta funciones que devuelven `trigger`), pero la regla de
  `CLAUDE.md` pide revocarlo.
