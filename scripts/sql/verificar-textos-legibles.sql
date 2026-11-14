-- =====================================================================
-- La bitácora y los textos legibles (lote 4, D110; revisión visual del
-- 3-nov) · pruebas como postgres (CI y npm run ci:local). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) Hallazgo 1 (migración 20261103121000): la marca de tiempo que escribe
--    la tarea del mapa (zone_stats_refreshed_at) no deja «Cambió un ajuste»;
--    un ajuste de verdad (mkt_k_min) sí, como siempre.
-- 2) Hallazgo 61 (migración 20261103122000): tax_certificate con un mensaje
--    por caso; quien no tiene ficha (Mi ficha) recibe 'not_found' con
--    «No tienes una ficha de empleado en este negocio.».
-- 3) Hallazgos 60 y 62 (20261103122000): compliance_overview trae los
--    cantones con feriados (holiday_cantons) y, por RUC, las regiones de sus
--    sucursales abiertas (current_regions).
-- 4) Hallazgo 83 (20261103122000): con una sola reserva de días pasados sin
--    cerrar, el aviso dice «Hay 1 reserva … márcala …».
-- Los correos son inventados («@ci.test»).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text, true);
end $$;
create or replace function pg_temp.mk_admin() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'textos-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 1) La marca de la tarea del mapa no es un ajuste del dueño
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_before int;
  v_k      jsonb := (select value from public.app_settings where key = 'mkt_k_min');
begin
  insert into public.app_settings (key, value) values ('zone_stats_refreshed_at', 'null'::jsonb)
  on conflict (key) do nothing;
  v_before := (select count(*) from public.audit_log where target_id = 'zone_stats_refreshed_at');
  update public.app_settings set value = to_jsonb(now()) where key = 'zone_stats_refreshed_at';
  update public.app_settings set value = to_jsonb(now() + interval '1 second') where key = 'zone_stats_refreshed_at';
  if (select count(*) from public.audit_log where target_id = 'zone_stats_refreshed_at') <> v_before then
    raise exception 'FALLA 1: la marca de la tarea del mapa dejó «Cambió un ajuste» en la bitácora';
  end if;
  update public.app_settings
     set value = to_jsonb(coalesce(public.try_int(v_k #>> '{}'), 3) + 1) where key = 'mkt_k_min';
  if not exists (select 1 from public.audit_log
                  where action = 'config.setting_changed' and target_id = 'mkt_k_min' and created_at = now()) then
    raise exception 'FALLA 1: un ajuste de verdad ya no deja su fila';
  end if;
  raise notice 'OK 1: zone_stats_refreshed_at no se anota; mkt_k_min sí';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) El formulario 107 con un mensaje por caso
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  v_r := public.tax_certificate(jsonb_build_object('year', 2025));
  if v_r->>'error' is distinct from 'not_found'
     or v_r->>'message' is distinct from 'No tienes una ficha de empleado en este negocio.' then
    raise exception 'FALLA 2: sin ficha propia debía decir que no tiene ficha: %', v_r;
  end if;
  v_r := public.tax_certificate('{}'::jsonb);
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' is distinct from 'Elige el año.' then
    raise exception 'FALLA 2: sin año debía pedir el año: %', v_r;
  end if;
  v_r := public.tax_certificate(jsonb_build_object('employee_id', 'x', 'year', 2025));
  if v_r->>'error' is distinct from 'invalid_input' or v_r->>'message' is distinct from 'Elige la persona.' then
    raise exception 'FALLA 2: con una persona que no es un id debía pedir la persona: %', v_r;
  end if;
  raise notice 'OK 2: el 107 dice qué falta (el año, la persona o la ficha propia)';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Los cantones y las regiones de hoy en el resumen de las declaraciones
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin    uuid := pg_temp.mk_admin();
  v_r        jsonb;
  v_entity   uuid := (select legal_entity_id from public.branches
                       where status <> 'closed' and legal_entity_id is not null and labor_region is not null
                       order by is_default desc limit 1);
  v_expected jsonb;
begin
  insert into public.module_switches (key, enabled) values ('module_rrhh', true), ('module_declaraciones', true)
  on conflict (tenant_id, key) do update set enabled = true;
  perform pg_temp.as_user(v_admin);
  v_r := public.compliance_overview();
  if v_r->>'ok' is distinct from 'true' or jsonb_typeof(v_r->'holiday_cantons') is distinct from 'array' then
    raise exception 'FALLA 3: el resumen no trae los cantones: %', left(v_r::text, 300);
  end if;
  if (select count(*) from jsonb_array_elements(v_r->'holiday_cantons'))
     <> (select count(distinct v.scope) from public.legal_parameter_versions v
          where v.key = 'local_holidays' and v.status = 'approved' and v.scope ~ '^EC-[a-z_]+-[a-z_]+$') then
    raise exception 'FALLA 3: los cantones del resumen no son los aprobados: %', v_r->'holiday_cantons';
  end if;
  if v_entity is not null then
    v_expected := (select jsonb_agg(distinct b.labor_region) from public.branches b
                    where b.legal_entity_id = v_entity and b.status <> 'closed' and b.labor_region is not null);
    if (select x->'current_regions' from jsonb_array_elements(v_r->'entities') x
         where x->>'id' = v_entity::text) is distinct from v_expected then
      raise exception 'FALLA 3: las regiones de hoy del RUC no son las de sus sucursales abiertas: %', v_r->'entities';
    end if;
  end if;
  raise notice 'OK 3: el resumen trae los cantones con feriados y las regiones de hoy de cada RUC';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) El aviso de las reservas de días pasados, en singular con una
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_tenant uuid := (select tenant_id from public.branches where is_default limit 1);
  v_n      int;
  v_msg    text;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, now() - interval '2 days', 2, 'PRUEBA textos', '0999991100', 'total', 'abierta', 'web');
  delete from public.automation_notices where jobname = 'reservations-closeout-daily';
  v_n := (select count(*) from public.reservations r
           where r.tenant_id = v_tenant and r.reserved_at < now() - interval '12 hours'
             and (r.status = 'abierta'
                  or (r.status = 'cerrada' and r.reserved_at > now() - interval '90 days'
                      and public.reservation_advance_unused(r.id) > 0)));
  perform public.reservations_closeout_daily();
  v_msg := (select message from public.automation_notices
             where jobname = 'reservations-closeout-daily' and tenant_id = v_tenant);
  if v_n = 1 and v_msg is distinct from
     'Hay 1 reserva de días pasados sin cerrar o con anticipo sin resolver: márcala «Entregado», ciérrala como «No llegó» o devuelve el anticipo (Órdenes → Reservas).' then
    raise exception 'FALLA 4: con una reserva el aviso debía ir en singular: %', v_msg;
  end if;
  if v_n > 1 and v_msg not like format('Hay %s reservas de días pasados %%márcalas%%', v_n) then
    raise exception 'FALLA 4: con % reservas el aviso debía ir en plural: %', v_n, v_msg;
  end if;
  raise notice 'OK 4: el aviso concuerda con % reserva(s)', v_n;
end $$;
rollback;
