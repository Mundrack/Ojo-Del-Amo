-- F-226 · Ninguna función de disparador de `public` se ejecuta desde la API
-- (migración 20261027640000). `verificar-privilegios.mjs` deja fuera las de
-- disparador a propósito (no se pueden llamar fuera de su disparador); esta
-- suite cuida para ellas la regla de CLAUDE.md. Que revocar no rompe ningún
-- disparador lo prueba el resto de la suite SQL, donde se disparan todas
-- (`guard_profile`, `restore_stock_on_delete`, `orders_payment_timestamps`…).
-- Pruebas como postgres (CI).
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_abiertas text;
begin
  select string_agg(p.proname, ', ' order by p.proname)
    into v_abiertas
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.prorettype = 'trigger'::regtype
     and (has_function_privilege('anon', p.oid, 'EXECUTE')
          or has_function_privilege('authenticated', p.oid, 'EXECUTE'));
  if v_abiertas is not null then
    raise exception 'FALLA 1: funciones de disparador que la API puede ejecutar: %', v_abiertas;
  end if;
  raise notice 'OK 1: ninguna función de disparador de public se ejecuta como anon ni authenticated';
end $$;
rollback;
