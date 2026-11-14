-- =====================================================================
-- H14 · Interruptores por módulo y comprobantes privados (docs/21, H14)
-- Idempotente y no destructiva. Expand: una tabla, tres funciones y un
-- cambio en el bucket de comprobantes.
--
-- 1) module_switches: un interruptor por módulo y por negocio (tenant_id,
--    regla 13): module_mapa, module_clientes, module_envios,
--    module_facturacion y module_personalizacion. Nacen apagados. Solo el
--    admin los lee por REST; nadie los escribe por REST: la única escritura
--    es set_module_switch(key, enabled). La web lee get_module_switches(),
--    que devuelve únicamente los booleanos. is_module_enabled(key) es
--    interna (revocada): las RPC de cada módulo (H15a, H16, H17, H25) la
--    consultan y devuelven {ok:false, error:'module_disabled'} si está
--    apagado.
-- 2) El bucket payment-receipts pasa a privado: leer un comprobante exige
--    la policy del admin (URL firmada de vida corta desde el panel, D17 de
--    docs/09). La subida del público no cambia (misma policy de INSERT) y
--    el pedido sigue guardando la misma referencia (is_receipt_url).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) module_switches
-- ---------------------------------------------------------------------
create table if not exists public.module_switches (
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  key        text not null check (key ~ '^module_[a-z_]{2,40}$'),
  enabled    boolean not null default false,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null,
  primary key (tenant_id, key)
);
alter table public.module_switches enable row level security;
revoke all on public.module_switches from anon;
revoke insert, update, delete on public.module_switches from authenticated;
drop policy if exists module_switches_admin_select on public.module_switches;
create policy module_switches_admin_select on public.module_switches
  for select to authenticated using ((select public.is_admin()));
drop trigger if exists trg_module_switches_updated_at on public.module_switches;
create trigger trg_module_switches_updated_at
  before update on public.module_switches
  for each row execute function public.set_updated_at();
comment on table public.module_switches is
  'Interruptores por módulo y negocio (H14): mapa, clientes, envíos, facturación y personalización. Nacen apagados; solo set_module_switch los cambia.';

insert into public.module_switches (key, enabled)
values ('module_mapa', false), ('module_clientes', false), ('module_envios', false),
       ('module_facturacion', false), ('module_personalizacion', false)
on conflict (tenant_id, key) do nothing;

-- ---------------------------------------------------------------------
-- 2) is_module_enabled · interna; la consultan las RPC de cada módulo
-- ---------------------------------------------------------------------
create or replace function public.is_module_enabled(p_key text)
returns boolean
language sql stable security definer
set search_path = public
as $$
  select coalesce(
    (select enabled from public.module_switches
      where tenant_id = public.current_tenant_id() and key = p_key),
    false);
$$;
revoke all on function public.is_module_enabled(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3) get_module_switches · lectura pública: solo los booleanos
-- ---------------------------------------------------------------------
create or replace function public.get_module_switches()
returns jsonb
language sql stable security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true, 'data',
    coalesce((select jsonb_object_agg(key, enabled) from public.module_switches
               where tenant_id = public.current_tenant_id()), '{}'::jsonb));
$$;
revoke all on function public.get_module_switches() from public;
grant execute on function public.get_module_switches() to anon, authenticated;

-- ---------------------------------------------------------------------
-- 4) set_module_switch · la única escritura (admin)
-- ---------------------------------------------------------------------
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
  if p_key is null or p_key not in ('module_mapa', 'module_clientes', 'module_envios',
                                    'module_facturacion', 'module_personalizacion') then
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
-- 5) Comprobantes privados (D17): leer exige la policy del admin.
--    La subida (INSERT con la ruta exacta) y el borrado del admin no cambian.
-- ---------------------------------------------------------------------
update storage.buckets set public = false where id = 'payment-receipts';
