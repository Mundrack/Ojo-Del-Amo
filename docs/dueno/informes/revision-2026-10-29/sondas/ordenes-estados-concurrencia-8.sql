-- =====================================================================
-- Sonda ordenes-estados-concurrencia-8 · E3 (O12 = N2, datos personales)
-- · 29-oct
--
-- Un PATCH del dueño con solo `anonymized_at = now()` marca el pedido como
-- anonimizado sin borrar su contacto. La conservación mensual
-- (run_scheduled_retention, paso «a) Pedidos cerrados con datos de
-- contacto vencidos») solo elige `anonymized_at is null`: ese pedido ya no
-- entra nunca y su teléfono, dirección y notas se quedan.
--
-- Se mide con el mismo filtro de la función (sin correrla entera).
-- Datos «PRUEBA»; la herramienta sonda-rollback deshace todo al final.
-- =====================================================================

create temp table sonda_r (n int generated always as identity, caso text, resultado text);

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
-- El filtro del paso «a)» de run_scheduled_retention (20261027590000:942).
create or replace function pg_temp.retention_picks(p_order uuid) returns boolean language sql as $$
  select exists (select 1 from public.orders
                  where id = p_order and anonymized_at is null
                    and status in ('entregado', 'cancelada')
                    and created_at < now() - make_interval(days =>
                          coalesce((select public.try_int(value #>> '{}') from public.app_settings
                                     where key = 'contact_retention_days'), 90)));
$$;

do $$
declare
  v_owner uuid := gen_random_uuid();
  v_o     uuid;
  v_n     int;
begin
  perform pg_temp.as_user(null);
  insert into auth.users (id, email) values (v_owner, 'sonda-ec8-dueno-' || v_owner || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_owner;
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, notes, paid_at, branch_id, channel, created_at)
  values ('PRUEBA sonda ocho', '0990000000', 'domicilio', 'entregado', 'pagada', 'efectivo', 10, 10,
          'PRUEBA calle', 'PRUEBA nota', now() - interval '120 days',
          (select id from public.branches where is_default limit 1), 'delivery', now() - interval '120 days')
  returning id into v_o;
  insert into sonda_r (caso, resultado) values ('1) antes: ¿lo elige la conservación?', pg_temp.retention_picks(v_o)::text);

  perform pg_temp.as_user(v_owner);
  set local role authenticated;
  update public.orders set anonymized_at = now() where id = v_o;
  get diagnostics v_n = row_count;
  reset role;
  insert into sonda_r (caso, resultado) values ('2) PATCH del dueño: anonymized_at = now()', v_n || ' fila(s)');
  insert into sonda_r (caso, resultado) values ('3) después: ¿lo elige la conservación?', pg_temp.retention_picks(v_o)::text);
  insert into sonda_r (caso, resultado)
  select '4) ¿sigue el contacto? (teléfono / dirección / notas)',
         format('%s / %s / %s', customer_phone is not null, address is not null, notes is not null)
    from public.orders where id = v_o;
end $$;

select n, caso, resultado from sonda_r order by n;
