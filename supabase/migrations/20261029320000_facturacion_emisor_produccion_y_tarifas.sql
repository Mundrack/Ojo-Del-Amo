-- =====================================================================
-- Configuración → Facturación: el emisor en producción, el remitente y la
-- copia del correo, el RUC del proveedor y las tarifas de la Tabla 17
-- (D77 y D78; F-311, F-312, F-313 y F-314; 29-oct).
--
-- Lo que encontró la revisión E5 (verificación adversaria):
-- - F-311: `save_sri_emission_point` solo fijaba el secuencial de la
--   factura en pruebas (ambiente 1, tipo 01); el de producción y los de las
--   notas de crédito nacían en 1 y el panel no los alcanzaba, y un JSON sin
--   `next_sequential` lo volvía a 1. El panel adivinaba «ya emitió» con
--   `next_sequential > 1`.
-- - F-312: el panel no tenía campo para `sender_email` ni `copy_email`, y
--   `save_sri_issuer` los dejaba en NULL en cada guardado del formulario.
-- - F-313: `save_tax_rate_period` aceptaba un porcentaje con el código de
--   otra tarifa (15 % con el código 2) y periodos del mismo tipo que se
--   cruzan.
-- - F-314: el «RUC Proveedor» sale en cada factura (campoAdicional del XML)
--   y se cambiaba sin la reautenticación fuerte ni el antes y el después.
--
-- Qué cambia (las firmas y los permisos de cada función, iguales):
-- A) `save_sri_emission_point` v2: cuatro claves opcionales, una por
--    ambiente y tipo (`c_keys`); lo que viene es un entero de 1 a
--    999 999 999 y lo que no viene no se toca. Primero bloquea y revisa los
--    puntos de la caja: si uno que ya emitió cambiaría su código o su
--    secuencial, responde invalid_state y no cambia ninguno (la v1 ya había
--    cambiado los anteriores del bucle cuando respondía así).
-- B) La vista `sri_emission_point_status` (security_invoker, solo lectura):
--    cada punto con `emitted`, si ya tiene comprobantes.
-- C) `save_sri_issuer` v5: el remitente y la copia se validan como un
--    correo simple (la regla de add_billing_to_order y, sin `< > " ( ) , ; :
--    [ ] \`, la de F-175); el remitente, la copia y el RUC del proveedor que
--    el JSON no trae se conservan, y vacíos se borran. El RUC del proveedor
--    entra en la lista de F-164: cambiarlo pide la reautenticación fuerte y
--    el motivo y queda con el antes y el después.
-- D) `save_tax_rate_period` v3: el par porcentaje–código de la Tabla 17
--    (`c_table17`), el código 8 solo y siempre en un periodo turístico, y
--    sin cruces con otro periodo del mismo tipo. La única excepción es el
--    cambio de la tarifa vigente: un periodo nuevo SIN fecha de fin cierra
--    la vigente sin fin que empezó antes el día anterior a él (queda en la
--    bitácora como `closed_previous`). Un periodo con fin que cae dentro de
--    la vigente se rechaza: cerrarla dejaría los días siguientes sin tarifa.
--
-- Idempotente (create or replace, revoke y grant) y no destructiva: no
-- cambia datos. Se revierte volviendo a crear la v1 de
-- save_sri_emission_point (20261012190000), la v4 de save_sri_issuer
-- (20261027380000) y la v2 de save_tax_rate_period (20261015100000), y
-- borrando la vista, en una migración nueva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- A) Los cuatro secuenciales de un punto de emisión (D77, F-311)
-- ---------------------------------------------------------------------
create or replace function public.save_sri_emission_point(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- El número del comprobante lleva 9 dígitos.
  c_seq_max  constant bigint := 999999999;
  -- La clave de p que trae el secuencial de cada ambiente (1 pruebas, 2
  -- producción) y tipo (01 factura, 04 nota de crédito). Gemela de
  -- EMISSION_SEQUENCES (lib/sri-config-pure.ts, prueba unitaria).
  c_keys     constant jsonb := '{"1-01": "next_sequential", "1-04": "credit_next_sequential", "2-01": "production_next_sequential", "2-04": "production_credit_next_sequential"}';
  v_register uuid := public.try_uuid(p->>'cash_register_id');
  v_code     text := btrim(coalesce(p->>'code', ''));
  v_estab    uuid;
  v_env      int;
  v_doc      text;
  v_slot     text;
  v_raw      numeric;
  v_next     bigint;
  v_seqs     jsonb := '{}'::jsonb;
  v_emitted  text[] := '{}';
  v_row      public.sri_emission_points%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño configura la facturación.');
  end if;
  select e.id into v_estab
    from public.cash_registers r join public.sri_establishments e on e.branch_id = r.branch_id
   where r.id = v_register and e.tenant_id = public.current_tenant_id();
  if v_estab is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Primero registra el establecimiento de esa sucursal.');
  end if;
  if v_code !~ '^[0-9]{3}$' or v_code = '000' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El punto de emisión lleva 3 dígitos y el secuencial va de 1 a 999 999 999.');
  end if;
  -- Se valida antes de convertir: lo que viene es un entero de 1 a
  -- 999 999 999. Lo que no viene no se toca (en la v1, sin next_sequential
  -- volvía a 1).
  for v_slot in select k from jsonb_object_keys(c_keys) k loop
    if p ? (c_keys->>v_slot) then
      v_raw := public.try_numeric(p->>(c_keys->>v_slot));
      if v_raw is null or v_raw <> trunc(v_raw) or v_raw not between 1 and c_seq_max then
        return jsonb_build_object('ok', false, 'error', 'invalid_input',
          'message', 'Cada secuencial es un número entero de 1 a 999 999 999.');
      end if;
      v_seqs := v_seqs || jsonb_build_object(v_slot, v_raw::bigint);
    end if;
  end loop;
  -- Primero se bloquean y se revisan los puntos de la caja (prepare_invoice
  -- numera con la fila bloqueada): si uno que ya emitió cambiaría su código
  -- o su secuencial, no cambia ninguno.
  for v_row in select * from public.sri_emission_points
                where cash_register_id = v_register
                order by environment, doc_type
                  for update loop
    v_slot := v_row.environment || '-' || v_row.doc_type;
    if exists (select 1 from public.electronic_invoices i where i.emission_point_id = v_row.id) then
      if v_row.code <> v_code or (v_seqs->>v_slot)::bigint <> v_row.next_sequential then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', format('Ese punto de emisión ya emitió comprobantes (%s, %s): su código y su secuencial ya no cambian.',
                            case when v_row.environment = 1 then 'pruebas' else 'producción' end,
                            case when v_row.doc_type = '01' then 'factura' else 'nota de crédito' end));
      end if;
      v_emitted := v_emitted || v_slot;
    end if;
  end loop;
  foreach v_env in array array[1, 2] loop
    foreach v_doc in array array['01', '04'] loop
      v_slot := v_env || '-' || v_doc;
      -- El que ya emitió queda como está (código y secuencial revisados arriba).
      continue when v_slot = any (v_emitted);
      v_next := (v_seqs->>v_slot)::bigint;
      update public.sri_emission_points
         set code = v_code, establishment_id = v_estab, next_sequential = coalesce(v_next, next_sequential)
       where cash_register_id = v_register and environment = v_env and doc_type = v_doc;
      if not found then
        insert into public.sri_emission_points (establishment_id, cash_register_id, code, environment, doc_type, next_sequential)
        values (v_estab, v_register, v_code, v_env, v_doc, coalesce(v_next, 1));
      end if;
    end loop;
  end loop;
  perform public.log_audit('sri.emission_point_saved', 'cash_register', v_register::text,
    jsonb_build_object('code', v_code, 'sequentials', v_seqs));
  return jsonb_build_object('ok', true);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'error', 'duplicate',
    'message', 'Otra caja de ese establecimiento ya usa ese código.');
end $$;
revoke all on function public.save_sri_emission_point(jsonb) from public, anon;
grant execute on function public.save_sri_emission_point(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- B) Si un punto ya emitió, lo dice la base (D77, F-311)
-- ---------------------------------------------------------------------
create or replace view public.sri_emission_point_status with (security_invoker = true) as
  select p.id, p.tenant_id, p.establishment_id, p.cash_register_id, p.code, p.environment,
         p.doc_type, p.next_sequential,
         exists (select 1 from public.electronic_invoices i where i.emission_point_id = p.id) as emitted
    from public.sri_emission_points p;
revoke all on public.sri_emission_point_status from public, anon, authenticated;
grant select on public.sri_emission_point_status to authenticated;
comment on view public.sri_emission_point_status is
  'D77 (F-311): cada punto de emisión con emitted (si ya tiene comprobantes: su código y su secuencial ya no cambian). Con security_invoker: la RLS de sri_emission_points y de electronic_invoices es la de quien lee (Configuración → Facturación, el dueño). Solo lectura.';

-- ---------------------------------------------------------------------
-- C) El remitente, la copia y el RUC del proveedor (D77, F-312 y F-314)
-- ---------------------------------------------------------------------
create or replace function public.save_sri_issuer(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  -- D77: un correo simple, con la regla de add_billing_to_order y sin lo que
  -- el proveedor de correo podría leer aparte (la regla de F-175).
  c_email_re     constant text := '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$';
  c_email_unsafe constant text := '[<>"(),;:\[\]\\]';
  c_email_max    constant int := 254;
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
  v_doc     boolean;
  v_new     jsonb;
  v_before  jsonb;
  v_diff    jsonb := '{}'::jsonb;
  v_mail    text;
  v_sender  text;
  v_copy    text;
  v_provider text;
  k         text;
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
  -- D77 (F-312): el remitente y la copia, si vienen, son un correo simple.
  foreach k in array array['sender_email', 'copy_email'] loop
    v_mail := nullif(lower(btrim(coalesce(p->>k, ''))), '');
    if v_mail is not null and (v_mail !~ c_email_re or v_mail ~ c_email_unsafe
                               or char_length(v_mail) > c_email_max) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Revisa el correo remitente y el de la copia: cada uno es una sola dirección, como facturas@turestaurante.com.');
    end if;
  end loop;
  v_tourism := coalesce(case when jsonb_typeof(p->'tourism_registry') = 'boolean'
                             then (p->>'tourism_registry')::boolean end, false);
  select * into v_old from public.sri_issuer_settings where legal_entity_id = v_entity for update;
  -- D77: el remitente, la copia y el RUC del proveedor que el JSON no trae se
  -- conservan (antes, guardar el formulario borraba los dos correos); vacíos,
  -- se borran.
  v_sender := case when p ? 'sender_email' then nullif(lower(btrim(coalesce(p->>'sender_email', ''))), '')
                   else v_old.sender_email end;
  v_copy := case when p ? 'copy_email' then nullif(lower(btrim(coalesce(p->>'copy_email', ''))), '')
                 else v_old.copy_email end;
  v_provider := case when p ? 'provider_ruc' then nullif(btrim(coalesce(p->>'provider_ruc', '')), '')
                     else v_old.provider_ruc end;
  -- 2.5 (SA-2): con catastro (y licencia vigente) la factura usa la tarifa
  -- turística; sin fila, el emisor no tenía catastro. B9.1 (S15): el recargo
  -- de servicio y el tope de consumidor final también cambian lo que se
  -- factura (sin fila, los de fábrica: 0 % y 50 USD).
  v_legal := v_tourism is distinct from coalesce(v_old.tourism_registry, false)
             or v_luaf is distinct from v_old.luaf_until
             or round(v_pct, 2) is distinct from coalesce(v_old.service_charge_pct, 0)
             or round(v_cap, 2) is distinct from coalesce(v_old.final_consumer_cap, 50);
  -- F-164: lo que sale en cada factura también (sin fila, aún no hay emisor:
  -- la primera vez no se pide). D77 (F-314): el RUC del proveedor sale en
  -- cada factura como campoAdicional «RUC Proveedor».
  v_new := jsonb_build_object(
    'trade_name', nullif(btrim(coalesce(p->>'trade_name', '')), ''),
    'head_office_address', v_addr,
    'special_taxpayer', nullif(btrim(coalesce(p->>'special_taxpayer', '')), ''),
    'withholding_agent', nullif(btrim(coalesce(p->>'withholding_agent', '')), ''),
    'card_payment_code', coalesce(p->>'card_payment_code', '19'),
    'provider_ruc', v_provider);
  v_before := case when v_old.legal_entity_id is null then v_new else jsonb_build_object(
    'trade_name', v_old.trade_name, 'head_office_address', v_old.head_office_address,
    'special_taxpayer', v_old.special_taxpayer, 'withholding_agent', v_old.withholding_agent,
    'card_payment_code', v_old.card_payment_code::text, 'provider_ruc', v_old.provider_ruc) end;
  for k in select jsonb_object_keys(v_new) loop
    if v_new->k is distinct from v_before->k then
      v_diff := v_diff || jsonb_build_object(k || '_from', v_before->k, k || '_to', v_new->k);
    end if;
  end loop;
  v_doc := v_diff <> '{}'::jsonb;
  if v_legal or v_doc then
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
    v_provider, v_sender, v_copy,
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
    case when v_legal or v_doc
         then v_diff
              || case when v_legal then jsonb_build_object(
                   'tourism_registry_from', coalesce(v_old.tourism_registry, false),
                   'tourism_registry_to', v_tourism,
                   'luaf_until_from', v_old.luaf_until, 'luaf_until_to', v_luaf,
                   'service_charge_pct_from', coalesce(v_old.service_charge_pct, 0),
                   'service_charge_pct_to', round(v_pct, 2),
                   'final_consumer_cap_from', coalesce(v_old.final_consumer_cap, 50),
                   'final_consumer_cap_to', round(v_cap, 2)) else '{}'::jsonb end
              || jsonb_build_object('reason', v_reason)
         else '{}'::jsonb end);
  return jsonb_build_object('ok', true, 'id', v_entity);
exception when invalid_text_representation then
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Revisa los datos del emisor.');
end $$;
revoke all on function public.save_sri_issuer(jsonb) from public, anon;
grant execute on function public.save_sri_issuer(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- D) Las tarifas de IVA por fecha: la Tabla 17 y sin cruces (D78, F-313)
-- ---------------------------------------------------------------------
create or replace function public.save_tax_rate_period(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  -- D78: los pares código–porcentaje de la Tabla 17 de la ficha técnica
  -- (docs/22 §2.2) que puede tener una tarifa por fecha; 6 (no objeto) y 7
  -- (exento) son categorías del plato. Gemela de SRI_TAX_RATE_CODES
  -- (lib/sri-config-pure.ts, prueba unitaria).
  c_table17        constant jsonb := '{"0": 0, "2": 12, "3": 14, "4": 15, "5": 5, "8": 8, "10": 13}';
  -- El IVA diferenciado (8 %): solo para el catastro turístico.
  c_differentiated constant text := '8';
  v_from    date := public.try_date(p->>'starts_on');
  v_to      date := public.try_date(p->>'ends_on');
  v_rate    numeric := public.try_numeric(p->>'rate');
  v_code    text := btrim(coalesce(p->>'sri_code', ''));
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_tourism boolean;
  v_clash   public.tax_rate_periods%rowtype;
  v_closed  uuid[];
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
  -- D78: el porcentaje es el del código en la Tabla 17.
  if (c_table17->>v_code) is null or round(v_rate, 2) <> (c_table17->>v_code)::numeric then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El porcentaje no corresponde al código de la Tabla 17 del SRI (15 % es el código 4; 8 %, el 8).');
  end if;
  if (v_code = c_differentiated) <> v_tourism then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El 8 % (código 8) es solo para un periodo del catastro turístico, y un periodo turístico lleva el código 8.');
  end if;
  -- D78: sin cruces con otro periodo del mismo tipo. El candado del negocio
  -- evita que dos guardados a la vez se crucen entre sí.
  perform pg_advisory_xact_lock(hashtext('ojo.tax_rate_periods:' || public.current_tenant_id()::text));
  select * into v_clash from public.tax_rate_periods t
   where t.tenant_id = public.current_tenant_id() and t.tourism_only = v_tourism
     and daterange(t.starts_on, t.ends_on, '[]') && daterange(v_from, v_to, '[]')
     -- El cambio de la tarifa vigente: la nueva, sin fin, cierra la vigente
     -- sin fin que empezó antes (abajo). Con fin, se rechaza: cerrarla
     -- dejaría los días de después sin tarifa.
     and not (v_to is null and t.ends_on is null and t.starts_on < v_from)
   order by t.starts_on
   limit 1;
  if found then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('Ese periodo se cruza con la tarifa del %s %% que empieza el %s: revisa las fechas.',
                        trim_scale(v_clash.rate), to_char(v_clash.starts_on, 'DD/MM/YYYY')));
  end if;
  with closed as (
    update public.tax_rate_periods t set ends_on = v_from - 1
     where t.tenant_id = public.current_tenant_id() and t.tourism_only = v_tourism
       and v_to is null and t.ends_on is null and t.starts_on < v_from
    returning t.id)
  select coalesce(array_agg(id), '{}') into v_closed from closed;
  insert into public.tax_rate_periods (starts_on, ends_on, rate, sri_code, tourism_only, decree)
  values (v_from, v_to, round(v_rate, 2), v_code, v_tourism,
          nullif(btrim(coalesce(p->>'decree', '')), ''))
  returning id into v_id;
  perform public.log_audit('sri.tax_period_saved', 'tax_rate_period', v_id::text,
    jsonb_build_object('rate', round(v_rate, 2), 'code', v_code, 'tourism_only', v_tourism,
                       'from', v_from, 'to', v_to, 'closed_previous', to_jsonb(v_closed), 'reason', v_reason));
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.save_tax_rate_period(jsonb) from public, anon;
grant execute on function public.save_tax_rate_period(jsonb) to authenticated;
