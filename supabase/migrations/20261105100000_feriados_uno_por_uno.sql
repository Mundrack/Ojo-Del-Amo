-- =====================================================================
-- D125 · Los feriados, uno por uno (5-nov-2026)
--
-- La dueña (5-nov): «en algunos feriados abrimos y en otros no». Hasta aquí
-- había un solo interruptor, «Cerrar en los feriados» (closed_on_holidays,
-- D123), para todos. Desde esta migración cada feriado puede tener su propia
-- decisión, y el interruptor queda como lo que pasa en los que no la tienen:
--
--   1. business_hours_exceptions: una fila por feriado decidido (tenant_id,
--      day), cerrado o abierto con su horario, con el mismo check que
--      business_hours. Solo la lee el administrador (RLS); se escribe solo
--      por save_holiday_hours. Nada para anon.
--   2. branch_hours_state v2: para cada día, si es feriado en la sucursal y
--      tiene fila, manda la fila; si es feriado sin fila, decide
--      closed_on_holidays (el valor por omisión); si no es feriado,
--      business_hours. Una fila de un día que dejó de ser feriado (el
--      calendario se corrigió) no cuenta. Sin ninguna fila de horario sigue
--      no_hours. Los mensajes de order_hours_check no cambian: «day» dice
--      con holiday = true que el feriado cierra ese día y, con un feriado
--      abierto, trae su horario.
--   3. holiday_hours_list(): los feriados de los próximos 12 meses del
--      calendario (G07/G14a, de cada sucursal abierta) con la decisión de
--      cada uno y desde qué día falta cargar el calendario.
--   4. save_holiday_hours(p): {day, mode: default | open | closed, opens,
--      closes, note}; solo un feriado de los próximos 12 meses; default
--      borra la fila. Queda en la bitácora.
--
-- Las dos RPC son del administrador (is_admin() dentro). Idempotente
-- (if not exists, create or replace, drop policy if exists) y no
-- destructiva: no cambia datos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- §1) La tabla: la decisión de cada feriado
-- ---------------------------------------------------------------------
create table if not exists public.business_hours_exceptions (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  day        date not null,
  closed     boolean not null default false,
  opens_at   time,
  closes_at  time,
  note       text check (note is null or char_length(note) <= 200),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  -- El mismo que business_hours_times_chk: abierto lleva sus dos horas.
  constraint business_hours_exceptions_times_chk
    check (closed or (opens_at is not null and closes_at is not null)),
  constraint business_hours_exceptions_tenant_day_key unique (tenant_id, day)
);
create index if not exists business_hours_exceptions_updated_by_idx
  on public.business_hours_exceptions (updated_by);
comment on table public.business_hours_exceptions is
  'D125 (5-nov): la decisión de un feriado (abierto con su horario, o cerrado) que reemplaza a business_hours ese día; sin fila, el feriado sigue closed_on_holidays. La lee branch_hours_state; la escribe solo save_holiday_hours; la lee el administrador.';

alter table public.business_hours_exceptions enable row level security;
revoke all on public.business_hours_exceptions from public, anon, authenticated;
grant select on public.business_hours_exceptions to authenticated;
drop policy if exists business_hours_exceptions_admin_select on public.business_hours_exceptions;
create policy business_hours_exceptions_admin_select on public.business_hours_exceptions
  as permissive for select to authenticated
  using ((tenant_id = (select public.current_tenant_id())) and (select public.is_admin()));

-- ---------------------------------------------------------------------
-- §2) branch_hours_state v2 (D125). La v1 es
--     20261104170000_pedidos_solo_en_horario.sql:42; el cambio es de dónde
--     sale el horario de cada día (la fila del feriado primero).
-- ---------------------------------------------------------------------
create or replace function public.branch_hours_state(p_branch uuid, p_at timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  c_zone      constant text := 'America/Guayaquil';
  -- Hasta dónde se busca la próxima apertura: dos semanas cubren un feriado
  -- largo o una semana con días cerrados; más allá, next_open_at va null.
  c_horizon   constant int := 14;
  -- Tope de franjas encadenadas al buscar el cierre (24 h los siete días
  -- encadena una por día del horizonte).
  c_max_links constant int := 20;
  v_at        timestamptz := coalesce(p_at, now());
  v_tenant    uuid;
  v_local     timestamp;
  v_day       date;
  v_scope     text;
  v_holidays  boolean;
  v_check     boolean;
  v_starts    timestamp[];
  v_ends      timestamp[];
  v_until     timestamp;
  v_more      timestamp;
  v_next      timestamp;
  v_today     public.business_hours%rowtype;
  v_exc       public.business_hours_exceptions%rowtype;
  v_is_hol    boolean;
  v_holiday   boolean;
  v_day_info  jsonb;
begin
  select b.tenant_id into v_tenant from public.branches b where b.id = p_branch;
  v_tenant := coalesce(v_tenant, public.current_tenant_id());
  -- Sin horario cargado no se frena nada: un negocio nuevo no queda apagado
  -- (Configuración → Negocio avisa que falta).
  if not exists (select 1 from public.business_hours h where h.tenant_id = v_tenant) then
    return jsonb_build_object('state', 'no_hours');
  end if;

  v_local := v_at at time zone c_zone;
  v_day := v_local::date;
  v_holidays := coalesce((select a.value = 'true'::jsonb from public.app_settings a
                           where a.key = 'closed_on_holidays'), false);
  v_scope := public.holiday_scope(p_branch);
  -- El calendario se mira solo si algo depende de él: el valor por omisión
  -- encendido o una decisión de feriado en la ventana.
  v_check := v_holidays or exists (
    select 1 from public.business_hours_exceptions e
     where e.tenant_id = v_tenant and e.day between v_day - 1 and v_day + c_horizon);

  -- Las franjas desde ayer (un cierre pasada la medianoche) hasta el
  -- horizonte. Cada día toma su horario de la decisión del feriado, si la
  -- hay; un feriado sin decisión, de closed_on_holidays; los demás, de
  -- business_hours. Un día sin fila o marcado cerrado no tiene franja.
  select array_agg(w.starts order by w.starts), array_agg(w.ends order by w.starts)
    into v_starts, v_ends
  from (
    select d.day + s.opens_at as starts,
           d.day + s.closes_at
             + case when s.closes_at <= s.opens_at then interval '1 day' else interval '0' end as ends
      from (select v_day + g as day from generate_series(-1, c_horizon) g) d
      cross join lateral (
        select case when v_check then public.is_holiday(d.day, v_scope) else false end as holiday
      ) f
      left join public.business_hours_exceptions e
        on e.tenant_id = v_tenant and e.day = d.day and f.holiday
      left join public.business_hours h
        on h.tenant_id = v_tenant and h.weekday = extract(dow from d.day)::int
      cross join lateral (
        select case when e.id is not null then e.closed
                    when f.holiday and v_holidays then true
                    else coalesce(h.closed, true) end as closed,
               case when e.id is not null then e.opens_at else h.opens_at end as opens_at,
               case when e.id is not null then e.closes_at else h.closes_at end as closes_at
      ) s
     where not s.closed and s.opens_at is not null and s.closes_at is not null
  ) w;

  -- El día del instante: su horario, para el mensaje de una reserva. holiday
  -- = true dice que el feriado lo cierra (por su decisión o por omisión); un
  -- feriado abierto trae su propio horario.
  select * into v_today from public.business_hours h
   where h.tenant_id = v_tenant and h.weekday = extract(dow from v_day)::int;
  v_is_hol := v_check and public.is_holiday(v_day, v_scope);
  if v_is_hol then
    select * into v_exc from public.business_hours_exceptions e
     where e.tenant_id = v_tenant and e.day = v_day;
  end if;
  if v_exc.id is not null and not v_exc.closed then
    v_holiday := false;
    v_day_info := jsonb_build_object(
      'opens', left(v_exc.opens_at::text, 5),
      'closes', left(v_exc.closes_at::text, 5),
      'closed', false,
      'holiday', false,
      'exception', 'open');
  else
    v_holiday := v_is_hol and (v_exc.id is not null or v_holidays);
    v_day_info := jsonb_build_object(
      'opens', left(v_today.opens_at::text, 5),
      'closes', left(v_today.closes_at::text, 5),
      'closed', coalesce(v_today.closed, true) or v_today.opens_at is null or v_today.closes_at is null,
      'holiday', v_holiday,
      'exception', case when v_exc.id is not null then 'closed' end);
  end if;

  -- ¿Abierto? El cierre sigue las franjas que se encadenan (24 h seguidas).
  v_until := v_local;
  for i in 1 .. c_max_links loop
    select max(w.e) into v_more
      from unnest(v_starts, v_ends) as w(s, e)
     where w.s <= v_until and v_until < w.e;
    exit when v_more is null;
    v_until := v_more;
  end loop;
  if v_until > v_local then
    return jsonb_build_object('state', 'open', 'closes_at', v_until at time zone c_zone,
                              'day', v_day_info);
  end if;

  select min(w.s) into v_next from unnest(v_starts, v_ends) as w(s, e) where w.s > v_local;
  return jsonb_build_object(
    'state', 'closed',
    'reason', case when v_holiday and not (v_day_info->>'closed')::boolean then 'holiday' else 'hours' end,
    'next_open_at', v_next at time zone c_zone,
    'day', v_day_info);
end $fn$;
revoke all on function public.branch_hours_state(uuid, timestamptz) from public, anon, authenticated;
comment on function public.branch_hours_state(uuid, timestamptz) is
  'D123 (4-nov) y D125 (5-nov, v2): el horario de la sucursal en un instante, en hora de Quito: {state: open, closes_at, day} | {state: closed, reason (hours u holiday), next_open_at (null si no abre en 14 días), day} | {state: no_hours} (sin filas en business_hours no se frena nada). day = {opens, closes, closed, holiday, exception} del día del instante (holiday: el feriado lo cierra; exception: open | closed | null, la decisión de ese feriado). El horario de cada día: la fila de business_hours_exceptions si el día es feriado en la sucursal (is_holiday con holiday_scope); si es feriado sin fila, closed_on_holidays; si no, business_hours. Un cierre igual o anterior a la apertura es del día siguiente (00:00 a 00:00, el día entero); la franja es del día en que abre. Interna: la leen order_hours_check y order_hours_status.';

-- ---------------------------------------------------------------------
-- §3) La lista de los feriados de los próximos 12 meses
-- ---------------------------------------------------------------------
create or replace function public.holiday_hours_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  c_zone   constant text := 'America/Guayaquil';
  c_months constant int := 12;
  v_tenant uuid := public.current_tenant_id();
  v_from   date := (now() at time zone c_zone)::date;
  v_to     date;
  v_scopes text[];
  v_default boolean;
  v_missing date;
  v_list   jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el horario de los feriados.');
  end if;
  v_to := (v_from + make_interval(months => c_months))::date - 1;
  -- Los calendarios de las sucursales abiertas (el nacional y el de su
  -- cantón); sin ninguna, el de la principal.
  v_scopes := array(select distinct public.holiday_scope(b.id) from public.branches b
                     where b.tenant_id = v_tenant and b.status = 'active');
  if coalesce(array_length(v_scopes, 1), 0) = 0 then
    v_scopes := array[public.holiday_scope(public.default_branch_id())];
  end if;
  v_default := coalesce((select a.value = 'true'::jsonb from public.app_settings a
                          where a.key = 'closed_on_holidays'), false);

  -- El primer día de la ventana sin el calendario cargado (null: completo).
  select min(g::date) into v_missing
    from generate_series(v_from, v_to, interval '1 day') g
   where exists (select 1 from unnest(v_scopes) s where not public.holidays_loaded(g::date, s));

  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day,
           'weekday', extract(dow from x.day)::int,
           'national', x.national,
           'mode', case when e.id is null then 'default' when e.closed then 'closed' else 'open' end,
           'opens', case when e.id is not null and not e.closed then left(e.opens_at::text, 5) end,
           'closes', case when e.id is not null and not e.closed then left(e.closes_at::text, 5) end,
           'note', e.note,
           'updated_at', e.updated_at,
           -- Lo que pasa ese día con lo decidido: la fila, o el valor por
           -- omisión sobre el horario de ese día de la semana.
           'closed', case when e.id is not null then e.closed
                          else v_default or coalesce(h.closed, true) end,
           'regular', jsonb_build_object(
             'opens', left(h.opens_at::text, 5),
             'closes', left(h.closes_at::text, 5),
             'closed', coalesce(h.closed, true) or h.opens_at is null or h.closes_at is null))
         order by x.day), '[]'::jsonb)
    into v_list
    from (
      select g::date as day,
             coalesce(public.legal_param('holidays', g::date) ? to_char(g, 'YYYY-MM-DD'), false) as national
        from generate_series(v_from, v_to, interval '1 day') g
       where exists (select 1 from unnest(v_scopes) s where public.is_holiday(g::date, s))
    ) x
    left join public.business_hours_exceptions e on e.tenant_id = v_tenant and e.day = x.day
    left join public.business_hours h
      on h.tenant_id = v_tenant and h.weekday = extract(dow from x.day)::int;

  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to,
                            'default_closed', v_default,
                            'calendar_missing_from', v_missing,
                            'holidays', v_list);
end $fn$;
revoke all on function public.holiday_hours_list() from public, anon, authenticated;
grant execute on function public.holiday_hours_list() to authenticated;
comment on function public.holiday_hours_list() is
  'D125 (5-nov): Configuración → Negocio. Solo el administrador. {ok, from, to, default_closed (closed_on_holidays), calendar_missing_from (el primer día sin el calendario de feriados cargado, o null), holidays: [{day, weekday, national, mode (default | open | closed), opens, closes, note, updated_at, closed (lo que pasa ese día), regular {opens, closes, closed} (el horario de ese día de la semana)}]}: los feriados de los próximos 12 meses en el calendario de alguna sucursal abierta (is_holiday con holiday_scope).';

-- ---------------------------------------------------------------------
-- §4) Guardar la decisión de un feriado
-- ---------------------------------------------------------------------
create or replace function public.save_holiday_hours(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  c_zone   constant text := 'America/Guayaquil';
  c_months constant int := 12;
  c_hhmm   constant text := '^([01][0-9]|2[0-3]):[0-5][0-9]$';
  v_tenant uuid := public.current_tenant_id();
  v_from   date := (now() at time zone c_zone)::date;
  v_to     date;
  v_day    date;
  v_mode   text;
  v_note   text;
  v_opens  time;
  v_closes time;
  v_old    public.business_hours_exceptions%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador cambia el horario de los feriados.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los datos del feriado no tienen el formato esperado.');
  end if;
  -- Se valida antes de castear: la fecha con su forma, la hora como HH:MM.
  if coalesce(p->>'day', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el feriado.');
  end if;
  v_day := public.try_date(p->>'day');
  v_to := (v_from + make_interval(months => c_months))::date - 1;
  if v_day is null or v_day < v_from or v_day > v_to then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige un feriado de hoy a los próximos 12 meses.');
  end if;
  if not exists (select 1 from public.branches b
                  where b.tenant_id = v_tenant and b.status = 'active'
                    and public.is_holiday(v_day, public.holiday_scope(b.id))) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Ese día no es feriado en el calendario: solo se marca un feriado.');
  end if;
  v_mode := p->>'mode';
  if v_mode is null or v_mode not in ('default', 'open', 'closed') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige qué pasa ese día: como los demás feriados, abrimos o cerramos.');
  end if;
  v_note := nullif(btrim(coalesce(p->>'note', '')), '');
  if char_length(v_note) > 200 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La nota va hasta 200 caracteres.');
  end if;
  if v_mode = 'open' then
    if coalesce(p->>'opens', '') !~ c_hhmm or coalesce(p->>'closes', '') !~ c_hhmm then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Las horas van como HH:MM (por ejemplo 12:00).');
    end if;
    v_opens := (p->>'opens')::time;
    v_closes := (p->>'closes')::time;
  end if;

  select * into v_old from public.business_hours_exceptions e
   where e.tenant_id = v_tenant and e.day = v_day;
  if v_mode = 'default' then
    delete from public.business_hours_exceptions e where e.tenant_id = v_tenant and e.day = v_day;
  else
    insert into public.business_hours_exceptions
      (tenant_id, day, closed, opens_at, closes_at, note, updated_by, updated_at)
    values (v_tenant, v_day, v_mode = 'closed', v_opens, v_closes, v_note, auth.uid(), now())
    on conflict (tenant_id, day) do update
      set closed = excluded.closed, opens_at = excluded.opens_at, closes_at = excluded.closes_at,
          note = excluded.note, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  end if;

  perform public.log_audit('config.holiday_hours_saved', 'business_hours_exceptions', v_day::text,
    jsonb_build_object(
      'day', v_day,
      'mode', v_mode,
      'opens', left(v_opens::text, 5),
      'closes', left(v_closes::text, 5),
      'before', case when v_old.id is null then 'default' when v_old.closed then 'closed' else 'open' end,
      'before_opens', left(v_old.opens_at::text, 5),
      'before_closes', left(v_old.closes_at::text, 5)));
  return jsonb_build_object('ok', true, 'day', v_day, 'mode', v_mode);
exception when others then
  raise warning 'save_holiday_hours falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo guardar el horario del feriado.');
end $fn$;
revoke all on function public.save_holiday_hours(jsonb) from public, anon, authenticated;
grant execute on function public.save_holiday_hours(jsonb) to authenticated;
comment on function public.save_holiday_hours(jsonb) is
  'D125 (5-nov): la decisión de un feriado, del administrador. p = {day (YYYY-MM-DD, un feriado del calendario de alguna sucursal abierta, de hoy a 12 meses), mode (default: borra la fila y rige closed_on_holidays | open: con opens y closes HH:MM | closed), note (hasta 200)}. Devuelve {ok, day, mode} o {ok:false, error: forbidden | invalid_input | internal_error, message}. Queda en la bitácora (config.holiday_hours_saved, con el antes).';
