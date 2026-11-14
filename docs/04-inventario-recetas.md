# 04 · Inventario, recetas y producción

Ruta: `/admin/inventario` · Componentes: `components/admin/inventory/`
(`InventoryForm`, `InventoryRow`, `ProductionPanel` y sus piezas) · Reglas:
`lib/inventory-pure.ts` · Lectura: `lib/inventory.ts` · Escrituras:
`lib/services/inventory.ts` · Tablas: `inventory_items`, `recipes`, `purchases`

## Las tres piezas

```
inventory_items          recipes                    menu_items
(qué tengo)      ←────  (qué lleva cada plato) ────→  (qué vendo)
     ↑                                                     │
     │                                              target_batch
  purchases                                     (cuántos quiero poder hacer)
  (qué compré)
```

> **Cada sucursal con su stock (D117, 4-nov).** El stock y el costo promedio
> van por sucursal (`inventory_stock`; cada movimiento lleva su sucursal) y
> `inventory_items.quantity` y `avg_cost` son el total del negocio. La receta
> es una sola para todas: una venta descuenta la receta del stock de la
> sucursal del pedido, y lo que se cancela, se anula o se quita vuelve a esa
> misma sucursal. Una compra entra a su sucursal; el ajuste, la merma y el
> mínimo propio son de una sucursal; el traslado (`transfer_stock`) mueve
> stock al costo entre dos sucursales **de la misma empresa** (entre dos RUC es
> una venta y la registra el contador). «Agotado», la producción posible y la
> compra sugerida miran la sucursal (la compra sugerida de «todas» suma lo que
> le falta a cada una). Una sucursal nueva empieza en 0 y no se cierra con
> stock. Con una sola sucursal, todo es como antes. El costo de ventas del día
> va por entidad y por sucursal (`docs/36`).

## El libro de movimientos y el costo promedio (H34)

Desde H34 **cada cambio de stock es un movimiento** en `inventory_movements`
(compra, venta, ajuste, merma, devolución, apertura) con su cantidad, su
costo unitario y el saldo y el promedio que dejó. `inventory_items.quantity`
es la caché del saldo (siempre igual a la suma de los movimientos) y
`avg_cost` el **costo promedio ponderado**: cada compra con precio lo
recalcula (`(saldo × promedio + cantidad × precio) / saldo nuevo`); una
compra sin precio entra al promedio y no lo mueve; una venta sale al
promedio vigente y una devolución vuelve al costo con el que salió; anular
una compra le quita su aporte (D58, abajo). Así el
costo de ventas de un pedido es Σ cantidad × costo y el inventario valorado
es Σ stock × promedio (`/admin/inventario` lo muestra por insumo y en total;
`/admin/inventario/movimientos` lista el libro con filtros y CSV).

La única puerta es `inventory_apply` (`docs/02`); el UPDATE directo de la
cantidad se rechaza. Desde el panel, el lápiz de la cantidad guarda un
**ajuste** (la cantidad real contada, por la diferencia) o una **merma** (lo
que se perdió, siempre con motivo) por la RPC `adjust_stock`.

## Cómo entra el stock

**Manualmente** desde `/admin/inventario` (editar cantidad inline), o
**automáticamente** al registrar una compra en `/admin/gastos/stock`.

`PurchaseForm.tsx` llama a la RPC `register_purchase(p, p_apply_stock)`, que
en **una transacción**:
1. Inserta la fila en `purchases` (el gasto).
2. Si "sumar al inventario" está marcado, **suma de forma relativa**
   (`quantity = quantity + x`) al `inventory_items` elegido; si no se eligió
   ninguno, busca por nombre exacto y, si no existe, lo crea con
   `category: "otros"`.
3. **Compra del hogar (H05):** con la casilla «Esto es del hogar» la compra
   va con `scope = 'hogar'` y nunca suma al inventario, aunque se haya pedido.
3b. **Por paquete (D128, migración `20261105120000`):** un insumo puede tener
   su unidad de compra (`purchase_unit`, «paquete») y cuánto trae
   (`purchase_factor`, 12 lonjas); se fija al crearlo o en su fila del
   inventario («Unidad de compra»). Una compra en esa unidad suma al stock la
   cantidad por el factor y entra al costo el precio entre el factor (2
   paquetes de 12 a 6,00: 24 lonjas a 0,50); la compra sigue valiendo 12,00
   y la contabilidad no cambia. El factor queda congelado en
   `purchases.stock_factor`: anular o borrar la compra devuelve lo que entró,
   aunque después cambie el del insumo. «Nueva compra» ofrece las dos
   unidades y dice cuánto entra al stock.
4. **La sucursal (D117):** la compra entra al stock de `p.branch_id` (por
   omisión, la principal; la del hogar, siempre la principal). Gastos → Stock
   lee `my_purchase_branches()` (las no cerradas donde la sesión tiene
   `expenses.manage` o `inventory.manage`): con dos o más, «Nueva compra» deja
   elegir; con una, manda esa.

**Anular una compra** (`void_purchase`, R6b-2; antes se borraba con
`delete_purchase`) resta del inventario lo que esa compra sumó, en la
misma transacción, como una compra en negativo: no es merma ni ajuste, así
que no cuenta como costo (F-51). Desde D58 (migración `20261029200000`,
F-316) sale **al precio de la compra** y deshace también su aporte al costo
promedio: el promedio queda en `(saldo × promedio − cantidad × precio) /
saldo nuevo`, con piso 0 (10 kg a 1,00 más una compra mal escrita de 10 kg a
30,00 daban 15,50; anulada, vuelve a 1,00). Sin stock que quede, el promedio
no cambia, y una compra a 0, que no lo movió al entrar, tampoco lo mueve al
anularse. Si parte del insumo ya se usó al promedio inflado, el costo de
ventas de esos días se quedó con la diferencia y lo que queda puede valer
menos que su costo real (en el peor caso, el piso 0). La compra no se borra:
queda tachada con su motivo y sale de Finanzas. Si parte del insumo ya se
usó, el stock queda en 0 y el mensaje lo avisa (D24). En las compras anteriores a
H05 no se sabe si sumaron, así que no se toca el stock y el mensaje pide
revisarlo a mano.

Desde la Fase 2 del plan (2026-10-08) el navegador ya no lee-modifica-escribe
el stock: un descuento concurrente de `create_order` no se pisa. El formulario
revisa `error` **y** `result.ok` y muestra el `message` del servidor.

## Cómo sale el stock

**Solo por `create_order`**, al crear un pedido. Ver [03 · Pedidos](03-pedidos.md).
Desde H28 también cuentan los **ingredientes personalizables** del plato
(`menu_item_components`, `docs/14`): agregar uno con insumo descuenta su
`quantity_needed` por unidad; quitar uno incluido descuenta de menos esa
cantidad (la receta sigue siendo la base; el componente dice cuánto de ella
es ese ingrediente). Desde F-488 (migración `20261105110000`) eso se suma
**por línea**: si un ingrediente quitado pesa más que la receta, su línea
queda en 0 y no le resta a otra línea del pedido, como en
`order_line_stock_needs` (quitar o corregir un plato, la reserva el día de la
cocina).

Y vuelve a entrar si el pedido se cancela (`order_status_guard`), y se vuelve
a descontar si se reactiva. Un pedido no se borra por la API desde P4c (R6:
`authenticated` no tiene DELETE en `orders`); `restore_stock_on_delete` solo
actúa en un borrado de mantenimiento, fuera de la app.

> **Un plato sin receta no descuenta nada.** Es una decisión deliberada: deja
> cargar recetas de a poco sin bloquear la venta. La contra es que hasta que
> cargues recetas, **el control de stock no hace nada**.

## Recetas y objetivos de producción

`ProductionPanel` (botón "Objetivos y recetas") permite definir, por plato:

1. **La receta** — qué ingredientes y cuánto consume **una** unidad.
   Ej: Piña Lamb = 0.16 kg carne de cordero + 1 pan + …
2. **El objetivo** (`menu_items.target_batch`) — cuántas unidades se quiere
   poder preparar.

Con eso el sistema calcula el **mínimo efectivo por ingrediente**:

```
mínimo efectivo = max(min_quantity manual, suma de lo que exigen los objetivos)
```

Es decir: si quieres poder hacer 20 Piña Lamb, necesitas al menos
20 × 0.16 = 3.2 kg de carne de cordero. Ese número se compara con lo que hay.

Al guardar, `ProductionPanel` llama a la RPC `set_recipe(menu_item, target,
rows)` (vía `saveRecipe` de `lib/services/inventory.ts`; una fila a medias se
rechaza con un aviso en vez de omitirse), que en una sola transacción fija el
objetivo y reemplaza las recetas del plato. Si algo falla no queda el objetivo
guardado con la receta a medias (Fase 2 del plan, 2026-10-08).

**Recetas por variante y del combo (F-133, migración `20261027240000`).** Un
plato puede tener, además de su receta, la **receta propia de una variante**
(`recipes.variant_key`: la «Doble» con dos carnes) y **lo que agrega el
combo** (`recipes.is_combo`: las papas y la bebida). Una variante sin receta
propia usa la del plato (respuesta del dueño del 25-oct). La regla vive en una
sola función, `recipe_lines_for(plato, variante, combo)`, que usan
`create_order` v22 (guarda además `order_items.variant_key`),
`order_line_stock_needs` (corregir, quitar, pasar de cuenta y la reserva al
empezar), la cortesía y Finanzas → Platos; las líneas viejas, sin la clave, se
resuelven por su etiqueta (`menu_variant_key`). En el panel, «Objetivos y
recetas» muestra una receta por parte (`DishRecipes`) y el importador acepta
las columnas `variante` y `combo` (`docs/dueno/guias/recetas.md`). El
**mínimo** cuenta solo la receta del plato: el objetivo es por plato. La
**producción posible** (D48) usa la receta de cada variante vendida y lo del
combo. Prueba: `verificar-recetas-variantes.sql` (antes de la migración
falla), `recetas-importar.test.ts` e `inventario.test.ts`.

## Los 5 niveles de alerta

`InventoryRow` colorea cada item según la cobertura (cantidad / mínimo
efectivo). Desde H31b la regla vive en un solo lugar, `stockLevel` de
`lib/inventory-pure.ts` (antes la página y cada tarjeta tenían su copia), y
la prueban `tests/unit/inventario.test.ts`:

| Color | Nivel | Cobertura |
| --- | --- | --- |
| 🟢 Verde / dorado | `ok` | 100 % o más, o sin mínimo y cantidad > 0 |
| 🟡 Amarillo | `warning` («Ojo») | de 70 % a menos de 100 % |
| 🟠 Naranja | `low` («Bajo») | de 30 % a menos de 70 % |
| 🔴 Rojo | `critical` («Crítico») | menos de 30 % |
| 🔴 Rojo titilando | `empty` («Sin stock») | cantidad 0 o menos |

## Producción posible: cuánto puedo vender con lo que tengo (D48)

Pestaña **Inventario → Producción posible** (`/admin/inventario/produccion`;
la barra de Inventario, `InventoryNav`, lleva además a Stock y a Movimientos).
La cifra la calcula la base, `inventory_production_possible(p_weeks)`
(migración `20261029220000`; `docs/02` y la fórmula con su caso de libro en
`docs/38` §8), con la guardia de `inventory_valuation`: el dueño y quien ve o
lleva el inventario o ve las finanzas ven la misma cifra.

- **Alcanzable con la mezcla de ventas:** lo que se vendería con el stock de
  hoy siguiendo lo vendido en las últimas 8 semanas (por plato, variante y
  combo; sin ventas, partes iguales entre los platos). Cuando un insumo se
  acaba, los platos que lo usan salen y los demás siguen en la misma
  proporción, hasta que no queda ninguno que se pueda preparar; al final,
  porciones enteras sin pasar del stock. Esta columna **sí se suma**.
- **Si solo ese plato** = `min(stock del insumo / lo que pide)` con la receta
  del plato: lo que marca «Agotado» al elegir (`menu_portions_available`).
  **No se suma** entre platos: comparten insumos.
- **Sin IVA** (`sri_tax_rate`, como la factura); solo platos activos, sin
  archivar y con receta del plato; un insumo archivado cuenta como sin stock.
- Arriba: la venta alcanzable, el **insumo que se acaba primero** y en cuántos
  días al ritmo de venta (la misma idea que la cobertura de días de
  `inventory_coverage_rows`), y de qué días sale la mezcla.

Antes (hasta D48) la calculaba `stockProjection` en TypeScript para Finanzas
→ Resumen: cada plato como si todo el stock fuera solo suyo, y la suma
(contaba varias veces los insumos compartidos; con la base del dueño el
29-oct, 589,85 frente a 160,85 alcanzables), con IVA y sin variantes ni combo
(F-307).
Finanzas → Resumen conserva una tarjeta con la cifra y la **cobertura** =
venta alcanzable ÷ (gastos fijos del restaurante + nómina del mes); el hogar,
en una línea aparte, solo para el dueño.

La **compra sugerida** de Marketing → Compras y del lote semanal
(`inventory_coverage_rows`) completa el **mínimo efectivo**, el mismo con el
que esta pantalla colorea cada insumo, y no sugiere insumos archivados
(F-322, misma migración).

## Categorías

Texto libre en `inventory_items.category`. Las del seed inicial: `proteinas`,
`panaderia`, `lacteos`, `verduras`, `frutas`, `salsas`, `licores`, `cervezas`,
`bebidas`. `InventoryForm` deja crear nuevas al vuelo (se guardan en minúsculas).

## Invariantes

1. **`inventory_items.name` es único.** El autocompletado y la suma
   automática de compras dependen de ello.
2. **`quantity` nunca negativo** — hay `CHECK`. Si algo lo intenta, es un bug.
3. **El stock cambia solo por movimientos** (`inventory_apply`, H34): baja
   por `create_order`, por una merma o un ajuste (los dos con su motivo, de
   3 a 300 caracteres, desde D90; `adjust_stock`)
   o al anular una compra que lo había sumado (`void_purchase`, una compra
   en negativo que deshace también su aporte al promedio, D58), y sube por
   compras, ajustes y la devolución al cancelar un pedido (o al borrarlo en
   un mantenimiento, fuera de la API). El saldo
   es siempre la suma de los movimientos. Si aparece otra vía, documéntala
   aquí.
   Desde D90 un insumo se archiva solo en 0 (antes, un ajuste o una merma);
   archivado no se ajusta, no entra en una receta nueva y no cuenta en el
   valor del inventario. Y desde D89 una compra ligada a un insumo va en su
   unidad o, desde D128, en su unidad de compra, que entra por su factor
   (la única conversión, congelada en cada compra).
4. **`quantity_needed` es por UNA unidad del plato**, no por el pedido.
5. **Sin receta = sin control de stock.** Tenerlo presente al diagnosticar
   "por qué no se agota nunca".

## Las reservas descuentan el día de la reserva (4.4, 2026-10-21)

Una reserva ya no aparta ingredientes al reservarse: los descuenta cuando la
cocina la empieza (`order_status_guard` v3, con `orders.stock_deferred`). Si
algo no alcanza ese día, se descuenta lo que hay y el pedido lo anota; el
inventario se corrige con un ajuste. Desde D53 (F-255, `order_status_guard`
v6) también descuenta, al empezarla, la reserva de un plato al que se le
cargó la receta después de reservar, con la receta de ese día. Detalle en
`docs/03`.

## Archivar un insumo, no borrarlo (R6b-1, 2026-10-21)

Un insumo ya no se borra: borrarlo se llevaba su historial de movimientos y
cambiaba el costo de ventas de los meses pasados. Se **archiva**: sale de las
listas y de las compras, su historial se guarda y se restaura desde
«Archivados». No se archiva si está en la receta de un plato vigente (la base
dice en cuál), y si vuelves a comprarlo, regresa solo.

