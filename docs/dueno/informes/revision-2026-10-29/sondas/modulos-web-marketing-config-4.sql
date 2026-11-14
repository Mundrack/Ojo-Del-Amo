-- =====================================================================
-- Sonda modulos-web-marketing-config-4 · E5, Marketing frente a Finanzas
-- (plan maestro del 29-oct, §7.6: cifras que deben cuadrar entre módulos).
-- Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: una cuenta
-- «prueba-config4-…@ci.test» de dueño; solo LEE los pedidos de la base.
--
-- Mismo rango (1 al 28 de octubre, hora de Quito):
--   Marketing → Platos (mkt_sales_by_item: created_at, order_items_sold)
--   Finanzas → Platos (finance_dish_margin: order_sale_at, line_kind normal)
--   el lote de la IA (ai_week_input: order_items completos) para la semana
--   del 12-oct (que mira la semana anterior, del 5 al 11-oct), frente a
--   mkt_sales_by_item de esos mismos días.
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create temp table sonda_ids (k text primary key, id uuid);
grant all on sonda_ids to authenticated;
insert into sonda_ids values ('owner', gen_random_uuid());
insert into auth.users (id, email)
select id, 'prueba-config4-' || id || '@ci.test' from sonda_ids where k = 'owner';
update public.profiles set role = 'admin' where id = (select id from sonda_ids where k = 'owner');
create temp table sonda_res (k text primary key, r jsonb);
grant all on sonda_res to authenticated;

select pg_temp.as_user((select id from sonda_ids where k = 'owner'));
set local role authenticated;
insert into sonda_res values
  ('mkt_oct', public.mkt_sales_by_item('2026-10-01', '2026-10-28', '{}'::jsonb)),
  ('fin_oct', public.finance_dish_margin('2026-10-01'::date, '2026-10-28'::date)),
  ('mkt_w12', public.mkt_sales_by_item('2026-10-05', '2026-10-11', '{}'::jsonb)); -- ai_week_input(12-oct) mira del 5 al 11
reset role;
-- ai_week_input es interna (service_role): como postgres, la misma semana.
insert into sonda_res values ('ai_w12', public.ai_week_input('2026-10-12'::date));

select 'Octubre 1-28' as paso,
       (select r->>'ok' from sonda_res where k = 'mkt_oct') as mkt_ok,
       (select sum((e->>'units')::int) from sonda_res, jsonb_array_elements(r->'data') e where k = 'mkt_oct') as mkt_unidades,
       (select sum((e->>'revenue')::numeric) from sonda_res, jsonb_array_elements(r->'data') e where k = 'mkt_oct') as mkt_ventas,
       (select r->>'ok' from sonda_res where k = 'fin_oct') as fin_ok,
       (select sum((e->>'units')::int) from sonda_res, jsonb_array_elements(coalesce(r->'data'->'dishes', r->'data', r->'rows')) e where k = 'fin_oct') as fin_unidades,
       (select sum((e->>'revenue')::numeric) from sonda_res, jsonb_array_elements(coalesce(r->'data'->'dishes', r->'data', r->'rows')) e where k = 'fin_oct') as fin_ventas;
select 'Forma de finance_dish_margin' as paso, left((select r::text from sonda_res where k = 'fin_oct'), 300) as muestra;

select 'Lote del 12-oct (ventas del 5 al 11-oct)' as paso,
       (select sum((e->>'units')::int) from sonda_res, jsonb_array_elements(r->'data') e where k = 'mkt_w12') as mkt_unidades,
       (select sum((e->>'units')::int) from sonda_res, jsonb_array_elements(r->'sales') e where k = 'ai_w12') as ia_unidades,
       (select sum((e->>'revenue')::numeric) from sonda_res, jsonb_array_elements(r->'data') e where k = 'mkt_w12') as mkt_ventas,
       (select sum((e->>'revenue')::numeric) from sonda_res, jsonb_array_elements(r->'sales') e where k = 'ai_w12') as ia_ventas;
