-- =====================================================================
-- 8.2 · F-54: los alérgenos de un plato se guardan de una sola vez
-- =====================================================================
-- El editor del plato guardaba los alérgenos con dos llamadas por la API:
-- borraba los de antes e insertaba los nuevos (B8 de docs/00, en 🟡). Si la
-- segunda fallaba (por ejemplo, se cortaba la red), el plato quedaba SIN
-- alérgenos en la carta: un riesgo para un cliente alérgico (F-54 de
-- docs/41). Además, un cambio de alérgenos no dejaba rastro.
-- - save_menu_item_allergens los reemplaza en una transacción, con la
--   misma regla que save_menu_item_components (dueño o menu.manage), valida
--   cada alérgeno antes de convertirlo y, si la lista cambió, deja en la
--   bitácora el antes y el después («menu_items.allergens_saved»).
-- - Nadie escribe la tabla directo por la API: se quita la policy de
--   escritura y se revocan INSERT, UPDATE y DELETE a anon y authenticated.
--   La carta la sigue leyendo (allergens_select_public).
-- Idempotente: se puede correr dos veces.
-- =====================================================================

create or replace function public.save_menu_item_allergens(p_menu_item_id uuid, p_allergens text[])
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Los valores del tipo: la lista no puede traer más que estos.
  v_known  text[] := array(select e::text from unnest(enum_range(null::public.allergen)) e);
  v_list   text[];
  v_before text[];
  v_name   text;
begin
  if not (public.is_admin() or public.has_tenant_permission('menu.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para editar la carta.');
  end if;
  select name into v_name from public.menu_items where id = p_menu_item_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato ya no existe.');
  end if;
  -- Cada valor se valida antes del ::allergen (un texto raro no llega a un error 500).
  if coalesce(cardinality(p_allergens), 0) > cardinality(v_known)
     or exists (select 1 from unnest(p_allergens) a where a is null or not (a = any (v_known))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Hay un alérgeno que no está en la lista.');
  end if;
  v_list := array(select distinct a from unnest(coalesce(p_allergens, '{}'::text[])) a order by a);
  v_before := array(select allergen::text from public.menu_item_allergens
                     where menu_item_id = p_menu_item_id order by allergen::text);
  if v_before = v_list then
    return jsonb_build_object('ok', true, 'count', cardinality(v_list), 'changed', false);
  end if;
  delete from public.menu_item_allergens where menu_item_id = p_menu_item_id;
  insert into public.menu_item_allergens (menu_item_id, allergen)
  select p_menu_item_id, a::public.allergen from unnest(v_list) a;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'menu_items.allergens_saved', 'menu_items', p_menu_item_id::text,
          jsonb_build_object('name', left(v_name, 120), 'before', to_jsonb(v_before), 'after', to_jsonb(v_list)));
  return jsonb_build_object('ok', true, 'count', cardinality(v_list), 'changed', true);
end $$;
revoke all on function public.save_menu_item_allergens(uuid, text[]) from public, anon;
grant execute on function public.save_menu_item_allergens(uuid, text[]) to authenticated;
comment on function public.save_menu_item_allergens(uuid, text[]) is
  'F-54 (8.2, B8): reemplaza los alérgenos de un plato en una transacción (si falla, quedan los de antes) y deja el antes y el después en la bitácora. Dueño o menu.manage, como save_menu_item_components.';

-- Nadie escribe la tabla directo por la API: solo la función de arriba.
drop policy if exists "allergens_admin_write" on public.menu_item_allergens;
revoke insert, update, delete on public.menu_item_allergens from anon, authenticated;
