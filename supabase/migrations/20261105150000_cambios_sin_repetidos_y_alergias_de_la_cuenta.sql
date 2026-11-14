-- =====================================================================
-- F-490 y F-491 · Dos fallas de la revisión adversaria del lote (5-nov-2026)
--
-- F-490 (D127): order_item_modifiers_error buscaba los cambios repetidos
--   comparando el texto del component_id (x->>'component_id' =
--   md->>'component_id'), pero try_uuid acepta mayúsculas. Un mismo
--   ingrediente escrito «ab12…» y «AB12…» pasaba como dos: «quitar» el
--   tocino dos veces y pedir dos quesos extra dejaba los dos gratis dentro de
--   un grupo de cambio (swap_removed cuenta filas) y además saltaba max_extra.
--   Ahora se compara el ingrediente ya convertido (try_uuid(…) = c.id), así
--   que un repetido se rechaza escrito como sea. Producción no tenía ningún
--   swap_group cargado: nadie lo usó.
--   order_item_modifiers_error v2 es la v1 (20261013200000) con ese único
--   cambio en sus cuatro conteos.
-- F-491 (D129): profile_allergens_count seguía en «entre 1 y 12», y
--   save_my_allergens v2 ya acepta tantas como tenga el tipo (14): con 13 o
--   14 el insert rompía la restricción con un error crudo. Pasa a 14, el
--   tamaño del tipo hoy; verificar-alergias-cuenta.sql §6 guarda todas las
--   del tipo, así que una alergia nueva sin cambiar este número hace fallar
--   la prueba.
--
-- Idempotente y no destructiva: create or replace, y la restricción se
-- vuelve a crear más amplia (las filas que había cumplen la anterior).
-- =====================================================================

create or replace function public.order_item_modifiers_error(p_menu_item uuid, p_mods jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare
  c_max constant int := 10;
  md    jsonb;
  c     public.menu_item_components%rowtype;
  v_act text;
begin
  if p_mods is null or jsonb_typeof(p_mods) <> 'array' then
    return 'Los cambios del plato no son válidos.';
  end if;
  if jsonb_array_length(p_mods) > c_max then
    return 'Como mucho 10 cambios por plato.';
  end if;
  for md in select e from jsonb_array_elements(p_mods) e loop
    v_act := md->>'action';
    select * into c from public.menu_item_components
     where id = public.try_uuid(md->>'component_id') and menu_item_id = p_menu_item and is_active;
    if c.id is null then
      return 'Un ingrediente ya no existe en ese plato.';
    end if;
    if v_act = 'remove' then
      if not (c.removable and c.default_included) then
        return c.name || ' no se puede quitar.';
      end if;
    elsif v_act = 'add' then
      if not (c.addable and not c.default_included) then
        return c.name || ' no se puede agregar.';
      end if;
    elsif v_act = 'extra' then
      if not (c.default_included and c.max_extra > 0) then
        return c.name || ' no admite extra.';
      end if;
      -- F-490: el ingrediente convertido, no el texto (mayúsculas o minúsculas).
      if (select count(*) from jsonb_array_elements(p_mods) x
           where public.try_uuid(x->>'component_id') = c.id and x->>'action' = 'extra') > c.max_extra then
        return 'Demasiados extras de ' || c.name || '.';
      end if;
    else
      return 'Un cambio del plato no es válido.';
    end if;
    if v_act in ('remove', 'add')
       and (select count(*) from jsonb_array_elements(p_mods) x
             where public.try_uuid(x->>'component_id') = c.id and x->>'action' = v_act) > 1 then
      return 'Un cambio del plato está repetido.';
    end if;
    if (select count(*) from jsonb_array_elements(p_mods) x
         where public.try_uuid(x->>'component_id') = c.id and x->>'action' = 'remove') > 0
       and (select count(*) from jsonb_array_elements(p_mods) x
             where public.try_uuid(x->>'component_id') = c.id and x->>'action' = 'extra') > 0 then
      return 'No se puede quitar y pedir extra de ' || c.name || '.';
    end if;
  end loop;
  return null;
end $$;

revoke all on function public.order_item_modifiers_error(uuid, jsonb) from public, anon, authenticated;

comment on function public.order_item_modifiers_error(uuid, jsonb) is
  'H28: null si los cambios de ingredientes de una línea son válidos para ese plato (hasta 10; quitar solo lo incluido y removible, agregar solo lo agregable no incluido, extra hasta max_extra, sin repetir ni quitar y pedir extra de lo mismo); si no, el mensaje para el cliente. Desde F-490 (5-nov) los repetidos se cuentan por el ingrediente convertido (try_uuid), no por el texto: el mismo id en mayúsculas es el mismo ingrediente. Interna: la llama create_order (también al agregar platos a una orden).';

alter table public.profile_allergens drop constraint if exists profile_allergens_count;
alter table public.profile_allergens
  add constraint profile_allergens_count check (cardinality(allergens) between 1 and 14);

comment on constraint profile_allergens_count on public.profile_allergens is
  'F-491 (5-nov): de 1 a 14, el tamaño del tipo allergen con la piña y el ajo (D129). Si el tipo crece, este número también: verificar-alergias-cuenta.sql §6 guarda todas las del tipo y falla si no caben.';
