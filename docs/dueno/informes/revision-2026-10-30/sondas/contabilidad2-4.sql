-- Sonda contabilidad2-4 (R21): la salida de una persona con 482,00 de sueldo
-- y dos años de servicio (1-nov-2024 al 31-oct-2026), por renuncia (con
-- desahucio) y por despido intempestivo. Lo que calcula termination_compute
-- hoy (solo lectura del cálculo). Esperado a mano:
--   desahucio (CT 185): 25 % × 482,00 × 2 años = 241,00, en los dos casos;
--   despido (CT 188): hasta tres años, 3 remuneraciones = 1 446,00.
do $$
begin
  insert into sonda_ids values ('emp', pg_temp.pay_emp('Salida', '9900000441', date '2024-11-01', 482));
end $$;
select c as causa,
       (select string_agg(l->>'concept' || ' ' || (l->>'amount'), ' · ' order by l->>'concept')
          from jsonb_array_elements(r->'lines') l
         where l->>'concept' in ('desahucio', 'dismissal_indemnity')) as indemnizaciones,
       left(coalesce(r->>'error', ''), 120) as error
  from (select c, public.termination_compute((select id from sonda_ids where k = 'emp'), date '2026-10-31', c,
                                             jsonb_build_object('notice_on', '2026-10-16')) as r
          from unnest(array['resignation', 'unjustified_dismissal']) c) x;
