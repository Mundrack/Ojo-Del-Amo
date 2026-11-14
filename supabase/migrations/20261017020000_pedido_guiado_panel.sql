-- =====================================================================
-- 6.1 · El pedido guiado, parte A-3 (docs/42-pedido-guiado.md)
--
-- El panel aprende lo que A-2 puso en la base:
--   1. `save_branch` v3: el número de mesas de cada local (1 a 200) y si
--      recibe pedidos de la web. Solo cambian si vienen; la principal
--      siempre los recibe (la web sin local elegido va a ella).
-- «Reserva grande desde» se guarda con `set_app_setting` (validate_app_setting
-- v17, de A-2), y las marcas de la carta con las policies de siempre
-- (menu_categories_admin_write, menu_items_admin_all).
-- Idempotente y no destructiva.
-- =====================================================================

-- 1) Las mesas y la web de cada sucursal ------------------------------------
create or replace function public.save_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_entity  uuid := public.try_uuid(p->>'legal_entity_id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_address text := nullif(btrim(coalesce(p->>'address', '')), '');
  v_city    text := nullif(btrim(coalesce(p->>'city', '')), '');
  v_status  text := coalesce(nullif(p->>'status', ''), 'active');
  -- 6.1: las mesas y si recibe pedidos de la web; solo cambian si vienen.
  v_tables  int := public.try_int(p->>'table_count');
  v_old     record;
  v_new     uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if char_length(v_name) not between 1 and 120
     or char_length(coalesce(v_address, '')) > 200 or char_length(coalesce(v_city, '')) > 80
     or v_status not in ('planned', 'active', 'temporarily_closed', 'closed')
     or (p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' and
         (v_unit is null or not exists (select 1 from public.org_units
                                         where id = v_unit and tenant_id = public.current_tenant_id())))
     or (v_entity is not null and not exists (select 1 from public.legal_entities
                                               where id = v_entity and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la dirección, el estado y la entidad legal de la sucursal.');
  end if;
  if (p ? 'table_count' and (v_tables is null or v_tables not between 1 and 200))
     or (p ? 'web_orders' and jsonb_typeof(p->'web_orders') is distinct from 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las mesas van de 1 a 200, y «Recibe pedidos de la web» es sí o no.');
  end if;
  if exists (select 1 from public.branches
              where tenant_id = public.current_tenant_id()
                and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Ya hay una sucursal con ese nombre.');
  end if;
  if v_id is null then
    if not public.is_module_enabled('module_sucursales') then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para abrir otra sucursal enciende Sucursales en Configuración → Módulos.');
    end if;
    insert into public.branches (legal_entity_id, org_unit_id, name, address, city, status,
                                 table_count, web_orders)
    values (coalesce(v_entity, (select id from public.legal_entities
                                 where tenant_id = public.current_tenant_id() and is_default)),
            v_unit, v_name, v_address, v_city, v_status,
            coalesce(v_tables, 9), coalesce((p->>'web_orders')::boolean, false))
    returning id into v_new;
    insert into public.cash_registers (branch_id, name, kind)
    values (v_new, 'Caja principal', 'pos'), (v_new, 'Web', 'web');
    perform public.log_audit('branch.saved', 'branch', v_new::text,
      jsonb_build_object('name', v_name, 'status', v_status));
    return jsonb_build_object('ok', true, 'id', v_new);
  end if;
  select * into v_old from public.branches
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  -- La predeterminada atiende la web y los pedidos sin sucursal: no se cierra.
  if v_old.is_default and v_status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.');
  end if;
  -- 6.1: la web sin local elegido va a la principal, así que ella siempre los recibe.
  if v_old.is_default and p ? 'web_orders' and not (p->>'web_orders')::boolean then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal siempre recibe los pedidos de la web.');
  end if;
  -- La factura del local y el turno de caja buscan una caja «pos» activa de
  -- la sucursal: no se abre sin una. (Las guardas de save_cash_register y
  -- delete_cash_register solo cuidan las ya abiertas; la principal nunca
  -- sale de 'active', así que esto no la toca.)
  if v_status = 'active' and v_old.status <> 'active'
     and not exists (select 1 from public.cash_registers
                      where branch_id = v_id and kind = 'pos' and active) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Activa una caja de la sucursal antes de abrirla.');
  end if;
  -- org_unit_id solo cambia si la clave viene en p (la ficha con Sucursales
  -- apagado no la manda); null explícito = sin nivel. Mover es de move_branch.
  update public.branches
     set name = v_name, address = v_address, city = v_city, status = v_status,
         org_unit_id = case when p ? 'org_unit_id' then v_unit else org_unit_id end,
         legal_entity_id = coalesce(v_entity, legal_entity_id),
         table_count = coalesce(v_tables, table_count),
         web_orders = case when p ? 'web_orders' then (p->>'web_orders')::boolean else web_orders end
   where id = v_id;
  perform public.log_audit(
    case when v_status is distinct from v_old.status then 'branch.status_changed' else 'branch.saved' end,
    'branch', v_id::text,
    (case when v_status is distinct from v_old.status
      then jsonb_build_object('name', v_name, 'from', v_old.status, 'to', v_status)
      else jsonb_build_object('name', v_name) end)
    || jsonb_strip_nulls(jsonb_build_object('table_count', v_tables, 'web_orders', p->'web_orders')));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

revoke all on function public.save_branch(jsonb) from public, anon;
grant execute on function public.save_branch(jsonb) to authenticated;
comment on function public.save_branch(jsonb) is
  'G02/G02b: crea o edita una sucursal del negocio (solo el admin; una nueva pide module_sucursales y nace con sus cajas). La principal no se cierra. Desde 6.1, table_count (1 a 200) y web_orders cambian solo si vienen, y la principal siempre recibe los pedidos de la web. Registra cada cambio en la bitácora y responde {ok, id} o {ok:false, error, message}.';
