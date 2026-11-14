-- Sonda contabilidad-3 (E4a, C6 y C7): ¿qué pasa en los libros si el dueño
-- cambia el método de inventario con asientos ya aprobados? La base del dueño
-- lleva el método permanente desde julio (costo de ventas diario aprobado
-- hasta el 23-oct). Pasos: generar y aprobar octubre (como la sonda 2),
-- cambiar a «periódico» con acct_save_settings (la pantalla Periodos lo deja
-- cambiar siempre) y volver a generar octubre. Actúa un dueño sintético; todo
-- se deshace (sonda-rollback.mjs).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-contab-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.gen_all(p_from date, p_to date)
returns jsonb language plpgsql as $$
declare v_r jsonb; v_after text; v_synced int := 0; v_err int := 0; v_rounds int := 0;
begin
  loop
    v_r := public.acct_generate(jsonb_build_object('from', p_from, 'to', p_to, 'after', v_after));
    if v_r->>'ok' is distinct from 'true' then return v_r; end if;
    v_rounds := v_rounds + 1;
    v_synced := v_synced + (v_r->>'synced')::int;
    v_err := v_err + (v_r->>'error_count')::int;
    v_after := v_r->>'next';
    exit when v_after is null or v_rounds > 40;
  end loop;
  return jsonb_build_object('synced', v_synced, 'errors', v_err,
                            'drafts', (select count(*) from public.journal_entries where status = 'draft'));
end $$;

update public.module_switches set enabled = true where key = 'module_contabilidad';
select pg_temp.as_user(pg_temp.mk_admin());

-- 0) Octubre al día y aprobado (punto de partida).
select '0) generar octubre' as caso, pg_temp.gen_all(date '2026-10-01', date '2026-10-31') as r;
select '0) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')))->>'approved' as aprobados;
select '0) saldos al 31-oct' as caso,
       public.acct_role_balance(le.id, 'food_inventory', date '2026-10-31') as inventario_1_1_06,
       public.acct_role_movement(le.id, 'cost_of_sales_food', date '2026-10-01', date '2026-10-31') as costo_oct_5_1_01,
       public.acct_role_movement(le.id, 'service_losses', date '2026-10-01', date '2026-10-31') as perdidas_oct_5_3_05
  from public.legal_entities le limit 1;

-- 1) El dueño cambia el método a periódico (con asientos aprobados).
select '1) cambiar a periódico' as caso,
       public.acct_save_settings(jsonb_build_object('start_date', '2026-07-01', 'inventory_method', 'periodic',
                                                    'chart_validated', true)) as r;

-- 2) Generar octubre otra vez: ¿qué borradores nacen?
select '2) generar octubre otra vez' as caso, pg_temp.gen_all(date '2026-10-01', date '2026-10-31') as r;
select '2b) borrador ' || e.family || ' ' || e.entry_date as caso,
       (select count(*) from public.journal_source_postings sp where sp.entry_id = e.id) as origenes,
       (select string_agg(distinct sp.source_type, ',') from public.journal_source_postings sp where sp.entry_id = e.id) as tipos,
       (select string_agg(coalesce(l.role, 'cuenta') || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                          ' · ' order by l.line_no) from public.journal_lines l where l.entry_id = e.id) as lineas
  from public.journal_entries e where e.status = 'draft' order by e.entry_date, e.family;

-- 3) Si se aprueban: cómo quedan el inventario y el costo de octubre.
select '3) aprobar' as caso, public.acct_approve_entries(jsonb_build_object('ids',
  (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')))->>'approved' as aprobados;
select '3) saldos al 31-oct' as caso,
       public.acct_role_balance(le.id, 'food_inventory', date '2026-10-31') as inventario_1_1_06,
       public.acct_role_movement(le.id, 'cost_of_sales_food', date '2026-10-01', date '2026-10-31') as costo_oct_5_1_01,
       public.acct_role_movement(le.id, 'service_losses', date '2026-10-01', date '2026-10-31') as perdidas_oct_5_3_05
  from public.legal_entities le limit 1;
-- Las compras ya aprobadas siguen con su método (el primero que se aprobó).
select '3b) compras de octubre por método guardado' as caso, sp.state->>'method' as metodo, count(*)
  from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
 where sp.source_type = 'purchase' and e.entry_date between '2026-10-01' and '2026-10-31'
 group by 2;
