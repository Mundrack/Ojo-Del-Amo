-- =====================================================================
-- G05 · el encargado de caja vuelve a poder cobrar en efectivo desde la
-- tarjeta del pedido (hallazgo previo de G05, reproducido en 2.3).
--
-- Postgres corre los disparadores BEFORE de una tabla en orden alfabético
-- por nombre. trg_orders_cash_session («cash») corría antes que
-- trg_orders_staff_guard («staff»): ponía cash_session_id y el guardián,
-- que solo deja al personal cambiar el estado y el cobro, veía una columna
-- más cambiada y lo rechazaba («El personal solo cambia el estado y el
-- cobro del pedido.»). Con module_caja encendido (en producción desde el
-- 14-oct) el encargado no podía cobrar ni revertir un cobro en efectivo
-- desde la tarjeta; el dueño sí, porque el guardián no lo revisa.
--
-- El disparador pasa a llamarse trg_orders_turno_de_caja («turno», después
-- de «staff» y de «state»): el guardián compara lo que pidió el personal y
-- recién después se pone el turno. Que el personal escriba cash_session_id
-- a mano lo sigue rechazando el guardián. Misma función, mismo momento
-- (before insert or update of payment_status).
-- Idempotente y no destructiva.
-- =====================================================================

do $$
begin
  if exists (
    select 1 from pg_trigger
     where tgname = 'trg_orders_cash_session'
       and tgrelid = 'public.orders'::regclass
  ) then
    alter trigger trg_orders_cash_session on public.orders rename to trg_orders_turno_de_caja;
  end if;
end $$;

comment on trigger trg_orders_turno_de_caja on public.orders is
  'G05: anota el cobro en efectivo en el turno de caja abierto de quien cobra. Va después de trg_orders_staff_guard por orden alfabético (2026-10-15).';
