-- =====================================================================
-- Fase 4 · LOPDP: consentimiento, dato de salud, retención y derechos
-- (docs/12 Fase 4 · hallazgos DAT-03, DAT-05, DAT-06, DAT-07, DAT-08, SEC-10)
--
-- 1. `consent_version` / `consent_at` en profiles y orders: prueba de qué
--    versión de la política aceptó cada persona y cuándo. La versión es la
--    fecha de publicación de la política (lib/legal.ts); la fecha de
--    aceptación la fija siempre el servidor.
-- 2. `orders.allergy_notes` + `health_consent_at`: las alergias son dato de
--    salud. Van aparte de las notas generales y solo se guardan con
--    autorización expresa.
-- 3. Cédula y RUC con el algoritmo oficial (antes solo se miraba el formato),
--    con las mismas reglas que lib/validation.ts.
-- 4. `create_order` exige el consentimiento al público (no al admin, que
--    registra pedidos del local), valida cédula/RUC con el algoritmo y guarda
--    alergias solo con autorización. Es la función de la Fase 1 con esos
--    tres cambios.
-- 5. `guard_profile` fija `consent_at` y valida la cédula del perfil;
--    `handle_new_user` copia el consentimiento del registro y retira teléfono
--    y cédula de los metadatos de Auth (minimización).
-- 6. `export_my_data` añade cuenta y eventos; `delete_my_account` limpia
--    también alergias y notas por ítem.
-- 7. `anonymize_old_orders()`: política de conservación (contacto 90 días,
--    facturación 7 años) y cola de borrado de comprobantes.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Columnas de consentimiento y de dato de salud
-- ---------------------------------------------------------------------
alter table public.profiles
  add column if not exists consent_version text,
  add column if not exists consent_at      timestamptz;

alter table public.profiles drop constraint if exists profiles_consent_version_fmt;
alter table public.profiles add constraint profiles_consent_version_fmt
  check (consent_version is null or consent_version ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$');

comment on column public.profiles.consent_version is
  'Fecha de la política de privacidad aceptada (prueba de consentimiento, LOPDP). consent_at lo fija guard_profile.';

alter table public.orders
  add column if not exists consent_version   text,
  add column if not exists consent_at        timestamptz,
  add column if not exists allergy_notes     text,
  add column if not exists health_consent_at timestamptz,
  add column if not exists anonymized_at     timestamptz;

alter table public.orders drop constraint if exists orders_consent_version_fmt;
alter table public.orders add constraint orders_consent_version_fmt
  check (consent_version is null or consent_version ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$');

alter table public.orders drop constraint if exists orders_allergy_len;
alter table public.orders add constraint orders_allergy_len
  check (allergy_notes is null or char_length(allergy_notes) <= 300);

-- Un dato de salud nunca se guarda sin su autorización expresa.
alter table public.orders drop constraint if exists orders_allergy_needs_consent;
alter table public.orders add constraint orders_allergy_needs_consent
  check (allergy_notes is null or health_consent_at is not null);

comment on column public.orders.consent_version is
  'Política aceptada por el cliente al pedir (NULL en pedidos registrados por el admin y en los anteriores a la Fase 4).';
comment on column public.orders.allergy_notes is
  'Alergias declaradas para cocina: dato de salud, solo con health_consent_at; se retira a los 90 días de cerrado el pedido.';
comment on column public.orders.anonymized_at is
  'Cuándo se retiraron los datos de contacto del pedido (conservación o eliminación de cuenta).';

create index if not exists orders_retention_idx
  on public.orders (created_at) where anonymized_at is null;

-- ---------------------------------------------------------------------
-- 2) Cédula y RUC (reglas de python-stdnum, ver lib/validation.ts)
--    Cédula: provincia 01-24, 30 o 50; tercer dígito 0-6; módulo 10.
--    RUC natural (tercer dígito 0-5): cédula + establecimiento ≠ 000.
--    RUC público (6): módulo 11, pesos 3,2,7,6,5,4,3,2,1, establecimiento
--      ≠ 0000; si no cumple, como natural.
--    RUC sociedad (9): módulo 11, pesos 4,3,2,7,6,5,4,3,2,1, establecimiento
--      ≠ 000; o el esquema público.
-- ---------------------------------------------------------------------
create or replace function public.is_valid_cedula(p text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  v_prov int;
  v_sum  int := 0;
  v_d    int;
  i      int;
begin
  if p is null or p !~ '^[0-9]{10}$' then
    return false;
  end if;
  v_prov := substr(p, 1, 2)::int;
  if not (v_prov between 1 and 24 or v_prov in (30, 50)) then
    return false;
  end if;
  if substr(p, 3, 1)::int > 6 then
    return false;
  end if;
  for i in 1 .. 10 loop
    v_d := substr(p, i, 1)::int * case when i % 2 = 1 then 2 else 1 end;
    if v_d > 9 then
      v_d := v_d - 9;
    end if;
    v_sum := v_sum + v_d;
  end loop;
  return v_sum % 10 = 0;
end $$;

create or replace function public.ruc_mod11_ok(p text, p_weights int[])
returns boolean
language sql
immutable
set search_path = public
as $$
  select coalesce(sum(substr(p, i, 1)::int * p_weights[i]), -1) % 11 = 0
  from generate_series(1, array_length(p_weights, 1)) as i;
$$;

create or replace function public.is_valid_billing_id(p text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  v_prov    int;
  v_third   int;
  v_natural boolean;
  v_public  boolean;
begin
  if p is null then
    return false;
  end if;
  if p ~ '^[0-9]{10}$' then
    return public.is_valid_cedula(p);
  end if;
  if p !~ '^[0-9]{13}$' then
    return false;
  end if;
  v_prov := substr(p, 1, 2)::int;
  if not (v_prov between 1 and 24 or v_prov in (30, 50)) then
    return false;
  end if;
  v_third   := substr(p, 3, 1)::int;
  v_natural := right(p, 3) <> '000' and public.is_valid_cedula(left(p, 10));
  v_public  := right(p, 4) <> '0000'
               and public.ruc_mod11_ok(p, array[3,2,7,6,5,4,3,2,1]);
  if v_third <= 5 then
    return v_natural;
  elsif v_third = 6 then
    return v_public or v_natural;
  elsif v_third = 9 then
    return v_public
        or (right(p, 3) <> '000' and public.ruc_mod11_ok(p, array[4,3,2,7,6,5,4,3,2,1]));
  end if;
  return false;
end $$;

-- Solo las usan funciones SECURITY DEFINER (create_order, guard_profile,
-- handle_new_user), que corren como su dueño: no hace falta otorgarlas.
revoke all on function public.is_valid_cedula(text) from public;
revoke all on function public.ruc_mod11_ok(text, int[]) from public;
revoke all on function public.is_valid_billing_id(text) from public;

-- ---------------------------------------------------------------------
-- 3) guard_profile · lo de antes (rol, correo, id) + consentimiento con
--    fecha del servidor + cédula válida por algoritmo.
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
    if new.cedula is not null and not public.is_valid_billing_id(new.cedula) then
      raise exception 'La cédula no es válida: revisa los dígitos.' using errcode = 'P0001';
    end if;
    new.consent_at := case when new.consent_version is not null then now() end;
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
  if new.cedula is distinct from old.cedula
     and new.cedula is not null
     and not public.is_valid_billing_id(new.cedula) then
    raise exception 'La cédula no es válida: revisa los dígitos.' using errcode = 'P0001';
  end if;
  -- La fecha del consentimiento la decide el servidor, nunca el navegador.
  if new.consent_version is distinct from old.consent_version then
    new.consent_at := case when new.consent_version is not null then now() end;
  else
    new.consent_at := old.consent_at;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 4) create_order · función de la Fase 1 + consentimiento, alergias con
--    autorización y cédula/RUC con algoritmo (ver docs/03).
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
  v_phone        text;
  v_ip           text;
  v_consent      text;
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

  -- ================= 0) Límite de intentos (antes de cualquier trabajo) ==
  v_phone := nullif(regexp_replace(coalesce(p_order->>'customer_phone', ''), '[^0-9]', '', 'g'), '');
  if not v_is_admin then
    v_ip := public.client_ip();
    if public.rate_limit_hit('order_ip_min', v_ip, 10, 60)
       or public.rate_limit_hit('order_ip_hour', v_ip, 40, 3600)
       or (v_phone is not null and public.rate_limit_hit('order_phone_hour', v_phone, 10, 3600)) then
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

  v_allergy := nullif(trim(coalesce(p_order->>'allergy_notes', '')), '');
  v_health  := lower(coalesce(p_order->>'health_consent', 'false')) in ('true', 't', '1');
  if v_allergy is not null and not v_health then
    return jsonb_build_object('ok', false, 'error', 'missing_consent',
      'message', 'Para guardar tus alergias necesitamos tu autorización expresa: es un dato de salud.');
  end if;

  if char_length(v_name) > 120
     or char_length(coalesce(p_order->>'customer_phone', '')) > 30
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

  if v_billing_type = 'factura'
     and not public.is_valid_billing_id(p_order->>'billing_id') then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Para factura necesitamos una cédula (10 dígitos) o RUC (13 dígitos) válidos. Revisa los dígitos.');
  end if;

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

  -- ================= 1b) Tope de pedidos sin pagar por teléfono =========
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
    id, customer_name, customer_phone, customer_id,
    order_type, status, payment_status, payment_method, paid_at,
    subtotal, total, notes,
    reservation_at, people_count, table_number,
    address, delivery_reference,
    billing_type, billing_name, billing_id, billing_email, billing_address,
    payment_receipt_url, stock_consumed,
    consent_version, consent_at, allergy_notes, health_consent_at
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

exception when others then
  raise warning 'create_order falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos procesar el pedido. Intenta de nuevo en un momento.');
end;
$fn$;

revoke all on function public.create_order(jsonb, jsonb) from public;
grant execute on function public.create_order(jsonb, jsonb) to anon, authenticated;

comment on function public.create_order(jsonb, jsonb) is
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento informado al público, guarda alergias solo con autorización, valida cédula/RUC por algoritmo, limita intentos por IP y teléfono, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo.';

-- ---------------------------------------------------------------------
-- 5) handle_new_user · copia el consentimiento del registro y aplica la
--    minimización: teléfono y cédula viven solo en profiles.
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_consent text := new.raw_user_meta_data->>'consent_version';
begin
  if v_consent !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    v_consent := null;
  end if;
  -- Permiso temporal para que el guardián de perfiles deje pasar este insert.
  perform set_config('ojo.bypass_profile_guard', '1', true);
  begin
    insert into public.profiles (id, email, full_name, phone, cedula, role, consent_version, consent_at)
    values (
      new.id,
      new.email,
      left(coalesce(new.raw_user_meta_data->>'full_name', ''), 120),
      left(new.raw_user_meta_data->>'phone', 30),
      case when public.is_valid_cedula(new.raw_user_meta_data->>'cedula')
           then new.raw_user_meta_data->>'cedula' end,
      'cliente'::public.profile_role,
      v_consent,
      case when v_consent is not null then now() end
    );
  exception
    when unique_violation then null;
    when others then
      raise warning 'handle_new_user falló para %: % / %', new.id, sqlstate, sqlerrm;
  end;
  -- Minimización: la copia de teléfono y cédula en los metadatos de Auth (que
  -- viajan en el token de sesión) ya no hace falta. Bloque aparte: si falla,
  -- el perfil ya creado se conserva.
  begin
    if new.raw_user_meta_data ? 'phone' or new.raw_user_meta_data ? 'cedula' then
      update auth.users
         set raw_user_meta_data = raw_user_meta_data - 'phone' - 'cedula'
       where id = new.id;
    end if;
  exception when others then
    raise warning 'handle_new_user no pudo limpiar metadatos de %: % / %', new.id, sqlstate, sqlerrm;
  end;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 6) Derechos del titular
-- ---------------------------------------------------------------------
create or replace function public.export_my_data()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'exported_at', now(),
    'account', (
      select jsonb_build_object('email', u.email, 'created_at', u.created_at,
                                'last_sign_in_at', u.last_sign_in_at)
      from auth.users u where u.id = auth.uid()
    ),
    'profile', (select to_jsonb(p) - 'role' from public.profiles p where p.id = auth.uid()),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o) - 'stock_consumed' - 'stock_restored_at' || jsonb_build_object(
        'items', (select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) from public.order_items i where i.order_id = o.id)
      ) order by o.created_at desc)
      from public.orders o where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.at)
      from public.order_events e
      join public.orders o on o.id = e.order_id
      where o.customer_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;
revoke all on function public.export_my_data() from public;
grant execute on function public.export_my_data() to authenticated;

create or replace function public.delete_my_account()
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_q   int := 0;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Debes iniciar sesión.');
  end if;
  if public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'La cuenta de administrador no se elimina desde aquí.');
  end if;

  select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
    from public.orders where customer_id = v_uid;

  -- Los comprobantes contienen datos bancarios del cliente. Supabase no
  -- permite borrar objetos de Storage desde SQL (storage.protect_delete),
  -- así que se desvinculan del pedido y su ruta queda en cola para que el
  -- admin los borre por la API (panel → Datos personales).
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(payment_receipt_url), 'delete_my_account'
    from public.orders
   where id = any(v_ids)
     and public.receipt_path(payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_q = row_count;

  update public.orders set
    customer_name = 'Cliente eliminado', customer_phone = null, notes = null,
    allergy_notes = null, health_consent_at = null,
    address = null, delivery_reference = null,
    billing_name = null, billing_id = null, billing_email = null, billing_address = null,
    payment_receipt_url = null,
    customer_id = null,
    anonymized_at = coalesce(anonymized_at, now())
  where id = any(v_ids);

  update public.order_items set notes = null
   where order_id = any(v_ids) and notes is not null;

  delete from auth.users where id = v_uid;
  return jsonb_build_object('ok', true,
    'orders_anonymized', coalesce(array_length(v_ids, 1), 0), 'receipts_queued', v_q);
exception when others then
  raise warning 'delete_my_account falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos eliminar la cuenta. Escríbenos y lo hacemos a mano.');
end;
$fn$;
revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;

-- ---------------------------------------------------------------------
-- 7) anonymize_old_orders · política de conservación (docs/02)
--    · Pedidos entregados o cancelados hace más de p_contact_days días:
--      se retiran teléfono, dirección, referencia, notas, alergias y
--      comprobante (el archivo pasa a la cola de borrado). En consumidor
--      final también el nombre: no hay obligación de conservarlo.
--    · Facturas de hace más de p_billing_years años: se retiran nombre,
--      cédula/RUC, correo y dirección de facturación.
--    · Montos, fechas y estados se conservan para la contabilidad.
--    Solo el admin. Idempotente: cada pedido se anonimiza una vez y deja
--    rastro en order_events.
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
  v_uid      uuid := auth.uid();
  v_ids      uuid[];
  v_billing  int := 0;
  v_receipts int := 0;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ejecuta la política de conservación.');
  end if;
  if p_contact_days is null or p_contact_days < 30 or p_billing_years is null or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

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
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts);
exception when others then
  raise warning 'anonymize_old_orders falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo ejecutar la política de conservación.');
end;
$fn$;
revoke all on function public.anonymize_old_orders(int, int) from public;
grant execute on function public.anonymize_old_orders(int, int) to authenticated;

comment on function public.anonymize_old_orders(int, int) is
  'Política de conservación LOPDP: retira el contacto de pedidos cerrados a los N días, la facturación a los N años y encola los comprobantes para borrarlos del bucket. Solo admin.';
