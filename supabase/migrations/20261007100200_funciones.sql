-- =====================================================================
--  02 · Funciones (RPC) y funciones de trigger
--
--  Toda la lógica que afecta dinero, inventario o estados vive aquí, no
--  en el navegador: lo que manda el cliente se valida y se recalcula.
--
--  Higiene aplicada a cada función SECURITY DEFINER:
--    · set search_path = public (impide secuestro de search_path)
--    · revoke all from public + grant explícito a los roles que la usan
--    · validación de entrada ANTES de cualquier cast (un cast fallido
--      lanzaría excepción y rompería el contrato {ok:false, error})
--    · errores de negocio se devuelven como datos (decisión D6), con el
--      mensaje ya redactado en español para mostrárselo al cliente
-- =====================================================================

-- ---------------------------------------------------------------------
-- Helpers de conversión segura: devuelven NULL en vez de lanzar
-- ---------------------------------------------------------------------
create or replace function public.try_uuid(p text)
returns uuid language plpgsql immutable as $$
begin
  if p is null or p !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return null;
  end if;
  return p::uuid;
end $$;

create or replace function public.try_timestamptz(p text)
returns timestamptz language plpgsql immutable as $$
begin
  return p::timestamptz;
exception when others then
  return null;
end $$;

create or replace function public.try_int(p text)
returns integer language plpgsql immutable as $$
begin
  if p is null or p !~ '^-?[0-9]{1,9}$' then return null; end if;
  return p::integer;
end $$;

create or replace function public.try_numeric(p text)
returns numeric language plpgsql immutable as $$
begin
  if p is null or p !~ '^-?[0-9]{1,12}(\.[0-9]{1,6})?$' then return null; end if;
  return p::numeric;
end $$;

-- ---------------------------------------------------------------------
-- is_admin() · ¿la sesión actual es administrador?
--   SECURITY DEFINER para que las policies de `profiles` no se llamen a sí
--   mismas (recursión infinita de RLS).
-- ---------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- ---------------------------------------------------------------------
-- set_updated_at() · trigger genérico
-- ---------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------------
-- handle_new_user() · crea el perfil al registrarse
--   SIEMPRE con rol 'cliente'. El admin se promueve con un paso explícito
--   del dueño (ver supabase/README.md): si el trigger ascendiera por correo,
--   cualquiera que se registrara con ese correo antes que el dueño entraría
--   al panel con todo.
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  -- Permiso temporal para que el guardián de perfiles deje pasar este insert.
  perform set_config('ojo.bypass_profile_guard', '1', true);
  begin
    insert into public.profiles (id, email, full_name, phone, cedula, role)
    values (
      new.id,
      new.email,
      left(coalesce(new.raw_user_meta_data->>'full_name', ''), 120),
      left(new.raw_user_meta_data->>'phone', 30),
      case when (new.raw_user_meta_data->>'cedula') ~ '^[0-9]{10}([0-9]{3})?$'
           then new.raw_user_meta_data->>'cedula' end,
      'cliente'::public.profile_role
    );
  exception
    when unique_violation then null;
    when others then
      raise warning 'handle_new_user falló para %: % / %', new.id, sqlstate, sqlerrm;
  end;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- guard_profile() · RLS filtra FILAS, no COLUMNAS. Este trigger impide que
--   un usuario cambie su propio rol o su correo (ambos abrirían la puerta a
--   convertirse en admin). Cubre INSERT y UPDATE.
-- ---------------------------------------------------------------------
create or replace function public.guard_profile()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  -- Excepciones: el trigger de registro y las conexiones directas del dueño
  -- (SQL Editor / psql). Se distingue por session_user y NO por current_user:
  -- al ser SECURITY DEFINER, current_user siempre sería el dueño de la función.
  if coalesce(current_setting('ojo.bypass_profile_guard', true), '') = '1'
     or session_user in ('postgres', 'supabase_admin') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.role <> 'cliente' and not public.is_admin() then
      raise exception 'No puedes crear un perfil con ese rol.' using errcode = '42501';
    end if;
    return new;
  end if;

  -- UPDATE
  if new.id is distinct from old.id then
    raise exception 'No se puede cambiar el id de un perfil.' using errcode = '42501';
  end if;
  if new.role is distinct from old.role and not public.is_admin() then
    raise exception 'No puedes cambiar el rol de una cuenta.' using errcode = '42501';
  end if;
  if new.email is distinct from old.email and not public.is_admin() then
    raise exception 'El correo se cambia desde la configuración de tu cuenta, no desde el perfil.' using errcode = '42501';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- order_status_guard() · máquina de estados mínima + invariante de stock
--   · Cancelar devuelve el stock UNA sola vez (stock_restored_at).
--   · Reactivar (cancelada → nueva|preparando) vuelve a reservar el stock;
--     si ya no alcanza, la reactivación se rechaza con mensaje claro.
--   · Desde cancelada no se puede saltar a otro estado.
-- ---------------------------------------------------------------------
create or replace function public.order_status_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_ids   uuid[];
  v_needs numeric[];
  v_qty   numeric;
  v_name  text;
  k       text;
  v       numeric;
  i       int;
begin
  if new.status = old.status then
    return new;
  end if;

  if old.status = 'cancelada' and new.status not in ('nueva', 'preparando') then
    raise exception 'Un pedido cancelado solo puede reactivarse como nuevo o en preparación.'
      using errcode = 'P0001';
  end if;

  -- Cancelación: devolver lo descontado (si no se devolvió ya)
  if new.status = 'cancelada' then
    if new.stock_consumed is not null and new.stock_restored_at is null then
      for k, v in select key, (value #>> '{}')::numeric from jsonb_each(new.stock_consumed) loop
        update public.inventory_items
           set quantity = quantity + v, updated_at = now()
         where id = k::uuid;
      end loop;
      new.stock_restored_at := now();
    end if;
    return new;
  end if;

  -- Reactivación: volver a reservar lo que se había devuelto
  if old.status = 'cancelada'
     and new.stock_consumed is not null
     and new.stock_restored_at is not null then

    select array_agg(key::uuid order by key), array_agg((value #>> '{}')::numeric order by key)
      into v_ids, v_needs
    from jsonb_each(new.stock_consumed);

    perform 1 from public.inventory_items where id = any(v_ids) order by id for update;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      select quantity, name into v_qty, v_name from public.inventory_items where id = v_ids[i];
      if v_qty is not null and v_qty < v_needs[i] then
        raise exception 'No se puede reactivar el pedido: no alcanza el stock de % (hay %, se necesitan %).',
          v_name, v_qty, v_needs[i] using errcode = 'P0001';
      end if;
    end loop;

    for i in 1 .. coalesce(array_length(v_ids, 1), 0) loop
      update public.inventory_items
         set quantity = quantity - v_needs[i], updated_at = now()
       where id = v_ids[i];
    end loop;
    new.stock_restored_at := null;
  end if;

  return new;
end $$;

-- ---------------------------------------------------------------------
-- restore_stock_on_delete() · borrar un pedido activo también devuelve stock
-- ---------------------------------------------------------------------
create or replace function public.restore_stock_on_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare k text; v numeric;
begin
  if old.stock_consumed is not null and old.stock_restored_at is null then
    for k, v in select key, (value #>> '{}')::numeric from jsonb_each(old.stock_consumed) loop
      update public.inventory_items
         set quantity = quantity + v, updated_at = now()
       where id = k::uuid;
    end loop;
  end if;
  return old;
end $$;

-- ---------------------------------------------------------------------
-- log_order_delete() · el borrado también deja rastro (AFTER DELETE)
-- ---------------------------------------------------------------------
create or replace function public.log_order_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.order_events (order_id, actor, event, from_status, from_payment, note)
  values (old.id, auth.uid(), 'eliminado', old.status, old.payment_status,
          left('total ' || old.total::text || ' · ' || old.customer_name, 300));
  return old;
end $$;

-- ---------------------------------------------------------------------
-- log_order_event() · pista de auditoría de pedidos
-- ---------------------------------------------------------------------
create or replace function public.log_order_event()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.order_events (order_id, actor, event, to_status, to_payment)
    values (new.id, auth.uid(), 'creado', new.status, new.payment_status);
  else
    if new.status is distinct from old.status then
      insert into public.order_events (order_id, actor, event, from_status, to_status)
      values (new.id, auth.uid(), 'estado', old.status, new.status);
    end if;
    if new.payment_status is distinct from old.payment_status then
      insert into public.order_events (order_id, actor, event, from_payment, to_payment)
      values (new.id, auth.uid(), 'pago', old.payment_status, new.payment_status);
    end if;
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------------
-- create_order(p_order, p_items) · ÚNICA vía pública para crear pedidos
--
--   1. Valida la forma de TODO antes de castear nada.
--   2. Recalcula precios desde menu_items (variantes y combo incluidos);
--      lo que mande el cliente sobre dinero se ignora.
--   3. El público siempre nace 'nueva' / 'pendiente'; solo is_admin() puede
--      fijar otros valores (cobra en caja) y crear reservas sin platos.
--   4. Suma ingredientes según recipes, bloquea inventario con FOR UPDATE
--      ordenado por id (sin deadlocks) y verifica TODO antes de escribir.
--   5. Devuelve {ok:false, error, message} ante cualquier rechazo; nunca
--      deja escritura parcial.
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
  v_order_type   text;
  v_payment      text;
  v_billing_type text;
  v_status       text := 'nueva';
  v_pay_status   text := 'pendiente';
  v_name         text;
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
  v_bad          text;
  i              int;
begin
  v_is_admin := public.is_admin();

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

  -- Longitudes (reflejan los CHECK de la tabla, pero con mensaje amable)
  if char_length(v_name) > 120
     or char_length(coalesce(p_order->>'customer_phone', '')) > 30
     or char_length(coalesce(p_order->>'notes', '')) > 500
     or char_length(coalesce(p_order->>'address', '')) > 300
     or char_length(coalesce(p_order->>'delivery_reference', '')) > 300
     or char_length(coalesce(p_order->>'billing_name', '')) > 120
     or char_length(coalesce(p_order->>'billing_email', '')) > 254
     or char_length(coalesce(p_order->>'billing_address', '')) > 300
     or char_length(coalesce(p_order->>'payment_receipt_url', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Alguno de los datos es demasiado largo.');
  end if;

  if v_billing_type = 'factura'
     and coalesce(p_order->>'billing_id', '') !~ '^[0-9]{10}([0-9]{3})?$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos.');
  end if;

  -- Solo se aceptan URLs de comprobante del bucket de ESTE proyecto: evita
  -- que el admin abra con confianza un enlace a un sitio ajeno.
  if nullif(p_order->>'payment_receipt_url', '') is not null
     and not public.is_receipt_url(p_order->>'payment_receipt_url') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El comprobante no tiene una dirección válida.');
  end if;

  if v_order_type = 'reserva' then
    v_reservation := public.try_timestamptz(p_order->>'reservation_at');
    if v_reservation is null or v_reservation < now() - interval '5 minutes' then
      return jsonb_build_object('ok', false, 'error', 'invalid_reservation',
        'message', 'La reserva necesita una fecha y hora futuras.');
    end if;
    if public.try_int(p_order->>'people_count') is null
       or public.try_int(p_order->>'people_count') not between 1 and 50 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Indica para cuántas personas es la reserva (1 a 50).');
    end if;
  end if;

  if v_order_type = 'restaurante'
     and nullif(p_order->>'table_number', '') is not null
     and (public.try_int(p_order->>'table_number') is null
          or public.try_int(p_order->>'table_number') not between 1 and 9) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La mesa debe ser un número del 1 al 9.');
  end if;

  -- Items: forma, ids y cantidades
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    if v_is_admin and v_order_type = 'reserva' then
      p_items := '[]'::jsonb;   -- el admin puede apartar mesa sin platos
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

  -- ================= 2) Estado: lo fija el servidor ====================
  if v_is_admin then
    -- 'cancelada' no se admite al CREAR: nacería con el stock descontado y
    -- sin nadie que lo devuelva (el trigger solo actúa en transiciones).
    if p_order->>'status' in ('nueva','preparando','motorizado','retirada','entregado') then
      v_status := p_order->>'status';
    end if;
    if p_order->>'payment_status' in ('pendiente','pagada','reembolsada') then
      v_pay_status := p_order->>'payment_status';
    end if;
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
      -- Sin cast a boolean: un valor basura ("sí", "x") no debe lanzar.
      (lower(coalesce(it->>'combo', 'false')) in ('true', 't', '1')) as combo,
      nullif(trim(coalesce(it->>'notes', '')), '')            as notes
    from jsonb_array_elements(p_items) it
  ),
  resolved as (
    select
      jsonb_build_object(
        'menu_item_id',  r.menu_item_id,
        'name',          m.name || case when r.combo then ' (Combo)' else '' end,
        'variant_label', v.label,
        'quantity',      r.quantity,
        'unit_price',    u.unit_price,
        'subtotal',      round(u.unit_price * r.quantity, 2),
        'combo',         r.combo,
        'notes',         r.notes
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
    cross join lateral (
      select round(
        coalesce(v.price, m.price, 0)
        + case when r.combo then coalesce(m.combo_extra_price, 0) else 0 end
      , 2) as unit_price
    ) u
    -- Un plato con variantes sin variante válida da 0: se descarta y el
    -- conteo de abajo lo convierte en error explícito en vez de cobrar $0.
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
           coalesce(public.try_int(it->>'quantity'), 1) as quantity
    from jsonb_array_elements(p_items) it
  )
  select array_agg(iid order by iid), array_agg(needed order by iid)
    into v_ids, v_needs
  from (
    select rc.inventory_item_id as iid,
           round(sum(rc.quantity_needed * r.quantity), 3) as needed
    from raw r
    join public.recipes rc on rc.menu_item_id = r.menu_item_id
    group by rc.inventory_item_id
    having sum(rc.quantity_needed * r.quantity) > 0
  ) n;

  if v_ids is not null and array_length(v_ids, 1) > 0 then
    -- Bloqueo ordenado por id: pedidos simultáneos se forman en fila en vez
    -- de trabarse entre ellos (deadlock).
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

    for i in 1 .. array_length(v_ids, 1) loop
      update public.inventory_items
         set quantity = quantity - v_needs[i], updated_at = now()
       where id = v_ids[i];
    end loop;

    select coalesce(jsonb_object_agg(t.id::text, t.n), '{}'::jsonb)
      into v_consumed
    from unnest(v_ids, v_needs) as t(id, n);
  end if;

  -- ================= 5) Escritura =====================================
  insert into public.orders (
    id, customer_name, customer_phone, customer_id,
    order_type, status, payment_status, payment_method, paid_at,
    subtotal, total, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed
  ) values (
    v_order_id,
    v_name,
    nullif(trim(coalesce(p_order->>'customer_phone', '')), ''),
    v_uid,
    v_order_type::public.order_type,
    v_status::public.order_status,
    v_pay_status::public.payment_status,
    v_payment::public.payment_method,
    case when v_pay_status = 'pagada' then now() end,
    v_total,
    v_total,
    nullif(trim(coalesce(p_order->>'notes', '')), ''),
    case when v_order_type = 'reserva' then v_reservation end,
    case when v_order_type = 'reserva' then public.try_int(p_order->>'people_count') end,
    case when v_order_type = 'restaurante' then nullif(public.try_int(p_order->>'table_number'), 0)::smallint end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'address', '')), '') end,
    case when v_order_type = 'domicilio' then nullif(trim(coalesce(p_order->>'delivery_reference', '')), '') end,
    v_billing_type::public.billing_type,
    nullif(trim(coalesce(p_order->>'billing_name', '')), ''),
    case when v_billing_type = 'factura' then p_order->>'billing_id' end,
    nullif(trim(coalesce(p_order->>'billing_email', '')), ''),
    case when v_billing_type = 'factura' then nullif(trim(coalesce(p_order->>'billing_address', '')), '') end,
    nullif(p_order->>'payment_receipt_url', ''),
    case when v_consumed = '{}'::jsonb then null else v_consumed end
  );

  insert into public.order_items (
    order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal, combo, notes
  )
  select
    v_order_id,
    (l->>'menu_item_id')::uuid,
    l->>'name',
    l->>'variant_label',
    (l->>'quantity')::int,
    (l->>'unit_price')::numeric,
    (l->>'subtotal')::numeric,
    (l->>'combo')::boolean,
    l->>'notes'
  from jsonb_array_elements(v_lines) l;

  return jsonb_build_object('ok', true, 'order_id', v_order_id, 'total', v_total, 'items', v_out_count);

exception when others then
  -- Cualquier error inesperado revierte TODO lo anterior (subtransacción) y
  -- se devuelve como dato; el detalle técnico queda en los logs de Postgres.
  raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;

revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;

comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo.';

-- ---------------------------------------------------------------------
-- register_purchase(p, p_apply_stock) · compra + inventario en UNA transacción
--   Reemplaza el leer-modificar-escribir del navegador (lost update) por una
--   actualización relativa (quantity = quantity + x).
-- ---------------------------------------------------------------------
create or replace function public.register_purchase(p jsonb, p_apply_stock boolean default true)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_name   text;
  v_unit   text;
  v_qty    numeric;
  v_price  numeric;
  v_at     timestamptz;
  v_inv    uuid;
  v_pid    uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador registra compras.');
  end if;

  v_name  := nullif(trim(coalesce(p->>'item_name', '')), '');
  v_unit  := coalesce(nullif(trim(coalesce(p->>'unit', '')), ''), 'unidad');
  v_qty   := public.try_numeric(p->>'quantity');
  v_price := coalesce(public.try_numeric(p->>'unit_price'), 0);
  v_at    := coalesce(public.try_timestamptz(p->>'purchased_at'), now());
  v_inv   := public.try_uuid(p->>'inventory_item_id');

  if v_name is null or char_length(v_name) > 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El nombre del producto es obligatorio (máx. 120).');
  end if;
  if v_qty is null or v_qty <= 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_quantity', 'message', 'La cantidad debe ser mayor que cero.');
  end if;
  if v_price < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El precio no puede ser negativo.');
  end if;
  if char_length(coalesce(p->>'notes', '')) > 500 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Las notas no pueden pasar de 500 caracteres.');
  end if;

  if p_apply_stock then
    if v_inv is null then
      select id into v_inv from public.inventory_items where name = v_name;
    end if;
    if v_inv is not null then
      update public.inventory_items
         set quantity = quantity + v_qty, updated_at = now()
       where id = v_inv;
      if not found then
        return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El ítem de inventario ya no existe.');
      end if;
    else
      insert into public.inventory_items (name, unit, quantity, category)
      values (v_name, v_unit, v_qty, 'otros')
      returning id into v_inv;
    end if;
  end if;

  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, notes)
  values (v_name, v_inv, v_qty, v_unit, v_price, v_at, nullif(trim(coalesce(p->>'notes', '')), ''))
  returning id into v_pid;

  return jsonb_build_object('ok', true, 'purchase_id', v_pid, 'inventory_item_id', v_inv);
exception when others then
  raise warning 'register_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo registrar la compra.');
end;
$fn$;

revoke all on function public.register_purchase(jsonb, boolean) from public;
grant execute on function public.register_purchase(jsonb, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- set_recipe(menu_item, target_batch, rows) · receta completa en UNA transacción
--   rows: [{inventory_item_id, quantity_needed}]
-- ---------------------------------------------------------------------
create or replace function public.set_recipe(p_menu_item_id uuid, p_target_batch integer, p_rows jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_n int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador edita recetas.');
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La receta debe ser una lista de ingredientes.');
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_rows) r
    where public.try_uuid(r->>'inventory_item_id') is null
       or public.try_numeric(r->>'quantity_needed') is null
       or public.try_numeric(r->>'quantity_needed') <= 0
  ) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Cada ingrediente necesita un id válido y una cantidad mayor que cero.');
  end if;

  update public.menu_items
     set target_batch = greatest(0, coalesce(p_target_batch, 0)), updated_at = now()
   where id = p_menu_item_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'invalid_items', 'message', 'El plato no existe.');
  end if;

  delete from public.recipes
   where menu_item_id = p_menu_item_id
     and inventory_item_id not in (
       select (r->>'inventory_item_id')::uuid from jsonb_array_elements(p_rows) r
     );

  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed)
  select p_menu_item_id, (r->>'inventory_item_id')::uuid, round((r->>'quantity_needed')::numeric, 3)
  from jsonb_array_elements(p_rows) r
  on conflict (menu_item_id, inventory_item_id)
  do update set quantity_needed = excluded.quantity_needed;

  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'rows', v_n);
exception when others then
  raise warning 'set_recipe falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo guardar la receta.');
end;
$fn$;

revoke all on function public.set_recipe(uuid, integer, jsonb) from public;
grant execute on function public.set_recipe(uuid, integer, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- track_orders(ids) · seguimiento público por link (uuid no adivinable)
--   Devuelve solo campos seguros: nada de facturación ni comprobantes.
-- ---------------------------------------------------------------------
create or replace function public.track_orders(p_ids uuid[])
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(t.row_data order by t.created_at desc), '[]'::jsonb)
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
            'name', i.name, 'variant_label', i.variant_label, 'quantity', i.quantity,
            'unit_price', i.unit_price, 'subtotal', i.subtotal, 'combo', i.combo))
          from public.order_items i where i.order_id = o.id
        ), '[]'::jsonb)
      ) as row_data
    from public.orders o
    where o.id = any (p_ids[1:20])   -- máximo 20 ids por llamada (anti-abuso)
  ) t;
$$;
revoke all on function public.track_orders(uuid[]) from public;
grant execute on function public.track_orders(uuid[]) to anon, authenticated;

-- ---------------------------------------------------------------------
-- daily_points(from, to) · agregación diaria en zona Ecuador, en SQL
--   Evita el tope de 1 000 filas de PostgREST que silenciosamente
--   subestimaba los totales al sumar en el navegador/servidor Next.
-- ---------------------------------------------------------------------
create or replace function public.daily_points(p_from date, p_to date)
returns table (day date, revenue numeric, collected numeric, purchases numeric, orders_count integer)
language sql stable security definer
set search_path = public
as $$
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ),
  o as (
    select (created_at at time zone 'America/Guayaquil')::date as day,
           sum(total) as revenue,
           sum(total) filter (where payment_status = 'pagada') as collected,
           count(*)::int as n
    from public.orders
    where status <> 'cancelada'
      and created_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and created_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  ),
  p as (
    select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as purchases
    from public.purchases
    where purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  where public.is_admin()
  order by days.day;
$$;
revoke all on function public.daily_points(date, date) from public;
grant execute on function public.daily_points(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- export_my_data() · derecho de acceso y portabilidad (LOPDP)
-- ---------------------------------------------------------------------
create or replace function public.export_my_data()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'exported_at', now(),
    'profile', (select to_jsonb(p) - 'role' from public.profiles p where p.id = auth.uid()),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o) - 'stock_consumed' - 'stock_restored_at' || jsonb_build_object(
        'items', (select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) from public.order_items i where i.order_id = o.id)
      ) order by o.created_at desc)
      from public.orders o where o.customer_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;
revoke all on function public.export_my_data() from public;
grant execute on function public.export_my_data() to authenticated;

-- ---------------------------------------------------------------------
-- delete_my_account() · derecho de eliminación (LOPDP)
--   Anonimiza los datos personales de los pedidos (la contabilidad conserva
--   montos y fechas) y elimina la cuenta de auth (cascada al perfil).
-- ---------------------------------------------------------------------
create or replace function public.delete_my_account()
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare v_uid uuid := auth.uid(); v_n int; v_q int := 0;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Debes iniciar sesión.');
  end if;
  if public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'La cuenta de administrador no se elimina desde aquí.');
  end if;

  -- Los comprobantes contienen datos bancarios del cliente. Supabase no
  -- permite borrar objetos de Storage desde SQL (storage.protect_delete),
  -- así que se desvinculan del pedido y su ruta queda en cola para que el
  -- admin los borre por la API (policy receipts_delete_admin).
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(payment_receipt_url), 'delete_my_account'
    from public.orders
   where customer_id = v_uid
     and public.receipt_path(payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_q = row_count;

  update public.orders set
    customer_name = 'Cliente eliminado', customer_phone = null, notes = null,
    address = null, delivery_reference = null,
    billing_name = null, billing_id = null, billing_email = null, billing_address = null,
    payment_receipt_url = null,
    customer_id = null
  where customer_id = v_uid;
  get diagnostics v_n = row_count;

  delete from auth.users where id = v_uid;
  return jsonb_build_object('ok', true, 'orders_anonymized', v_n, 'receipts_queued', v_q);
exception when others then
  raise warning 'delete_my_account falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos eliminar la cuenta. Escríbenos y lo hacemos a mano.');
end;
$fn$;
revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;
