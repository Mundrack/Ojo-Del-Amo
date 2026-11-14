-- =====================================================================
-- Sonda modulos-facturacion-finanzas-2 · E5 (plan maestro del 29-oct,
-- §7.2 y §9.1). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: solo «PRUEBA …»
-- creados aquí (cuentas @ci.test, un plato oculto y su receta).
--
-- A) «Con el stock actual podrías generar…» depende de quién mira: el dueño
--    lee toda la carta (menu_items_admin_all) y el personal con finance.view
--    solo la activa (menu_items_select_public); el hogar del personal es 0
--    (expenses_read_by_permission). Se replica stockProjection
--    (lib/finance-totals-pure.ts:107-154) leyendo con la RLS de cada uno.
-- B) «Salud financiera» del dueño: el neto de 60 días (ventas con lo no
--    cobrado, menos compras y fijos prorrateados) ÷ (fijos + nómina), como
--    financeSummary (lib/finance-summary-pure.ts:96-134).
-- =====================================================================

create or replace function pg_temp.mk_user(p_tag text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-e5-' || p_tag || '-' || v_id || '@ci.test');
  return v_id;
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := pg_temp.mk_user('personal'); v_role uuid; k text;
begin
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal finanzas', 'prueba-e5-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol finanzas ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id)
  values (v_id, v_role, (select id from public.branches where is_default limit 1));
  return v_id;
end $$;
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
-- stockProjection leída con la RLS de quien llama (security invoker).
create or replace function pg_temp.projection() returns text language sql stable as $$
  with base as (
    select r.menu_item_id, r.inventory_item_id, coalesce(nullif(r.quantity_needed, 0), 1) as q
      from public.recipes r where r.variant_key is null and not coalesce(r.is_combo, false)
  ),
  poss as (
    select b.menu_item_id, min(floor(coalesce(i.quantity, 0) / b.q)) as possible
      from base b left join public.inventory_items i on i.id = b.inventory_item_id
     group by 1
  ),
  priced as (
    select m.id, p.possible,
           case when jsonb_typeof(m.variants) = 'array' and jsonb_array_length(m.variants) > 0
                then (select avg(coalesce((v->>'price')::numeric, 0)) from jsonb_array_elements(m.variants) v)
                else coalesce(m.price, 0) end as unit_price
      from public.menu_items m join poss p on p.menu_item_id = m.id
     where p.possible > 0
  ),
  burn as (
    select coalesce(sum(case e.frequency when 'semanal' then e.amount * 30 / 7 when 'mensual' then e.amount
                                         when 'anual' then e.amount / 12 else 0 end)
                    filter (where e.scope = 'restaurante'), 0) as r,
           coalesce(sum(case e.frequency when 'semanal' then e.amount * 30 / 7 when 'mensual' then e.amount
                                         when 'anual' then e.amount / 12 else 0 end)
                    filter (where e.scope = 'hogar'), 0) as h
      from public.expenses e where e.voided_at is null
  )
  select format('platos=%s potencial=%s · restaurante=%s hogar=%s cobertura=%s× · platos PRUEBA vistos=%s',
                (select count(*) from priced), (select round(sum(possible * unit_price), 2) from priced),
                round(b.r, 2), round(b.h, 2),
                case when b.r + b.h > 0 then round((select sum(possible * unit_price) from priced) / (b.r + b.h), 2) end,
                (select count(*) from priced x join public.menu_items m on m.id = x.id where m.name like 'PRUEBA%'))
    from burn b;
$$;

do $$
declare
  v_owner uuid := pg_temp.mk_user('duenio');
  v_staff uuid := pg_temp.mk_staff(array['finance.view']);
  v_item  uuid := (select id from public.inventory_items where quantity >= 1 and archived_at is null
                    order by quantity desc, id limit 1);
  v_dish  uuid;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_from  date := (now() at time zone 'America/Guayaquil')::date - 59;
  v_rev numeric; v_pur numeric; v_fixed numeric; v_burn numeric;
begin
  update public.profiles set role = 'admin' where id = v_owner;
  -- Un plato oculto (no archivado) con receta y stock: en la carta no se vende.
  insert into public.menu_items (name, category, price, is_active)
  values ('PRUEBA plato oculto', 'porciones', 40, false) returning id into v_dish;
  insert into public.recipes (menu_item_id, inventory_item_id, quantity_needed) values (v_dish, v_item, 1);

  -- ---------------------------------------------------------------- A
  perform pg_temp.as_user(v_owner);
  set local role authenticated;
  raise notice 'A1 dueño:    %', pg_temp.projection();
  reset role;
  perform pg_temp.as_user(v_staff);
  set local role authenticated;
  raise notice 'A2 personal: %', pg_temp.projection();
  raise notice 'A3 personal: finance_payroll_estimate = % · daily_points de hoy (filas) = %',
    public.finance_payroll_estimate(), (select count(*) from public.daily_points(v_today, v_today));
  reset role;

  -- ---------------------------------------------------------------- B
  perform pg_temp.as_user(v_owner);
  set local role authenticated;
  select coalesce(sum(revenue), 0), coalesce(sum(purchases), 0) into v_rev, v_pur
    from public.daily_points(v_from, v_today);
  reset role;
  select coalesce(sum(public.expense_amount_between(e.id, v_from, v_today)), 0) into v_fixed
    from public.expenses e where e.scope = 'restaurante';
  select coalesce(sum(case e.frequency when 'semanal' then e.amount * 30 / 7 when 'mensual' then e.amount
                                       when 'anual' then e.amount / 12 else 0 end), 0) into v_burn
    from public.expenses e where e.scope = 'restaurante' and e.voided_at is null;
  raise notice 'B1 60 días (% a %): ventas % (con lo no cobrado) · compras % · fijos prorrateados % · neto %',
    v_from, v_today, v_rev, v_pur, v_fixed, round(v_rev - v_pur - v_fixed, 2);
  raise notice 'B2 «Salud financiera» = neto / (fijos % + nómina 0) = % meses',
    v_burn, round((v_rev - v_pur - v_fixed) / nullif(v_burn, 0), 1);
end $$;
