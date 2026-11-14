# 29 · Modelo de datos objetivo

> **Estado (2026-10-09):** documento de diseño. La parte «hoy» sale de las 13
> migraciones de `supabase/migrations/` y del código; la parte «objetivo» sale
> solo de las fases de `docs/21` (H07–H39, G01–G15), `docs/22` §4 y `docs/25`.
> No agrega alcance: cuando una fase no fija un nombre, aquí se dice. Lo que
> no está confirmado va marcado **DUDOSO**. Sin datos personales ni secretos.

**Cómo leer las citas.** Las migraciones se abrevian como en `docs/26`:
`tipos` = `20261007100000_extensiones_y_tipos.sql` · `tablas` = `20261007100100_tablas.sql` ·
`funciones` = `20261007100200_funciones.sql` · `rls` = `20261007100300_seguridad_rls.sql` ·
`storage` = `20261007100400_triggers_storage_realtime.sql` · `fase1` = `20261008190000_…` ·
`fase2` = `20261008220000_…` · `fase2b` = `20261009120000_…` · `fase4` = `20261009160000_…` ·
`privilegios` = `20261009170000_…` · `ruc` = `20261009200000_…` · `compras` = `20261009210000_…` ·
`imagenes` = `20261009220000_…`. Un `archivo:línea` apunta a la línea donde
empieza lo citado.

---

## 1. Principios

Son las reglas que ya rigen en el esquema actual (con su prueba en código) o
que `docs/21` fija para todo lo nuevo.

| # | Principio | Hoy (dónde se ve) | Objetivo (quién lo fija) |
| --- | --- | --- | --- |
| P1 | **Toda tabla nace con RLS y policies explícitas por verbo.** | `rls:17-27` activa RLS en 11 tablas y `rls:152` en `receipt_cleanup_queue`; `fase1:23,67,140` en las tres de la Fase 1. `rate_limits` tiene RLS y **cero** policies: solo la tocan funciones `SECURITY DEFINER` (`fase1:60-69`) | Regla 2 de `docs/21` |
| P2 | **`tenant_id` en toda tabla nueva** (regla 13 de `docs/21`): `tenant_id default current_tenant_id()` y policies con `tenant_id = current_tenant_id()`. Al 27-oct, 114 de las 152 tablas lo tienen; las 38 restantes son globales de la plataforma o heredan el negocio de su tabla madre (F-128) | Desde H07 (DR12 = sí). H37a rellena las 15 tablas viejas; H37b cambia `current_tenant_id()` para leer el JWT |
| P3 | **Dinero en `numeric`, nunca en `float`.** | Precios `numeric(10,2)` (`tablas:93,215-216,272-273`); compras `unit_price numeric(12,4)` y `total numeric(12,2)` generada (`tablas:186-187`); cantidades `numeric(12,3)` en inventario y recetas (`tablas:144-145,167,184`) | Igual en nómina y activos (G12, G15): rubros con base y fórmula por fila |
| P4 | **Conjuntos cerrados como `enum`**, no `text + CHECK`. | 9 enums en `tipos:19-58`: `profile_role`, `order_type`, `order_status`, `payment_status`, `payment_method`, `billing_type`, `expense_scope`, `expense_frequency`, `allergen` | Era el objetivo (regla B3 de `docs/00`), pero los estados nuevos (`branches.status`, `electronic_invoices`, `payroll_runs` y los demás) nacieron como `text` con `CHECK`; B3 quedó en 🟡 (27-oct, F-225) |
| P5 | **Columnas congeladas:** lo que se vendió no cambia si cambia la carta. | `order_items.name`, `unit_price`, `subtotal` se copian en `create_order` (`fase4:588-601`); `purchases.total` es generada (`tablas:187`); `orders.stock_consumed` guarda el snapshot de stock (`tablas:233`) | `electronic_invoices` congela comprador y totales (H25); las nóminas cerradas guardan la versión de cada parámetro (G07, G12) |
| P6 | **Auditoría solo de inserción.** | `order_events`: la escriben los triggers `log_order_event` y `log_order_delete` (`funciones:247-282`) y, directo, `anonymize_old_orders` (`fase4:823-825`); única policy es `select` para el admin (`rls:145-147`); sin FK a `orders` para sobrevivir al borrado (`tablas:290-295`) | `audit_log` (G01) y `asset_events` (G15a): sin UPDATE ni DELETE para nadie, escritas por `log_audit` (regla 20) |
| P7 | **Retención por columna (D10 de `docs/00`):** cada columna con dato personal tiene finalidad, plazo y función que la limpia. | Tabla en `docs/02:231-245`; funciones `anonymize_old_orders` (`fase4:770-847`) y `delete_my_account` (`fase4:701-756`). Huecos señalados por `docs/26` P10: `billing_email`, `order_events.note`, pedidos abandonados | La tabla de la §2.3 de este documento es la base; `verify:schema` la recorre desde el bloque 2c |
| P8 | **Nombres en inglés** en tablas, columnas y funciones; comentarios y mensajes al usuario en español. | Cabecera de `tipos:8-9`; mensajes de `create_order` en español (`fase4:271-272`) | Regla «Idioma» de `docs/00` §3 |
| P9 | **La seguridad vive en Postgres:** precio, stock, estados, permisos y consentimientos se deciden en SQL. | `create_order` recalcula todo (`fase4:434-487`); el público no tiene policy de INSERT en `orders` (`rls:104-107`) | Regla 1 de `docs/21`; `has_permission()` en policies desde G03 |

### 1.1 Convenciones de nombres (las que ya usa el esquema)

| Objeto | Convención | Ejemplos reales |
| --- | --- | --- |
| Tablas | plural, `snake_case`, inglés | `orders`, `order_items`, `menu_item_allergens` (`tablas`) |
| Columnas | `snake_case`; fechas `*_at`; booleanos `is_*` o verbo en pasado; FK `<entidad>_id` | `created_at`, `is_active`, `stock_applied`, `inventory_item_id` |
| Enums | singular, nombre del dominio | `order_status`, `payment_method` (`tipos`) |
| Funciones RPC | `verbo_sustantivo` | `create_order`, `register_purchase`, `delete_purchase`, `anonymize_old_orders` |
| Helpers | `is_*` (predicados), `try_*` (conversión segura), `*_path`/`*_host` (rutas) | `is_admin`, `is_valid_cedula`, `try_uuid`, `receipt_path` |
| Funciones de trigger | acción sobre la tabla, sin prefijo | `guard_profile`, `order_status_guard`, `log_order_event`, `set_updated_at` |
| Triggers | `trg_<tabla>_<acción>`; las excepciones son `on_auth_user_created` (histórica) y `trg_payment_settings_updated` (sin `_at`, `fase1:148`) | `trg_order_status_guard`, `trg_profiles_updated_at` (`storage:6-52`) |
| Policies | `<tabla>_<verbo>_<quién>` o `<tabla>_admin_all` | `orders_select_own_or_admin`, `inventory_admin_all` (`rls`) |
| Índices | `<tabla>_<columnas>_idx`; únicos `<tabla>_<columnas>_key` | `orders_status_created_idx`, `inventory_items_name_key` |
| Constraints | `<tabla>_<columna>_<regla>` con `len`, `fmt`, `pos`, `range`, `required` | `orders_billing_id_fmt`, `orders_reservation_required` (`tablas:242,251`) |
| Códigos de error de RPC | `snake_case`, estables, con `message` en español | `out_of_stock`, `rate_limited`, `missing_consent` (`lib/types.ts`) |
| Migraciones | `YYYYMMDDHHMMSS_que_cambia.sql`, nombre en español, idempotente, no destructiva | `20261009210000_compras_del_hogar.sql` |
| Buckets | `kebab-case`, rutas con forma fija validada por policy | `payment-receipts` (`storage:61`), `menu-images` (`imagenes:17`) |

---

## 2. Modelo actual

### 2.1 ERD de hoy

> **Regenerada el 27-oct-2026 desde la base local** (182 migraciones, la
> última `20261027630000`). **La fuente es `docs/46` §5.1:** los ER se
> generan con `er-desde-bd.mjs` leyendo `pg_catalog` en solo lectura, y aquí
> se copian los dos del núcleo. Los cinco por módulo (reservas por cuentas,
> caja, contabilidad, RRHH y SRI) están solo en `docs/46`. Si el esquema
> cambia, se rehacen allá (`docs/46` §6) y se vuelven a copiar aquí. La §2.2
> y las que siguen todavía describen el esquema del 09-oct.

Muestra la clave primaria, las claves foráneas entre las tablas de la figura y
las pocas columnas que llevan una regla (dinero, estados). Las relaciones
punteadas no tienen clave foránea (a propósito: `journal_source_postings`
apunta a orígenes de varias tablas). `||` marca una FK NOT NULL y `|o` una
que admite NULL; del lado de la hija, `o|` dice que la columna es única. Se
omite `tenant_id`, que llevan 114 de las 152 tablas.

**Núcleo 1: negocio, pedido y stock.**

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

**Núcleo 2: cobro, factura y libro diario.**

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

### 2.2 Tabla por tabla

Formato de cada ficha: propósito · columnas clave · datos personales
(finalidad · plazo · función que limpia) · RLS por verbo · triggers.

**`profiles`** (`tablas:49-69`)
- Perfil de negocio de cada cuenta; el rol vive aquí, no en el token.
- Clave: `id` = `auth.users.id` (cascade), `role profile_role`, `email` único por `lower(email)` (`tablas:66-67`), `cedula` con formato y validada por algoritmo en `guard_profile` (`fase4:192-194,209-213`), `consent_version`/`consent_at` (`fase4:32-41`).
- Personales: `email`, `full_name` (identificar al cliente · mientras exista la cuenta · `delete_my_account` borra `auth.users` y cascada), `phone` (contacto opcional · idem), `cedula` (factura, opcional · idem), `consent_*` (prueba del consentimiento · idem). Ver DR40 (§9) sobre la cédula en claro.
- RLS (`rls:30-49`): SELECT propio o admin; INSERT propio o admin; UPDATE propio o admin; DELETE admin. anon: nada.
- Triggers: `trg_guard_profile` BEFORE INSERT OR UPDATE (`storage:33-36`) impide cambiar `id`, `role`, `email`, valida cédula y fija `consent_at`; `trg_profiles_updated_at` (`storage:6-9`). La fila la crea `on_auth_user_created` en `auth.users` (`storage:27-30`, función `fase4:622-666`).

**`menu_categories`** (`tablas:75-83`, `fase2b:64-75`)
- Catálogo de categorías de la carta; `menu_items.category` la referencia.
- Clave: `key` PK con formato `^[a-z_]{3,40}$`, `label`, `sort_order`, `translations jsonb` con CHECK `is_translations`.
- Personales: ninguno. RLS (`rls:52-59`): SELECT anon y authenticated; ALL admin. Sin triggers.

**`menu_items`** (`tablas:88-128`, `fase2b:49-59`)
- La carta. Precio fijo **o** variantes, nunca ninguno (`menu_items_price_or_variants`, `tablas:115-118`); `(category, name)` único (`tablas:119`).
- Clave: `price`, `variants jsonb` (sin validación de forma: §9), `combo_extra_price`, `is_active`, `is_alcohol`, `target_batch`, `image_url` (bucket `menu-images`), `translations`.
- Personales: ninguno. RLS (`rls:63-70`): SELECT anon y authenticated solo `is_active`; ALL admin.
- Triggers: `trg_menu_items_updated_at` (`storage:11-14`).

**`menu_item_allergens`** (`tablas:131-135`)
- Alérgenos por plato, N:M con enum `allergen`; PK `(menu_item_id, allergen)`, cascade al borrar el plato.
- Personales: ninguno. RLS (`rls:73-80`): SELECT público; ALL admin. Sin triggers.

**`inventory_items`** (`tablas:140-158`, `imagenes:47-62`)
- Materia prima; `quantity` nunca negativa (`inventory_quantity_non_negative`).
- Clave: `name` único (`tablas:157`), `quantity`/`min_quantity numeric(12,3)`, `category` texto libre, `image_url`.
- Personales: ninguno. RLS (`rls:83-86`): ALL admin. El stock baja por `create_order` (`fase4:536-540`), por la reactivación de un pedido cancelado (`order_status_guard`, `funciones:213-217`) y por `delete_purchase` (`compras:153-155`); sube por `register_purchase` (`compras:92-94`), por la cancelación (`funciones:184-188`) o el borrado (`restore_stock_on_delete`, `funciones:234-239`) de un pedido, y por la edición manual del admin (UPDATE directo que permite la policy; `docs/26` validacion-entradas-5).
- Triggers: `trg_inventory_updated_at` (`storage:16-19`).

**`recipes`** (`tablas:163-175`)
- Qué consume **una** unidad de cada plato (D3: sin filas, sin control de stock).
- Clave: `(menu_item_id, inventory_item_id)` único (`tablas:170`); `quantity_needed > 0`; cascade en ambas FK.
- Personales: ninguno. RLS (`rls:88-91`): ALL admin. La app la escribe solo por `set_recipe` (`funciones:728-778`); la policy de admin permitiría también la escritura directa. Sin triggers.

**`purchases`** (`tablas:180-202`, `compras:20-32`)
- Compras de materia prima; `total` generada; `scope` (`restaurante`/`hogar`) y `stock_applied` desde H05.
- Clave: `inventory_item_id` (set null), `unit_price numeric(12,4)`, `purchased_at`, `scope`, `stock_applied` (NULL en compras anteriores a H05).
- Personales: las compras del **hogar** son datos del dueño (`docs/05` «Seguridad de la contabilidad»); finalidad meta personal · sin plazo · sin función. Hoy las protege la policy de admin; con G03 (rol contabilidad) hay que separarlas (§9).
- RLS (`rls:93-96`): ALL admin. Escritura solo por `register_purchase` y `delete_purchase` (`compras:37-179`). Sin triggers.

**`orders`** (`tablas:206-262`, `fase4:43-71`)
- El pedido. `status` (cocina) y `payment_status` (pago) son independientes; `stock_consumed` + `stock_restored_at` son la verdad del stock reservado.
- Clave: enums de tipo, estado, pago y facturación; `billing_id` con formato (`tablas:242`); `payment_receipt_url` validada por `is_receipt_url` (`tablas:245`); `reservation_at` obligatoria en reservas (`tablas:251`); `allergy_notes` exige `health_consent_at` (`fase4:59-61`); `anonymized_at`.
- Personales (finalidad · plazo · limpia):
  - `customer_name`: cumplir el pedido · 90 días si consumidor final, 7 años si factura · `anonymize_old_orders` (`fase4:814,829`), `delete_my_account` (`fase4:734`).
  - `customer_phone`, `address`, `delivery_reference`, `notes`: contacto y entrega · 90 días tras `entregado`/`cancelada` · `anonymize_old_orders` (`fase4:811`).
  - `allergy_notes` + `health_consent_at` (dato de salud): seguridad en cocina · 90 días · `fase4:812`.
  - `payment_receipt_url` (imagen con datos bancarios): verificar el pago · 90 días; el archivo pasa a `receipt_cleanup_queue` (`fase4:801-807`) y lo borra el admin por la API.
  - `billing_name`, `billing_id`, `billing_address`: factura · 7 años (obligación tributaria) · `fase4:828-835`.
  - `billing_email`: factura · 7 años si `billing_type = 'factura'`; **⚠ sin finalidad** cuando es consumidor final, porque `create_order` lo guarda igual (`fase4:578`; `docs/26` seguridad-bd-14): se retira a los 90 días por arrastre (`fase4:816`), no por diseño.
  - `customer_id`: ver los pedidos propios · mientras exista la cuenta · `delete_my_account` lo anula (`fase4:739`); `anonymize_old_orders` **no** lo toca.
  - `consent_version`/`consent_at`: prueba del consentimiento · sin plazo (se conserva como evidencia) · ninguna función.
  - **⚠ Pedidos abandonados:** un pedido que nadie cerró (`nueva`, `preparando`, `motorizado`, `retirada`) conserva todo lo anterior **sin plazo**, porque `anonymize_old_orders` filtra por `status in ('entregado','cancelada')` (`fase4:797`; `docs/26` seguridad-bd-5; decisión DR39).
- RLS (`rls:99-116`): SELECT propio (`customer_id = auth.uid()`) o admin; INSERT admin; UPDATE admin; DELETE admin. El público solo crea por `create_order`. Nota de `docs/26` seguridad-bd-11: el cliente lee `stock_consumed` y `stock_restored_at` por REST (RLS filtra filas, no columnas).
- Triggers: `trg_order_status_guard` BEFORE UPDATE OF status (`storage:39-42`); `trg_restore_stock_on_delete` BEFORE DELETE (`storage:44-47`); `trg_log_order_event` AFTER INSERT OR UPDATE OF status, payment_status (`storage:49-52`); `trg_log_order_delete` AFTER DELETE (`storage:95-98`). Publicada en Realtime (`storage:105-118`).

**`order_items`** (`tablas:265-285`)
- Líneas con nombre y precio congelados; cantidad 1–99. `order_id` cascade, `menu_item_id` set null.
- Personales: `notes` (instrucciones de cocina, puede traer datos) · 90 días · `anonymize_old_orders` (`fase4:820-821`) y `delete_my_account` (`fase4:743-744`).
- RLS (`rls:119-141`): SELECT si el pedido es propio o admin; INSERT, UPDATE, DELETE admin. Publicada en Realtime. Sin triggers.

**`order_events`** (`tablas:288-310`)
- Pista de auditoría de pedidos. Cinco eventos reales: `creado`, `estado`, `pago` (`funciones:262-282`), `eliminado` (`funciones:247-257`) y `anonimizado` (`fase4:823-825`). El comentario de la tabla (`tablas:310`) solo nombra dos (`docs/26` docs-vs-codigo-25).
- Clave: `order_id` **sin FK** a propósito; `actor` = `auth.uid()` del que actuó.
- Personales: **⚠ `note` sin plazo**: `log_order_delete` guarda `'total … · ' || customer_name` (`funciones:255`) y ninguna función LOPDP lo limpia ni lo exporta (`docs/26` seguridad-bd-4; se corrige en H11). `actor` (uuid del admin) sale en `export_my_data` (`fase4:690-695`; seguridad-bd-11).
- RLS (`rls:146-147`): SELECT admin; sin policies de escritura (escriben los triggers como dueño de la función). Sin triggers propios.

**`receipt_cleanup_queue`** (`tablas:313-327`)
- Rutas de comprobantes que hay que borrar del bucket (Supabase no permite borrar objetos desde SQL).
- Clave: `path` único (`tablas:321`), `reason` (`delete_my_account`, `orphan`, `retention`), `processed_at`.
- Personales: `path` no identifica a nadie (fecha + uuid), pero apunta a un comprobante con datos bancarios · hasta que el admin lo procese · panel Datos personales marca `processed_at`. Las filas procesadas nunca se borran (observación de este documento).
- RLS (`rls:152-157`): ALL admin. La llenan `delete_my_account`, `discard_receipt` (`fase2:36-38`) y `anonymize_old_orders`.

**`expenses`** (`tablas:332-355`)
- Gastos recurrentes y únicos; `bill_day` para día de pago fijo; `scope`, `frequency`, `start_date`/`end_date`.
- Personales: los de `scope = 'hogar'` son del dueño (`docs/05`) · sin plazo · sin función. Misma observación que en `purchases` (§9).
- RLS (`rls:160-163`): ALL admin. Trigger `trg_expenses_updated_at` (`storage:21-24`).

**`app_settings`** (`fase1:18-33`)
- Configuración operativa clave/valor. Hoy solo `rate_limits_disabled_until`. `key` PK con formato, `value jsonb`.
- Personales: ninguno. RLS (`fase1:24-29`): `revoke all … from anon`; ALL admin. Se escribe por `set_app_setting` (`fase1:35-55`). Sin triggers.

**`rate_limits`** (`fase1:60-69`)
- Contadores por ventana para los límites de intentos; PK `(scope, key, bucket)`, `hits`.
- Personales: `key` guarda IP o teléfono · 1 día · se limpia sola en `rate_limit_hit` con probabilidad 2 % por llamada (`fase1:119-121`).
- RLS: activa y **sin policies**; `revoke all … from anon, authenticated` (`fase1:68`). Solo la escribe `rate_limit_hit` (`SECURITY DEFINER`). Sin triggers.

**`payment_settings`** (`fase1:129-150`)
- Una sola fila (`id = 1`) con los datos para transferir: `bank`, `account_type`, `account_number`, `holder_name`, `holder_id`, `email`, `show_holder_id` (default `true`; `docs/26` seguridad-bd-8, DR11).
- Personales: `holder_name`, `holder_id`, `email` son de un **tercero** (el titular) · mientras esté configurado · sin función; el público solo recibe lo que `get_payment_settings()` expone y la cédula solo si `show_holder_id` (`fase1:153-169`).
- RLS (`fase1:141-146`): `revoke … from anon`; ALL admin. Trigger `trg_payment_settings_updated` (`fase1:147-150`).

**Buckets de Storage** (`storage.objects`)
- `payment-receipts` (`storage:61-92`): público para leer por URL, 5 MB, JPEG/PNG/WebP/PDF. Policies: INSERT anon y authenticated solo con ruta `AAAA-MM-DD/<hex>.<ext>`; SELECT (listar) admin; DELETE admin; sin UPDATE. Dato personal: imagen bancaria · 90 días · cola + borrado por API. Pasa a privado con URL firmada en H14.
- `menu-images` (`imagenes:17-45`): público, 2 MB, WebP/JPEG/PNG. INSERT, SELECT y DELETE solo admin, con ruta `platos/<uuid>` o `ingredientes/<uuid>`. Sin datos personales.

### 2.3 Resumen de datos personales de hoy

| Dónde | Dato | Finalidad | Plazo | Limpia | Estado |
| --- | --- | --- | --- | --- | --- |
| `profiles` | email, nombre, teléfono, cédula, consentimiento | cuenta, contacto, factura | mientras exista la cuenta | `delete_my_account` | ✅ |
| `auth.users` | email, hash de contraseña, `full_name` y `consent_version` en metadatos | login | idem | idem; `handle_new_user` retira `phone` y `cedula` de los metadatos (`fase4:656-664`) | ✅ |
| `orders` | contacto, entrega, alergias, comprobante | cumplir el pedido | 90 días tras cerrarse | `anonymize_old_orders` | 🟡 pedidos abandonados sin plazo |
| `orders` | `billing_*` | factura | 7 años | `anonymize_old_orders` | 🟡 `billing_email` sin finalidad en consumidor final |
| `order_items.notes` | instrucciones | cocina | 90 días | `anonymize_old_orders`, `delete_my_account` | ✅ |
| `order_events.note` | nombre del cliente al borrar | auditoría | **sin plazo** | ninguna | ⬜ H11 |
| `order_events.actor` | uuid del admin | auditoría | sin plazo | ninguna; sale en `export_my_data` | 🟡 |
| `rate_limits.key` | IP, teléfono | límites | 1 día | `rate_limit_hit` | ✅ |
| `payment_settings` | titular (tercero) | cobrar | mientras se use | ninguna; `show_holder_id` | ✅ D6 |
| `expenses`, `purchases` con `scope = 'hogar'` | gastos del dueño | meta personal | sin plazo | ninguna | 🟡 separar con G03 |
| bucket `payment-receipts` | comprobante bancario | verificar pago | 90 días | cola + panel | 🟡 público hasta H14 |

---

## 3. Modelo objetivo

Lo actual más lo que fijan `docs/21`, `docs/22` §4 y `docs/25`. Cada diagrama
es un módulo y muestra solo las columnas clave; el detalle está en las notas
y en cada fase. Toda tabla nueva lleva `tenant_id` salvo las marcadas
**global** (§3.9).

### 3.1 Núcleo, configuración y multi-tenant (H06b, H07, H08, H11, H14, H16, G02, G05, H37, H39a)

```mermaid
erDiagram
  tenants ||--o| business_profile : "H07, una fila por negocio"
  tenants ||--o{ business_hours : "H07"
  tenants ||--o{ app_settings : "H37a tenant_id"
  tenants ||--o{ payment_settings : "H37a, no puede ser compartida"
  tenants ||--o{ module_switches : "H14 y H39a"
  tenants ||--o{ retention_runs : "H08"
  tenants ||--o{ orders : "H37a tenant_id"
  branches ||--o{ orders : "G02 branch_id"
  cash_sessions ||--o{ orders : "G05 cash_session_id"
  loyalty_members ||--o{ orders : "H16 loyalty_member_id"
  auth_users ||--o{ orders : "H11 created_by"

  tenants {
    uuid id PK
    text slug UK
    text name
    jsonb theme "H39a"
    text plan "H39c"
  }
  business_profile {
    uuid tenant_id PK "columnas fijadas por la migración 20261010190000 (H07)"
    text legal_name "razon social"
    text ruc "13 digitos, is_valid_billing_id"
    text trade_name
    text address
    text privacy_email
    numeric lat
    numeric lng
  }
  business_hours {
    uuid id PK "columnas fijadas por la migración 20261010190000 (H07)"
    uuid tenant_id FK
    smallint weekday
    time opens_at
    time closes_at
  }
  app_settings {
    text key PK "H07 validate_app_setting"
    jsonb value "privacy_version desde H06b"
    uuid tenant_id "H37a"
  }
  module_switches {
    uuid tenant_id FK "nombre de tabla provisional, H14 no lo fija"
    text key PK "module_mapa module_clientes module_envios module_facturacion module_personalizacion module_sucursales module_caja module_rrhh module_declaraciones module_activos"
    boolean enabled
  }
  retention_runs {
    bigint id PK "columnas fijadas por la migración 20261010200000 (H08)"
    uuid tenant_id FK
    timestamptz started_at
    timestamptz finished_at
    text result "filas tocadas, archivos en cola, error"
  }
  orders {
    uuid id PK
    uuid tenant_id FK "H37a"
    uuid client_ref UK "H06b idempotencia"
    uuid created_by FK "H11, admin que lo creo"
    uuid branch_id FK "G02, not null tras relleno"
    text channel "G02 dine_in takeaway web delivery"
    uuid cash_session_id FK "G05"
    uuid loyalty_member_id FK "H16"
    text payment_receipt_path "H14 ruta, no URL; nombre provisional"
  }
```

Notas del módulo:
- **`tenants` y `current_tenant_id()`** nacen en H07 si DR12 = sí (`docs/21` H07 «Si DR12 = sí»); H37b cambia la función para leer el claim `app_metadata.tenant_id` del JWT y, sin claim (anon de la web), devuelve el negocio por defecto; H38 pone el claim con un Auth Hook; H39a agrega `tenants.theme` y H39c `tenants.plan`.
- **`business_profile` y `business_hours`** (H07) se leen solo por `get_public_business_profile()` y se escriben por `update_business_profile(jsonb)`. Las columnas son las que H07 enumera (razón social, RUC, nombre comercial, dirección, teléfonos, WhatsApp, redes, correo de privacidad, año de apertura, horarios, coordenadas); los nombres de columna del diagrama son provisionales: los exactos los fija la migración de H07.
- **Interruptores de módulos** (H14): `docs/21` nombra las claves y la función `is_module_enabled(key)`, pero **no fija la tabla**; aquí se dibuja como `module_switches` solo para tener un nombre (provisional; DUDOSO, §9). H14 dice que nacen con `tenant_id` y H39a todavía dice que «hoy son globales y pasan a tener `tenant_id`»; la §8 de `docs/21` («Interruptores por negocio desde H14») resuelve la diferencia a favor de H14: nacen por negocio y la frase de H39a quedó vieja.
- **`orders`** gana `client_ref` (H06b, DR42), `created_by` (H11; `customer_id` deja de ser el admin), `branch_id` y `channel` (G02), `cash_session_id` (G05), `loyalty_member_id` (H16) y la ruta del comprobante en vez de la URL (H14). H15a y H17 agregan `order_delivery` aparte (§3.3).
- **`retention_runs`** (H08) la escriben `run_scheduled_retention()` (job) y `anonymize_old_orders` (botón); RLS de lectura solo admin.

### 3.2 Gerencia: bitácora, sucursales, permisos, personal y caja (G01–G05)

```mermaid
erDiagram
  tenants ||--o{ audit_log : "G01"
  tenants ||--o{ legal_entities : "G02, cada RUC"
  tenants ||--o{ org_unit_kinds : "G02 catalogo editable"
  org_unit_kinds ||--o{ org_units : "kind"
  org_units ||--o{ org_units : "parent, sin ciclos"
  legal_entities ||--o{ branches : "G02"
  org_units ||--o{ branches : "nodo del arbol"
  branches ||--o{ cash_registers : "G02, mas una caja web"
  branches ||--o{ branch_permits : "G02 LUAE, turismo"
  tenants ||--o{ roles : "G03, is_system o propio"
  roles ||--o{ role_permissions : "G03 claves fijas"
  auth_users ||--o{ staff_roles : "G03"
  roles ||--o{ staff_roles : "G03"
  branches o|--o{ staff_roles : "alcance sucursal"
  org_units o|--o{ staff_roles : "alcance nodo"
  auth_users ||--o{ temporary_grants : "G03 permiso temporal"
  auth_users ||--o| staff_members : "G04"
  cash_registers ||--o{ cash_sessions : "G05 una abierta por caja"
  cash_sessions ||--o{ cash_movements : "G05"
  cash_sessions ||--o{ cash_counts : "G05 conteo ciego, 2 intentos"

  audit_log {
    bigint id PK
    uuid tenant_id FK
    uuid actor "auth.uid()"
    timestamptz created_at "hora del servidor"
    text action
    uuid target_id "y target_type"
    jsonb detail "identificadores, nunca contenidos"
  }
  legal_entities {
    uuid id PK
    uuid tenant_id FK
    text ruc UK
    text legal_name
    boolean keeps_books "obligado a llevar contabilidad"
  }
  org_unit_kinds {
    uuid id PK
    uuid tenant_id FK
    text name "pais ciudad zona"
  }
  org_units {
    uuid id PK
    uuid tenant_id FK
    uuid parent_id FK
    ltree path "GiST, lo mantiene un trigger"
  }
  branches {
    uuid id PK
    uuid tenant_id FK
    uuid legal_entity_id FK
    uuid org_unit_id FK
    text name
    text status "planned active temporarily_closed closed"
  }
  cash_registers {
    uuid id PK
    uuid branch_id FK
    text name
    boolean is_web "provisional, G02 solo dice una caja web"
  }
  branch_permits {
    uuid id PK "nombre de tabla provisional, G02 no lo fija"
    uuid branch_id FK
    text kind "LUAE, registro turistico, propios"
    date expires_at
  }
  roles {
    uuid id PK
    uuid tenant_id FK
    text name
    boolean is_system
  }
  role_permissions {
    uuid role_id PK
    text permission PK "orders.view payments.confirm hr.sensitive"
  }
  staff_roles {
    uuid id PK
    uuid user_id FK
    uuid role_id FK
    uuid branch_id FK "o org_unit_id"
    timestamptz valid_from
    timestamptz valid_to
  }
  temporary_grants {
    uuid id PK
    uuid user_id FK
    text permission
    uuid branch_id FK
    timestamptz starts_at
    timestamptz ends_at
    uuid granted_by "y reason"
  }
  staff_members {
    uuid user_id PK
    uuid tenant_id FK
    text full_name
    text cedula "validada"
    text status "active suspended terminated"
    boolean must_change_password
  }
  cash_sessions {
    uuid id PK
    uuid cash_register_id FK
    uuid opened_by
    numeric opening_float
    timestamptz closed_at
    numeric expected_total "lo calcula Postgres, y difference"
  }
  cash_movements {
    uuid id PK
    uuid cash_session_id FK
    text kind "entrada salida retiro devolucion"
    numeric amount
  }
  cash_counts {
    uuid id PK
    uuid cash_session_id FK
    smallint attempt "1 o 2"
    numeric counted_total
  }
```

Notas: los nombres de tabla son los que escriben G01–G05 en `docs/21` (y `docs/25` §6.1); las columnas son las que cada fase enumera. `branch_permits` lo describe G02 («permisos de funcionamiento por sucursal con fecha de vencimiento y aviso») sin fijar el nombre (provisional). G03 dice que «cada pedido guarda quién lo creó y quién confirmó el cobro»: la primera es `created_by` (H11); la segunda no tiene nombre todavía. Los roles del sistema son dueño/admin, RRHH, contabilidad, encargado de caja y empleado (`docs/25` §6.2); `profiles.role` sigue diciendo solo si la cuenta es de cliente o del personal.

### 3.3 Clientes, consentimientos y entregas (H15a, H16, H17, G06)

```mermaid
erDiagram
  orders ||--o| order_delivery : "H15a, una por domicilio"
  delivery_zones ||--o{ order_delivery : "zone_id por ST_Contains"
  delivery_drivers o|--o{ order_delivery : "H17 driver_id"
  delivery_zones ||--o| delivery_fees : "H17 tarifa por sector"
  auth_users ||--o{ customer_consents : "H16 titular web"
  loyalty_members ||--o{ customer_consents : "H16 titular local"
  tenants ||--o{ loyalty_members : "H16"
  tenants ||--o{ authority_requests : "G06"
  authority_requests ||--o{ data_disclosures : "G06"

  order_delivery {
    uuid order_id PK
    numeric lat "4 decimales, se borra a 90 dias"
    numeric lng "4 decimales, se borra a 90 dias"
    uuid zone_id FK "se conserva, mas cell_id y distance_km"
    uuid driver_id FK "H17"
    timestamptz dispatched_at "H17, y delivered_at"
    numeric driver_cost "H17, y driver_paid_at"
  }
  delivery_zones {
    uuid id PK
    text name "parroquia DR18"
    geometry polygon "PostGIS, ODbL"
  }
  delivery_fees {
    uuid id PK
    uuid tenant_id FK
    uuid zone_id FK
    numeric fee "columnas provisionales, H17 solo dice tarifa por zona"
  }
  delivery_drivers {
    uuid id PK
    uuid tenant_id FK
    text alias
    text phone
    timestamptz deactivated_at "provisional, H17 dice activo; plazo DR20"
  }
  customer_consents {
    bigint id PK
    uuid user_id FK
    uuid loyalty_member_id FK
    text purpose "cliente_frecuente contacto_promociones"
    text consent_version "version del texto aceptado, H14 y H16"
    timestamptz granted_at "hora del servidor"
    timestamptz withdrawn_at "unica columna editable, una vez"
    text channel "web local"
    uuid recorded_by
  }
  loyalty_members {
    uuid id PK
    uuid tenant_id FK
    text name
    text cedula_hmac "HMAC con clave en Vault, nunca en claro"
    uuid recorded_by "quien lo registro en el local, H16"
    timestamptz withdrawn_at
  }
  authority_requests {
    uuid id PK
    uuid tenant_id FK
    text authority
    text reference_number
    text scope "fundamento, plazo y aprobador"
    text document_path "bucket privado"
  }
  data_disclosures {
    uuid id PK
    uuid request_id FK
    timestamptz disclosed_at
    uuid disclosed_by "con MFA, y hash del archivo"
  }
```

Notas: `customer_consents` solo admite inserciones y un único UPDATE de `withdrawn_at` por la RPC de retiro (H14 «Modelo de consentimiento por finalidad», H16). `order_delivery` nace en H15a y H17 le agrega las cinco columnas del despacho. Las columnas de `delivery_fees` y `delivery_drivers` son provisionales: H17 solo nombra alias, teléfono, activo y tarifa por zona. `delivery_zones` es dato geográfico abierto, por eso no lleva `tenant_id` (§3.9). `data_disclosures` es el «registro de comunicaciones» del reglamento LOPDP art. 23 (G06).

### 3.4 Facturación electrónica SRI (H25–H27, `docs/22` §4)

```mermaid
erDiagram
  tenants ||--o| sri_issuer_settings : "H25 una por negocio"
  tenants ||--o| sri_signing_certificates : "H25 metadatos, secreto en Vault"
  branches ||--o| sri_establishments : "H25 una sucursal un establecimiento"
  cash_registers ||--o| sri_emission_points : "H25 una caja un punto"
  sri_establishments ||--o{ sri_emission_points : "estab"
  tenants ||--o{ tax_rate_periods : "H25 tarifas por fecha"
  orders ||--o| electronic_invoices : "order_id unico, sin cascade"
  sri_emission_points ||--o{ electronic_invoices : "secuencial con for update"
  electronic_invoices ||--o{ electronic_invoice_lines : "copia congelada"
  electronic_invoices ||--o{ electronic_invoice_attempts : "bitacora de envios"
  electronic_invoices o|--o{ electronic_invoices : "H27 nota de credito modifica factura"

  sri_issuer_settings {
    uuid tenant_id PK
    text ruc
    text legal_name
    boolean keeps_books
    text regime "general rimpe_emprendedor rimpe_popular"
    smallint environment "1 pruebas 2 produccion"
    boolean tourism_registry "habilita el 8 por ciento"
    numeric final_consumer_cap "50 por defecto"
  }
  sri_signing_certificates {
    uuid id PK
    uuid tenant_id FK
    uuid vault_secret_p12 "id del secreto"
    uuid vault_secret_password "id del secreto"
    timestamptz expires_at
  }
  sri_establishments {
    uuid id PK
    uuid branch_id FK
    text code "3 digitos, tal como consta en el RUC"
    text address
  }
  sri_emission_points {
    uuid id PK
    uuid cash_register_id FK
    uuid establishment_id FK
    text code "3 digitos"
    smallint environment
    text doc_type "01 factura 04 nota de credito"
    integer next_sequential "solo editable sin emisiones"
  }
  tax_rate_periods {
    uuid id PK
    uuid tenant_id FK
    date starts_on
    date ends_on
    numeric percent "15 u 8"
    text code "Tabla 17, y el decreto"
  }
  electronic_invoices {
    uuid id PK
    uuid tenant_id FK
    uuid order_id UK "sin cascade, vive 7 anios"
    uuid emission_point_id FK
    char access_key UK "49 digitos"
    text status "pendiente firmada recibida devuelta autorizada no_autorizada anulada"
    jsonb sri_messages "respuestas del SRI, H25"
    jsonb buyer "copia congelada"
    jsonb totals "copia congelada"
    text xml_path "bucket privado, y ride_path"
    integer attempts
    timestamptz next_attempt_at
    uuid modified_invoice_id FK "H27 nota de credito"
  }
  electronic_invoice_lines {
    uuid id PK
    uuid invoice_id FK
    text sri_code
    numeric quantity
    numeric unit_price "6 decimales"
    numeric tax_amount
  }
  electronic_invoice_attempts {
    bigint id PK
    uuid invoice_id FK
    timestamptz at
    jsonb response "recepcion o autorizacion"
  }
```

Notas: los nombres de tabla son los de `docs/22` §5.1 y `docs/21` H25; los metadatos de la firma pueden ser tabla propia o columnas de la configuración (`docs/22` §4.3 regla 3). Las columnas completas de `sri_issuer_settings` son las de la tabla de `docs/22` §4.1 (razón social, nombre comercial, dirección de la matriz, contribuyente especial, agente de retención, secuencial inicial, LUAF, correo remitente, días de aviso de la firma). Los estados son los de `docs/22` §3.7. `menu_items` gana `sri_code` y `tax_category` (categoría de IVA, no porcentaje; `docs/22` §4.2). El `.p12` y su clave **nunca** están en una tabla: solo los id de los secretos de Vault.

### 3.5 Plataforma: parámetros legales y vigilante (G07, G08) — **global, sin `tenant_id`**

```mermaid
erDiagram
  legal_parameters ||--o{ legal_parameter_versions : "G07 valor con vigencia"
  legal_sources ||--o{ legal_source_snapshots : "G08"
  legal_source_snapshots ||--o{ legal_change_detections : "G08 deduplicadas por norma"
  legal_change_detections o|--o| legal_parameter_versions : "al aprobar en la consola"
  auth_users ||--o| platform_admins : "G07 rol de plataforma"

  legal_parameters {
    text key PK "sbu iess_personal ir_table canasta ipceg"
    text value_shape "numero tabla fecha, y que calculos afecta"
  }
  legal_parameter_versions {
    uuid id PK
    text parameter_key FK
    jsonb value
    text scope "nacional region canton"
    date applies_from
    date applies_to
    text evidence_hash "bucket legal-evidence"
    text status "draft approved rejected superseded, y provisional"
  }
  platform_admins {
    uuid user_id PK
    timestamptz granted_at
  }
  legal_sources {
    uuid id PK
    text name "Registro Oficial SRI MTDH IESS INEC"
    text health "ok caida cambio de forma"
  }
  legal_source_snapshots {
    uuid id PK
    uuid source_id FK
    timestamptz fetched_at
  }
  legal_change_detections {
    uuid id PK
    uuid snapshot_id FK
    text norm_number UK "deduplica"
    jsonb suggested_value "por regla, nunca por IA"
    text status "y severidad"
  }
```

Notas: la ley es la misma para todos los negocios, por eso estas tablas no tienen `tenant_id` (G07 «Tablas globales de la plataforma»). Escriben solo la consola del desarrollador (`/plataforma`, rol `platform_admins`) y el vigilante por una RPC de detecciones (G08, DR36); ningún negocio puede editarlas. `legal_parameter_versions` lleva `exclude using gist` (extensión `btree_gist`) para que dos versiones aprobadas de la misma clave y ámbito no se crucen. La función de lectura es `legal_param(key, scope, on_date)`. Las fórmulas se versionan por fecha en el código (`ir_withholding@2026`), no en tablas.

### 3.6 RRHH, nómina y declaraciones (G09–G14)

```mermaid
erDiagram
  branches ||--o{ employees : "G09 sucursal da la region"
  auth_users o|--o| employees : "G04 cuenta, si tiene"
  employees ||--o| employee_payroll : "G09 nivel 2"
  employees ||--o| employee_sensitive : "G09 nivel 3, cada lectura con huella"
  employees ||--o{ employee_dependents : "G09 cargas, dos definiciones"
  employees ||--o{ employee_documents : "G10 bucket privado"
  branches ||--o{ shifts : "G11"
  employees ||--o{ time_entries : "G11"
  employees ||--o{ employee_leaves : "G11"
  tenants ||--o{ payroll_runs : "G12"
  payroll_runs ||--o{ payroll_lines : "un rubro por fila"
  employees ||--o{ payroll_lines : "G12"
  employees ||--o| employee_terminations : "G13"
  tenants ||--o{ profit_sharing_runs : "G13 utilidades"
  tenants ||--o{ compliance_obligations : "G14 calendario"
  compliance_obligations ||--o{ compliance_filings : "G14 archivos y evidencia"

  employees {
    uuid id PK
    uuid tenant_id FK
    uuid branch_id FK
    text full_name
    text cedula "solo el numero"
    text position "catalogo con crear nueva opcion"
    date hired_on
    boolean confidentiality_signed "provisional: G09 lo exige a quien consulta, no fija donde vive"
    date retention_until "salida + 5 anios"
  }
  employee_payroll {
    uuid employee_id PK
    numeric salary "no menor al SBU por fraccion"
    text contract_type "lo fija la ley"
    text bank_account "enmascarada en pantalla"
    boolean thirteenth_monthly "y decimo cuarto, fondos de reserva"
  }
  employee_sensitive {
    uuid employee_id PK
    boolean disability
    numeric disability_percent
    boolean catastrophic_illness
    date retention_until "relacion + 3 anios"
  }
  employee_dependents {
    uuid id PK "nombre de tabla provisional, G09 no lo fija"
    uuid employee_id FK
    text relation
    boolean counts_for_sri "hasta 21"
    boolean counts_for_profit "menores de 18"
  }
  employee_documents {
    uuid id PK
    uuid employee_id FK
    text doc_type
    text storage_path "sin datos personales en la ruta"
    date retention_until
    boolean legal_hold
    text status "pending_scan clean infected deleted"
  }
  shifts {
    uuid id PK
    uuid branch_id FK
    boolean needs_ministry_approval
  }
  time_entries {
    uuid id PK
    uuid employee_id FK
    timestamptz started_at "y ended_at"
    jsonb classified_hours "ordinarias nocturnas suplementarias feriado"
  }
  employee_leaves {
    uuid id PK
    uuid employee_id FK
    text kind "vacaciones maternidad paternidad lactancia enfermedad"
    date starts_on "y ends_on"
    boolean iess_validated "del certificado medico solo esto"
  }
  payroll_runs {
    uuid id PK
    uuid tenant_id FK
    date period
    text status "borrador revisado_rrhh aprobado_contabilidad cerrado"
    uuid approved_by "distinto de reviewed_by"
    jsonb parameter_versions "congeladas al cerrar"
  }
  payroll_lines {
    uuid id PK
    uuid run_id FK
    uuid employee_id FK
    text concept "sueldo horas extra iess decimo fondos ir"
    numeric base "y formula"
    numeric amount
  }
  employee_terminations {
    uuid employee_id PK
    date terminated_on
    text cause "renuncia despido ineficaz discapacidad"
  }
  profit_sharing_runs {
    uuid id PK
    uuid tenant_id FK
    integer fiscal_year
    numeric profit "la da el contador"
  }
  compliance_obligations {
    uuid id PK
    uuid tenant_id FK
    text entity "SRI MTDH IESS"
    text kind "RDEP 107 103 decimos utilidades aviso"
    date due_on "noveno digito, region, regimen"
  }
  compliance_filings {
    uuid id PK
    uuid obligation_id FK
    text status "borrador revisado_rrhh aprobado_contabilidad presentado cerrado"
    text file_path "bucket privado, y el comprobante"
  }
```

Notas: los tres niveles de la ficha son los de `docs/25` §6.5 y G09; `employee_dependents` es la fila por carga que pide G09 («una fila por persona, con las dos definiciones»), sin nombre fijado en `docs/21`. Los tipos de contrato y las regiones los fija la ley y no se amplían desde el panel (regla 19). Del certificado médico solo se guardan fechas, días y si el IESS lo validó (G10). Las nóminas cerradas son inmutables y guardan la versión de cada parámetro (G07, G12). Todo detrás de `module_rrhh` y `module_declaraciones`, apagados por defecto.

### 3.7 Activos fijos (G15a, G15b) ✅ hechos el 2026-10-13 (`docs/37`; el ERD de abajo era el objetivo: en la base hay además `asset_settings`, `asset_year_closes`, `asset_counts` y `asset_count_items`)

```mermaid
erDiagram
  tenants ||--o{ asset_categories : "G15a, ligadas a una clase fiscal"
  asset_categories ||--o{ fixed_assets : "G15a"
  branches ||--o{ fixed_assets : "sucursal y responsable"
  fixed_assets ||--o{ fixed_assets : "componentes"
  fixed_assets ||--o{ asset_events : "solo insercion"
  tenants ||--o{ depreciation_periods : "G15a cierre mensual"
  depreciation_periods ||--o{ asset_depreciation_lines : "run_depreciation"
  fixed_assets ||--o{ asset_depreciation_lines : "contable y deducible"
  fixed_assets ||--o| asset_disposals : "G15b baja"
  fixed_assets ||--o{ asset_documents : "G15b bucket privado"
  fixed_assets ||--o{ deferred_tax_ledger : "G15b generacion y reversion"

  asset_categories {
    uuid id PK
    uuid tenant_id FK
    text name "crear nueva opcion"
    text fiscal_class "inmueble instalacion vehiculo computo terreno"
  }
  fixed_assets {
    uuid id PK
    uuid category_id FK
    uuid branch_id FK
    uuid parent_asset_id FK
    numeric cost "con instalacion y transporte"
    integer useful_life_months "y valor residual"
    date available_for_use_on
  }
  asset_events {
    bigint id PK
    uuid asset_id FK
    timestamptz at
    text event
  }
  depreciation_periods {
    uuid id PK
    uuid tenant_id FK
    date period "un mes, sin saltos"
    timestamptz closed_at
  }
  asset_depreciation_lines {
    uuid id PK
    uuid period_id FK
    uuid asset_id FK
    numeric book_amount "56.25 en el caso de libro"
    numeric deductible_amount "47.50 tope, diferencia temporaria o permanente"
  }
  asset_disposals {
    uuid asset_id PK
    date disposed_on
    text kind "venta desecho donacion robo siniestro"
    numeric book_gain_loss "y la fiscal"
  }
  asset_documents {
    uuid id PK
    uuid asset_id FK
    text doc_type "factura foto garantia acta denuncia"
    date retention_until "7 anios tras la deduccion"
  }
  deferred_tax_ledger {
    uuid id PK
    uuid asset_id FK
    integer fiscal_year
    numeric generated
    numeric reversed
  }
```

### 3.8 Otras tablas planificadas que no entran en este ERD

Para que el mapa esté completo, con su fase: `mkt_saved_queries` (H12); la vista materializada `zone_daily_stats` (H20, sin RLS: `revoke select` y lectura por RPC); `business_profiles`, `competitors`, `competitor_posts`, `weekly_briefs`, `marketing_proposals`, `proposal_scripts`, `purchase_recommendations` y `ai_runs` (H21, `docs/16`); `menu_item_components`, `component_allergens` y `order_item_modifiers` (H28, `docs/14`); `menu_item_models` y su bucket público (H29); `inventory_movements` (H34, `inventory_items.quantity` pasa a ser caché del saldo); `v_pnl_monthly`, `v_dish_margin`, `v_cashflow_daily` con `security_invoker` y `budgets` (H35, `docs/17`).

### 3.9 Qué es global de la plataforma (sin `tenant_id`) y por qué

| Objeto | Fase | Por qué no lleva `tenant_id` |
| --- | --- | --- |
| `legal_parameters`, `legal_parameter_versions` | G07 | La ley es una sola para todos los negocios; la escribe solo la consola del desarrollador |
| `legal_sources`, `legal_source_snapshots`, `legal_change_detections` | G08 | Fuentes oficiales y detecciones del vigilante; lectura solo para el rol de plataforma |
| `platform_admins` | G07 | Define quién es el desarrollador; no pertenece a ningún negocio |
| `delivery_zones` | H15a | Polígonos de las parroquias de Quito (OSM/Municipio, ODbL): dato geográfico compartido |
| `tenants` | H07/H37 | Es la lista de negocios; su propia RLS la restringe (anon sin acceso directo, solo el admin escribe) |
| `rate_limits` | fase1 / H37a | **DUDOSO:** H37a dice «decidir si `rate_limits` es global o por negocio». Las claves son IP y teléfono, que no son de un negocio |
| `auth.users`, `storage.buckets` | Supabase | Esquemas del proveedor; el aislamiento se hace por claim del JWT (H38) y por policies de `storage.objects` (H37b) |

Todo lo demás (configuración, pedidos, inventario, finanzas, gerencia, RRHH, activos, SRI) es por negocio. `payment_settings` **no** puede quedar compartida (H37a).

---

## 4. Matriz RLS objetivo

Roles: **anon** (web sin sesión) · **cliente** · **empleado** · **caja** (encargado de caja) · **RRHH** · **contab.** (contabilidad) · **admin** (dueño) · **plat.** (desarrollador, `platform_admins`) · **service_role** (firmador SRI, Edge Functions, jobs). Claves: `L` lee · `E` escribe · `L*` solo lo suyo · `RPC` solo por función · `—` nada. Los permisos de empleado, caja, RRHH y contabilidad salen de `docs/25` §6.2 (propuesta pendiente de DR34).

| Tabla(s) | anon | cliente | empleado | caja | RRHH | contab. | admin | plat. | service_role | Quién decide |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `menu_categories`, `menu_item_allergens`, `menu_items` (activos) | L | L | L | L | L | L | L/E | L | L/E | hoy `is_admin()` (`rls:52-80`); H37b añade `tenant_id = current_tenant_id()` |
| `profiles` | — | L*/E* | L* | L* | L* | L* | L/E | — | L/E | `auth.uid()` + `is_admin()`; `guard_profile` protege rol y correo |
| `orders`, `order_items` | RPC `create_order`, `track_orders` | L* | L sucursal | L/E sucursal | — | L sucursal | L/E | — | L/E | hoy `is_admin()` (`rls:99-141`); desde G03 `has_permission(key, branch)` con `orders.view`, `orders.create` o `payments.confirm`, y `user_branch_ids()` |
| `order_events` | — | — | L sucursal | L sucursal | — | L | L | — | L | `is_admin()` → `has_permission('orders.view')`; escriben solo los triggers |
| `inventory_items`, `recipes`, `purchases` (restaurante) | — | — | — | — | — | L | L/E | — | L/E | `is_admin()` → `has_permission('inventory.manage')` (contabilidad «ver», `docs/25` §6.2) |
| `expenses` (restaurante) | — | — | — | — | — | L | L/E | — | L/E | hoy `is_admin()` (`rls:160-163`); `docs/25` §6.2 marca «Finanzas» ✅ para contabilidad sin separar leer de escribir |
| `expenses` y `purchases` con `scope = 'hogar'` | — | — | — | — | — | **—** | L/E | — | L/E | hoy la misma policy de admin; con contabilidad hay que separar el hogar (§9, A14) |
| `app_settings`, `business_profile`, `business_hours`, `module_switches` | RPC `get_public_business_profile`, lectura de interruptores | idem | idem | idem | idem | idem | L/E | — | L/E | `is_admin()` → `has_permission('settings.manage')`; «Configuración y módulos» es solo del dueño en `docs/25` §6.2: el personal lee lo público por las mismas RPC y los interruptores por H14 `is_module_enabled()` |
| `payment_settings` | RPC `get_payment_settings` | RPC | RPC | RPC | RPC | RPC | L/E | — | L/E | `is_admin()` (`fase1:141-146`); `show_holder_id` decide la cédula; editarla es «Configuración», solo del dueño (`docs/25` §6.2) |
| `rate_limits`, `receipt_cleanup_queue`, `retention_runs` | — | — | — | — | — | — | L/E en la cola (`rls:154-157`); L en las corridas (H08) | — | L/E | `rate_limits` solo por funciones `SECURITY DEFINER` (`fase1:68`); la cola la procesa el panel con la policy de admin; `retention_runs` es de solo lectura para el admin (H08) |
| `audit_log` | — | — | — | — | L su área | L su área | L toda | — | L | `has_permission('audit.view')`; solo inserta la función interna `log_audit`, que llaman las RPC; nadie hace UPDATE ni DELETE (G01); G07 no da al rol de plataforma acceso a la bitácora de los negocios |
| `legal_entities`, `org_units`, `branches`, `cash_registers`, `branch_permits` | — | — | L | L | L | L | L/E | — | L/E | `has_permission('settings.manage')` + `user_branch_ids()` (G02) |
| `roles`, `role_permissions`, `staff_roles`, `temporary_grants` | — | — | L* | L* | L/E (dar permiso temporal) | L* | L/E | — | L/E | `has_permission('staff.manage')`; «nadie se da más permisos de los que tiene» (G03); `docs/25` §6.2 no da a contabilidad más que su propio rol |
| `staff_members` | — | — | L* | L* | L/E | L (caja: restablecer) | L/E | — | E (Edge `staff-accounts`) | `has_permission` con `staff.manage` o `staff.reset_password` (G04) |
| `cash_sessions`, `cash_movements`, `cash_counts` | — | — | E* solo con permiso temporal | L*/E* por RPC | — | L | L/E (revisión) | — | L/E | permiso de caja propio o temporal en esa sucursal (G05; `docs/25` §6.2 «Abrir y cerrar turnos de caja») |
| `customer_consents`, `loyalty_members` | — | L*/E* por RPC | — | L (buscar por cédula) | — | — | L | — | L/E | titular por `auth.uid()`; admin lee; RPC revocadas a anon (H16) |
| `order_delivery`, `delivery_fees` | — | L* (`order_delivery`) | L sucursal | L/E despacho | — | L | L/E | — | L/E | `has_permission('orders.view')`; `delivery_zones` lectura pública (H15a, H17) |
| `delivery_drivers` | — | — | — | RPC `dispatch_order` | — | — | L/E | — | L/E | H17: «RLS solo para el admin, revocada a anon»; el despacho elige motorizado por la RPC |
| `authority_requests`, `data_disclosures` | — | — | — | — | — | — | L/E con MFA | — | L/E | `has_permission` con `customers.view` o `customers.export` + `aal2` (G06) |
| `sri_*`, `tax_rate_periods`, `electronic_invoice*` | — | L* su factura (URL firmada) | — | — | — | — | L/E (no lee el secreto) | — | L/E (`prepare_invoice`, `record_invoice_result`, `store_signing_certificate`) | `is_admin()` + `module_facturacion`; `docs/22` §4.4 solo nombra anon, cliente, admin y `service_role`, así que caja y contabilidad quedan sin acceso hasta que G03 lo decida; secretos solo `service_role` |
| `employees`, `employee_payroll`, `employee_dependents` | — | — | L* | L* | L/E | L nómina | L/E | — | L/E | `has_permission('hr.view')`; sin acuerdo de confidencialidad vigente, nada (G09) |
| `employee_sensitive`, `employee_documents` | — | — | — | — | L/E con huella | — | L/E con huella | — | L/E | `has_permission('hr.sensitive')`; «Datos y documentos de salud» solo dueño y RRHH (`docs/25` §6.2; G10 «solo RRHH y el admin»); bucket sin lectura directa |
| `shifts`, `time_entries`, `employee_leaves` | — | — | L*/E* marcación | L* | L/E | L | L/E | — | L/E | `has_permission('hr.view')` (G11) |
| `payroll_runs`, `payroll_lines`, `employee_terminations`, `profit_sharing_runs` | — | — | L* su rol | L* | revisa | aprueba | revisa **o** aprueba | — | L/E | dos personas distintas; cerrado = inmutable (G12, G13) |
| `compliance_obligations`, `compliance_filings` | — | — | — | — | revisa | aprueba y presenta | L/E | — | L/E | igual que la nómina (G14) |
| `asset_*`, `depreciation_periods`, `deferred_tax_ledger` | — | — | — | — | — | L/E | L/E | — | L/E | `has_permission('finance.view')` (G15) |
| `legal_parameters`, `legal_parameter_versions`, `legal_sources`, `legal_source_snapshots`, `legal_change_detections`, `platform_admins` | — | — | — | — | — | — | L (`legal_param`) | L/E por RPC | E (vigilante) | rol de plataforma; «ningún negocio puede editar un parámetro» (G07, G08) |
| `tenants` | RPC | — | L* | L* | L* | L* | L*/E* | L/E | L/E | `current_tenant_id()`; alta por H38 |

**Regla de las funciones que usan las policies** (excepción de la regla 2 de `docs/21`): `is_admin()` hoy (`funciones:55-66`), `current_tenant_id()` (H07), `is_translations()` (`fase2b:43-44`), y desde G02 y G03 `user_branch_ids()` y `has_permission()` **conservan EXECUTE para `anon` y `authenticated`** (regla 2 de `docs/21`; el texto de G03 solo nombra `authenticated` para `has_permission`), porque las policies las evalúan como el usuario que consulta. Son STABLE o IMMUTABLE, sin efectos, y devuelven solo un booleano o un id. Todo lo demás que sea interno se revoca también a `authenticated` (`privilegios:22-27`). Con `admin_mfa_required` (H09) y `staff_mfa_required` (G03) encendidos, `is_admin()` y `has_permission()` exigen `auth.jwt()->>'aal' = 'aal2'`.

---

## 5. Catálogo de funciones

### 5.1 Las que existen hoy

Estado final después de aplicar las 13 migraciones en orden. «DEF» = `SECURITY DEFINER` con `search_path = public`. Supabase concede EXECUTE a `anon` y `authenticated` por defecto, así que lo que importa es la última columna (`privilegios:1-36`).

| Función | Firma | DEF | Concedido a | Revocado a | Dónde |
| --- | --- | --- | --- | --- | --- |
| `create_order` | `(p_order jsonb, p_items jsonb) → jsonb` | sí | anon, authenticated | public | `fase4:227-613` (versión vigente) |
| `track_orders` | `(p_ids uuid[]) → jsonb` | sí (plpgsql, volátil) | anon, authenticated | public | `fase1:545-582` |
| `get_payment_settings` | `() → jsonb` | sí | anon, authenticated | public | `fase1:153-169` |
| `discard_receipt` | `(p_path text) → jsonb` | sí | anon, authenticated | public | `fase2:14-42` |
| `register_purchase` | `(p jsonb, p_apply_stock boolean = true) → jsonb` | sí | authenticated | public, anon | `compras:37-119` |
| `delete_purchase` | `(p_purchase_id uuid) → jsonb` | sí | authenticated | public, anon | `compras:124-179` |
| `set_recipe` | `(p_menu_item_id uuid, p_target_batch integer, p_rows jsonb) → jsonb` | sí | authenticated | public, anon | `funciones:728-778`, `privilegios:32` |
| `daily_points` | `(p_from date, p_to date) → table` | sí (sql, stable) | authenticated | public, anon | `compras:184-222` |
| `household_purchase_totals` | `(p_from date, p_to date) → table` | sí (sql, stable) | authenticated | public, anon | `compras:227-244` |
| `set_app_setting` | `(p_key text, p_value jsonb) → jsonb` | sí | authenticated | public, anon | `fase1:35-55`, `privilegios:30` |
| `export_my_data` | `() → jsonb` | sí (sql, stable) | authenticated | public, anon | `fase4:671-699`, `privilegios:34` |
| `delete_my_account` | `() → jsonb` | sí | authenticated | public, anon | `fase4:701-756`, `privilegios:35` |
| `anonymize_old_orders` | `(p_contact_days int = 90, p_billing_years int = 7) → jsonb` | sí | authenticated | public, anon | `fase4:770-847`, `privilegios:36` |
| `is_admin` | `() → boolean` | sí (sql, stable) | anon, authenticated | public | `funciones:55-66` (la usan las policies) |
| `rate_limit_hit` | `(p_scope text, p_key text, p_limit integer, p_window_seconds integer) → boolean` | sí | nadie por la API | public, anon, authenticated | `fase1:105-124`, `privilegios:22` |
| `rate_limits_active` | `() → boolean` | sí (sql, stable) | nadie | public, anon, authenticated | `fase1:92-102`, `privilegios:23` |
| `client_ip` | `() → text` | **no** (plpgsql, stable) | nadie | anon, authenticated | `fase1:72-88`, `privilegios:24`; `docs/26` seguridad-bd-1 |
| `is_valid_cedula` | `(p text) → boolean` | no (immutable) | nadie | public, anon, authenticated | `fase4:82-112`, `privilegios:25` |
| `is_valid_billing_id` | `(p text) → boolean` | no (immutable) | nadie | public, anon, authenticated | `ruc:26-44` (RUC solo por formato, D23) |
| `ruc_mod11_ok` | `(p text, p_weights int[]) → boolean` | no (immutable) | nadie | public, anon, authenticated | `fase4:114-122`; sin uso desde `ruc`, no se borra |
| `is_translations` | `(p jsonb) → boolean` | no (immutable) | anon, authenticated | public | `fase2b:19-44` (la usan los CHECK) |
| `app_storage_host`, `is_receipt_url`, `receipt_path` | `() → text`, `(p text) → boolean`, `(p text) → text` | no (immutable) | por defecto anon, authenticated (nada los revoca) | — | `tablas:21-45` (los usa el CHECK `orders_receipt_url_fmt`) |
| `try_uuid`, `try_timestamptz`, `try_int`, `try_numeric` | `(p text) → …` | no (immutable) | por defecto anon, authenticated | — | `funciones:19-48` |
| `set_updated_at` | trigger | no | — | — | `funciones:71-76` |
| `handle_new_user` | trigger (`auth.users`) | sí | — | — | `fase4:622-666` |
| `guard_profile` | trigger | sí | — | — | `fase4:174-221` |
| `order_status_guard` | trigger | sí | — | — | `funciones:158-222` |
| `restore_stock_on_delete` | trigger | sí | — | — | `funciones:227-242` |
| `log_order_event`, `log_order_delete` | triggers | sí | — | — | `funciones:262-282`, `247-257` |

Observaciones:
- Las seis funciones de trigger `SECURITY DEFINER` no tienen `revoke` explícito. No es un hueco: una función que devuelve `trigger` no se puede llamar desde la API (Postgres lo rechaza), pero conviene anotarlo en `docs/02`.
- Los helpers puros (`try_*`, `app_storage_host`, `is_receipt_url`, `receipt_path`) conservan el EXECUTE por defecto a propósito, porque los evalúan los CHECK (`privilegios:15-16`).
- `is_valid_billing_id` fue revocada dos veces (`privilegios:27` y `ruc:43-44`), de forma idempotente.

### 5.2 Las planificadas, por fase

Solo nombre, propósito y permiso previsto, tal como lo escribe cada fase. «Interna» = revocada a `public`, `anon` y `authenticated`; «RPC admin» = `grant authenticated` con el permiso dentro; «policy» = excepción de la regla 2; «servicio» = `grant` solo a `service_role`.

| Fase | Función | Propósito | Permiso |
| --- | --- | --- | --- |
| H06b (2c) | `client_ip()` corregida; `rate_limit_hit('order_global', …)`; trigger `BEFORE UPDATE OF payment_status` en `orders` | IP del proxy (último valor de XFF o `cf-connecting-ip`); tope global; `paid_at` y `payment_verified_at` con `now()` | interna; trigger |
| H07 | `current_tenant_id()` | negocio actual (una fila hasta H37b; luego el claim del JWT) | policy (anon, authenticated) |
| H07 | `get_public_business_profile()` | lista blanca de campos públicos del negocio | anon, authenticated |
| H07 | `update_business_profile(jsonb)`, `update_payment_settings(jsonb)`, `validate_app_setting(…)` | escribir configuración; validar cada clave desde `set_app_setting` | RPC admin; interna |
| H08 | `run_scheduled_retention()`; RPC de lectura de `retention_runs` | conservación sin `is_admin()`, llamada por pg_cron y por `anonymize_old_orders`; última ejecución en el panel | interna + `cron.schedule`; RPC admin |
| H09 | `is_admin()` con `aal2` tras `admin_mfa_required` | MFA del admin | policy |
| G01 | `log_audit(action, target_type, target_id, detail jsonb)`; `audit_log_list(filtros)` | escribir la bitácora; leerla con el permiso dentro | interna; RPC admin → `audit.view` |
| G02 | trigger de `org_units` (ciclos y `path`); `user_branch_ids()` | mantener el árbol `ltree`; sucursales visibles para el usuario | trigger; policy (authenticated) |
| G03 | `has_permission(key, branch_id default null)`; `my_permissions()` | decide cada policy y RPC del panel; armar el menú | policy (authenticated), STABLE; RPC authenticated |
| G04 | Edge Function `staff-accounts` | crear cuentas con la clave secreta; comprueba `staff.manage` y `aal2` | service_role en Supabase |
| G05 | `open_cash_session`, `register_cash_movement`, `submit_cash_count`, `close_cash_session`, `review_cash_session` | turnos de caja; el esperado se calcula en SQL | RPC con permiso de caja |
| H11 | `mkt_sales_by_item`, `mkt_sales_heatmap`, `mkt_weekday_patterns`, `mkt_item_affinity`, `mkt_prep_suggestion` | marketing sin IA; devuelven `{ok, data}`; nunca `billing_*` | RPC admin (revocadas a public y anon) |
| H12 | `mkt_explore(p_dimensions text[], p_metrics text[], p_filters jsonb)` | armador con lista blanca y `format('%I')` | RPC admin |
| H14 | `is_module_enabled(key)` | interruptor por módulo; RPC devuelven `module_disabled` | interna (policy si alguna la usa) |
| H16 | RPC de dar y retirar consentimiento | `customer_consents` | authenticated (revocadas a anon) |
| H17 | `dispatch_order(order_id, driver_id, driver_cost)`, `delivery_costs(from, to)` | despacho atómico; costo de envíos | RPC admin |
| H19, H20 | `mkt_customer_insights`, `mkt_top_customers_by_item`, `mkt_customer_weekday_regularity`; `mkt_sales_by_zone(filtros)` | solo con consentimiento vigente; GeoJSON con k ≥ 3 | RPC admin |
| H25 | `prepare_invoice(order_id)`, `sri_access_key_check_digit()`; `store_signing_certificate(…)` | numerar sin huecos, clave de 49 dígitos, copia congelada; guardar el `.p12` en Vault | RPC admin (dígito también en TS); servicio |
| H26, H27 | `record_invoice_result(…)`; `add_billing_to_order(…)` | respuesta del SRI; datos de factura a un pedido del local | servicio; RPC admin |
| H28 | `create_order` con modificadores | precio y stock por componente | anon, authenticated |
| H31a | RPC de los modales de finanzas | reemplazan `select("*")` | RPC admin |
| H34 | `adjust_stock(id, qty, reason)` (`docs/26` validacion-entradas-5) | ajustes con movimiento | RPC admin |
| H38 | Auth Hook de `app_metadata.tenant_id` | claim del negocio | `supabase_auth_admin` |
| G07 | `legal_param(key, scope, on_date)`; RPC de la consola (aprobar versiones) | valor vigente, de lo particular a lo general; escribir parámetros | lectura; rol de plataforma (`platform_admins`), nombre no fijado |
| G08 | RPC de detecciones del vigilante | escribir `legal_change_detections` | clave en los secretos del runner |
| G10, G11 | RPC que firma la URL (60 s) y escribe la bitácora; función de clasificación de horas | abrir un documento; ordinarias, nocturnas, suplementarias, feriado | `hr.sensitive`; interna |
| G12, G13 | `calculate_payroll(run_id)`; funciones de liquidación, vacaciones, utilidades | rol mensual con parámetros vigentes; casos de libro de `docs/25` §5.3 | RPC con `hr.*`; dos aprobadores |
| G15a | `run_depreciation(period)` | depreciación mensual con `on conflict do nothing` | RPC contabilidad/admin |

---

## 6. Índices y rendimiento

### 6.1 Los que existen

| Tabla | Índice | Columnas | Dónde |
| --- | --- | --- | --- |
| `profiles` | `profiles_email_key` (único, parcial) | `lower(email)` where not null | `tablas:66-67` |
| `menu_items` | `menu_items_sort_idx`, `menu_items_active_idx`, `menu_items_category_name_key` (único) | `sort_order`; `is_active`; `(category, name)` | `tablas:122-123,119` |
| `menu_item_allergens` | PK | `(menu_item_id, allergen)` | `tablas:134` |
| `inventory_items` | `inventory_items_name_key` (único), `inventory_items_category_idx` | `name`; `category` | `tablas:157-158` |
| `recipes` | `recipes_pair_key` (único), `recipes_inventory_item_idx` | `(menu_item_id, inventory_item_id)`; `inventory_item_id` | `tablas:170,173` |
| `purchases` | `purchases_purchased_at_idx`, `purchases_inventory_item_idx`, `purchases_scope_purchased_idx` | `purchased_at desc`; `inventory_item_id`; `(scope, purchased_at desc)` | `tablas:198-199`, `compras:31-32` |
| `orders` | `orders_created_at_idx`, `orders_customer_idx`, `orders_status_created_idx`, `orders_payment_status_idx`, `orders_retention_idx` (parcial) | `created_at desc`; `customer_id`; `(status, created_at desc)`; `payment_status`; `created_at` where `anonymized_at is null` | `tablas:254-257`, `fase4:70-71` |
| `order_items` | `order_items_order_idx`, `order_items_menu_item_idx` | `order_id`; `menu_item_id` | `tablas:284-285` |
| `order_events` | `order_events_order_idx` | `(order_id, at)` | `tablas:308` |
| `receipt_cleanup_queue` | unique en `path` | `path` | `tablas:321` |
| `expenses` | `expenses_scope_idx`, `expenses_start_idx` | `scope`; `start_date` | `tablas:351-352` |
| `rate_limits` | PK, `rate_limits_bucket_idx` | `(scope, key, bucket)`; `bucket` | `fase1:65,69` |

**Claves foráneas sin índice:** ninguna. Las FK que no tienen índice propio quedan cubiertas por la primera columna de una clave: `menu_items.category` por `menu_items_category_name_key` (`tablas:119`), `recipes.menu_item_id` por `recipes_pair_key` (`tablas:170`), `menu_item_allergens.menu_item_id` por su PK (`tablas:134`) y `profiles.id` por su PK (`tablas:50`). `docs/26` no reporta ninguna FK sin índice; la regla B5 de `docs/00` se cumple.

### 6.2 Los que faltan o convendrán

| Qué | Por qué | Fase |
| --- | --- | --- |
| Expresión `regexp_replace(customer_phone, '[^0-9]', '', 'g')` en `orders` | El tope de pedidos sin pagar (`fase4:412-421`) recorre `orders` entera por teléfono normalizado; hoy es barato, con meses de datos no. Alternativa: guardar el teléfono normalizado (lo propone `docs/26` validacion-entradas-1) e indexarlo. Observación de este documento | H06b |
| Expresión `receipt_path(payment_receipt_url)` en `orders` | `discard_receipt` (`fase2:29-32`) y `delete_my_account` buscan por ruta sin índice. Desaparece si H14 guarda la ruta en una columna propia e indexada | H14 |
| `orders.client_ref` único | Idempotencia del pedido (DR42) | H06b |
| `(tenant_id, …)` en las 15 tablas viejas | Toda policy filtrará por `tenant_id`; sin índice compuesto, cada lectura del panel escanea | H37a («Índices `(tenant_id, …)`») |
| `audit_log (tenant_id, created_at desc)` | Lo fija G01 | G01 |
| GiST sobre `org_units.path` (`ltree`) | Consultas de subárbol («todas las de Quito») y `user_branch_ids()` | G02 |
| `orders (branch_id, created_at desc)` | Ventas por sucursal (H11, H20) y alcance de `has_permission` | G02/G03 (no escrito; EXPLAIN decide, como pide H11) |
| `exclude using gist` en `legal_parameter_versions` | Sin solapes de vigencia; extensión `btree_gist` | G07 |
| `electronic_invoices.access_key` y `order_id` únicos; `(emission_point_id, status)` | Clave única; cola de reintentos por estado | H25, H26 |
| `unique(tenant_id, week_start)` en `weekly_briefs`; índice espacial en `delivery_zones.polygon` | Idempotencia del cron semanal; `ST_Contains` en `create_order` | H23; H15a |

Reglas de rendimiento que ya se cumplen y no deben perderse: policies con `(select auth.uid())` y `(select public.is_admin())` para evaluarse una vez por consulta (`rls:9-11`); agregaciones en SQL (`daily_points`) en vez de sumar filas en el navegador (B9); bloqueos de inventario ordenados por `id` (`fase4:507`).

---

## 7. Retención y trabajos programados

Hoy no existe ningún job: la conservación es manual y mensual desde Panel → Datos personales (`docs/02:231-245`). H08 trae `pg_cron`.

| Columna / tabla | Plazo | Función que limpia | Job | Estado |
| --- | --- | --- | --- | --- |
| `orders` contacto (`customer_phone`, `address`, `delivery_reference`, `notes`, `allergy_notes`, `health_consent_at`, `payment_receipt_url`; `customer_name` si consumidor final) + `order_items.notes` | 90 días tras `entregado`/`cancelada` (`CONTACT_RETENTION_DAYS`, `lib/legal.ts:49`) | `anonymize_old_orders` (`fase4:793-825`) | manual hoy; `run_scheduled_retention()` mensual con pg_cron (H08) | ✅ / ⬜ job |
| `orders.billing_*` y `customer_name` en facturas | 7 años (`BILLING_RETENTION_YEARS`, `lib/legal.ts:51`) | `anonymize_old_orders` (`fase4:828-835`) | el mismo | ✅ |
| Pedidos abandonados (sin cerrar) | **sin plazo hoy**; DR39 propone cancelar a los 3 días (`nueva` sin pagar) o 7 (el resto) y anonimizar a los 90 | nueva rama en `anonymize_old_orders` / `run_scheduled_retention` | H08 | ⬜ H06b/H08 |
| `order_events.note` | **sin plazo** | ninguna | — | ⬜ H11 |
| Comprobantes en `payment-receipts` | 90 días (vía `receipt_cleanup_queue`) | el panel borra por la API y marca `processed_at` | Edge Function con `service_role` en H26 | 🟡 |
| `profiles` + `auth.users` | mientras exista la cuenta | `delete_my_account` (`fase4:701-756`) | — | ✅ |
| `rate_limits` | 1 día | `rate_limit_hit` (2 % de las llamadas) | — | ✅ |
| `order_delivery.lat/lng` | 90 días; el sector se conserva | job de H15a; `anonymize_old_orders`, `export_my_data` y `delete_my_account` cubren la tabla | pg_cron (patrón de H08) | ⬜ H15a |
| Perfil de cliente frecuente (`loyalty_members`, `customer_consents`, `orders.loyalty_member_id`) | 24 meses (DR23); después se desvincula o se agrega | `anonymize_old_orders` ampliada | job de H08 | ⬜ H16 |
| `delivery_drivers` inactivos | según DR20 | job de H17 | pg_cron | ⬜ H17 |
| `electronic_invoices` + XML y RIDE (ambiente 2) | 7 años; `anonymize_old_orders` **no** los toca; el XML no se anonimiza (rompería la firma). Las del ambiente 1 se borran al terminar cada prueba | job de H27 | pg_cron | ⬜ H25–H27 |
| Firma `.p12` (metadatos) y cola de envío al SRI | hasta reemplazar o quitar, con aviso N días antes de vencer; reintentos con espera creciente hasta 24 h | `store_signing_certificate` | jobs de pg_cron: aviso diario (`docs/22` §4.3 regla 5) y reintentos (H26) | ⬜ H25, H26 |
| `audit_log` | 5 años (diseño propio) | job de H08 | pg_cron | ⬜ G01 |
| `staff_members` baja | cuenta bloqueada el mismo día; la fila se conserva (registro de credenciales) | — | — | G04 |
| `employees` y expediente; `employee_sensitive` y documentos médicos; CV de no contratados | salida + 5 años (historial mínimo para jubilación patronal); relación + 3 años; 90 días tras cerrar la vacante (bolsa: 12 meses con casilla) | job de H08, salvo `legal_hold` | pg_cron | ⬜ G09, G10 |
| Nómina y avisos al IESS | ejercicio + 7 años (PROBABLE) | — | — | G12 |
| `asset_documents` | 7 años tras terminar la deducción | job | pg_cron | ⬜ G15b |
| `legal_source_snapshots`, `legal_change_detections`, `weekly_briefs`, `ai_runs` | sin plazo escrito en G08 ni en H21–H23 (observación de este documento); sin datos personales | — | vigilante externo; cron semanal (H23) | G08, H23 |
| `journal_entries`, `journal_lines`, `journal_source_postings` (sin datos personales; la nómina por sucursal y concepto) | al menos 7 años después del ejercicio (RLRTI art. 37); sin purga; sin cascada desde los orígenes (D16) | — | pg_cron `accounting-daily` (09:15 UTC) solo genera borradores (G16b) | ✅ G16 |
| `zone_daily_stats`, vistas materializadas de finanzas | se refrescan | `refresh materialized view` | pg_cron (H20, H35) | ⬜ |

**Dónde corre cada trabajo.** Dentro de la base, `pg_cron` (H08; trabaja en UTC, por eso los jobs convierten a `America/Guayaquil`); cada fase agrega el suyo con `cron.schedule` idempotente (desprogramar por nombre antes de programar). Lo que necesita red o archivos grandes corre **fuera**: la Edge Function que borra comprobantes y el firmador SRI (`service_role`, H26) y el **vigilante normativo** en GitHub Actions programado (DR36), que escribe en Supabase solo por una RPC de detecciones con una clave en los secretos del repositorio (G08). Ninguna RPC de job usa `is_admin()`: bajo pg_cron no hay sesión (H08 «Por qué no basta con programar `anonymize_old_orders`»).

---

## 8. Orden de las migraciones por fase

Sigue la regla 4 de `docs/21`: lo que **agrega** (expand) puede ir antes del deploy; lo que **endurece** (quitar permisos, cerrar policies, `not null`, contract) va después. Toda migración que toca `orders`, dinero o inventario lleva respaldo cifrado antes (regla 4, paso 3) y plan de rollback escrito.

| Orden | Fase | Migración (nombre si la fase lo fija) | Tipo | Toca dinero/pedidos → respaldo | Notas |
| --- | --- | --- | --- | --- | --- |
| 0 | hoy | 13 migraciones de `supabase/migrations/` | — | — | aplicadas y verificadas (`docs/10`) |
| 1 | H06b (2c) | endurecimiento: `client_ip()`, tope global, `orders.client_ref`, teléfono 7–15 dígitos, CHECK `domicilio ⇒ address` **`NOT VALID` + validate**, tope de reserva, correo de factura, `billing_email` solo factura, trigger de `paid_at`, `privacy_version` en `app_settings`, `discard_receipt` solo objetos existentes; DR39 | expand + contract pequeño | **sí** (`orders`, stock) | antes: DR41 (RPC temporal que lee cabeceras) |
| 2 | H07 | `…_configuracion_del_negocio.sql`: `business_profile`, `business_hours`, `tenants` + `current_tenant_id()`, funciones, fila del negocio | expand, antes del deploy | no | desde aquí toda tabla nueva nace con `tenant_id` |
| 3 | H08 | `pg_cron`, `run_scheduled_retention()`, `retention_runs`, `cron.schedule` | expand | **sí** (anonimiza pedidos) | probar con fechas simuladas en CI |
| 4 | H09 | `is_admin()` lee `aal` tras `admin_mfa_required` | cambio en la función central, interruptor apagado | no, riesgo alto de dejar fuera al dueño | recuperación documentada antes |
| 5 | G01 | `…_bitacora.sql`: `audit_log`, `log_audit`, `audit_log_list` | expand | no | plazo 5 años al job de H08 |
| 6 | G02 | `…_sucursales_y_cajas.sql`: `legal_entities`, `org_unit_kinds`, `org_units` (trigger + GiST), `branches`, `cash_registers`, `branch_permits`; `orders.branch_id` nullable + relleno, `orders.channel` | expand + relleno | **sí** (`orders`) | el `not null` de `branch_id` va en una migración **posterior, después del deploy** (contract) |
| 7 | G03 | tablas `roles`, `role_permissions`, `staff_roles`, `temporary_grants`, `has_permission`, `my_permissions`; **después del deploy** las policies de `orders`, `order_items`, `order_events` | expand antes, contract después | **sí** (policies de pedidos) | rollback: volver a las policies con `is_admin()` |
| 8 | G04 | `staff_members` + Edge Function `staff-accounts` | expand | no | secreto nuevo solo en Supabase |
| 9 | G05 | `cash_sessions`, `cash_movements`, `cash_counts`, RPC de caja, `orders.cash_session_id` | expand | no (módulo apagado) | `module_caja` apagado |
| 10 | H11 | `orders.created_by`, `mkt_*`, corrección idempotente del historial, `log_order_delete` sin nombre | expand + corrección de datos | **sí** (`orders`) | solo pedidos del admin |
| 11 | H12 | `mkt_explore`, `mkt_saved_queries` | expand | no | `/security-review` |
| 12 | H14 | interruptores, `is_module_enabled`, bucket `payment-receipts` privado + policies, ruta en vez de URL | expand + Storage | no, pero los enlaces viejos dejan de funcionar | todo apagado |
| 13 | H15a | `…_ubicacion_de_entrega.sql`: PostGIS, `delivery_zones` (datos), `order_delivery`, `create_order` con `location`, job de 90 días | expand + cambio en `create_order` | **sí** | `module_mapa` apagado; confirmar PostGIS en CI primero |
| 14 | H16 | `…_clientes_frecuentes.sql`: `customer_consents`, `loyalty_members`, `orders.loyalty_member_id`, `create_order` con vínculo opcional | expand + `create_order` | **sí** | `module_clientes` apagado hasta H18 |
| 15 | H17 | `…_envios_asistidos.sql`: `delivery_drivers`, `delivery_fees`, columnas de despacho, `dispatch_order`, `delivery_costs`; `create_order` con `delivery_fee` si DR22 | expand + `create_order` | **sí** (cambia el total) | `module_envios` apagado |
| 16 | H19, H20, G06 | funciones `mkt_*` por persona; `mkt_sales_by_zone` + `zone_daily_stats` + job; `authority_requests`, `data_disclosures` | expand | no | k ≥ 3 |
| 17 | H21–H24 | tablas de `docs/16`, migración menor del cron (H23), job de recolectores (H24) | expand | no | `ai_runs` con tope |
| 18 | H25 | tablas SRI, `menu_items.sri_code` y `tax_category`, `prepare_invoice`, `store_signing_certificate` | expand | no (módulo apagado) | aplicar los 8 ajustes de `docs/22` §5.0 antes |
| 19 | H26, H27 | migración menor (`record_invoice_result`, cola), `add_billing_to_order`, notas de crédito, job de 7 años | expand | **sí** en H27 (pedidos facturados) | producción del SRI solo con permiso del dueño y del contador |
| 20 | H28, H29, H30 | `menu_item_components`, `component_allergens`, `order_item_modifiers`, `create_order` con modificadores; `menu_item_models` + bucket; policy de Storage | expand + `create_order` | **sí** en H28 (precio y stock) | `module_personalizacion` |
| 21 | H31a | RPC de los modales de finanzas | expand | no | — |
| 22 | H34, H35 | `inventory_movements` en dos pasos (crear y llenar; luego cambiar lecturas); vistas `security_invoker`, materializadas + job, `budgets` | expand, luego cambio de lecturas | **sí** (saldos de inventario), ventana | conteo físico inicial |
| 23 | H37a | `tenant_id` en las 15 tablas viejas (default, relleno, `not null`), índices `(tenant_id, …)`, policies de Storage | expand, **antes** del deploy | **sí**, ventana de mantenimiento | inventario desde `pg_tables`, no desde `docs/13` |
| 24 | H37b | `current_tenant_id()` lee el JWT; policies por negocio en tablas viejas y Storage; RPC sin tenant por parámetro | **contract, después del deploy** | **sí**, ventana | prueba con dos negocios sembrados |
| 25 | H38, H39a, H39b, H39c | Auth Hook (`config.toml`), alta de negocios, roles; `tenants.theme`, interruptores por negocio; SRI por negocio; `tenants.plan` (H39c, «si cambia el esquema») | expand + paso manual (hook) | no | activar el hook en producción con permiso |
| 26 | G07, G08 | `…_parametros_legales.sql` (`btree_gist`, `platform_admins`, bucket `legal-evidence`); `legal_sources`, `legal_source_snapshots`, `legal_change_detections` + job externo | expand | no | nada visible para clientes |
| 27 | G09–G14 | `employees`, `employee_payroll`, `employee_sensitive`, `employee_documents` + bucket y antivirus (DR37), `shifts`, `time_entries`, `employee_leaves`, `payroll_runs`, `payroll_lines`, `employee_terminations`, `profit_sharing_runs`, `compliance_obligations`, `compliance_filings` | expand, módulos apagados | no | EIPD y contador antes de encender |
| 28 | G15a, G15b | `asset_categories`, `fixed_assets`, `asset_events`, `depreciation_periods`, `asset_depreciation_lines`, `run_depreciation`; `asset_disposals`, `asset_documents`, `deferred_tax_ledger` | expand, módulo apagado | no | casos de libro de `docs/25` §5.8 |

Dos reglas que se repiten en todas: (1) la migración pasa primero en la CI contra el Supabase local (`verify:schema`), después pide permiso explícito, y solo entonces se aplica; (2) `docs/02`, `supabase/README.md` y los tipos (`npm run types:gen`) van en el mismo commit.

---

## 9. Anomalías y decisiones abiertas del modelo

### 9.1 Anomalías de hoy, con su fase

| # | Anomalía | Evidencia | Qué se decide o se hace | Fase |
| --- | --- | --- | --- | --- |
| A1 | **`payment_receipt_url` guarda la URL completa** con el host del proyecto fijo en una función IMMUTABLE que usa un CHECK | `tablas:21-45,245`; `docs/26` seguridad-bd-3 y pruebas-2 | Guardar la **ruta** (`AAAA-MM-DD/uuid.ext`) en una columna propia; el CHECK deja de depender del host; en CI el camino de transferencia por fin se prueba | H14 |
| A2 | **Cédulas y RUC en claro** en `profiles.cedula` y `orders.billing_id` | `tablas:54,242`; `docs/00` «Columnas sensibles» ⬜; `docs/26` seguridad-bd-15 | **DR40:** cifrar con Vault y leer solo por RPC de admin, o escribir el riesgo aceptado con fecha en `docs/00`. H25 copiará la cédula a `electronic_invoices`, así que la decisión debe llegar antes | H16 (decisión), H25 |
| A3 | **`menu_items.variants` es `jsonb` sin validación de forma**; el precio se resuelve por la etiqueta que manda el navegador | `tablas:94,115-118`; `fase4:458-464`; `docs/26` validacion-entradas-3 | `is_variants(jsonb)` como `is_translations` (key, label, price ≥ 0, sin repetidos) + CHECK, y emparejar solo por `key`; en H28 las variantes pasan a modificadores (`order_item_modifiers`) | H28 (DR27) |
| A4 | **`TrackedOrder.status` es `string`** mientras la base tiene el enum `order_status` y `lib/types.ts` el tipo `OrderStatus` | `lib/order-tracking.ts:26-27` vs `lib/types.ts:126-130`; `docs/26` clean-code-15 y clean-code-9 | Tipar `status: OrderStatus` y `payment_status: PaymentStatus`; un solo cast en `lib/services/orders.ts::trackOrders()`; borrar los `case` legacy | H13a / H17 / H31b |
| A5 | `order_events.note` guarda el nombre del cliente al borrar un pedido, sin plazo ni exportación | `funciones:255`; `docs/26` seguridad-bd-4 | Guardar solo `total` y `order_type`; migrar notas; incluir `note` en las dos funciones LOPDP | H11 |
| A6 | Los pedidos del admin quedan con `customer_id` = uuid del admin | `fase4:561`; H11 | `created_by` nuevo y `customer_id = null` si `v_is_admin`; corrección idempotente del historial | H11 |
| A7 | `billing_email` se guarda aunque sea consumidor final | `fase4:578`; seguridad-bd-14 | `case when v_billing_type = 'factura' …` | H06b |
| A8 | Pedidos abandonados sin plazo de conservación | `fase4:797`; seguridad-bd-5 | **DR39** (cancelar a los 3/7 días; anonimizar a los 90) | H06b / H08 |
| A9 | `paid_at` y `payment_verified_at` los escribe el navegador del admin | `OrderCard.tsx` (`docs/26` seguridad-bd-13) | trigger `BEFORE UPDATE OF payment_status` que fija `now()` | H06b |
| A10 | La versión de la política la manda el navegador y la base no la contrasta | `fase4:307-314`; seguridad-bd-6 | `privacy_version` en `app_settings`; `consent_outdated` | H06b / H07 |
| A11 | `delivery_fee` existe pero `create_order` nunca la calcula; `delivery_distance_km` tampoco se escribe | `tablas:223-224`; `fase4:548-586` no las insertan; `docs/03` «Gotchas» | Tarifa por sector calculada en el servidor (DR22) y distancia desde `order_delivery` | H15a / H17 |
| A12 | `create_order` no es idempotente: un reintento tras corte de red crea dos pedidos | `docs/26` rutas-errores-5 | `orders.client_ref` único; si existe, devolver `{ok:true, order_id}` | H06b (DR42) |
| A13 | `payment_settings` con `id = 1` fijo y `show_holder_id` por defecto `true` | `fase1:130,137`; regla 13 («sin `id = 1` repartido»); seguridad-bd-8 | Una sola función de lectura (H07); `tenant_id` en H37a («no puede quedar compartida»); `default false` si la cuenta es personal (DR11) | H07, H37a |
| A14 | Gastos y compras del **hogar** conviven con los del restaurante en `expenses` y `purchases` | `tablas:332-336`, `compras:20-21`; `docs/05` «hay que separarlos en otra tabla» si entra un contador | Con G03 el rol contabilidad vería datos personales del dueño: separar en tabla propia o policy por `scope` antes de dar `finance.view` a otro rol. **No está en ninguna fase** (observación de este documento) | G03 (proponer) |
| A15 | RLS filtra filas, no columnas: el cliente lee `stock_consumed` y `stock_restored_at` por REST, y `order_events.actor` sale en `export_my_data` | `rls:100-102`; `fase4:690-695`; seguridad-bd-11 | Vista `my_orders` con `security_invoker` y columnas públicas (o privilegios por columna); `to_jsonb(e) - 'actor'` en la exportación | 2c / H13a |
| A16 | `receipt_cleanup_queue` acumula filas procesadas para siempre | `tablas:313-327` | Borrar las procesadas en el job de H08 o documentar que se conservan | H08 (proponer) |
| A17 | `profiles.email` se duplica desde `auth.users` y un INSERT por REST puede traer otro correo | `fase4:188-196` (la rama INSERT de `guard_profile` no fija `email`); `docs/26` seguridad-bd-10 | `guard_profile` fija `email` desde `auth.users` en INSERT | 2c |
| A18 | Comentario de `order_events` nombra 2 eventos; el código escribe 5 | `tablas:310`; `lib/types.ts:194` | `comment on table` en una migración futura; corregir `docs/02` | 2c (parte D) |

### 9.2 Decisiones abiertas del modelo objetivo

| # | Decisión | Opciones y lo que hoy dice el diseño | Estado |
| --- | --- | --- | --- |
| D-1 | **`orders.branch_id` obligatorio** | G02 lo agrega nullable, rellena con la única sucursal y pasa a `not null` en una migración posterior al deploy. Hasta entonces `create_order` pone la sucursal del panel o la «web» | DUDOSO: con más de una sucursal, cuál atiende cada pedido web (G02 lo deja a H15b/H17 o al encendido de la segunda sucursal) |
| D-2 | **Stock único o por sucursal** | Hasta D116 `inventory_items` no tenía sucursal y una venta de cualquier sucursal descontaba del mismo stock | **DECIDIDA (D117, 4-nov):** el stock y el costo promedio van por sucursal (`inventory_stock` y `inventory_movements.branch_id`, migraciones `20261104120000` y `20261104125000`); la receta es una sola para todas; las compras, los ajustes y los mínimos son de una sucursal; el traslado va al costo y solo dentro de la misma entidad legal; el costo de ventas del día va por entidad y por sucursal. Quedan del dueño (D117, «Pendiente»): partir Finanzas, Marketing e Inicio por sucursal y si una receta, el objetivo y el mínimo valen para cada una |
| D-3 | **Tabla de interruptores de módulos** | H14 nombra las claves y `is_module_enabled(key)`, pero no la tabla. Sobre `tenant_id`, la §8 de `docs/21` ya decide que nacen por negocio en H14; la frase de H39a («hoy son globales») quedó vieja | DUDOSO solo el nombre de la tabla: fijarlo en H14 y actualizar la frase de H39a |
| D-4 | **`rate_limits` global o por negocio** | H37a lo deja a decidir; las claves son IP y teléfono | DUDOSO |
| D-5 | **Roles: dos vocabularios** | `docs/13` y H38 hablan de `owner`, `admin`, `marketing`, `cocina`; G03 y `docs/25` §6.2 de dueño/admin, RRHH, contabilidad, encargado de caja, empleado, más roles propios. `profiles.role` sigue con solo `cliente`/`admin` | DUDOSO: unificar en G03 (los de `docs/13` serían roles propios armados con permisos); DR34 pendiente |
| D-6 | **Quién confirmó el cobro** | G03: «cada pedido guarda quién lo creó y quién confirmó el cobro». `created_by` existe desde H11; la segunda columna no tiene nombre | Fijar en G03 (p. ej. junto al trigger de `paid_at` de H06b) |
| D-7 | **`electronic_invoices.order_id` sin cascade** | H25: «borrar un pedido no borra su factura». Con FK `on delete restrict` el admin ya no podría borrar un pedido facturado; sin FK se pierde la integridad | DUDOSO: elegir `restrict` (recomendable: un pedido facturado no se borra, se anula con nota de crédito) |
| D-8 | **Metadatos de la firma: tabla o columnas** | `docs/22` §4.3 regla 3 admite `sri_signing_certificates` o columnas en la configuración; una firma por negocio para H39b | Decidir en H25 |
| D-9 | **`employee_dependents` y `branch_permits`** | G09 y G02 describen las filas sin fijar el nombre de la tabla | Fijar en su migración |
| D-10 | **Cifrado de `staff_members.cedula`, `employees.cedula` y `employee_payroll.bank_account`** | G04/G09 piden enmascarar en pantalla y permiso `hr.sensitive` para el número completo; no dicen si se cifra en reposo | Misma decisión que DR40, extendida a RRHH |
| D-11 | **Plazos PROBABLES de RRHH** (nómina 7 años, expediente +5, médicos +3, bitácora 5) | `docs/25` §5.7: la SPDP dijo que los regulará | El contador y el abogado (`docs/25` §8); `retention_until` queda editable |
| D-12 | **`zone_daily_stats` y vistas materializadas sin RLS** | Regla 2: `revoke select` y lectura por RPC de admin; con H37b deben filtrar por `tenant_id` dentro de la RPC | Anotar en H20/H35 |
| D-13 | **`delivery_zones` compartida entre negocios** | Es dato geográfico abierto de Quito; un negocio en otra ciudad necesitará sus polígonos | DUDOSO: columna `city` o `tenant_id` nullable; no lo dice H15a |
| D-14 | **`module_switches` vs `app_settings`** | Los interruptores de MFA (`admin_mfa_required`, `staff_mfa_required`) parecen claves de `app_settings` (H09); los de módulos, una tabla por negocio (H14) | Dejarlo escrito en H14 para no tener dos mecanismos sin regla |

### 9.3 Lo DUDOSO, en una lista

Interruptores: nombre de la tabla (D-3; que nacen por negocio ya lo decide la §8 de `docs/21`) y si conviven con `app_settings` (D-14) · `rate_limits` global o por negocio (D-4) · dos vocabularios de roles (D-5) · FK de `electronic_invoices.order_id` (D-7) · `delivery_zones` por ciudad o por negocio (D-13) · cifrado en reposo de cédulas y cuentas, en clientes (DR40) y en RRHH (D-10) · separar el hogar de `expenses`/`purchases` antes de G03 (A14, sin fase) · plazos PROBABLES de RRHH y nómina y la fracción del desahucio (D-11, `docs/25` §8) · columnas exactas de `business_profile`, `sri_issuer_settings` y las tablas G: aquí van las que cada fase enumera y los nombres definitivos los fija cada migración.

---

## Verificación (2026-10-10)

Se contrastó todo el documento contra las 13 migraciones de `supabase/migrations/` (leídas en orden), `docs/00` v1.6, `docs/21` §2, §4 y §8, `docs/22` §3.7–§5, `docs/25` §5.7–§7, `docs/26` §2–§6, `lib/types.ts`, `lib/legal.ts` y `lib/order-tracking.ts`. Las citas `archivo:línea` se abrieron una por una. Los 8 diagramas `erDiagram` pasaron una revisión de gramática (sin `<`, `>`, `&` ni entidades HTML; solo paréntesis dentro de comentarios entre comillas, que la sintaxis admite). Lo PROBABLE y lo DUDOSO de las notas sigue igual. `docs/02` **no se editó**; lo desactualizado que se vio ahí va al final de la tabla.

| Dónde | Antes | Después |
| --- | --- | --- |
| §1 P6 | `order_events` la escriben solo los dos triggers | También la escribe directo `anonymize_old_orders` con el evento `anonimizado` (`fase4:823-825`); líneas de la policy y de la tabla ajustadas |
| §1.1 Triggers | única excepción al prefijo: `on_auth_user_created` | También `trg_payment_settings_updated` (sin `_at`, `fase1:148`) |
| §2.1 ERD de hoy | tres FK que admiten NULL dibujadas como `\|\|--o{` | `o\|--o{` para `orders.customer_id`, `purchases.inventory_item_id` y `order_items.menu_item_id`; se aclara que el ERD muestra columnas clave y dónde está la lista completa |
| §2.2 `inventory_items` | «el stock baja solo por `create_order` y `delete_purchase`» | También baja al reactivar un pedido cancelado (`order_status_guard`) y sube al borrar un pedido (`restore_stock_on_delete`); cada movimiento con su línea |
| §2.2 `recipes` | «se escribe solo por `set_recipe`» | La app escribe solo por `set_recipe`; la policy de admin permite escritura directa |
| §2.2 `order_items` | `tablas:265-287` | `tablas:265-285` |
| §3.1 ERD y notas | nombres de columna de `business_profile`, `business_hours`, `retention_runs` y `orders.payment_receipt_path` sin marca; `module_switches` «NO fijado» | Marcados como provisionales; `module_switches` queda provisional y DUDOSO |
| §3.1 nota y §9 D-3, §9.3 | «H14 dice que nacen con `tenant_id`; H39a dice que son globales: contradicción» | La §8 de `docs/21` («Interruptores por negocio desde H14») ya la resuelve a favor de H14; la frase de H39a quedó vieja. Sigue DUDOSO solo el nombre de la tabla |
| §3.2 ERD y nota | `branch_permits` y `cash_registers.is_web` sin marca | Marcados como provisionales (G02 no fija el nombre ni la columna) |
| §3.3 `customer_consents` | sin la versión del texto aceptado | Columna `consent_version`, que H14 y H16 exigen («versión del texto») |
| §3.3 `loyalty_members` | sin `recorded_by` | Columna `recorded_by`, que H16 enumera |
| §3.3 `delivery_drivers`, `delivery_fees` | columnas presentadas como fijas | Provisionales: H17 solo nombra alias, teléfono, activo y tarifa por zona |
| §3.4 `electronic_invoices` | sin `sri_messages` | Columna `sri_messages`, que H25 lista explícitamente |
| §3.6 ERD | `employee_dependents` y `employees.confidentiality_signed` sin marca | Provisionales (G09 describe la fila por carga y el acuerdo de confidencialidad sin fijar tabla ni columna) |
| §4 matriz, 3 filas | `has_permission('a'\|'b')` con una barra dentro del código: rompía las celdas de la tabla | Reescrito con «con `a` o `b`» (markdown válido) |
| §4 `expenses` | una sola fila con contabilidad «—», lo que negaba «Finanzas ✅» de `docs/25` §6.2 | Dos filas: `expenses` del restaurante (contabilidad L) y lo del hogar (contabilidad —) |
| §4 `app_settings`, `business_*`, `module_switches` | empleado, caja, RRHH, contabilidad y plataforma con L directo | Solo por las RPC públicas e `is_module_enabled()`: «Configuración y módulos» es solo del dueño en `docs/25` §6.2 |
| §4 `payment_settings` | caja y contabilidad con L directo | Todos por `get_payment_settings`; editar es Configuración (solo dueño) |
| §4 `rate_limits`, cola, corridas | admin «L» en la cola | admin L/E en la cola (`rls:154-157`), L en `retention_runs` |
| §4 `audit_log` | plataforma L; `service_role` E (`log_audit`) | plataforma —; `log_audit` es interna y la llaman las RPC, no `service_role` (G01, G07) |
| §4 `roles` y afines | contabilidad L | contabilidad L* (su propio rol): `docs/25` §6.2 no le da más |
| §4 `cash_sessions` y afines | empleado — | empleado E* solo con permiso temporal (`docs/25` §6.2) |
| §4 `delivery_drivers` | mezclada con `order_delivery` (empleado L, caja L/E) | Fila propia: solo admin (H17 «RLS solo para el admin»); caja la usa por `dispatch_order` |
| §4 `sri_*` | caja L, contabilidad L | — para ambas: `docs/22` §4.4 solo nombra anon, cliente, admin y `service_role` |
| §4 `employee_sensitive`, `employee_documents` | empleado L* | empleado — (`docs/25` §6.2 y G10: solo dueño y RRHH) |
| §4 nota de funciones de policy | `has_permission` «conserva EXECUTE para anon y authenticated» sin matiz | Se anota que G03 solo nombra `authenticated` (la regla 2 de `docs/21` sí nombra a los dos) |
| §6.1 FK sin índice | «las dos FK» | Cuatro FK cubiertas por una clave: se suman `menu_item_allergens.menu_item_id` y `profiles.id` (PK) |
| §7 `legal_source_snapshots` y afines | «sin plazo» como si lo dijera una fase | «sin plazo escrito en G08 ni H21–H23 (observación de este documento)» |
| §8 fila 25 | H38, H39a, H39b | Se suma H39c (`tenants.plan`, «si cambia el esquema») |
| §9.1 A17 | evidencia `funciones:94-103` (la versión vieja de `handle_new_user`) | `fase4:188-196` (rama INSERT de `guard_profile`, que es donde falta fijar `email`) |

**Sin cambios porque coinciden con las migraciones:** las 9 enumeraciones, las 16 fichas de la §2.2 (columnas, policies por verbo, triggers y líneas), las 35 funciones del catálogo §5.1 con sus grants y revokes (`privilegios:22-36`, `ruc:43-44`, `compras:117-119,177-179,220-222,242-244`), los índices de la §6.1, las anomalías A1–A16 y A18, y las 28 filas del orden de migraciones salvo la 25.

**`docs/02` desactualizado (no se editó):** (1) la sección «Conservación» dice que programar con `pg_cron` «queda para la Fase 5», pero `docs/21` lo pone en H08; (2) `order_events` sigue descrita con dos eventos y «sin datos personales», cuando el código escribe cinco y `note` guarda el nombre del cliente al borrar (`docs/26` seguridad-bd-4 y docs-vs-codigo-25, previstos para H06e y H11); (3) dice que toda función `SECURITY DEFINER` hace `revoke … from public`, pero las seis funciones de trigger no lo hacen (no es un hueco: no se pueden llamar por la API); (4) el trigger `trg_payment_settings_updated` no aparece con su nombre (la fila `trg_*_updated_at` no lo cubre).

**Sigue DUDOSO:** nombre de la tabla de interruptores (D-3) y su convivencia con `app_settings` (D-14); `rate_limits` global o por negocio (D-4); dos vocabularios de roles (D-5, DR34); FK de `electronic_invoices.order_id` (D-7); `delivery_zones` por ciudad o por negocio (D-13); cifrado en reposo de cédulas y cuentas (DR40, D-10); separar el hogar antes de G03 (A14, sin fase); plazos PROBABLES de RRHH (D-11); columnas exactas de `business_profile`, `sri_issuer_settings`, `delivery_*` y las tablas G hasta su migración.
