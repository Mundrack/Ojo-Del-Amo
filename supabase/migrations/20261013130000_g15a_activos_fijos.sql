-- =====================================================================
-- G15a · Activos fijos 1: registro y depreciación mensual (R29; docs/21
-- G15a, docs/25 §5.8, docs/37).
--
--   · permisos assets.view, assets.manage y assets.close (rol Contabilidad)
--     y el módulo module_activos (ya existe desde G02, apagado);
--   · asset_settings: el primer mes que deprecia el sistema (lo anterior es
--     saldo de apertura, que lleva el asiento de apertura de G16a), la
--     tarifa del impuesto diferido y el umbral de capitalización (lo fija el
--     contador; el sistema no inventa un monto);
--   · asset_categories: cada categoría ligada a una clase fiscal cuyo tope
--     anual vive en los parámetros legales de G07 (dep_cap_*_pct), con
--     «crear nueva opción» (R30);
--   · fixed_assets: cada bien con su sucursal y RUC, responsable, factura
--     (con su clave de acceso), costo con instalación y transporte, valor
--     residual, revalúo (nunca deducible), vida útil en meses, la fecha en
--     que quedó disponible para uso y componentes (parent_asset_id);
--   · asset_events: solo inserción (regla 20);
--   · asset_schedule: el calendario completo de un bien, determinista:
--     línea recta al centavo (el último mes absorbe el redondeo), lo
--     deducible hasta el tope, la diferencia permanente (revalúo, vehículo
--     de más del avalúo tope, bienes de antes de 2023) o temporaria (exceso
--     sobre el tope) y su recuperación después de la vida contable;
--   · depreciation_periods + asset_depreciation_lines: el cierre de cada
--     mes por RUC, en orden, sin saltos, inmutable (B14); un bien que se
--     registra tarde se pone al día en el primer mes abierto;
--   · asset_close_month, asset_overview, asset_list, asset_detail,
--     asset_save, asset_category_save y asset_settings_save.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Permisos y el parámetro legal que faltaba
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values
  ('assets.view', 'assets', 27),
  ('assets.manage', 'assets', 28),
  ('assets.close', 'assets', 29)
on conflict (key) do nothing;
insert into public.role_permissions (role_id, permission_key)
select r.id, k
  from public.roles r
 cross join unnest(array['assets.view', 'assets.manage', 'assets.close']) k
 where r.system_key = 'accounting'
on conflict do nothing;

-- El avalúo desde el cual la depreciación de un vehículo no es deducible
-- (docs/25 §5.8: CONFIRMADO el tope; el artículo lo confirma el contador).
insert into public.legal_parameters (key, label, value_kind, unit, affects) values
  ('dep_vehicle_value_cap', 'Avalúo de vehículo desde el cual su depreciación no es deducible', 'money', 'USD',
   '{activos}')
on conflict (key) do nothing;
-- Los topes de G07 rigen desde 2026 (la versión vigente); los bienes de
-- antes necesitan el tope de su fecha: las mismas tasas regían antes de la
-- reforma (RLRTI art. 28 num. 6). Provisional: lo confirma el contador.
do $$
declare r record;
begin
  for r in select * from (values
    ('dep_cap_buildings_pct', '5'::jsonb), ('dep_cap_machinery_pct', '10'::jsonb),
    ('dep_cap_vehicles_pct', '20'::jsonb), ('dep_cap_it_pct', '33'::jsonb)
  ) as t(key, value) loop
    if exists (select 1 from public.legal_parameters lp where lp.key = r.key)
       and not exists (select 1 from public.legal_parameter_versions v
                        where v.key = r.key and v.scope = 'EC' and v.applies_from = date '2016-01-01') then
      insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status,
        provisional, justification, approved_at)
      values (r.key, 'EC', r.value, date '2016-01-01', date '2025-12-31',
        'RLRTI art. 28 num. 6 (texto anterior a la reforma de 2026, mismas tasas)', 'approved', true,
        'Valor de arranque de G15a (2026-10-13): las tasas no cambiaron con la reforma; lo confirma el contador.', now());
    end if;
  end loop;
end $$;
do $$
begin
  if not exists (select 1 from public.legal_parameter_versions where key = 'dep_vehicle_value_cap' and scope = 'EC') then
    insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status, provisional,
      justification, approved_at)
    values ('dep_vehicle_value_cap', 'EC', '35000'::jsonb, date '2016-01-01',
      'LRTI art. 10 num. 18 (vehículos con avalúo de más de USD 35 000, con excepciones)', 'approved', true,
      'Valor de arranque verificado en docs/25 §5.8 (2026-10-13); el artículo lo confirma el contador.', now());
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 2) Ajustes, categorías, bienes y eventos
-- ---------------------------------------------------------------------
create table if not exists public.asset_settings (
  tenant_id                uuid primary key default public.current_tenant_id()
                           references public.tenants(id) on delete cascade,
  -- El primer mes que deprecia el sistema; lo anterior es saldo de apertura.
  start_period             date check (start_period is null
                                       or start_period = date_trunc('month', start_period::timestamp)::date),
  -- La tarifa con que se mide el impuesto diferido (sociedades 25 %; una
  -- persona natural usa la que le diga el contador).
  deferred_tax_rate        numeric(5,2) not null default 25 check (deferred_tax_rate between 0 and 100),
  -- Lo fija la política contable del negocio; el sistema solo avisa.
  capitalization_threshold numeric(12,2) check (capitalization_threshold is null or capitalization_threshold >= 0),
  updated_by               uuid,
  updated_at               timestamptz not null default now()
);
comment on table public.asset_settings is
  'G15a: por negocio, el primer mes que deprecia el sistema, la tarifa del impuesto diferido y el umbral de capitalización.';

create table if not exists public.asset_categories (
  id                  uuid primary key default gen_random_uuid(),
  tenant_id           uuid not null default public.current_tenant_id()
                      references public.tenants(id) on delete cascade,
  name                text not null check (char_length(btrim(name)) between 2 and 80),
  -- La clase fiscal manda el tope del SRI (G07): inmuebles 5 %;
  -- instalaciones, maquinaria, equipos y muebles 10 %; vehículos 20 %;
  -- cómputo y software 33 %; los terrenos no se deprecian.
  fiscal_class        text not null check (fiscal_class in ('buildings', 'installations', 'machinery', 'equipment',
                                                            'furniture', 'vehicles', 'it', 'software', 'land')),
  default_life_months int check (default_life_months is null or default_life_months between 1 and 600),
  active              boolean not null default true,
  system              boolean not null default false,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  unique (tenant_id, name),
  check ((fiscal_class = 'land') = (default_life_months is null))
);
comment on table public.asset_categories is
  'G15a: las categorías de bienes de cada negocio, cada una ligada a una clase fiscal de la ley (R30: se crean nuevas, siempre con su clase).';

create table if not exists public.fixed_assets (
  id                      uuid primary key default gen_random_uuid(),
  tenant_id               uuid not null default public.current_tenant_id()
                          references public.tenants(id) on delete cascade,
  legal_entity_id         uuid not null references public.legal_entities(id) on delete restrict,
  branch_id               uuid not null references public.branches(id) on delete restrict,
  category_id             uuid not null references public.asset_categories(id) on delete restrict,
  parent_asset_id         uuid references public.fixed_assets(id) on delete restrict,
  number                  int not null check (number > 0),
  code                    text generated always as ('AF-' || lpad(number::text, 4, '0')) stored,
  name                    text not null check (char_length(btrim(name)) between 2 and 120),
  description             text check (description is null or char_length(description) <= 500),
  serial_number           text check (serial_number is null or char_length(serial_number) <= 80),
  location                text check (location is null or char_length(location) <= 120),
  responsible_employee_id uuid references public.employees(id) on delete set null,
  supplier_name           text check (supplier_name is null or char_length(supplier_name) <= 120),
  invoice_number          text check (invoice_number is null or char_length(invoice_number) <= 30),
  invoice_access_key      text check (invoice_access_key is null or invoice_access_key ~ '^[0-9]{49}$'),
  purchased_on            date,
  -- Desde que está disponible para uso se deprecia (NIIF para PYMES, s. 17).
  available_for_use_on    date not null,
  -- Con instalación y transporte.
  cost                    numeric(12,2) not null check (cost > 0),
  residual_value          numeric(12,2) not null default 0 check (residual_value >= 0),
  -- La parte del costo que viene de un revalúo: se deprecia, nunca se deduce.
  revaluation_amount      numeric(12,2) not null default 0 check (revaluation_amount >= 0),
  -- Vacía solo para terrenos (no se deprecian).
  useful_life_months      int check (useful_life_months is null or useful_life_months between 1 and 600),
  vehicle_appraisal       numeric(12,2) check (vehicle_appraisal is null or vehicle_appraisal >= 0),
  status                  text not null default 'active' check (status in ('active', 'disposed')),
  disposed_on             date,
  notes                   text check (notes is null or char_length(notes) <= 500),
  created_by              uuid,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  unique (tenant_id, number),
  check (residual_value < cost),
  check (revaluation_amount <= cost - residual_value),
  check ((status = 'disposed') = (disposed_on is not null)),
  check (purchased_on is null or purchased_on <= available_for_use_on),
  check (parent_asset_id is null or parent_asset_id <> id)
);
create index if not exists fixed_assets_entity_idx on public.fixed_assets (legal_entity_id, status);
create index if not exists fixed_assets_branch_idx on public.fixed_assets (branch_id);
create index if not exists fixed_assets_category_idx on public.fixed_assets (category_id);
comment on table public.fixed_assets is
  'G15a: cada bien del negocio con lo que manda su depreciación (costo, residual, revalúo, vida útil, disponible para uso). Lo que cambia el cálculo se congela al cerrar su primer mes.';

create table if not exists public.asset_events (
  id        bigint generated always as identity primary key,
  tenant_id uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  asset_id  uuid not null references public.fixed_assets(id) on delete cascade,
  at        timestamptz not null default now(),
  actor     uuid,
  event     text not null check (event in ('created', 'updated', 'disposed', 'counted', 'missing',
                                           'document_added', 'document_removed')),
  details   jsonb not null default '{}'::jsonb
);
create index if not exists asset_events_asset_idx on public.asset_events (asset_id, at desc);
comment on table public.asset_events is 'G15a: la historia de cada bien; solo se agregan filas (regla 20).';

-- ---------------------------------------------------------------------
-- 3) El cierre de cada mes
-- ---------------------------------------------------------------------
create table if not exists public.depreciation_periods (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  period          date not null check (period = date_trunc('month', period::timestamp)::date),
  closed_at       timestamptz not null default now(),
  closed_by       uuid,
  unique (legal_entity_id, period)
);
comment on table public.depreciation_periods is
  'G15a: los meses cerrados de cada RUC, en orden y sin saltos; un mes cerrado no se recalcula (sus totales salen de sus líneas).';

create table if not exists public.asset_depreciation_lines (
  id                     uuid primary key default gen_random_uuid(),
  tenant_id              uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  period_id              uuid not null references public.depreciation_periods(id) on delete cascade,
  asset_id               uuid not null references public.fixed_assets(id) on delete restrict,
  branch_id              uuid not null references public.branches(id) on delete restrict,
  -- El mes del calendario del bien (1 = su primer mes); schedule_period es
  -- ese mes: coincide con el periodo salvo cuando el bien se puso al día.
  month_index            int not null check (month_index > 0),
  schedule_period        date not null,
  book_amount            numeric(12,2) not null check (book_amount >= 0),
  deductible_amount      numeric(12,2) not null check (deductible_amount >= 0),
  permanent_difference   numeric(12,2) not null default 0,
  -- Positiva mientras lo contable supera el tope; negativa cuando se recupera.
  temporary_difference   numeric(12,2) not null default 0,
  book_accumulated       numeric(12,2) not null,
  deductible_accumulated numeric(12,2) not null,
  unique (asset_id, month_index)
);
create index if not exists asset_depreciation_lines_period_idx on public.asset_depreciation_lines (period_id);
comment on table public.asset_depreciation_lines is
  'G15a: la depreciación de cada bien en cada mes cerrado: la contable y la deducible (hasta el tope), con la diferencia permanente o temporaria.';

-- Lo que nunca cambia (B14, regla 20): eventos, meses cerrados y sus líneas.
create or replace function public.assets_immutable()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  raise exception 'Lo cerrado de activos fijos no se cambia ni se borra (%).', tg_table_name
    using errcode = 'check_violation';
end $$;
revoke all on function public.assets_immutable() from public, anon, authenticated;
drop trigger if exists trg_asset_events_immutable on public.asset_events;
create trigger trg_asset_events_immutable
  before update or delete on public.asset_events
  for each row execute function public.assets_immutable();
drop trigger if exists trg_depreciation_periods_immutable on public.depreciation_periods;
create trigger trg_depreciation_periods_immutable
  before update or delete on public.depreciation_periods
  for each row execute function public.assets_immutable();
drop trigger if exists trg_asset_depreciation_lines_immutable on public.asset_depreciation_lines;
create trigger trg_asset_depreciation_lines_immutable
  before update or delete on public.asset_depreciation_lines
  for each row execute function public.assets_immutable();

-- ---------------------------------------------------------------------
-- 4) RLS: se lee con assets.view (para todo el negocio); se escribe solo
--    por las funciones.
-- ---------------------------------------------------------------------
alter table public.asset_settings enable row level security;
alter table public.asset_categories enable row level security;
alter table public.fixed_assets enable row level security;
alter table public.asset_events enable row level security;
alter table public.depreciation_periods enable row level security;
alter table public.asset_depreciation_lines enable row level security;
revoke all on public.asset_settings, public.asset_categories, public.fixed_assets, public.asset_events,
  public.depreciation_periods, public.asset_depreciation_lines from anon;
revoke insert, update, delete, truncate on public.asset_settings, public.asset_categories, public.fixed_assets,
  public.asset_events, public.depreciation_periods, public.asset_depreciation_lines from authenticated;
do $$
declare t text;
begin
  foreach t in array array['asset_settings', 'asset_categories', 'fixed_assets', 'asset_events',
                           'depreciation_periods', 'asset_depreciation_lines'] loop
    execute format('drop policy if exists %I_read on public.%I', t, t);
    execute format('create policy %I_read on public.%I for select to authenticated
                      using (tenant_id = public.current_tenant_id() and (select public.has_tenant_permission(''assets.view'')))',
                   t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 5) Las categorías de arranque de cada negocio (sistema; se renombran o
--    apagan, su clase fiscal no cambia si ya tiene bienes)
-- ---------------------------------------------------------------------
create or replace function public.asset_seed_categories(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.asset_settings (tenant_id) values (p_tenant) on conflict (tenant_id) do nothing;
  insert into public.asset_categories (tenant_id, name, fiscal_class, default_life_months, system)
  select p_tenant, v.name, v.class, v.months, true
    from (values
      ('Edificios e inmuebles', 'buildings', 240),
      ('Instalaciones y adecuaciones', 'installations', 120),
      ('Maquinaria y equipo de cocina', 'machinery', 120),
      ('Equipos y utensilios mayores', 'equipment', 120),
      ('Muebles y enseres', 'furniture', 120),
      ('Vehículos', 'vehicles', 60),
      ('Equipos de cómputo', 'it', 36),
      ('Software', 'software', 36),
      ('Terrenos', 'land', null)
    ) as v(name, class, months)
   where not exists (select 1 from public.asset_categories c where c.tenant_id = p_tenant and c.fiscal_class = v.class);
end $$;
revoke all on function public.asset_seed_categories(uuid) from public, anon, authenticated;
do $$
declare v_t uuid;
begin
  for v_t in select id from public.tenants loop
    perform public.asset_seed_categories(v_t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 6) Ayudantes
-- ---------------------------------------------------------------------
-- El orden: primero el permiso (para todo el negocio), después el módulo.
-- Los bienes no son datos personales: no piden el acuerdo de confidencialidad.
create or replace function public.asset_guard(p_perm text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.has_tenant_permission(p_perm) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para esto en Activos fijos.');
  end if;
  if not public.is_module_enabled('module_activos') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de Activos fijos está apagado (Configuración → Módulos).');
  end if;
  return null;
end $$;
revoke all on function public.asset_guard(text) from public, anon, authenticated;

-- El tope anual del SRI de una clase fiscal, vigente en una fecha (G07).
create or replace function public.asset_cap_pct(p_class text, p_on date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select case p_class
    when 'land' then 0
    when 'buildings' then public.legal_num('dep_cap_buildings_pct', p_on)
    when 'vehicles' then public.legal_num('dep_cap_vehicles_pct', p_on)
    when 'it' then public.legal_num('dep_cap_it_pct', p_on)
    when 'software' then public.legal_num('dep_cap_it_pct', p_on)
    else public.legal_num('dep_cap_machinery_pct', p_on) end;
$$;
revoke all on function public.asset_cap_pct(text, date) from public, anon, authenticated;

-- El primer mes que se deprecia: el mismo si quedó disponible el día 1; si
-- no, el siguiente (convención mensual; la confirma el contador, docs/25 §8).
create or replace function public.asset_first_period(p_available date)
returns date
language sql immutable
as $$
  select case when extract(day from p_available) = 1 then p_available
              else (date_trunc('month', p_available::timestamp) + interval '1 month')::date end;
$$;
revoke all on function public.asset_first_period(date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 7) El calendario de un bien (determinista: la misma función sirve al
--    cierre del mes, al saldo de apertura, al detalle y a las pruebas)
-- ---------------------------------------------------------------------
-- Línea recta sobre costo − residual, al centavo; el último mes absorbe el
-- redondeo. Lo deducible de cada mes es lo contable sin la parte del
-- revalúo, hasta el tope del SRI (tope anual × (costo − revalúo) / 12) y sin
-- pasar de la base deducible. La diferencia es permanente (revalúo; vehículo
-- con avalúo de más del tope; bienes disponibles antes de 2023) o temporaria
-- (el exceso sobre el tope), y la temporaria se recupera después de la vida
-- contable, repartida en los meses que faltan de la vida fiscal (12 × 100 /
-- tope). Un terreno no tiene calendario.
create or replace function public.asset_schedule(p_asset uuid)
returns table (month_index int, period date, book_amount numeric, deductible_amount numeric,
               permanent_difference numeric, temporary_difference numeric,
               book_accumulated numeric, deductible_accumulated numeric)
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_months_year   constant numeric := 12;
  c_deferred_from constant date := date '2023-01-01';
  v_a          public.fixed_assets%rowtype;
  v_class      text;
  v_first      date;
  v_life       int;
  v_base       numeric;
  v_perm_total numeric;
  v_fiscal     numeric;
  v_cap        numeric;
  v_cap_month  numeric;
  v_blocked    boolean;
  v_book_m     numeric;
  v_perm_m     numeric;
  v_book_acc   numeric := 0;
  v_ded_acc    numeric := 0;
  v_perm_acc   numeric := 0;
  v_temp_acc   numeric := 0;
  v_rec_months int;
  v_rec_m      numeric;
  v_rec_acc    numeric := 0;
  v_book       numeric;
  v_perm       numeric;
  v_eligible   numeric;
  v_ded        numeric;
  v_temp       numeric;
  i            int;
begin
  select * into v_a from public.fixed_assets where id = p_asset;
  if v_a.id is null or v_a.useful_life_months is null then
    return;
  end if;
  select c.fiscal_class into v_class from public.asset_categories c where c.id = v_a.category_id;
  v_first := public.asset_first_period(v_a.available_for_use_on);
  v_life := v_a.useful_life_months;
  v_base := v_a.cost - v_a.residual_value;
  v_perm_total := least(v_a.revaluation_amount, v_base);
  v_fiscal := v_base - v_perm_total;
  v_cap := coalesce(public.asset_cap_pct(v_class, v_a.available_for_use_on), 0);
  v_blocked := (v_class = 'vehicles' and v_a.vehicle_appraisal is not null
                and v_a.vehicle_appraisal > public.legal_num('dep_vehicle_value_cap', v_a.available_for_use_on))
               or v_a.available_for_use_on < c_deferred_from;
  v_cap_month := case when v_cap <= 0 then 0
                      else round((v_a.cost - v_a.revaluation_amount) * v_cap / 100 / c_months_year, 2) end;
  v_book_m := round(v_base / v_life, 2);
  v_perm_m := round(v_perm_total / v_life, 2);
  for i in 1..v_life loop
    v_book := case when i = v_life then v_base - v_book_acc else v_book_m end;
    v_perm := case when i = v_life then v_perm_total - v_perm_acc else v_perm_m end;
    v_eligible := v_book - v_perm;
    v_ded := greatest(least(v_eligible, v_cap_month, v_fiscal - v_ded_acc), 0.00);
    if v_blocked then
      -- Sin impuesto diferido: lo que no se deduce se pierde (permanente).
      -- Un vehículo sobre el avalúo tope no deduce nada.
      if v_class = 'vehicles' and v_a.vehicle_appraisal is not null then
        v_ded := 0.00;
      end if;
      v_temp := 0.00;
      v_perm := v_perm + (v_eligible - v_ded);
    else
      v_temp := v_eligible - v_ded;
    end if;
    v_book_acc := v_book_acc + v_book;
    v_ded_acc := v_ded_acc + v_ded;
    v_perm_acc := v_perm_acc + case when i = v_life then v_perm_total - v_perm_acc else v_perm_m end;
    v_temp_acc := v_temp_acc + v_temp;
    month_index := i; period := (v_first + make_interval(months => i - 1))::date;
    book_amount := v_book; deductible_amount := v_ded;
    permanent_difference := v_perm; temporary_difference := v_temp;
    book_accumulated := v_book_acc; deductible_accumulated := v_ded_acc;
    return next;
  end loop;
  -- La recuperación del exceso (impuesto diferido): en los meses que le
  -- faltan a la vida fiscal, redondeada hacia arriba; el último absorbe.
  if v_temp_acc > 0 and v_cap > 0 then
    v_rec_months := greatest(ceil(c_months_year * 100 / v_cap)::int - v_life, 1);
    v_rec_m := round(v_temp_acc / v_rec_months, 2);
    for i in 1..v_rec_months loop
      v_ded := case when i = v_rec_months then v_temp_acc - v_rec_acc else v_rec_m end;
      v_rec_acc := v_rec_acc + v_ded;
      v_ded_acc := v_ded_acc + v_ded;
      month_index := v_life + i; period := (v_first + make_interval(months => v_life + i - 1))::date;
      book_amount := 0.00; deductible_amount := v_ded;
      permanent_difference := 0.00; temporary_difference := -v_ded;
      book_accumulated := v_book_acc; deductible_accumulated := v_ded_acc;
      return next;
    end loop;
  end if;
  return;
end $$;
revoke all on function public.asset_schedule(uuid) from public, anon, authenticated;

-- Lo acumulado de cada bien hasta una fecha: el saldo de apertura (los meses
-- del calendario anteriores al primer mes del sistema) más las líneas de los
-- meses cerrados hasta esa fecha. Sin fecha: todo lo cerrado.
create or replace function public.asset_balances(p_to date default null)
returns table (asset_id uuid, opening_book numeric, opening_deductible numeric, book_accumulated numeric,
               deductible_accumulated numeric, net_value numeric, months_closed int)
language sql stable security definer
set search_path = public
as $$
  with s as (select start_period from public.asset_settings where tenant_id = public.current_tenant_id()),
  opening as (
    select a.id as asset_id,
           coalesce(sum(sc.book_amount), 0) as book, coalesce(sum(sc.deductible_amount), 0) as deductible
      from public.fixed_assets a
      cross join s
      left join lateral public.asset_schedule(a.id) sc on s.start_period is not null and sc.period < s.start_period
     where a.tenant_id = public.current_tenant_id()
     group by a.id),
  closed as (
    select l.asset_id, sum(l.book_amount) as book, sum(l.deductible_amount) as deductible, count(*)::int as n
      from public.asset_depreciation_lines l
      join public.depreciation_periods p on p.id = l.period_id
     where l.tenant_id = public.current_tenant_id() and (p_to is null or p.period <= p_to)
     group by l.asset_id)
  select a.id, o.book, o.deductible,
         o.book + coalesce(c.book, 0), o.deductible + coalesce(c.deductible, 0),
         a.cost - o.book - coalesce(c.book, 0), coalesce(c.n, 0)
    from public.fixed_assets a
    join opening o on o.asset_id = a.id
    left join closed c on c.asset_id = a.id
   where a.tenant_id = public.current_tenant_id();
$$;
revoke all on function public.asset_balances(date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) Cerrar un mes (assets.close): el que sigue, ya terminado, para todos
--    los RUC del negocio; cada bien aporta los meses de su calendario que
--    todavía no están en ningún mes cerrado (uno, o varios si se registró
--    tarde). Un mes cerrado no se repite ni se recalcula.
-- ---------------------------------------------------------------------
create or replace function public.asset_close_month(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.asset_guard('assets.close');
  v_s       public.asset_settings%rowtype;
  v_period  date := public.try_date(p->>'period');
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_next    date;
  v_entity  record;
  v_asset   record;
  v_row     record;
  v_pid     uuid;
  v_n       int;
  v_lines   int := 0;
  v_book    numeric := 0;
  v_ded     numeric := 0;
  v_catchup int := 0;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.asset_settings where tenant_id = public.current_tenant_id();
  if v_s.start_period is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero elige el primer mes que deprecia el sistema (Activos fijos → Ajustes).');
  end if;
  perform pg_advisory_xact_lock(hashtext('ojo.assets_close:' || public.current_tenant_id()::text));
  select coalesce((max(period) + interval '1 month')::date, v_s.start_period) into v_next
    from public.depreciation_periods where tenant_id = public.current_tenant_id();
  if v_period is null or v_period <> v_next then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Los meses cierran en orden: el que sigue es %s.', to_char(v_next, 'MM/YYYY')));
  end if;
  if v_period >= date_trunc('month', v_today::timestamp)::date then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes todavía no termina.');
  end if;
  for v_entity in
    select le.id from public.legal_entities le where le.tenant_id = public.current_tenant_id()
     order by le.is_default desc, le.created_at
  loop
    insert into public.depreciation_periods (legal_entity_id, period, closed_by)
    values (v_entity.id, v_period, auth.uid())
    returning id into v_pid;
    v_n := 0;
    for v_asset in
      select a.id, a.branch_id from public.fixed_assets a
       where a.tenant_id = public.current_tenant_id() and a.legal_entity_id = v_entity.id
         and a.useful_life_months is not null
         -- Un bien dado de baja deprecia hasta el mes anterior al de la baja.
         and (a.status = 'active' or a.disposed_on >= (v_period + interval '1 month')::date)
       order by a.number
    loop
      for v_row in
        select * from public.asset_schedule(v_asset.id) s
         where s.period between v_s.start_period and v_period
           and not exists (select 1 from public.asset_depreciation_lines l
                            where l.asset_id = v_asset.id and l.month_index = s.month_index)
         order by s.month_index
      loop
        insert into public.asset_depreciation_lines (period_id, asset_id, branch_id, month_index, schedule_period,
          book_amount, deductible_amount, permanent_difference, temporary_difference, book_accumulated,
          deductible_accumulated)
        values (v_pid, v_asset.id, v_asset.branch_id, v_row.month_index, v_row.period, v_row.book_amount,
          v_row.deductible_amount, v_row.permanent_difference, v_row.temporary_difference, v_row.book_accumulated,
          v_row.deductible_accumulated);
        v_n := v_n + 1;
        v_book := v_book + v_row.book_amount;
        v_ded := v_ded + v_row.deductible_amount;
        if v_row.period < v_period then v_catchup := v_catchup + 1; end if;
      end loop;
    end loop;
    v_lines := v_lines + v_n;
    perform public.log_audit('assets.month_closed', 'depreciation_period', v_pid::text,
      jsonb_build_object('period', v_period, 'legal_entity_id', v_entity.id, 'lines', v_n));
  end loop;
  return jsonb_build_object('ok', true, 'period', v_period, 'lines', v_lines, 'catch_up', v_catchup,
    'book_total', v_book, 'deductible_total', v_ded,
    'next', (v_period + interval '1 month')::date);
end $$;
revoke all on function public.asset_close_month(jsonb) from public, anon;
grant execute on function public.asset_close_month(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 9) Lo que lee el panel
-- ---------------------------------------------------------------------
-- El resumen: ajustes, el mes que sigue, lo cerrado, los bienes por clase y
-- los catálogos del formulario (categorías, sucursales, RUC, personal).
create or replace function public.asset_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_periods constant int := 12;
  v_guard jsonb := public.asset_guard('assets.view');
  v_s     public.asset_settings%rowtype;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_next  date;
  v_t     uuid := public.current_tenant_id();
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  select coalesce((max(period) + interval '1 month')::date, v_s.start_period) into v_next
    from public.depreciation_periods where tenant_id = v_t;
  return jsonb_build_object('ok', true, 'today', v_today,
    'can_manage', public.has_tenant_permission('assets.manage'),
    'can_close', public.has_tenant_permission('assets.close'),
    'settings', jsonb_build_object('start_period', v_s.start_period, 'deferred_tax_rate', v_s.deferred_tax_rate,
      'capitalization_threshold', v_s.capitalization_threshold,
      'locked', exists (select 1 from public.depreciation_periods where tenant_id = v_t)),
    'next_period', v_next,
    'next_period_ready', v_next is not null and v_next < date_trunc('month', v_today::timestamp)::date,
    'counts', jsonb_build_object(
      'active', (select count(*) from public.fixed_assets where tenant_id = v_t and status = 'active'),
      'disposed', (select count(*) from public.fixed_assets where tenant_id = v_t and status = 'disposed'),
      'pending', (select count(*) from public.fixed_assets a
                   where a.tenant_id = v_t and a.status = 'active' and a.useful_life_months is not null
                     and v_s.start_period is not null
                     and exists (select 1 from public.asset_schedule(a.id) s
                                  where s.period >= v_s.start_period and s.period < v_next
                                    and not exists (select 1 from public.asset_depreciation_lines l
                                                     where l.asset_id = a.id and l.month_index = s.month_index)))),
    'by_class', (select coalesce(jsonb_agg(jsonb_build_object('fiscal_class', x.fiscal_class, 'assets', x.n,
                   'cost', x.cost, 'book_accumulated', x.acc, 'net_value', x.net) order by x.fiscal_class), '[]'::jsonb)
                   from (select c.fiscal_class, count(*) as n, sum(a.cost) as cost, sum(b.book_accumulated) as acc,
                                sum(b.net_value) as net
                           from public.fixed_assets a
                           join public.asset_categories c on c.id = a.category_id
                           join public.asset_balances() b on b.asset_id = a.id
                          where a.tenant_id = v_t and a.status = 'active'
                          group by c.fiscal_class) x),
    'periods', (select coalesce(jsonb_agg(jsonb_build_object('period', x.period, 'entities', x.entities,
                  'lines', x.lines, 'book_total', x.book, 'deductible_total', x.ded, 'closed_at', x.closed_at)
                  order by x.period desc), '[]'::jsonb)
                  from (select p.period, count(distinct p.legal_entity_id) as entities, count(l.id) as lines,
                               coalesce(sum(l.book_amount), 0) as book, coalesce(sum(l.deductible_amount), 0) as ded,
                               max(p.closed_at) as closed_at
                          from public.depreciation_periods p
                          left join public.asset_depreciation_lines l on l.period_id = p.id
                         where p.tenant_id = v_t
                         group by p.period order by p.period desc limit c_periods) x),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name,
                     'fiscal_class', c.fiscal_class, 'default_life_months', c.default_life_months,
                     'active', c.active, 'system', c.system, 'cap_pct', public.asset_cap_pct(c.fiscal_class, v_today),
                     'assets', (select count(*) from public.fixed_assets a where a.category_id = c.id))
                     order by c.name), '[]'::jsonb)
                     from public.asset_categories c where c.tenant_id = v_t),
    'branches', (select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name,
                   'legal_entity_id', b.legal_entity_id) order by b.is_default desc, b.name), '[]'::jsonb)
                   from public.branches b where b.tenant_id = v_t and b.status = 'active'),
    'entities', (select coalesce(jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name,
                   'is_default', le.is_default) order by le.is_default desc, le.legal_name), '[]'::jsonb)
                   from public.legal_entities le where le.tenant_id = v_t),
    'employees', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.first_names || ' ' || e.last_names)
                    order by e.last_names, e.first_names), '[]'::jsonb)
                    from public.employees e where e.tenant_id = v_t and e.status = 'active'));
end $$;
revoke all on function public.asset_overview() from public, anon;
grant execute on function public.asset_overview() to authenticated;

-- La lista de bienes con sus filtros (hasta 500).
create or replace function public.asset_list(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max      constant int := 500;
  v_guard    jsonb := public.asset_guard('assets.view');
  v_status   text := coalesce(nullif(p->>'status', ''), 'active');
  v_branch   uuid := public.try_uuid(p->>'branch_id');
  v_category uuid := public.try_uuid(p->>'category_id');
  v_entity   uuid := public.try_uuid(p->>'legal_entity_id');
  v_q        text := nullif(left(btrim(coalesce(p->>'q', '')), 80), '');
  v_rows     jsonb;
  v_total    int;
begin
  if v_guard is not null then return v_guard; end if;
  if v_status not in ('active', 'disposed', 'all') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un estado válido.');
  end if;
  select count(*), coalesce(jsonb_agg(x.j order by x.number), '[]'::jsonb) into v_total, v_rows
    from (select a.number,
                 jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name, 'category', c.name,
                   'category_id', c.id, 'fiscal_class', c.fiscal_class, 'branch', b.name, 'branch_id', b.id,
                   'legal_entity_id', a.legal_entity_id,
                   'responsible', case when e.id is not null then e.first_names || ' ' || e.last_names end,
                   'available_for_use_on', a.available_for_use_on, 'cost', a.cost,
                   'useful_life_months', a.useful_life_months, 'book_accumulated', bal.book_accumulated,
                   'net_value', bal.net_value, 'months_closed', bal.months_closed, 'status', a.status,
                   'disposed_on', a.disposed_on, 'parent_asset_id', a.parent_asset_id) as j
            from public.fixed_assets a
            join public.asset_categories c on c.id = a.category_id
            join public.branches b on b.id = a.branch_id
            join public.asset_balances() bal on bal.asset_id = a.id
            left join public.employees e on e.id = a.responsible_employee_id
           where a.tenant_id = public.current_tenant_id()
             and (v_status = 'all' or a.status = v_status)
             and (v_branch is null or a.branch_id = v_branch)
             and (v_category is null or a.category_id = v_category)
             and (v_entity is null or a.legal_entity_id = v_entity)
             and (v_q is null or a.name ilike '%' || v_q || '%' or a.code ilike '%' || v_q || '%'
                  or coalesce(a.serial_number, '') ilike '%' || v_q || '%')
           order by a.number
           limit c_max) x;
  return jsonb_build_object('ok', true, 'assets', v_rows, 'total', v_total, 'truncated', v_total >= c_max);
end $$;
revoke all on function public.asset_list(jsonb) from public, anon;
grant execute on function public.asset_list(jsonb) to authenticated;

-- Un bien con su calendario completo (marcando lo ya cerrado), su saldo de
-- apertura, sus componentes y su historia.
create or replace function public.asset_detail(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_events constant int := 50;
  v_guard  jsonb := public.asset_guard('assets.view');
  v_a      public.fixed_assets%rowtype;
  v_s      public.asset_settings%rowtype;
  v_bal    record;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_a from public.fixed_assets where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_a.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese bien no existe.');
  end if;
  select * into v_s from public.asset_settings where tenant_id = public.current_tenant_id();
  select * into v_bal from public.asset_balances() b where b.asset_id = v_a.id;
  return jsonb_build_object('ok', true,
    'asset', to_jsonb(v_a) || jsonb_build_object(
      'category', (select c.name from public.asset_categories c where c.id = v_a.category_id),
      'fiscal_class', (select c.fiscal_class from public.asset_categories c where c.id = v_a.category_id),
      'branch', (select b.name from public.branches b where b.id = v_a.branch_id),
      'legal_entity', (select le.legal_name from public.legal_entities le where le.id = v_a.legal_entity_id),
      'responsible', (select e.first_names || ' ' || e.last_names from public.employees e
                       where e.id = v_a.responsible_employee_id),
      'parent', (select jsonb_build_object('id', x.id, 'code', x.code, 'name', x.name) from public.fixed_assets x
                  where x.id = v_a.parent_asset_id),
      'cap_pct', (select public.asset_cap_pct(c.fiscal_class, v_a.available_for_use_on)
                    from public.asset_categories c where c.id = v_a.category_id),
      'first_period', case when v_a.useful_life_months is not null
                           then public.asset_first_period(v_a.available_for_use_on) end),
    'balances', jsonb_build_object('opening_book', v_bal.opening_book, 'opening_deductible', v_bal.opening_deductible,
      'book_accumulated', v_bal.book_accumulated, 'deductible_accumulated', v_bal.deductible_accumulated,
      'net_value', v_bal.net_value, 'months_closed', v_bal.months_closed, 'start_period', v_s.start_period),
    'editable', v_a.status = 'active',
    -- Lo que cambia el cálculo se congela al cerrar su primer mes.
    'frozen', exists (select 1 from public.asset_depreciation_lines l where l.asset_id = v_a.id),
    'components', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'code', x.code, 'name', x.name,
                     'cost', x.cost, 'status', x.status) order by x.number), '[]'::jsonb)
                     from public.fixed_assets x where x.parent_asset_id = v_a.id),
    'schedule', (select coalesce(jsonb_agg(jsonb_build_object('month_index', s.month_index, 'period', s.period,
                   'book_amount', s.book_amount, 'deductible_amount', s.deductible_amount,
                   'permanent_difference', s.permanent_difference, 'temporary_difference', s.temporary_difference,
                   'book_accumulated', s.book_accumulated, 'deductible_accumulated', s.deductible_accumulated,
                   'opening', v_s.start_period is not null and s.period < v_s.start_period,
                   'closed', exists (select 1 from public.asset_depreciation_lines l
                                      where l.asset_id = v_a.id and l.month_index = s.month_index))
                   order by s.month_index), '[]'::jsonb)
                   from public.asset_schedule(v_a.id) s),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('id', ev.id, 'at', ev.at, 'event', ev.event,
                 'details', ev.details, 'actor', (select pr.email from public.profiles pr where pr.id = ev.actor))
                 order by ev.at desc), '[]'::jsonb)
                 from (select * from public.asset_events e where e.asset_id = v_a.id
                        order by e.at desc limit c_events) ev));
end $$;
revoke all on function public.asset_detail(jsonb) from public, anon;
grant execute on function public.asset_detail(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 10) Lo que escribe el panel (assets.manage)
-- ---------------------------------------------------------------------
-- Crear o cambiar un bien. Lo que manda el cálculo (costo, residual, revalúo,
-- vida útil, disponible para uso, categoría, sucursal) se congela cuando el
-- bien ya tiene un mes cerrado: un revalúo o un cambio de vida útil se
-- registran con el contador (docs/25 §8). Un bien dado de baja solo cambia
-- sus notas.
create or replace function public.asset_save(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_life  constant int := 600;
  v_guard     jsonb := public.asset_guard('assets.manage');
  v_t         uuid := public.current_tenant_id();
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_old       public.fixed_assets%rowtype;
  v_new       public.fixed_assets%rowtype;
  v_cat       public.asset_categories%rowtype;
  v_branch    public.branches%rowtype;
  v_s         public.asset_settings%rowtype;
  v_frozen    boolean := false;
  v_changed   text[] := '{}';
  v_warning   text;
  v_id        uuid := public.try_uuid(p->>'id');
begin
  if v_guard is not null then return v_guard; end if;
  if v_id is not null then
    select * into v_old from public.fixed_assets where id = v_id and tenant_id = v_t for update;
    if v_old.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese bien no existe.');
    end if;
    v_frozen := exists (select 1 from public.asset_depreciation_lines l where l.asset_id = v_id);
  end if;
  select * into v_cat from public.asset_categories c
   where c.id = public.try_uuid(p->>'category_id') and c.tenant_id = v_t;
  if v_cat.id is null or (not v_cat.active and (v_old.id is null or v_old.category_id <> v_cat.id)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la categoría del bien.');
  end if;
  select * into v_branch from public.branches b where b.id = public.try_uuid(p->>'branch_id') and b.tenant_id = v_t;
  if v_branch.id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la sucursal donde está el bien.');
  end if;
  v_new := v_old;
  v_new.tenant_id := v_t;
  v_new.category_id := v_cat.id;
  v_new.branch_id := v_branch.id;
  v_new.legal_entity_id := v_branch.legal_entity_id;
  v_new.name := left(btrim(coalesce(p->>'name', '')), 120);
  v_new.description := nullif(left(btrim(coalesce(p->>'description', '')), 500), '');
  v_new.serial_number := nullif(left(btrim(coalesce(p->>'serial_number', '')), 80), '');
  v_new.location := nullif(left(btrim(coalesce(p->>'location', '')), 120), '');
  v_new.supplier_name := nullif(left(btrim(coalesce(p->>'supplier_name', '')), 120), '');
  v_new.invoice_number := nullif(left(btrim(coalesce(p->>'invoice_number', '')), 30), '');
  v_new.invoice_access_key := nullif(regexp_replace(coalesce(p->>'invoice_access_key', ''), '\s', '', 'g'), '');
  v_new.notes := nullif(left(btrim(coalesce(p->>'notes', '')), 500), '');
  v_new.purchased_on := public.try_date(p->>'purchased_on');
  v_new.available_for_use_on := public.try_date(p->>'available_for_use_on');
  v_new.cost := public.try_numeric(p->>'cost');
  v_new.residual_value := coalesce(public.try_numeric(p->>'residual_value'), 0);
  v_new.revaluation_amount := coalesce(public.try_numeric(p->>'revaluation_amount'), 0);
  v_new.useful_life_months := case when v_cat.fiscal_class = 'land' then null
                                   else coalesce(public.try_int(p->>'useful_life_months'), v_cat.default_life_months) end;
  v_new.vehicle_appraisal := case when v_cat.fiscal_class = 'vehicles' then public.try_numeric(p->>'vehicle_appraisal') end;
  v_new.responsible_employee_id := public.try_uuid(p->>'responsible_employee_id');
  v_new.parent_asset_id := public.try_uuid(p->>'parent_asset_id');
  if char_length(v_new.name) < 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el nombre del bien.');
  end if;
  if v_new.available_for_use_on is null or v_new.available_for_use_on > v_today then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe la fecha en que el bien quedó disponible para uso (no puede ser futura).');
  end if;
  if v_new.purchased_on is not null and v_new.purchased_on > v_new.available_for_use_on then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La compra no puede ser después de que el bien quedó disponible para uso.');
  end if;
  if v_new.cost is null or v_new.cost <= 0 or v_new.cost <> round(v_new.cost, 2) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el costo (con instalación y transporte), en dólares con centavos.');
  end if;
  if v_new.residual_value < 0 or v_new.residual_value >= v_new.cost or v_new.residual_value <> round(v_new.residual_value, 2) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El valor residual va de 0 a menos del costo.');
  end if;
  if v_new.revaluation_amount < 0 or v_new.revaluation_amount > v_new.cost - v_new.residual_value
     or v_new.revaluation_amount <> round(v_new.revaluation_amount, 2) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El revalúo no puede pasar del costo menos el residual.');
  end if;
  if v_cat.fiscal_class <> 'land' and (v_new.useful_life_months is null or v_new.useful_life_months not between 1 and c_max_life) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe la vida útil en meses (de 1 a 600).');
  end if;
  if v_new.vehicle_appraisal is not null and v_new.vehicle_appraisal < 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El avalúo del vehículo no puede ser negativo.');
  end if;
  if v_new.invoice_access_key is not null and v_new.invoice_access_key !~ '^[0-9]{49}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La clave de acceso del SRI tiene 49 dígitos.');
  end if;
  if v_new.responsible_employee_id is not null and not exists (select 1 from public.employees e
       where e.id = v_new.responsible_employee_id and e.tenant_id = v_t) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa persona no está en el personal.');
  end if;
  if v_new.parent_asset_id is not null and (v_new.parent_asset_id = v_id or not exists (select 1 from public.fixed_assets x
       where x.id = v_new.parent_asset_id and x.tenant_id = v_t and x.legal_entity_id = v_branch.legal_entity_id
         and x.parent_asset_id is null)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El bien del que es componente debe ser del mismo RUC y no ser, a su vez, un componente.');
  end if;
  if v_old.id is not null and v_old.status = 'disposed' then
    if (to_jsonb(v_new) - array['notes', 'updated_at']) is distinct from (to_jsonb(v_old) - array['notes', 'updated_at']) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un bien dado de baja solo cambia sus notas.');
    end if;
  end if;
  if v_frozen then
    if v_new.cost <> v_old.cost or v_new.residual_value <> v_old.residual_value
       or v_new.revaluation_amount <> v_old.revaluation_amount
       or v_new.useful_life_months is distinct from v_old.useful_life_months
       or v_new.available_for_use_on <> v_old.available_for_use_on
       or v_new.category_id <> v_old.category_id or v_new.legal_entity_id <> v_old.legal_entity_id
       or v_new.vehicle_appraisal is distinct from v_old.vehicle_appraisal then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Ese bien ya tiene un mes cerrado: lo que cambia su cálculo (costo, residual, revalúo, vida útil, fecha, categoría o RUC) se registra con el contador.');
    end if;
  end if;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  if v_s.capitalization_threshold is not null and v_new.cost < v_s.capitalization_threshold then
    v_warning := format('El costo (%s) está por debajo del umbral de capitalización (%s): según la política contable va a gasto, no a activo.',
                        to_char(v_new.cost, 'FM999999990.00'), to_char(v_s.capitalization_threshold, 'FM999999990.00'));
  end if;
  if v_old.id is null then
    perform pg_advisory_xact_lock(hashtext('ojo.assets_number:' || v_t::text));
    select coalesce(max(number), 0) + 1 into v_new.number from public.fixed_assets where tenant_id = v_t;
    v_new.id := gen_random_uuid();
    v_new.status := 'active';
    v_new.created_by := auth.uid();
    -- Columna por columna: code es generada.
    insert into public.fixed_assets (id, tenant_id, legal_entity_id, branch_id, category_id, parent_asset_id, number,
      name, description, serial_number, location, responsible_employee_id, supplier_name, invoice_number,
      invoice_access_key, purchased_on, available_for_use_on, cost, residual_value, revaluation_amount,
      useful_life_months, vehicle_appraisal, status, notes, created_by)
    values (v_new.id, v_new.tenant_id, v_new.legal_entity_id, v_new.branch_id, v_new.category_id,
      v_new.parent_asset_id, v_new.number, v_new.name, v_new.description, v_new.serial_number, v_new.location,
      v_new.responsible_employee_id, v_new.supplier_name, v_new.invoice_number, v_new.invoice_access_key,
      v_new.purchased_on, v_new.available_for_use_on, v_new.cost, v_new.residual_value, v_new.revaluation_amount,
      v_new.useful_life_months, v_new.vehicle_appraisal, v_new.status, v_new.notes, v_new.created_by);
    select * into v_new from public.fixed_assets where id = v_new.id;
    insert into public.asset_events (asset_id, actor, event, details)
    values (v_new.id, auth.uid(), 'created', jsonb_build_object('code', v_new.code, 'cost', v_new.cost));
    perform public.log_audit('assets.created', 'fixed_asset', v_new.id::text,
      jsonb_build_object('code', v_new.code, 'cost', v_new.cost, 'category', v_cat.name));
  else
    select coalesce(array_agg(k), '{}') into v_changed
      from jsonb_each(to_jsonb(v_new) - array['updated_at']) n(k, v)
     where v is distinct from (to_jsonb(v_old) -> k);
    if cardinality(v_changed) = 0 then
      return jsonb_build_object('ok', true, 'id', v_old.id, 'code', v_old.code, 'unchanged', true, 'warning', v_warning);
    end if;
    v_new.updated_at := now();
    update public.fixed_assets set
      category_id = v_new.category_id, branch_id = v_new.branch_id, legal_entity_id = v_new.legal_entity_id,
      parent_asset_id = v_new.parent_asset_id, name = v_new.name, description = v_new.description,
      serial_number = v_new.serial_number, location = v_new.location,
      responsible_employee_id = v_new.responsible_employee_id, supplier_name = v_new.supplier_name,
      invoice_number = v_new.invoice_number, invoice_access_key = v_new.invoice_access_key,
      purchased_on = v_new.purchased_on, available_for_use_on = v_new.available_for_use_on, cost = v_new.cost,
      residual_value = v_new.residual_value, revaluation_amount = v_new.revaluation_amount,
      useful_life_months = v_new.useful_life_months, vehicle_appraisal = v_new.vehicle_appraisal,
      notes = v_new.notes, updated_at = now()
     where id = v_old.id;
    insert into public.asset_events (asset_id, actor, event, details)
    values (v_old.id, auth.uid(), 'updated', jsonb_build_object('fields', to_jsonb(v_changed)));
    perform public.log_audit('assets.updated', 'fixed_asset', v_old.id::text, jsonb_build_object('fields', to_jsonb(v_changed)));
  end if;
  return jsonb_build_object('ok', true, 'id', v_new.id, 'code', v_new.code, 'warning', v_warning);
end $$;
revoke all on function public.asset_save(jsonb) from public, anon;
grant execute on function public.asset_save(jsonb) to authenticated;

-- Una categoría nueva o cambiada (R30): siempre con su clase fiscal; la clase
-- no cambia si ya tiene bienes (cambiaría su tope).
create or replace function public.asset_category_save(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_life constant int := 600;
  v_guard jsonb := public.asset_guard('assets.manage');
  v_t     uuid := public.current_tenant_id();
  v_id    uuid := public.try_uuid(p->>'id');
  v_old   public.asset_categories%rowtype;
  v_name  text := left(btrim(coalesce(p->>'name', '')), 80);
  v_class text := coalesce(p->>'fiscal_class', '');
  v_life  int := public.try_int(p->>'default_life_months');
  v_active boolean := coalesce((p->>'active')::boolean, true);
begin
  if v_guard is not null then return v_guard; end if;
  if v_id is not null then
    select * into v_old from public.asset_categories where id = v_id and tenant_id = v_t for update;
    if v_old.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa categoría no existe.');
    end if;
    v_class := coalesce(nullif(v_class, ''), v_old.fiscal_class);
    v_life := coalesce(v_life, v_old.default_life_months);
  end if;
  if char_length(v_name) < 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el nombre de la categoría.');
  end if;
  if v_class not in ('buildings', 'installations', 'machinery', 'equipment', 'furniture', 'vehicles', 'it', 'software', 'land') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la clase fiscal de la categoría (manda el tope del SRI).');
  end if;
  if v_class = 'land' then
    v_life := null;
  elsif v_life is null or v_life not between 1 and c_max_life then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe la vida útil sugerida en meses (de 1 a 600).');
  end if;
  if exists (select 1 from public.asset_categories c where c.tenant_id = v_t and lower(c.name) = lower(v_name)
              and c.id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ya hay una categoría con ese nombre.');
  end if;
  if v_old.id is not null and v_class <> v_old.fiscal_class
     and exists (select 1 from public.fixed_assets a where a.category_id = v_old.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Esa categoría ya tiene bienes: su clase fiscal no cambia (cambiaría el tope). Crea otra categoría.');
  end if;
  if v_old.id is null then
    insert into public.asset_categories (name, fiscal_class, default_life_months, active)
    values (v_name, v_class, v_life, v_active) returning id into v_id;
    perform public.log_audit('assets.category_created', 'asset_category', v_id::text,
      jsonb_build_object('name', v_name, 'fiscal_class', v_class));
  else
    update public.asset_categories set name = v_name, fiscal_class = v_class, default_life_months = v_life,
      active = v_active, updated_at = now()
     where id = v_id;
    perform public.log_audit('assets.category_updated', 'asset_category', v_id::text,
      jsonb_build_object('name', v_name, 'fiscal_class', v_class, 'active', v_active));
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.asset_category_save(jsonb) from public, anon;
grant execute on function public.asset_category_save(jsonb) to authenticated;

-- Los ajustes del módulo: el primer mes que deprecia el sistema (no cambia
-- con un mes cerrado), la tarifa del impuesto diferido y el umbral.
create or replace function public.asset_settings_save(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_rate constant numeric := 100;
  v_guard  jsonb := public.asset_guard('assets.manage');
  v_t      uuid := public.current_tenant_id();
  v_old    public.asset_settings%rowtype;
  v_start  date := public.try_date(p->>'start_period');
  v_rate   numeric := public.try_numeric(p->>'deferred_tax_rate');
  v_thr    numeric := public.try_numeric(p->>'capitalization_threshold');
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
begin
  if v_guard is not null then return v_guard; end if;
  insert into public.asset_settings (tenant_id) values (v_t) on conflict (tenant_id) do nothing;
  select * into v_old from public.asset_settings where tenant_id = v_t for update;
  if p ? 'start_period' then
    if v_start is null or v_start <> date_trunc('month', v_start::timestamp)::date
       or v_start > date_trunc('month', v_today::timestamp)::date then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'El primer mes que deprecia el sistema es un mes (día 1) que ya empezó.');
    end if;
    if v_start is distinct from v_old.start_period and exists (select 1 from public.depreciation_periods where tenant_id = v_t) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Ya hay meses cerrados: el primer mes del sistema no cambia.');
    end if;
  else
    v_start := v_old.start_period;
  end if;
  if p ? 'deferred_tax_rate' then
    if v_rate is null or v_rate < 0 or v_rate > c_max_rate or v_rate <> round(v_rate, 2) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La tarifa del impuesto diferido va de 0 a 100 %.');
    end if;
  else
    v_rate := v_old.deferred_tax_rate;
  end if;
  if p ? 'capitalization_threshold' then
    if nullif(p->>'capitalization_threshold', '') is not null and (v_thr is null or v_thr < 0 or v_thr <> round(v_thr, 2)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El umbral de capitalización es un monto en dólares (o vacío).');
    end if;
  else
    v_thr := v_old.capitalization_threshold;
  end if;
  update public.asset_settings set start_period = v_start, deferred_tax_rate = v_rate, capitalization_threshold = v_thr,
    updated_by = auth.uid(), updated_at = now()
   where tenant_id = v_t;
  perform public.log_audit('assets.settings_saved', 'asset_settings', v_t::text,
    jsonb_build_object('start_period', v_start, 'deferred_tax_rate', v_rate, 'capitalization_threshold', v_thr));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.asset_settings_save(jsonb) from public, anon;
grant execute on function public.asset_settings_save(jsonb) to authenticated;
