-- =====================================================================
-- Sembrador de operación (B5 del plan de cierre; docs/43 §6, docs/08).
-- Semanas o meses de operación creíble con fechas reales, en el orden
-- tickets → SRI → contabilidad → finanzas → activos fijos, para que el
-- dueño aprenda cada módulo con datos y para las suites
-- verificar-sembrador-*.sql.
--
-- Al cargarse solo crea tablas de trabajo y funciones pg_temp (como las
-- suites): no escribe nada en la base. Lo usan:
--   - scripts/sembrar-operacion.mjs (npm run demo:operacion, solo la base
--     local), en una transacción que se confirma;
--   - las suites verificar-sembrador-*.sql (\ir de este archivo), con un
--     rango corto en una transacción que se deshace.
-- Corre como postgres. La entrada es pg_temp.sembrar(p jsonb); el borrado,
-- pg_temp.sem_borrar() (solo local).
--
-- Por qué INSERT con fecha: ninguna RPC de pedido, cobro, caja, reserva ni
-- devolución acepta fecha (todas usan now()), así que lo histórico se
-- escribe directo, con las mismas filas que dejan esas RPC (cada función
-- dice cuál copia) y sin sus disparadores (session_replication_role =
-- replica, como verificar-contabilidad.sql), que pondrían now() o
-- facturarían solos. Lo que sí acepta fecha va por su RPC: compras
-- (register_purchase), inventario (inventory_apply), libros (acct_*),
-- activos (asset_*), presupuesto (save_budget). La factura de un cobro sale
-- de prepare_invoice (sus líneas, totales y formas de pago son las reales)
-- y después recibe la fecha del cobro: fecha de emisión, clave de acceso
-- con su dígito verificador y un estado del SRI simulado. Ninguna factura
-- sembrada pasó por el SRI: no tiene XML firmado.
--
-- Marcas para borrar: client_ref en de300000-d3a0-4000-9000-… (no el
-- 8000- de la semilla R37), «PRUEBA · …» en nombres y motivos, y la nota
-- de pg_temp.sem_note() (o la de antes, sem_note_vieja: D113) en compras,
-- gastos, activos y presupuestos. Sin
-- datos personales: consumidor final o el RUC de prueba 1790000000001,
-- nombres de fantasía y, desde D96, un teléfono de prueba por cliente de
-- fantasía (0900002 y tres cifras; el prefijo 0900 no está asignado, F-20).
--
-- Como opera la app (D96): cada domicilio lleva su punto, su sector y su
-- celda (los da delivery_location_info, la función de la app), las
-- coordenadas solo quedan dentro de contact_retention_days (la siembra
-- termina con clear_old_delivery_coords, el mismo job de cada día) y la
-- vista del mapa se refresca al sembrar y al borrar. Sin sueldos: los
-- sueldos salen solo de la nómina de RRHH (F-285).
--
-- Azar determinista: cada decisión sale del md5 de la semilla y una clave
-- propia (no de random()), así que la misma semilla da los mismos datos
-- aunque cambie el orden de las llamadas.
-- =====================================================================
\set ON_ERROR_STOP on

-- Tablas de trabajo de la sesión: se vacían al empezar cada siembra.
create temp table if not exists sem_kv (k text primary key, v jsonb);
create temp table if not exists sem_dish (
  n int generated always as identity, menu_item_id uuid not null, name text not null, category text not null,
  variant_label text, price numeric(12,2) not null, grp text not null, lo double precision, hi double precision);
create temp table if not exists sem_order (
  id uuid primary key, ref uuid not null, day date not null, created_at timestamptz not null,
  otype text not null, channel text not null, method text not null, fate text not null,
  customer text not null, table_no int, people int, km numeric(6,1), fee numeric(12,2) not null default 0,
  billing text not null default 'consumidor_final', reservation_id uuid, account_id uuid, account_pos int);
create temp table if not exists sem_line (
  order_id uuid not null, line_no int not null, menu_item_id uuid not null, name text not null,
  variant_label text, qty int not null, price numeric(12,2) not null, preordered boolean not null default false);
create temp table if not exists sem_res (
  id uuid primary key, ref uuid not null, day date not null, reserved_at timestamptz not null,
  created_at timestamptz not null, channel text not null, plan text not null, holder text not null,
  people int not null, cancelled boolean not null default false);
create temp table if not exists sem_shift (
  day date primary key, id uuid not null, opened_at timestamptz not null, closes_at timestamptz not null,
  float numeric(12,2) not null);
create temp table if not exists sem_driver (n int primary key, id uuid not null);
-- Las compras de esta corrida (otra siembra puede tener la misma nota).
create temp table if not exists sem_purchase (id uuid primary key);

-- ---------------------------------------------------------------------
-- §0 · Ayudantes: configuración, azar determinista, fechas y sesión
-- ---------------------------------------------------------------------
-- La nota de lo sembrado (D113, revisión visual del 3-nov): el dueño la ve en
-- Gastos y en Activos, así que dice qué es y no da un comando. La de antes
-- (sem_note_vieja) sigue reconociéndose: lo sembrado con ella se borra igual.
create or replace function pg_temp.sem_note() returns text language sql immutable as $$
  select 'PRUEBA · dato de demostración'::text;
$$;
create or replace function pg_temp.sem_note_vieja() returns text language sql immutable as $$
  select 'PRUEBA operación · se borra con npm run demo:operacion -- --borrar'::text;
$$;
-- ¿La nota es de lo sembrado? Empieza con la de hoy o con la de antes.
create or replace function pg_temp.sem_con_nota(p_notes text) returns boolean language sql immutable as $$
  select coalesce(starts_with(p_notes, pg_temp.sem_note()) or starts_with(p_notes, pg_temp.sem_note_vieja()), false);
$$;
-- ¿Es justo la nota de lo sembrado (la de hoy o la de antes)?
create or replace function pg_temp.sem_es_nota(p_notes text) returns boolean language sql immutable as $$
  select coalesce(p_notes in (pg_temp.sem_note(), pg_temp.sem_note_vieja()), false);
$$;
create or replace function pg_temp.sem_v(p_k text) returns jsonb language sql stable as $$
  select v from sem_kv where k = p_k;
$$;
create or replace function pg_temp.sem_set(p_k text, p_v jsonb) returns void language sql as $$
  insert into sem_kv (k, v) values (p_k, p_v) on conflict (k) do update set v = excluded.v;
$$;
create or replace function pg_temp.sem_uuid(p_k text) returns uuid language sql stable as $$
  select (v #>> '{}')::uuid from sem_kv where k = p_k;
$$;
create or replace function pg_temp.sem_date(p_k text) returns date language sql stable as $$
  select (v #>> '{}')::date from sem_kv where k = p_k;
$$;
-- Un número en [0, 1) que depende solo de la semilla y de la clave.
create or replace function pg_temp.sem_r(p_key text) returns double precision language sql stable as $$
  select ('x' || substr(md5(current_setting('sembrador.semilla') || '|' || p_key), 1, 8))::bit(32)::bigint
         / 4294967296.0::double precision;
$$;
create or replace function pg_temp.sem_int(p_key text, p_lo int, p_hi int) returns int language sql stable as $$
  select p_lo + floor(pg_temp.sem_r(p_key) * (p_hi - p_lo + 1))::int;
$$;
create or replace function pg_temp.sem_money(p_key text, p_lo numeric, p_hi numeric) returns numeric language sql stable as $$
  select round(p_lo + (p_hi - p_lo) * pg_temp.sem_r(p_key)::numeric, 2);
$$;
create or replace function pg_temp.sem_id(p_key text) returns uuid language sql stable as $$
  select md5(current_setting('sembrador.semilla') || '|id|' || p_key)::uuid;
$$;
-- La marca de la siembra: de300000-d3a0-4000-9000-… (la 8000- era la de la semilla R37, retirada con F-18).
create or replace function pg_temp.sem_ref(p_key text) returns uuid language sql stable as $$
  select ('de300000-d3a0-4000-9000-' || substr(md5(current_setting('sembrador.semilla') || '|ref|' || p_key), 1, 12))::uuid;
$$;
create or replace function pg_temp.sem_at(p_day date, p_time time) returns timestamptz language sql immutable as $$
  select (p_day + p_time) at time zone 'America/Guayaquil';
$$;
create or replace function pg_temp.sem_local(p_at timestamptz) returns date language sql immutable as $$
  select (p_at at time zone 'America/Guayaquil')::date;
$$;
create or replace function pg_temp.sem_mins(p_key text, p_lo int, p_hi int) returns interval language sql stable as $$
  select make_interval(mins => pg_temp.sem_int(p_key, p_lo, p_hi));
$$;
-- Sin disparadores (replica) para las tablas de la operación histórica; con
-- ellos (origin) para libros y activos, que van por sus RPC. En Supabase,
-- postgres puede hacer SET de este parámetro (supautils) pero no
-- set_config, así que va como SET LOCAL.
create or replace function pg_temp.sem_replica(p_on boolean) returns void language plpgsql as $$
begin
  if p_on then
    set local session_replication_role = replica;
  else
    set local session_replication_role = origin;
  end if;
end $$;
-- La sesión del actor (auth.uid() lee el «sub»; aal2 por si la base pide
-- el segundo factor al dueño).
create or replace function pg_temp.sem_as(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;
create or replace function pg_temp.sem_check(p_r jsonb, p_what text) returns jsonb language plpgsql as $$
begin
  if coalesce(p_r->>'ok', 'false') <> 'true' then
    raise exception 'sembrador: % no salió: %', p_what, p_r;
  end if;
  return p_r;
end $$;
-- La hora de un pedido dentro del horario: almuerzo (40 %), cena (45 %) o
-- cualquier momento, entre la apertura + 10 min y el cierre − 25 min.
create or replace function pg_temp.sem_hora(p_key text, p_opens time, p_closes time) returns time
language plpgsql stable as $$
declare
  v_a  time := p_opens + interval '10 minutes';
  v_b  time := p_closes - interval '25 minutes';
  v_r  double precision := pg_temp.sem_r(p_key || '|franja');
  v_lo time;
  v_hi time;
begin
  if v_b <= v_a then
    v_b := v_a + interval '5 minutes';
  end if;
  if v_r < 0.40 and greatest(v_a, time '12:30') < least(v_b, time '15:00') then
    v_lo := greatest(v_a, time '12:30'); v_hi := least(v_b, time '15:00');
  elsif v_r < 0.85 and greatest(v_a, time '18:30') < least(v_b, time '21:30') then
    v_lo := greatest(v_a, time '18:30'); v_hi := least(v_b, time '21:30');
  else
    v_lo := v_a; v_hi := v_b;
  end if;
  return v_lo + make_interval(mins => floor(extract(epoch from v_hi - v_lo) / 60 * pg_temp.sem_r(p_key || '|minuto'))::int);
end $$;

-- ---------------------------------------------------------------------
-- §1 · Preparación: rango, actor, módulos, emisor, motorizados, recetas
-- ---------------------------------------------------------------------
create or replace function pg_temp.sem_prepare(p jsonb) returns void language plpgsql as $$
declare
  c_max_days constant int := 400;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_desde date := public.try_date(p->>'desde');
  v_hasta date := public.try_date(p->>'hasta');
  v_actor uuid := public.try_uuid(p->>'actor');
  v_fin   date;
  v_branch uuid := (select id from public.branches where is_default limit 1);
begin
  if v_desde is null or v_hasta is null or v_desde > v_hasta then
    raise exception 'sembrador: el rango no es válido (desde %, hasta %)', p->>'desde', p->>'hasta';
  end if;
  if v_hasta > v_today then
    raise exception 'sembrador: «hasta» (%) no puede pasar de hoy (%)', v_hasta, v_today;
  end if;
  v_fin := least(v_hasta, v_today - 1);
  if v_desde > v_fin then
    raise exception 'sembrador: el rango no tiene días pasados (lo de hoy va con «hoy»)';
  end if;
  if v_fin - v_desde > c_max_days then
    raise exception 'sembrador: el rango pasa de % días', c_max_days;
  end if;
  if coalesce(p->>'semilla', '') = '' then
    raise exception 'sembrador: falta la semilla';
  end if;
  if v_actor is null or not exists (select 1 from public.profiles where id = v_actor and role = 'admin') then
    raise exception 'sembrador: el actor tiene que ser una cuenta de dueño (admin)';
  end if;
  if v_branch is null then
    raise exception 'sembrador: no hay sucursal principal';
  end if;
  perform set_config('sembrador.semilla', p->>'semilla', true);
  -- D89 (F-317): las compras van en su fecha histórica, fuera de la ventana
  -- que register_purchase le pone a la API; la semilla es una sesión de
  -- mantenimiento (postgres por psql) y lo dice con esta bandera.
  perform set_config('ojo.purchase_backfill', 'on', true);
  truncate sem_kv, sem_dish, sem_order, sem_line, sem_res, sem_shift, sem_driver, sem_purchase;
  perform pg_temp.sem_set('desde', to_jsonb(v_desde));
  perform pg_temp.sem_set('hasta', to_jsonb(v_hasta));
  perform pg_temp.sem_set('fin', to_jsonb(v_fin));
  perform pg_temp.sem_set('semilla', to_jsonb(p->>'semilla'));
  perform pg_temp.sem_set('actor', to_jsonb(v_actor));
  perform pg_temp.sem_set('escala', to_jsonb(coalesce(public.try_numeric(p->>'escala'), 1)));
  perform pg_temp.sem_set('libros', to_jsonb(coalesce((p->>'libros')::boolean, true)));
  perform pg_temp.sem_set('activos', to_jsonb(coalesce((p->>'activos')::boolean, true)));
  perform pg_temp.sem_set('hoy', to_jsonb(coalesce((p->>'hoy')::boolean, false) and v_hasta = v_today));
  perform pg_temp.sem_set('recetas', coalesce(p->'recetas', 'null'::jsonb));
  perform pg_temp.sem_set('precios', coalesce(p->'precios', '{}'::jsonb));
  perform pg_temp.sem_set('branch', to_jsonb(v_branch));
  perform pg_temp.sem_set('entity', to_jsonb((select legal_entity_id from public.branches where id = v_branch)));
  perform pg_temp.sem_set('pos', to_jsonb((select id from public.cash_registers
                                            where branch_id = v_branch and kind = 'pos' and active
                                            order by created_at limit 1)));
  perform pg_temp.sem_set('web', to_jsonb((select id from public.cash_registers
                                            where branch_id = v_branch and kind = 'web' order by created_at limit 1)));
  if pg_temp.sem_uuid('pos') is null then
    raise exception 'sembrador: la sucursal principal no tiene caja (cash_registers kind pos)';
  end if;
  -- Lo que había antes, para devolverlo (módulos) o para el borrado (lote).
  perform pg_temp.sem_set('modulos_antes', coalesce((select jsonb_object_agg(key, enabled) from public.module_switches
                                                      where tenant_id = public.current_tenant_id()), '{}'::jsonb));
  perform pg_temp.sem_set('inventario_antes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'quantity', quantity,
                                                                        'avg_cost', avg_cost) order by id)
                                                         from public.inventory_items), '[]'::jsonb));
  perform pg_temp.sem_set('puntos_antes', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'next', next_sequential) order by id)
                                                     from public.sri_emission_points), '[]'::jsonb));
end $$;

-- Enciende los módulos que la siembra usa (pg_temp.sem_modules_back los devuelve).
create or replace function pg_temp.sem_modules_on() returns void language plpgsql as $$
declare
  k text;
begin
  foreach k in array array['module_facturacion', 'module_caja', 'module_envios', 'module_contabilidad', 'module_activos'] loop
    insert into public.module_switches (key, enabled) values (k, true)
    on conflict (tenant_id, key) do update set enabled = true;
  end loop;
end $$;
create or replace function pg_temp.sem_modules_back() returns void language plpgsql as $$
declare
  v_before jsonb := pg_temp.sem_v('modulos_antes');
begin
  update public.module_switches m set enabled = (v_before->>m.key)::boolean
   where m.tenant_id = public.current_tenant_id() and v_before ? m.key;
  delete from public.module_switches m
   where m.tenant_id = public.current_tenant_id() and not (v_before ? m.key)
     and m.key in ('module_facturacion', 'module_caja', 'module_envios', 'module_contabilidad', 'module_activos');
end $$;

-- El emisor del SRI en el ambiente de pruebas, como pg_temp.billing_ready de
-- verificar-sri.sql: lo que ya está configurado no se toca; lo que falta se
-- completa con datos de prueba. Con el emisor en producción (ambiente 2) no
-- se siembra nada: las facturas sembradas serían declaradas.
create or replace function pg_temp.sem_emitter() returns void language plpgsql as $$
declare
  v_branch uuid := pg_temp.sem_uuid('branch');
  v_entity uuid := pg_temp.sem_uuid('entity');
  v_estab  uuid;
  v_reg    record;
  v_code   text;
  v_doc    text;
  v_point  uuid;
  v_n      int;
begin
  if (select environment from public.sri_issuer_settings where legal_entity_id = v_entity) = 2 then
    raise exception 'sembrador: el emisor está en el ambiente de producción del SRI: no se siembran facturas';
  end if;
  -- Lo que se completa con datos de prueba queda anotado en el lote para que
  -- --borrar lo quite (en una base nueva no hay emisor y todo lo pone la siembra).
  update public.legal_entities set ruc = '1790000000001' where id = v_entity and ruc is null;
  get diagnostics v_n = row_count;
  perform pg_temp.sem_set('ruc_puesto', to_jsonb(v_n > 0));
  insert into public.sri_issuer_settings (legal_entity_id, head_office_address, environment, final_consumer_cap)
  values (v_entity, 'PRUEBA · Matriz', 1, 50)
  on conflict (legal_entity_id) do nothing;
  get diagnostics v_n = row_count;
  perform pg_temp.sem_set('emisor_creado', to_jsonb(v_n > 0));
  select id into v_estab from public.sri_establishments where branch_id = v_branch;
  if v_estab is null then
    insert into public.sri_establishments (branch_id, code, address) values (v_branch, '001', 'PRUEBA · Local')
    returning id into v_estab;
    perform pg_temp.sem_set('estab_creado', to_jsonb(v_estab));
  end if;
  for v_reg in select id, kind from public.cash_registers
                where id in (pg_temp.sem_uuid('pos'), pg_temp.sem_uuid('web')) loop
    foreach v_doc in array array['01', '04'] loop
      if not exists (select 1 from public.sri_emission_points
                      where cash_register_id = v_reg.id and environment = 1 and doc_type = v_doc) then
        v_code := (select min(lpad(c::text, 3, '0')) from generate_series(901, 999) c
                    where not exists (select 1 from public.sri_emission_points p
                                       where p.establishment_id = v_estab and p.code = lpad(c::text, 3, '0')
                                         and p.environment = 1 and p.doc_type = v_doc)
                      and (v_reg.kind = 'pos' or c > 901));
        insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type)
        values (v_estab, v_reg.id, v_code, 1, v_doc)
        returning id into v_point;
        perform pg_temp.sem_set('puntos_creados',
          coalesce(pg_temp.sem_v('puntos_creados'), '[]'::jsonb) || to_jsonb(v_point));
      end if;
    end loop;
  end loop;
end $$;

-- Tres motorizados de prueba (alias «PRUEBA · …», teléfonos 09 con ceros).
create or replace function pg_temp.sem_drivers() returns void language plpgsql as $$
declare
  v_names text[] := array['PRUEBA · Moto Norte', 'PRUEBA · Moto Centro', 'PRUEBA · Moto Sur'];
  v_since timestamptz := pg_temp.sem_at(pg_temp.sem_date('desde') - 30, time '10:00');
  i int;
  v_id uuid;
begin
  for i in 1 .. 3 loop
    insert into public.delivery_drivers (alias, phone, active, permission_at, created_by, created_at)
    values (v_names[i], '090000010' || i, true, v_since, pg_temp.sem_uuid('actor'), v_since)
    on conflict (tenant_id, phone) do update set active = true
    returning id into v_id;
    insert into sem_driver values (i, v_id);
  end loop;
end $$;

-- Recetas: las de la semilla R37 (DEMO_RECIPES, por nombre) que llegan en
-- p.recetas, y para los platos que sigan sin receta, una genérica de prueba
-- según su categoría. Un plato que ya tiene receta no se toca.
create or replace function pg_temp.sem_recipes() returns void language plpgsql as $$
declare
  v_recipes jsonb := pg_temp.sem_v('recetas');
  v_dish    record;
  v_rows    jsonb;
  v_set     jsonb := '[]'::jsonb;
begin
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  for v_dish in
    select m.id, m.name, m.category from public.menu_items m
     where m.is_active and m.archived_at is null
       and not exists (select 1 from public.recipes r where r.menu_item_id = m.id)
     order by m.name
  loop
    v_rows := null;
    if jsonb_typeof(v_recipes) = 'object' and v_recipes ? v_dish.name then
      select jsonb_agg(jsonb_build_object('inventory_item_id', i.id, 'quantity_needed', (x->>1)::numeric))
        into v_rows
        from jsonb_array_elements(v_recipes->v_dish.name) x
        join public.inventory_items i on i.name = x->>0 and i.archived_at is null;
    end if;
    if v_rows is null then
      select jsonb_agg(jsonb_build_object('inventory_item_id', i.id, 'quantity_needed', g.qty))
        into v_rows
        from (values
          ('hamburguesas_res', 'Carne molida de res', 0.14), ('hamburguesas_res', 'Pan de hamburguesa', 1),
          ('hamburguesas_cordero', 'Carne molida de cordero', 0.16), ('hamburguesas_cordero', 'Pan de hamburguesa', 1),
          ('hamburguesas_pollo', 'Filete de pollo', 0.14), ('hamburguesas_pollo', 'Pan de hamburguesa', 1),
          ('parrilla', 'Chuletas de res', 0.30), ('parrilla', 'Papas', 0.25),
          ('especialidades', 'Chuletas de cordero', 0.35), ('especialidades', 'Papas', 0.25),
          ('tradicion', 'Chorizo cuencano', 2), ('tradicion', 'Papas', 0.25),
          ('especiales_reserva', 'Filete de pollo', 0.30), ('especiales_reserva', 'Papas', 0.25),
          ('entradas', 'Papas', 0.20), ('porciones', 'Papas', 0.25), ('menu_infantil', 'Filete de pollo', 0.12),
          ('menu_infantil', 'Papas', 0.15), ('bebidas', 'Gaseosa personal', 1), ('cervezas', 'Cerveza Club personal', 1),
          ('cocteles', 'Ron', 0.06), ('cocteles', 'Limón', 0.05), ('micheladas', 'Cerveza Pilsener grande', 1),
          ('micheladas', 'Limón', 0.05), ('extras', 'Queso cheddar', 0.03)) g(category, ingredient, qty)
        join public.inventory_items i on i.name = g.ingredient and i.archived_at is null
       where g.category = v_dish.category;
    end if;
    if v_rows is null then
      -- Una carta distinta (otra base): el insumo de la categoría que haya.
      select jsonb_build_array(jsonb_build_object('inventory_item_id', i.id,
               'quantity_needed', case when i.unit in ('kg', 'litro') then 0.2 else 1 end))
        into v_rows
        from public.inventory_items i where i.archived_at is null
       order by md5(v_dish.name || i.name) limit 1;
    end if;
    continue when v_rows is null;
    perform pg_temp.sem_check(public.set_recipe(v_dish.id, null, v_rows), 'la receta de ' || v_dish.name);
    v_set := v_set || to_jsonb(v_dish.id);
  end loop;
  perform pg_temp.sem_set('recetas_puestas', v_set);
end $$;

-- La carta que se vende: platos activos con precio (cada variante con el
-- suyo) agrupados para elegir con pesos: plato fuerte, infantil, bebida,
-- acompañante, extra y los especiales de reserva.
create or replace function pg_temp.sem_dishes() returns void language plpgsql as $$
begin
  insert into sem_dish (menu_item_id, name, category, variant_label, price, grp)
  select m.id, m.name, m.category, v.label, coalesce(v.price, m.price),
         case
           when m.category = 'especiales_reserva' then 'special'
           when m.category = 'menu_infantil' then 'kids'
           when m.category in ('bebidas', 'cervezas', 'cocteles', 'micheladas') then 'drink'
           when m.category in ('porciones', 'entradas') then 'side'
           when m.category = 'extras' then 'extra'
           else 'main' end
    from public.menu_items m
    left join lateral (
      select x->>'label' as label, public.try_numeric(x->>'price') as price, ord
        from jsonb_array_elements(case when jsonb_typeof(m.variants) = 'array' then m.variants else '[]'::jsonb end)
             with ordinality t(x, ord)
       where m.price is null or m.price = 0) v on true
   where m.is_active and m.archived_at is null and coalesce(v.price, m.price) > 0
   -- Un orden fijo: los rangos de azar de cada plato no dependen del plan de la consulta.
   order by m.category, m.name, m.id, v.ord nulls first;
  -- Pesos: cada plato pesa lo mismo; entre variantes, la primera 60 %, la
  -- segunda 30 % y el resto 10 %. Los rangos [lo, hi) van de 0 a 1 por grupo.
  with w as (
    select n, grp,
           case when variant_label is null then 1.0
                else case row_number() over (partition by menu_item_id order by price, variant_label)
                       when 1 then 0.6 when 2 then 0.3 else 0.1 end end as w
      from sem_dish),
  c as (
    select n, sum(w) over (partition by grp order by n rows unbounded preceding) - w as a,
           sum(w) over (partition by grp order by n rows unbounded preceding) as b,
           sum(w) over (partition by grp) as t
      from w)
  update sem_dish d set lo = (c.a / c.t)::double precision, hi = (c.b / c.t)::double precision
    from c where d.n = c.n;
  if not exists (select 1 from sem_dish where grp = 'main') then
    raise exception 'sembrador: la carta no tiene platos fuertes con precio';
  end if;
end $$;

-- Un plato del grupo pedido (o un plato fuerte si el grupo está vacío).
create or replace function pg_temp.sem_pick(p_key text, p_grp text) returns sem_dish
language sql stable as $$
  with r as (select pg_temp.sem_r(p_key) as r,
                    coalesce((select p_grp where exists (select 1 from sem_dish where grp = p_grp)), 'main') as g)
  select d.* from sem_dish d, r
   where d.grp = r.g and r.r >= d.lo and r.r < d.hi
   order by d.n limit 1;
$$;

-- ---------------------------------------------------------------------
-- §2 · El plan: pedidos por día y hora, tipo, forma de pago, destino y
-- platos; reservas por cuentas de viernes a domingo. Todo en las tablas de
-- trabajo, antes de escribir nada (las compras miran lo que se venderá).
-- ---------------------------------------------------------------------
-- Los clientes de fantasía: los nombres de quien pide y las familias de
-- quien reserva (una sola lista, la del plan y la del teléfono).
create or replace function pg_temp.sem_names() returns text[] language sql immutable as $$
  select array['Ana', 'Luis', 'Carla', 'Diego', 'Sofía', 'Andrés', 'Valeria', 'Jorge', 'Camila', 'Pablo',
               'Daniela', 'Fernando', 'Gabriela', 'Esteban', 'Paula', 'Ricardo', 'Lucía', 'Martín',
               'Isabel', 'Tomás']::text[];
$$;
create or replace function pg_temp.sem_families() returns text[] language sql immutable as $$
  select array['Andrade', 'Benítez', 'Cevallos', 'Díaz', 'Espinosa', 'Flores', 'Guerrero', 'Herrera',
               'Jaramillo', 'León', 'Mora', 'Narváez', 'Ortiz', 'Paredes', 'Quintana', 'Rivas']::text[];
$$;
-- D96: un teléfono de prueba por cliente de fantasía, siempre el mismo:
-- 0900002 y la posición del nombre (001 a 020) o, después de los nombres,
-- la de la familia (021 a 036). Así Marketing → Clientes y Sectores cuentan
-- personas distintas, como con clientes de verdad (antes todos llevaban el
-- mismo número de ceros y contaban como una sola persona). La mesa no deja
-- teléfono (null). El prefijo 0900 no está asignado (F-20).
create or replace function pg_temp.sem_phone(p_customer text) returns text language sql immutable as $$
  select '0900002' || lpad(x.n::text, 3, '0')
    from (select case
                   when p_customer like 'PRUEBA · Familia %'
                     then array_length(pg_temp.sem_names(), 1)
                          + array_position(pg_temp.sem_families(),
                                           substr(p_customer, char_length('PRUEBA · Familia ') + 1))
                   when p_customer like 'PRUEBA · %'
                     then array_position(pg_temp.sem_names(), substr(p_customer, char_length('PRUEBA · ') + 1))
                 end as n) x
   where x.n is not null;
$$;
create or replace function pg_temp.sem_plan() returns void language plpgsql as $$
declare
  -- Pedidos por día, de domingo a sábado (el lunes abre solo en la noche).
  c_mean   constant numeric[] := array[16, 6, 9, 10, 12, 19, 23];
  v_desde  date := pg_temp.sem_date('desde');
  v_fin    date := pg_temp.sem_date('fin');
  v_scale  numeric := (pg_temp.sem_v('escala') #>> '{}')::numeric;
  v_tables int := coalesce((select nullif(table_count, 0) from public.branches where id = pg_temp.sem_uuid('branch')), 10);
  v_cap    numeric := coalesce((select final_consumer_cap from public.sri_issuer_settings
                                 where legal_entity_id = pg_temp.sem_uuid('entity')), 50);
  v_names  text[] := pg_temp.sem_names();
  v_family text[] := pg_temp.sem_families();
  v_o      record;
  v_res    record;
  v_k      text;
  v_lines  int;
  v_pos    int;
  v_grp    text;
  v_d      sem_dish;
  j        int;
  v_first_big  boolean := true;
  v_edge_done  boolean := false;
begin
  -- 2.1 Pedidos del día: horario de business_hours (sin fila, 12:00–22:00).
  insert into sem_order (id, ref, day, created_at, otype, channel, method, fate, customer, table_no, people, km, fee, billing)
  with d as (
    select g::date as day, extract(dow from g)::int as dow
      from generate_series(v_desde, v_fin, interval '1 day') g
  ), h as (
    select d.day, d.dow, coalesce(b.opens_at, time '12:00') as opens, coalesce(b.closes_at, time '22:00') as closes
      from d left join public.business_hours b on b.weekday = d.dow and b.tenant_id = public.current_tenant_id()
     where not coalesce(b.closed, false)
       and coalesce(b.closes_at, time '22:00') > coalesce(b.opens_at, time '12:00')
  ), n as (
    select h.*, greatest(1, round(c_mean[h.dow + 1] * v_scale * (0.75 + 0.5 * pg_temp.sem_r('n|' || h.day)::numeric)))::int as n
      from h
  ), o as (
    select n.day, n.opens, n.closes, i, 'o|' || n.day || '|' || i as k
      from n cross join generate_series(1, n.n) i
  ), t as (
    select o.*, pg_temp.sem_r(o.k || '|tipo') as rt, pg_temp.sem_r(o.k || '|web') as rw,
           pg_temp.sem_r(o.k || '|pago') as rp, pg_temp.sem_r(o.k || '|destino') as rf
      from o
  ), u as (
    select t.*,
           case when t.rt < 0.55 then 'restaurante' when t.rt < 0.67 then 'para_llevar' when t.rt < 0.87 then 'domicilio'
                when t.rw < 0.7 then 'domicilio' else 'para_llevar' end as otype,
           case when t.rt < 0.55 then 'dine_in' when t.rt < 0.67 then 'takeaway' when t.rt < 0.87 then 'delivery'
                else 'web' end as channel
      from t
  ), v as (
    select u.*,
           case u.channel
             when 'dine_in' then case when u.rp < 0.50 then 'efectivo' when u.rp < 0.85 then 'tarjeta' else 'transferencia' end
             when 'takeaway' then case when u.rp < 0.70 then 'efectivo' when u.rp < 0.90 then 'transferencia' else 'tarjeta' end
             when 'delivery' then case when u.rp < 0.75 then 'efectivo' else 'transferencia' end
             else case when u.rp < 0.70 then 'transferencia' else 'efectivo' end end as method
      from u
  )
  select pg_temp.sem_id(v.k), pg_temp.sem_ref(v.k), v.day,
         pg_temp.sem_at(v.day, pg_temp.sem_hora(v.k, v.opens, v.closes)),
         v.otype, v.channel, v.method,
         -- Cada destino tiene su franja de rf (sin pasar de una a otra): ~2 %
         -- impagos, ~2 % cancelados sin cobrar, ~1 % devueltos, ~1,5 %
         -- rehechos, ~2 % con cortesía y ~1 % con un plato quitado.
         case
           when v.rf < 0.030 and v.otype in ('restaurante', 'domicilio') and v.channel <> 'web' then 'impaga'
           when v.rf >= 0.030 and v.rf < 0.048 then 'cancelada'
           when v.rf >= 0.048 and v.rf < 0.088
                and (v.otype = 'para_llevar' and v.channel <> 'web' or v.method = 'transferencia') then 'devuelta'
           when v.rf >= 0.088 and v.rf < 0.105 and v.otype <> 'para_llevar' then 'rehecho'
           when v.rf >= 0.105 and v.rf < 0.140 and v.otype = 'restaurante' then 'cortesia'
           when v.rf >= 0.140 and v.rf < 0.160 and v.otype = 'restaurante' and v.method <> 'transferencia' then 'quitado'
           else 'normal' end,
         case when v.otype = 'restaurante' then 'PRUEBA · Mesa ' || pg_temp.sem_int(v.k || '|mesa', 1, v_tables)
              else 'PRUEBA · ' || v_names[pg_temp.sem_int(v.k || '|nombre', 1, array_length(v_names, 1))] end,
         case when v.otype = 'restaurante' then pg_temp.sem_int(v.k || '|mesa', 1, v_tables) end,
         case when v.otype = 'restaurante' then pg_temp.sem_int(v.k || '|personas', 1, 6) end,
         case when v.otype = 'domicilio' then round((1 + 7 * pg_temp.sem_r(v.k || '|km'))::numeric, 1) end,
         0,
         case when pg_temp.sem_r(v.k || '|factura') < 0.06 then 'factura' else 'consumidor_final' end
    from v;
  update sem_order set fee = case when km <= 3 then 1.50 when km <= 5 then 2.00 when km <= 7 then 2.50 else 3.00 end
   where otype = 'domicilio';
  -- Cada destino sale al menos una vez (para aprender cada caso): si el azar
  -- no lo dio, lo toma el primer pedido normal que puede tenerlo.
  for v_o in select * from (values
      ('impaga', 'restaurante,domicilio', null::text), ('cancelada', null, null), ('devuelta', 'para_llevar', 'efectivo'),
      ('rehecho', 'restaurante,domicilio', null), ('cortesia', 'restaurante', null),
      ('quitado', 'restaurante', 'efectivo')) t(fate, types, method)
  loop
    continue when exists (select 1 from sem_order where fate = v_o.fate);
    update sem_order set fate = v_o.fate
     where id = (select id from sem_order
                  where fate = 'normal' and channel <> 'web'
                    and (v_o.types is null or otype = any(string_to_array(v_o.types, ',')))
                    and (v_o.method is null or method = v_o.method)
                  order by created_at, id limit 1);
  end loop;
  -- Dos devoluciones al menos: una con datos (lleva nota de crédito) y una a
  -- consumidor final (la nota queda bloqueada: el SRI no la admite).
  if (select count(*) from sem_order where fate = 'devuelta') < 2 then
    update sem_order set fate = 'devuelta'
     where id = (select id from sem_order
                  where fate = 'normal' and channel <> 'web' and otype = 'para_llevar' and method = 'efectivo'
                  order by created_at desc, id limit 1);
  end if;
  update sem_order set billing = 'factura'
   where id = (select id from sem_order where fate = 'devuelta' order by created_at, id limit 1)
     and not exists (select 1 from sem_order where fate = 'devuelta' and billing = 'factura');
  update sem_order set billing = 'consumidor_final'
   where id = (select id from sem_order where fate = 'devuelta' order by created_at desc, id desc limit 1)
     and not exists (select 1 from sem_order where fate = 'devuelta' and billing = 'consumidor_final');
  -- Lo impago no tiene forma de pago; lo quitado se factura a consumidor final.
  update sem_order set method = 'pendiente' where fate = 'impaga';
  update sem_order set billing = 'consumidor_final' where fate = 'quitado';

  -- 2.2 Una mesa grande cada sábado en la cena (pasa del tope de consumidor
  -- final: va con el RUC de prueba; la primera se cobra sin datos y queda en
  -- «Ventas sin comprobante», el caso previsto) y un pedido después de la
  -- medianoche el primer viernes o sábado (el borde de orders_day_start).
  for v_o in
    select g::date as day, extract(dow from g)::int as dow, coalesce(b.closes_at, time '22:00') as closes
      from generate_series(v_desde, v_fin, interval '1 day') g
      left join public.business_hours b on b.weekday = extract(dow from g)::int and b.tenant_id = public.current_tenant_id()
     where extract(dow from g)::int in (5, 6) and not coalesce(b.closed, false)
       and coalesce(b.closes_at, time '22:00') >= time '21:30'
     order by 1
  loop
    if v_o.dow = 6 then
      v_k := 'o|' || v_o.day || '|grande';
      insert into sem_order (id, ref, day, created_at, otype, channel, method, fate, customer, table_no, people, billing)
      values (pg_temp.sem_id(v_k), pg_temp.sem_ref(v_k), v_o.day,
              pg_temp.sem_at(v_o.day, time '19:40' + pg_temp.sem_mins(v_k || '|hora', 0, 40)),
              'restaurante', 'dine_in', 'tarjeta', case when v_first_big then 'sin_comprobante' else 'normal' end,
              'PRUEBA · Mesa larga', v_tables, pg_temp.sem_int(v_k || '|personas', 8, 12),
              case when v_first_big then 'consumidor_final' else 'factura' end);
      v_first_big := false;
    end if;
    if not v_edge_done and v_o.day < v_fin then
      v_k := 'o|' || v_o.day || '|medianoche';
      insert into sem_order (id, ref, day, created_at, otype, channel, method, fate, customer, table_no, people)
      values (pg_temp.sem_id(v_k), pg_temp.sem_ref(v_k), v_o.day, pg_temp.sem_at(v_o.day + 1, time '00:35'),
              'restaurante', 'dine_in', 'efectivo', 'normal', 'PRUEBA · Mesa 3', 3, 2);
      perform pg_temp.sem_set('medianoche', to_jsonb(v_o.day));
      v_edge_done := true;
    end if;
  end loop;

  -- 2.3 Los platos de cada pedido: el primero fuerte (o infantil), los demás
  -- bebidas, acompañantes o extras. La mesa grande pide más y para varios.
  for v_o in select id, fate, customer from sem_order order by created_at, id loop
    v_k := 'l|' || v_o.id;
    if v_o.customer = 'PRUEBA · Mesa larga' then
      v_lines := pg_temp.sem_int(v_k || '|n', 6, 9);
    else
      v_lines := 1 + (pg_temp.sem_r(v_k || '|n1') < 0.6)::int + (pg_temp.sem_r(v_k || '|n2') < 0.3)::int
                   + (pg_temp.sem_r(v_k || '|n3') < 0.1)::int;
    end if;
    for j in 1 .. v_lines loop
      v_grp := case
        when j = 1 then case when pg_temp.sem_r(v_k || '|g' || j) < 0.08 then 'kids' else 'main' end
        when v_o.customer = 'PRUEBA · Mesa larga' and j <= 4 then 'main'
        else case when pg_temp.sem_r(v_k || '|g' || j) < 0.65 then 'drink'
                  when pg_temp.sem_r(v_k || '|g' || j) < 0.90 then 'side' else 'extra' end end;
      v_d := pg_temp.sem_pick(v_k || '|plato' || j, v_grp);
      insert into sem_line (order_id, line_no, menu_item_id, name, variant_label, qty, price)
      values (v_o.id, j, v_d.menu_item_id, v_d.name, v_d.variant_label,
              case
                when v_o.customer = 'PRUEBA · Mesa larga' then pg_temp.sem_int(v_k || '|q' || j, 2, 3)
                when v_d.grp = 'main' then case when pg_temp.sem_r(v_k || '|q' || j) < 0.75 then 1
                                                 when pg_temp.sem_r(v_k || '|q' || j) < 0.95 then 2 else 3 end
                when v_d.grp = 'drink' then pg_temp.sem_int(v_k || '|q' || j, 1, 3)
                when v_d.grp = 'side' then pg_temp.sem_int(v_k || '|q' || j, 1, 2)
                else 1 end,
              v_d.price);
    end loop;
  end loop;
  -- Sobre el tope de consumidor final se piden los datos (el RUC de prueba),
  -- salvo el caso previsto «sin comprobante» (la mesa grande pasa del tope).
  -- Con IVA, el IVA se redondea por línea y la factura puede pasar al pedido
  -- hasta un centavo por línea (F-139, docs/22 §3.9): cerca del tope también.
  update sem_order o set billing = 'factura'
   where o.fate <> 'sin_comprobante' and o.billing = 'consumidor_final'
     and (select sum(l.qty * l.price) + 0.01 * (count(*) + 1) from sem_line l where l.order_id = o.id)
         + o.fee > v_cap;

  -- 2.4 Reservas por cuentas: casi cada viernes, sábado y domingo, con
  -- anticipo por transferencia (la mitad o todo) o sin anticipo (panel);
  -- la mitad de las que no tienen anticipo se cancela antes del día.
  for v_o in
    select g::date as day, extract(dow from g)::int as dow, coalesce(b.closes_at, time '22:00') as closes
      from generate_series(v_desde, v_fin, interval '1 day') g
      left join public.business_hours b on b.weekday = extract(dow from g)::int and b.tenant_id = public.current_tenant_id()
     where extract(dow from g)::int in (0, 5, 6) and not coalesce(b.closed, false)
     order by 1
  loop
    v_k := 'r|' || v_o.day;
    continue when pg_temp.sem_r(v_k) >= 0.85;
    insert into sem_res (id, ref, day, reserved_at, created_at, channel, plan, holder, people, cancelled)
    select pg_temp.sem_id(v_k), pg_temp.sem_ref(v_k), v_o.day, x.at,
           greatest(pg_temp.sem_at(v_desde, time '10:00'),
                    x.at - make_interval(days => pg_temp.sem_int(v_k || '|antes', 2, 9))
                         - pg_temp.sem_mins(v_k || '|hora', 0, 300)),
           x.channel, x.plan,
           'PRUEBA · Familia ' || v_family[pg_temp.sem_int(v_k || '|familia', 1, array_length(v_family, 1))],
           pg_temp.sem_int(v_k || '|personas', 4, 10),
           x.plan = 'ninguno' and pg_temp.sem_r(v_k || '|cancela') < 0.5
      from (select case when v_o.dow = 0 or v_o.closes < time '21:30' then pg_temp.sem_at(v_o.day, time '13:00')
                        else pg_temp.sem_at(v_o.day, time '19:30') end as at,
                   case when pg_temp.sem_r(v_k || '|canal') < 0.7 then 'web' else 'panel' end as channel,
                   case when pg_temp.sem_r(v_k || '|canal') < 0.7
                        then case when pg_temp.sem_r(v_k || '|plan') < 0.6 then 'mitad' else 'total' end
                        else case when pg_temp.sem_r(v_k || '|plan') < 0.5 then 'ninguno' else 'mitad' end end as plan) x;
  end loop;
  -- Una al menos se cancela (la última del panel, o la última): sin anticipo.
  if not exists (select 1 from sem_res where cancelled) and (select count(*) from sem_res) >= 3 then
    update sem_res set channel = 'panel', plan = 'ninguno', cancelled = true
     where id = (select id from sem_res order by (channel = 'panel') desc, reserved_at desc limit 1);
  end if;
  -- Sus cuentas (1 a 3), cada una con su pedido y sus platos pedidos al reservar.
  for v_res in select * from sem_res order by reserved_at loop
    v_k := 'r|' || v_res.day;
    for v_pos in 1 .. pg_temp.sem_int(v_k || '|cuentas', 1, 3) loop
      insert into sem_order (id, ref, day, created_at, otype, channel, method, fate, customer, people, billing,
                             reservation_id, account_id, account_pos)
      values (pg_temp.sem_id(v_k || '|pedido|' || v_pos), pg_temp.sem_ref(v_k || '|pedido|' || v_pos), v_res.day,
              v_res.created_at, 'reserva', case when v_res.channel = 'web' then 'web' else 'dine_in' end,
              case when pg_temp.sem_r(v_k || '|pago|' || v_pos) < 0.5 then 'efectivo' else 'tarjeta' end,
              case when v_res.cancelled then 'cancelada' else 'normal' end,
              'PRUEBA · ' || v_names[1 + (pg_temp.sem_int(v_k || '|nombre', 0, 19) + v_pos * 7) % 20],
              v_res.people, 'consumidor_final', v_res.id, pg_temp.sem_id(v_k || '|cuenta|' || v_pos), v_pos);
      for j in 1 .. pg_temp.sem_int(v_k || '|platos|' || v_pos, 2, 4) loop
        v_grp := case when j = 1 and pg_temp.sem_r(v_k || '|especial|' || v_pos) < 0.3 then 'special'
                      when j <= 2 then 'main' else 'drink' end;
        v_d := pg_temp.sem_pick(v_k || '|plato|' || v_pos || '|' || j, v_grp);
        insert into sem_line (order_id, line_no, menu_item_id, name, variant_label, qty, price, preordered)
        values (pg_temp.sem_id(v_k || '|pedido|' || v_pos), j, v_d.menu_item_id, v_d.name, v_d.variant_label,
                pg_temp.sem_int(v_k || '|cant|' || v_pos || '|' || j, 1, 2), v_d.price, true);
      end loop;
    end loop;
  end loop;
  -- Con una sola cuenta, el pedido va a nombre de quien reserva (create_reservation).
  update sem_order o set customer = r.holder
    from sem_res r
   where o.reservation_id = r.id and (select count(*) from sem_order x where x.reservation_id = r.id) = 1;
  -- Una reserva grande también pasa del tope: con datos (el RUC de prueba),
  -- con el mismo margen del IVA por línea (F-139).
  update sem_order o set billing = 'factura'
   where o.reservation_id is not null and o.billing = 'consumidor_final'
     and (select sum(l.qty * l.price) + 0.01 * count(*) from sem_line l where l.order_id = o.id) > v_cap;
end $$;

-- ---------------------------------------------------------------------
-- §3 · Inventario y compras
-- ---------------------------------------------------------------------
-- Una compra con register_purchase en su fecha (el stock entra con
-- inventory_apply «compra»). La cantidad sube al tamaño de compra de la
-- unidad (medio kilo o litro; una unidad) y el precio sale de p.precios
-- (los de la semilla R37) o del costo promedio, con ±5 % de variación.
create or replace function pg_temp.sem_buy(p_it public.inventory_items, p_qty numeric, p_at timestamptz,
                                           p_urgent boolean) returns void language plpgsql as $$
declare
  v_pack  numeric := case when p_it.unit in ('kg', 'litro') then 0.5 else 1 end;
  v_qty   numeric := ceil(p_qty / v_pack) * v_pack;
  v_base  numeric := coalesce(public.try_numeric(pg_temp.sem_v('precios')->>p_it.name), nullif(p_it.avg_cost, 0), 1);
  v_price numeric;
begin
  if v_qty <= 0 then
    return;
  end if;
  v_price := greatest(round(v_base * (0.95 + 0.10 * pg_temp.sem_r('precio|' || p_it.id || '|' || p_at)::numeric), 2), 0.01);
  insert into sem_purchase
  select (pg_temp.sem_check(public.register_purchase(jsonb_build_object(
      'item_name', p_it.name, 'inventory_item_id', p_it.id, 'quantity', v_qty, 'unit', coalesce(p_it.unit, 'unidad'),
      'unit_price', v_price, 'purchased_at', p_at, 'scope', 'restaurante',
      'notes', pg_temp.sem_note() || case when p_urgent then ' (compra urgente)' else '' end), true),
    'la compra de ' || p_it.name)->>'purchase_id')::uuid;
end $$;

-- Saca stock con inventory_apply en la hora del hecho (venta, merma o
-- cortesía). Si no alcanza (la compra de la semana se quedó corta), compra
-- lo que falta media hora antes, como una compra urgente de la cocina.
create or replace function pg_temp.sem_take(p_item uuid, p_kind text, p_qty numeric, p_order uuid,
                                            p_reason text, p_at timestamptz) returns numeric language plpgsql as $$
declare
  v_r  jsonb;
  v_it public.inventory_items%rowtype;
begin
  if p_qty <= 0 then
    return 0;
  end if;
  v_r := public.inventory_apply(p_item, p_kind, -p_qty, null, p_order, null, p_reason, p_at);
  if v_r->>'error' = 'out_of_stock' then
    select * into v_it from public.inventory_items where id = p_item;
    perform pg_temp.sem_buy(v_it, (p_qty - greatest(coalesce(v_it.quantity, 0), 0)) * 2, p_at - interval '30 minutes', true);
    v_r := public.inventory_apply(p_item, p_kind, -p_qty, null, p_order, null, p_reason, p_at);
  end if;
  perform pg_temp.sem_check(v_r, 'el movimiento de inventario (' || p_kind || ')');
  return coalesce((v_r->>'unit_cost')::numeric, 0);
end $$;

-- Lo que la receta de los platos de un pedido saca del inventario
-- (order_line_stock_needs, la regla de create_order), en la hora dada.
-- Devuelve el stock_consumed del pedido.
create or replace function pg_temp.sem_consume(p_order uuid, p_at timestamptz) returns jsonb language plpgsql as $$
declare
  v_n    record;
  v_used jsonb := '{}'::jsonb;
begin
  for v_n in
    select n.inventory_item_id as item, round(sum(n.needed), 3) as qty
      from public.order_items i cross join lateral public.order_line_stock_needs(i.id, i.quantity) n
     where i.order_id = p_order and i.line_kind = 'normal'
     group by n.inventory_item_id
    having round(sum(n.needed), 3) > 0
     order by n.inventory_item_id
  loop
    perform pg_temp.sem_take(v_n.item, 'venta', v_n.qty, p_order, null, p_at);
    v_used := v_used || jsonb_build_object(v_n.item::text, v_n.qty);
  end loop;
  return case when v_used = '{}'::jsonb then null else v_used end;
end $$;

-- La compra de la semana (el primer día abierto de cada semana): lo que se
-- venderá hasta el próximo lunes por 1,2 (1,5 la primera) menos lo que hay;
-- lo que no es inventario (carbón, desechables y, cada dos semanas, el gas)
-- y el súper de la casa (hogar).
create or replace function pg_temp.sem_weekly_purchase(p_day date, p_first boolean) returns void language plpgsql as $$
declare
  v_to     date := (date_trunc('week', p_day) + interval '7 days')::date;
  v_at     timestamptz := pg_temp.sem_at(p_day, time '08:30');
  v_factor numeric := case when p_first then 1.5 else 1.2 end;
  v_n      record;
  v_it     public.inventory_items%rowtype;
  v_x      record;
begin
  for v_n in
    select r.inventory_item_id as id, sum(l.qty * r.quantity_needed) as need
      from sem_line l
      join sem_order o on o.id = l.order_id
      join public.recipes r on r.menu_item_id = l.menu_item_id
     where o.day >= p_day and o.day < v_to and o.fate <> 'cancelada'
     group by r.inventory_item_id
     order by r.inventory_item_id
  loop
    select * into v_it from public.inventory_items where id = v_n.id;
    perform pg_temp.sem_buy(v_it, v_n.need * v_factor - greatest(coalesce(v_it.quantity, 0), 0), v_at, false);
  end loop;
  for v_x in
    select * from (values
      ('PRUEBA · Carbón vegetal (saco)', 2::numeric, 'saco', 9.50::numeric, 'restaurante', true),
      ('PRUEBA · Desechables para llevar', 1, 'paquete', 14.00, 'restaurante', true),
      ('PRUEBA · Gas industrial (cilindro)', 1, 'cilindro', 32.00, 'restaurante', extract(week from p_day)::int % 2 = 0),
      ('PRUEBA · Supermercado de la casa', 1, 'compra',
       pg_temp.sem_money('hogar|' || p_day, 55, 75), 'hogar', true)) t(name, qty, unit, price, scope, buy)
     where t.buy
  loop
    insert into sem_purchase
    select (pg_temp.sem_check(public.register_purchase(jsonb_build_object(
        'item_name', v_x.name, 'quantity', v_x.qty, 'unit', v_x.unit, 'unit_price', v_x.price,
        'purchased_at', v_at + interval '20 minutes', 'scope', v_x.scope, 'notes', pg_temp.sem_note()), false),
      'la compra de ' || v_x.name)->>'purchase_id')::uuid;
  end loop;
end $$;

-- Una merma de vez en cuando (inventory_apply «merma», sin pedido).
create or replace function pg_temp.sem_waste(p_day date) returns void language plpgsql as $$
declare
  v_k       text := 'm|' || p_day;
  v_reasons text[] := array['se dañó en la cámara', 'venció', 'se cayó en la cocina'];
  v_it      public.inventory_items%rowtype;
begin
  if pg_temp.sem_r(v_k) >= 0.2 then
    return;
  end if;
  select * into v_it from public.inventory_items i
   where i.archived_at is null and i.quantity > case when i.unit in ('kg', 'litro') then 0.5 else 2 end
   order by md5(current_setting('sembrador.semilla') || v_k || i.id::text) limit 1;
  if not found then
    return;
  end if;
  perform pg_temp.sem_take(v_it.id, 'merma',
    case when v_it.unit in ('kg', 'litro') then round(least(v_it.quantity * 0.1, 0.5), 3) else 1 end, null,
    'PRUEBA · merma: ' || v_reasons[pg_temp.sem_int(v_k || '|motivo', 1, 3)], pg_temp.sem_at(p_day, time '21:40'));
end $$;

-- ---------------------------------------------------------------------
-- §4 · El turno de caja del día
-- ---------------------------------------------------------------------
-- El turno abre con lo que se contó al cerrar el anterior (el primero, con
-- 50). Entra ya cerrado, con lo esperado y lo contado en cero, y se cuenta
-- al final del día (sem_shift_close), como pg_temp.session y
-- pg_temp.settle de verificar-contabilidad.sql: un turno «abierto» chocaría
-- con el del dueño de hoy (un turno abierto por persona y por caja).
create or replace function pg_temp.sem_shift_open(p_day date, p_opens time, p_closes time) returns void
language plpgsql as $$
declare
  v_id    uuid := pg_temp.sem_id('turno|' || p_day);
  v_prev  uuid := (select id from sem_shift where day < p_day order by day desc limit 1);
  v_float numeric := coalesce((select counted_cash from public.cash_sessions where id = v_prev), 50);
  v_open  timestamptz := pg_temp.sem_at(p_day, p_opens) - interval '25 minutes';
  v_close timestamptz := case when p_day = pg_temp.sem_date('medianoche') then pg_temp.sem_at(p_day + 1, time '02:00')
                              else pg_temp.sem_at(p_day, p_closes) + interval '45 minutes' end;
begin
  insert into public.cash_sessions (id, cash_register_id, branch_id, opened_by, opened_at, opening_float, status,
                                    expected_cash, counted_cash, difference, closed_by, closed_at, forced, needs_review)
  values (v_id, pg_temp.sem_uuid('pos'), pg_temp.sem_uuid('branch'), pg_temp.sem_uuid('actor'), v_open, v_float,
          'closed', 0, 0, 0, pg_temp.sem_uuid('actor'), v_close, false, false);
  insert into sem_shift values (p_day, v_id, v_open, v_close, v_float);
end $$;

-- Al cerrar: los gastos menores del día (0 a 2), el pago a los motorizados
-- de sus envíos, el retiro para depositar que deja unos 50 de fondo, y el
-- conteo (cash_close): casi siempre cuadra; a veces falta o sobra algo, y de
-- vez en cuando falta más que el umbral y el dueño lo revisa al otro día.
create or replace function pg_temp.sem_shift_close(p_day date) returns void language plpgsql as $$
declare
  c_float   constant numeric := 50;
  c_reasons constant text[] := array['PRUEBA · Hielo para las bebidas', 'PRUEBA · Productos de limpieza',
                                     'PRUEBA · Taxi a la distribuidora'];
  v_s       sem_shift%rowtype;
  v_actor   uuid := pg_temp.sem_uuid('actor');
  v_k       text := 't|' || p_day;
  v_drivers numeric;
  v_exp     numeric;
  v_w       numeric;
  v_r       double precision;
  v_diff    numeric;
  v_review  boolean;
  i         int;
begin
  select * into v_s from sem_shift where day = p_day;
  for i in 1 .. (pg_temp.sem_r(v_k || '|salida1') < 0.35)::int + (pg_temp.sem_r(v_k || '|salida2') < 0.10)::int loop
    insert into public.cash_movements (id, session_id, kind, amount, reason, created_by, created_at, needs_approval)
    values (pg_temp.sem_id(v_k || '|salida|' || i), v_s.id, 'out', pg_temp.sem_money(v_k || '|monto|' || i, 3, 12),
            c_reasons[pg_temp.sem_int(v_k || '|motivo|' || i, 1, 3)], v_actor,
            v_s.opened_at + interval '2 hours' + pg_temp.sem_mins(v_k || '|hora|' || i, 0, 240), false);
  end loop;
  select coalesce(sum(d.driver_cost), 0) into v_drivers
    from public.order_delivery d join sem_order o on o.id = d.order_id
   where o.day = p_day and d.dispatched_at is not null;
  if v_drivers > 0 then
    insert into public.cash_movements (id, session_id, kind, amount, reason, created_by, created_at, needs_approval)
    values (pg_temp.sem_id(v_k || '|motos'), v_s.id, 'out', v_drivers, 'PRUEBA · Pago a motorizados del día', v_actor,
            v_s.closes_at - interval '15 minutes', false);
  end if;
  v_exp := public.cash_expected(v_s.id);
  v_w := floor(v_exp - c_float);
  if v_w >= 1 then
    insert into public.cash_movements (id, session_id, kind, amount, reason, created_by, created_at, needs_approval)
    values (pg_temp.sem_id(v_k || '|retiro'), v_s.id, 'withdrawal', v_w, 'PRUEBA · Retiro para depositar', v_actor,
            v_s.closes_at - interval '10 minutes', false);
    v_exp := public.cash_expected(v_s.id);
  end if;
  v_r := pg_temp.sem_r(v_k || '|cuadre');
  v_diff := case when v_r < 0.80 then 0
                 when v_r < 0.93 then -pg_temp.sem_money(v_k || '|dif', 0.05, 1.50)
                 when v_r < 0.985 then pg_temp.sem_money(v_k || '|dif', 0.05, 1.00)
                 else -pg_temp.sem_money(v_k || '|dif', 5.50, 8.00) end;
  v_diff := greatest(v_diff, -v_exp);
  v_review := abs(v_diff) > public.cash_setting('cash_difference_threshold', 5);
  update public.cash_sessions
     set expected_cash = v_exp, counted_cash = v_exp + v_diff, difference = v_diff, needs_review = v_review,
         reviewed_by = case when v_review then v_actor end,
         reviewed_at = case when v_review then least(pg_temp.sem_at(p_day + 1, time '10:15'), now()) end,
         review_note = case when v_review then 'PRUEBA · Faltante revisado: un vuelto mal dado en la noche.' end
   where id = v_s.id;
  insert into public.cash_counts (session_id, attempt, counted, counted_by, created_at)
  values (v_s.id, 1, v_exp + v_diff, v_actor, v_s.closes_at);
end $$;

-- ---------------------------------------------------------------------
-- §5 · La factura del cobro y sus notas de crédito (SRI simulado)
-- ---------------------------------------------------------------------
-- Lo que deja sri-invoices al firmar, enviar y autorizar
-- (record_invoice_result), con las horas del cobro: autorizada (firma,
-- recepción y autorización) o devuelta (con un mensaje real del SRI: 35, 39
-- o 52). Nunca «pendiente», «firmada» ni «recibida»: el reloj sri-dispatch
-- (cada minuto) mandaría esas al SRI, y una copia local puede tener la firma
-- real y el SRI de pruebas de verdad (docs/22 §3.4).
create or replace function pg_temp.sem_sri_state(p_inv uuid, p_at timestamptz, p_status text, p_key text)
returns void language plpgsql as $$
declare
  v_t1   timestamptz := p_at + interval '4 seconds';
  v_t2   timestamptz := p_at + interval '19 seconds';
  v_t3   timestamptz := p_at + make_interval(secs => 35 + floor(85 * pg_temp.sem_r(p_key || '|segundos'))::int);
  v_msgs jsonb;
begin
  insert into public.electronic_invoice_attempts (invoice_id, at, service, outcome, messages, origin)
  values (p_inv, v_t1, 'firma', 'firmada', '[]'::jsonb, 'cobro');
  if p_status = 'devuelta' then
    v_msgs := jsonb_build_array(case pg_temp.sem_int(p_key || '|motivo', 1, 3)
      when 1 then jsonb_build_object('identificador', '35', 'mensaje', 'ARCHIVO NO CUMPLE ESTRUCTURA XML',
                    'informacionAdicional', 'PRUEBA · error en la estructura del comprobante (dato sembrado)', 'tipo', 'ERROR')
      when 2 then jsonb_build_object('identificador', '39', 'mensaje', 'FIRMA INVALIDA',
                    'informacionAdicional', 'PRUEBA · la firma electrónica no es válida (dato sembrado)', 'tipo', 'ERROR')
      else jsonb_build_object('identificador', '52', 'mensaje', 'ERROR EN DIFERENCIAS',
                    'informacionAdicional', 'PRUEBA · los totales no cuadran (dato sembrado)', 'tipo', 'ERROR') end);
    insert into public.electronic_invoice_attempts (invoice_id, at, service, outcome, messages, origin)
    values (p_inv, v_t2, 'recepcion', 'DEVUELTA', v_msgs, 'cobro');
    update public.electronic_invoices
       set status = 'devuelta', attempts = 2, sent_at = v_t2, rejected_at = v_t2, sri_messages = v_msgs,
           next_attempt_at = null, claimed_until = null
     where id = p_inv;
    return;
  end if;
  insert into public.electronic_invoice_attempts (invoice_id, at, service, outcome, messages, origin)
  values (p_inv, v_t2, 'recepcion', 'RECIBIDA', '[]'::jsonb, 'cobro'),
         (p_inv, v_t3, 'autorizacion', 'AUTORIZADO', '[]'::jsonb, 'cobro');
  update public.electronic_invoices
     set status = 'autorizada', attempts = 3, sent_at = v_t2, authorized_at = v_t3,
         authorization_number = access_key, sri_messages = '[]'::jsonb, next_attempt_at = null, claimed_until = null
   where id = p_inv;
end $$;

-- La factura del cobro: prepare_invoice (líneas, totales, formas de pago y
-- numeración reales) y después la fecha del cobro: fecha de emisión, clave
-- de acceso (fecha y código numérico deterministas, dígito verificador de
-- sri_access_key_check_digit) y el estado del SRI: autorizada o, en la
-- última semana, alguna devuelta. Un pedido que
-- debía quedar sin comprobante (sobre el tope, sin datos) deja su fila en
-- uninvoiced_sales con el mensaje real de la base, como orders_auto_invoice.
create or replace function pg_temp.sem_invoice(p_order uuid, p_at timestamptz, p_expect_fail boolean default false)
returns uuid language plpgsql as $$
declare
  v_r     jsonb;
  v_inv   public.electronic_invoices%rowtype;
  v_day   date := pg_temp.sem_local(p_at);
  v_fin   date := pg_temp.sem_date('fin');
  v_rs    double precision := pg_temp.sem_r('sri|' || p_order);
  v_key48 text;
begin
  perform set_config('ojo.invoice_auto', '1', true);
  v_r := public.prepare_invoice(p_order);
  perform set_config('ojo.invoice_auto', '', true);
  if coalesce(v_r->>'ok', 'false') <> 'true' then
    if not p_expect_fail then
      raise exception 'sembrador: la factura del pedido % no salió: %', p_order, v_r;
    end if;
    insert into public.uninvoiced_sales (order_id, tenant_id, branch_id, error, message, attempts,
                                         first_failed_at, last_attempt_at)
    select o.id, coalesce(b.tenant_id, public.current_tenant_id()), o.branch_id,
           left(coalesce(nullif(v_r->>'error', ''), 'internal_error'), 40),
           left(coalesce(nullif(btrim(v_r->>'message'), ''), 'No se pudo preparar la factura.'), 300), 1, p_at, p_at
      from public.orders o left join public.branches b on b.id = o.branch_id
     where o.id = p_order;
    return null;
  end if;
  if p_expect_fail then
    raise exception 'sembrador: el pedido % debía quedar sin comprobante y se facturó', p_order;
  end if;
  select * into v_inv from public.electronic_invoices where id = (v_r->>'invoice_id')::uuid;
  v_key48 := to_char(v_day, 'DDMMYYYY') || substr(v_inv.access_key, 9, 31)
          || lpad(floor(pg_temp.sem_r('clave|' || p_order) * 100000000)::bigint::text, 8, '0') || '1';
  update public.electronic_invoices
     set issue_date = v_day, access_key = v_key48 || public.sri_access_key_check_digit(v_key48)::text,
         created_at = p_at, created_by = pg_temp.sem_uuid('actor')
   where id = v_inv.id;
  perform pg_temp.sem_sri_state(v_inv.id, p_at,
    case when v_day >= v_fin - 6 and v_rs < 0.03 then 'devuelta' else 'autorizada' end,
    'sri|' || p_order);
  return v_inv.id;
end $$;

-- La nota de crédito completa de una factura con datos (issue_credit_note):
-- el comprobante 04 del punto de notas de la misma caja, que copia las
-- líneas de la factura, autorizado por el SRI simulado.
create or replace function pg_temp.sem_credit_note(p_invoice uuid, p_at timestamptz, p_reason text) returns uuid
language plpgsql as $$
declare
  v_inv   public.electronic_invoices%rowtype;
  v_point public.sri_emission_points%rowtype;
  v_key48 text;
  v_id    uuid;
begin
  select * into v_inv from public.electronic_invoices where id = p_invoice;
  select p.* into v_point from public.sri_emission_points p
   where p.cash_register_id = (select cash_register_id from public.sri_emission_points where id = v_inv.emission_point_id)
     and p.environment = v_inv.environment and p.doc_type = '04'
   for update;
  if v_point.id is null then
    raise exception 'sembrador: la caja de la factura % no tiene punto de notas de crédito', p_invoice;
  end if;
  update public.sri_emission_points set next_sequential = next_sequential + 1 where id = v_point.id;
  v_key48 := to_char(pg_temp.sem_local(p_at), 'DDMMYYYY') || '04' || substr(v_inv.access_key, 11, 14)
          || v_inv.establishment_code || v_point.code || lpad(v_point.next_sequential::text, 9, '0')
          || lpad(floor(pg_temp.sem_r('clave-nota|' || v_inv.order_id) * 100000000)::bigint::text, 8, '0') || '1';
  insert into public.electronic_invoices (order_id, customer_id, legal_entity_id, emission_point_id, environment, doc_type,
    establishment_code, emission_point_code, sequential, access_key, issue_date, issuer, buyer_id_type, buyer_id,
    buyer_name, buyer_address, buyer_email, subtotal, total_discount, tax_total, tip, total, payment_code,
    totals_by_rate, modifies_invoice_id, modified_number, modified_issue_date, reason, created_by, created_at, keep_until)
  values (v_inv.order_id, v_inv.customer_id, v_inv.legal_entity_id, v_point.id, v_inv.environment, '04',
    v_inv.establishment_code, v_point.code, v_point.next_sequential,
    v_key48 || public.sri_access_key_check_digit(v_key48)::text, pg_temp.sem_local(p_at), v_inv.issuer,
    v_inv.buyer_id_type, v_inv.buyer_id, v_inv.buyer_name, v_inv.buyer_address, v_inv.buyer_email, v_inv.subtotal,
    v_inv.total_discount, v_inv.tax_total, v_inv.tip, v_inv.total, v_inv.payment_code, v_inv.totals_by_rate, v_inv.id,
    v_inv.establishment_code || '-' || v_inv.emission_point_code || '-' || lpad(v_inv.sequential::text, 9, '0'),
    v_inv.issue_date, p_reason, pg_temp.sem_uuid('actor'), p_at, v_inv.keep_until)
  returning id into v_id;
  insert into public.electronic_invoice_lines (invoice_id, line_no, main_code, description, quantity, unit_price,
    discount, subtotal, tax_code, rate_code, rate, tax_base, tax_value, order_item_id, modifies_line_no)
  select v_id, line_no, main_code, description, quantity, unit_price, discount, subtotal, tax_code, rate_code, rate,
         tax_base, tax_value, order_item_id, line_no
    from public.electronic_invoice_lines where invoice_id = v_inv.id;
  perform pg_temp.sem_sri_state(v_id, p_at, 'autorizada', 'nota|' || v_inv.order_id);
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- §6 · Lo que le pasa a un pedido después: devolución, plato rehecho,
-- cortesía y plato quitado (las filas de decide_refund, correct_order_item,
-- add_courtesy_item y order_remove_item, con la hora del hecho)
-- ---------------------------------------------------------------------
create or replace function pg_temp.sem_event(p_order uuid, p_at timestamptz, p_actor uuid, p_event text,
  p_from text, p_to text, p_from_pay text, p_to_pay text, p_method text, p_total numeric, p_session uuid,
  p_reason text default null, p_note text default null) returns void language sql as $$
  insert into public.order_events (order_id, at, actor, event, from_status, to_status, from_payment, to_payment,
                                   payment_method, total, cash_session_id, reason_code, note)
  values (p_order, p_at, p_actor, p_event, p_from::public.order_status, p_to::public.order_status,
          p_from_pay::public.payment_status, p_to_pay::public.payment_status, p_method, p_total, p_session,
          p_reason, p_note);
$$;

create or replace function pg_temp.sem_tenant() returns uuid language sql stable as $$
  select coalesce((select tenant_id from public.branches where id = pg_temp.sem_uuid('branch')), public.current_tenant_id());
$$;

-- Cobrado y cancelado antes de que la cocina empiece (request_refund +
-- decide_refund «cancel»): la solicitud autorizada, la devolución completa
-- (sin movimiento de caja: el efectivo sale del mismo turno que lo cobró),
-- el pedido cancelado y reembolsado, el stock de vuelta, y la nota de
-- crédito si la factura llevó datos o la solicitud bloqueada si fue a
-- consumidor final (orders_credit_note_request).
create or replace function pg_temp.sem_refund_cancel(p_order uuid, p_at timestamptz) returns void language plpgsql as $$
declare
  v_o      public.orders%rowtype;
  v_actor  uuid := pg_temp.sem_uuid('actor');
  v_reason text := case when pg_temp.sem_r('devolucion|' || p_order) < 0.6 then 'customer_request' else 'duplicate' end;
  v_req    uuid := pg_temp.sem_id('solicitud|' || p_order);
  v_refund uuid := pg_temp.sem_id('devolucion|' || p_order);
  v_done   timestamptz := p_at + interval '2 minutes';
  v_inv    public.electronic_invoices%rowtype;
  v_cn     uuid;
  v_kv     record;
begin
  select * into v_o from public.orders where id = p_order;
  insert into public.order_refunds (id, tenant_id, order_id, kind, amount, method, cash_session_id, cash_movement_id,
                                    reason_code, authorized_by, requested_by, created_at)
  values (v_refund, pg_temp.sem_tenant(), p_order, 'full', v_o.total, v_o.payment_method::text, v_o.cash_session_id,
          null, v_reason, v_actor, v_actor, v_done);
  insert into public.refund_requests (id, tenant_id, branch_id, order_id, kind, amount, method, reason_code,
                                      cash_session_id, requested_by, requested_at, status, decided_by, decided_at, refund_id)
  values (v_req, pg_temp.sem_tenant(), v_o.branch_id, p_order, 'cancel', v_o.total, v_o.payment_method::text, v_reason,
          case when v_o.payment_method = 'efectivo' then v_o.cash_session_id end, v_actor, p_at, 'autorizada', v_actor,
          v_done, v_refund);
  update public.orders
     set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = v_reason, cancelled_by = v_actor,
         payment_status = 'reembolsada', state_changed_at = v_done,
         stock_restored_at = case when stock_consumed is not null then v_done end
   where id = p_order;
  perform pg_temp.sem_event(p_order, v_done, v_actor, 'estado', v_o.status::text, 'cancelada', null, null,
                            v_o.payment_method::text, v_o.total, v_o.cash_session_id, v_reason);
  perform pg_temp.sem_event(p_order, v_done, v_actor, 'pago', null, null, 'pagada', 'reembolsada',
                            v_o.payment_method::text, v_o.total, v_o.cash_session_id, v_reason);
  for v_kv in select key::uuid as item, value::numeric as qty from jsonb_each_text(coalesce(v_o.stock_consumed, '{}'))
               order by key loop
    perform pg_temp.sem_check(public.inventory_apply(v_kv.item, 'devolucion', v_kv.qty, null, p_order, null,
                                                     'Pedido cancelado', v_done), 'el stock de vuelta');
  end loop;
  select * into v_inv from public.electronic_invoices where order_id = p_order and doc_type = '01';
  if not found then
    return;
  end if;
  if v_inv.buyer_id_type = '07' then
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, note, created_at)
    values (v_inv.tenant_id, v_inv.id, p_order, 'cancelada', 'bloqueada',
            'La factura fue a consumidor final: desde 2026 no admite nota de crédito (SRI). '
            || 'La devolución se registra solo en el pedido.', v_done);
  elsif v_inv.status = 'autorizada' then
    v_cn := pg_temp.sem_credit_note(v_inv.id, v_done + pg_temp.sem_mins('nota|' || p_order, 40, 90),
                                    'Devolución del pedido cancelado');
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, credit_note_id,
                                             created_at, decided_at, decided_by)
    values (v_inv.tenant_id, v_inv.id, p_order, 'cancelada', 'emitida', v_cn, v_done,
            (select created_at from public.electronic_invoices where id = v_cn), v_actor);
  else
    insert into public.credit_note_requests (tenant_id, invoice_id, order_id, cause, status, created_at)
    values (v_inv.tenant_id, v_inv.id, p_order, 'cancelada', 'pendiente', v_done);
  end if;
end $$;

-- Rehacer una unidad del primer plato (correct_order_item): lo que la
-- cocina vuelve a usar va a merma; el total y la factura no cambian.
create or replace function pg_temp.sem_remake(p_order uuid, p_at timestamptz, p_done timestamptz) returns void
language plpgsql as $$
declare
  v_line   public.order_items%rowtype;
  v_n      record;
  v_cost   numeric := 0;
  v_reason text := (array['wrong_dish', 'defective', 'quality'])[pg_temp.sem_int('rehacer|' || p_order, 1, 3)];
  v_label  text;
begin
  select * into v_line from public.order_items where order_id = p_order and line_kind = 'normal'
   order by created_at, id limit 1;
  v_label := format('Rehacer %s× %s', 1, v_line.name);
  for v_n in select * from public.order_line_stock_needs(v_line.id, 1) order by inventory_item_id loop
    v_cost := v_cost + v_n.needed * pg_temp.sem_take(v_n.inventory_item_id, 'merma', v_n.needed, p_order, v_label, p_at);
  end loop;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, authorized_by, status, created_at, closed_at)
  values (pg_temp.sem_tenant(), p_order, v_line.id, 'remake',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity, 'line_kind', v_line.line_kind),
          1, round(v_cost, 2), v_reason, pg_temp.sem_uuid('actor'), 'entregado', p_at, p_done);
  insert into public.order_events (order_id, at, event, actor, note, reason_code)
  values (p_order, p_at, 'ajuste', pg_temp.sem_uuid('actor'), v_label, v_reason);
end $$;

-- Una cortesía (add_courtesy_item): un acompañante, bebida o extra a 0, lo
-- que usa va a «cortesía» en el inventario.
create or replace function pg_temp.sem_courtesy(p_order uuid, p_at timestamptz, p_done timestamptz) returns void
language plpgsql as $$
declare
  v_d      sem_dish;
  v_line   uuid := pg_temp.sem_id('cortesia|' || p_order);
  v_n      record;
  v_cost   numeric := 0;
  v_reason text := (array['service_recovery', 'regular_customer', 'promotion', 'guest'])[pg_temp.sem_int('cortesia|' || p_order, 1, 4)];
  v_label  text;
  v_price  numeric;
begin
  v_d := pg_temp.sem_pick('cortesia|plato|' || p_order,
                          (array['side', 'drink', 'extra'])[pg_temp.sem_int('cortesia|grupo|' || p_order, 1, 3)]);
  v_label := format('Cortesía %s× %s', 1, v_d.name);
  v_price := (select price from public.menu_items where id = v_d.menu_item_id);
  insert into public.order_items (id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal,
                                  line_kind, created_at)
  values (v_line, p_order, v_d.menu_item_id, left(v_d.name, 140), left(v_d.variant_label, 40), 1, 0, 0, 'cortesia', p_at);
  for v_n in select * from public.order_line_stock_needs(v_line, 1) order by inventory_item_id loop
    v_cost := v_cost + v_n.needed * pg_temp.sem_take(v_n.inventory_item_id, 'cortesia', v_n.needed, p_order, v_label, p_at);
  end loop;
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost,
                                        reason_code, authorized_by, status, created_at, closed_at)
  values (pg_temp.sem_tenant(), p_order, v_line, 'courtesy',
          jsonb_build_object('menu_item_id', v_d.menu_item_id, 'name', v_d.name, 'variant_label', v_d.variant_label,
                             'menu_price', v_price),
          1, round(v_cost, 2), v_reason, pg_temp.sem_uuid('actor'), 'entregado', p_at, p_done);
  insert into public.order_events (order_id, at, event, actor, note, reason_code)
  values (p_order, p_at, 'ajuste', pg_temp.sem_uuid('actor'), v_label, v_reason);
end $$;

-- Quitar una unidad del plato más caro de un pedido cobrado y ya servido
-- (decide_refund «removal» + order_remove_item): devolución parcial del
-- mismo turno (sin movimiento de caja), lo preparado vuelve al inventario
-- y sale como merma, la línea baja (o queda «quitada») y el total también.
-- Va a consumidor final: esa factura no admite nota de crédito.
create or replace function pg_temp.sem_remove(p_order uuid, p_at timestamptz) returns void language plpgsql as $$
declare
  v_o      public.orders%rowtype;
  v_line   public.order_items%rowtype;
  v_actor  uuid := pg_temp.sem_uuid('actor');
  v_reason text := (array['defective_not_replaceable', 'rejected_replacement'])[pg_temp.sem_int('quitar|' || p_order, 1, 2)];
  v_done   timestamptz := p_at + interval '3 minutes';
  v_req    uuid := pg_temp.sem_id('solicitud-quitar|' || p_order);
  v_refund uuid := pg_temp.sem_id('devolucion-quitar|' || p_order);
  v_used   jsonb;
  v_n      record;
  v_take   numeric;
  v_amount numeric;
begin
  select * into v_o from public.orders where id = p_order;
  v_used := coalesce(v_o.stock_consumed, '{}'::jsonb);
  select * into v_line from public.order_items where order_id = p_order and line_kind = 'normal'
   order by unit_price desc, created_at, id limit 1;
  v_amount := v_line.unit_price;
  for v_n in select * from public.order_line_stock_needs(v_line.id, 1) order by inventory_item_id loop
    v_take := least(v_n.needed, coalesce((v_used->>v_n.inventory_item_id::text)::numeric, 0));
    continue when v_take <= 0;
    perform pg_temp.sem_check(public.inventory_apply(v_n.inventory_item_id, 'devolucion', v_take,
      (select avg_cost from public.inventory_items where id = v_n.inventory_item_id), p_order, null, 'Plato quitado',
      v_done), 'el plato quitado');
    perform pg_temp.sem_take(v_n.inventory_item_id, 'merma', v_take, p_order, 'Merma: plato quitado ya preparado', v_done);
    v_used := jsonb_set(v_used, array[v_n.inventory_item_id::text],
                        to_jsonb(round(coalesce((v_used->>v_n.inventory_item_id::text)::numeric, 0) - v_take, 3)));
  end loop;
  if v_line.quantity > 1 then
    update public.order_items set quantity = quantity - 1, subtotal = round(unit_price * (quantity - 1), 2)
     where id = v_line.id;
  else
    update public.order_items set line_kind = 'quitada', subtotal = 0 where id = v_line.id;
  end if;
  update public.orders set subtotal = subtotal - v_amount, total = total - v_amount,
         stock_consumed = case when v_used = '{}'::jsonb then null else v_used end
   where id = p_order;
  insert into public.order_refunds (id, tenant_id, order_id, kind, amount, method, cash_session_id, cash_movement_id,
                                    reason_code, authorized_by, requested_by, created_at)
  values (v_refund, pg_temp.sem_tenant(), p_order, 'partial', v_amount, v_o.payment_method::text, v_o.cash_session_id,
          null, v_reason, v_actor, v_actor, v_done);
  insert into public.refund_requests (id, tenant_id, branch_id, order_id, kind, amount, method, reason_code,
                                      cash_session_id, requested_by, requested_at, status, decided_by, decided_at,
                                      refund_id, order_item_id, quantity)
  values (v_req, pg_temp.sem_tenant(), v_o.branch_id, p_order, 'removal', v_amount, v_o.payment_method::text, v_reason,
          case when v_o.payment_method = 'efectivo' then v_o.cash_session_id end, v_actor, p_at, 'autorizada', v_actor,
          v_done, v_refund, v_line.id, 1);
  insert into public.order_adjustments (tenant_id, order_id, order_item_id, kind, item_snapshot, quantity, cost, amount,
                                        refund_request_id, reason_code, authorized_by, status, created_at, closed_at)
  values (pg_temp.sem_tenant(), p_order, v_line.id, 'removal',
          jsonb_build_object('menu_item_id', v_line.menu_item_id, 'name', v_line.name,
                             'variant_label', v_line.variant_label, 'modifiers_label', v_line.modifiers_label,
                             'unit_price', v_line.unit_price, 'quantity', v_line.quantity),
          1, 0, v_amount, v_req, v_reason, v_actor, 'aplicado', v_done, v_done);
  insert into public.order_events (order_id, at, event, actor, note, reason_code, total, payment_method)
  values (p_order, v_done, 'ajuste', v_actor,
          left(format('Quitado %s× %s (devolución de %s)', 1, v_line.name, v_amount), 300), v_reason, v_amount,
          v_o.payment_method::text);
end $$;

-- ---------------------------------------------------------------------
-- §7 · Un pedido del día y una reserva, con su historia
-- ---------------------------------------------------------------------
-- Un pedido del plan, como lo dejarían create_order, el panel de Órdenes,
-- dispatch_order, confirm_payment y el cobro: sus platos, el stock al
-- crearse, los eventos escalonados (nueva → preparando → en camino o lista →
-- entregado; el pago aparte), el envío con su motorizado, el turno si se
-- cobró en efectivo y la factura del cobro. Después, su destino: impago,
-- cancelado sin cobrar, devuelto, rehecho, con cortesía o con un plato
-- quitado.
--
-- D96: el punto de un domicilio, a su distancia sembrada desde la sucursal
-- principal (o desde el negocio si la sucursal no tiene coordenadas, la
-- misma caída que delivery_origin), con un rumbo fijo por pedido y, si cae
-- fuera de los sectores activos, girando 90° cada vez. El sector y la celda
-- los da delivery_location_info, la regla de la app (zona activa que lo
-- contiene o a 30 m, celda de 0,005°), nunca una copia. Sin origen, o si
-- ningún rumbo cae en un sector, una fila de nulos: el domicilio queda sin
-- sector, como en una base sin coordenadas (la CI).
create or replace function pg_temp.sem_delivery_point(p_key text, p_km numeric)
returns table (lat numeric, lng numeric, zone_id uuid, cell_id text) language plpgsql stable as $$
declare
  c_tries    constant int := 4;
  c_turn_deg constant int := 90;
  c_full_deg constant int := 360;
  c_m_per_km constant numeric := 1000;
  c_decimals constant int := 4;
  c_srid     constant int := 4326;
  v_lat  numeric;
  v_lng  numeric;
  v_az   int := pg_temp.sem_int(p_key || '|rumbo', 0, c_full_deg - 1);
  v_pt   extensions.geometry;
  v_y    numeric;
  v_x    numeric;
  v_info jsonb;
  k      int;
begin
  select coalesce(b.lat, bp.lat), coalesce(b.lng, bp.lng) into v_lat, v_lng
    from public.branches b
    left join public.business_profile bp on bp.tenant_id = b.tenant_id
   where b.id = pg_temp.sem_uuid('branch');
  if v_lat is not null and v_lng is not null and p_km is not null then
    for k in 0 .. c_tries - 1 loop
      v_pt := extensions.st_project(
                extensions.st_setsrid(extensions.st_makepoint(v_lng::float8, v_lat::float8), c_srid)::extensions.geography,
                (p_km * c_m_per_km)::float8,
                radians(((v_az + c_turn_deg * k) % c_full_deg)::float8))::extensions.geometry;
      v_y := round(extensions.st_y(v_pt)::numeric, c_decimals);
      v_x := round(extensions.st_x(v_pt)::numeric, c_decimals);
      v_info := public.delivery_location_info(v_y, v_x);
      if v_info->>'ok' = 'true' then
        return query select v_y, v_x, (v_info->>'zone_id')::uuid, v_info->>'cell_id';
        return;
      end if;
    end loop;
  end if;
  return query select null::numeric, null::numeric, null::uuid, null::text;
end $$;

create or replace function pg_temp.sem_put_order(p_id uuid) returns void language plpgsql as $$
declare
  o          sem_order%rowtype;
  v_s        sem_shift%rowtype;
  v_actor    uuid := pg_temp.sem_uuid('actor');
  v_k        text := 'p|' || p_id;
  v_web      boolean;
  v_creator  uuid;
  v_sub      numeric(12,2);
  v_total    numeric(12,2);
  v_t0       timestamptz;
  v_prep     timestamptz;
  v_mid      timestamptz;
  v_done     timestamptz;
  v_paid     timestamptz;
  v_cancel   timestamptz;
  v_paid_now boolean;
  v_status   text;
  v_pay      text;
  v_method   text;
  v_session  uuid;
  v_reason   text;
  v_used     jsonb;
  v_pt       record;
begin
  select * into o from sem_order where id = p_id;
  select * into v_s from sem_shift where day = o.day;
  v_web := o.channel = 'web';
  v_creator := case when v_web then null else v_actor end;
  v_sub := (select coalesce(sum(qty * price), 0) from sem_line where order_id = o.id);
  v_total := v_sub + o.fee;
  v_t0 := o.created_at;
  v_prep := v_t0 + pg_temp.sem_mins(v_k || '|prep', 3, 8);
  if o.otype = 'domicilio' then
    v_mid := v_prep + pg_temp.sem_mins(v_k || '|despacho', 12, 22);
    v_done := v_mid + pg_temp.sem_mins(v_k || '|entrega', 12, 30);
  elsif o.otype = 'para_llevar' then
    v_mid := v_prep + pg_temp.sem_mins(v_k || '|lista', 10, 18);
    v_done := v_mid + pg_temp.sem_mins(v_k || '|retiro', 3, 15);
  else
    v_done := v_prep + pg_temp.sem_mins(v_k || '|servido', 15, 30);
  end if;
  -- Para llevar en el local se cobra al pedir; por transferencia, al verla;
  -- en la mesa, al pedir la cuenta; a domicilio en efectivo, al entregar.
  v_paid_now := o.otype = 'para_llevar' and not v_web and o.fate not in ('impaga', 'cancelada');
  v_paid := case
    when o.fate in ('impaga', 'cancelada') then null
    when v_paid_now then v_t0
    when o.method = 'transferencia' then v_t0 + pg_temp.sem_mins(v_k || '|verifica', 3, 12)
    when o.otype = 'restaurante' then v_done + pg_temp.sem_mins(v_k || '|cuenta', 10, 45)
    else v_done end;
  if v_paid is not null and v_paid > v_s.closes_at - interval '5 minutes' then
    v_paid := greatest(v_done, v_s.closes_at - interval '5 minutes');
  end if;
  v_method := case when o.fate in ('impaga', 'cancelada') then 'pendiente' else o.method end;
  if o.fate = 'cancelada' then
    v_status := 'cancelada';
    v_pay := 'pendiente';
    v_cancel := v_t0 + pg_temp.sem_mins(v_k || '|cancela', 2, 12);
    v_reason := (array['customer_request', 'duplicate', 'no_show', 'entry_error'])[pg_temp.sem_int(v_k || '|motivo', 1, 4)];
  elsif o.fate = 'devuelta' then
    -- Se cobra y se cancela antes de que la cocina empiece (sem_refund_cancel).
    v_status := 'nueva';
    v_pay := 'pagada';
  else
    v_status := 'entregado';
    v_pay := case when o.fate = 'impaga' then 'pendiente' else 'pagada' end;
  end if;
  v_session := case when v_pay = 'pagada' and v_method = 'efectivo' then v_s.id end;

  insert into public.orders (id, client_ref, customer_name, customer_phone, created_by, order_type, status, payment_status,
    payment_method, paid_at, paid_by, payment_verified_at, subtotal, total, delivery_fee, delivery_fee_source,
    branch_id, channel, people_count, table_number, address, delivery_reference, delivery_distance_km, billing_type,
    billing_name, billing_id, billing_email, billing_address, created_at, consent_version, consent_at,
    state_changed_at, cash_session_id, cancel_kind, cancel_reason_code, cancelled_by, stock_deferred, online_payment)
  values (o.id, o.ref, o.customer, case when o.otype = 'domicilio' or v_web then pg_temp.sem_phone(o.customer) end, v_creator,
    o.otype::public.order_type, v_status::public.order_status, v_pay::public.payment_status,
    v_method::public.payment_method, v_paid, case when v_paid is not null then v_actor end,
    case when v_paid is not null and o.method = 'transferencia' then v_paid end,
    v_sub, v_total, o.fee, case when o.otype = 'domicilio' then 'tarifa' end, pg_temp.sem_uuid('branch'), o.channel,
    case when o.otype = 'restaurante' then o.people end, o.table_no::smallint,
    case when o.otype = 'domicilio' then 'PRUEBA · Av. de los Pinos ' || (100 + pg_temp.sem_int(v_k || '|dir', 1, 899))
                                          || ' y calle ' || chr(65 + pg_temp.sem_int(v_k || '|calle', 0, 25)) end,
    case when o.otype = 'domicilio' then 'PRUEBA · Casa esquinera, timbre ' || pg_temp.sem_int(v_k || '|timbre', 1, 9) end,
    o.km, o.billing::public.billing_type,
    case when o.billing = 'factura' then 'PRUEBA · Empresa de Prueba S.A.' end,
    case when o.billing = 'factura' then '1790000000001' end,
    case when o.billing = 'factura' then 'facturas@prueba.invalid' end,
    case when o.billing = 'factura' then 'PRUEBA · Quito' end,
    v_t0, case when v_web then pg_temp.sem_v('consentimiento') #>> '{}' end, case when v_web then v_t0 end,
    case v_status when 'entregado' then v_done when 'cancelada' then v_cancel else v_t0 end,
    v_session, case when o.fate = 'cancelada' then 'cancel' end, v_reason,
    case when o.fate = 'cancelada' then v_actor end, false, false);
  insert into public.order_items (id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal,
                                  line_kind, created_at, preordered, prepaid)
  select pg_temp.sem_id('linea|' || o.id || '|' || l.line_no), o.id, l.menu_item_id, left(l.name, 140),
         left(l.variant_label, 40), l.qty, l.price, round(l.qty * l.price, 2), 'normal', v_t0, false, 0
    from sem_line l where l.order_id = o.id order by l.line_no;
  if o.fate <> 'cancelada' then
    v_used := pg_temp.sem_consume(o.id, v_t0);
    update public.orders set stock_consumed = v_used where id = o.id;
  end if;

  -- Los eventos, como log_order_event (creado, cada estado y el pago).
  perform pg_temp.sem_event(o.id, v_t0, v_creator, 'creado', null, 'nueva', null,
                            case when v_paid_now then 'pagada' else 'pendiente' end, v_method, v_total,
                            case when v_paid_now then v_session end);
  if o.fate = 'cancelada' then
    perform pg_temp.sem_event(o.id, v_cancel, v_actor, 'estado', 'nueva', 'cancelada', null, null, v_method, v_total,
                              null, v_reason);
  elsif o.fate <> 'devuelta' then
    perform pg_temp.sem_event(o.id, v_prep, v_actor, 'estado', 'nueva', 'preparando', null, null, v_method, v_total, v_session);
    if o.otype = 'domicilio' then
      perform pg_temp.sem_event(o.id, v_mid, v_actor, 'estado', 'preparando', 'motorizado', null, null, v_method, v_total, v_session);
      perform pg_temp.sem_event(o.id, v_done, v_actor, 'estado', 'motorizado', 'entregado', null, null, v_method, v_total, v_session);
    elsif o.otype = 'para_llevar' then
      perform pg_temp.sem_event(o.id, v_mid, v_actor, 'estado', 'preparando', 'retirada', null, null, v_method, v_total, v_session);
      perform pg_temp.sem_event(o.id, v_done, v_actor, 'estado', 'retirada', 'entregado', null, null, v_method, v_total, v_session);
    else
      perform pg_temp.sem_event(o.id, v_done, v_actor, 'estado', 'preparando', 'entregado', null, null, v_method, v_total, v_session);
    end if;
  end if;
  if v_paid is not null and not v_paid_now then
    perform pg_temp.sem_event(o.id, v_paid, v_actor, 'pago', null, null, 'pendiente', 'pagada', v_method, v_total, v_session);
  end if;

  -- El envío (dispatch_order; el pago al motorizado sale al cerrar el turno)
  -- con el punto que marcó el cliente en el mapa, su sector y su celda (D96).
  if o.otype = 'domicilio' and o.fate not in ('cancelada', 'devuelta') then
    select * into v_pt from pg_temp.sem_delivery_point(v_k, o.km);
    insert into public.order_delivery (order_id, driver_id, driver_cost, dispatched_at, delivered_at, driver_paid_at,
                                       distance_km, zone_id, cell_id, source, lat, lng, created_at)
    values (o.id, (select id from sem_driver where n = pg_temp.sem_int(v_k || '|moto', 1, 3)), o.fee, v_mid, v_done,
            v_s.closes_at - interval '15 minutes', o.km, v_pt.zone_id, v_pt.cell_id,
            case when v_pt.lat is not null then 'pin' end, v_pt.lat, v_pt.lng, v_t0);
  end if;

  -- Lo que pasa en la mesa antes de cobrar, el cobro con su factura y lo de después.
  if o.fate = 'rehecho' then
    perform pg_temp.sem_remake(o.id, v_prep + (v_done - v_prep) / 2, v_done);
  elsif o.fate = 'cortesia' then
    perform pg_temp.sem_courtesy(o.id, v_done - interval '2 minutes', v_done);
  end if;
  if v_paid is not null then
    perform pg_temp.sem_invoice(o.id, v_paid, o.fate = 'sin_comprobante');
  end if;
  if o.fate = 'devuelta' then
    perform pg_temp.sem_refund_cancel(o.id, v_paid + pg_temp.sem_mins(v_k || '|cancela', 3, 10));
  elsif o.fate = 'quitado' then
    perform pg_temp.sem_remove(o.id, v_paid + pg_temp.sem_mins(v_k || '|quita', 3, 10));
  end if;
end $$;

-- Una reserva por cuentas (create_reservation el día que se hizo, el
-- anticipo verificado y repartido con reservation_apply_advance, y el día de
-- la reserva: la cocina empieza y descuenta el stock diferido, se sirve y
-- cada cuenta paga lo que le falta; la factura va por el total con el
-- anticipo y lo de ahora). Las canceladas (sin anticipo) se cancelan la
-- víspera.
create or replace function pg_temp.sem_put_reservation(p_res uuid) returns void language plpgsql as $$
declare
  r         sem_res%rowtype;
  v_s       sem_shift%rowtype;
  v_actor   uuid := pg_temp.sem_uuid('actor');
  v_k       text := 'rv|' || p_res;
  v_web     boolean;
  v_creator uuid;
  v_o       sem_order%rowtype;
  v_n       int;
  v_sub     numeric(12,2);
  v_total   numeric(12,2) := 0;
  v_due     numeric(12,2);
  v_verif   timestamptz;
  v_cancel  timestamptz;
  v_start   timestamptz;
  v_served  timestamptz;
  v_paid    timestamptz;
  v_last    timestamptz;
  v_adv     numeric(12,2);
  v_method  text;
  v_used    jsonb;
begin
  select * into r from sem_res where id = p_res;
  select * into v_s from sem_shift where day = r.day;
  v_web := r.channel = 'web';
  v_creator := case when v_web then null else v_actor end;
  v_n := (select count(*) from sem_order where reservation_id = r.id);
  insert into public.reservations (id, tenant_id, branch_id, reserved_at, people_count, holder_name, holder_phone,
    advance_plan, status, channel, client_ref, seen_at, seen_by, created_by, created_at, updated_at)
  values (r.id, pg_temp.sem_tenant(), pg_temp.sem_uuid('branch'), r.reserved_at, r.people, r.holder,
          pg_temp.sem_phone(r.holder),
          r.plan, case when r.cancelled then 'cancelada' else 'cerrada' end, r.channel, r.ref,
          case when v_web then r.created_at + pg_temp.sem_mins(v_k || '|visto', 10, 90) else r.created_at end, v_actor,
          v_creator, r.created_at, r.created_at);
  for v_o in select * from sem_order where reservation_id = r.id order by account_pos loop
    v_sub := (select coalesce(sum(qty * price), 0) from sem_line where order_id = v_o.id);
    v_total := v_total + v_sub;
    insert into public.reservation_accounts (id, reservation_id, position, name, created_at)
    values (v_o.account_id, r.id, v_o.account_pos::smallint,
            left(case when v_n = 1 then r.holder else v_o.customer end, 40), r.created_at);
    insert into public.orders (id, client_ref, customer_name, customer_phone, created_by, order_type, status,
      payment_status, payment_method, subtotal, total, delivery_fee, branch_id, channel, reservation_at, people_count,
      billing_type, billing_name, billing_id, billing_email, billing_address, created_at, consent_version, consent_at,
      state_changed_at, stock_deferred, online_payment, reservation_account_id)
    values (v_o.id, v_o.ref, v_o.customer, pg_temp.sem_phone(v_o.customer), v_creator, 'reserva', 'nueva', 'pendiente',
      'transferencia',
      v_sub, v_sub, 0, pg_temp.sem_uuid('branch'), v_o.channel, r.reserved_at, r.people,
      v_o.billing::public.billing_type,
      case when v_o.billing = 'factura' then 'PRUEBA · Empresa de Prueba S.A.' end,
      case when v_o.billing = 'factura' then '1790000000001' end,
      case when v_o.billing = 'factura' then 'facturas@prueba.invalid' end,
      case when v_o.billing = 'factura' then 'PRUEBA · Quito' end,
      r.created_at, case when v_web then pg_temp.sem_v('consentimiento') #>> '{}' end,
      case when v_web then r.created_at end, r.created_at, true, false, v_o.account_id);
    insert into public.order_items (id, order_id, menu_item_id, name, variant_label, quantity, unit_price, subtotal,
                                    line_kind, created_at, preordered, prepaid)
    select pg_temp.sem_id('linea|' || v_o.id || '|' || l.line_no), v_o.id, l.menu_item_id, left(l.name, 140),
           left(l.variant_label, 40), l.qty, l.price, round(l.qty * l.price, 2), 'normal', r.created_at, true, 0
      from sem_line l where l.order_id = v_o.id order by l.line_no;
    perform pg_temp.sem_event(v_o.id, r.created_at, v_creator, 'creado', null, 'nueva', null, 'pendiente',
                              'transferencia', v_sub, null);
  end loop;
  v_due := case r.plan when 'total' then v_total when 'mitad' then round(v_total / 2, 2) else 0 end;
  if v_due > 0 then
    v_verif := least(r.created_at + pg_temp.sem_mins(v_k || '|verifica', 40, 180), r.reserved_at - interval '30 minutes');
    insert into public.reservation_payments (id, reservation_id, amount, method, status, created_by, created_at,
                                             verified_by, verified_at)
    values (pg_temp.sem_id('anticipo|' || r.id), r.id, v_due, 'transferencia', 'verificado', v_creator,
            r.created_at + interval '2 minutes', v_actor, v_verif);
    perform public.reservation_apply_advance(r.id);
  end if;

  if r.cancelled then
    v_cancel := greatest(r.created_at + interval '1 hour', r.reserved_at - interval '1 day');
    update public.reservations
       set cancelled_at = v_cancel, cancelled_by = v_actor, cancel_reason_code = 'customer_request', updated_at = v_cancel
     where id = r.id;
    for v_o in select * from sem_order where reservation_id = r.id order by account_pos loop
      update public.orders
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'customer_request',
             cancelled_by = v_actor, state_changed_at = v_cancel, payment_method = 'pendiente'
       where id = v_o.id;
      perform pg_temp.sem_event(v_o.id, v_cancel, v_actor, 'estado', 'nueva', 'cancelada', null, null, 'pendiente',
                                (select total from public.orders where id = v_o.id), null, 'customer_request');
    end loop;
    return;
  end if;

  for v_o in select * from sem_order where reservation_id = r.id order by account_pos loop
    v_start := r.reserved_at + pg_temp.sem_mins(v_k || '|cocina|' || v_o.account_pos, 5, 15);
    v_served := v_start + pg_temp.sem_mins(v_k || '|servido|' || v_o.account_pos, 35, 60);
    v_paid := least(v_served + pg_temp.sem_mins(v_k || '|cuenta|' || v_o.account_pos, 15, 40),
                    v_s.closes_at - interval '5 minutes');
    v_used := pg_temp.sem_consume(v_o.id, v_start);
    v_adv := public.order_advance_applied(v_o.id);
    v_sub := (select total from public.orders where id = v_o.id);
    v_method := case when v_sub - v_adv <= 0 then 'transferencia' else v_o.method end;
    update public.orders
       set status = 'entregado', payment_status = 'pagada', payment_method = v_method::public.payment_method,
           paid_at = v_paid, paid_by = v_actor, state_changed_at = v_served, stock_consumed = v_used,
           cash_session_id = case when v_method = 'efectivo' then v_s.id end
     where id = v_o.id;
    perform pg_temp.sem_event(v_o.id, v_start, v_actor, 'estado', 'nueva', 'preparando', null, null, 'transferencia',
                              v_sub, null);
    perform pg_temp.sem_event(v_o.id, v_served, v_actor, 'estado', 'preparando', 'entregado', null, null,
                              'transferencia', v_sub, null);
    perform pg_temp.sem_event(v_o.id, v_paid, v_actor, 'pago', null, null, 'pendiente', 'pagada', v_method, v_sub,
                              case when v_method = 'efectivo' then v_s.id end);
    perform pg_temp.sem_invoice(v_o.id, v_paid);
    v_last := greatest(v_last, v_paid);
  end loop;
  update public.reservations set closed_at = v_last, updated_at = v_last where id = r.id;
end $$;

-- Un día: la compra de la semana (el primer día abierto de cada semana),
-- el turno, los pedidos y las reservas en orden de hora, una merma de vez
-- en cuando y el cierre del turno. Los días cerrados no tienen nada.
create or replace function pg_temp.sem_day(p_day date) returns void language plpgsql as $$
declare
  v_opens  time;
  v_closes time;
  v_e      record;
begin
  if not exists (select 1 from sem_order where day = p_day) then
    return;
  end if;
  select coalesce(b.opens_at, time '12:00'), coalesce(b.closes_at, time '22:00') into v_opens, v_closes
    from (select 1) x
    left join public.business_hours b on b.weekday = extract(dow from p_day)::int and b.tenant_id = public.current_tenant_id();
  if p_day = pg_temp.sem_date('desde')
     or not exists (select 1 from sem_shift where day >= date_trunc('week', p_day)::date and day < p_day) then
    perform pg_temp.sem_weekly_purchase(p_day, p_day = pg_temp.sem_date('desde'));
  end if;
  perform pg_temp.sem_shift_open(p_day, v_opens, v_closes);
  for v_e in
    select 'o' as kind, id, created_at as at from sem_order where day = p_day and reservation_id is null
    union all
    select 'r', id, reserved_at from sem_res where day = p_day
    order by 3, 2
  loop
    if v_e.kind = 'o' then
      perform pg_temp.sem_put_order(v_e.id);
    else
      perform pg_temp.sem_put_reservation(v_e.id);
    end if;
  end loop;
  perform pg_temp.sem_waste(p_day);
  perform pg_temp.sem_shift_close(p_day);
end $$;

-- La operación histórica completa, día por día, sin disparadores.
create or replace function pg_temp.sem_history() returns void language plpgsql as $$
declare
  v_day date;
begin
  perform pg_temp.sem_set('consentimiento', coalesce((select value from public.app_settings where key = 'privacy_version'),
                                                     'null'::jsonb));
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  perform pg_temp.sem_replica(true);
  for v_day in select g::date from generate_series(pg_temp.sem_date('desde'), pg_temp.sem_date('fin'), interval '1 day') g loop
    perform pg_temp.sem_day(v_day);
  end loop;
  perform pg_temp.sem_replica(false);
end $$;

-- ---------------------------------------------------------------------
-- §8 · Finanzas: gastos fijos (uno con fecha de fin y uno anulado), los de
-- la casa y el presupuesto del mes y del anterior
-- ---------------------------------------------------------------------
-- La nómina no se siembra y los sueldos tampoco van como gasto fijo (D96 y
-- D103, F-285): viven solo en RRHH → Nómina (F-212, respuesta 14 del dueño),
-- así que el restaurante de prueba no tiene sueldos en sus libros ni en
-- Finanzas, como una base sin nóminas aprobadas.
create or replace function pg_temp.sem_expenses() returns void language plpgsql as $$
declare
  v_start date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_end2  date := (date_trunc('month', pg_temp.sem_date('desde')) + interval '2 months' - interval '1 day')::date;
  v_at    timestamptz := pg_temp.sem_at(date_trunc('month', pg_temp.sem_date('desde'))::date, time '09:00');
  v_void  uuid := pg_temp.sem_id('gasto|duplicado');
begin
  insert into public.expenses (id, scope, name, amount, frequency, start_date, end_date, bill_day, notes,
                               created_at, updated_at)
  select pg_temp.sem_id('gasto|' || t.k), t.scope::public.expense_scope, t.name, t.amount,
         t.freq::public.expense_frequency, v_start, t.ends, t.bill, pg_temp.sem_note(), v_at, v_at
    from (values
      ('arriendo', 'restaurante', 'PRUEBA · Arriendo del local', 950.00, 'mensual', null::date, 5),
      ('luz', 'restaurante', 'PRUEBA · Luz eléctrica', 120.00, 'mensual', null, 15),
      ('agua', 'restaurante', 'PRUEBA · Agua potable', 35.00, 'mensual', null, 15),
      ('internet', 'restaurante', 'PRUEBA · Internet y teléfono', 45.00, 'mensual', null, 10),
      ('publicidad', 'restaurante', 'PRUEBA · Publicidad en redes', 60.00, 'mensual', v_end2, 20),
      ('musica', 'restaurante', 'PRUEBA · Licencia de música ambiental', 120.00, 'anual', null, null),
      ('duplicado', 'restaurante', 'PRUEBA · Seguro del local (duplicado)', 80.00, 'mensual', null, 12),
      ('colegio', 'hogar', 'PRUEBA · Pensión del colegio', 180.00, 'mensual', null, 5),
      ('celular', 'hogar', 'PRUEBA · Plan de celular de la casa', 25.00, 'mensual', null, 18)
    ) t(k, scope, name, amount, freq, ends, bill);
  perform pg_temp.sem_set('gastos_ids', (select jsonb_agg(pg_temp.sem_id('gasto|' || k))
    from unnest(array['arriendo', 'luz', 'agua', 'internet', 'publicidad', 'musica', 'duplicado',
                      'colegio', 'celular']) k));
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  perform pg_temp.sem_check(public.void_expense(v_void, 'Se registró dos veces: el seguro ya está en otra fila.'),
                            'anular el gasto duplicado');
end $$;

-- El presupuesto del mes anterior y del último mes con datos (save_budget),
-- a partir de lo que se vendió y gastó en el primer mes: si el dueño ya puso
-- uno para ese mes y rubro, no se toca.
create or replace function pg_temp.sem_budgets() returns void language plpgsql as $$
declare
  v_last  date := date_trunc('month', pg_temp.sem_date('fin'))::date;
  v_sales numeric;
  v_month date;
  v_b     record;
  v_set   jsonb := '[]'::jsonb;
  v_r     jsonb;
begin
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  select coalesce(sum(o.total), 0) / greatest(count(distinct o.created_at::date), 1) * 30 into v_sales
    from public.orders o join sem_order s on s.id = o.id where o.status <> 'cancelada';
  foreach v_month in array array[(v_last - interval '1 month')::date, v_last] loop
    for v_b in select * from (values
        ('sales', round(v_sales * 1.05, -2)), ('cogs', round(v_sales * 0.32, -1)),
        ('expenses', (select coalesce(sum(amount), 0) from public.expenses
                       where id in (select (x #>> '{}')::uuid from jsonb_array_elements(pg_temp.sem_v('gastos_ids')) x)
                         and scope = 'restaurante' and frequency = 'mensual' and voided_at is null)),
        ('purchases', round(v_sales * 0.35, -1)), ('delivery', round(v_sales * 0.04, -1)),
        ('waste', round(v_sales * 0.015, -1))) t(kind, amount)
    loop
      continue when exists (select 1 from public.finance_budgets
                             where tenant_id = public.current_tenant_id() and month = v_month and kind = v_b.kind);
      v_r := pg_temp.sem_check(public.save_budget(jsonb_build_object('month', v_month, 'kind', v_b.kind,
                                                  'amount', v_b.amount, 'notes', pg_temp.sem_note())), 'el presupuesto');
      v_set := v_set || to_jsonb(v_r->>'id');
    end loop;
  end loop;
  perform pg_temp.sem_set('presupuestos_puestos', v_set);
end $$;

-- ---------------------------------------------------------------------
-- §9 · Activos fijos (asset_* en orden; docs/37 §4)
-- ---------------------------------------------------------------------
-- El primer mes del sistema es el del primer día sembrado: lo anterior es
-- saldo de apertura. Los bienes llegaron catorce meses antes, como los
-- casos de libro de docs/37 §3: la licuadora de 2022 ya terminó su vida
-- útil, el terreno no deprecia y la camioneta tiene un avalúo sobre el tope
-- (no deduce nada: diferencia permanente). Solo con Activos vacío.
create or replace function pg_temp.sem_assets_setup() returns void language plpgsql as $$
declare
  v_start date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_old   date := (date_trunc('month', pg_temp.sem_date('desde')) - interval '14 months')::date + 9;
  v_a     record;
  v_r     jsonb;
  v_ids   jsonb := '{}'::jsonb;
begin
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  perform pg_temp.sem_set('activos_antes', coalesce((select to_jsonb(s) from public.asset_settings s
                                                      where tenant_id = public.current_tenant_id()), 'null'::jsonb));
  -- Solo con Activos vacío: así el borrado nunca toca un bien propio.
  if exists (select 1 from public.fixed_assets where tenant_id = public.current_tenant_id())
     or exists (select 1 from public.depreciation_periods where tenant_id = public.current_tenant_id()) then
    raise exception 'sembrador: Activos ya tiene bienes o meses cerrados: limpia la base local (--limpiar-libros) o siembra sin activos (--sin-activos)';
  end if;
  perform pg_temp.sem_check(public.asset_settings_save(jsonb_build_object('start_period', v_start)),
                            'el primer mes de Activos');
  for v_a in select * from (values
      ('cocina', 'PRUEBA · Cocina industrial de seis quemadores', 'machinery', 5700.00, 300.00, 96, v_old,
       'PRUEBA · Equipos de Cocina del Norte', '001-001-000004512'),
      ('pos', 'PRUEBA · Equipo POS (computadora y caja)', 'it', 1200.00, 0.00, 36, v_old,
       'PRUEBA · Tecnología Andina', '001-002-000000871'),
      ('mesas', 'PRUEBA · Mesas y sillas del salón', 'furniture', 2400.00, 0.00, 120, v_old,
       'PRUEBA · Muebles del Norte', '001-001-000000233'),
      ('licuadora', 'PRUEBA · Licuadora industrial', 'equipment', 1200.00, 0.00, 36, date '2022-01-10',
       'PRUEBA · Equipos de Cocina del Norte', '001-001-000001207'),
      ('camioneta', 'PRUEBA · Camioneta de reparto', 'vehicles', 42000.00, 4000.00, 60, v_old,
       'PRUEBA · Automotores del Valle', '001-003-000012045'),
      ('terreno', 'PRUEBA · Terreno del parqueadero', 'land', 30000.00, 0.00, null::int, v_old,
       'PRUEBA · Vendedor del terreno', null::text)
    ) t(k, name, class, cost, residual, life, available, supplier, invoice)
  loop
    v_r := pg_temp.sem_check(public.asset_save(jsonb_build_object(
      'name', v_a.name, 'branch_id', pg_temp.sem_uuid('branch'),
      'category_id', (select id from public.asset_categories
                       where tenant_id = public.current_tenant_id() and fiscal_class = v_a.class and active
                       order by system desc, created_at limit 1),
      'cost', v_a.cost, 'residual_value', v_a.residual, 'useful_life_months', v_a.life,
      'available_for_use_on', v_a.available, 'purchased_on', v_a.available - 5, 'supplier_name', v_a.supplier,
      'invoice_number', v_a.invoice, 'location', 'PRUEBA · Local principal', 'notes', pg_temp.sem_note())
      || case when v_a.class = 'vehicles' then jsonb_build_object('vehicle_appraisal', v_a.cost) else '{}'::jsonb end),
      'el bien ' || v_a.name);
    v_ids := v_ids || jsonb_build_object(v_a.k, v_r->>'id');
  end loop;
  perform pg_temp.sem_set('activos_ids', v_ids);
end $$;

-- La freidora llegó el día 1 del primer mes (deprecia desde ese mes:
-- convención mensual, docs/37 §3) pero se registró en el segundo, con el
-- primero ya cerrado: al cerrar el segundo se pone al día (dos meses de un
-- golpe). Su compra va a los libros con un asiento manual.
create or replace function pg_temp.sem_fryer(p_month date) returns void language plpgsql as $$
declare
  v_start date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_r     jsonb;
begin
  v_r := pg_temp.sem_check(public.asset_save(jsonb_build_object(
    'name', 'PRUEBA · Freidora industrial', 'branch_id', pg_temp.sem_uuid('branch'),
    'category_id', (select id from public.asset_categories
                     where tenant_id = public.current_tenant_id() and fiscal_class = 'machinery' and active
                     order by system desc, created_at limit 1),
    'cost', 1350.00, 'residual_value', 50.00, 'useful_life_months', 120, 'available_for_use_on', v_start,
    'purchased_on', v_start - 3, 'supplier_name', 'PRUEBA · Equipos de Cocina del Norte',
    'invoice_number', '001-001-000004890', 'location', 'PRUEBA · Local principal', 'notes', pg_temp.sem_note())),
    'la freidora');
  perform pg_temp.sem_set('activos_ids', pg_temp.sem_v('activos_ids') || jsonb_build_object('freidora', v_r->>'id'));
end $$;

-- La baja del POS (venta, contra Bancos) a inicios del último mes, con el
-- anterior ya cerrado: deprecia hasta el mes anterior y sus cifras se congelan.
create or replace function pg_temp.sem_dispose(p_on date) returns void language plpgsql as $$
begin
  perform pg_temp.sem_check(public.asset_dispose(jsonb_build_object(
    'id', pg_temp.sem_v('activos_ids')->>'pos', 'kind', 'sale', 'disposed_on', p_on, 'sale_price', 150.00,
    'counterpart_account_id', pg_temp.sem_acct_role('bank'), 'invoice_number', '001-001-000000045',
    'notes', pg_temp.sem_note() || ' (vendido al cambiar de equipo)')), 'la baja del POS');
  perform pg_temp.sem_set('baja', to_jsonb(p_on));
end $$;

-- ---------------------------------------------------------------------
-- §10 · Contabilidad (acct_*; docs/36 §4): inicio de los libros con el
-- método perpetuo, cuentas de gasto, apertura y, por mes: generar,
-- clasificar, aprobar, los pagos de la semana (depósitos, proveedores,
-- tarjetas) y del mes (gastos fijos), y cerrar los meses terminados
-- ---------------------------------------------------------------------
create or replace function pg_temp.sem_acct_role(p_role text) returns uuid language sql stable as $$
  select account_id from public.ledger_role_accounts where tenant_id = public.current_tenant_id() and role = p_role;
$$;
create or replace function pg_temp.sem_acct_code(p_code text) returns uuid language sql stable as $$
  select id from public.ledger_accounts where tenant_id = public.current_tenant_id() and code = p_code;
$$;

-- Un asiento manual (o de apertura) en borrador: [[cuenta, debe, haber], …].
create or replace function pg_temp.sem_manual(p_date date, p_memo text, p_lines jsonb, p_family text default 'manual')
returns uuid language plpgsql as $$
declare
  v_r jsonb;
begin
  v_r := pg_temp.sem_check(public.acct_save_manual_entry(jsonb_build_object('entry_date', p_date, 'memo', p_memo,
           'family', p_family, 'lines', (select jsonb_agg(jsonb_build_object('account_id', l->>0, 'debit', (l->>1)::numeric,
                                                                             'credit', (l->>2)::numeric))
                                          from jsonb_array_elements(p_lines) l))), 'el asiento ' || p_memo);
  return (v_r->>'id')::uuid;
end $$;

-- Un pago de la semana o del mes, aprobado al momento (el dueño aprueba lo
-- suyo): así el saldo del domingo siguiente ya lo descuenta.
create or replace function pg_temp.sem_pay(p_date date, p_memo text, p_lines jsonb) returns void language plpgsql as $$
begin
  perform pg_temp.sem_check(public.acct_approve_entries(jsonb_build_object('ids',
            jsonb_build_array(pg_temp.sem_manual(p_date, p_memo, p_lines)))), 'aprobar ' || p_memo);
end $$;

create or replace function pg_temp.sem_books_setup() returns void language plpgsql as $$
declare
  v_start  date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_s      public.accounting_settings%rowtype;
  v_parent uuid := pg_temp.sem_acct_code('5.3');
  v_a      record;
  v_new    jsonb := '[]'::jsonb;
  v_r      jsonb;
begin
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  perform pg_temp.sem_set('libros_antes', coalesce(to_jsonb(v_s), 'null'::jsonb));
  -- Solo con los libros vacíos: así el borrado nunca toca un asiento propio.
  if exists (select 1 from public.journal_entries where tenant_id = public.current_tenant_id()) then
    raise exception 'sembrador: los libros ya tienen asientos: limpia la base local (--limpiar-libros) o siembra sin libros (--sin-libros)';
  end if;
  perform pg_temp.sem_check(public.acct_save_settings(jsonb_build_object('start_date', v_start,
                              'inventory_method', 'perpetual', 'chart_validated', true)), 'el inicio de los libros');
  for v_a in select * from (values
      ('5.3.20', 'Arriendo del local'), ('5.3.21', 'Servicios básicos'), ('5.3.22', 'Gas y carbón'),
      ('5.3.23', 'Suministros y movilización'), ('5.3.24', 'Publicidad')) t(code, name)
  loop
    continue when pg_temp.sem_acct_code(v_a.code) is not null;
    v_r := pg_temp.sem_check(public.acct_save_account(jsonb_build_object('code', v_a.code, 'name', v_a.name,
             'parent_id', v_parent, 'type', 'expense', 'section', 'operating_expense', 'is_postable', true,
             'active', true)), 'la cuenta ' || v_a.code);
    v_new := v_new || to_jsonb(pg_temp.sem_acct_code(v_a.code));
  end loop;
  perform pg_temp.sem_set('cuentas_creadas', v_new);
end $$;

-- La apertura: el fondo de la caja, el banco, los bienes que llegaron antes
-- del primer mes (su costo y la depreciación acumulada hasta entonces,
-- asset_balances) y el capital que cuadra.
create or replace function pg_temp.sem_books_opening() returns void language plpgsql as $$
declare
  c_bank  constant numeric := 12000;
  v_start date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_ppe   numeric := 0;
  v_acc   numeric := 0;
  v_lines jsonb;
  v_id    uuid;
begin
  select coalesce(sum(a.cost), 0), coalesce(sum(b.opening_book), 0) into v_ppe, v_acc
    from public.fixed_assets a join public.asset_balances(null) b on b.asset_id = a.id
   where a.notes = pg_temp.sem_note() and a.available_for_use_on < v_start;
  v_lines := jsonb_build_array(jsonb_build_array(pg_temp.sem_acct_role('cash_on_hand'), 50, 0),
                               jsonb_build_array(pg_temp.sem_acct_role('bank'), c_bank, 0));
  if v_ppe > 0 then
    v_lines := v_lines || jsonb_build_array(jsonb_build_array(pg_temp.sem_acct_role('ppe_cost'), v_ppe, 0));
  end if;
  if v_acc > 0 then
    v_lines := v_lines || jsonb_build_array(jsonb_build_array(pg_temp.sem_acct_role('accumulated_depreciation'), 0, v_acc));
  end if;
  v_lines := v_lines || jsonb_build_array(jsonb_build_array(pg_temp.sem_acct_role('opening_balance_equity'), 0,
                                                             50 + c_bank + v_ppe - v_acc));
  v_id := pg_temp.sem_manual(v_start, 'PRUEBA · Asiento de apertura', v_lines, 'opening');
  perform pg_temp.sem_check(public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_id))),
                            'aprobar la apertura');
end $$;

-- Generar los borradores del rango por tandas (acct_generate, como el panel).
create or replace function pg_temp.sem_generate(p_from date, p_to date) returns void language plpgsql as $$
declare
  v_r     jsonb;
  v_after text;
begin
  loop
    v_r := pg_temp.sem_check(public.acct_generate(jsonb_build_object('from', p_from, 'to', p_to, 'after', v_after)),
                             'generar los asientos');
    if coalesce((v_r->>'error_count')::int, 0) > 0 then
      raise exception 'sembrador: generar dejó errores: %', v_r;
    end if;
    v_after := v_r->>'next';
    exit when v_after is null;
  end loop;
end $$;

-- Clasificar lo que lo pide (acct_classify_source): gastos fijos, salidas de
-- caja (el pago a motorizados baja «Motorizados por pagar») y compras que no
-- son de inventario.
create or replace function pg_temp.sem_classify() returns void language plpgsql as $$
declare
  v_x   record;
  v_acc uuid;
begin
  for v_x in select id, name from public.expenses
              where id in (select (x #>> '{}')::uuid from jsonb_array_elements(pg_temp.sem_v('gastos_ids')) x)
                and scope = 'restaurante' and voided_at is null
                and public.acct_source_account('expense', id) is null loop
    v_acc := case when v_x.name like '%Arriendo%' then pg_temp.sem_acct_code('5.3.20')
                  when v_x.name like any (array['%Luz%', '%Agua%', '%Internet%']) then pg_temp.sem_acct_code('5.3.21')
                  when v_x.name like '%Publicidad%' then pg_temp.sem_acct_code('5.3.24')
                  else pg_temp.sem_acct_code('5.3.23') end;
    perform pg_temp.sem_check(public.acct_classify_source(jsonb_build_object('source_type', 'expense',
                                'source_id', v_x.id, 'account_id', v_acc)), 'clasificar ' || v_x.name);
  end loop;
  for v_x in select m.id, m.reason from public.cash_movements m join sem_shift s on s.id = m.session_id
              where m.kind = 'out' and public.acct_source_account('cash_movement', m.id) is null loop
    v_acc := case when v_x.reason like '%motorizados%' then pg_temp.sem_acct_role('drivers_payable')
                  else pg_temp.sem_acct_code('5.3.23') end;
    perform pg_temp.sem_check(public.acct_classify_source(jsonb_build_object('source_type', 'cash_movement',
                                'source_id', v_x.id, 'account_id', v_acc)), 'clasificar ' || v_x.reason);
  end loop;
  for v_x in select id, item_name from public.purchases
              where id in (select id from sem_purchase) and scope = 'restaurante' and not stock_applied and voided_at is null
                and public.acct_source_account('purchase', id) is null loop
    v_acc := case when v_x.item_name like any (array['%Carbón%', '%Gas%']) then pg_temp.sem_acct_code('5.3.22')
                  else pg_temp.sem_acct_code('5.3.23') end;
    perform pg_temp.sem_check(public.acct_classify_source(jsonb_build_object('source_type', 'purchase',
                                'source_id', v_x.id, 'account_id', v_acc)), 'clasificar ' || v_x.item_name);
  end loop;
end $$;

-- Aprobar los borradores del rango (de a 200, el tope de acct_approve_entries).
create or replace function pg_temp.sem_approve(p_from date, p_to date) returns void language plpgsql as $$
declare
  v_ids jsonb;
  v_r   jsonb;
begin
  loop
    select coalesce(jsonb_agg(id), '[]'::jsonb) into v_ids
      from (select id from public.journal_entries
             where tenant_id = public.current_tenant_id() and status = 'draft' and entry_date between p_from and p_to
             order by entry_date, seq limit 200) x;
    exit when jsonb_array_length(v_ids) = 0;
    v_r := pg_temp.sem_check(public.acct_approve_entries(jsonb_build_object('ids', v_ids)), 'aprobar');
    if jsonb_array_length(v_r->'rejected') > 0 then
      raise exception 'sembrador: no se aprobó todo: %', v_r;
    end if;
  end loop;
end $$;

-- Los pagos de cada semana que termina en el rango (el domingo): el
-- depósito del efectivo retirado, el pago a proveedores y la liquidación de
-- las tarjetas, por el saldo que esas cuentas tienen en los libros ese día
-- (acct_role_balance, con el signo de su tipo: lo que se debe sale
-- positivo); y el día 5, los gastos fijos que se debían al cerrar el mes
-- anterior.
create or replace function pg_temp.sem_manual_month(p_from date, p_to date) returns void language plpgsql as $$
declare
  v_entity uuid := pg_temp.sem_uuid('entity');
  v_start  date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_sun    date;
  v_amt    numeric;
begin
  for v_sun in select g::date from generate_series(p_from, p_to, interval '1 day') g where extract(dow from g) = 0 loop
    v_amt := public.acct_role_balance(v_entity, 'cash_in_transit', v_sun);
    if v_amt > 0 then
      perform pg_temp.sem_pay(v_sun, 'PRUEBA · Depósito del efectivo de la semana', jsonb_build_array(
        jsonb_build_array(pg_temp.sem_acct_role('bank'), v_amt, 0),
        jsonb_build_array(pg_temp.sem_acct_role('cash_in_transit'), 0, v_amt)));
    end if;
    v_amt := public.acct_role_balance(v_entity, 'purchases_clearing', v_sun);
    if v_amt > 0 then
      perform pg_temp.sem_pay(v_sun, 'PRUEBA · Pago a proveedores de la semana', jsonb_build_array(
        jsonb_build_array(pg_temp.sem_acct_role('purchases_clearing'), v_amt, 0),
        jsonb_build_array(pg_temp.sem_acct_role('bank'), 0, v_amt)));
    end if;
    v_amt := public.acct_role_balance(v_entity, 'card_receivables', v_sun);
    if v_amt > 0 then
      perform pg_temp.sem_pay(v_sun, 'PRUEBA · Liquidación de tarjetas de la semana', jsonb_build_array(
        jsonb_build_array(pg_temp.sem_acct_role('bank'), v_amt, 0),
        jsonb_build_array(pg_temp.sem_acct_role('card_receivables'), 0, v_amt)));
    end if;
  end loop;
  if p_from + 4 <= p_to and p_from > v_start then
    v_amt := public.acct_role_balance(v_entity, 'expenses_payable', p_from - 1);
    if v_amt > 0 then
      perform pg_temp.sem_pay(p_from + 4, 'PRUEBA · Pago de los gastos fijos del mes anterior', jsonb_build_array(
        jsonb_build_array(pg_temp.sem_acct_role('expenses_payable'), v_amt, 0),
        jsonb_build_array(pg_temp.sem_acct_role('bank'), 0, v_amt)));
    end if;
  end if;
end $$;

-- Un mes: Activos primero (la freidora en el segundo mes, la baja del POS
-- en el último y el cierre si el mes terminó), y después los libros. Un mes
-- que terminó se genera hasta su último día (los gastos fijos se devengan
-- ese día) y se cierra; el mes en curso queda abierto, aprobado hasta ayer.
create or replace function pg_temp.sem_month(p_month date) returns void language plpgsql as $$
declare
  c_december constant int := 12;
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_start   date := date_trunc('month', pg_temp.sem_date('desde'))::date;
  v_fin     date := pg_temp.sem_date('fin');
  v_end     date := (p_month + interval '1 month' - interval '1 day')::date;
  v_ended   boolean := v_end < v_today;
  v_to      date := case when v_end < v_today then v_end else v_fin end;
  v_dispose date;
begin
  perform pg_temp.sem_as(pg_temp.sem_uuid('actor'));
  if (pg_temp.sem_v('activos') #>> '{}')::boolean then
    if p_month = (v_start + interval '1 month')::date then
      perform pg_temp.sem_fryer(p_month);
    end if;
    if p_month = date_trunc('month', v_fin)::date and p_month > v_start then
      v_dispose := (select min(g)::date from generate_series(p_month + 3, v_fin, interval '1 day') g
                     where extract(dow from g) between 1 and 5);
      if v_dispose is not null then
        perform pg_temp.sem_dispose(v_dispose);
      end if;
    end if;
    if v_ended then
      perform pg_temp.sem_check(public.asset_close_month(jsonb_build_object('period', p_month)),
                                'cerrar Activos de ' || to_char(p_month, 'MM/YYYY'));
    end if;
  end if;
  if not (pg_temp.sem_v('libros') #>> '{}')::boolean then
    return;
  end if;
  perform pg_temp.sem_generate(p_month, v_to);
  perform pg_temp.sem_classify();
  perform pg_temp.sem_generate(p_month, v_to);
  perform pg_temp.sem_approve(p_month, v_to);
  if p_month = v_start and (pg_temp.sem_v('activos') #>> '{}')::boolean then
    -- La compra de la freidora (llegó el día 1; Activos la registra el mes siguiente).
    perform pg_temp.sem_manual(v_start, 'PRUEBA · Compra de la freidora industrial', jsonb_build_array(
      jsonb_build_array(pg_temp.sem_acct_role('ppe_cost'), 1350.00, 0),
      jsonb_build_array(pg_temp.sem_acct_role('bank'), 0, 1350.00)));
  end if;
  perform pg_temp.sem_manual_month(p_month, least(v_to, v_fin));
  perform pg_temp.sem_approve(p_month, v_to);
  if v_ended then
    -- D102 (F-281): diciembre cierra con el cierre del ejercicio armado y
    -- aprobado (el sembrador no tiene nóminas: no hay utilidades que pedir).
    if extract(month from p_month)::int = c_december then
      perform pg_temp.sem_check(public.acct_close_year(jsonb_build_object('year', extract(year from p_month)::int)),
                                'armar el cierre del ejercicio ' || to_char(p_month, 'YYYY'));
      perform pg_temp.sem_approve(p_month, v_to);
    end if;
    perform pg_temp.sem_check(public.acct_set_period_status(jsonb_build_object('period', p_month, 'action', 'close')),
                              'cerrar los libros de ' || to_char(p_month, 'MM/YYYY'));
  end if;
end $$;

-- ---------------------------------------------------------------------
-- §11 · El resumen por módulo y por mes, y el lote (para el borrado)
-- ---------------------------------------------------------------------
create or replace function pg_temp.sem_resumen() returns jsonb language sql stable as $$
  with o as (select o.* from public.orders o join sem_order s on s.id = o.id),
  inv as (select e.* from public.electronic_invoices e join sem_order s on s.id = e.order_id),
  m as (select to_char(o.created_at at time zone 'America/Guayaquil', 'YYYY-MM') as mes, o.* from o)
  select jsonb_build_object(
    'rango', jsonb_build_object('desde', pg_temp.sem_date('desde'), 'hasta', pg_temp.sem_date('fin'),
                                'semilla', pg_temp.sem_v('semilla') #>> '{}', 'dias_abiertos', (select count(*) from sem_shift)),
    'tickets', jsonb_build_object(
      'pedidos', (select count(*) from o),
      'cobrados', (select count(*) from o where payment_status = 'pagada'),
      'por_cobrar', (select count(*) from o where payment_status = 'pendiente' and status = 'entregado'),
      'cancelados', (select count(*) from o where status = 'cancelada'),
      'devueltos', (select count(*) from o where payment_status = 'reembolsada'),
      'vendido', (select coalesce(sum(total), 0) from o where payment_status = 'pagada'),
      'turnos', (select count(*) from sem_shift),
      'diferencias_de_caja', (select coalesce(sum(difference), 0) from public.cash_sessions where id in (select id from sem_shift)),
      'turnos_a_revisar', (select count(*) from public.cash_sessions where id in (select id from sem_shift) and needs_review),
      'reservas', (select count(*) from sem_res),
      'reservas_canceladas', (select count(*) from sem_res where cancelled),
      'ajustes', (select coalesce(jsonb_object_agg(kind, n), '{}'::jsonb)
                    from (select a.kind, count(*) as n from public.order_adjustments a join o on o.id = a.order_id group by a.kind) x),
      -- D96: lo que ve Marketing → Sectores y Clientes.
      'domicilios_con_sector', (select count(*) from public.order_delivery d join o on o.id = d.order_id
                                 where d.zone_id is not null),
      'telefonos_distintos', (select count(distinct customer_phone) from o where customer_phone is not null)),
    'sri', jsonb_build_object(
      'facturas', (select count(*) from inv where doc_type = '01'),
      'por_estado', (select coalesce(jsonb_object_agg(status, n), '{}'::jsonb)
                       from (select status, count(*) as n from inv where doc_type = '01' group by status) x),
      'notas_de_credito', (select count(*) from inv where doc_type = '04'),
      'solicitudes_bloqueadas', (select count(*) from public.credit_note_requests r join o on o.id = r.order_id
                                  where r.status = 'bloqueada'),
      'ventas_sin_comprobante', (select count(*) from public.uninvoiced_sales u join o on o.id = u.order_id)),
    'finanzas', jsonb_build_object(
      'compras', (select count(*) from sem_purchase),
      'monto_de_compras', (select coalesce(sum(round(quantity * unit_price, 2)), 0) from public.purchases
                            where id in (select id from sem_purchase) and scope = 'restaurante'),
      'gastos_fijos', jsonb_array_length(coalesce(pg_temp.sem_v('gastos_ids'), '[]'::jsonb)),
      'presupuestos', jsonb_array_length(coalesce(pg_temp.sem_v('presupuestos_puestos'), '[]'::jsonb)),
      'recetas_puestas', jsonb_array_length(coalesce(pg_temp.sem_v('recetas_puestas'), '[]'::jsonb))),
    'libros', case when (pg_temp.sem_v('libros') #>> '{}')::boolean then jsonb_build_object(
      'asientos', (select count(*) from public.journal_entries where tenant_id = public.current_tenant_id()),
      'aprobados', (select count(*) from public.journal_entries where tenant_id = public.current_tenant_id() and status = 'posted'),
      'meses_cerrados', (select coalesce(jsonb_agg(to_char(period, 'MM/YYYY') order by period), '[]'::jsonb)
                           from public.accounting_periods where tenant_id = public.current_tenant_id() and status = 'closed'))
      end,
    'activos', case when (pg_temp.sem_v('activos') #>> '{}')::boolean then jsonb_build_object(
      'bienes', (select count(*) from public.fixed_assets where pg_temp.sem_con_nota(notes)),
      'meses_cerrados', (select coalesce(jsonb_agg(to_char(period, 'MM/YYYY') order by period), '[]'::jsonb)
                           from public.depreciation_periods where tenant_id = public.current_tenant_id()),
      'baja', pg_temp.sem_v('baja')) end,
    'por_mes', (select coalesce(jsonb_agg(jsonb_build_object('mes', x.mes, 'pedidos', x.n, 'vendido', x.v) order by x.mes), '[]'::jsonb)
                  from (select mes, count(*) as n, sum(total) filter (where payment_status = 'pagada') as v
                          from m group by mes) x));
$$;

-- El lote en app_settings (solo local; INSERT directo como postgres:
-- set_app_setting no conoce la clave y el panel no la toca), con lo que el
-- borrado necesita para dejar la base como estaba.
create or replace function pg_temp.sem_lote_guardar(p_resumen jsonb) returns void language plpgsql as $$
begin
  insert into public.app_settings (key, value, updated_at)
  values ('demo_operacion_lote', jsonb_build_object(
    'version', 1, 'semilla', pg_temp.sem_v('semilla'), 'desde', pg_temp.sem_v('desde'), 'hasta', pg_temp.sem_v('hasta'),
    'sembrado_el', now(), 'actor', pg_temp.sem_v('actor'),
    'libros', pg_temp.sem_v('libros'), 'activos', pg_temp.sem_v('activos'),
    'libros_antes', pg_temp.sem_v('libros_antes'), 'activos_antes', pg_temp.sem_v('activos_antes'),
    'inventario_antes', pg_temp.sem_v('inventario_antes'), 'puntos_antes', pg_temp.sem_v('puntos_antes'),
    'puntos_creados', coalesce(pg_temp.sem_v('puntos_creados'), '[]'::jsonb),
    'estab_creado', pg_temp.sem_v('estab_creado'), 'emisor_creado', pg_temp.sem_v('emisor_creado'),
    'ruc_puesto', pg_temp.sem_v('ruc_puesto'),
    'cuentas_creadas', coalesce(pg_temp.sem_v('cuentas_creadas'), '[]'::jsonb),
    'recetas_puestas', coalesce(pg_temp.sem_v('recetas_puestas'), '[]'::jsonb),
    'turnos', (select coalesce(jsonb_agg(id order by day), '[]'::jsonb) from sem_shift),
    'resumen', p_resumen), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
end $$;

-- ---------------------------------------------------------------------
-- §12 · La entrada
-- ---------------------------------------------------------------------
-- p: {desde, hasta, semilla, actor, escala (1), libros (true), activos (true),
--     recetas ({plato: [[insumo, cantidad], …]}), precios ({insumo: precio}),
--     lote (false)}. Devuelve el resumen. Los módulos vuelven a como estaban.
create or replace function pg_temp.sembrar(p jsonb) returns jsonb language plpgsql as $$
declare
  v_m       date;
  v_resumen jsonb;
begin
  perform pg_temp.sem_prepare(p);
  perform pg_temp.sem_modules_on();
  perform pg_temp.sem_emitter();
  perform pg_temp.sem_drivers();
  perform pg_temp.sem_recipes();
  perform pg_temp.sem_dishes();
  perform pg_temp.sem_plan();
  perform pg_temp.sem_history();
  perform pg_temp.sem_expenses();
  perform pg_temp.sem_budgets();
  if (pg_temp.sem_v('activos') #>> '{}')::boolean then
    perform pg_temp.sem_assets_setup();
  end if;
  if (pg_temp.sem_v('libros') #>> '{}')::boolean then
    perform pg_temp.sem_books_setup();
    perform pg_temp.sem_books_opening();
  end if;
  for v_m in select g::date from generate_series(date_trunc('month', pg_temp.sem_date('desde')),
                                                 date_trunc('month', pg_temp.sem_date('fin')), interval '1 month') g loop
    perform pg_temp.sem_month(v_m);
  end loop;
  -- D96: la regla de privacidad del mapa (la misma función del job
  -- delivery-coords-daily: las coordenadas solo dentro de
  -- contact_retention_days, con coords_cleared_at en las más viejas) y la
  -- vista del mapa al día (la del job zone-stats-daily), sin copiar ninguna.
  perform public.clear_old_delivery_coords();
  perform public.refresh_zone_daily_stats();
  perform pg_temp.sem_modules_back();
  v_resumen := pg_temp.sem_resumen();
  if coalesce((p->>'lote')::boolean, false) then
    perform pg_temp.sem_lote_guardar(v_resumen);
  end if;
  perform pg_temp.sem_as(null);
  return v_resumen;
end $$;

-- ---------------------------------------------------------------------
-- §13 · Antes de sembrar: qué hay en la base y qué lo impide; la limpieza
-- de los restos de pruebas en libros y activos (solo local)
-- ---------------------------------------------------------------------
-- Los libros y Activos se siembran solo si están vacíos (así el borrado
-- nunca toca nada propio). Lo que parece de prueba y se puede limpiar: los
-- asientos que dejan las e2e («… e2e …») o el sembrador («PRUEBA · …»), los
-- automáticos (se rehacen desde su origen) y los bienes «… e2e …» o del
-- sembrador. También avisa de los turnos que dejan las pruebas en una base
-- que dura (F-80): descuadran la Caja de los libros de su mes.
create or replace function pg_temp.sem_estado(p_desde date) returns jsonb language sql stable as $$
  with s as (select * from public.accounting_settings where tenant_id = public.current_tenant_id()),
  a as (select * from public.asset_settings where tenant_id = public.current_tenant_id()),
  e as (select * from public.journal_entries where tenant_id = public.current_tenant_id()),
  f as (select * from public.fixed_assets where tenant_id = public.current_tenant_id()),
  le as (select le.ruc, i.environment from public.branches b join public.legal_entities le on le.id = b.legal_entity_id
           left join public.sri_issuer_settings i on i.legal_entity_id = le.id where b.is_default limit 1),
  v as (select
    (select value from public.app_settings where key = 'demo_operacion_lote') as lote,
    (select start_date from s) as libros_desde,
    (select count(*) from e where status = 'posted') as aprobados,
    (select count(*) from e where origin = 'manual' and memo not like '%e2e%' and memo not like 'PRUEBA · %') as manuales_propios,
    (select start_period from a) as activos_desde,
    (select count(*) from public.depreciation_periods where tenant_id = public.current_tenant_id()) as meses_activos,
    (select count(*) from f) as bienes,
    (select count(*) from f where name not like '%e2e%' and not pg_temp.sem_es_nota(notes)) as bienes_propios,
    (select environment from le) as ambiente,
    (select ruc is not null from le) as con_ruc,
    (select count(*) from public.orders
      where client_ref between 'de300000-d3a0-4000-9000-000000000000' and 'de300000-d3a0-4000-9000-ffffffffffff') as pedidos_sembrados,
    (select count(*) from public.cash_sessions c
      where not exists (select 1 from public.profiles p where p.id = c.opened_by)
         or exists (select 1 from public.cash_movements m where m.session_id = c.id
                     and (m.reason like 'VERIF %' or m.reason = 'Monedas para cambio'))) as restos_de_caja)
  select jsonb_build_object(
    'lote', v.lote->'resumen'->'rango',
    'libros', jsonb_build_object('desde', v.libros_desde, 'aprobados', v.aprobados, 'manuales_propios', v.manuales_propios),
    'activos', jsonb_build_object('desde', v.activos_desde, 'meses_cerrados', v.meses_activos, 'bienes', v.bienes,
                                  'bienes_propios', v.bienes_propios),
    'emisor', jsonb_build_object('ambiente', v.ambiente, 'con_ruc', v.con_ruc),
    'pedidos_sembrados', v.pedidos_sembrados,
    'restos_de_caja', v.restos_de_caja,
    'bloqueos', to_jsonb(array_remove(array[
      case when v.lote is not null or v.pedidos_sembrados > 0 then 'lote' end,
      case when v.ambiente = 2 then 'produccion' end,
      case when (select count(*) from e) > 0 then 'libros' end,
      case when v.bienes > 0 or v.meses_activos > 0 then 'activos' end],
      null)),
    'limpiable', v.manuales_propios = 0 and v.bienes_propios = 0)
  from v;
$$;

-- Vacía los libros y Activos (asientos, meses, bienes, depreciación, bajas).
-- Lo cerrado no cambia ni como postgres (B14): se borra sin disparadores,
-- como verificar-contabilidad.sql dentro de su transacción.
create or replace function pg_temp.sem_vaciar_libros() returns void language plpgsql as $$
begin
  perform pg_temp.sem_replica(true);
  delete from public.journal_lines where tenant_id = public.current_tenant_id();
  delete from public.journal_source_postings where tenant_id = public.current_tenant_id();
  delete from public.journal_source_accounts where tenant_id = public.current_tenant_id();
  delete from public.journal_entries where tenant_id = public.current_tenant_id();
  delete from public.journal_counters where tenant_id = public.current_tenant_id();
  delete from public.accounting_periods where tenant_id = public.current_tenant_id();
  update public.accounting_settings set start_date = null, last_synced_at = null, last_sync_result = null
   where tenant_id = public.current_tenant_id();
  delete from public.asset_depreciation_lines where tenant_id = public.current_tenant_id();
  delete from public.depreciation_periods where tenant_id = public.current_tenant_id();
  delete from public.asset_disposals where tenant_id = public.current_tenant_id();
  delete from public.asset_year_closes where tenant_id = public.current_tenant_id();
  delete from public.deferred_tax_ledger where tenant_id = public.current_tenant_id();
  delete from public.asset_count_items where tenant_id = public.current_tenant_id();
  delete from public.asset_counts where tenant_id = public.current_tenant_id();
  delete from public.asset_documents where tenant_id = public.current_tenant_id();
  delete from public.asset_events where tenant_id = public.current_tenant_id();
  delete from public.fixed_assets where tenant_id = public.current_tenant_id();
  update public.asset_settings set start_period = null where tenant_id = public.current_tenant_id();
  perform pg_temp.sem_replica(false);
end $$;

-- Borra los libros y Activos de la base local para sembrar desde otra
-- fecha, solo si todo lo que hay parece de prueba (pg_temp.sem_estado:
-- «limpiable»); si no, se niega. Devuelve cuánto borró.
create or replace function pg_temp.sem_limpiar_libros() returns jsonb language plpgsql as $$
declare
  v_e jsonb := pg_temp.sem_estado(current_date);
  v_n jsonb;
begin
  if not (v_e->>'limpiable')::boolean then
    raise exception 'sembrador: hay asientos manuales o bienes que no son de prueba (%): no se borran; usa otra fecha o npx supabase db reset',
      v_e->'libros'->>'manuales_propios' || ' asientos, ' || (v_e->'activos'->>'bienes_propios') || ' bienes';
  end if;
  v_n := jsonb_build_object(
    'asientos', (select count(*) from public.journal_entries where tenant_id = public.current_tenant_id()),
    'bienes', (select count(*) from public.fixed_assets where tenant_id = public.current_tenant_id()),
    'meses_de_activos', (select count(*) from public.depreciation_periods where tenant_id = public.current_tenant_id()));
  perform pg_temp.sem_vaciar_libros();
  return v_n;
end $$;

-- ---------------------------------------------------------------------
-- §14 · Borrar lo sembrado (solo local; R6: en producción no se borra nada)
-- ---------------------------------------------------------------------
-- En una transacción, en orden inverso de llaves y sin disparadores (los
-- libros y lo cerrado de Activos no cambian ni como postgres, B14): los
-- pedidos y reservas con la marca y todo lo que cuelga de ellos, los turnos
-- del lote, las compras, mermas, gastos, presupuestos y bienes con la nota,
-- y los motorizados de prueba. Los libros y los meses de Activos se borran
-- enteros si la siembra los empezó (la base exigía que no hubiera nada
-- propio), y vuelven sus ajustes de antes. El inventario vuelve a las
-- cantidades y costos de antes; la numeración del SRI, a la de antes (o a la
-- siguiente de la última factura que quede). Las recetas que puso la
-- siembra se borran si nadie las cambió después (set_recipe las rehace con
-- otra hora).
create or replace function pg_temp.sem_borrar() returns jsonb language plpgsql as $$
declare
  c_min      constant uuid := 'de300000-d3a0-4000-9000-000000000000';
  c_max      constant uuid := 'de300000-d3a0-4000-9000-ffffffffffff';
  v_lote     jsonb := (select value from public.app_settings where key = 'demo_operacion_lote');
  v_orders   uuid[];
  v_invoices uuid[];
  v_res      uuid[];
  v_shifts   uuid[];
  v_assets   uuid[];
  v_n        jsonb;
begin
  if v_lote is null then
    raise exception 'sembrador: no hay un lote sembrado en esta base (app_settings.demo_operacion_lote)';
  end if;
  select coalesce(array_agg(id), '{}') into v_orders from public.orders where client_ref between c_min and c_max;
  select coalesce(array_agg(id), '{}') into v_res from public.reservations where client_ref between c_min and c_max;
  select coalesce(array_agg(id), '{}') into v_invoices from public.electronic_invoices where order_id = any(v_orders);
  select coalesce(array_agg((x #>> '{}')::uuid), '{}') into v_shifts from jsonb_array_elements(v_lote->'turnos') x;
  select coalesce(array_agg(id), '{}') into v_assets from public.fixed_assets where pg_temp.sem_con_nota(notes);
  v_n := jsonb_build_object('pedidos', cardinality(v_orders), 'reservas', cardinality(v_res),
                            'facturas', cardinality(v_invoices), 'turnos', cardinality(v_shifts),
                            'bienes', cardinality(v_assets));
  perform pg_temp.sem_replica(true);
  -- SRI
  delete from public.credit_note_requests where order_id = any(v_orders) or invoice_id = any(v_invoices);
  delete from public.electronic_invoice_attempts where invoice_id = any(v_invoices);
  delete from public.electronic_invoice_lines where invoice_id = any(v_invoices);
  delete from public.electronic_invoices where id = any(v_invoices);
  delete from public.uninvoiced_sales where order_id = any(v_orders);
  -- Pedidos y reservas
  delete from public.order_adjustments where order_id = any(v_orders);
  delete from public.refund_requests where order_id = any(v_orders);
  delete from public.order_refunds where order_id = any(v_orders);
  delete from public.order_delivery where order_id = any(v_orders);
  delete from public.order_events where order_id = any(v_orders);
  delete from public.order_item_modifiers where order_item_id in (select id from public.order_items where order_id = any(v_orders));
  delete from public.order_items where order_id = any(v_orders);
  delete from public.inventory_movements where order_id = any(v_orders);
  delete from public.reservation_payments where reservation_id = any(v_res);
  delete from public.orders where id = any(v_orders);
  delete from public.reservation_accounts where reservation_id = any(v_res);
  delete from public.reservations where id = any(v_res);
  -- Caja
  delete from public.cash_counts where session_id = any(v_shifts);
  delete from public.cash_movements where session_id = any(v_shifts);
  delete from public.cash_sessions where id = any(v_shifts);
  -- Compras, mermas, inventario, motorizados, gastos y presupuesto
  delete from public.inventory_movements
   where purchase_id in (select id from public.purchases where pg_temp.sem_con_nota(notes))
      or (order_id is null and purchase_id is null and reason like 'PRUEBA · merma%');
  delete from public.purchases where pg_temp.sem_con_nota(notes);
  update public.inventory_items i set quantity = (x->>'quantity')::numeric, avg_cost = (x->>'avg_cost')::numeric
    from jsonb_array_elements(v_lote->'inventario_antes') x
   where i.id = (x->>'id')::uuid;
  delete from public.delivery_drivers d
   where d.alias like 'PRUEBA · %' and not exists (select 1 from public.order_delivery od where od.driver_id = d.id);
  delete from public.expenses where pg_temp.sem_es_nota(notes);
  delete from public.finance_budgets where pg_temp.sem_es_nota(notes);
  delete from public.recipes r
   where r.menu_item_id in (select (x #>> '{}')::uuid from jsonb_array_elements(v_lote->'recetas_puestas') x)
     and r.created_at = (v_lote->>'sembrado_el')::timestamptz;
  -- Libros y Activos, si la siembra los empezó
  if (v_lote->>'libros')::boolean then
    delete from public.journal_lines where tenant_id = public.current_tenant_id();
    delete from public.journal_source_postings where tenant_id = public.current_tenant_id();
    delete from public.journal_source_accounts where tenant_id = public.current_tenant_id();
    delete from public.journal_entries where tenant_id = public.current_tenant_id();
    delete from public.journal_counters where tenant_id = public.current_tenant_id();
    delete from public.accounting_periods where tenant_id = public.current_tenant_id();
    update public.accounting_settings s
       set start_date = (v_lote->'libros_antes'->>'start_date')::date,
           inventory_method = coalesce(v_lote->'libros_antes'->>'inventory_method', s.inventory_method),
           chart_validated_at = (v_lote->'libros_antes'->>'chart_validated_at')::timestamptz,
           last_synced_at = null, last_sync_result = null
     where tenant_id = public.current_tenant_id();
    delete from public.ledger_accounts a
     where a.id in (select (x #>> '{}')::uuid from jsonb_array_elements(v_lote->'cuentas_creadas') x)
       and not exists (select 1 from public.journal_lines l where l.account_id = a.id);
  end if;
  if (v_lote->>'activos')::boolean then
    delete from public.asset_depreciation_lines where tenant_id = public.current_tenant_id();
    delete from public.depreciation_periods where tenant_id = public.current_tenant_id();
    delete from public.asset_year_closes where tenant_id = public.current_tenant_id();
    delete from public.deferred_tax_ledger where tenant_id = public.current_tenant_id();
    update public.asset_settings
       set start_period = (v_lote->'activos_antes'->>'start_period')::date
     where tenant_id = public.current_tenant_id();
  end if;
  delete from public.asset_disposals where asset_id = any(v_assets);
  delete from public.asset_events where asset_id = any(v_assets);
  delete from public.fixed_assets where id = any(v_assets);
  -- La numeración del SRI
  update public.sri_emission_points p
     set next_sequential = greatest((x->>'next')::bigint,
                                    coalesce((select max(e.sequential) + 1 from public.electronic_invoices e
                                               where e.emission_point_id = p.id), 1))
    from jsonb_array_elements(v_lote->'puntos_antes') x
   where p.id = (x->>'id')::uuid;
  -- Lo del emisor que puso la siembra (F-230): sus puntos de emisión (ya sin
  -- facturas), el establecimiento, el emisor y el RUC de prueba.
  delete from public.sri_emission_points p
   where p.id in (select (x #>> '{}')::uuid from jsonb_array_elements(coalesce(v_lote->'puntos_creados', '[]'::jsonb)) x)
     and not exists (select 1 from public.electronic_invoices e where e.emission_point_id = p.id);
  if v_lote ? 'estab_creado' and jsonb_typeof(v_lote->'estab_creado') = 'string' then
    delete from public.sri_establishments s
     where s.id = (v_lote->>'estab_creado')::uuid
       and not exists (select 1 from public.sri_emission_points p where p.establishment_id = s.id);
  end if;
  if (v_lote->>'emisor_creado')::boolean is true then
    delete from public.sri_issuer_settings
     where legal_entity_id = (select legal_entity_id from public.branches where is_default limit 1)
       and head_office_address = 'PRUEBA · Matriz';
  end if;
  if (v_lote->>'ruc_puesto')::boolean is true then
    update public.legal_entities set ruc = null
     where id = (select legal_entity_id from public.branches where is_default limit 1) and ruc = '1790000000001';
  end if;
  delete from public.app_settings where key = 'demo_operacion_lote';
  perform pg_temp.sem_replica(false);
  -- D96: el mapa deja de contar los domicilios borrados (con disparadores).
  perform public.refresh_zone_daily_stats();
  return v_n;
end $$;

-- ---------------------------------------------------------------------
-- §15 · Para las suites verificar-sembrador-*.sql
-- ---------------------------------------------------------------------
-- Libros y Activos vacíos dentro de la transacción de la prueba (la base
-- local del dueño puede tener los suyos: «Una base que dura», docs/08) y un
-- dueño de prueba que hace todo. Devuelve su id.
create or replace function pg_temp.sem_suite_preparar() returns uuid language plpgsql as $$
declare
  v_id uuid := gen_random_uuid();
begin
  perform pg_temp.sem_vaciar_libros();
  insert into auth.users (id, email) values (v_id, 'sembrador-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;

create or replace function pg_temp.sem_falla(p_msg text) returns text language plpgsql as $$
begin
  raise exception 'FALLA %', p_msg;
end $$;

-- Llaves foráneas sin su fila en las tablas que siembra: lo histórico va sin
-- disparadores, así que la base no las revisó al escribir.
create or replace function pg_temp.sem_huerfanos() returns text language plpgsql as $$
declare
  v_c   record;
  v_n   bigint;
  v_out text := '';
begin
  for v_c in
    select c.conrelid::regclass as t, a.attname as col, c.confrelid::regclass as rt, ra.attname as rcol
      from pg_constraint c
      join pg_class k on k.oid = c.conrelid and k.relnamespace = 'public'::regnamespace
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
      join pg_attribute ra on ra.attrelid = c.confrelid and ra.attnum = c.confkey[1]
     where c.contype = 'f' and cardinality(c.conkey) = 1
       and k.relname in ('orders', 'order_items', 'order_events', 'order_delivery', 'order_refunds', 'refund_requests',
                         'order_adjustments', 'cash_sessions', 'cash_movements', 'cash_counts', 'reservations',
                         'reservation_accounts', 'reservation_payments', 'electronic_invoices', 'electronic_invoice_lines',
                         'electronic_invoice_attempts', 'credit_note_requests', 'uninvoiced_sales', 'inventory_movements',
                         'purchases', 'delivery_drivers')
     order by 1, 2
  loop
    execute format('select count(*) from %s x where x.%I is not null and not exists (select 1 from %s y where y.%I = x.%I)',
                   v_c.t, v_c.col, v_c.rt, v_c.rcol, v_c.col) into v_n;
    if v_n > 0 then
      v_out := v_out || format('%s.%s → %s (%s); ', v_c.t, v_c.col, v_c.rt, v_n);
    end if;
  end loop;
  return nullif(v_out, '');
end $$;

-- La huella de lo sembrado, sin lo que sale al azar de la base (ids de
-- facturas y movimientos de inventario) ni el actor. La misma semilla da la
-- misma huella.
create or replace function pg_temp.sem_huella() returns text language sql stable as $$
  select md5(concat_ws('|',
    (select string_agg(concat_ws(',', o.id, o.client_ref, o.created_at, o.paid_at, o.status, o.payment_status,
                                 o.payment_method, o.total, o.cash_session_id, o.stock_consumed), ';' order by o.id)
       from public.orders o join sem_order s on s.id = o.id),
    (select string_agg(concat_ws(',', i.id, i.name, i.variant_label, i.quantity, i.unit_price, i.line_kind, i.prepaid),
                       ';' order by i.id)
       from public.order_items i join sem_order s on s.id = i.order_id),
    (select string_agg(concat_ws(',', e.order_id, e.at, e.event, e.from_status, e.to_status, e.to_payment, e.reason_code),
                       ';' order by e.order_id, e.at, e.event, e.to_status, e.to_payment)
       from public.order_events e join sem_order s on s.id = e.order_id),
    (select string_agg(concat_ws(',', c.id, c.opened_at, c.opening_float, c.expected_cash, c.counted_cash, c.closed_at),
                       ';' order by c.id)
       from public.cash_sessions c join sem_shift s on s.id = c.id),
    (select string_agg(concat_ws(',', m.id, m.kind, m.amount, m.reason, m.created_at), ';' order by m.id)
       from public.cash_movements m join sem_shift s on s.id = m.session_id),
    (select string_agg(concat_ws(',', m.order_id, m.kind, m.quantity, m.at), ';'
                       order by m.order_id, m.at, m.kind, m.quantity)
       from public.inventory_movements m join sem_order s on s.id = m.order_id),
    (select string_agg(concat_ws(',', p.item_name, p.quantity, p.unit_price, p.purchased_at), ';'
                       order by p.purchased_at, p.item_name, p.quantity)
       from public.purchases p where p.id in (select id from sem_purchase)),
    (select string_agg(concat_ws(',', e.order_id, e.doc_type, e.issue_date, e.access_key, e.status, e.total), ';'
                       order by e.order_id, e.doc_type)
       from public.electronic_invoices e join sem_order s on s.id = e.order_id)));
$$;

-- Cuántas filas hay en cada tabla que toca la siembra (y el stock, el costo
-- promedio, la numeración del SRI y los módulos encendidos): sembrar y
-- borrar deja todo igual.
create or replace function pg_temp.sem_conteos() returns jsonb language plpgsql stable as $$
declare
  v_t   text;
  v_n   bigint;
  v_out jsonb := '{}'::jsonb;
begin
  foreach v_t in array array['orders', 'order_items', 'order_events', 'order_delivery', 'order_refunds', 'refund_requests',
                             'order_adjustments', 'cash_sessions', 'cash_movements', 'cash_counts', 'purchases',
                             'inventory_movements', 'electronic_invoices', 'electronic_invoice_lines',
                             'electronic_invoice_attempts', 'credit_note_requests', 'uninvoiced_sales', 'expenses',
                             'finance_budgets', 'reservations', 'reservation_accounts', 'reservation_payments',
                             'delivery_drivers', 'recipes', 'ledger_accounts', 'journal_entries', 'journal_lines',
                             'accounting_periods', 'fixed_assets', 'asset_events', 'depreciation_periods',
                             'asset_depreciation_lines', 'asset_disposals'] loop
    execute format('select count(*) from public.%I', v_t) into v_n;
    v_out := v_out || jsonb_build_object(v_t, v_n);
  end loop;
  return v_out || jsonb_build_object(
    'stock', (select coalesce(sum(quantity), 0) from public.inventory_items),
    'costo_promedio', (select coalesce(sum(avg_cost), 0) from public.inventory_items),
    'numeracion', (select coalesce(sum(next_sequential), 0) from public.sri_emission_points),
    'modulos', (select count(*) from public.module_switches where enabled),
    'libros_desde', (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id()),
    'activos_desde', (select start_period from public.asset_settings where tenant_id = public.current_tenant_id()));
end $$;
