-- =====================================================================
-- Sembrador · activos fijos (B5 del plan de cierre; docs/43 §6, docs/37) ·
-- pruebas como postgres. Siembra el rango corto (del 24-feb al 8-abr de
-- 2025, con Activos y los libros desde el 1-feb) con sembrar-operacion.sql
-- en una transacción que se deshace, y comprueba lo que el dueño mira en
-- Activos:
-- 1) los meses cierran en orden, sin saltos, desde el primer mes del
--    sistema;
-- 2) la apertura de cada bien = lo de su calendario antes de ese mes
--    (asset_balances = asset_schedule);
-- 3) la freidora, registrada con el primer mes cerrado, se pone al día al
--    cerrar el segundo (dos meses de un golpe);
-- 4) la baja del POS congela sus cifras y deja de depreciar;
-- 5) el terreno no deprecia, la licuadora de 2022 ya terminó y la
--    camioneta pasa del tope deducible (diferencia permanente);
-- 6) en los libros, «Depreciación de MM/AAAA» el último día del mes por la
--    suma de su mes, y la baja el día de la baja; la apertura lleva los
--    bienes y su depreciación acumulada.
-- =====================================================================
\set ON_ERROR_STOP on
\ir sembrar-operacion.sql

begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-02-24', 'hasta', '2025-04-08', 'semilla', 'suite-activos',
  'actor', :'actor', 'escala', 0.2, 'libros', true, 'activos', true)) is not null as sembrado;
select pg_temp.sem_modules_on();
select pg_temp.sem_as(:'actor');

-- 1) Meses en orden
do $$
begin
  if (select start_period from public.asset_settings where tenant_id = public.current_tenant_id()) <> date '2025-02-01'
     or (select string_agg(to_char(period, 'MM'), ',' order by period) from public.depreciation_periods
          where tenant_id = public.current_tenant_id()) <> '02,03,04' then
    raise exception 'FALLA §1: el primer mes es febrero de 2025 y cierran febrero, marzo y abril, en orden';
  end if;
  raise notice 'OK §1: meses cerrados en orden';
end $$;

-- 2) La apertura de cada bien es su calendario antes del primer mes
do $$
begin
  if exists (select 1 from public.fixed_assets a join public.asset_balances(null) b on b.asset_id = a.id
              where a.notes like pg_temp.sem_note() || '%'
                and b.opening_book <> coalesce((select sum(s.book_amount) from public.asset_schedule(a.id) s
                                                 where s.period < date '2025-02-01'), 0)) then
    raise exception 'FALLA §2: la apertura de cada bien es lo de su calendario antes del primer mes del sistema';
  end if;
  if (select count(*) from public.fixed_assets where notes like pg_temp.sem_note() || '%') <> 7 then
    raise exception 'FALLA §2: siete bienes de prueba';
  end if;
  raise notice 'OK §2: apertura = calendario anterior';
end $$;

-- 3) La freidora se pone al día al cerrar marzo
do $$
declare
  v_id uuid := (pg_temp.sem_v('activos_ids')->>'freidora')::uuid;
begin
  if (select string_agg(to_char(l.schedule_period, 'MM'), ',' order by l.schedule_period)
        from public.asset_depreciation_lines l join public.depreciation_periods p on p.id = l.period_id
       where l.asset_id = v_id and p.period = date '2025-03-01') <> '02,03'
     or exists (select 1 from public.asset_depreciation_lines l join public.depreciation_periods p on p.id = l.period_id
                 where l.asset_id = v_id and p.period = date '2025-02-01') then
    raise exception 'FALLA §3: la freidora (llegó el 1 de febrero, registrada en marzo) pone al día febrero y marzo al cerrar marzo';
  end if;
  raise notice 'OK §3: la freidora se puso al día';
end $$;

-- 4) La baja del POS
do $$
declare
  v_a public.fixed_assets%rowtype;
  v_d public.asset_disposals%rowtype;
begin
  select * into v_a from public.fixed_assets where id = (pg_temp.sem_v('activos_ids')->>'pos')::uuid;
  select * into v_d from public.asset_disposals where asset_id = v_a.id;
  if v_a.status <> 'disposed' or v_a.disposed_on <> (pg_temp.sem_v('baja') #>> '{}')::date
     or v_d.book_value <> v_d.cost - v_d.book_accumulated or v_d.book_gain_loss <> v_d.sale_price - v_d.book_value
     or v_d.book_accumulated <> (select b.book_accumulated from public.asset_balances(null) b where b.asset_id = v_a.id)
     or exists (select 1 from public.asset_depreciation_lines l join public.depreciation_periods p on p.id = l.period_id
                 where l.asset_id = v_a.id and p.period >= date_trunc('month', v_a.disposed_on)::date) then
    raise exception 'FALLA §4: la baja del POS congela su valor (costo − acumulada), su ganancia o pérdida y deja de depreciar';
  end if;
  raise notice 'OK §4: baja del POS el % (valor en libros %, resultado %)', v_a.disposed_on, v_d.book_value, v_d.book_gain_loss;
end $$;

-- 5) Terreno, licuadora y camioneta
do $$
declare
  v_ids jsonb := pg_temp.sem_v('activos_ids');
begin
  if exists (select 1 from public.asset_depreciation_lines where asset_id = (v_ids->>'terreno')::uuid and book_amount <> 0)
     or exists (select 1 from public.asset_depreciation_lines where asset_id = (v_ids->>'licuadora')::uuid and book_amount <> 0) then
    raise exception 'FALLA §5a: el terreno no deprecia y la licuadora de 2022 ya terminó su vida útil';
  end if;
  if not exists (select 1 from public.asset_depreciation_lines
                  where asset_id = (v_ids->>'camioneta')::uuid and permanent_difference > 0
                    and deductible_amount < book_amount) then
    raise exception 'FALLA §5b: la camioneta pasa del tope: una parte de su depreciación no es deducible';
  end if;
  raise notice 'OK §5: terreno, licuadora y camioneta';
end $$;

-- 6) En los libros
do $$
declare
  v_p record;
  v_e uuid;
begin
  for v_p in select * from public.depreciation_periods where tenant_id = public.current_tenant_id() order by period loop
    select sp.entry_id into v_e from public.journal_source_postings sp
     where sp.source_type = 'depreciation_period' and sp.source_id = v_p.id::text order by sp.revision desc limit 1;
    if v_e is null
       or (select entry_date from public.journal_entries where id = v_e) <> (v_p.period + interval '1 month')::date - 1
       or (select sum(l.debit) from public.journal_lines l
            where l.entry_id = v_e and l.account_id = pg_temp.sem_acct_role('depreciation_expense'))
          <> (select sum(d.book_amount) from public.asset_depreciation_lines d where d.period_id = v_p.id) then
      raise exception 'FALLA §6a: la depreciación de % va a los libros el último día del mes por la suma de sus líneas',
        to_char(v_p.period, 'MM/YYYY');
    end if;
  end loop;
  if not exists (select 1 from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
                  where sp.source_type = 'asset_event' and sp.source_id = 'disposal:' || (pg_temp.sem_v('activos_ids')->>'pos')
                    and e.entry_date = (pg_temp.sem_v('baja') #>> '{}')::date and e.status = 'posted') then
    raise exception 'FALLA §6b: la baja del POS va a los libros el día de la baja';
  end if;
  if (select sum(l.debit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
       where e.family = 'opening' and l.account_id = pg_temp.sem_acct_role('ppe_cost'))
     <> (select sum(cost) from public.fixed_assets where notes like pg_temp.sem_note() || '%'
          and available_for_use_on < date '2025-02-01')
     or (select sum(l.credit) from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
          where e.family = 'opening' and l.account_id = pg_temp.sem_acct_role('accumulated_depreciation'))
        <> (select sum(b.opening_book) from public.asset_balances(null) b join public.fixed_assets a on a.id = b.asset_id
             where a.notes like pg_temp.sem_note() || '%' and a.available_for_use_on < date '2025-02-01') then
    raise exception 'FALLA §6c: la apertura de los libros lleva el costo de los bienes y su depreciación acumulada';
  end if;
  raise notice 'OK §6: depreciación, baja y apertura en los libros';
end $$;
rollback;
