-- =====================================================================
-- El perfil de marca con pantalla (F-344; D87; plan maestro §9.4, punto 2).
--
-- `marketing_profile` (H21, migración 20261011120000) no tenía editor en el
-- panel: en la base del dueño tiene 0 filas, así que el lote semanal mandaba
-- como perfil la plantilla de `ai/business-profile.md`, con «[sector]» y
-- otros corchetes. Y la tabla se podía escribir por REST con la sesión del
-- dueño (policy `marketing_profile_admin_all`, FOR ALL; `authenticated`
-- conservaba INSERT, UPDATE y DELETE): sin validación, sin la
-- reautenticación fuerte y sin bitácora. Es la misma puerta que D55 cerró
-- para `app_settings` y `payment_settings`.
--
-- 1) Tres columnas nuevas: el nicho (`niche`), las redes en las que publica
--    el negocio (`active_networks`: Facebook entra aquí, como red del dueño,
--    y no en `competitors`) y los platos insignia (`signature_dishes`,
--    enlazados a la carta con su nombre copiado: información conectada).
-- 2) D55 para la tabla: `authenticated` solo lee (policy de select del
--    dueño); la escritura va por la RPC de abajo.
-- 3) `marketing_text_list`: interna; limpia una lista de textos del perfil
--    (la usa también `save_competitor_profile`, 20261030032000).
-- 4) `update_marketing_profile(p jsonb)`: valida cada campo por tipo y largo
--    antes de castear; sin cambios no pide nada; con cambios pide el motivo
--    y la reautenticación fuerte (siempre: el perfil decide con qué voz
--    habla la marca en todo lo que propone la IA) y deja
--    `marketing.profile_updated` con el motivo y los campos que cambiaron.
--
-- `ai_week_input` ya manda la fila entera (`to_jsonb(mp)` sin el negocio ni
-- las fechas, 20261015060000): las columnas nuevas llegan solas al lote.
--
-- Idempotente y no destructiva: las columnas nacen vacías y nada se borra.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Las columnas nuevas
-- ---------------------------------------------------------------------
alter table public.marketing_profile add column if not exists niche text;
alter table public.marketing_profile
  add column if not exists active_networks jsonb not null default '[]'::jsonb;
alter table public.marketing_profile
  add column if not exists signature_dishes jsonb not null default '[]'::jsonb;

alter table public.marketing_profile drop constraint if exists marketing_profile_niche_check;
alter table public.marketing_profile add constraint marketing_profile_niche_check
  check (niche is null or char_length(niche) between 1 and 500);
alter table public.marketing_profile drop constraint if exists marketing_profile_networks_check;
alter table public.marketing_profile add constraint marketing_profile_networks_check
  check (jsonb_typeof(active_networks) = 'array');
alter table public.marketing_profile drop constraint if exists marketing_profile_dishes_check;
alter table public.marketing_profile add constraint marketing_profile_dishes_check
  check (jsonb_typeof(signature_dishes) = 'array');

comment on table public.marketing_profile is
  'Perfil de marca para la IA (H21; F-344, D87): voz, público, nicho, pilares, lo que nunca se dice, metas, redes activas, platos insignia y una nota del equipo. Solo lo lee el dueño; se escribe con update_marketing_profile (reautenticación fuerte y motivo).';
comment on column public.marketing_profile.niche is
  'D87: el nicho del negocio en una o dos frases (hasta 500 caracteres).';
comment on column public.marketing_profile.active_networks is
  'D87: las redes en las que publica el negocio (instagram, tiktok, facebook, youtube), en ese orden.';
comment on column public.marketing_profile.signature_dishes is
  'D87: hasta 5 platos insignia, {menu_item_id, name, why}; el nombre se copia de la carta al guardar.';

-- ---------------------------------------------------------------------
-- 2) D55: el dueño lee; nadie escribe por la API
-- ---------------------------------------------------------------------
alter table public.marketing_profile enable row level security;
drop policy if exists marketing_profile_admin_all on public.marketing_profile;
drop policy if exists marketing_profile_admin_select on public.marketing_profile;
create policy marketing_profile_admin_select on public.marketing_profile
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = public.current_tenant_id());
revoke all on public.marketing_profile from public, anon, authenticated;
grant select on public.marketing_profile to authenticated;

-- ---------------------------------------------------------------------
-- 3) Una lista de textos del perfil, limpia
-- ---------------------------------------------------------------------
-- Un arreglo de cadenas: cada una sin los espacios de los lados, de p_min a
-- p_max caracteres, sin repetir (sin mirar mayúsculas) y hasta p_items. null
-- o un JSON null dan []; cualquier otra cosa que no sirva da null (quien
-- llama responde invalid_input con su mensaje).
create or replace function public.marketing_text_list(p_value jsonb, p_items int, p_min int, p_max int)
returns jsonb
language plpgsql
immutable
set search_path = public
as $$
declare
  v_out  jsonb := '[]'::jsonb;
  v_item jsonb;
  v_text text;
begin
  if p_value is null or jsonb_typeof(p_value) = 'null' then
    return v_out;
  end if;
  if jsonb_typeof(p_value) <> 'array' or jsonb_array_length(p_value) > p_items then
    return null;
  end if;
  for v_item in select e from jsonb_array_elements(p_value) e loop
    if jsonb_typeof(v_item) <> 'string' then
      return null;
    end if;
    v_text := btrim(v_item #>> '{}');
    if char_length(v_text) not between p_min and p_max
       or exists (select 1 from jsonb_array_elements_text(v_out) x where lower(x) = lower(v_text)) then
      return null;
    end if;
    v_out := v_out || jsonb_build_array(v_text);
  end loop;
  return v_out;
end $$;
revoke all on function public.marketing_text_list(jsonb, int, int, int) from public, anon, authenticated;
comment on function public.marketing_text_list(jsonb, int, int, int) is
  'D87: interna. Limpia una lista de textos (sin espacios a los lados, de p_min a p_max caracteres, sin repetir y hasta p_items); null si algo no sirve. La usan update_marketing_profile y save_competitor_profile.';

-- ---------------------------------------------------------------------
-- 4) Guardar el perfil
-- ---------------------------------------------------------------------
create or replace function public.update_marketing_profile(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  c_reason_min     constant int := 3;
  c_reason_max     constant int := 300;
  c_adjectives_max constant int := 3;
  c_adjective_min  constant int := 2;
  c_adjective_max  constant int := 30;
  c_example_max    constant int := 200;
  c_audience_max   constant int := 2000;
  c_niche_max      constant int := 500;
  c_pillars_max    constant int := 6;
  c_pillar_min     constant int := 2;
  c_pillar_max     constant int := 80;
  c_never_items    constant int := 10;
  c_never_min      constant int := 2;
  c_never_max      constant int := 120;
  c_goals_max      constant int := 5;
  c_goal_min       constant int := 3;
  c_goal_max       constant int := 160;
  c_dishes_max     constant int := 5;
  c_why_max        constant int := 160;
  c_team_note_max  constant int := 300;
  -- Las redes en las que publica el negocio, en el orden en que se guardan.
  c_networks       constant text[] := array['instagram', 'tiktok', 'facebook', 'youtube'];
  v_tenant     uuid := public.current_tenant_id();
  v_voice_in   jsonb;
  v_adjectives jsonb;
  v_yes        text;
  v_no         text;
  v_voice      jsonb;
  v_audience   text;
  v_niche      text;
  v_pillars    jsonb;
  v_never      jsonb;
  v_goals      jsonb;
  v_networks   jsonb;
  v_dishes     jsonb := '[]'::jsonb;
  v_team_note  text;
  v_team       jsonb;
  v_item       jsonb;
  v_dish_id    uuid;
  v_dish_name  text;
  v_why        text;
  v_old        public.marketing_profile%rowtype;
  v_changed    text[];
  v_reason     text;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño cambia el perfil de marca.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del perfil no tienen el formato esperado.');
  end if;

  -- La voz: hasta 3 adjetivos y una frase que sí y otra que no.
  v_voice_in := coalesce(p->'voice', '{}'::jsonb);
  if jsonb_typeof(v_voice_in) <> 'object'
     or coalesce(jsonb_typeof(v_voice_in->'example_yes'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(v_voice_in->'example_no'), 'null') not in ('string', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La voz de la marca no tiene el formato esperado.');
  end if;
  v_adjectives := public.marketing_text_list(v_voice_in->'adjectives', c_adjectives_max,
                                             c_adjective_min, c_adjective_max);
  if v_adjectives is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La voz lleva hasta %s adjetivos distintos, de %s a %s caracteres cada uno.',
                        c_adjectives_max, c_adjective_min, c_adjective_max));
  end if;
  v_yes := nullif(btrim(coalesce(v_voice_in->>'example_yes', '')), '');
  v_no := nullif(btrim(coalesce(v_voice_in->>'example_no', '')), '');
  if char_length(v_yes) > c_example_max or char_length(v_no) > c_example_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Cada frase de ejemplo de la voz va hasta %s caracteres.', c_example_max));
  end if;
  -- Sin nada, la voz queda {} (y el perfil cuenta como vacío para la IA).
  v_voice := jsonb_strip_nulls(jsonb_build_object(
    'adjectives', case when jsonb_array_length(v_adjectives) > 0 then v_adjectives end,
    'example_yes', v_yes,
    'example_no', v_no));

  -- El público, el nicho y la nota del equipo: textos opcionales.
  if coalesce(jsonb_typeof(p->'audience'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'niche'), 'null') not in ('string', 'null')
     or coalesce(jsonb_typeof(p->'team_note'), 'null') not in ('string', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El público, el nicho y la nota del equipo son textos.');
  end if;
  v_audience := nullif(btrim(coalesce(p->>'audience', '')), '');
  if char_length(v_audience) > c_audience_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El público va hasta %s caracteres.', c_audience_max));
  end if;
  v_niche := nullif(btrim(coalesce(p->>'niche', '')), '');
  if char_length(v_niche) > c_niche_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El nicho va hasta %s caracteres.', c_niche_max));
  end if;
  v_team_note := nullif(btrim(coalesce(p->>'team_note', '')), '');
  if char_length(v_team_note) > c_team_note_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('La nota del equipo va hasta %s caracteres.', c_team_note_max));
  end if;
  v_team := case when v_team_note is null then '[]'::jsonb
                 else jsonb_build_array(jsonb_build_object('note', v_team_note)) end;

  -- Las listas: pilares, lo que nunca se dice y las metas.
  v_pillars := public.marketing_text_list(p->'pillars', c_pillars_max, c_pillar_min, c_pillar_max);
  if v_pillars is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Los pilares son hasta %s, distintos, de %s a %s caracteres cada uno.',
                        c_pillars_max, c_pillar_min, c_pillar_max));
  end if;
  v_never := public.marketing_text_list(p->'never_say', c_never_items, c_never_min, c_never_max);
  if v_never is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Lo que nunca se dice son hasta %s frases distintas, de %s a %s caracteres cada una.',
                        c_never_items, c_never_min, c_never_max));
  end if;
  v_goals := public.marketing_text_list(p->'goals', c_goals_max, c_goal_min, c_goal_max);
  if v_goals is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Las metas son hasta %s, distintas, de %s a %s caracteres cada una.',
                        c_goals_max, c_goal_min, c_goal_max));
  end if;

  -- Las redes: solo las de la lista, sin repetir y en su orden. Primero el
  -- tipo y después los elementos (en SQL, un OR no fija el orden).
  if coalesce(jsonb_typeof(p->'active_networks'), 'null') not in ('array', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las redes activas son Instagram, TikTok, Facebook o YouTube.');
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p->'active_networks', '[]'::jsonb)) e
              where jsonb_typeof(e) <> 'string' or not ((e #>> '{}') = any (c_networks))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las redes activas son Instagram, TikTok, Facebook o YouTube.');
  end if;
  v_networks := coalesce((
    select jsonb_agg(n order by array_position(c_networks, n))
      from (select distinct e #>> '{}' as n
              from jsonb_array_elements(coalesce(p->'active_networks', '[]'::jsonb)) e) x), '[]'::jsonb);

  -- Los platos insignia: de la carta (sin archivar), sin repetir, con su
  -- nombre copiado de la carta y el porqué.
  if coalesce(jsonb_typeof(p->'signature_dishes'), 'null') not in ('array', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Los platos insignia son hasta %s.', c_dishes_max));
  end if;
  if jsonb_array_length(coalesce(p->'signature_dishes', '[]'::jsonb)) > c_dishes_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Los platos insignia son hasta %s.', c_dishes_max));
  end if;
  for v_item in select e from jsonb_array_elements(coalesce(p->'signature_dishes', '[]'::jsonb)) e loop
    -- `->` sobre algo que no es un objeto da null (no falla); igual se mira primero.
    if jsonb_typeof(v_item) <> 'object' then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada plato insignia es un plato de la carta y, si quieres, por qué.');
    end if;
    if jsonb_typeof(v_item->'menu_item_id') is distinct from 'string'
       or coalesce(jsonb_typeof(v_item->'why'), 'null') not in ('string', 'null') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Cada plato insignia es un plato de la carta y, si quieres, por qué.');
    end if;
    v_dish_id := public.try_uuid(v_item->>'menu_item_id');
    v_dish_name := null;
    if v_dish_id is not null then
      select name into v_dish_name from public.menu_items where id = v_dish_id and archived_at is null;
    end if;
    if v_dish_name is null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un plato insignia ya no está en la carta: elígelo de nuevo.');
    end if;
    v_why := nullif(btrim(coalesce(v_item->>'why', '')), '');
    if char_length(v_why) > c_why_max then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', format('El porqué de un plato insignia va hasta %s caracteres.', c_why_max));
    end if;
    if v_dishes @> jsonb_build_array(jsonb_build_object('menu_item_id', v_dish_id)) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Un plato insignia está repetido.');
    end if;
    v_dishes := v_dishes || jsonb_build_array(jsonb_strip_nulls(
      jsonb_build_object('menu_item_id', v_dish_id, 'name', v_dish_name, 'why', v_why)));
  end loop;

  -- Lo de antes, bloqueado (dos guardados a la vez van en fila); sin cambios
  -- no se pide nada ni se escribe.
  select * into v_old from public.marketing_profile where tenant_id = v_tenant for update;
  v_changed := array_remove(array[
    case when coalesce(v_old.voice, '{}'::jsonb) is distinct from v_voice then 'voice' end,
    case when v_old.audience is distinct from v_audience then 'audience' end,
    case when v_old.niche is distinct from v_niche then 'niche' end,
    case when coalesce(v_old.pillars, '[]'::jsonb) is distinct from v_pillars then 'pillars' end,
    case when coalesce(v_old.never_say, '[]'::jsonb) is distinct from v_never then 'never_say' end,
    case when coalesce(v_old.goals, '[]'::jsonb) is distinct from v_goals then 'goals' end,
    case when coalesce(v_old.active_networks, '[]'::jsonb) is distinct from v_networks then 'active_networks' end,
    case when coalesce(v_old.signature_dishes, '[]'::jsonb) is distinct from v_dishes then 'signature_dishes' end,
    case when coalesce(v_old.team, '[]'::jsonb) is distinct from v_team then 'team' end
  ]::text[], null);
  if cardinality(v_changed) = 0 then
    return jsonb_build_object('ok', true, 'changed', '[]'::jsonb);
  end if;

  -- D87: la IA escribe con este perfil. Sin motivo, el pedido no pasó por el
  -- cuadro de la reautenticación: se pide aunque la sesión ya sea fuerte.
  -- El motivo es un texto: `->>` sobre un objeto, un arreglo o un número
  -- daría su JSON como motivo, así que el tipo se mira antes.
  if coalesce(jsonb_typeof(p->'reason'), 'null') not in ('string', 'null') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El motivo del cambio es un texto.');
  end if;
  v_reason := btrim(coalesce(p->>'reason', ''));
  if v_reason = '' or not public.recent_strong_auth() then
    return public.reauth_required();
  end if;
  if char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Escribe el motivo del cambio (de %s a %s caracteres).', c_reason_min, c_reason_max));
  end if;

  insert into public.marketing_profile as mp
    (tenant_id, voice, audience, niche, pillars, never_say, goals, active_networks,
     signature_dishes, team, updated_at, updated_by)
  values (v_tenant, v_voice, v_audience, v_niche, v_pillars, v_never, v_goals, v_networks,
          v_dishes, v_team, now(), auth.uid())
  on conflict (tenant_id) do update set
    voice = excluded.voice, audience = excluded.audience, niche = excluded.niche,
    pillars = excluded.pillars, never_say = excluded.never_say, goals = excluded.goals,
    active_networks = excluded.active_networks, signature_dishes = excluded.signature_dishes,
    team = excluded.team, updated_at = excluded.updated_at, updated_by = excluded.updated_by;
  perform public.log_audit('marketing.profile_updated', 'marketing_profile', v_tenant::text,
    jsonb_build_object('reason', v_reason, 'changed', to_jsonb(v_changed)));
  return jsonb_build_object('ok', true, 'changed', to_jsonb(v_changed));
end $fn$;
revoke all on function public.update_marketing_profile(jsonb) from public, anon, authenticated;
grant execute on function public.update_marketing_profile(jsonb) to authenticated;
comment on function public.update_marketing_profile(jsonb) is
  'F-344, D87: guarda el perfil de marca (solo el dueño). Valida cada campo antes de castear (voz, público, nicho, pilares, lo que nunca se dice, metas, redes activas, platos insignia de la carta y la nota del equipo); sin cambios no escribe; con cambios pide el motivo y la reautenticación fuerte (reauth_required) y deja marketing.profile_updated con el motivo y los campos que cambiaron.';
