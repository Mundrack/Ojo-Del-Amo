-- Sonda contabilidad2-2 (R4, R9): los anticipos de las reservas en los libros
-- de la base del dueño, solo lectura (no lleva los ayudantes: mira los
-- libros tal como están). 2.1.16 «Anticipos de clientes» recibe los pagos
-- verificados (haber) y se descarga al consumirlos, devolverlos o retenerlos
-- (debe). Por mes: lo verificado frente al haber aprobado de 2.1.16, y el
-- saldo; lo verificado después del último día aprobado todavía no está en los
-- libros. Solo cifras.
select to_char(coalesce(rp.verified_at, rp.created_at) at time zone 'America/Guayaquil', 'YYYY-MM') as mes,
       count(*) as pagos, sum(rp.amount) as verificado
  from public.reservation_payments rp where rp.status = 'verificado' group by 1 order by 1;
select to_char(e.entry_date, 'YYYY-MM') as mes, sum(l.credit) as haber_2_1_16, sum(l.debit) as debe_2_1_16
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id and e.status = 'posted'
  join public.ledger_accounts a on a.id = l.account_id
 where a.code = '2.1.16' group by 1 order by 1;
select a.code, sum(l.debit) as debe, sum(l.credit) as haber, sum(l.credit - l.debit) as saldo_acreedor
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id and e.status = 'posted'
  join public.ledger_accounts a on a.id = l.account_id
 where a.code in ('2.1.14', '2.1.16', '4.2.04') group by a.code order by a.code;
select max(entry_date) as ultimo_dia_aprobado,
       (select sum(rp.amount) from public.reservation_payments rp
         where rp.status = 'verificado'
           and (coalesce(rp.verified_at, rp.created_at) at time zone 'America/Guayaquil')::date
               > (select max(entry_date) from public.journal_entries where status = 'posted')) as verificado_despues
  from public.journal_entries where status = 'posted';
