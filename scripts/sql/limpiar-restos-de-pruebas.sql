-- =====================================================================
-- Limpieza de los restos de pruebas en la base LOCAL del dueño (lote 2b,
-- 3-nov-2026; F-331; decisiones 51 y 62 del dueño, 30-oct; docs/08,
-- «Limpieza de restos de pruebas en la base local»).
--
-- Al cargarse solo crea funciones pg_temp: no escribe nada en la base. Lo
-- usa scripts/limpiar-restos-de-pruebas.mjs (solo local, como postgres):
--   - pg_temp.restos_lote(): lo que reconoce como de las pruebas, por
--     patrones exactos (grupo, tabla, id, acción y un detalle sin datos
--     personales); el grupo «se_queda» es lo que no se toca y por qué;
--   - pg_temp.restos_ia_simulada_resumen(): cuánto hay de la IA simulada;
--     solo entra en el lote con --incluir-ia-simulada (el script fija
--     restos.ia_simulada en su transacción), porque en la pila local toda la
--     IA es simulada y puede ser del dueño, no de las pruebas;
--   - pg_temp.restos_a_limpiar(): el lote sin «se queda», lo único que la
--     precondición y la limpieza tocan;
--   - pg_temp.restos_precondiciones(actor): por qué no se puede, o null
--     (también si el lote se llevara la cuenta de quien limpia);
--   - pg_temp.restos_ejecutar(actor): lo aplica en la transacción que abre
--     el script. Lo que la app hace por una RPC va por esa RPC, como el
--     dueño (la anulación del gasto, la reversión del asiento con su
--     aprobación, el borrado de los roles, la baja de un bien con historia);
--     el archivado del plato, con la misma columna que el panel; lo que el
--     panel no borra, por id (B13). Devuelve lo hecho, los archivos de
--     Storage y las cuentas de Auth, que el script borra después por sus API.
-- Desde D113 (4-nov) también toma los eventos de los pedidos que se
-- borraron fuera de la app, los presupuestos y las corridas del recolector
-- de las pruebas, las fotos de 1×1 px de la carta y el correo de privacidad
-- de prueba; y lista en «se queda» la dirección del emisor de verify:schema
-- y los movimientos de inventario de las pruebas.
-- Nunca se borra un asiento aprobado (se revierte con otro: B14 y la
-- decisión 62), ni un pedido o una factura (R6), ni la bitácora, ni
-- deleted_rows, ni el registro de entregas a autoridades (inmutable), ni
-- un movimiento de inventario (su libro no se cambia, H34). Los
-- disparadores se apagan solo en dos borrados de filas de prueba que su
-- candado retiene: las salidas canceladas de las fichas de prueba y el
-- evento de alta del bien de prueba que nunca entró en los libros.
-- =====================================================================

-- La sesión del actor (auth.uid() lee el «sub»; aal2 por si la base pide el
-- segundo factor al dueño), como pg_temp.sem_as del sembrador.
create or replace function pg_temp.restos_as(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
$$;

-- Una RPC que no salió detiene todo (nada queda a medias) con su mensaje tal cual.
create or replace function pg_temp.restos_check(p_r jsonb, p_what text) returns jsonb language plpgsql as $$
begin
  if coalesce(p_r->>'ok', 'false') <> 'true' then
    raise exception 'restos: % no salió: %', p_what, coalesce(p_r->>'message', p_r::text);
  end if;
  return p_r;
end $$;

-- Los disparadores, solo para lo que su candado no deja borrar (las salidas
-- canceladas de las fichas de prueba); en Supabase, postgres hace SET de
-- este parámetro pero no set_config (como pg_temp.sem_replica).
create or replace function pg_temp.restos_replica(p_on boolean) returns void language plpgsql as $$
begin
  if p_on then
    set local session_replication_role = replica;
  else
    set local session_replication_role = origin;
  end if;
end $$;

-- Las fichas de prueba: las de verificar-esquema §8r («VERIF … Ana/Marca/
-- Otro», apellido «Prueba …») y las de tests/e2e/rrhh.spec.ts (apellido
-- «E2E <hora>»). Las que tienen roles de pago o utilidades no se tocan.
create or replace function pg_temp.restos_fichas() returns table (id uuid, se_queda text) language sql stable as $$
  select e.id,
         case when exists (select 1 from public.payroll_slips s where s.employee_id = e.id)
                or exists (select 1 from public.profit_sharing_lines l where l.employee_id = e.id)
              then 'tiene roles de pago o utilidades: no se borran' end
    from public.employees e
   where e.anonymized_at is null
     and ((e.first_names ~ '^VERIF [0-9a-f]{6} (Ana|Marca|Otro)$' and e.last_names ~ '^Prueba [0-9a-f]{6}$')
          or (e.last_names ~ '^E2E [0-9]{13}$'
              and e.first_names in ('Prueba', 'Documentos', 'Horarios', 'Nomina', 'Salida', 'Calendario')));
$$;

-- ¿Entra lo de la IA simulada? Solo con --incluir-ia-simulada: el script fija
-- set_config('restos.ia_simulada', 'on', true) en su transacción. En la pila
-- local toda la IA es simulada (sin clave, el proveedor simulado de
-- supabase/functions/ai-weekly/infra.ts, ai-media y translate), así que una
-- semana o una corrida simulada puede ser del dueño y no de las pruebas
-- (decisión 51: se borra solo lo de las pruebas automáticas).
create or replace function pg_temp.restos_ia_simulada() returns boolean language sql stable as $$
  select coalesce(current_setting('restos.ia_simulada', true), '') = 'on';
$$;

-- El motivo de lo de la IA simulada que se queda sin la opción.
create or replace function pg_temp.restos_motivo_ia() returns text language sql immutable as $$
  select 'es de la IA simulada: en la pila local toda la IA es simulada y puede ser del dueño; entra solo con --incluir-ia-simulada'::text;
$$;

-- Un título que solo ponen las pruebas: las de verificar-esquema («VERIF …»)
-- y las de contenido.spec.ts.
create or replace function pg_temp.restos_propuesta_marcada(p_title text) returns boolean language sql immutable as $$
  select coalesce(p_title ~ '^VERIF [0-9a-f]{6} '
                  or p_title ~ '^(Carrusel|Video del rack) e2e [0-9]{13}$', false);
$$;

-- Un título de la IA simulada: lo deja contenido-semana.spec.ts, pero también
-- lo que el dueño genere en Marketing en su app local.
create or replace function pg_temp.restos_propuesta_simulada(p_title text) returns boolean language sql immutable as $$
  select coalesce(p_title ~ '^(Variante de )?Idea [0-9]+ inspirada en p[0-9]{2}$', false);
$$;

-- Una propuesta de las pruebas: las marcadas, siempre; las de la IA
-- simulada, solo con la opción.
create or replace function pg_temp.restos_propuesta(p_title text) returns boolean language sql stable as $$
  select pg_temp.restos_propuesta_marcada(p_title)
      or (pg_temp.restos_ia_simulada() and pg_temp.restos_propuesta_simulada(p_title));
$$;

-- Cuánto hay de la IA simulada (semanas con alguna propuesta simulada, sus
-- propuestas y las corridas) y de qué días (hora de Quito), para decidir la
-- opción: se imprime siempre.
create or replace function pg_temp.restos_ia_simulada_resumen() returns jsonb language sql stable as $$
  with p as (select x.brief_id, x.created_at from public.marketing_proposals x
              where pg_temp.restos_propuesta_simulada(x.title)),
       r as (select x.created_at from public.ai_runs x where x.model = 'simulado'),
       d as (select created_at from p union all select created_at from r)
  select jsonb_build_object(
    'incluida', pg_temp.restos_ia_simulada(),
    'semanas', (select count(distinct p.brief_id) from p),
    'propuestas', (select count(*) from p),
    'corridas', (select count(*) from r),
    'desde', (select min((d.created_at at time zone 'America/Guayaquil')::date) from d),
    'hasta', (select max((d.created_at at time zone 'America/Guayaquil')::date) from d));
$$;

-- Los turnos de caja de caja.spec.ts: cerrados, de una cuenta que ya no
-- existe y con el movimiento de la prueba. Uno que otra fila usa se queda.
create or replace function pg_temp.restos_turnos() returns table (id uuid, se_queda text) language sql stable as $$
  select c.id,
         case
           when exists (select 1 from public.orders o where o.cash_session_id = c.id)
             or exists (select 1 from public.order_refunds r where r.cash_session_id = c.id)
             or exists (select 1 from public.refund_requests q where q.cash_session_id = c.id)
             or exists (select 1 from public.reservation_payments p where p.cash_session_id = c.id)
             or exists (select 1 from public.reservation_refund_requests q where q.cash_session_id = c.id)
             then 'lo usa un pedido, una devolución o un anticipo'
           when exists (select 1 from public.journal_source_postings j
                         where strpos(j.source_id, c.id::text) > 0
                            or exists (select 1 from public.cash_movements m
                                        where m.session_id = c.id and strpos(j.source_id, m.id::text) > 0))
             then 'ya está en los libros'
         end
    from public.cash_sessions c
   where c.status = 'closed'
     and not exists (select 1 from public.profiles p where p.id = c.opened_by)
     and exists (select 1 from public.cash_movements m
                  where m.session_id = c.id and (m.reason = 'Monedas para cambio' or m.reason ~ '^VERIF '));
$$;

-- Un bien que nunca entró en los libros ni en lo cerrado de Activos: sin
-- depreciación, sin baja, sin documentos, sin impuesto diferido, sin
-- componentes, sin haber estado en un conteo físico (su línea caería en
-- cascada con él) y sin ningún asiento de su origen (su compra no se
-- registró). Son todas las tablas que apuntan a fixed_assets, salvo su
-- evento de alta (asset_events).
create or replace function pg_temp.restos_bien_sin_historia(p_id uuid) returns boolean language sql stable as $$
  select not exists (select 1 from public.asset_depreciation_lines l where l.asset_id = p_id)
     and not exists (select 1 from public.asset_disposals d where d.asset_id = p_id)
     and not exists (select 1 from public.asset_documents d where d.asset_id = p_id)
     and not exists (select 1 from public.deferred_tax_ledger t where t.asset_id = p_id)
     and not exists (select 1 from public.fixed_assets c where c.parent_asset_id = p_id)
     and not exists (select 1 from public.asset_count_items i where i.asset_id = p_id)
     and not exists (select 1 from public.journal_source_postings j where strpos(j.source_id, p_id::text) > 0);
$$;

-- Una foto de prueba de la carta (D113): un archivo de menu-images con la
-- ruta del panel que pesa menos de 1 KB. Las de las pruebas son de 1×1 px:
-- el cuadrito de imagenes.spec.ts (560 bytes al pasar por el navegador) y
-- tests/fixtures/plato-ia.png de contenido-medios.spec.ts (212 bytes). Una
-- foto de verdad, que el panel deja en WebP de hasta 1600 px, pesa decenas
-- de KB. El tamaño se valida antes de castear.
create or replace function pg_temp.restos_foto_de_prueba(p_bucket text, p_name text, p_meta jsonb)
returns boolean language sql immutable as $$
  select p_bucket = 'menu-images'
     and coalesce(p_name ~ '^(platos|ingredientes)/[0-9a-f-]{36}\.(webp|jpg|png)$', false)
     and case when coalesce(p_meta->>'size', '') ~ '^[0-9]{1,9}$'
              then (p_meta->>'size')::int < 1024 else false end;
$$;

-- La foto que muestra un plato o un insumo, si es una de prueba.
create or replace function pg_temp.restos_url_de_prueba(p_url text) returns boolean language sql stable as $$
  select p_url is not null
     and exists (select 1 from storage.objects o
                  where pg_temp.restos_foto_de_prueba(o.bucket_id, o.name, o.metadata)
                    and split_part(p_url, '/storage/v1/object/public/menu-images/', 2) = o.name);
$$;

-- Cuándo existió un canal de prueba de fuentes.spec.ts («Fuente e2e <13
-- cifras>») o de verify:schema («Fuente §8x»): ya borrados, quedan en
-- deleted_rows con su fecha de alta. La fecha se valida antes de castear.
create or replace function pg_temp.restos_canal_de_prueba(p_platform text, p_at timestamptz)
returns boolean language sql stable as $$
  select exists (
    select 1 from public.deleted_rows d
     where d.table_name = 'competitors' and d.row_data->>'platform' = p_platform
       and coalesce(d.row_data->>'name' ~ '^(Fuente e2e [0-9]{13}|Fuente §8x)$', false)
       and case when coalesce(d.row_data->>'created_at', '') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
                then (d.row_data->>'created_at')::timestamptz <= p_at else false end
       and d.deleted_at >= p_at);
$$;

-- Una cuenta de dueño (admin): la limpieza nunca la toca.
create or replace function pg_temp.restos_es_dueno(p_uid uuid) returns boolean language sql stable as $$
  select p_uid is not null
     and exists (select 1 from public.profiles p where p.id = p_uid and p.role = 'admin');
$$;

-- Lo que reconoce, con su acción. Sin nombres, correos ni teléfonos.
create or replace function pg_temp.restos_lote()
returns table (grupo text, tabla text, id uuid, accion text, detalle jsonb) language sql stable as $$
  -- 1) Los roles «gerente» y «fichas» de verificar-esquema §8r (F-331).
  select 'roles', 'public.roles', r.id, 'delete_role',
         jsonb_build_object('permisos', (select count(*) from public.role_permissions p where p.role_id = r.id))
    from public.roles r
   where r.name ~ '^VERIF [0-9a-f]{6} (gerente|fichas) [0-9a-f]{6}$' and r.system_key is null
     and not exists (select 1 from public.staff_roles s where s.role_id = r.id)
  union all
  -- 2) Las fichas de prueba con sus documentos y salidas, y las cuentas del
  --    personal de prueba (correo @ci.test).
  -- (Los documentos con «retención legal» son los que §8r retiene para probar
  -- que la retención frena el borrado: se van con su ficha de prueba.)
  select 'fichas', 'public.employees', e.id, 'borrar',
         jsonb_build_object('estado', e.status,
           'salidas', (select count(*) from public.employee_terminations t where t.employee_id = e.id),
           'documentos', (select count(*) from public.employee_documents d where d.employee_id = e.id),
           'con_retencion_legal', (select count(*) from public.employee_documents d
                                    where d.employee_id = e.id and d.legal_hold))
    from pg_temp.restos_fichas() f join public.employees e on e.id = f.id
   where f.se_queda is null
  union all
  -- Sus archivos (y los que quedaron sin ficha: <negocio>/<ficha>/<tipo>/<archivo>).
  select 'fichas', 'storage.objects', o.id, 'borrar_por_api', jsonb_build_object('bucket', o.bucket_id, 'ruta', o.name)
    from storage.objects o
   where o.bucket_id = 'employee-documents'
     and (o.name in (select d.file_path from public.employee_documents d
                       join pg_temp.restos_fichas() f on f.id = d.employee_id and f.se_queda is null
                      where d.file_removed_at is null)
          or (o.name ~ ('^' || public.current_tenant_id()::text || '/[0-9a-f-]{36}/[a-z_]+/[0-9a-f-]{36}\.[a-z0-9]+$')
              and not exists (select 1 from public.employee_documents d where d.file_path = o.name)
              and not exists (select 1 from public.employees e where e.id::text = split_part(o.name, '/', 2))))
  union all
  select 'personal', 'public.staff_members', s.id, 'borrar', jsonb_build_object('estado', s.status)
    from public.staff_members s
   where s.email ~ '@ci\.test$'
     and (s.user_id is null or exists (select 1 from auth.users u where u.id = s.user_id and u.email ~ '@ci\.test$'))
     and not pg_temp.restos_es_dueno(s.user_id)
  union all
  -- 3) Las cuentas de prueba (@ci.test): las borra la API de Auth. Nunca una
  --    de dueño: en la base de la CI el dueño es admin@ci.test
  --    (.github/workflows/ci.yml), el mismo que haría la limpieza.
  select 'cuentas', 'auth.users', u.id, 'borrar_por_api', jsonb_build_object('perfil', p.role)
    from auth.users u left join public.profiles p on p.id = u.id
   where u.email ~ '@ci\.test$'
     and not pg_temp.restos_es_dueno(u.id)
  union all
  -- 4) El bien de activos.spec.ts. Si nunca entró en los libros (su compra no
  --    se registró y no tiene depreciación), se borra: darlo de baja crearía
  --    un asiento automático de baja (pérdida contra el costo) de un bien que
  --    los libros nunca tuvieron, que no se borra y no deja cerrar el mes. Si
  --    ya tiene historia en Activos, se da de baja como desecho, por su RPC.
  select 'bien', 'public.fixed_assets', a.id,
         case when pg_temp.restos_bien_sin_historia(a.id) then 'borrar' else 'dar_de_baja' end,
         jsonb_build_object('codigo', a.code, 'costo', a.cost)
    from public.fixed_assets a
   where a.name ~ '^POS e2e [0-9]{13}$' and a.status = 'active' and a.notes is null
  union all
  -- 5) El gasto de sueldos que sembraba el sembrador (F-285, D96): se anula.
  select 'gasto', 'public.expenses', x.id, 'anular',
         jsonb_build_object('monto', x.amount,
           'meses_en_los_libros', (select count(*) from public.journal_source_postings j
                                    where j.source_type = 'expense' and j.source_id like x.id::text || ':%'))
    from public.expenses x
   where x.name = 'PRUEBA · Sueldos del personal'
     and x.notes = 'PRUEBA operación · se borra con npm run demo:operacion -- --borrar'
     and x.voided_at is null
  union all
  -- 6) Marketing: las semanas cuyas propuestas son todas de prueba (con ellas,
  --    sus guiones, versiones y medios), las propuestas de prueba sin semana y
  --    las imágenes que quedaron sin propuesta. Lo de la IA simulada (sus
  --    propuestas y corridas) cuenta como de prueba solo con
  --    --incluir-ia-simulada (pg_temp.restos_ia_simulada); sin ella, va a
  --    «se queda» con su motivo.
  select 'marketing', 'public.weekly_briefs', b.id, 'borrar',
         jsonb_build_object('semana', b.week_start,
           'propuestas', (select count(*) from public.marketing_proposals p where p.brief_id = b.id))
    from public.weekly_briefs b
   where exists (select 1 from public.marketing_proposals p where p.brief_id = b.id)
     and not exists (select 1 from public.marketing_proposals p
                      where p.brief_id = b.id and not pg_temp.restos_propuesta(p.title))
  union all
  select 'marketing', 'public.marketing_proposals', p.id, 'borrar', '{}'::jsonb
    from public.marketing_proposals p
   where p.brief_id is null and pg_temp.restos_propuesta(p.title)
  union all
  select 'marketing', 'public.ai_runs', r.id, 'borrar', '{}'::jsonb
    from public.ai_runs r where r.model = 'simulado' and pg_temp.restos_ia_simulada()
  union all
  select 'marketing', 'storage.objects', o.id, 'borrar_por_api', jsonb_build_object('bucket', o.bucket_id, 'ruta', o.name)
    from storage.objects o
   where o.bucket_id = 'marketing-media'
     and o.name ~ ('^' || public.current_tenant_id()::text || '/[0-9a-f-]{36}/[0-9a-f-]{36}\.(png|webp|jpg|jpeg|mp4)$')
     and not exists (select 1 from public.marketing_proposals p where p.id::text = split_part(o.name, '/', 2))
     and not exists (select 1 from public.proposal_media m where m.storage_path = o.name)
  union all
  -- 7) Los clientes frecuentes que clientes.spec.ts registra y retira en el
  --    acto: retirados (el nombre ya lo anonimizó el retiro) a los segundos de
  --    registrarse y sin pedidos. Sus consentimientos caen con ellos.
  select 'clientes_frecuentes', 'public.loyalty_members', m.id, 'borrar',
         jsonb_build_object('segundos', round(extract(epoch from m.withdrawn_at - m.created_at)::numeric, 1),
           'consentimientos', (select count(*) from public.customer_consents c where c.member_id = m.id))
    from public.loyalty_members m
   where m.name = 'Cliente retirado' and m.withdrawn_at is not null
     and m.withdrawn_at - m.created_at < interval '10 minutes'
     and not exists (select 1 from public.orders o where o.loyalty_member_id = m.id)
  union all
  -- 8) Los turnos de caja de caja.spec.ts (con sus movimientos y conteos) y
  --    las alertas de caja de cuentas que ya no existen.
  select 'caja', 'public.cash_sessions', t.id, 'borrar',
         jsonb_build_object('movimientos', (select count(*) from public.cash_movements m where m.session_id = t.id))
    from pg_temp.restos_turnos() t where t.se_queda is null
  union all
  select 'caja', 'public.cash_alerts', a.id, 'borrar', jsonb_build_object('tipo', a.kind)
    from public.cash_alerts a
   where a.person_id is not null and not exists (select 1 from public.profiles p where p.id = a.person_id)
  union all
  -- 9) El asiento manual aprobado de contabilidad.spec.ts: no se borra, se
  --    revierte con un asiento contrario aprobado (decisión 62, B14).
  select 'asiento', 'public.journal_entries', j.id, 'revertir',
         jsonb_build_object('fecha', j.entry_date,
           'monto', (select sum(l.debit) from public.journal_lines l where l.entry_id = j.id))
    from public.journal_entries j
   where j.origin = 'manual' and j.status = 'posted' and j.memo ~ '^Aporte de prueba e2e [0-9]{13}$'
     and j.reversed_by is null and j.reversal_of is null
     and not exists (select 1 from public.journal_entries r where r.reversal_of = j.id)
  union all
  -- 10) Los motorizados de prueba ya desactivados y sin envíos.
  select 'motorizados', 'public.delivery_drivers', d.id, 'borrar', '{}'::jsonb
    from public.delivery_drivers d
   where (d.alias ~ '^VERIF [0-9a-f]{6} moto$' or d.alias ~ '^Moto (vieja )?[0-9]{13}$') and not d.active
     and not exists (select 1 from public.order_delivery od where od.driver_id = d.id)
  union all
  -- 11) Los platos de prueba de las e2e: se archivan, como en el panel (sus
  --     ventas se guardan).
  select 'platos', 'public.menu_items', m.id, 'archivar',
         jsonb_build_object('pedidos', (select count(distinct i.order_id) from public.order_items i where i.menu_item_id = m.id))
    from public.menu_items m
   where m.name ~ '^zz e2e plato .+ [0-9]{13} [0-9]+$' and m.archived_at is null
  union all
  -- 12) Los eventos de los pedidos que se borraron fuera de la app (D113):
  --     el pedido ya no existe y su evento «eliminado» no tiene actor. Desde
  --     R6 nadie borra un pedido por la API (docs/03) y log_order_delete
  --     anota auth.uid(): sin actor lo borró service_role o postgres, es
  --     decir deleteTestOrders, verify:schema o el sembrador. Solo se ven en
  --     Caja → Anulaciones en efectivo, como anulaciones de cuentas que ya
  --     no existen. Una fila por pedido, con cuántos eventos.
  select 'pedidos_borrados', 'public.order_events', d.order_id, 'borrar',
         jsonb_build_object('eventos', (select count(*) from public.order_events e where e.order_id = d.order_id))
    from (select distinct e.order_id from public.order_events e
           where e.event = 'eliminado' and e.actor is null
             and not exists (select 1 from public.orders o where o.id = e.order_id)) d
  union all
  -- 13) Los presupuestos de las pruebas (D113): el de ventas del mes que
  --     guarda verify:schema §8t («VERIF … prueba») y los de junio de 2025
  --     de finanzas-avanzadas.spec.ts (ventas 1234,50 y gastos 300, sin nota).
  select 'finanzas', 'public.finance_budgets', b.id, 'borrar',
         jsonb_build_object('mes', b.month, 'rubro', b.kind)
    from public.finance_budgets b
   where b.notes ~ '^VERIF [0-9a-f]{6} prueba$'
      or (b.month = date '2025-06-01' and coalesce(b.notes, '') = ''
          and ((b.kind = 'sales' and b.amount = 1234.50) or (b.kind = 'expenses' and b.amount = 300.00)))
  union all
  -- 14) Las corridas del recolector simulado que dejó fuentes.spec.ts (D113):
  --     anotadas mientras existía su canal de prueba y sin ninguna cuenta de
  --     esa red que siga en la base, así que no pueden ser del dueño.
  select 'marketing', 'public.source_runs', r.id, 'borrar', jsonb_build_object('red', r.platform)
    from public.source_runs r
   where r.note ~ '^\(simulado\) · '
     and pg_temp.restos_canal_de_prueba(r.platform, r.started_at)
     and not exists (select 1 from public.competitors c
                      where c.platform = r.platform and c.created_at <= r.started_at)
  union all
  -- 15) Las fotos de prueba de la carta (D113): el archivo, por la API de
  --     Storage; el plato o el insumo que la muestra queda sin foto, como al
  --     quitarla en el panel (el «Rack de Cordero» de imagenes.spec.ts).
  select 'fotos', 'storage.objects', o.id, 'borrar_por_api', jsonb_build_object('bucket', o.bucket_id, 'ruta', o.name)
    from storage.objects o
   where pg_temp.restos_foto_de_prueba(o.bucket_id, o.name, o.metadata)
  union all
  select 'fotos', 'public.menu_items', m.id, 'quitar_foto', '{}'::jsonb
    from public.menu_items m where pg_temp.restos_url_de_prueba(m.image_url)
  union all
  select 'fotos', 'public.inventory_items', i.id, 'quitar_foto', '{}'::jsonb
    from public.inventory_items i where pg_temp.restos_url_de_prueba(i.image_url)
  union all
  -- 16) El correo de privacidad de prueba (D113): avisos-push.spec.ts y
  --     verify:schema lo ponen y lo restauran al terminar, y una corrida
  --     cortada lo dejó: la web lo publicaba como contacto de la LOPDP. Queda
  --     vacío, como si el dueño borrara el campo en Configuración → Negocio
  --     (Política y Términos omiten la fila).
  select 'negocio', 'public.business_profile', b.tenant_id, 'vaciar_correo', '{}'::jsonb
    from public.business_profile b where b.privacy_email = 'privacidad@ci.test'
  union all
  -- 17) Lo que se queda, y por qué.
  select 'se_queda', 'public.authority_requests', q.id, 'ninguna',
         jsonb_build_object('motivo', 'el registro de entregas a autoridades es inmutable: sale con un db reset')
    from public.authority_requests q
   where q.authority ~ '^VERIF [0-9a-f]{6} Fiscalía$'
      or (q.authority = 'Fiscalía (prueba e2e)' and q.reference ~ '^E2E-[0-9]{13}$')
  union all
  select 'se_queda', 'public.orders', o.id, 'ninguna',
         jsonb_build_object('motivo', 'por la API nadie borra pedidos ni facturas (R6)',
           'factura', exists (select 1 from public.electronic_invoices e where e.order_id = o.id))
    from public.orders o
   where o.customer_name ~ '^zz e2e '
     and (o.client_ref is null or o.client_ref::text not like 'de300000-d3a0-4000-9000-%')
  union all
  select 'se_queda', 'public.employees', f.id, 'ninguna', jsonb_build_object('motivo', f.se_queda)
    from pg_temp.restos_fichas() f where f.se_queda is not null
  union all
  -- D113: la dirección del emisor y la del establecimiento que escribió
  -- verify:schema van en cada factura (dirMatriz, dirEstablecimiento); la
  -- real no se sabe, así que no se inventa: la escribe el dueño.
  select 'se_queda', 'public.sri_issuer_settings', s.legal_entity_id, 'ninguna',
         jsonb_build_object('motivo', 'la dirección de la matriz la escribió verify:schema y sale en cada factura: escribe la real en Configuración → Facturación → Emisor (la limpieza no la inventa)')
    from public.sri_issuer_settings s where s.head_office_address ~ '^VERIF [0-9a-f]{6} matriz$'
  union all
  select 'se_queda', 'public.sri_establishments', e.id, 'ninguna',
         jsonb_build_object('motivo', 'la dirección del establecimiento la escribió verify:schema y sale en cada factura: escribe la real en Configuración → Facturación → Establecimientos (la limpieza no la inventa)')
    from public.sri_establishments e where e.address ~ '^VERIF [0-9a-f]{6} local$'
  union all
  -- D113: los movimientos de inventario de las pruebas (verify:schema, sus
  -- «VERIF …», las compras anuladas y los pedidos que ya no existen). El
  -- libro no se cambia (H34) y cada fila lleva el saldo y el costo promedio
  -- de después: borrar una descuadra las que siguen. Una fila por insumo.
  select 'se_queda', 'public.inventory_movements', m.inventory_item_id, 'ninguna',
         jsonb_build_object('motivo', 'el libro de inventario no se cambia y cada fila lleva el saldo de después: borrar una descuadra las siguientes; salen solo al rehacer la base (docs/08)',
           'movimientos', count(*))
    from public.inventory_movements m
   where m.reason ~ '^(verify:schema( |$)|VERIF [0-9a-f]{6} |Compra anulada: VERIF [0-9a-f]{6} )'
      or (m.reason = 'Pedido borrado' and not exists (select 1 from public.orders o where o.id = m.order_id))
   group by m.inventory_item_id
  union all
  select 'se_queda', 'public.cash_sessions', t.id, 'ninguna', jsonb_build_object('motivo', t.se_queda)
    from pg_temp.restos_turnos() t where t.se_queda is not null
  union all
  select 'se_queda', 'public.roles', r.id, 'ninguna',
         jsonb_build_object('motivo', 'alguien lo tiene asignado: se borra cuando se borren las cuentas de prueba')
    from public.roles r
   where r.name ~ '^VERIF [0-9a-f]{6} (gerente|fichas) [0-9a-f]{6}$' and r.system_key is null
     and exists (select 1 from public.staff_roles s where s.role_id = r.id)
  union all
  select 'se_queda', 'auth.users', u.id, 'ninguna',
         jsonb_build_object('motivo', 'es una cuenta de dueño (admin): la limpieza no la toca')
    from auth.users u
   where u.email ~ '@ci\.test$' and pg_temp.restos_es_dueno(u.id)
  union all
  -- Lo de la IA simulada, sin la opción: las semanas que solo tienen
  -- propuestas de prueba y simuladas (con alguna simulada), las propuestas
  -- simuladas sin semana y las corridas.
  select 'se_queda', 'public.weekly_briefs', b.id, 'ninguna',
         jsonb_build_object('motivo', pg_temp.restos_motivo_ia(), 'semana', b.week_start)
    from public.weekly_briefs b
   where not pg_temp.restos_ia_simulada()
     and exists (select 1 from public.marketing_proposals p
                  where p.brief_id = b.id and pg_temp.restos_propuesta_simulada(p.title))
     and not exists (select 1 from public.marketing_proposals p
                      where p.brief_id = b.id and not pg_temp.restos_propuesta_marcada(p.title)
                        and not pg_temp.restos_propuesta_simulada(p.title))
  union all
  select 'se_queda', 'public.marketing_proposals', p.id, 'ninguna',
         jsonb_build_object('motivo', pg_temp.restos_motivo_ia())
    from public.marketing_proposals p
   where not pg_temp.restos_ia_simulada() and p.brief_id is null and pg_temp.restos_propuesta_simulada(p.title)
  union all
  select 'se_queda', 'public.ai_runs', r.id, 'ninguna', jsonb_build_object('motivo', pg_temp.restos_motivo_ia())
    from public.ai_runs r where r.model = 'simulado' and not pg_temp.restos_ia_simulada();
$$;

-- El primer mes que Activos todavía no cerró (el de la baja), o null.
create or replace function pg_temp.restos_mes_abierto() returns date language sql stable as $$
  select coalesce((select (max(period) + interval '1 month')::date from public.depreciation_periods
                    where tenant_id = public.current_tenant_id()),
                  (select start_period from public.asset_settings where tenant_id = public.current_tenant_id()));
$$;

-- La fecha de la baja: el último día de ese mes, o hoy si ya pasó (asset_dispose
-- no deja dar de baja en un mes posterior al primero sin cerrar).
create or replace function pg_temp.restos_fecha_baja() returns date language sql stable as $$
  select least((now() at time zone 'America/Guayaquil')::date,
               coalesce((pg_temp.restos_mes_abierto() + interval '1 month' - interval '1 day')::date,
                        (now() at time zone 'America/Guayaquil')::date));
$$;

-- Lo que se limpia: el lote sin «se queda». La precondición y la limpieza
-- toman de aquí todo lo que borran, anulan, revierten, archivan o mandan a
-- las API de Storage y de Auth (en «se queda» hay filas de las mismas tablas:
-- la cuenta de dueño, la semana y las corridas de la IA simulada).
create or replace function pg_temp.restos_a_limpiar()
returns table (grupo text, tabla text, id uuid, accion text, detalle jsonb) language sql stable as $$
  select l.grupo, l.tabla, l.id, l.accion, l.detalle from pg_temp.restos_lote() l where l.grupo <> 'se_queda';
$$;

-- Por qué no se puede limpiar (o null): el actor, y los módulos y la fecha
-- que necesitan las RPC del lote de hoy.
create or replace function pg_temp.restos_precondiciones(p_actor uuid) returns text language plpgsql as $$
declare
  v_lote text[] := array(select distinct l.grupo from pg_temp.restos_a_limpiar() l);
  v_baja date := pg_temp.restos_fecha_baja();
begin
  if p_actor is null or not exists (select 1 from public.profiles where id = p_actor and role = 'admin') then
    return 'El actor tiene que ser una cuenta de dueño (admin).';
  end if;
  -- Nunca la cuenta de quien limpia (ni su ficha del personal), aunque la
  -- regla de las cuentas de dueño cambiara.
  if exists (select 1 from pg_temp.restos_a_limpiar() l
              where l.id = p_actor
                 or (l.tabla = 'public.staff_members'
                     and exists (select 1 from public.staff_members s where s.id = l.id and s.user_id = p_actor))) then
    return 'El lote se llevaría la cuenta de dueño que hace la limpieza: no se limpia.';
  end if;
  if 'asiento' = any(v_lote) and not public.is_module_enabled('module_contabilidad') then
    return 'Enciende Contabilidad en Configuración → Módulos: el asiento de prueba se revierte por su RPC.';
  end if;
  if exists (select 1 from pg_temp.restos_a_limpiar() l where l.grupo = 'bien' and l.accion = 'dar_de_baja')
     and not public.is_module_enabled('module_activos') then
    return 'Enciende Activos fijos en Configuración → Módulos: el bien de prueba se da de baja por su RPC.';
  end if;
  if exists (select 1 from pg_temp.restos_a_limpiar() l join public.fixed_assets a on a.id = l.id
              where l.grupo = 'bien' and l.accion = 'dar_de_baja' and a.available_for_use_on > v_baja) then
    return format('La baja del bien de prueba sería el %s, antes de que quedara disponible: cierra antes la depreciación de Activos.',
                  to_char(v_baja, 'DD/MM/YYYY'));
  end if;
  return null;
end $$;

-- La limpieza, en la transacción del script.
create or replace function pg_temp.restos_ejecutar(p_actor uuid) returns jsonb language plpgsql as $$
declare
  c_children constant text[] := array['employee_payroll', 'employee_dependents', 'employee_sensitive',
    'employee_requests', 'employee_branch_history', 'time_entries', 'employee_leaves', 'work_shifts',
    'payroll_adjustments', 'compliance_obligations', 'employee_tax_years', 'employee_documents',
    'employee_terminations'];
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_err     text := pg_temp.restos_precondiciones(p_actor);
  v_count   jsonb;
  v_storage jsonb;
  v_auth    jsonb;
  v_queda   jsonb;
  v_ids     uuid[];
  v_id      uuid;
  v_t       text;
  v_n       bigint;
  v_r       jsonb;
  v_rev     uuid;
  v_acts    jsonb := '{}'::jsonb;
begin
  if v_err is not null then
    raise exception 'restos: %', v_err;
  end if;
  select coalesce(jsonb_object_agg(x.k, x.n), '{}'::jsonb) into v_count
    from (select l.grupo || ':' || l.tabla as k, count(*) as n from pg_temp.restos_lote() l group by 1) x;
  select coalesce(jsonb_agg(l.detalle order by l.detalle->>'bucket', l.detalle->>'ruta'), '[]'::jsonb) into v_storage
    from pg_temp.restos_a_limpiar() l where l.tabla = 'storage.objects';
  select coalesce(jsonb_agg(l.id order by l.id), '[]'::jsonb) into v_auth
    from pg_temp.restos_a_limpiar() l where l.tabla = 'auth.users';
  perform pg_temp.restos_as(p_actor);

  -- 1) Roles, por su RPC (sin nadie asignado).
  for v_id in select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'roles' loop
    perform pg_temp.restos_check(public.delete_role(v_id), 'borrar un rol de prueba');
  end loop;

  -- 2) Fichas: sus salidas canceladas, con los disparadores apagados solo
  --    para eso (su candado no deja borrar una salida ni cancelada); sus
  --    documentos; la ficha (lo demás cae en cascada); el personal de prueba.
  v_ids := array(select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'fichas' and l.tabla = 'public.employees');
  perform pg_temp.restos_replica(true);
  delete from public.employee_termination_lines
   where termination_id in (select t.id from public.employee_terminations t where t.employee_id = any(v_ids));
  delete from public.employee_terminations where employee_id = any(v_ids);
  perform pg_temp.restos_replica(false);
  delete from public.employee_documents where employee_id = any(v_ids);
  delete from public.employees where id = any(v_ids);
  foreach v_t in array c_children loop
    execute format('select count(*) from public.%I where employee_id = any($1)', v_t) into v_n using v_ids;
    if v_n > 0 then
      raise exception 'restos: quedaron % filas de % de las fichas borradas', v_n, v_t;
    end if;
  end loop;
  delete from public.staff_members
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'personal');

  -- 4) El bien que nunca entró en los libros, borrado: su evento de alta es
  --    inmutable («lo cerrado de activos fijos no se cambia»), así que los
  --    disparadores se apagan solo para ese evento; el bien, con ellos. Uno
  --    con historia en Activos, baja como desecho por su RPC.
  v_ids := array(select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'bien' and l.accion = 'borrar');
  perform pg_temp.restos_replica(true);
  delete from public.asset_events where asset_id = any(v_ids);
  perform pg_temp.restos_replica(false);
  delete from public.fixed_assets where id = any(v_ids);
  if cardinality(v_ids) > 0 then
    v_acts := v_acts || jsonb_build_object('bienes_borrados', to_jsonb(v_ids));
  end if;
  for v_id in select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'bien' and l.accion = 'dar_de_baja' loop
    perform pg_temp.restos_check(public.asset_dispose(jsonb_build_object('id', v_id, 'kind', 'scrap',
      'disposed_on', pg_temp.restos_fecha_baja(),
      'notes', 'Bien de prueba de las e2e (activos.spec.ts): baja por la limpieza de restos de pruebas (F-331, decisión 51 del 30-oct).')),
      'dar de baja el bien de prueba');
    v_acts := v_acts || jsonb_build_object('baja', pg_temp.restos_fecha_baja());
  end loop;

  -- 5) El gasto: anulado por su RPC (D70: lo que ya estaba en los libros lo
  --    revierte la próxima generación, con la fecha de hoy).
  for v_id in select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'gasto' loop
    perform pg_temp.restos_check(public.void_expense(v_id,
      'Gasto de prueba del sembrador: los sueldos salen solo de la nómina de RRHH (F-285, D96).'),
      'anular el gasto de prueba');
    v_acts := v_acts || jsonb_build_object('gasto_anulado', v_id);
  end loop;

  -- 9) El asiento: su reversión con la fecha de hoy, aprobada (el dueño
  --    aprueba lo suyo).
  for v_id in select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'asiento' loop
    v_r := pg_temp.restos_check(public.acct_reverse_entry(jsonb_build_object('id', v_id, 'entry_date', v_today,
      'reason', 'Asiento de prueba de las e2e (contabilidad.spec.ts): limpieza de restos de pruebas (decisión 62 del 30-oct).')),
      'revertir el asiento de prueba');
    v_rev := (v_r->>'id')::uuid;
    v_r := pg_temp.restos_check(public.acct_approve_entries(jsonb_build_object('ids', jsonb_build_array(v_rev))),
      'aprobar la reversión');
    if jsonb_array_length(coalesce(v_r->'rejected', '[]'::jsonb)) > 0 then
      raise exception 'restos: la reversión no se aprobó: %', v_r->'rejected';
    end if;
    v_acts := v_acts || jsonb_build_object('reversion', v_rev);
  end loop;

  -- 6) Marketing (las semanas arrastran sus propuestas, guiones, versiones y medios).
  delete from public.weekly_briefs
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.weekly_briefs');
  delete from public.marketing_proposals
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.marketing_proposals');
  delete from public.ai_runs where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.ai_runs');

  -- 7) Clientes frecuentes (sus consentimientos caen en cascada).
  delete from public.loyalty_members
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'clientes_frecuentes');

  -- 8) Caja (los movimientos y conteos caen con su turno) y alertas.
  delete from public.cash_sessions
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.cash_sessions' and l.grupo = 'caja');
  delete from public.cash_alerts where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.cash_alerts');

  -- 10) Motorizados.
  delete from public.delivery_drivers where id in (select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'motorizados');

  -- 11) Platos: archivados con la columna del panel (el disparador los oculta).
  update public.menu_items set archived_at = now()
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'platos');

  -- 12) Los eventos de los pedidos borrados fuera de la app (D113).
  delete from public.order_events
   where order_id in (select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'pedidos_borrados');

  -- 13) y 14) Los presupuestos y las corridas del recolector de las pruebas (D113).
  delete from public.finance_budgets
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.finance_budgets');
  delete from public.source_runs
   where id in (select l.id from pg_temp.restos_a_limpiar() l where l.tabla = 'public.source_runs');

  -- 15) Sin la foto de prueba, como al quitarla en el panel (el archivo, por la API) (D113).
  update public.menu_items set image_url = null
   where id in (select l.id from pg_temp.restos_a_limpiar() l
                 where l.tabla = 'public.menu_items' and l.accion = 'quitar_foto');
  update public.inventory_items set image_url = null
   where id in (select l.id from pg_temp.restos_a_limpiar() l
                 where l.tabla = 'public.inventory_items' and l.accion = 'quitar_foto');

  -- 16) El correo de privacidad de prueba, vacío (D113).
  update public.business_profile set privacy_email = null
   where tenant_id in (select l.id from pg_temp.restos_a_limpiar() l where l.grupo = 'negocio');

  -- Lo que se borra por la API sigue en el lote; lo demás ya no está.
  select count(*) into v_n from pg_temp.restos_a_limpiar() l where l.accion <> 'borrar_por_api';
  if v_n > 0 then
    raise exception 'restos: después de limpiar todavía quedan % filas del lote', v_n;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('tabla', l.tabla, 'id', l.id, 'motivo', l.detalle->>'motivo')
                            order by l.tabla, l.id), '[]'::jsonb) into v_queda
    from pg_temp.restos_lote() l where l.grupo = 'se_queda';
  perform pg_temp.restos_as(null);
  return jsonb_build_object('lote', v_count, 'acciones', v_acts, 'storage', v_storage, 'auth_users', v_auth,
                            'se_queda', v_queda);
end $$;
