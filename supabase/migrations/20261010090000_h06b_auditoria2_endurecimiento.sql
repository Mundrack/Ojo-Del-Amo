-- =====================================================================
-- H06b (docs/21, bloque 2c) · Correcciones de la auditoría 2, parte A
--
-- Cierra en la base lo que docs/26 encontró alrededor de create_order y de
-- los límites por IP. Todo es «expand»: agrega columnas, funciones y un
-- CHECK sin validar; no borra nada. Idempotente.
--
--   · client_ip(): ya no confía en el PRIMER valor de x-forwarded-for (lo
--     escribe el cliente). Orden: cf-connecting-ip (lo pone Cloudflare
--     delante de Supabase), x-real-ip (lo pone el proxy), ÚLTIMO valor de
--     x-forwarded-for (el que añade el proxy), 'unknown'. (seguridad-bd-1)
--   · request_ip_headers(): diagnóstico solo para el admin, para confirmar
--     en producción qué cabecera trae la IP real (DR41).
--   · create_order: tope global por ventana; pedido idempotente con
--     client_ref (DR42, rutas-errores-5); teléfono de 7 a 15 dígitos y
--     obligatorio para domicilio y reserva; dirección obligatoria en
--     domicilio; reserva con tope de 90 días; correo de factura válido;
--     billing_email solo con factura; consent_outdated si la versión
--     aceptada es anterior a app_settings.privacy_version. (regla B12)
--   · track_orders_v2: devuelve {ok, orders} y distingue rate_limited de
--     «no existe». track_orders queda hasta que la web deje de usarla.
--   · Trigger: paid_at y payment_verified_at los fija el servidor.
--   · set_recipe: rechaza ingredientes repetidos con mensaje claro.
--   · discard_receipt: solo encola objetos que existen (not_found si no).
--   · anonymize_old_orders: cancela antes los pedidos abandonados (DR39:
--     3 días para «nueva» sin pagar, 7 para los demás; reservas por su
--     fecha) y así devuelven stock y entran en la retención.
--   · guard_profile: no acepta una versión de la política anterior a la
--     vigente.
--   · CHECK orders_domicilio_address_chk (NOT VALID: se valida en una
--     migración posterior, después de revisar los datos).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) Configuración nueva en app_settings
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values
  ('privacy_version',     '"2026-10-09"'::jsonb),
  ('abandoned_new_days',  '3'::jsonb),
  ('abandoned_other_days','7'::jsonb)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- 1) client_ip(): la IP la pone el proxy, no el cliente
-- ---------------------------------------------------------------------
create or replace function public.client_ip()
returns text
language plpgsql stable
as $$
declare h jsonb; v text; xff text[];
begin
  begin
    h := current_setting('request.headers', true)::jsonb;
  exception when others then
    return 'unknown';
  end;
  if h is null then return 'unknown'; end if;
  -- Cloudflare (delante de Supabase) escribe esta cabecera y pisa la que
  -- traiga el cliente.
  v := nullif(trim(coalesce(h->>'cf-connecting-ip', '')), '');
  -- El proxy (Kong) pone la IP de quien se conectó a él.
  if v is null then v := nullif(trim(coalesce(h->>'x-real-ip', '')), ''); end if;
  -- Último valor de x-forwarded-for: el que añade el proxy; el primero lo
  -- escribe el cliente y se puede inventar.
  if v is null then
    xff := regexp_split_to_array(coalesce(h->>'x-forwarded-for', ''), '\s*,\s*');
    v := nullif(trim(coalesce(xff[array_upper(xff, 1)], '')), '');
  end if;
  if v is null then return 'unknown'; end if;
  return left(v, 45);
end $$;
revoke all on function public.client_ip() from public, anon, authenticated;

-- Diagnóstico para el admin: qué cabeceras de IP llegan de verdad (DR41).
-- Devuelve solo las cabeceras de la propia petición del admin.
create or replace function public.request_ip_headers()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $fn$
declare h jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador puede ver este diagnóstico.');
  end if;
  begin
    h := current_setting('request.headers', true)::jsonb;
  exception when others then
    h := null;
  end;
  return jsonb_build_object(
    'ok', true,
    'client_ip', public.client_ip(),
    'cf_connecting_ip', h->>'cf-connecting-ip',
    'x_real_ip', h->>'x-real-ip',
    'x_forwarded_for', h->>'x-forwarded-for',
    'header_names', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb)
                       from jsonb_object_keys(coalesce(h, '{}'::jsonb)) k)
  );
end $fn$;
revoke all on function public.request_ip_headers() from public, anon;
grant execute on function public.request_ip_headers() to authenticated;
comment on function public.request_ip_headers() is
  'Solo admin. Muestra las cabeceras de IP de la propia petición para confirmar qué usa client_ip() en producción (H06b, DR41).';

-- ---------------------------------------------------------------------
-- 2) orders: client_ref (idempotencia) y dirección obligatoria en domicilio
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists client_ref uuid;
create unique index if not exists orders_client_ref_key
  on public.orders (client_ref) where client_ref is not null;
comment on column public.orders.client_ref is
  'Clave de idempotencia que genera el navegador al abrir el checkout (H06b, DR42): si llega dos veces, se devuelve el mismo pedido.';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'orders_domicilio_address_chk') then
    alter table public.orders
      add constraint orders_domicilio_address_chk
      check (order_type <> 'domicilio' or address is not null or anonymized_at is not null)
      not valid;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 3) paid_at y payment_verified_at los fija el servidor (seguridad-bd-13)
-- ---------------------------------------------------------------------
create or replace function public.orders_payment_timestamps()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if new.payment_status is distinct from old.payment_status then
    if new.payment_status = 'pagada' then
      new.paid_at := now();
      new.payment_verified_at := case when new.payment_method = 'transferencia' then now() end;
    elsif new.payment_status = 'pendiente' then
      new.paid_at := null;
      new.payment_verified_at := null;
    else
      -- reembolsada: se conserva cuándo se cobró
      new.paid_at := old.paid_at;
      new.payment_verified_at := old.payment_verified_at;
    end if;
  else
    new.paid_at := old.paid_at;
    new.payment_verified_at := old.payment_verified_at;
  end if;
  return new;
end $$;
drop trigger if exists trg_orders_payment_timestamps on public.orders;
create trigger trg_orders_payment_timestamps
  before update on public.orders
  for each row execute function public.orders_payment_timestamps();

-- ---------------------------------------------------------------------
-- 4) create_order · versión de la Fase 4 + H06b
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
  v_bad          text;
  i              int;
begin
  v_is_admin := public.is_admin();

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
  end if;

  -- ================= 3) Precios desde la base ==========================
  with raw as (
    select
      (it->>'menu_item_id')::uuid                             as menu_item_id,
      coalesce(nullif(it->>'variant_key', ''), nullif(it->>'variant_label', '')) as variant_key,
      coalesce(public.try_int(it->>'quantity'), 1)            as quantity,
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
    id, client_ref, customer_name, customer_phone, customer_id,
    order_type, status, payment_status, payment_method, paid_at,
    subtotal, total, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at
  ) values (
    v_order_id,
    v_client_ref,
    v_name,
    v_phone,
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
    case when v_allergy is not null then now() end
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo.';

-- ---------------------------------------------------------------------
-- 5) track_orders_v2 · distingue el límite de «no existe» (rutas-errores-1)
-- ---------------------------------------------------------------------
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
            'name', i.name, 'variant_label', i.variant_label, 'quantity', i.quantity,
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
comment on function public.track_orders_v2(uuid[]) is
  'Seguimiento público por enlace: {ok:true, orders:[…]} con solo campos seguros, o {ok:false, error:rate_limited}. Reemplaza a track_orders (H06b).';

-- ---------------------------------------------------------------------
-- 6) set_recipe · ingrediente repetido con mensaje claro (validacion-6)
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
  if (select count(*) <> count(distinct r->>'inventory_item_id') from jsonb_array_elements(p_rows) r) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Hay un ingrediente repetido en la receta.');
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
revoke all on function public.set_recipe(uuid, integer, jsonb) from public, anon;
grant execute on function public.set_recipe(uuid, integer, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 7) discard_receipt · solo objetos que existen (seguridad-bd-12)
-- ---------------------------------------------------------------------
create or replace function public.discard_receipt(p_path text)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
begin
  if p_path is null
     or p_path !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ruta de comprobante no válida.');
  end if;
  if not public.is_admin() and public.rate_limit_hit('discard_ip_min', public.client_ip(), 20, 60) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiados intentos seguidos. Espera un minuto.');
  end if;
  if exists (
    select 1 from public.orders
    where public.receipt_path(payment_receipt_url) = p_path
  ) then
    return jsonb_build_object('ok', false, 'error', 'in_use',
      'message', 'El comprobante pertenece a un pedido.');
  end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id = 'payment-receipts' and name = p_path
  ) then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Ese comprobante no existe.');
  end if;
  insert into public.receipt_cleanup_queue (path, reason)
  values (p_path, 'orphan')
  on conflict (path) do nothing;
  return jsonb_build_object('ok', true);
end $fn$;
revoke all on function public.discard_receipt(text) from public;
grant execute on function public.discard_receipt(text) to anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) anonymize_old_orders · primero cancela los abandonados (DR39)
-- ---------------------------------------------------------------------
create or replace function public.anonymize_old_orders(
  p_contact_days  int default 90,
  p_billing_years int default 7
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_uid        uuid := auth.uid();
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_new_days   int;
  v_other_days int;
  v_id         uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ejecuta la política de conservación.');
  end if;
  if p_contact_days is null or p_contact_days < 30 or p_billing_years is null or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
  --    el stock y deja el evento) y así entran en la retención de abajo.
  --    Las reservas cuentan desde su fecha, no desde que se pidieron.
  v_new_days   := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_new_days'), 3);
  v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
  for v_id in
    select id from public.orders
     where anonymized_at is null
       and (
         (status = 'nueva' and payment_status = 'pendiente'
          and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_new_days, 1)))
         or
         (status in ('preparando', 'motorizado', 'retirada')
          and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1)))
       )
  loop
    begin
      update public.orders set status = 'cancelada' where id = v_id;
      v_cancelled := v_cancelled + 1;
    exception when others then
      raise warning 'anonymize_old_orders no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
    end;
  end loop;

  -- a) Pedidos cerrados con datos de contacto vencidos.
  select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
    from public.orders
   where anonymized_at is null
     and status in ('entregado', 'cancelada')
     and created_at < now() - make_interval(days => p_contact_days);

  -- b) Sus comprobantes, a la cola de borrado del bucket.
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(payment_receipt_url), 'retention'
    from public.orders
   where id = any(v_ids)
     and public.receipt_path(payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_receipts = row_count;

  -- c) Contacto operativo.
  update public.orders
     set customer_phone = null, address = null, delivery_reference = null,
         notes = null, allergy_notes = null, health_consent_at = null,
         payment_receipt_url = null,
         customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
         billing_name  = case when billing_type = 'factura' then billing_name end,
         billing_email = case when billing_type = 'factura' then billing_email end,
         anonymized_at = now()
   where id = any(v_ids);

  update public.order_items set notes = null
   where order_id = any(v_ids) and notes is not null;

  insert into public.order_events (order_id, event, actor, note)
  select unnest(v_ids), 'anonimizado', v_uid,
         format('Conservación: datos de contacto retirados a los %s días', p_contact_days);

  -- d) Facturación, pasados los años de obligación tributaria.
  update public.orders
     set customer_name = 'Cliente', billing_name = null, billing_id = null,
         billing_email = null, billing_address = null
   where billing_type = 'factura'
     and created_at < now() - make_interval(years => p_billing_years)
     and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
          or billing_email is not null or billing_address is not null);
  get diagnostics v_billing = row_count;

  return jsonb_build_object('ok', true,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts);
exception when others then
  raise warning 'anonymize_old_orders falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo ejecutar la política de conservación.');
end;
$fn$;
revoke all on function public.anonymize_old_orders(int, int) from public, anon;
grant execute on function public.anonymize_old_orders(int, int) to authenticated;

comment on function public.anonymize_old_orders(int, int) is
  'Política de conservación LOPDP: cancela los pedidos abandonados (app_settings abandoned_*_days), retira el contacto de pedidos cerrados a los N días, la facturación a los N años y encola los comprobantes. Solo admin.';

-- ---------------------------------------------------------------------
-- 9) guard_profile · la versión aceptada no puede ser anterior a la vigente
-- ---------------------------------------------------------------------
create or replace function public.guard_profile()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare v_policy text;
begin
  if coalesce(current_setting('ojo.bypass_profile_guard', true), '') = '1'
     or session_user in ('postgres', 'supabase_admin') then
    return new;
  end if;

  select value #>> '{}' into v_policy from public.app_settings where key = 'privacy_version';

  if tg_op = 'INSERT' then
    if new.role <> 'cliente' and not public.is_admin() then
      raise exception 'No puedes crear un perfil con ese rol.' using errcode = '42501';
    end if;
    if new.cedula is not null and not public.is_valid_billing_id(new.cedula) then
      raise exception 'La cédula no es válida: revisa los dígitos.' using errcode = 'P0001';
    end if;
    new.consent_at := case when new.consent_version is not null then now() end;
    return new;
  end if;

  if new.id is distinct from old.id then
    raise exception 'No se puede cambiar el id de un perfil.' using errcode = '42501';
  end if;
  if new.role is distinct from old.role and not public.is_admin() then
    raise exception 'No puedes cambiar el rol de una cuenta.' using errcode = '42501';
  end if;
  if new.email is distinct from old.email and not public.is_admin() then
    raise exception 'El correo se cambia desde la configuración de tu cuenta, no desde el perfil.' using errcode = '42501';
  end if;
  if new.cedula is distinct from old.cedula
     and new.cedula is not null
     and not public.is_valid_billing_id(new.cedula) then
    raise exception 'La cédula no es válida: revisa los dígitos.' using errcode = 'P0001';
  end if;
  if new.consent_version is distinct from old.consent_version then
    if new.consent_version is not null
       and v_policy ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       and new.consent_version < v_policy then
      raise exception 'La política de privacidad cambió: acepta la versión vigente.' using errcode = 'P0001';
    end if;
    new.consent_at := case when new.consent_version is not null then now() end;
  else
    new.consent_at := old.consent_at;
  end if;
  return new;
end $$;
