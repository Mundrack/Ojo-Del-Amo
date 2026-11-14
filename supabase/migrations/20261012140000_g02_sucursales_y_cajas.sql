-- =====================================================================
-- G02 · Sucursales y cajas (docs/21 G02, docs/25 §5.2 y §6.1, R23)
-- Expand: extensión ltree, seis tablas, funciones del admin, módulos del
-- bloque 3b y dos columnas en orders, que se rellenan aquí mismo.
-- Idempotente y no destructiva. Toca pedidos: va con respaldo previo.
--
-- Dos ejes que se unen en la sucursal y en la caja:
--   · el árbol de la cadena (org_unit_kinds, org_units) lo arma el dueño;
--   · lo fiscal (legal_entities = cada RUC) lo fija el SRI. Una sucursal es
--     un establecimiento y una caja un punto de emisión (las tablas del SRI
--     las cuelga H25 de branches y cash_registers).
-- El Ojo del Amo queda con su entidad legal (copiada de la ficha del
-- negocio y sincronizada con ella), una sucursal «Matriz» y dos cajas:
-- «Caja principal» y «Web». Sin module_sucursales, el árbol no se muestra
-- y no se crean más sucursales.
-- Pedidos: orders.branch_id (la sucursal) y orders.channel (dine_in,
-- takeaway, delivery o web) los pone create_order en el servidor; los viejos
-- se rellenan con la única sucursal. El NOT NULL va en una migración
-- posterior, después del deploy (contract, regla 3).
-- =====================================================================

create extension if not exists ltree with schema extensions;

-- ---------------------------------------------------------------------
-- 0) Módulos del bloque 3b y siguientes (nacen apagados)
-- ---------------------------------------------------------------------
insert into public.module_switches (key, enabled)
values ('module_sucursales', false), ('module_caja', false), ('module_rrhh', false),
       ('module_declaraciones', false), ('module_activos', false)
on conflict (tenant_id, key) do nothing;

create or replace function public.set_module_switch(p_key text, p_enabled boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador enciende o apaga módulos.');
  end if;
  if p_key is null or p_key not in ('module_mapa', 'module_clientes', 'module_envios', 'module_facturacion', 'module_personalizacion', 'module_sucursales', 'module_caja', 'module_rrhh', 'module_declaraciones', 'module_activos') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese módulo no existe.');
  end if;
  if p_enabled is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica si el módulo queda encendido o apagado.');
  end if;
  insert into public.module_switches (key, enabled, updated_by)
  values (p_key, p_enabled, auth.uid())
  on conflict (tenant_id, key) do update
    set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  return jsonb_build_object('ok', true, 'key', p_key, 'enabled', p_enabled);
end $$;
revoke all on function public.set_module_switch(text, boolean) from public, anon;
grant execute on function public.set_module_switch(text, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- 1) legal_entities · cada RUC de la cadena
-- ---------------------------------------------------------------------
create table if not exists public.legal_entities (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  legal_name  text not null check (char_length(legal_name) between 1 and 160),
  ruc         text check (ruc is null or (ruc ~ '^[0-9]{13}$' and right(ruc, 3) <> '000')),
  -- Obligado a llevar contabilidad: decide qué se declara y quién firma.
  keeps_books boolean not null default false,
  regime      text check (regime is null or regime in ('general', 'rimpe_emprendedor', 'rimpe_popular')),
  is_default  boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists legal_entities_default_key
  on public.legal_entities (tenant_id) where is_default;
create unique index if not exists legal_entities_ruc_key
  on public.legal_entities (tenant_id, ruc) where ruc is not null;
comment on table public.legal_entities is
  'Cada RUC de la cadena (G02). La predeterminada copia la razón social y el RUC de business_profile (Configuración → Negocio) y se sincroniza con ella.';

-- ---------------------------------------------------------------------
-- 2) Árbol de la cadena: niveles (catálogo editable, R30) y nodos (ltree)
-- ---------------------------------------------------------------------
create table if not exists public.org_unit_kinds (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  name       text not null check (char_length(btrim(name)) between 1 and 60),
  sort_order smallint not null default 0,
  created_at timestamptz not null default now()
);
create unique index if not exists org_unit_kinds_name_key
  on public.org_unit_kinds (tenant_id, lower(btrim(name)));
insert into public.org_unit_kinds (name, sort_order)
select v.name, v.ord
  from (values ('País', 1), ('Ciudad', 2), ('Zona', 3)) as v(name, ord)
 where not exists (select 1 from public.org_unit_kinds k
                    where k.tenant_id = public.current_tenant_id()
                      and lower(k.name) = lower(v.name));

create table if not exists public.org_units (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  parent_id  uuid references public.org_units(id) on delete restrict,
  kind_id    uuid not null references public.org_unit_kinds(id) on delete restrict,
  name       text not null check (char_length(btrim(name)) between 1 and 120),
  path       extensions.ltree not null,
  created_at timestamptz not null default now(),
  constraint org_units_not_self check (parent_id is null or parent_id <> id)
);
create index if not exists org_units_path_gist on public.org_units using gist (path);
create index if not exists org_units_parent_idx on public.org_units (parent_id);

-- El camino se calcula solo y no admite ciclos: un nodo no puede colgar de
-- uno de sus descendientes. Al moverlo, sus descendientes se mueven con él.
create or replace function public.org_units_set_path()
returns trigger
language plpgsql
set search_path = public, extensions
as $$
declare
  v_parent ltree;
  v_label  text := 'u' || replace(new.id::text, '-', '');
begin
  if new.parent_id is null then
    new.path := v_label::ltree;
  else
    select path into v_parent from public.org_units where id = new.parent_id;
    if v_parent is null then
      raise exception 'El nivel de arriba no existe.';
    end if;
    if tg_op = 'UPDATE' and v_parent <@ old.path then
      raise exception 'Un nivel no puede quedar debajo de sí mismo.';
    end if;
    new.path := v_parent || v_label::ltree;
  end if;
  return new;
end $$;
drop trigger if exists trg_org_units_path on public.org_units;
create trigger trg_org_units_path
  before insert or update of parent_id on public.org_units
  for each row execute function public.org_units_set_path();

create or replace function public.org_units_move_children()
returns trigger
language plpgsql
set search_path = public, extensions
as $$
begin
  if new.path is distinct from old.path then
    update public.org_units
       set path = new.path || subpath(path, nlevel(old.path))
     where path <@ old.path and id <> new.id;
  end if;
  return null;
end $$;
drop trigger if exists trg_org_units_move on public.org_units;
create trigger trg_org_units_move
  after update of parent_id on public.org_units
  for each row execute function public.org_units_move_children();

-- ---------------------------------------------------------------------
-- 3) branches · la sucursal (un local = un establecimiento del SRI)
-- ---------------------------------------------------------------------
create table if not exists public.branches (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  org_unit_id     uuid references public.org_units(id) on delete restrict,
  name            text not null check (char_length(btrim(name)) between 1 and 120),
  address         text check (address is null or char_length(address) <= 200),
  city            text check (city is null or char_length(city) <= 80),
  timezone        text not null default 'America/Guayaquil'
                  check (char_length(timezone) between 3 and 64),
  status          text not null default 'active'
                  check (status in ('planned', 'active', 'temporarily_closed', 'closed')),
  is_default      boolean not null default false,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create unique index if not exists branches_default_key
  on public.branches (tenant_id) where is_default;
create unique index if not exists branches_name_key
  on public.branches (tenant_id, lower(btrim(name)));
comment on table public.branches is
  'Sucursales (G02). Se cierran, nunca se borran: su historial de ventas se conserva.';

-- ---------------------------------------------------------------------
-- 4) cash_registers · las cajas de cada sucursal (una caja = un punto de emisión)
-- ---------------------------------------------------------------------
create table if not exists public.cash_registers (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  branch_id  uuid not null references public.branches(id) on delete restrict,
  name       text not null check (char_length(btrim(name)) between 1 and 60),
  kind       text not null default 'pos' check (kind in ('pos', 'web')),
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists cash_registers_name_key
  on public.cash_registers (branch_id, lower(btrim(name)));
create unique index if not exists cash_registers_web_key
  on public.cash_registers (branch_id) where kind = 'web';

-- ---------------------------------------------------------------------
-- 5) branch_permits · permisos de funcionamiento con vencimiento
-- ---------------------------------------------------------------------
create table if not exists public.branch_permits (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  branch_id  uuid not null references public.branches(id) on delete restrict,
  kind       text not null check (kind in ('luae', 'turismo', 'bomberos', 'sanitario', 'otro')),
  label      text check (label is null or char_length(btrim(label)) between 1 and 80),
  number     text check (number is null or char_length(number) <= 60),
  expires_on date,
  notes      text check (notes is null or char_length(notes) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint branch_permits_other_label check (kind <> 'otro' or label is not null)
);
create index if not exists branch_permits_expiry_idx on public.branch_permits (tenant_id, expires_on);

-- ---------------------------------------------------------------------
-- 6) RLS: solo el admin lee; nadie escribe por REST (lo hacen las RPC)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['legal_entities', 'org_unit_kinds', 'org_units', 'branches',
                           'cash_registers', 'branch_permits'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_admin_select', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using ((select public.is_admin()) and tenant_id = public.current_tenant_id())',
      t || '_admin_select', t);
  end loop;
end $$;

drop trigger if exists trg_legal_entities_updated_at on public.legal_entities;
create trigger trg_legal_entities_updated_at before update on public.legal_entities
  for each row execute function public.set_updated_at();
drop trigger if exists trg_branches_updated_at on public.branches;
create trigger trg_branches_updated_at before update on public.branches
  for each row execute function public.set_updated_at();
drop trigger if exists trg_branch_permits_updated_at on public.branch_permits;
create trigger trg_branch_permits_updated_at before update on public.branch_permits
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------
-- 7) Lo que ya existe: entidad, Matriz y sus dos cajas
-- ---------------------------------------------------------------------
insert into public.legal_entities (tenant_id, legal_name, ruc, is_default)
select b.tenant_id, coalesce(nullif(btrim(b.legal_name), ''), b.trade_name),
       case when b.ruc ~ '^[0-9]{13}$' and right(b.ruc, 3) <> '000' then b.ruc end, true
  from public.business_profile b
 where not exists (select 1 from public.legal_entities le
                    where le.tenant_id = b.tenant_id and le.is_default);

insert into public.branches (tenant_id, legal_entity_id, name, address, city, is_default, status)
select le.tenant_id, le.id, 'Matriz', b.address_line1, b.city, true, 'active'
  from public.legal_entities le
  join public.business_profile b on b.tenant_id = le.tenant_id
 where le.is_default
   and not exists (select 1 from public.branches br
                    where br.tenant_id = le.tenant_id and br.is_default);

insert into public.cash_registers (tenant_id, branch_id, name, kind)
select br.tenant_id, br.id, v.name, v.kind
  from public.branches br
 cross join (values ('Caja principal', 'pos'), ('Web', 'web')) as v(name, kind)
 where br.is_default
   and not exists (select 1 from public.cash_registers c
                    where c.branch_id = br.id and c.kind = v.kind);

-- La razón social y el RUC se editan en Configuración → Negocio (H07): la
-- entidad predeterminada los copia para no tener dos verdades.
create or replace function public.sync_default_legal_entity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.legal_entities
     set legal_name = coalesce(nullif(btrim(new.legal_name), ''), new.trade_name),
         ruc = case when new.ruc ~ '^[0-9]{13}$' and right(new.ruc, 3) <> '000' then new.ruc end
   where tenant_id = new.tenant_id and is_default;
  return null;
end $$;
drop trigger if exists trg_sync_default_legal_entity on public.business_profile;
create trigger trg_sync_default_legal_entity
  after insert or update of legal_name, ruc, trade_name on public.business_profile
  for each row execute function public.sync_default_legal_entity();

-- Sucursal predeterminada (interna): la usa create_order.
create or replace function public.default_branch_id()
returns uuid
language sql stable security definer
set search_path = public
as $$
  select id from public.branches
   where tenant_id = public.current_tenant_id() and is_default
   limit 1
$$;
revoke all on function public.default_branch_id() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 8) orders.branch_id y orders.channel, rellenados en la misma migración
-- ---------------------------------------------------------------------
alter table public.orders add column if not exists branch_id uuid
  references public.branches(id) on delete restrict;
alter table public.orders add column if not exists channel text;
alter table public.orders drop constraint if exists orders_channel_chk;
alter table public.orders add constraint orders_channel_chk
  check (channel is null or channel in ('dine_in', 'takeaway', 'delivery', 'web'));
create index if not exists orders_branch_created_idx on public.orders (branch_id, created_at desc);
comment on column public.orders.branch_id is 'Sucursal del pedido (G02); la pone create_order.';
comment on column public.orders.channel is
  'Canal (G02): web si lo hizo el cliente en la web; si lo registró el personal, según el tipo (dine_in, takeaway o delivery).';

update public.orders
   set branch_id = public.default_branch_id()
 where branch_id is null;
update public.orders
   set channel = case
     when created_by is null then 'web'
     when order_type = 'para_llevar' then 'takeaway'
     when order_type = 'domicilio' then 'delivery'
     else 'dine_in'
   end
 where channel is null;

-- ---------------------------------------------------------------------
-- 9) Escrituras del admin (Gerencia → Sucursales). Cada una deja su fila
--    en la bitácora (G01) y responde {ok, id} o {ok:false, error, message}.
-- ---------------------------------------------------------------------
create or replace function public.save_legal_entity(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_name    text := nullif(btrim(coalesce(p->>'legal_name', '')), '');
  v_ruc     text := nullif(btrim(coalesce(p->>'ruc', '')), '');
  v_regime  text := nullif(p->>'regime', '');
  v_books   boolean;
  v_default boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las entidades legales.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'keeps_books') is distinct from 'boolean'
     or (v_regime is not null and v_regime not in ('general', 'rimpe_emprendedor', 'rimpe_popular')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa los datos de la entidad legal.');
  end if;
  v_books := (p->>'keeps_books')::boolean;
  if v_id is not null then
    select is_default into v_default from public.legal_entities
     where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'Esa entidad legal no existe.');
    end if;
  end if;
  -- La predeterminada toma razón social y RUC de Configuración → Negocio.
  if coalesce(v_default, false) then
    update public.legal_entities set keeps_books = v_books, regime = v_regime where id = v_id;
  else
    if v_name is null or char_length(v_name) > 160
       or (v_ruc is not null and (v_ruc !~ '^[0-9]{13}$' or right(v_ruc, 3) = '000')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La razón social es obligatoria y el RUC tiene 13 dígitos (establecimiento distinto de 000).');
    end if;
    if not public.is_module_enabled('module_sucursales') and v_id is null then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para agregar otra entidad legal enciende Sucursales en Configuración → Módulos.');
    end if;
    if exists (select 1 from public.legal_entities
                where tenant_id = public.current_tenant_id() and ruc = v_ruc
                  and id is distinct from v_id) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Ya hay una entidad legal con ese RUC.');
    end if;
    if v_id is null then
      insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
      values (v_name, v_ruc, v_books, v_regime) returning id into v_id;
    else
      update public.legal_entities
         set legal_name = v_name, ruc = v_ruc, keeps_books = v_books, regime = v_regime
       where id = v_id;
    end if;
  end if;
  perform public.log_audit('branch.legal_entity_saved', 'legal_entity', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_legal_entity(jsonb) from public, anon;
grant execute on function public.save_legal_entity(jsonb) to authenticated;

-- «Crear nueva opción» en los niveles del árbol (R30).
create or replace function public.create_org_unit_kind(p_name text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_id   uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el árbol de la cadena.');
  end if;
  if char_length(v_name) not between 1 and 60 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El nombre del nivel va de 1 a 60 caracteres.');
  end if;
  select id into v_id from public.org_unit_kinds
   where tenant_id = public.current_tenant_id() and lower(btrim(name)) = lower(v_name);
  if v_id is null then
    insert into public.org_unit_kinds (name, sort_order)
    values (v_name, coalesce((select max(sort_order) + 1 from public.org_unit_kinds
                               where tenant_id = public.current_tenant_id()), 1))
    returning id into v_id;
    perform public.log_audit('branch.org_kind_created', 'org_unit_kind', v_id::text, '{}'::jsonb);
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.create_org_unit_kind(text) from public, anon;
grant execute on function public.create_org_unit_kind(text) to authenticated;

create or replace function public.save_org_unit(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_parent uuid := public.try_uuid(p->>'parent_id');
  v_kind   uuid := public.try_uuid(p->>'kind_id');
  v_name   text := btrim(coalesce(p->>'name', ''));
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el árbol de la cadena.');
  end if;
  if not public.is_module_enabled('module_sucursales') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El árbol de la cadena se usa con Sucursales encendido (Configuración → Módulos).');
  end if;
  if char_length(v_name) not between 1 and 120 or v_kind is null
     or not exists (select 1 from public.org_unit_kinds
                     where id = v_kind and tenant_id = public.current_tenant_id())
     or (p->>'parent_id' is not null and p->>'parent_id' <> '' and
         (v_parent is null or not exists (select 1 from public.org_units
                                           where id = v_parent and tenant_id = public.current_tenant_id()))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, el nivel y de qué cuelga.');
  end if;
  begin
    if v_id is null then
      insert into public.org_units (parent_id, kind_id, name)
      values (v_parent, v_kind, v_name) returning id into v_id;
    else
      update public.org_units set parent_id = v_parent, kind_id = v_kind, name = v_name
       where id = v_id and tenant_id = public.current_tenant_id();
      if not found then
        return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese nivel no existe.');
      end if;
    end if;
  exception when raise_exception or check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Un nivel no puede quedar debajo de sí mismo.');
  end;
  perform public.log_audit('branch.org_unit_saved', 'org_unit', v_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_org_unit(jsonb) from public, anon;
grant execute on function public.save_org_unit(jsonb) to authenticated;

create or replace function public.save_branch(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_entity  uuid := public.try_uuid(p->>'legal_entity_id');
  v_unit    uuid := public.try_uuid(p->>'org_unit_id');
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_address text := nullif(btrim(coalesce(p->>'address', '')), '');
  v_city    text := nullif(btrim(coalesce(p->>'city', '')), '');
  v_status  text := coalesce(nullif(p->>'status', ''), 'active');
  v_old     record;
  v_new     uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las sucursales.');
  end if;
  if char_length(v_name) not between 1 and 120
     or char_length(coalesce(v_address, '')) > 200 or char_length(coalesce(v_city, '')) > 80
     or v_status not in ('planned', 'active', 'temporarily_closed', 'closed')
     or (p->>'org_unit_id' is not null and p->>'org_unit_id' <> '' and
         (v_unit is null or not exists (select 1 from public.org_units
                                         where id = v_unit and tenant_id = public.current_tenant_id())))
     or (v_entity is not null and not exists (select 1 from public.legal_entities
                                               where id = v_entity and tenant_id = public.current_tenant_id())) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el nombre, la dirección, el estado y la entidad legal de la sucursal.');
  end if;
  if exists (select 1 from public.branches
              where tenant_id = public.current_tenant_id()
                and lower(btrim(name)) = lower(v_name) and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Ya hay una sucursal con ese nombre.');
  end if;
  if v_id is null then
    if not public.is_module_enabled('module_sucursales') then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para abrir otra sucursal enciende Sucursales en Configuración → Módulos.');
    end if;
    insert into public.branches (legal_entity_id, org_unit_id, name, address, city, status)
    values (coalesce(v_entity, (select id from public.legal_entities
                                 where tenant_id = public.current_tenant_id() and is_default)),
            v_unit, v_name, v_address, v_city, v_status)
    returning id into v_new;
    insert into public.cash_registers (branch_id, name, kind)
    values (v_new, 'Caja principal', 'pos'), (v_new, 'Web', 'web');
    perform public.log_audit('branch.saved', 'branch', v_new::text, jsonb_build_object('status', v_status));
    return jsonb_build_object('ok', true, 'id', v_new);
  end if;
  select * into v_old from public.branches
   where id = v_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa sucursal no existe.');
  end if;
  -- La predeterminada atiende la web y los pedidos sin sucursal: no se cierra.
  if v_old.is_default and v_status <> 'active' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'La sucursal principal no se puede cerrar: atiende los pedidos de la web.');
  end if;
  update public.branches
     set name = v_name, address = v_address, city = v_city, status = v_status,
         org_unit_id = v_unit, legal_entity_id = coalesce(v_entity, legal_entity_id)
   where id = v_id;
  perform public.log_audit(
    case when v_status is distinct from v_old.status then 'branch.status_changed' else 'branch.saved' end,
    'branch', v_id::text,
    case when v_status is distinct from v_old.status
      then jsonb_build_object('from', v_old.status, 'to', v_status) else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_branch(jsonb) from public, anon;
grant execute on function public.save_branch(jsonb) to authenticated;

create or replace function public.save_cash_register(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id     uuid := public.try_uuid(p->>'id');
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_name   text := btrim(coalesce(p->>'name', ''));
  v_active boolean;
  v_kind   text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las cajas.');
  end if;
  if char_length(v_name) not between 1 and 60
     or jsonb_typeof(p->'active') is distinct from 'boolean' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El nombre de la caja va de 1 a 60 caracteres.');
  end if;
  v_active := (p->>'active')::boolean;
  if v_id is null then
    if v_branch is null or not exists (select 1 from public.branches
                                        where id = v_branch and tenant_id = public.current_tenant_id()) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Esa sucursal no existe.');
    end if;
  else
    select branch_id, kind into v_branch, v_kind from public.cash_registers
     where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa caja no existe.');
    end if;
    if v_kind = 'web' and not v_active then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'La caja web no se desactiva: recibe los pedidos de la página.');
    end if;
  end if;
  if exists (select 1 from public.cash_registers
              where branch_id = v_branch and lower(btrim(name)) = lower(v_name)
                and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'duplicate',
      'message', 'Esa sucursal ya tiene una caja con ese nombre.');
  end if;
  if v_id is null then
    insert into public.cash_registers (branch_id, name, kind, active)
    values (v_branch, v_name, 'pos', v_active) returning id into v_id;
  else
    update public.cash_registers set name = v_name, active = v_active where id = v_id;
  end if;
  perform public.log_audit('branch.cash_register_saved', 'cash_register', v_id::text,
    jsonb_build_object('active', v_active));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_cash_register(jsonb) from public, anon;
grant execute on function public.save_cash_register(jsonb) to authenticated;

create or replace function public.save_branch_permit(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id      uuid := public.try_uuid(p->>'id');
  v_branch  uuid := public.try_uuid(p->>'branch_id');
  v_kind    text := p->>'kind';
  v_label   text := nullif(btrim(coalesce(p->>'label', '')), '');
  v_number  text := nullif(btrim(coalesce(p->>'number', '')), '');
  v_notes   text := nullif(btrim(coalesce(p->>'notes', '')), '');
  v_expires date := public.try_date(p->>'expires_on');
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia los permisos de funcionamiento.');
  end if;
  if v_branch is null
     or not exists (select 1 from public.branches where id = v_branch and tenant_id = public.current_tenant_id())
     or v_kind is null or v_kind not in ('luae', 'turismo', 'bomberos', 'sanitario', 'otro')
     or (v_kind = 'otro' and v_label is null)
     or char_length(coalesce(v_label, '')) > 80 or char_length(coalesce(v_number, '')) > 60
     or char_length(coalesce(v_notes, '')) > 300
     or (p->>'expires_on' is not null and p->>'expires_on' <> '' and v_expires is null) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa el tipo de permiso, su nombre y la fecha de vencimiento.');
  end if;
  if v_id is null then
    insert into public.branch_permits (branch_id, kind, label, number, expires_on, notes)
    values (v_branch, v_kind, v_label, v_number, v_expires, v_notes) returning id into v_id;
  else
    update public.branch_permits
       set branch_id = v_branch, kind = v_kind, label = v_label, number = v_number,
           expires_on = v_expires, notes = v_notes
     where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese permiso no existe.');
    end if;
  end if;
  perform public.log_audit('branch.permit_saved', 'branch_permit', v_id::text, jsonb_build_object('kind', v_kind));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_branch_permit(jsonb) from public, anon;
grant execute on function public.save_branch_permit(jsonb) to authenticated;

create or replace function public.delete_branch_permit(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia los permisos de funcionamiento.');
  end if;
  delete from public.branch_permits where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese permiso no existe.');
  end if;
  perform public.log_audit('branch.permit_deleted', 'branch_permit', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_branch_permit(uuid) from public, anon;
grant execute on function public.delete_branch_permit(uuid) to authenticated;

-- Borrar un nivel del árbol: solo si no tiene niveles debajo ni sucursales.
create or replace function public.delete_org_unit(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el árbol de la cadena.');
  end if;
  if exists (select 1 from public.org_units where parent_id = p_id)
     or exists (select 1 from public.branches where org_unit_id = p_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese nivel tiene otros niveles o sucursales: muévelos antes de borrarlo.');
  end if;
  delete from public.org_units where id = p_id and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese nivel no existe.');
  end if;
  perform public.log_audit('branch.org_unit_deleted', 'org_unit', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_org_unit(uuid) from public, anon;
grant execute on function public.delete_org_unit(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 10) create_order · versión H06b + H11a + H15a + H16 + DR22 + G02 (sucursal y canal)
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
    id, client_ref, customer_name, customer_phone, customer_id, created_by,
    order_type, status, payment_status, payment_method, paid_at,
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
  'Única vía pública para crear pedidos. Valida y recalcula todo en el servidor, exige el consentimiento vigente, guarda alergias solo con autorización, valida cédula/RUC, teléfono y dirección, limita intentos por IP, teléfono y en total, es idempotente por client_ref, reserva stock con locks ordenados y devuelve {ok:false, error, message} ante cualquier rechazo. Desde H11a, un pedido creado por el admin queda sin customer_id y con created_by = admin. Desde H15a acepta una ubicación de entrega opcional (module_mapa). Desde H16 el admin puede vincular un cliente frecuente con consentimiento vigente (module_clientes). Desde DR22 suma al total la tarifa de envío por distancia (o la que fija el admin) y la guarda en delivery_fee con su origen. Desde G02 pone la sucursal y el canal del pedido.';

