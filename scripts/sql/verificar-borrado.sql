-- =====================================================================
-- F-49 · La foto de lo borrado · pruebas como postgres (CI; migración
-- 20261016090000). Todo va en una transacción que se deshace.
--
-- 1) Un plato con sus traducciones completas (la foto pasa de 2000 bytes)
--    se borra sin error: la foto completa queda en deleted_rows y la
--    bitácora lleva una que cabe, con «omitted» y la referencia.
-- 2) Una fila chica (un gasto) entra entera en la bitácora, sin «omitted».
-- 3) Nadie escribe ni lee deleted_rows por la API (salvo el dueño, leer).
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_id    uuid;
  v_tr    jsonb := '{}'::jsonb;
  v_lang  text;
  v_audit jsonb;
  v_saved jsonb;
  v_exp   uuid;
begin
  perform set_config('request.jwt.claims', '', true);
  select id into v_id from public.menu_items order by id limit 1;
  foreach v_lang in array array['en', 'fr', 'it', 'de', 'pt', 'zh'] loop
    v_tr := v_tr || jsonb_build_object(v_lang, jsonb_build_object('name', 'PRUEBA ' || v_lang,
              'description', left(repeat('Una descripcion traducida del plato, con sus ingredientes. ', 8), 380)));
  end loop;
  update public.menu_items set translations = v_tr where id = v_id;
  delete from public.recipes where menu_item_id = v_id;
  delete from public.menu_items where id = v_id;
  select row_data into v_saved from public.deleted_rows
   where table_name = 'menu_items' and row_id = v_id::text order by id desc limit 1;
  select detail into v_audit from public.audit_log
   where action = 'menu_items.deleted' and target_id = v_id::text order by id desc limit 1;
  if v_saved is null or v_saved->'translations' is distinct from v_tr
     or v_audit is null or not (v_audit->'omitted' ? 'translations')
     or (v_audit->>'deleted_row') is null or v_audit->'row'->>'id' <> v_id::text then
    raise exception '1) la foto completa en deleted_rows y una que cabe en la bitácora: %', v_audit;
  end if;
  raise notice '1) un plato traducido se borra: foto completa aparte y una que cabe en la bitácora · ok';

  insert into public.expenses (scope, name, amount)
  values ('restaurante', 'PRUEBA gasto borrado', 12.5)
  returning id into v_exp;
  delete from public.expenses where id = v_exp;
  select detail into v_audit from public.audit_log
   where action = 'expenses.deleted' and target_id = v_exp::text order by id desc limit 1;
  if v_audit is null or v_audit ? 'omitted' or v_audit->'row'->>'name' <> 'PRUEBA gasto borrado' then
    raise exception '2) una fila chica entra entera en la bitácora: %', v_audit;
  end if;
  raise notice '2) una fila chica entra entera en la bitácora · ok';

  if has_table_privilege('authenticated', 'public.deleted_rows', 'INSERT')
     or has_table_privilege('authenticated', 'public.deleted_rows', 'UPDATE')
     or has_table_privilege('authenticated', 'public.deleted_rows', 'DELETE')
     or has_table_privilege('anon', 'public.deleted_rows', 'SELECT') then
    raise exception '3) deleted_rows no se escribe por la API ni la lee el público';
  end if;
  raise notice '3) deleted_rows: nadie la escribe por la API ni la lee el público · ok';
end $$;
rollback;
