# Gastos · Manual del dueño

Las compras de materia prima, los gastos del local y los del hogar, cada
cosa en su lugar.

![Gastos, en la pestaña Stock, con sus compras](capturas/gastos.jpg)

## Lo que ves

- **Tres pestañas:**
  - **Stock:** las compras de materia prima e insumos; pueden sumar al
    inventario.
  - **Restaurante:** los gastos del local (arriendo, luz, internet…),
    únicos o que se repiten, **ordenados por rubro** (arriendo, servicios
    básicos, honorarios, publicidad, mantenimiento, impuestos y permisos,
    otros), con lo que cuesta cada rubro al mes y el **próximo pago** de
    cada gasto. Arriba, **«Lo que toca pagar este mes»**: lo que cae de hoy
    a fin de mes, por fecha. Los sueldos no van aquí: se llevan en RRHH.
  - **Hogar:** tus gastos personales. Van aparte, como meta personal, y no
    cuentan en las cifras del negocio. Solo los ves tú.
- **Arriba:** en Stock, lo de este mes, los últimos registros (sin las
  compras anuladas) y el total;
  en Restaurante y Hogar, el costo mensual estimado, cuántos gastos hay y
  cuántos se repiten.

## Lo que haces

1. **«Nueva compra»** (Stock): el producto (lo buscas en el inventario o
   escribes uno nuevo), la cantidad, la unidad, el precio por unidad, la
   fecha y la hora, y notas. **«Esto es del hogar»** la manda a la meta
   personal; **«Sumar automáticamente al inventario»** sube el stock. En
   Contabilidad, con el método perpetuo, solo la compra que suma al stock
   entra al «Inventario de alimentos y bebidas»; la que no suma, aunque
   elijas el insumo, va al costo de alimentos, como en Finanzas (D120). La
   fecha nunca es futura y, hacia atrás, va hasta el primer día del mes o
   hasta 7 días antes (lo más antiguo); una compra más vieja se registra con
   el contador. Si eliges un insumo, la compra va en su unidad (D89). Con
   dos o más sucursales, **«Sucursal»** dice a cuál entra: suma a su stock
   y se asienta en su empresa (D117).
2. **«Nuevo gasto»** (Restaurante u Hogar): el nombre, el **rubro** (en el
   restaurante), el monto, cada cuánto se repite (único, semanal, mensual o
   anual), desde y hasta cuándo, el día de pago (en los mensuales y anuales)
   y notas. Si el nombre parece un sueldo, te avisa que va en RRHH. El rubro
   de un gasto ya registrado se cambia en su fila. «Termina» no va antes de
   «Inicia» y el monto es mayor que 0. Un gasto anual con día de pago cae
   ese día del mes en que inicia; la fila dice si el gasto terminó, si ya
   se pagó (el único), cuándo empieza o si ya no tiene más pagos.
3. **Terminar o anular un gasto** (en su fila): **«Ya no se paga»** guarda
   su último día y lo anterior queda en Finanzas; en un gasto del local, el
   último día no mueve meses que Contabilidad ya cerró (D91: lo de antes va
   con un asiento del contador); **«Fue un error»** lo anula
   con su motivo y sale de Finanzas, también de los meses pasados; si ya
   estaba en los libros de Contabilidad, la próxima generación de borradores
   lo revierte con la fecha de la anulación, como una compra anulada. Una
   **compra** equivocada se anula con su motivo. Nada se borra.
   La compra se queda en la lista, tachada y con su motivo; el gasto pasa al
   grupo «Anulados». Al anular una compra que sumó al inventario, se resta lo
   que sumó y su precio deja de contar en el costo promedio del insumo (un
   precio mal escrito ya no encarece lo que vendes después).

## Qué hacer si…

- **Un campo queda marcado en rojo:** el mensaje de debajo dice por qué
  («Ingresa el nombre del gasto», «Monto inválido», «Escribe o elige el
  producto», «Cantidad inválida», «Precio inválido» o el día de pago fuera
  de 1 a 31).
- **No ves la pestaña Hogar:** es solo del dueño.

## Más detalle

- [Inventario](inventario.md) · [Finanzas](finanzas.md)
