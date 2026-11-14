-- Sonda contabilidad2-6 (R23, R24): la depreciación y la baja de un bien en la
-- base del dueño, solo lectura (sin los ayudantes). Por mes: lo contable que
-- calculó Activos, lo deducible y la diferencia temporal, frente al gasto de
-- depreciación aprobado en los libros; y la venta de un bien con su asiento.
select dp.period, sum(dl.book_amount) as contable, sum(dl.deductible_amount) as deducible,
       sum(dl.temporary_difference) as diferencia_temporal,
       (select sum(l.debit - l.credit) from public.journal_lines l
          join public.journal_entries e on e.id = l.entry_id and e.status = 'posted'
          join public.ledger_role_accounts m on m.account_id = l.account_id and m.role = 'depreciation_expense'
         where e.entry_date = (dp.period + interval '1 month' - interval '1 day')::date) as en_los_libros
  from public.asset_depreciation_lines dl join public.depreciation_periods dp on dp.id = dl.period_id
 group by dp.period order by dp.period;
select d.kind, d.disposed_on, d.cost, d.book_accumulated, d.book_value, d.sale_price, d.book_gain_loss,
       d.deductible_accumulated, d.fiscal_value, d.fiscal_gain_loss,
       fa.useful_life_months, c.fiscal_class
  from public.asset_disposals d join public.fixed_assets fa on fa.id = d.asset_id
  left join public.asset_categories c on c.id = fa.category_id;
select e.entry_date, e.status, (select string_agg(a.code || case when l.debit > 0 then ' D ' || l.debit else ' H ' || l.credit end,
                                                  ' · ' order by l.line_no)
                                  from public.journal_lines l join public.ledger_accounts a on a.id = l.account_id
                                 where l.entry_id = e.id) as lineas
  from public.journal_entries e join public.journal_source_postings sp on sp.entry_id = e.id
 where sp.source_type = 'asset_event' and sp.source_id like 'disposal:%';
