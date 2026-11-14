-- =====================================================================
-- Sonda modulos-web-marketing-config-2 · E5, web pública (plan maestro del
-- 29-oct, §7.7, W2 y W4). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: dos pedidos del
-- público «PRUEBA web …» con el teléfono 0990000000, creados aquí.
--
--   W2) create_order con consent_version de una versión que no existe
--       (2999-12-31): ¿lo acepta? ¿qué guarda en orders.consent_version?
--   W4) a domicilio con module_mapa apagado (como en la base del dueño) y
--       los tramos de tarifa cargados: ¿cobra envío? ¿con qué origen?
-- =====================================================================

create or replace function pg_temp.as_public() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
-- Sin límites de intentos dentro de la sonda (como las suites de scripts/sql).
insert into public.app_settings (key, value)
values ('rate_limits_disabled_until', to_jsonb((now() + interval '1 hour')::text))
on conflict (key) do update set value = excluded.value;

select 'estado' as paso,
       public.is_module_enabled('module_mapa') as mapa,
       (select value from public.app_settings where key = 'delivery_fee_tiers') as tramos,
       (select value #>> '{}' from public.app_settings where key = 'privacy_version') as version_vigente;

create temp table sonda_res (k text primary key, r jsonb);
grant all on sonda_res to anon;

-- ---------- W2: una versión del futuro ----------
select pg_temp.as_public();
set local role anon;
insert into sonda_res
select 'w2', public.create_order(
  jsonb_build_object(
    'customer_name', 'PRUEBA web consentimiento', 'customer_phone', '0990000000',
    'order_type', 'restaurante', 'payment_method', 'efectivo', 'table_number', 4,
    'billing_type', 'consumidor_final', 'consent_version', '2999-12-31'),
  jsonb_build_array(jsonb_build_object('menu_item_id', '71833653-e32a-4d98-8147-743b931eefa9')));
reset role;
select 'W2 respuesta' as paso, r from sonda_res where k = 'w2';
select 'W2 guardado' as paso, o.consent_version, o.consent_at is not null as con_fecha
  from public.orders o where o.id = public.try_uuid((select r->>'order_id' from sonda_res where k = 'w2'));

-- ---------- W4: domicilio sin mapa ----------
select pg_temp.as_public();
set local role anon;
insert into sonda_res
select 'w4', public.create_order(
  jsonb_build_object(
    'customer_name', 'PRUEBA web domicilio', 'customer_phone', '0990000000',
    'order_type', 'domicilio', 'payment_method', 'transferencia',
    'address', 'PRUEBA calle sin número', 'billing_type', 'consumidor_final',
    -- La vigente de la base del dueño (paso «estado»); anon no lee app_settings.
    'consent_version', '2026-10-09',
    'location', jsonb_build_object('lat', -0.18, 'lng', -78.48, 'source', 'pin')),
  jsonb_build_array(jsonb_build_object('menu_item_id', '71833653-e32a-4d98-8147-743b931eefa9')));
reset role;
select 'W4 respuesta' as paso, r from sonda_res where k = 'w4';
select 'W4 guardado' as paso, o.subtotal, o.delivery_fee, o.delivery_fee_source, o.total,
       o.receipt_deadline_at is not null as con_plazo_captura
  from public.orders o where o.id = public.try_uuid((select r->>'order_id' from sonda_res where k = 'w4'));
