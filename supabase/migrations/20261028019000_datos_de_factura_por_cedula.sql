-- =====================================================================
-- «Cobrar» → «Factura con datos»: los datos del comprador por su cédula
--
-- Pedido del dueño del 28-oct («pongo su cédula y debería de autocompletarse
-- los demás campos automáticamente»): al escribir una cédula (10 dígitos) o
-- un RUC (13) completos y válidos, el cuadro de cobro trae el nombre, el
-- correo y la dirección de la última factura de ese comprador en este
-- negocio. El panel solo llena lo que la caja no escribió en el cuadro (un
-- campo vacío o el nombre que trae el pedido) y avisa que se revisen.
--
-- billing_buyer_lookup(p_id) devuelve {ok:true, found:false} o
-- {ok:true, found:true, name, email, address}. Reglas:
--
-- - Quién: el mismo permiso que cobra (confirm_payment): el dueño o
--   `payments.confirm` en alguna sucursal. Un cliente o un anónimo, no.
-- - Qué se busca: solo la identificación exacta (10 o 13 dígitos, validada
--   con is_valid_billing_id antes de usarla). Sin prefijos ni búsquedas
--   parciales: no sirve para listar compradores.
-- - De dónde: public.orders del negocio de quien llama (el criterio de
--   add_billing_to_order), con factura, ese billing_id y nombre, y solo de
--   una venta cobrada (payment_status = 'pagada'): un pedido web sin pagar
--   lo puede mandar cualquiera con la cédula de otra persona y un correo
--   ajeno, y no debe llegar a la caja como sugerencia.
-- - electronic_invoices no se usa: copia los mismos datos del pedido al
--   prepararse (prepare_invoice), incluye las facturas del ambiente de
--   pruebas y no existe cuando la facturación electrónica está apagada; la
--   fuente es la que escribe la caja, con un solo criterio de conservación.
-- - Conservación (LOPDP): nunca vuelve un dato anonimizado. Se descartan
--   los pedidos con anonymized_at: la conservación los marca al vencer el
--   plazo de contacto (desde ahí la factura se guarda solo por la
--   obligación tributaria y no se reusa en la caja), delete_my_account
--   borra sus datos de factura y los marca, y a los años de facturación la
--   conservación deja billing_id y billing_name en null (ya no coinciden).
-- - Tope: rate_limit_hit por persona (60 consultas en 10 minutos; la clave
--   se guarda como HMAC, F-184).
-- - Bitácora: cada consulta válida deja sri.billing_lookup con el pedido de
--   donde salieron los datos (si los hubo), si se encontró, el tipo y la
--   identificación enmascarada (los 3 últimos dígitos, como h16); nunca la
--   identificación completa.
--
-- Idempotente (create or replace, create index if not exists) y no
-- destructiva: no cambia datos.
-- =====================================================================

-- La búsqueda exacta por identificación, la más reciente primero, solo en
-- las filas con factura (el predicado de la función).
create index if not exists orders_billing_id_lookup_idx
  on public.orders (billing_id, created_at desc)
  where billing_type = 'factura' and billing_id is not null;

create or replace function public.billing_buyer_lookup(p_id text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  -- Consultas por persona en la ventana: de sobra para una caja con fila,
  -- muy poco para recorrer identificaciones.
  c_per_staff     constant int := 60;
  c_window        constant int := 600;
  c_cedula_digits constant int := 10;
  c_visible       constant int := 3;
  v_id            text := btrim(coalesce(p_id, ''));
  v_order         public.orders%rowtype;
begin
  -- El mismo permiso que cobra (confirm_payment).
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  -- Validar antes de usarla: solo dígitos, 10 o 13, cédula o RUC válidos.
  if v_id !~ '^([0-9]{10}|[0-9]{13})$' or not public.is_valid_billing_id(v_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Esa cédula o RUC no es válido: revisa los dígitos.');
  end if;
  -- El tope cuenta las consultas que de verdad buscan (recorrer cédulas
  -- exige que sean válidas); una mal escrita no gasta el cupo de la caja.
  if public.rate_limit_hit('billing_lookup_staff', auth.uid()::text, c_per_staff, c_window) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiadas consultas de cédulas seguidas: espera unos minutos y escribe los datos a mano.');
  end if;

  select o.* into v_order
    from public.orders o
    left join public.branches b on b.id = o.branch_id
   where o.billing_type = 'factura'
     and o.billing_id = v_id
     and o.billing_name is not null
     and o.payment_status = 'pagada'
     and o.anonymized_at is null
     and coalesce(b.tenant_id, public.current_tenant_id()) = public.current_tenant_id()
   order by o.created_at desc, o.id desc
   limit 1;

  perform public.log_audit('sri.billing_lookup', 'order',
    case when v_order.id is not null then v_order.id::text end,
    jsonb_build_object(
      'found', v_order.id is not null,
      'kind', case when char_length(v_id) = c_cedula_digits then 'cedula' else 'ruc' end,
      'id_masked', repeat('*', char_length(v_id) - c_visible) || right(v_id, c_visible)));

  if v_order.id is null then
    return jsonb_build_object('ok', true, 'found', false);
  end if;
  return jsonb_build_object('ok', true, 'found', true,
    'name', v_order.billing_name,
    'email', v_order.billing_email,
    'address', v_order.billing_address);
end $$;

revoke all on function public.billing_buyer_lookup(text) from public, anon;
grant execute on function public.billing_buyer_lookup(text) to authenticated;

comment on function public.billing_buyer_lookup(text) is
  'Cobrar → «Factura con datos» (pedido del dueño del 28-oct): con una cédula o un RUC exactos y válidos, el nombre, el correo y la dirección de la última venta cobrada con factura de ese comprador en el negocio de quien llama, para llenar lo que la caja no escribió en el cuadro de cobro. Solo quien cobra (dueño o payments.confirm); nunca datos anonimizados (anonymized_at) ni de otro negocio; sin búsquedas parciales; tope de 60 consultas por persona en 10 minutos; cada consulta queda en la bitácora (sri.billing_lookup) con la identificación enmascarada. Devuelve {ok, found, name, email, address}.';
