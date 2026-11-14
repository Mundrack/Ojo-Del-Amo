-- =====================================================================
-- 2.5 · Automatizaciones y reautenticación fuerte · pruebas como postgres
-- (CI, docs/08 «Automatizaciones», migración 20261015100000). Cada bloque
-- va en una transacción que se deshace: lo que cambie cron.alter_job, la
-- bitácora, las cuentas, los factores y las sesiones de prueba también.
--
-- Las sesiones son claims simulados (request.jwt.claims): `aal`, `amr` y
-- `session_id` como los arma Supabase Auth, con la hora de la transacción.
-- La reautenticación fuerte ata el código a la app del dueño (SA-1): por eso
-- cada sesión fuerte se siembra en auth.mfa_factors (un TOTP verificado de
-- hace 48 horas) y en auth.sessions (en aal2 con ese factor), como las deja
-- mfa.verify. Por la API no se puede fabricar un factor de más de 24 horas:
-- la prueba positiva de la reautenticación vive aquí (verify:schema §8u
-- prueba que una sesión firmada sin ese factor no alcanza).
--
-- 1) recent_strong_auth: la forma del JWT (sin claims, claims que no son
--    JSON, aal1, sin `amr` o con otra forma, solo contraseña o solo código,
--    viejos, del futuro, el borde de la ventana) y el factor: sin
--    `session_id` o con uno raro, sesión de otra persona, cerrada, en aal1 o
--    vencida, factor sin verificar, factor recién registrado o de 23 horas,
--    un segundo factor más nuevo (aunque tenga más de 24 horas) y el factor
--    viejo y único (el único caso verdadero).
-- 2) automation_schedule_ok: cada forma de horario, válida e inválida.
-- 3) El catálogo frente a pg_cron: las mismas tareas en los dos lados (sin
--    repetidas); las legales no se pausan; sri-dispatch es fija y, desde
--    3.1, corre cada minuto (de respaldo del envío inmediato); cada
--    horario de hoy tiene la forma de su tipo.
-- 4) list_automations: solo el dueño; trae el horario, el estado y la
--    última corrida (con el mensaje recortado); una tarea fuera del
--    catálogo sale como «other».
-- 5) set_automation: forbidden, reauth_required (sin reautenticación, con
--    una vieja y con una app registrada recién), invalid_input (pedido,
--    motivo y horario), not_found, invalid_state (legal, fija, lo mismo) y
--    los cambios reales (horario, pausa y reanudar) con su bitácora.
-- 6) La tarifa de IVA: agregar y borrar un periodo piden la reautenticación
--    y el motivo, que queda en la bitácora.
-- 7) La consola de la plataforma: aprobar o rechazar pide la
--    reautenticación; la bitácora guarda el motivo.
-- 8) Lo demás que cambia el IVA (SA-2): la categoría de un plato (la RPC y
--    el trigger que cierra el PATCH directo), el régimen de la entidad legal
--    y el catastro turístico, solo cuando cambian, con motivo y bitácora.
-- 9) Facturación no se apaga con comprobantes de producción en cola (SA-3).
-- 10) F-336 (D78, migración 20261029325000): con trabajo y sin la clave del
--    despertador en Vault, la tarea deja un aviso en Configuración →
--    Automatizaciones, una vez cada 20 horas (la diaria del día siguiente
--    sí avisa); sin trabajo no avisa, y con la clave despierta a su función.
-- =====================================================================
\set ON_ERROR_STOP on

-- Claims de una sesión: aal, amr y session_id tal cual (amr puede ser cualquier JSON).
create or replace function pg_temp.session(p_uid uuid, p_aal text, p_amr jsonb, p_session uuid default null)
returns void language sql as $$
  select set_config('request.jwt.claims',
    (jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)
      || case when p_amr is null then '{}'::jsonb else jsonb_build_object('amr', p_amr) end
      || case when p_session is null then '{}'::jsonb else jsonb_build_object('session_id', p_session) end)::text,
    true);
$$;
-- Una entrada de amr de hace p_age segundos (negativo = en el futuro).
create or replace function pg_temp.amr(p_method text, p_age int) returns jsonb language sql as $$
  select jsonb_build_object('method', p_method, 'timestamp', floor(extract(epoch from now())) - p_age);
$$;
-- Contraseña y código de hace p_age segundos.
create or replace function pg_temp.fresh(p_age int default 0) returns jsonb language sql as $$
  select jsonb_build_array(pg_temp.amr('totp', p_age), pg_temp.amr('password', p_age));
$$;
-- Un factor TOTP de la cuenta registrado hace p_age_hours horas (verificado salvo que se diga).
create or replace function pg_temp.factor(p_uid uuid, p_age_hours int, p_status text default 'verified')
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_id, p_uid, 'CI ' || v_id, 'totp', p_status::auth.factor_status,
          now() - make_interval(hours => p_age_hours), now());
  return v_id;
end $$;
-- Una sesión de la cuenta subida a aal2 con ese factor, como la deja mfa.verify.
create or replace function pg_temp.auth_session(p_uid uuid, p_factor uuid, p_aal text default 'aal2')
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
  values (v_id, p_uid, now(), now(), p_factor, p_aal::auth.aal_level);
  return v_id;
end $$;
-- La sesión de la app del dueño: con su factor verificado más viejo (si no
-- tiene, uno de hace 48 horas); la crea la primera vez y después la reutiliza.
create or replace function pg_temp.owner_session(p_uid uuid) returns uuid language plpgsql as $$
declare
  v_factor  uuid;
  v_session uuid;
begin
  select f.id into v_factor from auth.mfa_factors f
   where f.user_id = p_uid and f.status = 'verified'
   order by f.created_at, f.id limit 1;
  if v_factor is null then
    v_factor := pg_temp.factor(p_uid, 48);
  end if;
  select s.id into v_session from auth.sessions s
   where s.user_id = p_uid and s.factor_id = v_factor and s.aal = 'aal2'
   order by s.created_at limit 1;
  if v_session is null then
    v_session := pg_temp.auth_session(p_uid, v_factor);
  end if;
  return v_session;
end $$;
-- Sesión fuerte: contraseña y código de hace p_age segundos, en aal2, con la app del dueño.
create or replace function pg_temp.strong(p_uid uuid, p_age int default 0) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal2', pg_temp.fresh(p_age), pg_temp.owner_session(p_uid));
$$;
-- Sesión solo con contraseña (la de entrar al panel sin app), en aal1.
create or replace function pg_temp.weak(p_uid uuid) returns void language sql as $$
  select pg_temp.session(p_uid, 'aal1', jsonb_build_array(pg_temp.amr('password', 0)));
$$;
-- Una cuenta de prueba con su rol ('admin' o 'cliente').
create or replace function pg_temp.mk_user(p_role text) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'auto-' || v_id || '@ci.test');
  if p_role <> 'cliente' then
    update public.profiles set role = p_role::public.profile_role where id = v_id;
  end if;
  return v_id;
end $$;
-- El código de error de una respuesta (o 'ok').
create or replace function pg_temp.code(p jsonb) returns text language sql as $$
  select case when p->>'ok' = 'true' then 'ok' else coalesce(p->>'error', 'sin_error') end;
$$;

-- ---------------------------------------------------------------------
-- 1) recent_strong_auth
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_uid     uuid := pg_temp.mk_user('cliente');
  v_other   uuid := pg_temp.mk_user('cliente');
  v_session uuid;
  v_s       uuid;
  v_old     uuid;
  v_new     uuid;
begin
  -- La forma del JWT, con la sesión y la app del dueño en orden: solo cambian los claims.
  v_session := pg_temp.owner_session(v_uid);
  perform set_config('request.jwt.claims', '', true);
  if public.recent_strong_auth() then raise exception 'sin claims contó como fuerte'; end if;
  perform set_config('request.jwt.claims', 'esto no es json', true);
  if public.recent_strong_auth() then raise exception 'claims que no son JSON contaron como fuertes'; end if;
  perform pg_temp.session(v_uid, 'aal1', pg_temp.fresh(), v_session);
  if public.recent_strong_auth() then raise exception 'aal1 contó como fuerte aunque el amr sea fresco'; end if;
  perform pg_temp.session(v_uid, 'aal2', null, v_session);
  if public.recent_strong_auth() then raise exception 'aal2 sin amr contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', '"password totp"'::jsonb, v_session);
  if public.recent_strong_auth() then raise exception 'un amr que no es arreglo contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', '["password", "totp"]'::jsonb, v_session);
  if public.recent_strong_auth() then raise exception 'un amr de textos (no objetos) contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', jsonb_build_array(
    jsonb_build_object('method', 'password', 'timestamp', floor(extract(epoch from now()))::text),
    jsonb_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))::text)), v_session);
  if public.recent_strong_auth() then raise exception 'un timestamp de texto contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', jsonb_build_array(pg_temp.amr('password', 0)), v_session);
  if public.recent_strong_auth() then raise exception 'solo la contraseña contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', jsonb_build_array(pg_temp.amr('totp', 0)), v_session);
  if public.recent_strong_auth() then raise exception 'solo el código contó como fuerte'; end if;
  -- La contraseña fresca con un código viejo (o al revés) no alcanza.
  perform pg_temp.session(v_uid, 'aal2', jsonb_build_array(pg_temp.amr('totp', 301), pg_temp.amr('password', 0)), v_session);
  if public.recent_strong_auth() then raise exception 'un código de hace 301 s contó como fresco'; end if;
  perform pg_temp.session(v_uid, 'aal2', jsonb_build_array(pg_temp.amr('totp', 0), pg_temp.amr('password', 600)), v_session);
  if public.recent_strong_auth() then raise exception 'una contraseña de hace 10 minutos contó como fresca'; end if;
  -- El borde de la ventana de 5 minutos.
  perform pg_temp.strong(v_uid, 299);
  if not public.recent_strong_auth() then raise exception 'contraseña y código de hace 299 s no contaron'; end if;
  perform pg_temp.strong(v_uid, 301);
  if public.recent_strong_auth() then raise exception 'contraseña y código de hace 301 s contaron'; end if;
  if not public.recent_strong_auth(600) then raise exception 'con una ventana de 600 s, los de hace 301 s no contaron'; end if;
  -- Relojes: unos segundos en el futuro se aceptan; dos minutos, no.
  perform pg_temp.strong(v_uid, -30);
  if not public.recent_strong_auth() then raise exception 'un tiempo 30 s en el futuro no contó'; end if;
  perform pg_temp.strong(v_uid, -120);
  if public.recent_strong_auth() then raise exception 'un tiempo 2 minutos en el futuro contó'; end if;
  -- Ventanas absurdas no valen.
  perform pg_temp.strong(v_uid, 0);
  if not public.recent_strong_auth() then raise exception 'contraseña y código de ahora, con la app vieja y única, no contaron'; end if;
  if public.recent_strong_auth(0) or public.recent_strong_auth(null) or public.recent_strong_auth(4000) then
    raise exception 'una ventana de 0 s, nula o de más de una hora contó';
  end if;
  -- Otros métodos no reemplazan al código.
  perform pg_temp.session(v_uid, 'aal2', jsonb_build_array(pg_temp.amr('otp', 0), pg_temp.amr('password', 0)), v_session);
  if public.recent_strong_auth() then raise exception 'un otp por correo reemplazó al código de la app'; end if;

  -- La sesión: sin session_id, con uno que no es uuid, de otra persona, que no existe.
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh());
  if public.recent_strong_auth() then raise exception 'un JWT sin session_id contó como fuerte'; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated', 'aal', 'aal2',
    'amr', pg_temp.fresh(), 'session_id', 'no-es-un-uuid')::text, true);
  if public.recent_strong_auth() then raise exception 'un session_id que no es uuid contó como fuerte'; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated', 'aal', 'aal2',
    'amr', pg_temp.fresh(), 'session_id', 12345)::text, true);
  if public.recent_strong_auth() then raise exception 'un session_id numérico contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), gen_random_uuid());
  if public.recent_strong_auth() then raise exception 'una sesión que no existe contó como fuerte'; end if;
  perform pg_temp.session(v_other, 'aal2', pg_temp.fresh(), v_session);
  if public.recent_strong_auth() then raise exception 'la sesión del dueño sirvió con el JWT de otra persona'; end if;
  -- Una sesión de otra persona que apuntara a la app del dueño tampoco (Auth no
  -- la arma así, pero la base no lo da por hecho).
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), pg_temp.auth_session(v_other,
    (select factor_id from auth.sessions where id = v_session)));
  if public.recent_strong_auth() then raise exception 'una sesión de otra persona sirvió con la app del dueño'; end if;
  -- La fila de la sesión: en aal1, vencida o cerrada (signOut borra la fila).
  update auth.sessions set aal = 'aal1' where id = v_session;
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), v_session);
  if public.recent_strong_auth() then raise exception 'una sesión que en la base está en aal1 contó como fuerte'; end if;
  update auth.sessions set aal = 'aal2', not_after = now() - interval '1 minute' where id = v_session;
  if public.recent_strong_auth() then raise exception 'una sesión vencida (not_after) contó como fuerte'; end if;
  update auth.sessions set not_after = now() + interval '1 day' where id = v_session;
  if not public.recent_strong_auth() then raise exception 'una sesión con not_after futuro no contó'; end if;
  delete from auth.sessions where id = v_session;
  if public.recent_strong_auth() then raise exception 'una sesión cerrada (sin fila) contó como fuerte'; end if;

  -- El factor (SA-1): recién registrado, de 23 horas, sin verificar, un segundo más nuevo.
  v_uid := pg_temp.mk_user('cliente');
  v_s := pg_temp.auth_session(v_uid, pg_temp.factor(v_uid, 0));
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), v_s);
  if public.recent_strong_auth() then raise exception 'una app registrada ahora (la única) contó como fuerte'; end if;
  v_uid := pg_temp.mk_user('cliente');
  v_s := pg_temp.auth_session(v_uid, pg_temp.factor(v_uid, 23));
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), v_s);
  if public.recent_strong_auth() then raise exception 'una app de hace 23 horas contó como fuerte'; end if;
  v_uid := pg_temp.mk_user('cliente');
  v_s := pg_temp.auth_session(v_uid, pg_temp.factor(v_uid, 48, 'unverified'));
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), v_s);
  if public.recent_strong_auth() then raise exception 'un factor sin verificar contó como fuerte'; end if;
  -- La app vieja del dueño y una segunda más nueva (de un intruso con su sesión).
  v_uid := pg_temp.mk_user('cliente');
  v_old := pg_temp.factor(v_uid, 72);
  v_new := pg_temp.factor(v_uid, 0);
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), pg_temp.auth_session(v_uid, v_new));
  if public.recent_strong_auth() then raise exception 'una segunda app registrada ahora contó como fuerte'; end if;
  update auth.mfa_factors set created_at = now() - interval '30 hours' where id = v_new;
  if public.recent_strong_auth() then raise exception 'una segunda app de 30 horas, más nueva que la del dueño, contó como fuerte'; end if;
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), pg_temp.auth_session(v_uid, v_old));
  if not public.recent_strong_auth() then raise exception 'la app vieja del dueño no contó por tener otra más nueva'; end if;
  -- Un factor más viejo que no se verificó no le quita el lugar a la app del dueño.
  perform pg_temp.factor(v_uid, 100, 'unverified');
  if not public.recent_strong_auth() then raise exception 'un factor viejo sin verificar le quitó el lugar a la app del dueño'; end if;
  -- Si el dueño pierde su app (se borra), la del intruso pasa a ser la más vieja: espera sus 24 horas.
  delete from auth.mfa_factors where id = v_old;
  update auth.mfa_factors set created_at = now() - interval '2 hours' where id = v_new;
  perform pg_temp.session(v_uid, 'aal2', pg_temp.fresh(), pg_temp.auth_session(v_uid, v_new));
  if public.recent_strong_auth() then raise exception 'la app del intruso sirvió antes de sus 24 horas'; end if;
  raise notice '1) recent_strong_auth: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) automation_schedule_ok
-- ---------------------------------------------------------------------
do $$
declare r record;
begin
  for r in select * from (values
      ('daily', '15 9 * * *', true),
      ('daily', '0 0 * * *', true),
      ('daily', '59 23 * * *', true),
      ('daily', '15 09 * * *', false),
      ('daily', '60 9 * * *', false),
      ('daily', '0 24 * * *', false),
      ('daily', '*/5 * * * *', false),
      ('daily', '0 9 * * 1', false),
      ('daily', '0 9,10 * * *', false),
      ('daily', '0 9 * * *; select 1', false),
      ('daily', ' 0 9 * * *', false),
      ('weekly', '0 11 * * 1', true),
      ('weekly', '30 2 * * 0', true),
      ('weekly', '0 11 * * 7', false),
      ('weekly', '0 11 * * 1-5', false),
      ('weekly', '0 11 * * mon', false),
      ('weekly', '0 11 * * *', false),
      ('monthly', '0 8 1 * *', true),
      ('monthly', '50 23 28 * *', true),
      ('monthly', '0 5 1 * *', true),
      ('monthly', '59 4 1 * *', false),
      ('monthly', '0 2 2 * *', true),
      ('monthly', '0 8 29 * *', false),
      ('monthly', '0 8 0 * *', false),
      ('monthly', '0 8 1 1 *', false),
      ('monthly', '0 8 L * *', false),
      ('fixed', '*/5 * * * *', false),
      ('otro', '0 9 * * *', false),
      (null, '0 9 * * *', false),
      ('daily', null, false)
    ) as t(kind, schedule, expected) loop
    if public.automation_schedule_ok(r.kind, r.schedule) is distinct from r.expected then
      raise exception 'automation_schedule_ok(%, %) dio %, se esperaba %',
        r.kind, r.schedule, public.automation_schedule_ok(r.kind, r.schedule), r.expected;
    end if;
  end loop;
  raise notice '2) automation_schedule_ok: OK';
end $$;

-- ---------------------------------------------------------------------
-- 3) El catálogo frente a pg_cron
-- ---------------------------------------------------------------------
do $$
declare
  v_missing text;
  v_extra   text;
  v_bad     text;
begin
  -- Sin cifra fija: el catálogo no repite tareas y coincide con cron.job en los dos sentidos.
  if (select count(*) from public.automation_catalog()) = 0
     or (select count(*) from public.automation_catalog())
        <> (select count(distinct jobname) from public.automation_catalog()) then
    raise exception 'el catálogo está vacío o repite tareas';
  end if;
  select string_agg(c.jobname, ', ') into v_missing
    from public.automation_catalog() c
   where not exists (select 1 from cron.job j where j.jobname = c.jobname and j.username = current_user);
  select string_agg(j.jobname, ', ') into v_extra
    from cron.job j
   where j.username = current_user and j.database = current_database()
     and j.jobname not in (select c.jobname from public.automation_catalog() c);
  if v_missing is not null or v_extra is not null then
    raise exception 'catálogo y pg_cron no coinciden: faltan en pg_cron [%], faltan en el catálogo [%]', v_missing, v_extra;
  end if;
  if exists (select 1 from public.automation_catalog() where category not in ('legal', 'negocio', 'marketing')
             or schedule_kind not in ('daily', 'weekly', 'monthly', 'fixed'))
     -- D64 (docs/09, F-274): contact-retention-daily, el contacto vencido cada día, legal y sin pausa.
     or (select string_agg(jobname, ',' order by jobname) from public.automation_catalog() where not pausable)
        <> 'audit-log-monthly,contact-retention-daily,delivery-coords-daily,delivery-drivers-daily,legal-watch-purge-monthly,loyalty-unlink-daily,payphone-reverse,receipt-cleanup-daily,retention-monthly,sri-dispatch'
     or exists (select 1 from public.automation_catalog() where category = 'legal' and pausable)
     -- 4.2: unpaid-expiry también es fija (cada 15 minutos), pero se pausa;
     -- B7.1: translation-dispatch, igual, cada 5; B9.1: refund-expiry, cada 15;
     -- F-140: payphone-reverse, cada 5, legal y sin pausa (el dinero del cliente).
     or (select string_agg(jobname, ',' order by jobname) from public.automation_catalog() where schedule_kind = 'fixed')
        <> 'payphone-reverse,refund-expiry,sri-dispatch,translation-dispatch,unpaid-expiry' then
    raise exception 'el catálogo cambió: las legales (y solo ellas) no se pausan y las fijas son payphone-reverse, refund-expiry, sri-dispatch, translation-dispatch y unpaid-expiry';
  end if;
  -- Cada horario de hoy tiene la forma de su tipo: el panel puede escribirlo en hora de Quito.
  select string_agg(c.jobname || ' «' || j.schedule || '»', ', ') into v_bad
    from public.automation_catalog() c
    join cron.job j on j.jobname = c.jobname and j.username = current_user
   where c.schedule_kind <> 'fixed' and not public.automation_schedule_ok(c.schedule_kind, j.schedule);
  if v_bad is not null then
    raise exception 'horarios que no tienen la forma de su tipo: %', v_bad;
  end if;
  -- 3.1: sri-dispatch es el respaldo del envío inmediato y corre cada minuto, activa.
  if not exists (select 1 from cron.job where jobname = 'sri-dispatch' and username = current_user
                  and schedule = '*/1 * * * *' and active) then
    raise exception 'sri-dispatch no corre cada minuto o está pausada (3.1: el respaldo del envío inmediato)';
  end if;
  raise notice '3) el catálogo frente a pg_cron: OK';
end $$;

-- ---------------------------------------------------------------------
-- 4) list_automations
-- ---------------------------------------------------------------------
begin;
-- El interruptor de MFA del dueño no cambia lo que se prueba aquí.
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_client uuid := pg_temp.mk_user('cliente');
  v_jobid  bigint := (select jobid from cron.job where jobname = 'zone-stats-daily' and username = current_user);
  v_count  int := (select count(*) from public.automation_catalog());
  v_r      jsonb;
  v_row    jsonb;
begin
  -- Una corrida fallida con un mensaje largo (runid alto: la secuencia es de pg_cron).
  insert into cron.job_run_details (jobid, runid, job_pid, database, username, command, status, return_message, start_time, end_time)
  values (v_jobid, 9000000000000000001, 0, current_database(), current_user, 'select 1', 'failed',
          repeat('x', 500), now() - interval '1 hour', now() - interval '59 minutes');
  -- Una tarea fuera del catálogo (como si alguien la creara a mano).
  perform cron.schedule('prueba-fuera-del-catalogo', '0 3 * * *', 'select 1');

  perform pg_temp.strong(v_client);
  if pg_temp.code(public.list_automations()) <> 'forbidden' then
    raise exception 'un cliente vio las automatizaciones';
  end if;
  perform pg_temp.weak(v_admin);
  v_r := public.list_automations();
  if pg_temp.code(v_r) <> 'ok' or jsonb_array_length(v_r->'data') <> v_count + 1 then
    raise exception 'el dueño no ve las % tareas y la de fuera del catálogo: %', v_count, left(v_r::text, 300);
  end if;
  select e into v_row from jsonb_array_elements(v_r->'data') e where e->>'jobname' = 'zone-stats-daily';
  if v_row->>'category' <> 'marketing' or (v_row->>'pausable')::boolean is not true
     or v_row->>'schedule_kind' <> 'daily' or (v_row->>'exists')::boolean is not true
     or v_row->>'schedule' is null or jsonb_typeof(v_row->'active') <> 'boolean'
     or v_row->'last_run'->>'status' <> 'failed'
     or char_length(v_row->'last_run'->>'message') <> 300
     or v_row->'last_run'->>'start_time' is null or v_row->'last_run'->>'end_time' is null then
    raise exception 'zone-stats-daily no trae su tipo, horario, estado o última corrida: %', v_row;
  end if;
  select e into v_row from jsonb_array_elements(v_r->'data') e where e->>'jobname' = 'retention-monthly';
  if v_row->>'category' <> 'legal' or (v_row->>'pausable')::boolean is not false or v_row->>'schedule_kind' <> 'monthly' then
    raise exception 'retention-monthly no sale como legal y sin pausa: %', v_row;
  end if;
  select e into v_row from jsonb_array_elements(v_r->'data') e where e->>'jobname' = 'prueba-fuera-del-catalogo';
  if v_row->>'category' <> 'other' or (v_row->>'pausable')::boolean is not false or v_row->>'schedule_kind' <> 'fixed'
     or (v_r->'data'->-1->>'jobname') <> 'prueba-fuera-del-catalogo' then
    raise exception 'la tarea fuera del catálogo no sale al final, como «other» y sin tocar: %', v_row;
  end if;
  -- El orden es el del catálogo: primero las legales, sri-dispatch arriba.
  if v_r->'data'->0->>'jobname' <> 'sri-dispatch' then
    raise exception 'el orden no es el del catálogo: %', v_r->'data'->0->>'jobname';
  end if;
  raise notice '4) list_automations: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) set_automation
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin    uuid := pg_temp.mk_user('admin');
  v_client   uuid := pg_temp.mk_user('cliente');
  v_old      text := (select schedule from cron.job where jobname = 'zone-stats-daily' and username = current_user);
  v_new      text := case when (select schedule from cron.job where jobname = 'zone-stats-daily' and username = current_user) = '7 10 * * *'
                          then '8 10 * * *' else '7 10 * * *' end;
  v_r        jsonb;
  v_audit    public.audit_log%rowtype;
  v_before   bigint := (select coalesce(max(id), 0) from public.audit_log);
  c          text;
begin
  -- Que la prueba empiece con la tarea activa (la transacción lo deshace).
  perform cron.alter_job(job_id => (select jobid from cron.job where jobname = 'zone-stats-daily' and username = current_user),
                         active => true);
  -- Quién y con qué sesión.
  perform pg_temp.strong(v_client);
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause',
       'reason', 'prueba'))) <> 'forbidden' then
    raise exception 'un cliente con sesión fuerte cambió una automatización';
  end if;
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause',
       'reason', 'prueba'))) <> 'reauth_required' then
    raise exception 'el dueño sin reautenticación cambió una automatización';
  end if;
  perform pg_temp.strong(v_admin, 600);
  v_r := public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause', 'reason', 'prueba'));
  if v_r is distinct from public.reauth_required()
     or v_r->>'message' not like '%24 horas%' then
    raise exception 'una reautenticación de hace 10 minutos alcanzó o la respuesta no es la única: %', v_r;
  end if;
  -- SA-1: contraseña y código de ahora, pero de una app registrada recién (la del intruso).
  perform pg_temp.session(v_admin, 'aal2', pg_temp.fresh(),
                          pg_temp.auth_session(v_admin, pg_temp.factor(v_admin, 0)));
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause',
       'reason', 'prueba'))) <> 'reauth_required' then
    raise exception 'el código de una segunda app registrada recién cambió una automatización';
  end if;
  if (select active from cron.job where jobname = 'zone-stats-daily' and username = current_user) is not true then
    raise exception 'un intento rechazado pausó la tarea';
  end if;

  -- Con la reautenticación fresca: lo que no se acepta.
  perform pg_temp.strong(v_admin);
  foreach c in array array[
    public.set_automation(null)::text,
    public.set_automation('[]'::jsonb)::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause', 'reason', 'no'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause', 'reason', repeat('m', 301)))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'detener', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 123, 'action', 'pause', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule', 'schedule', 5, 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule', 'schedule', '*/5 * * * *', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule', 'schedule', '0 9 * * 1', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule', 'schedule', '0 9 * * *; select 1', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'retention-monthly', 'action', 'schedule', 'schedule', '0 2 1 * *', 'reason', 'prueba'))::text,
    public.set_automation(jsonb_build_object('jobname', 'ai-weekly', 'action', 'schedule', 'schedule', '0 11 * * 8', 'reason', 'prueba'))::text
  ] loop
    if pg_temp.code(c::jsonb) <> 'invalid_input' then
      raise exception 'se esperaba invalid_input y vino: %', c;
    end if;
  end loop;
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'no-existe', 'action', 'pause',
       'reason', 'prueba'))) <> 'not_found' then
    raise exception 'una tarea que no está en el catálogo no dio not_found';
  end if;
  -- Lo que la tarea no admite.
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'retention-monthly', 'action', 'pause',
       'reason', 'quiero pausarla'))) <> 'invalid_state'
     or pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'sri-dispatch', 'action', 'pause',
       'reason', 'quiero pausarla'))) <> 'invalid_state'
     or pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'sri-dispatch', 'action', 'schedule',
       'schedule', '0 9 * * *', 'reason', 'cada día basta'))) <> 'invalid_state'
     or pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule',
       'schedule', v_old, 'reason', 'la misma hora'))) <> 'invalid_state'
     or pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'resume',
       'reason', 'ya está activa'))) <> 'invalid_state' then
    raise exception 'una legal se pausó, la fija cambió o se «cambió» a lo mismo';
  end if;
  if exists (select 1 from public.audit_log where id > v_before and action = 'automation.updated') then
    raise exception 'un intento rechazado dejó fila en la bitácora';
  end if;

  -- Cambiar la hora: queda en pg_cron y en la bitácora, con el antes, el después y el motivo.
  v_r := public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'schedule',
           'schedule', v_new, 'reason', '  Más tarde, después del cierre  '));
  if pg_temp.code(v_r) <> 'ok' or v_r->>'schedule' <> v_new or (v_r->>'active')::boolean is not true
     or (select schedule from cron.job where jobname = 'zone-stats-daily' and username = current_user) <> v_new then
    raise exception 'el cambio de hora no quedó en pg_cron: %', v_r;
  end if;
  select * into v_audit from public.audit_log where id > v_before and action = 'automation.updated' order by id desc limit 1;
  if v_audit.id is null or v_audit.actor <> v_admin or v_audit.target_type <> 'cron_job'
     or v_audit.target_id <> 'zone-stats-daily' or v_audit.detail->>'action' <> 'schedule'
     or v_audit.detail->'before'->>'schedule' <> v_old or v_audit.detail->'after'->>'schedule' <> v_new
     or v_audit.detail->>'reason' <> 'Más tarde, después del cierre' then
    raise exception 'la bitácora del cambio de hora no dice quién, qué, antes, después y motivo: %', to_jsonb(v_audit);
  end if;
  -- Pausar y reanudar una del negocio.
  v_r := public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause', 'reason', 'Temporada baja'));
  if pg_temp.code(v_r) <> 'ok' or (v_r->>'active')::boolean is not false
     or (select active from cron.job where jobname = 'zone-stats-daily' and username = current_user) is not false then
    raise exception 'la pausa no quedó en pg_cron: %', v_r;
  end if;
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'pause',
       'reason', 'otra vez'))) <> 'invalid_state' then
    raise exception 'pausar algo pausado no dio invalid_state';
  end if;
  v_r := public.set_automation(jsonb_build_object('jobname', 'zone-stats-daily', 'action', 'resume', 'reason', 'Vuelve la temporada'));
  if pg_temp.code(v_r) <> 'ok'
     or (select active from cron.job where jobname = 'zone-stats-daily' and username = current_user) is not true
     or (select schedule from cron.job where jobname = 'zone-stats-daily' and username = current_user) <> v_new then
    raise exception 'reanudar no la dejó activa con su hora: %', v_r;
  end if;
  if (select count(*) from public.audit_log where id > v_before and action = 'automation.updated') <> 3 then
    raise exception 'la bitácora no tiene los tres cambios';
  end if;
  -- Una legal pausada a mano (SQL Editor) sí se reanuda desde el panel, y su hora sí cambia.
  perform cron.alter_job(job_id => (select jobid from cron.job where jobname = 'retention-monthly' and username = current_user),
                         active => false);
  if pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'retention-monthly', 'action', 'resume',
       'reason', 'La ley la pide'))) <> 'ok'
     or pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'retention-monthly', 'action', 'schedule',
       'schedule', '30 9 2 * *', 'reason', 'El día 2 a media mañana'))) <> 'ok'
     or pg_temp.code(public.set_automation(jsonb_build_object('jobname', 'ai-weekly', 'action', 'schedule',
       'schedule', '30 12 * * 2', 'reason', 'Los martes'))) <> 'ok' then
    raise exception 'una legal pausada no se reanudó o no se le pudo cambiar la hora (o la semanal no cambió)';
  end if;
  raise notice '5) set_automation: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) La tarifa de IVA: reautenticación y motivo
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_client uuid := pg_temp.mk_user('cliente');
  v_period jsonb := jsonb_build_object('starts_on', '2099-02-10', 'ends_on', '2099-02-11', 'rate', 8,
                                       'sri_code', '8', 'tourism_only', true, 'decree', 'Prueba de la CI');
  v_r      jsonb;
  v_id     uuid;
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
begin
  perform pg_temp.strong(v_client);
  if pg_temp.code(public.save_tax_rate_period(v_period || '{"reason": "prueba"}')) <> 'forbidden'
     or pg_temp.code(public.delete_tax_rate_period(gen_random_uuid(), 'prueba')) <> 'forbidden' then
    raise exception 'un cliente tocó la tarifa de IVA';
  end if;
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.save_tax_rate_period(v_period || '{"reason": "Decreto de feriado"}')) <> 'reauth_required' then
    raise exception 'el dueño sin reautenticación agregó una tarifa de IVA';
  end if;
  perform pg_temp.strong(v_admin);
  if pg_temp.code(public.save_tax_rate_period(v_period)) <> 'invalid_input'
     or pg_temp.code(public.save_tax_rate_period(v_period || '{"reason": "no"}')) <> 'invalid_input'
     or pg_temp.code(public.save_tax_rate_period(v_period || '{"reason": "Decreto", "tourism_only": "si"}')) <> 'invalid_input'
     or pg_temp.code(public.save_tax_rate_period(v_period || '{"reason": "Decreto", "rate": 101}')) <> 'invalid_input' then
    raise exception 'una tarifa sin motivo, con «tourism_only» raro o con un porcentaje imposible entró';
  end if;
  if exists (select 1 from public.tax_rate_periods where starts_on = date '2099-02-10') then
    raise exception 'un intento rechazado dejó la tarifa';
  end if;
  v_r := public.save_tax_rate_period(v_period || '{"reason": "Decreto Ejecutivo de feriado (prueba)"}');
  v_id := (v_r->>'id')::uuid;
  if pg_temp.code(v_r) <> 'ok'
     or not exists (select 1 from public.tax_rate_periods where id = v_id and rate = 8 and tourism_only)
     or (select detail->>'reason' from public.audit_log where id > v_before and action = 'sri.tax_period_saved'
          and target_id = v_id::text) <> 'Decreto Ejecutivo de feriado (prueba)' then
    raise exception 'la tarifa no quedó o su bitácora no tiene el motivo: %', v_r;
  end if;
  -- Borrarla pide lo mismo.
  perform pg_temp.weak(v_admin);
  if pg_temp.code(public.delete_tax_rate_period(v_id, 'Se cargó mal')) <> 'reauth_required' then
    raise exception 'el dueño sin reautenticación borró una tarifa';
  end if;
  perform pg_temp.strong(v_admin);
  if pg_temp.code(public.delete_tax_rate_period(v_id)) <> 'invalid_input'
     or pg_temp.code(public.delete_tax_rate_period(v_id, ' x ')) <> 'invalid_input' then
    raise exception 'una tarifa se borró sin motivo';
  end if;
  if pg_temp.code(public.delete_tax_rate_period(gen_random_uuid(), 'No existe')) <> 'not_found' then
    raise exception 'borrar una tarifa que no existe no dio not_found';
  end if;
  -- La lectura va en otra sentencia: una sola no ve lo que escribe la función que llama.
  v_r := public.delete_tax_rate_period(v_id, 'Se cargó mal el decreto');
  if pg_temp.code(v_r) <> 'ok'
     or exists (select 1 from public.tax_rate_periods where id = v_id)
     or (select detail->>'reason' from public.audit_log where id > v_before and action = 'sri.tax_period_deleted'
          and target_id = v_id::text) <> 'Se cargó mal el decreto' then
    raise exception 'borrar la tarifa no la quitó o su bitácora no tiene el motivo';
  end if;
  raise notice '6) la tarifa de IVA: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) La consola de la plataforma: aprobar o rechazar pide reautenticación
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_dev    uuid := gen_random_uuid();
  v_r      jsonb;
  v_id     uuid;
  v_id2    uuid;
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
begin
  insert into auth.users (id, email) values (v_dev, 'auto-dev-' || v_dev || '@ci.test');
  insert into public.platform_admins (user_id) values (v_dev);
  -- Teclear un borrador no cambia ningún valor: no pide reautenticación.
  perform pg_temp.weak(v_dev);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 500, 'applies_from', '2099-01-01',
           'legal_basis', 'Acuerdo de prueba de la CI', 'evidence_excerpt', 'el SBU queda en 500'));
  v_id := (v_r->>'id')::uuid;
  if pg_temp.code(v_r) <> 'ok' then raise exception 'el borrador no entró: %', v_r; end if;
  if pg_temp.code(public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true,
       'confirm_big_change', true))) <> 'reauth_required' then
    raise exception 'el desarrollador aprobó un valor legal sin reautenticación';
  end if;
  perform pg_temp.strong(v_dev, 600);
  if pg_temp.code(public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true,
       'confirm_big_change', true))) <> 'reauth_required' then
    raise exception 'una reautenticación de hace 10 minutos aprobó un valor legal';
  end if;
  if (select status from public.legal_parameter_versions where id = v_id) <> 'draft' then
    raise exception 'un intento rechazado decidió el borrador';
  end if;
  perform pg_temp.strong(v_dev);
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id, 'approve', true, 'confirm_big_change', true));
  if pg_temp.code(v_r) <> 'ok' or (select status from public.legal_parameter_versions where id = v_id) <> 'approved'
     or (select detail->>'reason' from public.audit_log where id > v_before and action = 'legal.param_approved'
          and target_id = v_id::text) <> 'Acuerdo de prueba de la CI' then
    raise exception 'con la reautenticación fresca no se aprobó, o la bitácora no guardó la base legal como motivo: %', v_r;
  end if;
  -- Rechazar también la pide, y guarda la nota como motivo.
  perform pg_temp.weak(v_dev);
  v_r := public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 501, 'applies_from', '2099-01-01',
           'legal_basis', 'Otro acuerdo de prueba', 'evidence_excerpt', 'el SBU queda en 501'));
  v_id2 := (v_r->>'id')::uuid;
  if pg_temp.code(public.platform_param_decide(jsonb_build_object('id', v_id2, 'approve', false,
       'note', 'mal tecleado'))) <> 'reauth_required' then
    raise exception 'el desarrollador rechazó un borrador sin reautenticación';
  end if;
  perform pg_temp.strong(v_dev);
  v_r := public.platform_param_decide(jsonb_build_object('id', v_id2, 'approve', false, 'note', 'mal tecleado'));
  if pg_temp.code(v_r) <> 'ok'
     or (select detail->>'reason' from public.audit_log where id > v_before and action = 'legal.param_rejected'
          and target_id = v_id2::text) <> 'mal tecleado' then
    raise exception 'rechazar con reautenticación no funcionó o la bitácora no guardó la nota';
  end if;
  raise notice '7) la consola de la plataforma: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 8) Lo demás que cambia el IVA (SA-2): solo cuando cambia, con motivo
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
-- Para crear una entidad legal aparte (la prueba no toca la del negocio).
insert into public.module_switches (key, enabled) values ('module_sucursales', true)
on conflict (tenant_id, key) do update set enabled = true;
do $$
declare
  v_admin  uuid := pg_temp.mk_user('admin');
  v_cat    text := (select key from public.menu_categories order by sort_order, key limit 1);
  v_dish   uuid;
  v_dish2  uuid;
  v_entity uuid;
  v_main   uuid := (select id from public.legal_entities where tenant_id = public.current_tenant_id() and is_default);
  v_was    boolean := coalesce((select tourism_registry from public.sri_issuer_settings
                                  where legal_entity_id = (select id from public.legal_entities
                                                            where tenant_id = public.current_tenant_id() and is_default)), false);
  -- B9.1 (S15): el tope y el recargo como están (cambiarlos también pide la
  -- reautenticación): la prueba solo toca el catastro.
  v_cap_was numeric := coalesce((select final_consumer_cap from public.sri_issuer_settings
                                  where legal_entity_id = (select id from public.legal_entities
                                                            where tenant_id = public.current_tenant_id() and is_default)), 50);
  v_pct_was numeric := coalesce((select service_charge_pct from public.sri_issuer_settings
                                  where legal_entity_id = (select id from public.legal_entities
                                                            where tenant_id = public.current_tenant_id() and is_default)), 0);
  v_issuer jsonb;
  v_r      jsonb;
  v_audit  public.audit_log%rowtype;
  v_before bigint := (select coalesce(max(id), 0) from public.audit_log);
  v_failed boolean;
begin
  -- Un plato de prueba, como lo crea el editor de la carta (nace en 'general').
  insert into public.menu_items (name, category, price) values ('Plato CI 2.5', v_cat, 5) returning id into v_dish;

  -- 8a) La categoría de IVA por la RPC.
  perform pg_temp.weak(v_admin);
  v_r := public.save_menu_item_tax(jsonb_build_object('id', v_dish, 'sri_code', 'CI-25', 'tax_category', 'general'));
  if pg_temp.code(v_r) <> 'ok' or (select sri_code from public.menu_items where id = v_dish) <> 'CI-25' then
    raise exception 'cambiar solo el código SRI pidió reautenticación o no quedó: %', v_r;
  end if;
  select * into v_audit from public.audit_log where id > v_before and action = 'sri.dish_tax_saved' order by id desc limit 1;
  if v_audit.id is null or v_audit.detail->>'sri_code_to' <> 'CI-25' or v_audit.detail ? 'reason'
     or v_audit.detail ? 'to' or v_audit.detail->>'name' <> 'Plato CI 2.5' then
    raise exception 'el cambio del código no quedó en la bitácora (o trae una categoría que no cambió): %', to_jsonb(v_audit);
  end if;
  if pg_temp.code(public.save_menu_item_tax(jsonb_build_object('id', v_dish, 'sri_code', 'CI-25', 'tax_category', 'zero',
       'reason', 'Producto de la canasta básica'))) <> 'reauth_required'
     or (select tax_category from public.menu_items where id = v_dish) <> 'general' then
    raise exception 'la categoría de IVA bajó al 0 %% sin reautenticación';
  end if;
  if pg_temp.code(public.save_menu_item_tax(jsonb_build_object('id', v_dish, 'tax_category', 'tasa'))) <> 'invalid_input'
     or pg_temp.code(public.save_menu_item_tax(jsonb_build_object('id', gen_random_uuid(), 'tax_category', 'zero'))) <> 'not_found' then
    raise exception 'una categoría rara o un plato que no existe no se rechazaron antes de pedir la reautenticación';
  end if;
  -- Una sesión ya fuerte (como en los 5 minutos después de entrar al panel con
  -- el código) sin motivo recibe reauth_required, para que el panel abra el
  -- cuadro que lo pide; un motivo corto, invalid_input.
  perform pg_temp.strong(v_admin);
  if pg_temp.code(public.save_menu_item_tax(jsonb_build_object('id', v_dish, 'sri_code', 'CI-25', 'tax_category', 'zero'))) <> 'reauth_required'
     or pg_temp.code(public.save_menu_item_tax(jsonb_build_object('id', v_dish, 'sri_code', 'CI-25', 'tax_category', 'zero',
          'reason', 'no'))) <> 'invalid_input'
     or (select tax_category from public.menu_items where id = v_dish) <> 'general' then
    raise exception 'la categoría cambió sin motivo, o sin motivo no se pidió el cuadro';
  end if;
  v_r := public.save_menu_item_tax(jsonb_build_object('id', v_dish, 'sri_code', 'CI-25', 'tax_category', 'zero',
           'reason', 'Producto de la canasta básica'));
  select * into v_audit from public.audit_log where id > v_before and action = 'sri.dish_tax_saved' order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or (select tax_category from public.menu_items where id = v_dish) <> 'zero'
     or v_audit.actor <> v_admin or v_audit.target_id <> v_dish::text
     or v_audit.detail->>'from' <> 'general' or v_audit.detail->>'to' <> 'zero'
     or v_audit.detail->>'reason' <> 'Producto de la canasta básica' then
    raise exception 'con la reautenticación la categoría no cambió o la bitácora no tiene antes, después y motivo: % / %', v_r, to_jsonb(v_audit);
  end if;
  if current_setting('ojo.menu_item_tax', true) is distinct from '' then
    raise exception 'save_menu_item_tax dejó puesta la bandera del trigger';
  end if;

  -- 8b) El trigger: por la API (rol authenticated y claims del dueño), el
  -- PATCH o el INSERT directo no cambian la categoría; el resto de la carta sí.
  perform pg_temp.weak(v_admin);
  perform set_config('role', 'authenticated', true);
  v_failed := false;
  begin
    update public.menu_items set tax_category = 'exempt' where id = v_dish;
  exception when insufficient_privilege then
    v_failed := sqlerrm like '%categoría de IVA%';
  end;
  if not v_failed then raise exception 'un PATCH directo cambió la categoría de IVA de un plato'; end if;
  v_failed := false;
  begin
    insert into public.menu_items (name, category, price, tax_category) values ('Plato CI exento', v_cat, 3, 'exempt');
  exception when insufficient_privilege then
    v_failed := sqlerrm like '%categoría de IVA%';
  end;
  if not v_failed then raise exception 'un plato nuevo nació exento por REST'; end if;
  update public.menu_items set name = 'Plato CI 2.5 b', tax_category = 'zero' where id = v_dish;
  insert into public.menu_items (name, category, price, tax_category) values ('Plato CI general', v_cat, 3, 'general')
  returning id into v_dish2;
  perform set_config('role', 'postgres', true);
  if (select name || '/' || tax_category from public.menu_items where id = v_dish) <> 'Plato CI 2.5 b/zero'
     or v_dish2 is null then
    raise exception 'el trigger frenó lo que no cambia la categoría (nombre, o un plato nuevo en general)';
  end if;

  -- 8c) El régimen de una entidad legal (una aparte, para no tocar la del negocio).
  perform pg_temp.weak(v_admin);
  v_r := public.save_legal_entity(jsonb_build_object('legal_name', 'CI 2.5 entidad', 'ruc', '9900000250001',
           'keeps_books', false, 'regime', 'rimpe_emprendedor'));
  v_entity := (v_r->>'id')::uuid;
  if pg_temp.code(v_r) <> 'ok' or v_entity is null then
    raise exception 'una entidad nueva pidió reautenticación o no se creó: %', v_r;
  end if;
  v_r := public.save_legal_entity(jsonb_build_object('id', v_entity, 'legal_name', 'CI 2.5 entidad', 'ruc', '9900000250001',
           'keeps_books', false, 'regime', 'rimpe_popular', 'tax_since', 'always', 'confirm', true,
           'reason', 'El SRI la pasó a negocio popular'));
  if pg_temp.code(v_r) <> 'reauth_required'
     or (select regime from public.legal_entities where id = v_entity) <> 'rimpe_emprendedor' then
    raise exception 'el régimen cambió sin reautenticación: %', v_r;
  end if;
  perform pg_temp.strong(v_admin);
  if pg_temp.code(public.save_legal_entity(jsonb_build_object('id', v_entity, 'legal_name', 'CI 2.5 entidad',
       'ruc', '9900000250001', 'keeps_books', false, 'regime', 'rimpe_popular', 'tax_since', 'always',
       'confirm', true))) <> 'reauth_required'
     or pg_temp.code(public.save_legal_entity(jsonb_build_object('id', v_entity, 'legal_name', 'CI 2.5 entidad',
       'ruc', '9900000250001', 'keeps_books', false, 'regime', 'rimpe_popular', 'tax_since', 'always',
       'confirm', true, 'reason', 'x'))) <> 'invalid_input'
     or (select regime from public.legal_entities where id = v_entity) <> 'rimpe_emprendedor' then
    raise exception 'el régimen cambió sin motivo, o sin motivo no se pidió el cuadro';
  end if;
  v_r := public.save_legal_entity(jsonb_build_object('id', v_entity, 'legal_name', 'CI 2.5 entidad', 'ruc', '9900000250001',
           'keeps_books', false, 'regime', 'rimpe_popular', 'tax_since', 'always', 'confirm', true,
           'reason', 'El SRI la pasó a negocio popular'));
  select * into v_audit from public.audit_log where id > v_before and action = 'branch.legal_entity_saved'
     and target_id = v_entity::text order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok' or (select regime from public.legal_entities where id = v_entity) <> 'rimpe_popular'
     or v_audit.detail->>'regime_from' <> 'rimpe_emprendedor' or v_audit.detail->>'regime_to' <> 'rimpe_popular'
     or v_audit.detail->>'reason' <> 'El SRI la pasó a negocio popular' then
    raise exception 'con la reautenticación el régimen no cambió o la bitácora no tiene antes, después y motivo: % / %', v_r, to_jsonb(v_audit);
  end if;
  -- «Lleva contabilidad» no cambia la tarifa: no pide reautenticación.
  perform pg_temp.weak(v_admin);
  v_r := public.save_legal_entity(jsonb_build_object('id', v_entity, 'legal_name', 'CI 2.5 entidad', 'ruc', '9900000250001',
           'keeps_books', true, 'regime', 'rimpe_popular', 'tax_since', 'always', 'confirm', true));
  if pg_temp.code(v_r) <> 'ok' then
    raise exception 'cambiar solo «lleva contabilidad» pidió reautenticación: %', v_r;
  end if;

  -- 8d) El catastro turístico del emisor (la entidad del negocio).
  v_issuer := jsonb_build_object('legal_entity_id', v_main, 'head_office_address', 'CI matriz 2.5',
                                 'final_consumer_cap', v_cap_was, 'service_charge_pct', v_pct_was,
                                 'tourism_registry', v_was);
  -- Lo que sale en la factura, como lo manda la prueba (desde F-164 cambiarlo
  -- también pide la reautenticación).
  update public.sri_issuer_settings
     set head_office_address = 'CI matriz 2.5', trade_name = null, special_taxpayer = null,
         withholding_agent = null, card_payment_code = '19'
   where legal_entity_id = v_main;
  v_r := public.save_sri_issuer(v_issuer);
  if pg_temp.code(v_r) <> 'ok' then
    raise exception 'guardar el emisor sin tocar el catastro pidió reautenticación: %', v_r;
  end if;
  if pg_temp.code(public.save_sri_issuer(v_issuer || jsonb_build_object('tourism_registry', not v_was,
       'reason', 'Nos inscribimos en el catastro'))) <> 'reauth_required'
     or (select tourism_registry from public.sri_issuer_settings where legal_entity_id = v_main) is distinct from v_was then
    raise exception 'el catastro turístico cambió sin reautenticación';
  end if;
  if pg_temp.code(public.save_sri_issuer(v_issuer || '{"tourism_registry": "si"}'::jsonb)) <> 'invalid_input' then
    raise exception 'un catastro que no es sí o no entró';
  end if;
  if pg_temp.code(public.save_sri_issuer(v_issuer || jsonb_build_object('luaf_until', '2031-12-31'))) <> 'reauth_required' then
    raise exception 'la vigencia de la licencia turística cambió sin reautenticación';
  end if;
  perform pg_temp.strong(v_admin);
  if pg_temp.code(public.save_sri_issuer(v_issuer || jsonb_build_object('tourism_registry', not v_was))) <> 'reauth_required'
     or pg_temp.code(public.save_sri_issuer(v_issuer || jsonb_build_object('tourism_registry', not v_was,
          'reason', 'no'))) <> 'invalid_input'
     or (select tourism_registry from public.sri_issuer_settings where legal_entity_id = v_main) is distinct from v_was then
    raise exception 'el catastro cambió sin motivo, o sin motivo no se pidió el cuadro';
  end if;
  v_r := public.save_sri_issuer(v_issuer || jsonb_build_object('tourism_registry', not v_was,
           'reason', 'Nos inscribimos en el catastro'));
  select * into v_audit from public.audit_log where id > v_before and action = 'sri.issuer_saved'
     and target_id = v_main::text order by id desc limit 1;
  if pg_temp.code(v_r) <> 'ok'
     or (select tourism_registry from public.sri_issuer_settings where legal_entity_id = v_main) is distinct from (not v_was)
     or (v_audit.detail->>'tourism_registry_from')::boolean is distinct from v_was
     or (v_audit.detail->>'tourism_registry_to')::boolean is distinct from (not v_was)
     or v_audit.detail->>'reason' <> 'Nos inscribimos en el catastro' then
    raise exception 'con la reautenticación el catastro no cambió o la bitácora no tiene antes, después y motivo: % / %', v_r, to_jsonb(v_audit);
  end if;
  raise notice '8) lo demás que cambia el IVA: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 9) Facturación no se apaga con comprobantes de producción en cola (SA-3)
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
insert into public.module_switches (key, enabled) values ('module_facturacion', true)
on conflict (tenant_id, key) do update set enabled = true;
do $$
declare
  v_admin    uuid := pg_temp.mk_user('admin');
  v_branch   uuid := (select id from public.branches where is_default limit 1);
  v_entity   uuid := (select legal_entity_id from public.branches where is_default limit 1);
  v_register uuid;
  v_estab    uuid;
  v_point2   uuid;
  v_point1   uuid;
  v_inv2     uuid;
  v_r        jsonb;
begin
  -- Caja y puntos de emisión propios: no se cruzan con las facturas de otras pruebas.
  insert into public.sri_establishments (branch_id, code, address)
  values (v_branch, '001', 'Prueba de la CI')
  on conflict (branch_id) do nothing;
  select id into v_estab from public.sri_establishments where branch_id = v_branch;
  insert into public.cash_registers (branch_id, name, kind) values (v_branch, 'CI 2.5 cola del SRI', 'pos')
  returning id into v_register;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '925', 2, '01')
  returning id into v_point2;
  insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
  values (v_estab, v_register, '925', 1, '01')
  returning id into v_point1;
  -- Una de pruebas en cola no frena (no tiene valor tributario).
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate)
  values (v_entity, v_point1, 1, '001', '925', 1, repeat('4', 49), current_date, '{}', '07',
          '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]');
  perform pg_temp.weak(v_admin);
  v_r := public.set_module_switch('module_facturacion', false);
  if pg_temp.code(v_r) <> 'ok' then
    raise exception 'una factura de pruebas en cola impidió apagar Facturación: %', v_r;
  end if;
  if pg_temp.code(public.set_module_switch('module_facturacion', true)) <> 'ok' then
    raise exception 'no se volvió a encender Facturación';
  end if;
  -- Una de producción en cola sí frena, con el mensaje de la base.
  insert into public.electronic_invoices (legal_entity_id, emission_point_id, environment, establishment_code,
    emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id, buyer_name,
    subtotal, tax_total, total, payment_code, totals_by_rate, keep_until)
  values (v_entity, v_point2, 2, '001', '925', 1, repeat('3', 49), current_date, '{}', '07',
          '9999999999999', 'CONSUMIDOR FINAL', 1, 0.15, 1.15, '01', '[]', current_date + interval '7 years')
  returning id into v_inv2;
  v_r := public.set_module_switch('module_facturacion', false);
  if pg_temp.code(v_r) <> 'invalid_state' or v_r->>'message' not like '%en cola para el SRI%'
     or not public.is_module_enabled('module_facturacion') then
    raise exception 'Facturación se apagó con un comprobante de producción en cola: %', v_r;
  end if;
  -- Otro módulo se apaga igual; y ya enviado, Facturación también.
  if pg_temp.code(public.set_module_switch('module_mapa', false)) <> 'ok' then
    raise exception 'la cola del SRI frenó otro módulo';
  end if;
  update public.electronic_invoices set status = 'autorizada' where id = v_inv2;
  -- La lectura va en otra sentencia: una sola no ve lo que escribe la función que llama.
  v_r := public.set_module_switch('module_facturacion', false);
  if pg_temp.code(v_r) <> 'ok' or public.is_module_enabled('module_facturacion') then
    raise exception 'con la cola vacía Facturación no se apagó: %', v_r;
  end if;
  raise notice '9) Facturación con comprobantes en cola: OK';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 10) El despertador sin su clave avisa en vez de callar (F-336, D78)
-- ---------------------------------------------------------------------
begin;
update public.app_settings set value = 'false'::jsonb where key = 'admin_mfa_required';
do $$
declare
  -- El aviso de jobs_dispatch v11 (migración 20261029325000), por su texto.
  c_notice constant text := '%al despertador le falta%';
  v_admin   uuid := pg_temp.mk_user('admin');
  v_before  bigint;
  v_r       jsonb;
  v_row     jsonb;
  v_n       int;
begin
  -- Como la base local del dueño: sin la clave del despertador, y sin avisos
  -- suyos de antes (así la cuenta empieza en cero).
  delete from vault.secrets where name = 'jobs_dispatch_token';
  delete from public.automation_notices where message like c_notice;
  -- Algo por borrar: la limpieza diaria tiene trabajo.
  insert into public.receipt_cleanup_queue (path, reason) values ('ci/f336.jpg', 'ci');

  perform public.jobs_dispatch('receipt-cleanup');
  select count(*) into v_n from public.automation_notices
   where jobname = 'receipt-cleanup-daily' and message like c_notice;
  if v_n <> 1 then
    raise exception 'FALLA 10a: con trabajo y sin la clave, la tarea no dejó su aviso (%)', v_n;
  end if;
  -- Otra corrida al rato no repite el aviso.
  perform public.jobs_dispatch('receipt-cleanup');
  select count(*) into v_n from public.automation_notices
   where jobname = 'receipt-cleanup-daily' and message like c_notice;
  if v_n <> 1 then
    raise exception 'FALLA 10b: el aviso se repitió en la misma hora (%)', v_n;
  end if;
  -- La tarea diaria del día siguiente sí avisa (el de ayer tiene unas 23 horas).
  update public.automation_notices set created_at = now() - interval '23 hours'
   where jobname = 'receipt-cleanup-daily' and message like c_notice;
  perform public.jobs_dispatch('receipt-cleanup');
  select count(*) into v_n from public.automation_notices
   where jobname = 'receipt-cleanup-daily' and message like c_notice;
  if v_n <> 2 then
    raise exception 'FALLA 10c: la corrida diaria del día siguiente no avisó (%)', v_n;
  end if;
  -- Configuración → Automatizaciones lo muestra en su tarea.
  perform pg_temp.weak(v_admin);
  v_r := public.list_automations();
  select e into v_row from jsonb_array_elements(v_r->'data') e where e->>'jobname' = 'receipt-cleanup-daily';
  if pg_temp.code(v_r) <> 'ok' or (v_row->>'notices_total')::int <> 2
     or v_row->'notices'->0->>'message' not like c_notice then
    raise exception 'FALLA 10d: la tarea no muestra el aviso del despertador: %', v_row;
  end if;
  perform set_config('request.jwt.claims', '', true);
  -- Sin trabajo no hay aviso: el SRI con Facturación apagada.
  insert into public.module_switches (key, enabled) values ('module_facturacion', false)
  on conflict (tenant_id, key) do update set enabled = false;
  perform public.jobs_dispatch('sri-invoices');
  if exists (select 1 from public.automation_notices where jobname = 'sri-dispatch' and message like c_notice) then
    raise exception 'FALLA 10e: sin trabajo, el SRI avisó igual';
  end if;
  -- Con la dirección y la clave, despierta a su función y no avisa.
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO 10f: sin pg_net en esta base';
  else
    if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
      perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
    end if;
    perform vault.create_secret('token-de-prueba-f336', 'jobs_dispatch_token');
    -- Sin los avisos de arriba: uno nuevo aquí no lo taparían las 20 horas.
    delete from public.automation_notices where message like c_notice;
    select count(*) into v_before from net.http_request_queue;
    perform public.jobs_dispatch('receipt-cleanup');
    if (select count(*) from net.http_request_queue) <> v_before + 1
       or (select url from net.http_request_queue order by id desc limit 1) not like '%/receipt-cleanup'
       or (select headers->>'x-dispatch-token' from net.http_request_queue order by id desc limit 1)
          is distinct from 'token-de-prueba-f336'
       or exists (select 1 from public.automation_notices where message like c_notice) then
      raise exception 'FALLA 10f: con la clave debía despertar a receipt-cleanup sin avisar';
    end if;
  end if;
  raise notice '10) el despertador sin su clave avisa: OK';
end $$;
rollback;
