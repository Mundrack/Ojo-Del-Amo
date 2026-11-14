-- =====================================================================
-- Las fichas de la competencia y su resumen al lote semanal (D87; plan
-- maestro §9.4, punto 3).
--
-- Marketing → Competencia solo guardaba de cada cuenta vigilada el nombre,
-- la red y el usuario (`competitors`, H21): la IA no sabía en qué sector
-- está un competidor, qué cocina tiene, a qué precios vende ni con qué
-- rating. La ficha la escribe el dueño a mano, con lo que ve: sin búsqueda
-- web, sin scraping y sin IA (DR24).
--
-- 1) competitor_profiles: una ficha por cuenta vigilada de la competencia
--    (no las propias), con RLS del dueño; por la API solo se lee.
-- 2) save_competitor_profile(p jsonb): valida cada campo antes de castear;
--    sin cambios no escribe; deja marketing.competitor_profile_saved con
--    los campos que cambiaron.
-- 3) ai_week_input v5 = la v4 de u2 (20261030025000, D86: los platos por la
--    fecha de venta y solo lo vendido) + la clave
--    `competitor_profiles`: las fichas de las cuentas activas, de la
--    competencia y sin archivar (hasta 20, las vistas más hace poco). Las
--    notas no salen de la base.
--
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las fichas
-- ---------------------------------------------------------------------
create table if not exists public.competitor_profiles (
  competitor_id     uuid primary key references public.competitors(id) on delete cascade,
  tenant_id         uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  sector            text check (sector is null or char_length(sector) between 1 and 120),
  cuisine           text check (cuisine is null or char_length(cuisine) between 1 and 120),
  price_range       text check (price_range is null or price_range in ('bajo', 'medio', 'alto')),
  typical_price_usd numeric(8,2) check (typical_price_usd is null or typical_price_usd between 0 and 500),
  signature_dishes  jsonb not null default '[]'::jsonb check (jsonb_typeof(signature_dishes) = 'array'),
  delivery_apps     jsonb not null default '[]'::jsonb check (jsonb_typeof(delivery_apps) = 'array'),
  rating            numeric(2,1) check (rating is null or rating between 1 and 5),
  rating_count      integer check (rating_count is null or rating_count >= 0),
  rating_source     text check (rating_source is null
                                or rating_source in ('google', 'tripadvisor', 'facebook', 'instagram', 'otro')),
  positioning       text check (positioning is null or char_length(positioning) between 1 and 300),
  notes             text check (notes is null or char_length(notes) between 1 and 1000),
  observed_on       date not null default ((now() at time zone 'America/Guayaquil')::date),
  updated_at        timestamptz not null default now(),
  updated_by        uuid references auth.users(id) on delete set null,
  -- El rating va con su fuente, y las opiniones solo con un rating.
  constraint competitor_profiles_rating_pair_check check ((rating is null) = (rating_source is null)),
  constraint competitor_profiles_count_needs_rating_check check (rating_count is null or rating is not null)
);
create index if not exists competitor_profiles_tenant_idx on public.competitor_profiles (tenant_id);
comment on table public.competitor_profiles is
  'D87: la ficha de una cuenta vigilada de la competencia (sector, cocina, precios, platos destacados, apps de domicilio, rating con su fuente, cómo se presenta y notas), escrita a mano por el dueño: sin búsqueda web, scraping ni IA (DR24). Solo la lee el dueño; se escribe con save_competitor_profile. Las notas no van a la IA.';

alter table public.competitor_profiles enable row level security;
drop policy if exists competitor_profiles_admin_select on public.competitor_profiles;
create policy competitor_profiles_admin_select on public.competitor_profiles
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id());
revoke all on public.competitor_profiles from public, anon, authenticated;
grant select on public.competitor_profiles to authenticated;

-- ---------------------------------------------------------------------
-- 2) Guardar una ficha
-- ---------------------------------------------------------------------
create or replace function public.save_competitor_profile(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  c_label_max        constant int := 120;   -- el sector y la cocina
  c_positioning_max  constant int := 300;
  c_notes_max        constant int := 1000;
  c_price_max        constant numeric := 500;
  c_price_scale      constant int := 2;
  c_dishes_max       constant int := 10;
  c_dish_name_max    constant int := 80;
  c_apps_max         constant int := 5;
  c_app_min          constant int := 2;
  c_app_max          constant int := 40;
  c_rating_min       constant numeric := 1;
  c_rating_max       constant numeric := 5;
  c_rating_scale     constant int := 1;
  c_rating_count_max constant int := 10000000;
  c_price_ranges     constant text[] := array['bajo', 'medio', 'alto'];
  c_rating_sources   constant text[] := array['google', 'tripadvisor', 'facebook', 'instagram', 'otro'];
  v_tenant      uuid := public.current_tenant_id();
  v_today       date := (now() at time zone 'America/Guayaquil')::date;
  v_id          uuid;
  v_comp        public.competitors%rowtype;
  v_old         public.competitor_profiles%rowtype;
  v_sector      text;
  v_cuisine     text;
  v_range       text;
  v_price       numeric;
  v_dishes      jsonb := '[]'::jsonb;
  v_apps        jsonb;
  v_rating      numeric;
  v_count       numeric;
  v_source      text;
  v_positioning text;
  v_notes       text;
  v_observed    date;
  v_item        jsonb;
  v_name        text;
  v_dish_price  numeric;
  v_changed     text[];
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño llena las fichas de la competencia.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos de la ficha no tienen el formato esperado.');
  end if;

  -- La cuenta: de este negocio, de la competencia y sin archivar.
  if jsonb_typeof(p->'competitor_id') is distinct from 'string' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige la cuenta de la competencia.');
  end if;
  v_id := public.try_uuid(p->>'competitor_id');
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige la cuenta de la competencia.');
  end if;
  select * into v_comp from public.competitors
   where id = v_id and tenant_id = v_tenant
   for share;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa cuenta no está en Marketing → Competencia.');
  end if;
  if v_comp.is_own then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La ficha es de la competencia, no de una cuenta propia.');
  end if;
  if v_comp.archived_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa cuenta está archivada: restáurala para llenar su ficha.');
  end if;

  -- Los textos (opcionales): primero el tipo, después el largo.
  if coalesce(jsonb_typeof(p->'sector'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'cuisine'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'price_range'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'rating_source'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'positioning'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'notes'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'observed_on'), 'null') not in ('string', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El sector, la cocina, el rango de precios, la fuente del rating, cómo se presenta, las notas y la fecha son textos.');
  end if;
  v_sector := nullif(btrim(coalesce(p->>'sector', '')), '');
  v_cuisine := nullif(btrim(coalesce(p->>'cuisine', '')), '');
  if char_length(v_sector) > c_label_max or char_length(v_cuisine) > c_label_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El sector y la cocina van hasta %s caracteres cada uno.', c_label_max));
  end if;
  v_positioning := nullif(btrim(coalesce(p->>'positioning', '')), '');
  if char_length(v_positioning) > c_positioning_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Cómo se presenta va hasta %s caracteres.', c_positioning_max));
  end if;
  v_notes := nullif(btrim(coalesce(p->>'notes', '')), '');
  if char_length(v_notes) > c_notes_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Las notas van hasta %s caracteres.', c_notes_max));
  end if;
  v_range := nullif(btrim(coalesce(p->>'price_range', '')), '');
  if v_range is not null and not (v_range = any (c_price_ranges)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de precios es bajo, medio o alto.');
  end if;

  -- El precio típico de un plato principal.
  if coalesce(jsonb_typeof(p->'typical_price_usd'), 'null') not in ('number', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El precio típico es un número.');
  end if;
  v_price := case when jsonb_typeof(p->'typical_price_usd') = 'number'
                  then (p->>'typical_price_usd')::numeric end;
  if v_price is not null
     and (v_price < 0 or v_price > c_price_max or v_price <> round(v_price, c_price_scale)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El precio típico va de 0 a %s USD, con hasta %s decimales.', c_price_max, c_price_scale));
  end if;

  -- Los platos destacados: nombre y, si se sabe, precio; sin repetir.
  if coalesce(jsonb_typeof(p->'signature_dishes'), 'null') not in ('array', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Los platos destacados son hasta %s.', c_dishes_max));
  end if;
  if jsonb_array_length(coalesce(p->'signature_dishes', '[]'::jsonb)) > c_dishes_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Los platos destacados son hasta %s.', c_dishes_max));
  end if;
  for v_item in select e from jsonb_array_elements(coalesce(p->'signature_dishes', '[]'::jsonb)) e loop
    if jsonb_typeof(v_item) <> 'object' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada plato destacado lleva su nombre y, si lo sabes, su precio.');
    end if;
    if jsonb_typeof(v_item->'name') is distinct from 'string'
       or coalesce(jsonb_typeof(v_item->'price_usd'), 'null') not in ('number', 'null') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada plato destacado lleva su nombre y, si lo sabes, su precio.');
    end if;
    v_name := btrim(v_item->>'name');
    if char_length(v_name) not between 1 and c_dish_name_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El nombre de un plato destacado va de 1 a %s caracteres.', c_dish_name_max));
    end if;
    v_dish_price := case when jsonb_typeof(v_item->'price_usd') = 'number'
                         then (v_item->>'price_usd')::numeric end;
    if v_dish_price is not null
       and (v_dish_price < 0 or v_dish_price > c_price_max
            or v_dish_price <> round(v_dish_price, c_price_scale)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El precio de un plato va de 0 a %s USD, con hasta %s decimales.', c_price_max, c_price_scale));
    end if;
    if exists (select 1 from jsonb_array_elements(v_dishes) d where lower(d->>'name') = lower(v_name)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un plato destacado está repetido.');
    end if;
    v_dishes := v_dishes || jsonb_build_array(jsonb_strip_nulls(
      jsonb_build_object('name', v_name, 'price_usd', v_dish_price)));
  end loop;

  -- Las apps de domicilio: lo que el dueño ve (sin lista cerrada).
  v_apps := public.marketing_text_list(p->'delivery_apps', c_apps_max, c_app_min, c_app_max);
  if v_apps is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Las apps de domicilio son hasta %s, distintas, de %s a %s caracteres cada una.',
                        c_apps_max, c_app_min, c_app_max));
  end if;

  -- El rating, con su fuente y cuántas opiniones.
  if coalesce(jsonb_typeof(p->'rating'), 'null') not in ('number', 'null')
     or coalesce(jsonb_typeof(p->'rating_count'), 'null') not in ('number', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rating y las opiniones son números.');
  end if;
  v_rating := case when jsonb_typeof(p->'rating') = 'number' then (p->>'rating')::numeric end;
  v_count := case when jsonb_typeof(p->'rating_count') = 'number' then (p->>'rating_count')::numeric end;
  v_source := nullif(btrim(coalesce(p->>'rating_source', '')), '');
  if v_rating is not null
     and (v_rating < c_rating_min or v_rating > c_rating_max or v_rating <> round(v_rating, c_rating_scale)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El rating va de %s a %s, con un decimal.', c_rating_min, c_rating_max));
  end if;
  if v_source is not null and not (v_source = any (c_rating_sources)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fuente del rating es Google, Tripadvisor, Facebook, Instagram u otra.');
  end if;
  if (v_rating is null) <> (v_source is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rating va con su fuente, y la fuente con su rating.');
  end if;
  if v_count is not null
     and (v_rating is null or v_count < 0 or v_count > c_rating_count_max or v_count <> trunc(v_count)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Las opiniones son un número entero de 0 a %s, junto al rating.', c_rating_count_max));
  end if;

  -- El día en que lo viste: nunca en el futuro (hoy en Quito si no se dice).
  if nullif(btrim(coalesce(p->>'observed_on', '')), '') is null then
    v_observed := v_today;
  else
    v_observed := public.try_date(btrim(p->>'observed_on'));
    if v_observed is null or v_observed > v_today then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El día en que lo viste es una fecha (AAAA-MM-DD) que no puede ser futura.');
    end if;
  end if;

  -- Una ficha sin ningún dato no sirve.
  if v_sector is null and v_cuisine is null and v_range is null and v_price is null
     and jsonb_array_length(v_dishes) = 0 and jsonb_array_length(v_apps) = 0
     and v_rating is null and v_positioning is null and v_notes is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe al menos un dato de la ficha.');
  end if;

  -- Lo de antes, bloqueado; sin cambios no se escribe.
  select * into v_old from public.competitor_profiles where competitor_id = v_id for update;
  v_changed := array_remove(array[
    case when v_old.sector is distinct from v_sector then 'sector' end,
    case when v_old.cuisine is distinct from v_cuisine then 'cuisine' end,
    case when v_old.price_range is distinct from v_range then 'price_range' end,
    case when v_old.typical_price_usd is distinct from v_price then 'typical_price_usd' end,
    case when coalesce(v_old.signature_dishes, '[]'::jsonb) is distinct from v_dishes then 'signature_dishes' end,
    case when coalesce(v_old.delivery_apps, '[]'::jsonb) is distinct from v_apps then 'delivery_apps' end,
    case when v_old.rating is distinct from v_rating then 'rating' end,
    case when v_old.rating_count is distinct from v_count then 'rating_count' end,
    case when v_old.rating_source is distinct from v_source then 'rating_source' end,
    case when v_old.positioning is distinct from v_positioning then 'positioning' end,
    case when v_old.notes is distinct from v_notes then 'notes' end,
    case when v_old.observed_on is distinct from v_observed then 'observed_on' end
  ]::text[], null);
  if cardinality(v_changed) = 0 then
    return jsonb_build_object('ok', true, 'competitor_id', v_id, 'changed', '[]'::jsonb);
  end if;

  insert into public.competitor_profiles as cp
    (competitor_id, tenant_id, sector, cuisine, price_range, typical_price_usd, signature_dishes,
     delivery_apps, rating, rating_count, rating_source, positioning, notes, observed_on,
     updated_at, updated_by)
  values (v_id, v_tenant, v_sector, v_cuisine, v_range, v_price, v_dishes, v_apps, v_rating,
          v_count::integer, v_source, v_positioning, v_notes, v_observed, now(), auth.uid())
  on conflict (competitor_id) do update set
    sector = excluded.sector, cuisine = excluded.cuisine, price_range = excluded.price_range,
    typical_price_usd = excluded.typical_price_usd, signature_dishes = excluded.signature_dishes,
    delivery_apps = excluded.delivery_apps, rating = excluded.rating,
    rating_count = excluded.rating_count, rating_source = excluded.rating_source,
    positioning = excluded.positioning, notes = excluded.notes, observed_on = excluded.observed_on,
    updated_at = excluded.updated_at, updated_by = excluded.updated_by;
  perform public.log_audit('marketing.competitor_profile_saved', 'competitor', v_id::text,
    jsonb_build_object('name', v_comp.name, 'changed', to_jsonb(v_changed)));
  return jsonb_build_object('ok', true, 'competitor_id', v_id, 'changed', to_jsonb(v_changed));
end $fn$;
revoke all on function public.save_competitor_profile(jsonb) from public, anon, authenticated;
grant execute on function public.save_competitor_profile(jsonb) to authenticated;
comment on function public.save_competitor_profile(jsonb) is
  'D87: guarda la ficha de una cuenta vigilada de la competencia (solo el dueño; ni propias ni archivadas). Valida cada campo antes de castear; el día en que se vio nunca es futuro; sin cambios no escribe; deja marketing.competitor_profile_saved con los campos que cambiaron.';

-- ---------------------------------------------------------------------
-- 3) ai_week_input v5: el lote semanal recibe las fichas
-- ---------------------------------------------------------------------
-- La v4 (20261030025000, D86) entera, más la clave `competitor_profiles`
-- (D83 y D84: al integrar el lote 2a, la segunda migración se arma sobre la
-- primera, con una fusión a tres vías de los cuerpos).
create or replace function public.ai_week_input(p_week_start date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_coverage_weeks constant integer := 4;
  -- D87: cuántas fichas de la competencia van al lote (las vistas más hace poco).
  c_competitor_profiles constant integer := 20;
  v_from   date;
  v_to     date;
  v_tenant uuid := public.current_tenant_id();
  v_brief  record;
begin
  if p_week_start is null or extract(isodow from p_week_start) <> 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La semana empieza un lunes (AAAA-MM-DD).');
  end if;
  v_from := p_week_start - 7;
  v_to := p_week_start - 1;
  select id, status into v_brief from public.weekly_briefs
   where tenant_id = v_tenant and week_start = p_week_start;
  return jsonb_build_object(
    'ok', true,
    'week_start', p_week_start,
    'from', v_from,
    'to', v_to,
    'posts', coalesce((
      select jsonb_agg(to_jsonb(r) || jsonb_build_object('caption_public', cp.caption_public))
        from public.competitor_board_rows(v_from, v_to) r
        join public.competitor_posts cp on cp.id = r.id), '[]'::jsonb),
    'sales', coalesce((
      select jsonb_agg(jsonb_build_object(
               'menu_item_id', t.menu_item_id, 'name', t.name, 'units', t.units, 'revenue', t.revenue
             ) order by t.units desc, t.revenue desc, t.name)
        from (
          select oi.menu_item_id,
                 min(coalesce(m.name, oi.name)) as name,
                 sum(oi.quantity)::int          as units,
                 round(sum(oi.subtotal), 2)     as revenue
            from public.mkt_orders_by_sale(v_from, v_to, '{}'::jsonb) mo
            join public.order_items_sold oi on oi.order_id = mo.order_id
            left join public.menu_items m on m.id = oi.menu_item_id
           group by oi.menu_item_id
        ) t), '[]'::jsonb),
    'coverage', coalesce((
      select jsonb_agg(to_jsonb(r)) from public.inventory_coverage_rows(c_coverage_weeks) r), '[]'::jsonb),
    'profile', (select to_jsonb(mp) - 'tenant_id' - 'updated_at' - 'updated_by'
                  from public.marketing_profile mp where mp.tenant_id = v_tenant),
    -- D87: las fichas de la competencia, sin las notas (no salen de la base).
    'competitor_profiles', coalesce((
      select jsonb_agg(f.card order by f.name, f.platform)
        from (
          select c.name, c.platform, jsonb_build_object(
                   'name', c.name, 'platform', c.platform, 'sector', cp.sector,
                   'cuisine', cp.cuisine, 'price_range', cp.price_range,
                   'typical_price_usd', cp.typical_price_usd,
                   'signature_dishes', cp.signature_dishes, 'delivery_apps', cp.delivery_apps,
                   'rating', cp.rating, 'rating_count', cp.rating_count,
                   'rating_source', cp.rating_source, 'positioning', cp.positioning,
                   'observed_on', cp.observed_on) as card
            from public.competitor_profiles cp
            join public.competitors c on c.id = cp.competitor_id
           where cp.tenant_id = v_tenant and c.tenant_id = v_tenant
             and c.active and c.archived_at is null and not c.is_own
           order by cp.observed_on desc, c.name
           limit c_competitor_profiles
        ) f), '[]'::jsonb),
    'cap', public.ai_weekly_cap(),
    'spent', public.ai_spent_this_week(),
    'month_cap', public.ai_monthly_cap(),
    'month_spent', public.ai_spent_this_month(),
    'existing', case when v_brief.id is null then null
                     else jsonb_build_object('brief_id', v_brief.id, 'status', v_brief.status) end,
    'scripts_used', (select count(*) from public.proposal_scripts ps
                       join public.marketing_proposals mp on mp.id = ps.proposal_id
                      where mp.brief_id = v_brief.id),
    'variants_used', (select count(*) from public.marketing_proposals
                       where brief_id = v_brief.id and variant_of is not null),
    'quotas', public.ai_quotas(),
    'notify_email', nullif(coalesce((select value #>> '{}' from public.app_settings
                                      where key = 'ai_notify_email'), ''), ''),
    'business', coalesce((select trade_name from public.business_profile
                           where tenant_id = v_tenant), 'El negocio')
  );
end $$;
revoke all on function public.ai_week_input(date) from public, anon, authenticated;
grant execute on function public.ai_week_input(date) to service_role;
comment on function public.ai_week_input(date) is
  'H23b; v5 (D86 y D87, 20261030025000 y 20261030032000): lo que necesita el lote semanal de la IA para una semana (lunes): el tablero, los platos vendidos de la semana anterior por la fecha de venta y solo lo vendido (como Marketing → Platos y npm run ai:week), la cobertura, el perfil, las fichas de la competencia (las cuentas activas, sin las notas), los topes y lo gastado. Solo service_role (la Edge Function ai-weekly).';
