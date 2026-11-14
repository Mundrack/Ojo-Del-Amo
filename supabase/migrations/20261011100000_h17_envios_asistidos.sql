-- =====================================================================
-- H17 · Envíos asistidos (R13, docs/21 H17)
-- Expand: motorizados de confianza, datos del despacho en order_delivery,
-- RPC para despachar, marcar el pago al motorizado y sumar el costo de los
-- envíos, plazo de los motorizados desactivados (DR20, provisional) y la
-- plantilla del mensaje de WhatsApp. Sin integración con apps de terceros:
-- el panel solo arma enlaces (Maps, Waze, wa.me). Todo detrás de
-- module_envios, que sigue APAGADO hasta publicar la política v1.1 y la
-- prueba del dueño.
--
-- DR22 (la tarifa de envío dentro del total del pedido) espera al dueño:
-- esta migración NO cambia create_order ni los totales.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) Configuración: plazo de los motorizados desactivados y mensaje
-- ---------------------------------------------------------------------
insert into public.app_settings (key, value) values ('driver_retention_days', '30'::jsonb)
  on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('delivery_message_template',
  to_jsonb('Pedido {codigo}: {direccion}{referencia}. Ubicación: {mapa}. Cobrar {monto} ({pago}).'::text))
  on conflict (key) do nothing;

create or replace function public.validate_app_setting(p_key text, p_value jsonb)
returns text
language plpgsql stable
set search_path = public
as $$
declare v text := p_value #>> '{}';
begin
  if p_key = 'rate_limits_disabled_until' then
    if p_value is null or jsonb_typeof(p_value) = 'null' or public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'rate_limits_disabled_until debe ser una fecha y hora, o null.';
  elsif p_key = 'privacy_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'privacy_version debe ser una fecha AAAA-MM-DD.';
  elsif p_key in ('abandoned_new_days', 'abandoned_other_days') then
    if public.try_int(v) between 1 and 60 then return null; end if;
    return 'Los días para cancelar un pedido abandonado van de 1 a 60.';
  elsif p_key = 'contact_retention_days' then
    if public.try_int(v) between 30 and 3650 then return null; end if;
    return 'El plazo de contacto va de 30 a 3650 días.';
  elsif p_key = 'billing_retention_years' then
    if public.try_int(v) between 1 and 20 then return null; end if;
    return 'El plazo de facturación va de 1 a 20 años.';
  elsif p_key = 'admin_mfa_required' then
    if p_value is not null and jsonb_typeof(p_value) = 'boolean' then return null; end if;
    return 'admin_mfa_required debe ser true o false.';
  elsif p_key = 'prep_window_weeks' then
    if public.try_int(v) between 2 and 26 then return null; end if;
    return 'La ventana de la sugerencia de preparación va de 2 a 26 semanas.';
  elsif p_key = 'prep_percentile' then
    if public.try_int(v) between 50 and 95 then return null; end if;
    return 'El percentil de la sugerencia de preparación va de 50 a 95.';
  elsif p_key = 'loyalty_consent_version' then
    if v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and public.try_timestamptz(v) is not null then
      return null;
    end if;
    return 'La versión del consentimiento debe ser una fecha AAAA-MM-DD.';
  elsif p_key = 'loyalty_window_months' then
    if public.try_int(v) between 6 and 36 then return null; end if;
    return 'La ventana del programa va de 6 a 36 meses.';
  elsif p_key = 'mkt_k_min' then
    if public.try_int(v) between 3 and 20 then return null; end if;
    return 'El umbral k (mínimo de personas para mostrar un número) va de 3 a 20.';
  elsif p_key = 'driver_retention_days' then
    if public.try_int(v) between 7 and 365 then return null; end if;
    return 'El plazo de los motorizados desactivados va de 7 a 365 días.';
  elsif p_key = 'delivery_message_template' then
    -- Solo los marcadores conocidos; nada de cédula, alergias ni factura.
    if jsonb_typeof(p_value) = 'string' and char_length(v) between 10 and 500
       and regexp_replace(v, '[{](codigo|direccion|referencia|mapa|monto|pago)[}]', '', 'g') !~ '[{}]' then
      return null;
    end if;
    return 'El mensaje va de 10 a 500 caracteres y solo usa {codigo}, {direccion}, {referencia}, {mapa}, {monto} y {pago}.';
  end if;
  return 'Clave de configuración desconocida.';
end $$;
revoke all on function public.validate_app_setting(text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1) delivery_drivers · motorizados de confianza (DR20: solo alias y teléfono)
-- ---------------------------------------------------------------------
create table if not exists public.delivery_drivers (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null default public.current_tenant_id()
                 references public.tenants(id) on delete cascade,
  alias          text not null check (char_length(alias) between 1 and 60),
  phone          text not null check (phone ~ '^[0-9]{7,15}$'),
  active         boolean not null default true,
  -- Cuándo el admin confirmó que el motorizado dio permiso para guardar sus datos.
  permission_at  timestamptz not null default now(),
  deactivated_at timestamptz,
  created_by     uuid references auth.users(id) on delete set null,
  created_at     timestamptz not null default now(),
  constraint delivery_drivers_active_chk check (active = (deactivated_at is null))
);
create unique index if not exists delivery_drivers_phone_key
  on public.delivery_drivers (tenant_id, phone);
alter table public.delivery_drivers enable row level security;
revoke all on public.delivery_drivers from anon;
revoke insert, update, delete on public.delivery_drivers from authenticated;
drop policy if exists delivery_drivers_admin_select on public.delivery_drivers;
create policy delivery_drivers_admin_select on public.delivery_drivers
  for select to authenticated using ((select public.is_admin()));
comment on table public.delivery_drivers is
  'Motorizados de confianza (H17, DR20): alias y teléfono con su permiso. Solo el admin lee; se escribe por RPC; se borran pasado driver_retention_days desde que se desactivan.';

-- ---------------------------------------------------------------------
-- 2) order_delivery · datos del despacho
-- ---------------------------------------------------------------------
-- Un pedido sin pin también se despacha: el origen de la ubicación solo es
-- obligatorio cuando hay coordenadas.
alter table public.order_delivery alter column source drop not null;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'order_delivery_source_with_coords') then
    alter table public.order_delivery
      add constraint order_delivery_source_with_coords check (lat is null or source is not null);
  end if;
end $$;
alter table public.order_delivery add column if not exists driver_id uuid
  references public.delivery_drivers(id) on delete set null;
alter table public.order_delivery add column if not exists dispatched_at timestamptz;
alter table public.order_delivery add column if not exists delivered_at timestamptz;
alter table public.order_delivery add column if not exists driver_cost numeric(10,2)
  check (driver_cost is null or driver_cost between 0 and 1000);
alter table public.order_delivery add column if not exists driver_paid_at timestamptz;
create index if not exists order_delivery_driver_idx on public.order_delivery (driver_id)
  where driver_id is not null;
create index if not exists order_delivery_dispatched_idx on public.order_delivery (dispatched_at)
  where dispatched_at is not null;

-- ---------------------------------------------------------------------
-- 3) Motorizados: guardar y activar o desactivar (admin)
-- ---------------------------------------------------------------------
create or replace function public.save_delivery_driver(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id    uuid;
  v_alias text;
  v_phone text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador gestiona los motorizados.');
  end if;
  if not public.is_module_enabled('module_envios') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los envíos asistidos todavía no están disponibles.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos del motorizado no válidos.');
  end if;
  v_id := public.try_uuid(p->>'id');
  v_alias := nullif(trim(coalesce(p->>'alias', '')), '');
  v_phone := regexp_replace(coalesce(p->>'phone', ''), '[^0-9]', '', 'g');
  if v_alias is null or char_length(v_alias) > 60 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe un alias (máx. 60 caracteres).');
  end if;
  if v_phone !~ '^[0-9]{7,15}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El teléfono tiene de 7 a 15 dígitos.');
  end if;
  begin
    if v_id is null then
      if p->>'permission' is distinct from 'true' then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Confirma que el motorizado te dio permiso para guardar su alias y su teléfono.');
      end if;
      insert into public.delivery_drivers (alias, phone, created_by)
      values (v_alias, v_phone, auth.uid())
      returning id into v_id;
    else
      update public.delivery_drivers set alias = v_alias, phone = v_phone
       where id = v_id and tenant_id = public.current_tenant_id();
      if not found then
        return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese motorizado no existe.');
      end if;
    end if;
  exception when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ya hay un motorizado con ese teléfono.');
  end;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_delivery_driver(jsonb) from public, anon;
grant execute on function public.save_delivery_driver(jsonb) to authenticated;

create or replace function public.set_driver_active(p_driver_id uuid, p_active boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador gestiona los motorizados.');
  end if;
  if p_driver_id is null or p_active is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos no válidos.');
  end if;
  -- Desactivar se puede siempre (minimización); volver a activar exige el módulo.
  if p_active and not public.is_module_enabled('module_envios') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los envíos asistidos todavía no están disponibles.');
  end if;
  update public.delivery_drivers
     set active = p_active,
         deactivated_at = case when p_active then null else coalesce(deactivated_at, now()) end
   where id = p_driver_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese motorizado no existe.');
  end if;
  return jsonb_build_object('ok', true, 'id', p_driver_id, 'active', p_active);
end $$;
revoke all on function public.set_driver_active(uuid, boolean) from public, anon;
grant execute on function public.set_driver_active(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- 4) dispatch_order · motorizado, costo y «En camino» en un solo paso
-- ---------------------------------------------------------------------
create or replace function public.dispatch_order(
  p_order_id uuid, p_driver_id uuid, p_driver_cost numeric
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order  record;
  v_driver record;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador despacha pedidos.');
  end if;
  if not public.is_module_enabled('module_envios') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'Los envíos asistidos todavía no están disponibles.');
  end if;
  if p_order_id is null or p_driver_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el pedido y el motorizado.');
  end if;
  if p_driver_cost is null or p_driver_cost < 0 or p_driver_cost > 1000 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El costo del motorizado va de 0 a 1000 dólares.');
  end if;
  -- El pedido se bloquea: dos pantallas no lo despachan a la vez.
  select id, status, order_type into v_order from public.orders where id = p_order_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.order_type <> 'domicilio' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Solo se despachan pedidos a domicilio.');
  end if;
  -- Misma condición que el botón de cocina: se despacha desde «nueva» o «preparando».
  if v_order.status not in ('nueva', 'preparando') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Este pedido ya no se puede despachar: cambió en otra pantalla. Se actualizó la lista.');
  end if;
  select id, alias, active into v_driver from public.delivery_drivers
   where id = p_driver_id and tenant_id = public.current_tenant_id();
  if not found or not v_driver.active then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un motorizado activo.');
  end if;
  insert into public.order_delivery (order_id, driver_id, driver_cost, dispatched_at)
  values (p_order_id, p_driver_id, round(p_driver_cost, 2), now())
  on conflict (order_id) do update
     set driver_id = excluded.driver_id,
         driver_cost = excluded.driver_cost,
         dispatched_at = excluded.dispatched_at,
         delivered_at = null,
         driver_paid_at = null;
  update public.orders set status = 'motorizado' where id = p_order_id;
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'status', 'motorizado',
    'driver', v_driver.alias);
end $$;
revoke all on function public.dispatch_order(uuid, uuid, numeric) from public, anon;
grant execute on function public.dispatch_order(uuid, uuid, numeric) to authenticated;

create or replace function public.mark_driver_paid(p_order_id uuid, p_paid boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador registra pagos a motorizados.');
  end if;
  if p_order_id is null or p_paid is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Datos no válidos.');
  end if;
  update public.order_delivery
     set driver_paid_at = case when p_paid then coalesce(driver_paid_at, now()) end
   where order_id = p_order_id and dispatched_at is not null;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no tiene un despacho registrado.');
  end if;
  return jsonb_build_object('ok', true, 'order_id', p_order_id, 'paid', p_paid);
end $$;
revoke all on function public.mark_driver_paid(uuid, boolean) from public, anon;
grant execute on function public.mark_driver_paid(uuid, boolean) to authenticated;

-- La entrega se registra sola cuando el pedido despachado pasa a «entregado».
create or replace function public.mark_delivery_delivered()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  update public.order_delivery set delivered_at = coalesce(delivered_at, now())
   where order_id = new.id and dispatched_at is not null and delivered_at is null;
  return null;
end $$;
revoke all on function public.mark_delivery_delivered() from public, anon, authenticated;
drop trigger if exists trg_orders_delivery_delivered on public.orders;
create trigger trg_orders_delivery_delivered
  after update of status on public.orders
  for each row
  when (new.status = 'entregado' and old.status is distinct from new.status)
  execute function public.mark_delivery_delivered();

-- ---------------------------------------------------------------------
-- 5) delivery_costs · costo de los envíos para finanzas (no cambia daily_points)
-- ---------------------------------------------------------------------
create or replace function public.delivery_costs(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_total jsonb;
  v_drivers jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el costo de los envíos.');
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 366 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo un año).');
  end if;
  select jsonb_build_object(
           'deliveries', count(*),
           'cost', coalesce(sum(d.driver_cost), 0),
           'paid', coalesce(sum(d.driver_cost) filter (where d.driver_paid_at is not null), 0),
           'unpaid', coalesce(sum(d.driver_cost) filter (where d.driver_paid_at is null), 0))
    into v_total
    from public.order_delivery d
   where d.dispatched_at is not null
     and (d.dispatched_at at time zone 'America/Guayaquil')::date between p_from and p_to;
  select coalesce(jsonb_agg(x order by x->>'alias'), '[]'::jsonb) into v_drivers
    from (
      select jsonb_build_object(
               'alias', coalesce(r.alias, 'Motorizado borrado'),
               'deliveries', count(*),
               'cost', coalesce(sum(d.driver_cost), 0),
               'unpaid', coalesce(sum(d.driver_cost) filter (where d.driver_paid_at is null), 0)) as x
        from public.order_delivery d
        left join public.delivery_drivers r on r.id = d.driver_id
       where d.dispatched_at is not null
         and (d.dispatched_at at time zone 'America/Guayaquil')::date between p_from and p_to
       group by r.alias
    ) t;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to) || v_total
    || jsonb_build_object('drivers', v_drivers);
end $$;
revoke all on function public.delivery_costs(date, date) from public, anon;
grant execute on function public.delivery_costs(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 6) Plazo (DR20, provisional): motorizados desactivados se borran
-- ---------------------------------------------------------------------
create or replace function public.purge_inactive_drivers()
returns integer
language plpgsql security definer
set search_path = public
as $$
declare
  v_days int;
  v_n    int;
begin
  select public.try_int(value #>> '{}') into v_days
  from public.app_settings where key = 'driver_retention_days';
  v_days := coalesce(v_days, 30);
  delete from public.delivery_drivers
   where not active and deactivated_at < now() - make_interval(days => v_days);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke all on function public.purge_inactive_drivers() from public, anon, authenticated;

do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'delivery-drivers-daily';
  -- 03:50 de Ecuador (pg_cron trabaja en UTC).
  perform cron.schedule('delivery-drivers-daily', '50 8 * * *',
    $job$select public.purge_inactive_drivers()$job$);
exception when others then
  raise warning 'No se pudo programar delivery-drivers-daily: % / %', sqlstate, sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- 7) Anonimizar el pedido también desvincula al motorizado
-- ---------------------------------------------------------------------
create or replace function public.clear_delivery_on_anonymize()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  -- H15a borra las coordenadas; H17 además desvincula al motorizado. El
  -- costo y las fechas del despacho se quedan (son contabilidad, sin datos
  -- personales).
  update public.order_delivery
     set lat = null, lng = null, accuracy_m = null,
         coords_cleared_at = case when lat is not null then coalesce(coords_cleared_at, now())
                                  else coords_cleared_at end,
         driver_id = null
   where order_id = new.id and (lat is not null or driver_id is not null);
  return null;
end $$;
revoke all on function public.clear_delivery_on_anonymize() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) export_my_data · la entrega sin datos del motorizado ni su costo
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
        'items', (select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) from public.order_items i where i.order_id = o.id),
        -- H15a: la entrega (zona, celda y, si no caducaron, las coordenadas).
        -- H17: sin el motorizado ni su costo (datos de un tercero y del negocio).
        'delivery', (select to_jsonb(d) - 'tenant_id' - 'driver_id' - 'driver_cost' - 'driver_paid_at'
                     from public.order_delivery d where d.order_id = o.id)
      ) order by o.created_at desc)
      from public.orders o where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.at)
      from public.order_events e
      join public.orders o on o.id = e.order_id
      where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    -- H16: los consentimientos opcionales de la cuenta, con su historia.
    'consents', coalesce((
      select jsonb_agg(to_jsonb(c) - 'tenant_id' order by c.granted_at)
      from public.customer_consents c where c.profile_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
