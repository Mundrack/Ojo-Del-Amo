-- =====================================================================
-- G16a · Contabilidad, el núcleo (DR35, D41; docs/36).
--
-- El libro diario de partida doble del negocio, por RUC, con líneas por
-- sucursal:
--   · permisos accounting.view / manage / approve / close (para el rol
--     Contabilidad) y el módulo module_contabilidad, apagado por defecto;
--   · los roles del sistema (ledger_roles, el mismo catálogo para todos):
--     los asientos automáticos (G16b) nunca usan códigos de cuenta, sino
--     roles que cada negocio asigna a una cuenta de su plan;
--   · el plan de cuentas de cada negocio (ledger_accounts), con uno
--     provisional sembrado que valida el contador;
--   · los asientos (journal_entries) y sus líneas (journal_lines): nacen en
--     borrador; aprobados no cambian nunca (una corrección es otro asiento);
--     un asiento manual lo aprueba otra persona, salvo el dueño;
--   · los meses (accounting_periods) cierran en orden y al cerrar numeran
--     los asientos sin huecos, por RUC y ejercicio (journal_counters);
--   · las tablas que usan los asientos automáticos de G16b
--     (journal_source_postings, journal_source_accounts);
--   · el libro diario, el mayor y el balance de comprobación.
-- Sin fecha de inicio de los libros (accounting_settings.start_date) no se
-- aprueba nada y los automáticos quedan quietos. El hogar nunca entra.
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Permisos y módulo
-- ---------------------------------------------------------------------
insert into public.permissions (key, area, sort_order) values
  ('accounting.view', 'accounting', 23),
  ('accounting.manage', 'accounting', 24),
  ('accounting.approve', 'accounting', 25),
  ('accounting.close', 'accounting', 26)
on conflict (key) do nothing;
insert into public.role_permissions (role_id, permission_key)
select r.id, k
  from public.roles r
 cross join unnest(array['accounting.view', 'accounting.manage', 'accounting.approve', 'accounting.close']) k
 where r.system_key = 'accounting'
on conflict do nothing;

insert into public.module_switches (key, enabled) values ('module_contabilidad', false)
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
  if p_key is null or p_key not in ('module_mapa', 'module_clientes', 'module_envios', 'module_facturacion', 'module_personalizacion', 'module_sucursales', 'module_caja', 'module_rrhh', 'module_declaraciones', 'module_activos', 'module_contabilidad') then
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

-- ¿Está encendido el módulo? Las policies de lectura lo piden, como las RPC
-- (lo aprendido en la revisión de G14b: una policy no puede llamar a una
-- función interna). Solo dice sí o no.
create or replace function public.accounting_module_enabled()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_module_enabled('module_contabilidad');
$$;
revoke all on function public.accounting_module_enabled() from public, anon;
grant execute on function public.accounting_module_enabled() to authenticated;

-- ---------------------------------------------------------------------
-- 2) Los roles del sistema: el mismo catálogo para todos los negocios
-- ---------------------------------------------------------------------
create table if not exists public.ledger_roles (
  key           text primary key check (key ~ '^[a-z0-9_]{3,40}$'),
  expected_type text not null check (expected_type in ('asset', 'liability', 'equity', 'income', 'expense')),
  is_suspense   boolean not null default false,
  family        text not null check (family ~ '^[a-z_]{3,20}$'),
  sort_order    smallint not null
);
comment on table public.ledger_roles is
  'G16a: a qué va cada parte de un asiento automático (caja, ventas, IVA, sueldos…). Cada negocio asigna cada rol a una cuenta de su plan; los de «por clasificar» (is_suspense) impiden cerrar el mes mientras tengan saldo.';
alter table public.ledger_roles enable row level security;
revoke all on public.ledger_roles from anon;
revoke insert, update, delete, truncate on public.ledger_roles from authenticated;
drop policy if exists ledger_roles_read on public.ledger_roles;
create policy ledger_roles_read on public.ledger_roles for select to authenticated using (true);

insert into public.ledger_roles (key, expected_type, is_suspense, family, sort_order) values
  ('cash_on_hand', 'asset', false, 'cash', 1),
  ('cash_in_transit', 'asset', false, 'cash', 2),
  ('bank', 'asset', false, 'cash', 3),
  ('card_receivables', 'asset', false, 'sales', 4),
  ('employee_advances', 'asset', false, 'payroll', 5),
  ('food_inventory', 'asset', false, 'purchases', 6),
  ('vat_credit', 'asset', false, 'tax', 7),
  ('unidentified_receipts', 'asset', true, 'sales', 8),
  ('cash_unclassified', 'asset', true, 'cash', 9),
  ('deferred_tax_asset', 'asset', false, 'tax', 10),
  ('suppliers_payable', 'liability', false, 'purchases', 11),
  ('purchases_clearing', 'liability', false, 'purchases', 12),
  ('expenses_payable', 'liability', false, 'expenses', 13),
  ('drivers_payable', 'liability', false, 'delivery', 14),
  ('vat_payable', 'liability', false, 'tax', 15),
  ('ir_withholding_payable', 'liability', false, 'payroll', 16),
  ('iess_payable', 'liability', false, 'payroll', 17),
  ('salaries_payable', 'liability', false, 'payroll', 18),
  ('d13_payable', 'liability', false, 'payroll', 19),
  ('d14_payable', 'liability', false, 'payroll', 20),
  ('vacation_provision', 'liability', false, 'payroll', 21),
  ('payroll_other_payable', 'liability', false, 'payroll', 22),
  ('tips_payable', 'liability', false, 'sales', 23),
  ('customer_refunds_payable', 'liability', false, 'sales', 24),
  ('opening_balance_equity', 'equity', false, 'equity', 25),
  ('retained_earnings', 'equity', false, 'equity', 26),
  ('current_year_result', 'equity', false, 'equity', 27),
  ('sales_revenue_taxed', 'income', false, 'sales', 28),
  ('sales_revenue_zero', 'income', false, 'sales', 29),
  ('sales_revenue_exempt', 'income', false, 'sales', 30),
  ('delivery_revenue', 'income', false, 'sales', 31),
  ('sales_returns', 'income', false, 'sales', 32),
  ('cash_overage', 'income', false, 'cash', 33),
  ('deferred_tax_income', 'income', false, 'tax', 34),
  ('other_income_fines', 'income', false, 'payroll', 35),
  ('cost_of_sales_food', 'expense', false, 'purchases', 36),
  ('payroll_salaries', 'expense', false, 'payroll', 37),
  ('payroll_employer_iess', 'expense', false, 'payroll', 38),
  ('payroll_iece_secap', 'expense', false, 'payroll', 39),
  ('payroll_d13', 'expense', false, 'payroll', 40),
  ('payroll_d14', 'expense', false, 'payroll', 41),
  ('payroll_reserve_fund', 'expense', false, 'payroll', 42),
  ('payroll_vacation', 'expense', false, 'payroll', 43),
  ('expense_unclassified', 'expense', true, 'expenses', 44),
  ('delivery_expense', 'expense', false, 'delivery', 45),
  ('cash_shortage', 'expense', false, 'cash', 46),
  ('rounding_differences', 'expense', false, 'sales', 47),
  ('gain_loss_ppe', 'expense', false, 'assets', 48),
  -- Las salidas y las utilidades de G13.
  ('severance_expense', 'expense', false, 'payroll', 49),
  ('profit_sharing_expense', 'expense', false, 'payroll', 50),
  ('dignified_wage_expense', 'expense', false, 'payroll', 51),
  ('profit_sharing_payable', 'liability', false, 'payroll', 52)
on conflict (key) do update set expected_type = excluded.expected_type, is_suspense = excluded.is_suspense,
  family = excluded.family, sort_order = excluded.sort_order;

-- ---------------------------------------------------------------------
-- 3) El plan de cuentas de cada negocio
-- ---------------------------------------------------------------------
create table if not exists public.ledger_accounts (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  code        text not null check (code ~ '^[0-9]{1,2}(\.[0-9]{1,4}){0,5}$'),
  name        text not null check (char_length(btrim(name)) between 1 and 120),
  parent_id   uuid references public.ledger_accounts(id) on delete restrict,
  type        text not null check (type in ('asset', 'liability', 'equity', 'income', 'expense')),
  section     text not null check (section in ('current', 'non_current', 'equity', 'operating_income', 'other_income',
                                               'cost_of_sales', 'operating_expense', 'other_expense')),
  is_postable boolean not null default true,
  active      boolean not null default true,
  is_suspense boolean not null default false,
  -- Sembrada por el sistema (provisional hasta que el contador la valida).
  seeded      boolean not null default false,
  created_by  uuid,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (tenant_id, code),
  check ((type in ('asset', 'liability') and section in ('current', 'non_current'))
         or (type = 'equity' and section = 'equity')
         or (type = 'income' and section in ('operating_income', 'other_income'))
         or (type = 'expense' and section in ('cost_of_sales', 'operating_expense', 'other_expense')))
);
create index if not exists ledger_accounts_parent_idx on public.ledger_accounts (parent_id);
comment on table public.ledger_accounts is
  'G16a: el plan de cuentas del negocio (un árbol: solo las hojas reciben movimientos). El sembrado es provisional: lo valida el contador.';

create table if not exists public.ledger_role_accounts (
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  role       text not null references public.ledger_roles(key) on delete restrict,
  account_id uuid not null references public.ledger_accounts(id) on delete restrict,
  updated_by uuid,
  updated_at timestamptz not null default now(),
  primary key (tenant_id, role)
);
create index if not exists ledger_role_accounts_account_idx on public.ledger_role_accounts (account_id);
comment on table public.ledger_role_accounts is
  'G16a: la cuenta de cada rol del sistema en este negocio (el tipo de la cuenta es el que pide el rol).';

-- ---------------------------------------------------------------------
-- 4) Ajustes y meses
-- ---------------------------------------------------------------------
create table if not exists public.accounting_settings (
  tenant_id          uuid primary key default public.current_tenant_id()
                     references public.tenants(id) on delete cascade,
  -- El primer día del mes en que empiezan los libros (vacío: no empiezan).
  start_date         date check (start_date is null or start_date = date_trunc('month', start_date)::date),
  inventory_method   text not null default 'periodic' check (inventory_method in ('periodic', 'perpetual')),
  -- Cuándo el contador validó el plan de cuentas (vacío: provisional).
  chart_validated_at timestamptz,
  last_synced_at     timestamptz,
  updated_by         uuid,
  updated_at         timestamptz not null default now()
);
comment on table public.accounting_settings is
  'G16a: desde cuándo se llevan los libros (vacío: no se aprueba nada y los automáticos quedan quietos), el método de inventario y si el plan ya está validado.';

create table if not exists public.accounting_periods (
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  period          date not null check (period = date_trunc('month', period)::date),
  status          text not null default 'open' check (status in ('open', 'closed')),
  closed_at       timestamptz,
  closed_by       uuid,
  reopened_at     timestamptz,
  reopened_by     uuid,
  reopen_reason   text check (reopen_reason is null or char_length(btrim(reopen_reason)) between 3 and 300),
  primary key (legal_entity_id, period)
);
comment on table public.accounting_periods is
  'G16a: los meses de cada RUC. Sin fila, abierto. Cierran en orden y al cerrar numeran los asientos; solo el último cerrado se reabre, con motivo.';

-- ---------------------------------------------------------------------
-- 5) Asientos y líneas
-- ---------------------------------------------------------------------
create table if not exists public.journal_entries (
  id              uuid primary key default gen_random_uuid(),
  seq             bigint generated always as identity,
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  entry_date      date not null,
  fiscal_year     smallint generated always as (extract(year from entry_date)::smallint) stored,
  -- El número correlativo del ejercicio, al cerrar el mes (vacío: provisional).
  number          int check (number is null or number > 0),
  family          text not null check (family in ('sales', 'cash', 'purchases', 'expenses', 'delivery', 'payroll',
                                                  'depreciation', 'assets', 'inventory', 'manual', 'opening', 'closing')),
  origin          text not null check (origin in ('auto', 'manual')),
  -- Un borrador automático por clave (por ejemplo, las ventas de un día y una sucursal).
  auto_key        text check (auto_key is null or char_length(auto_key) between 1 and 120),
  branch_id       uuid references public.branches(id) on delete restrict,
  memo            text not null check (char_length(btrim(memo)) between 3 and 300),
  status          text not null default 'draft' check (status in ('draft', 'posted')),
  reversal_of     uuid references public.journal_entries(id) on delete restrict,
  reversed_by     uuid references public.journal_entries(id) on delete restrict,
  created_by      uuid,
  created_at      timestamptz not null default now(),
  edited_by       uuid,
  edited_at       timestamptz,
  approved_by     uuid,
  approved_at     timestamptz,
  warnings        jsonb not null default '[]'::jsonb,
  check ((origin = 'auto') = (auto_key is not null)),
  check (origin = 'auto' or family in ('manual', 'opening', 'closing')),
  check (status = 'draft' or approved_at is not null),
  check (status = 'posted' or (number is null and reversed_by is null))
);
create unique index if not exists journal_entries_number_uidx
  on public.journal_entries (legal_entity_id, fiscal_year, number) where number is not null;
create unique index if not exists journal_entries_auto_draft_uidx
  on public.journal_entries (legal_entity_id, family, auto_key) where status = 'draft';
-- Una sola reversión por asiento (en borrador o aprobada).
create unique index if not exists journal_entries_reversal_uidx
  on public.journal_entries (reversal_of) where reversal_of is not null;
create index if not exists journal_entries_date_idx on public.journal_entries (tenant_id, legal_entity_id, entry_date);
create index if not exists journal_entries_reversed_idx on public.journal_entries (reversed_by);
comment on table public.journal_entries is
  'G16a: los asientos. Nacen en borrador; aprobados no cambian (solo el número al cerrar el mes y quién los revierte, con su bandera). Una corrección es otro asiento.';

create table if not exists public.journal_lines (
  id               uuid primary key default gen_random_uuid(),
  tenant_id        uuid not null default public.current_tenant_id()
                   references public.tenants(id) on delete cascade,
  entry_id         uuid not null references public.journal_entries(id) on delete cascade,
  line_no          smallint not null check (line_no > 0),
  account_id       uuid not null references public.ledger_accounts(id) on delete restrict,
  role             text references public.ledger_roles(key) on delete restrict,
  debit            numeric(14,2) not null default 0 check (debit >= 0),
  credit           numeric(14,2) not null default 0 check (credit >= 0),
  branch_id        uuid references public.branches(id) on delete restrict,
  cost_center      text check (cost_center is null or cost_center in ('cost_of_sales', 'selling', 'admin')),
  cash_register_id uuid references public.cash_registers(id) on delete restrict,
  memo             text check (memo is null or char_length(memo) <= 200),
  unique (entry_id, line_no),
  check ((debit > 0) <> (credit > 0))
);
create index if not exists journal_lines_account_idx on public.journal_lines (account_id);
create index if not exists journal_lines_branch_idx on public.journal_lines (branch_id);
comment on table public.journal_lines is
  'G16a: las líneas de un asiento: cada una al debe o al haber, nunca a los dos.';

create table if not exists public.journal_counters (
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  fiscal_year     smallint not null,
  last_number     int not null default 0 check (last_number >= 0),
  primary key (legal_entity_id, fiscal_year)
);

-- El puente entre lo que pasó (un pedido, un rol, una compra…) y su asiento
-- (G16b). Sin FK a los orígenes (D16): lo borrado se revierte con lo guardado.
create table if not exists public.journal_source_postings (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null default public.current_tenant_id()
                  references public.tenants(id) on delete cascade,
  legal_entity_id uuid not null references public.legal_entities(id) on delete restrict,
  source_type     text not null check (source_type in ('order', 'cash_movement', 'cash_close', 'purchase', 'expense',
                                                       'driver_cost', 'payroll_run', 'depreciation_period', 'asset_event',
                                                       'inventory_day', 'termination', 'profit_sharing')),
  source_id       text not null check (char_length(source_id) between 1 and 80),
  revision        int not null check (revision > 0),
  entry_id        uuid not null references public.journal_entries(id) on delete cascade,
  effective_date  date not null,
  lines           jsonb not null default '[]'::jsonb,
  state           jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now(),
  unique (legal_entity_id, source_type, source_id, revision)
);
create index if not exists journal_source_postings_entry_idx on public.journal_source_postings (entry_id);
create index if not exists journal_source_postings_source_idx
  on public.journal_source_postings (tenant_id, source_type, source_id);

-- A qué cuenta va un gasto, un movimiento de caja o una compra (lo decide
-- contabilidad); sin fila, a su rol «por clasificar».
create table if not exists public.journal_source_accounts (
  tenant_id   uuid not null default public.current_tenant_id()
              references public.tenants(id) on delete cascade,
  source_type text not null check (source_type in ('expense', 'cash_movement', 'purchase')),
  source_id   uuid not null,
  account_id  uuid not null references public.ledger_accounts(id) on delete restrict,
  set_by      uuid,
  set_at      timestamptz not null default now(),
  primary key (tenant_id, source_type, source_id)
);
create index if not exists journal_source_accounts_account_idx on public.journal_source_accounts (account_id);

-- ---------------------------------------------------------------------
-- 6) RLS: se lee con accounting.view para todo el negocio, el acuerdo de
--    confidencialidad (la nómina por sucursal deja ver un sueldo) y el
--    módulo encendido. Nadie escribe por REST: todo por funciones.
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['ledger_accounts', 'ledger_role_accounts', 'accounting_settings', 'accounting_periods',
                           'journal_entries', 'journal_lines', 'journal_source_postings', 'journal_source_accounts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_read', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (
      tenant_id = public.current_tenant_id()
      and (select public.has_tenant_permission('accounting.view'))
      and (select public.has_confidentiality())
      and (select public.accounting_module_enabled()))$p$, t || '_read', t);
  end loop;
  alter table public.journal_counters enable row level security;
  revoke all on public.journal_counters from anon, authenticated;
end $$;

-- ---------------------------------------------------------------------
-- 7) Lo que nunca cambia (B14): un asiento aprobado, sus líneas y su
--    puente. Las únicas excepciones son el número al cerrar o reabrir el
--    mes y quién lo revierte, cada una con su bandera de la transacción.
-- ---------------------------------------------------------------------
create or replace function public.journal_entries_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    if old.status = 'posted' then
      raise exception 'Un asiento aprobado no se borra: se corrige con otro asiento.' using errcode = 'check_violation';
    end if;
    return old;
  end if;
  if old.status = 'posted' then
    -- fiscal_year es calculada: en un trigger BEFORE todavía no tiene valor (sale de entry_date, que sí se compara).
    if (to_jsonb(new) - array['number', 'reversed_by', 'fiscal_year'])
         is distinct from (to_jsonb(old) - array['number', 'reversed_by', 'fiscal_year'])
       or (new.number is distinct from old.number
           and coalesce(current_setting('ojo.acct_numbering', true), '') <> 'on')
       or (new.reversed_by is distinct from old.reversed_by
           and (old.reversed_by is not null or coalesce(current_setting('ojo.acct_reversal', true), '') <> 'on')) then
      raise exception 'Un asiento aprobado no cambia: se corrige con otro asiento.' using errcode = 'check_violation';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.journal_entries_guard() from public, anon, authenticated;
drop trigger if exists trg_journal_entries_guard on public.journal_entries;
create trigger trg_journal_entries_guard
  before update or delete on public.journal_entries
  for each row execute function public.journal_entries_guard();

create or replace function public.journal_lines_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if (select e.status from public.journal_entries e where e.id = coalesce(new.entry_id, old.entry_id)) = 'posted'
     or (tg_op = 'UPDATE' and (select e.status from public.journal_entries e where e.id = old.entry_id) = 'posted') then
    raise exception 'Las líneas de un asiento aprobado no cambian.' using errcode = 'check_violation';
  end if;
  return coalesce(new, old);
end $$;
revoke all on function public.journal_lines_guard() from public, anon, authenticated;
drop trigger if exists trg_journal_lines_guard on public.journal_lines;
create trigger trg_journal_lines_guard
  before insert or update or delete on public.journal_lines
  for each row execute function public.journal_lines_guard();

create or replace function public.journal_source_postings_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if (select e.status from public.journal_entries e where e.id = coalesce(new.entry_id, old.entry_id)) = 'posted'
     or (tg_op = 'UPDATE' and (select e.status from public.journal_entries e where e.id = old.entry_id) = 'posted') then
    raise exception 'Lo que respalda un asiento aprobado no cambia.' using errcode = 'check_violation';
  end if;
  return coalesce(new, old);
end $$;
revoke all on function public.journal_source_postings_guard() from public, anon, authenticated;
drop trigger if exists trg_journal_source_postings_guard on public.journal_source_postings;
create trigger trg_journal_source_postings_guard
  before insert or update or delete on public.journal_source_postings
  for each row execute function public.journal_source_postings_guard();

-- El plan de cuentas: una cuenta madre no recibe movimientos; el tipo y si
-- recibe movimientos no cambian con líneas; no se apaga con saldo ni si es
-- la cuenta de un rol del sistema.
create or replace function public.ledger_accounts_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_parent public.ledger_accounts%rowtype;
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from public.journal_lines l where l.account_id = old.id)
       or exists (select 1 from public.ledger_accounts c where c.parent_id = old.id)
       or exists (select 1 from public.ledger_role_accounts r where r.account_id = old.id) then
      raise exception 'Una cuenta con movimientos, subcuentas o un rol del sistema no se borra: se desactiva.'
        using errcode = 'check_violation';
    end if;
    return old;
  end if;
  if new.parent_id is not null then
    select * into v_parent from public.ledger_accounts where id = new.parent_id;
    if v_parent.id is null or v_parent.tenant_id <> new.tenant_id or v_parent.is_postable or v_parent.type <> new.type
       or v_parent.id = new.id then
      raise exception 'La cuenta madre tiene que ser del mismo tipo y no recibir movimientos.' using errcode = 'check_violation';
    end if;
  end if;
  if new.is_postable and exists (select 1 from public.ledger_accounts c where c.parent_id = new.id) then
    raise exception 'Una cuenta con subcuentas no recibe movimientos.' using errcode = 'check_violation';
  end if;
  if tg_op = 'UPDATE' then
    if (new.type is distinct from old.type or new.is_postable is distinct from old.is_postable)
       and exists (select 1 from public.journal_lines l where l.account_id = old.id) then
      raise exception 'El tipo de una cuenta con movimientos no cambia.' using errcode = 'check_violation';
    end if;
    if (not new.active or not new.is_postable or new.type is distinct from old.type)
       and exists (select 1 from public.ledger_role_accounts r where r.account_id = old.id) then
      raise exception 'Es la cuenta de un rol del sistema: asigna antes otra cuenta a ese rol.' using errcode = 'check_violation';
    end if;
    if old.active and not new.active
       and coalesce((select sum(l.debit - l.credit) from public.journal_lines l
                       join public.journal_entries e on e.id = l.entry_id
                      where l.account_id = old.id and e.status = 'posted'), 0) <> 0 then
      raise exception 'Una cuenta con saldo no se desactiva.' using errcode = 'check_violation';
    end if;
    new.updated_at := now();
  end if;
  return new;
end $$;
revoke all on function public.ledger_accounts_guard() from public, anon, authenticated;
drop trigger if exists trg_ledger_accounts_guard on public.ledger_accounts;
create trigger trg_ledger_accounts_guard
  before insert or update or delete on public.ledger_accounts
  for each row execute function public.ledger_accounts_guard();

-- La cuenta de un rol: del mismo negocio, del tipo que pide el rol, hoja y activa.
create or replace function public.ledger_role_accounts_guard()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = new.role
                  where a.id = new.account_id and a.tenant_id = new.tenant_id and a.type = r.expected_type
                    and a.is_postable and a.active) then
    raise exception 'La cuenta de ese rol tiene que ser del tipo que pide, recibir movimientos y estar activa.'
      using errcode = 'check_violation';
  end if;
  new.updated_at := now();
  return new;
end $$;
revoke all on function public.ledger_role_accounts_guard() from public, anon, authenticated;
drop trigger if exists trg_ledger_role_accounts_guard on public.ledger_role_accounts;
create trigger trg_ledger_role_accounts_guard
  before insert or update on public.ledger_role_accounts
  for each row execute function public.ledger_role_accounts_guard();

-- ---------------------------------------------------------------------
-- 8) El plan provisional de cada negocio (lo valida el contador)
-- ---------------------------------------------------------------------
create or replace function public.acct_seed_chart(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  insert into public.accounting_settings (tenant_id) values (p_tenant) on conflict (tenant_id) do nothing;
  -- Agrega solo lo que falta: una cuenta cuyo código ya existe no se toca
  -- (el contador puede haberla cambiado) y un rol ya asignado tampoco. Así
  -- una migración posterior suma sus cuentas nuevas a los planes de siempre.
  for v_a in
    select * from (values
      ('1', 'Activo', null, 'asset', 'current', false, null),
      ('1.1', 'Activo corriente', '1', 'asset', 'current', false, null),
      ('1.1.01', 'Caja', '1.1', 'asset', 'current', true, 'cash_on_hand'),
      ('1.1.02', 'Efectivo por depositar', '1.1', 'asset', 'current', true, 'cash_in_transit'),
      ('1.1.03', 'Bancos', '1.1', 'asset', 'current', true, 'bank'),
      ('1.1.04', 'Tarjetas por cobrar', '1.1', 'asset', 'current', true, 'card_receivables'),
      ('1.1.05', 'Anticipos a empleados', '1.1', 'asset', 'current', true, 'employee_advances'),
      ('1.1.06', 'Inventario de alimentos y bebidas', '1.1', 'asset', 'current', true, 'food_inventory'),
      ('1.1.07', 'IVA en compras (crédito tributario)', '1.1', 'asset', 'current', true, 'vat_credit'),
      ('1.1.90', 'Cobros por identificar', '1.1', 'asset', 'current', true, 'unidentified_receipts'),
      ('1.1.91', 'Movimientos de caja por clasificar', '1.1', 'asset', 'current', true, 'cash_unclassified'),
      ('1.2', 'Activo no corriente', '1', 'asset', 'non_current', false, null),
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, null),
      ('1.2.02', 'Activo por impuesto diferido', '1.2', 'asset', 'non_current', true, 'deferred_tax_asset'),
      ('2', 'Pasivo', null, 'liability', 'current', false, null),
      ('2.1', 'Pasivo corriente', '2', 'liability', 'current', false, null),
      ('2.1.01', 'Proveedores por pagar', '2.1', 'liability', 'current', true, 'suppliers_payable'),
      ('2.1.02', 'Compras por conciliar', '2.1', 'liability', 'current', true, 'purchases_clearing'),
      ('2.1.03', 'Gastos por pagar', '2.1', 'liability', 'current', true, 'expenses_payable'),
      ('2.1.04', 'Motorizados por pagar', '2.1', 'liability', 'current', true, 'drivers_payable'),
      ('2.1.05', 'IVA en ventas por pagar', '2.1', 'liability', 'current', true, 'vat_payable'),
      ('2.1.06', 'Retenciones del IR en relación de dependencia por pagar', '2.1', 'liability', 'current', true,
       'ir_withholding_payable'),
      ('2.1.07', 'IESS por pagar', '2.1', 'liability', 'current', true, 'iess_payable'),
      ('2.1.08', 'Sueldos por pagar', '2.1', 'liability', 'current', true, 'salaries_payable'),
      ('2.1.09', 'Décimo tercero por pagar', '2.1', 'liability', 'current', true, 'd13_payable'),
      ('2.1.10', 'Décimo cuarto por pagar', '2.1', 'liability', 'current', true, 'd14_payable'),
      ('2.1.11', 'Provisión de vacaciones', '2.1', 'liability', 'current', true, 'vacation_provision'),
      ('2.1.12', 'Descuentos de nómina por pagar', '2.1', 'liability', 'current', true, 'payroll_other_payable'),
      ('2.1.13', 'Propinas y 10 % por distribuir', '2.1', 'liability', 'current', true, 'tips_payable'),
      ('2.1.14', 'Valores por devolver a clientes', '2.1', 'liability', 'current', true, 'customer_refunds_payable'),
      ('2.1.15', 'Participación de trabajadores por pagar', '2.1', 'liability', 'current', true,
       'profit_sharing_payable'),
      ('3', 'Patrimonio', null, 'equity', 'equity', false, null),
      ('3.1', 'Capital o patrimonio del propietario', '3', 'equity', 'equity', true, 'opening_balance_equity'),
      ('3.2', 'Resultados acumulados', '3', 'equity', 'equity', true, 'retained_earnings'),
      ('3.3', 'Resultado del ejercicio', '3', 'equity', 'equity', true, 'current_year_result'),
      ('4', 'Ingresos', null, 'income', 'operating_income', false, null),
      ('4.1', 'Ingresos de actividades ordinarias', '4', 'income', 'operating_income', false, null),
      ('4.1.01', 'Ventas con tarifa general de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_taxed'),
      ('4.1.02', 'Ventas con tarifa 0 %', '4.1', 'income', 'operating_income', true, 'sales_revenue_zero'),
      ('4.1.03', 'Ventas no objeto o exentas de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_exempt'),
      ('4.1.04', 'Ingresos por servicio de entrega', '4.1', 'income', 'operating_income', true, 'delivery_revenue'),
      ('4.1.09', '(−) Devoluciones en ventas', '4.1', 'income', 'operating_income', true, 'sales_returns'),
      ('4.2', 'Otros ingresos', '4', 'income', 'other_income', false, null),
      ('4.2.01', 'Sobrantes de caja', '4.2', 'income', 'other_income', true, 'cash_overage'),
      ('4.2.02', 'Ingreso por impuesto diferido', '4.2', 'income', 'other_income', true, 'deferred_tax_income'),
      ('4.2.03', 'Multas del reglamento interno', '4.2', 'income', 'other_income', true, 'other_income_fines'),
      ('5', 'Costos y gastos', null, 'expense', 'operating_expense', false, null),
      ('5.1', 'Costo de ventas', '5', 'expense', 'cost_of_sales', false, null),
      ('5.1.01', 'Costo de alimentos y bebidas', '5.1', 'expense', 'cost_of_sales', true, 'cost_of_sales_food'),
      ('5.2', 'Gastos de personal', '5', 'expense', 'operating_expense', false, null),
      ('5.2.01', 'Sueldos y salarios', '5.2', 'expense', 'operating_expense', true, 'payroll_salaries'),
      ('5.2.02', 'Aporte patronal al IESS', '5.2', 'expense', 'operating_expense', true, 'payroll_employer_iess'),
      ('5.2.03', 'IECE y SECAP', '5.2', 'expense', 'operating_expense', true, 'payroll_iece_secap'),
      ('5.2.04', 'Décimo tercero', '5.2', 'expense', 'operating_expense', true, 'payroll_d13'),
      ('5.2.05', 'Décimo cuarto', '5.2', 'expense', 'operating_expense', true, 'payroll_d14'),
      ('5.2.06', 'Fondos de reserva', '5.2', 'expense', 'operating_expense', true, 'payroll_reserve_fund'),
      ('5.2.07', 'Vacaciones', '5.2', 'expense', 'operating_expense', true, 'payroll_vacation'),
      ('5.2.08', 'Indemnizaciones y desahucio', '5.2', 'expense', 'operating_expense', true, 'severance_expense'),
      ('5.2.09', 'Participación de trabajadores en las utilidades', '5.2', 'expense', 'operating_expense', true,
       'profit_sharing_expense'),
      ('5.2.10', 'Compensación del salario digno', '5.2', 'expense', 'operating_expense', true,
       'dignified_wage_expense'),
      ('5.3', 'Otros gastos de operación', '5', 'expense', 'operating_expense', false, null),
      ('5.3.01', 'Gastos por clasificar', '5.3', 'expense', 'operating_expense', true, 'expense_unclassified'),
      ('5.3.02', 'Envíos a domicilio', '5.3', 'expense', 'operating_expense', true, 'delivery_expense'),
      ('5.3.03', 'Faltantes de caja', '5.3', 'expense', 'operating_expense', true, 'cash_shortage'),
      ('5.3.04', 'Diferencias de redondeo', '5.3', 'expense', 'operating_expense', true, 'rounding_differences'),
      ('5.5', 'Otros gastos', '5', 'expense', 'other_expense', false, null),
      ('5.5.01', 'Pérdida o ganancia en venta de activos', '5.5', 'expense', 'other_expense', true, 'gain_loss_ppe')
    ) as x(code, name, parent_code, type, section, postable, role)
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when v_a.parent_code is not null
                    and not exists (select 1 from public.ledger_accounts
                                     where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable,
              coalesce((select is_suspense from public.ledger_roles where key = v_a.role), false), true)
      returning id into v_id;
    end if;
    if v_a.role is not null then
      insert into public.ledger_role_accounts (tenant_id, role, account_id)
      select p_tenant, v_a.role, v_id
       where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                      where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
      on conflict (tenant_id, role) do nothing;
    end if;
  end loop;
end $$;
revoke all on function public.acct_seed_chart(uuid) from public, anon, authenticated;

do $$
declare v_t uuid;
begin
  for v_t in select id from public.tenants loop
    perform public.acct_seed_chart(v_t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 9) Ayudantes internos
-- ---------------------------------------------------------------------
-- El orden de RRHH: primero el permiso (para todo el negocio, D31), después
-- el módulo y el acuerdo de confidencialidad.
create or replace function public.acct_guard(p_perm text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
begin
  if not public.has_tenant_permission(p_perm) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para esto en Contabilidad.');
  end if;
  if not public.is_module_enabled('module_contabilidad') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de Contabilidad está apagado (Configuración → Módulos).');
  end if;
  if not public.has_confidentiality() then
    return jsonb_build_object('ok', false, 'error', 'confidentiality_required',
      'message', 'Primero acepta el acuerdo de confidencialidad (LOPDP art. 47.10).');
  end if;
  return null;
end $$;
revoke all on function public.acct_guard(text) from public, anon, authenticated;

-- El RUC de un pedido de RUC (o el principal si no se dice).
create or replace function public.acct_entity(p_entity uuid)
returns uuid
language sql stable security definer
set search_path = public
as $$
  select le.id from public.legal_entities le
   where le.tenant_id = public.current_tenant_id() and (p_entity is null or le.id = p_entity)
   order by le.is_default desc, le.created_at, le.id
   limit 1;
$$;
revoke all on function public.acct_entity(uuid) from public, anon, authenticated;

-- ¿Ese día cae en un mes cerrado de ese RUC?
create or replace function public.acct_period_closed(p_entity uuid, p_day date)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.accounting_periods p
                  where p.legal_entity_id = p_entity and p.period = date_trunc('month', p_day)::date
                    and p.status = 'closed');
$$;
revoke all on function public.acct_period_closed(uuid, date) from public, anon, authenticated;

-- Las sumas de un asiento: debe, haber y cuántas líneas.
create or replace function public.acct_entry_totals(p_entry uuid)
returns table (debit numeric, credit numeric, lines int)
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(l.debit), 0), coalesce(sum(l.credit), 0), count(*)::int
    from public.journal_lines l where l.entry_id = p_entry;
$$;
revoke all on function public.acct_entry_totals(uuid) from public, anon, authenticated;

-- El saldo de una cuenta en un RUC hasta un día (lo aprobado), en el sentido
-- de la cuenta: deudor para activos y gastos, acreedor para lo demás.
create or replace function public.acct_account_balance(p_account uuid, p_entity uuid, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(sum(case when a.type in ('asset', 'expense') then l.debit - l.credit else l.credit - l.debit end), 0)
    from public.journal_lines l
    join public.journal_entries e on e.id = l.entry_id
    join public.ledger_accounts a on a.id = l.account_id
   where l.account_id = p_account and e.status = 'posted' and e.legal_entity_id = p_entity and e.entry_date <= p_to;
$$;
revoke all on function public.acct_account_balance(uuid, uuid, date) from public, anon, authenticated;

-- Al cerrar un mes: los números correlativos del ejercicio, sin huecos, en
-- orden de fecha (la apertura primero, el cierre al final), aprobación e id.
create or replace function public.acct_number_period(p_entity uuid, p_period date)
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  v_year smallint := extract(year from p_period)::smallint;
  v_last int;
  v_first int;
  v_e record;
begin
  insert into public.journal_counters (tenant_id, legal_entity_id, fiscal_year, last_number)
  select le.tenant_id, le.id, v_year, 0 from public.legal_entities le where le.id = p_entity
  on conflict (legal_entity_id, fiscal_year) do nothing;
  select last_number into v_last from public.journal_counters
   where legal_entity_id = p_entity and fiscal_year = v_year for update;
  v_first := v_last;
  perform set_config('ojo.acct_numbering', 'on', true);
  for v_e in
    select e.id from public.journal_entries e
     where e.legal_entity_id = p_entity and e.status = 'posted' and e.number is null
       and e.entry_date >= p_period and e.entry_date < (p_period + interval '1 month')::date
     order by e.entry_date, case e.family when 'opening' then 0 when 'closing' then 2 else 1 end, e.approved_at, e.id
  loop
    v_last := v_last + 1;
    update public.journal_entries set number = v_last where id = v_e.id;
  end loop;
  perform set_config('ojo.acct_numbering', '', true);
  update public.journal_counters set last_number = v_last where legal_entity_id = p_entity and fiscal_year = v_year;
  return v_last - v_first;
end $$;
revoke all on function public.acct_number_period(uuid, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 10) Resumen, ajustes, plan de cuentas
-- ---------------------------------------------------------------------
create or replace function public.acct_overview()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_months constant int := 12;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_s     public.accounting_settings%rowtype;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  return jsonb_build_object('ok', true,
    'today', v_today,
    'is_owner', public.is_admin(),
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'can_approve', public.has_tenant_permission('accounting.approve'),
    'can_close', public.has_tenant_permission('accounting.close'),
    'settings', jsonb_build_object('start_date', v_s.start_date, 'inventory_method', coalesce(v_s.inventory_method, 'periodic'),
                                   'chart_validated_at', v_s.chart_validated_at),
    'has_posted', exists (select 1 from public.journal_entries e
                           where e.tenant_id = public.current_tenant_id() and e.status = 'posted'),
    'entities', coalesce((select jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name, 'ruc', le.ruc,
                                                              'keeps_books', le.keeps_books, 'is_default', le.is_default)
                                           order by le.is_default desc, le.legal_name)
                            from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'legal_entity_id', b.legal_entity_id)
                                           order by b.is_default desc, b.name)
                            from public.branches b where b.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'drafts', coalesce((select jsonb_agg(jsonb_build_object('family', x.family, 'origin', x.origin, 'count', x.n,
                                                            'debit', x.debit) order by x.family)
                          from (select e.family, e.origin, count(*) as n,
                                       coalesce(sum((select sum(l.debit) from public.journal_lines l where l.entry_id = e.id)), 0) as debit
                                  from public.journal_entries e
                                 where e.tenant_id = public.current_tenant_id() and e.status = 'draft'
                                 group by e.family, e.origin) x), '[]'::jsonb),
    'suspense', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id, 'code', a.code, 'name', a.name,
                                                              'legal_entity_id', le.id, 'balance', b.balance) order by a.code)
                            from public.ledger_accounts a
                            cross join public.legal_entities le
                            cross join lateral (select public.acct_account_balance(a.id, le.id, v_today) as balance) b
                           where a.tenant_id = public.current_tenant_id() and le.tenant_id = a.tenant_id and a.is_suspense
                             and b.balance <> 0), '[]'::jsonb),
    'unmapped_roles', coalesce((select jsonb_agg(r.key order by r.sort_order) from public.ledger_roles r
                                 where not exists (select 1 from public.ledger_role_accounts m
                                                    where m.tenant_id = public.current_tenant_id() and m.role = r.key)),
                               '[]'::jsonb),
    'periods', coalesce((select jsonb_agg(jsonb_build_object('legal_entity_id', p.legal_entity_id, 'period', p.period,
                                                             'status', p.status, 'closed_at', p.closed_at,
                                                             'reopened_at', p.reopened_at, 'reopen_reason', p.reopen_reason)
                                          order by p.legal_entity_id, p.period desc)
                           from public.accounting_periods p
                          where p.tenant_id = public.current_tenant_id()
                            and p.period >= (date_trunc('month', v_today) - make_interval(months => c_months))::date),
                         '[]'::jsonb));
end $$;
revoke all on function public.acct_overview() from public, anon;
grant execute on function public.acct_overview() to authenticated;

-- Desde cuándo se llevan los libros y el método de inventario: el dueño.
-- La fecha no cambia después del primer asiento aprobado.
create or replace function public.acct_save_settings(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_s       public.accounting_settings%rowtype;
  v_start   date;
  v_method  text := coalesce(nullif(p->>'inventory_method', ''), 'periodic');
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'La fecha de inicio de los libros y el método de inventario los decide el dueño.');
  end if;
  if not public.is_module_enabled('module_contabilidad') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de Contabilidad está apagado (Configuración → Módulos).');
  end if;
  if nullif(p->>'start_date', '') is not null and public.try_date(p->>'start_date') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La fecha de inicio no es válida.');
  end if;
  v_start := public.try_date(p->>'start_date');
  if v_start is not null and (v_start <> date_trunc('month', v_start)::date or v_start > v_today) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los libros empiezan el primer día de un mes que ya empezó.');
  end if;
  if v_method not in ('periodic', 'perpetual') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el método de inventario.');
  end if;
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  if v_start is distinct from v_s.start_date and exists (select 1 from public.journal_entries e
                                                         where e.tenant_id = public.current_tenant_id()
                                                           and e.status = 'posted') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay asientos aprobados: la fecha de inicio de los libros no cambia.');
  end if;
  insert into public.accounting_settings (tenant_id, start_date, inventory_method, chart_validated_at, updated_by, updated_at)
  values (public.current_tenant_id(), v_start, v_method,
          case when coalesce((p->>'chart_validated')::boolean, false) then now() end, auth.uid(), now())
  on conflict (tenant_id) do update set start_date = excluded.start_date, inventory_method = excluded.inventory_method,
    chart_validated_at = case when coalesce((p->>'chart_validated')::boolean, false)
                              then coalesce(public.accounting_settings.chart_validated_at, now())
                              else public.accounting_settings.chart_validated_at end,
    updated_by = auth.uid(), updated_at = now();
  perform public.log_audit('accounting.settings_saved', 'accounting_settings', public.current_tenant_id()::text,
    jsonb_build_object('start_date', v_start, 'inventory_method', v_method,
                       'chart_validated', coalesce((p->>'chart_validated')::boolean, false)));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.acct_save_settings(jsonb) from public, anon;
grant execute on function public.acct_save_settings(jsonb) to authenticated;

-- El plan de cuentas con la cuenta de cada rol del sistema.
create or replace function public.acct_chart()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.acct_guard('accounting.view');
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name,
                                                              'parent_id', a.parent_id, 'type', a.type, 'section', a.section,
                                                              'is_postable', a.is_postable, 'active', a.active,
                                                              'is_suspense', a.is_suspense, 'seeded', a.seeded,
                                                              'has_lines', exists (select 1 from public.journal_lines l
                                                                                    where l.account_id = a.id))
                                           order by string_to_array(a.code, '.')::int[])
                            from public.ledger_accounts a where a.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'roles', coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'expected_type', r.expected_type,
                                                           'is_suspense', r.is_suspense, 'family', r.family,
                                                           'account_id', m.account_id) order by r.sort_order)
                         from public.ledger_roles r
                         left join public.ledger_role_accounts m
                           on m.role = r.key and m.tenant_id = public.current_tenant_id()), '[]'::jsonb));
end $$;
revoke all on function public.acct_chart() from public, anon;
grant execute on function public.acct_chart() to authenticated;

-- Crear o cambiar una cuenta («crear nueva opción», R30).
create or replace function public.acct_save_account(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.acct_guard('accounting.manage');
  v_id      uuid := public.try_uuid(p->>'id');
  v_code    text := btrim(coalesce(p->>'code', ''));
  v_name    text := btrim(coalesce(p->>'name', ''));
  v_parent  uuid := public.try_uuid(p->>'parent_id');
  v_type    text := p->>'type';
  v_section text := p->>'section';
  v_post    boolean := coalesce((p->>'is_postable')::boolean, true);
  v_active  boolean := coalesce((p->>'active')::boolean, true);
  v_old     public.ledger_accounts%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if v_code !~ '^[0-9]{1,2}(\.[0-9]{1,4}){0,5}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El código va con números separados por puntos (por ejemplo 5.3.05).');
  end if;
  if char_length(v_name) not between 1 and 120 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El nombre va de 1 a 120 caracteres.');
  end if;
  if v_type is null or v_type not in ('asset', 'liability', 'equity', 'income', 'expense')
     or v_section is null or not ((v_type in ('asset', 'liability') and v_section in ('current', 'non_current'))
                                  or (v_type = 'equity' and v_section = 'equity')
                                  or (v_type = 'income' and v_section in ('operating_income', 'other_income'))
                                  or (v_type = 'expense' and v_section in ('cost_of_sales', 'operating_expense', 'other_expense'))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el tipo y la sección de la cuenta.');
  end if;
  if v_parent is not null and not exists (select 1 from public.ledger_accounts
                                           where id = v_parent and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta madre no existe.');
  end if;
  if exists (select 1 from public.ledger_accounts where tenant_id = public.current_tenant_id() and code = v_code
               and id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Ya hay una cuenta con ese código.');
  end if;
  begin
    if v_id is null then
      insert into public.ledger_accounts (code, name, parent_id, type, section, is_postable, active, created_by)
      values (v_code, v_name, v_parent, v_type, v_section, v_post, v_active, auth.uid())
      returning id into v_id;
    else
      select * into v_old from public.ledger_accounts where id = v_id and tenant_id = public.current_tenant_id();
      if v_old.id is null then
        return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
      end if;
      update public.ledger_accounts set code = v_code, name = v_name, parent_id = v_parent, type = v_type,
             section = v_section, is_postable = v_post, active = v_active
       where id = v_id;
    end if;
  exception when check_violation then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
  end;
  perform public.log_audit('accounting.account_saved', 'ledger_account', v_id::text,
    jsonb_build_object('code', v_code, 'name', v_name, 'type', v_type, 'active', v_active));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.acct_save_account(jsonb) from public, anon;
grant execute on function public.acct_save_account(jsonb) to authenticated;

-- La cuenta de un rol del sistema (del tipo que pide el rol).
create or replace function public.acct_set_role_account(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.acct_guard('accounting.manage');
  v_role    public.ledger_roles%rowtype;
  v_account public.ledger_accounts%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_role from public.ledger_roles where key = p->>'role';
  select * into v_account from public.ledger_accounts
   where id = public.try_uuid(p->>'account_id') and tenant_id = public.current_tenant_id();
  if v_role.key is null or v_account.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese rol o esa cuenta no existe.');
  end if;
  if v_account.type <> v_role.expected_type or not v_account.is_postable or not v_account.active then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La cuenta de ese rol tiene que ser del tipo que pide, recibir movimientos y estar activa.');
  end if;
  insert into public.ledger_role_accounts (role, account_id, updated_by)
  values (v_role.key, v_account.id, auth.uid())
  on conflict (tenant_id, role) do update set account_id = excluded.account_id, updated_by = auth.uid();
  perform public.log_audit('accounting.role_mapped', 'ledger_role', v_role.key,
    jsonb_build_object('account_id', v_account.id, 'code', v_account.code));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.acct_set_role_account(jsonb) from public, anon;
grant execute on function public.acct_set_role_account(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 11) Asientos manuales, aprobación y reversión
-- ---------------------------------------------------------------------
-- Un asiento manual (o el de apertura) en borrador: cuentas hoja y activas,
-- cada línea al debe o al haber, de 2 a 200 líneas. Si no cuadra se guarda
-- igual con un aviso (no se aprueba).
create or replace function public.acct_save_manual_entry(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_lines  constant int := 200;
  c_max_amount constant numeric := 10000000000;
  v_guard  jsonb := public.acct_guard('accounting.manage');
  v_id     uuid := public.try_uuid(p->>'id');
  v_date   date := public.try_date(p->>'entry_date');
  v_memo   text := btrim(coalesce(p->>'memo', ''));
  v_family text := coalesce(nullif(p->>'family', ''), 'manual');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_start  date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_old    public.journal_entries%rowtype;
  v_line   jsonb;
  v_n      int := 0;
  v_d      numeric;
  v_c      numeric;
  v_sum_d  numeric := 0;
  v_sum_c  numeric := 0;
  v_warn   jsonb := '[]'::jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_entity is null or (p->>'legal_entity_id' is not null
                          and v_entity is distinct from public.try_uuid(p->>'legal_entity_id')) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  if v_family not in ('manual', 'opening') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El asiento es manual o de apertura.');
  end if;
  if v_date is null or (v_start is not null and v_date < v_start) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe la fecha del asiento (desde el inicio de los libros).');
  end if;
  if v_family = 'opening' and v_start is not null and v_date <> v_start then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El asiento de apertura va con la fecha de inicio de los libros.');
  end if;
  if public.acct_period_closed(v_entity, v_date) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes ya está cerrado.');
  end if;
  if char_length(v_memo) not between 3 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe la glosa del asiento (de 3 a 300 caracteres, sin datos personales).');
  end if;
  if (case when jsonb_typeof(p->'lines') = 'array' then jsonb_array_length(p->'lines') not between 2 and c_max_lines
           else true end) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El asiento lleva de 2 a 200 líneas.');
  end if;
  for v_line in select * from jsonb_array_elements(p->'lines') loop
    v_n := v_n + 1;
    v_d := coalesce(public.try_numeric(v_line->>'debit'), 0);
    v_c := coalesce(public.try_numeric(v_line->>'credit'), 0);
    if v_d < 0 or v_c < 0 or v_d > c_max_amount or v_c > c_max_amount or (v_d > 0) = (v_c > 0)
       or v_d <> round(v_d, 2) or v_c <> round(v_c, 2) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('La línea %s va al debe o al haber (un solo valor mayor que cero, con dos decimales).', v_n));
    end if;
    if not exists (select 1 from public.ledger_accounts a
                    where a.id = public.try_uuid(v_line->>'account_id') and a.tenant_id = public.current_tenant_id()
                      and a.is_postable and a.active) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('La cuenta de la línea %s no existe, no recibe movimientos o está desactivada.', v_n));
    end if;
    if nullif(v_line->>'branch_id', '') is not null
       and not exists (select 1 from public.branches b where b.id = public.try_uuid(v_line->>'branch_id')
                         and b.tenant_id = public.current_tenant_id() and b.legal_entity_id = v_entity) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('La sucursal de la línea %s no es de ese RUC.', v_n));
    end if;
    if nullif(v_line->>'cost_center', '') is not null and v_line->>'cost_center' not in ('cost_of_sales', 'selling', 'admin') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El centro de costo de la línea %s no es válido.', v_n));
    end if;
    if char_length(coalesce(v_line->>'memo', '')) > 200 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El detalle de la línea %s va hasta 200 caracteres.', v_n));
    end if;
    v_sum_d := v_sum_d + v_d;
    v_sum_c := v_sum_c + v_c;
  end loop;
  if v_sum_d <> v_sum_c then
    v_warn := v_warn || to_jsonb(format('No cuadra: el debe suma %s y el haber %s. Se guarda en borrador, pero no se aprueba.',
                                        v_sum_d, v_sum_c));
  end if;
  if v_id is null then
    insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo, created_by, warnings)
    values (v_entity, v_date, v_family, 'manual', v_memo, auth.uid(), v_warn)
    returning id into v_id;
  else
    select * into v_old from public.journal_entries
     where id = v_id and tenant_id = public.current_tenant_id() for update;
    if v_old.id is null then
      return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese asiento no existe.');
    end if;
    if v_old.status <> 'draft' or v_old.origin <> 'manual' or v_old.reversal_of is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se cambia un asiento manual en borrador (una reversión no se edita).');
    end if;
    if public.acct_period_closed(v_old.legal_entity_id, v_old.entry_date) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes ya está cerrado.');
    end if;
    update public.journal_entries set legal_entity_id = v_entity, entry_date = v_date, family = v_family, memo = v_memo,
           edited_by = auth.uid(), edited_at = now(), warnings = v_warn
     where id = v_id;
    delete from public.journal_lines where entry_id = v_id;
  end if;
  insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit, branch_id, cost_center, memo)
  select public.current_tenant_id(), v_id, x.n::smallint, (x.l->>'account_id')::uuid,
         coalesce(public.try_numeric(x.l->>'debit'), 0), coalesce(public.try_numeric(x.l->>'credit'), 0),
         public.try_uuid(nullif(x.l->>'branch_id', '')), nullif(x.l->>'cost_center', ''),
         nullif(btrim(coalesce(x.l->>'memo', '')), '')
    from jsonb_array_elements(p->'lines') with ordinality as x(l, n);
  perform public.log_audit('accounting.entry_saved', 'journal_entry', v_id::text,
    jsonb_build_object('family', v_family, 'entry_date', v_date, 'debit', v_sum_d, 'credit', v_sum_c, 'lines', v_n));
  return jsonb_build_object('ok', true, 'id', v_id, 'warnings', v_warn);
end $$;
revoke all on function public.acct_save_manual_entry(jsonb) from public, anon;
grant execute on function public.acct_save_manual_entry(jsonb) to authenticated;

-- Borrar un borrador manual (los automáticos los rehace su origen).
create or replace function public.acct_delete_draft(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.acct_guard('accounting.manage');
  v_e     public.journal_entries%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_e from public.journal_entries where id = p_id and tenant_id = public.current_tenant_id() for update;
  if v_e.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese asiento no existe.');
  end if;
  if v_e.status <> 'draft' or v_e.origin <> 'manual' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se borra un asiento manual en borrador; un automático se corrige en su origen.');
  end if;
  delete from public.journal_entries where id = p_id;
  perform public.log_audit('accounting.entry_deleted', 'journal_entry', p_id::text,
    jsonb_build_object('family', v_e.family, 'entry_date', v_e.entry_date));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.acct_delete_draft(uuid) from public, anon;
grant execute on function public.acct_delete_draft(uuid) to authenticated;

-- Aprobar asientos (uno o varios): cuadrados, en un mes abierto, desde el
-- inicio de los libros, con cuentas hoja y activas. Un manual (o una
-- reversión) lo aprueba otra persona que quien lo armó, salvo el dueño.
create or replace function public.acct_approve_entries(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_ids constant int := 200;
  v_guard    jsonb := public.acct_guard('accounting.approve');
  v_start    date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_id       uuid;
  v_e        public.journal_entries%rowtype;
  v_t        record;
  v_ok       int := 0;
  v_rejected jsonb := '[]'::jsonb;
  v_reason   text;
begin
  if v_guard is not null then return v_guard; end if;
  if v_start is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  if (case when jsonb_typeof(p->'ids') = 'array' then jsonb_array_length(p->'ids') not between 1 and c_max_ids
           else true end) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige de 1 a 200 asientos.');
  end if;
  for v_id in select distinct public.try_uuid(x) from jsonb_array_elements_text(p->'ids') x loop
    v_reason := null;
    select * into v_e from public.journal_entries
     where id = v_id and tenant_id = public.current_tenant_id() for update;
    select * into v_t from public.acct_entry_totals(v_id);
    if v_e.id is null then
      v_reason := 'Ese asiento no existe.';
    elsif v_e.status <> 'draft' then
      v_reason := 'Ya está aprobado.';
    elsif v_t.lines < 2 or v_t.debit <> v_t.credit or v_t.debit <= 0 then
      v_reason := format('No cuadra: el debe suma %s y el haber %s.', v_t.debit, v_t.credit);
    elsif v_e.entry_date < v_start then
      v_reason := 'Es de antes del inicio de los libros.';
    elsif public.acct_period_closed(v_e.legal_entity_id, v_e.entry_date) then
      v_reason := 'Ese mes ya está cerrado.';
    elsif exists (select 1 from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id
                   where l.entry_id = v_id and (not a.is_postable or not a.active)) then
      v_reason := 'Usa una cuenta desactivada o que no recibe movimientos.';
    elsif v_e.origin = 'manual' and not public.is_admin()
          and auth.uid() in (coalesce(v_e.created_by, '00000000-0000-0000-0000-000000000000'::uuid),
                             coalesce(v_e.edited_by, '00000000-0000-0000-0000-000000000000'::uuid)) then
      v_reason := 'Un asiento manual lo aprueba otra persona que quien lo armó.';
    end if;
    if v_reason is not null then
      v_rejected := v_rejected || jsonb_build_object('id', v_id, 'message', v_reason);
      continue;
    end if;
    update public.journal_entries set status = 'posted', approved_by = auth.uid(), approved_at = now() where id = v_id;
    if v_e.reversal_of is not null then
      perform set_config('ojo.acct_reversal', 'on', true);
      update public.journal_entries set reversed_by = v_id where id = v_e.reversal_of;
      perform set_config('ojo.acct_reversal', '', true);
    end if;
    v_ok := v_ok + 1;
  end loop;
  if v_ok > 0 then
    perform public.log_audit('accounting.entries_approved', 'journal_entry', null,
      jsonb_build_object('approved', v_ok, 'rejected', jsonb_array_length(v_rejected)));
  end if;
  return jsonb_build_object('ok', true, 'approved', v_ok, 'rejected', v_rejected);
end $$;
revoke all on function public.acct_approve_entries(jsonb) from public, anon;
grant execute on function public.acct_approve_entries(jsonb) to authenticated;

-- Revertir un asiento manual aprobado: un borrador con las mismas líneas al
-- revés, que aprueba otra persona. Un automático no se revierte: se corrige
-- su origen y nace su asiento de diferencia (G16b).
create or replace function public.acct_reverse_entry(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.approve');
  v_e      public.journal_entries%rowtype;
  v_date   date := public.try_date(p->>'entry_date');
  v_reason text := btrim(coalesce(p->>'reason', ''));
  v_id     uuid;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_e from public.journal_entries
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id() for update;
  if v_e.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese asiento no existe.');
  end if;
  if v_e.status <> 'posted' or v_e.origin <> 'manual' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Se revierte un asiento manual aprobado; uno automático se corrige en su origen.');
  end if;
  if v_e.reversal_of is not null or v_e.reversed_by is not null
     or exists (select 1 from public.journal_entries r where r.reversal_of = v_e.id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese asiento ya tiene su reversión (o es una).');
  end if;
  if char_length(v_reason) not between 5 and 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se revierte (de 5 a 300 caracteres).');
  end if;
  if v_date is null or v_date < v_e.entry_date or public.acct_period_closed(v_e.legal_entity_id, v_date) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha de la reversión va desde la del asiento, en un mes abierto.');
  end if;
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo, reversal_of, created_by)
  values (v_e.legal_entity_id, v_date, 'manual', 'manual',
          left(format('Reversión del asiento del %s: %s', to_char(v_e.entry_date, 'DD/MM/YYYY'), v_reason), 300),
          v_e.id, auth.uid())
  returning id into v_id;
  insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, role, debit, credit, branch_id,
                                    cost_center, cash_register_id, memo)
  select l.tenant_id, v_id, l.line_no, l.account_id, l.role, l.credit, l.debit, l.branch_id, l.cost_center,
         l.cash_register_id, l.memo
    from public.journal_lines l where l.entry_id = v_e.id;
  perform public.log_audit('accounting.entry_reversed', 'journal_entry', v_e.id::text,
    jsonb_build_object('reversal', v_id, 'reason', v_reason));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.acct_reverse_entry(jsonb) from public, anon;
grant execute on function public.acct_reverse_entry(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 12) Cerrar y reabrir un mes
-- ---------------------------------------------------------------------
-- Lo que se hace antes de cerrar un mes de un RUC: null si se puede seguir,
-- o el motivo para no cerrar. G16a no tiene asientos automáticos; G16b la
-- redefine (pasa a borradores lo que falte del mes).
create or replace function public.acct_before_close(p_entity uuid, p_period date, p_end date)
returns text
language sql stable security definer
set search_path = public
as $$
  select null::text;
$$;
revoke all on function public.acct_before_close(uuid, date, date) from public, anon, authenticated;

create or replace function public.acct_set_period_status(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard   jsonb := public.acct_guard('accounting.close');
  v_entity  uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_period  date := public.try_date(p->>'period');
  v_action  text := p->>'action';
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_start   date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_end     date;
  v_drafts  int;
  v_susp    text;
  v_n       int;
  v_cur     public.accounting_periods%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if v_entity is null or (p->>'legal_entity_id' is not null
                          and v_entity is distinct from public.try_uuid(p->>'legal_entity_id')) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  if v_start is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros.');
  end if;
  if v_period is null or v_period <> date_trunc('month', v_period)::date or v_period < v_start then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige un mes desde el inicio de los libros (su primer día).');
  end if;
  v_end := (v_period + interval '1 month')::date - 1;
  select * into v_cur from public.accounting_periods where legal_entity_id = v_entity and period = v_period for update;
  if v_action = 'close' then
    if v_cur.status = 'closed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes ya está cerrado.');
    end if;
    if v_end >= (now() at time zone 'America/Guayaquil')::date then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un mes se cierra cuando ya terminó.');
    end if;
    if v_period > v_start and not public.acct_period_closed(v_entity, (v_period - interval '1 month')::date) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Los meses se cierran en orden: primero el anterior.');
    end if;
    v_susp := public.acct_before_close(v_entity, v_period, v_end);
    if v_susp is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_susp);
    end if;
    select count(*) into v_drafts from public.journal_entries
     where legal_entity_id = v_entity and status = 'draft' and entry_date between v_period and v_end;
    if v_drafts > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Quedan %s asientos en borrador de ese mes: apruébalos o bórralos.', v_drafts));
    end if;
    select string_agg(a.code || ' ' || a.name, ', ' order by a.code) into v_susp
      from public.ledger_accounts a
     where a.tenant_id = public.current_tenant_id() and a.is_suspense
       and public.acct_account_balance(a.id, v_entity, v_end) <> 0;
    if v_susp is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Hay saldo por clasificar en: %s. Clasifícalo antes de cerrar.', v_susp));
    end if;
    v_n := public.acct_number_period(v_entity, v_period);
    insert into public.accounting_periods (tenant_id, legal_entity_id, period, status, closed_at, closed_by)
    values (public.current_tenant_id(), v_entity, v_period, 'closed', now(), auth.uid())
    on conflict (legal_entity_id, period) do update set status = 'closed', closed_at = now(), closed_by = auth.uid();
    perform public.log_audit('accounting.period_closed', 'accounting_period', v_entity::text || ':' || v_period,
      jsonb_build_object('numbered', v_n));
    return jsonb_build_object('ok', true, 'numbered', v_n);
  elsif v_action = 'reopen' then
    if coalesce(v_cur.status, 'open') <> 'closed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes no está cerrado.');
    end if;
    if exists (select 1 from public.accounting_periods p2
                where p2.legal_entity_id = v_entity and p2.period > v_period and p2.status = 'closed') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se reabre el último mes cerrado.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se reabre (de 3 a 300 caracteres).');
    end if;
    perform 1 from public.journal_counters
     where legal_entity_id = v_entity and fiscal_year = extract(year from v_period)::smallint for update;
    perform set_config('ojo.acct_numbering', 'on', true);
    update public.journal_entries set number = null
     where legal_entity_id = v_entity and status = 'posted' and number is not null
       and entry_date between v_period and v_end;
    perform set_config('ojo.acct_numbering', '', true);
    update public.journal_counters
       set last_number = coalesce((select max(e.number) from public.journal_entries e
                                    where e.legal_entity_id = v_entity
                                      and e.fiscal_year = extract(year from v_period)::smallint), 0)
     where legal_entity_id = v_entity and fiscal_year = extract(year from v_period)::smallint;
    update public.accounting_periods set status = 'open', reopened_at = now(), reopened_by = auth.uid(),
           reopen_reason = v_reason
     where legal_entity_id = v_entity and period = v_period;
    perform public.log_audit('accounting.period_reopened', 'accounting_period', v_entity::text || ':' || v_period,
      jsonb_build_object('reason', v_reason));
    return jsonb_build_object('ok', true);
  end if;
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige cerrar o reabrir.');
end $$;
revoke all on function public.acct_set_period_status(jsonb) from public, anon;
grant execute on function public.acct_set_period_status(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 13) Lecturas: los asientos, uno con sus líneas, el libro diario, el
--     mayor y el balance de comprobación
-- ---------------------------------------------------------------------
create or replace function public.acct_entries_list(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_page   constant int := 50;
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_from   date := public.try_date(p->>'from');
  v_to     date := public.try_date(p->>'to');
  v_status text := nullif(p->>'status', '');
  v_family text := nullif(p->>'family', '');
  v_entity uuid := public.try_uuid(p->>'legal_entity_id');
  v_bdate  date := public.try_date(p #>> '{before,date}');
  v_bseq   bigint := public.try_numeric(p #>> '{before,seq}')::bigint;
  v_rows   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select coalesce(jsonb_agg(x.j order by x.entry_date desc, x.seq desc), '[]'::jsonb) into v_rows
    from (select e.entry_date, e.seq,
                 jsonb_build_object('id', e.id, 'seq', e.seq, 'number', e.number, 'entry_date', e.entry_date,
                   'family', e.family, 'origin', e.origin, 'memo', e.memo, 'status', e.status,
                   'legal_entity_id', e.legal_entity_id, 'branch_id', e.branch_id,
                   'reversal_of', e.reversal_of, 'reversed_by', e.reversed_by,
                   'warnings', jsonb_array_length(e.warnings),
                   'debit', (select coalesce(sum(l.debit), 0) from public.journal_lines l where l.entry_id = e.id),
                   'credit', (select coalesce(sum(l.credit), 0) from public.journal_lines l where l.entry_id = e.id)) as j
            from public.journal_entries e
           where e.tenant_id = public.current_tenant_id()
             and (v_from is null or e.entry_date >= v_from) and (v_to is null or e.entry_date <= v_to)
             and (v_status is null or e.status = v_status) and (v_family is null or e.family = v_family)
             and (v_entity is null or e.legal_entity_id = v_entity)
             and (v_bdate is null or (e.entry_date, e.seq) < (v_bdate, v_bseq))
           order by e.entry_date desc, e.seq desc
           limit c_page) x;
  return jsonb_build_object('ok', true, 'entries', v_rows, 'page_size', c_page,
    'can_approve', public.has_tenant_permission('accounting.approve'),
    'can_manage', public.has_tenant_permission('accounting.manage'));
end $$;
revoke all on function public.acct_entries_list(jsonb) from public, anon;
grant execute on function public.acct_entries_list(jsonb) to authenticated;

create or replace function public.acct_entry_detail(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.acct_guard('accounting.view');
  v_e     public.journal_entries%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_e from public.journal_entries
   where id = public.try_uuid(p->>'id') and tenant_id = public.current_tenant_id();
  if v_e.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese asiento no existe.');
  end if;
  return jsonb_build_object('ok', true,
    'entry', to_jsonb(v_e) - array['tenant_id', 'created_by', 'edited_by', 'approved_by'] || jsonb_build_object(
      'legal_name', (select legal_name from public.legal_entities where id = v_e.legal_entity_id),
      'mine', auth.uid() in (coalesce(v_e.created_by, '00000000-0000-0000-0000-000000000000'::uuid),
                             coalesce(v_e.edited_by, '00000000-0000-0000-0000-000000000000'::uuid)),
      'period_closed', public.acct_period_closed(v_e.legal_entity_id, v_e.entry_date)),
    'lines', coalesce((select jsonb_agg(jsonb_build_object('line_no', l.line_no, 'account_id', l.account_id,
                                                           'code', a.code, 'name', a.name, 'role', l.role,
                                                           'debit', l.debit, 'credit', l.credit, 'branch_id', l.branch_id,
                                                           'branch', b.name, 'cost_center', l.cost_center, 'memo', l.memo)
                                        order by l.line_no)
                         from public.journal_lines l
                         join public.ledger_accounts a on a.id = l.account_id
                         left join public.branches b on b.id = l.branch_id
                        where l.entry_id = v_e.id), '[]'::jsonb),
    'can_approve', public.has_tenant_permission('accounting.approve')
                   and (v_e.origin = 'auto' or public.is_admin()
                        or auth.uid() not in (coalesce(v_e.created_by, '00000000-0000-0000-0000-000000000000'::uuid),
                                              coalesce(v_e.edited_by, '00000000-0000-0000-0000-000000000000'::uuid))),
    'can_manage', public.has_tenant_permission('accounting.manage'));
end $$;
revoke all on function public.acct_entry_detail(jsonb) from public, anon;
grant execute on function public.acct_entry_detail(jsonb) to authenticated;

-- El libro diario: lo aprobado de un RUC en un rango, en orden; numerado en
-- los meses cerrados y «provisional» en los abiertos. Hasta 500 asientos.
create or replace function public.acct_journal(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max   constant int := 500;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_from  date := public.try_date(p->>'from');
  v_to    date := public.try_date(p->>'to');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_count int;
begin
  if v_guard is not null then return v_guard; end if;
  if v_from is null or v_to is null or v_to < v_from then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el rango de fechas.');
  end if;
  select count(*) into v_count from public.journal_entries e
   where e.legal_entity_id = v_entity and e.status = 'posted' and e.entry_date between v_from and v_to;
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'from', v_from, 'to', v_to,
    'truncated', v_count > c_max, 'count', v_count,
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'number', x.number, 'entry_date', x.entry_date,
                                                             'family', x.family, 'memo', x.memo,
                                                             'provisional', x.number is null,
                                                             'lines', (select jsonb_agg(jsonb_build_object(
                                                                         'code', a.code, 'name', a.name, 'debit', l.debit,
                                                                         'credit', l.credit, 'branch', b.name, 'memo', l.memo)
                                                                         order by l.line_no)
                                                                         from public.journal_lines l
                                                                         join public.ledger_accounts a on a.id = l.account_id
                                                                         left join public.branches b on b.id = l.branch_id
                                                                        where l.entry_id = x.id))
                                           order by x.entry_date, coalesce(x.number, 2147483647), x.prio, x.approved_at, x.id)
                          from (select e.*, case e.family when 'opening' then 0 when 'closing' then 2 else 1 end as prio
                                  from public.journal_entries e
                                 where e.legal_entity_id = v_entity and e.status = 'posted'
                                   and e.entry_date between v_from and v_to
                                 order by e.entry_date, coalesce(e.number, 2147483647),
                                          case e.family when 'opening' then 0 when 'closing' then 2 else 1 end,
                                          e.approved_at, e.id
                                 limit c_max) x), '[]'::jsonb));
end $$;
revoke all on function public.acct_journal(jsonb) from public, anon;
grant execute on function public.acct_journal(jsonb) to authenticated;

-- El mayor de una cuenta: el saldo inicial, cada movimiento con el saldo
-- que va quedando (en el sentido de la cuenta) y el final. Hasta 2000 líneas.
create or replace function public.acct_ledger(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max    constant int := 2000;
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_a      public.ledger_accounts%rowtype;
  v_from   date := public.try_date(p->>'from');
  v_to     date := public.try_date(p->>'to');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_branch uuid := public.try_uuid(nullif(p->>'branch_id', ''));
  v_sign   int;
  v_open   numeric;
  v_rows   jsonb;
  v_count  int;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_a from public.ledger_accounts
   where id = public.try_uuid(p->>'account_id') and tenant_id = public.current_tenant_id();
  if v_a.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa cuenta no existe.');
  end if;
  if v_from is null or v_to is null or v_to < v_from then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el rango de fechas.');
  end if;
  v_sign := case when v_a.type in ('asset', 'expense') then 1 else -1 end;
  select coalesce(sum(v_sign * (l.debit - l.credit)), 0) into v_open
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.account_id = v_a.id and e.status = 'posted' and e.legal_entity_id = v_entity and e.entry_date < v_from
     and (v_branch is null or l.branch_id = v_branch);
  select count(*) into v_count
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where l.account_id = v_a.id and e.status = 'posted' and e.legal_entity_id = v_entity
     and e.entry_date between v_from and v_to and (v_branch is null or l.branch_id = v_branch);
  select coalesce(jsonb_agg(jsonb_build_object('entry_id', x.entry_id, 'number', x.number, 'entry_date', x.entry_date,
                                               'memo', x.memo, 'line_memo', x.line_memo, 'branch', x.branch,
                                               'debit', x.debit, 'credit', x.credit,
                                               'balance', v_open + x.running) order by x.rn), '[]'::jsonb)
    into v_rows
    from (select e.id as entry_id, e.number, e.entry_date, e.memo, l.memo as line_memo, b.name as branch,
                 l.debit, l.credit,
                 sum(v_sign * (l.debit - l.credit)) over (order by e.entry_date, coalesce(e.number, 2147483647), e.seq,
                                                                   l.line_no) as running,
                 row_number() over (order by e.entry_date, coalesce(e.number, 2147483647), e.seq, l.line_no) as rn
            from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
            left join public.branches b on b.id = l.branch_id
           where l.account_id = v_a.id and e.status = 'posted' and e.legal_entity_id = v_entity
             and e.entry_date between v_from and v_to and (v_branch is null or l.branch_id = v_branch)
           order by e.entry_date, coalesce(e.number, 2147483647), e.seq, l.line_no
           limit c_max) x;
  return jsonb_build_object('ok', true,
    'account', jsonb_build_object('id', v_a.id, 'code', v_a.code, 'name', v_a.name, 'type', v_a.type),
    'legal_entity_id', v_entity, 'from', v_from, 'to', v_to, 'opening', v_open, 'movements', v_rows,
    'truncated', v_count > c_max, 'count', v_count,
    'closing', v_open + coalesce((select sum(v_sign * (l.debit - l.credit))
                                    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
                                   where l.account_id = v_a.id and e.status = 'posted' and e.legal_entity_id = v_entity
                                     and e.entry_date between v_from and v_to
                                     and (v_branch is null or l.branch_id = v_branch)), 0));
end $$;
revoke all on function public.acct_ledger(jsonb) from public, anon;
grant execute on function public.acct_ledger(jsonb) to authenticated;

-- El balance de comprobación (sumas y saldos) de un RUC: por cuenta, el
-- saldo inicial, el debe y el haber del rango y el saldo final (deudor o
-- acreedor). Las sumas del debe y del haber son iguales.
create or replace function public.acct_trial_balance(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.view');
  v_from   date := public.try_date(p->>'from');
  v_to     date := public.try_date(p->>'to');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_branch uuid := public.try_uuid(nullif(p->>'branch_id', ''));
  v_rows   jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_from is null or v_to is null or v_to < v_from then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el rango de fechas.');
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('account_id', x.id, 'code', x.code, 'name', x.name, 'type', x.type,
                                               'opening_debit', greatest(x.opening, 0), 'opening_credit', greatest(-x.opening, 0),
                                               'debit', x.debit, 'credit', x.credit,
                                               'closing_debit', greatest(x.opening + x.debit - x.credit, 0),
                                               'closing_credit', greatest(-(x.opening + x.debit - x.credit), 0))
                            order by string_to_array(x.code, '.')::int[]), '[]'::jsonb)
    into v_rows
    from (select a.id, a.code, a.name, a.type,
                 coalesce(sum(l.debit - l.credit) filter (where e.entry_date < v_from), 0) as opening,
                 coalesce(sum(l.debit) filter (where e.entry_date between v_from and v_to), 0) as debit,
                 coalesce(sum(l.credit) filter (where e.entry_date between v_from and v_to), 0) as credit
            from public.ledger_accounts a
            join public.journal_lines l on l.account_id = a.id
            join public.journal_entries e on e.id = l.entry_id
           where a.tenant_id = public.current_tenant_id() and e.status = 'posted' and e.legal_entity_id = v_entity
             and e.entry_date <= v_to and (v_branch is null or l.branch_id = v_branch)
           group by a.id, a.code, a.name, a.type) x;
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'from', v_from, 'to', v_to, 'accounts', v_rows,
    'totals', jsonb_build_object(
      'debit', coalesce((select sum((r->>'debit')::numeric) from jsonb_array_elements(v_rows) r), 0),
      'credit', coalesce((select sum((r->>'credit')::numeric) from jsonb_array_elements(v_rows) r), 0),
      'closing_debit', coalesce((select sum((r->>'closing_debit')::numeric) from jsonb_array_elements(v_rows) r), 0),
      'closing_credit', coalesce((select sum((r->>'closing_credit')::numeric) from jsonb_array_elements(v_rows) r), 0)));
end $$;
revoke all on function public.acct_trial_balance(jsonb) from public, anon;
grant execute on function public.acct_trial_balance(jsonb) to authenticated;
