-- =====================================================================
-- Vigilante normativo (G08) · lo que deja la corrida con los archivos de
-- prueba (CI, después de correr scripts/vigilante.mjs --fixture tres veces
-- con --hoy 2098-12-20; la tercera con --forzar). Se llama con -v sha=<la
-- huella de tests/fixtures/vigilante/registro-oficial-prueba.pdf>.
--
-- docs/21 G08, «terminado cuando»: con un Registro Oficial de prueba, el
-- vigilante crea la detección correcta y no la duplica al correr dos veces;
-- una fuente caída crea su alerta. Y lo de la revisión: los señuelos (una
-- multa y una tasa en SBU) no crean nada; una edición cuyo PDF no baja se
-- reintenta y, a la tercera, se avisa como documento ilegible.
-- =====================================================================
\set ON_ERROR_STOP on

select set_config('vigilante.sha', :'sha', false);

do $$
declare
  v_d   public.legal_change_detections%rowtype;
  v_sha text := current_setting('vigilante.sha');
begin
  select * into v_d from public.legal_change_detections where dedupe_key = 'norm:MTDH-2099-001:sbu_fija:2099';
  if (select count(*) from public.legal_change_detections where norm_number = 'MTDH-2099-001') <> 1
     or v_d.kind <> 'new_norm' or v_d.topic <> 'sbu' or v_d.suspected_keys <> array['sbu']
     or (v_d.suggested_value #>> '{}')::numeric <> 999 or v_d.suggested_applies_from <> date '2099-01-01'
     or v_d.evidence_page <> 2 or v_d.evidence_sha256 <> v_sha or (v_d.current_value #>> '{}')::numeric <> 482
     or v_d.suggested_key <> 'sbu' then
    raise exception 'vigilante: la detección del SBU de prueba no es la esperada: %', to_jsonb(v_d);
  end if;
  -- La segunda corrida no la repitió; la tercera (--forzar) sumó una vista.
  if v_d.seen_count <> 2 then
    raise exception 'vigilante: se vio % veces (esperaba 2: una normal y otra forzada)', v_d.seen_count;
  end if;
  -- La copia privada del PDF quedó guardada y ligada.
  if v_d.evidence_path is distinct from 'ro_rss/' || v_sha || '.pdf'
     or not exists (select 1 from storage.objects where bucket_id = 'legal-evidence' and name = v_d.evidence_path) then
    raise exception 'vigilante: la copia del PDF no quedó en legal-evidence: %', v_d.evidence_path;
  end if;
  -- Los señuelos de la página 3 (una multa en salarios básicos y una tasa en
  -- SBU «para el año 2099») no crearon nada.
  if exists (select 1 from public.legal_change_detections
              where topic = 'sbu' and dedupe_key <> 'norm:MTDH-2099-001:sbu_fija:2099') then
    raise exception 'vigilante: un señuelo de la página 3 creó una detección del SBU';
  end if;
  -- La edición cuyo PDF responde 503: se reintentó y, a la tercera, se avisa.
  if (select count(*) from public.legal_change_detections
       where dedupe_key like 'unread:ro_rss:%' and kind = 'source_broken' and severity = 'high') <> 1 then
    raise exception 'vigilante: la edición del Registro Oficial que no se pudo leer no dio su alerta';
  end if;
  -- La fuente que responde 503 tres veces: una sola alerta (de ese episodio).
  if (select count(*) from public.legal_change_detections where dedupe_key like 'broken:mtdh_media:%') <> 1
     or (select consecutive_failures from public.legal_sources where id = 'mtdh_media') < 3 then
    raise exception 'vigilante: la fuente caída no dio su alerta';
  end if;
  -- El IPC de noviembre que leyó del boletín.
  if not exists (select 1 from public.legal_source_snapshots
                  where source_id = 'inec_ipc' and extracted->>'period' = '2098-11'
                    and (extracted->>'ipc_annual_pct')::numeric = 1.05) then
    raise exception 'vigilante: no guardó el IPC de noviembre del boletín de prueba';
  end if;
  raise notice 'G08 corrida con los archivos de prueba: OK';
end $$;

-- Lo que dejó la prueba se borra (la base de la CI sigue con la suite).
delete from public.legal_change_detections;
delete from public.legal_source_snapshots;
update public.legal_sources set last_run_at = null, last_ok_at = null, last_hash = null, last_item_count = null,
       consecutive_failures = 0, last_error = null, failing_since = null, shape_since = null;
