-- =====================================================================
-- H25 · SRI-1: emisor, numeración y clave de acceso (docs/21 H25, docs/22)
--
-- Todo lo que necesita la factura electrónica antes de firmarla (H26):
--   · el emisor es la entidad legal de G02 (el RUC) con sus datos del SRI;
--   · el establecimiento cuelga de la sucursal y el punto de emisión de la
--     caja (G02): una sucursal = un establecimiento, una caja = un punto;
--   · la tarifa de IVA sale de tax_rate_periods según la fecha de emisión y
--     la categoría de cada plato (nunca «15 %» escrito en el plato);
--   · prepare_invoice numera sin huecos (select … for update, nunca una
--     SEQUENCE), arma la clave de acceso de 49 dígitos y congela al
--     comprador, las líneas y los totales;
--   · la firma (.p12) vive en Vault; solo service_role la lee.
-- Ambiente 1 (pruebas) únicamente: producción se habilita en H27 con la
-- lista de control. Todo detrás de module_facturacion (apagado).
-- Idempotente y no destructiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Tarifas de IVA por fecha (docs/22 §4.2)
-- ---------------------------------------------------------------------
create table if not exists public.tax_rate_periods (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null default public.current_tenant_id()
               references public.tenants(id) on delete cascade,
  starts_on    date not null,
  ends_on      date,
  rate         numeric(5,2) not null check (rate >= 0 and rate <= 100),
  -- Código de porcentaje de la Tabla 17 de la ficha técnica (4 = 15 %, 8 = 8 %).
  sri_code     text not null check (sri_code ~ '^[0-9]{1,4}$'),
  -- El 8 % de los feriados solo aplica a negocios en el catastro turístico.
  tourism_only boolean not null default false,
  decree       text check (decree is null or char_length(decree) <= 200),
  created_at   timestamptz not null default now(),
  constraint tax_rate_periods_dates check (ends_on is null or ends_on >= starts_on)
);
insert into public.tax_rate_periods (starts_on, rate, sri_code, decree)
select date '2024-04-01', 15, '4', 'IVA general del 15 % (Decreto Ejecutivo 198, 2024)'
 where not exists (select 1 from public.tax_rate_periods where tenant_id = public.current_tenant_id());

-- ---------------------------------------------------------------------
-- 2) El emisor: datos del SRI de cada entidad legal (docs/22 §4.1)
-- ---------------------------------------------------------------------
create table if not exists public.sri_issuer_settings (
  legal_entity_id     uuid primary key references public.legal_entities(id) on delete cascade,
  tenant_id           uuid not null default public.current_tenant_id()
                      references public.tenants(id) on delete cascade,
  trade_name          text check (trade_name is null or char_length(trade_name) <= 300),
  head_office_address text not null default '' check (char_length(head_office_address) <= 300),
  special_taxpayer    text check (special_taxpayer is null or special_taxpayer ~ '^[0-9]{1,13}$'),
  withholding_agent   text check (withholding_agent is null or withholding_agent ~ '^[1-9][0-9]{0,7}$'),
  environment         smallint not null default 1 check (environment in (1, 2)),
  tourism_registry    boolean not null default false,
  luaf_until          date,
  service_charge_pct  numeric(4,2) not null default 0 check (service_charge_pct between 0 and 10),
  final_consumer_cap  numeric(10,2) not null default 50 check (final_consumer_cap > 0 and final_consumer_cap <= 10000),
  card_payment_code   char(2) not null default '19' check (card_payment_code in ('16', '19')),
  provider_ruc        text check (provider_ruc is null or provider_ruc ~ '^[0-9]{13}$'),
  sender_email        text check (sender_email is null or char_length(sender_email) <= 254),
  copy_email          text check (copy_email is null or char_length(copy_email) <= 254),
  cert_warning_days   int not null default 30 check (cert_warning_days between 1 and 120),
  updated_at          timestamptz not null default now(),
  updated_by          uuid
);

-- ---------------------------------------------------------------------
-- 3) Establecimientos y puntos de emisión (G02: sucursal y caja)
-- ---------------------------------------------------------------------
create table if not exists public.sri_establishments (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  branch_id  uuid not null unique references public.branches(id) on delete restrict,
  code       char(3) not null check (code ~ '^[0-9]{3}$' and code <> '000'),
  address    text not null check (char_length(btrim(address)) between 1 and 300),
  unique (tenant_id, code)
);

-- Una fila por caja, ambiente y tipo de comprobante: cada una con su
-- secuencial (el SRI numera por punto de emisión y por tipo).
create table if not exists public.sri_emission_points (
  id               uuid primary key default gen_random_uuid(),
  tenant_id        uuid not null default public.current_tenant_id()
                   references public.tenants(id) on delete cascade,
  establishment_id uuid not null references public.sri_establishments(id) on delete restrict,
  cash_register_id uuid not null references public.cash_registers(id) on delete restrict,
  code             char(3) not null check (code ~ '^[0-9]{3}$' and code <> '000'),
  environment      smallint not null check (environment in (1, 2)),
  doc_type         char(2) not null check (doc_type in ('01', '04')),
  next_sequential  bigint not null default 1 check (next_sequential between 1 and 999999999),
  unique (establishment_id, code, environment, doc_type),
  unique (cash_register_id, environment, doc_type)
);

-- ---------------------------------------------------------------------
-- 4) En la carta: código SRI y categoría de IVA de cada plato
-- ---------------------------------------------------------------------
alter table public.menu_items add column if not exists sri_code text
  check (sri_code is null or sri_code ~ '^[A-Za-z0-9._-]{1,25}$');
alter table public.menu_items add column if not exists tax_category text not null default 'general'
  check (tax_category in ('general', 'zero', 'not_subject', 'exempt'));
comment on column public.menu_items.tax_category is
  'Categoría de IVA (H25): el porcentaje sale de tax_rate_periods según la fecha de emisión, nunca del plato.';

-- ---------------------------------------------------------------------
-- 5) Facturas, líneas e intentos (docs/22 §3.7)
-- ---------------------------------------------------------------------
create table if not exists public.electronic_invoices (
  id                   uuid primary key default gen_random_uuid(),
  tenant_id            uuid not null default public.current_tenant_id()
                       references public.tenants(id) on delete cascade,
  -- Sin cascade: borrar el pedido no borra la factura (7 años).
  order_id             uuid unique references public.orders(id) on delete set null,
  customer_id          uuid references auth.users(id) on delete set null,
  legal_entity_id      uuid not null references public.legal_entities(id) on delete restrict,
  emission_point_id    uuid not null references public.sri_emission_points(id) on delete restrict,
  environment          smallint not null check (environment in (1, 2)),
  doc_type             char(2) not null default '01' check (doc_type in ('01', '04')),
  establishment_code   char(3) not null,
  emission_point_code  char(3) not null,
  sequential           bigint not null check (sequential between 1 and 999999999),
  access_key           char(49) not null unique check (access_key ~ '^[0-9]{49}$'),
  issue_date           date not null,
  status               text not null default 'pendiente'
                       check (status in ('pendiente', 'firmada', 'recibida', 'devuelta',
                                         'autorizada', 'no_autorizada', 'anulada')),
  -- Copias congeladas: anonymize_old_orders borra los billing_* del pedido.
  issuer               jsonb not null,
  buyer_id_type        char(2) not null check (buyer_id_type in ('04', '05', '06', '07')),
  buyer_id             text not null,
  buyer_name           text not null,
  buyer_address        text,
  buyer_email          text,
  subtotal             numeric(12,2) not null,
  total_discount       numeric(12,2) not null default 0,
  tax_total            numeric(12,2) not null,
  tip                  numeric(12,2) not null default 0,
  total                numeric(12,2) not null,
  payment_code         char(2) not null,
  totals_by_rate       jsonb not null,
  sri_messages         jsonb not null default '[]'::jsonb,
  authorization_number text,
  authorized_at        timestamptz,
  xml_path             text,
  ride_path            text,
  attempts             int not null default 0,
  next_attempt_at      timestamptz,
  -- 7 años solo en producción; las de pruebas no tienen valor tributario.
  keep_until           date,
  created_by           uuid,
  created_at           timestamptz not null default now(),
  unique (emission_point_id, sequential)
);
create index if not exists electronic_invoices_customer_idx on public.electronic_invoices (customer_id)
  where customer_id is not null;

create table if not exists public.electronic_invoice_lines (
  invoice_id   uuid not null references public.electronic_invoices(id) on delete cascade,
  line_no      int not null,
  main_code    text not null,
  description  text not null,
  quantity     numeric(14,6) not null,
  unit_price   numeric(14,6) not null,
  discount     numeric(12,2) not null default 0,
  subtotal     numeric(12,2) not null,
  tax_code     char(1) not null default '2',
  rate_code    text not null,
  rate         numeric(5,2) not null,
  tax_base     numeric(12,2) not null,
  tax_value    numeric(12,2) not null,
  primary key (invoice_id, line_no)
);

create table if not exists public.electronic_invoice_attempts (
  id          uuid primary key default gen_random_uuid(),
  invoice_id  uuid not null references public.electronic_invoices(id) on delete cascade,
  at          timestamptz not null default now(),
  service     text not null,
  outcome     text not null,
  messages    jsonb not null default '[]'::jsonb
);

-- ---------------------------------------------------------------------
-- 6) Metadatos de la firma (el .p12 y su clave están en Vault)
-- ---------------------------------------------------------------------
create table if not exists public.sri_signing_certificates (
  legal_entity_id    uuid primary key references public.legal_entities(id) on delete cascade,
  tenant_id          uuid not null default public.current_tenant_id()
                     references public.tenants(id) on delete cascade,
  p12_secret_id      uuid not null,
  password_secret_id uuid not null,
  subject            text,
  issuer_name        text,
  serial_number      text,
  fingerprint        text not null,
  valid_from         date,
  expires_on         date not null,
  ruc_in_cert        text,
  loaded_at          timestamptz not null default now(),
  loaded_by          uuid
);

-- ---------------------------------------------------------------------
-- 7) RLS: el dueño administra; el cliente ve solo sus facturas; nadie
--    escribe por REST (todo pasa por funciones).
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['tax_rate_periods', 'sri_issuer_settings', 'sri_establishments',
                           'sri_emission_points', 'electronic_invoices', 'electronic_invoice_lines',
                           'electronic_invoice_attempts', 'sri_signing_certificates'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('drop policy if exists %I on public.%I', t || '_admin_select', t);
    execute format('create policy %I on public.%I for select to authenticated using ((select public.is_admin()))',
                   t || '_admin_select', t);
  end loop;
end $$;
drop policy if exists electronic_invoices_own_select on public.electronic_invoices;
create policy electronic_invoices_own_select on public.electronic_invoices for select to authenticated
  using (customer_id = (select auth.uid()));
drop policy if exists electronic_invoice_lines_own_select on public.electronic_invoice_lines;
create policy electronic_invoice_lines_own_select on public.electronic_invoice_lines for select to authenticated
  using (exists (select 1 from public.electronic_invoices i
                  where i.id = invoice_id and i.customer_id = (select auth.uid())));

-- Una factura de producción no se borra antes de sus 7 años (ni por un
-- pedido borrado, ni a mano). El job de H27 la purga con ojo.invoice_purge.
create or replace function public.electronic_invoices_keep()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.environment = 2
     and (old.keep_until is null or old.keep_until > (now() at time zone 'America/Guayaquil')::date)
     and coalesce(current_setting('ojo.invoice_purge', true), '') <> '1' then
    raise exception 'Una factura de producción se conserva 7 años.' using errcode = 'P0001';
  end if;
  return old;
end $$;
revoke all on function public.electronic_invoices_keep() from public, anon, authenticated;
drop trigger if exists trg_electronic_invoices_keep on public.electronic_invoices;
create trigger trg_electronic_invoices_keep
  before delete on public.electronic_invoices
  for each row execute function public.electronic_invoices_keep();

-- ---------------------------------------------------------------------
-- 8) Cálculos puros: dígito verificador y tarifa de IVA
-- ---------------------------------------------------------------------
-- Módulo 11 de la clave de acceso (docs/22 §3.3): pesos 2 a 7 de derecha a
-- izquierda; 11 → 0 y 10 → 1. No es el de ruc_mod11_ok. Tiene una gemela
-- en TypeScript (lib/sri-pure.ts).
create or replace function public.sri_access_key_check_digit(p_digits text)
returns smallint
language plpgsql immutable
set search_path = ''
as $$
declare
  v_sum    int := 0;
  v_weight int := 2;
  v_rest   int;
begin
  if p_digits is null or p_digits !~ '^[0-9]{1,48}$' then
    raise exception 'sri_access_key_check_digit: se esperaban de 1 a 48 dígitos';
  end if;
  for i in reverse length(p_digits)..1 loop
    v_sum := v_sum + substr(p_digits, i, 1)::int * v_weight;
    v_weight := case when v_weight = 7 then 2 else v_weight + 1 end;
  end loop;
  v_rest := 11 - (v_sum % 11);
  return case v_rest when 11 then 0 when 10 then 1 else v_rest end;
end $$;
revoke all on function public.sri_access_key_check_digit(text) from public, anon, authenticated;

-- La tarifa de un plato en una fecha (docs/22 §4.2): la categoría manda; el
-- negocio popular va todo al 0 %; el 8 % de un decreto solo si el negocio
-- está en el catastro turístico; si no, la general vigente.
create or replace function public.sri_tax_rate(
  p_category text, p_date date, p_regime text, p_tourism boolean
)
returns table (rate numeric, code text)
language plpgsql stable security definer
set search_path = public
as $$
begin
  -- return query no termina la función: cada caso sale con return.
  if p_category = 'zero' or p_regime = 'rimpe_popular' then
    return query select 0::numeric, '0'::text;
    return;
  elsif p_category = 'not_subject' then
    return query select 0::numeric, '6'::text;
    return;
  elsif p_category = 'exempt' then
    return query select 0::numeric, '7'::text;
    return;
  end if;
  return query
    select t.rate, t.sri_code from public.tax_rate_periods t
     where t.tenant_id = public.current_tenant_id()
       and t.starts_on <= p_date and (t.ends_on is null or t.ends_on >= p_date)
       and (not t.tourism_only or coalesce(p_tourism, false))
     order by t.tourism_only desc, t.starts_on desc
     limit 1;
end $$;
revoke all on function public.sri_tax_rate(text, date, text, boolean) from public, anon, authenticated;

-- La leyenda RIMPE la pone la base según el régimen, nunca a mano (Anexo 22).
create or replace function public.sri_rimpe_legend(p_regime text)
returns text
language sql immutable
set search_path = ''
as $$
  select case p_regime
    when 'rimpe_emprendedor' then 'CONTRIBUYENTE RÉGIMEN RIMPE'
    when 'rimpe_popular' then 'CONTRIBUYENTE NEGOCIO POPULAR - RÉGIMEN RIMPE'
  end;
$$;
revoke all on function public.sri_rimpe_legend(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 9) Configuración → Facturación (solo el dueño, con bitácora sri.*)
-- ---------------------------------------------------------------------
create or replace function public.save_sri_issuer(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_entity uuid := coalesce(public.try_uuid(p->>'legal_entity_id'),
                            (select id from public.legal_entities
                              where tenant_id = public.current_tenant_id() and is_default));
  v_env    int := coalesce(public.try_int(p->>'environment'), 1);
  v_pct    numeric := coalesce(public.try_numeric(p->>'service_charge_pct'), 0);
  v_cap    numeric := coalesce(public.try_numeric(p->>'final_consumer_cap'), 50);
  v_days   int := coalesce(public.try_int(p->>'cert_warning_days'), 30);
  v_addr   text := btrim(coalesce(p->>'head_office_address', ''));
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if not exists (select 1 from public.legal_entities where id = v_entity and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa entidad legal no existe.');
  end if;
  if v_env = 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Producción se habilita con la lista de control de H27, con el dueño y el contador.');
  end if;
  if v_env <> 1 or v_pct not between 0 and 10 or v_cap <= 0 or v_cap > 10000
     or v_days not between 1 and 120 or char_length(v_addr) not between 1 and 300
     or coalesce(p->>'card_payment_code', '19') not in ('16', '19')
     or (nullif(btrim(coalesce(p->>'provider_ruc', '')), '') !~ '^[0-9]{13}$')
     or (nullif(btrim(coalesce(p->>'special_taxpayer', '')), '') !~ '^[0-9]{1,13}$')
     or (nullif(btrim(coalesce(p->>'withholding_agent', '')), '') !~ '^[1-9][0-9]{0,7}$')
     or char_length(coalesce(p->>'trade_name', '')) > 300 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la dirección de la matriz, los porcentajes, el tope y los números de resolución.');
  end if;
  insert into public.sri_issuer_settings as s (
    legal_entity_id, trade_name, head_office_address, special_taxpayer, withholding_agent,
    environment, tourism_registry, luaf_until, service_charge_pct, final_consumer_cap,
    card_payment_code, provider_ruc, sender_email, copy_email, cert_warning_days, updated_by)
  values (
    v_entity, nullif(btrim(coalesce(p->>'trade_name', '')), ''), v_addr,
    nullif(btrim(coalesce(p->>'special_taxpayer', '')), ''), nullif(btrim(coalesce(p->>'withholding_agent', '')), ''),
    1, coalesce((p->>'tourism_registry')::boolean, false), public.try_date(p->>'luaf_until'),
    round(v_pct, 2), round(v_cap, 2), coalesce(p->>'card_payment_code', '19'),
    nullif(btrim(coalesce(p->>'provider_ruc', '')), ''),
    nullif(btrim(coalesce(p->>'sender_email', '')), ''), nullif(btrim(coalesce(p->>'copy_email', '')), ''),
    v_days, auth.uid())
  on conflict (legal_entity_id) do update set
    trade_name = excluded.trade_name, head_office_address = excluded.head_office_address,
    special_taxpayer = excluded.special_taxpayer, withholding_agent = excluded.withholding_agent,
    tourism_registry = excluded.tourism_registry, luaf_until = excluded.luaf_until,
    service_charge_pct = excluded.service_charge_pct, final_consumer_cap = excluded.final_consumer_cap,
    card_payment_code = excluded.card_payment_code, provider_ruc = excluded.provider_ruc,
    sender_email = excluded.sender_email, copy_email = excluded.copy_email,
    cert_warning_days = excluded.cert_warning_days, updated_at = now(), updated_by = auth.uid();
  perform public.log_audit('sri.issuer_saved', 'legal_entity', v_entity::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'id', v_entity);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los datos del emisor.');
end $$;
revoke all on function public.save_sri_issuer(jsonb) from public, anon;
grant execute on function public.save_sri_issuer(jsonb) to authenticated;

-- El establecimiento de una sucursal (código de 3 dígitos tal como está en el RUC).
create or replace function public.save_sri_establishment(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_branch uuid := public.try_uuid(p->>'branch_id');
  v_code   text := btrim(coalesce(p->>'code', ''));
  v_addr   text := btrim(coalesce(p->>'address', ''));
  v_id     uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if v_code !~ '^[0-9]{3}$' or v_code = '000' or char_length(v_addr) not between 1 and 300
     or not exists (select 1 from public.branches where id = v_branch and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El establecimiento lleva 3 dígitos (001, 002…) y la dirección del local.');
  end if;
  select id into v_id from public.sri_establishments where branch_id = v_branch;
  -- El código no cambia si ya se emitió algo con él (el SRI lo rechazaría).
  if v_id is not null and exists (
       select 1 from public.electronic_invoices i join public.sri_emission_points e on e.id = i.emission_point_id
        where e.establishment_id = v_id)
     and v_code <> (select code from public.sri_establishments where id = v_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ese establecimiento ya emitió comprobantes: su código ya no cambia.');
  end if;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, v_code, v_addr)
  on conflict (branch_id) do update set code = excluded.code, address = excluded.address
  returning id into v_id;
  perform public.log_audit('sri.establishment_saved', 'sri_establishment', v_id::text,
    jsonb_build_object('code', v_code));
  return jsonb_build_object('ok', true, 'id', v_id);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Otro local ya usa ese código.');
end $$;
revoke all on function public.save_sri_establishment(jsonb) from public, anon;
grant execute on function public.save_sri_establishment(jsonb) to authenticated;

-- El punto de emisión de una caja: crea las filas de factura (01) y nota de
-- crédito (04) en ambos ambientes, con el mismo código. El secuencial
-- inicial se cambia solo mientras esa fila no haya emitido nada.
create or replace function public.save_sri_emission_point(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_register uuid := public.try_uuid(p->>'cash_register_id');
  v_code     text := btrim(coalesce(p->>'code', ''));
  v_next     bigint := coalesce(public.try_numeric(p->>'next_sequential')::bigint, 1);
  v_estab    uuid;
  v_env      int;
  v_doc      text;
  v_row      public.sri_emission_points%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  select e.id into v_estab
    from public.cash_registers r join public.sri_establishments e on e.branch_id = r.branch_id
   where r.id = v_register and e.tenant_id = public.current_tenant_id();
  if v_estab is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Primero registra el establecimiento de esa sucursal.');
  end if;
  if v_code !~ '^[0-9]{3}$' or v_code = '000' or v_next not between 1 and 999999999 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El punto de emisión lleva 3 dígitos y el secuencial va de 1 a 999 999 999.');
  end if;
  foreach v_env in array array[1, 2] loop
    foreach v_doc in array array['01', '04'] loop
      select * into v_row from public.sri_emission_points
       where cash_register_id = v_register and environment = v_env and doc_type = v_doc;
      if not found then
        insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type, next_sequential)
        values (v_estab, v_register, v_code, v_env, v_doc, case when v_env = 1 and v_doc = '01' then v_next else 1 end);
      elsif exists (select 1 from public.electronic_invoices where emission_point_id = v_row.id) then
        if v_row.code <> v_code or (v_env = 1 and v_doc = '01' and v_row.next_sequential <> v_next) then
          return jsonb_build_object('ok', false, 'error', 'invalid_state',
            'message', 'Ese punto de emisión ya emitió comprobantes: su código y su secuencial ya no cambian.');
        end if;
      else
        update public.sri_emission_points
           set code = v_code, establishment_id = v_estab,
               next_sequential = case when v_env = 1 and v_doc = '01' then v_next else next_sequential end
         where id = v_row.id;
      end if;
    end loop;
  end loop;
  perform public.log_audit('sri.emission_point_saved', 'cash_register', v_register::text,
    jsonb_build_object('code', v_code));
  return jsonb_build_object('ok', true);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'duplicate',
    'message', 'Otra caja de ese establecimiento ya usa ese código.');
end $$;
revoke all on function public.save_sri_emission_point(jsonb) from public, anon;
grant execute on function public.save_sri_emission_point(jsonb) to authenticated;

-- Un periodo de tarifa (por ejemplo, un decreto del 8 % para unos días).
create or replace function public.save_tax_rate_period(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_from date := public.try_date(p->>'starts_on');
  v_to   date := public.try_date(p->>'ends_on');
  v_rate numeric := public.try_numeric(p->>'rate');
  v_code text := btrim(coalesce(p->>'sri_code', ''));
  v_id   uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if v_from is null or (v_to is not null and v_to < v_from) or v_rate is null or v_rate not between 0 and 100
     or v_code !~ '^[0-9]{1,4}$' or char_length(coalesce(p->>'decree', '')) > 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa las fechas, el porcentaje, el código del SRI y el decreto.');
  end if;
  insert into public.tax_rate_periods (starts_on, ends_on, rate, sri_code, tourism_only, decree)
  values (v_from, v_to, round(v_rate, 2), v_code, coalesce((p->>'tourism_only')::boolean, false),
          nullif(btrim(coalesce(p->>'decree', '')), ''))
  returning id into v_id;
  perform public.log_audit('sri.tax_period_saved', 'tax_rate_period', v_id::text,
    jsonb_build_object('rate', round(v_rate, 2), 'from', v_from, 'to', v_to));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_tax_rate_period(jsonb) from public, anon;
grant execute on function public.save_tax_rate_period(jsonb) to authenticated;

-- Código SRI y categoría de IVA de un plato.
create or replace function public.save_menu_item_tax(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_id   uuid := public.try_uuid(p->>'id');
  v_code text := nullif(btrim(coalesce(p->>'sri_code', '')), '');
  v_cat  text := coalesce(p->>'tax_category', 'general');
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño edita la carta.');
  end if;
  if v_cat not in ('general', 'zero', 'not_subject', 'exempt')
     or (v_code is not null and v_code !~ '^[A-Za-z0-9._-]{1,25}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El código SRI lleva hasta 25 letras, números, punto, guion o guion bajo.');
  end if;
  update public.menu_items set sri_code = v_code, tax_category = v_cat where id = v_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_menu_item_tax(jsonb) from public, anon;
grant execute on function public.save_menu_item_tax(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 10) prepare_invoice: numera, arma la clave y congela (docs/22 §5.1)
-- ---------------------------------------------------------------------
create or replace function public.prepare_invoice(p_order uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_order    public.orders%rowtype;
  v_entity   public.legal_entities%rowtype;
  v_cfg      public.sri_issuer_settings%rowtype;
  v_estab    public.sri_establishments%rowtype;
  v_point    public.sri_emission_points%rowtype;
  v_register uuid;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_type     text;
  v_bid      text;
  v_bname    text;
  v_payment  text;
  v_numeric  text;
  v_key48    text;
  v_key      text;
  v_id       uuid;
  v_line     int := 0;
  v_item     record;
  v_tax      record;
  v_qty      numeric;
  v_unit     numeric;
  v_sub      numeric;
  v_val      numeric;
  v_subtotal numeric := 0;
  v_taxsum   numeric := 0;
  v_tip      numeric := 0;
  v_rates    jsonb := '{}'::jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño prepara facturas.');
  end if;
  if not public.is_module_enabled('module_facturacion') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'La facturación electrónica está apagada (Configuración → Módulos).');
  end if;
  select * into v_order from public.orders where id = p_order;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese pedido no existe.');
  end if;
  if v_order.payment_status <> 'pagada' or v_order.status = 'cancelada' then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Solo se factura un pedido cobrado: una factura a consumidor final ya no se anula.');
  end if;
  if exists (select 1 from public.electronic_invoices where order_id = p_order) then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese pedido ya tiene factura.');
  end if;

  -- Emisor, establecimiento y punto de emisión del pedido.
  select le.* into v_entity from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
   where b.id = v_order.branch_id;
  select * into v_cfg from public.sri_issuer_settings where legal_entity_id = v_entity.id;
  select * into v_estab from public.sri_establishments where branch_id = v_order.branch_id;
  if v_entity.ruc is null or v_cfg.legal_entity_id is null or v_estab.id is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Completa el RUC, los datos del emisor y el establecimiento en Configuración → Facturación.');
  end if;
  -- La caja del cobro en efectivo; la web, su caja propia; si no, la principal.
  v_register := coalesce(
    (select cash_register_id from public.cash_sessions where id = v_order.cash_session_id),
    case when v_order.channel = 'web' then
      (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'web' limit 1) end,
    (select id from public.cash_registers where branch_id = v_order.branch_id and kind = 'pos' and active
      order by created_at limit 1));
  -- Un bloqueo por punto de emisión: numeración sin huecos.
  select * into v_point from public.sri_emission_points
   where cash_register_id = v_register and environment = v_cfg.environment and doc_type = '01'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'La caja de este pedido no tiene punto de emisión (Configuración → Facturación).');
  end if;

  -- Comprador: RUC (04), cédula (05) o consumidor final (07).
  v_bid := nullif(regexp_replace(coalesce(v_order.billing_id, ''), '\D', '', 'g'), '');
  if v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{13}$' then
    v_type := '04';
  elsif v_order.billing_type = 'factura' and v_bid ~ '^[0-9]{10}$' then
    v_type := '05';
  else
    v_type := '07';
    v_bid := '9999999999999';
  end if;
  v_bname := case when v_type = '07' then 'CONSUMIDOR FINAL'
                  else left(btrim(coalesce(v_order.billing_name, v_order.customer_name)), 300) end;
  v_payment := case v_order.payment_method
    when 'efectivo' then '01' when 'transferencia' then '20'
    when 'tarjeta' then v_cfg.card_payment_code end;
  if v_payment is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'El pedido no tiene una forma de pago válida.');
  end if;

  -- Numeración y clave de acceso (una sola vez, en esta transacción).
  v_numeric := lpad(floor(random() * 100000000)::bigint::text, 8, '0');
  v_key48 := to_char(v_today, 'DDMMYYYY') || '01' || v_entity.ruc || v_cfg.environment::text
          || v_estab.code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || v_numeric || '1';
  v_key := v_key48 || public.sri_access_key_check_digit(v_key48)::text;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;

  insert into public.electronic_invoices (
    order_id, customer_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, buyer_address, buyer_email, subtotal, tax_total, total, payment_code,
    totals_by_rate, keep_until, created_by)
  values (
    p_order, v_order.customer_id, v_entity.id, v_point.id, v_cfg.environment, v_estab.code,
    v_point.code, v_point.next_sequential, v_key, v_today,
    jsonb_build_object(
      'ruc', v_entity.ruc, 'legal_name', v_entity.legal_name, 'trade_name', v_cfg.trade_name,
      'head_office_address', v_cfg.head_office_address, 'establishment_address', v_estab.address,
      'keeps_books', v_entity.keeps_books, 'regime', v_entity.regime,
      'rimpe_legend', public.sri_rimpe_legend(v_entity.regime),
      'special_taxpayer', v_cfg.special_taxpayer, 'withholding_agent', v_cfg.withholding_agent,
      'provider_ruc', v_cfg.provider_ruc),
    v_type, v_bid, v_bname,
    case when v_type <> '07' then left(v_order.billing_address, 300) end,
    case when v_type <> '07' then left(v_order.billing_email, 254) end,
    0, 0, 0, v_payment, '[]'::jsonb,
    case when v_cfg.environment = 2 then v_today + interval '7 years' end, auth.uid())
  returning id into v_id;

  -- Líneas (docs/22 §3.9): precio sin IVA con 6 decimales, base e IVA por
  -- línea a 2 decimales; los totales son la suma exacta de las líneas.
  for v_item in
    select oi.quantity::numeric as qty, oi.subtotal, oi.name, oi.variant_label,
           coalesce(mi.sri_code, left(replace(mi.id::text, '-', ''), 25), 'ITEM') as code,
           coalesce(mi.tax_category, 'general') as category
      from public.order_items oi left join public.menu_items mi on mi.id = oi.menu_item_id
     where oi.order_id = p_order
     order by oi.created_at, oi.id
  loop
    select * into v_tax from public.sri_tax_rate(v_item.category, v_today, v_entity.regime,
      v_cfg.tourism_registry and (v_cfg.luaf_until is null or v_cfg.luaf_until >= v_today));
    v_line := v_line + 1;
    v_qty := greatest(v_item.qty, 1);
    v_unit := round(v_item.subtotal / v_qty / (1 + v_tax.rate / 100), 6);
    v_sub := round(v_qty * v_unit, 2);
    v_val := round(v_sub * v_tax.rate / 100, 2);
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value)
    values (v_id, v_line, v_item.code,
            left(v_item.name || coalesce(' · ' || nullif(v_item.variant_label, ''), ''), 300),
            v_qty, v_unit, v_sub, v_tax.code, v_tax.rate, v_sub, v_val);
    v_subtotal := v_subtotal + v_sub;
    v_taxsum := v_taxsum + v_val;
    v_rates := jsonb_set(v_rates, array[v_tax.code], jsonb_build_object(
      'code', v_tax.code, 'rate', v_tax.rate,
      'base', coalesce((v_rates->v_tax.code->>'base')::numeric, 0) + v_sub,
      'value', coalesce((v_rates->v_tax.code->>'value')::numeric, 0) + v_val));
  end loop;
  -- El envío (DR22) es un servicio con IVA general.
  if coalesce(v_order.delivery_fee, 0) > 0 then
    select * into v_tax from public.sri_tax_rate('general', v_today, v_entity.regime, false);
    v_line := v_line + 1;
    v_unit := round(v_order.delivery_fee / (1 + v_tax.rate / 100), 6);
    v_sub := round(v_unit, 2);
    v_val := round(v_sub * v_tax.rate / 100, 2);
    insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity,
      unit_price, subtotal, rate_code, rate, tax_base, tax_value)
    values (v_id, v_line, 'ENVIO', 'Servicio de entrega a domicilio', 1, v_unit, v_sub, v_tax.code, v_tax.rate, v_sub, v_val);
    v_subtotal := v_subtotal + v_sub;
    v_taxsum := v_taxsum + v_val;
    v_rates := jsonb_set(v_rates, array[v_tax.code], jsonb_build_object(
      'code', v_tax.code, 'rate', v_tax.rate,
      'base', coalesce((v_rates->v_tax.code->>'base')::numeric, 0) + v_sub,
      'value', coalesce((v_rates->v_tax.code->>'value')::numeric, 0) + v_val));
  end if;
  if v_line = 0 then
    raise exception 'El pedido no tiene platos que facturar.' using errcode = 'P0001';
  end if;
  v_tip := round(v_subtotal * v_cfg.service_charge_pct / 100, 2);

  -- Consumidor final: tope del importe total (docs/22 §2.4).
  if v_type = '07' and v_subtotal + v_taxsum + v_tip > v_cfg.final_consumer_cap then
    raise exception 'A consumidor final se factura hasta % dólares: pide los datos del comprador.',
      v_cfg.final_consumer_cap using errcode = 'P0001';
  end if;

  update public.electronic_invoices
     set subtotal = v_subtotal, tax_total = v_taxsum, tip = v_tip,
         total = v_subtotal + v_taxsum + v_tip,
         totals_by_rate = (select coalesce(jsonb_agg(value order by key), '[]'::jsonb) from jsonb_each(v_rates))
   where id = v_id;
  perform public.log_audit('sri.invoice_prepared', 'electronic_invoice', v_id::text,
    jsonb_build_object('number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
                       'environment', v_cfg.environment));
  return jsonb_build_object('ok', true, 'invoice_id', v_id, 'access_key', v_key,
    'number', v_estab.code || '-' || v_point.code || '-' || lpad(v_point.next_sequential::text, 9, '0'),
    'total', v_subtotal + v_taxsum + v_tip);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;
revoke all on function public.prepare_invoice(uuid) from public, anon;
grant execute on function public.prepare_invoice(uuid) to authenticated;

-- Las facturas de pruebas (ambiente 1) se pueden borrar al terminar cada
-- prueba; las de producción no (trigger electronic_invoices_keep).
create or replace function public.delete_test_invoice(p_id uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño borra facturas de prueba.');
  end if;
  delete from public.electronic_invoices
   where id = p_id and environment = 1 and tenant_id = public.current_tenant_id();
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Solo se borran facturas del ambiente de pruebas.');
  end if;
  perform public.log_audit('sri.test_invoice_deleted', 'electronic_invoice', p_id::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
exception when sqlstate 'P0001' then
  return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', sqlerrm);
end $$;
revoke all on function public.delete_test_invoice(uuid) from public, anon;
grant execute on function public.delete_test_invoice(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 11) La firma en Vault (docs/22 §4.3): la guarda la Edge Function
--     sri-certificate después de abrir el .p12; solo service_role.
-- ---------------------------------------------------------------------
create or replace function public.sri_certificate_authorize(p_legal_entity uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_entity uuid := coalesce(p_legal_entity,
  (select id from public.legal_entities where tenant_id = public.current_tenant_id() and is_default));
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño carga la firma.');
  end if;
  if not exists (select 1 from public.legal_entities where id = v_entity and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa entidad legal no existe.');
  end if;
  return jsonb_build_object('ok', true, 'legal_entity_id', v_entity, 'actor', auth.uid(),
    'ruc', (select ruc from public.legal_entities where id = v_entity));
end $$;
revoke all on function public.sri_certificate_authorize(uuid) from public, anon;
grant execute on function public.sri_certificate_authorize(uuid) to authenticated;

create or replace function public.store_signing_certificate(
  p_legal_entity uuid, p_p12_base64 text, p_password text, p_meta jsonb, p_actor uuid
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_old     public.sri_signing_certificates%rowtype;
  v_p12     uuid;
  v_pass    uuid;
  v_expires date := public.try_date(p_meta->>'expires_on');
begin
  if p_p12_base64 is null or char_length(p_p12_base64) > 200000 or p_password is null
     or v_expires is null or coalesce(p_meta->>'fingerprint', '') = '' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La firma no es válida.');
  end if;
  select * into v_old from public.sri_signing_certificates where legal_entity_id = p_legal_entity;
  v_p12 := vault.create_secret(p_p12_base64, 'sri_p12_' || p_legal_entity || '_' || gen_random_uuid(),
                               'Firma .p12 del SRI (H25)');
  v_pass := vault.create_secret(p_password, 'sri_p12_pass_' || p_legal_entity || '_' || gen_random_uuid(),
                                'Clave de la firma .p12 del SRI (H25)');
  insert into public.sri_signing_certificates (legal_entity_id, p12_secret_id, password_secret_id, subject,
    issuer_name, serial_number, fingerprint, valid_from, expires_on, ruc_in_cert, loaded_by)
  values (p_legal_entity, v_p12, v_pass, left(p_meta->>'subject', 300), left(p_meta->>'issuer', 300),
          left(p_meta->>'serial', 100), left(p_meta->>'fingerprint', 128), public.try_date(p_meta->>'valid_from'),
          v_expires, nullif(left(p_meta->>'ruc', 13), ''), p_actor)
  on conflict (legal_entity_id) do update set
    p12_secret_id = excluded.p12_secret_id, password_secret_id = excluded.password_secret_id,
    subject = excluded.subject, issuer_name = excluded.issuer_name, serial_number = excluded.serial_number,
    fingerprint = excluded.fingerprint, valid_from = excluded.valid_from, expires_on = excluded.expires_on,
    ruc_in_cert = excluded.ruc_in_cert, loaded_at = now(), loaded_by = excluded.loaded_by;
  -- Reemplazar borra los secretos anteriores en la misma transacción.
  if v_old.legal_entity_id is not null then
    delete from vault.secrets where id in (v_old.p12_secret_id, v_old.password_secret_id);
  end if;
  insert into public.audit_log (actor, action, target_type, target_id, detail)
  values (p_actor, 'sri.certificate_loaded', 'legal_entity', p_legal_entity::text,
          jsonb_build_object('expires_on', v_expires));
  return jsonb_build_object('ok', true, 'expires_on', v_expires);
end $$;
revoke all on function public.store_signing_certificate(uuid, text, text, jsonb, uuid) from public, anon, authenticated;
grant execute on function public.store_signing_certificate(uuid, text, text, jsonb, uuid) to service_role;

-- Para el firmador de H26: el .p12 y su clave, solo service_role.
create or replace function public.signing_certificate_for(p_legal_entity uuid)
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object(
    'p12_base64', (select decrypted_secret from vault.decrypted_secrets where id = c.p12_secret_id),
    'password', (select decrypted_secret from vault.decrypted_secrets where id = c.password_secret_id),
    'expires_on', c.expires_on)
    from public.sri_signing_certificates c where c.legal_entity_id = p_legal_entity;
$$;
revoke all on function public.signing_certificate_for(uuid) from public, anon, authenticated;
grant execute on function public.signing_certificate_for(uuid) to service_role;

-- Quitar la firma: borra los secretos y los metadatos (bitácora sin contenido).
create or replace function public.remove_signing_certificate(p_legal_entity uuid)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare v_old public.sri_signing_certificates%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño quita la firma.');
  end if;
  delete from public.sri_signing_certificates
   where legal_entity_id = p_legal_entity and tenant_id = public.current_tenant_id()
  returning * into v_old;
  if v_old.legal_entity_id is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'No hay firma cargada.');
  end if;
  delete from vault.secrets where id in (v_old.p12_secret_id, v_old.password_secret_id);
  perform public.log_audit('sri.certificate_removed', 'legal_entity', p_legal_entity::text, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.remove_signing_certificate(uuid) from public, anon;
grant execute on function public.remove_signing_certificate(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 12) Datos personales (regla 8 de docs/21): la factura es una obligación
--     tributaria. Borrar la cuenta la desvincula y la conserva 7 años (con
--     aviso); exportar los datos la incluye. anonymize_old_orders no toca
--     electronic_invoices.
-- ---------------------------------------------------------------------
-- delete_my_account · versión Fase 4 + H25 (facturas conservadas)
create or replace function public.delete_my_account()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_q   int := 0;
  v_inv int := 0;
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

  -- H25: las facturas electrónicas se conservan 7 años (obligación
  -- tributaria). Al borrar la cuenta pierden el vínculo (customer_id pasa a
  -- null por la llave foránea), pero no se borran.
  select count(*) into v_inv from public.electronic_invoices where customer_id = v_uid;

  delete from auth.users where id = v_uid;
  return jsonb_build_object('ok', true,
    'orders_anonymized', coalesce(array_length(v_ids, 1), 0), 'receipts_queued', v_q,
    'invoices_kept', v_inv,
    'invoices_notice', case when v_inv > 0 then
      'Tus facturas electrónicas se conservan 7 años por obligación tributaria, ya sin vínculo con tu cuenta.' end);
exception when others then
  raise warning 'delete_my_account falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos eliminar la cuenta. Escríbenos y lo hacemos a mano.');
end;
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- export_my_data · versión H17 + H25 (sus facturas)
create or replace function public.export_my_data()
returns jsonb
language sql
stable
security definer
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
    ), '[]'::jsonb),
    -- H25: sus facturas electrónicas, con el comprador y las líneas (el RIDE
    -- firmado llega en H27).
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
               'number', i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'),
               'access_key', i.access_key, 'issue_date', i.issue_date, 'status', i.status,
               'environment', i.environment, 'buyer_id_type', i.buyer_id_type, 'buyer_id', i.buyer_id,
               'buyer_name', i.buyer_name, 'buyer_email', i.buyer_email, 'total', i.total,
               'lines', (select coalesce(jsonb_agg(to_jsonb(l) - 'invoice_id' order by l.line_no), '[]'::jsonb)
                           from public.electronic_invoice_lines l where l.invoice_id = i.id))
             order by i.issue_date desc)
      from public.electronic_invoices i where i.customer_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;
revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
