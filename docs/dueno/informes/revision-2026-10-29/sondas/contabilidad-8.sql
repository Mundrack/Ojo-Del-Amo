-- Sonda contabilidad-8 (E4a, C13 y docs/36 §3.8 «reproducible»): sobre los
-- libros que ya tiene la base del dueño, ¿lo aprobado de julio a septiembre de
-- 2026 (meses cerrados) sigue siendo lo que sus orígenes dicen hoy? Se genera
-- ese rango otra vez, como el botón (tandas de 150): si algo difiere, nace un
-- borrador de diferencia en el primer día abierto. También: los asientos de
-- cada mes cuadran y los números no tienen huecos. Actúa un dueño sintético;
-- todo se deshace (sonda-rollback.mjs).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-contab-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.gen_all(p_from date, p_to date)
returns jsonb language plpgsql as $$
declare
  v_r jsonb; v_after text; v_synced int := 0; v_unch int := 0; v_skip int := 0; v_err int := 0;
  v_errors jsonb := '[]'::jsonb; v_rounds int := 0;
begin
  loop
    v_r := public.acct_generate(jsonb_build_object('from', p_from, 'to', p_to, 'after', v_after));
    if v_r->>'ok' is distinct from 'true' then return v_r; end if;
    v_rounds := v_rounds + 1;
    v_synced := v_synced + (v_r->>'synced')::int;
    v_unch := v_unch + (v_r->>'unchanged')::int;
    v_skip := v_skip + (v_r->>'skipped')::int;
    v_err := v_err + (v_r->>'error_count')::int;
    v_errors := v_errors || coalesce(v_r->'errors', '[]'::jsonb);
    v_after := v_r->>'next';
    exit when v_after is null or v_rounds > 60;
  end loop;
  return jsonb_build_object('tandas', v_rounds, 'synced', v_synced, 'unchanged', v_unch, 'skipped', v_skip,
                            'errors', v_err, 'detalle_errores', v_errors);
end $$;

update public.module_switches set enabled = true where key = 'module_contabilidad';
select pg_temp.as_user(pg_temp.mk_admin());

select '1) generar jul-sep otra vez' as caso, pg_temp.gen_all(date '2026-07-01', date '2026-09-30') as r;
select '1b) borradores que nacieron' as caso, e.entry_date, e.family,
       (select count(*) from public.journal_source_postings sp where sp.entry_id = e.id) as origenes,
       (select string_agg(distinct sp.source_type, ',') from public.journal_source_postings sp where sp.entry_id = e.id) as tipos,
       (select sum(l.debit) from public.journal_lines l where l.entry_id = e.id) as debe
  from public.journal_entries e where e.status = 'draft' order by e.entry_date, e.family;

-- 2) Numeración por mes cerrado: del primero al último sin huecos ni repetidos.
select '2) numeración ' || to_char(e.entry_date, 'YYYY-MM') as caso, count(*) as asientos, min(e.number), max(e.number),
       count(distinct e.number) as distintos,
       bool_and(e.family <> 'opening' or e.number = 1) as apertura_primero
  from public.journal_entries e where e.status = 'posted' and e.number is not null
 group by 1 order by 1;
select '2b) huecos en 2026' as caso,
       (select count(*) from generate_series(1, (select max(number) from public.journal_entries where fiscal_year = 2026)) g(n)
         where not exists (select 1 from public.journal_entries e where e.fiscal_year = 2026 and e.number = g.n)) as huecos,
       (select last_number from public.journal_counters where fiscal_year = 2026) as contador;

-- 3) Qué cambió en los pedidos que nacieron como diferencia (sin datos
-- personales: el código corto, los estados y las líneas del cambio).
select '3) diferencia ' || upper(left(sp.source_id, 8)) as caso, sp.effective_date,
       o.status, o.payment_status, o.payment_method, o.total, o.order_type,
       (select string_agg(distinct ev.event, ',') from public.order_events ev where ev.order_id = o.id
         and ev.at >= '2026-10-01 05:00+00') as eventos_de_octubre,
       (select max(ev.at) at time zone 'America/Guayaquil' from public.order_events ev where ev.order_id = o.id) as ultimo_evento,
       (select string_agg(l->>'key' || case when (l->>'debit')::numeric > 0 then ' D ' || (l->>'debit') else ' H ' || (l->>'credit') end,
                          ' · ' order by l->>'key') from jsonb_array_elements(sp.lines) l) as lineas
  from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id and e.status = 'draft'
  left join public.orders o on o.id = public.try_uuid(sp.source_id)
 where sp.source_type = 'order' order by 1;
