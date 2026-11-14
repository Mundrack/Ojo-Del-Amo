-- =====================================================================
-- La bitácora no anota como «Cambió un ajuste» la marca de tiempo que
-- escribe una automatización (D110; revisión visual del 3-nov, hallazgo 1).
-- Lote 4, frente «La bitácora y los textos legibles» (4-nov).
--
-- `refresh_zone_daily_stats` (20261013160000, la tarea del mapa de sectores
-- de cada madrugada y, por mkt_refresh_zone_stats, el botón «Actualizar
-- ahora» de Marketing → Sectores) guarda la hora en que rehízo las cifras en
-- app_settings.zone_stats_refreshed_at, y el disparador audit_app_setting
-- dejaba por eso una fila «Cambió un ajuste · zone_stats_refreshed_at» cada
-- vez: ruido técnico mezclado con los ajustes del dueño (31 filas en su base
-- al 4-nov: 8 de la tarea, con actor nulo, que la bitácora muestra como
-- «Sistema», y 23 del botón, con quien lo pulsó). No es un ajuste: nadie lo
-- escribe en Configuración y set_app_setting no lo acepta. La v3 deja de
-- anotar las dos.
--
-- Qué cambia: audit_app_setting v3 = v2 (20261030135000) con una lista de
-- claves que escriben las automatizaciones y que no se anotan
-- (c_machine_keys, hoy solo zone_stats_refreshed_at). Lo demás, igual: el
-- correo de la IA enmascarado, el tope de 600 caracteres, la firma y los
-- permisos. Las filas que ya existen se quedan (la bitácora es inmutable).
--
-- Idempotente (create or replace); no destructiva.
-- Cómo se revierte: volver a crear la v2 de 20261030135000.
-- =====================================================================

create or replace function public.audit_app_setting()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  -- F-373: el correo de avisos de la IA es de una persona del equipo: la
  -- bitácora (5 años) guarda que cambió, no cuál era.
  c_masked_keys constant text[] := array['ai_notify_email'];
  c_masked      constant jsonb := '"***"'::jsonb;
  -- D110: lo que escribe una automatización no es un ajuste del dueño.
  c_machine_keys constant text[] := array['zone_stats_refreshed_at'];
  -- Lo que el panel edita cabe de sobra (el mensaje del envío llega a 500
  -- caracteres); más que esto es el lote de la semilla de demostración.
  c_max_chars   constant int := 600;
  c_too_long    constant jsonb := '"[…]"'::jsonb;
  v_from jsonb;
  v_to   jsonb;
begin
  if new.key = any (c_machine_keys) then
    return new;
  end if;
  if tg_op = 'INSERT' or new.value is distinct from old.value then
    v_from := case when tg_op = 'UPDATE' then old.value end;
    v_to := new.value;
    if new.key = any (c_masked_keys) then
      v_from := case when coalesce(v_from #>> '{}', '') = '' then v_from else c_masked end;
      v_to := case when coalesce(v_to #>> '{}', '') = '' then v_to else c_masked end;
    end if;
    if length(v_from::text) > c_max_chars then v_from := c_too_long; end if;
    if length(v_to::text) > c_max_chars then v_to := c_too_long; end if;
    perform public.log_audit('config.setting_changed', 'app_setting', new.key,
      jsonb_build_object('from', v_from, 'to', v_to));
  end if;
  return new;
end $$;

revoke all on function public.audit_app_setting() from public, anon, authenticated;
comment on function public.audit_app_setting() is
  'G01: deja config.setting_changed al crear o cambiar una clave de app_settings. Desde F-373 (20261030135000) con el antes y el después (from, to): el correo de avisos de la IA como «***» y un valor de más de 600 caracteres como «[…]». Desde D110 (20261103121000) no anota las claves que escribe una automatización (zone_stats_refreshed_at).';
