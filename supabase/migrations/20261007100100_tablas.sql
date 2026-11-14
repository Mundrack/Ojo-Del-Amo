-- =====================================================================
--  01 · Tablas, restricciones e índices
--
--  Reglas de diseño aplicadas aquí:
--    · Toda columna de texto que escribe el público tiene longitud máxima
--      (evita pedidos de varios MB y abusos de almacenamiento).
--    · Toda cantidad o monto tiene CHECK de rango (nunca negativos).
--    · Toda clave foránea tiene índice (borrados y cascadas sin seq scan).
--    · Los precios y nombres de los pedidos se CONGELAN en order_items:
--      si mañana cambia la carta, el pedido histórico no cambia.
--    · Escala numérica unificada: cantidades de inventario y recetas en
--      numeric(12,3), para que descontar y devolver stock no acumule
--      errores de redondeo.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Helpers que necesitan los CHECK de más abajo (por eso van antes)
-- ---------------------------------------------------------------------
-- Host público del proyecto Supabase. ÚNICO lugar donde se escribe: si se
-- cambia de proyecto, se actualiza aquí.
create or replace function public.app_storage_host()
returns text language sql immutable as $$
  select 'https://ewsjwcqnklixhgfstrix.supabase.co'
$$;

-- ¿Es una URL pública de comprobante de ESTE proyecto, con la forma exacta
-- de ruta que genera la app? Evita que un pedido enlace a un sitio ajeno
-- que el admin abriría con confianza.
create or replace function public.is_receipt_url(p text)
returns boolean language sql immutable as $$
  select p is not null
     and char_length(p) <= 500
     and starts_with(p, public.app_storage_host() || '/storage/v1/object/public/payment-receipts/')
     and substr(p, char_length(public.app_storage_host() || '/storage/v1/object/public/payment-receipts/') + 1)
         ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$'
$$;

-- Ruta del objeto dentro del bucket a partir de la URL pública (o NULL).
create or replace function public.receipt_path(p text)
returns text language sql immutable as $$
  select case when public.is_receipt_url(p)
    then substr(p, char_length(public.app_storage_host() || '/storage/v1/object/public/payment-receipts/') + 1)
  end
$$;

-- ---------------------------------------------------------------------
-- profiles · extiende auth.users con datos del negocio y el rol
-- ---------------------------------------------------------------------
create table if not exists public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  email      text,
  full_name  text,
  phone      text,
  cedula     text,
  role       public.profile_role not null default 'cliente',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_email_len    check (email is null or char_length(email) <= 254),
  constraint profiles_name_len     check (full_name is null or char_length(full_name) <= 120),
  constraint profiles_phone_len    check (phone is null or char_length(phone) <= 30),
  constraint profiles_cedula_fmt   check (cedula is null or cedula ~ '^[0-9]{10}([0-9]{3})?$')
);

-- Un correo no puede pertenecer a dos perfiles (impide suplantar al admin
-- editando el propio email).
create unique index if not exists profiles_email_key
  on public.profiles (lower(email)) where email is not null;

comment on table public.profiles is 'Perfil de negocio de cada usuario de auth.users. El rol vive aquí.';
comment on column public.profiles.cedula is 'Cédula (10 dígitos) o RUC (13). Dato personal: solo lo ve su dueño y el admin.';

-- ---------------------------------------------------------------------
-- menu_categories · catálogo normalizado de categorías de la carta
-- ---------------------------------------------------------------------
create table if not exists public.menu_categories (
  key        text primary key,
  label      text not null,
  sort_order integer not null default 0,
  constraint menu_categories_key_fmt check (key ~ '^[a-z_]{3,40}$'),
  constraint menu_categories_label_len check (char_length(label) between 1 and 80)
);

comment on table public.menu_categories is 'Categorías de la carta. menu_items.category referencia esta tabla.';

-- ---------------------------------------------------------------------
-- menu_items · la carta
-- ---------------------------------------------------------------------
create table if not exists public.menu_items (
  id                uuid primary key default gen_random_uuid(),
  name              text not null,
  category          text not null references public.menu_categories(key) on update cascade,
  description       text,
  price             numeric(10,2),
  variants          jsonb,
  combo_extra_price numeric(10,2),
  combo_description text,
  weight_grams      integer,
  availability_note text,
  image_url         text,
  target_batch      integer not null default 0,
  is_active         boolean not null default true,
  is_alcohol        boolean not null default false,
  sort_order        integer not null default 0,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint menu_items_name_len      check (char_length(name) between 1 and 120),
  constraint menu_items_desc_len      check (description is null or char_length(description) <= 600),
  constraint menu_items_note_len      check (availability_note is null or char_length(availability_note) <= 160),
  constraint menu_items_image_len     check (image_url is null or char_length(image_url) <= 500),
  constraint menu_items_price_pos     check (price is null or price >= 0),
  constraint menu_items_combo_pos     check (combo_extra_price is null or combo_extra_price >= 0),
  constraint menu_items_weight_pos    check (weight_grams is null or weight_grams > 0),
  constraint menu_items_target_pos    check (target_batch >= 0),
  -- Un plato tiene precio fijo O variantes con precio, nunca ninguno de los dos.
  constraint menu_items_price_or_variants check (
    price is not null
    or (variants is not null and jsonb_typeof(variants) = 'array' and jsonb_array_length(variants) > 0)
  ),
  constraint menu_items_category_name_key unique (category, name)
);

create index if not exists menu_items_sort_idx   on public.menu_items (sort_order);
create index if not exists menu_items_active_idx on public.menu_items (is_active);

comment on column public.menu_items.variants is 'Lista [{key,label,price}] (Normal/Doble/Triple). Si existe, price es NULL. Candidata a normalizar en una tabla cuando la carta lo requiera.';
comment on column public.menu_items.is_alcohol is 'Bebida alcohólica: la web debe mostrar aviso de venta solo a mayores de 18.';

-- ---------------------------------------------------------------------
-- menu_item_allergens · alérgenos declarados por plato (N:M normalizado)
-- ---------------------------------------------------------------------
create table if not exists public.menu_item_allergens (
  menu_item_id uuid not null references public.menu_items(id) on delete cascade,
  allergen     public.allergen not null,
  primary key (menu_item_id, allergen)
);

-- ---------------------------------------------------------------------
-- inventory_items · materia prima
-- ---------------------------------------------------------------------
create table if not exists public.inventory_items (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  unit         text not null default 'unidad',
  quantity     numeric(12,3) not null default 0,
  min_quantity numeric(12,3),
  category     text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint inventory_name_len     check (char_length(name) between 1 and 120),
  constraint inventory_unit_len     check (char_length(unit) between 1 and 20),
  constraint inventory_category_len check (category is null or char_length(category) <= 60),
  constraint inventory_quantity_non_negative check (quantity >= 0),
  constraint inventory_min_non_negative      check (min_quantity is null or min_quantity >= 0)
);

-- El autocompletado de compras busca por nombre exacto: debe ser único.
create unique index if not exists inventory_items_name_key on public.inventory_items (name);
create index if not exists inventory_items_category_idx on public.inventory_items (category);

-- ---------------------------------------------------------------------
-- recipes · qué ingredientes consume UNA unidad de cada plato
-- ---------------------------------------------------------------------
create table if not exists public.recipes (
  id                uuid primary key default gen_random_uuid(),
  menu_item_id      uuid not null references public.menu_items(id) on delete cascade,
  inventory_item_id uuid not null references public.inventory_items(id) on delete cascade,
  quantity_needed   numeric(12,3) not null,
  created_at        timestamptz not null default now(),
  constraint recipes_qty_pos check (quantity_needed > 0),
  constraint recipes_pair_key unique (menu_item_id, inventory_item_id)
);

create index if not exists recipes_inventory_item_idx on public.recipes (inventory_item_id);

comment on table public.recipes is 'Un plato SIN filas aquí no tiene control de stock y se vende sin límite (decisión D3).';

-- ---------------------------------------------------------------------
-- purchases · compras de materia prima (gasto de stock)
-- ---------------------------------------------------------------------
create table if not exists public.purchases (
  id                uuid primary key default gen_random_uuid(),
  item_name         text not null,
  inventory_item_id uuid references public.inventory_items(id) on delete set null,
  quantity          numeric(12,3) not null,
  unit              text not null default 'unidad',
  unit_price        numeric(12,4) not null default 0,
  total             numeric(12,2) generated always as (round(quantity * unit_price, 2)) stored,
  purchased_at      timestamptz not null default now(),
  notes             text,
  created_at        timestamptz not null default now(),
  constraint purchases_name_len  check (char_length(item_name) between 1 and 120),
  constraint purchases_unit_len  check (char_length(unit) between 1 and 20),
  constraint purchases_notes_len check (notes is null or char_length(notes) <= 500),
  constraint purchases_qty_pos   check (quantity > 0),
  constraint purchases_price_pos check (unit_price >= 0)
);

create index if not exists purchases_purchased_at_idx   on public.purchases (purchased_at desc);
create index if not exists purchases_inventory_item_idx on public.purchases (inventory_item_id);

comment on column public.purchases.total is 'Columna GENERADA: nunca se inserta ni se actualiza a mano.';

-- ---------------------------------------------------------------------
-- orders · el pedido (cocina y pago son estados independientes)
-- ---------------------------------------------------------------------
create table if not exists public.orders (
  id                   uuid primary key default gen_random_uuid(),
  customer_name        text not null,
  customer_phone       text,
  customer_id          uuid references auth.users(id) on delete set null,
  order_type           public.order_type not null default 'restaurante',
  status               public.order_status not null default 'nueva',
  payment_status       public.payment_status not null default 'pendiente',
  payment_method       public.payment_method not null default 'pendiente',
  subtotal             numeric(10,2) not null default 0,
  total                numeric(10,2) not null default 0,
  notes                text,
  reservation_at       timestamptz,
  people_count         integer,
  table_number         smallint,
  address              text,
  delivery_reference   text,
  delivery_distance_km numeric(6,2),
  delivery_fee         numeric(10,2) not null default 0,
  paid_at              timestamptz,
  billing_type         public.billing_type not null default 'consumidor_final',
  billing_name         text,
  billing_id           text,
  billing_email        text,
  billing_address      text,
  payment_verified_at  timestamptz,
  payment_receipt_url  text,
  stock_consumed       jsonb,
  stock_restored_at    timestamptz,
  created_at           timestamptz not null default now(),
  constraint orders_name_len        check (char_length(customer_name) between 1 and 120),
  constraint orders_phone_len       check (customer_phone is null or char_length(customer_phone) <= 30),
  constraint orders_notes_len       check (notes is null or char_length(notes) <= 500),
  constraint orders_address_len     check (address is null or char_length(address) <= 300),
  constraint orders_reference_len   check (delivery_reference is null or char_length(delivery_reference) <= 300),
  constraint orders_billing_name_len    check (billing_name is null or char_length(billing_name) <= 120),
  constraint orders_billing_id_fmt      check (billing_id is null or billing_id ~ '^[0-9]{10}([0-9]{3})?$'),
  constraint orders_billing_email_len   check (billing_email is null or char_length(billing_email) <= 254),
  constraint orders_billing_address_len check (billing_address is null or char_length(billing_address) <= 300),
  constraint orders_receipt_url_fmt     check (payment_receipt_url is null or public.is_receipt_url(payment_receipt_url)),
  constraint orders_amounts_pos     check (subtotal >= 0 and total >= 0 and delivery_fee >= 0),
  constraint orders_table_range     check (table_number is null or table_number between 1 and 9),
  constraint orders_people_range    check (people_count is null or people_count between 1 and 50),
  constraint orders_distance_pos    check (delivery_distance_km is null or delivery_distance_km >= 0),
  -- Una reserva siempre tiene fecha; los demás tipos no la usan.
  constraint orders_reservation_required check (order_type <> 'reserva' or reservation_at is not null)
);

create index if not exists orders_created_at_idx      on public.orders (created_at desc);
create index if not exists orders_customer_idx        on public.orders (customer_id);
create index if not exists orders_status_created_idx  on public.orders (status, created_at desc);
create index if not exists orders_payment_status_idx  on public.orders (payment_status);

comment on column public.orders.stock_consumed is 'Snapshot {inventory_item_id: cantidad} descontado al crear. Se usa para devolver stock al cancelar o borrar, y para volver a reservarlo si se reactiva.';
comment on column public.orders.stock_restored_at is 'Cuándo se devolvió el stock del snapshot (NULL = sigue descontado). Evita devolverlo dos veces.';

-- ---------------------------------------------------------------------
-- order_items · líneas del pedido con precio CONGELADO
-- ---------------------------------------------------------------------
create table if not exists public.order_items (
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null references public.orders(id) on delete cascade,
  menu_item_id  uuid references public.menu_items(id) on delete set null,
  name          text not null,
  variant_label text,
  quantity      integer not null default 1,
  unit_price    numeric(10,2) not null default 0,
  subtotal      numeric(10,2) not null default 0,
  combo         boolean not null default false,
  notes         text,
  created_at    timestamptz not null default now(),
  constraint order_items_name_len    check (char_length(name) between 1 and 140),
  constraint order_items_variant_len check (variant_label is null or char_length(variant_label) <= 40),
  constraint order_items_notes_len   check (notes is null or char_length(notes) <= 300),
  constraint order_items_qty_range   check (quantity between 1 and 99),
  constraint order_items_amounts_pos check (unit_price >= 0 and subtotal >= 0)
);

create index if not exists order_items_order_idx     on public.order_items (order_id);
create index if not exists order_items_menu_item_idx on public.order_items (menu_item_id);

-- ---------------------------------------------------------------------
-- order_events · pista de auditoría: quién cambió qué y cuándo
-- ---------------------------------------------------------------------
-- Sin clave foránea a propósito: la pista debe SOBREVIVIR al borrado del
-- pedido (y registrar ese borrado). Un FK con cascade la destruiría junto
-- con la fila auditada.
create table if not exists public.order_events (
  id           bigint generated always as identity primary key,
  order_id     uuid not null,
  at           timestamptz not null default now(),
  actor        uuid,
  event        text not null,
  from_status  public.order_status,
  to_status    public.order_status,
  from_payment public.payment_status,
  to_payment   public.payment_status,
  note         text,
  constraint order_events_event_len check (char_length(event) between 1 and 40),
  constraint order_events_note_len  check (note is null or char_length(note) <= 300)
);

create index if not exists order_events_order_idx on public.order_events (order_id, at);

comment on table public.order_events is 'Historial inmutable de cambios de estado y pago de cada pedido. Lo escribe un trigger; nadie lo edita.';

-- ---------------------------------------------------------------------
-- receipt_cleanup_queue · comprobantes pendientes de borrar del bucket
--   Supabase no permite borrar objetos de Storage desde SQL (trigger
--   storage.protect_delete): cuando un cliente elimina su cuenta, el
--   comprobante se desvincula del pedido y su ruta queda aquí para que el
--   admin (o un job) lo borre por la API de Storage.
-- ---------------------------------------------------------------------
create table if not exists public.receipt_cleanup_queue (
  id           bigint generated always as identity primary key,
  path         text not null unique,
  reason       text not null default 'delete_my_account',
  requested_at timestamptz not null default now(),
  processed_at timestamptz,
  constraint receipt_cleanup_path_len check (char_length(path) between 1 and 200),
  constraint receipt_cleanup_reason_len check (char_length(reason) <= 60)
);

-- ---------------------------------------------------------------------
-- expenses · gastos recurrentes y únicos (restaurante / hogar)
-- ---------------------------------------------------------------------
create table if not exists public.expenses (
  id         uuid primary key default gen_random_uuid(),
  scope      public.expense_scope not null,
  name       text not null,
  amount     numeric(10,2) not null default 0,
  frequency  public.expense_frequency not null default 'unico',
  start_date date not null default current_date,
  end_date   date,
  bill_day   smallint,
  notes      text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint expenses_name_len   check (char_length(name) between 1 and 120),
  constraint expenses_notes_len  check (notes is null or char_length(notes) <= 500),
  constraint expenses_amount_pos check (amount >= 0),
  constraint expenses_bill_day_range check (bill_day is null or bill_day between 1 and 31),
  constraint expenses_dates_order    check (end_date is null or end_date >= start_date)
);

create index if not exists expenses_scope_idx on public.expenses (scope);
create index if not exists expenses_start_idx on public.expenses (start_date);

comment on column public.expenses.bill_day is 'Día de pago fijo (1-31). Si viene, el gasto cae 100% ese día; si es NULL, se prorratea por los días reales del período.';
