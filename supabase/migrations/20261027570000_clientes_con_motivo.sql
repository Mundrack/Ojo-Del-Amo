-- =====================================================================
-- F-186 · La ficha de un cliente se abre con motivo y buscar deja huella
--
-- docs/02 dice que la ficha de un cliente (Gerencia → Clientes) se abre
-- «con el motivo», pero customer_record lo dejaba vacío; y customers_search
-- (por nombre, correo, teléfono o cédula) no dejaba rastro (B9.3, parte 4).
-- - customer_record v2: sin motivo de al menos 3 letras responde
--   invalid_input; con él, como siempre, la bitácora lo guarda.
-- - customers_search v2 (volatile): deja customers.searched en la bitácora
--   con cuántos encontró y por qué dato buscó (nombre o correo, teléfono o
--   cédula), sin el texto buscado.
--
-- Idempotente.
-- =====================================================================

create or replace function public.customer_record(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_recent   constant int := 20;
  c_top      constant int := 5;
  v_guard    jsonb := public.customers_guard('customers.view');
  v_id       uuid := public.try_uuid(p->>'id');
  v_reason   text := nullif(left(btrim(coalesce(p->>'reason', '')), 200), '');
  v_pr       public.profiles%rowtype;
  v_consent  timestamptz;
  v_window   int := coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'loyalty_window_months')), 24);
  v_since    timestamptz;
  c_reason_min constant int := 3;
begin
  if v_guard is not null then return v_guard; end if;
  -- F-186: la ficha se abre con el motivo (queda en la bitácora).
  if v_reason is null or char_length(v_reason) < c_reason_min then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe para qué abres la ficha (por ejemplo, el requerimiento que la pide).');
  end if;
  select * into v_pr from public.profiles where id = v_id and role = 'cliente';
  if v_pr.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese cliente no existe.');
  end if;
  select c.granted_at into v_consent from public.customer_consents c
   where c.profile_id = v_id and c.purpose = 'cliente_frecuente' and c.withdrawn_at is null
   order by c.granted_at desc limit 1;
  v_since := greatest(coalesce(v_consent, 'infinity'::timestamptz), now() - make_interval(months => v_window));
  perform public.log_audit('customers.record_opened', 'profile', v_id::text,
    jsonb_build_object('reason', v_reason));
  return jsonb_build_object('ok', true,
    'customer', jsonb_build_object('id', v_pr.id, 'full_name', v_pr.full_name, 'email', v_pr.email,
      'phone', v_pr.phone, 'cedula', v_pr.cedula, 'created_at', v_pr.created_at,
      'consent_version', v_pr.consent_version, 'consent_at', v_pr.consent_at),
    'consents', (select coalesce(jsonb_agg(jsonb_build_object('purpose', c.purpose, 'granted_at', c.granted_at,
                   'withdrawn_at', c.withdrawn_at, 'channel', c.channel) order by c.granted_at desc), '[]'::jsonb)
                   from public.customer_consents c where c.profile_id = v_id),
    'stats', (select jsonb_build_object('orders', count(*), 'total', coalesce(round(sum(o.total), 2), 0),
                'first_order', min(o.created_at), 'last_order', max(o.created_at),
                'cancelled', count(*) filter (where o.status = 'cancelada'))
                from public.orders o where o.customer_id = v_id),
    'by_branch', (select coalesce(jsonb_agg(jsonb_build_object('branch', b.name, 'orders', x.n, 'total', x.t)
                    order by x.n desc), '[]'::jsonb)
                    from (select o.branch_id, count(*) as n, round(sum(o.total), 2) as t from public.orders o
                           where o.customer_id = v_id and o.status <> 'cancelada' group by o.branch_id) x
                    left join public.branches b on b.id = x.branch_id),
    'by_weekday', (select coalesce(jsonb_agg(jsonb_build_object('weekday', x.d, 'orders', x.n) order by x.d), '[]'::jsonb)
                     from (select extract(dow from (o.created_at at time zone 'America/Guayaquil'))::int as d, count(*) as n
                             from public.orders o where o.customer_id = v_id and o.status <> 'cancelada' group by 1) x),
    'by_hour', (select coalesce(jsonb_agg(jsonb_build_object('hour', x.h, 'orders', x.n) order by x.h), '[]'::jsonb)
                  from (select extract(hour from (o.created_at at time zone 'America/Guayaquil'))::int as h, count(*) as n
                          from public.orders o where o.customer_id = v_id and o.status <> 'cancelada' group by 1) x),
    'recent', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'created_at', o.created_at, 'total', o.total,
                 'status', o.status, 'order_type', o.order_type, 'payment_method', o.payment_method,
                 'branch', (select b.name from public.branches b where b.id = o.branch_id))
                 order by o.created_at desc), '[]'::jsonb)
                 from (select * from public.orders o where o.customer_id = v_id order by o.created_at desc limit c_recent) o),
    -- Solo con consentimiento: sus platos y su patrón, con lo posterior a darlo.
    'profile_allowed', v_consent is not null,
    'favorites', case when v_consent is null then null else
      (select coalesce(jsonb_agg(jsonb_build_object('item', x.item, 'units', x.units) order by x.units desc), '[]'::jsonb)
         from (select coalesce(m.name, oi.name) as item, sum(oi.quantity)::int as units
                 from public.orders o join public.order_items oi on oi.order_id = o.id
                 left join public.menu_items m on m.id = oi.menu_item_id
                where o.customer_id = v_id and o.status <> 'cancelada' and o.created_at > v_since
                group by 1 order by 2 desc limit c_top) x) end,
    'window_months', v_window);
end $$;

revoke all on function public.customer_record(jsonb) from public, anon;
grant execute on function public.customer_record(jsonb) to authenticated;

create or replace function public.customers_search(p jsonb)
returns jsonb
language plpgsql volatile security definer
set search_path = public
as $$
declare
  c_max   constant int := 50;
  c_min_q constant int := 2;
  v_guard jsonb := public.customers_guard('customers.view');
  v_q     text := left(btrim(coalesce(p->>'q', '')), 80);
  v_digits text := public.digits_only(p->>'q');
  v_rows  jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if char_length(v_q) < c_min_q then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe al menos dos letras o dígitos.');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'full_name', x.full_name, 'email', x.email,
           'phone', x.phone, 'created_at', x.created_at, 'orders', x.orders, 'last_order', x.last_order)
           order by x.last_order desc nulls last, x.full_name), '[]'::jsonb)
    into v_rows
    from (select pr.id, pr.full_name, pr.email, pr.phone, pr.created_at,
                 (select count(*) from public.orders o where o.customer_id = pr.id) as orders,
                 (select max(o.created_at) from public.orders o where o.customer_id = pr.id) as last_order
            from public.profiles pr
           where pr.role = 'cliente'
             and (pr.full_name ilike '%' || v_q || '%' or pr.email ilike '%' || v_q || '%'
                  or (v_digits is not null and char_length(v_digits) >= 7 and public.digits_only(pr.phone) like '%' || v_digits || '%')
                  or (v_digits is not null and char_length(v_digits) = 10 and pr.cedula = v_digits))
           order by last_order desc nulls last, pr.full_name
           limit c_max) x;
  -- F-186: la huella de la búsqueda, sin el texto buscado.
  perform public.log_audit('customers.searched', 'customers', null,
    jsonb_build_object('results', jsonb_array_length(v_rows),
      'by', case when v_digits is not null and char_length(v_digits) = 10 then 'cedula_o_telefono'
                 when v_digits is not null and char_length(v_digits) >= 7 then 'telefono'
                 else 'nombre_o_correo' end));
  return jsonb_build_object('ok', true, 'data', v_rows);
end $$;

revoke all on function public.customers_search(jsonb) from public, anon;
grant execute on function public.customers_search(jsonb) to authenticated;
