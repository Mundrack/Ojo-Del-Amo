-- =====================================================================
-- F-186 · La ficha de un cliente se abre con motivo y buscar deja huella
-- (migración 20261027570000, docs/02 «Gerencia → Clientes») · pruebas como
-- postgres (CI). El bloque va en una transacción que se deshace.
--
-- 1) customer_record sin motivo (o con uno de menos de 3 letras) responde
--    invalid_input; con motivo abre la ficha y la bitácora lo guarda.
-- 2) customers_search deja huella en la bitácora: cuántos encontró y por qué
--    dato buscó, sin el texto buscado (que puede ser un nombre o un teléfono).
-- Las personas son sintéticas.
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_admin  uuid := gen_random_uuid();
  v_client uuid := gen_random_uuid();
  v_sess   uuid := gen_random_uuid();
  v_r      jsonb;
  v_log    public.audit_log%rowtype;
begin
  insert into auth.users (id, email) values (v_admin, 'f186-admin-' || v_admin || '@ci.test'),
                                            (v_client, 'f186-cliente-' || v_client || '@ci.test');
  update public.profiles set role = 'admin' where id = v_admin;
  update public.profiles set full_name = 'PRUEBA F-186 Cliente', role = 'cliente' where id = v_client;
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, v_admin, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_admin, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess)::text, true);

  v_r := public.customer_record(jsonb_build_object('id', v_client));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 1: sin motivo la ficha no debía abrirse: %', v_r;
  end if;
  v_r := public.customer_record(jsonb_build_object('id', v_client, 'reason', 'ok'));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA 1: un motivo de 2 letras no alcanza: %', v_r;
  end if;
  v_r := public.customer_record(jsonb_build_object('id', v_client, 'reason', 'PRUEBA requerimiento de la ficha'));
  select * into v_log from public.audit_log
   where action = 'customers.record_opened' and target_id = v_client::text order by id desc limit 1;
  if v_r->>'ok' is distinct from 'true' or v_log.detail->>'reason' is distinct from 'PRUEBA requerimiento de la ficha' then
    raise exception 'FALLA 1: con motivo debía abrirse y quedar en la bitácora: % · %', v_r, v_log.detail;
  end if;
  raise notice 'OK 1: la ficha se abre solo con motivo y la bitácora lo guarda';

  v_r := public.customers_search(jsonb_build_object('q', 'PRUEBA F-186'));
  select * into v_log from public.audit_log where action = 'customers.searched' and actor = v_admin
   order by id desc limit 1;
  if v_r->>'ok' is distinct from 'true' or v_log.id is null
     or v_log.detail::text like '%PRUEBA F-186%' or (v_log.detail->>'results')::int < 1 then
    raise exception 'FALLA 2: la búsqueda debía dejar huella sin el texto buscado: % · %', v_r, v_log.detail;
  end if;
  raise notice 'OK 2: buscar deja huella en la bitácora (cuántos y por qué dato), sin el texto buscado';
end $$;
rollback;
