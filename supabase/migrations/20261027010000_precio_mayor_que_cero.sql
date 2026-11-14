-- =====================================================================
-- El precio de un plato y el de cada variante, mayores que 0 también en la
-- base (B9.1 del plan de cierre; regla B12 de docs/00: espejo obligatorio).
--
-- El editor de la carta ya pedía un precio mayor que 0, pero la base aceptaba
-- 0 (`menu_items_price_pos` era `price >= 0`) y no miraba las variantes: un
-- PATCH directo (o un error del panel) dejaba un plato a 0 que `create_order`
-- descartaba con «Alguno de los productos ya no está disponible», y una
-- variante con el precio como texto hacía fallar el cast de `create_order`
-- para todo pedido con ese plato.
--
-- 1) menu_item_price_guard (disparador BEFORE INSERT/UPDATE de price y
--    variants): el precio, si lo hay, mayor que 0; las variantes, una lista
--    de objetos con su nombre y un precio numérico mayor que 0. El mensaje es
--    de negocio (P0001): el panel lo muestra tal cual.
-- 2) menu_items_price_pos pasa a `price > 0` (respaldo del disparador),
--    NOT VALID y validada solo si ningún plato viejo tiene precio 0.
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.menu_item_price_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  -- El nombre de una variante (Normal, Doble, Triple) en el editor de la carta.
  c_label_max constant integer := 30;
begin
  if new.price is not null and new.price <= 0 then
    raise exception 'El precio del plato tiene que ser mayor que 0.';
  end if;
  if new.variants is not null then
    -- Primero la forma (una lista de objetos con nombre y precio numérico) y
    -- recién después el número: nada se castea sin mirarlo.
    if jsonb_typeof(new.variants) <> 'array'
       or exists (select 1 from jsonb_array_elements(new.variants) e
                   where jsonb_typeof(e) <> 'object'
                      or jsonb_typeof(e->'label') is distinct from 'string'
                      or char_length(btrim(e->>'label')) not between 1 and c_label_max
                      or jsonb_typeof(e->'price') is distinct from 'number') then
      raise exception 'Cada variante necesita un nombre (hasta % caracteres) y un precio.', c_label_max;
    end if;
    if exists (select 1 from jsonb_array_elements(new.variants) e where (e->>'price')::numeric <= 0) then
      raise exception 'El precio de cada variante tiene que ser mayor que 0.';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.menu_item_price_guard() from public, anon, authenticated;
comment on function public.menu_item_price_guard() is
  'B9.1 (B12): el precio de un plato y el de cada variante, mayores que 0, con un mensaje de negocio; las variantes, una lista de objetos con nombre y precio numérico.';

drop trigger if exists menu_items_price_guard on public.menu_items;
create trigger menu_items_price_guard
  before insert or update of price, variants on public.menu_items
  for each row execute function public.menu_item_price_guard();

-- El respaldo en la tabla: `price > 0`. NOT VALID para no frenar la migración
-- si producción tuviera un plato viejo a 0; se valida solo si no hay ninguno.
alter table public.menu_items drop constraint if exists menu_items_price_pos;
alter table public.menu_items
  add constraint menu_items_price_pos check (price is null or price > 0) not valid;
do $$
begin
  if not exists (select 1 from public.menu_items where price is not null and price <= 0) then
    alter table public.menu_items validate constraint menu_items_price_pos;
  end if;
end $$;
