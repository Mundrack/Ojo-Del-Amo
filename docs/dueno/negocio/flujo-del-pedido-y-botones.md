# El flujo del pedido y sus botones · para discutir

> **Hecho (20-oct, noche, P4c):** el dueño dijo «integra todo» y se aplicó
> la recomendación C + D con «Deshacer cancelación» de 30 minutos, sin
> «Eliminar», y revertir el cobro en dos pasos (F-30). Las preguntas 3 y 4 de
> §7 siguen abiertas.
>
> **Qué es:** la respuesta a la pregunta del dueño del 20-oct-2026 (noche):
> «¿por qué hay como 5 o 6 botones?, ¿por qué no menos?, ¿qué otro flujo
> sería mejor y por qué?». Explica el flujo de hoy con casos reales, las
> opciones para simplificarlo y una recomendación. **Es una propuesta:** no
> se construye nada hasta que el dueño la apruebe. Las reglas de dinero que
> decidió esa misma noche están en §5.

## 1. La idea, en una frase

Un pedido avanza por **dos caminos que no dependen uno del otro**: la
**cocina** (qué tan listo está) y el **dinero** (si ya se pagó). Aparte hay
**salidas de emergencia** para cuando algo sale mal.

## 2. Los botones de hoy

| Botón | Camino | Cuándo aparece | Quién lo ve | Qué pide |
| --- | --- | --- | --- | --- |
| «Confirmar → Preparando», «Enviar con motorizado», «Marcar lista para retirar», «Marcar como entregada» | Cocina | Mientras haya un paso siguiente | La cocina | Un toque |
| «Cobrar» (o «Verificar pago» si es transferencia) | Dinero | Sin pagar | La caja | El comprobante: factura con datos o consumidor final |
| «Revertir pago» | Dinero | Pagado y sin factura | La caja lo pide; autoriza el gerente | Motivo y contraseña de quien autoriza |
| «Cancelar» | Emergencia | Solo en «Nueva» | La cocina lo pide; autoriza el gerente si estaba pagado | Motivo y contraseña |
| «Anular con autorización» | Emergencia | Desde «Preparando» | La cocina lo pide; autoriza el gerente | Motivo y contraseña; lo usado queda como merma |
| «Reactivar» | Emergencia | Cancelado (ni anulado ni devuelto) | La cocina | Un toque |
| «Eliminar» | Emergencia | Siempre | Solo el dueño | Una confirmación |

**Nunca salen los 7 a la vez.** Como máximo salen 4, y solo al dueño, porque
tiene todos los permisos:

| Pedido | El dueño ve | Un cocinero ve | Una cajera ve |
| --- | --- | --- | --- |
| Nuevo, sin pagar | Confirmar · Cobrar · Cancelar · Eliminar | Confirmar · Cancelar | Cobrar |
| En preparación, pagado | Enviar · Revertir · Anular · Eliminar | Enviar · Anular | Revertir |
| Entregado, pagado | Revertir · Eliminar | (nada) | Revertir |
| Cancelado | Reactivar · Eliminar | Reactivar | (nada) |

## 3. Por qué dos caminos y no uno

| Caso real | El orden de las cosas | ¿Sirve un solo camino «cobrar → cocinar → entregar»? |
| --- | --- | --- |
| Para llevar, pagado por transferencia desde la web | Paga → cocina → retira | Sí |
| Comer en el local | Cocina → come → paga al final | **No:** obligaría a cobrar antes de cocinar |
| Domicilio con efectivo | Cocina → motorizado → cobra en la puerta | **No** |
| Reserva con anticipo | Paga días antes → cocina ese día → consume → paga el resto | **No** |
| Se olvidaron de cobrar algo ya entregado | Entregado → cobrar | **No** |

En un restaurante con mesas, domicilio y reservas, el pago llega en momentos
distintos. Un solo camino obligaría a cobrar siempre primero (como la comida
rápida) o a tener unos 15 estados mezclados («preparando sin pagar»,
«preparando pagado», «en camino sin pagar»…). Por eso la cocina y el dinero
van separados, igual que en cualquier restaurante: la **comanda** por un lado
y la **cuenta** por otro.

## 4. Por qué las salidas de emergencia no son una sola

Cada una tiene consecuencias distintas, y en una auditoría hay que poder
distinguirlas:

| Salida | Qué pasó | Consecuencia | Quién decide |
| --- | --- | --- | --- |
| Cancelar | Algo salió mal **antes** de cocinar | No se perdió nada: el stock vuelve; si estaba pagado, se devuelve | La cocina; el gerente si hay dinero |
| Anular | Algo salió mal **después** de empezar | Lo usado es pérdida (merma) | Un gerente, porque le cuesta al negocio |
| Revertir pago | Se marcó «pagado» por error (o la transferencia nunca llegó) | El pedido vuelve a «sin pagar» y sigue | Un gerente |
| Corregir plato (P5) | Un plato salió mal | Se rehace; el plato malo es pérdida | Un gerente |
| Cortesía (P5) | Se regala algo | Va a 0, es gasto | Un gerente |
| Quitar con devolución (P6) | Falta un plato y ya se cobró | Baja el total; devolución y nota de crédito | Un gerente |

**En la base deben seguir siendo distintas** (el registro guarda cuál fue).
**En la pantalla se pueden juntar**: eso es la propuesta de §6.

## 5. Las reglas de dinero del 20-oct (decididas por el dueño)

| # | Regla | Qué cambia |
| --- | --- | --- |
| R1 | Pagado y la cocina ya empezó: **no se devuelve** si el cliente se arrepiente («ya se usó») | El pedido sigue su camino; la venta y su factura se quedan. Si el cliente no lo retira, se cierra como **«No retirado»** y cuenta como venta |
| R2 | Pagado y la cocina **no empezó**: sí se devuelve («no se ha hecho nada aún») | «Cancelar» devuelve, en dos pasos (R3) |
| R3 | **Devolución en dos pasos, siempre con un responsable**: la caja pide y el gerente autoriza | Queda quién pidió, quién autorizó, cuánto, cómo, cuándo y de qué caja salió. Nadie autoriza su propia devolución, salvo el dueño (queda como las dos cosas) |
| R4 | **El anticipo de una reserva no se factura**; la factura sale al terminar la cuenta | Una reserva se factura una sola vez, al cerrarla. Si se cancela antes, no hay factura que anular |
| R5 | **Las pérdidas van a la cuenta que el dueño elija** | Función contable nueva «Cortesías y pérdidas de servicio», configurable en Contabilidad → Plan de cuentas (con acceso desde Configuración) |
| R6 | **Nada se borra**: solo se deja de mostrar y siempre queda el registro | Sin «Eliminar» en pedidos; gastos «anulados» con motivo; platos e insumos «archivados» |
| R7 | **No tocar lo que tiene comprobante** | Hecho en el PR #108: la tarea de vencidos no cancela una transferencia con comprobante |

**Pendiente de la investigación:** si la falla es **del restaurante** (plato
equivocado, se acabó un insumo después de cobrar), lo normal es rehacer el
plato (P5). Si no se puede, la Ley Orgánica de Defensa del Consumidor podría
obligar a devolver; sería la única excepción a R1. También se investiga si
R4 es legal (el momento en que se debe facturar un anticipo) y qué hacer con
las devoluciones a consumidor final. El informe queda en
`docs/investigacion/sri/devoluciones-y-anticipos.md`.

## 6. ¿Se puede con menos botones? Las opciones

| Opción | Cómo sería | A favor | En contra |
| --- | --- | --- | --- |
| A · Dejarlo así | Hasta 4 botones, según permisos | Ya está hecho y probado | La tarjeta se ve cargada; un toque equivocado en la tableta de la cocina cuesta |
| B · Un solo camino «cobrar primero» | 2 botones: Cobrar y Avanzar | Lo más simple | **No sirve** para mesa, domicilio en efectivo ni reservas. Descartada |
| C · Paso principal + «Más» | En la tarjeta: el siguiente paso (grande) y «Cobrar» si falta. Lo raro (revertir, cancelar, reactivar) dentro de «Más» | Menos errores; tarjeta limpia; lo raro sigue a mano | Un toque más para lo raro (eso también frena los errores) |
| D · Un solo «Cancelar pedido» | El cuadro sabe si la cocina empezó: sin pérdida antes; con pérdida y gerente después | Un solo concepto para el personal | Ninguno: la base sigue guardando cuál fue |
| E · Pantallas por puesto | Cocina ve solo cocina; caja solo dinero | Cada quien ve lo suyo | Ya pasa con los permisos; no hace falta otra pantalla |

### La recomendación: C + D, sin «Eliminar»

1. **En la tarjeta:** el siguiente paso de cocina, grande, y «Cobrar» cuando
   falta pagar. Nada más.
2. **En «Más»:** «Cancelar pedido» (une Cancelar y Anular), «Revertir pago» y
   «Deshacer cancelación».
3. **«Eliminar» desaparece** (R6). Un pedido duplicado o de prueba se cancela
   con su motivo; la limpieza de datos de prueba la hace un script de
   mantenimiento, no el panel.
4. **«Deshacer cancelación»** (hoy «Reactivar») solo durante 30 minutos;
   después se crea un pedido nuevo.

Cómo se vería:

```
Hoy (el dueño, pedido nuevo sin pagar):
  [Confirmar → Preparando] [Cobrar] [Cancelar] ........... [Eliminar]

Propuesta:
  [Confirmar → Preparando] [Cobrar] [Más ▾]
                                     └ Cancelar pedido

Hoy (en preparación, pagado):
  [Enviar con motorizado] [Revertir pago] [Anular] ........ [Eliminar]

Propuesta:
  [Enviar con motorizado] [Más ▾]
                           ├ Revertir pago
                           └ Cancelar pedido  (avisa: «lo usado es pérdida;
                                               no se devuelve el dinero»)
```

**Resultado:** un cocinero ve el paso siguiente y «Más»; la caja, «Cobrar» y
«Más»; el dueño, como máximo 2 botones y «Más».

## 7. Lo que tiene que decidir el dueño

| # | Pregunta | Recomendación |
| --- | --- | --- |
| 1 | ¿Botón principal + «Más» y un solo «Cancelar pedido» (C + D)? | Sí |
| 2 | ¿«Deshacer cancelación» solo durante 30 minutos? | Sí |
| 3 | Un pedido pagado que el cliente no retira, ¿se cierra como «No retirado» y cuenta como venta? | Sí (R1) |
| 4 | Si la falla es nuestra y no se puede rehacer, ¿se devuelve con autorización del gerente? | Esperar la investigación |

Relacionado: `docs/03-pedidos.md` (las reglas técnicas del pedido),
`docs/39-bloque-3-sri-y-cancelaciones.md` (P4 a P6) y
`docs/41-registro-de-fallas.md`.
