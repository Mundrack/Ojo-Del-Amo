-- =====================================================================
-- La huella de los cambios de dinero, stock y permisos (F-323; docs/25 §3,
-- punto 7: «Bitácora para todo lo sensible: permisos, contraseñas,
-- exportaciones, fichas de clientes, datos de salud y dinero»; 3-nov).
--
-- La revisión E5 (sonda `modulos-inventario-gerencia-2.sql`) encontró que no
-- dejaban fila: el cambio de precio, de variantes, del combo, de la
-- visibilidad o del objetivo de un plato (UPDATE por REST de menu_items,
-- que solo tenía disparador de auditoría al borrar), el alta de un gasto
-- (REST, y expenses no tiene columna de autor) y los permisos que se
-- agregaban o quitaban de un rol (save_role anotaba solo cuántos quedaban).
-- La compra y la receta ya dejan la suya desde 20261030040000 (D89, D90).
--
-- Qué cambia:
-- 1) `menu_items_audit_changes` (nueva, de disparador, security definer: la
--    bitácora no se escribe por la API) + disparador después de cambiar el
--    precio, las variantes, el precio del combo, la visibilidad o el
--    objetivo: una fila por campo que cambió, con el nombre del plato y el
--    antes y el después como texto (así los pinta la bitácora):
--    `menu_items.price_changed`, `menu_items.variants_changed`,
--    `menu_items.combo_price_changed`, `menu_items.visibility_changed`
--    (`visible`/`hidden`) e `inventory_items.target_changed` (el objetivo
--    es del inventario, D90: va al área de Inventario). El disparador es
--    `after update` con su `when`, no `update of`: así también ve lo que
--    cambia un disparador `before` (archivar un plato lo oculta en
--    `menu_item_archive_guard`, y un `update of is_active` no correría).
--    Las variantes van en hasta 600 caracteres por lado; si el detalle
--    pasara de 1800 bytes (audit_log admite 2000), van solo cuántas había y
--    cuántas quedan: la bitácora nunca frena el cambio del plato.
-- 2) `expenses_audit_insert` (nueva, de disparador, security definer) +
--    disparador después de dar de alta un gasto: `expenses.created` con
--    quién (auth.uid()), el nombre, el monto, la frecuencia, las fechas, el
--    día de pago, el rubro y el scope (D60: el hogar solo lo ve el dueño).
--    Las notas no entran (texto libre).
-- 3) `save_role` v4 = v3 (20261016010000): la fila `staff.role_saved` guarda
--    además el nombre del rol y cuáles permisos se agregaron y quitaron; si
--    el detalle pasara de 1800 bytes, guarda solo los conteos. Sus permisos
--    se reemiten con authenticated en el revoke (CLAUDE.md), igual que antes
--    en efecto.
--
-- Qué sesiones dejan fila: las de la API (el panel, las funciones con su
-- JWT, la llave de servicio). Las sesiones directas sin claims (las
-- migraciones, la semilla, un respaldo que se restaura, el SQL Editor) no:
-- son de mantenimiento, como las que dejan pasar guard_menu_item_tax y
-- menu_items_target_guard (D90), y quien entra así puede todo. El sembrador
-- corre en `replica` y tampoco las dispara. Idempotente (create or replace,
-- drop trigger if exists, comment on) y no destructiva: no cambia ni borra
-- filas.
-- =====================================================================

-- 1) La huella de los cambios de un plato.
create or replace function public.menu_items_audit_changes()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- Cada lado de las variantes, en caracteres, y el tope del detalle
  -- (audit_log admite 2000 bytes; se deja margen).
  c_variants_max constant int := 600;
  c_detail_max   constant int := 1800;
  c_money        constant text := 'FM9999990.00';
  v_from   text;
  v_to     text;
  v_detail jsonb;
begin
  -- Las sesiones directas sin claims no dejan fila (ver el encabezado).
  if session_user <> 'authenticator' and nullif(current_setting('request.jwt.claims', true), '') is null then
    return null;
  end if;
  if new.price is distinct from old.price then
    insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
    values (public.current_tenant_id(), auth.uid(), 'menu_items.price_changed', 'menu_items', new.id::text,
            jsonb_build_object('name', new.name, 'from', to_char(old.price, c_money),
                               'to', to_char(new.price, c_money)));
  end if;
  if new.variants is distinct from old.variants then
    select left(string_agg(coalesce(e->>'label', e->>'key') || ' '
                           || coalesce(to_char(public.try_numeric(e->>'price'), c_money), e->>'price', ''),
                           ' · ' order by x.o), c_variants_max)
      into v_from
      from jsonb_array_elements(case when jsonb_typeof(old.variants) = 'array' then old.variants
                                     else '[]'::jsonb end) with ordinality as x(e, o);
    select left(string_agg(coalesce(e->>'label', e->>'key') || ' '
                           || coalesce(to_char(public.try_numeric(e->>'price'), c_money), e->>'price', ''),
                           ' · ' order by x.o), c_variants_max)
      into v_to
      from jsonb_array_elements(case when jsonb_typeof(new.variants) = 'array' then new.variants
                                     else '[]'::jsonb end) with ordinality as x(e, o);
    v_detail := jsonb_build_object('name', new.name, 'from', v_from, 'to', v_to);
    if pg_column_size(v_detail) > c_detail_max then
      v_detail := jsonb_build_object('name', new.name,
        'from_count', case when jsonb_typeof(old.variants) = 'array' then jsonb_array_length(old.variants) else 0 end,
        'to_count', case when jsonb_typeof(new.variants) = 'array' then jsonb_array_length(new.variants) else 0 end);
    end if;
    insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
    values (public.current_tenant_id(), auth.uid(), 'menu_items.variants_changed', 'menu_items', new.id::text,
            v_detail);
  end if;
  if coalesce(new.combo_extra_price, 0) is distinct from coalesce(old.combo_extra_price, 0) then
    insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
    values (public.current_tenant_id(), auth.uid(), 'menu_items.combo_price_changed', 'menu_items', new.id::text,
            jsonb_build_object('name', new.name, 'from', to_char(coalesce(old.combo_extra_price, 0), c_money),
                               'to', to_char(coalesce(new.combo_extra_price, 0), c_money)));
  end if;
  if new.is_active is distinct from old.is_active then
    insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
    values (public.current_tenant_id(), auth.uid(), 'menu_items.visibility_changed', 'menu_items', new.id::text,
            jsonb_build_object('name', new.name,
                               'from', case when old.is_active then 'visible' else 'hidden' end,
                               'to', case when new.is_active then 'visible' else 'hidden' end));
  end if;
  -- D90: el objetivo de producción es del inventario (su área en la bitácora).
  if new.target_batch is distinct from old.target_batch then
    insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
    values (public.current_tenant_id(), auth.uid(), 'inventory_items.target_changed', 'menu_items', new.id::text,
            jsonb_build_object('name', new.name, 'from', old.target_batch::text, 'to', new.target_batch::text));
  end if;
  return null;
end $$;
revoke all on function public.menu_items_audit_changes() from public, anon, authenticated;
comment on function public.menu_items_audit_changes() is
  'F-323: deja en la bitácora el cambio de precio, variantes, precio del combo, visibilidad (menu_items.*) y objetivo de producción (inventory_items.target_changed, D90) de un plato, con el antes y el después como texto; con variantes que no caben, solo cuántas. Solo las sesiones de la API (no las directas sin claims). Interna, de disparador.';
drop trigger if exists menu_items_audit_changes on public.menu_items;
create trigger menu_items_audit_changes
  after update on public.menu_items
  for each row
  when (old.price is distinct from new.price
        or old.variants is distinct from new.variants
        or coalesce(old.combo_extra_price, 0) is distinct from coalesce(new.combo_extra_price, 0)
        or old.is_active is distinct from new.is_active
        or old.target_batch is distinct from new.target_batch)
  execute function public.menu_items_audit_changes();

-- 2) La huella del alta de un gasto.
create or replace function public.expenses_audit_insert()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  -- Las sesiones directas sin claims no dejan fila (ver el encabezado).
  if session_user <> 'authenticator' and nullif(current_setting('request.jwt.claims', true), '') is null then
    return null;
  end if;
  -- D60: con el scope, la bitácora no le muestra un gasto del hogar a quien
  -- no es el dueño.
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.created', 'expenses', new.id::text,
          jsonb_build_object('name', new.name, 'amount', new.amount, 'frequency', new.frequency,
                             'scope', new.scope, 'start_date', new.start_date, 'end_date', new.end_date,
                             'bill_day', new.bill_day, 'category', new.category));
  return null;
end $$;
revoke all on function public.expenses_audit_insert() from public, anon, authenticated;
comment on function public.expenses_audit_insert() is
  'F-323: deja «expenses.created» en la bitácora al dar de alta un gasto, con quién, el monto, la frecuencia, las fechas, el día de pago, el rubro y el scope (D60). Solo las sesiones de la API (no las directas sin claims). Interna, de disparador.';
drop trigger if exists expenses_audit_insert on public.expenses;
create trigger expenses_audit_insert
  after insert on public.expenses
  for each row execute function public.expenses_audit_insert();

-- 3) save_role v4: los permisos que se agregaron y quitaron.
create or replace function public.save_role(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- F-323: audit_log admite 2000 bytes en el detalle; con más, solo los conteos.
  c_detail_max constant int := 1800;
  v_id   uuid := public.try_uuid(p->>'id');
  v_name text := btrim(coalesce(p->>'name', ''));
  v_keys text[];
  v_sys  text;
  v_old  text[] := '{}';
  v_detail jsonb;
begin
  -- Cambiar un rol cambia lo que pueden todos los que ya lo tienen: hace
  -- falta administrar el personal de todo el negocio (D31).
  if not public.has_tenant_permission('staff.manage') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Los roles los cambia quien administra el personal de todo el negocio.');
  end if;
  if jsonb_typeof(p->'permissions') is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige los permisos del rol.');
  end if;
  select coalesce(array_agg(distinct x), '{}') into v_keys
    from jsonb_array_elements_text(p->'permissions') as x;
  if char_length(v_name) not between 1 and 60
     or exists (select 1 from unnest(v_keys) k where k not in (select key from public.permissions)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rol necesita un nombre (hasta 60 caracteres) y permisos que existan.');
  end if;
  -- Separación de funciones (3.1): quien cobra o abre la caja no envía al
  -- SRI. invoice_send_allowed() lo vuelve a mirar en cada envío, así que
  -- dos roles separados (o un permiso temporal) tampoco lo abren.
  if 'invoices.send' = any (v_keys)
     and ('payments.confirm' = any (v_keys) or 'cash.operate' = any (v_keys)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un rol no junta «Enviar facturas» con cobrar o con la caja: quien cobra no envía al SRI (separación de funciones).');
  end if;
  if not public.holds_all_permissions(v_keys) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No puedes dar permisos que tú no tienes.');
  end if;
  if exists (select 1 from public.roles where tenant_id = public.current_tenant_id()
               and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay un rol con ese nombre.');
  end if;
  if v_id is null then
    insert into public.roles (name) values (v_name) returning id into v_id;
  else
    select system_key into v_sys from public.roles where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol no existe.');
    end if;
    if v_sys is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Los roles del sistema no se editan: crea uno propio.');
    end if;
    update public.roles set name = v_name where id = v_id;
    -- F-323: los permisos de antes, para anotar qué se agregó y qué se quitó.
    select coalesce(array_agg(permission_key order by permission_key), '{}') into v_old
      from public.role_permissions where role_id = v_id;
    delete from public.role_permissions where role_id = v_id;
  end if;
  insert into public.role_permissions (role_id, permission_key)
  select v_id, k from unnest(v_keys) as k;
  v_detail := jsonb_build_object('name', v_name, 'permissions', cardinality(v_keys),
    'added', to_jsonb(array(select k from unnest(v_keys) k except select o from unnest(v_old) o order by 1)),
    'removed', to_jsonb(array(select o from unnest(v_old) o except select k from unnest(v_keys) k order by 1)));
  if pg_column_size(v_detail) > c_detail_max then
    v_detail := jsonb_build_object('name', v_name, 'permissions', cardinality(v_keys),
      'added_count', jsonb_array_length(v_detail->'added'),
      'removed_count', jsonb_array_length(v_detail->'removed'));
  end if;
  perform public.log_audit('staff.role_saved', 'role', v_id::text, v_detail);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_role(jsonb) from public, anon, authenticated;
grant execute on function public.save_role(jsonb) to authenticated;
comment on function public.save_role(jsonb) is
  'G03: crea o cambia un rol propio y sus permisos (los del sistema no se editan). Quien tiene staff.manage del negocio (D31); nadie da permisos que no tiene y un rol no junta enviar facturas con cobrar o la caja (3.1). Deja «staff.role_saved» con el nombre, cuántos permisos quedan y cuáles se agregaron y quitaron (F-323).';
