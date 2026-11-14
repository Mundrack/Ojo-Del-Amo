-- =====================================================================
-- Sonda modulos-transversal-2 · E5, grupo «Buenas prácticas, código muerto,
-- seguridad y cobertura» (plan maestro del 29-oct, §11 E9). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Qué mide: qué ve por la API (con la RLS de verdad) alguien de afuera en
-- CADA tabla y vista de public:
--   · anon (la web sin sesión);
--   · un cliente con cuenta recién creada (authenticated, sin rol del panel,
--     sin pedidos propios).
-- Para cada relación imprime solo nombres y conteos (ningún dato): las filas
-- que hay (como postgres), las que lee anon y las que lee el cliente, y si
-- el permiso de tabla falta («sin SELECT»). Solo se listan las que dejan ver
-- algo, para revisar a mano si es a propósito (la carta, lo propio).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then '{"role":"anon"}'
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text end, true);
end $$;

create or replace function pg_temp.count_as(p_role text, p_uid uuid, p_rel text) returns text
language plpgsql as $$
declare n bigint; v_res text;
begin
  begin
    perform pg_temp.as_user(p_uid);
    execute format('set local role %I', p_role);
    execute format('select count(*) from public.%I', p_rel) into n;
    reset role;
    v_res := n::text;
  exception when insufficient_privilege then v_res := 'sin SELECT';
            when others then v_res := 'error: ' || left(sqlerrm, 60);
  end;
  reset role;
  return v_res;
end $$;

do $$
declare
  v_cli uuid := gen_random_uuid();
  r record;
  v_total bigint;
  v_anon text;
  v_cli_n text;
  v_shown int := 0;
  v_rels int := 0;
begin
  insert into auth.users (id, email) values (v_cli, 'prueba-transversal-lectura-' || v_cli || '@ci.test');
  for r in
    select c.relname, c.relkind from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm')
       and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
     order by c.relname
  loop
    v_rels := v_rels + 1;
    execute format('select count(*) from public.%I', r.relname) into v_total;
    v_anon := pg_temp.count_as('anon', null, r.relname);
    v_cli_n := pg_temp.count_as('authenticated', v_cli, r.relname);
    if (v_anon ~ '^[0-9]+$' and v_anon::bigint > 0) or (v_cli_n ~ '^[0-9]+$' and v_cli_n::bigint > 0)
       or v_anon like 'error%' or v_cli_n like 'error%' then
      v_shown := v_shown + 1;
      raise notice '% (%) · filas % · anon lee % · cliente nuevo lee %', r.relname, r.relkind, v_total, v_anon, v_cli_n;
    end if;
  end loop;
  raise notice 'Relaciones revisadas: % · con algo visible para anon o un cliente nuevo: %', v_rels, v_shown;
end $$;
