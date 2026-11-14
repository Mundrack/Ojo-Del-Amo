-- =====================================================================
-- Los avisos del pedido (6.7 y 6.8) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) validate_app_setting('order_sounds'): acepta un tono por estado (o
--    «ninguno») y la voz; rechaza un estado que no suena, un tono raro, una
--    clave de más, una voz que no es booleana y lo que no es un objeto.
-- 2) get_order_sounds(): vacío sin nada guardado, lo guardado si existe;
--    anon la ejecuta pero sigue sin leer app_settings; set_app_setting
--    sigue siendo solo del dueño.
-- =====================================================================
\set ON_ERROR_STOP on

-- 1) La validación ------------------------------------------------------
begin;
do $$
begin
  if public.validate_app_setting('order_sounds',
       '{"tones": {"preparing": "campana", "paid": "ninguno"}, "voice": false}') is not null then
    raise exception 'FALLA §1a: un tono por estado y la voz apagada debieron aceptarse';
  end if;
  if public.validate_app_setting('order_sounds', '{}') is not null then
    raise exception 'FALLA §1b: un objeto vacío (los de fábrica) debió aceptarse';
  end if;
  if public.validate_app_setting('order_sounds', '{"tones": {"nueva": "campana"}}') is null then
    raise exception 'FALLA §1c: un estado que no suena debió rechazarse';
  end if;
  if public.validate_app_setting('order_sounds', '{"tones": {"preparing": "<script>"}}') is null then
    raise exception 'FALLA §1d: un tono que no es un id corto debió rechazarse';
  end if;
  if public.validate_app_setting('order_sounds', '{"tones": {"preparing": 7}}') is null then
    raise exception 'FALLA §1e: un tono que no es texto debió rechazarse';
  end if;
  if public.validate_app_setting('order_sounds', '{"tones": {}, "volumen": 9}') is null then
    raise exception 'FALLA §1f: una clave de más debió rechazarse';
  end if;
  if public.validate_app_setting('order_sounds', '{"voice": "si"}') is null then
    raise exception 'FALLA §1g: una voz que no es booleana debió rechazarse';
  end if;
  if public.validate_app_setting('order_sounds', '"campana"') is null then
    raise exception 'FALLA §1h: lo que no es un objeto debió rechazarse';
  end if;
  raise notice 'OK §1: order_sounds acepta tonos por estado y la voz, y rechaza lo demás';
end $$;
rollback;

-- 2) La lectura pública ------------------------------------------------
begin;
do $$
begin
  delete from public.app_settings where key = 'order_sounds';
  if public.get_order_sounds() <> '{}'::jsonb then
    raise exception 'FALLA §2a: sin nada guardado debió devolver {} (los de fábrica)';
  end if;
  insert into public.app_settings (key, value) values ('order_sounds', '{"voice": false}');
  if public.get_order_sounds()->>'voice' is distinct from 'false' then
    raise exception 'FALLA §2b: debió devolver lo guardado';
  end if;
  if not has_function_privilege('anon', 'public.get_order_sounds()', 'EXECUTE')
     or has_table_privilege('anon', 'public.app_settings', 'SELECT')
     or has_function_privilege('anon', 'public.set_app_setting(text, jsonb, text)', 'EXECUTE') then
    raise exception 'FALLA §2c: anon lee los avisos por la función y nada más de app_settings';
  end if;
  raise notice 'OK §2: get_order_sounds da {} o lo guardado; anon solo la ejecuta a ella';
end $$;
rollback;
