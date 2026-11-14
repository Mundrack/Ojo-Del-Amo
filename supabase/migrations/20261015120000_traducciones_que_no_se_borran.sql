-- =====================================================================
-- Fila 2.4 del plan del dueño · traducción al guardar el plato (docs/20).
--
--   1) save_menu_item_components ya no borra las traducciones de los
--      ingredientes. El editor del plato no las manda (no tiene campos de
--      idioma por ingrediente) y la versión de H28 escribía
--      `coalesce(r->'translations', '{}')`: guardar los ingredientes las
--      dejaba vacías (diagnóstico del 14-oct). Ahora, si la fila no trae
--      `translations` (o trae null), se conservan las del mismo ingrediente
--      (mismo id y mismo nombre) o, si no, las de un ingrediente del plato
--      con el mismo nombre (uno que vuelve sin id). Un ingrediente que
--      cambia de nombre pierde las suyas: eran del nombre viejo. Un objeto
--      (incluido `{}`) las reemplaza, como antes. Además valida todas las
--      filas antes de escribir (todo o nada) y nada llega sin validar a un
--      cast o a un check (revisión adversaria TR-08 y TR-09).
--   2) menu_items.translations_auto: qué traducción hizo el traductor
--      automático y desde qué español, `{idioma: {campo: huella}}` (la
--      huella la calcula el panel, lib/translate/menu-batch.ts), o
--      «manual» si el dueño la corrigió: una corrección no se pisa.
--   3) menu_items.translation_pending y su disparador: la base marca el
--      plato cuando su español traducible cambia por la API; el panel en
--      una computadora lo traduce y lo desmarca.
-- Idempotente y no destructiva: no cambia ninguna traducción existente.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Columnas nuevas de menu_items
-- ---------------------------------------------------------------------
alter table public.menu_items
  add column if not exists translations_auto jsonb not null default '{}'::jsonb;
alter table public.menu_items
  drop constraint if exists menu_items_translations_auto_shape;
alter table public.menu_items
  add constraint menu_items_translations_auto_shape
  check (public.is_translations(translations_auto));
comment on column public.menu_items.translations_auto is
  'Fila 2.4: {"fr": {"description": "<huella del español>" | "manual"}}. Con huella, la traducción la hizo el traductor automático desde ese español (se rehace si el español cambia); «manual», la corrigió el dueño y no se pisa; sin marca, es anterior a 2.4 y se respeta.';

alter table public.menu_items
  add column if not exists translation_pending boolean not null default false;
comment on column public.menu_items.translation_pending is
  'Fila 2.4: el plato tiene español sin traducir. Lo marca el disparador menu_items_translation_pending; lo desmarca el panel al traducirlo en una computadora (el celular no traduce).';

-- ---------------------------------------------------------------------
-- 2) La base marca el plato cuando cambia su español traducible
-- ---------------------------------------------------------------------
-- Solo la descripción, el combo y el aviso: el nombre queda en español
-- (fila 2.4). Las sesiones directas sin claims de la API (migraciones,
-- semilla, restaurar un respaldo) no marcan, como guard_menu_item_tax: la
-- semilla no debe dejar 59 platos esperando al traductor.
create or replace function public.mark_menu_item_translation_pending()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if session_user <> 'authenticator'
     and nullif(current_setting('request.jwt.claims', true), '') is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.translation_pending := coalesce(new.translation_pending, false)
      or coalesce(btrim(new.description), '') <> ''
      or coalesce(btrim(new.combo_description), '') <> ''
      or coalesce(btrim(new.availability_note), '') <> '';
  elsif (new.description, new.combo_description, new.availability_note)
        is distinct from (old.description, old.combo_description, old.availability_note) then
    new.translation_pending := true;
  end if;
  return new;
end $$;
revoke all on function public.mark_menu_item_translation_pending() from public, anon, authenticated;
drop trigger if exists menu_items_translation_pending on public.menu_items;
create trigger menu_items_translation_pending
  before insert or update of description, combo_description, availability_note
  on public.menu_items
  for each row execute function public.mark_menu_item_translation_pending();

-- ---------------------------------------------------------------------
-- 3) save_menu_item_components conserva las traducciones
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261013200000 (H28). Cambia:
--   · las traducciones de cada fila: se validan solo si vienen como objeto;
--     si faltan o son null se conservan (por id con el mismo nombre, o por
--     nombre dentro del plato);
--   · todo se valida antes de escribir nada (revisión TR-08): una fila mala
--     devuelve invalid_input sin dejar el guardado a medias (antes, las
--     filas anteriores ya estaban escritas cuando la función retornaba);
--   · nada llega a un cast o a un check sin validar (TR-09): las casillas
--     (default_included, removable, addable, is_active) antes del
--     ::boolean; los alérgenos tienen que ser una lista de textos del enum
--     (null es una lista vacía; repetidos cuentan una vez); la clave de capa
--     con la misma expresión del check de la tabla; la cantidad dentro de
--     numeric(12,3). Un «x» o una lista rara ya no son un error 500.
-- Lo demás (permiso, topes, mensajes, bitácora y respuesta) queda igual.
create or replace function public.save_menu_item_components(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max     constant int := 30;
  c_qty_max constant numeric := 999999999;
  c_flags   constant text[] := array['default_included', 'removable', 'addable', 'is_active'];
  c_layer   constant text := '^[a-z0-9_]{1,40}$';
  v_item  uuid := public.try_uuid(p->>'menu_item_id');
  v_rows  jsonb := coalesce(p->'components', '[]'::jsonb);
  v_clean jsonb := '[]'::jsonb;
  v_keep  uuid[] := '{}';
  v_prev  jsonb := '{}'::jsonb;
  v_id    uuid;
  r       jsonb;
  i       int := 0;
  v_name  text;
  v_layer text;
  v_inv   uuid;
  v_price numeric;
  v_qty   numeric;
  v_max   int;
  v_tr    jsonb;
  v_alg   jsonb;
  v_old   public.menu_item_components%rowtype;
begin
  if not (public.is_admin() or public.has_tenant_permission('menu.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para editar la carta.');
  end if;
  if v_item is null or not exists (select 1 from public.menu_items where id = v_item) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  if jsonb_typeof(v_rows) <> 'array' or jsonb_array_length(v_rows) > c_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Como mucho 30 ingredientes por plato.');
  end if;

  -- Primera pasada: se valida cada fila y se arma su versión limpia. No se
  -- escribe nada hasta que todas pasan.
  for r in select e from jsonb_array_elements(v_rows) e loop
    i := i + 1;
    if jsonb_typeof(r) <> 'object' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente lleva un nombre (2 a 60 letras).');
    end if;
    v_name := left(btrim(coalesce(r->>'name', '')), 60);
    if char_length(v_name) < 2 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente lleva un nombre (2 a 60 letras).');
    end if;
    v_price := coalesce(public.try_numeric(r->>'extra_price'), 0);
    v_qty := coalesce(public.try_numeric(r->>'quantity_needed'), 0);
    v_max := coalesce(public.try_int(r->>'max_extra'), 0);
    if v_price < 0 or v_price > 999 or v_qty < 0 or v_qty > c_qty_max or v_max not between 0 and 3 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa el precio extra (0 a 999), la cantidad y los extras (0 a 3) de ' || v_name || '.');
    end if;
    -- Las casillas se validan antes del ::boolean (true/false, o su texto).
    if exists (select 1 from unnest(c_flags) f
                where r ? f and jsonb_typeof(r->f) <> 'null'
                  and not (jsonb_typeof(r->f) = 'boolean' or (r->>f) in ('true', 'false'))) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa las casillas de ' || v_name || '.');
    end if;
    v_layer := nullif(btrim(coalesce(r->>'layer_key', '')), '');
    if v_layer is not null and v_layer !~ c_layer then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La clave de capa de ' || v_name || ' lleva solo minúsculas, números y guion bajo (hasta 40).');
    end if;
    v_inv := public.try_uuid(r->>'inventory_item_id');
    if v_inv is not null and not exists (select 1 from public.inventory_items where id = v_inv) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El insumo de ' || v_name || ' ya no existe.');
    end if;
    -- Sin `translations` (o con null) se conservan; un objeto las reemplaza.
    v_tr := case when jsonb_typeof(r->'translations') is null or jsonb_typeof(r->'translations') = 'null'
                 then null else r->'translations' end;
    if v_tr is not null and (jsonb_typeof(v_tr) <> 'object' or not public.is_translations(v_tr)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las traducciones de ' || v_name || ' no tienen la forma esperada.');
    end if;
    v_alg := case when jsonb_typeof(r->'allergens') is null or jsonb_typeof(r->'allergens') = 'null'
                  then '[]'::jsonb else r->'allergens' end;
    if jsonb_typeof(v_alg) <> 'array' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Los alérgenos de ' || v_name || ' van en una lista.');
    end if;
    if exists (select 1 from jsonb_array_elements(v_alg) a
                where jsonb_typeof(a) <> 'string'
                   or (a #>> '{}') not in (select enumlabel from pg_enum e join pg_type t on t.oid = e.enumtypid where t.typname = 'allergen')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Un alérgeno de ' || v_name || ' no existe.');
    end if;
    v_clean := v_clean || jsonb_build_array(jsonb_build_object(
      'id', public.try_uuid(r->>'id'),
      'name', v_name,
      'layer_key', v_layer,
      'default_included', coalesce((r->>'default_included')::boolean, true),
      'removable', coalesce((r->>'removable')::boolean, true),
      'addable', coalesce((r->>'addable')::boolean, false),
      'extra_price', v_price,
      'max_extra', v_max,
      'inventory_item_id', v_inv,
      'quantity_needed', v_qty,
      'sort_order', coalesce(public.try_int(r->>'sort_order'), i),
      'translations', v_tr,
      'is_active', coalesce((r->>'is_active')::boolean, true),
      'allergens', v_alg));
  end loop;

  -- Las traducciones que hoy tiene cada ingrediente del plato, por nombre
  -- (sin mayúsculas ni espacios de más); con nombres repetidos gana el más
  -- reciente. Se leen antes de tocar nada.
  select coalesce(jsonb_object_agg(s.k, s.tr), '{}'::jsonb) into v_prev
    from (select distinct on (lower(btrim(c.name))) lower(btrim(c.name)) as k, c.translations as tr
            from public.menu_item_components c
           where c.menu_item_id = v_item and c.translations <> '{}'::jsonb
           order by lower(btrim(c.name)), c.updated_at desc) s;

  -- Segunda pasada: las filas ya validadas se escriben (los casts son seguros).
  for r in select e from jsonb_array_elements(v_clean) e loop
    v_id := (r->>'id')::uuid;
    v_name := r->>'name';
    v_tr := nullif(r->'translations', 'null'::jsonb);
    v_old := null;
    if v_id is not null then
      select * into v_old from public.menu_item_components where id = v_id and menu_item_id = v_item;
    end if;
    if v_old.id is not null then
      update public.menu_item_components set name = v_name, layer_key = r->>'layer_key',
        default_included = (r->>'default_included')::boolean,
        removable = (r->>'removable')::boolean,
        addable = (r->>'addable')::boolean,
        extra_price = (r->>'extra_price')::numeric, max_extra = (r->>'max_extra')::int,
        inventory_item_id = (r->>'inventory_item_id')::uuid, quantity_needed = (r->>'quantity_needed')::numeric,
        sort_order = (r->>'sort_order')::int,
        translations = coalesce(v_tr,
          case when lower(btrim(v_old.name)) = lower(v_name) then v_old.translations end,
          v_prev -> lower(v_name), '{}'::jsonb),
        is_active = (r->>'is_active')::boolean, updated_at = now()
       where id = v_id;
    else
      insert into public.menu_item_components (menu_item_id, name, layer_key, default_included, removable, addable,
        extra_price, max_extra, inventory_item_id, quantity_needed, sort_order, translations, is_active)
      values (v_item, v_name, r->>'layer_key',
        (r->>'default_included')::boolean, (r->>'removable')::boolean, (r->>'addable')::boolean,
        (r->>'extra_price')::numeric, (r->>'max_extra')::int, (r->>'inventory_item_id')::uuid,
        (r->>'quantity_needed')::numeric, (r->>'sort_order')::int,
        coalesce(v_tr, v_prev -> lower(v_name), '{}'::jsonb), (r->>'is_active')::boolean)
      returning id into v_id;
    end if;
    v_keep := v_keep || v_id;
    delete from public.component_allergens where component_id = v_id;
    insert into public.component_allergens (component_id, allergen)
    select distinct v_id, a::public.allergen from jsonb_array_elements_text(r->'allergens') a;
  end loop;
  delete from public.menu_item_components where menu_item_id = v_item and not (id = any (v_keep));
  perform public.log_audit('menu.components_saved', 'menu_item', v_item::text, jsonb_build_object('count', i));
  return jsonb_build_object('ok', true, 'count', i, 'ids', to_jsonb(v_keep));
end $$;
revoke all on function public.save_menu_item_components(jsonb) from public, anon;
grant execute on function public.save_menu_item_components(jsonb) to authenticated;
