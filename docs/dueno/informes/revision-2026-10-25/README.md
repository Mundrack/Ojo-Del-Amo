# Revisión a detalle: nómina, finanzas y contabilidad (25-oct-2026)

> **Qué es.** La revisión que pediste el 25-oct a las 07:40: «revisar a
> detalle el módulo de contabilidad, la creación de las distintas nóminas
> una por una, los cálculos, las fórmulas, de dónde salen los datos, los
> campos a llenar (cargas familiares…), si falta alguno, y si los datos de
> finanzas están completos: ventas, gastos, el gasto recurrente mes a mes,
> dónde se ven ordenados y la proyección de lo que se debería vender».
> Incluye también la revisión independiente de B11.5 (devolver el anticipo).
>
> **Estado al cierre del 25-oct (18:30).** La nómina está revisada tipo por
> tipo, con números. Finanzas y Contabilidad tienen una primera pasada por el
> código, todavía sin la prueba con números. **Ningún arreglo de esta
> revisión está aplicado**: el de B11.5 quedó escrito como borrador sin
> probar (§5). Las fallas están en `docs/41` (F-187 a F-216).

> **Actualización del 27-oct.** Ya están arreglados y probados en local:
> F-187 a F-198 (B11.5), F-199 y F-206 (nómina), F-207 a F-214 (Finanzas,
> con tus decisiones: el texto de la meta, los sueldos solo en RRHH y los
> rubros fijos) y F-216 (el manual de Contabilidad). La segunda revisión de
> B11.5 dejó F-219 a F-223, también cerradas. **Esperan al contador o al
> abogado:** F-200 a F-205 y F-215 (las preguntas del §6).

## Cómo se revisó

| Parte | Quién | Cómo | Evidencia |
| --- | --- | --- | --- |
| Nómina (9 tipos) | Un revisor independiente, con el método que le di | Cada fórmula del código frente a la ley (`docs/25` y `docs/investigacion/gerencia/`), con ejemplos de números redondos en la base local, en transacciones que se deshacen | `revision-nomina.sql` (en esta carpeta) |
| Finanzas | Claude | Leí cada función que arma las cifras (`finance_pnl`, `daily_points`, `finance_cashflow`, `finance_budget_report`, `finance_projection`, `lib/finance-summary-pure.ts`) y las pantallas de Gastos | Código citado; los casos de libro de `docs/38` |
| Contabilidad | Claude | Cada origen de los asientos (`acct_*_target`), el plan de cuentas sembrado y qué cuentas usa cada asiento | Código citado; `docs/36` |
| B11.5 (anticipos) | Un revisor independiente | Ataque a los flujos de dinero nuevos, en la base local | `sondas-b115/` (`run.sh p1.sql`) |

Las marcas: **CONFIRMADO** = se reprodujo con números; **CÓDIGO** = se ve en
el código (y en la aritmética de un caso de libro), falta la prueba con
números.

## Resumen: los hallazgos en una tabla

| ID | Módulo | Gravedad | Qué pasa, en corto | Marca | Qué falta para cerrarlo |
| --- | --- | --- | --- | --- | --- |
| F-187 | Anticipos | **Alta** | La devolución y lo retenido nunca llegan a los libros | CONFIRMADO | Probar y aplicar el borrador |
| F-188 | Anticipos | Media | Una devolución por transferencia no sale del banco en los libros | CONFIRMADO | Ídem |
| F-189 | Anticipos | Media | Reserva usada a medias (Ana pagó, Luis no llegó): el saldo no se puede devolver ni retener | CONFIRMADO | Borrador + pantalla |
| F-190 | Anticipos | Baja | Quien pidió una devolución impide retirar su cuenta a los 5 años | CONFIRMADO | Borrador |
| F-191 | Anticipos | Baja | La regla de 48 h se esquiva cambiando la fecha | CONFIRMADO | Borrador |
| F-192 | Anticipos | Baja | Quien autoriza no ve cómo se pagó el anticipo | CÓDIGO | Pantalla |
| F-193 | Anticipos | Baja | «approve» sin validar; quien pidió no puede retirar su pedido | CONFIRMADO | Borrador + pantalla |
| F-194 | Anticipos | Baja | Una cuenta devuelta dice «pagado con el anticipo» y se ofrece reactivarla | CONFIRMADO | Borrador + textos |
| F-195 | Anticipos | Baja | El cierre diario ignora si Facturación está apagada | CÓDIGO | Borrador |
| F-196 | Anticipos | Baja | Carrera con la cocina al cancelar las cuentas | CÓDIGO | Borrador |
| F-197 | Anticipos | Baja | Las notas de las devoluciones no se borran con el contacto | CÓDIGO | Borrador |
| F-198 | Finanzas | Media | El flujo de caja borra hacia atrás el anticipo devuelto | CÓDIGO | Borrador + columna |
| F-199 | Nómina | Media | La tabla del IR 2026 tiene 5 valores distintos de la oficial | CONFIRMADO | Versión nueva del parámetro |
| F-200 | Nómina | Media | Las vacaciones gozadas pagan solo el sueldo, no 1/24 de lo ganado | CONFIRMADO | Código + contador |
| F-201 | Nómina | Media | Las cargas no guardan fechas: las utilidades se reparten con la lista de hoy | CONFIRMADO | Esquema + contador |
| F-202 | Nómina | Media | Un hijo que cumple 22 deja de contar a mitad de año para el IR | CONFIRMADO | Contador |
| F-203 | Nómina | Media | No se retiene IR sobre utilidades ni vacaciones de una liquidación | CÓDIGO | Contador + código |
| F-204 | Nómina | Media | Liquidación: no hay dónde registrar un embarazo; quien cuida a una persona con discapacidad no se detecta | CONFIRMADO | Abogado + campos |
| F-205 | Nómina | Baja | Faltan campos en las cargas, la ficha y los ajustes (lista en §2) | CÓDIGO | Contador + campos |
| F-206 | Nómina | Baja | Jornada parcial de 36 a 40 h sin aviso; un texto dice «13 meses de los últimos 12» | CONFIRMADO | Código |
| F-207 | Finanzas | Media | «Meta saludable · 30 % margen» en verdad deja 23 % (la ambiciosa, 33 %) | CÓDIGO | Texto o fórmula (tu decisión) |
| F-208 | Finanzas | Media | Con un gasto con día de pago, la meta del mes se infla al inicio del mes | CÓDIGO | Código |
| F-209 | Finanzas | Media | Los «platos necesarios» del equilibrio usan el precio con IVA (salen de menos) | CÓDIGO | Código |
| F-210 | Finanzas | Baja | La proyección del mes suma el 10 % de servicio | CÓDIGO | Código |
| F-211 | Finanzas | Baja | Una reserva cuenta un día en el Resumen y otro en Resultados | CÓDIGO | Código |
| F-212 | Finanzas | Media | Finanzas no ve la nómina, la depreciación ni lo retenido de las reservas | CÓDIGO | Tu decisión (dónde van los sueldos) + código |
| F-213 | Finanzas | Baja | El punto de equilibrio no cuenta mermas, cortesías ni ajustes | CÓDIGO | Código |
| F-214 | Finanzas | Baja | Los gastos no tienen categoría ni «próximo pago»: no se ven ordenados por rubro | CÓDIGO | Diseño + tu visto bueno |
| F-215 | Contabilidad | Media | El IVA de las compras no se separa; compras y gastos sin proveedor ni factura | CÓDIGO | Contador + diseño |
| F-216 | Contabilidad | Baja | Los pagos de las deudas no se registran solos y el manual no lo explica | CÓDIGO | Manual |

## 1. Nómina, tipo por tipo

**En corto:** en los casos que se probaron, el rol, los décimos, los fondos,
la liquidación y las utilidades dan **al centavo** lo que dice la ley. Lo que
está mal o falta son seis cosas (F-199 a F-204), más los campos de F-205.

Los ejemplos usan una persona inventada: sueldo de 1 000, 3 años de
antigüedad, 2 cargas, 10 horas suplementarias, 8 horas un sábado, un
anticipo de 100, una cuota de préstamo de 50 y una multa de 150.

### 1.1 Rol de pagos mensual · Correcto (CONFIRMADO)

- **Fórmulas** (`payroll_calculate_slip`, migración g12):
  - sueldo × días / 30;
  - valor hora = sueldo / (240 × horas por semana / 40);
  - suplementarias ×1,5 (×2 de 24:00 a 06:00); sábado, domingo, descanso o
    feriado ×2; hora nocturna +25 %;
  - aporte personal 9,45 % de todo lo ganado;
  - multas y faltantes de caja juntos, hasta el 10 % de lo ganado y solo con
    reglamento interno;
  - costo del empleador: 11,15 % + IECE 0,5 % + SECAP 0,5 % + la provisión de
    vacaciones.
- **El ejemplo da igual en el sistema y a mano:** suplementarias 62,50;
  sábado 66,67; base del IESS 1 129,17; aporte 106,71; multa recortada a
  112,92; **neto 987,87; costo del empleador 1 541,75**.
- **Dudoso (contador):** el divisor 240 (PROBABLE) y el IECE y el SECAP
  (pregunta 2 de `docs/25` §8).

### 1.2 Décimo tercero y décimo cuarto · Correcto (CONFIRMADO)

- Décimo tercero = lo ganado / 12. Décimo cuarto = SBU × horas/40 × días/30 / 12.
- Acumulados: se pagan en el mes de cierre de su periodo (noviembre; julio
  en la Sierra; febrero en la Costa).
- Ejemplos: jornada de 20 h → décimo cuarto 20,08; ingreso el 16-sep →
  41,67 y 20,08; acumulado con un mes de 1 200 → 1 016,67.

### 1.3 Fondos de reserva · Correcto (CONFIRMADO)

- 8,33 % desde el aniversario (ingreso + 12 meses), por los días desde el
  aniversario. Se pagan en el rol o van al IESS, fuera del neto.
- Ejemplos: 3 años → 94,06; aniversario el 16-sep → 41,65; antes del mes
  13 → nada.

### 1.4 Vacaciones · Saldo correcto; **gozadas: falta (F-200)**

- Días: 15, más 1 por año desde el sexto (hasta 15 más). Valor = lo ganado en
  el año / 24 × días con derecho / 15. Ejemplo: año 6 → 16 días, 533,33.
- **F-200 (CONFIRMADO):** cuando la persona goza las vacaciones, el rol solo
  le paga el sueldo de esos días. Alguien que ganó 1 200 cada mes (con horas
  extra) debería recibir 600 por 15 días; el sistema paga 500, y los 100 de
  diferencia nunca se pagan.

### 1.5 Retención del impuesto a la renta · **Incorrecto en dos puntos**

- La proyección está bien: lo ya cerrado, este mes con lo real, el resto con
  el sueldo de la ficha, más otros empleadores; la exoneración mayor; la
  tabla; la rebaja del 18 % de los gastos personales con su tope en canastas
  según las cargas. Ejemplo: 3 000 de sueldo, 2 cargas, 5 000 de gastos →
  116,39 al mes, igual que a mano.
- **F-199 (CONFIRMADO):** la tabla 2026 se sembró indexando la de 2025 y
  quedó con 5 valores distintos de la oficial (por ejemplo, un límite de
  46 574 en vez de 46 575 y un impuesto base de 4 966 en vez de 4 965).
  Afecta a quien gana más de unos 3 900 al mes, en 1 a 1,25 USD al año. Se
  corrige con una versión nueva del parámetro, no con código.
- **F-202 (CONFIRMADO):** las cargas se cuentan mes a mes; un hijo que
  cumple 22 en julio deja de contar desde julio y el impuesto del año sube
  224,53 en el ejemplo. La nota de investigación dice que cuentan todo el
  año: lo confirma el contador.
- **F-203 (CÓDIGO):** no se retiene IR sobre las utilidades ni sobre las
  vacaciones de una liquidación, pero el anexo RDEP sí las suma: el anexo
  mostrará más impuesto que lo retenido.

### 1.6 Liquidación · Fórmulas correctas; **protecciones incompletas (F-204)**

| Causa (sueldo 1 000, 3,125 años) | Sistema | A mano |
| --- | ---: | ---: |
| Despido intempestivo | 5 312,50 | 500 + 62,50 + 750 + 4 000 |
| Renuncia o mutuo acuerdo | 1 312,50 | 1 312,50 |
| Despido ineficaz | 17 312,50 | 5 312,50 + 12 000 |
| Despido de una persona con discapacidad | 23 312,50 | 5 312,50 + 18 000 |

- **F-204:** quien tiene a su cargo a un hijo con discapacidad sale «no
  protegido» (solo se mira la marca de su ficha); no hay dónde registrar un
  embarazo (el aviso solo salta dentro de una licencia), ni a un dirigente
  sindical.
- **Dudoso:** el sueldo de referencia es el último mes completo; con un bono
  único ese mes, el despido sube de 5 312,50 a 7 708,33 (pregunta 6 de §6).

### 1.7 Utilidades · Fórmula correcta; **las cargas, mal (F-201)**

- 10 % por días trabajados y 5 % por días × cargas; cónyuge o conviviente
  (una), hijos menores de 18 e hijos con discapacidad; sin tope. Ejemplo:
  1 500 a repartir → 1 166,67 y 333,33. Correcto.
- **F-201 (CONFIRMADO):** las cargas no guardan fechas y la lista se
  reescribe entera al guardarla. Registrar hoy una cónyuge cambia el reparto
  del año pasado (en el ejemplo, una persona gana 100 y otra pierde 100).

### 1.8 Jornada parcial, faltas, enfermedad y feriados · Correcto, con dudas

- Licencia sin sueldo de 5 días, enfermedad (3 días del empleador y 7 del
  IESS), maternidad (el 25 % del empleador) y feriado trabajado (×2): dan lo
  esperado.
- **Dudoso (contador):** si el empleador sigue aportando durante un
  subsidio del IESS; si las faltas injustificadas pierden parte del descanso
  semanal (art. 54).
- **F-206:** deja poner jornadas parciales de 36 a 40 h sin aviso, y un
  aviso dice «13 meses de los últimos 12».

### 1.9 El 10 % de servicio · Correcto según lo decidido

No toca la nómina: avisa cuánto se cobró por sucursal y el reparto espera al
contador (pregunta 7 de `docs/25` §8).

## 2. Campos que faltan (F-205)

| Dónde | Qué falta | Para qué |
| --- | --- | --- |
| Cargas familiares | Cédula y nombres; porcentaje de discapacidad; enfermedad catastrófica de la carga; «tiene ingresos propios» y «depende de la persona»; fechas desde y hasta | El SRI (gastos personales y su tope), las utilidades de cada año y la historia (F-201) |
| Ficha | Embarazo con fecha probable de parto (en lo sensible); dirigente sindical; fin de los contratos eventual, ocasional y de temporada; tipos obra cierta y emprendimiento; fecha del pedido de acumular fondos; extensión de salud al cónyuge (3,41 %) | Las protecciones de la liquidación y los topes de los contratos |
| Ajustes de la nómina | Préstamo con cuotas; préstamo del IESS; retención judicial de pensión alimenticia; un ingreso que no aporta ni tributa (viáticos o reembolsos) | Que el rol descuente y declare bien |

Están bien y completos: tipo de contrato, horas por semana, fecha de ingreso
(obligatoria), región (sale de la sucursal), décimos y fondos «mensual o
acumulado», discapacidad con porcentaje, sustituto, datos del IR.

## 3. Finanzas: de dónde sale cada cifra

### 3.1 Qué entra como venta y qué como gasto

| Concepto | Qué toma hoy | Dónde |
| --- | --- | --- |
| Ventas | Los pedidos no cancelados, cobrados o no, por la fecha del pedido (la reserva, por su fecha en Resultados); con el envío; sin el 10 % de servicio | `daily_points`, `finance_pnl` |
| IVA | Se separa con la misma regla de la factura (por línea y por día) | `finance_vat_between` |
| Costo de ventas | Lo consumido del inventario al costo promedio (no «lo comprado») | movimientos de inventario |
| Gastos fijos | Los gastos recurrentes del restaurante, repartidos en el mes | `expense_amount_between` |
| Compras no inventariadas | Las compras del restaurante que no suman stock (gas, limpieza…) | `purchases` |
| Pérdidas | Mermas, cortesías y ajustes de inventario, al costo | movimientos de inventario |
| Motorizados | Lo pagado a los motorizados, por fecha de despacho | `order_delivery` |
| **No entra** | **La nómina de RRHH, la depreciación de Activos, lo retenido de las reservas, las comisiones de tarjeta y del banco** (F-212) | — |
| Hogar | Aparte, nunca resta del negocio (tu decisión ETI-07) | `finance_household` |

**Ojo con los sueldos (F-212):** el aviso de la meta dice «registra los
gastos fijos (renta, servicios, sueldos) en Gastos». Si llevas la nómina en
RRHH, Finanzas no la ve; si además pones los sueldos en Gastos, la
Contabilidad los cuenta dos veces (una por la nómina y otra por el gasto).
**Hace falta tu decisión:** recomiendo que los sueldos vivan solo en RRHH y
que Finanzas lea el costo del empleador de las nóminas cerradas.

### 3.2 El gasto recurrente mes a mes: dónde se define y dónde se ve

- **Dónde se define:** Gastos → Restaurante → «Nuevo gasto»: nombre, monto,
  frecuencia (único, semanal, mensual o anual), desde, hasta, día de pago
  (opcional) y notas. Con día de pago, el gasto cae entero ese día; sin él,
  se reparte entre los días del mes. «Ya no se paga» le pone fin; «Fue un
  error» lo anula con su motivo (nada se borra).
- **Dónde se ve:**

| Pantalla | Qué muestra del gasto |
| --- | --- |
| Gastos → Restaurante | La lista (frecuencia, desde/hasta, día de pago) y el «costo mensual estimado» |
| Finanzas → Resumen | La meta del mes y el reparto «a dónde va el dinero» (stock, restaurante, hogar) |
| Finanzas → Diario | El gasto de cada día |
| Finanzas → Resultados | Cada gasto por nombre con su monto del mes, de mayor a menor |
| Finanzas → Flujo de caja | El día que sale (el día de pago, o repartido si no tiene) |
| Finanzas → Presupuesto | Un solo renglón «gastos» frente a lo presupuestado |
| Contabilidad | Un asiento por gasto y por mes, en la cuenta que elijas una vez (Plan de cuentas → Clasificar) |

- **Lo que falta (F-214):** una categoría (arriendo, servicios básicos,
  sueldos, publicidad…), el «próximo pago» de cada gasto y una vista del
  mes ordenada por rubro y por fecha. Hoy la lista va por fecha de creación
  y Resultados por nombre.

### 3.3 La meta, el equilibrio y la proyección

| Pantalla | Cómo calcula | Hallazgo |
| --- | --- | --- |
| Resumen · meta del mes | Costo del mes = fijos + compras proyectadas al ritmo del mes; «equilibrio» = ese costo; saludable ×1,3; ambiciosa ×1,5; proyección lineal | F-207: «30 % margen» es 30 % **sobre el costo** = 23 % de lo vendido (la ambiciosa, 33 %). F-208: con un gasto con día de pago, el sobrante se toma por compras y la meta se infla (arriendo de 300 el día 5 → el día 10 la meta sale 900 en vez de 300 más las compras) |
| Presupuesto · punto de equilibrio | Fijos (gastos + compras no inventariadas + motorizados) / margen bruto %; platos = venta necesaria / precio promedio | F-209: el precio promedio lleva IVA y la venta necesaria no: en el caso de `docs/38` salen 46 platos y hacen falta 53. F-213: no cuenta mermas, cortesías ni ajustes |
| Proyección | Lo vendido en el mes más el patrón de 8 semanas por día de la semana, con su banda | F-210: suma el 10 % de servicio. Lleva IVA, así que no se compara directo con la «venta necesaria» del Presupuesto (sin IVA) |
| Resumen frente a Resultados | El Resumen cuenta la reserva el día que se hizo; Resultados y Proyección, el día de la reserva | F-211 |

Que haya dos «equilibrios» no es un error, pero confunde: el del Resumen es
«cubrir lo que sale» (gastos y compras); el del Presupuesto es «cubrir los
fijos con el margen de lo vendido». Propongo llamar al del Resumen «costo del
mes» y dejar «punto de equilibrio» solo en Presupuesto.

## 4. Contabilidad: qué se registra solo y qué no

**Lo que se registra solo** (`docs/36` §5): ventas cobradas (con el IVA de la
factura), reservas cobradas (como anticipo), cancelaciones y reembolsos,
movimientos y cierres de caja, compras, gastos fijos, motorizados, costo de
ventas del día (método perpetuo), nómina cerrada, salidas, utilidades,
depreciación y bajas de activos. Desde B11.5, la devolución y lo retenido de
un anticipo, **que no llegaban a los libros hasta el borrador** (F-187).

**Lo que no se registra solo** (lo registra el contador con un asiento
manual o clasificando una salida de caja; F-216):

- el pago de lo que se debe: gastos por pagar, compras por conciliar,
  sueldos, IESS, retenciones, IVA por pagar, décimos y utilidades;
- las comisiones de la tarjeta y del banco;
- los préstamos, los aportes y los retiros del dueño;
- el impuesto a la renta del negocio.

**F-215:** la cuenta «IVA en compras (crédito tributario)» existe en el plan
pero ningún asiento la usa: la compra entra entera al costo o al inventario.
Si el restaurante pasa al régimen general, el costo queda inflado en el IVA y
el crédito no se ve. Además, compras y gastos no guardan proveedor, RUC ni
número de factura: el anexo de compras (ATS) y la deducibilidad salen de los
papeles, no del sistema.

**Lo que está bien** (por diseño y con sus pruebas de libro en `docs/36` §8,
que en esta revisión no volví a correr): partida doble, cuatro ojos, meses
cerrados en orden y sin huecos, lo aprobado no cambia, el IVA de las ventas
con la regla de la factura, la caja igual a lo contado y la nómina al centavo
con el costo del empleador.

## 5. La revisión de B11.5 y su arreglo en borrador

> **Actualización del 27-oct: cerrado.** El borrador se probó y se aplicó como
> la migración `20261027590000`; `verificar-anticipo-revision.sql` falla sin ella
> y pasa con ella (10 bloques); la pantalla y los textos en 7 idiomas están
> hechos; F-187 a F-198 quedan cerradas en `docs/41` (sin publicar).

- **El arreglo de F-187 a F-198 está escrito y sin probar:**
  `supabase/borradores/20261027590000_anticipo_revision.sql`. Está fuera de
  `supabase/migrations/` a propósito, para que nadie lo aplique sin
  probarlo. Lo armó `supabase/borradores/b115r_migracion.py` con las
  versiones vigentes del 25-oct.
- **Lo que cambia, en sencillo:** los asientos de la devolución y de lo
  retenido entran a los libros; la transferencia sale del banco; en una
  reserva usada a medias se devuelve o se retiene solo lo que no usaron las
  cuentas cobradas (y la reserva queda «cerrada», no «cancelada»); reprogramar
  ya sin devolución no la reabre; quien pidió puede retirar su pedido; el
  seguimiento dice «devuelto» o «retenido»; el cierre diario mira Facturación;
  las notas se van con el contacto; y el flujo de caja resta lo devuelto el
  día en que sale.
- **Lo que falta, el martes:**
  1. La prueba `scripts/sql/verificar-anticipo-revision.sql`. Debe fallar
     antes del arreglo y pasar después. Las sondas del revisor
     (`sondas-b115/`) dan los casos.
  2. Revisar que las versiones vigentes no cambiaron y aplicar el borrador
     como migración.
  3. La pantalla:
     - la ficha lee `advance_unused`;
     - los botones aparecen en una reserva cerrada con saldo;
     - el diálogo muestra cómo se pagó el anticipo (F-192);
     - «Rechazar» sirve para retirar;
     - la columna «Devoluciones» en el flujo de caja.
  4. Los textos «devuelto» y «retenido» en 7 idiomas.
  5. `docs/02`, `docs/03` y `docs/38`, y una revisión rápida del arreglo.

## 6. Preguntas nuevas para el contador y el abogado

Para el contador:

1. Vacaciones gozadas con horas extra: ¿se paga hasta 1/24 de lo ganado en el
   año? ¿Por adelantado o en el rol del mes? (F-200)
2. ¿Se retiene IR sobre las utilidades (abril) y sobre las vacaciones de una
   liquidación en el mes en que se pagan? (F-203)
3. Cargas del SRI: ¿cuentan todo el año aunque el hijo cumpla 22 a mitad de
   año? ¿«Hasta 21 años» incluye a quien ya cumplió 21? (F-202)
4. IR en enero: ¿se divide para 12 desde enero o para 11 desde febrero?
5. Días que paga el IESS (enfermedad desde el cuarto día, el 75 % de la
   maternidad): ¿el empleador sigue aportando sobre el sueldo completo? ¿Esos
   días reducen el décimo cuarto y los fondos?
6. Sueldo de referencia de una liquidación con bonos u horas extra
   variables: ¿el último mes o el promedio del año?
7. Salario digno: ¿las horas extra cuentan como ingreso?
8. Faltas injustificadas: ¿aplica el art. 54 o solo se descuenta el día?
9. Cargas para las utilidades: ¿se miran al 31 de diciembre del ejercicio?
   (F-201)
10. IVA de las compras y datos del proveedor para el ATS: ¿cómo los quieres
    en el sistema? (F-215)
11. Comisiones de tarjeta, pagos por banco y retiros del dueño: ¿los registras
    tú con asientos manuales o los automatizamos? (F-216)

Para el abogado:

12. ¿Quien tiene a su cargo a una persona con discapacidad, sin ser sustituto
    registrado, también tiene los 18 sueldos? (F-204)
13. ¿Cómo se registra un embarazo antes de la licencia, con el cuidado de los
    datos de salud? (F-204)

Y siguen abiertas las preguntas 55 (contador) y 56 (abogado) de `docs/25`
sobre los anticipos.

## 7. Qué sigue, en orden

1. **Cerrar B11.5** (§5). Va primero porque es el código del plan.
2. **Finanzas sin decisiones:** F-208, F-209, F-210, F-211 y F-213, con su
   prueba con números (la que hoy falta).
3. **Finanzas con tu decisión:** F-207 (cambiar el texto o la fórmula de la
   meta), F-212 (dónde viven los sueldos) y F-214 (categorías de los gastos).
4. **Nómina:** F-199, la tabla del IR, con su fuente. Lo demás (F-200 a
   F-205), con las respuestas del contador y del abogado.
5. **Contabilidad:** F-216 en el manual del dueño; F-215 con el contador.
