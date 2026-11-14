-- =====================================================================
-- D104 · La depreciación tiene su propio grupo del plan de cuentas (F-286;
-- lote 2b de los arreglos, frente «Contabilidad recontra revisada»,
-- 3-nov-2026; la opción recomendada de la pregunta 24 del PDF, con la
-- autorización completa del dueño del 30-oct, reversible).
--
-- asset_seed_accounts (G15b) sembró 5.2.11 «Depreciación de propiedad,
-- planta y equipo» como hija de 5.2 «Gastos de personal»: en el plan de
-- cuentas, el mayor y cualquier lectura por grupo, la depreciación salía
-- como gasto de personal (los estados la agrupaban bien, por sección). En el
-- desglose de los gastos por su naturaleza (NIIF para las PYMES 5.11 a), los
-- beneficios a los empleados y la depreciación son partidas distintas: así
-- las separa la Taxonomía NIIF para las PYMES de la Fundación IFRS
-- (ifrs.org, 2021).
--
-- 1) asset_seed_accounts v2 = v1 (20261013140000:1045): siembra 5.4
--    «Depreciaciones y amortizaciones» (madre, sin rol) y 5.4.01 con el rol
--    depreciation_expense en lugar de 5.2.11, en orden de código (la madre
--    antes que la hija).
-- 2) Los datos: en cada negocio cuyo rol depreciation_expense está en una
--    cuenta 5.2.11 hija de 5.2 (y que no tenga ya 5.4.01), esa misma cuenta
--    pasa a 5.4.01, hija de 5.4 (que se crea si falta; si 5.4 ya existe y
--    recibe movimientos o no es de gasto, no se toca nada). Es lo mismo que
--    el contador puede hacer en Plan de cuentas (acct_save_account cambia el
--    código y la madre); ledger_accounts_guard lo permite (misma clase,
--    madre de gasto que no recibe movimientos). Las líneas de los asientos
--    apuntan a la cuenta por su id: ningún asiento aprobado cambia de cifra,
--    solo el código con que se ve.
--
-- Idempotente (create or replace; el traslado solo encuentra 5.2.11 bajo
-- 5.2 la primera vez) y no destructiva: no borra ni desactiva cuentas.
-- Reversible desde Plan de cuentas (volver a 5.2.11 bajo 5.2) o con una
-- migración que lo haga, y asset_seed_accounts v1.
-- =====================================================================

-- 1) La siembra de las cuentas de Activos.
create or replace function public.asset_seed_accounts(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  for v_a in
    select * from (values
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, 'ppe_cost'),
      ('1.2.03', 'Depreciación acumulada de propiedad, planta y equipo', '1.2', 'asset', 'non_current', true,
       'accumulated_depreciation'),
      ('5.4', 'Depreciaciones y amortizaciones', '5', 'expense', 'operating_expense', false, null),
      ('5.4.01', 'Depreciación de propiedad, planta y equipo', '5.4', 'expense', 'operating_expense', true,
       'depreciation_expense'),
      ('5.5.02', 'Gasto por impuesto diferido', '5.5', 'expense', 'other_expense', true, 'deferred_tax_expense')
    ) as x(code, name, parent_code, type, section, postable, role)
    order by string_to_array(x.code, '.')::int[]
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when not exists (select 1 from public.ledger_accounts
                                 where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable, false, true)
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
revoke all on function public.asset_seed_accounts(uuid) from public, anon, authenticated;
comment on function public.asset_seed_accounts(uuid) is
  'G15b v2 (D104; F-286): las cuentas de Activos de un negocio y sus roles: propiedad, planta y equipo, la depreciación acumulada, el gasto de depreciación en su propio grupo (5.4 «Depreciaciones y amortizaciones», 5.4.01) y el gasto por impuesto diferido. No toca las cuentas que ya existen. Interna.';

-- 2) La cuenta de depreciación que ya existe pasa a su grupo.
do $$
declare
  v_t     record;
  v_group uuid;
begin
  for v_t in
    select a.tenant_id, a.id as account_id
      from public.ledger_role_accounts m
      join public.ledger_accounts a on a.id = m.account_id and a.tenant_id = m.tenant_id
      join public.ledger_accounts p on p.id = a.parent_id
     where m.role = 'depreciation_expense' and a.code = '5.2.11' and p.code = '5.2'
       and not exists (select 1 from public.ledger_accounts x where x.tenant_id = a.tenant_id and x.code = '5.4.01')
  loop
    select id into v_group from public.ledger_accounts where tenant_id = v_t.tenant_id and code = '5.4';
    if v_group is null then
      continue when not exists (select 1 from public.ledger_accounts
                                 where tenant_id = v_t.tenant_id and code = '5' and type = 'expense' and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (v_t.tenant_id, '5.4', 'Depreciaciones y amortizaciones',
              (select id from public.ledger_accounts where tenant_id = v_t.tenant_id and code = '5'),
              'expense', 'operating_expense', false, false, true)
      returning id into v_group;
    elsif exists (select 1 from public.ledger_accounts where id = v_group and (is_postable or type <> 'expense')) then
      -- El contador ya usa 5.4 para otra cosa: no se toca.
      continue;
    end if;
    update public.ledger_accounts set code = '5.4.01', parent_id = v_group where id = v_t.account_id;
  end loop;
end $$;
