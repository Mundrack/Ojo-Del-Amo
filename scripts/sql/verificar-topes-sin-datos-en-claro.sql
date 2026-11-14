-- =====================================================================
-- F-184 · Los topes de intentos no guardan el teléfono ni la IP en claro
-- (migración 20261027550000, docs/02 «Conservación») · pruebas como
-- postgres (CI). El bloque va en una transacción que se deshace.
--
-- 1) rate_limit_hit guarda la clave como HMAC (con la llave de Vault
--    rate_limit_hmac_key): ni el teléfono ni la IP quedan en rate_limits, y
--    el tope sigue contando igual.
-- 2) La limpieza ya no depende del azar: la conservación mensual borra lo de
--    más de un día.
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  c_phone constant text := '0999991840';
  v_hit   boolean;
begin
  update public.app_settings set value = 'null'::jsonb where key = 'rate_limits_disabled_until';
  for i in 1..3 loop
    v_hit := public.rate_limit_hit('order_phone_hour', c_phone, 2, 3600);
  end loop;
  if not v_hit then
    raise exception 'FALLA 1: el tercer intento debía pasar el tope de 2';
  end if;
  if exists (select 1 from public.rate_limits where key like '%' || c_phone || '%')
     or not exists (select 1 from public.rate_limits
                     where scope = 'order_phone_hour' and key ~ '^[0-9a-f]{64}$' and hits = 3) then
    raise exception 'FALLA 1: el teléfono no debía quedar en claro y el tope debía contar 3: %',
      (select json_agg(r) from public.rate_limits r where scope = 'order_phone_hour');
  end if;
  raise notice 'OK 1: el tope cuenta igual y guarda la clave como HMAC, sin el teléfono';

  insert into public.rate_limits (scope, key, bucket, hits)
  values ('order_ip_min', 'PRUEBA-F184-vieja', now() - interval '3 days', 1);
  perform public.run_scheduled_retention('manual', 90, 7);
  if exists (select 1 from public.rate_limits where key = 'PRUEBA-F184-vieja') then
    raise exception 'FALLA 2: la conservación mensual debía borrar lo de más de un día';
  end if;
  raise notice 'OK 2: la conservación mensual borra los topes de más de un día';
end $$;
rollback;
