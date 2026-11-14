# Inventario · Manual del dueño

El stock de cada insumo, sus alertas, las recetas que lo descuentan y lo que
puedes vender con lo que hay.

![El inventario con sus cifras y las tarjetas de cada insumo](capturas/inventario.jpg)

## Las pestañas

| Pestaña | Qué te dice |
| --- | --- |
| **Stock** | Cada insumo con su cantidad, su costo y su alerta |
| **Movimientos** | Cada entrada y salida, con su costo y su motivo |
| **Producción posible** | Cuánto venderías con el stock de hoy si sigues vendiendo como siempre, y qué insumo se acaba primero |

> Captura pendiente: la barra de pestañas y la pantalla de «Producción
> posible» se toman en la próxima revisión de la app local.

## Lo que ves en Stock

- **Arriba:** los insumos en total, cuántos están sin stock, en nivel
  crítico o bajo («ojo»), y lo que vale el inventario.
- **Dos botones:** **Objetivos y recetas** y **Nuevo insumo**.
- **Cada insumo**, por categoría: la cantidad y su unidad, el costo promedio
  y el valor, y la **alerta manual** (desde qué cantidad avisar).
- **Con dos o más sucursales**, arriba eliges la **sucursal**: cada una lleva
  su propio stock y su costo promedio, y lo que ves, ajustas y trasladas es
  de la elegida. Con una sola sucursal no aparece y todo es como siempre.

## Producción posible

Responde a «con el stock actual, ¿cuánto podría vender?» con una cifra que
**sí se puede lograr**:

- Sigue lo que vendiste en las **últimas 8 semanas** (la «mezcla»): si vendes
  3 Rack por cada Hamburguesa, reparte el stock igual. Cuando un insumo se
  acaba, los platos que lo usan salen y los demás siguen.
- **Venta alcanzable (sin IVA):** la suma de la tabla.
- **Se acaba primero:** el insumo que va a faltar antes y **en cuántos días**,
  al ritmo de venta. Es lo primero que hay que comprar.
- **La tabla**, plato por plato: **«Si solo ese plato»** (lo que saldría si
  todo el stock fuera para él; es lo mismo que marca «Agotado») y
  **«Alcanzable con la mezcla»**. La primera columna **no se suma**: los platos
  comparten insumos. La segunda sí.
- Debajo dice de qué días sale la mezcla y cuánto de lo vendido es de platos
  que hoy no se pueden preparar (no entran en la cuenta).
- Sin ventas en esas semanas (una base nueva), reparte en partes iguales.
- Solo cuentan los platos **activos y con receta**. Lo mismo ve Contabilidad:
  la cifra la calcula la base, no depende de quién mira.

En **Finanzas → Resumen** queda una tarjeta con esta cifra y su cobertura
contra los gastos fijos y la nómina, con un enlace a esta pestaña.

## Lo que haces

1. **«Nuevo insumo»:** el nombre, la foto, la cantidad, la unidad, el mínimo y
   la categoría (puedes crear una nueva).
2. **Corregir la cantidad** (toca la cifra): como **Ajuste** (la cantidad
   que contaste) o como **Merma** (lo que se perdió, con su motivo). La
   base guarda el movimiento y su costo. Bajar la cantidad con un ajuste
   también lleva su motivo (D90). Un insumo se archiva solo con la cantidad
   en 0; archivado, no entra en una receta ni se ajusta (vuelve con una
   compra o con «Restaurar»), y el valor del inventario es el mismo aquí y
   en Movimientos.
3. **La alerta manual:** desde qué cantidad avisarte. Vacía, queda el
   mínimo que sale de las recetas y los objetivos. **Marketing → Compras**
   sugiere comprar con ese mismo mínimo (el mayor entre el tuyo y el de las
   recetas) y no sugiere insumos archivados.
4. **«Objetivos y recetas»:** cuántas porciones quieres poder preparar de
   cada plato y qué insumos lleva (el objetivo lo cambia quien lleva el
   inventario, no quien solo lleva la carta). Con eso, el inventario calcula el mínimo
   de cada insumo y cada venta descuenta su receta. Un plato con variantes
   tiene además la receta propia de cada una (vacía, usa la del plato) y,
   si tiene combo, lo que agrega el combo. Para cargar las recetas de todos
   los platos de una vez, mira la guía de recetas.
5. **Las compras suman al inventario** desde Gastos → Stock («Nueva compra»,
   con «Sumar automáticamente al inventario»). Con dos o más sucursales,
   eliges en «Sucursal» a cuál entra: suma a su stock y se asienta en su
   empresa. Así se abastece también una sucursal de otro RUC, que no puede
   recibir traslados.
6. **«Trasladar»** (con dos o más sucursales de la misma empresa): eliges la
   sucursal de destino, la cantidad y el motivo. Sale de la sucursal que ves
   a su costo promedio y entra a la otra con ese mismo costo: el total del
   negocio no cambia y en Movimientos quedan dos líneas «Traslado». Entre
   empresas distintas (otro RUC) no se puede: es una venta y la registra tu
   contador.

## Qué hacer si…

- **«Escribe una cantidad válida (0 o más).»** queda debajo del campo, que
  se marca en rojo: corrige la cifra.
- **«Solo el dueño o quien lleva el inventario edita recetas.»** Tu rol
  puede ver el inventario pero no cambiarlo.
- **Un plato se vende y el stock no baja:** ese plato no tiene receta.
- **Un plato sale «Agotado» en una sucursal y en otra no:** cada sucursal
  vende de su propio stock; traslada o compra para la que no tiene.
- **«Producción posible» sale baja aunque la bodega esté llena:** mira
  «Se acaba primero»: un insumo escaso frena todos los platos que lo usan.
  Y un plato sin receta no cuenta.
- **Al abrir el «Descargar CSV» de Movimientos en Excel:** va con «;» y la
  coma decimal, como los de Contabilidad; las cantidades y el saldo salen con
  hasta tres decimales y los costos con hasta cuatro, como los guarda la base
  (sin redondear).

## Más detalle

- [Las recetas](../guias/recetas.md) · [Gastos y compras](gastos.md) ·
  [Finanzas](finanzas.md)
