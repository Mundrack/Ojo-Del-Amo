-- =====================================================================
-- Por la API a un pedido solo se le cambia el estado (D51; F-264, F-265,
-- F-276 y la parte de F-241 que es un PATCH; 29-oct).
--
-- Hasta aquí `authenticated` tenía UPDATE sobre toda la tabla `orders`.
-- La única policy de UPDATE admite al dueño y `orders_staff_guard` sale con
-- `is_admin()`, y los otros guardianes miran columnas sueltas: con la sesión
-- del dueño, un PATCH cambiaba sin guardián, sin evento y sin bitácora el
-- turno de caja (también hacia uno cerrado: cambia `cash_expected`), la
-- sucursal, el tipo, el canal, la captura y su plazo, la fecha de la
-- reserva, el cliente, los consentimientos, el permiso de salud, la marca
-- de anonimizado, `created_at` y `state_changed_at` (F-241, F-264); el
-- personal con `orders.update_status` o `payments.confirm` apagaba
-- `stock_deferred` de una reserva y la cocina la empezaba sin descontar
-- nada (F-265). `anon` conservaba SELECT y UPDATE sobre `orders` (sin
-- policy: 0 filas) y `order_events` daba INSERT, UPDATE y DELETE a `anon` y
-- `authenticated` (F-276): solo la RLS frenaba la pista de auditoría.
--
-- Verificado antes de escribir (sondas de la revisión E3, `ordenes.md`, y
-- consultas de solo lectura del 29-oct):
-- - el único PATCH del panel sobre `orders` es el del estado
--   (`lib/services/order-admin.ts`, `update({ status })` con la
--   precondición `.eq("status", from)`); ninguna Edge Function toca
--   `orders` ni `order_events`;
-- - las 32 funciones que escriben `orders` y las 13 que escriben
--   `order_events` (entre ellas los disparadores `log_order_event`,
--   `log_order_delete` y `order_status_guard`) son SECURITY DEFINER y su
--   dueño es postgres: el privilegio por columna no las toca. Los disparadores que cambian NEW
--   (`order_status_guard` fija `stock_consumed` y `stock_deferred`,
--   `orders_cash_session` el turno) tampoco: Postgres mira el privilegio
--   sobre las columnas del SET, no sobre lo que un disparador escribe;
-- - ninguna función sin SECURITY DEFINER escribe `orders` ni `order_events`;
-- - ninguna policy, vista ni función SECURITY INVOKER que use `anon` lee
--   `orders`.
--
-- Qué cambia:
-- 1) `anon` sin ningún privilegio sobre `orders`: la web crea con
--    `create_order` y sigue sus pedidos con `track_orders_v2`.
-- 2) `authenticated` cambia solo `orders.status` (privilegio por columna):
--    el PATCH de la tarjeta sigue igual, con su RLS y sus guardianes; otra
--    columna da 42501 «permission denied for table orders» a todos, también
--    al dueño. La lectura (SELECT) no cambia: Realtime y las pantallas.
-- 3) `order_events` sin INSERT, UPDATE ni DELETE por la API; la lectura del
--    personal (policy `order_events_select_admin_or_staff`) no cambia.
-- 4) `orders_birth_guard` (BEFORE INSERT): desde la API (directo o por una
--    RPC SECURITY DEFINER con la sesión de quien llama, como `create_order`)
--    una reserva con insumos por descontar no nace en un estado de cocina:
--    nace «Nueva» y `order_status_guard` descuenta cuando la cocina la
--    empieza (4.4). Es el segundo camino de F-265. Las sesiones sin claims
--    (migraciones, semillas, restauración) no pasan por aquí.
--
-- `orders_staff_guard` y los demás guardianes se quedan como defensa en
-- profundidad. Idempotente (revoke y grant, create or replace, el
-- disparador se recrea) y no destructiva: no cambia datos. Se revierte con
-- `grant update on public.orders to authenticated` (y los demás privilegios
-- de antes) en una migración nueva.
-- =====================================================================

-- 1) anon no lee ni escribe pedidos.
revoke all on table public.orders from public, anon;

-- 2) authenticated: solo el estado. Revocar UPDATE de la tabla quita también
--    el de cada columna, así que repetir la migración deja lo mismo.
revoke update on table public.orders from authenticated;
grant update (status) on table public.orders to authenticated;

-- 3) La pista de auditoría no se escribe por la API.
revoke insert, update, delete on table public.order_events from public, anon, authenticated;

-- 4) Una reserva con insumos por descontar nace «Nueva» (F-265).
create or replace function public.orders_birth_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- Con claims (la API, directo o por una RPC con la sesión de quien llama)
  -- una reserva que descuenta al empezar (`stock_deferred` sin
  -- `stock_consumed`, lo que fija create_order) no nace en la cocina: si
  -- naciera ahí, no saldría nunca de «nueva» y nunca descontaría (4.4).
  if auth.uid() is not null
     and new.order_type = 'reserva'
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado')
     and new.stock_deferred
     and new.stock_consumed is null then
    raise exception 'Una reserva nace «Nueva»: la cocina la empieza el día del evento.'
      using errcode = 'P0001';
  end if;
  return new;
end $$;

revoke all on function public.orders_birth_guard() from public, anon, authenticated;
comment on function public.orders_birth_guard() is
  'D51 (F-265): desde la API (claims), una reserva con insumos por descontar (stock_deferred sin stock_consumed) no nace en un estado de cocina; nace «Nueva» y order_status_guard descuenta al empezarla (4.4).';

drop trigger if exists trg_orders_birth_guard on public.orders;
create trigger trg_orders_birth_guard
  before insert on public.orders
  for each row execute function public.orders_birth_guard();
