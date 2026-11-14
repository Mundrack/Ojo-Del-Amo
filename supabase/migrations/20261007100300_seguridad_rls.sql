-- =====================================================================
--  03 · Seguridad: Row Level Security en TODAS las tablas
--
--  Modelo de acceso:
--    anon (sin sesión) ......... lee la carta; crea pedidos SOLO vía create_order
--    cliente autenticado ....... lo anterior + lee/edita su perfil y lee sus pedidos
--    admin ..................... todo
--
--  Patrón de las policies: `(select auth.uid())` y `(select public.is_admin())`
--  en vez de la llamada directa, para que Postgres las evalúe una vez por
--  consulta y no una vez por fila.
--
--  El público NO tiene policy de INSERT en orders/order_items: la única
--  puerta es la RPC create_order, que valida y recalcula todo.
-- =====================================================================

alter table public.profiles            enable row level security;
alter table public.menu_categories     enable row level security;
alter table public.menu_items          enable row level security;
alter table public.menu_item_allergens enable row level security;
alter table public.inventory_items     enable row level security;
alter table public.recipes             enable row level security;
alter table public.purchases           enable row level security;
alter table public.orders              enable row level security;
alter table public.order_items         enable row level security;
alter table public.order_events        enable row level security;
alter table public.expenses            enable row level security;

-- ---------------------------------------------------------------- profiles
drop policy if exists "profiles_select_own_or_admin" on public.profiles;
create policy "profiles_select_own_or_admin" on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()));

-- El rol lo vigila el trigger guard_profile (RLS no filtra columnas).
drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "profiles_update_own_or_admin" on public.profiles;
create policy "profiles_update_own_or_admin" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()))
  with check (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "profiles_delete_admin" on public.profiles;
create policy "profiles_delete_admin" on public.profiles
  for delete to authenticated using ((select public.is_admin()));

-- --------------------------------------------------------- menu_categories
drop policy if exists "menu_categories_select_public" on public.menu_categories;
create policy "menu_categories_select_public" on public.menu_categories
  for select to anon, authenticated using (true);

drop policy if exists "menu_categories_admin_write" on public.menu_categories;
create policy "menu_categories_admin_write" on public.menu_categories
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- -------------------------------------------------------------- menu_items
-- El público solo ve platos activos; el admin ve todos por su propia policy.
drop policy if exists "menu_items_select_public" on public.menu_items;
create policy "menu_items_select_public" on public.menu_items
  for select to anon, authenticated using (is_active);

drop policy if exists "menu_items_admin_all" on public.menu_items;
create policy "menu_items_admin_all" on public.menu_items
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- ------------------------------------------------------ menu_item_allergens
drop policy if exists "allergens_select_public" on public.menu_item_allergens;
create policy "allergens_select_public" on public.menu_item_allergens
  for select to anon, authenticated using (true);

drop policy if exists "allergens_admin_write" on public.menu_item_allergens;
create policy "allergens_admin_write" on public.menu_item_allergens
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- ------------------------------------------- inventario, recetas, compras
drop policy if exists "inventory_admin_all" on public.inventory_items;
create policy "inventory_admin_all" on public.inventory_items
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

drop policy if exists "recipes_admin_all" on public.recipes;
create policy "recipes_admin_all" on public.recipes
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

drop policy if exists "purchases_admin_all" on public.purchases;
create policy "purchases_admin_all" on public.purchases
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- ------------------------------------------------------------------ orders
drop policy if exists "orders_select_own_or_admin" on public.orders;
create policy "orders_select_own_or_admin" on public.orders
  for select to authenticated
  using (customer_id = (select auth.uid()) or (select public.is_admin()));

-- Sin policy de insert para el público: solo create_order (SECURITY DEFINER).
drop policy if exists "orders_insert_admin" on public.orders;
create policy "orders_insert_admin" on public.orders
  for insert to authenticated with check ((select public.is_admin()));

drop policy if exists "orders_update_admin" on public.orders;
create policy "orders_update_admin" on public.orders
  for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

drop policy if exists "orders_delete_admin" on public.orders;
create policy "orders_delete_admin" on public.orders
  for delete to authenticated using ((select public.is_admin()));

-- ------------------------------------------------------------- order_items
drop policy if exists "order_items_select_own_or_admin" on public.order_items;
create policy "order_items_select_own_or_admin" on public.order_items
  for select to authenticated
  using (
    (select public.is_admin())
    or exists (
      select 1 from public.orders o
      where o.id = order_items.order_id and o.customer_id = (select auth.uid())
    )
  );

drop policy if exists "order_items_insert_admin" on public.order_items;
create policy "order_items_insert_admin" on public.order_items
  for insert to authenticated with check ((select public.is_admin()));

drop policy if exists "order_items_update_admin" on public.order_items;
create policy "order_items_update_admin" on public.order_items
  for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

drop policy if exists "order_items_delete_admin" on public.order_items;
create policy "order_items_delete_admin" on public.order_items
  for delete to authenticated using ((select public.is_admin()));

-- ------------------------------------------------------------ order_events
-- Solo lectura para el admin; nadie escribe directo (lo hace el trigger).
drop policy if exists "order_events_select_admin" on public.order_events;
create policy "order_events_select_admin" on public.order_events
  for select to authenticated using ((select public.is_admin()));

-- ------------------------------------------------- receipt_cleanup_queue
-- La escribe delete_my_account (SECURITY DEFINER); solo el admin la lee y
-- la procesa.
alter table public.receipt_cleanup_queue enable row level security;

drop policy if exists "receipt_cleanup_admin_all" on public.receipt_cleanup_queue;
create policy "receipt_cleanup_admin_all" on public.receipt_cleanup_queue
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- ---------------------------------------------------------------- expenses
drop policy if exists "expenses_admin_all" on public.expenses;
create policy "expenses_admin_all" on public.expenses
  for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
