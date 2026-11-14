-- =====================================================================
-- Sembrador · contabilidad (B5 del plan de cierre; docs/43 §6, docs/36) ·
-- pruebas como postgres. Siembra el rango corto (del 24-feb al 8-abr de
-- 2025, con los libros desde el 1-feb y sin activos) con
-- sembrar-operacion.sql en una transacción que se deshace, y comprueba lo
-- que el dueño mira en Contabilidad:
-- 1) los meses cerrados en orden, sin borradores y numerados sin huecos (la
--    apertura primero);
-- 2) cada asiento cuadra (partida doble);
-- 3) nada en las cuentas «por clasificar» y, sin nóminas sembradas, ningún
--    gasto de personal (D103, F-285: los sueldos no van como gasto fijo);
-- 4) la Caja de los libros es lo contado en el último turno del mes;
-- 5) ventas + IVA de los libros = lo cobrado en el mes (con el centavo de
--    redondeo a su cuenta);
-- 6) generar otra vez no cambia nada;
-- 7) F-79: un mes con más de 150 orígenes cierra;
-- 8) la apertura;
-- 9) los pagos de cada semana dejan en cero el efectivo por depositar, las
--    compras por conciliar y las tarjetas por cobrar, y los motorizados y los
--    gastos fijos quedan pagados.
-- =====================================================================
\set ON_ERROR_STOP on
\ir sembrar-operacion.sql

begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-02-24', 'hasta', '2025-04-08', 'semilla', 'suite-libros',
  'actor', :'actor', 'escala', 0.35, 'libros', true, 'activos', false)) is not null as sembrado;
select pg_temp.sem_modules_on();
select pg_temp.sem_as(:'actor');

-- 1) Meses cerrados y numerados
do $$
begin
  if (select coalesce(string_agg(to_char(period, 'MM'), ',' order by period), '')
        from public.accounting_periods where tenant_id = public.current_tenant_id() and status = 'closed') <> '02,03,04' then
    raise exception 'FALLA §1a: febrero, marzo y abril de 2025 quedan cerrados';
  end if;
  if exists (select 1 from public.journal_entries where tenant_id = public.current_tenant_id() and status <> 'posted') then
    raise exception 'FALLA §1b: no quedan borradores';
  end if;
  if exists (select 1 from (select count(*) as n, min(number) as lo, max(number) as hi, count(distinct number) as d
                              from public.journal_entries where tenant_id = public.current_tenant_id()
                               and fiscal_year = 2025) x
              where x.lo <> 1 or x.hi <> x.n or x.d <> x.n)
     or (select number from public.journal_entries where tenant_id = public.current_tenant_id() and family = 'opening') <> 1 then
    raise exception 'FALLA §1c: los asientos del ejercicio van del 1 al último sin huecos, con la apertura primero';
  end if;
  raise notice 'OK §1: % asientos en tres meses cerrados', (select count(*) from public.journal_entries
                                                             where tenant_id = public.current_tenant_id());
end $$;

-- 2) Partida doble
do $$
begin
  if exists (select 1 from public.journal_entries e
              where e.tenant_id = public.current_tenant_id()
                and ((select count(*) from public.journal_lines l where l.entry_id = e.id) < 2
                     or (select sum(l.debit) - sum(l.credit) from public.journal_lines l where l.entry_id = e.id) <> 0)) then
    raise exception 'FALLA §2: cada asiento tiene al menos dos líneas y el debe es igual al haber';
  end if;
  raise notice 'OK §2: debe = haber en cada asiento';
end $$;

-- 3) Nada por clasificar; 4) Caja = lo contado (más el efectivo del turno
-- que sigue abierto a la medianoche del fin de mes: el viernes 28 de
-- febrero cierra el 1 de marzo a las 02:00)
do $$
declare
  v_m     text;
  v_r     jsonb;
  v_end   timestamptz;
  v_cash  numeric;
begin
  foreach v_m in array array['2025-02', '2025-03', '2025-04'] loop
    v_r := public.acct_reconciliation(jsonb_build_object('month', v_m));
    v_end := ((v_m || '-01')::date + interval '1 month')::timestamp at time zone 'America/Guayaquil';
    v_cash := (select c.counted_cash from public.cash_sessions c join sem_shift t on t.id = c.id
                where c.closed_at < v_end order by c.closed_at desc limit 1)
            + coalesce((select sum(o.total - public.order_advance_applied(o.id)) from public.orders o
                          join public.cash_sessions c on c.id = o.cash_session_id
                         where c.id in (select id from sem_shift) and c.opened_at < v_end and c.closed_at >= v_end
                           and o.payment_status = 'pagada' and o.paid_at < v_end), 0)
            + coalesce((select sum(case when m.kind = 'in' then m.amount else -m.amount end) from public.cash_movements m
                          join public.cash_sessions c on c.id = m.session_id
                         where c.id in (select id from sem_shift) and c.opened_at < v_end and c.closed_at >= v_end
                           and m.created_at < v_end), 0);
    if v_r->>'ok' is distinct from 'true' or (v_r->>'drafts')::int <> 0
       or (v_r->'suspense'->>'cash_unclassified')::numeric <> 0
       or (v_r->'suspense'->>'expense_unclassified')::numeric <> 0
       or (v_r->'suspense'->>'unidentified_receipts')::numeric <> 0 then
      raise exception 'FALLA §3 (%): sin borradores ni saldo en las cuentas «por clasificar»: %', v_m, v_r;
    end if;
    -- D103 (F-285): el sembrador no siembra nóminas y los sueldos no van como
    -- gasto fijo: ningún gasto de personal en los libros (antes, 2 100,00 en
    -- 5.2.01 cada mes, frente a una nómina de 0).
    if (v_r->'payroll'->>'books')::numeric <> 0 or (v_r->'payroll'->>'other_books')::numeric <> 0
       or (v_r->'payroll'->>'employer_cost')::numeric <> 0 then
      raise exception 'FALLA §3b (%): sin nóminas sembradas, los libros no tienen gastos de personal: %', v_m, v_r->'payroll';
    end if;
    if (v_r->'cash'->>'books')::numeric <> v_cash then
      raise exception 'FALLA §4 (%): la Caja de los libros (%) es lo contado en el último turno (%) más lo cobrado en efectivo del turno abierto (%)',
        v_m, v_r->'cash'->>'books', v_r->'cash'->>'counted_total', v_cash;
    end if;
    -- A los motorizados se les paga al cerrar cada turno: al fin de mes solo
    -- se les debe lo del turno que sigue abierto.
    if (v_r->'drivers'->>'unpaid')::numeric <> 0
       or (v_r->'drivers'->>'payable')::numeric
          <> coalesce((select sum(d.driver_cost) from public.order_delivery d join sem_order s on s.id = d.order_id
                        where d.dispatched_at < v_end and d.driver_paid_at >= v_end), 0) then
      raise exception 'FALLA §9a (%): a los motorizados se les paga cada noche: %', v_m, v_r->'drivers';
    end if;
  end loop;
  raise notice 'OK §3, §4: sin «por clasificar» y la Caja es lo contado (%)', v_r->'cash'->>'books';
end $$;

-- 5) Ventas + IVA = lo cobrado
do $$
declare
  v_m      date;
  v_end    date;
  v_entity uuid := pg_temp.sem_uuid('entity');
  v_books  numeric;
  v_paid   numeric;
begin
  foreach v_m in array array[date '2025-02-01', date '2025-03-01', date '2025-04-01'] loop
    v_end := (v_m + interval '1 month')::date - 1;
    v_books := -(public.acct_role_movement(v_entity, 'sales_revenue_taxed', v_m, v_end)
                 + public.acct_role_movement(v_entity, 'sales_revenue_zero', v_m, v_end)
                 + public.acct_role_movement(v_entity, 'sales_revenue_exempt', v_m, v_end)
                 + public.acct_role_movement(v_entity, 'delivery_revenue', v_m, v_end)
                 + public.acct_role_movement(v_entity, 'vat_payable', v_m, v_end))
               - public.acct_role_movement(v_entity, 'rounding_differences', v_m, v_end);
    select coalesce(sum(o.total), 0) into v_paid
      from public.orders o join sem_order s on s.id = o.id
     where o.payment_status = 'pagada' and pg_temp.sem_local(o.paid_at) between v_m and v_end;
    if v_books <> v_paid then
      raise exception 'FALLA §5 (%): ventas + IVA − redondeo en los libros (%) = lo cobrado en el mes (%)',
        to_char(v_m, 'MM/YYYY'), v_books, v_paid;
    end if;
  end loop;
  raise notice 'OK §5: ventas + IVA = lo cobrado, mes a mes';
end $$;

-- 6) Generar otra vez no cambia nada
do $$
declare
  v_r      jsonb;
  v_after  text;
  v_synced int := 0;
begin
  loop
    v_r := public.acct_generate(jsonb_build_object('from', '2025-02-01', 'to', '2025-04-30', 'after', v_after));
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA §6: generar otra vez: %', v_r;
    end if;
    v_synced := v_synced + (v_r->>'synced')::int;
    v_after := v_r->>'next';
    exit when v_after is null;
  end loop;
  if v_synced <> 0 or exists (select 1 from public.journal_entries where tenant_id = public.current_tenant_id()
                                and status = 'draft') then
    raise exception 'FALLA §6: generar otra vez no deja borradores nuevos (pasó %)', v_synced;
  end if;
  raise notice 'OK §6: generar dos veces deja lo mismo';
end $$;

-- 7) F-79: marzo tiene más de 150 orígenes y cerró
do $$
declare
  v_n int := (select count(distinct (source_type, source_id)) from public.journal_source_postings
               where tenant_id = public.current_tenant_id() and effective_date between '2025-03-01' and '2025-03-31');
begin
  if v_n <= 150 or not public.acct_period_closed(pg_temp.sem_uuid('entity'), date '2025-03-15') then
    raise exception 'FALLA §7: marzo, con % orígenes (más de una tanda de 150), cierra', v_n;
  end if;
  raise notice 'OK §7: marzo cerró con % orígenes (F-79)', v_n;
end $$;

-- 8) La apertura; 9) los pagos de la semana y del mes
do $$
declare
  v_entity uuid := pg_temp.sem_uuid('entity');
  v_open   uuid := (select id from public.journal_entries where tenant_id = public.current_tenant_id() and family = 'opening');
begin
  if (select entry_date from public.journal_entries where id = v_open) <> date '2025-02-01'
     or pg_temp.sem_acct_role('cash_on_hand') not in (select account_id from public.journal_lines where entry_id = v_open and debit = 50)
     or (select sum(debit) from public.journal_lines where entry_id = v_open) <> 12050 then
    raise exception 'FALLA §8: la apertura del 1 de febrero lleva el fondo de la caja (50) y el banco (12 000)';
  end if;
  if public.acct_role_balance(v_entity, 'cash_in_transit', date '2025-04-06') <> 0
     or public.acct_role_balance(v_entity, 'purchases_clearing', date '2025-04-06') <> 0
     or public.acct_role_balance(v_entity, 'card_receivables', date '2025-04-06') <> 0 then
    raise exception 'FALLA §9b: el domingo 6 de abril no queda efectivo por depositar, compras por pagar ni tarjetas por cobrar (% / % / %)',
      public.acct_role_balance(v_entity, 'cash_in_transit', date '2025-04-06'),
      public.acct_role_balance(v_entity, 'purchases_clearing', date '2025-04-06'),
      public.acct_role_balance(v_entity, 'card_receivables', date '2025-04-06');
  end if;
  if public.acct_role_balance(v_entity, 'expenses_payable', date '2025-04-05') <> 0 then
    raise exception 'FALLA §9c: el 5 de abril se pagaron los gastos fijos de marzo (queda %)',
      public.acct_role_balance(v_entity, 'expenses_payable', date '2025-04-05');
  end if;
  raise notice 'OK §8, §9: apertura y pagos';
end $$;
rollback;
