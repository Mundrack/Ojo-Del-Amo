-- Sonda contabilidad2-1 (R5, R6, R7): las ventas y su IVA, con el código de
-- hoy. Régimen general, IVA 15 % (D.E. 198 y 470). Cuatro pedidos de marzo
-- de 2025 y lo que cada uno manda a los libros (acct_order_target), sin
-- aprobar nada. Esperado a mano:
--   a) 2 × 8,50 en efectivo: precio sin IVA 7,391304 → base 14,78 e IVA 2,22.
--   b) 3,10 por transferencia: base 2,70 e IVA 0,41 (2,70 × 15 % = 0,405);
--      2,70 + 0,41 = 3,11: 0,01 a «Diferencias de redondeo» (al debe).
--   c) 11,50 + 1,00 de envío: 10,00 + 1,50 de IVA del plato; envío
--      0,87 + 0,13; IVA 1,63; Caja 12,50.
--   d) en mesa 23,00 + 2,00 de servicio (10 %): base 20,00, IVA 3,00 y el
--      servicio a 2.1.17, fuera de la base y del ingreso; Caja 25,00.
do $$
begin
  perform pg_temp.books(date '2025-03-01');
  insert into sonda_ids values
    ('a', pg_temp.sale(date '2025-03-05', 'efectivo', '[[8.50, 2]]')),
    ('b', pg_temp.sale(date '2025-03-05', 'transferencia', '[[3.10, 1]]')),
    ('c', pg_temp.sale(date '2025-03-06', 'efectivo', '[[11.50, 1]]', 1.00)),
    ('d', pg_temp.sale(date '2025-03-06', 'efectivo', '[[11.50, 2]]', 0, 2.00));
end $$;
select k as caso,
       (select string_agg(l->>'key' || ' ' || (l->>'amt'), ' · ' order by l->>'key')
          from jsonb_array_elements(public.acct_order_target(id)->'lines') l) as lineas,
       (select sum((l->>'amt')::numeric) from jsonb_array_elements(public.acct_order_target(id)->'lines') l) as suma
  from sonda_ids where k in ('a', 'b', 'c', 'd') order by k;
