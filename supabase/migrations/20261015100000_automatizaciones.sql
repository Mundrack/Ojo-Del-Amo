-- =====================================================================
-- 2.5 · Configuración → Automatizaciones y reautenticación fuerte
-- (fila 2.5 del plan de la fase 2 del dueño, pedida el 2026-10-15; docs/10
-- «Fase 2 del dueño», docs/08 «Automatizaciones» y docs/30 §8.1).
--
-- El dueño ve en el panel todas las tareas automáticas de la base (pg_cron):
-- qué hacen, cuándo corren y cómo les fue la última vez. Solo él las pausa
-- o les cambia la hora. Cambiar una automatización o un valor legal (la
-- tarifa de IVA, lo demás que mueve el IVA, un parámetro de la nómina) pide
-- su contraseña, el código de su app autenticadora (la más vieja de su
-- cuenta, registrada hace más de 24 horas) de hace menos de 5 minutos y un
-- motivo, y queda en la bitácora. Lo exige la base, no la pantalla. Revisada
-- el mismo día por una revisión adversaria (docs/10, fila 2.5):
--
--   1) automation_catalog() (interna): las 14 tareas, qué hacen, de qué
--      tipo son (legal, negocio, marketing), si se pueden pausar y qué forma
--      de horario admiten. Las legales no se pausan; sri-dispatch tampoco
--      cambia de horario (el SRI pide enviar las facturas sin demora).
--   2) automation_schedule_ok(tipo, horario) (interna): la forma estricta de
--      cada horario, sin expresiones libres (la espeja lib/automations-pure.ts
--      y tests/unit/automatizaciones.test.ts compara las dos).
--   3) recent_strong_auth(segundos) (interna, SECURITY DEFINER): la sesión
--      subió a aal2 y trae en `amr` una contraseña y un código TOTP de hace
--      menos de N segundos, y ese código salió del factor TOTP más viejo de
--      la persona, registrado hace más de 24 horas (auth.sessions.factor_id →
--      auth.mfa_factors). reauth_required() es la respuesta única cuando falta.
--   4) list_automations() (dueño): catálogo + horario y estado de cron.job +
--      última corrida de cron.job_run_details.
--   5) set_automation(p) (dueño, con reautenticación y motivo): pausar,
--      reanudar o cambiar la hora con cron.alter_job, y la bitácora
--      automation.updated con el antes, el después y el motivo.
--   6) Valores legales con reautenticación: la tarifa de IVA del dueño
--      (save_tax_rate_period y delete_tax_rate_period, que suman el motivo) y
--      la aprobación de la consola de la plataforma (platform_param_decide).
--   7) Lo demás que cambia el IVA de la factura (revisión adversaria, SA-2):
--      la categoría de IVA de un plato (save_menu_item_tax, y un trigger que
--      la cierra por REST), el régimen de la entidad legal
--      (save_legal_entity) y el catastro turístico del emisor
--      (save_sri_issuer) piden lo mismo cuando cambian, con la bitácora del
--      antes, el después y el motivo.
--   8) Facturación no se apaga con comprobantes de producción en cola para
--      el SRI (set_module_switch, SA-3): sri-dispatch es legal y apagar el
--      módulo lo dejaría sin efecto.
--
-- Ningún flujo automático cambia un valor legal: el vigilante normativo
-- (G08, con su token y service_role) solo guarda detecciones y nunca aprueba
-- (docs/08), y las funciones de arriba ya exigían una persona (is_admin o
-- is_platform_admin, que service_role no cumple). Por eso no hace falta
-- abrirle una puerta a service_role: nadie la usaba.
--
-- Idempotente y no destructiva: todo es create or replace (el trigger se
-- vuelve a crear). La única firma que cambia es la de delete_tax_rate_period,
-- que suma el motivo como segundo argumento (la de un solo argumento se
-- retira antes; no hay datos de por medio).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) El catálogo de las automatizaciones (interna, sin datos personales)
-- ---------------------------------------------------------------------
-- Una fila por tarea de pg_cron. `schedule_kind` dice qué se le puede
-- cambiar: daily (minuto y hora), weekly (día de la semana, minuto y hora),
-- monthly (día 1–28, minuto y hora) o fixed (nada). Los textos en español
-- son la referencia; el panel muestra los de messages (admin.config.
-- automations.jobs.*) y tests/unit/automatizaciones.test.ts exige que sean
-- iguales. Toda tarea nueva de pg_cron entra aquí en la misma migración (la
-- misma prueba falla si un cron.schedule de las migraciones no está).
create or replace function public.automation_catalog()
returns table (
  jobname       text,
  title         text,
  description   text,
  category      text,
  pausable      boolean,
  schedule_kind text,
  sort_order    int
)
language sql
immutable
set search_path = public
as $$
  values
    ('sri-dispatch', 'Envío de facturas al SRI',
     'Manda al SRI las facturas electrónicas en cola y trae su autorización. El SRI pide enviarlas sin demora: no se pausa ni cambia de horario.',
     'legal', false, 'fixed', 10),
    ('retention-monthly', 'Conservación de datos personales',
     'Retira los datos de contacto y de facturación que cumplieron su plazo (Configuración → Datos) y cancela los pedidos abandonados. La exige la LOPDP.',
     'legal', false, 'monthly', 20),
    ('delivery-coords-daily', 'Ubicaciones de entrega vencidas',
     'Borra las coordenadas de los domicilios que pasaron el plazo de contacto.',
     'legal', false, 'daily', 30),
    ('loyalty-unlink-daily', 'Plazo de clientes frecuentes',
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses.',
     'legal', false, 'daily', 40),
    ('delivery-drivers-daily', 'Motorizados dados de baja',
     'Borra los datos de los motorizados desactivados que cumplieron su plazo.',
     'legal', false, 'daily', 50),
    ('receipt-cleanup-daily', 'Archivos vencidos',
     'Borra del almacenamiento los comprobantes, los documentos del personal y las facturas que cumplieron su plazo de conservación.',
     'legal', false, 'daily', 60),
    ('audit-log-monthly', 'Plazo de la bitácora',
     'Borra las filas de la bitácora de más de 5 años.',
     'legal', false, 'monthly', 70),
    ('legal-watch-purge-monthly', 'Copias del vigilante normativo',
     'Borra las copias de fuentes oficiales de más de 400 días que no respaldan ninguna detección.',
     'legal', false, 'monthly', 80),
    ('accounting-daily', 'Asientos contables automáticos',
     'Pasa al libro diario lo del día anterior: ventas, caja, compras, gastos y nómina. Sin la contabilidad encendida no hace nada.',
     'negocio', true, 'daily', 110),
    ('compliance-daily', 'Calendario de obligaciones',
     'Pone al día las fechas de declaraciones y pagos (SRI e IESS) y manda los recordatorios por correo.',
     'negocio', true, 'daily', 120),
    ('legal-watch-checks-daily', 'Valores legales por vencer',
     'Revisa qué valores legales de la nómina se acaban pronto o no llegaron, y deja el aviso.',
     'negocio', true, 'daily', 130),
    ('zone-stats-daily', 'Ventas por sector',
     'Recalcula las ventas por sector del mapa de Marketing.',
     'marketing', true, 'daily', 210),
    ('sources-weekly', 'Fuentes oficiales (YouTube e Instagram)',
     'Recoge las publicaciones de las cuentas que sigues en YouTube e Instagram; conviene que corra antes del lote de la IA. Sin claves no hace nada.',
     'marketing', true, 'weekly', 220),
    ('ai-weekly', 'Lote semanal de la IA',
     'Prepara las propuestas de contenido de la semana, dentro del tope de gasto. Si la semana ya está lista, no hace nada.',
     'marketing', true, 'weekly', 230)
$$;
revoke all on function public.automation_catalog() from public, anon, authenticated;
comment on function public.automation_catalog() is
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten.';

-- ---------------------------------------------------------------------
-- 2) La forma de un horario (interna, inmutable)
-- ---------------------------------------------------------------------
-- pg_cron trabaja en UTC; Quito es UTC − 5 todo el año (sin horario de
-- verano). Se acepta solo la forma del tipo, con números sin ceros a la
-- izquierda: nada de listas, rangos, pasos ni nombres, así un horario del
-- panel nunca es una expresión libre. Un horario mensual va del día 1 al 28
-- (todos los meses lo tienen, febrero incluido) tanto en UTC como en Quito:
-- de 00:00 a 04:59 UTC todavía es el día anterior en Quito, así que el día 1
-- UTC a esas horas no se acepta (en Quito sería el último día del mes).
-- Las expresiones son las mismas de CRON_PATTERNS en lib/automations-pure.ts.
create or replace function public.automation_schedule_ok(p_kind text, p_schedule text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  c_daily   constant text := '^([0-9]|[1-5][0-9]) ([0-9]|1[0-9]|2[0-3]) \* \* \*$';
  c_weekly  constant text := '^([0-9]|[1-5][0-9]) ([0-9]|1[0-9]|2[0-3]) \* \* [0-6]$';
  c_monthly constant text := '^([0-9]|[1-5][0-9]) ([0-9]|1[0-9]|2[0-3]) ([1-9]|1[0-9]|2[0-8]) \* \*$';
  c_quito_offset_hours constant int := 5;
begin
  if p_kind is null or p_schedule is null then
    return false;
  end if;
  if p_kind = 'daily' then
    return p_schedule ~ c_daily;
  elsif p_kind = 'weekly' then
    return p_schedule ~ c_weekly;
  elsif p_kind = 'monthly' then
    -- Se valida la forma antes de castear sus partes.
    if p_schedule !~ c_monthly then
      return false;
    end if;
    return split_part(p_schedule, ' ', 2)::int >= c_quito_offset_hours
        or split_part(p_schedule, ' ', 3)::int >= 2;
  end if;
  return false;
end $$;
revoke all on function public.automation_schedule_ok(text, text) from public, anon, authenticated;
comment on function public.automation_schedule_ok(text, text) is
  '2.5: true si el horario (cron en UTC) tiene la forma estricta de su tipo: daily, weekly o monthly (día 1–28 en UTC y en Quito).';

-- ---------------------------------------------------------------------
-- 3) Reautenticación fuerte reciente (interna)
-- ---------------------------------------------------------------------
-- true solo si se cumplen las dos mitades:
--
--   a) El JWT de quien llama está en aal2 y su `amr` trae un método
--      `password` y uno `totp` con `timestamp` (segundos desde 1970) de hace
--      menos de p_max_age_seconds (5 minutos por defecto). Supabase Auth arma
--      `amr` con un objeto {method, timestamp} por cada forma de entrar a esa
--      sesión (docs de Supabase: «JWT fields» y «Multi-Factor
--      Authentication»); refrescar el token no cambia esos tiempos, así que
--      una sesión vieja no se vuelve fuerte sola. Se valida la forma antes de
--      castear: sin claims, `amr` que falta o que no es un arreglo, entradas
--      que no son objetos, sin `method` de texto o sin `timestamp` numérico
--      no cuentan. Un tiempo hasta 60 s en el futuro se acepta (relojes del
--      servidor de Auth y de la base); más, no.
--   b) El código salió del factor TOTP del dueño, no de cualquiera
--      (revisión adversaria, SA-1). La sesión del JWT (`session_id`, que debe
--      ser un uuid) existe en auth.sessions, es de la misma persona, está en
--      aal2 y no venció; y su factor (auth.sessions.factor_id, el que la subió
--      a aal2) es un TOTP verificado de esa persona, el MÁS VIEJO de sus
--      factores verificados y registrado hace más de 24 horas. Sin esto,
--      quien tenía una sesión robada (o solo la contraseña de una cuenta sin
--      app) registraba su propia app y cumplía la mitad a) con ella. Ahora esa
--      app es más nueva que la del dueño o tiene menos de 24 horas.
--
-- Lo que queda (docs/30 §8.1): la edad se cuenta desde que se registró la
-- app, así que con una sesión aal2 robada se puede registrar una segunda app,
-- dejarla envejecer 24 horas mientras la del dueño sigue puesta (en ese tiempo
-- no sirve: no es la más vieja) y después quitar la del dueño y usarla en el
-- acto. No es silencioso: el panel avisa en todas sus pantallas cuando la
-- cuenta tiene más de una app, Configuración → Seguridad las lista con su
-- fecha y deja quitar la que sobra, el cuadro de la reautenticación también
-- lo dice y, con los avisos de Supabase Auth encendidos (docs/10), llega un
-- correo al registrarla; al quitar la del dueño, él se queda sin app que le
-- sirva para entrar al panel. Cerrar una sesión (signOut) borra su fila: un
-- JWT de una sesión cerrada deja de servir aunque todavía no haya vencido.
--
-- Cómo lo cumple el panel (lib/services/strong-auth.ts): en un cliente de
-- Supabase aparte y en memoria, signInWithPassword con el correo de la sesión
-- (sesión nueva, amr `password` de ahora, aal1) y luego mfa.challenge +
-- mfa.verify con el factor TOTP más viejo de la cuenta (amr `totp` de ahora,
-- aal2 y factor_id de ese factor). Con ESE cliente llama a la RPC y al final
-- cierra esa sesión: la del navegador no se toca.
--
-- SECURITY DEFINER porque lee auth.sessions y auth.mfa_factors (los roles de
-- la API no los ven), con search_path vacío y nombres calificados. Nadie de la
-- API la ejecuta: solo la llaman las RPC SECURITY DEFINER que la exigen.
create or replace function public.recent_strong_auth(p_max_age_seconds int default 300)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c_clock_skew_seconds   constant int := 60;
  c_max_window_seconds   constant int := 3600;
  c_factor_min_age_hours constant int := 24;
  v_claims   jsonb;
  v_entry    jsonb;
  v_age      numeric;
  v_uid      uuid;
  v_session  uuid;
  v_password boolean := false;
  v_totp     boolean := false;
begin
  if p_max_age_seconds is null or p_max_age_seconds not between 1 and c_max_window_seconds then
    return false;
  end if;
  begin
    v_claims := auth.jwt();
  exception when others then
    return false;
  end;
  if v_claims is null or jsonb_typeof(v_claims) <> 'object'
     or jsonb_typeof(v_claims->'aal') is distinct from 'string'
     or v_claims->>'aal' <> 'aal2'
     or jsonb_typeof(v_claims->'amr') is distinct from 'array'
     or jsonb_typeof(v_claims->'sub') is distinct from 'string'
     or jsonb_typeof(v_claims->'session_id') is distinct from 'string' then
    return false;
  end if;
  -- Los dos como uuid antes de compararlos (try_uuid valida la forma).
  v_uid := public.try_uuid(v_claims->>'sub');
  v_session := public.try_uuid(v_claims->>'session_id');
  if v_uid is null or v_session is null then
    return false;
  end if;
  for v_entry in select a.value from jsonb_array_elements(v_claims->'amr') a loop
    continue when jsonb_typeof(v_entry) <> 'object'
               or jsonb_typeof(v_entry->'method') is distinct from 'string'
               or jsonb_typeof(v_entry->'timestamp') is distinct from 'number';
    v_age := extract(epoch from now()) - (v_entry->>'timestamp')::numeric;
    continue when v_age > p_max_age_seconds or v_age < -c_clock_skew_seconds;
    if v_entry->>'method' = 'password' then
      v_password := true;
    elsif v_entry->>'method' = 'totp' then
      v_totp := true;
    end if;
  end loop;
  if not (v_password and v_totp) then
    return false;
  end if;
  return exists (
    select 1
      from auth.sessions s
      join auth.mfa_factors f on f.id = s.factor_id
     where s.id = v_session
       and s.user_id = v_uid
       and s.aal = 'aal2'
       and (s.not_after is null or s.not_after > now())
       and f.user_id = v_uid
       and f.factor_type = 'totp'
       and f.status = 'verified'
       and f.created_at <= now() - make_interval(hours => c_factor_min_age_hours)
       and not exists (
         select 1
           from auth.mfa_factors o
          where o.user_id = v_uid
            and o.status = 'verified'
            and o.id <> f.id
            and (o.created_at < f.created_at or (o.created_at = f.created_at and o.id < f.id))));
end $$;
revoke all on function public.recent_strong_auth(int) from public, anon, authenticated;
comment on function public.recent_strong_auth(int) is
  '2.5: la sesión está en aal2, en amr hay una contraseña y un código TOTP de hace menos de N segundos (300 por defecto) y su factor (auth.sessions.factor_id) es el TOTP verificado más viejo de la persona, registrado hace más de 24 horas. La exigen las RPC que cambian una automatización o algo que mueve el IVA o un valor legal.';

-- La respuesta única cuando falta la reautenticación fuerte: la devuelven
-- todas las RPC que la exigen y el panel muestra su mensaje tal cual (dice
-- también lo de las 24 horas, la causa que el dueño no ve venir).
create or replace function public.reauth_required()
returns jsonb
language sql
immutable
set search_path = public
as $$
  select jsonb_build_object('ok', false, 'error', 'reauth_required',
    'message', 'Confirma con tu contraseña y el código de tu app autenticadora. Una app registrada hace menos de 24 horas todavía no sirve para esto.');
$$;
revoke all on function public.reauth_required() from public, anon, authenticated;
comment on function public.reauth_required() is
  '2.5: la respuesta {ok:false, error:reauth_required, message} de toda RPC que exige recent_strong_auth.';

-- ---------------------------------------------------------------------
-- 4) list_automations · el dueño ve todas las tareas
-- ---------------------------------------------------------------------
-- Una fila por tarea del catálogo, con su horario (cron en UTC) y si está
-- activa según cron.job, y su última corrida de cron.job_run_details
-- (estado, inicio, fin y el mensaje recortado a 300 caracteres). Una tarea
-- del catálogo que no está programada sale con `exists: false`. Una tarea de
-- pg_cron que no está en el catálogo (creada a mano) también sale, en la
-- categoría `other`, y no se puede tocar desde el panel.
create or replace function public.list_automations()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_message_max constant int := 300;
  c_other_order constant int := 1000;
  v_rows jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño ve las automatizaciones.');
  end if;
  begin
    with job_rows as (
      select j.jobid, j.jobname, j.schedule, j.active
        from cron.job j
       where j.username = current_user and j.database = current_database()
    ), last_runs as (
      select distinct on (d.jobid) d.jobid, d.status, d.start_time, d.end_time, d.return_message
        from cron.job_run_details d
       where d.jobid in (select jr.jobid from job_rows jr)
       order by d.jobid, d.runid desc
    ), cat as (
      select c.* from public.automation_catalog() c
    ), listed as (
      select c.jobname, c.title, c.description, c.category, c.pausable, c.schedule_kind, c.sort_order,
             j.jobid, j.schedule, j.active
        from cat c
        left join job_rows j on j.jobname = c.jobname
      union all
      select coalesce(j.jobname, 'job-' || j.jobid), coalesce(j.jobname, 'job-' || j.jobid), null::text,
             'other', false, 'fixed', c_other_order, j.jobid, j.schedule, j.active
        from job_rows j
       where j.jobname is null or j.jobname not in (select c2.jobname from cat c2)
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'jobname', r.jobname,
             'title', r.title,
             'description', r.description,
             'category', r.category,
             'pausable', r.pausable,
             'schedule_kind', r.schedule_kind,
             'exists', r.jobid is not null,
             'schedule', r.schedule,
             'active', coalesce(r.active, false),
             'last_run', case when l.jobid is null then null else jsonb_build_object(
               'status', l.status,
               'start_time', l.start_time,
               'end_time', l.end_time,
               'message', left(l.return_message, c_message_max)) end)
           order by r.sort_order, r.jobname), '[]'::jsonb)
      into v_rows
      from listed r
      left join last_runs l on l.jobid = r.jobid;
  exception when undefined_table or invalid_schema_name then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Las tareas programadas (pg_cron) no están disponibles en esta base.');
  end;
  return jsonb_build_object('ok', true, 'data', v_rows);
end $$;
revoke all on function public.list_automations() from public, anon;
grant execute on function public.list_automations() to authenticated;
comment on function public.list_automations() is
  '2.5: Configuración → Automatizaciones. Solo el dueño: cada tarea con su horario (UTC), si está activa y su última corrida.';

-- ---------------------------------------------------------------------
-- 5) set_automation · pausar, reanudar o cambiar la hora (el dueño)
-- ---------------------------------------------------------------------
-- p = {jobname, action: 'pause' | 'resume' | 'schedule', schedule?, reason}.
-- `schedule` es el cron en UTC con la forma de su tipo (el panel convierte
-- desde la hora de Quito, lib/automations-pure.ts). En orden: el dueño
-- (forbidden), la reautenticación fuerte de los últimos 5 minutos
-- (reauth_required), la forma del pedido y el motivo de 3 a 300 caracteres
-- (invalid_input), la tarea (not_found) y lo que admite (invalid_state: una
-- legal no se pausa, sri-dispatch no cambia de hora, y no se «cambia» a lo
-- mismo que ya tiene). El cambio y la bitácora van juntos: si cron.alter_job
-- falla, no queda ni el cambio ni la fila.
create or replace function public.set_automation(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_job          text;
  v_action       text;
  v_schedule     text;
  v_reason       text;
  v_pausable     boolean;
  v_kind         text;
  v_jobid        bigint;
  v_old_schedule text;
  v_old_active   boolean;
  v_new_schedule text;
  v_new_active   boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño cambia las automatizaciones.');
  end if;
  if not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if p is null or jsonb_typeof(p) <> 'object'
     or jsonb_typeof(p->'jobname') is distinct from 'string'
     or jsonb_typeof(p->'action') is distinct from 'string'
     or coalesce(p->>'action', '') not in ('pause', 'resume', 'schedule')
     or coalesce(jsonb_typeof(p->'schedule'), 'null') not in ('string', 'null')
     or jsonb_typeof(p->'reason') is distinct from 'string' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica la automatización, qué hacer (pausar, reanudar o cambiar la hora) y el motivo.');
  end if;
  v_job := btrim(p->>'jobname');
  v_action := p->>'action';
  v_schedule := btrim(coalesce(p->>'schedule', ''));
  v_reason := btrim(p->>'reason');
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
  end if;
  select c.pausable, c.schedule_kind into v_pausable, v_kind
    from public.automation_catalog() c where c.jobname = v_job;
  if v_kind is null then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa automatización no existe.');
  end if;
  -- Dos cambios a la vez de la misma tarea van en fila: el segundo lee lo que
  -- dejó el primero (y su bitácora dice el «antes» verdadero). Es un candado
  -- de la transacción porque `postgres` no tiene UPDATE sobre cron.job (no
  -- admite select … for update); los cambios los hace cron.alter_job.
  perform pg_advisory_xact_lock(hashtext('ojo.set_automation:' || v_job));
  begin
    select j.jobid, j.schedule, j.active into v_jobid, v_old_schedule, v_old_active
      from cron.job j
     where j.jobname = v_job and j.username = current_user and j.database = current_database();
  exception when undefined_table or invalid_schema_name then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Las tareas programadas (pg_cron) no están disponibles en esta base.');
  end;
  if v_jobid is null then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Esa automatización no está programada en esta base.');
  end if;
  v_new_schedule := v_old_schedule;
  v_new_active := v_old_active;
  if v_action = 'pause' then
    if not v_pausable then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esta automatización la exige la ley: no se puede pausar.');
    end if;
    if not v_old_active then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esta automatización ya está pausada.');
    end if;
    v_new_active := false;
  elsif v_action = 'resume' then
    if v_old_active then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Esta automatización ya está activa.');
    end if;
    v_new_active := true;
  else
    if v_kind = 'fixed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'El horario de esta automatización no se cambia.');
    end if;
    if not public.automation_schedule_ok(v_kind, v_schedule) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Ese horario no es válido para esta automatización.');
    end if;
    if v_schedule = v_old_schedule then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Ese ya es su horario.');
    end if;
    v_new_schedule := v_schedule;
  end if;
  begin
    perform cron.alter_job(
      job_id => v_jobid,
      schedule => case when v_new_schedule is distinct from v_old_schedule then v_new_schedule end,
      active => case when v_new_active is distinct from v_old_active then v_new_active end);
    perform public.log_audit('automation.updated', 'cron_job', v_job,
      jsonb_build_object(
        'action', v_action,
        'before', jsonb_build_object('schedule', v_old_schedule, 'active', v_old_active),
        'after', jsonb_build_object('schedule', v_new_schedule, 'active', v_new_active),
        'reason', v_reason));
  exception when others then
    raise warning 'set_automation falló: % / %', sqlstate, sqlerrm;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo cambiar la automatización. Intenta de nuevo en un momento.');
  end;
  return jsonb_build_object('ok', true, 'jobname', v_job, 'schedule', v_new_schedule,
    'active', v_new_active);
end $$;
revoke all on function public.set_automation(jsonb) from public, anon;
grant execute on function public.set_automation(jsonb) to authenticated;
comment on function public.set_automation(jsonb) is
  '2.5: el dueño pausa, reanuda o cambia la hora de una automatización con reautenticación fuerte (recent_strong_auth) y motivo; queda en la bitácora (automation.updated).';

-- ---------------------------------------------------------------------
-- 6a) La tarifa de IVA (H25): agregar un periodo pide la reautenticación
--     fuerte y el motivo, que queda en la bitácora
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261012190000 (H25). Cambia: la
-- reautenticación después de comprobar al dueño; el motivo (`reason`, de 3
-- a 300 caracteres) en la bitácora; y `tourism_only` se valida antes de
-- castear (antes, un valor que no era sí o no daba un error de Postgres en
-- vez de invalid_input).
create or replace function public.save_tax_rate_period(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_from    date := public.try_date(p->>'starts_on');
  v_to      date := public.try_date(p->>'ends_on');
  v_rate    numeric := public.try_numeric(p->>'rate');
  v_code    text := btrim(coalesce(p->>'sri_code', ''));
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_tourism boolean;
  v_id      uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if v_from is null or (v_to is not null and v_to < v_from) or v_rate is null or v_rate not between 0 and 100
     or v_code !~ '^[0-9]{1,4}$' or char_length(coalesce(p->>'decree', '')) > 200
     or coalesce(jsonb_typeof(p->'tourism_only'), 'null') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa las fechas, el porcentaje, el código del SRI y el decreto.');
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
  end if;
  v_tourism := coalesce(case when jsonb_typeof(p->'tourism_only') = 'boolean'
                             then (p->>'tourism_only')::boolean end, false);
  insert into public.tax_rate_periods (starts_on, ends_on, rate, sri_code, tourism_only, decree)
  values (v_from, v_to, round(v_rate, 2), v_code, v_tourism,
          nullif(btrim(coalesce(p->>'decree', '')), ''))
  returning id into v_id;
  perform public.log_audit('sri.tax_period_saved', 'tax_rate_period', v_id::text,
    jsonb_build_object('rate', round(v_rate, 2), 'from', v_from, 'to', v_to, 'reason', v_reason));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_tax_rate_period(jsonb) from public, anon;
grant execute on function public.save_tax_rate_period(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6b) Borrar un decreto del 8 % (H26) pide lo mismo
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261012200000 (H26): solo el dueño y solo los
-- decretos del catastro turístico. Suma el motivo como segundo argumento
-- (por eso se retira la versión de un argumento) y la reautenticación.
drop function if exists public.delete_tax_rate_period(uuid);
create or replace function public.delete_tax_rate_period(p_id uuid, p_reason text default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_rate   numeric;
  v_from   date;
  v_to     date;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
  end if;
  delete from public.tax_rate_periods
   where id = p_id and tourism_only and tenant_id = public.current_tenant_id()
  returning rate, starts_on, ends_on into v_rate, v_from, v_to;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'Solo se borran los decretos del catastro turístico.');
  end if;
  perform public.log_audit('sri.tax_period_deleted', 'tax_rate_period', p_id::text,
    jsonb_build_object('rate', v_rate, 'from', v_from, 'to', v_to, 'reason', v_reason));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.delete_tax_rate_period(uuid, text) from public, anon;
grant execute on function public.delete_tax_rate_period(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- 6c) La consola de la plataforma (G07/G08): aprobar o rechazar un valor
--     legal pide la reautenticación fuerte
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261013100000 (G08), igual salvo dos cosas:
-- la reautenticación después de comprobar el rol de plataforma, y el
-- motivo en la bitácora (`reason`). El motivo ya se pedía: rechazar exige
-- la nota y aprobar acepta un borrador que trae su base legal obligatoria
-- (3 a 300 caracteres), su evidencia y, si el valor no aparece en ella, la
-- justificación escrita (platform_param_draft). Sin nota, la bitácora de la
-- aprobación guarda la base legal como motivo. Nadie más que una persona
-- con el rol de plataforma la llama (el vigilante no aprueba).
create or replace function public.platform_param_decide(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_big_change constant numeric := 0.20;
  v_id      uuid := public.try_uuid(p->>'id');
  v_approve boolean;
  v_confirm boolean;
  v_note    text := nullif(btrim(coalesce(p->>'note', '')), '');
  v_row     public.legal_parameter_versions%rowtype;
  v_prev    public.legal_parameter_versions%rowtype;
  v_same    public.legal_parameter_versions%rowtype;
  v_cmp     public.legal_parameter_versions%rowtype;
  v_change  numeric;
begin
  if not public.is_platform_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el desarrollador de la plataforma.');
  end if;
  if not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if jsonb_typeof(p->'approve') is distinct from 'boolean'
     or jsonb_typeof(p->'confirm_big_change') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Indica si apruebas o rechazas.');
  end if;
  v_approve := (p->>'approve')::boolean;
  v_confirm := coalesce(case when jsonb_typeof(p->'confirm_big_change') = 'boolean'
                             then (p->>'confirm_big_change')::boolean end, false);
  select * into v_row from public.legal_parameter_versions where id = v_id and status = 'draft' for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese borrador no existe o ya se decidió.');
  end if;
  if not v_approve then
    if char_length(coalesce(v_note, '')) < 3 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se rechaza.');
    end if;
    update public.legal_parameter_versions set status = 'rejected', decision_note = v_note,
      approved_by = auth.uid(), approved_at = now() where id = v_id;
    if v_row.detection_id is not null then
      update public.legal_change_detections d
         set status = case when d.status = 'converted' then 'triaged' else d.status end,
             version_id = (select v.id from public.legal_parameter_versions v
                            where v.detection_id = d.id and v.status in ('draft', 'approved')
                            order by v.created_at desc limit 1)
       where d.id = v_row.detection_id;
    end if;
    perform public.log_audit('legal.param_rejected', 'legal_parameter_version', v_id::text,
      jsonb_build_object('detection', v_row.detection_id, 'note', v_note, 'reason', v_note));
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;
  -- Una versión aprobada que empieza el mismo día: la nueva la reemplaza
  -- (corrige un valor mal escrito o confirma uno provisional). Las nóminas
  -- cerradas guardan la vieja en su copia; las abiertas piden recalcular.
  select * into v_same from public.legal_parameter_versions
   where key = v_row.key and scope = v_row.scope and status = 'approved'
     and applies_from = v_row.applies_from
   for update;
  -- La versión vigente justo antes de la nueva (mismo parámetro y ámbito).
  select * into v_prev from public.legal_parameter_versions
   where key = v_row.key and scope = v_row.scope and status = 'approved'
     and applies_from < v_row.applies_from
     and coalesce(applies_to, 'infinity'::date) >= v_row.applies_from
   for update;
  -- Con qué se compara el cambio: la reemplazada, la vigente antes o, si no
  -- hay, la última aprobada anterior aunque ya haya terminado.
  if v_same.id is not null then
    v_cmp := v_same;
  elsif v_prev.id is not null then
    v_cmp := v_prev;
  else
    select * into v_cmp from public.legal_parameter_versions
     where key = v_row.key and scope = v_row.scope and status = 'approved' and applies_from < v_row.applies_from
     order by applies_from desc limit 1;
  end if;
  if v_same.id is not null then
    v_prev := v_same;
  end if;
  if v_cmp.id is not null and jsonb_typeof(v_cmp.value) = 'number' and jsonb_typeof(v_row.value) = 'number'
     and (v_cmp.value #>> '{}')::numeric <> 0 then
    v_change := abs((v_row.value #>> '{}')::numeric / (v_cmp.value #>> '{}')::numeric - 1);
    if v_change > c_big_change and not v_confirm then
      return jsonb_build_object('ok', false, 'error', 'needs_confirmation',
        'message', format('El valor cambia un %s %% respecto del anterior (%s): confírmalo de nuevo.',
                          round(v_change * 100, 1), v_cmp.value #>> '{}'));
    end if;
  end if;
  -- Un reemplazo del mismo día que termina antes que la reemplazada dejaría
  -- días sin valor (y toda nómina de esos días fallaría), salvo que otra
  -- versión empiece justo al día siguiente.
  if v_same.id is not null
     and coalesce(coalesce(v_row.applies_to, v_same.applies_to), 'infinity'::date)
         < coalesce(v_same.applies_to, 'infinity'::date)
     and not exists (select 1 from public.legal_parameter_versions n
                      where n.key = v_row.key and n.scope = v_row.scope and n.status = 'approved'
                        and n.applies_from = coalesce(v_row.applies_to, v_same.applies_to) + 1) then
    return jsonb_build_object('ok', false, 'error', 'gap',
      'message', 'La versión nueva termina antes que la que reemplaza y dejaría días sin valor: ajusta su vigencia.');
  end if;
  -- Todo o nada: si la aprobación se cruza con otra versión, no queda
  -- ningún cambio a medias (ni la anterior recortada ni la reemplazada).
  begin
    if v_same.id is not null then
      update public.legal_parameter_versions set status = 'superseded',
             decision_note = left(coalesce(decision_note || ' · ', '') || 'Reemplazada por ' || v_row.id, 500)
       where id = v_same.id;
      -- Sin fecha final propia, la nueva termina donde terminaba la reemplazada.
      if v_row.applies_to is null and v_same.applies_to is not null then
        update public.legal_parameter_versions set applies_to = v_same.applies_to where id = v_id;
      end if;
    elsif v_prev.id is not null then
      update public.legal_parameter_versions set applies_to = v_row.applies_from - 1 where id = v_prev.id;
    end if;
    update public.legal_parameter_versions set status = 'approved', decision_note = v_note,
      approved_by = auth.uid(), approved_at = now() where id = v_id;
  exception when exclusion_violation then
    return jsonb_build_object('ok', false, 'error', 'overlap',
      'message', 'Se cruza con otra versión aprobada de ese parámetro y ámbito: ajusta la vigencia.');
  end;
  insert into public.legal_param_notices (tenant_id, version_id)
  select t.id, v_id from public.tenants t
  on conflict do nothing;
  perform public.log_audit('legal.param_approved', 'legal_parameter_version', v_id::text,
    jsonb_build_object('key', v_row.key, 'scope', v_row.scope, 'applies_from', v_row.applies_from,
                       'closed_previous', case when v_same.id is null then v_prev.id end,
                       'replaced', v_same.id,
                       'reason', coalesce(v_note, v_row.legal_basis)));
  return jsonb_build_object('ok', true, 'status', 'approved',
    'closed_previous', case when v_same.id is null then v_prev.id end, 'replaced', v_same.id);
end $$;
revoke all on function public.platform_param_decide(jsonb) from public, anon;
grant execute on function public.platform_param_decide(jsonb) to authenticated;

-- =====================================================================
-- 7) Lo demás que cambia el IVA de la factura (revisión adversaria, SA-2)
-- =====================================================================
-- La tarifa de cada línea la decide sri_tax_rate (H25) con tres entradas
-- además de tax_rate_periods: la categoría del plato (cero, no objeto o
-- exento dan 0 %), el régimen de la entidad legal (RIMPE negocio popular da
-- 0 %) y el catastro turístico del emisor (con un periodo `tourism_only`, la
-- tarifa turística). Las lee order_tax_lines (H28) al preparar cada factura.
-- Cambiar cualquiera de las tres es cambiar el IVA que se cobra: pide la
-- misma reautenticación fuerte y el motivo que la tarifa, solo cuando el
-- valor cambia (guardar lo demás sigue igual), y deja el antes y el después
-- en la bitácora. Un pedido que cambia el valor sin motivo recibe
-- reauth_required aunque la sesión ya sea fuerte: así el panel, que primero
-- guarda como siempre, abre el cuadro que pide el motivo, la contraseña y el
-- código. Queda fuera mover una sucursal a otra entidad legal (save_branch):
-- cada RUC necesita sus datos de emisor y su propia firma para que el SRI
-- autorice la factura (docs/10, fila 2.5).

-- ---------------------------------------------------------------------
-- 7a) La categoría de IVA de un plato
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261012190000 (H25). Cambia: lee el plato
-- antes (not_found sin escribir), pide la reautenticación y el motivo si la
-- categoría cambia, pone la bandera que deja pasar al trigger de abajo y
-- registra sri.dish_tax_saved (antes no dejaba rastro). El código SRI no
-- cambia la tarifa: sigue sin reautenticación.
create or replace function public.save_menu_item_tax(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_id      uuid := public.try_uuid(p->>'id');
  v_code    text := nullif(btrim(coalesce(p->>'sri_code', '')), '');
  v_cat     text := coalesce(p->>'tax_category', 'general');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_old     record;
  v_changed boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño edita la carta.');
  end if;
  if v_cat not in ('general', 'zero', 'not_subject', 'exempt')
     or (v_code is not null and v_code !~ '^[A-Za-z0-9._-]{1,25}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El código SRI lleva hasta 25 letras, números, punto, guion o guion bajo.');
  end if;
  select mi.name, mi.sri_code, mi.tax_category into v_old
    from public.menu_items mi where mi.id = v_id
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  v_changed := v_cat is distinct from v_old.tax_category;
  if v_changed then
    -- Sin motivo, el pedido no pasó por el cuadro de la reautenticación: se
    -- pide aunque la sesión ya sea fuerte (los 5 minutos después de entrar al
    -- panel con el código), así el panel abre el cuadro y no un error sin
    -- campo para el motivo.
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  elsif v_code is not distinct from v_old.sri_code then
    return jsonb_build_object('ok', true);
  end if;
  -- La única puerta para tax_category (guard_menu_item_tax): la bandera vale
  -- solo para esta escritura.
  perform set_config('ojo.menu_item_tax', '1', true);
  update public.menu_items set sri_code = v_code, tax_category = v_cat where id = v_id;
  perform set_config('ojo.menu_item_tax', '', true);
  perform public.log_audit('sri.dish_tax_saved', 'menu_item', v_id::text,
    jsonb_build_object('name', v_old.name, 'sri_code_from', v_old.sri_code, 'sri_code_to', v_code)
    || case when v_changed
            then jsonb_build_object('from', v_old.tax_category, 'to', v_cat, 'reason', v_reason)
            else '{}'::jsonb end);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.save_menu_item_tax(jsonb) from public, anon;
grant execute on function public.save_menu_item_tax(jsonb) to authenticated;
comment on function public.save_menu_item_tax(jsonb) is
  'H25: código SRI y categoría de IVA de un plato (solo el dueño). Desde 2.5 cambiar la categoría pide recent_strong_auth y un motivo, y todo cambio queda en la bitácora (sri.dish_tax_saved).';

-- La policy menu_items_admin_all deja al dueño escribir la carta por REST
-- (el editor del plato guarda así nombre, precio, fotos…), así que la
-- columna la cuida un trigger: por la API, un plato nuevo nace en 'general'
-- y la categoría no cambia sin la bandera de save_menu_item_tax (el patrón de
-- ojo.bypass_profile_guard). Sin el trigger, un PATCH a menu_items bajaba
-- el IVA sin reautenticación y sin rastro. Una sesión directa a la base sin
-- claims de la API (migraciones, semilla, SQL Editor, restaurar un respaldo,
-- pg_cron) no pasa por aquí, como en guard_profile; las pruebas SQL, que
-- simulan la API con request.jwt.claims, sí.
create or replace function public.guard_menu_item_tax()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if coalesce(current_setting('ojo.menu_item_tax', true), '') = '1'
     or (session_user <> 'authenticator'
         and nullif(current_setting('request.jwt.claims', true), '') is null) then
    return new;
  end if;
  if (tg_op = 'INSERT' and new.tax_category is distinct from 'general')
     or (tg_op = 'UPDATE' and new.tax_category is distinct from old.tax_category) then
    raise exception 'La categoría de IVA de un plato se cambia en Configuración → Facturación, con tu contraseña y el código de tu app.'
      using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.guard_menu_item_tax() from public, anon, authenticated;
drop trigger if exists menu_items_tax_guard on public.menu_items;
create trigger menu_items_tax_guard
  before insert or update of tax_category on public.menu_items
  for each row execute function public.guard_menu_item_tax();

-- ---------------------------------------------------------------------
-- 7b) El régimen de la entidad legal
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261013080000 (G14a). Cambia solo cuando el
-- régimen de una entidad que ya existe cambia: la reautenticación y el
-- motivo van DESPUÉS de needs_confirmation (el panel confirma primero lo de
-- las declaraciones y pide la contraseña y el código una sola vez), antes de
-- escribir nada; el motivo entra en la bitácora branch.legal_entity_saved,
-- que ya guardaba el régimen de antes y el de ahora. «Lleva contabilidad» no
-- cambia la tarifa: sigue igual. Una entidad nueva nace con su régimen sin
-- reautenticación (es configurarla, no cambiarla); para facturar con ella
-- hace falta mover una sucursal (save_branch, sin reautenticación todavía) y
-- cargarle sus datos de emisor y una firma de ese RUC (docs/10, fila 2.5).
create or replace function public.save_legal_entity(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_notice  text;
  c_first_year constant int := 2016;
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_id      uuid := public.try_uuid(p->>'id');
  v_name    text := nullif(btrim(coalesce(p->>'legal_name', '')), '');
  v_ruc     text := nullif(btrim(coalesce(p->>'ruc', '')), '');
  v_regime  text := nullif(p->>'regime', '');
  v_since   text := nullif(btrim(coalesce(p->>'tax_since', '')), '');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_year    int := extract(year from (now() at time zone 'America/Guayaquil'))::int;
  v_books   boolean;
  v_default boolean;
  v_old     public.legal_entities%rowtype;
  v_changed boolean := false;
  v_regime_changed boolean := false;
  v_floor   int;
  v_from    int;
  v_pending int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia las entidades legales.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'keeps_books') is distinct from 'boolean'
     or (v_regime is not null and v_regime not in ('general', 'rimpe_emprendedor', 'rimpe_popular')) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa los datos de la entidad legal.');
  end if;
  if v_since is not null and v_since <> 'always'
     and (v_since !~ '^[0-9]{4}$' or v_since::int not between c_first_year and v_year) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El ejercicio desde el que rige el cambio va de %s a %s (uno futuro se anota en enero).',
                        c_first_year, v_year));
  end if;
  v_books := (p->>'keeps_books')::boolean;
  if v_id is not null then
    select * into v_old from public.legal_entities
     where id = v_id and tenant_id = public.current_tenant_id();
    if not found then
      return jsonb_build_object('ok', false, 'error', 'not_found',
        'message', 'Esa entidad legal no existe.');
    end if;
    v_default := v_old.is_default;
    v_changed := v_old.regime is distinct from v_regime or v_old.keeps_books is distinct from v_books;
    v_regime_changed := v_old.regime is distinct from v_regime;
  end if;
  if v_changed then
    -- Desde qué ejercicio: el pedido (o el de hoy); la corrección o la
    -- primera vez, desde el primero sin historia.
    select coalesce(max(extract(year from h.valid_until))::int + 1, c_first_year) into v_floor
      from public.legal_entity_tax_history h where h.legal_entity_id = v_old.id;
    v_from := case when v_since = 'always'
                     or (v_since is null and public.legal_entity_tax_first_config(v_old.id, v_old.regime))
                   then v_floor else coalesce(v_since::int, v_year) end;
    if v_since = 'always' and v_floor > c_first_year then
      v_notice := format('La corrección rige desde el ejercicio %s, el primero sin historia; hasta %s ya hay historia del régimen: si también estaba mal, corrígela en RRHH → Declaraciones → Ajustes.',
                         v_floor, v_floor - 1);
    end if;
    -- La historia de antes no se pisa: se corrige en Declaraciones → Ajustes.
    if v_from < v_floor then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El régimen ya tiene historia hasta %s: corrígela en RRHH → Declaraciones → Ajustes.',
                          v_floor - 1));
    end if;
    -- Pasar de general a RIMPE (o al revés) cambia el 103 desde ese ejercicio:
    -- si ya se hizo o presentó un 103 de esos ejercicios con el régimen de
    -- antes, no se anota así (la decide el contador; hist-4).
    if (coalesce(v_old.regime, 'general') like 'rimpe%') <> (coalesce(v_regime, 'general') like 'rimpe%')
       and (exists (select 1 from public.compliance_obligations o
                     where o.legal_entity_id = v_old.id and o.kind = 'sri_withholding' and o.status = 'done'
                       and o.period_start >= make_date(v_from, 1, 1))
            or exists (select 1 from public.compliance_filings f
                        where f.legal_entity_id = v_old.id and f.kind = 'sri_withholding'
                          and f.status in ('filed', 'closed') and f.period_start >= make_date(v_from, 1, 1))) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Ya se presentó un 103 del ejercicio %s o posterior con el régimen de antes: el cambio de régimen de esos ejercicios lo decide el contador (pregunta 44 de docs/25 §8).', v_from));
    end if;
    if (coalesce(v_old.regime, 'general') like 'rimpe%') <> (coalesce(v_regime, 'general') like 'rimpe%') then
      select count(*) into v_pending from public.compliance_obligations o
       where o.legal_entity_id = v_old.id and o.kind = 'sri_withholding' and o.status = 'pending'
         and o.period_start >= make_date(v_from, 1, 1);
      if v_pending > 0 and coalesce(p->>'confirm', 'false') <> 'true' then
        return jsonb_build_object('ok', false, 'error', 'needs_confirmation', 'pending', v_pending,
          'message', coalesce(v_notice || ' ', '') || format('%s: el 103 pasa a ser %s y salen del calendario %s declaraciones pendientes. Si el cambio es para el próximo año, anótalo en enero. Confirma para seguir.',
                            case when v_from = c_first_year then 'El cambio vale para todos los ejercicios'
                                 else format('El cambio rige desde el ejercicio %s', v_from) end,
                            case when coalesce(v_regime, 'general') like 'rimpe%' then 'semestral' else 'mensual' end,
                            v_pending));
      end if;
    end if;
    if v_notice is not null and coalesce(p->>'confirm', 'false') <> 'true' then
      return jsonb_build_object('ok', false, 'error', 'needs_confirmation', 'message', v_notice || ' Confirma para seguir.');
    end if;
  end if;
  -- 2.5 (SA-2): el régimen decide la tarifa de IVA de la factura.
  if v_regime_changed then
    -- Sin motivo, el pedido no pasó por el cuadro de la reautenticación: se
    -- pide aunque la sesión ya sea fuerte (los 5 minutos después de entrar al
    -- panel con el código), así el panel abre el cuadro y no un error sin
    -- campo para el motivo.
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  -- El trigger de la historia lee desde qué ejercicio rige.
  perform set_config('app.tax_since_year', coalesce(v_since, ''), true);
  -- La predeterminada toma razón social y RUC de Configuración → Negocio.
  if coalesce(v_default, false) then
    update public.legal_entities set keeps_books = v_books, regime = v_regime where id = v_id;
  else
    if v_name is null or char_length(v_name) > 160
       or (v_ruc is not null and (v_ruc !~ '^[0-9]{13}$' or right(v_ruc, 3) = '000')) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La razón social es obligatoria y el RUC tiene 13 dígitos (establecimiento distinto de 000).');
    end if;
    if not public.is_module_enabled('module_sucursales') and v_id is null then
      return jsonb_build_object('ok', false, 'error', 'module_disabled',
        'message', 'Para agregar otra entidad legal enciende Sucursales en Configuración → Módulos.');
    end if;
    if exists (select 1 from public.legal_entities
                where tenant_id = public.current_tenant_id() and ruc = v_ruc
                  and id is distinct from v_id) then
      return jsonb_build_object('ok', false, 'error', 'duplicate',
        'message', 'Ya hay una entidad legal con ese RUC.');
    end if;
    if v_id is null then
      insert into public.legal_entities (legal_name, ruc, keeps_books, regime)
      values (v_name, v_ruc, v_books, v_regime) returning id into v_id;
    else
      update public.legal_entities
         set legal_name = v_name, ruc = v_ruc, keeps_books = v_books, regime = v_regime
       where id = v_id;
    end if;
  end if;
  perform set_config('app.tax_since_year', '', true);
  -- Lo pendiente de los ejercicios afectados se recalcula ya (hist-7).
  if v_changed then
    perform public.compliance_resync_recent();
  end if;
  perform public.log_audit('branch.legal_entity_saved', 'legal_entity', v_id::text,
    case when v_changed
         then jsonb_build_object('regime_from', v_old.regime, 'regime_to', v_regime,
                                 'keeps_books_from', v_old.keeps_books, 'keeps_books_to', v_books,
                                 'tax_since', v_from)
              || case when v_regime_changed then jsonb_build_object('reason', v_reason) else '{}'::jsonb end
         else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_legal_entity(jsonb) from public, anon;
grant execute on function public.save_legal_entity(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 7c) El catastro turístico del emisor
-- ---------------------------------------------------------------------
-- El cuerpo vigente es el de 20261012190000 (H25). Cambia: `tourism_registry`
-- se valida antes de castear (antes un valor raro caía en el manejador de
-- invalid_text_representation); si el catastro o la vigencia de su licencia
-- (`luaf_until`) cambian, pide la reautenticación y el motivo, y la bitácora
-- sri.issuer_saved guarda el antes, el después y el motivo (antes iba
-- vacía). El resto del emisor se guarda igual que antes.
create or replace function public.save_sri_issuer(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_entity  uuid := coalesce(public.try_uuid(p->>'legal_entity_id'),
                             (select id from public.legal_entities
                               where tenant_id = public.current_tenant_id() and is_default));
  v_env     int := coalesce(public.try_int(p->>'environment'), 1);
  v_pct     numeric := coalesce(public.try_numeric(p->>'service_charge_pct'), 0);
  v_cap     numeric := coalesce(public.try_numeric(p->>'final_consumer_cap'), 50);
  v_days    int := coalesce(public.try_int(p->>'cert_warning_days'), 30);
  v_addr    text := btrim(coalesce(p->>'head_office_address', ''));
  v_luaf    date := public.try_date(p->>'luaf_until');
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_tourism boolean;
  v_old     public.sri_issuer_settings%rowtype;
  v_legal   boolean;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  if not exists (select 1 from public.legal_entities where id = v_entity and tenant_id = public.current_tenant_id()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Esa entidad legal no existe.');
  end if;
  if v_env = 2 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Producción se habilita con la lista de control de H27, con el dueño y el contador.');
  end if;
  if v_env <> 1 or v_pct not between 0 and 10 or v_cap <= 0 or v_cap > 10000
     or v_days not between 1 and 120 or char_length(v_addr) not between 1 and 300
     or coalesce(p->>'card_payment_code', '19') not in ('16', '19')
     or (nullif(btrim(coalesce(p->>'provider_ruc', '')), '') !~ '^[0-9]{13}$')
     or (nullif(btrim(coalesce(p->>'special_taxpayer', '')), '') !~ '^[0-9]{1,13}$')
     or (nullif(btrim(coalesce(p->>'withholding_agent', '')), '') !~ '^[1-9][0-9]{0,7}$')
     or char_length(coalesce(p->>'trade_name', '')) > 300
     or coalesce(jsonb_typeof(p->'tourism_registry'), 'null') not in ('boolean', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Revisa la dirección de la matriz, los porcentajes, el tope y los números de resolución.');
  end if;
  v_tourism := coalesce(case when jsonb_typeof(p->'tourism_registry') = 'boolean'
                             then (p->>'tourism_registry')::boolean end, false);
  select * into v_old from public.sri_issuer_settings where legal_entity_id = v_entity for update;
  -- 2.5 (SA-2): con catastro (y licencia vigente) la factura usa la tarifa
  -- turística; sin fila, el emisor no tenía catastro.
  v_legal := v_tourism is distinct from coalesce(v_old.tourism_registry, false)
             or v_luaf is distinct from v_old.luaf_until;
  if v_legal then
    -- Sin motivo, el pedido no pasó por el cuadro de la reautenticación: se
    -- pide aunque la sesión ya sea fuerte (los 5 minutos después de entrar al
    -- panel con el código), así el panel abre el cuadro y no un error sin
    -- campo para el motivo.
    if v_reason = '' or not public.recent_strong_auth() then
      return public.reauth_required();
    end if;
    if char_length(v_reason) not between c_reason_min and c_reason_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Escribe el motivo del cambio (de 3 a 300 caracteres).');
    end if;
  end if;
  insert into public.sri_issuer_settings as s (
    legal_entity_id, trade_name, head_office_address, special_taxpayer, withholding_agent,
    environment, tourism_registry, luaf_until, service_charge_pct, final_consumer_cap,
    card_payment_code, provider_ruc, sender_email, copy_email, cert_warning_days, updated_by)
  values (
    v_entity, nullif(btrim(coalesce(p->>'trade_name', '')), ''), v_addr,
    nullif(btrim(coalesce(p->>'special_taxpayer', '')), ''), nullif(btrim(coalesce(p->>'withholding_agent', '')), ''),
    1, v_tourism, v_luaf,
    round(v_pct, 2), round(v_cap, 2), coalesce(p->>'card_payment_code', '19'),
    nullif(btrim(coalesce(p->>'provider_ruc', '')), ''),
    nullif(btrim(coalesce(p->>'sender_email', '')), ''), nullif(btrim(coalesce(p->>'copy_email', '')), ''),
    v_days, auth.uid())
  on conflict (legal_entity_id) do update set
    trade_name = excluded.trade_name, head_office_address = excluded.head_office_address,
    special_taxpayer = excluded.special_taxpayer, withholding_agent = excluded.withholding_agent,
    tourism_registry = excluded.tourism_registry, luaf_until = excluded.luaf_until,
    service_charge_pct = excluded.service_charge_pct, final_consumer_cap = excluded.final_consumer_cap,
    card_payment_code = excluded.card_payment_code, provider_ruc = excluded.provider_ruc,
    sender_email = excluded.sender_email, copy_email = excluded.copy_email,
    cert_warning_days = excluded.cert_warning_days, updated_at = now(), updated_by = auth.uid();
  perform public.log_audit('sri.issuer_saved', 'legal_entity', v_entity::text,
    case when v_legal
         then jsonb_build_object('tourism_registry_from', coalesce(v_old.tourism_registry, false),
                                 'tourism_registry_to', v_tourism,
                                 'luaf_until_from', v_old.luaf_until, 'luaf_until_to', v_luaf,
                                 'reason', v_reason)
         else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_entity);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los datos del emisor.');
end $$;
revoke all on function public.save_sri_issuer(jsonb) from public, anon;
grant execute on function public.save_sri_issuer(jsonb) to authenticated;

-- =====================================================================
-- 8) Facturación no se apaga con comprobantes en cola (revisión, SA-3)
-- =====================================================================
-- sri-dispatch es legal y set_automation no la pausa, pero con Facturación
-- apagada jobs_dispatch('sri-invoices') y sri_due_invoices no envían nada, y
-- la pantalla la seguiría mostrando activa y en verde. El cuerpo vigente es
-- el de 20261013110000 (G16a); cambia solo esto: mientras haya comprobantes
-- de producción (ambiente 2) en cola para el SRI (pendiente, firmada o
-- recibida, como sri_due_invoices, sin mirar next_attempt_at), el módulo no
-- se apaga. Los de pruebas (ambiente 1) no tienen valor tributario y no
-- frenan; apagarlo sin cola sigue siendo decisión del dueño (queda en la
-- bitácora como config.module_switched).
create or replace function public.set_module_switch(p_key text, p_enabled boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_production constant smallint := 2;
  v_queued int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador enciende o apaga módulos.');
  end if;
  if p_key is null or p_key not in ('module_mapa', 'module_clientes', 'module_envios', 'module_facturacion', 'module_personalizacion', 'module_sucursales', 'module_caja', 'module_rrhh', 'module_declaraciones', 'module_activos', 'module_contabilidad') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese módulo no existe.');
  end if;
  if p_enabled is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Indica si el módulo queda encendido o apagado.');
  end if;
  if p_key = 'module_facturacion' and not p_enabled then
    select count(*) into v_queued from public.electronic_invoices
     where tenant_id = public.current_tenant_id() and environment = c_production
       and status in ('pendiente', 'firmada', 'recibida');
    if v_queued > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Hay comprobantes en cola para el SRI (%s): Facturación se apaga cuando se hayan enviado (el SRI pide enviarlos sin demora).', v_queued));
    end if;
  end if;
  insert into public.module_switches (key, enabled, updated_by)
  values (p_key, p_enabled, auth.uid())
  on conflict (tenant_id, key) do update
    set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
  return jsonb_build_object('ok', true, 'key', p_key, 'enabled', p_enabled);
end $$;
revoke all on function public.set_module_switch(text, boolean) from public, anon;
grant execute on function public.set_module_switch(text, boolean) to authenticated;
