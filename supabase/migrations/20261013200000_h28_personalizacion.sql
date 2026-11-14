-- =====================================================================
-- H28 · Personalización por ingredientes en 2D (docs/14, docs/21 H28, R15).
--
--   · menu_item_components: los ingredientes de un plato que el cliente
--     puede quitar, agregar o pedir extra, con su precio extra, su insumo
--     (para descontar stock por componente) y sus alérgenos.
--   · order_item_modifiers: lo que cada línea de un pedido cambió, con el
--     nombre y el precio congelados; order_items.modifiers_label lo resume
--     para cocina y para la descripción de la línea de la factura.
--   · create_order acepta p_items[i].modifiers = [{component_id, action}]
--     solo con module_personalizacion: recalcula el precio (base + Σ extras,
--     lo que mande el cliente se ignora), valida cada cambio contra el plato
--     (order_item_modifiers_error) y descuenta el stock por componente.
--   · save_menu_item_components: el editor del panel (dueño o menu.manage).
-- Las variantes (Normal/Doble/Triple) siguen como están: DR27 (pasarlas a
-- modificadores) es decisión del dueño. Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Tablas
-- ---------------------------------------------------------------------
create table if not exists public.menu_item_components (
  id                uuid primary key default gen_random_uuid(),
  tenant_id         uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  menu_item_id      uuid not null references public.menu_items(id) on delete cascade,
  name              text not null check (char_length(btrim(name)) between 2 and 60),
  -- La malla del GLB (H29); hoy solo se guarda.
  layer_key         text check (layer_key is null or layer_key ~ '^[a-z0-9_]{1,40}$'),
  default_included  boolean not null default true,
  removable         boolean not null default true,
  addable           boolean not null default false,
  extra_price       numeric(10,2) not null default 0 check (extra_price >= 0 and extra_price <= 999),
  -- Cuántas porciones extra admite un ingrediente incluido (0 = ninguna).
  max_extra         smallint not null default 0 check (max_extra between 0 and 3),
  inventory_item_id uuid references public.inventory_items(id) on delete set null,
  quantity_needed   numeric(12,3) not null default 0 check (quantity_needed >= 0),
  sort_order        int not null default 0,
  translations      jsonb not null default '{}'::jsonb check (public.is_translations(translations)),
  is_active         boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index if not exists menu_item_components_item_idx on public.menu_item_components (menu_item_id, sort_order);
comment on table public.menu_item_components is
  'H28: los ingredientes personalizables de un plato (quitar, agregar, extra) con su precio extra, su insumo y sus alérgenos.';

create table if not exists public.component_allergens (
  component_id uuid not null references public.menu_item_components(id) on delete cascade,
  allergen     public.allergen not null,
  primary key (component_id, allergen)
);

create table if not exists public.order_item_modifiers (
  id                bigint generated always as identity primary key,
  order_item_id     uuid not null references public.order_items(id) on delete cascade,
  component_id      uuid references public.menu_item_components(id) on delete set null,
  name              text not null,
  action            text not null check (action in ('add', 'remove', 'extra')),
  price_delta       numeric(10,2) not null default 0,
  inventory_item_id uuid,
  -- Por unidad del plato: + lo que se agrega, − lo que se quita.
  quantity_delta    numeric(12,3) not null default 0,
  created_at        timestamptz not null default now()
);
create index if not exists order_item_modifiers_item_idx on public.order_item_modifiers (order_item_id);
comment on table public.order_item_modifiers is
  'H28: lo que cada línea de un pedido cambió del plato, con el nombre y el precio congelados.';

alter table public.order_items add column if not exists modifiers_label text
  check (modifiers_label is null or char_length(modifiers_label) <= 300);
comment on column public.order_items.modifiers_label is
  'H28: «sin lechuga · + huevo · extra queso», para cocina y para la descripción de la línea de la factura.';

-- RLS: el público lee los componentes activos (la carta); el dueño escribe
-- por la RPC. Los modificadores de un pedido los lee quien lee el pedido.
alter table public.menu_item_components enable row level security;
alter table public.component_allergens enable row level security;
alter table public.order_item_modifiers enable row level security;
revoke insert, update, delete, truncate on public.menu_item_components, public.component_allergens, public.order_item_modifiers
  from anon, authenticated;
drop policy if exists components_select_public on public.menu_item_components;
create policy components_select_public on public.menu_item_components
  for select to anon, authenticated using (is_active or (select public.is_admin()));
drop policy if exists component_allergens_select_public on public.component_allergens;
create policy component_allergens_select_public on public.component_allergens
  for select to anon, authenticated using (true);
revoke all on public.order_item_modifiers from anon;
drop policy if exists order_item_modifiers_read on public.order_item_modifiers;
create policy order_item_modifiers_read on public.order_item_modifiers
  for select to authenticated
  using (exists (select 1 from public.order_items oi where oi.id = order_item_id));

-- ---------------------------------------------------------------------
-- 2) Los modificadores de una línea, validados contra el plato (interna)
-- ---------------------------------------------------------------------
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
      if (select count(*) from jsonb_array_elements(p_mods) x
           where x->>'component_id' = md->>'component_id' and x->>'action' = 'extra') > c.max_extra then
        return 'Demasiados extras de ' || c.name || '.';
      end if;
    else
      return 'Un cambio del plato no es válido.';
    end if;
    if v_act in ('remove', 'add')
       and (select count(*) from jsonb_array_elements(p_mods) x
             where x->>'component_id' = md->>'component_id' and x->>'action' = v_act) > 1 then
      return 'Un cambio del plato está repetido.';
    end if;
    if (select count(*) from jsonb_array_elements(p_mods) x
         where x->>'component_id' = md->>'component_id' and x->>'action' = 'remove') > 0
       and (select count(*) from jsonb_array_elements(p_mods) x
             where x->>'component_id' = md->>'component_id' and x->>'action' = 'extra') > 0 then
      return 'No se puede quitar y pedir extra de ' || c.name || '.';
    end if;
  end loop;
  return null;
end $$;
revoke all on function public.order_item_modifiers_error(uuid, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) El editor del panel: reemplaza los ingredientes de un plato
-- ---------------------------------------------------------------------
create or replace function public.save_menu_item_components(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max   constant int := 30;
  v_item  uuid := public.try_uuid(p->>'menu_item_id');
  v_rows  jsonb := coalesce(p->'components', '[]'::jsonb);
  v_keep  uuid[] := '{}';
  v_id    uuid;
  r       jsonb;
  i       int := 0;
  v_name  text;
  v_inv   uuid;
  v_price numeric;
  v_qty   numeric;
  v_max   int;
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
  for r in select e from jsonb_array_elements(v_rows) e loop
    i := i + 1;
    v_name := left(btrim(coalesce(r->>'name', '')), 60);
    if char_length(v_name) < 2 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente lleva un nombre (2 a 60 letras).');
    end if;
    v_price := coalesce(public.try_numeric(r->>'extra_price'), 0);
    v_qty := coalesce(public.try_numeric(r->>'quantity_needed'), 0);
    v_max := coalesce(public.try_int(r->>'max_extra'), 0);
    if v_price < 0 or v_price > 999 or v_qty < 0 or v_max not between 0 and 3 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa el precio extra (0 a 999), la cantidad y los extras (0 a 3) de ' || v_name || '.');
    end if;
    v_inv := public.try_uuid(r->>'inventory_item_id');
    if v_inv is not null and not exists (select 1 from public.inventory_items where id = v_inv) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El insumo de ' || v_name || ' ya no existe.');
    end if;
    if jsonb_typeof(coalesce(r->'translations', '{}'::jsonb)) <> 'object' or not public.is_translations(coalesce(r->'translations', '{}'::jsonb)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las traducciones de ' || v_name || ' no tienen la forma esperada.');
    end if;
    if exists (select 1 from jsonb_array_elements_text(coalesce(r->'allergens', '[]'::jsonb)) a
                where a not in (select enumlabel from pg_enum e join pg_type t on t.oid = e.enumtypid where t.typname = 'allergen')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Un alérgeno de ' || v_name || ' no existe.');
    end if;
    v_id := public.try_uuid(r->>'id');
    if v_id is not null and exists (select 1 from public.menu_item_components where id = v_id and menu_item_id = v_item) then
      update public.menu_item_components set name = v_name, layer_key = nullif(btrim(coalesce(r->>'layer_key', '')), ''),
        default_included = coalesce((r->>'default_included')::boolean, true),
        removable = coalesce((r->>'removable')::boolean, true),
        addable = coalesce((r->>'addable')::boolean, false),
        extra_price = v_price, max_extra = v_max, inventory_item_id = v_inv, quantity_needed = v_qty,
        sort_order = coalesce(public.try_int(r->>'sort_order'), i), translations = coalesce(r->'translations', '{}'::jsonb),
        is_active = coalesce((r->>'is_active')::boolean, true), updated_at = now()
       where id = v_id;
    else
      insert into public.menu_item_components (menu_item_id, name, layer_key, default_included, removable, addable,
        extra_price, max_extra, inventory_item_id, quantity_needed, sort_order, translations, is_active)
      values (v_item, v_name, nullif(btrim(coalesce(r->>'layer_key', '')), ''),
        coalesce((r->>'default_included')::boolean, true), coalesce((r->>'removable')::boolean, true),
        coalesce((r->>'addable')::boolean, false), v_price, v_max, v_inv, v_qty,
        coalesce(public.try_int(r->>'sort_order'), i), coalesce(r->'translations', '{}'::jsonb),
        coalesce((r->>'is_active')::boolean, true))
      returning id into v_id;
    end if;
    v_keep := v_keep || v_id;
    delete from public.component_allergens where component_id = v_id;
    insert into public.component_allergens (component_id, allergen)
    select v_id, a::public.allergen from jsonb_array_elements_text(coalesce(r->'allergens', '[]'::jsonb)) a;
  end loop;
  delete from public.menu_item_components where menu_item_id = v_item and not (id = any (v_keep));
  perform public.log_audit('menu.components_saved', 'menu_item', v_item::text, jsonb_build_object('count', i));
  return jsonb_build_object('ok', true, 'count', i, 'ids', to_jsonb(v_keep));
end $$;
revoke all on function public.save_menu_item_components(jsonb) from public, anon;
grant execute on function public.save_menu_item_components(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4) create_order y order_tax_lines, redefinidas a partir del texto vigente
-- ---------------------------------------------------------------------
create or replace function public.create_order(p_order jsonb, p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_uid          uuid := auth.uid();
  v_is_admin     boolean;
  v_order_id     uuid := gen_random_uuid();
  v_client_ref   uuid;
  v_existing     record;
  v_order_type   text;
  v_payment      text;
  v_billing_type text;
  v_status       text := 'nueva';
  v_pay_status   text := 'pendiente';
  v_name         text;
  v_phone        text;
  v_phone_raw    text;
  v_address      text;
  v_email        text;
  v_ip           text;
  v_consent      text;
  v_policy       text;
  v_allergy      text;
  v_health       boolean;
  v_reservation  timestamptz;
  v_lines        jsonb := '[]'::jsonb;
  v_total        numeric(12,2) := 0;
  v_in_count     int := 0;
  v_out_count    int := 0;
  v_ids          uuid[];
  v_needs        numeric[];
  v_consumed     jsonb := '{}'::jsonb;
  v_qty          numeric;
  v_ing          text;
  v_affected     text;
  v_move         jsonb;
  v_mod_err      text;
  v_bad          text;
  i              int;
  -- H15a · ubicación de entrega (opcional, detrás de module_mapa)
  v_location     jsonb;
  v_loc_info     jsonb;
  v_loc_lat      numeric;
  v_loc_lng      numeric;
  v_loc_source   text;
  v_loc_acc      numeric;
  -- H16 · cliente frecuente del local (opcional, detrás de module_clientes)
  v_loyalty      uuid;
  -- DR22 · tarifa de envío por distancia, o la que fija el admin
  v_fee          numeric(10,2) := 0;
  v_fee_source   text;
  v_fee_quote    jsonb;
  v_fee_raw      numeric;
  -- G02 · sucursal y canal, siempre del servidor
  v_branch       uuid;
  v_channel      text;
  -- G03 · el dueño puede todo; el personal, lo que digan sus permisos
  v_is_owner     boolean;
begin
  v_is_owner := public.is_admin();
  -- Desde G03, el personal con orders.create registra pedidos como el panel
  -- (sin límites de intentos ni consentimiento); su sucursal se valida abajo.
  v_is_admin := v_is_owner or public.has_permission('orders.create');

  -- ================= -1) Idempotencia (DR42) ===========================
  -- Si el navegador reintenta con la misma clave, se devuelve el pedido
  -- que ya existe sin volver a descontar stock.
  v_client_ref := public.try_uuid(p_order->>'client_ref');
  if v_client_ref is not null then
    select id, total into v_existing from public.orders where client_ref = v_client_ref;
    if found then
      return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
        'items', (select count(*) from public.order_items where order_id = v_existing.id),
        'duplicate', true);
    end if;
  end if;

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone_raw := nullif(trim(coalesce(p_order->>'customer_phone', '')), '');
  v_phone := nullif(regexp_replace(coalesce(v_phone_raw, ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour', v_phone, 10, 3600))
       -- Red de seguridad global: aunque alguien invente cabeceras, el
       -- total de pedidos públicos por 10 minutos tiene tope.
       or public.rate_limit_hit('order_global', 'all', 120, 600) then
      return jsonb_build_object('ok', false, 'error', 'rate_limited',
        'message', 'Has hecho demasiados intentos seguidos. Espera un minuto y vuelve a intentar.');
    end if;
  end if;

  -- ================= 1) Validación de forma (sin casts) ================
  if p_order is null or jsonb_typeof(p_order) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del pedido no tienen el formato esperado.');
  end if;

  v_order_type := p_order->>'order_type';
  if v_order_type is null or v_order_type not in ('restaurante','domicilio','reserva','para_llevar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_order_type',
      'message', 'El tipo de pedido no es válido.');
  end if;

  v_payment := coalesce(p_order->>'payment_method', 'pendiente');
  if v_payment not in ('efectivo','tarjeta','transferencia','pendiente') then
    return jsonb_build_object('ok', false, 'error', 'invalid_payment_method',
      'message', 'El método de pago no es válido.');
  end if;

  v_billing_type := coalesce(p_order->>'billing_type', 'consumidor_final');
  if v_billing_type not in ('consumidor_final','factura') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_type',
      'message', 'El tipo de comprobante no es válido.');
  end if;

  v_name := nullif(trim(coalesce(p_order->>'customer_name', '')), '');
  if v_name is null then
    return jsonb_build_object('ok', false, 'error', 'missing_name',
      'message', 'Necesitamos un nombre para el pedido.');
  end if;

  -- ================= 1a) Consentimiento informado (LOPDP) ==============
  v_consent := nullif(trim(coalesce(p_order->>'consent_version', '')), '');
  if v_consent is not null and v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  if not v_is_admin and v_consent is null then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para hacer el pedido necesitamos que aceptes la política de privacidad y los términos.');
  end if;
  -- La versión vigente vive en la base (seguridad-bd-6): una aceptación
  -- anterior no vale.
  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';
  if not v_is_admin and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and v_consent < v_policy then
    return jsonb_build_object('ok', false, 'error', 'consent_outdated',
      'message', 'La política de privacidad cambió. Vuelve a aceptarla para continuar.');
  end if;

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;

  if char_length(v_name) > 120
     or char_length(coalesce(v_phone_raw, '')) > 30
     or char_length(coalesce(p_order->>'notes', '')) > 500
     or char_length(coalesce(v_allergy, '')) > 300
     or char_length(coalesce(p_order->>'address', '')) > 300
     or char_length(coalesce(p_order->>'delivery_reference', '')) > 300
     or char_length(coalesce(p_order->>'billing_name', '')) > 120
     or char_length(coalesce(p_order->>'billing_email', '')) > 254
     or char_length(coalesce(p_order->>'billing_address', '')) > 300
     or char_length(coalesce(p_order->>'payment_receipt_url', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los datos es demasiado largo.');
  end if;

  -- ================= 1b) Teléfono y dirección (regla B12) ===============
  -- El teléfono es la llave de los límites y el único contacto en domicilio
  -- y reserva: si viene, tiene de 7 a 15 dígitos; para esos dos tipos el
  -- público lo necesita sí o sí.
  if v_phone_raw is not null and (v_phone is null or char_length(v_phone) not between 7 and 15) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El teléfono debe tener entre 7 y 15 dígitos.');
  end if;
  v_address := nullif(trim(coalesce(p_order->>'address', '')), '');
  if v_order_type = 'domicilio' and v_address is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos la dirección de entrega.');
  end if;

  -- ================= 1b-0) Sucursal y canal (G02) ======================
  -- Los pone el servidor. La web va a la sucursal predeterminada; el personal
  -- puede indicar otra sucursal abierta. El canal sale de quién registra el
  -- pedido: «web» si es el cliente; si es el personal, según el tipo.
  v_branch := public.default_branch_id();
  if v_is_admin and coalesce(p_order->>'branch_id', '') <> '' then
    select id into v_branch from public.branches
     where id = public.try_uuid(p_order->>'branch_id')
       and tenant_id = public.current_tenant_id() and status = 'active';
    if v_branch is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Esa sucursal no existe o no está abierta.');
    end if;
  end if;
  -- G03: el personal solo registra en las sucursales de su alcance.
  if v_is_admin and not v_is_owner and not public.has_permission('orders.create', v_branch) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar pedidos en esa sucursal.');
  end if;
  v_channel := case
    when not v_is_admin then 'web'
    when v_order_type = 'para_llevar' then 'takeaway'
    when v_order_type = 'domicilio' then 'delivery'
    else 'dine_in'
  end;

  -- ================= 1b-bis) Ubicación de entrega (H15a) ================
  -- Opcional: solo en domicilio y con el mapa encendido (module_mapa, H14).
  -- Con el módulo apagado o sin `location`, se ignora: un navegador viejo
  -- o un pedido sin pin funcionan igual. La dirección en texto sigue siendo
  -- obligatoria. Se valida aquí, antes de reservar stock o escribir nada.
  if v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'location') = 'object'
     and public.is_module_enabled('module_mapa') then
    v_location   := p_order->'location';
    v_loc_lat    := round(public.try_numeric(v_location->>'lat'), 4);
    v_loc_lng    := round(public.try_numeric(v_location->>'lng'), 4);
    v_loc_source := coalesce(nullif(v_location->>'source', ''), 'pin');
    v_loc_acc    := round(public.try_numeric(v_location->>'accuracy_m'));
    if v_loc_source not in ('gps', 'pin', 'search')
       or (v_location->>'accuracy_m' is not null
           and (v_loc_acc is null or v_loc_acc not between 0 and 10000)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_location',
        'message', 'No pudimos leer la ubicación del mapa. Vuelve a marcarla.');
    end if;
    v_loc_info := public.delivery_location_info(v_loc_lat, v_loc_lng);
    if not coalesce((v_loc_info->>'ok')::boolean, false) then
      return v_loc_info;
    end if;
  end if;

  -- ================= 1b-bis-2) Tarifa de envío (DR22) ==================
  -- Con ubicación, la tarifa sale de los tramos de Configuración → Envíos
  -- según la distancia en línea recta al pin del local. Fuera del último
  -- tramo manda `delivery_fee_beyond`: se acuerda por WhatsApp (sin tarifa)
  -- o se rechaza. Sin ubicación, sin pin del local o sin tramos no hay
  -- tarifa y se acuerda por WhatsApp, como antes.
  if v_loc_info is not null then
    v_fee_quote := public.delivery_fee_quote((v_loc_info->>'distance_km')::numeric);
    if v_fee_quote->>'status' = 'quoted' then
      v_fee := (v_fee_quote->>'fee')::numeric;
      v_fee_source := 'tarifa';
    elsif v_fee_quote->>'status' = 'beyond' and v_fee_quote->>'mode' = 'reject'
          and not v_is_admin then
      return jsonb_build_object('ok', false, 'error', 'out_of_delivery_range',
        'message', 'Esa dirección está fuera de nuestra zona de entrega. Puedes retirar tu pedido en el local.');
    end if;
  end if;
  -- El admin puede fijar la tarifa a mano (pedido por teléfono, un acuerdo).
  if v_is_admin and v_order_type = 'domicilio'
     and jsonb_typeof(p_order->'delivery_fee') in ('number', 'string') then
    -- Se valida en un numeric sin límite antes de pasarlo al de dos decimales.
    v_fee_raw := round(public.try_numeric(p_order->>'delivery_fee'), 2);
    if v_fee_raw is null or v_fee_raw < 0 or v_fee_raw > 100 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La tarifa de envío va de 0 a 100 dólares.');
    end if;
    v_fee := v_fee_raw;
    v_fee_source := 'manual';
  end if;

  -- ================= 1b-ter) Cliente frecuente del local (H16) ===========
  -- Solo el admin vincula, solo con module_clientes encendido y solo si el
  -- miembro tiene vigente el consentimiento cliente_frecuente. Si no, se
  -- ignora: sin consentimiento no se vincula nada.
  if v_is_admin and public.is_module_enabled('module_clientes') then
    v_loyalty := public.try_uuid(p_order->>'loyalty_member_id');
    if v_loyalty is not null and not exists (
      select 1
      from public.customer_consents c
      join public.loyalty_members m on m.id = c.member_id
      where c.member_id = v_loyalty and c.purpose = 'cliente_frecuente'
        and c.withdrawn_at is null and m.withdrawn_at is null
    ) then
      v_loyalty := null;
    end if;
  end if;

  if v_billing_type = 'factura'
     and not public.is_valid_billing_id(p_order->>'billing_id') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos. Revisa los dígitos.');
  end if;

  -- El correo solo se pide (y se guarda) para la factura: minimización.
  v_email := case when v_billing_type = 'factura'
                  then nullif(trim(coalesce(p_order->>'billing_email', '')), '') end;
  if v_email is not null and v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El correo de facturación no es válido.');
  end if;

  if nullif(p_order->>'payment_receipt_url', '') is not null
     and not public.is_receipt_url(p_order->>'payment_receipt_url') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;

  if v_order_type = 'reserva' then
    v_reservation := public.try_timestamptz(p_order->>'reservation_at');
    if v_reservation is null or not isfinite(v_reservation)
       or v_reservation < now() - interval '5 minutes'
       or v_reservation > now() + interval '90 days' then
      return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
        'message', 'La reserva necesita una fecha y hora futuras, dentro de los próximos 90 días.');
    end if;
    if public.try_int(p_order->>'people_count') is null
       or public.try_int(p_order->>'people_count') not between 1 and 50 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica para cuántas personas es la reserva (1 a 50).');
    end if;
  end if;

  -- El teléfono es el único contacto en domicilio y reserva: el público lo
  -- necesita sí o sí. Va después de validar la fecha de la reserva para que
  -- una reserva sin fecha siga respondiendo invalid_reservation.
  if not v_is_admin and v_order_type in ('domicilio', 'reserva') and v_phone is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Necesitamos un teléfono para contactarte por tu pedido.');
  end if;

  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and 9) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La mesa debe ser un número del 1 al 9.');
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    if v_is_admin and v_order_type = 'reserva' then
      p_items := '[]'::jsonb;
    else
      return jsonb_build_object('ok', false, 'error', 'empty_cart',
        'message', 'El carrito está vacío.');
    end if;
  end if;

  if jsonb_array_length(p_items) > 50 then
    return jsonb_build_object('ok', false, 'error', 'too_many_items',
      'message', 'Máximo 50 productos distintos por pedido.');
  end if;

  select string_agg(coalesce(it->>'menu_item_id', '(vacío)'), ', ')
    into v_bad
  from jsonb_array_elements(p_items) it
  where jsonb_typeof(it) <> 'object'
     or public.try_uuid(it->>'menu_item_id') is null;
  if v_bad is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where public.try_int(coalesce(it->>'quantity', '1')) is null
       or public.try_int(coalesce(it->>'quantity', '1')) not between 1 and 99
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity',
      'message', 'La cantidad de cada producto debe estar entre 1 y 99.');
  end if;

  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where char_length(coalesce(it->>'notes', '')) > 300
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las notas de cada producto no pueden pasar de 300 caracteres.');
  end if;

  -- H28: los cambios de ingredientes de cada línea (quitar, agregar, extra)
  -- solo con el módulo encendido y validados contra los componentes del plato.
  if exists (
    select 1 from jsonb_array_elements(p_items) it
    where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0
  ) then
    if not public.is_module_enabled('module_personalizacion') then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier',
        'message', 'La personalización de platos no está disponible por ahora.');
    end if;
    select string_agg(x.e, ' ') into v_mod_err
      from (select public.order_item_modifiers_error((it->>'menu_item_id')::uuid, it->'modifiers') as e
              from jsonb_array_elements(p_items) it
             where (case when jsonb_typeof(it->'modifiers') = 'array' then jsonb_array_length(it->'modifiers') else 0 end) > 0) x
     where x.e is not null;
    if v_mod_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_modifier', 'message', v_mod_err);
    end if;
  end if;

  -- ================= 1c) Tope de pedidos sin pagar por teléfono =========
  if not v_is_admin and v_phone is not null then
    if (select count(*) from public.orders
         where regexp_replace(coalesce(customer_phone, ''), '[^0-9]', '', 'g') = v_phone
           and payment_status = 'pendiente'
           and status in ('nueva', 'preparando', 'motorizado')
           and created_at > now() - interval '24 hours') >= 5 then
      return jsonb_build_object('ok', false, 'error', 'too_many_unpaid',
        'message', 'Ya tienes varios pedidos pendientes de pago con este teléfono. Escríbenos y te ayudamos.');
    end if;
  end if;

  -- ================= 2) Estado: lo fija el servidor ====================
  if v_is_admin then
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    if p_order->>'payment_status' in ('pendiente','pagada','reembolsada') then
      v_pay_status := p_order->>'payment_status';
    end if;
    -- G03: registrar un cobro pide payments.confirm en la sucursal.
    if v_pay_status <> 'pendiente' and not v_is_owner
       and not public.has_permission('payments.confirm', v_branch) then
      return jsonb_build_object('ok', false, 'error', 'forbidden',
        'message', 'No tienes permiso para registrar cobros en esta sucursal.');
    end if;
    -- G05: con turnos de caja, el cobro en efectivo del personal entra en su
    -- turno abierto de esa sucursal (el trigger orders_cash_session lo enlaza).
    if v_pay_status = 'pagada' and v_payment = 'efectivo' and not v_is_owner
       and public.is_module_enabled('module_caja')
       and not exists (select 1 from public.cash_sessions
                        where opened_by = auth.uid() and status = 'open' and branch_id = v_branch) then
      return jsonb_build_object('ok', false, 'error', 'cash_session_required',
        'message', 'Abre tu turno de caja en esta sucursal antes de cobrar en efectivo.');
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes,
      case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'id',            gen_random_uuid(),
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes,
        'modifiers',     mo.list,
        'modifiers_label', mo.label
      ) as line,
      round(u.unit_price * r.quantity, 2) as subtotal
    from raw r
    join public.menu_items m on m.id = r.menu_item_id and m.is_active
    left join lateral (
      select e->>'label' as label, (e->>'price')::numeric as price
      from jsonb_array_elements(coalesce(m.variants, '[]'::jsonb)) e
      where r.variant_key is not null
        and (e->>'key' = r.variant_key or e->>'label' = r.variant_key)
      limit 1
    ) v on true
    -- H28: los cambios de ingredientes ya validados, con su precio y su insumo.
    cross join lateral (
      select coalesce(jsonb_agg(jsonb_build_object(
               'component_id', c.id, 'name', c.name, 'action', md->>'action',
               'price_delta', case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end,
               'inventory_item_id', c.inventory_item_id,
               'quantity_delta', case when c.inventory_item_id is null then 0
                                      when md->>'action' = 'remove' then -c.quantity_needed
                                      else c.quantity_needed end)
               order by c.sort_order, md->>'action'), '[]'::jsonb) as list,
             coalesce(sum(case when md->>'action' in ('add', 'extra') then c.extra_price else 0 end), 0) as extra,
             left(string_agg(case md->>'action'
                               when 'remove' then 'sin ' || c.name
                               when 'extra' then 'extra ' || c.name
                               else '+ ' || c.name end, ' · ' order by c.sort_order, md->>'action'), 300) as label
        from jsonb_array_elements(r.modifiers) md
        join public.menu_item_components c
          on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
    ) mo
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
        + mo.extra
      , 2) as unit_price
    ) u
    where u.unit_price > 0
  )
  select coalesce(jsonb_agg(line), '[]'::jsonb), coalesce(sum(subtotal), 0)
    into v_lines, v_total
  from resolved;

  v_in_count  := jsonb_array_length(p_items);
  v_out_count := jsonb_array_length(v_lines);
  if v_out_count <> v_in_count then
    return jsonb_build_object('ok', false, 'error', 'invalid_items',
      'message', 'Alguno de los productos ya no está disponible. Actualiza la carta.');
  end if;

  if v_total <= 0 and not (v_is_admin and v_order_type = 'reserva') then
    return jsonb_build_object('ok', false, 'error', 'invalid_total',
      'message', 'No pudimos calcular el total del pedido.');
  end if;

  -- ================= 4) Reserva de stock (solo platos con receta) ======
  with raw as (
    select (it->>'menu_item_id')::uuid as menu_item_id,
           coalesce(public.try_int(it->>'quantity'), 1) as quantity,
           case when jsonb_typeof(it->'modifiers') = 'array' then it->'modifiers' else '[]'::jsonb end as modifiers
    from jsonb_array_elements(p_items) it
  ),
  needs as (
    select rc.inventory_item_id as iid, rc.quantity_needed * r.quantity as needed
      from raw r
      join public.recipes rc on rc.menu_item_id = r.menu_item_id
    union all
    -- H28: lo que agrega o quita cada cambio de ingrediente, por componente.
    select c.inventory_item_id,
           case when md->>'action' = 'remove' then -c.quantity_needed else c.quantity_needed end * r.quantity
      from raw r
      cross join jsonb_array_elements(r.modifiers) md
      join public.menu_item_components c
        on c.id = public.try_uuid(md->>'component_id') and c.menu_item_id = r.menu_item_id
     where c.inventory_item_id is not null and c.quantity_needed > 0
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select iid, round(sum(needed), 3) as needed
      from needs
     group by iid
    having sum(needed) > 0
  ) n;

  if v_ids is not null and array_length(v_ids, 1) > 0 then
    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. array_length(v_ids, 1) loop
      select quantity, name into v_qty, v_ing from public.inventory_items where id = v_ids[i];

      if v_qty is null then
        return jsonb_build_object('ok', false, 'error', 'invalid_items',
          'message', 'Un ingrediente de tu pedido ya no existe en el inventario.');
      end if;

      if v_qty < v_needs[i] then
        select string_agg(distinct m.name, ', ')
          into v_affected
        from jsonb_array_elements(p_items) it
        join public.recipes rc on rc.menu_item_id = (it->>'menu_item_id')::uuid
        join public.menu_items m on m.id = rc.menu_item_id
        where rc.inventory_item_id = v_ids[i];

        return jsonb_build_object(
          'ok', false, 'error', 'out_of_stock',
          'item', v_affected, 'ingredient', v_ing,
          'available', v_qty, 'needed', v_needs[i],
          'message', 'Hace un momento alguien pidió lo que tú querías. Se nos acabó '
                     || coalesce(v_affected, v_ing)
                     || '. Lo sentimos mucho, por favor elige otra cosa.'
        );
      end if;
    end loop;

    -- H34: cada descuento es un movimiento de venta al costo promedio vigente.
    for i in 1 .. array_length(v_ids, 1) loop
      v_move := public.inventory_apply(v_ids[i], 'venta', -v_needs[i], null, v_order_id, null, null, now());
      if coalesce(v_move->>'ok', 'false') <> 'true' then
        return v_move;
      end if;
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  insert into public.orders (
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at, paid_by,
    subtotal, total, delivery_fee, delivery_fee_source, branch_id, channel, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at, loyalty_member_id
  ) values (
    v_order_id,
    v_client_ref,
    v_name,
    v_phone,
    -- H11a: un pedido que registra el admin no es suyo; queda sin cliente
    -- y con el admin como creador (canal «local»).
    case when v_is_admin then null else v_uid end,
    case when v_is_admin then v_uid end,
    v_order_type::public.order_type,
    v_status::public.order_status,
    v_pay_status::public.payment_status,
    v_payment::public.payment_method,
    case when v_pay_status = 'pagada' then now() end,
    case when v_pay_status = 'pagada' then v_uid end,
    v_total,
    v_total + v_fee,
    v_fee,
    v_fee_source,
    v_branch,
    v_channel,
    nullif(trim(coalesce(p_order->>'notes', '')), ''),
    case when v_order_type = 'reserva' then v_reservation end,
    case when v_order_type = 'reserva' then public.try_int(p_order->>'people_count') end,
    case when v_order_type = 'restaurante' then nullif(public.try_int(p_order->>'table_number'), 0)::smallint end,
    case when v_order_type = 'domicilio' then v_address end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'delivery_reference', '')), '') end,
    v_billing_type::public.billing_type,
    nullif(trim(coalesce(p_order->>'billing_name', '')), ''),
    case when v_billing_type = 'factura' then p_order->>'billing_id' end,
    v_email,
    case when v_billing_type = 'factura' then nullif(trim(coalesce(p_order->>'billing_address', '')), '') end,
    nullif(p_order->>'payment_receipt_url', ''),
    case when v_consumed = '{}'::jsonb then null else v_consumed end,
    v_consent,
    case when v_consent is not null then now() end,
    v_allergy,
    case when v_allergy is not null then now() end,
    v_loyalty
  );

  insert into public.order_items (
    id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes, modifiers_label
  )
  select
    (l->>'id')::uuid,
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes',
    l->>'modifiers_label'
  from jsonb_array_elements(v_lines) l;

  -- H28: los cambios de cada línea, con el nombre y el precio congelados.
  insert into public.order_item_modifiers (order_item_id, component_id, name, action, price_delta, inventory_item_id, quantity_delta)
  select (l->>'id')::uuid, public.try_uuid(md->>'component_id'), md->>'name', md->>'action',
         (md->>'price_delta')::numeric, public.try_uuid(md->>'inventory_item_id'), (md->>'quantity_delta')::numeric
    from jsonb_array_elements(v_lines) l
    cross join jsonb_array_elements(coalesce(l->'modifiers', '[]'::jsonb)) md;

  -- H15a: la ubicación validada arriba (coordenadas ya redondeadas a ~11 m).
  if v_loc_info is not null then
    insert into public.order_delivery (order_id, lat, lng, source, accuracy_m, zone_id, cell_id, distance_km)
    values (v_order_id, v_loc_lat, v_loc_lng, v_loc_source, v_loc_acc::int,
            (v_loc_info->>'zone_id')::uuid, v_loc_info->>'cell_id',
            (v_loc_info->>'distance_km')::numeric);
  end if;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total + v_fee,
    'delivery_fee', v_fee, 'items', v_out_count);

exception
  when unique_violation then
    -- Dos reintentos a la vez con la misma clave: el segundo devuelve el
    -- pedido que ganó la carrera (el stock ya se descontó una sola vez).
    if v_client_ref is not null then
      select id, total into v_existing from public.orders where client_ref = v_client_ref;
      if found then
        return jsonb_build_object('ok', true, 'order_id', v_existing.id, 'total', v_existing.total,
          'items', (select count(*) from public.order_items where order_id = v_existing.id),
          'duplicate', true);
      end if;
    end if;
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
  when others then
    raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;

revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;
comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido. Desde G03 el personal con orders.create registra pedidos en su alcance, y cobrar pide payments.confirm. Desde G05, con module_caja, cobrar en efectivo pide el turno abierto. Desde H34 cada descuento de stock es un movimiento de inventario con su costo. Desde H28 acepta por línea modifiers = [{component_id, action}] (quitar, agregar, extra) con module_personalizacion: el precio y el stock se recalculan por componente y lo que mande el cliente se ignora.';


create or replace function public.order_tax_lines(p_order uuid, p_on date)
returns table (line_no int, kind text, main_code text, description text, quantity numeric, unit_price numeric,
               rate_code text, rate numeric, base numeric, tax numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_order   public.orders%rowtype;
  v_entity  public.legal_entities%rowtype;
  v_cfg     public.sri_issuer_settings%rowtype;
  v_item    record;
  v_tax     record;
  v_tourism boolean;
  v_n       int := 0;
begin
  select * into v_order from public.orders where id = p_order;
  if not found then
    return;
  end if;
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = coalesce(v_order.branch_id, public.default_branch_id());
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  v_tourism := coalesce(v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= p_on), false);
  for v_item in
    select oi.quantity::numeric as qty, oi.subtotal, oi.name, oi.variant_label, oi.modifiers_label,
           coalesce(mi.sri_code, left(replace(mi.id::text, '-', ''), 25), 'ITEM') as code,
           coalesce(mi.tax_category, 'general') as category
      from public.order_items oi left join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = p_order
     order by oi.created_at, oi.id
  loop
    select * into v_tax from public.sri_tax_rate(v_item.category, p_on, v_entity.regime, v_tourism);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'item';
    main_code := v_item.code;
    -- H28: los cambios de ingredientes también van en la descripción de la línea.
    description := left(v_item.name || coalesce(' · ' || nullif(v_item.variant_label, ''), '')
                        || coalesce(' · ' || nullif(v_item.modifiers_label, ''), ''), 300);
    quantity := greatest(v_item.qty, 1);
    unit_price := round(v_item.subtotal / quantity / (1 + v_tax.rate / 100), 6);
    rate_code := v_tax.code;
    rate := v_tax.rate;
    base := round(quantity * unit_price, 2);
    tax := round(base * v_tax.rate / 100, 2);
    return next;
  end loop;
  -- El envío (DR22) es un servicio con IVA general.
  if coalesce(v_order.delivery_fee, 0) > 0 then
    select * into v_tax from public.sri_tax_rate('general', p_on, v_entity.regime, false);
    v_n := v_n + 1;
    line_no := v_n;
    kind := 'delivery';
    main_code := 'ENVIO';
    description := 'Servicio de entrega a domicilio';
    quantity := 1;
    unit_price := round(v_order.delivery_fee / (1 + v_tax.rate / 100), 6);
    rate_code := v_tax.code;
    rate := v_tax.rate;
    base := round(unit_price, 2);
    tax := round(base * v_tax.rate / 100, 2);
    return next;
  end if;
end $$;
revoke all on function public.order_tax_lines(uuid, date) from public, anon, authenticated;

create or replace function public.track_orders_v2(p_ids uuid[])
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_out jsonb;
begin
  if p_ids is null then
    return jsonb_build_object('ok', true, 'orders', '[]'::jsonb);
  end if;
  if not public.is_admin() and public.rate_limit_hit('track_ip_min', public.client_ip(), 60, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiadas consultas seguidas. Espera un minuto y vuelve a intentar.');
  end if;

  select coalesce(jsonb_agg(t.row_data order by t.created_at desc), '[]'::jsonb)
    into v_out
  from (
    select o.created_at,
      jsonb_build_object(
        'id', o.id, 'created_at', o.created_at, 'order_type', o.order_type,
        'status', o.status, 'payment_status', o.payment_status,
        'payment_method', o.payment_method, 'payment_verified_at', o.payment_verified_at,
        'total', o.total, 'table_number', o.table_number,
        'reservation_at', o.reservation_at, 'people_count', o.people_count,
        'customer_name', o.customer_name,
        'items', coalesce((
          select jsonb_agg(jsonb_build_object(
            'name', i.name, 'variant_label', i.variant_label, 'modifiers_label', i.modifiers_label, 'quantity', i.quantity,
            'unit_price', i.unit_price, 'subtotal', i.subtotal, 'combo', i.combo))
          from public.order_items i where i.order_id = o.id
        ), '[]'::jsonb)
      ) as row_data
    from public.orders o
    where o.id = any (p_ids[1:20])
  ) t;
  return jsonb_build_object('ok', true, 'orders', v_out);
end $fn$;
revoke all on function public.track_orders_v2(uuid[]) from public;
grant execute on function public.track_orders_v2(uuid[]) to anon, authenticated;
