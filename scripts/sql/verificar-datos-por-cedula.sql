-- =====================================================================
-- «Cobrar» → «Factura con datos»: los datos del comprador por su cédula
-- (pedido del dueño del 28-oct; migración 20261028019000, docs/02) ·
-- pruebas como postgres (CI y npm run ci:local). Cada bloque va en una
-- transacción que se deshace.
--
-- 1) Permisos: SECURITY DEFINER con search_path fijo; anon no la ejecuta
--    (ni tiene EXECUTE ni puede llamarla); sin sesión, un cliente y un
--    miembro del personal sin «payments.confirm» reciben forbidden.
-- 2) Solo una identificación exacta y válida: una cédula con el dígito
--    verificador mal, letras, guiones, 11 dígitos, las de consumidor final,
--    un RUC terminado en 000, vacía o null → invalid_billing_id, y no se
--    busca ni deja bitácora.
-- 3) La última venta cobrada con factura de ese comprador en el negocio de
--    quien llama: ni un pedido sin pagar ni el de otro negocio, aunque sean
--    más nuevos. Desde D64 (docs/09; el dueño, 30-oct) sí uno al que la
--    conservación ya le retiró el contacto (anonymized_at): su factura se
--    conserva y se reusa. Sin prefijos: los 9 primeros dígitos no se buscan
--    y la cédula con que empieza un RUC no lo encuentra. Cada consulta
--    válida deja sri.billing_lookup con el pedido de donde salieron los
--    datos y la identificación enmascarada, nunca completa.
-- 4) Tope: 60 consultas válidas por persona en 10 minutos (una mal escrita
--    no gasta el cupo: la validación va antes); otra persona no lo comparte.
-- 5) D64 (F-245, F-274; el dueño, 30-oct; migración 20261029240000): la
--    factura se reusa mientras se conserva por ley (billing_retention_years,
--    7 años), aunque la conservación ya le haya retirado el contacto, y no la
--    de más de ese plazo aunque la conservación todavía no la haya borrado
--    (manda el plazo de Configuración → Datos: con 2 años, la de hace 3 no y
--    la de hace 1 sí). Si la identificación no facturó aquí, la cuenta de
--    cliente que la tiene: su nombre y su correo, sin dirección; nunca una
--    cuenta del personal ni una sin nombre, y la factura gana a la cuenta. La
--    bitácora dice de dónde salieron (invoice o account) y enmascara.
--
-- Identificaciones inventadas (provincia 30, secuencia de ceros), válidas
-- por el módulo 10 de is_valid_cedula: posiciones impares ×2 (restando 9 si
-- pasa de 9), pares ×1, y la suma de las 10 cifras termina en 0. Solo
-- cuentan la primera cifra (3·2 = 6), la novena (×2) y el verificador:
--   3000000020: 6 + 2·2=4 + 0 = 10
--   3000000038: 6 + 3·2=6 + 8 = 20
--   3000000046: 6 + 4·2=8 + 6 = 20
--   3000000053: 6 + 5·2=10→1 + 3 = 10
--   3000000061: 6 + 6·2=12→3 + 1 = 10
--   3000000079: 6 + 7·2=14→5 + 9 = 20
--   3000000087: 6 + 8·2=16→7 + 7 = 20
--   3000000095: 6 + 9·2=18→9 + 5 = 20
--   Con la octava cifra en 1 (posición par, ×1, suma 1):
--   3000000103: 6 + 1 + 0 + 3 = 10
--   3000000111: 6 + 1 + 1·2=2 + 1 = 10
--   3000000129: 6 + 1 + 2·2=4 + 9 = 20
--   3000000012: 6 + 1·2=2 + 2 = 10 (no se siembra: es el comienzo del RUC)
--   3000000013: la misma con verificador 3 → 11, inválida a propósito
--   RUC 3000000012001: esa cédula + 001 (is_valid_billing_id solo mira la
--   forma del RUC: 13 dígitos y establecimiento distinto de 000).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'cedula-' || p_role || '-' || v_id || '@ci.test');
  update public.profiles set role = p_role::public.profile_role where id = v_id;
  return v_id;
end $$;
-- Sin disparadores (para sembrar los pedidos tal cual, con su fecha): en
-- Supabase, postgres solo cambia session_replication_role con set local
-- dentro de plpgsql.
create or replace function pg_temp.replica(p_on boolean) returns void language plpgsql as $$
begin
  if p_on then
    set local session_replication_role = replica;
  else
    set local session_replication_role = origin;
  end if;
end $$;
-- Un pedido para llevar con factura en esa sucursal, de hace `p_age`,
-- cobrado o sin pagar, anonimizado o no. El correo y la dirección salen del
-- nombre: «CI comprador nuevo» → ci.comprador.nuevo@ci.test y «Calle CI
-- comprador nuevo».
create or replace function pg_temp.buyer_order(
  p_branch     uuid,
  p_id         text,
  p_name       text,
  p_paid       boolean,
  p_age        interval,
  p_anonymized boolean default false
) returns uuid language plpgsql as $$
declare v_id uuid;
begin
  perform pg_temp.replica(true);
  insert into public.orders (customer_name, order_type, payment_method, payment_status, status,
                             subtotal, total, branch_id, billing_type, billing_id, billing_name,
                             billing_email, billing_address, created_at, anonymized_at)
  values (p_name, 'para_llevar', 'efectivo',
          (case when p_paid then 'pagada' else 'pendiente' end)::public.payment_status,
          (case when p_paid then 'entregado' else 'nueva' end)::public.order_status,
          9, 9, p_branch, 'factura', p_id, p_name,
          replace(lower(p_name), ' ', '.') || '@ci.test', 'Calle ' || p_name,
          now() - p_age, case when p_anonymized then now() end)
  returning id into v_id;
  perform pg_temp.replica(false);
  return v_id;
end $$;
-- 5) La cuenta de una persona con su identificación y su nombre, tal cual
-- (postgres no pasa por guard_profile).
create or replace function pg_temp.account_with_id(p_user uuid, p_id text, p_name text)
returns void language sql as $$
  update public.profiles set cedula = p_id, full_name = p_name where id = p_user;
$$;

-- ---------------------------------------------------------------------
-- 1) Permisos
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_client uuid := pg_temp.mk_user('cliente');
  v_staff  uuid := pg_temp.mk_user('personal');
  v_r      jsonb;
begin
  if not (select prosecdef and 'search_path=public' = any (proconfig)
            from pg_proc where oid = 'public.billing_buyer_lookup(text)'::regprocedure) then
    raise exception 'FALLA 1: debía ser SECURITY DEFINER con search_path = public';
  end if;
  if has_function_privilege('anon', 'public.billing_buyer_lookup(text)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.billing_buyer_lookup(text)', 'EXECUTE') then
    raise exception 'FALLA 1: EXECUTE debía ser solo de authenticated, nunca de anon';
  end if;
  -- Sin sesión.
  perform set_config('request.jwt.claims', '{}', true);
  v_r := public.billing_buyer_lookup('3000000020');
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1: sin sesión debía dar forbidden: %', v_r;
  end if;
  perform pg_temp.as_user(v_client);
  v_r := public.billing_buyer_lookup('3000000020');
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1: un cliente debía recibir forbidden: %', v_r;
  end if;
  perform pg_temp.as_user(v_staff);
  v_r := public.billing_buyer_lookup('3000000020');
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'forbidden' then
    raise exception 'FALLA 1: el personal sin payments.confirm debía recibir forbidden: %', v_r;
  end if;
end $$;
set local role anon;
do $$
begin
  perform public.billing_buyer_lookup('3000000020');
  raise exception 'FALLA 1: anon no debía poder llamarla';
exception when insufficient_privilege then
  null;
end $$;
reset role;
do $$
begin
  raise notice 'OK 1: SECURITY DEFINER; anon sin EXECUTE; sin sesión, cliente y personal sin cobrar → forbidden';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Solo una identificación exacta y válida
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin uuid := pg_temp.mk_user('admin');
  v_bad   text;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  foreach v_bad in array array['3000000013', '30000000AB', '3000000-020', '30000000200',
                               '9999999999', '9999999999999', '3000000012000', ''] loop
    v_r := public.billing_buyer_lookup(v_bad);
    if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'invalid_billing_id' then
      raise exception 'FALLA 2: «%» debía dar invalid_billing_id: %', v_bad, v_r;
    end if;
  end loop;
  v_r := public.billing_buyer_lookup(null);
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'invalid_billing_id' then
    raise exception 'FALLA 2: null debía dar invalid_billing_id: %', v_r;
  end if;
  if exists (select 1 from public.audit_log where action = 'sri.billing_lookup' and actor = v_admin) then
    raise exception 'FALLA 2: una identificación inválida no se busca ni deja bitácora';
  end if;
  raise notice 'OK 2: verificador malo, letras, guiones, 11 dígitos, consumidor final, RUC 000, vacía y null → invalid_billing_id, sin bitácora';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La última venta cobrada del negocio, exacta y con bitácora
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_mine   uuid := (select id from public.branches where is_default and tenant_id = public.current_tenant_id());
  v_tenant uuid;
  v_entity uuid;
  v_branch uuid;
  v_newest uuid;
  v_ruc    uuid;
  v_anon   uuid;
  v_id     text;
  v_r      jsonb;
  v_n      int;
begin
  -- El otro negocio es más nuevo: current_tenant_id() sigue siendo el de la base.
  insert into public.tenants (slug, name)
  values ('ci-cedula-' || substr(md5(random()::text), 1, 8), 'CI cédula otro negocio') returning id into v_tenant;
  insert into public.legal_entities (tenant_id, legal_name) values (v_tenant, 'CI cédula entidad')
  returning id into v_entity;
  insert into public.branches (tenant_id, legal_entity_id, name) values (v_tenant, v_entity, 'CI cédula sucursal')
  returning id into v_branch;
  if public.current_tenant_id() = v_tenant or v_mine is null then
    raise exception 'FALLA 3: la prueba necesita el negocio de la base (el más viejo) con su sucursal principal';
  end if;

  -- 3000000020: dos ventas cobradas (la vieja y la nueva) y, todavía más
  -- nuevos, uno sin pagar, uno anonimizado y uno de otro negocio. D64
  -- (docs/09; el dueño, 30-oct): al anonimizado la conservación le retiró el
  -- contacto, pero su factura se conserva y se reusa: es la última venta
  -- cobrada del negocio.
  perform pg_temp.buyer_order(v_mine, '3000000020', 'CI comprador viejo', true, interval '30 days');
  perform pg_temp.buyer_order(v_mine, '3000000020', 'CI comprador nuevo', true, interval '2 days');
  perform pg_temp.buyer_order(v_mine, '3000000020', 'CI sin pagar', false, interval '1 day');
  v_newest := pg_temp.buyer_order(v_mine, '3000000020', 'CI anonimizado', true, interval '12 hours', true);
  perform pg_temp.buyer_order(v_branch, '3000000020', 'CI otro negocio', true, interval '1 hour');
  -- Un RUC propio, y cédulas que solo tienen un pedido anonimizado (D64: se
  -- encuentra), uno de otro negocio o uno sin pagar.
  v_ruc := pg_temp.buyer_order(v_mine, '3000000012001', 'CI empresa', true, interval '3 days');
  v_anon := pg_temp.buyer_order(v_mine, '3000000038', 'CI solo anonimizado', true, interval '5 days', true);
  perform pg_temp.buyer_order(v_branch, '3000000046', 'CI solo otro negocio', true, interval '5 days');
  perform pg_temp.buyer_order(v_mine, '3000000053', 'CI solo sin pagar', false, interval '5 days');

  perform pg_temp.as_user(v_admin);
  v_r := public.billing_buyer_lookup('3000000020');
  if v_r is distinct from jsonb_build_object('ok', true, 'found', true, 'name', 'CI anonimizado',
       'email', 'ci.anonimizado@ci.test', 'address', 'Calle CI anonimizado') then
    raise exception 'FALLA 3: debía traer la última venta cobrada del negocio, también si la conservación ya le retiró el contacto (D64; no la vieja, ni la sin pagar, ni la de otro negocio): %', v_r;
  end if;
  v_r := public.billing_buyer_lookup('3000000012001');
  if v_r is distinct from jsonb_build_object('ok', true, 'found', true, 'name', 'CI empresa',
       'email', 'ci.empresa@ci.test', 'address', 'Calle CI empresa') then
    raise exception 'FALLA 3: el RUC debía encontrarse: %', v_r;
  end if;
  -- Sin prefijos: los 9 primeros dígitos no se buscan.
  v_r := public.billing_buyer_lookup('300000002');
  if v_r->>'error' is distinct from 'invalid_billing_id' then
    raise exception 'FALLA 3: los 9 primeros dígitos de una cédula no se buscan: %', v_r;
  end if;
  -- D64: la que solo tiene un pedido anonimizado sí lo encuentra (su factura
  -- se conserva).
  v_r := public.billing_buyer_lookup('3000000038');
  if v_r is distinct from jsonb_build_object('ok', true, 'found', true, 'name', 'CI solo anonimizado',
       'email', 'ci.solo.anonimizado@ci.test', 'address', 'Calle CI solo anonimizado') then
    raise exception 'FALLA 3: la factura de un pedido al que la conservación le retiró el contacto se reusa (D64): %', v_r;
  end if;
  -- La cédula con que empieza el RUC no lo encuentra; solo de otro negocio o
  -- solo sin pagar, tampoco.
  foreach v_id in array array['3000000012', '3000000046', '3000000053'] loop
    v_r := public.billing_buyer_lookup(v_id);
    if v_r is distinct from '{"ok": true, "found": false}'::jsonb then
      raise exception 'FALLA 3: % no debía encontrar nada: %', v_id, v_r;
    end if;
  end loop;

  -- La bitácora: una fila por consulta válida (6; la de 9 dígitos no), con el
  -- pedido de donde salieron los datos y la identificación enmascarada.
  select count(*) into v_n from public.audit_log where action = 'sri.billing_lookup' and actor = v_admin;
  if v_n <> 6 then
    raise exception 'FALLA 3: debía haber 6 consultas en la bitácora y hay %', v_n;
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'sri.billing_lookup' and actor = v_admin
                    and target_type = 'order' and target_id = v_newest::text
                    and detail->>'found' = 'true' and detail->>'kind' = 'cedula'
                    and detail->>'id_masked' = '*******020') then
    raise exception 'FALLA 3: la cédula encontrada debía quedar con su pedido y enmascarada (*******020)';
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'sri.billing_lookup' and actor = v_admin
                    and target_id = v_ruc::text
                    and detail->>'found' = 'true' and detail->>'kind' = 'ruc'
                    and detail->>'id_masked' = '**********001') then
    raise exception 'FALLA 3: el RUC encontrado debía quedar con su pedido y enmascarado (**********001)';
  end if;
  select count(*) into v_n from public.audit_log
   where action = 'sri.billing_lookup' and actor = v_admin
     and target_id is null and detail->>'found' = 'false';
  if v_n <> 3 then
    raise exception 'FALLA 3: las 3 consultas sin datos debían quedar sin pedido y con found=false (hay %)', v_n;
  end if;
  -- Ni en el detalle (solo quedan 3 dígitos) ni en target_id (solo el pedido).
  if exists (select 1 from public.audit_log
              where action = 'sri.billing_lookup' and actor = v_admin
                and (detail::text ~ '[0-9]{4}'
                     or (target_id is not null and target_id not in (v_newest::text, v_ruc::text, v_anon::text)))) then
    raise exception 'FALLA 3: la bitácora no debía guardar la identificación completa';
  end if;
  raise notice 'OK 3: la última venta cobrada del negocio, también ya sin contacto (D64); sin pagar, de otro negocio y prefijos no; bitácora enmascarada';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Tope por persona
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
-- Los topes encendidos (la CI puede tenerlos apagados).
update public.app_settings set value = 'null'::jsonb where key = 'rate_limits_disabled_until';
do $$
declare
  v_admin uuid := pg_temp.mk_user('admin');
  v_other uuid := pg_temp.mk_user('admin');
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  -- Una mal escrita no gasta el cupo: la validación va antes del tope.
  for i in 1 .. 5 loop
    v_r := public.billing_buyer_lookup('3000000013');
    if v_r->>'error' is distinct from 'invalid_billing_id' then
      raise exception 'FALLA 4: una cédula mal escrita debía dar invalid_billing_id: %', v_r;
    end if;
  end loop;
  for i in 1 .. 60 loop
    v_r := public.billing_buyer_lookup('3000000020');
    if v_r->>'ok' is distinct from 'true' then
      raise exception 'FALLA 4: la consulta % de 60 debía pasar el tope (las 5 mal escritas no cuentan): %', i, v_r;
    end if;
  end loop;
  v_r := public.billing_buyer_lookup('3000000020');
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'rate_limited' then
    raise exception 'FALLA 4: la consulta 61 de la misma persona debía dar rate_limited: %', v_r;
  end if;
  perform pg_temp.as_user(v_other);
  v_r := public.billing_buyer_lookup('3000000020');
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA 4: otra persona no comparte el tope: %', v_r;
  end if;
  raise notice 'OK 4: 60 consultas válidas por persona en 10 minutos (las mal escritas no cuentan); la 61 da rate_limited y otra persona sigue';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) La factura mientras se conserva por ley, y la cuenta del cliente (D64)
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
insert into public.app_settings (key, value) values ('billing_retention_years', to_jsonb(7))
on conflict (key) do update set value = excluded.value;
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_mine   uuid := (select id from public.branches where is_default and tenant_id = public.current_tenant_id());
  v_client uuid := pg_temp.mk_user('cliente');
  v_both   uuid := pg_temp.mk_user('cliente');
  v_staff  uuid := pg_temp.mk_user('personal');
  v_blank  uuid := pg_temp.mk_user('cliente');
  v_old    uuid;
  v_id     text;
  v_r      jsonb;
begin
  -- Cobradas con factura: una de hace 100 días a la que la conservación ya
  -- le retiró el contacto (su factura queda), una de hace 7 años y un mes
  -- que la conservación todavía no borró, y dos para el plazo de 2 años.
  v_old := pg_temp.buyer_order(v_mine, '3000000061', 'CI factura de hace cien dias', true, interval '100 days', true);
  perform pg_temp.buyer_order(v_mine, '3000000079', 'CI factura de hace siete anos', true, interval '7 years 1 month');
  perform pg_temp.buyer_order(v_mine, '3000000087', 'CI factura de hace tres anos', true, interval '3 years');
  perform pg_temp.buyer_order(v_mine, '3000000095', 'CI factura de hace un ano', true, interval '1 year');
  -- Cuentas: un cliente que nunca facturó aquí, uno que además facturó (gana
  -- la factura), alguien del personal y un cliente sin nombre.
  perform pg_temp.account_with_id(v_client, '3000000103', '  CI cuenta sin facturas ');
  perform pg_temp.account_with_id(v_both, '3000000061', 'CI cuenta que facturo');
  perform pg_temp.account_with_id(v_staff, '3000000111', 'CI cuenta del personal');
  perform pg_temp.account_with_id(v_blank, '3000000129', '   ');

  perform pg_temp.as_user(v_admin);
  -- La factura de hace 100 días se reusa (los 90 días son del contacto) y
  -- gana a la cuenta con la misma cédula.
  v_r := public.billing_buyer_lookup('3000000061');
  if v_r is distinct from jsonb_build_object('ok', true, 'found', true, 'name', 'CI factura de hace cien dias',
       'email', 'ci.factura.de.hace.cien.dias@ci.test', 'address', 'Calle CI factura de hace cien dias') then
    raise exception 'FALLA 5: la factura de hace 100 días, ya sin contacto, debía reusarse antes que la cuenta: %', v_r;
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'sri.billing_lookup' and actor = v_admin
                    and target_type = 'order' and target_id = v_old::text
                    and detail->>'source' = 'invoice' and detail->>'id_masked' = '*******061') then
    raise exception 'FALLA 5: la consulta debía quedar con su pedido y el origen invoice';
  end if;
  -- Pasado el plazo de facturación, no, aunque la conservación no la borró.
  v_r := public.billing_buyer_lookup('3000000079');
  if v_r is distinct from '{"ok": true, "found": false}'::jsonb then
    raise exception 'FALLA 5: la factura de hace 7 años y un mes no debía reusarse: %', v_r;
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'sri.billing_lookup' and actor = v_admin and target_id is null
                    and detail->>'found' = 'false' and not (detail ? 'source')
                    and detail->>'id_masked' = '*******079') then
    raise exception 'FALLA 5: la consulta sin datos debía quedar en la bitácora sin pedido ni origen';
  end if;
  -- La cuenta del cliente que nunca facturó aquí: nombre y correo, sin dirección.
  v_r := public.billing_buyer_lookup('3000000103');
  if v_r is distinct from jsonb_build_object('ok', true, 'found', true, 'name', 'CI cuenta sin facturas',
       'email', (select email from public.profiles where id = v_client), 'address', null) then
    raise exception 'FALLA 5: la cuenta del cliente debía dar su nombre y su correo, sin dirección: %', v_r;
  end if;
  if not exists (select 1 from public.audit_log
                  where action = 'sri.billing_lookup' and actor = v_admin
                    and target_type = 'profile' and target_id = v_client::text
                    and detail->>'found' = 'true' and detail->>'source' = 'account'
                    and detail->>'id_masked' = '*******103') then
    raise exception 'FALLA 5: la consulta debía quedar con la cuenta, el origen account y enmascarada';
  end if;
  -- Una cuenta del personal o sin nombre, no.
  foreach v_id in array array['3000000111', '3000000129'] loop
    v_r := public.billing_buyer_lookup(v_id);
    if v_r is distinct from '{"ok": true, "found": false}'::jsonb then
      raise exception 'FALLA 5: % (personal o sin nombre) no debía encontrar nada: %', v_id, v_r;
    end if;
  end loop;
  -- Manda el plazo de Configuración → Datos: con 2 años, la de hace 3 no y la de hace 1 sí.
  update public.app_settings set value = to_jsonb(2) where key = 'billing_retention_years';
  v_r := public.billing_buyer_lookup('3000000087');
  if v_r is distinct from '{"ok": true, "found": false}'::jsonb then
    raise exception 'FALLA 5: con 2 años de facturación, la de hace 3 no debía reusarse: %', v_r;
  end if;
  v_r := public.billing_buyer_lookup('3000000095');
  if v_r->>'found' is distinct from 'true' or v_r->>'name' is distinct from 'CI factura de hace un ano' then
    raise exception 'FALLA 5: con 2 años de facturación, la de hace 1 debía encontrarse: %', v_r;
  end if;
  raise notice 'OK 5: la factura mientras se conserva (también ya sin contacto; no pasado el plazo de facturación) y, si no facturó aquí, la cuenta del cliente sin dirección; nunca la del personal ni una sin nombre';
end $$;
rollback;
