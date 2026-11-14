-- =====================================================================
-- Relleno de una sola vez (D96): un teléfono de prueba por cliente
-- sembrado, para una base sembrada ANTES del lote 2b (el sembrador de
-- entonces les ponía a todos el mismo). Idempotente: solo toca pedidos
-- sembrados (client_ref de300000-d3a0-4000-9000-…) que aún tienen el
-- teléfono de ceros.
-- Aplicado en la base local del dueño el 3-nov-2026, con el respaldo
-- herramientas-claude/respaldos-local/2026-11-03-1458 antes: NO se corre
-- otra vez. Solo local (R6: el sembrador no existe en producción); nunca
-- contra producción. Desde el lote 2b el sembrador lo hace al sembrar y
-- `npm run demo:operacion -- --rehacer` no lo necesita (docs/08). Lo que
-- sigue es la copia textual de lo que se aplicó.
-- =====================================================================
-- 3-nov: el sembrador pone el mismo teléfono de prueba (0900000000) a todos
-- sus pedidos con teléfono, así que Marketing → Sectores y Clientes los
-- cuentan como UNA persona (la regla de privacidad del mapa pide 3 personas
-- por sector y oculta casi todo). Aquí cada cliente sembrado (por su nombre
-- «PRUEBA · …») recibe su propio número de prueba 0900002NNN. Solo pedidos
-- sembrados (client_ref de300000-d3a0-4000-9000-…) que aún tienen ese número.
-- Respaldo antes: herramientas-claude/respaldos-local/2026-11-03-1458.
\set ON_ERROR_STOP on
begin;
with nombres as (
  select customer_name, dense_rank() over (order by customer_name) as n
    from (select distinct customer_name from public.orders
           where client_ref::text like 'de300000-d3a0-4000-9000-%'
             and customer_phone = '0900000000') x
)
update public.orders o
   set customer_phone = '0900002' || lpad(nm.n::text, 3, '0')
  from nombres nm
 where o.client_ref::text like 'de300000-d3a0-4000-9000-%'
   and o.customer_phone = '0900000000'
   and o.customer_name is not distinct from nm.customer_name;

select count(distinct customer_phone) as telefonos, count(*) as pedidos
  from public.orders
 where client_ref::text like 'de300000-d3a0-4000-9000-%' and customer_phone is not null;
select count(*) as quedan_con_el_mismo from public.orders where customer_phone = '0900000000';
commit;
