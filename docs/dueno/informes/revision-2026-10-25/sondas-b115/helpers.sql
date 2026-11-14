create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text, true);
end $$;
create or replace function pg_temp.mk_staff(p_keys text[]) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_role uuid; k text;
begin
  insert into auth.users (id, email) values (v_id, 'b115-' || v_id || '@ci.test');
  update public.profiles set role = 'personal' where id = v_id;
  insert into public.staff_members (user_id, full_name, email, status, must_change_password)
  values (v_id, 'PRUEBA personal B11.5', 'b115-' || v_id || '@ci.test', 'active', false);
  insert into public.roles (name) values ('PRUEBA rol B11.5 ' || v_id) returning id into v_role;
  foreach k in array p_keys loop
    insert into public.role_permissions (role_id, permission_key) values (v_role, k);
  end loop;
  insert into public.staff_roles (user_id, role_id, branch_id) values (v_id, v_role, (select id from public.branches where is_default));
  return v_id;
end $$;
-- Una reserva con su cuenta (sin cobrar) y un anticipo verificado.
create or replace function pg_temp.reservation(p_at timestamptz, p_method text, p_session uuid) returns uuid
language plpgsql as $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_acc    uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, p_at, 2, 'PRUEBA B11.5', '0999991150', 'total', 'abierta', 'web')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA B11.5', 'reserva', 'transferencia', 'nueva', 20, 20, p_at, v_acc, v_branch);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at, cash_session_id)
  values (v_res, 20, p_method::public.payment_method, 'verificado', now(), p_session);
  return v_res;
end $$;
create or replace function pg_temp.open_session(p_user uuid, p_float numeric) returns uuid language plpgsql as $$
declare v_sess uuid;
begin
  insert into public.cash_sessions (cash_register_id, branch_id, opened_by, opening_float, status)
  select r.id, b.id, p_user, p_float, 'open'
    from public.branches b join public.cash_registers r on r.branch_id = b.id and r.kind = 'pos'
   where b.is_default order by r.created_at limit 1
  returning id into v_sess;
  return v_sess;
end $$;
-- Saldo por rol de las líneas de asientos creadas en esta transacción
create or replace function pg_temp.role_balances() returns table(role text, debit numeric, credit numeric, net numeric) language sql as $$
  select l.role, sum(l.debit), sum(l.credit), sum(l.debit - l.credit)
    from public.journal_lines l
    join public.journal_entries e on e.id = l.entry_id
   where e.created_at >= (select min(created_at) from public.journal_entries where created_at >= transaction_timestamp())
   group by l.role order by l.role;
$$;
