-- F-79 · Un mes con más de 150 orígenes no se podía cerrar (B5 del plan de
-- cierre, docs/41).
--
-- Antes de cerrar un mes, acct_before_close pasa a borradores lo que pasó en
-- él. Lo hacía en una sola tanda de 150 orígenes y, si quedaba algo después
-- (`next`), no cerraba: «Quedan orígenes de ese mes por pasar a borradores».
-- Pero la lista de orígenes de acct_generate_core trae siempre los turnos,
-- los movimientos de caja, las compras, los gastos fijos, los envíos y los
-- días de inventario del mes, aunque ya estén aprobados y no hayan cambiado
-- (solo los pedidos sin cambios se saltan). Un mes real del restaurante
-- tiene más de 150, así que nunca cerraba, aunque se hubiera generado y
-- aprobado todo. Lo encontró el sembrador de datos de prueba al cerrar el
-- primer mes completo.
--
-- Ahora recorre el mes por tandas, con el mismo cursor que usa el panel,
-- hasta el final. Con todo ya generado, cada tanda solo compara
-- (acct_sync_one responde «unchanged»). Hay un tope de 20 tandas (3 000
-- orígenes) para no pasar del tiempo de una consulta del panel: un mes con
-- más que eso pide «Generar borradores» como antes. Idempotente y no
-- destructiva: solo redefine la función, con la misma firma y permisos.

create or replace function public.acct_before_close(p_entity uuid, p_period date, p_end date)
returns text
language plpgsql security definer
set search_path = public
as $$
declare
  c_chunk      constant int := 150;
  c_max_chunks constant int := 20;
  v_res    jsonb;
  v_after  text;
  v_errors int := 0;
  v_first  text;
  v_chunks int := 0;
begin
  loop
    v_chunks := v_chunks + 1;
    v_res := public.acct_generate_core(p_period, p_end, v_after, c_chunk);
    if v_res->>'ok' is distinct from 'true' then
      return v_res->>'message';
    end if;
    if coalesce((v_res->>'error_count')::int, 0) > 0 then
      v_errors := v_errors + (v_res->>'error_count')::int;
      v_first := coalesce(v_first, v_res->'errors'->0->>'message');
    end if;
    v_after := v_res->>'next';
    exit when v_after is null;
    if v_chunks >= c_max_chunks then
      return 'Quedan orígenes de ese mes por pasar a borradores: pulsa «Generar borradores» para ese mes y vuelve a cerrar.';
    end if;
  end loop;
  if v_errors > 0 then
    return format('Hay %s orígenes de ese mes que no se pudieron pasar a los libros (el primero: %s): corrígelos antes de cerrar.',
                  v_errors, v_first);
  end if;
  return null;
end $$;

revoke all on function public.acct_before_close(uuid, date, date) from public, anon, authenticated;
comment on function public.acct_before_close(uuid, date, date) is
  'G16a/G16b (F-79): antes de cerrar un mes, pasa a borradores lo que pasó en él, por tandas de 150 hasta el final (tope de 20 tandas). Devuelve null si todo pasó, o el mensaje de por qué no cierra (errores de orígenes o más de 3 000). Interna.';
