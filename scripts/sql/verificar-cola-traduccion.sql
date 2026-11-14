-- =====================================================================
-- La cola de traducción en el servidor (B7.1, migración 20261025010000) ·
-- pruebas como postgres (CI y npm run ci:local, docs/20). Cada bloque va en
-- una transacción que se deshace.
--
-- 1) Las formas: is_translations v2 admite cifras en el campo (variant_title,
--    opt_<clave>) y sigue rechazando lo raro; la huella y el recorte son los
--    del panel; los ajustes nuevos se validan.
-- 2) Encolar: con browser_free no hay cola (solo translation_pending); con
--    «ai» un plato nuevo por la API encola sus textos, el precio no, una
--    sesión sin claims no, el mismo español dos veces deja un trabajo, lo
--    manual no se encola, el nombre solo con «nombre común», cada opción y
--    el título de las opciones sí, los ingredientes y las categorías sí, y
--    un plato archivado suelta lo suyo.
-- 3) Tomar y aplicar: translation_apply escribe los seis idiomas con la
--    huella del español y desmarca el plato; con el español cambiado salta;
--    no pisa lo manual; lo que no llegó o es demasiado largo queda «no se
--    pudo»; source_lang = en deja el español en la columna y el original en
--    translations.en como manual (con su fila en la bitácora); lo mismo con
--    un ingrediente; una respuesta mala vuelve a la cola y al tercer intento
--    falla; count_attempt = false no gasta el intento; lo trabado vuelve; lo
--    borrado se salta.
-- 4) Quién: anon y authenticated no tocan la cola ni sus funciones (42501);
--    el estado y el reintento son solo del dueño.
-- 5) El despertador: jobs_dispatch('translate') no llama con browser_free,
--    sin trabajos o con el tope lleno; con «ai» y trabajos, sí. ai_reserve
--    frena «translate» por su tope antes que por el semanal.
-- 6) Encender y apagar: al pasar a «ai» se encola lo que falta de los
--    platos y los ingredientes; al volver a browser_free la cola se vacía y
--    el plato queda pendiente para el panel. La tarea está en el catálogo.
-- 7) La revisión adversaria de la base (20261025020000, F-113 a F-119): el
--    paso del tope en minúsculas y el de su reserva; otro idioma no se
--    pierde; la categoría llena lo que falta y, renombrada por el dueño con
--    su rol, suelta los nombres viejos; apagar la IA a mitad de la tanda no
--    desmarca; el combo hasta 600; lo archivado no se traduce; la forma la
--    cuida el CHECK.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
$$;
create or replace function pg_temp.no_claims() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'b71-admin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- El motor; con «ai», lo que ya había en la base sale de la cola para que
-- cada bloque mire solo lo suyo.
create or replace function pg_temp.engine(p text) returns void language plpgsql as $$
begin
  insert into public.app_settings (key, value) values ('translation_engine', to_jsonb(p))
  on conflict (key) do update set value = excluded.value;
  update public.translation_jobs set status = 'skipped' where status in ('pending', 'running', 'failed');
end $$;
create or replace function pg_temp.dish(p_name text, p_desc text)
returns uuid language plpgsql as $$
declare v_id uuid;
begin
  insert into public.menu_items (name, category, price, description, is_active, sort_order)
  values (p_name, (select key from public.menu_categories order by key limit 1), 5.00, p_desc, false, 997)
  returning id into v_id;
  return v_id;
end $$;
create or replace function pg_temp.njobs(p_id text, p_field text default null, p_status text default null)
returns int language sql as $$
  select count(*)::int from public.translation_jobs
   where entity_id = p_id and (p_field is null or field = p_field) and (p_status is null or status = p_status);
$$;
create or replace function pg_temp.job(p_id text, p_field text) returns uuid language sql as $$
  select id from public.translation_jobs
   where entity_id = p_id and field = p_field and status in ('pending', 'running')
   order by created_at desc limit 1;
$$;
-- Lo que traduciría la IA: «<idioma>: <texto>».
create or replace function pg_temp.texts(p text) returns jsonb language sql as $$
  select jsonb_object_agg(l, l || ': ' || p) from unnest(array['en', 'fr', 'it', 'de', 'pt', 'zh']) l;
$$;
create or replace function pg_temp.apply_one(p_job uuid, p_lang text, p_spanish text, p_texts jsonb)
returns jsonb language sql as $$
  select public.translation_apply(jsonb_build_object('items', jsonb_build_array(jsonb_strip_nulls(
    jsonb_build_object('job_id', p_job, 'source_lang', p_lang, 'spanish', p_spanish, 'translations', p_texts)))));
$$;

-- ---------------------------------------------------------------------
-- 1) Las formas
-- ---------------------------------------------------------------------
begin;
do $$
begin
  if not public.is_translations('{"en": {"variant_title": "Size", "opt_v2": "Large", "opt_1a2b3c4d": "Fries", "name": "x"}}'::jsonb)
     or not public.is_translations('{"en": {"_legacy": "x"}, "zh-Hans": {"description": "y"}}'::jsonb) then
    raise exception 'FALLA §1: is_translations debió aceptar variant_title, opt_<clave> y lo de antes';
  end if;
  if public.is_translations('{"en": {"Opt": "x"}}'::jsonb)
     or public.is_translations('{"en": {"opt-v2": "x"}}'::jsonb)
     or public.is_translations('{"en": {"1abc": "x"}}'::jsonb)
     or public.is_translations(jsonb_build_object('en', jsonb_build_object(repeat('a', 41), 'x')))
     or public.is_translations('{"en": {"name": 5}}'::jsonb) then
    raise exception 'FALLA §1: is_translations debió rechazar mayúsculas, guiones, una cifra al inicio, 41 letras o un número';
  end if;
  -- La huella es la del panel (sourceFingerprint) y el recorte el de trim().
  if public.translation_fingerprint('') <> '811c9dc5'
     or public.translation_fingerprint('Cordero con piña') <> '73792931'
     or public.translation_fingerprint('中文菜单') <> '02f6d655'
     or public.translation_clean(E'  Hola ') <> 'Hola'
     or public.translation_clean(E'\u0085Hola') <> E'\u0085Hola' then
    raise exception 'FALLA §1: la huella o el recorte no son los del panel';
  end if;
  if public.translation_option_field('v2') <> 'opt_v2'
     or public.translation_option_field('papas-fritas') <> 'opt_' || public.translation_fingerprint('papas-fritas') then
    raise exception 'FALLA §1: el campo de una opción';
  end if;
  if public.validate_app_setting('translation_engine', '"ai"') is not null
     or public.validate_app_setting('translation_engine', '"browser_free"') is not null
     or public.validate_app_setting('translation_engine', '"gpt"') is null
     or public.validate_app_setting('translation_engine', 'true') is null
     or public.validate_app_setting('ai_translation_monthly_cap_usd', '0.5') is not null
     or public.validate_app_setting('ai_translation_monthly_cap_usd', '0') is not null
     or public.validate_app_setting('ai_translation_monthly_cap_usd', '0.51') is null
     or public.validate_app_setting('ai_translation_monthly_cap_usd', '"0.3"') is null then
    raise exception 'FALLA §1: los ajustes de la traducción no se validan bien';
  end if;
  if public.translation_engine() <> 'browser_free' or public.ai_translation_cap() <> 0.5 then
    raise exception 'FALLA §1: sin fila, el motor es browser_free y el tope 0,50 (%, %)',
      public.translation_engine(), public.ai_translation_cap();
  end if;
  raise notice 'OK §1: is_translations v2, la huella y el recorte del panel, los ajustes nuevos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) Encolar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_seed  uuid;
  v_text  text;
  v_r     jsonb;
  v_comp  uuid;
  v_cat   text := 'prueba_cola';
begin
  -- browser_free (el de fábrica): sin cola; el plato queda pendiente para el panel.
  perform pg_temp.as_user(v_admin);
  v_dish := pg_temp.dish('CI-B7 navegador', 'Cordero con piña');
  if pg_temp.njobs(v_dish::text) <> 0 or not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'FALLA §2a: con browser_free no hay cola y el plato queda pendiente';
  end if;

  perform pg_temp.engine('ai');
  -- Un plato nuevo por la API: un trabajo por texto, y queda pendiente.
  v_dish := pg_temp.dish('CI-B7 cola', 'Seco de chivo con maduro');
  if pg_temp.njobs(v_dish::text, 'description', 'pending') <> 1 or pg_temp.njobs(v_dish::text) <> 1
     or not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'FALLA §2b: un plato nuevo encola su descripción (y nada más): %',
      (select jsonb_agg(to_jsonb(j)) from public.translation_jobs j where entity_id = v_dish::text);
  end if;
  -- El precio no; el editor que manda todo el plato sin cambiar el español, tampoco.
  update public.menu_items set price = 7 where id = v_dish;
  update public.menu_items set name = 'CI-B7 cola', description = 'Seco de chivo con maduro', price = 8 where id = v_dish;
  if pg_temp.njobs(v_dish::text) <> 1 then
    raise exception 'FALLA §2c: cambiar el precio o reescribir el mismo español no encola';
  end if;
  -- El mismo español dos veces: un trabajo; otro español deja de lado el viejo.
  update public.menu_items set description = '  Seco de chivo con maduro ' where id = v_dish;
  if pg_temp.njobs(v_dish::text, 'description') <> 1 then
    raise exception 'FALLA §2d: el mismo español (con espacios) debió dejar un solo trabajo';
  end if;
  update public.menu_items set description = 'Seco de chivo con arroz' where id = v_dish;
  if pg_temp.njobs(v_dish::text, 'description', 'pending') <> 1 or pg_temp.njobs(v_dish::text, 'description', 'skipped') <> 1 then
    raise exception 'FALLA §2d: el español nuevo deja un trabajo y el viejo queda de lado';
  end if;
  -- Sin claims (la semilla, un script directo): nada.
  perform pg_temp.no_claims();
  update public.menu_items set description = 'Seco de chivo (semilla)' where id = v_dish;
  v_seed := pg_temp.dish('CI-B7 semilla', 'Con descripción');
  if pg_temp.njobs(v_seed::text) <> 0 or pg_temp.njobs(v_dish::text, 'description', 'pending') <> 1 then
    raise exception 'FALLA §2e: una sesión sin claims no encola';
  end if;
  perform pg_temp.as_user(v_admin);
  -- Lo manual en los seis idiomas no se encola.
  v_dish := pg_temp.dish('CI-B7 manual', null);
  update public.menu_items
     set translations = (select jsonb_object_agg(l, jsonb_build_object('description', 'propio ' || l))
                           from unnest(array['en', 'fr', 'it', 'de', 'pt', 'zh']) l),
         translations_auto = (select jsonb_object_agg(l, '{"description": "manual"}'::jsonb)
                                from unnest(array['en', 'fr', 'it', 'de', 'pt', 'zh']) l),
         description = 'Locro de papa'
   where id = v_dish;
  if pg_temp.njobs(v_dish::text) <> 0 or (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'FALLA §2f: lo corregido a mano en los seis idiomas no se encola';
  end if;
  -- Vaciar una manual la devuelve al traductor.
  update public.menu_items
     set translations = translations #- '{fr,description}', translations_auto = translations_auto #- '{fr,description}'
   where id = v_dish;
  if pg_temp.njobs(v_dish::text, 'description', 'pending') <> 1 then
    raise exception 'FALLA §2f: una traducción manual vaciada vuelve a la cola';
  end if;
  -- El nombre solo con «nombre común»; las opciones y su título, siempre.
  v_dish := pg_temp.dish('CI-B7 limonada', null);
  if pg_temp.njobs(v_dish::text, 'name') <> 0 then
    raise exception 'FALLA §2g: el nombre propio no se traduce';
  end if;
  update public.menu_items set translate_name = true where id = v_dish;
  if pg_temp.njobs(v_dish::text, 'name', 'pending') <> 1 then
    raise exception 'FALLA §2g: con «nombre común» se encola el nombre';
  end if;
  update public.menu_items
     set price = null, variant_title = 'Tamaño',
         variants = '[{"key": "v1", "label": "Vaso", "price": 1}, {"key": "papas-fritas", "label": "Jarra con papas", "price": 3}]'::jsonb
   where id = v_dish;
  if pg_temp.njobs(v_dish::text, 'variant_title', 'pending') <> 1
     or pg_temp.njobs(v_dish::text, 'opt_v1', 'pending') <> 1
     or pg_temp.njobs(v_dish::text, 'opt_' || public.translation_fingerprint('papas-fritas'), 'pending') <> 1 then
    raise exception 'FALLA §2h: el título y cada opción se encolan: %',
      (select jsonb_agg(field || ':' || status) from public.translation_jobs where entity_id = v_dish::text);
  end if;
  -- Quitar una opción suelta su trabajo.
  update public.menu_items set variants = '[{"key": "v1", "label": "Vaso", "price": 1}]'::jsonb where id = v_dish;
  if pg_temp.njobs(v_dish::text, 'opt_' || public.translation_fingerprint('papas-fritas'), 'pending') <> 0 then
    raise exception 'FALLA §2h: la opción quitada no debe seguir en la cola';
  end if;
  -- Un ingrediente nuevo se encola; uno con sus seis idiomas, no.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish, 'components', jsonb_build_array(
    jsonb_build_object('name', 'Hierbabuena'),
    jsonb_build_object('name', 'Hielo', 'translations',
      (select jsonb_object_agg(l, jsonb_build_object('name', 'hielo ' || l)) from unnest(array['en', 'fr', 'it', 'de', 'pt', 'zh']) l)))));
  if v_r->>'ok' is distinct from 'true' then
    raise exception 'FALLA §2i: guardar los ingredientes: %', v_r;
  end if;
  v_comp := (v_r->'ids'->>0)::uuid;
  if pg_temp.njobs(v_comp::text, 'name', 'pending') <> 1 or pg_temp.njobs((v_r->'ids'->>1)) <> 0 then
    raise exception 'FALLA §2i: el ingrediente sin traducir se encola y el traducido no';
  end if;
  -- Una categoría nueva y una renombrada.
  insert into public.menu_categories (key, label, sort_order) values (v_cat, 'Bebidas de la casa', 99);
  if pg_temp.njobs(v_cat, 'name', 'pending') <> 1 then
    raise exception 'FALLA §2j: una categoría nueva se encola';
  end if;
  update public.menu_categories
     set translations = (select jsonb_object_agg(l, jsonb_build_object('name', 'drinks ' || l)) from unnest(array['en', 'fr', 'it', 'de', 'pt', 'zh']) l)
   where key = v_cat;
  if pg_temp.njobs(v_cat, 'name', 'pending') <> 0 then
    raise exception 'FALLA §2j: con sus seis idiomas, la categoría sale de la cola';
  end if;
  update public.menu_categories set label = 'Jugos de la casa' where key = v_cat;
  if pg_temp.njobs(v_cat, 'name', 'pending') <> 1 then
    raise exception 'FALLA §2j: renombrar la categoría la encola (lo de antes era del nombre viejo)';
  end if;
  -- Un plato archivado suelta lo suyo.
  update public.menu_items set archived_at = now(), is_active = false where id = v_dish;
  if pg_temp.njobs(v_dish::text, null, 'pending') <> 0 then
    raise exception 'FALLA §2k: un plato archivado no gasta en traducirse';
  end if;
  raise notice 'OK §2: browser_free sin cola; con «ai» se encola lo que cambió (no el precio, ni sin claims, ni lo manual, ni dos veces), el nombre común, las opciones, los ingredientes y las categorías';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Tomar y aplicar
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_job   uuid;
  v_r     jsonb;
  v_claim jsonb;
  v_comp  uuid;
  v_fp    text;
  v_n     int;
begin
  perform pg_temp.as_user(v_admin);
  perform pg_temp.engine('ai');
  v_dish := pg_temp.dish('CI-B7 aplicar', 'Fritada con mote');
  update public.menu_items
     set translations = '{"de": {"description": "Von Hand"}}'::jsonb,
         translations_auto = '{"de": {"description": "manual"}}'::jsonb
   where id = v_dish;
  -- Tomar: queda «running» con un intento y va con el nombre del plato.
  v_claim := public.translation_jobs_claim(40);
  if jsonb_array_length(v_claim->'jobs') <> 1 or v_claim->'jobs'->0->>'dish' <> 'CI-B7 aplicar'
     or v_claim->'jobs'->0->>'text' <> 'Fritada con mote' then
    raise exception 'FALLA §3a: tomar devuelve el trabajo con su texto y su plato: %', v_claim;
  end if;
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  if (select status || attempts from public.translation_jobs where id = v_job) <> 'running1' then
    raise exception 'FALLA §3a: el trabajo tomado queda running con un intento';
  end if;
  -- Aplicar: los cinco idiomas con la huella del español; el alemán manual queda.
  v_r := pg_temp.apply_one(v_job, 'es', null, pg_temp.texts('Fritada con mote'));
  v_fp := public.translation_fingerprint('Fritada con mote');
  if v_r->>'done' <> '1'
     or (select translations->'en'->>'description' from public.menu_items where id = v_dish) <> 'en: Fritada con mote'
     or (select translations->'zh'->>'description' from public.menu_items where id = v_dish) <> 'zh: Fritada con mote'
     or (select translations->'de'->>'description' from public.menu_items where id = v_dish) <> 'Von Hand'
     or (select translations_auto->'de'->>'description' from public.menu_items where id = v_dish) <> 'manual'
     or (select translations_auto->'fr'->>'description' from public.menu_items where id = v_dish) <> v_fp
     or (select translation_pending from public.menu_items where id = v_dish)
     or (select status || coalesce(source_lang, '-') from public.translation_jobs where id = v_job) <> 'donees' then
    raise exception 'FALLA §3b: aplicar escribe los idiomas con la huella, no pisa lo manual y desmarca el plato: % / %',
      v_r, (select to_jsonb(m) - 'variants' from public.menu_items m where id = v_dish);
  end if;
  -- Lo que escribe translation_apply no vuelve a encolar.
  if pg_temp.njobs(v_dish::text, null, 'pending') <> 0 then
    raise exception 'FALLA §3b: aplicar no debe encolar de nuevo';
  end if;
  -- Aplicar otra vez el mismo trabajo (ya no está running): se ignora.
  v_r := pg_temp.apply_one(v_job, 'es', null, pg_temp.texts('otra cosa'));
  if v_r->'results'->0->>'status' <> 'ignored'
     or (select translations->'en'->>'description' from public.menu_items where id = v_dish) <> 'en: Fritada con mote' then
    raise exception 'FALLA §3c: un trabajo que no está running se ignora: %', v_r;
  end if;
  -- El español cambió después de tomarlo: se salta y el nuevo queda en la cola.
  update public.menu_items set description = 'Fritada con mote y tostado' where id = v_dish;
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  update public.menu_items set description = 'Fritada con mote, tostado y maduro' where id = v_dish;
  v_r := pg_temp.apply_one(v_job, 'es', null, pg_temp.texts('Fritada con mote y tostado'));
  if v_r->>'skipped' <> '1' or (select status from public.translation_jobs where id = v_job) <> 'skipped'
     or (select translations->'en'->>'description' from public.menu_items where id = v_dish) <> 'en: Fritada con mote'
     or pg_temp.njobs(v_dish::text, 'description', 'pending') <> 1
     or not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'FALLA §3d: con el español cambiado no se escribe y el plato sigue pendiente: %', v_r;
  end if;
  -- Lo que no llegó o es demasiado largo queda «no se pudo» (la huella sin texto).
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'es', null,
    pg_temp.texts('Fritada con mote, tostado y maduro') - 'it' || jsonb_build_object('pt', repeat('x', 200)));
  v_fp := public.translation_fingerprint('Fritada con mote, tostado y maduro');
  if v_r->>'done' <> '1'
     or (select translations->'it' ? 'description' from public.menu_items where id = v_dish)
     or (select translations->'pt' ? 'description' from public.menu_items where id = v_dish)
     or (select translations_auto->'it'->>'description' from public.menu_items where id = v_dish) <> v_fp
     or (select translations_auto->'pt'->>'description' from public.menu_items where id = v_dish) <> v_fp
     or public.translation_field_state('Fritada con mote, tostado y maduro',
          (select translations->'it'->>'description' from public.menu_items where id = v_dish),
          (select translations_auto->'it'->>'description' from public.menu_items where id = v_dish)) <> 'failed' then
    raise exception 'FALLA §3e: lo que falta o es 3 veces más largo queda «no se pudo»: %',
      (select translations from public.menu_items where id = v_dish);
  end if;

  -- B7.3: escrito en inglés. El español queda en la columna; el inglés, como manual.
  v_dish := pg_temp.dish('CI-B7 inglés', 'Lamb stew with pineapple');
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'en', 'Estofado de cordero con piña', pg_temp.texts('Estofado de cordero con piña'));
  if v_r->>'done' <> '1'
     or (select description from public.menu_items where id = v_dish) <> 'Estofado de cordero con piña'
     or (select translations->'en'->>'description' from public.menu_items where id = v_dish) <> 'Lamb stew with pineapple'
     or (select translations_auto->'en'->>'description' from public.menu_items where id = v_dish) <> 'manual'
     or (select translations->'fr'->>'description' from public.menu_items where id = v_dish) <> 'fr: Estofado de cordero con piña'
     or (select translations_auto->'fr'->>'description' from public.menu_items where id = v_dish)
        <> public.translation_fingerprint('Estofado de cordero con piña')
     or (select source_lang from public.translation_jobs where id = v_job) <> 'en'
     or pg_temp.njobs(v_dish::text, null, 'pending') <> 0
     or not exists (select 1 from public.audit_log where action = 'menu_items.translation_normalized'
                     and target_id = v_dish::text and detail->>'from' = 'en') then
    raise exception 'FALLA §3f: lo escrito en inglés pasa a español y el inglés queda como manual: % / %',
      v_r, (select translations from public.menu_items where id = v_dish);
  end if;
  -- Un ingrediente en inglés también.
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish,
    'components', jsonb_build_array(jsonb_build_object('name', 'Pineapple'))));
  v_comp := (v_r->'ids'->>0)::uuid;
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'en', 'Piña', pg_temp.texts('Piña'));
  if (select name from public.menu_item_components where id = v_comp) <> 'Piña'
     or (select translations->'en'->>'name' from public.menu_item_components where id = v_comp) <> 'Pineapple'
     or (select translations->'it'->>'name' from public.menu_item_components where id = v_comp) <> 'it: Piña' then
    raise exception 'FALLA §3g: el ingrediente en inglés pasa a español: %',
      (select to_jsonb(c) from public.menu_item_components c where id = v_comp);
  end if;

  -- Una respuesta mala vuelve a la cola; al tercer intento, «failed».
  v_dish := pg_temp.dish('CI-B7 falla', 'Hornado con llapingachos');
  for v_n in 1 .. 3 loop
    v_claim := public.translation_jobs_claim(40);
    v_job := (v_claim->'jobs'->0->>'id')::uuid;
    v_r := public.translation_apply(jsonb_build_object('items', jsonb_build_array(
      jsonb_build_object('job_id', v_job, 'translations', '["no es un objeto"]'::jsonb))));
    if v_r->>'failed' <> '1' then
      raise exception 'FALLA §3h: una respuesta mala cuenta como falla: %', v_r;
    end if;
  end loop;
  if (select status || attempts from public.translation_jobs where id = v_job) <> 'failed3'
     or (select last_error from public.translation_jobs where id = v_job) not like '%forma%' then
    raise exception 'FALLA §3h: al tercer intento queda failed con su motivo: %',
      (select to_jsonb(j) from public.translation_jobs j where id = v_job);
  end if;
  -- El tope o la clave que falta: vuelve sin gastar el intento.
  v_dish := pg_temp.dish('CI-B7 tope', 'Caldo de patas');
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := public.translation_job_fail(jsonb_build_object('job_ids', jsonb_build_array(v_job),
    'error', 'Se pasaría el tope', 'count_attempt', false));
  if v_r->>'updated' <> '1' or (select status || attempts from public.translation_jobs where id = v_job) <> 'pending0' then
    raise exception 'FALLA §3i: count_attempt=false devuelve el trabajo sin gastar el intento: %',
      (select to_jsonb(j) from public.translation_jobs j where id = v_job);
  end if;
  if public.translation_job_fail('{"job_ids": ["x"]}'::jsonb)->>'error' <> 'invalid_input'
     or public.translation_job_fail('{"job_ids": []}'::jsonb)->>'error' <> 'invalid_input'
     or public.translation_apply('{"items": {}}'::jsonb)->>'error' <> 'invalid_input' then
    raise exception 'FALLA §3i: lo mal formado responde invalid_input';
  end if;
  -- Lo trabado más de 15 minutos vuelve; lo de algo borrado se salta.
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  update public.translation_jobs set updated_at = now() - interval '20 minutes' where id = v_job;
  v_claim := public.translation_jobs_claim(40);
  if (v_claim->'jobs'->0->>'id')::uuid is distinct from v_job
     or (select attempts from public.translation_jobs where id = v_job) <> 2 then
    raise exception 'FALLA §3j: lo trabado vuelve a tomarse: %', v_claim;
  end if;
  v_r := public.translation_job_fail(jsonb_build_object('job_ids', jsonb_build_array(v_job), 'count_attempt', false));
  delete from public.menu_items where id = v_dish;
  v_claim := public.translation_jobs_claim(40);
  if jsonb_array_length(v_claim->'jobs') <> 0 or (select status from public.translation_jobs where id = v_job) <> 'skipped' then
    raise exception 'FALLA §3j: el trabajo de un plato borrado se salta: %', v_claim;
  end if;
  raise notice 'OK §3: aplicar escribe con la huella, no pisa lo manual, salta lo viejo, pasa a español lo escrito en otro idioma, reintenta hasta tres y libera sin gastar';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Quién toca la cola
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_user  uuid := gen_random_uuid();
  v_role  text;
  v_call  text;
begin
  insert into auth.users (id, email) values (v_user, 'b71-cliente-' || v_user || '@ci.test');
  foreach v_role in array array['anon', 'authenticated'] loop
    foreach v_call in array array[
      'select count(*) from public.translation_jobs',
      'select public.translation_jobs_claim(1)',
      'select public.translation_apply(''{}''::jsonb)',
      'select public.translation_job_fail(''{}''::jsonb)',
      'select public.translation_enqueue(''menu_item'', ''x'', ''description'', ''y'')'] loop
      perform pg_temp.as_user(v_user);
      execute format('set local role %I', v_role);
      begin
        execute v_call;
        reset role;
        raise exception 'FALLA §4: % pudo %', v_role, v_call;
      exception when insufficient_privilege then
        reset role;
      end;
    end loop;
  end loop;
  -- El estado y el reintento: solo el dueño.
  perform pg_temp.as_user(v_user);
  set local role authenticated;
  if public.translation_queue_status()->>'error' <> 'forbidden'
     or public.translation_retry_failed()->>'error' <> 'forbidden' then
    reset role;
    raise exception 'FALLA §4: un cliente no ve ni reintenta la cola';
  end if;
  perform pg_temp.as_user(v_admin);
  if public.translation_queue_status()->>'engine' <> 'browser_free'
     or public.translation_retry_failed()->>'error' <> 'invalid_state' then
    reset role;
    raise exception 'FALLA §4: el dueño ve el estado; con browser_free el reintento es del panel';
  end if;
  reset role;
  raise notice 'OK §4: anon y authenticated no tocan la cola (42501); el estado y el reintento son del dueño';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5) El despertador y el tope
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin  uuid := pg_temp.mk_admin();
  v_before bigint;
  v_r      jsonb;
  v_week   date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
begin
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §5: sin pg_net en esta base';
    return;
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_dispatch_token') then
    perform vault.create_secret('token-de-prueba-b71', 'jobs_dispatch_token');
  end if;
  select count(*) into v_before from net.http_request_queue;
  -- browser_free: nada.
  perform public.jobs_dispatch('translate');
  -- «ai» sin trabajos: nada.
  perform pg_temp.engine('ai');
  perform public.jobs_dispatch('translate');
  if (select count(*) from net.http_request_queue) <> v_before then
    raise exception 'FALLA §5: con browser_free o sin trabajos no se despierta la función';
  end if;
  perform pg_temp.as_user(v_admin);
  perform pg_temp.dish('CI-B7 despertador', 'Encebollado');
  perform public.jobs_dispatch('translate');
  if (select count(*) from net.http_request_queue) <> v_before + 1
     or (select url from net.http_request_queue order by id desc limit 1) not like '%/translate' then
    raise exception 'FALLA §5: con «ai» y trabajos se despierta translate';
  end if;
  -- El tope de la traducción casi lleno (no cabe ni un lote): no se despierta,
  -- y ai_reserve frena por él primero.
  insert into public.app_settings (key, value) values ('ai_translation_monthly_cap_usd', '0.015')
  on conflict (key) do update set value = excluded.value;
  insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status, reserved_by)
  values (v_week, 'translate', 'claude-haiku-5-5', 0.01, 0, 'ok', 'ci');
  perform public.jobs_dispatch('translate');
  if (select count(*) from net.http_request_queue) <> v_before + 1 then
    raise exception 'FALLA §5: con el tope de la traducción casi lleno no se despierta';
  end if;
  update public.app_settings set value = '0.01' where key = 'ai_translation_monthly_cap_usd';
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_week, 'step', 'translate', 'usd', 0.001));
  if v_r->>'error' <> 'tope' or v_r->>'cap' <> 'traduccion' then
    raise exception 'FALLA §5: ai_reserve frena «translate» por su tope: %', v_r;
  end if;
  -- Otro paso no mira el tope de la traducción.
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_week, 'step', 'brief', 'usd', 0.001));
  if v_r->>'ok' <> 'true' then
    raise exception 'FALLA §5: el tope de la traducción no frena a los otros pasos: %', v_r;
  end if;
  if public.ai_translation_spent_this_month() <> 0.01 then
    raise exception 'FALLA §5: lo gastado en traducir cuenta solo el paso translate: %', public.ai_translation_spent_this_month();
  end if;
  -- El reintento del paso también es traducción: cuenta y frena por el mismo tope.
  insert into public.ai_runs (week_start, step, model, cost_usd, followup_usd, status, reserved_by)
  values (v_week, 'translate_reintento', 'claude-haiku-5-5', 0.002, 0, 'ok', 'ci');
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_week, 'step', 'translate_reintento', 'usd', 0.001));
  if public.ai_translation_spent_this_month() <> 0.012 or v_r->>'cap' is distinct from 'traduccion' then
    raise exception 'FALLA §5: el reintento cuenta en la traducción y frena por su tope (% / %)',
      public.ai_translation_spent_this_month(), v_r;
  end if;
  raise notice 'OK §5: el despertador solo llama con «ai», trabajos y tope libre; ai_reserve frena «translate» por su tope';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 6) Encender y apagar la IA; la tarea en el catálogo
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_dish  uuid;
  v_comp  uuid;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_admin);
  -- Con el navegador: el plato y su ingrediente quedan sin cola.
  v_dish := pg_temp.dish('CI-B7 encender', 'Tigrillo con queso');
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish,
    'components', jsonb_build_array(jsonb_build_object('name', 'Queso fresco'))));
  v_comp := (v_r->'ids'->>0)::uuid;
  if pg_temp.njobs(v_dish::text) + pg_temp.njobs(v_comp::text) <> 0 then
    raise exception 'FALLA §6: con browser_free no hay cola';
  end if;
  -- Encender «ai» (el dueño, por set_app_setting): se encola lo que falta.
  v_r := public.set_app_setting('translation_engine', '"ai"');
  if v_r->>'ok' <> 'true'
     or pg_temp.njobs(v_dish::text, 'description', 'pending') <> 1
     or pg_temp.njobs(v_comp::text, 'name', 'pending') <> 1 then
    raise exception 'FALLA §6: al encender la IA se encola lo que falta: % / %', v_r,
      (select jsonb_agg(entity || ':' || field || ':' || status) from public.translation_jobs
        where entity_id in (v_dish::text, v_comp::text));
  end if;
  -- Apagarla: la cola se vacía y el plato queda pendiente para el panel.
  v_r := public.set_app_setting('translation_engine', '"browser_free"');
  if pg_temp.njobs(v_dish::text, null, 'pending') + pg_temp.njobs(v_comp::text, null, 'pending') <> 0
     or not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'FALLA §6: al apagar la IA la cola se vacía y el panel retoma';
  end if;
  if not exists (select 1 from public.automation_catalog() where jobname = 'translation-dispatch'
                  and schedule_kind = 'fixed' and pausable and category = 'negocio')
     or not exists (select 1 from cron.job where jobname = 'translation-dispatch' and schedule = '*/5 * * * *'
                     and command = 'select public.jobs_dispatch(''translate'')') then
    raise exception 'FALLA §6: translation-dispatch está en el catálogo y en pg_cron cada 5 minutos';
  end if;
  raise notice 'OK §6: encender la IA encola lo que falta; apagarla vacía la cola; la tarea corre cada 5 minutos';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 7) La revisión adversaria de la base (migración 20261025020000)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_admin uuid := pg_temp.mk_admin();
  v_week  date := (date_trunc('week', now() at time zone 'America/Guayaquil'))::date;
  v_dish  uuid;
  v_comp  uuid;
  v_cat   text := 'prueba_revision';
  v_claim jsonb;
  v_job   uuid;
  v_hold  uuid;
  v_r     jsonb;
begin
  perform pg_temp.as_user(v_admin);

  -- F-113: el paso en minúsculas, y la corrida conserva el de su reserva.
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_week, 'step', 'Translate', 'usd', 0.001));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7a: «Translate» no es un paso: %', v_r;
  end if;
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_week, 'step', 'translate-x', 'usd', 0.001));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7a: «translate-x» no es un paso: %', v_r;
  end if;
  v_r := public.ai_reserve(jsonb_build_object('week_start', v_week, 'step', 'translate', 'usd', 0.001));
  v_hold := public.try_uuid(v_r->>'id');
  if v_hold is null then
    raise exception 'FALLA §7a: la reserva de translate: %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object('week_start', v_week, 'step', 'brief',
    'model', 'claude-haiku-5-5', 'input_tokens', 10, 'output_tokens', 10, 'cost_usd', 0.0005,
    'status', 'ok', 'reservation_id', v_hold));
  if v_r->>'error' is distinct from 'invalid_input' then
    raise exception 'FALLA §7a: lo reservado como translate no se anota como otro paso: %', v_r;
  end if;
  v_r := public.ai_log_run(jsonb_build_object('week_start', v_week, 'step', 'translate',
    'model', 'claude-haiku-5-5', 'input_tokens', 10, 'output_tokens', 10, 'cost_usd', 0.0005,
    'status', 'ok', 'reservation_id', v_hold));
  if v_r->>'ok' is distinct from 'true'
     or (select status from public.ai_runs where id = v_hold) <> 'ok' then
    raise exception 'FALLA §7a: con su paso, la corrida cierra la reserva: %', v_r;
  end if;

  -- F-114: un idioma que la carta no maneja falla de una y el texto queda.
  perform pg_temp.engine('ai');
  v_dish := pg_temp.dish('CI-B7R japonés', 'ラム肉の煮込み');
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'ja', 'Estofado de cordero', pg_temp.texts('Estofado de cordero'));
  if v_r->>'failed' <> '1'
     or (select status from public.translation_jobs where id = v_job) <> 'failed'
     or (select last_error from public.translation_jobs where id = v_job) not like '%(ja)%'
     or (select description from public.menu_items where id = v_dish) <> 'ラム肉の煮込み' then
    raise exception 'FALLA §7b: en japonés el trabajo falla de una y el original queda: % / %', v_r,
      (select row_to_json(j) from public.translation_jobs j where id = v_job);
  end if;
  -- Un español demasiado largo, o el mismo con otras mayúsculas, no reemplaza el original.
  v_dish := pg_temp.dish('CI-B7R largo', 'Lamb stew');
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'en', repeat('Estofado de cordero con piña ', 6), pg_temp.texts('Estofado'));
  if (select description from public.menu_items where id = v_dish) <> 'Lamb stew' then
    raise exception 'FALLA §7b: un español 18 veces más largo no reemplaza el original';
  end if;
  v_dish := pg_temp.dish('CI-B7R mayúsculas', 'Seco de chivo');
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'en', 'SECO DE CHIVO', pg_temp.texts('Seco de chivo'));
  if (select description from public.menu_items where id = v_dish) <> 'Seco de chivo'
     or (select translations_auto->'en'->>'description' from public.menu_items where id = v_dish) = 'manual' then
    raise exception 'FALLA §7b: el mismo español con mayúsculas no es «otro idioma»';
  end if;
  -- Del inglés sí, y la bitácora guarda el original.
  v_dish := pg_temp.dish('CI-B7R inglés', 'Grilled lamb with mint');
  v_claim := public.translation_jobs_claim(40);
  v_job := (v_claim->'jobs'->0->>'id')::uuid;
  v_r := pg_temp.apply_one(v_job, 'en', 'Cordero a la parrilla con menta',
                           pg_temp.texts('Cordero a la parrilla con menta'));
  if (select description from public.menu_items where id = v_dish) <> 'Cordero a la parrilla con menta'
     or not exists (select 1 from public.audit_log where action = 'menu_items.translation_normalized'
                     and target_id = v_dish::text and detail->>'original' = 'Grilled lamb with mint') then
    raise exception 'FALLA §7b: del inglés pasa a español y la bitácora guarda el original';
  end if;

  -- F-115: la categoría llena solo lo que falta y, al renombrarla, suelta los nombres viejos.
  insert into public.menu_categories (key, label, sort_order, translations)
  values (v_cat, 'Postres de la casa', 98,
          '{"en": {"name": "House desserts"}, "fr": {"name": "Desserts maison"}}'::jsonb);
  v_claim := public.translation_jobs_claim(40);
  v_job := (select (j->>'id')::uuid from jsonb_array_elements(v_claim->'jobs') j
             where j->>'entity' = 'menu_category' limit 1);
  v_r := pg_temp.apply_one(v_job, 'es', null, pg_temp.texts('Postres de la casa'));
  if (select translations->'en'->>'name' from public.menu_categories where key = v_cat) <> 'House desserts'
     or (select translations->'fr'->>'name' from public.menu_categories where key = v_cat) <> 'Desserts maison'
     or (select translations->'it'->>'name' from public.menu_categories where key = v_cat) <> 'it: Postres de la casa' then
    raise exception 'FALLA §7c: la categoría llena solo lo que falta: %',
      (select translations from public.menu_categories where key = v_cat);
  end if;
  -- El dueño la renombra por la API (con su rol: el disparador usa funciones internas).
  set local role authenticated;
  update public.menu_categories set label = 'Dulces de la casa' where key = v_cat;
  reset role;
  if (select translations from public.menu_categories where key = v_cat) <> '{}'::jsonb
     or pg_temp.njobs(v_cat, 'name', 'pending') <> 1 then
    raise exception 'FALLA §7c: al renombrarla, los nombres viejos se van y vuelve a la cola: %',
      (select translations from public.menu_categories where key = v_cat);
  end if;

  -- F-116: si apagan la IA con la tanda en vuelo, el plato sigue pendiente para el panel.
  v_dish := pg_temp.dish('CI-B7R apagar', 'Hornado con mote');
  v_claim := public.translation_jobs_claim(40);
  v_job := (select (j->>'id')::uuid from jsonb_array_elements(v_claim->'jobs') j
             where j->>'entity' = 'menu_item' limit 1);
  insert into public.app_settings (key, value) values ('translation_engine', '"browser_free"')
  on conflict (key) do update set value = excluded.value;
  v_r := pg_temp.apply_one(v_job, 'es', null, pg_temp.texts('Hornado con mote'));
  if v_r->>'done' <> '1' or not (select translation_pending from public.menu_items where id = v_dish) then
    raise exception 'FALLA §7d: con la IA apagada a mitad de la tanda, el plato sigue pendiente: %', v_r;
  end if;
  perform pg_temp.engine('ai');

  -- F-117: combo_description hasta 600, como description.
  begin
    update public.menu_items set combo_description = repeat('x', 601) where id = v_dish;
    raise exception 'FALLA §7e: combo_description no pasa de 600';
  exception when check_violation then
    null;
  end;

  -- F-118: archivar un plato deja de lado también lo de sus ingredientes, y la toma los salta.
  v_dish := pg_temp.dish('CI-B7R archivado', 'Llapingacho con huevo');
  v_r := public.save_menu_item_components(jsonb_build_object('menu_item_id', v_dish,
    'components', jsonb_build_array(jsonb_build_object('name', 'Queso fresco'))));
  v_comp := (v_r->'ids'->>0)::uuid;
  if pg_temp.njobs(v_comp::text, 'name', 'pending') <> 1 then
    raise exception 'FALLA §7f: el ingrediente se encola';
  end if;
  update public.menu_items set archived_at = now(), is_active = false where id = v_dish;
  if pg_temp.njobs(v_comp::text, 'name', 'pending') <> 0 then
    raise exception 'FALLA §7f: archivar el plato deja de lado lo de sus ingredientes';
  end if;
  update public.translation_jobs set status = 'pending' where entity_id = v_comp::text;
  v_claim := public.translation_jobs_claim(40);
  if exists (select 1 from jsonb_array_elements(v_claim->'jobs') j
              join public.translation_jobs t on t.id = (j->>'id')::uuid
             where t.entity_id = v_comp::text)
     or pg_temp.njobs(v_comp::text, 'name', 'skipped') < 1 then
    raise exception 'FALLA §7f: la toma salta el ingrediente de un plato archivado';
  end if;

  -- F-119: traducciones que no son un objeto las rechaza el CHECK (antes se vaciaban).
  v_dish := pg_temp.dish('CI-B7R forma', 'Fritada');
  begin
    update public.menu_items set translations = '"texto"'::jsonb where id = v_dish;
    raise exception 'FALLA §7g: unas traducciones que no son un objeto se rechazan';
  exception when check_violation then
    null;
  end;
  raise notice 'OK §7: el paso en minúsculas y el de su reserva; otro idioma no se pierde; la categoría llena lo que falta; apagar a medias no desmarca; los topes de 600; lo archivado no se traduce; la forma la cuida el CHECK';
end $$;
rollback;
