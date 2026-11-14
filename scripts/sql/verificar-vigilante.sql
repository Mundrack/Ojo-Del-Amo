-- =====================================================================
-- Vigilante normativo (G08) · pruebas como postgres (CI). Cada bloque va
-- en una transacción que se deshace.
--
-- 1) Deduplicación: la misma norma dos veces deja una fila con dos vistas;
--    otra fuente se suma a sus fuentes; la clave es norma + regla + año.
-- 2) Subir de severidad vuelve a avisar; otro valor (fe de erratas) reabre
--    lo descartado y vuelve a avisar.
-- 3) Lo que se acaba: con los valores de arranque, el 15-dic-2026 avisa
--    alto lo que la nómina necesita y termina el 31-dic; el 26-dic, crítico;
--    el 12-oct, nada (horizonte de 45 días). Si ya falta, la clave no cambia
--    de un día a otro; con el valor aprobado, el aviso se cierra.
-- 4) Lo que no llegó: «SBU 2027» alto el 26-dic y crítico el 31-dic; con un
--    borrador, otro aviso («hay un borrador sin aprobar»); una detección
--    cualquiera no lo apaga; aprobado, se cierra.
-- 5) El décimo día hábil de diciembre de 2026 es el 14.
-- 6) La salud de una fuente: tres fallas, una alerta por episodio; si
--    vuelve, se cierra y la próxima caída avisa de nuevo; de 50 elementos a
--    0, «cambió de forma»; un documento ilegible da su alerta; una foto con
--    texto en el IPC no tumba legal_watch_sources.
-- 7) Pasar a borrador liga la versión y convierte la detección cuando cada
--    clave tiene la suya; el valor sigue pidiendo evidencia (entera) y el
--    que leyó la regla; rechazar el borrador la devuelve a revisada.
-- 8) Lo que llega con el token: enlaces solo de hosts oficiales, sin copia
--    propia, «ya conocido» solo con la misma fecha, lo que ya rige es
--    crítico; marcar avisado pide un issue y solo lo pendiente.
-- 9) Decidir: transiciones válidas y el estado esperado.
-- 10) Ninguna corrida ni chequeo toca las versiones de G07.
-- =====================================================================
\set ON_ERROR_STOP on

-- Una sesión simulada con la reautenticación fuerte de este momento: desde
-- 2.5 la consola la exige para decidir un borrador
-- (scripts/sql/verificar-automatizaciones.sql §7). Es aal2 con la contraseña
-- y el código de ahora en `amr`, y su `session_id` apunta a una sesión
-- sembrada con la app de la persona (un TOTP verificado de hace 48 horas), que
-- recent_strong_auth también exige. Una cuenta que no existe solo lleva los
-- claims (no hay a quién sembrarle la app).
create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare
  v_factor  uuid;
  v_session uuid;
begin
  if exists (select 1 from auth.users where id = p_uid) then
    select f.id into v_factor from auth.mfa_factors f
     where f.user_id = p_uid and f.status = 'verified' order by f.created_at, f.id limit 1;
    if v_factor is null then
      v_factor := gen_random_uuid();
      insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
      values (v_factor, p_uid, 'CI ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
    end if;
    select s.id into v_session from auth.sessions s
     where s.user_id = p_uid and s.factor_id = v_factor and s.aal = 'aal2' limit 1;
    if v_session is null then
      v_session := gen_random_uuid();
      insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
      values (v_session, p_uid, now(), now(), v_factor, 'aal2');
    end if;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;

begin;
do $$
declare
  v_versions int := (select count(*) from public.legal_parameter_versions);
  v_status   text := (select string_agg(id::text || status, ',' order by id) from public.legal_parameter_versions);
  v_r        jsonb;
  v_d        public.legal_change_detections%rowtype;
  v_dev      uuid := gen_random_uuid();
  v_det      uuid;
  v_ver      uuid;
  v_today    date := (now() at time zone 'America/Guayaquil')::date;
  v_key      text := 'norm:MTDH-2099-001:sbu_fija:2099';
  v_item     jsonb := jsonb_build_object(
    'kind', 'new_norm', 'severity', 'high', 'topic', 'sbu', 'title', 'Salario básico unificado',
    'norm_number', 'MTDH-2099-001', 'suspected_keys', jsonb_build_array('sbu'), 'source_id', 'ro_rss',
    'suggested_value', 999, 'suggested_applies_from', '2099-01-01', 'target_year', 2099, 'rule_id', 'sbu_fija',
    'evidence_page', 2, 'evidence_url', 'https://www.registroficial.gob.ec/prueba', 'evidence_sha256', repeat('a', 64),
    'evidence_excerpt', 'FIJAR A PARTIR DEL 1 DE ENERO DE 2099 EL SALARIO BASICO UNIFICADO … US$ 999,00');
begin
  delete from public.legal_change_detections;

  -- 1) Deduplicación por norma, regla y año.
  v_r := public.legal_watch_record(jsonb_build_object('run_id', '1', 'items', jsonb_build_array(v_item)));
  if v_r->'results'->0->>'outcome' is distinct from 'created' then raise exception 'dedupe: %', v_r; end if;
  v_r := public.legal_watch_record(jsonb_build_object('run_id', '2', 'items', jsonb_build_array(v_item)));
  v_r := public.legal_watch_record(jsonb_build_object('run_id', '3',
           'items', jsonb_build_array(v_item || jsonb_build_object('source_id', 'mtdh_media'))));
  select * into v_d from public.legal_change_detections where dedupe_key = v_key;
  if (select count(*) from public.legal_change_detections) <> 1 or v_d.seen_count <> 3
     or v_d.sources <> array['mtdh_media', 'ro_rss'] or (v_d.current_value #>> '{}')::numeric <> 482
     or v_d.evidence_page <> 2 or v_d.suggested_key <> 'sbu' then
    raise exception 'dedupe: la misma norma no quedó una sola vez con sus fuentes y su valor actual: %', to_jsonb(v_d);
  end if;
  -- Otra norma que cita la primera (la misma regla, otro año) no se pierde dentro de ella.
  v_r := public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(
           v_item || jsonb_build_object('target_year', 2098, 'suggested_applies_from', '2098-01-01'))));
  if v_r->'results'->0->>'outcome' is distinct from 'created' then
    raise exception 'dedupe: otro año de la misma norma se juntó con el primero: %', v_r;
  end if;
  delete from public.legal_change_detections where dedupe_key <> v_key;
  -- Una detección con una clave que no existe se rechaza (no rompe la tanda).
  v_r := public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(
           v_item || jsonb_build_object('norm_number', 'MTDH-2099-002', 'suspected_keys', jsonb_build_array('no_existe')))));
  if v_r->'results'->0->>'outcome' is distinct from 'rejected' then raise exception 'clave inválida: %', v_r; end if;

  -- 2) Subir de severidad vuelve a avisar.
  update public.legal_change_detections set alerted_at = now() where id = v_d.id;
  v_r := public.legal_watch_record(jsonb_build_object('items',
           jsonb_build_array(v_item || jsonb_build_object('severity', 'critical'))));
  if v_r->'results'->0->>'outcome' is distinct from 'escalated'
     or (select alerted_at from public.legal_change_detections where id = v_d.id) is not null then
    raise exception 'escalar: %', v_r;
  end if;
  -- Otro valor de la misma norma (fe de erratas): lo descartado se reabre y se vuelve a avisar.
  update public.legal_change_detections set status = 'dismissed', decision_note = 'prueba', alerted_at = now()
   where id = v_d.id;
  v_r := public.legal_watch_record(jsonb_build_object('items',
           jsonb_build_array(v_item || jsonb_build_object('suggested_value', 1001,
             'evidence_excerpt', 'FIJAR … EN US$ 1.001,00'))));
  select * into v_d from public.legal_change_detections where id = v_d.id;
  if v_r->'results'->0->>'outcome' is distinct from 'changed' or v_d.status <> 'new' or v_d.alerted_at is not null
     or (v_d.suggested_value #>> '{}')::numeric <> 1001 then
    raise exception 'fe de erratas: el valor nuevo no reabrió ni volvió a avisar: % %', v_r, to_jsonb(v_d);
  end if;

  -- 5) El décimo día hábil de diciembre de 2026.
  if public.legal_watch_business_day(2026, 12, 10) <> date '2026-12-14' then
    raise exception 'día hábil: %', public.legal_watch_business_day(2026, 12, 10);
  end if;

  -- 3) Lo que se acaba (los valores de arranque terminan el 31-dic-2026).
  delete from public.legal_change_detections;
  perform public.legal_watch_scheduled_checks(date '2026-10-12');
  if exists (select 1 from public.legal_change_detections where dedupe_key like 'gap:%') then
    raise exception 'cobertura: avisó con más de 45 días de anticipación';
  end if;
  perform public.legal_watch_scheduled_checks(date '2026-12-15');
  if (select count(*) from public.legal_change_detections
       where dedupe_key in ('gap:ir_table:EC:2027-01-01', 'gap:ir_basic_fraction:EC:2027-01-01',
                            'gap:family_basket:EC:2027-01-01', 'gap:holidays:EC:2027-01-01') and severity = 'high') <> 4
     or exists (select 1 from public.legal_change_detections where dedupe_key like 'gap:sbu:%') then
    raise exception 'cobertura del 15-dic: %', (select jsonb_agg(dedupe_key || '=' || severity) from public.legal_change_detections);
  end if;
  update public.legal_change_detections set alerted_at = now();
  perform public.legal_watch_scheduled_checks(date '2026-12-26');
  if (select count(*) from public.legal_change_detections
       where dedupe_key in ('gap:ir_table:EC:2027-01-01', 'gap:ir_basic_fraction:EC:2027-01-01',
                            'gap:family_basket:EC:2027-01-01', 'gap:holidays:EC:2027-01-01')
         and severity = 'critical' and alerted_at is null) <> 4 then
    raise exception 'cobertura del 26-dic: no escaló a crítico o no se vuelve a avisar';
  end if;
  -- Cuando ya falta (2 y 3 de enero), la clave sigue siendo la del 1 de enero: una alerta, no una por día.
  perform public.legal_watch_scheduled_checks(date '2027-01-02');
  perform public.legal_watch_scheduled_checks(date '2027-01-03');
  if exists (select 1 from public.legal_change_detections where dedupe_key like 'gap:ir_table:EC:2027-01-0_'
                and dedupe_key <> 'gap:ir_table:EC:2027-01-01') then
    raise exception 'cobertura: el hueco ya empezado dio una alerta nueva cada día';
  end if;
  -- Con el valor aprobado, el aviso de ese hueco se cierra solo.
  insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status)
  values ('family_basket', 'EC', '850', date '2027-01-01', 'Prueba del vigilante (canasta)', 'approved');
  perform public.legal_watch_scheduled_checks(date '2027-01-03');
  if (select status from public.legal_change_detections where dedupe_key = 'gap:family_basket:EC:2027-01-01')
       is distinct from 'dismissed' then
    raise exception 'cobertura: el hueco cubierto no se cerró';
  end if;
  delete from public.legal_parameter_versions where legal_basis = 'Prueba del vigilante (canasta)';

  -- 4) Lo que no llegó: el SBU 2027.
  delete from public.legal_change_detections;
  perform public.legal_watch_scheduled_checks(date '2026-12-26');
  if (select severity from public.legal_change_detections where dedupe_key = 'expected:sbu_next_year:2027')
       is distinct from 'high' then
    raise exception 'evento esperado del 26-dic: el SBU 2027 no se avisó';
  end if;
  -- Una detección cualquiera del tema (por ejemplo, una «info» con el token) no lo apaga.
  perform public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(jsonb_build_object(
    'kind', 'new_norm', 'severity', 'info', 'topic', 'sbu', 'title', 'Detección falsa', 'target_year', 2027,
    'rule_id', 'sbu_fija'))));
  perform public.legal_watch_scheduled_checks(date '2026-12-31');
  if (select severity from public.legal_change_detections where dedupe_key = 'expected:sbu_next_year:2027:pendiente')
       is distinct from 'critical' then
    raise exception 'evento esperado: una detección cualquiera apagó el SBU 2027 (o no dijo que falta revisarla)';
  end if;
  -- Con un borrador: otro aviso, y el anterior se cierra.
  insert into public.legal_parameter_versions (key, scope, value, applies_from, legal_basis, status)
  values ('sbu', 'EC', '999', date '2027-01-01', 'Borrador de prueba del vigilante', 'draft');
  perform public.legal_watch_scheduled_checks(date '2026-12-31');
  if (select severity from public.legal_change_detections where dedupe_key = 'expected:sbu_next_year:2027:borrador')
       is distinct from 'critical'
     or (select status from public.legal_change_detections where dedupe_key = 'expected:sbu_next_year:2027:pendiente')
       is distinct from 'dismissed' then
    raise exception 'evento esperado: el borrador sin aprobar no avisó como tal';
  end if;
  -- Aprobado: el evento se cumple y su aviso se cierra (la versión de 2026
  -- termina el día anterior, como al aprobar en la consola).
  update public.legal_parameter_versions set applies_to = date '2026-12-31'
   where key = 'sbu' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01';
  update public.legal_parameter_versions set status = 'approved' where legal_basis = 'Borrador de prueba del vigilante';
  perform public.legal_watch_scheduled_checks(date '2026-12-31');
  if exists (select 1 from public.legal_change_detections
              where dedupe_key like 'expected:sbu_next_year:2027%' and status in ('new', 'triaged')) then
    raise exception 'evento esperado: aprobado el SBU 2027, sus avisos siguen abiertos';
  end if;
  delete from public.legal_parameter_versions where legal_basis = 'Borrador de prueba del vigilante';
  update public.legal_parameter_versions set applies_to = null
   where key = 'sbu' and scope = 'EC' and status = 'approved' and applies_from = date '2026-01-01';
  -- El IPC de noviembre: solo la foto del INEC con la inflación leída (un número).
  delete from public.legal_change_detections;
  insert into public.legal_source_snapshots (source_id, content_sha256, extracted)
  values ('mtdh_media', repeat('c', 64), '{"period": "2026-11", "ipc_annual_pct": 1.05}'),
         ('inec_ipc', repeat('d', 64), '{"period": "2026-11"}');
  perform public.legal_watch_scheduled_checks(date '2026-12-20');
  if not exists (select 1 from public.legal_change_detections where dedupe_key like 'expected:ipc_november:2026%') then
    raise exception 'evento esperado: el IPC de noviembre se cumplió con otra fuente o sin la inflación';
  end if;
  insert into public.legal_source_snapshots (source_id, content_sha256, extracted)
  values ('inec_ipc', repeat('e', 64), '{"period": "2026-11", "ipc_annual_pct": 1.05}');
  perform public.legal_watch_scheduled_checks(date '2026-12-21');
  if exists (select 1 from public.legal_change_detections
              where dedupe_key like 'expected:ipc_november:2026%' and status in ('new', 'triaged')) then
    raise exception 'evento esperado: con el IPC del INEC no se cerró';
  end if;
  -- Una foto con texto en el IPC no tumba la lectura de las fuentes.
  insert into public.legal_source_snapshots (source_id, content_sha256, extracted)
  values ('inec_ipc', repeat('f', 64), '{"period": "2026-10", "ipc_annual_pct": "1,05"}');
  if (public.legal_watch_sources()->'context'->'ipc'->>'2026-11')::numeric <> 1.05
     or public.legal_watch_sources()->'context'->'ipc' ? '2026-10' then
    raise exception 'fuentes: el IPC no se leyó bien o se coló el texto';
  end if;
  delete from public.legal_source_snapshots where content_sha256 in (repeat('c', 64), repeat('d', 64), repeat('e', 64),
                                                                      repeat('f', 64));

  -- 6) La salud de una fuente: un episodio, una alerta.
  update public.legal_sources set consecutive_failures = 0, last_item_count = 50, failing_since = null,
         shape_since = null where id = 'mtdh_media';
  for i in 1 .. 4 loop
    perform public.legal_watch_source_result(jsonb_build_object('source_id', 'mtdh_media', 'ok', false, 'error', 'HTTP 503'));
  end loop;
  select * into v_d from public.legal_change_detections where dedupe_key like 'broken:mtdh_media:%';
  if (select count(*) from public.legal_change_detections where dedupe_key like 'broken:mtdh_media:%') <> 1
     or v_d.seen_count <> 2 or v_d.evidence_excerpt <> 'HTTP 503' then
    raise exception 'salud: tres fallas no dieron una sola alerta (o la cuarta no se sumó): %', to_jsonb(v_d);
  end if;
  -- Vuelve (sin elementos: cambió de forma) y su alerta de caída se cierra.
  perform public.legal_watch_source_result(jsonb_build_object('source_id', 'mtdh_media', 'ok', true,
    'sha256', repeat('b', 64), 'item_ids', jsonb_build_array()));
  if (select consecutive_failures from public.legal_sources where id = 'mtdh_media') <> 0
     or (select status from public.legal_change_detections where id = v_d.id) <> 'dismissed'
     or not exists (select 1 from public.legal_change_detections where dedupe_key like 'shape:mtdh_media:%'
                       and status = 'new') then
    raise exception 'salud: volver no cerró la caída o pasar de 50 a 0 no avisó el cambio de forma';
  end if;
  -- Otra caída es otro episodio: avisa de nuevo.
  update public.legal_sources set failing_since = now() - interval '2 days' where id = 'mtdh_media';
  update public.legal_sources set consecutive_failures = 2 where id = 'mtdh_media';
  perform public.legal_watch_source_result(jsonb_build_object('source_id', 'mtdh_media', 'ok', false, 'error', 'HTTP 404'));
  if (select count(*) from public.legal_change_detections where dedupe_key like 'broken:mtdh_media:%' and status = 'new') <> 1 then
    raise exception 'salud: la segunda caída no avisó';
  end if;
  -- Vuelve con elementos: la alerta de forma se cierra.
  perform public.legal_watch_source_result(jsonb_build_object('source_id', 'mtdh_media', 'ok', true,
    'sha256', repeat('b', 64), 'item_ids', jsonb_build_array('1', '2')));
  if exists (select 1 from public.legal_change_detections where dedupe_key like 'shape:mtdh_media:%' and status = 'new')
     or (select shape_since from public.legal_sources where id = 'mtdh_media') is not null then
    raise exception 'salud: volver a traer elementos no cerró el cambio de forma';
  end if;
  -- Un documento que no se pudo leer da su alerta (solo de un host oficial).
  perform public.legal_watch_source_result(jsonb_build_object('source_id', 'ro_rss', 'ok', true,
    'sha256', repeat('9', 64), 'item_ids', jsonb_build_array('g1'), 'item_count', 3,
    'unreadable', jsonb_build_array(
      jsonb_build_object('url', 'https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/x', 'error', 'HTTP 503'),
      jsonb_build_object('url', 'https://evil.example.com/x.pdf', 'error', 'x'))));
  if (select count(*) from public.legal_change_detections where dedupe_key like 'unread:ro_rss:%' and severity = 'high') <> 1 then
    raise exception 'salud: el documento ilegible no dio su alerta (o se aceptó un host ajeno)';
  end if;

  -- 8) Lo que llega con el token.
  delete from public.legal_change_detections;
  v_r := public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(
           v_item || jsonb_build_object('evidence_url', 'https://evil.example.com/norma.pdf'),
           v_item || jsonb_build_object('norm_number', 'MTDH-2099-003', 'evidence_path', 'ro_rss/' || repeat('a', 64) || '.pdf'),
           v_item || jsonb_build_object('norm_number', 'MTDH-2099-004', 'sources', jsonb_build_array('no_existe')))));
  if v_r->'results'->0->>'outcome' is distinct from 'rejected' or v_r->'results'->2->>'outcome' is distinct from 'rejected'
     or (select evidence_path from public.legal_change_detections where norm_number = 'MTDH-2099-003') is not null then
    raise exception 'token: aceptó un enlace ajeno, una copia sin comprobar o una fuente inventada: %', v_r;
  end if;
  -- «Ya conocido» solo con una versión aprobada que empieza ese mismo día; lo que ya rige es crítico.
  v_r := public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(
           v_item || jsonb_build_object('norm_number', 'MTDH-2027-001', 'suggested_value', 482, 'target_year', 2027,
                                        'suggested_applies_from', '2027-01-01'),
           v_item || jsonb_build_object('norm_number', 'MTDH-2026-001', 'suggested_value', 482, 'target_year', 2026,
                                        'suggested_applies_from', '2026-01-01'))));
  if v_r->'results'->0->>'outcome' is distinct from 'created' or v_r->'results'->1->>'outcome' is distinct from 'known' then
    raise exception 'token: «ya conocido» con el SBU vigente de otro año: %', v_r;
  end if;
  v_r := public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(
           v_item || jsonb_build_object('norm_number', 'MTDH-2026-090', 'target_year', 2026, 'suggested_value', 490,
                                        'suggested_applies_from', to_char(v_today - 10, 'YYYY-MM-DD')))));
  if (select severity from public.legal_change_detections where norm_number = 'MTDH-2026-090') <> 'critical' then
    raise exception 'token: lo que ya rige no quedó crítico';
  end if;
  -- Marcar avisado pide un issue de GitHub y solo marca lo pendiente.
  v_det := (select id from public.legal_change_detections where norm_number = 'MTDH-2026-090');
  if public.legal_watch_mark_alerted(jsonb_build_object('ids', jsonb_build_array(v_det)))->>'error' is distinct from 'invalid_input'
     or (public.legal_watch_mark_alerted(jsonb_build_object('ids', jsonb_build_array(v_det),
           'issue_url', 'https://github.com/ojodelamo/repo/issues/7'))->>'marked')::int <> 1
     or (public.legal_watch_mark_alerted(jsonb_build_object('ids', jsonb_build_array(v_det),
           'issue_url', 'https://github.com/otro/repo/issues/8'))->>'marked')::int <> 0 then
    raise exception 'token: marcar avisado sin issue o dos veces';
  end if;

  -- 7) Pasar a borrador, solo el rol de plataforma.
  delete from public.legal_change_detections;
  perform public.legal_watch_scheduled_checks(date '2026-12-15');
  v_det := (select id from public.legal_change_detections where dedupe_key = 'gap:ir_basic_fraction:EC:2027-01-01');
  insert into auth.users (id, email) values (v_dev, 'dev-' || v_dev || '@ci.test');
  perform pg_temp.as_user(v_dev);
  if public.platform_param_draft(jsonb_build_object('key', 'ir_basic_fraction', 'value', 12345,
       'applies_from', '2027-01-01', 'legal_basis', 'Prueba', 'detection_id', v_det))->>'error' is distinct from 'forbidden' then
    raise exception 'borrador: alguien sin el rol de plataforma convirtió una detección';
  end if;
  insert into public.platform_admins (user_id) values (v_dev);
  if public.platform_param_draft(jsonb_build_object('key', 'ir_basic_fraction', 'value', 12345,
       'applies_from', '2027-01-01', 'legal_basis', 'Prueba', 'detection_id', v_det,
       'evidence_excerpt', 'sin el valor'))->>'error' is distinct from 'evidence_required'
     or public.platform_param_draft(jsonb_build_object('key', 'ir_basic_fraction', 'value', 123,
       'applies_from', '2027-01-01', 'legal_basis', 'Prueba', 'detection_id', v_det,
       'evidence_excerpt', 'la fracción básica es USD 12.345'))->>'error' is distinct from 'evidence_required'
     or public.platform_param_draft(jsonb_build_object('key', 'ir_basic_fraction', 'value', 12.345,
       'applies_from', '2027-01-01', 'legal_basis', 'Prueba', 'detection_id', v_det,
       'evidence_excerpt', 'la fracción básica es USD 12.345'))->>'error' is distinct from 'invalid_input'
     or public.platform_param_draft(jsonb_build_object('key', 'ir_basic_fraction', 'value', 12345,
       'applies_from', '2027-01-01', 'legal_basis', 'Prueba', 'detection_id', v_det, 'provisional', 'tal vez',
       'evidence_excerpt', 'la fracción básica es USD 12.345'))->>'error' is distinct from 'invalid_input' then
    raise exception 'borrador: aceptó un valor que no está entero en la evidencia, un monto con tres decimales o un «provisional» raro';
  end if;
  if public.platform_param_draft(jsonb_build_object('key', 'sbu', 'value', 12345, 'applies_from', '2027-01-01',
       'legal_basis', 'Prueba', 'detection_id', v_det, 'evidence_excerpt', '12345'))->>'error' is distinct from 'invalid_input' then
    raise exception 'borrador: aceptó una clave que la detección no señala';
  end if;
  v_r := public.platform_param_draft(jsonb_build_object('key', 'ir_basic_fraction', 'value', 12345,
           'applies_from', '2027-01-01', 'legal_basis', 'Prueba', 'detection_id', v_det,
           'evidence_excerpt', 'la fracción básica es USD 12.345'));
  v_ver := (v_r->>'id')::uuid;
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.legal_change_detections where id = v_det) <> 'converted'
     or (select detection_id from public.legal_parameter_versions where id = v_ver) <> v_det then
    raise exception 'borrador: no quedó ligado a su detección: %', v_r;
  end if;
  if public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'dismiss', 'note', 'ya no'))->>'error'
       is distinct from 'invalid_state' then
    raise exception 'decidir: se cambió una detección convertida';
  end if;
  -- Rechazar el borrador la devuelve a revisada (y el evento puede volver a
  -- avisar). La lectura va en otra sentencia: una sola no ve lo que escribe
  -- la función que llama.
  v_r := public.platform_param_decide(jsonb_build_object('id', v_ver, 'approve', false, 'note', 'mal tecleado'));
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.legal_change_detections where id = v_det) <> 'triaged' then
    raise exception 'rechazar: la detección siguió convertida: %', v_r;
  end if;
  if public.platform_param_decide(jsonb_build_object('id', v_ver, 'approve', 'si'))->>'error' is distinct from 'invalid_input' then
    raise exception 'decidir parámetro: aceptó un «approve» que no es sí o no';
  end if;
  -- Una detección de dos claves queda revisada hasta que las dos tienen su borrador.
  v_r := public.legal_watch_record(jsonb_build_object('items', jsonb_build_array(jsonb_build_object(
           'kind', 'new_norm', 'severity', 'high', 'topic', 'iess', 'title', 'Tasas del IESS', 'norm_number', 'CD-9999',
           'suspected_keys', jsonb_build_array('iess_personal_pct', 'iess_employer_pct'), 'rule_id', 'iess_tasas',
           'suggested_applies_from', '2099-01-01'))));
  v_det := (v_r->'results'->0->>'id')::uuid;
  perform public.platform_param_draft(jsonb_build_object('key', 'iess_personal_pct', 'value', 9.95,
    'applies_from', '2099-01-01', 'legal_basis', 'CD-9999', 'detection_id', v_det, 'evidence_excerpt', 'personal 9,95 %'));
  if (select status from public.legal_change_detections where id = v_det) <> 'triaged' then
    raise exception 'dos claves: la detección se cerró con el primer borrador';
  end if;
  perform public.platform_param_draft(jsonb_build_object('key', 'iess_employer_pct', 'value', 11.65,
    'applies_from', '2099-01-01', 'legal_basis', 'CD-9999', 'detection_id', v_det, 'evidence_excerpt', 'patronal 11,65 %'));
  if (select status from public.legal_change_detections where id = v_det) <> 'converted' then
    raise exception 'dos claves: con los dos borradores no quedó convertida';
  end if;
  -- Aprobar un cambio grande frente a la versión anterior, aunque ya haya terminado, pide confirmarlo.
  insert into public.legal_parameter_versions (key, scope, value, applies_from, applies_to, legal_basis, status)
  values ('family_basket', 'EC-insular', '800', date '2098-01-01', date '2098-12-31', 'Prueba del vigilante (2098)', 'approved');
  v_r := public.platform_param_draft(jsonb_build_object('key', 'family_basket', 'scope', 'EC-insular', 'value', 1800,
           'applies_from', '2099-01-01', 'legal_basis', 'Prueba del vigilante (2099)', 'evidence_excerpt', 'US$ 1.800,00'));
  if public.platform_param_decide(jsonb_build_object('id', (v_r->>'id')::uuid, 'approve', true))->>'error'
       is distinct from 'needs_confirmation' then
    raise exception 'aprobar: un cambio del 125 %% frente al año anterior no pidió confirmación';
  end if;

  -- 9) Decidir: transiciones y estado esperado.
  v_det := (select id from public.legal_change_detections where dedupe_key = 'gap:ir_table:EC:2027-01-01');
  update public.legal_change_detections set alerted_at = now() where id = v_det;
  if public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'reopen'))->>'error' is distinct from 'invalid_state'
     or public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'triage',
          'expected_status', 'dismissed'))->>'error' is distinct from 'invalid_state'
     or public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'dismiss'))->>'error' is distinct from 'invalid_input'
     or public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'dismiss', 'note', 'prueba de nota',
          'expected_status', 'new'))->>'ok' is distinct from 'true'
     or public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'triage'))->>'error' is distinct from 'invalid_state'
     or public.platform_detection_decide(jsonb_build_object('id', v_det, 'action', 'reopen'))->>'ok' is distinct from 'true' then
    raise exception 'decidir: transición inválida aceptada';
  end if;
  if (select alerted_at from public.legal_change_detections where id = v_det) is not null
     or (select status from public.legal_change_detections where id = v_det) <> 'new' then
    raise exception 'decidir: reabrir no vuelve a avisar';
  end if;
  delete from public.legal_parameter_versions where legal_basis in ('Prueba', 'CD-9999', 'Prueba del vigilante (2098)',
                                                                     'Prueba del vigilante (2099)');

  -- 10) Las corridas y los chequeos no tocan las versiones de G07.
  if (select count(*) from public.legal_parameter_versions) <> v_versions
     or (select string_agg(id::text || status, ',' order by id) from public.legal_parameter_versions) <> v_status then
    raise exception 'el vigilante cambió las versiones de los parámetros legales';
  end if;
  raise notice 'G08 vigilante normativo: OK';
end $$;
rollback;
