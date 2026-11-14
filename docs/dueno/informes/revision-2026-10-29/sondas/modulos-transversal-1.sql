-- =====================================================================
-- Sonda modulos-transversal-1 · E5, grupo «Buenas prácticas, código muerto,
-- seguridad y cobertura» (plan maestro del 29-oct, §11 E9). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que SIEMPRE se deshace). Datos: solo «PRUEBA …».
--
-- Qué mide: las tablas de public donde el catálogo le da a anon un permiso
-- de ESCRITURA de tabla (INSERT, UPDATE o DELETE), fuera de orders y
-- order_events (ya vistas en la revisión de Órdenes):
--   expenses (INSERT), inventory_items (INSERT, UPDATE),
--   menu_categories (INSERT, UPDATE, DELETE), menu_items (INSERT, UPDATE),
--   profiles (UPDATE, DELETE), receipt_cleanup_queue (INSERT, UPDATE, DELETE)
--   y recipes (INSERT, UPDATE, DELETE).
-- Para cada una: el permiso real, cuántas filas hay (como postgres) y qué
-- pasa si anon y un cliente con cuenta (authenticated sin rol del panel)
-- intentan escribir. Si la RLS las frena, el permiso es solo una capa de
-- defensa que falta (no un agujero abierto).
-- Cada intento va en un subbloque que se deshace solo (P0099).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then '{"role":"anon"}'
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal1')::text end, true);
end $$;

create or replace function pg_temp.try_as(p_role text, p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare n int; v_res text;
begin
  begin
    perform pg_temp.as_user(p_uid);
    execute format('set local role %I', p_role);
    execute p_sql;
    get diagnostics n = row_count;
    reset role;
    v_res := case when n = 0 then '0 filas (la RLS no deja ver ninguna)' else 'PASA: ' || n || ' fila(s)' end;
    raise exception using errcode = 'P0099';
  exception when sqlstate 'P0099' then null;
            when others then v_res := 'FRENADO: ' || left(sqlerrm, 90);
  end;
  reset role;
  return v_res;
end $$;

do $$
declare
  v_cli uuid := gen_random_uuid();
  t record;
begin
  insert into auth.users (id, email) values (v_cli, 'prueba-transversal-cliente-' || v_cli || '@ci.test');

  for t in
    select * from (values
      ('expenses',              'insert into public.expenses default values',
                                'update public.expenses set notes = notes where true',
                                'delete from public.expenses where true'),
      ('inventory_items',       'insert into public.inventory_items default values',
                                'update public.inventory_items set name = name where true',
                                'delete from public.inventory_items where true'),
      ('menu_categories',       'insert into public.menu_categories default values',
                                'update public.menu_categories set label = label where true',
                                'delete from public.menu_categories where true'),
      ('menu_items',            'insert into public.menu_items default values',
                                'update public.menu_items set name = name where true',
                                'delete from public.menu_items where true'),
      ('profiles',              'insert into public.profiles default values',
                                'update public.profiles set full_name = full_name where true',
                                'delete from public.profiles where true'),
      ('receipt_cleanup_queue', 'insert into public.receipt_cleanup_queue default values',
                                'update public.receipt_cleanup_queue set path = path where true',
                                'delete from public.receipt_cleanup_queue where true'),
      ('recipes',               'insert into public.recipes default values',
                                'update public.recipes set quantity_needed = quantity_needed where true',
                                'delete from public.recipes where true')
    ) as v(tbl, ins, upd, del)
  loop
    raise notice '% · permisos anon: INSERT % · UPDATE % · DELETE % · filas en la tabla: %',
      t.tbl,
      has_table_privilege('anon', 'public.' || t.tbl, 'INSERT'),
      has_table_privilege('anon', 'public.' || t.tbl, 'UPDATE'),
      has_table_privilege('anon', 'public.' || t.tbl, 'DELETE'),
      (select (xpath('/row/c/text()', query_to_xml('select count(*) as c from public.' || t.tbl, false, true, '')))[1]::text);
    raise notice '%   anon      INSERT → %', t.tbl, pg_temp.try_as('anon', null, t.ins);
    raise notice '%   anon      UPDATE → %', t.tbl, pg_temp.try_as('anon', null, t.upd);
    raise notice '%   anon      DELETE → %', t.tbl, pg_temp.try_as('anon', null, t.del);
    raise notice '%   cliente   INSERT → %', t.tbl, pg_temp.try_as('authenticated', v_cli, t.ins);
    raise notice '%   cliente   UPDATE → %', t.tbl, pg_temp.try_as('authenticated', v_cli, t.upd);
    raise notice '%   cliente   DELETE → %', t.tbl, pg_temp.try_as('authenticated', v_cli, t.del);
  end loop;
end $$;
