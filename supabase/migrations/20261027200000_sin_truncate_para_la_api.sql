-- F-121 (B9.3, parte 1, docs/41): anon y authenticated conservaban TRUNCATE,
-- REFERENCES, TRIGGER y MAINTAIN en tablas y vistas de public. Supabase los
-- otorga al crear cada tabla (privilegios por defecto de postgres en public)
-- y las migraciones solo quitaban la escritura (INSERT, UPDATE y DELETE).
-- TRUNCATE se salta RLS. Hoy no se pueden usar: PostgREST no tiene TRUNCATE
-- ni crea llaves o disparadores, y esos roles no se conectan directo. Son
-- permisos de más, y se quitan:
--
--   1. de todas las tablas, vistas, vistas materializadas y tablas foráneas
--      de public (menos las que instala una extensión);
--   2. de los privilegios por defecto, para las tablas que postgres cree
--      desde ahora (la regla de docs/00, S12, ya no depende de acordarse).
--
-- No toca datos ni lo que la API usa (SELECT y la escritura que cada tabla ya
-- tenía). MAINTAIN existe desde Postgres 17 (la versión de config.toml): con
-- una versión anterior se revoca lo demás. Idempotente: revocar dos veces no
-- cambia nada. `scripts/verificar-privilegios.mjs` lo vigila desde aquí.

do $$
declare
  v_privs text := case when current_setting('server_version_num')::int >= 170000
                       then 'truncate, references, trigger, maintain'
                       else 'truncate, references, trigger' end;
  v_rel record;
begin
  for v_rel in
    select c.oid::regclass as rel
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p', 'v', 'm', 'f')
       and not exists (select 1 from pg_depend d
                        where d.objid = c.oid and d.deptype = 'e')
  loop
    execute format('revoke %s on table %s from anon, authenticated', v_privs, v_rel.rel);
  end loop;

  execute format(
    'alter default privileges for role postgres in schema public revoke %s on tables from anon, authenticated',
    v_privs);
end $$;
