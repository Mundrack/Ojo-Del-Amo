-- =====================================================================
-- Sonda modulos-web-marketing-config-3 · E5, Configuración (plan maestro
-- del 29-oct, §7.8 y S15 de docs/00). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: una cuenta
-- «prueba-config3-…@ci.test» de dueño y un pedido «PRUEBA web …».
--
-- Una sesión del dueño en aal2 pero SIN reautenticación reciente (sin amr):
--   a) encender y apagar la exigencia del código (admin_mfa_required);
--   b) cambiar la cuenta bancaria donde transfieren los clientes;
--   c) poner privacy_version en una fecha futura con set_app_setting y ver
--      qué le pasa al próximo pedido de la web (que manda 2026-10-09).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create temp table sonda_ids (k text primary key, id uuid);
grant all on sonda_ids to authenticated, anon;
insert into sonda_ids values ('owner', gen_random_uuid());
insert into auth.users (id, email)
select id, 'prueba-config3-' || id || '@ci.test' from sonda_ids where k = 'owner';
update public.profiles set role = 'admin' where id = (select id from sonda_ids where k = 'owner');
insert into public.app_settings (key, value)
values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
on conflict (key) do update set value = excluded.value;
create temp table sonda_res (k text primary key, r jsonb);
grant all on sonda_res to authenticated, anon;

select 'antes' as paso,
       (select value from public.app_settings where key = 'admin_mfa_required') as mfa,
       (select count(*) from public.payment_settings) as filas_pago,
       (select updated_at from public.payment_settings where id = 1) as pago_actualizado;

select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
set local role authenticated;
select 'a) exigir el código: encender' as paso, public.set_app_setting('admin_mfa_required', 'true'::jsonb) as r;
select 'a) exigir el código: apagar (aal2, sin reautenticación)' as paso,
       public.set_app_setting('admin_mfa_required', 'false'::jsonb) as r;
select 'b) cuenta bancaria nueva (sin reautenticación)' as paso,
       public.update_payment_settings(jsonb_build_object(
         'bank', 'PRUEBA Banco', 'account_type', 'Ahorros', 'account_number', '0000000001',
         'holder_name', 'PRUEBA Titular', 'show_holder_id', false)) as r;
select 'c) privacy_version futura por la RPC' as paso,
       public.set_app_setting('privacy_version', '"2030-01-01"'::jsonb) as r;
reset role;

select 'despues' as paso,
       (select value from public.app_settings where key = 'privacy_version') as privacy_version,
       (select bank from public.payment_settings where id = 1) = 'PRUEBA Banco' as banco_cambiado,
       (select count(*) from public.audit_log
         where actor = (select id from sonda_ids where k = 'owner')) as filas_bitacora,
       (select string_agg(distinct action, ',') from public.audit_log
         where actor = (select id from sonda_ids where k = 'owner')) as acciones;

-- El próximo pedido de la web, con la versión que hoy manda lib/legal.ts.
select pg_temp.as_user(null);
set local role anon;
insert into sonda_res
select 'c', public.create_order(
  jsonb_build_object(
    'customer_name', 'PRUEBA web versión', 'customer_phone', '0990000000',
    'order_type', 'restaurante', 'payment_method', 'efectivo', 'table_number', 4,
    'billing_type', 'consumidor_final', 'consent_version', '2026-10-09'),
  jsonb_build_array(jsonb_build_object('menu_item_id', '71833653-e32a-4d98-8147-743b931eefa9')));
reset role;
select 'c) pedido de la web tras la versión futura' as paso, r from sonda_res where k = 'c';
