-- =====================================================================
--  04 · Triggers, Storage y Realtime
-- =====================================================================

-- ---------------------------------------------------------------- updated_at
drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

drop trigger if exists trg_menu_items_updated_at on public.menu_items;
create trigger trg_menu_items_updated_at
  before update on public.menu_items
  for each row execute function public.set_updated_at();

drop trigger if exists trg_inventory_updated_at on public.inventory_items;
create trigger trg_inventory_updated_at
  before update on public.inventory_items
  for each row execute function public.set_updated_at();

drop trigger if exists trg_expenses_updated_at on public.expenses;
create trigger trg_expenses_updated_at
  before update on public.expenses
  for each row execute function public.set_updated_at();

-- ------------------------------------------------------------- auth → perfil
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ------------------------------------------------------- guardián de perfil
drop trigger if exists trg_guard_profile on public.profiles;
create trigger trg_guard_profile
  before insert or update on public.profiles
  for each row execute function public.guard_profile();

-- ----------------------------------------------------- pedidos: estados y stock
drop trigger if exists trg_order_status_guard on public.orders;
create trigger trg_order_status_guard
  before update of status on public.orders
  for each row execute function public.order_status_guard();

drop trigger if exists trg_restore_stock_on_delete on public.orders;
create trigger trg_restore_stock_on_delete
  before delete on public.orders
  for each row execute function public.restore_stock_on_delete();

drop trigger if exists trg_log_order_event on public.orders;
create trigger trg_log_order_event
  after insert or update of status, payment_status on public.orders
  for each row execute function public.log_order_event();

-- ---------------------------------------------------------------- Storage
-- Bucket de comprobantes de transferencia.
--   RIESGO ACEPTADO TEMPORALMENTE: el bucket es público porque el panel lee
--   los comprobantes por URL pública (CheckoutSheet/OrderCard). Pasar a
--   privado + URLs firmadas está en el plan de correcciones (requiere cambio
--   de código). Mientras tanto, la subida se restringe a la forma exacta de
--   ruta que genera la app, para evitar que el bucket se use como disco libre.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-receipts', 'payment-receipts', true, 5242880,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "receipts_insert_anyone" on storage.objects;
create policy "receipts_insert_anyone" on storage.objects
  for insert to anon, authenticated
  with check (
    bucket_id = 'payment-receipts'
    and name ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$'
  );

-- OJO: en un bucket público, LEER un objeto por su URL (/object/public/...)
-- no pasa por RLS, pero LISTAR el bucket sí ejecuta un SELECT sobre
-- storage.objects. Dar SELECT a anon permitiría enumerar todos los
-- comprobantes con la anon key. Solo el admin puede listar.
drop policy if exists "receipts_select_anyone" on storage.objects;
drop policy if exists "receipts_select_admin" on storage.objects;
create policy "receipts_select_admin" on storage.objects
  for select to authenticated
  using (bucket_id = 'payment-receipts' and (select public.is_admin()));

-- Sin policies de update/delete para el público: nadie sobrescribe ni borra
-- comprobantes ajenos. Solo el admin puede eliminarlos (retención, LOPDP).
drop policy if exists "receipts_delete_admin" on storage.objects;
create policy "receipts_delete_admin" on storage.objects
  for delete to authenticated
  using (bucket_id = 'payment-receipts' and (select public.is_admin()));

-- ------------------------------------------------- auditoría del borrado
drop trigger if exists trg_log_order_delete on public.orders;
create trigger trg_log_order_delete
  after delete on public.orders
  for each row execute function public.log_order_delete();

-- --------------------------------------------------------------- Realtime
-- `orders` y `order_items`: components/RealtimeOrders.tsx suscribe AMBAS
-- tablas en el mismo canal, y Realtime rechaza el canal completo si una de
-- ellas no está publicada. Cuando el panel deje de escuchar order_items se
-- podrá retirar de la publicación (y no antes).
do $$
declare t text;
begin
  foreach t in array array['orders', 'order_items'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
exception when undefined_object then
  raise warning 'La publicación supabase_realtime no existe todavía';
end $$;
