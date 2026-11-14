-- Sonda contabilidad2-3 (R15 a R19): una persona con el SBU de 2026 (482,00),
-- ingresada el 1-ene-2024 (más de un año: fondos de reserva), en la nómina
-- de octubre de 2026, con los décimos acumulados (A) y con los décimos
-- mensuales (B). Lo que calcula G12 y lo que va a los libros. Esperado a mano:
--   IESS personal 9,45 % = 45,55; patronal 11,15 % = 53,74; IECE 0,5 % = 2,41 y
--   SECAP 0,5 % = 2,41 (4,82); D13 482/12 = 40,17; D14 482/12 = 40,17; fondos
--   8,33 % = 40,15; vacaciones 1/24 = 20,08.
--   Costo del empleador = 482 + 53,74 + 4,82 + 40,17 + 40,17 + 40,15 + 20,08 = 681,13.
--   A: neto 482 − 45,55 = 436,45 más los fondos mensuales 40,15 = 476,60.
--   B: además se le pagan los décimos cada mes: 476,60 + 80,34 = 556,94.
do $$
declare
  v_entity uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_a uuid; v_b uuid; v_run uuid;
begin
  perform pg_temp.books(date '2026-01-01');
  v_a := pg_temp.pay_emp('Acumula', '9900000431', date '2024-01-01', 482);
  update public.employee_payroll set d13_mode = 'accumulated', d14_mode = 'accumulated',
         decimos_request_on = date '2024-01-10' where employee_id = v_a;
  v_run := pg_temp.pay_close(date '2026-10-01', v_a);
  insert into sonda_ids values ('run_a', v_run);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
  -- B en otro mes (una nómina por mes): septiembre de 2026.
  v_b := pg_temp.pay_emp('Mensual', '9900000432', date '2024-01-01', 482);
  v_run := pg_temp.pay_close(date '2026-09-01', v_b);
  insert into sonda_ids values ('run_b', v_run);
  perform public.acct_sync_one('payroll_run', v_run::text || ':' || v_entity::text);
end $$;
select k as caso, s.gross as ganado, s.net as neto, s.employer_cost as costo_empleador,
       (select string_agg(l.concept || ' ' || l.amount, ' · ' order by l.concept) from public.payroll_lines l
         where l.slip_id = s.id) as rubros_del_rol
  from sonda_ids x join public.payroll_slips s on s.run_id = x.id where x.k in ('run_a', 'run_b') order by k;
select k as caso, pg_temp.lines_of(pg_temp.draft_of('payroll_run', x.id::text || ':'
         || (select legal_entity_id from public.branches where is_default limit 1)::text)) as asiento
  from sonda_ids x where x.k in ('run_a', 'run_b') order by k;
