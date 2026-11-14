-- =====================================================================
-- Con Envíos encendido, un domicilio tampoco nace en camino (D118 §1, el
-- otro camino; verificación del frente de órdenes del lote 6; 4-nov).
--
-- El problema: orders_action_guard v12 (20261104130000) cerró el PATCH de
-- «Preparando» a «En camino», pero solo mira los UPDATE. create_order
-- (SECURITY DEFINER) acepta del personal y del dueño el estado inicial
-- (paso 2, «Estado: lo fija el servidor»): con Envíos encendido, el
-- Encargado de caja creaba por la API un domicilio que nacía en
-- «motorizado» o «entregado», sin viaje en order_delivery. Después
-- dispatch_order ya no lo registraba (solo acepta nueva o preparando) y
-- delivery_costs no lo contaba: la misma consecuencia que J3, por otro
-- camino. Ensayo con rollback del verificador:
-- scratchpad/lote6/r1-verif/out-x-crear.txt. El panel siempre manda
-- «preparando» (buildAdminOrderPayload): es un hueco solo por la API.
--
-- orders_birth_guard v2 · la v1 (20261029110000, D51) con un bloque más:
-- con Envíos encendido, un domicilio que registra la sesión que llama
-- (created_by = auth.uid(): create_order lo pone así justo cuando acepta el
-- estado inicial, el del dueño y el del personal con orders.create) nace
-- solo en «nueva» o «preparando»; en «motorizado», «retirada» o
-- «entregado», P0001. «retirada» también: un domicilio ahí pasa a
-- «entregado» por la API (order_kitchen_next) y saltaría el despacho igual.
-- Sin sesión (migraciones, semillas, restauración), sin autor (lo que las
-- suites siembran como postgres con una sesión puesta) y con Envíos
-- apagado, nada cambia. authenticated no inserta en orders (D51): el único
-- camino es create_order. El interruptor se lee con get_module_switches(),
-- como el guardián v12.
--
-- Por qué en el disparador y no en create_order (como D51): cierra todos
-- los caminos que crean un pedido con la sesión de quien llama sin tocar
-- create_order (1 100 líneas), que el frente de stock por sucursal del
-- mismo lote (D117) redefine en otra migración. create_order atrapa el
-- error con su when others y responde internal_error (el texto queda en su
-- WARNING): no crea el pedido ni descuenta nada.
--
-- Idempotente (create or replace) y no destructiva: no cambia datos, el
-- disparador ni los privilegios. Se revierte con una migración nueva que
-- vuelva a la v1. Pruebas: scripts/sql/verificar-envio-por-el-despacho.sql
-- §5 y tests/unit/domicilio-no-nace-en-camino.test.ts.
-- =====================================================================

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
  -- D118 §1 (lote 6): con Envíos encendido, un domicilio sale a «En camino»
  -- solo con dispatch_order, que registra el motorizado, el costo y la hora.
  -- Quien lo registra en el panel (created_by es su sesión: create_order lo
  -- pone justo cuando acepta el estado inicial) tampoco lo hace nacer
  -- después de «Preparando»; el guardián v12 solo mira los UPDATE. Sin
  -- sesión (auth.uid() null) o sin autor, la comparación no se cumple.
  if new.created_by = auth.uid()
     and new.order_type = 'domicilio'
     and new.status in ('motorizado', 'retirada', 'entregado') then
    if (public.get_module_switches() -> 'data' -> 'module_envios') = 'true'::jsonb then
      raise exception 'Con Envíos asistidos encendido, un domicilio nace «Nueva» o «Preparando»: sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.orders_birth_guard() from public, anon, authenticated;

comment on function public.orders_birth_guard() is
  'D51 (F-265): desde la API (claims), una reserva con insumos por descontar (stock_deferred sin stock_consumed) no nace en un estado de cocina; nace «Nueva» y order_status_guard descuenta al empezarla (4.4). D118 §1 (lote 6, 4-nov): con module_envios encendido, un domicilio que registra la sesión que llama (created_by = auth.uid(), el panel por create_order) no nace en «motorizado», «retirada» ni «entregado» (P0001): sale a «En camino» con dispatch_order, que registra el viaje. create_order responde internal_error en los dos casos.';
