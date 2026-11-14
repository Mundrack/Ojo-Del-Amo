-- =====================================================================
-- Contabilidad · pruebas como postgres (CI, docs/36). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) G16a, el núcleo: la partida doble y sus guardas, la aprobación con
--    cuatro ojos (salvo el dueño), lo aprobado que no cambia ni como
--    postgres, los meses que cierran en orden con números sin huecos y se
--    reabren solo el último, lo «por clasificar» que no deja cerrar, la
--    reversión, el plan de cuentas y sus reglas, los reportes que cuadran y
--    quién lee qué (permiso, acuerdo de confidencialidad y módulo).
-- 2) G16b, la nómina: los casos de libro de G12 (777,27; 681,13; 556,94),
--    una salida y las utilidades. 3) Las ventas (17,00; 3,10; 12,50; el 8 %
--    de turismo; sin forma de pago; con factura autorizada). 4) Los cambios
--    después de aprobar. 5) Generar dos veces e simular. 6) El hogar.
-- 7) La caja (−1,50) y 10) los reportes. 8) Los gastos de octubre de 2026.
-- 9) El motorizado. Lote 1 «Contabilidad según la norma» (docs/09): 2f-2g)
--    las provisiones de la nómina contra su pasivo (D68) y su conciliación
--    (D69); en 3), 8) y 10), la reserva cancelada con anticipo, el gasto
--    anulado que se revierte y la conciliación de ventas (D69, D70); 11) el
--    método de inventario; 12) TRUNCATE; 13) el rol retirado (D70). Las
--    fechas de prueba van en 2025 (sin datos de la base) salvo la nómina,
--    que usa los meses de los casos de libro.
-- 14) F-360 (migración 20261029330000): un origen que falla por algo
--    imprevisto llega a la lista de errores y al cierre del mes con un texto
--    propio y su código, sin el texto de Postgres; un error propio (P0001),
--    tal cual. Era el 11) de la rama de Seguridad: el lote de Contabilidad,
--    que se integra antes, ya usaba del 11 al 13.
-- 15) D102 (F-281, F-282; migración 20261030160000): el ejercicio se cierra
--    completo y en orden: la nómina y las salidas del mes antes de cerrarlo;
--    en diciembre, las utilidades y el cierre del ejercicio, que se rearma
--    como complemento si después se aprobó algo más; y el aviso del asiento
--    que nace el primer día abierto porque su mes ya cerró.
-- 16) D104 (F-286; migración 20261030165000): la depreciación en su propio
--    grupo del plan (5.4.01 bajo 5.4) y no bajo «Gastos de personal».
-- 17) Lote 4 (p3; migración 20261103123000): al clasificar, lo que no tiene
--    cuenta va primero.
-- 18) D120 (migración 20261104150000): con el método perpetuo, solo la
--    compra que sumó al stock entra al inventario de los libros; la ligada
--    a un insumo sin sumar va al costo de alimentos, como en Finanzas.
-- 19) D121 (al integrar el lote 6): la compra de otra sucursal se asienta
--    en su sucursal y en su entidad (D117) y con la regla de D120.
-- =====================================================================
\set ON_ERROR_STOP on

-- Cada bloque empieza sin los libros ni las reservas de la base, dentro de su
-- transacción: la base local puede tener meses sembrados (B5), con meses
-- cerrados (lo de antes se iría al primer día abierto), asientos aprobados de
-- pedidos que el bloque vacía (se revertirían y llenarían la primera tanda) y
-- anticipos de reservas (dejan borradores en sus meses).
create or replace function pg_temp.sin_libros_ni_reservas() returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  delete from public.journal_lines;
  delete from public.journal_source_postings;
  delete from public.journal_source_accounts;
  delete from public.journal_entries;
  delete from public.journal_counters;
  delete from public.accounting_periods;
  update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
  delete from public.reservation_payments;
  delete from public.reservation_accounts;
  delete from public.reservations;
  set local session_replication_role = origin;
end $$;
-- La base local del dueño puede tener su emisor de pruebas en RIMPE (sus
-- ventas van al 0 %), los libros con el método perpetuo, meses sembrados
-- (B5) y, desde el 3-nov-2026, su sucursal en Quito y el módulo de caja
-- encendido. Los casos de libro de este archivo son del régimen general, con
-- el método periódico, sin libros previos, de una sucursal de la Sierra sin
-- feriados locales y con la caja apagada. F-365: con Quito, el 7 de diciembre
-- de 2026 (la Fundación de Quito trasladada) es feriado y el mesero de G12
-- costaba 822,68 en vez de 777,27; con la caja encendida, el disparador
-- orders_cash_session le pone a una venta en efectivo del dueño su propio
-- turno abierto (ninguno) en lugar del turno de la prueba, y la caja de 7)
-- daba 10,00 en vez de −1,50. Cada bloque deja todo eso como en la base de la
-- CI, dentro de su transacción, que se deshace («Una base que dura»,
-- docs/08; F-81), como ya hacen verificar-rrhh.sql con la sucursal y
-- verificar-quitar.sql con la caja; las aserciones no cambian. La región se
-- toca solo si cambió: sus disparadores de historial corren con cualquier
-- UPDATE de esa columna.
create or replace function pg_temp.regimen_de_la_ci() returns void language sql as $$
  update public.legal_entities set regime = null where regime is not null;
  update public.accounting_settings set inventory_method = 'periodic' where inventory_method <> 'periodic';
  update public.branches set holiday_canton = null where holiday_canton is not null;
  update public.branches set labor_region = 'sierra' where labor_region <> 'sierra';
  update public.module_switches set enabled = false where key = 'module_caja' and enabled;
  select pg_temp.sin_libros_ni_reservas();
$$;

-- Una sesión simulada (auth.uid() lee el «sub» de los claims).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'acct-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- Una persona del personal con un rol del sistema (y el acuerdo, si se pide).
create or replace function pg_temp.mk_member(p_system_key text, p_ced text, p_confidential boolean)
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'acct-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (tenant_id, user_id, full_name, cedula, email, status, must_change_password)
  values (public.current_tenant_id(), v_id, 'CI contabilidad', p_ced, 'acct-' || v_id || '@ci.test', 'active', false);
  insert into public.staff_roles (user_id, role_id)
  values (v_id, (select id from public.roles where system_key = p_system_key limit 1));
  if p_confidential then
    insert into public.confidentiality_agreements (tenant_id, user_id, version)
    values (public.current_tenant_id(), v_id,
            (select value #>> '{}' from public.app_settings where key = 'confidentiality_version'));
  end if;
  return v_id;
end $$;
create or replace function pg_temp.acct(p_code text)
returns uuid language sql as $$
  select id from public.ledger_accounts where tenant_id = public.current_tenant_id() and code = p_code;
$$;
-- Un asiento manual en borrador: [[cuenta, debe, haber], …].
create or replace function pg_temp.manual(p_date date, p_memo text, p_lines jsonb, p_family text default 'manual')
returns uuid language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.acct_save_manual_entry(jsonb_build_object('entry_date', p_date, 'memo', p_memo, 'family', p_family,
    'lines', (select jsonb_agg(jsonb_build_object('account_id', pg_temp.acct(l->>0), 'debit', (l->>1)::numeric,
                                                  'credit', (l->>2)::numeric))
                from jsonb_array_elements(p_lines) l)));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se guardó el asiento %: %', p_memo, v_r;
  end if;
  return (v_r->>'id')::uuid;
end $$;

-- Ayudantes de G16b (los de G16a ya existen en la sesión).
-- Enciende el módulo y pone el inicio de los libros (dentro de la transacción).
create or replace function pg_temp.books(p_start date)
returns void language sql as $$
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  update public.accounting_settings set start_date = p_start where tenant_id = public.current_tenant_id();
$$;
-- Un pedido cobrado: platos [[precio, cantidad], …], con su forma de pago,
-- su fecha (mediodía de Ecuador), el envío y el turno de caja si lo hay.
create or replace function pg_temp.sale(p_day date, p_method text, p_items jsonb, p_fee numeric default 0,
                                       p_session uuid default null, p_status text default 'entregado')
returns uuid language plpgsql as $$
declare
  v_id  uuid;
  v_at  timestamptz := (p_day + time '12:00') at time zone 'America/Guayaquil';
  v_sub numeric := (select sum((i->>0)::numeric * (i->>1)::numeric) from jsonb_array_elements(p_items) i);
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             delivery_fee, address, paid_at, created_at, branch_id, cash_session_id)
  values ('CI contabilidad', (case when p_fee > 0 then 'domicilio' else 'restaurante' end)::public.order_type, p_status::public.order_status,
          'pagada', p_method::public.payment_method, v_sub, v_sub + p_fee, p_fee,
          case when p_fee > 0 then 'CI' end, v_at, v_at,
          (select id from public.branches where is_default limit 1), p_session)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  select v_id, 'Plato CI', (i->>1)::int, (i->>0)::numeric, (i->>0)::numeric * (i->>1)::numeric
    from jsonb_array_elements(p_items) i;
  return v_id;
end $$;
-- El borrador que recibió un origen.
create or replace function pg_temp.draft_of(p_type text, p_id text)
returns uuid language sql as $$
  select sp.entry_id from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
   where sp.source_type = p_type and sp.source_id = p_id and e.status = 'draft' limit 1;
$$;
-- Las líneas de un asiento como texto: «rol D monto», «rol H monto» en orden.
create or replace function pg_temp.lines_of(p_entry uuid)
returns text language sql as $$
  select string_agg(coalesce(l.role, 'account:' || a.code) || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                    ' · ' order by l.line_no)
    from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id where l.entry_id = p_entry;
$$;
-- Cuánto hay de un rol en un asiento (debe menos haber).
create or replace function pg_temp.amt(p_entry uuid, p_role text)
returns numeric language sql as $$
  select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l where l.entry_id = p_entry and l.role = p_role;
$$;
-- Aprobar todos los borradores (como el dueño): devuelve cuántos.
create or replace function pg_temp.approve_all()
returns int language plpgsql as $$
declare v_r jsonb;
begin
  v_r := public.acct_approve_entries(jsonb_build_object('ids',
           (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.journal_entries where status = 'draft')));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'rejected') > 0 then
    raise exception 'no se aprobó todo: %', v_r;
  end if;
  return (v_r->>'approved')::int;
end $$;
-- Un turno de caja ya cerrado, con su diferencia (contado menos esperado).
create or replace function pg_temp.session(p_day date, p_float numeric, p_counted numeric, p_opened_by uuid)
returns uuid language plpgsql as $$
declare v_id uuid; v_at timestamptz := (p_day + time '09:00') at time zone 'America/Guayaquil';
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opened_at, opening_float, status,
                                    expected_cash, counted_cash, difference, closed_by, closed_at)
  values ((select id from public.cash_registers where kind = 'pos' and active order by created_at limit 1),
          (select id from public.branches where is_default limit 1), p_opened_by, v_at, p_float, 'closed',
          0, p_counted, 0, p_opened_by, v_at + interval '10 hours')
  returning id into v_id;
  return v_id;
end $$;
-- Cierra la cuenta del turno: esperado (como cash_expected) y diferencia.
create or replace function pg_temp.settle(p_session uuid)
returns numeric language plpgsql as $$
declare v_exp numeric := public.cash_expected(p_session);
begin
  update public.cash_sessions set expected_cash = v_exp, difference = counted_cash - v_exp where id = p_session;
  return (select difference from public.cash_sessions where id = p_session);
end $$;

-- 1) G16a, el núcleo. Sin los datos operativos de la base (dentro de la
-- transacción): con G16b, cerrar un mes pasa a borradores lo que hubo en él,
-- y aquí se prueban las reglas del núcleo, no los orígenes.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
-- Sin libros previos (la e2e local deja un asiento aprobado y la fecha de inicio).
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
-- Sin los meses de depreciación, bajas ni cierres de activos de la base: la
-- e2e local de activos deja un bien con el mes pasado cerrado, y cerrar ese
-- mes aquí encontraba su depreciación en borrador (en la CI la base es nueva).
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_disposals;
delete from public.asset_year_closes;
delete from public.order_delivery;
delete from public.order_events;
delete from public.order_items;
delete from public.orders;
delete from public.cash_movements;
delete from public.cash_sessions;
delete from public.purchases;
delete from public.expenses;
set local session_replication_role = origin;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_a      uuid := pg_temp.mk_member('accounting', '9900002101', true);
  v_b      uuid := pg_temp.mk_member('accounting', '9900002102', true);
  v_nc     uuid := pg_temp.mk_member('accounting', '9900002103', false);
  v_cash   uuid := pg_temp.mk_member('cashier', '9900002104', true);
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_e1     uuid;
  v_e2     uuid;
  v_e3     uuid;
  v_e4     uuid;
  v_rev    uuid;
  v_r      jsonb;
  v_n      int;
  v_acc    uuid;
begin
  -- Con el módulo apagado: quien no es de contabilidad, «forbidden»; el
  -- dueño, «module_disabled».
  update public.module_switches set enabled = false where key = 'module_contabilidad';
  perform pg_temp.as_user(v_cash);
  if public.acct_overview()->>'error' is distinct from 'forbidden' then
    raise exception 'G16a: la caja no recibió forbidden';
  end if;
  perform pg_temp.as_user(v_owner);
  if public.acct_overview()->>'error' is distinct from 'module_disabled' then
    raise exception 'G16a: con el módulo apagado no dijo module_disabled';
  end if;
  update public.module_switches set enabled = true where key = 'module_contabilidad';

  -- Sin fecha de inicio no se aprueba nada; la pone el dueño (no contabilidad).
  perform pg_temp.as_user(v_a);
  if public.acct_save_settings(jsonb_build_object('start_date', '2026-08-01'))->>'error' is distinct from 'forbidden' then
    raise exception 'G16a: contabilidad cambió la fecha de inicio de los libros';
  end if;
  v_e1 := pg_temp.manual(date '2026-08-01', 'Apertura de prueba',
                         '[["1.1.01", 50, 0], ["1.1.03", 950, 0], ["3.1", 0, 1000]]', 'opening');
  perform pg_temp.as_user(v_b);
  if public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e1)))->>'error'
       is distinct from 'not_configured' then
    raise exception 'G16a: se aprobó sin fecha de inicio de los libros';
  end if;
  perform pg_temp.as_user(v_owner);
  if public.acct_save_settings(jsonb_build_object('start_date', '2026-08-15'))->>'error' is distinct from 'invalid_input' then
    raise exception 'G16a: los libros empezaron a mitad de mes';
  end if;
  v_r := public.acct_save_settings(jsonb_build_object('start_date', '2026-08-01'));
  if v_r->>'ok' is distinct from 'true' then raise exception 'G16a: no se guardó la fecha de inicio: %', v_r; end if;

  -- Cuatro ojos: quien armó un manual no lo aprueba; otra persona, sí.
  perform pg_temp.as_user(v_a);
  v_r := public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e1)));
  if (v_r->>'approved')::int <> 0 or v_r->'rejected'->0->>'message' not like '%otra persona%' then
    raise exception 'G16a: quien armó el asiento lo aprobó: %', v_r;
  end if;
  perform pg_temp.as_user(v_b);
  v_r := public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e1)));
  if (v_r->>'approved')::int <> 1 then raise exception 'G16a: otra persona no pudo aprobar: %', v_r; end if;

  -- El dueño aprueba lo suyo.
  perform pg_temp.as_user(v_owner);
  v_e2 := pg_temp.manual(date '2026-08-20', 'Gasto de prueba sin clasificar', '[["5.3.01", 30, 0], ["1.1.01", 0, 30]]');
  v_r := public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e2)));
  if (v_r->>'approved')::int <> 1 then raise exception 'G16a: el dueño no aprobó lo suyo: %', v_r; end if;

  -- Un asiento que no cuadra se guarda con aviso, pero no se aprueba.
  perform pg_temp.as_user(v_a);
  v_r := public.acct_save_manual_entry(jsonb_build_object('entry_date', '2026-08-10', 'memo', 'No cuadra',
           'lines', jsonb_build_array(jsonb_build_object('account_id', pg_temp.acct('1.1.01'), 'debit', 10),
                                      jsonb_build_object('account_id', pg_temp.acct('3.1'), 'credit', 9))));
  v_e3 := (v_r->>'id')::uuid;
  if jsonb_array_length(v_r->'warnings') <> 1 then raise exception 'G16a: no avisó que no cuadra: %', v_r; end if;
  perform pg_temp.as_user(v_b);
  v_r := public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e3)));
  if (v_r->>'approved')::int <> 0 or v_r->'rejected'->0->>'message' not like 'No cuadra%' then
    raise exception 'G16a: se aprobó un asiento que no cuadra: %', v_r;
  end if;
  -- Las validaciones del asiento manual.
  perform pg_temp.as_user(v_a);
  if public.acct_save_manual_entry(jsonb_build_object('entry_date', '2026-08-10', 'memo', 'Sin líneas'))->>'error'
       is distinct from 'invalid_input'
     or public.acct_save_manual_entry(jsonb_build_object('entry_date', '2026-08-10', 'memo', 'Madre',
          'lines', jsonb_build_array(jsonb_build_object('account_id', pg_temp.acct('1.1'), 'debit', 10),
                                     jsonb_build_object('account_id', pg_temp.acct('3.1'), 'credit', 10))))->>'error'
       is distinct from 'invalid_input'
     or public.acct_save_manual_entry(jsonb_build_object('entry_date', '2026-08-10', 'memo', 'Dos lados',
          'lines', jsonb_build_array(jsonb_build_object('account_id', pg_temp.acct('1.1.01'), 'debit', 10, 'credit', 10),
                                     jsonb_build_object('account_id', pg_temp.acct('3.1'), 'credit', 10))))->>'error'
       is distinct from 'invalid_input'
     or public.acct_save_manual_entry(jsonb_build_object('entry_date', '2026-07-31', 'memo', 'Antes del inicio',
          'lines', jsonb_build_array(jsonb_build_object('account_id', pg_temp.acct('1.1.01'), 'debit', 10),
                                     jsonb_build_object('account_id', pg_temp.acct('3.1'), 'credit', 10))))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'G16a: el asiento manual aceptó algo inválido';
  end if;
  -- Un borrador manual se borra; el que no cuadra queda fuera.
  if public.acct_delete_draft(v_e3)->>'ok' is distinct from 'true' then
    raise exception 'G16a: no se borró un borrador manual';
  end if;

  -- La partida doble en la tabla: una línea va al debe o al haber.
  begin
    insert into public.journal_lines (entry_id, line_no, account_id, debit, credit)
    values (v_e2, 99, pg_temp.acct('1.1.01'), 5, 5);
    raise exception 'G16a: una línea con debe y haber entró';
  exception when check_violation then null;
  end;
  -- Lo aprobado no cambia ni se borra, ni como postgres.
  begin
    update public.journal_entries set memo = 'cambiado' where id = v_e1;
    raise exception 'G16a: se cambió un asiento aprobado';
  exception when check_violation then null;
  end;
  begin
    delete from public.journal_entries where id = v_e1;
    raise exception 'G16a: se borró un asiento aprobado';
  exception when check_violation then null;
  end;
  begin
    update public.journal_lines set debit = 51 where entry_id = v_e1 and debit = 50;
    raise exception 'G16a: se cambió una línea de un asiento aprobado';
  exception when check_violation then null;
  end;
  begin
    update public.journal_entries set number = 7 where id = v_e1;
    raise exception 'G16a: se numeró un asiento sin cerrar el mes';
  exception when check_violation then null;
  end;

  -- Lo «por clasificar» no deja cerrar el mes; se reclasifica y cierra.
  perform pg_temp.as_user(v_owner);
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-08-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%por clasificar%' then
    raise exception 'G16a: el mes cerró con saldo por clasificar: %', v_r;
  end if;
  perform pg_temp.as_user(v_a);
  v_e3 := pg_temp.manual(date '2026-08-31', 'Reclasificación de prueba', '[["5.3.02", 30, 0], ["5.3.01", 0, 30]]');
  v_e4 := pg_temp.manual(date '2026-08-25', 'Depósito de prueba', '[["1.1.03", 20, 0], ["1.1.01", 0, 20]]');
  perform pg_temp.as_user(v_b);
  v_r := public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e3, v_e4)));
  if (v_r->>'approved')::int <> 2 then raise exception 'G16a: no se aprobaron dos asientos juntos: %', v_r; end if;
  -- Un mes que no terminó no se cierra; los meses van en orden.
  perform pg_temp.as_user(v_owner);
  if public.acct_set_period_status(jsonb_build_object('period', '2026-10-01', 'action', 'close'))->>'error'
       is distinct from 'invalid_state'
     or public.acct_set_period_status(jsonb_build_object('period', '2026-09-01', 'action', 'close'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'G16a: cerró un mes que no terminó o fuera de orden';
  end if;
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-08-01', 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'numbered')::int <> 4 then
    raise exception 'G16a: no cerró agosto o no numeró sus 4 asientos: %', v_r;
  end if;
  -- Números sin huecos en orden de fecha (la apertura primero).
  if (select array_agg(number order by number) from public.journal_entries where legal_entity_id = v_entity
        and fiscal_year = 2026) <> array[1, 2, 3, 4]
     or (select number from public.journal_entries where id = v_e1) <> 1
     or (select number from public.journal_entries where id = v_e2) <> 2
     or (select number from public.journal_entries where id = v_e4) <> 3
     or (select number from public.journal_entries where id = v_e3) <> 4 then
    raise exception 'G16a: la numeración no siguió el orden de las fechas';
  end if;
  -- En un mes cerrado no se aprueba ni se arma nada.
  perform pg_temp.as_user(v_a);
  if public.acct_save_manual_entry(jsonb_build_object('entry_date', '2026-08-15', 'memo', 'Mes cerrado',
       'lines', jsonb_build_array(jsonb_build_object('account_id', pg_temp.acct('1.1.01'), 'debit', 1),
                                  jsonb_build_object('account_id', pg_temp.acct('3.1'), 'credit', 1))))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'G16a: se armó un asiento en un mes cerrado';
  end if;
  -- Septiembre sigue la numeración del ejercicio.
  v_e3 := pg_temp.manual(date '2026-09-05', 'Septiembre de prueba', '[["5.3.02", 12, 0], ["1.1.01", 0, 12]]');
  perform pg_temp.as_user(v_b);
  perform public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_e3)));
  perform pg_temp.as_user(v_owner);
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-09-01', 'action', 'close'));
  if (select number from public.journal_entries where id = v_e3) <> 5 then
    raise exception 'G16a: septiembre no siguió la numeración: %', v_r;
  end if;
  -- Solo se reabre el último mes cerrado, con motivo; al volver a cerrar,
  -- los mismos números.
  if public.acct_set_period_status(jsonb_build_object('period', '2026-08-01', 'action', 'reopen', 'reason', 'error'))->>'error'
       is distinct from 'invalid_state'
     or public.acct_set_period_status(jsonb_build_object('period', '2026-09-01', 'action', 'reopen'))->>'error'
       is distinct from 'invalid_input' then
    raise exception 'G16a: se reabrió un mes que no es el último o sin motivo';
  end if;
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-09-01', 'action', 'reopen',
           'reason', 'faltó un asiento'));
  if v_r->>'ok' is distinct from 'true' or (select number from public.journal_entries where id = v_e3) is not null
     or (select last_number from public.journal_counters where legal_entity_id = v_entity and fiscal_year = 2026) <> 4 then
    raise exception 'G16a: reabrir no limpió los números del mes: %', v_r;
  end if;
  perform public.acct_set_period_status(jsonb_build_object('period', '2026-09-01', 'action', 'close'));
  if (select number from public.journal_entries where id = v_e3) <> 5 then
    raise exception 'G16a: al volver a cerrar septiembre cambió su número';
  end if;

  -- La reversión: solo de un manual aprobado, la aprueba otra persona y
  -- queda anotada en el original; no se revierte dos veces.
  perform public.acct_set_period_status(jsonb_build_object('period', '2026-09-01', 'action', 'reopen',
            'reason', 'revertir un asiento'));
  perform pg_temp.as_user(v_a);
  v_r := public.acct_reverse_entry(jsonb_build_object('id', v_e3, 'entry_date', '2026-09-30', 'reason', 'era otro gasto'));
  v_rev := (v_r->>'id')::uuid;
  if v_rev is null
     or (select debit from public.journal_lines where entry_id = v_rev and account_id = pg_temp.acct('1.1.01')) <> 12 then
    raise exception 'G16a: la reversión no salió con las líneas al revés: %', v_r;
  end if;
  if public.acct_reverse_entry(jsonb_build_object('id', v_e3, 'entry_date', '2026-09-30', 'reason', 'otra vez'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'G16a: se revirtió dos veces el mismo asiento';
  end if;
  v_r := public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_rev)));
  if (v_r->>'approved')::int <> 0 then raise exception 'G16a: quien revirtió aprobó su reversión'; end if;
  perform pg_temp.as_user(v_b);
  perform public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_rev)));
  if (select reversed_by from public.journal_entries where id = v_e3) is distinct from v_rev then
    raise exception 'G16a: el asiento original no quedó como revertido';
  end if;

  -- Los reportes: el balance de comprobación cuadra; el mayor de Caja lleva
  -- el saldo; el libro diario numera lo cerrado y marca lo demás.
  v_r := public.acct_trial_balance(jsonb_build_object('from', '2026-08-01', 'to', '2026-09-30'));
  if (v_r->'totals'->>'debit')::numeric <> (v_r->'totals'->>'credit')::numeric
     or (v_r->'totals'->>'closing_debit')::numeric <> (v_r->'totals'->>'closing_credit')::numeric
     or (v_r->'totals'->>'debit')::numeric <> 1104 then
    raise exception 'G16a: el balance de comprobación no cuadra: %', v_r->'totals';
  end if;
  v_r := public.acct_ledger(jsonb_build_object('account_id', pg_temp.acct('1.1.01'), 'from', '2026-08-01', 'to', '2026-09-30'));
  if (v_r->>'opening')::numeric <> 0 or (v_r->>'closing')::numeric <> 0
     or (v_r->'movements'->0->>'balance')::numeric <> 50 or jsonb_array_length(v_r->'movements') <> 5 then
    raise exception 'G16a: el mayor de Caja no lleva el saldo: %', v_r;
  end if;
  v_r := public.acct_journal(jsonb_build_object('from', '2026-08-01', 'to', '2026-09-30'));
  if (v_r->>'count')::int <> 6 or (v_r->'entries'->0->>'number')::int <> 1
     or not exists (select 1 from jsonb_array_elements(v_r->'entries') x where (x->>'provisional')::boolean) then
    raise exception 'G16a: el libro diario no numera lo cerrado ni marca lo provisional: %', v_r->>'count';
  end if;

  -- El plan de cuentas: la madre no recibe movimientos; una cuenta con saldo
  -- no se apaga; la de un rol no se apaga; el tipo de una con líneas no
  -- cambia; un rol no va a una cuenta de otro tipo.
  perform pg_temp.as_user(v_a);
  v_r := public.acct_save_account(jsonb_build_object('code', '5.3.10', 'name', 'Suministros de limpieza',
           'parent_id', pg_temp.acct('5.3'), 'type', 'expense', 'section', 'operating_expense'));
  v_acc := (v_r->>'id')::uuid;
  if v_acc is null then raise exception 'G16a: no se creó una cuenta: %', v_r; end if;
  if public.acct_save_account(jsonb_build_object('code', '5.3.11', 'name', 'Bajo una hoja', 'parent_id', v_acc,
       'type', 'expense', 'section', 'operating_expense'))->>'error' is distinct from 'invalid_state'
     or public.acct_save_account(jsonb_build_object('id', pg_temp.acct('5.3.02'), 'code', '5.3.02', 'name', 'Envíos',
          'parent_id', pg_temp.acct('5.3'), 'type', 'expense', 'section', 'operating_expense', 'active', false))->>'error'
          is distinct from 'invalid_state'
     or public.acct_save_account(jsonb_build_object('id', pg_temp.acct('1.1.03'), 'code', '1.1.03', 'name', 'Bancos',
          'parent_id', pg_temp.acct('1.1'), 'type', 'liability', 'section', 'current'))->>'error'
          is distinct from 'invalid_state'
     or public.acct_save_account(jsonb_build_object('code', '5.3.01', 'name', 'Repetido', 'parent_id', pg_temp.acct('5.3'),
          'type', 'expense', 'section', 'operating_expense'))->>'error' is distinct from 'invalid_input'
     or public.acct_set_role_account(jsonb_build_object('role', 'cash_on_hand', 'account_id', v_acc))->>'error'
          is distinct from 'invalid_input' then
    raise exception 'G16a: el plan de cuentas aceptó algo que no debía';
  end if;
  v_r := public.acct_set_role_account(jsonb_build_object('role', 'delivery_expense', 'account_id', v_acc));
  if v_r->>'ok' is distinct from 'true'
     or (select account_id from public.ledger_role_accounts where role = 'delivery_expense') <> v_acc then
    raise exception 'G16a: no se reasignó la cuenta de un rol: %', v_r;
  end if;

  -- Quién lee: la caja no; contabilidad sin acuerdo tampoco (y la RPC lo
  -- pide); con acuerdo, sí; con el módulo apagado, nadie por REST.
  perform pg_temp.as_user(v_cash);
  set local role authenticated;
  select count(*) into v_n from public.journal_entries;
  reset role;
  if v_n <> 0 then raise exception 'G16a: la caja leyó asientos'; end if;
  perform pg_temp.as_user(v_nc);
  set local role authenticated;
  select count(*) into v_n from public.journal_lines;
  reset role;
  if v_n <> 0 or public.acct_overview()->>'error' is distinct from 'confidentiality_required' then
    raise exception 'G16a: contabilidad sin el acuerdo leyó los libros';
  end if;
  perform pg_temp.as_user(v_b);
  set local role authenticated;
  select count(*) into v_n from public.journal_entries;
  reset role;
  if v_n < 6 then raise exception 'G16a: contabilidad con el acuerdo no leyó los asientos'; end if;
  update public.module_switches set enabled = false where key = 'module_contabilidad';
  set local role authenticated;
  select count(*) into v_n from public.ledger_accounts;
  reset role;
  if v_n <> 0 then raise exception 'G16a: con el módulo apagado se leyó el plan de cuentas'; end if;
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  -- Por REST nadie escribe.
  set local role authenticated;
  begin
    insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo)
    values (v_entity, date '2026-09-01', 'manual', 'manual', 'por REST');
    raise exception 'G16a: alguien escribió un asiento por REST';
  exception when insufficient_privilege then null;
  end;
  reset role;
  -- La bitácora tiene lo que pasó.
  if (select count(*) from public.audit_log where action like 'accounting.%') < 8 then
    raise exception 'G16a: la bitácora no registró lo de contabilidad';
  end if;
  raise notice 'G16a núcleo contable (1): OK';
end $$;
rollback;

-- 2) G16b, la nómina (los casos de libro de G12, docs/25 §5.3): el mesero
--    de diciembre de 2026 (777,27), el SBU con décimos acumulados (681,13)
--    y con décimos mensuales (556,94 por pagar), cada uno exacto al centavo
--    y cuadrado con el costo del empleador; una salida (G13) y las
--    utilidades. Todo se deshace al final.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
-- Sin libros previos (la e2e local deja un asiento aprobado y la fecha de inicio).
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
-- Sin los meses de depreciación, bajas ni cierres de activos de la base: la
-- e2e local de activos deja un bien con el mes pasado cerrado, y cerrar ese
-- mes aquí encontraba su depreciación en borrador (en la CI la base es nueva).
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_disposals;
delete from public.asset_year_closes;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
-- Sin los pedidos de la base, como en 1): en la base local que dura, «hoy»
-- junta los pedidos y eventos que dejan las demás pruebas del día, y la
-- generación de hoy los recorre en tandas de 150 antes de llegar a la
-- nómina, así que no la encontraba en la primera (revisión de 2.3; en la CI
-- la base es nueva). Lo mismo con la caja, las compras, los gastos y los
-- movimientos de inventario del día (2026-10-15: los turnos de caja que dejan
-- las e2e llenaban la primera tanda).
delete from public.order_delivery;
delete from public.order_events;
delete from public.order_items;
delete from public.orders;
delete from public.cash_movements;
delete from public.cash_sessions;
delete from public.purchases;
delete from public.expenses;
delete from public.inventory_movements;
set local session_replication_role = origin;
create or replace function pg_temp.pay_emp(p_last text, p_id text, p_hired date, p_salary numeric)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'CI', p_last, p_id, date '1995-01-01', p_hired)
  returning id into v_id;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_id, p_salary, 40);
  return v_id;
end $$;
create or replace function pg_temp.pay_day(p_emp uuid, p_day date, p_from time, p_to time)
returns void language sql as $$
  insert into public.time_entries (employee_id, branch_id, clock_in, clock_out, source)
  values (p_emp, (select branch_id from public.employees where id = p_emp),
          (p_day + p_from) at time zone 'America/Guayaquil',
          (case when p_to <= p_from then p_day + 1 else p_day end + p_to) at time zone 'America/Guayaquil', 'manual');
$$;
create or replace function pg_temp.pay_close(p_period date, p_emp uuid)
returns uuid language plpgsql as $$
declare v_run uuid;
begin
  insert into public.payroll_runs (period) values (p_period) returning id into v_run;
  perform public.payroll_calculate_slip(v_run, p_emp);
  update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  return v_run;
end $$;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_mesero uuid; v_basico uuid; v_basico2 uuid;
  v_run    uuid;
  v_e      uuid;
  v_r      jsonb;
  v_t      uuid;
  v_ps     uuid;
  v_i      int;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-01-01');
  -- 2a) Mesero de diciembre de 2026: 554,30 de base, 634,45 neto, 777,27 de costo.
  v_mesero := pg_temp.pay_emp('Mesero', '9900000401', date '2024-10-01', 482);
  for v_i in 0..4 loop
    perform pg_temp.pay_day(v_mesero, date '2026-12-07' + v_i, '08:00', '18:00');
  end loop;
  perform pg_temp.pay_day(v_mesero, date '2026-12-14', '19:00', '03:00');
  perform pg_temp.pay_day(v_mesero, date '2026-12-15', '19:00', '03:00');
  perform pg_temp.pay_day(v_mesero, date '2026-12-16', '15:00', '23:00');
  perform pg_temp.pay_day(v_mesero, date '2026-12-19', '08:00', '16:00');
  v_run := pg_temp.pay_close(date '2026-12-01', v_mesero);
  if (select employer_cost from public.payroll_slips where run_id = v_run) <> 777.27 then
    raise exception 'el mesero de G12 ya no cuesta 777,27: %', (select employer_cost from public.payroll_slips where run_id = v_run);
  end if;
  if public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text)->>'result' <> 'synced' then
    raise exception 'la nómina cerrada no pasó a los libros';
  end if;
  v_e := pg_temp.draft_of('payroll_run', v_run::text || ':' || v_entity::text);
  if pg_temp.lines_of(v_e) <> 'payroll_salaries D 554.30 · payroll_employer_iess D 61.80 · payroll_iece_secap D 5.54 · payroll_d13 D 46.19 · payroll_d14 D 40.17 · payroll_reserve_fund D 46.17 · payroll_vacation D 23.10 · iess_payable H 119.72 · salaries_payable H 634.45 · vacation_provision H 23.10'
     or (select entry_date from public.journal_entries where id = v_e) <> date '2026-12-31'
     or (select sum(debit) from public.journal_lines where entry_id = v_e) <> 777.27
     or (select sum(credit) from public.journal_lines where entry_id = v_e) <> 777.27
     or (select count(*) from public.journal_lines where entry_id = v_e and branch_id = v_branch) <> 10 then
    raise exception 'mesero: %', pg_temp.lines_of(v_e);
  end if;
  -- La generación del día también la encuentra (por su fecha de cierre).
  delete from public.journal_entries where id = v_e;
  v_r := public.acct_generate(jsonb_build_object('from', (now() at time zone 'America/Guayaquil')::date,
                                                 'to', (now() at time zone 'America/Guayaquil')::date));
  if pg_temp.draft_of('payroll_run', v_run::text || ':' || v_entity::text) is null then
    raise exception 'generar hoy no encontró la nómina cerrada hoy: %', v_r;
  end if;

  -- 2b) Solo el SBU con décimos acumulados (octubre de 2026): 681,13.
  v_basico := pg_temp.pay_emp('Basico', '9900000402', date '2024-01-01', 482);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-01-10' where employee_id = v_basico;
  v_run := pg_temp.pay_close(date '2026-10-01', v_basico);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  v_e := pg_temp.draft_of('payroll_run', v_run::text || ':' || v_entity::text);
  if pg_temp.lines_of(v_e) <> 'payroll_salaries D 482.00 · payroll_employer_iess D 53.74 · payroll_iece_secap D 4.82 · payroll_d13 D 40.17 · payroll_d14 D 40.17 · payroll_reserve_fund D 40.15 · payroll_vacation D 20.08 · iess_payable H 104.11 · salaries_payable H 476.60 · d13_payable H 40.17 · d14_payable H 40.17 · vacation_provision H 20.08'
     or (select sum(debit) from public.journal_lines where entry_id = v_e) <> 681.13 then
    raise exception 'SBU con décimos acumulados: %', pg_temp.lines_of(v_e);
  end if;

  -- 2c) El mismo SBU con décimos mensuales (septiembre de 2026): 556,94 por pagar, sin décimos por pagar.
  v_basico2 := pg_temp.pay_emp('Basico2', '9900000405', date '2024-01-01', 482);
  v_run := pg_temp.pay_close(date '2026-09-01', v_basico2);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  v_e := pg_temp.draft_of('payroll_run', v_run::text || ':' || v_entity::text);
  if pg_temp.amt(v_e, 'salaries_payable') <> -556.94 or pg_temp.amt(v_e, 'd13_payable') <> 0
     or pg_temp.amt(v_e, 'd14_payable') <> 0 or (select sum(debit) from public.journal_lines where entry_id = v_e) <> 681.13 then
    raise exception 'SBU con décimos mensuales: %', pg_temp.lines_of(v_e);
  end if;

  -- 2d) Una salida aprobada (G13): lo provisionado sale de sus provisiones,
  --     el desahucio es gasto y lo neto se le debe a la persona.
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, income_total, deduction_total, net,
                                            snapshot)
  values (v_basico2, date '2026-09-30', 'resignation', 'draft', 360, 20, 340,
          jsonb_build_object('legal_entity_id', v_entity))
  returning id into v_t;
  insert into public.employee_termination_lines (termination_id, position, concept, side, amount, formula) values
    (v_t, 1, 'd13_proportional', 'income', 100, 'CI'),
    (v_t, 2, 'vacation_proportional', 'income', 50, 'CI'),
    (v_t, 3, 'desahucio', 'income', 200, 'CI'),
    (v_t, 4, 'other_income', 'income', 10, 'CI'),
    (v_t, 5, 'discount', 'deduction', 20, 'CI');
  -- En borrador no entra a los libros; aprobada, sí (el flujo de G13).
  perform public.acct_sync_one('termination', v_t::text);
  if pg_temp.draft_of('termination', v_t::text) is not null then
    raise exception 'una salida en borrador entró a los libros';
  end if;
  update public.employee_terminations set status = 'reviewed' where id = v_t;
  update public.employee_terminations set status = 'approved' where id = v_t;
  perform public.acct_sync_one('termination', v_t::text);
  v_e := pg_temp.draft_of('termination', v_t::text);
  -- D68 (F-278, F-279; docs/09): cada décimo sale de su provisión por lo
  -- provisionado en los meses que paga la liquidación (las fechas que deja
  -- termination_compute en sus líneas); estas líneas de la CI no las traen,
  -- así que el D13 pagado es todo gasto. Las vacaciones salen de lo que la
  -- persona provisionó (los 20,08 de su nómina de septiembre) y el resto es
  -- gasto. Antes: d13_payable D 100.00 · vacation_provision D 50.00.
  if pg_temp.lines_of(v_e) <> 'vacation_provision D 20.08 · payroll_salaries D 10.00 · payroll_d13 D 100.00 · payroll_vacation D 29.92 · severance_expense D 200.00 · salaries_payable H 340.00 · payroll_other_payable H 20.00'
     or (select entry_date from public.journal_entries where id = v_e) <> date '2026-09-30' then
    raise exception 'salida: %', pg_temp.lines_of(v_e);
  end if;

  -- 2e) Las utilidades aprobadas de un ejercicio, al 31 de diciembre.
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status,
                                          participation_total, dignified_total)
  values (v_entity, 2025, 1000, 'CI utilidades', 'approved', 150, 10)
  returning id into v_ps;
  perform public.acct_sync_one('profit_sharing', v_ps::text);
  v_e := pg_temp.draft_of('profit_sharing', v_ps::text);
  if pg_temp.lines_of(v_e) <> 'profit_sharing_expense D 150.00 · dignified_wage_expense D 10.00 · profit_sharing_payable H 160.00'
     or (select entry_date from public.journal_entries where id = v_e) <> date '2025-12-31' then
    raise exception 'utilidades: %', pg_temp.lines_of(v_e);
  end if;
  raise notice 'G16b nómina, salidas y utilidades (2): OK';
end $$;

-- 2f-2g) D68 (F-278, F-279; docs/09): las provisiones de la nómina se
--    liquidan contra su pasivo. 2f) quince días de vacaciones gozadas salen
--    de la provisión y no de Sueldos. 2g) dos personas de enero de 2025 a
--    julio de 2026 con los décimos acumulados (S sale el 31-mar-2026 con 15
--    días de vacaciones de su primer año gozados en febrero; R entra el
--    1-ago-2025): aprobado todo, el pago de noviembre deja 2.1.09 en cero,
--    el alza del SBU (470 → 482) dentro del periodo del D14 llega al gasto
--    de julio y de la salida, y la salida deja las tres provisiones de S en
--    cero. Sigue con la sesión del dueño del bloque anterior (misma
--    transacción).
-- G12 no calcula 2025 sin la tabla del IR, la fracción básica, la canasta y
-- los feriados de ese año: dentro de la transacción, una copia de los de 2026
-- (con un sueldo de 482 el IR es 0; como la sonda contabilidad-4), solo si la
-- base no los tiene.
insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, provisional)
select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', 'CI D68: copia de 2026', 'approved', true
  from public.legal_parameter_versions v
 where v.status = 'approved' and v.key in ('ir_table', 'ir_basic_fraction', 'family_basket', 'holidays', 'local_holidays')
   and v.applies_from = date '2026-01-01'
   and not exists (select 1 from public.legal_parameter_versions w
                    where w.key = v.key and w.scope = v.scope and w.status = 'approved'
                      and w.applies_from <= date '2025-12-31' and coalesce(w.applies_to, date '2025-01-01') >= date '2025-01-01');
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_v      uuid;
  v_s      uuid;
  v_r      uuid;
  v_run    uuid;
  v_m      date;
  v_e      uuid;
  v_t      uuid;
  v_slip   public.payroll_slips%rowtype;
  v_rec    jsonb;
  v_mon    text;
begin
  -- 2f) Agosto de 2026, el SBU con los décimos acumulados (2b) y 15 días de
  --     vacaciones: el costo del mes es 681,13 − 241,00 = 440,13.
  v_v := pg_temp.pay_emp('Vacaciones', '9900000406', date '2024-01-01', 482);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-01-10' where employee_id = v_v;
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_v, 'vacaciones', date '2026-08-03', date '2026-08-17', 'empleador');
  v_run := pg_temp.pay_close(date '2026-08-01', v_v);
  select * into strict v_slip from public.payroll_slips where run_id = v_run;
  if v_slip.employer_cost <> 440.13 or v_slip.gross <> 482
     or (select amount from public.payroll_lines where slip_id = v_slip.id and concept = 'vacation_taken') <> 241.00
     or (select quantity from public.payroll_lines where slip_id = v_slip.id and concept = 'vacation_taken') <> 15 then
    raise exception 'vacaciones gozadas en el rol: costo %, %', v_slip.employer_cost,
      (select jsonb_agg(jsonb_build_object(concept, amount)) from public.payroll_lines where slip_id = v_slip.id);
  end if;
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  v_e := pg_temp.draft_of('payroll_run', v_run::text || ':' || v_entity::text);
  if pg_temp.lines_of(v_e) <> 'vacation_provision D 220.92 · payroll_salaries D 241.00 · payroll_employer_iess D 53.74 · payroll_iece_secap D 4.82 · payroll_d13 D 40.17 · payroll_d14 D 40.17 · payroll_reserve_fund D 40.15 · payroll_vacation D 20.08 · iess_payable H 104.11 · salaries_payable H 476.60 · d13_payable H 40.17 · d14_payable H 40.17'
     or (select sum(debit) from public.journal_lines where entry_id = v_e) <> 661.05
     or (select sum(credit) from public.journal_lines where entry_id = v_e) <> 661.05 then
    raise exception 'vacaciones gozadas en el asiento: %', pg_temp.lines_of(v_e);
  end if;

  -- 2g) S y R, mes a mes de enero de 2025 a julio de 2026 (una nómina por mes).
  v_s := pg_temp.pay_emp('Sale', '9900000407', date '2025-01-01', 482);
  v_r := pg_temp.pay_emp('Entra', '9900000408', date '2025-08-01', 482);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2025-01-05' where employee_id in (v_s, v_r);
  update public.employees set terminated_on = date '2026-03-31' where id = v_s;
  insert into public.employee_leaves (employee_id, kind, starts_on, ends_on, paid_by)
  values (v_s, 'vacaciones', date '2026-02-02', date '2026-02-16', 'empleador');
  for v_m in select g::date from generate_series(date '2025-01-01', date '2026-07-01', interval '1 month') g loop
    insert into public.payroll_runs (period) values (v_m) returning id into v_run;
    perform public.payroll_calculate_slip(v_run, v_s);
    perform public.payroll_calculate_slip(v_run, v_r);
    update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
    perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  end loop;
  -- El rol de noviembre de 2025 de S: 441,83 pagados y 40,13 de gasto (lo
  -- pagado menos los diez meses provisionados, 401,70); el de julio de 2026
  -- de R: 482,00 pagados del D14 y 45,13 de gasto (lo pagado menos 5 × 39,17
  -- a 470 y 6 × 40,17 a 482), sin «d1x_provision» ese mes.
  select s.* into strict v_slip from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = v_s and r.period = date '2025-11-01';
  if (select amount from public.payroll_lines where slip_id = v_slip.id and concept = 'd13_accumulated') <> 441.83
     or (select amount from public.payroll_lines where slip_id = v_slip.id and concept = 'd13_settlement') <> 40.13
     or exists (select 1 from public.payroll_lines where slip_id = v_slip.id and concept = 'd13_provision') then
    raise exception 'el pago del D13 de S en noviembre: %',
      (select jsonb_agg(jsonb_build_object(concept, amount)) from public.payroll_lines where slip_id = v_slip.id);
  end if;
  select s.* into strict v_slip from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
   where s.employee_id = v_r and r.period = date '2026-07-01';
  if (select amount from public.payroll_lines where slip_id = v_slip.id and concept = 'd14_accumulated') <> 482.00
     or (select amount from public.payroll_lines where slip_id = v_slip.id and concept = 'd14_settlement') <> 45.13
     or exists (select 1 from public.payroll_lines where slip_id = v_slip.id and concept = 'd14_provision') then
    raise exception 'el pago del D14 de R en julio: %',
      (select jsonb_agg(jsonb_build_object(concept, amount)) from public.payroll_lines where slip_id = v_slip.id);
  end if;
  -- La salida de S el 31-mar-2026, con las fechas que deja termination_compute:
  -- el D13 de diciembre a marzo (4 × 482 / 12), el D14 de agosto a marzo
  -- (482 × 8 / 12) y las vacaciones de su segundo año (1 446 / 24).
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, income_total, deduction_total, net,
                                            snapshot)
  values (v_s, date '2026-03-31', 'resignation', 'draft', 542.25, 0, 542.25,
          jsonb_build_object('legal_entity_id', v_entity, 'hired_on', date '2025-01-01'))
  returning id into v_t;
  insert into public.employee_termination_lines (termination_id, position, concept, side, amount, formula, meta) values
    (v_t, 1, 'd13_proportional', 'income', 160.67, 'CI', '{"from": "2025-12-01", "to": "2026-03-31"}'),
    (v_t, 2, 'd14_proportional', 'income', 321.33, 'CI', '{"from": "2025-08-01", "to": "2026-03-31"}'),
    (v_t, 3, 'vacation_proportional', 'income', 60.25, 'CI', '{"year": 2, "from": "2026-01-01", "to": "2026-03-31"}');
  update public.employee_terminations set status = 'reviewed' where id = v_t;
  update public.employee_terminations set status = 'approved' where id = v_t;
  perform public.acct_sync_one('termination', v_t::text);
  v_e := pg_temp.draft_of('termination', v_t::text);
  -- 160,68 = 4 × 40,17; 316,36 = 5 × 39,17 + 3 × 40,17; 60,20 = 15 × 20,08 − 241,00.
  if pg_temp.lines_of(v_e) <> 'd13_payable D 160.68 · d14_payable D 316.36 · vacation_provision D 60.20 · payroll_d14 D 4.97 · payroll_vacation D 0.05 · salaries_payable H 542.25 · payroll_d13 H 0.01' then
    raise exception 'la salida de S: %', pg_temp.lines_of(v_e);
  end if;
  perform pg_temp.approve_all();
  if public.acct_role_balance(v_entity, 'd13_payable', date '2025-11-30') <> 0
     or public.acct_role_balance(v_entity, 'd14_payable', date '2025-07-31') <> 0 then
    raise exception 'los pagos de 2025 no dejaron las provisiones en cero: D13 %, D14 %',
      public.acct_role_balance(v_entity, 'd13_payable', date '2025-11-30'),
      public.acct_role_balance(v_entity, 'd14_payable', date '2025-07-31');
  end if;
  -- Al 31-mar-2026 solo queda lo de R en 2.1.09 (diciembre a marzo); al
  -- 31-jul-2026, 2.1.10 en cero y en 2.1.11 solo los doce meses de R.
  if public.acct_role_balance(v_entity, 'd13_payable', date '2026-03-31') <> 160.68
     or public.acct_role_balance(v_entity, 'd14_payable', date '2026-07-31') <> 0
     or public.acct_role_balance(v_entity, 'vacation_provision', date '2026-07-31') <> 240.96 then
    raise exception 'las provisiones no quedaron en lo de R: D13 %, D14 %, vacaciones %',
      public.acct_role_balance(v_entity, 'd13_payable', date '2026-03-31'),
      public.acct_role_balance(v_entity, 'd14_payable', date '2026-07-31'),
      public.acct_role_balance(v_entity, 'vacation_provision', date '2026-07-31');
  end if;
  -- D69 (F-277; docs/09): en Conciliaciones, la fila de nómina compara
  -- 5.2.01 a 5.2.07 de los asientos de las nóminas con el costo del
  -- empleador y cuadra al centavo, también los meses del pago (noviembre de
  -- 2025, julio de 2026); la salida de S (5,01 de gasto: 4,97 + 0,05 − 0,01)
  -- va aparte. Antes, «Libros» sumaba la salida a la nómina de marzo.
  foreach v_mon in array array['2025-11', '2026-03', '2026-07'] loop
    v_rec := public.acct_reconciliation(jsonb_build_object('month', v_mon));
    if (v_rec->'payroll'->>'employer_cost')::numeric <= 0
       or (v_rec->'payroll'->>'books')::numeric is distinct from (v_rec->'payroll'->>'employer_cost')::numeric
       or (v_rec->'payroll'->>'other_books')::numeric
          is distinct from (case v_mon when '2026-03' then 5.01 else 0 end) then
      raise exception 'conciliación de nómina de %: %', v_mon, v_rec->'payroll';
    end if;
  end loop;
  raise notice 'D68 provisiones de la nómina (2f, 2g) y D69 su conciliación: OK';
end $$;
rollback;
-- 3) G16b, las ventas: los casos de libro de docs/22 §3.9 y docs/36 §6,
--    exactos al centavo; un cobro sin forma de pago va a «cobros por
--    identificar» y no deja cerrar; con una factura autorizada, el IVA de
--    los libros es el de la factura.
begin;
select pg_temp.regimen_de_la_ci();
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_o1 uuid; v_o2 uuid; v_o3 uuid; v_o4 uuid; v_o5 uuid; v_o6 uuid; v_o7 uuid;
  v_res uuid; v_acc uuid;
  v_e  uuid;
  v_r  jsonb;
  v_inv uuid; v_estab uuid; v_point uuid;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  -- 2 × 8,50 en efectivo al 15 %: Caja 17,00 / Ventas 14,78 / IVA 2,22.
  v_o1 := pg_temp.sale(date '2025-03-05', 'efectivo', '[[8.50, 2]]');
  -- 3,10 por transferencia: Bancos 3,10 + Redondeo 0,01 / Ventas 2,70 + IVA 0,41.
  v_o2 := pg_temp.sale(date '2025-03-05', 'transferencia', '[[3.10, 1]]');
  -- 11,50 más 1,00 de envío en efectivo: Caja 12,50 / Ventas 10,00 + Entrega 0,87 + IVA 1,63.
  v_o3 := pg_temp.sale(date '2025-03-06', 'efectivo', '[[11.50, 1]]', 1.00);
  -- Cobrado sin forma de pago: Cobros por identificar 17,00.
  v_o4 := pg_temp.sale(date '2025-03-06', 'pendiente', '[[8.50, 2]]');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'error_count')::int <> 0 then
    raise exception 'generar: %', v_r;
  end if;
  -- Un borrador por día y sucursal: el 5 lleva los dos pedidos del 5; el 6, los del 6.
  v_e := pg_temp.draft_of('order', v_o1::text);
  if v_e is null or v_e <> pg_temp.draft_of('order', v_o2::text) or v_e = pg_temp.draft_of('order', v_o3::text)
     or pg_temp.lines_of(v_e) <> 'cash_on_hand D 17.00 · bank D 3.10 · rounding_differences D 0.01 · vat_payable H 2.63 · sales_revenue_taxed H 17.48' then
    raise exception 'ventas del 5 de marzo: %', pg_temp.lines_of(v_e);
  end if;
  -- Cada pedido deja su revisión con sus líneas exactas.
  if (select sp.lines from public.journal_source_postings sp where sp.source_type = 'order' and sp.source_id = v_o1::text)
       <> jsonb_build_array(
            jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', null, 'debit', 17.00, 'credit', 0),
            jsonb_build_object('key', 'sales_revenue_taxed', 'branch_id', v_branch, 'register_id', null, 'debit', 0, 'credit', 14.78),
            jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'register_id', null, 'debit', 0, 'credit', 2.22)) then
    raise exception '2 × 8,50: %', (select sp.lines from public.journal_source_postings sp
                                     where sp.source_type = 'order' and sp.source_id = v_o1::text);
  end if;
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o2::text)
       <> 'bank=3.10 rounding_differences=0.01 sales_revenue_taxed=-2.70 vat_payable=-0.41' then
    raise exception '3,10 por transferencia: %', (select sp.lines from public.journal_source_postings sp
                                                   where sp.source_type = 'order' and sp.source_id = v_o2::text);
  end if;
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o3::text)
       <> 'cash_on_hand=12.50 delivery_revenue=-0.87 sales_revenue_taxed=-10.00 vat_payable=-1.63' then
    raise exception '11,50 + 1,00 de envío: %', (select sp.lines from public.journal_source_postings sp
                                                  where sp.source_type = 'order' and sp.source_id = v_o3::text);
  end if;
  v_e := pg_temp.draft_of('order', v_o4::text);
  if pg_temp.amt(v_e, 'unidentified_receipts') <> 17.00 then
    raise exception 'sin forma de pago: % ', pg_temp.lines_of(v_e);
  end if;
  -- El mes no cierra con cobros por identificar.
  perform pg_temp.approve_all();
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-03-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%por clasificar%' then
    raise exception 'cerrar con cobros por identificar: %', v_r;
  end if;

  -- 8 % de turismo (decreto) en un día, con el negocio en el catastro: 15,74 / 1,26.
  insert into public.sri_issuer_settings (legal_entity_id, tourism_registry) values (v_entity, true)
  on conflict (legal_entity_id) do update set tourism_registry = true, luaf_until = null;
  insert into public.tax_rate_periods (starts_on, ends_on, rate, sri_code, tourism_only, decree)
  values (date '2025-03-08', date '2025-03-08', 8, '8', true, 'Prueba: feriado turístico');
  v_o5 := pg_temp.sale(date '2025-03-08', 'efectivo', '[[8.50, 2]]');
  perform public.acct_sync_one('order', v_o5::text);
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o5::text)
       <> 'cash_on_hand=17.00 sales_revenue_taxed=-15.74 vat_payable=-1.26' then
    raise exception 'turismo al 8 %%: %', (select sp.lines from public.journal_source_postings sp
                                            where sp.source_type = 'order' and sp.source_id = v_o5::text);
  end if;

  -- Con una factura autorizada en producción, los libros llevan su IVA.
  select id into v_estab from public.sri_establishments where branch_id = v_branch;
  if v_estab is null then
    insert into public.sri_establishments (branch_id, code, address) values (v_branch, '001', 'CI')
    returning id into v_estab;
  end if;
  select id into v_point from public.sri_emission_points where establishment_id = v_estab and environment = 2 and doc_type = '01';
  if v_point is null then
    insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
    values (v_estab, (select id from public.cash_registers where kind = 'pos' and active order by created_at limit 1),
            '001', 2, '01')
    returning id into v_point;
  end if;
  v_o6 := pg_temp.sale(date '2025-03-09', 'efectivo', '[[8.50, 2]]');
  insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name, subtotal,
    tax_total, total, payment_code, totals_by_rate, status)
  values (v_o6, v_entity, v_point, 2, '001', '001', 1, repeat('1', 49), date '2025-03-09', '{}'::jsonb, '07',
          '9999999999999', 'CONSUMIDOR FINAL', 14.00, 2.10, 16.10, '01', '[]'::jsonb, 'autorizada')
  returning id into v_inv;
  insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity, unit_price, subtotal,
    rate_code, rate, tax_base, tax_value)
  values (v_inv, 1, 'ITEM', 'Plato CI', 2, 7, 14.00, '4', 15, 14.00, 2.10);
  perform public.acct_sync_one('order', v_o6::text);
  v_e := pg_temp.draft_of('order', v_o6::text);
  if pg_temp.amt(v_e, 'vat_payable') <> -2.10 or pg_temp.amt(v_e, 'sales_revenue_taxed') <> -14.00
     or pg_temp.amt(v_e, 'rounding_differences') <> -0.90
     or (select sp.state->'warnings' from public.journal_source_postings sp
          where sp.source_type = 'order' and sp.source_id = v_o6::text) = '[]'::jsonb then
    raise exception 'con factura autorizada: % ', pg_temp.lines_of(v_e);
  end if;

  -- D69 (F-292; docs/09): una cuenta de reserva cobrada con 10,00 del
  -- anticipo aplicado (prepaid) que queda «cancelada», como la sonda
  -- contabilidad-10 (ningún camino de la app llega hoy aquí: por eso en modo
  -- replica). Entra lo que cobró el pedido (23,00 − 10,00) y eso mismo se
  -- debe en «Valores por devolver»; el anticipo sigue en 2.1.16. Sin el
  -- arreglo, «Valores por devolver» −23,00 y el asiento no cuadra (−10,00).
  set local session_replication_role = replica;
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel)
  values (v_branch, (date '2025-03-12' + time '20:00') at time zone 'America/Guayaquil', 2, 'CI F-292', 'total',
          'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total,
                             reservation_at, reservation_account_id, branch_id, paid_at)
  values ('CI F-292', 'reserva', 'efectivo', 'cancelada', 'pagada', 23.00, 23.00,
          (date '2025-03-12' + time '20:00') at time zone 'America/Guayaquil', v_acc, v_branch,
          (date '2025-03-10' + time '12:00') at time zone 'America/Guayaquil')
  returning id into v_o7;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered, prepaid)
  values (v_o7, 'CI plato', 2, 11.50, 23.00, true, 10.00);
  set local session_replication_role = origin;
  v_r := public.acct_order_target(v_o7);
  if (select count(*) from jsonb_array_elements(v_r->'lines') l) <> 2
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_r->'lines') l) is distinct from 0
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_r->'lines') l
          where l->>'key' = 'cash_on_hand') is distinct from 13.00
     or (select sum((l->>'amt')::numeric) from jsonb_array_elements(v_r->'lines') l
          where l->>'key' = 'customer_refunds_payable') is distinct from -13.00 then
    raise exception 'reserva cancelada con anticipo aplicado (F-292): %', v_r->'lines';
  end if;
  raise notice 'G16b ventas (3): OK';
end $$;
rollback;
-- 4) G16b, los cambios después de aprobar: un reembolso, otra forma de
--    pago, una cancelación con su reembolso y un pedido borrado nacen como
--    asientos nuevos el día del cambio; el asiento aprobado no cambia ni un
--    byte. 5) Generar dos veces deja lo mismo; simular no escribe nada.
--    6) El hogar nunca entra. 9) El costo del motorizado al despachar;
--    pagarle no es otro asiento.
begin;
select pg_temp.regimen_de_la_ci();
-- Sin los pedidos de la base, como en 1) y 2): los cambios nacen «hoy» y
-- la generación de hoy no debe depender de cuántos pedidos dejaron las demás
-- pruebas del día en la base local que dura (revisión de 2.3). Tampoco de la
-- caja, las compras, los gastos ni los movimientos de inventario (2026-10-15:
-- con los de las e2e del día, el reembolso quedaba fuera de la primera tanda).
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
set local session_replication_role = origin;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_o1 uuid; v_o2 uuid; v_o3 uuid; v_o4 uuid; v_o5 uuid;
  v_day    uuid;
  v_md5    text;
  v_e      uuid;
  v_r      jsonb;
  v_drafts int;
  v_post   int;
  v_lines  int;
  v_ids    text;
  v_p      uuid;
  v_x      uuid;
  v_after  text;
  v_n      int := 0;
  v_i      int := 0;
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  v_o1 := pg_temp.sale(date '2025-03-10', 'efectivo', '[[8.50, 2]]');
  v_o2 := pg_temp.sale(date '2025-03-10', 'efectivo', '[[8.50, 2]]');
  v_o3 := pg_temp.sale(date '2025-03-10', 'efectivo', '[[8.50, 2]]');
  v_o4 := pg_temp.sale(date '2025-03-10', 'efectivo', '[[8.50, 2]]');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-10', 'to', '2025-03-10'));
  v_day := pg_temp.draft_of('order', v_o1::text);
  perform pg_temp.approve_all();
  select md5(string_agg(l::text, ',' order by l.line_no)) into v_md5 from public.journal_lines l where l.entry_id = v_day;

  -- Reembolso (sin turno de caja): Ventas 14,78 y IVA 2,22 contra Caja 17,00, hoy.
  update public.orders set payment_status = 'reembolsada' where id = v_o1;
  -- Otra forma de pago: Bancos 17,00 contra Caja 17,00.
  update public.orders set payment_method = 'transferencia' where id = v_o2;
  -- Cancelado cobrado: Ventas e IVA contra Valores por devolver.
  update public.orders set status = 'cancelada' where id = v_o3;
  -- Borrado: la reversión sale de lo guardado.
  delete from public.orders where id = v_o4;
  v_r := public.acct_generate(jsonb_build_object('from', v_today, 'to', v_today));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'error_count')::int <> 0 then
    raise exception 'generar los cambios: %', v_r;
  end if;
  v_e := pg_temp.draft_of('order', v_o1::text);
  if v_e is null or (select entry_date from public.journal_entries where id = v_e) <> v_today then
    raise exception 'el reembolso no nació hoy';
  end if;
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o1::text and sp.entry_id = v_e)
       <> 'cash_on_hand=-17.00 sales_revenue_taxed=14.78 vat_payable=2.22' then
    raise exception 'reembolso: %', (select sp.lines from public.journal_source_postings sp
                                      where sp.source_type = 'order' and sp.source_id = v_o1::text and sp.entry_id = v_e);
  end if;
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o2::text and sp.entry_id = v_e)
       <> 'bank=17.00 cash_on_hand=-17.00' then
    raise exception 'cambio de forma de pago: %', (select sp.lines from public.journal_source_postings sp
                                                   where sp.source_type = 'order' and sp.source_id = v_o2::text and sp.entry_id = v_e);
  end if;
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o3::text and sp.entry_id = v_e)
       <> 'customer_refunds_payable=-17.00 sales_revenue_taxed=14.78 vat_payable=2.22' then
    raise exception 'cancelado cobrado: %', (select sp.lines from public.journal_source_postings sp
                                             where sp.source_type = 'order' and sp.source_id = v_o3::text and sp.entry_id = v_e);
  end if;
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o4::text and sp.entry_id = v_e)
       <> 'cash_on_hand=-17.00 sales_revenue_taxed=14.78 vat_payable=2.22' then
    raise exception 'borrado: %', (select sp.lines from public.journal_source_postings sp
                                   where sp.source_type = 'order' and sp.source_id = v_o4::text and sp.entry_id = v_e);
  end if;
  -- El asiento del día 10 sigue igual, byte por byte.
  if (select md5(string_agg(l::text, ',' order by l.line_no)) from public.journal_lines l where l.entry_id = v_day) <> v_md5
     or (select status from public.journal_entries where id = v_day) <> 'posted' then
    raise exception 'el asiento aprobado cambió';
  end if;
  -- Después, el reembolso del cancelado: Valores por devolver contra Caja.
  perform pg_temp.approve_all();
  update public.orders set payment_status = 'reembolsada' where id = v_o3;
  perform public.acct_sync_one('order', v_o3::text);
  v_e := pg_temp.draft_of('order', v_o3::text);
  if (select string_agg(l->>'key' || '=' || coalesce(nullif(l->>'debit', '0'), '-' || (l->>'credit')), ' ' order by l->>'key')
        from public.journal_source_postings sp cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'order' and sp.source_id = v_o3::text and sp.entry_id = v_e)
       <> 'cash_on_hand=-17.00 customer_refunds_payable=17.00' then
    raise exception 'reembolso del cancelado: %', (select sp.lines from public.journal_source_postings sp
                                                   where sp.source_type = 'order' and sp.source_id = v_o3::text and sp.entry_id = v_e);
  end if;

  -- 5) Idempotencia: generar otra vez deja los mismos borradores, líneas y revisiones.
  v_o5 := pg_temp.sale(date '2025-03-11', 'tarjeta', '[[8.50, 2]]');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-11', 'to', '2025-03-11'));
  select string_agg(id::text, ',' order by id), count(*) into v_ids, v_drafts from public.journal_entries where status = 'draft';
  select count(*) into v_post from public.journal_source_postings;
  select count(*) into v_lines from public.journal_lines;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', v_today));
  if (select string_agg(id::text, ',' order by id) from public.journal_entries where status = 'draft') <> v_ids
     or (select count(*) from public.journal_source_postings) <> v_post
     or (select count(*) from public.journal_lines) <> v_lines
     or (v_r->>'synced')::int <> 0 then
    raise exception 'generar dos veces cambió algo: %', v_r;
  end if;
  -- Simular no escribe nada.
  v_x := pg_temp.sale(date '2025-03-12', 'efectivo', '[[5.00, 1]]');
  v_r := public.acct_preview(jsonb_build_object('from', '2025-03-12', 'to', '2025-03-12'));
  if v_r->>'ok' is distinct from 'true' or jsonb_array_length(v_r->'entries') < 1
     or (select count(*) from public.journal_entries where status = 'draft') <> v_drafts
     or (select count(*) from public.journal_source_postings) <> v_post
     or (select count(*) from public.journal_lines) <> v_lines then
    raise exception 'simular escribió algo o no mostró nada: %', v_r - 'entries';
  end if;
  -- Por tandas: con tope 1 y el cursor se recorre todo y queda igual que de una vez.
  v_x := pg_temp.sale(date '2025-03-14', 'tarjeta', '[[4.00, 1]]');
  v_x := pg_temp.sale(date '2025-03-14', 'efectivo', '[[6.00, 1]]');
  loop
    v_r := public.acct_generate_core(date '2025-03-14', date '2025-03-14', v_after, 1);
    v_i := v_i + 1;
    v_n := v_n + (v_r->>'synced')::int;
    v_after := v_r->>'next';
    exit when v_after is null or v_i > 60;
  end loop;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-14', 'to', '2025-03-14'));
  if v_n <> 2 or v_after is not null or (v_r->>'synced')::int <> 0 or v_r->>'next' is not null then
    raise exception 'tandas: % orígenes en % vueltas; luego %', v_n, v_i, v_r;
  end if;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-14', 'to', '2025-03-14', 'after', 'x;y'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'un cursor inválido pasó: %', v_r;
  end if;
  v_r := public.acct_preview(jsonb_build_object('from', '2025-03-01', 'to', '2025-04-15'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'simular más de un mes pasó: %', v_r;
  end if;

  -- 6) El hogar nunca entra.
  insert into public.purchases (item_name, quantity, unit, unit_price, purchased_at, scope)
  values ('Compra CI hogar', 1, 'unidad', 25, (date '2025-03-13' + time '10:00') at time zone 'America/Guayaquil', 'hogar')
  returning id into v_p;
  insert into public.expenses (scope, name, amount, frequency, start_date) values ('hogar', 'Gasto CI hogar', 90, 'mensual', date '2025-03-01');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if exists (select 1 from public.journal_source_postings sp where sp.source_type = 'purchase' and sp.source_id = v_p::text)
     or exists (select 1 from public.journal_source_postings sp join public.expenses e on e.id::text = split_part(sp.source_id, ':', 1)
                 where sp.source_type = 'expense' and e.scope = 'hogar') then
    raise exception 'el hogar entró a los libros';
  end if;

  -- 9) El motorizado: 2,50 al despachar; pagarle no suma nada.
  insert into public.order_delivery (order_id, driver_cost, dispatched_at)
  values (v_o5, 2.50, (date '2025-03-11' + time '13:00') at time zone 'America/Guayaquil');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-11', 'to', '2025-03-11'));
  v_e := pg_temp.draft_of('driver_cost', v_o5::text);
  if v_e is null or pg_temp.lines_of(v_e) <> 'delivery_expense D 2.50 · drivers_payable H 2.50'
     or (select family from public.journal_entries where id = v_e) <> 'delivery' then
    raise exception 'motorizado: %', pg_temp.lines_of(v_e);
  end if;
  update public.order_delivery set driver_paid_at = now() where order_id = v_o5;
  if public.acct_sync_one('driver_cost', v_o5::text)->>'result' <> 'unchanged'
     or pg_temp.lines_of(v_e) <> 'delivery_expense D 2.50 · drivers_payable H 2.50' then
    raise exception 'pagarle al motorizado cambió el asiento';
  end if;
  raise notice 'G16b cambios, idempotencia, hogar y envíos (4, 5, 6, 9): OK';
end $$;
rollback;
-- 7) G16b, la caja: fondo 50, una venta en efectivo de 11,50, una salida
--    sin clasificar de 5,00, contado 55,00 → faltante 1,50. El mes no cierra
--    con lo por clasificar; clasificado, cierra y la cuenta Caja es lo
--    contado. 10) El balance, los estados y las conciliaciones cuadran.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
-- Sin libros previos (la e2e local deja un asiento aprobado y la fecha de inicio).
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
-- Sin los meses de depreciación, bajas ni cierres de activos de la base: la
-- e2e local de activos deja un bien con el mes pasado cerrado, y cerrar ese
-- mes aquí encontraba su depreciación en borrador (en la CI la base es nueva).
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_disposals;
delete from public.asset_year_closes;
delete from public.expenses;
set local session_replication_role = origin;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_reg    uuid := (select id from public.cash_registers where kind = 'pos' and active order by created_at limit 1);
  v_s      uuid;
  v_o      uuid;
  v_m      uuid;
  v_e      uuid;
  v_r      jsonb;
  v_cash   jsonb;
  v_res    uuid;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-04-01');
  -- El asiento de apertura: el fondo de caja.
  perform pg_temp.manual(date '2025-04-01', 'Apertura de los libros', '[["1.1.01", 50, 0], ["3.1", 0, 50]]', 'opening');
  v_s := pg_temp.session(date '2025-04-05', 50, 55, v_owner);
  v_o := pg_temp.sale(date '2025-04-05', 'efectivo', '[[11.50, 1]]', 0, v_s);
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s, 'out', 5, 'Compra de hielo', v_owner, (date '2025-04-05' + time '15:00') at time zone 'America/Guayaquil')
  returning id into v_m;
  if pg_temp.settle(v_s) <> -1.50 then
    raise exception 'el turno no cerró con faltante de 1,50: %', pg_temp.settle(v_s);
  end if;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-04-01', 'to', '2025-04-30'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'error_count')::int <> 0 then
    raise exception 'generar abril: %', v_r;
  end if;
  v_e := pg_temp.draft_of('cash_movement', v_m::text);
  if v_e is null or v_e <> pg_temp.draft_of('cash_close', v_s::text)
     or pg_temp.lines_of(v_e) <> 'cash_unclassified D 5.00 · cash_shortage D 1.50 · cash_on_hand H 6.50' then
    raise exception 'caja del 5 de abril: %', pg_temp.lines_of(v_e);
  end if;
  if (select cash_register_id from public.journal_lines where entry_id = v_e and role = 'cash_on_hand') <> v_reg
     or (select cash_register_id from public.journal_lines where entry_id = pg_temp.draft_of('order', v_o::text)
          and role = 'cash_on_hand') <> v_reg then
    raise exception 'la caja registradora no quedó en las líneas de Caja';
  end if;
  perform pg_temp.approve_all();
  -- Sin clasificar los 5,00, abril no cierra.
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-04-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%por clasificar%' then
    raise exception 'cerrar con caja por clasificar: %', v_r;
  end if;
  -- Clasificado (a un gasto), nace la reclasificación con la fecha del movimiento.
  v_r := public.acct_classify_source(jsonb_build_object('source_type', 'cash_movement', 'source_id', v_m,
                                                        'account_id', pg_temp.acct('5.3.02')));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'synced')::int <> 1 then
    raise exception 'clasificar: %', v_r;
  end if;
  v_e := pg_temp.draft_of('cash_movement', v_m::text);
  if v_e is null or (select entry_date from public.journal_entries where id = v_e) <> date '2025-04-05'
     or pg_temp.lines_of(v_e) <> 'account:5.3.02 D 5.00 · cash_unclassified H 5.00' then
    raise exception 'reclasificación: % el %', pg_temp.lines_of(v_e), (select entry_date from public.journal_entries where id = v_e);
  end if;
  perform pg_temp.approve_all();
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-04-01', 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'numbered')::int <> 4 then
    raise exception 'cerrar abril: %', v_r;
  end if;
  -- La cuenta Caja es lo contado: 50 + 11,50 − 5 − 1,50 = 55.
  if public.acct_role_balance(v_entity, 'cash_on_hand', date '2025-04-30') <> 55.00 then
    raise exception 'Caja: % (esperado 55,00)', public.acct_role_balance(v_entity, 'cash_on_hand', date '2025-04-30');
  end if;

  -- 10) Los reportes cuadran.
  v_r := public.acct_trial_balance(jsonb_build_object('from', '2025-04-01', 'to', '2025-04-30'));
  if (v_r->'totals'->>'debit')::numeric <> (v_r->'totals'->>'credit')::numeric
     or (v_r->'totals'->>'closing_debit')::numeric <> (v_r->'totals'->>'closing_credit')::numeric then
    raise exception 'balance de comprobación: %', v_r->'totals';
  end if;
  v_r := public.acct_statements(jsonb_build_object('from', '2025-04-01', 'to', '2025-04-30'));
  if (v_r->'financial_position'->>'balanced')::boolean is distinct from true
     or (v_r->'income_statement'->>'income')::numeric <> 10.00
     or (v_r->'income_statement'->>'expenses')::numeric <> 6.50
     or (v_r->'income_statement'->>'result')::numeric <> 3.50
     or (v_r->'financial_position'->>'assets')::numeric <> 55.00 then
    raise exception 'estados financieros: % %', v_r->'income_statement', v_r->'financial_position' - 'rows';
  end if;
  v_r := public.acct_reconciliation(jsonb_build_object('month', '2025-04'));
  select x into v_cash from jsonb_array_elements(v_r->'cash'->'registers') x where x->>'register_id' = v_reg::text;
  if (v_r->'cash'->>'books')::numeric <> 55.00 or (v_r->'cash'->>'counted_total')::numeric <> 55.00
     or (v_cash->>'books')::numeric <> 5.00 or (v_cash->>'counted')::numeric <> 55.00
     or (v_r->'sales'->>'paid')::numeric <> 11.50 or (v_r->'sales'->>'revenue')::numeric <> 10.00
     or (v_r->'sales'->>'vat')::numeric <> 1.50 or (v_r->'suspense'->>'cash_unclassified')::numeric <> 0
     or (v_r->>'drafts')::int <> 0 then
    raise exception 'conciliación: % %', v_cash, v_r - 'cash';
  end if;
  -- D69 (F-277; docs/09): «Libros» de la fila de ventas es el dinero de los
  -- asientos de ventas (la venta de 11,50), no el de la apertura ni el de la
  -- caja (antes, 55,00), así que cuadra con lo cobrado.
  if (v_r->'sales'->>'books')::numeric is distinct from 11.50
     or (v_r->'sales'->>'refund_movements')::numeric is distinct from 0 then
    raise exception 'conciliación de ventas: %', v_r->'sales';
  end if;
  -- Lo devuelto por la caja en el mes va aparte: una devolución desde otro
  -- turno (2,00, con su movimiento de caja) y un anticipo devuelto en
  -- efectivo (3,00). No cuentan uno por transferencia (4,00: sale por Bancos
  -- en el asiento de ventas) ni uno en efectivo de mayo (6,00). Sembrados
  -- sin sus asientos, en modo replica.
  set local session_replication_role = replica;
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s, 'refund', 2, 'CI devolución desde otro turno', v_owner,
          (date '2025-04-06' + time '10:00') at time zone 'America/Guayaquil')
  returning id into v_m;
  insert into public.order_refunds (order_id, kind, amount, method, cash_movement_id, reason_code, authorized_by)
  values (v_o, 'partial', 2, 'efectivo', v_m, 'ci', v_owner);
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, advance_plan, status, channel)
  values ((select id from public.branches where is_default limit 1),
          (date '2025-04-20' + time '20:00') at time zone 'America/Guayaquil', 2, 'CI D69', 'total', 'cancelada', 'panel')
  returning id into v_res;
  insert into public.reservation_refund_requests (branch_id, reservation_id, amount, method, reason_code, cash_session_id,
                                                  status, decided_at)
  values ((select id from public.branches where is_default limit 1), v_res, 3, 'efectivo', 'ci', v_s, 'autorizada',
          (date '2025-04-07' + time '10:00') at time zone 'America/Guayaquil'),
         ((select id from public.branches where is_default limit 1), v_res, 4, 'transferencia', 'ci', null, 'autorizada',
          (date '2025-04-07' + time '11:00') at time zone 'America/Guayaquil'),
         ((select id from public.branches where is_default limit 1), v_res, 6, 'efectivo', 'ci', v_s, 'autorizada',
          (date '2025-05-02' + time '10:00') at time zone 'America/Guayaquil');
  set local session_replication_role = origin;
  v_r := public.acct_reconciliation(jsonb_build_object('month', '2025-04'));
  if (v_r->'sales'->>'refund_movements')::numeric is distinct from 5.00 then
    raise exception 'lo devuelto por la caja: %', v_r->'sales';
  end if;
  raise notice 'G16b caja y reportes (7, 10): OK';
end $$;
rollback;

-- 8) G16b, los gastos fijos de octubre de 2026, iguales a la suma de
--    amountOnDay (lib/finance-pure.ts); un mes aprobado no cambia al editar
--    la plantilla; clasificarlo reclasifica con la fecha del mes.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
-- Sin libros previos (la e2e local deja un asiento aprobado y la fecha de inicio).
delete from public.journal_lines;
delete from public.journal_source_postings;
delete from public.journal_source_accounts;
delete from public.journal_entries;
delete from public.journal_counters;
delete from public.accounting_periods;
update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null;
-- Sin los meses de depreciación, bajas ni cierres de activos de la base: la
-- e2e local de activos deja un bien con el mes pasado cerrado, y cerrar ese
-- mes aquí encontraba su depreciación en borrador (en la CI la base es nueva).
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_disposals;
delete from public.asset_year_closes;
delete from public.expenses;
set local session_replication_role = origin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_x     uuid;
  v_e     uuid;
  v_r     jsonb;
  v_id    text;
  v_cases jsonb := '[
    ["mensual el 5", 500, "mensual", "2026-01-01", null, 5, 500.00],
    ["semanal", 70, "semanal", "2026-01-01", null, null, 310.00],
    ["anual sin dia", 1200, "anual", "2026-01-01", null, null, 101.92],
    ["anual el 10 desde marzo", 120, "anual", "2026-03-01", null, 10, 0.00],
    ["unico del 20", 80, "unico", "2026-10-20", null, null, 80.00],
    ["mensual desde el 16", 300, "mensual", "2026-10-16", null, null, 154.84]]'::jsonb;
  v_c     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  for v_c in select * from jsonb_array_elements(v_cases) loop
    insert into public.expenses (scope, name, amount, frequency, start_date, end_date, bill_day)
    values ('restaurante', 'CI ' || (v_c->>0), (v_c->>1)::numeric, (v_c->>2)::public.expense_frequency, (v_c->>3)::date,
            (v_c->>4)::date, (v_c->>5)::smallint)
    returning id into v_x;
    if public.expense_amount_between(v_x, date '2026-10-01', date '2026-10-31') <> (v_c->>6)::numeric then
      raise exception 'gasto «%»: % (esperado %)', v_c->>0,
        public.expense_amount_between(v_x, date '2026-10-01', date '2026-10-31'), v_c->>6;
    end if;
  end loop;
  -- El anual con día 10 desde marzo: en marzo, 120.
  if public.expense_amount_between(v_x, date '2026-03-01', date '2026-03-31') <> 0
     or (select public.expense_amount_between(e.id, date '2026-03-01', date '2026-03-31') from public.expenses e
          where e.name = 'CI anual el 10 desde marzo') <> 120.00 then
    raise exception 'el anual con día de cobro no da 120 en marzo';
  end if;

  -- Un mes aprobado no cambia al editar la plantilla.
  perform pg_temp.books(date '2025-05-01');
  insert into public.expenses (scope, name, amount, frequency, start_date, bill_day)
  values ('restaurante', 'CI arriendo', 500, 'mensual', date '2025-01-01', 5) returning id into v_x;
  v_id := v_x::text || ':2025-05';
  v_r := public.acct_generate(jsonb_build_object('from', '2025-05-01', 'to', '2025-05-31'));
  v_e := pg_temp.draft_of('expense', v_id);
  if v_e is null or (select entry_date from public.journal_entries where id = v_e) <> date '2025-05-31'
     or pg_temp.lines_of(v_e) <> 'expense_unclassified D 500.00 · expenses_payable H 500.00' then
    raise exception 'gasto de mayo: %', pg_temp.lines_of(v_e);
  end if;
  perform pg_temp.approve_all();
  update public.expenses set amount = 600 where id = v_x;
  v_r := public.acct_generate(jsonb_build_object('from', '2025-05-01', 'to', '2025-05-31'));
  if pg_temp.draft_of('expense', v_id) is not null or (v_r->>'synced')::int <> 0 then
    raise exception 'el gasto aprobado cambió al editar la plantilla: %', v_r;
  end if;
  -- Clasificado: la reclasificación lleva la fecha del mes.
  v_r := public.acct_classify_source(jsonb_build_object('source_type', 'expense', 'source_id', v_x,
                                                        'account_id', pg_temp.acct('5.3.02')));
  v_e := pg_temp.draft_of('expense', v_id);
  if v_r->>'ok' is distinct from 'true' or v_e is null
     or (select entry_date from public.journal_entries where id = v_e) <> date '2025-05-31'
     or pg_temp.lines_of(v_e) <> 'account:5.3.02 D 500.00 · expense_unclassified H 500.00' then
    raise exception 'reclasificar el gasto: % %', v_r, pg_temp.lines_of(v_e);
  end if;
  -- D70 (F-284; docs/09): anulado («fue un error») después de aprobado, la
  -- próxima generación lo revierte con la fecha de la anulación (aunque solo
  -- genere un día y su mes ya haya pasado); generar otra vez no crea otra
  -- reversión. Antes se quedaba en los libros. La anulación se corre al
  -- 10-jun-2025 para ver que el asiento lleva su fecha y no la de hoy, y la
  -- clasificación al 1-jun-2025, para que solo lo encuentre por anulado.
  perform pg_temp.approve_all();
  v_r := public.void_expense(v_x, 'CI se registró por error');
  if v_r->>'ok' is distinct from 'true'
     or v_r->>'message' not like '%la próxima generación de borradores lo revierte%' then
    raise exception 'anular el gasto: %', v_r;
  end if;
  set local session_replication_role = replica;
  update public.expenses set voided_at = (date '2025-06-10' + time '10:00') at time zone 'America/Guayaquil'
   where id = v_x;
  update public.journal_source_accounts set set_at = (date '2025-06-01' + time '09:00') at time zone 'America/Guayaquil'
   where source_type = 'expense' and source_id = v_x;
  set local session_replication_role = origin;
  v_r := public.acct_generate(jsonb_build_object('from', (now() at time zone 'America/Guayaquil')::date,
                                                 'to', (now() at time zone 'America/Guayaquil')::date));
  v_e := pg_temp.draft_of('expense', v_id);
  if v_r->>'ok' is distinct from 'true' or v_e is null
     or (select entry_date from public.journal_entries where id = v_e) <> date '2025-06-10'
     or pg_temp.lines_of(v_e) <> 'expenses_payable D 500.00 · account:5.3.02 H 500.00' then
    raise exception 'el gasto anulado no se revirtió con la fecha de su anulación: % % el %', v_r, pg_temp.lines_of(v_e),
      (select entry_date from public.journal_entries where id = v_e);
  end if;
  v_r := public.acct_generate(jsonb_build_object('from', (now() at time zone 'America/Guayaquil')::date,
                                                 'to', (now() at time zone 'America/Guayaquil')::date));
  if (select count(*) from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
       where sp.source_type = 'expense' and sp.source_id = v_id and e.status = 'draft') <> 1 then
    raise exception 'generar otra vez creó otra reversión del gasto anulado: %', v_r;
  end if;
  raise notice 'G16b gastos (8): OK';
end $$;
rollback;

-- 11) D70 (F-280; docs/09): con asientos aprobados el método de inventario
--     no cambia, como la fecha de inicio (el costo de ventas de cada día lee
--     el método de hoy y al cambiarlo «Generar» revertiría lo aprobado); sin
--     asientos aprobados, sí; sin método en la llamada, se queda el que hay.
begin;
select pg_temp.regimen_de_la_ci();
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  update public.module_switches set enabled = true where key = 'module_contabilidad';
  v_r := public.acct_save_settings(jsonb_build_object('start_date', '2025-03-01', 'inventory_method', 'perpetual'));
  if v_r->>'ok' is distinct from 'true'
     or (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id())
        is distinct from 'perpetual' then
    raise exception 'sin asientos aprobados el método no cambió: %', v_r;
  end if;
  perform pg_temp.sale(date '2025-03-05', 'efectivo', '[[8.50, 2]]');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if v_r->>'ok' is distinct from 'true' or pg_temp.approve_all() < 1 then
    raise exception 'la venta no quedó aprobada: %', v_r;
  end if;
  v_r := public.acct_save_settings(jsonb_build_object('start_date', '2025-03-01', 'inventory_method', 'periodic'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%el método de inventario no cambia%'
     or (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id())
        is distinct from 'perpetual' then
    raise exception 'con asientos aprobados el método cambió: %', v_r;
  end if;
  -- El mismo método sí se guarda (por ejemplo, al validar el plan).
  v_r := public.acct_save_settings(jsonb_build_object('start_date', '2025-03-01', 'inventory_method', 'perpetual',
                                                      'chart_validated', true));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'con el mismo método no se guardó: %', v_r;
  end if;
  -- Sin método en la llamada, se queda el que hay (antes pasaba a periódico).
  v_r := public.acct_save_settings(jsonb_build_object('start_date', '2025-03-01'));
  if v_r->>'ok' is distinct from 'true'
     or (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id())
        is distinct from 'perpetual' then
    raise exception 'sin método en la llamada, el método cambió: %', v_r;
  end if;
  raise notice 'D70 el método de inventario no cambia con asientos aprobados (11): OK';
end $$;
rollback;

-- 12) D70 (F-289; docs/09): los libros no se vacían de golpe (TRUNCATE, como
--     postgres o service_role), como la nómina y las declaraciones.
begin;
do $$
declare
  t text;
begin
  foreach t in array array['journal_entries', 'journal_lines', 'journal_source_postings', 'journal_source_accounts',
                           'journal_counters', 'accounting_periods'] loop
    begin
      execute format('truncate public.%I cascade', t);
      raise exception 'TRUNCATE vació public.%', t;
    exception when check_violation then
      null;
    end;
  end loop;
  raise notice 'D70 los libros no se vacían de golpe (12): OK';
end $$;
rollback;

-- 13) D70 (F-290; docs/09): un rol retirado (tips_payable, 2.1.13: ningún
--     asiento lo usa desde F-136) no se exige para generar ni falta en el
--     Resumen, y el plan de cuentas lo muestra solo si ya tenía cuenta, con
--     la marca.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
delete from public.ledger_role_accounts where role = 'tips_payable';
set local session_replication_role = origin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'generar exigió la cuenta de un rol retirado: %', v_r;
  end if;
  v_r := public.acct_overview();
  if v_r->'unmapped_roles' @> '["tips_payable"]'::jsonb then
    raise exception 'el Resumen dice que falta un rol retirado: %', v_r->'unmapped_roles';
  end if;
  v_r := public.acct_chart();
  if exists (select 1 from jsonb_array_elements(v_r->'roles') x where x->>'key' = 'tips_payable') then
    raise exception 'el plan de cuentas ofrece un rol retirado sin cuenta';
  end if;
  -- Con su cuenta (como en la base del dueño), sale con la marca; los demás, sin ella.
  v_r := public.acct_set_role_account(jsonb_build_object('role', 'tips_payable', 'account_id', pg_temp.acct('2.1.13')));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'no se pudo mapear el rol retirado: %', v_r;
  end if;
  v_r := public.acct_chart();
  if (select x->>'retired' from jsonb_array_elements(v_r->'roles') x where x->>'key' = 'tips_payable')
       is distinct from 'true'
     or exists (select 1 from jsonb_array_elements(v_r->'roles') x
                 where x->>'key' <> 'tips_payable' and (x->>'retired')::boolean is distinct from false) then
    raise exception 'la marca del rol retirado: %', v_r->'roles';
  end if;
  raise notice 'D70 el rol retirado no se exige (13): OK';
end $$;
rollback;

-- 14) F-360 (era el 11) de la rama de Seguridad): un origen que falla por
--     algo imprevisto llega a la lista de errores (y al cierre del mes) con
--     un texto propio y su código, sin el texto de Postgres; un error propio
--     (P0001) llega tal cual. Para forzar el fallo, acct_sync_one se
--     reemplaza dentro de la transacción (misma firma; el rollback la
--     devuelve).
begin;
select pg_temp.regimen_de_la_ci();
create or replace function public.acct_sync_one(p_type text, p_id text, p_defer boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  raise exception 'insert or update on table "journal_lines" violates foreign key constraint "journal_lines_account_id_fkey"'
    using errcode = '23503';
end $f$;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_o     uuid;
  v_r     jsonb;
  v_err   jsonb;
  v_close text;
  c_text  constant text := 'No se pudo generar el asiento de este origen (código 23503): avisa al desarrollador.';
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  v_o := pg_temp.sale(date '2025-03-20', 'efectivo', '[[5.00, 1]]');
  -- Lo que pide el botón «Generar borradores» (acct_generate → acct_generate_core).
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-20', 'to', '2025-03-20'));
  select e into v_err from jsonb_array_elements(v_r->'errors') e
   where e->>'source_type' = 'order' and e->>'source_id' = v_o::text;
  if v_r->>'ok' is distinct from 'true' or coalesce((v_r->>'error_count')::int, 0) < 1 or v_err is null
     or v_err->>'code' is distinct from '23503' or v_err->>'message' is distinct from c_text then
    raise exception 'FALLA §14: el error imprevisto no llegó con su texto propio y su código: %', v_r;
  end if;
  if exists (select 1 from jsonb_array_elements(v_r->'errors') e
              where e->>'message' like '%violates%' or e->>'message' like '%journal_lines%') then
    raise exception 'FALLA §14: el texto de Postgres llegó a la lista de errores: %', v_r->'errors';
  end if;
  -- El cierre del mes cuenta lo que no pasó y nombra el primero con el mismo texto.
  v_close := public.acct_before_close(null, date '2025-03-01', date '2025-03-31');
  if v_close is null or v_close not like '%' || c_text || '%' or v_close like '%violates%' then
    raise exception 'FALLA §14: el cierre del mes no usa el texto propio: %', v_close;
  end if;
  raise notice 'OK §14a: un error imprevisto llega con un texto propio y su código, también al cierre del mes';
end $$;
-- Un error propio (P0001) ya viene redactado para la persona: llega tal cual.
create or replace function public.acct_sync_one(p_type text, p_id text, p_defer boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  raise exception 'No hay una tarifa de IVA vigente el 20/03/2025 para el pedido CI.' using errcode = 'P0001';
end $f$;
do $$
declare
  v_r   jsonb;
  v_err jsonb;
begin
  v_r := public.acct_generate_core(date '2025-03-20', date '2025-03-20', null, null);
  select e into v_err from jsonb_array_elements(v_r->'errors') e where e->>'source_type' = 'order' limit 1;
  if v_err->>'code' is distinct from 'P0001'
     or v_err->>'message' is distinct from 'No hay una tarifa de IVA vigente el 20/03/2025 para el pedido CI.' then
    raise exception 'FALLA §14: el error propio no llegó tal cual: %', v_r;
  end if;
  raise notice 'OK §14b: un error propio (P0001) llega tal cual, con su código';
end $$;
rollback;

-- 15) D102 (F-281, F-282; migración 20261030160000; docs/09): el ejercicio
--     se cierra completo y en orden. Con una venta de marzo aprobada y enero
--     a noviembre de 2025 cerrados (así el cierre y la puerta de diciembre se
--     prueban con todo el ejercicio y no solo con diciembre), una venta y la
--     nómina de diciembre aprobadas y el RUC que lleva contabilidad:
--     diciembre no cierra sin las utilidades del ejercicio
--     aprobadas (sin nóminas en el año o con un RUC que no lleva
--     contabilidad no se piden) ni sin el cierre del ejercicio; el cierre se
--     arma y se aprueba; una venta de diciembre aprobada después deja
--     diciembre sin cerrar y el cierre se rearma como complemento, solo con
--     ella (antes: «Ese ejercicio ya tiene su asiento de cierre» y 14,78
--     fuera de 3.3); un ingreso y un gasto tardíos que suman cero también
--     dejan diciembre sin cerrar y su complemento va sin la línea del
--     resultado; sin nada más, «ya está completo»; diciembre cierra con los
--     tres cierres al final de la numeración y sin resultado abierto. Después,
--     enero de 2026 no cierra con su nómina en borrador (sí si sus roles son
--     solo de otro RUC), febrero no cierra con una salida en borrador (la de
--     otro RUC no cuenta), y una nómina cerrada con su mes ya cerrado nace el
--     primer día abierto con su aviso. Las cifras a mano: cada venta de
--     2 × 8,50 = 14,78 + 2,22 de IVA; la nómina de diciembre de 2025 (SBU
--     470, sueldo 482): 482,00 + 53,74 + 4,82 + 40,17 + 39,17 + 40,15 +
--     20,08 = 680,13; las utilidades, 150,00 + 10,00; el resultado, 14,78
--     (marzo) + 14,78 (diciembre) − 680,13 − 160,00 = −810,57.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
-- Sin los datos de la base que el cierre de cada mes pasaría a los libros
-- (como §2), sin nóminas, salidas ni utilidades, y el RUC que lleva
-- contabilidad en todos los ejercicios: sin historia tributaria, que
-- regimen_de_la_ci() pudo dejar con el régimen de la base (en la CI no hay).
delete from public.asset_depreciation_lines;
delete from public.depreciation_periods;
delete from public.asset_disposals;
delete from public.asset_year_closes;
delete from public.payroll_lines;
delete from public.payroll_slips;
delete from public.payroll_adjustments;
delete from public.payroll_runs;
delete from public.employee_termination_lines;
delete from public.employee_terminations;
delete from public.profit_sharing_lines;
delete from public.profit_sharing_runs;
delete from public.order_delivery;
delete from public.order_events;
delete from public.order_items;
delete from public.orders;
delete from public.cash_movements;
delete from public.cash_sessions;
delete from public.purchases;
delete from public.expenses;
delete from public.inventory_movements;
delete from public.legal_entity_tax_history;
update public.legal_entities set keeps_books = true;
set local session_replication_role = origin;
-- G12 no calcula 2025 sin la tabla del IR, la fracción básica, la canasta y
-- los feriados de ese año: la misma copia de los de 2026 que §2g, solo si
-- la base no los tiene.
insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status, provisional)
select v.key, v.scope, v.value, date '2025-01-01', date '2025-12-31', 'CI D102: copia de 2026', 'approved', true
  from public.legal_parameter_versions v
 where v.status = 'approved' and v.key in ('ir_table', 'ir_basic_fraction', 'family_basket', 'holidays', 'local_holidays')
   and v.applies_from = date '2026-01-01'
   and not exists (select 1 from public.legal_parameter_versions w
                    where w.key = v.key and w.scope = v.scope and w.status = 'approved'
                      and w.applies_from <= date '2025-12-31' and coalesce(w.applies_to, date '2025-01-01') >= date '2025-01-01');
-- Los ayudantes de la nómina de §2 se deshicieron con su bloque: los mismos.
create or replace function pg_temp.pay_emp(p_last text, p_id text, p_hired date, p_salary numeric)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values ((select id from public.branches where is_default limit 1), 'CI', p_last, p_id, date '1995-01-01', p_hired)
  returning id into v_id;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_id, p_salary, 40);
  return v_id;
end $$;
create or replace function pg_temp.pay_close(p_period date, p_emp uuid)
returns uuid language plpgsql as $$
declare v_run uuid;
begin
  insert into public.payroll_runs (period) values (p_period) returning id into v_run;
  perform public.payroll_calculate_slip(v_run, p_emp);
  update public.payroll_runs set status = 'closed', closed_at = now() where id = v_run;
  return v_run;
end $$;
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_result uuid;
  v_emp    uuid;
  v_run    uuid;
  v_ps     uuid;
  v_t      uuid;
  v_o      uuid;
  v_c1     uuid;
  v_c2     uuid;
  v_c3     uuid;
  v_e      uuid;
  v_other  uuid;
  v_branch2 uuid;
  v_emp2   uuid;
  v_m      date;
  v_r      jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-01-01');
  v_result := (select account_id from public.ledger_role_accounts
                where tenant_id = public.current_tenant_id() and role = 'current_year_result');
  -- a) Una venta de marzo, aprobada; enero a noviembre de 2025, cerrados en
  --    orden. El cierre del ejercicio la lleva aunque su mes esté cerrado, y
  --    diciembre mira el saldo de todo el año, no solo el suyo.
  v_o := pg_temp.sale(date '2025-03-10', 'efectivo', '[[8.50, 2]]');
  perform public.acct_sync_one('order', v_o::text);
  perform pg_temp.approve_all();
  for v_m in select g::date from generate_series(date '2025-01-01', date '2025-11-01', interval '1 month') g loop
    v_r := public.acct_set_period_status(jsonb_build_object('period', v_m, 'action', 'close'));
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA §15a: no cerró %: %', v_m, v_r;
    end if;
  end loop;
  -- b) La venta de diciembre, aprobada. Sin nóminas en el año no se piden
  --    utilidades: lo que falta es el cierre del ejercicio.
  v_o := pg_temp.sale(date '2025-12-10', 'efectivo', '[[8.50, 2]]');
  perform public.acct_sync_one('order', v_o::text);
  perform pg_temp.approve_all();
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'Arma y aprueba el cierre del ejercicio 2025%' then
    raise exception 'FALLA §15b: sin nóminas en el año, diciembre pidió otra cosa que el cierre del ejercicio: %', v_r;
  end if;
  -- La nómina de diciembre, cerrada y aprobada.
  v_emp := pg_temp.pay_emp('Cierre', '9900000421', date '2024-01-01', 482);
  v_run := pg_temp.pay_close(date '2025-12-01', v_emp);
  if (select employer_cost from public.payroll_slips where run_id = v_run) <> 680.13 then
    raise exception 'FALLA §15b: la nómina de diciembre de 2025 no cuesta 680,13: %',
      (select employer_cost from public.payroll_slips where run_id = v_run);
  end if;
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  perform pg_temp.approve_all();
  -- c) Con nóminas en el año, un RUC que no llevaba contabilidad en 2025 no
  --    reparte utilidades (MDT-2023-140 art. 13): tampoco se le piden. Su
  --    historia tributaria lo dice (como legal_entity_tax_profile la lee).
  insert into public.legal_entity_tax_history (legal_entity_id, valid_until, regime, keeps_books)
  values (v_entity, date '2025-12-31', null, false);
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'Arma y aprueba el cierre del ejercicio 2025%' then
    raise exception 'FALLA §15c: a un RUC sin contabilidad se le pidieron utilidades: %', v_r;
  end if;
  delete from public.legal_entity_tax_history where legal_entity_id = v_entity;
  -- Con nóminas en el año y el RUC que lleva contabilidad, diciembre no
  -- cierra sin las utilidades aprobadas.
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%las utilidades de 2025%' then
    raise exception 'FALLA §15c: diciembre cerró (o pidió otra cosa) sin las utilidades aprobadas: %', v_r;
  end if;
  insert into public.profit_sharing_runs (legal_entity_id, fiscal_year, profit_base, profit_source_note, status,
                                          participation_total, dignified_total)
  values (v_entity, 2025, 1000, 'CI D102', 'approved', 150, 10)
  returning id into v_ps;
  perform public.acct_sync_one('profit_sharing', v_ps::text);
  perform pg_temp.approve_all();
  -- d) Con las utilidades, diciembre no cierra sin el cierre del ejercicio.
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%cierre del ejercicio 2025%' then
    raise exception 'FALLA §15d: diciembre cerró sin el cierre del ejercicio: %', v_r;
  end if;
  -- e) El cierre: cada cuenta de resultados a cero, con la venta de marzo, y
  --    −810,57 al resultado (3.3 al debe).
  v_r := public.acct_close_year(jsonb_build_object('year', 2025));
  v_c1 := public.try_uuid(v_r->>'id');
  if v_r->>'ok' is distinct from 'true'
     or (select memo from public.journal_entries where id = v_c1) is distinct from 'Cierre del ejercicio 2025'
     or (v_r->>'result')::numeric is distinct from -810.57
     or (select debit from public.journal_lines where entry_id = v_c1 and account_id = v_result) is distinct from 810.57
     or (select sum(debit) from public.journal_lines where entry_id = v_c1)
        is distinct from (select sum(credit) from public.journal_lines where entry_id = v_c1) then
    raise exception 'FALLA §15e: el cierre del ejercicio: % · %', v_r, pg_temp.lines_of(v_c1);
  end if;
  perform pg_temp.approve_all();
  -- f) F-281: una venta de diciembre aprobada después del cierre deja
  --    diciembre sin cerrar, y el cierre se rearma solo con ella.
  v_o := pg_temp.sale(date '2025-12-20', 'efectivo', '[[8.50, 2]]');
  perform public.acct_sync_one('order', v_o::text);
  perform pg_temp.approve_all();
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%cierre del ejercicio 2025%'
     or v_r->>'message' not like '%una cuenta de resultados tiene saldo%'
     or v_r->>'message' not like '%resultado sin cerrar: 14,78%' then
    raise exception 'FALLA §15f: diciembre cerró con resultados fuera del cierre (F-281): %', v_r;
  end if;
  v_r := public.acct_close_year(jsonb_build_object('year', 2025));
  v_c2 := public.try_uuid(v_r->>'id');
  if v_r->>'ok' is distinct from 'true'
     or (select memo from public.journal_entries where id = v_c2) is distinct from 'Cierre del ejercicio 2025 (complemento)'
     or pg_temp.lines_of(v_c2) is distinct from 'account:4.1.01 D 14.78 · account:3.3 H 14.78' then
    raise exception 'FALLA §15f: el cierre no se rearmó como complemento: % · %', v_r, pg_temp.lines_of(v_c2);
  end if;
  perform pg_temp.approve_all();
  -- Lo que falta puede sumar cero: una venta de 11,50 (10,00 + 1,50 de IVA)
  -- y un gasto de 10,00, los dos tarde. Diciembre no cierra (dos cuentas con
  -- saldo, aunque el resultado sin cerrar sea 0,00) y el complemento va sin
  -- la línea del resultado (en la v1, una línea en cero: error de Postgres).
  v_o := pg_temp.sale(date '2025-12-22', 'efectivo', '[[11.50, 1]]');
  perform public.acct_sync_one('order', v_o::text);
  perform pg_temp.manual(date '2025-12-22', 'Envío pagado en efectivo (CI D102)', '[["5.3.02", 10, 0], ["1.1.01", 0, 10]]');
  perform pg_temp.approve_all();
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state'
     or v_r->>'message' not like '%2 cuentas de resultados tienen saldo al 31 de diciembre (resultado sin cerrar: 0,00)%' then
    raise exception 'FALLA §15f: diciembre cerró con dos cuentas de resultados con saldo que suman cero: %', v_r;
  end if;
  v_r := public.acct_close_year(jsonb_build_object('year', 2025));
  v_c3 := public.try_uuid(v_r->>'id');
  if v_r->>'ok' is distinct from 'true' or (v_r->>'result')::numeric is distinct from 0
     or pg_temp.lines_of(v_c3) is distinct from 'account:4.1.01 D 10.00 · account:5.3.02 H 10.00' then
    raise exception 'FALLA §15f: el complemento que suma cero: % · %', v_r, pg_temp.lines_of(v_c3);
  end if;
  perform pg_temp.approve_all();
  -- g) Sin nada que cerrar, «ya está completo».
  v_r := public.acct_close_year(jsonb_build_object('year', 2025));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like '%2025 ya está completo%'
     or (select count(*) from public.journal_entries where family = 'closing' and legal_entity_id = v_entity) <> 3 then
    raise exception 'FALLA §15g: con el cierre completo no dijo «ya está completo»: %', v_r;
  end if;
  -- h) Diciembre cierra; los tres cierres llevan los últimos números del
  --    ejercicio y no queda resultado abierto; ya no se arma otro.
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2025-12-01', 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §15h: diciembre no cerró con el ejercicio cerrado: %', v_r;
  end if;
  if (select min(number) from public.journal_entries where id in (v_c1, v_c2, v_c3))
       <= (select max(number) from public.journal_entries
            where legal_entity_id = v_entity and fiscal_year = 2025 and id not in (v_c1, v_c2, v_c3))
     or (select max(number) from public.journal_entries where id in (v_c1, v_c2, v_c3))
        is distinct from (select max(number) from public.journal_entries where legal_entity_id = v_entity and fiscal_year = 2025)
     or (select count(distinct number) from public.journal_entries where id in (v_c1, v_c2, v_c3)) <> 3 then
    raise exception 'FALLA §15h: los cierres no van al final de la numeración';
  end if;
  v_r := public.acct_statements(jsonb_build_object('from', '2025-01-01', 'to', '2025-12-31'));
  if (v_r->'financial_position'->>'open_result')::numeric is distinct from 0
     or (v_r->'financial_position'->>'balanced')::boolean is distinct from true
     or public.acct_role_balance(v_entity, 'current_year_result', date '2025-12-31') is distinct from -810.57 + 14.78 then
    raise exception 'FALLA §15h: el balance al 31-dic-2025 tiene resultado abierto o no cuadra: % (3.3: %)',
      v_r->'financial_position' - 'rows', public.acct_role_balance(v_entity, 'current_year_result', date '2025-12-31');
  end if;
  v_r := public.acct_close_year(jsonb_build_object('year', 2025));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'Diciembre ya está cerrado%' then
    raise exception 'FALLA §15h: con diciembre cerrado se armó otro cierre: %', v_r;
  end if;
  -- i) F-282: enero de 2026 no cierra con su nómina en borrador, todavía sin
  --    roles (es de todo el negocio); con roles solo de otro RUC, este cierra.
  insert into public.payroll_runs (period) values (date '2026-01-01') returning id into v_run;
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-01-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state'
     or v_r->>'message' not like 'La nómina de 01/2026 todavía no está cerrada (en borrador)%' then
    raise exception 'FALLA §15i: enero cerró con su nómina en borrador: %', v_r;
  end if;
  insert into public.legal_entities (tenant_id, legal_name) values (public.current_tenant_id(), 'CI D102 otra razón')
  returning id into v_other;
  insert into public.branches (tenant_id, legal_entity_id, name)
  values (public.current_tenant_id(), v_other, 'CI D102 otra sucursal')
  returning id into v_branch2;
  insert into public.employees (branch_id, first_names, last_names, id_number, birth_date, hired_on)
  values (v_branch2, 'CI', 'OtroRuc', '9900000422', date '1995-01-01', date '2024-01-01')
  returning id into v_emp2;
  insert into public.employee_payroll (employee_id, base_salary, hours_per_week) values (v_emp2, 482, 40);
  perform public.payroll_calculate_slip(v_run, v_emp2);
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-01-01', 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §15i: la nómina sin cerrar de otro RUC no dejó cerrar enero de este: %', v_r;
  end if;
  -- j) Febrero no cierra con una salida del mes en borrador; cancelada, sí,
  --    aunque otro RUC tenga la suya en borrador.
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, income_total, deduction_total, net,
                                            snapshot)
  values (v_emp, date '2026-02-15', 'resignation', 'draft', 0, 0, 0, jsonb_build_object('legal_entity_id', v_entity))
  returning id into v_t;
  insert into public.employee_terminations (employee_id, terminated_on, cause, status, income_total, deduction_total, net,
                                            snapshot)
  values (v_emp2, date '2026-02-10', 'resignation', 'draft', 0, 0, 0, jsonb_build_object('legal_entity_id', v_other));
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-02-01', 'action', 'close'));
  if v_r->>'error' is distinct from 'invalid_state' or v_r->>'message' not like 'Hay una salida de ese mes sin aprobar%' then
    raise exception 'FALLA §15j: febrero cerró con una salida en borrador: %', v_r;
  end if;
  update public.employee_terminations set status = 'cancelled', cancelled_at = now() where id = v_t;
  v_r := public.acct_set_period_status(jsonb_build_object('period', '2026-02-01', 'action', 'close'));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §15j: febrero no cerró con la salida cancelada: %', v_r;
  end if;
  -- k) La nómina de febrero cerrada con febrero ya cerrado nace el 1 de marzo
  --    y lo dice en el asiento; generar otra vez no repite el aviso.
  v_run := pg_temp.pay_close(date '2026-02-01', v_emp);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  v_e := pg_temp.draft_of('payroll_run', v_run::text || ':' || v_entity::text);
  v_r := public.acct_entry_detail(jsonb_build_object('id', v_e));
  if (select entry_date from public.journal_entries where id = v_e) is distinct from date '2026-03-01'
     or (select warnings::text from public.journal_entries where id = v_e)
        not like '%Este origen es del 28/02/2026, pero ese mes ya está cerrado en los libros: su asiento va el 01/03/2026%'
     or (v_r->'entry'->'warnings')::text not like '%ese mes ya está cerrado%' then
    raise exception 'FALLA §15k: la nómina de un mes cerrado no avisó: % · %',
      (select entry_date from public.journal_entries where id = v_e), v_r->'entry'->'warnings';
  end if;
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  if (select jsonb_array_length(warnings) from public.journal_entries where id = v_e) <> 1 then
    raise exception 'FALLA §15k: el aviso se repitió al generar otra vez: %',
      (select warnings from public.journal_entries where id = v_e);
  end if;
  raise notice 'D102 el ejercicio se cierra completo y en orden (15): OK';
end $$;
rollback;

-- 16) D104 (F-286; migración 20261030165000; docs/09): la depreciación tiene
--     su propio grupo del plan: el rol depreciation_expense va a 5.4.01, hija
--     de 5.4 «Depreciaciones y amortizaciones» (de gasto, sin movimientos),
--     y no a 5.2.11 bajo «Gastos de personal»; sembrar otra vez las cuentas
--     de Activos no cambia el plan; los estados la suman en los gastos de su
--     sección. Sin la migración falla.
begin;
select pg_temp.regimen_de_la_ci();
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_acc   public.ledger_accounts%rowtype;
  v_par   public.ledger_accounts%rowtype;
  v_n     int;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  select a.* into v_acc from public.ledger_role_accounts m join public.ledger_accounts a on a.id = m.account_id
   where m.tenant_id = public.current_tenant_id() and m.role = 'depreciation_expense';
  select * into v_par from public.ledger_accounts where id = v_acc.parent_id;
  if v_acc.code is distinct from '5.4.01' or v_acc.section is distinct from 'operating_expense'
     or v_par.code is distinct from '5.4' or v_par.type is distinct from 'expense' or v_par.is_postable
     or exists (select 1 from public.ledger_accounts where tenant_id = public.current_tenant_id() and code = '5.2.11') then
    raise exception 'FALLA §16a: la depreciación no está en su grupo: % bajo %', v_acc.code, v_par.code;
  end if;
  v_n := (select count(*) from public.ledger_accounts where tenant_id = public.current_tenant_id());
  perform public.asset_seed_accounts(public.current_tenant_id());
  if (select count(*) from public.ledger_accounts where tenant_id = public.current_tenant_id()) <> v_n
     or (select account_id from public.ledger_role_accounts
          where tenant_id = public.current_tenant_id() and role = 'depreciation_expense') is distinct from v_acc.id then
    raise exception 'FALLA §16b: sembrar otra vez las cuentas de Activos cambió el plan';
  end if;
  perform pg_temp.manual(date '2025-03-31', 'Depreciación de marzo (CI D104)', '[["5.4.01", 10, 0], ["1.2.03", 0, 10]]');
  perform pg_temp.approve_all();
  v_r := public.acct_statements(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if (select count(*) from jsonb_array_elements(v_r->'income_statement'->'rows') x
       where x->>'code' = '5.4.01' and x->>'section' = 'operating_expense' and (x->>'amount')::numeric = 10) <> 1
     or (v_r->'income_statement'->>'expenses')::numeric is distinct from 10
     or (v_r->'financial_position'->>'balanced')::boolean is distinct from true then
    raise exception 'FALLA §16c: los estados no suman la depreciación en los gastos: %', v_r->'income_statement';
  end if;
  raise notice 'D104 la depreciación en su propio grupo (16): OK';
end $$;
rollback;

-- 17) Lote 4 (p3; migración 20261103123000): en «Clasificar gastos,
--     movimientos de caja y compras» lo que no tiene cuenta va primero en
--     cada bloque, del más nuevo al más viejo, y después lo clasificado (el
--     Resumen manda ahí a clasificar lo que no deja cerrar el mes). Sin la
--     migración, lo sin cuenta quedaba al final. Los movimientos y las
--     compras de la base se dejan fuera dentro de la transacción.
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
delete from public.cash_movements;
delete from public.purchases;
set local session_replication_role = origin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_s     uuid;
  v_new   uuid;
  v_old   uuid;
  v_cls   uuid;
  v_pnew  uuid;
  v_pold  uuid;
  v_pcls  uuid;
  v_r     jsonb;
  v_ids   text;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  v_s := pg_temp.session(current_date - 10, 50, 50, v_owner);
  -- El clasificado es el más nuevo: con la v2 iba primero.
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s, 'out', 3, 'CI clasificado', v_owner, now() - interval '2 days') returning id into v_cls;
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s, 'in', 4, 'CI sin cuenta nuevo', v_owner, now() - interval '5 days') returning id into v_new;
  insert into public.cash_movements (session_id, kind, amount, reason, created_by, created_at)
  values (v_s, 'in', 5, 'CI sin cuenta viejo', v_owner, now() - interval '9 days') returning id into v_old;
  insert into public.purchases (item_name, quantity, unit, unit_price, purchased_at, scope)
  values ('CI compra clasificada', 1, 'unidad', 7, now() - interval '1 day', 'restaurante') returning id into v_pcls;
  insert into public.purchases (item_name, quantity, unit, unit_price, purchased_at, scope)
  values ('CI compra sin cuenta nueva', 1, 'unidad', 8, now() - interval '3 days', 'restaurante') returning id into v_pnew;
  insert into public.purchases (item_name, quantity, unit, unit_price, purchased_at, scope)
  values ('CI compra sin cuenta vieja', 1, 'unidad', 9, now() - interval '6 days', 'restaurante') returning id into v_pold;
  insert into public.journal_source_accounts (source_type, source_id, account_id, set_by)
  values ('cash_movement', v_cls, pg_temp.acct('5.3.02'), v_owner),
         ('purchase', v_pcls, pg_temp.acct('5.3.02'), v_owner);
  v_r := public.acct_classification_list();
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA §17: la lista no abrió: %', v_r; end if;
  select string_agg(x->>'id', ',' order by n) into v_ids
    from jsonb_array_elements(v_r->'cash_movements') with ordinality as t(x, n);
  if v_ids is distinct from concat_ws(',', v_new, v_old, v_cls) then
    raise exception 'FALLA §17a: los movimientos de caja sin cuenta no van primero: %',
      (select jsonb_agg(x->>'reason' order by n) from jsonb_array_elements(v_r->'cash_movements') with ordinality as t(x, n));
  end if;
  select string_agg(x->>'id', ',' order by n) into v_ids
    from jsonb_array_elements(v_r->'purchases') with ordinality as t(x, n);
  if v_ids is distinct from concat_ws(',', v_pnew, v_pold, v_pcls) then
    raise exception 'FALLA §17b: las compras sin cuenta no van primero: %',
      (select jsonb_agg(x->>'item' order by n) from jsonb_array_elements(v_r->'purchases') with ordinality as t(x, n));
  end if;
  raise notice 'Lote 4 (p3) lo sin cuenta va primero al clasificar (17): OK';
end $$;
rollback;

-- 18) D120 (migración 20261104150000; docs/09): con el método perpetuo, una
--     compra ligada a un insumo entra a «Inventario de alimentos y bebidas»
--     (1.1.06) solo si sumó al stock. La que no sumó («Sumar
--     automáticamente al inventario» desmarcada) y la anterior a H05
--     (stock_applied NULL) van al costo de alimentos (5.1.01), como en
--     Finanzas («Compras no inventariadas»). Con todo aprobado, 1.1.06 es la
--     suma de los movimientos del insumo y 5.1.01 es lo que Finanzas resta
--     por costo de ventas y por compras no inventariadas. Sin la migración,
--     las dos compras ligadas que no sumaron se quedaban en 1.1.06 (20,20
--     contra 16,00 de los movimientos) y los libros restaban 4,00 de costo
--     contra 8,20 de Finanzas (ensayo con rollback del 4-nov). Las compras de
--     la base y sus movimientos de marzo de 2025 se dejan fuera dentro de la
--     transacción, como en 17).
begin;
select pg_temp.regimen_de_la_ci();
set local session_replication_role = replica;
delete from public.purchases;
delete from public.inventory_movements
 where at >= (date '2025-03-01')::timestamp at time zone 'America/Guayaquil'
   and at < (date '2025-04-01')::timestamp at time zone 'America/Guayaquil';
set local session_replication_role = origin;
do $$
declare
  v_owner uuid := pg_temp.mk_admin();
  v_at    timestamptz := (date '2025-03-12' + time '10:00') at time zone 'America/Guayaquil';
  v_item  uuid;
  v_in    uuid;
  v_out   uuid;
  v_old   uuid;
  v_r     jsonb;
  v_m     jsonb;
  v_inv   numeric;
  v_moves numeric;
  v_cost  numeric;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  update public.accounting_settings set inventory_method = 'perpetual' where tenant_id = public.current_tenant_id();
  insert into public.inventory_items (name, unit, quantity, category) values ('CI-D120 salsa', 'kg', 0, 'ci')
  returning id into v_item;
  -- D89 (F-317): compras de marzo de 2025, como una sesión de mantenimiento.
  perform set_config('ojo.purchase_backfill', 'on', true);
  -- 10 kg a 2,00 que suman al stock y 5 kg a 0,24 del mismo insumo sin sumar.
  v_r := public.register_purchase(jsonb_build_object('item_name', 'CI-D120 salsa', 'inventory_item_id', v_item,
           'quantity', 10, 'unit', 'kg', 'unit_price', 2.00, 'purchased_at', v_at), true);
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA §18: la compra que suma: %', v_r; end if;
  v_in := (v_r->>'purchase_id')::uuid;
  v_r := public.register_purchase(jsonb_build_object('item_name', 'CI-D120 salsa', 'inventory_item_id', v_item,
           'quantity', 5, 'unit', 'kg', 'unit_price', 0.24, 'purchased_at', v_at), false);
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA §18: la compra que no suma: %', v_r; end if;
  v_out := (v_r->>'purchase_id')::uuid;
  perform set_config('ojo.purchase_backfill', '', true);
  -- Una compra anterior a H05: ligada al insumo y sin saber si sumó.
  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, scope)
  values ('CI-D120 salsa', v_item, 1, 'kg', 3.00, v_at, 'restaurante') returning id into v_old;
  if (select stock_applied from public.purchases where id = v_out) is distinct from false
     or (select stock_applied from public.purchases where id = v_old) is not null
     or (select inventory_item_id from public.purchases where id = v_out) is distinct from v_item then
    raise exception 'FALLA §18: las compras no quedaron como el caso pide';
  end if;
  -- Una venta de 2 kg al promedio (2,00): 4,00 al costo de ventas del día.
  v_r := public.inventory_apply(v_item, 'venta', -2, null, gen_random_uuid(), null, null, v_at + interval '2 hours');
  if v_r->>'ok' is distinct from 'true' then raise exception 'FALLA §18: la venta: %', v_r; end if;

  -- a) Lo que cada compra debería tener en los libros.
  if public.acct_purchase_target(v_in)->'lines'
       is distinct from jsonb_build_array(
         jsonb_build_object('key', 'food_inventory', 'branch_id', public.default_branch_id(), 'amt', 20.00),
         jsonb_build_object('key', 'purchases_clearing', 'branch_id', public.default_branch_id(), 'amt', -20.00)) then
    raise exception 'FALLA §18a: la compra que sumó no va al inventario: %', public.acct_purchase_target(v_in);
  end if;
  if (select l->>'key' from jsonb_array_elements(public.acct_purchase_target(v_out)->'lines') l
       where (l->>'amt')::numeric > 0) is distinct from 'cost_of_sales_food' then
    raise exception 'FALLA §18a: la compra ligada que no sumó al stock no va al costo de alimentos: %',
      public.acct_purchase_target(v_out);
  end if;
  if (select l->>'key' from jsonb_array_elements(public.acct_purchase_target(v_old)->'lines') l
       where (l->>'amt')::numeric > 0) is distinct from 'cost_of_sales_food' then
    raise exception 'FALLA §18a: la compra anterior a H05 no va al costo de alimentos: %',
      public.acct_purchase_target(v_old);
  end if;

  -- b) Con todo aprobado, el inventario de los libros es el del stock.
  v_r := public.acct_generate(jsonb_build_object('from', '2025-03-01', 'to', '2025-03-31'));
  if v_r->>'ok' is distinct from 'true' or (v_r->>'error_count')::int is distinct from 0 then
    raise exception 'FALLA §18b: acct_generate: %', v_r;
  end if;
  perform pg_temp.approve_all();
  select coalesce(sum(l.debit - l.credit), 0) into v_inv
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where e.status = 'posted' and l.role = 'food_inventory';
  select coalesce(sum(total_cost), 0) into v_moves from public.inventory_movements where inventory_item_id = v_item;
  if v_inv is distinct from 16.00 or v_moves is distinct from 16.00 then
    raise exception 'FALLA §18b: el inventario de los libros (%) no es la suma de los movimientos (%)', v_inv, v_moves;
  end if;

  -- c) El costo de alimentos de los libros es el costo de Finanzas del mes.
  select coalesce(sum(l.debit - l.credit), 0) into v_cost
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
   where e.status = 'posted' and l.role = 'cost_of_sales_food';
  v_m := public.finance_pnl(date '2025-03-01', date '2025-03-31')->'months'->0;
  if v_cost is distinct from 8.20
     or (v_m->>'cogs')::numeric + (v_m->>'waste')::numeric + (v_m->>'purchases_expensed')::numeric
        is distinct from v_cost then
    raise exception 'FALLA §18c: el costo de los libros (%) no es el de Finanzas: %', v_cost, v_m;
  end if;
  raise notice 'D120 solo la compra que sumó al stock entra al inventario de los libros (18): OK';
end $$;
rollback;

-- 19) D121 (al integrar el lote 6; docs/09): acct_purchase_target v4 junta
--     D117 y D120. Una compra de otra sucursal, de otra entidad legal, se
--     asienta en su sucursal y en esa entidad (D117), y va al inventario
--     solo si sumó al stock (D120). Falla con la v3 de D120 sola (la compra
--     queda en la principal) y con la v3 de D117 sola (la que no sumó va al
--     inventario). El caso mira lo que cada compra debería tener en los
--     libros, sin generar ni aprobar.
begin;
select pg_temp.regimen_de_la_ci();
do $$
declare
  v_owner  uuid := pg_temp.mk_admin();
  v_at     timestamptz := (date '2025-03-12' + time '10:00') at time zone 'America/Guayaquil';
  v_entity uuid;
  v_branch uuid;
  v_item   uuid;
  v_in     uuid;
  v_out    uuid;
  v_t      jsonb;
begin
  perform pg_temp.as_user(v_owner);
  perform pg_temp.books(date '2025-03-01');
  update public.accounting_settings set inventory_method = 'perpetual' where tenant_id = public.current_tenant_id();
  insert into public.legal_entities (legal_name) values ('CI-D121 entidad 2') returning id into v_entity;
  insert into public.branches (legal_entity_id, name, status) values (v_entity, 'CI-D121 sucursal', 'active')
  returning id into v_branch;
  insert into public.inventory_items (name, unit, quantity, category) values ('CI-D121 salsa', 'kg', 0, 'ci')
  returning id into v_item;
  -- Dos compras del insumo en esa sucursal: una que sumó al stock y otra que no.
  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, scope,
                                branch_id, stock_applied)
  values ('CI-D121 salsa', v_item, 10, 'kg', 2.00, v_at, 'restaurante', v_branch, true) returning id into v_in;
  insert into public.purchases (item_name, inventory_item_id, quantity, unit, unit_price, purchased_at, scope,
                                branch_id, stock_applied)
  values ('CI-D121 salsa', v_item, 5, 'kg', 0.24, v_at, 'restaurante', v_branch, false) returning id into v_out;

  v_t := public.acct_purchase_target(v_in);
  if v_t->>'branch' is distinct from v_branch::text or v_t->>'entity' is distinct from v_entity::text
     or v_t->'lines' is distinct from jsonb_build_array(
          jsonb_build_object('key', 'food_inventory', 'branch_id', v_branch, 'amt', 20.00),
          jsonb_build_object('key', 'purchases_clearing', 'branch_id', v_branch, 'amt', -20.00)) then
    raise exception 'FALLA §19a: la compra que sumó debía ir al inventario de su sucursal y de su entidad: %', v_t;
  end if;
  v_t := public.acct_purchase_target(v_out);
  if v_t->>'branch' is distinct from v_branch::text or v_t->>'entity' is distinct from v_entity::text
     or v_t->'lines' is distinct from jsonb_build_array(
          jsonb_build_object('key', 'cost_of_sales_food', 'branch_id', v_branch, 'amt', 1.20),
          jsonb_build_object('key', 'purchases_clearing', 'branch_id', v_branch, 'amt', -1.20)) then
    raise exception 'FALLA §19b: la compra que no sumó debía ir al costo de su sucursal y de su entidad: %', v_t;
  end if;
  raise notice 'D121 la compra de otra sucursal, en su entidad y al inventario solo si sumó (19): OK';
end $$;
rollback;
