-- =====================================================================
-- R6b-2 · Gastos y compras se anulan; competidores y consultas se
-- archivan · pruebas como postgres (CI; migración 20261016110000). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) Por la API nadie borra gastos, compras, competidores ni consultas, ni
--    cambia gastos o compras (tampoco el dueño): 42501. Un gasto creado
--    por la API nace vigente aunque mande «anulado».
-- 2) end_expense cierra el último día: lo anterior sigue contando y no va
--    antes del inicio.
-- 3) void_expense: con motivo; el gasto vale 0 en Finanzas (finance_pnl);
--    no se anula dos veces ni se cambia anulado; queda en la bitácora.
-- 4) void_purchase: devuelve el stock como compra en negativo (no es
--    ajuste ni costo, F-51), sale de daily_points y de lo del hogar, la
--    contabilidad la trata como borrada y queda en la bitácora. Desde D58,
--    al precio de la compra: el promedio vuelve al de antes.
-- 4b) D58 (F-316): anular deshace el aporte de la compra al costo promedio
--    (el caso de la fila, «ya se usó una parte» con el piso 0, sin stock que
--    quede, una compra a 0) y las demás salidas siguen al promedio.
-- 5) Un competidor archivado deja de seguirse (fecha de la base) y de verse
--    en el tablero; restaurarlo no lo reactiva solo.
-- 6) Una consulta guardada se archiva y se restaura; su nombre sigue
--    ocupado y el aviso dice dónde está.
-- 7) Una compra ya aprobada en los libros y luego anulada se revierte,
--    como una borrada.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'anular-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

-- 1) La API no borra ni cambia
begin;
create temp table t_an (owner uuid, expense uuid, purchase uuid, competitor uuid, query uuid);
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_r     jsonb;
  v_comp  uuid;
  v_query uuid;
  v_exp   uuid;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  insert into public.expenses (scope, name, amount) values ('restaurante', 'PRUEBA gasto anular', 10)
  returning id into v_exp;
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA compra anular', 'quantity', 1,
           'unit', 'kg', 'unit_price', 1, 'scope', 'hogar'), false);
  insert into public.competitors (name, platform, handle) values ('PRUEBA competidor', 'instagram', 'prueba_anular')
  returning id into v_comp;
  v_query := (public.mkt_save_query('PRUEBA consulta anular', '2025-09-01', '2025-09-30',
                array['weekday'], array['orders'], '{}'::jsonb))->>'id';
  insert into t_an values (v_owner, v_exp, (v_r->>'purchase_id')::uuid, v_comp, v_query);
end $$;
grant select on t_an to authenticated;
select set_config('request.jwt.claims',
  jsonb_build_object('sub', owner, 'role', 'authenticated')::text, true) from t_an;
set local role authenticated;
do $$
declare
  v_sql  text;
  v_id   uuid;
begin
  foreach v_sql in array array[
    'delete from public.expenses where id = (select expense from t_an)',
    'update public.expenses set amount = 1 where id = (select expense from t_an)',
    'delete from public.purchases where id = (select purchase from t_an)',
    'update public.purchases set quantity = 9 where id = (select purchase from t_an)',
    'insert into public.purchases (item_name, quantity, unit, unit_price, scope) values (''PRUEBA directa'', 1, ''kg'', 1, ''hogar'')',
    'delete from public.competitors where id = (select competitor from t_an)',
    'delete from public.mkt_saved_queries where id = (select query from t_an)',
    'select public.delete_purchase((select purchase from t_an))'
  ] loop
    begin
      execute v_sql;
      raise exception '1) debía dar 42501: %', v_sql;
    exception when insufficient_privilege then
      null;
    end;
  end loop;
  insert into public.expenses (scope, name, amount, voided_at, void_reason)
  values ('restaurante', 'PRUEBA nace anulado', 5, '2000-01-01', 'por la API')
  returning id into v_id;
  if (select voided_at from public.expenses where id = v_id) is not null then
    raise exception '1) un gasto creado por la API nace vigente';
  end if;
  raise notice '1) por la API nadie borra ni cambia gastos, compras, competidores ni consultas (42501); un gasto nace vigente · ok';
end $$;
reset role;
rollback;

-- 2) a 6)
begin;
do $$
declare
  v_owner   uuid := pg_temp.mk_owner();
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_month   date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_exp     uuid;
  v_once    uuid;
  v_item    uuid;
  v_pur     uuid;
  v_home    uuid;
  v_comp    uuid;
  v_q       uuid;
  v_r       jsonb;
  v_before  numeric;
  v_after   numeric;
  v_adj     numeric;
  v_n       int;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- 2) Terminar un gasto
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA gasto mensual', 300, 'mensual', (v_month - interval '2 months')::date)
  returning id into v_exp;
  v_r := public.end_expense(v_exp, (v_month - interval '3 months')::date);
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception '2) el último día no va antes del inicio: %', v_r;
  end if;
  v_r := public.end_expense(v_exp, v_month - 1);
  if v_r->>'ok' <> 'true'
     or public.expense_amount_between(v_exp, v_month, v_today) <> 0
     or public.expense_amount_between(v_exp, (v_month - interval '1 month')::date, v_month - 1) <> 300
     or not exists (select 1 from public.audit_log where action = 'expenses.ended' and target_id = v_exp::text) then
    raise exception '2) terminar deja el pasado y corta lo que sigue: %', v_r;
  end if;
  raise notice '2) terminar un gasto: lo anterior sigue contando, lo que sigue no · ok';

  -- 3) Anular un gasto
  insert into public.expenses (scope, name, amount, frequency, start_date)
  values ('restaurante', 'PRUEBA gasto único', 77, 'unico', v_today)
  returning id into v_once;
  v_before := (public.finance_pnl(v_month, v_today)->'months'->-1->>'expenses_total')::numeric;
  v_r := public.void_expense(v_once, 'no');
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception '3) el motivo es obligatorio: %', v_r;
  end if;
  v_r := public.void_expense(v_once, 'Lo registré dos veces');
  v_after := (public.finance_pnl(v_month, v_today)->'months'->-1->>'expenses_total')::numeric;
  if v_r->>'ok' <> 'true' or v_before - v_after <> 77
     or public.expense_amount_between(v_once, v_today, v_today) <> 0
     or (select void_reason from public.expenses where id = v_once) <> 'Lo registré dos veces'
     or not exists (select 1 from public.audit_log where action = 'expenses.voided' and target_id = v_once::text) then
    raise exception '3) anular saca el gasto de Finanzas: % (antes %, después %)', v_r, v_before, v_after;
  end if;
  if (public.void_expense(v_once, 'otra vez'))->>'error' is distinct from 'invalid_state'
     or (public.end_expense(v_once, v_today))->>'error' is distinct from 'invalid_state' then
    raise exception '3) un gasto anulado no se anula dos veces ni se cambia';
  end if;
  raise notice '3) anular un gasto: con motivo, sale de Finanzas y queda en la bitácora · ok';

  -- 4) Anular una compra
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA insumo anular', 'kg', 5, 1)
  returning id into v_item;
  v_before := coalesce((select purchases from public.daily_points(v_today, v_today)), 0);
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA insumo anular', 'inventory_item_id', v_item,
           'quantity', 3, 'unit', 'kg', 'unit_price', 2, 'scope', 'restaurante'), true);
  v_pur := (v_r->>'purchase_id')::uuid;
  v_adj := (public.finance_pnl(v_month, v_today)->'months'->-1->>'adjustments')::numeric;
  if (select quantity from public.inventory_items where id = v_item) <> 8
     or coalesce((select purchases from public.daily_points(v_today, v_today)), 0) <> v_before + 6 then
    raise exception '4) la compra suma al stock y a daily_points';
  end if;
  v_r := public.void_purchase(v_pur, '');
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception '4) el motivo es obligatorio: %', v_r;
  end if;
  v_r := public.void_purchase(v_pur, 'Compra duplicada');
  if v_r->>'ok' <> 'true' or (v_r->>'stock_adjusted')::boolean is not true
     or (select quantity from public.inventory_items where id = v_item) <> 5
     or coalesce((select purchases from public.daily_points(v_today, v_today)), 0) <> v_before
     or (select voided_at from public.purchases where id = v_pur) is null then
    raise exception '4) anular devuelve el stock y sale de daily_points: %', v_r;
  end if;
  select count(*) into v_n from public.inventory_movements
   where purchase_id = v_pur and kind = 'compra' and quantity = -3 and reason like 'Compra anulada:%';
  if v_n <> 1 or exists (select 1 from public.inventory_movements where purchase_id = v_pur and kind = 'ajuste')
     or (public.finance_pnl(v_month, v_today)->'months'->-1->>'adjustments')::numeric <> v_adj then
    raise exception '4) el stock vuelve como compra en negativo, no como ajuste (F-51)';
  end if;
  -- D58 (F-316): 5 a 1,00 + 3 a 2,00 dan 1,375; anulada la compra vuelve a
  -- 1,000, y la salida va al precio de la compra.
  if (select avg_cost from public.inventory_items where id = v_item) <> 1
     or not exists (select 1 from public.inventory_movements
                     where purchase_id = v_pur and kind = 'compra' and quantity = -3
                       and unit_cost = 2 and total_cost = -6 and avg_cost_after = 1) then
    raise exception '4) D58: anular la compra debía volver el promedio a 1,000 (salida a 2,00, −6,00)';
  end if;
  if public.acct_purchase_target(v_pur) is not null
     or (public.void_purchase(v_pur, 'otra vez'))->>'error' is distinct from 'invalid_state'
     or not exists (select 1 from public.audit_log where action = 'purchases.voided' and target_id = v_pur::text) then
    raise exception '4) anulada: la contabilidad la trata como borrada, no se anula dos veces y queda en la bitácora';
  end if;
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA hogar anular', 'quantity', 2,
           'unit', 'kg', 'unit_price', 5, 'scope', 'hogar'), true);
  v_home := (v_r->>'purchase_id')::uuid;
  v_before := coalesce((select total from public.household_purchase_totals(v_today, v_today)), 0);
  v_r := public.void_purchase(v_home, 'Era del restaurante');
  if v_r->>'ok' <> 'true' or (v_r->>'stock_adjusted')::boolean
     or coalesce((select total from public.household_purchase_totals(v_today, v_today)), 0) <> v_before - 10 then
    raise exception '4) anular una compra del hogar no toca el stock y sale de sus totales: %', v_r;
  end if;
  raise notice '4) anular una compra: el stock vuelve como compra en negativo, sale de Finanzas y queda en la bitácora · ok';

  -- 5) Archivar un competidor
  insert into public.competitors (name, platform, handle) values ('PRUEBA competidor', 'instagram', 'prueba_archivo')
  returning id into v_comp;
  insert into public.competitor_posts (competitor_id, url, post_type, published_at, likes)
  values (v_comp, 'https://www.instagram.com/p/prueba-archivo/', 'video_corto', now() - interval '1 day', 10);
  update public.competitors set archived_at = '2000-01-01' where id = v_comp;
  if (select active from public.competitors where id = v_comp)
     or (select archived_at from public.competitors where id = v_comp) < now() - interval '1 minute'
     or (public.collector_targets('instagram')->'accounts') @> jsonb_build_array(jsonb_build_object('id', v_comp))
     or exists (select 1 from public.competitor_board_rows(v_today - 7, v_today) b where b.competitor_id = v_comp) then
    raise exception '5) archivado: inactivo, con la fecha de la base, fuera de la recolección y del tablero';
  end if;
  update public.competitors set archived_at = null where id = v_comp;
  if (select active from public.competitors where id = v_comp)
     or not exists (select 1 from public.competitor_posts where competitor_id = v_comp) then
    raise exception '5) restaurar no lo reactiva solo y sus publicaciones siguen';
  end if;
  raise notice '5) un competidor archivado deja de seguirse y de verse; sus publicaciones se guardan · ok';

  -- 6) Archivar una consulta guardada
  v_q := (public.mkt_save_query('PRUEBA consulta archivo', '2025-09-01', '2025-09-30',
           array['weekday'], array['orders'], '{}'::jsonb))->>'id';
  v_r := public.mkt_archive_query(v_q, true);
  if v_r->>'ok' <> 'true' or (select archived_at from public.mkt_saved_queries where id = v_q) is null then
    raise exception '6) archivar una consulta: %', v_r;
  end if;
  v_r := public.mkt_save_query('prueba CONSULTA archivo', '2025-09-01', '2025-09-30',
           array['weekday'], array['orders'], '{}'::jsonb);
  if v_r->>'error' is distinct from 'duplicate_name' or v_r->>'message' not like '%archivada%' then
    raise exception '6) el nombre de una archivada sigue ocupado y el aviso lo dice: %', v_r;
  end if;
  v_r := public.mkt_archive_query(v_q, false);
  if v_r->>'ok' <> 'true' or (select archived_at from public.mkt_saved_queries where id = v_q) is not null then
    raise exception '6) restaurar una consulta: %', v_r;
  end if;
  raise notice '6) una consulta se archiva y se restaura; su nombre sigue ocupado · ok';
end $$;
rollback;

-- 4b) D58 (F-316): anular una compra deshace también su aporte al costo
-- promedio, y las demás salidas siguen al promedio de siempre.
begin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_item  uuid;
  v_pur   uuid;
  v_r     jsonb;
  v_m     public.inventory_movements%rowtype;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- a) El caso de la fila: 10 a 1,00 + 10 a 30,00 (15,50) → anular → 1,00 y 10,00.
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA D58 fila', 'kg', 10, 1)
  returning id into v_item;
  v_r := public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D58 fila', 'inventory_item_id', v_item,
           'quantity', 10, 'unit', 'kg', 'unit_price', 30, 'scope', 'restaurante'), true);
  v_pur := (v_r->>'purchase_id')::uuid;
  if (select avg_cost from public.inventory_items where id = v_item) <> 15.5 then
    raise exception '4b) a: la compra a 30,00 debía dejar el promedio en 15,50';
  end if;
  v_r := public.void_purchase(v_pur, 'Precio mal escrito');
  select * into v_m from public.inventory_movements where purchase_id = v_pur and quantity < 0;
  if v_r->>'ok' <> 'true' or (v_r->>'stock_short')::boolean
     or (select quantity from public.inventory_items where id = v_item) <> 10
     or (select avg_cost from public.inventory_items where id = v_item) <> 1
     or (select round(quantity * avg_cost, 2) from public.inventory_items where id = v_item) <> 10
     or v_m.kind <> 'compra' or v_m.quantity <> -10 or v_m.unit_cost <> 30 or v_m.total_cost <> -300
     or v_m.avg_cost_after <> 1 then
    raise exception '4b) a: anulada la compra a 30,00, el promedio vuelve a 1,00 y el valor a 10,00: % %',
      v_r, row_to_json(v_m);
  end if;

  -- b) Ya se usó una parte (un ajuste de −5 al promedio inflado): saldo 5 y el piso 0.
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA D58 usada', 'kg', 10, 1)
  returning id into v_item;
  v_pur := (public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D58 usada', 'inventory_item_id', v_item,
             'quantity', 10, 'unit', 'kg', 'unit_price', 30, 'scope', 'restaurante'), true))->>'purchase_id';
  -- D90 (F-326): un ajuste que baja la cantidad lleva su motivo.
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'kind', 'ajuste', 'quantity', 15,
           'reason', 'PRUEBA se usó una parte'));
  if v_r->>'ok' <> 'true' or (select avg_cost from public.inventory_items where id = v_item) <> 15.5 then
    raise exception '4b) b: el ajuste a 15 debía salir al promedio (15,50): %', v_r;
  end if;
  v_r := public.void_purchase(v_pur, 'Precio mal escrito');
  if v_r->>'ok' <> 'true' or (v_r->>'stock_short')::boolean
     or (select quantity from public.inventory_items where id = v_item) <> 5
     or (select avg_cost from public.inventory_items where id = v_item) <> 0 then
    raise exception '4b) b: ya usada una parte, quedan 5 y el promedio no baja de 0: % %', v_r,
      (select row_to_json(i) from public.inventory_items i where i.id = v_item);
  end if;

  -- c) Se usó más de lo que queda: el stock queda en 0 y el promedio no cambia.
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA D58 sin saldo', 'kg', 0, 1)
  returning id into v_item;
  v_pur := (public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D58 sin saldo', 'inventory_item_id', v_item,
             'quantity', 4, 'unit', 'kg', 'unit_price', 30, 'scope', 'restaurante'), true))->>'purchase_id';
  -- D90 (F-326): un ajuste que baja la cantidad lleva su motivo.
  v_r := public.adjust_stock(jsonb_build_object('id', v_item, 'kind', 'ajuste', 'quantity', 3,
           'reason', 'PRUEBA se usó más'));
  v_r := public.void_purchase(v_pur, 'Precio mal escrito');
  if v_r->>'ok' <> 'true' or not (v_r->>'stock_short')::boolean
     or (select quantity from public.inventory_items where id = v_item) <> 0
     or (select avg_cost from public.inventory_items where id = v_item) <> 30 then
    raise exception '4b) c: sin stock que quede, el promedio no cambia: % %', v_r,
      (select row_to_json(i) from public.inventory_items i where i.id = v_item);
  end if;

  -- d) Una compra a 0 no movió el promedio al entrar: anularla tampoco.
  insert into public.inventory_items (name, unit, quantity, avg_cost) values ('PRUEBA D58 a cero', 'kg', 10, 1)
  returning id into v_item;
  v_pur := (public.register_purchase(jsonb_build_object('item_name', 'PRUEBA D58 a cero', 'inventory_item_id', v_item,
             'quantity', 10, 'unit', 'kg', 'unit_price', 0, 'scope', 'restaurante'), true))->>'purchase_id';
  v_r := public.void_purchase(v_pur, 'Regalo del proveedor');
  select * into v_m from public.inventory_movements where purchase_id = v_pur and quantity < 0;
  if v_r->>'ok' <> 'true'
     or (select quantity from public.inventory_items where id = v_item) <> 10
     or (select avg_cost from public.inventory_items where id = v_item) <> 1
     or v_m.unit_cost <> 1 or v_m.total_cost <> -10 then
    raise exception '4b) d: anular una compra a 0 no mueve el promedio: % %', v_r, row_to_json(v_m);
  end if;

  -- e) Las demás salidas siguen al promedio aunque traigan un costo.
  v_r := public.inventory_apply(v_item, 'merma', -1, 99, null, null, 'PRUEBA D58 merma', now());
  if v_r->>'ok' <> 'true' or (v_r->>'unit_cost')::numeric <> 1
     or (select avg_cost from public.inventory_items where id = v_item) <> 1 then
    raise exception '4b) e: una merma sale al promedio, no al costo que llegue: %', v_r;
  end if;
  raise notice '4b) anular una compra deshace su aporte al promedio (piso 0; sin saldo, y a 0, no lo mueve) · ok';
end $$;
rollback;

-- 7) Una compra ya aprobada en los libros y luego anulada se revierte
-- (como una borrada): sin los datos del día, como verificar-contabilidad.
begin;
set local session_replication_role = replica;
delete from public.order_delivery;
delete from public.order_events;
delete from public.order_items;
delete from public.orders;
delete from public.cash_movements;
delete from public.cash_sessions;
delete from public.purchases;
delete from public.expenses;
delete from public.inventory_movements;
-- También los libros y las reservas: con meses sembrados (B5), los asientos
-- aprobados de lo que se acaba de vaciar se revertirían y llenarían la
-- primera tanda de acct_generate antes de llegar a la compra de la prueba.
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
delete from public.reservation_payments;
delete from public.reservation_accounts;
delete from public.reservations;
set local session_replication_role = origin;
do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_p     uuid;
  v_r     jsonb;
  v_rev   uuid;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  -- El método periódico, como en la base de la CI: la base local puede tener
  -- el perpetuo que deja el sembrador de B5 («Una base que dura», docs/08).
  update public.accounting_settings set start_date = date '2025-03-01', inventory_method = 'periodic'
   where tenant_id = public.current_tenant_id();
  insert into public.purchases (item_name, quantity, unit, unit_price, purchased_at, scope)
  values ('PRUEBA compra contabilizada', 2, 'unidad', 10,
          (date '2025-03-13' + time '10:00') at time zone 'America/Guayaquil', 'restaurante')
  returning id into v_p;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  v_r := public.acct_approve_entries(jsonb_build_object('ids',
           (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')));
  if not exists (select 1 from public.journal_source_postings sp
                   join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
                  where sp.source_type = 'purchase' and sp.source_id = v_p::text) then
    raise exception '7) la compra debía quedar aprobada en los libros: %', v_r;
  end if;
  v_r := public.void_purchase(v_p, 'Compra de prueba anulada');
  v_r := public.acct_generate(jsonb_build_object('from', v_today, 'to', v_today));
  select sp.entry_id into v_rev from public.journal_source_postings sp
    join public.journal_entries e on e.id = sp.entry_id and e.status = 'draft'
   where sp.source_type = 'purchase' and sp.source_id = v_p::text;
  if v_rev is null
     or (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l
          where l.entry_id = v_rev and l.role = 'purchases_clearing') <> 20 then
    raise exception '7) anulada, la compra se revierte en los libros: %', v_r;
  end if;
  raise notice '7) una compra aprobada en los libros y luego anulada se revierte · ok';
end $$;
rollback;
