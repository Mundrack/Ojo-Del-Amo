-- Las funciones de disparador no se ejecutan desde la API (F-226).
--
-- Doce funciones de disparador de `public` conservaban el EXECUTE que
-- Supabase da por defecto a `anon` y `authenticated` (lo encontró la revisión
-- de la arquitectura para la tesis, `docs/46` §8). Era inofensivo, porque
-- Postgres no deja llamar una función de disparador fuera de su disparador,
-- pero va contra la regla de CLAUDE.md: una función interna se revoca
-- también a `anon` y `authenticated`. Revocar no cambia nada al dispararse:
-- Postgres revisa el EXECUTE al crear el disparador, no cuando corre (las
-- otras 73 funciones de disparador ya estaban revocadas, `orders_action_guard`
-- entre ellas, y siguen corriendo para quien edita por la API).
--
-- Idempotente: revocar dos veces no hace nada. Prueba:
-- `scripts/sql/verificar-disparadores-sin-api.sql`.

do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as firma
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prorettype = 'trigger'::regtype
       and (has_function_privilege('anon', p.oid, 'EXECUTE')
            or has_function_privilege('authenticated', p.oid, 'EXECUTE'))
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.firma);
  end loop;
end $$;
