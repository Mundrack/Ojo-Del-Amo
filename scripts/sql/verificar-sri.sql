-- =====================================================================
-- H25 · Pruebas de facturación como postgres (CI, docs/22 §5.1).
--
-- 1) El dígito verificador de la clave de acceso: el ejemplo de la ficha
--    técnica (41261533 → 6), los dos ejemplos que la ficha trae mal (dan 0
--    y 5) y 24 claves fijas. tests/unit/sri.test.ts lee esta misma lista y
--    la compara con la gemela en TypeScript: así el SQL y el TS no se
--    separan.
-- 2) La tarifa por fecha: 15 % general; negocio popular al 0 %; no objeto
--    y exento con sus códigos; un decreto del 8 % solo con catastro.
-- 3) Una factura de producción no se borra antes de 7 años; una de pruebas
--    sí. Todo dentro de una transacción que se deshace.
-- 4) H27: la purga (invoices_expired y purge_invoice) toca las de
--    producción con más de 7 años (fechas simuladas) y, desde D101
--    (F-372), las de pruebas pasado el plazo del contacto: una de pruebas
--    nace con esa fecha, la vencida se purga con sus líneas y la vigente no.
-- 5) H27: notas de crédito. Cancelar un pedido facturado deja su solicitud
--    (bloqueada si la factura fue a consumidor final); las notas de una
--    factura no pasan su total (P6b); reactivar el pedido la descarta; una
--    nota sin motivo ni factura no entra; y sin ser el dueño issue_credit_note no emite nada.
-- 6) 3.1, el envío inmediato: con Vault y pg_net sembrados dentro de la
--    transacción (y deshechos), un cobro que se deshace no deja nada en la
--    cola de pg_net; una venta que no se pudo facturar tampoco despierta al
--    firmador; dos cobros que sí se facturan en la misma transacción dejan
--    una sola petición, con origin = cobro y el id de la primera factura
--    (la Edge Function la reserva antes que el resto de la cola). Toda venta
--    cobrada se factura, también a consumidor final.
-- 7) 3.1, la cola sin duplicados: la reserva (sri_claim_invoices) no
--    entrega dos veces la misma factura, respeta el próximo intento salvo
--    que se fuerce, solo toma una devuelta si se la nombra y se fuerza,
--    nunca una autorizada, y nada con el módulo apagado; de a 10 por
--    defecto y nunca más de 50 (con 61 sembradas); una reserva vencida a
--    mitad de una tanda vuelve a entregarse (por eso la Edge Function
--    reserva de una en una); «enviar todo lo pendiente» (sri_queue_authorize)
--    cuenta como due solo lo que se puede enviar ahora y lo lista primero;
--    record_invoice_result la libera, es
--    monotónica (una autorizada no vuelve a firmada), guarda sent_at,
--    rejected_at (la primera), el origen y el actor; la espera entre
--    intentos nunca pasa de 15 minutos.
-- 8) 3.1, la venta cobrada sin comprobante: el mensaje real de la base (el
--    tope de consumidor final, la configuración incompleta), y se resuelve
--    sola al facturarse, al cancelarse o al revertirse el cobro; si se cobra
--    otra vez y falla, se reabre, y también al reactivar un pedido cobrado
--    (que, si no tenía factura, se factura). La marca de la semilla de
--    demostración no exime a nadie (desde F-18, tampoco al dueño): creado ya
--    cobrado o cobrado en el mismo cambio que le fija la fecha, con «Cobrar»
--    del panel, por otra persona o sin sesión, se factura. Ni un pedido
--    cancelado ni el módulo apagado dejan fila; borrar el pedido la borra.
-- 9) 3b.3, la tarjeta en línea en la factura: el tipo de tarjeta que aprobó
--    PayPhone (débito 16, crédito 19); sin tipo conocido, el de
--    Configuración → Facturación.
--
-- En 6–9 la factura automática es un trigger diferido: corre al confirmar
-- la transacción, y estas pruebas la deshacen. pg_temp.paid_order arma el
-- pedido con el trigger diferido y después pasa a «immediate», que lo corre
-- en el acto (SET CONSTRAINTS es retroactivo).
-- =====================================================================
\set ON_ERROR_STOP on

do $$
declare r record;
begin
  for r in select * from (values
      ('41261533', 6),
      ('040320130117681535300011001501000000008123456781', 0),
      ('211120240117600132100011001001000001117123456781', 5),
      ('644648222622028286280446202488646002800646484840', 6),
      ('428462884280062424842262002446660442802880848062', 8),
      ('200846608028266428808064044824068206202646660408', 1),
      ('228248442628882264488022282820086040866666422006', 2),
      ('226022600628248464048448684068680822482680862604', 9),
      ('466640020666844086826688086608404608082064428266', 0),
      ('084406888460228644682808606644606406804808062244', 0),
      ('004006202846064266826296626608060420864466008668', 3),
      ('600242046600286628284088884402488204068488288800', 0),
      ('468426484440402000624282660068228622866000220862', 1),
      ('260886448442620482604866434846682286244688226240', 7),
      ('464668424246444088462284224286204620446840884606', 2),
      ('404802482200244666600824640288266024468440804446', 2),
      ('208604468048286464464868240666426080888646482882', 8),
      ('268804822442260262226228248660266864660888206086', 8),
      ('266228026808848888608828826020482244000802244862', 8),
      ('822284868424288064804004068448640200464860086246', 5),
      ('486006604484480208824426466840260004008406426482', 8),
      ('802460868004420080848066266062408028662648424244', 6),
      ('064010224068824860626648066464228622644440406840', 1),
      ('668468280466868062006444004068422068848864644024', 1),
      ('060228624006460624264040620208624688884240848000', 9),
      ('628200226866680046404846428222660066602646806086', 3),
      ('460284464622462848226640608864206068268800606224', 9)
    ) as t(d, expected) loop
    if public.sri_access_key_check_digit(r.d) <> r.expected then
      raise exception 'dígito verificador: % dio %, se esperaba %',
        r.d, public.sri_access_key_check_digit(r.d), r.expected;
    end if;
  end loop;
  raise notice 'dígito verificador: OK';
end $$;

begin;
do $$
declare
  v_rate numeric;
  v_code text;
begin
  select rate, code into v_rate, v_code from public.sri_tax_rate('general', current_date, 'general', false);
  if v_rate <> 15 or v_code <> '4' then raise exception 'general: % %', v_rate, v_code; end if;
  select rate, code into v_rate, v_code from public.sri_tax_rate('general', current_date, 'rimpe_popular', false);
  if v_rate <> 0 or v_code <> '0' then raise exception 'negocio popular: % %', v_rate, v_code; end if;
  select rate, code into v_rate, v_code from public.sri_tax_rate('not_subject', current_date, 'general', false);
  if v_code <> '6' then raise exception 'no objeto: %', v_code; end if;
  select rate, code into v_rate, v_code from public.sri_tax_rate('exempt', current_date, 'general', false);
  if v_code <> '7' then raise exception 'exento: %', v_code; end if;
  insert into public.tax_rate_periods (starts_on, ends_on, rate, sri_code, tourism_only, decree)
  values (current_date, current_date, 8, '8', true, 'Prueba de la CI');
  select rate, code into v_rate, v_code from public.sri_tax_rate('general', current_date, 'general', true);
  if v_rate <> 8 or v_code <> '8' then raise exception 'feriado con catastro: % %', v_rate, v_code; end if;
  select rate, code into v_rate, v_code from public.sri_tax_rate('general', current_date, 'general', false);
  if v_rate <> 15 or v_code <> '4' then raise exception 'feriado sin catastro: % %', v_rate, v_code; end if;
  raise notice 'tarifas por fecha: OK';
end $$;
rollback;

begin;
do $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers where branch_id = v_branch and kind = 'pos' limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where id = v_branch);
  v_estab    uuid;
  v_point2   uuid;
  v_point1   uuid;
  v_inv2     uuid;
  v_inv1     uuid;
begin
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '901', 2, '01')
  on conflict (cash_register_id, environment, doc_type) do update set code = excluded.code
  returning id into v_point2;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '901', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do update set code = excluded.code
  returning id into v_point1;
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, keep_until)
  values (v_entity, v_point2, 2, '001', '901', 1, repeat('1', 49), current_date, '{}', '07',
          '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]', current_date + interval '7 years')
  returning id into v_inv2;
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  values (v_entity, v_point1, 1, '001', '901', 1, repeat('2', 49), current_date, '{}', '07',
          '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]')
  returning id into v_inv1;
  begin
    delete from public.electronic_invoices where id = v_inv2;
    raise exception 'se borró una factura de producción antes de 7 años';
  exception when sqlstate 'P0001' then
    if sqlerrm not like '%7 años%' then raise; end if;
  end;
  delete from public.electronic_invoices where id = v_inv1;
  if exists (select 1 from public.electronic_invoices where id = v_inv1) then
    raise exception 'no se pudo borrar una factura de pruebas';
  end if;
  raise notice 'conservación de 7 años: OK';
end $$;
rollback;

begin;
do $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers where branch_id = v_branch and kind = 'pos' limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where id = v_branch);
  v_estab    uuid;
  v_point    uuid;
  v_old      uuid;
  v_new      uuid;
  v_list     jsonb;
  -- D101 (F-372): las de pruebas.
  v_point1   uuid;
  v_test_old uuid;
  v_test_new uuid;
  v_days     int := coalesce((select public.try_int(value #>> '{}') from public.app_settings
                               where key = 'contact_retention_days'), 90);
begin
  -- D101 (F-372): desde que las facturas de pruebas caducan, la base puede
  -- traer otras ya vencidas (la del dueño, cientos sembradas): dentro de esta
  -- transacción pasan a mañana, para medir solo las de este bloque.
  update public.electronic_invoices set keep_until = (now() at time zone 'America/Guayaquil')::date + 1
   where keep_until <= (now() at time zone 'America/Guayaquil')::date;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '901', 2, '01')
  on conflict (cash_register_id, environment, doc_type) do update set code = excluded.code
  returning id into v_point;
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, keep_until, xml_path)
  values (v_entity, v_point, 2, '001', '901', 7, repeat('3', 49), current_date - interval '7 years 1 day', '{}',
          '07', '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]', current_date - 1, '2/' || repeat('3', 49) || '.xml')
  returning id into v_old;
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, keep_until)
  values (v_entity, v_point, 2, '001', '901', 8, repeat('4', 49), current_date, '{}',
          '07', '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]', current_date + interval '7 years')
  returning id into v_new;
  v_list := public.invoices_expired(50);
  if jsonb_array_length(v_list) <> 1 or v_list->0->>'id' <> v_old::text
     or not (v_list->0->'paths') ? ('2/' || repeat('3', 49) || '.xml') then
    raise exception 'invoices_expired devolvió %', v_list;
  end if;
  if not public.purge_invoice(v_old) then
    raise exception 'no se purgó la factura vencida';
  end if;
  if public.purge_invoice(v_new) or not exists (select 1 from public.electronic_invoices where id = v_new) then
    raise exception 'se purgó una factura que todavía no cumple 7 años';
  end if;
  -- D101 (F-372): una de pruebas nace con el plazo del contacto; la vencida
  -- sale en la lista y se purga con sus líneas; la vigente no.
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '901', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do update set code = excluded.code
  returning id into v_point1;
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, keep_until, xml_path)
  values (v_entity, v_point1, 1, '001', '901', 7, repeat('5', 49), current_date - v_days - 1, '{}',
          '07', '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]', current_date - 1, '1/' || repeat('5', 49) || '.xml')
  returning id into v_test_old;
  insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity, unit_price,
    subtotal, rate_code, rate, tax_base, tax_value)
  values (v_test_old, 1, 'CI', 'Plato CI', 1, 1, 1, '4', 15, 1, 0.15);
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  values (v_entity, v_point1, 1, '001', '901', 8, repeat('6', 49), current_date, '{}',
          '07', '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]')
  returning id into v_test_new;
  if (select keep_until from public.electronic_invoices where id = v_test_new) is distinct from current_date + v_days then
    raise exception 'una factura de pruebas no nació con el plazo del contacto (% días): %', v_days,
      (select keep_until from public.electronic_invoices where id = v_test_new);
  end if;
  v_list := public.invoices_expired(50);
  if jsonb_array_length(v_list) <> 1 or v_list->0->>'id' <> v_test_old::text
     or not (v_list->0->'paths') ? ('1/' || repeat('5', 49) || '.xml') then
    raise exception 'invoices_expired no trae la de pruebas vencida: %', v_list;
  end if;
  -- La lectura va en otra sentencia: una sola no ve lo que borra la función que llama.
  if not public.purge_invoice(v_test_old) then
    raise exception 'no se purgó la de pruebas vencida';
  end if;
  if exists (select 1 from public.electronic_invoice_lines where invoice_id = v_test_old)
     or not exists (select 1 from public.audit_log a where a.action = 'sri.invoice_purged'
                     and a.target_id = v_test_old::text and a.detail->>'environment' = '1') then
    raise exception 'no se purgó la de pruebas vencida con sus líneas (ni quedó en la bitácora con su ambiente)';
  end if;
  if public.purge_invoice(v_test_new) or not exists (select 1 from public.electronic_invoices where id = v_test_new) then
    raise exception 'se purgó una de pruebas dentro de su plazo';
  end if;
  raise notice 'purga de los 7 años y de las de pruebas a su plazo: OK';
end $$;
rollback;

begin;
do $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers where branch_id = v_branch and kind = 'pos' limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where id = v_branch);
  v_estab    uuid;
  v_point    uuid;
  v_order1   uuid;
  v_order2   uuid;
  v_inv1     uuid;
  v_inv2     uuid;
  v_req      record;
  v_result   jsonb;
begin
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '902', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do update set code = excluded.code
  returning id into v_point;
  insert into public.orders (customer_name) values ('CI nota de crédito') returning id into v_order1;
  insert into public.orders (customer_name) values ('CI consumidor final') returning id into v_order2;
  insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  values (v_order1, v_entity, v_point, 1, '001', '902', 11, repeat('5', 49), current_date, 'autorizada', '{}',
          '04', '1790000000001', 'Empresa CI', 1, 0.15, 1.15, '01', '[]')
  returning id into v_inv1;
  insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  values (v_order2, v_entity, v_point, 1, '001', '902', 12, repeat('6', 49), current_date, 'autorizada', '{}',
          '07', '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]')
  returning id into v_inv2;

  -- Cancelar y después reembolsar: una sola solicitud abierta por factura.
  update public.orders set status = 'cancelada' where id = v_order1;
  update public.orders set payment_status = 'reembolsada' where id = v_order1;
  select * into v_req from public.credit_note_requests where invoice_id = v_inv1;
  if v_req.status is distinct from 'pendiente' or v_req.cause <> 'cancelada'
     or (select count(*) from public.credit_note_requests where invoice_id = v_inv1) <> 1 then
    raise exception 'la solicitud de nota de crédito no quedó pendiente y única: %', row_to_json(v_req);
  end if;
  update public.orders set status = 'cancelada' where id = v_order2;
  select * into v_req from public.credit_note_requests where invoice_id = v_inv2;
  if v_req.status is distinct from 'bloqueada' or v_req.note not like '%consumidor final%' then
    raise exception 'la factura a consumidor final no dejó la solicitud bloqueada: %', row_to_json(v_req);
  end if;
  -- Reactivado el pedido, su solicitud abierta se descarta sola.
  update public.orders set status = 'nueva' where id = v_order2;
  if (select status from public.credit_note_requests where invoice_id = v_inv2) <> 'descartada' then
    raise exception 'al reactivar el pedido su solicitud siguió abierta';
  end if;

  -- Sin ser el dueño, issue_credit_note no emite (postgres no tiene sesión).
  v_result := public.issue_credit_note(jsonb_build_object('invoice_id', v_inv1, 'reason', 'Pedido cancelado'));
  if v_result->>'error' <> 'forbidden' then
    raise exception 'issue_credit_note sin sesión devolvió %', v_result;
  end if;

  -- Una nota de crédito necesita la factura que modifica y su motivo.
  begin
    insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, doc_type,
      establishment_code, emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
      buyer_name, subtotal, tax_total, total, payment_code, totals_by_rate)
    values (v_order1, v_entity, v_point, 1, '04', '001', '902', 13, repeat('7', 49), current_date, '{}', '04',
            '1790000000001', 'Empresa CI', 1, 0.15, 1.15, '01', '[]');
    raise exception 'entró una nota de crédito sin la factura que modifica';
  exception when check_violation then null;
  end;
  insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, doc_type,
    establishment_code, emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, subtotal, tax_total, total, payment_code, totals_by_rate, modifies_invoice_id, modified_number,
    modified_issue_date, reason)
  values (v_order1, v_entity, v_point, 1, '04', '001', '902', 14, repeat('8', 49), current_date, '{}', '04',
          '1790000000001', 'Empresa CI', 1, 0.15, 1.15, '01', '[]', v_inv1, '001-902-000000011', current_date,
          'Pedido cancelado');
  begin
    insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment, doc_type,
      establishment_code, emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
      buyer_name, subtotal, tax_total, total, payment_code, totals_by_rate, modifies_invoice_id, modified_number,
      modified_issue_date, reason)
    values (v_order1, v_entity, v_point, 1, '04', '001', '902', 15, repeat('9', 49), current_date, '{}', '04',
            '1790000000001', 'Empresa CI', 1, 0.15, 1.15, '01', '[]', v_inv1, '001-902-000000011', current_date,
            'Otra vez');
    raise exception 'entró una segunda nota de crédito que pasa el total de la factura';
  -- P6b: varias notas por factura, pero su suma no pasa la factura.
  exception when raise_exception then null;
  end;
  -- El pedido sigue teniendo una sola factura.
  begin
    insert into public.electronic_invoices (order_id, legal_entity_id, emission_point_id, environment,
      establishment_code, emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
      buyer_name, subtotal, tax_total, total, payment_code, totals_by_rate)
    values (v_order1, v_entity, v_point, 1, '001', '902', 16, repeat('1', 49), current_date, '{}', '07',
            '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]');
    raise exception 'entró una segunda factura para el mismo pedido';
  exception when unique_violation then null;
  end;
  raise notice 'notas de crédito (solicitud, bloqueo, tope de la suma): OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3.1 · ayudantes de 6) a 8) (temporales de la sesión)
-- ---------------------------------------------------------------------
-- El emisor listo para facturar en el ambiente de pruebas, con el tope de
-- consumidor final que pida la prueba. Devuelve el punto de emisión de la
-- caja principal (el que usa prepare_invoice para un pedido del local).
create or replace function pg_temp.billing_ready(p_cap numeric default 50)
returns uuid language plpgsql as $$
declare
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid := (select id from public.cash_registers
                       where branch_id = (select id from public.branches where is_default limit 1)
                         and kind = 'pos' and active order by created_at limit 1);
  v_estab    uuid;
begin
  insert into public.module_switches (key, enabled) values ('module_facturacion', true)
  on conflict (tenant_id, key) do update set enabled = true;
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'Prueba de la CI', 1, p_cap)
  on conflict (legal_entity_id) do update
    set head_office_address = excluded.head_office_address, environment = 1,
        final_consumer_cap = p_cap, tourism_registry = false, service_charge_pct = 0;
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do update set address = excluded.address
  returning id into v_estab;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '931', 1, '01')
  on conflict (cash_register_id, environment, doc_type) do nothing;
  return (select id from public.sri_emission_points
           where cash_register_id = v_register and environment = 1 and doc_type = '01');
end $$;

-- Un pedido cobrado del local, con un plato del total pedido. El trigger de
-- la factura automática queda diferido mientras se arma el pedido y corre al
-- pasar a «immediate», como al confirmar la transacción del cobro.
create or replace function pg_temp.paid_order(p_total numeric, p_ref uuid default null)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  set constraints all deferred;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, client_ref)
  values ('CI 3.1', 'restaurante', 'entregado', 'pagada', 'efectivo', p_total, p_total,
          (select id from public.branches where is_default limit 1), p_ref)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'Plato CI', 1, p_total, p_total);
  set constraints all immediate;
  return v_id;
end $$;

-- Una sesión simulada (auth.uid() lee el «sub» de los claims; aal2 por si la
-- base exige MFA al dueño). Null = sin sesión, como postgres.
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;

-- Una cuenta de dueño (perfil admin) para la prueba.
create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sri-owner-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

-- Un pedido del local sin cobrar, con la marca que se le pida.
create or replace function pg_temp.unpaid_order(p_total numeric, p_ref uuid default null)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total,
                             branch_id, client_ref)
  values ('CI 3.1 por cobrar', 'restaurante', 'entregado', 'pendiente', 'efectivo', p_total, p_total,
          (select id from public.branches where is_default limit 1), p_ref)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_id, 'Plato CI', 1, p_total, p_total);
  return v_id;
end $$;

-- Una marca de la semilla con un final al azar (la base local puede tener la
-- semilla cargada).
create or replace function pg_temp.demo_ref() returns uuid language sql as $$
  select ('de300000-d3a0-4000-8000-' || substr(md5(clock_timestamp()::text || random()::text), 1, 12))::uuid;
$$;

-- Una factura de prueba en un estado dado (sin pedido), para la cola.
create or replace function pg_temp.queued_invoice(p_point uuid, p_n int, p_status text default 'pendiente')
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, status, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  select (select legal_entity_id from public.branches where is_default limit 1), p.id, 1, e.code, p.code,
         900000000 + p_n, '31' || lpad(p_n::text, 47, '0'), current_date, p_status, '{}', '07',
         '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]'
    from public.sri_emission_points p join public.sri_establishments e on e.id = p.establishment_id
   where p.id = p_point
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 6) 3.1 · El envío inmediato al cobrar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_before bigint;
  v_o1     uuid;
  v_o2     uuid;
  v_o3     uuid;
  v_o4     uuid;
  v_req    record;
  v_body   jsonb;
begin
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §6: sin pg_net en esta base';
    return;
  end if;
  perform pg_temp.billing_ready(50);
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
    perform vault.create_secret('token-de-prueba-3-1-envio-inmediato', 'jobs_dispatch_token');
  end if;
  select count(*) into v_before from net.http_request_queue;

  -- a) Un cobro que se deshace no deja nada: la petición se encola en la
  --    misma transacción y se va con ella.
  begin
    v_o1 := pg_temp.paid_order(12.00);
    if not exists (select 1 from public.electronic_invoices where order_id = v_o1 and buyer_id_type = '07') then
      raise exception 'FALLA §6: la venta a consumidor final no se facturó sola';
    end if;
    if (select count(*) from net.http_request_queue) <> v_before + 1 then
      raise exception 'FALLA §6: el cobro no encoló el envío inmediato';
    end if;
    raise exception 'deshacer el cobro';
  exception when raise_exception then
    if sqlerrm <> 'deshacer el cobro' then
      raise;
    end if;
  end;
  if (select count(*) from net.http_request_queue) <> v_before
     or exists (select 1 from public.electronic_invoices where order_id = v_o1) then
    raise exception 'FALLA §6: un cobro deshecho dejó su petición o su factura';
  end if;

  -- b) Una venta que no se pudo facturar (pasa del tope de consumidor
  --    final) no despierta al firmador: queda «cobrada sin comprobante».
  v_o2 := pg_temp.paid_order(60.00);
  if exists (select 1 from public.electronic_invoices where order_id = v_o2)
     or (select count(*) from net.http_request_queue) <> v_before
     or not exists (select 1 from public.uninvoiced_sales where order_id = v_o2 and resolved_at is null) then
    raise exception 'FALLA §6: la venta de 60 a consumidor final se facturó o despertó al firmador';
  end if;

  -- c) Dos cobros que sí se facturan en la misma transacción: una sola
  --    petición a sri-invoices, con origin = cobro y el token de Vault.
  v_o3 := pg_temp.paid_order(12.00);
  v_o4 := pg_temp.paid_order(15.00);
  if (select count(*) from public.electronic_invoices
       where order_id in (v_o3, v_o4) and doc_type = '01' and status = 'pendiente') <> 2 then
    raise exception 'FALLA §6: los dos cobros no dejaron su factura pendiente';
  end if;
  if (select count(*) from net.http_request_queue) <> v_before + 1 then
    raise exception 'FALLA §6: dos cobros en una transacción dejaron % peticiones (se espera 1)',
      (select count(*) from net.http_request_queue) - v_before;
  end if;
  select * into v_req from net.http_request_queue order by id desc limit 1;
  v_body := convert_from(v_req.body, 'UTF8')::jsonb;
  if v_req.url not like '%/sri-invoices' or v_body->>'action' <> 'process_queue'
     or v_body->>'origin' <> 'cobro' or v_req.headers->>'x-dispatch-token' is null then
    raise exception 'FALLA §6: la petición del envío inmediato no es la esperada: % %', v_req.url, v_body;
  end if;
  -- La factura del cobro que la despertó va en la petición: la Edge Function
  -- la reserva antes que el resto de la cola (aunque haya atraso).
  if v_body->'invoice_ids' is distinct from jsonb_build_array(
       (select id from public.electronic_invoices where order_id = v_o3 and doc_type = '01')) then
    raise exception 'FALLA §6: la petición no lleva la factura del cobro: %', v_body;
  end if;
  raise notice 'OK §6: el cobro despierta al firmador en el acto (una vez por transacción, con su factura primero) y nada sale si se deshace';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) 3.1 · La reserva de la cola, el resultado monotónico y el tope
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_point uuid;
  v_a     uuid;
  v_b     uuid;
  v_c     uuid;
  v_d     uuid;
  v_e     uuid;
  v_f     uuid;
  v_g     uuid;
  v_h     uuid;
  v_q1    jsonb;
  v_q2    jsonb;
  v_q3    jsonb;
  v_n     int;
  v_ids   uuid[];
  v_r     jsonb;
  v_inv   public.electronic_invoices%rowtype;
  v_actor uuid := gen_random_uuid();
  v_past  timestamptz := now() - interval '3 hours';
begin
  v_point := pg_temp.billing_ready(50);
  v_a := pg_temp.queued_invoice(v_point, 1);
  v_b := pg_temp.queued_invoice(v_point, 2);
  v_c := pg_temp.queued_invoice(v_point, 3, 'devuelta');
  v_d := pg_temp.queued_invoice(v_point, 4);

  -- Con el módulo apagado no se reserva nada.
  update public.module_switches set enabled = false where key = 'module_facturacion';
  if cardinality(public.sri_claim_invoices(10, array[v_a, v_b, v_d], true)) <> 0 then
    raise exception 'FALLA §7: se reservó una factura con la facturación apagada';
  end if;
  update public.module_switches set enabled = true where key = 'module_facturacion';

  -- La reserva: la primera vez las entrega, la segunda ya no (otro proceso
  -- las tiene); lo reservado tampoco está en la cola del reloj.
  v_ids := public.sri_claim_invoices(10, array[v_a, v_b], false);
  if cardinality(v_ids) <> 2 or not (v_ids @> array[v_a, v_b]) then
    raise exception 'FALLA §7: la reserva no entregó las dos facturas: %', v_ids;
  end if;
  if cardinality(public.sri_claim_invoices(10, array[v_a, v_b], true)) <> 0
     or public.sri_due_invoices(50) && array[v_a, v_b] then
    raise exception 'FALLA §7: una factura reservada se volvió a entregar';
  end if;
  if (select count(*) from public.electronic_invoices where id in (v_a, v_b) and claimed_until > now()) <> 2 then
    raise exception 'FALLA §7: la reserva no quedó marcada';
  end if;

  -- Mientras avanza (firmada) sigue reservada; un corte la libera y la manda
  -- a esperar su próximo intento: sin forzar no se toma; forzada, sí.
  v_r := public.record_invoice_result(v_a, jsonb_build_object('service', 'firma', 'outcome', 'firmada',
           'status', 'firmada', 'origin', 'manual', 'actor', v_actor));
  if (select claimed_until from public.electronic_invoices where id = v_a) is null then
    raise exception 'FALLA §7: la firma liberó la reserva antes de terminar';
  end if;
  v_r := public.record_invoice_result(v_a, jsonb_build_object('service', 'recepcion', 'outcome', 'corte',
           'transient', true, 'origin', 'manual', 'actor', v_actor));
  select * into v_inv from public.electronic_invoices where id = v_a;
  if v_inv.claimed_until is not null or v_inv.next_attempt_at <= now() or v_inv.status <> 'firmada' then
    raise exception 'FALLA §7: el corte no liberó la reserva ni dejó el próximo intento: %', row_to_json(v_inv);
  end if;
  if cardinality(public.sri_claim_invoices(1, array[v_a], false)) <> 0
     or public.sri_claim_invoices(1, array[v_a], true) <> array[v_a] then
    raise exception 'FALLA §7: el próximo intento no se respetó sin forzar o no se pudo forzar';
  end if;
  if (select count(*) from public.electronic_invoice_attempts
       where invoice_id = v_a and origin = 'manual' and actor = v_actor) <> 2 then
    raise exception 'FALLA §7: los intentos no guardaron el origen y quién lo pidió';
  end if;

  -- «En proceso» con release: vuelve a la cola sin reserva.
  v_r := public.record_invoice_result(v_b, jsonb_build_object('service', 'autorizacion', 'outcome', 'EN PROCESO',
           'status', 'recibida', 'release', true, 'origin', 'reloj'));
  if (select claimed_until from public.electronic_invoices where id = v_b) is not null then
    raise exception 'FALLA §7: «en proceso» con release no liberó la reserva';
  end if;

  -- Una devuelta solo se toma nombrándola y forzando (la corrigió una persona).
  if public.sri_claim_invoices(50, null, true) @> array[v_c]
     or cardinality(public.sri_claim_invoices(1, array[v_c], false)) <> 0
     or public.sri_claim_invoices(1, array[v_c], true) <> array[v_c] then
    raise exception 'FALLA §7: una factura devuelta entró a la cola sola o no se pudo reenviar';
  end if;

  -- sent_at: la primera respuesta de recepción; rejected_at: la primera
  -- devolución (la segunda no la mueve).
  v_r := public.record_invoice_result(v_d, jsonb_build_object('service', 'recepcion', 'outcome', 'RECIBIDA',
           'status', 'recibida', 'origin', 'cobro'));
  if (select sent_at from public.electronic_invoices where id = v_d) is null then
    raise exception 'FALLA §7: la recepción no dejó sent_at';
  end if;
  v_r := public.record_invoice_result(v_d, jsonb_build_object('service', 'autorizacion',
           'outcome', 'NO AUTORIZADO', 'status', 'no_autorizada', 'origin', 'cobro'));
  update public.electronic_invoices set rejected_at = v_past where id = v_d;
  v_r := public.record_invoice_result(v_d, jsonb_build_object('service', 'recepcion', 'outcome', 'DEVUELTA',
           'status', 'devuelta', 'origin', 'manual'));
  if (select rejected_at from public.electronic_invoices where id = v_d) <> v_past then
    raise exception 'FALLA §7: rejected_at no es la primera devolución';
  end if;

  -- Monotónica: una autorizada no vuelve a firmada; el intento queda anotado.
  update public.electronic_invoices set status = 'autorizada', next_attempt_at = null where id = v_b;
  v_r := public.record_invoice_result(v_b, jsonb_build_object('service', 'firma', 'outcome', 'tarde',
           'status', 'firmada', 'origin', 'reintento'));
  if v_r->>'ignored' <> 'true' or (select status from public.electronic_invoices where id = v_b) <> 'autorizada'
     or not exists (select 1 from public.electronic_invoice_attempts
                     where invoice_id = v_b and outcome = 'tarde' and origin = 'reintento') then
    raise exception 'FALLA §7: un intento tardío sacó a la factura de autorizada: %', v_r;
  end if;

  -- Lo que llega mal se rechaza antes de castear: origen, estado y forma.
  if public.record_invoice_result(v_a, '{"origin": "otro"}'::jsonb)->>'error' <> 'invalid_input'
     or public.record_invoice_result(v_a, '{"status": "inventado"}'::jsonb)->>'error' <> 'invalid_input'
     or public.record_invoice_result(v_a, '[1]'::jsonb)->>'error' <> 'invalid_input'
     or public.record_invoice_result(v_a, '{"service": "firma", "transient": "no-es-booleano"}'::jsonb)->>'ok' <> 'true' then
    raise exception 'FALLA §7: record_invoice_result aceptó algo mal formado o se cayó con un booleano raro';
  end if;

  -- La espera entre intentos: 1, 2, 4, 8 y nunca más de 15 minutos.
  if public.sri_retry_delay(1) <> interval '1 minute' or public.sri_retry_delay(2) <> interval '2 minutes'
     or public.sri_retry_delay(4) <> interval '8 minutes' or public.sri_retry_delay(5) <> interval '15 minutes'
     or exists (select 1 from generate_series(1, 200) n where public.sri_retry_delay(n) > interval '15 minutes') then
    raise exception 'FALLA §7: la espera entre intentos pasa de 15 minutos';
  end if;
  -- Una autorizada nunca se entrega, ni nombrándola y forzando: no se vuelve
  -- a firmar ni a mandar (la Edge Function además mira el estado antes de
  -- firmar).
  if cardinality(public.sri_claim_invoices(1, array[v_b], true)) <> 0 then
    raise exception 'FALLA §7: la reserva entregó una factura autorizada';
  end if;

  -- Una reserva vencida a mitad de una tanda: la segunda de dos reservadas
  -- juntas vence (pasaron los 2 minutos mientras se procesaba la primera) y
  -- registrar un paso de la primera no la extiende, así otra corrida la toma.
  -- Es el límite real de reservar en grupo: por eso la Edge Function reserva
  -- de una en una, justo antes de procesarla.
  v_e := pg_temp.queued_invoice(v_point, 5);
  v_f := pg_temp.queued_invoice(v_point, 6);
  if cardinality(public.sri_claim_invoices(2, array[v_e, v_f], false)) <> 2 then
    raise exception 'FALLA §7: no se reservaron las dos de la tanda';
  end if;
  update public.electronic_invoices set claimed_until = now() - interval '1 second' where id = v_f;
  v_r := public.record_invoice_result(v_e, jsonb_build_object('service', 'firma', 'outcome', 'firmada',
           'status', 'firmada', 'origin', 'reloj'));
  if (select claimed_until from public.electronic_invoices where id = v_e) <= now()
     or public.sri_claim_invoices(1, array[v_f], false) <> array[v_f]
     or cardinality(public.sri_claim_invoices(1, array[v_e], true)) <> 0 then
    raise exception 'FALLA §7: la reserva vencida no volvió a la cola o la vigente no se extendió';
  end if;

  -- «Enviar todo lo pendiente» (sri_queue_authorize, como el dueño): `due`
  -- cuenta solo lo que se puede enviar ahora (lo que espera su próximo
  -- intento o está reservado no cuenta, así quien repite la llamada
  -- termina) y la lista trae primero lo que se puede enviar.
  v_g := pg_temp.queued_invoice(v_point, 7);
  v_h := pg_temp.queued_invoice(v_point, 8);
  perform pg_temp.as_user(pg_temp.mk_owner());
  v_q1 := public.sri_queue_authorize();
  update public.electronic_invoices set next_attempt_at = now() + interval '10 minutes' where id = v_g;
  v_q2 := public.sri_queue_authorize();
  perform public.sri_claim_invoices(1, array[v_h], false);
  v_q3 := public.sri_queue_authorize();
  perform pg_temp.as_user(null);
  if v_q1->>'ok' <> 'true'
     or (v_q2->>'due')::int <> (v_q1->>'due')::int - 1
     or (v_q2->>'pending')::int <> (v_q1->>'pending')::int
     or (v_q3->>'due')::int <> (v_q2->>'due')::int - 1
     or (v_q3->>'pending')::int <> (v_q2->>'pending')::int
     or (v_q3->'ids') ? v_h::text
     or not ((v_q2->'ids') ? v_h::text) then
    raise exception 'FALLA §7: sri_queue_authorize no cuenta como due solo lo enviable ahora: % / % / %',
      v_q1 - 'ids', v_q2 - 'ids', v_q3 - 'ids';
  end if;
  if (v_q2->'ids') ? v_g::text
     and (select min(o) from jsonb_array_elements_text(v_q2->'ids') with ordinality as t(id, o) where id = v_g::text)
       < (select min(o) from jsonb_array_elements_text(v_q2->'ids') with ordinality as t(id, o) where id = v_h::text) then
    raise exception 'FALLA §7: la lista de «enviar todo lo pendiente» trae lo que espera antes de lo enviable';
  end if;

  -- El tamaño de la tanda: 10 por defecto y nunca más de 50 de una vez, con
  -- más de 60 libres sembradas aquí (antes la prueba no podía fallar en una
  -- base con menos de 51 en cola).
  for v_n in 101 .. 161 loop
    perform pg_temp.queued_invoice(v_point, v_n);
  end loop;
  if cardinality(public.sri_claim_invoices(null, null, false)) <> 10 then
    raise exception 'FALLA §7: la reserva por defecto no entregó 10';
  end if;
  if cardinality(public.sri_claim_invoices(500, null, true)) <> 50 then
    raise exception 'FALLA §7: la reserva no se quedó en 50';
  end if;
  raise notice 'OK §7: la reserva de la cola, el resultado monotónico y el tope de 15 minutos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) 3.1 · La venta cobrada sin comprobante
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_o1     uuid;
  v_o2     uuid;
  v_o3     uuid;
  v_o4     uuid;
  v_o5     uuid;
  v_owner  uuid;
  v_row    public.uninvoiced_sales%rowtype;
  v_r      jsonb;
begin
  perform pg_temp.billing_ready(50);

  -- El tope de consumidor final: el cobro pasa y la venta queda con el
  -- mensaje de la base; con los datos del comprador se factura y se resuelve.
  v_o1 := pg_temp.paid_order(60.00);
  select * into v_row from public.uninvoiced_sales where order_id = v_o1;
  if v_row.order_id is null or v_row.error <> 'invalid_state' or v_row.message not like '%consumidor final%'
     or v_row.resolved_at is not null or v_row.attempts <> 1
     or v_row.branch_id is distinct from (select id from public.branches where is_default limit 1) then
    raise exception 'FALLA §8: la venta de 60 a consumidor final no quedó sin comprobante: %', row_to_json(v_row);
  end if;
  update public.orders set billing_type = 'factura', billing_id = '1790000000001', billing_name = 'Empresa CI'
   where id = v_o1;
  perform set_config('ojo.invoice_auto', '1', true);
  v_r := public.prepare_invoice(v_o1);
  perform set_config('ojo.invoice_auto', '', true);
  select * into v_row from public.uninvoiced_sales where order_id = v_o1;
  if v_r->>'ok' <> 'true' or v_row.resolution is distinct from 'facturada' or v_row.resolved_at is null then
    raise exception 'FALLA §8: facturarla no resolvió la venta sin comprobante: % %', v_r, row_to_json(v_row);
  end if;

  -- Cancelarla la resuelve (cancelada); revertir el cobro también, y si se
  -- vuelve a cobrar y falla otra vez, se reabre con un intento más.
  v_o2 := pg_temp.paid_order(60.00);
  update public.orders set status = 'cancelada' where id = v_o2;
  if (select resolution from public.uninvoiced_sales where order_id = v_o2) is distinct from 'cancelada' then
    raise exception 'FALLA §8: cancelar el pedido no resolvió su venta sin comprobante';
  end if;
  v_o3 := pg_temp.paid_order(60.00);
  update public.orders set payment_status = 'pendiente' where id = v_o3;
  if (select resolution from public.uninvoiced_sales where order_id = v_o3) is distinct from 'cancelada' then
    raise exception 'FALLA §8: revertir el cobro no resolvió la venta sin comprobante';
  end if;
  set constraints all deferred;
  update public.orders set payment_status = 'pagada' where id = v_o3;
  set constraints all immediate;
  select * into v_row from public.uninvoiced_sales where order_id = v_o3;
  if v_row.resolved_at is not null or v_row.resolution is not null or v_row.attempts <> 2 then
    raise exception 'FALLA §8: volver a cobrar sin poder facturar no reabrió la venta: %', row_to_json(v_row);
  end if;
  -- Borrar el pedido borra su fila.
  delete from public.orders where id = v_o2;
  if exists (select 1 from public.uninvoiced_sales where order_id = v_o2) then
    raise exception 'FALLA §8: la venta sin comprobante sobrevivió al pedido borrado';
  end if;

  -- Reactivar un pedido cobrado (revisión de 3.1): cobrado a 60, queda sin
  -- comprobante; cancelado, la fila se resuelve; reactivado, se reabre con
  -- otro intento (antes quedaba cobrado, activo y sin nada a la vista).
  v_o5 := pg_temp.paid_order(60.00);
  update public.orders set status = 'cancelada' where id = v_o5;
  set constraints all deferred;
  update public.orders set status = 'nueva' where id = v_o5;
  set constraints all immediate;
  select * into v_row from public.uninvoiced_sales where order_id = v_o5;
  if v_row.resolved_at is not null or v_row.resolution is not null or v_row.attempts <> 2 then
    raise exception 'FALLA §8: reactivar un pedido cobrado sin comprobante no reabrió su venta: %', row_to_json(v_row);
  end if;
  -- Cobrado mientras estaba cancelado (no se factura) y después reactivado:
  -- ahí se factura. Uno que ya tenía factura no saca otra al reactivarse.
  set constraints all deferred;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total, branch_id)
  values ('CI 3.1 cancelado y cobrado', 'restaurante', 'entregado', 'pendiente', 'efectivo', 12, 12,
          (select id from public.branches where is_default limit 1))
  returning id into v_o5;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_o5, 'Plato CI', 1, 12, 12);
  update public.orders set status = 'cancelada' where id = v_o5;
  update public.orders set payment_status = 'pagada' where id = v_o5;
  set constraints all immediate;
  if exists (select 1 from public.electronic_invoices where order_id = v_o5) then
    raise exception 'FALLA §8: se facturó un pedido cobrado mientras estaba cancelado';
  end if;
  set constraints all deferred;
  update public.orders set status = 'nueva' where id = v_o5;
  set constraints all immediate;
  if (select count(*) from public.electronic_invoices where order_id = v_o5 and doc_type = '01') <> 1 then
    raise exception 'FALLA §8: reactivar un pedido cobrado no lo facturó';
  end if;
  update public.orders set status = 'cancelada' where id = v_o5;
  set constraints all deferred;
  update public.orders set status = 'preparando' where id = v_o5;
  set constraints all immediate;
  if (select count(*) from public.electronic_invoices where order_id = v_o5) <> 1 then
    raise exception 'FALLA §8: reactivar un pedido ya facturado sacó otra factura';
  end if;

  -- La semilla de demostración (revisión de 3.1): la marca sola no exime,
  -- porque la manda el navegador. Desde F-18 (docs/41: «quitar de la base la
  -- exención de la semilla R37 y retirar su sembrador; B5 (demo:operacion)
  -- la reemplaza») tampoco exime al dueño: creado ya cobrado o cobrado en el
  -- mismo cambio que le fija la fecha (lo que hacía la semilla), se factura.
  v_owner := pg_temp.mk_owner();
  perform pg_temp.as_user(v_owner);
  v_o4 := pg_temp.paid_order(12.00, pg_temp.demo_ref());
  if not exists (select 1 from public.electronic_invoices where order_id = v_o4 and doc_type = '01')
     or exists (select 1 from public.uninvoiced_sales where order_id = v_o4) then
    raise exception 'FALLA §8: un pedido con la marca de la semilla creado ya cobrado por el dueño no se facturó (F-18)';
  end if;
  v_o4 := pg_temp.unpaid_order(12.00, pg_temp.demo_ref());
  set constraints all deferred;
  update public.orders set payment_status = 'pagada', created_at = now() - interval '30 days' where id = v_o4;
  set constraints all immediate;
  if not exists (select 1 from public.electronic_invoices where order_id = v_o4 and doc_type = '01')
     or exists (select 1 from public.uninvoiced_sales where order_id = v_o4) then
    raise exception 'FALLA §8: un pedido con la marca de la semilla cobrado por el dueño con su fecha no se facturó (F-18)';
  end if;
  -- «Cobrar» del panel (el dueño, sin tocar la fecha) sobre un pedido con la
  -- marca puesta a mano: se factura.
  v_o4 := pg_temp.unpaid_order(12.00, pg_temp.demo_ref());
  set constraints all deferred;
  update public.orders set payment_status = 'pagada' where id = v_o4;
  set constraints all immediate;
  if not exists (select 1 from public.electronic_invoices where order_id = v_o4 and doc_type = '01') then
    raise exception 'FALLA §8: «Cobrar» del dueño no facturó un pedido con la marca de la semilla';
  end if;
  -- Otra persona (el personal o un cliente), aunque cambie la fecha, y sin
  -- sesión: se factura.
  perform pg_temp.as_user(gen_random_uuid());
  v_o4 := pg_temp.paid_order(12.00, pg_temp.demo_ref());
  if not exists (select 1 from public.electronic_invoices where order_id = v_o4 and doc_type = '01') then
    raise exception 'FALLA §8: un pedido con la marca de la semilla cobrado por otra persona no se facturó';
  end if;
  v_o4 := pg_temp.unpaid_order(12.00, pg_temp.demo_ref());
  set constraints all deferred;
  update public.orders set payment_status = 'pagada', created_at = now() - interval '30 days' where id = v_o4;
  set constraints all immediate;
  if not exists (select 1 from public.electronic_invoices where order_id = v_o4 and doc_type = '01') then
    raise exception 'FALLA §8: otra persona cobró con la fecha cambiada un pedido con la marca y no se facturó';
  end if;
  perform pg_temp.as_user(null);
  v_o4 := pg_temp.paid_order(12.00, pg_temp.demo_ref());
  if not exists (select 1 from public.electronic_invoices where order_id = v_o4 and doc_type = '01') then
    raise exception 'FALLA §8: un pedido con la marca de la semilla cobrado sin sesión no se facturó';
  end if;

  -- Un pedido cancelado en la misma transacción del cobro no deja factura ni
  -- fila.
  set constraints all deferred;
  insert into public.orders (customer_name, order_type, status, payment_status, payment_method, subtotal, total, branch_id)
  values ('CI 3.1 cancelado', 'restaurante', 'entregado', 'pagada', 'efectivo', 12, 12,
          (select id from public.branches where is_default limit 1))
  returning id into v_o4;
  update public.orders set status = 'cancelada' where id = v_o4;
  set constraints all immediate;
  if exists (select 1 from public.electronic_invoices where order_id = v_o4)
     or exists (select 1 from public.uninvoiced_sales where order_id = v_o4) then
    raise exception 'FALLA §8: un pedido cancelado en la transacción del cobro se facturó o dejó fila';
  end if;

  -- Sin RUC: el cobro no falla y la venta queda con «Completa el RUC…».
  update public.legal_entities set ruc = null where id = v_entity;
  v_o4 := pg_temp.paid_order(12.00);
  select * into v_row from public.uninvoiced_sales where order_id = v_o4;
  if v_row.error is distinct from 'not_configured' or v_row.message not like '%RUC%' then
    raise exception 'FALLA §8: sin RUC el cobro no dejó la venta sin comprobante: %', row_to_json(v_row);
  end if;

  -- Con la facturación apagada no se factura ni queda fila.
  update public.legal_entities set ruc = '1790000000001' where id = v_entity;
  update public.module_switches set enabled = false where key = 'module_facturacion';
  v_o4 := pg_temp.paid_order(60.00);
  if exists (select 1 from public.uninvoiced_sales where order_id = v_o4)
     or exists (select 1 from public.electronic_invoices where order_id = v_o4) then
    raise exception 'FALLA §8: con la facturación apagada quedó una venta sin comprobante';
  end if;
  raise notice 'OK §8: la venta cobrada sin comprobante, con su mensaje, y cómo se resuelve';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) 3b.3 · La tarjeta en línea en la factura
-- ---------------------------------------------------------------------
-- La configuración cambia en cada caso, para que el código no coincida con
-- ella por casualidad.
begin;
do $$
declare
  v_case  record;
  v_order uuid;
  v_code  text;
begin
  perform pg_temp.billing_ready();
  for v_case in
    select * from (values ('Debit', '19', '16'), ('Credit', '16', '19'), (null, '16', '16'))
      as c(card_type, config, expected)
  loop
    update public.sri_issuer_settings set card_payment_code = v_case.config
     where legal_entity_id = (select legal_entity_id from public.branches where is_default limit 1);
    set constraints all deferred;
    insert into public.orders (customer_name, order_type, status, payment_status, payment_method,
                               online_payment, subtotal, total, branch_id)
    values ('CI 3b.3', 'para_llevar', 'entregado', 'pagada', 'tarjeta', true, 17, 17,
            (select id from public.branches where is_default limit 1))
    returning id into v_order;
    insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
    values (v_order, 'Plato CI', 1, 17, 17);
    insert into public.online_payments (order_id, client_tx_id, amount_cents, status, card_type, confirmed_at)
    values (v_order, 'ci-3b3-' || substr(md5(v_order::text), 1, 12), 1700, 'aprobado', v_case.card_type, now());
    set constraints all immediate;
    select payment_code into v_code from public.electronic_invoices where order_id = v_order and doc_type = '01';
    if v_code is distinct from v_case.expected then
      raise exception 'FALLA §9: tarjeta % con la configuración en % se facturó con %, no con %',
        coalesce(v_case.card_type, 'sin tipo'), v_case.config, coalesce(v_code, 'nada'), v_case.expected;
    end if;
  end loop;
  raise notice 'OK §9: la tarjeta en línea se factura con su tipo (débito 16, crédito 19) y, sin tipo, con el de la configuración';
end $$;
rollback;
