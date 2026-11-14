# Devoluciones, anulaciones y anticipos ante el SRI

**No es asesoría legal ni contable; confirmar con el contador.**

Nota de investigación hecha por un asistente de IA el 2026-10-20 para El Ojo
del Amo (Quito). Todas las fuentes se consultaron ese día. Las normas se
descargaron y se leyeron en su texto; lo que va entre comillas es copia
literal. Responde a la regla 9 del dueño del 20-oct («según lo que
investigues, pero bien investigado») y a las dudas abiertas de R1, R4 y R5
(`docs/39` §6) y de la falla F-24 (`docs/41`).

- **[P]** = fuente primaria: SRI, Registro Oficial, o ley y reglamento en una
  compilación oficial. **[S]** = secundaria: estudios, prensa o blogs.
- Confianza: **alta** (texto claro y vigente), **media** (el texto es claro,
  pero aplicarlo al restaurante es interpretación) o **baja** (vacío legal o
  fuentes que se contradicen).
- Siglas: LRTI (Ley de Régimen Tributario Interno), RLRTI (su reglamento),
  RCVRDC (Reglamento de Comprobantes de Venta, Retención y Documentos
  Complementarios), LODC (Ley Orgánica de Defensa del Consumidor), NC (nota
  de crédito), CF (consumidor final).

## Resumen para el dueño

1. «Consumidor final»: desde el 1-ene-2026 esa factura no se anula ni admite
   nota de crédito, ni pidiendo la cédula después. El sistema hace bien.
2. Si se devuelve el dinero, la venta y el IVA quedan declarados y lo devuelto
   casi seguro no se resta del impuesto a la renta. Se evita pidiendo los
   datos al cobrar: con datos, sí cabe nota de crédito.
3. El anticipo de reserva puede facturarse recién al consumir, si el local
   factura siempre sus servicios al prestarlos y lo deja por escrito.
4. «No se devuelve si la cocina empezó» vale si cancela el cliente y se avisó
   antes de cobrar; si falla el restaurante, se devuelve el dinero.
5. RIMPE no cambia estas reglas (negocio popular: sin IVA). Falta el contador.

## 1. ¿Nota de crédito electrónica (04) a consumidor final (07)?

**Respuesta: no.** Dos reglas lo impiden, y cualquiera de las dos basta:

- La ficha técnica del SRI exige que toda nota de crédito identifique al
  receptor con RUC, cédula, pasaporte o identificación del exterior. El tipo
  07 (`9999999999999`) no vale en una nota de crédito.
- Desde el 1-ene-2026, una factura emitida a «consumidor final» no admite
  ninguna nota de crédito, ni a consumidor final ni a nombre de una persona.

**Confianza: alta.**

Citas:

- Ficha técnica de comprobantes electrónicos, esquema offline, v2.34
  (julio de 2026; es la que el SRI publica hoy), §5.7, nota de la Tabla 6
  [P] ([ficha v2.34][ficha]):
  > «En el caso de emisión de notas de crédito, notas de débito y
  > comprobantes de retención, se debe obligatoriamente identificar al
  > receptor o sujeto retenido con el tipo de identificación correspondiente
  > (RUC, cédula, pasaporte o identificación del exterior).»
- Res. NAC-DGERCGC25-00000014, art. 3, último inciso [P]
  ([Res. 25-14][r14]):
  > «Las facturas electrónicas emitidas con la leyenda "consumidor final" no
  > se podrán anular una vez emitidas y transmitidas al Servicio de Rentas
  > Internas. En estos casos, no procede la emisión de notas de crédito.»
- Res. NAC-DGERCGC25-00000017, art. 1, letra f, que fija desde cuándo rige
  ese inciso [P] ([Res. 25-17][r17]):
  > «Sin embargo, el último inciso del artículo 3 y el numeral 2 de la
  > Disposición Reformatoria Primera de esta Resolución entrarán en vigencia
  > a partir del 01 de enero de 2026.»
- RCVRDC, art. 15 [P] ([RCVRDC][rcvrdc]):
  > «Las notas de crédito son documentos que se emitirán para anular
  > operaciones, aceptar devoluciones y conceder descuentos o bonificaciones.
  > Las notas de crédito deberán consignar la denominación, serie y número de
  > los comprobantes de venta a los cuales se refieren.»
- Boletín del SRI NAC-COM-25-033, 10-jul-2025 [P] ([boletín 033][b033]):
  > «Las facturas electrónicas o físicas con la leyenda “consumidor final” no
  > podrán ser anuladas ni modificadas mediante nota de crédito, una vez
  > transmitidas al SRI.»

**Hallazgo técnico.** El XSD de la nota de crédito 1.1.0 acepta el 07: el
campo `tipoIdentificacionComprador` tiene el patrón `[0][4-8]` [P]
([XSD de nota de crédito][xsdnc]). El esquema no la rechaza; la prohibición
viene de la ficha y de la resolución. Si el SRI llegara a autorizarla, igual
sería contraria a la norma.

**Para el sistema.** Seguir bloqueando en SQL, antes de firmar, toda nota de
crédito sobre una factura con tipo 07, también cuando el cliente aparece
después con sus datos. No confiar en que el SRI la rechace. Coincide con lo
que ya decía `docs/22` (§2.4 y §2.7); aquí se confirma con el texto oficial.

## 2. ¿Se puede anular una factura emitida a consumidor final?

**Respuesta: no.** Desde el 1-ene-2026 no se anula una vez emitida y
transmitida, y la transmisión ahora es inmediata. Solo el SRI puede anularla
de oficio, en controles con fedatarios. Entre el 1-ago y el 31-dic de 2025
todavía se podía, en línea y dentro del plazo.

**Confianza: alta.**

Normas vigentes. El Catastro Regulatorio del SRI (corte al 5-oct-2026) no
muestra ninguna norma posterior sobre anulación [P] ([catastro][catastro]):

| Norma | Publicación | Qué hace |
| --- | --- | --- |
| NAC-DGERCGC25-00000014 | 3.er S. R.O. 70, 30-jun-2025 | Reglas |
| NAC-DGERCGC25-00000017 | 3.er S. R.O. 92, 30-jul-2025 | Día 7 y 2026 |

Cita de la Res. 25-17, art. 1, letra d (disposición general quinta que
agrega) [P] ([Res. 25-17][r17]):

> «En los procesos de control tributario efectuados por la Administración
> Tributaria a través de los fedatarios fiscales, esta podrá anular de oficio
> los comprobantes de venta emitidos con la leyenda “consumidor final” en las
> transacciones realizadas para el efecto.»

### Cómo se anulan las demás facturas (con datos del comprador)

1. **Qué se puede anular.** Res. 25-14, art. 1 [P] ([Res. 25-14][r14]):
   «Son objeto de anulación los comprobantes de venta, retención y documentos
   complementarios electrónicos, emitidos con errores o aquellos cuya
   operación, motivo de su emisión, no se haya producido.» La guía del SRI
   añade que, si la factura ya se usó en una declaración, corresponde nota de
   crédito ([guía de anulación][ganul], nota aclaratoria 2).
2. **Dónde.** En SRI en Línea → Facturación Electrónica → Producción →
   Anulación → «Solicitud de anulación de comprobantes» (o en el Facturador
   SRI si se emitió ahí). Se ingresan el tipo de comprobante, la fecha de
   autorización, la clave de acceso y la identificación y el correo del
   receptor, «exactamente como consta en XML» ([guía de anulación][ganul]
   §1.2.1; [Res. 25-14][r14] art. 2).
3. **Plazo.** Res. 25-14, art. 3, primer inciso, con el cambio de la
   Res. 25-17 [P]: «se podrán anular en línea hasta el día 7 (siete) del mes
   siguiente al de su emisión, cuando esa fecha coincida con días de descanso
   obligatorio o feriados nacionales o locales, se podrán anular hasta el
   siguiente día hábil.» Rige para comprobantes emitidos desde el
   1-ago-2025 (disposición transitoria primera agregada por la Res. 25-17).
   Después: «Superado este plazo, los comprobantes de venta electrónicos se
   podrán anular únicamente mediante el uso de notas de crédito».
4. **¿Acepta el receptor?** En **facturas, no**: la guía dice «En el caso de
   facturas, guías de remisión y liquidaciones de compra de bienes y
   prestación de servicios, al presionar el botón Aceptar, la anulación se
   ejecutará y no será necesario ningún proceso posterior.» Las **notas de
   crédito, notas de débito y retenciones** sí necesitan aceptación: «el
   receptor dispondrá de un plazo de 5 días hábiles [...] En caso de no
   recibir respuesta dentro de dicho plazo, la solicitud quedará sin efecto y
   se mantendrá la validez del comprobante electrónico» (Res. 25-14, art. 4).
   Excepción agregada por la Res. 25-17: receptores con pasaporte o
   identificación del exterior, o registrados como fallecidos, se anulan sin
   aceptación.
5. **Si el receptor es consumidor final.** No hay nada que aceptar: la factura
   ya no se puede anular (sección anterior).
6. **Muchas a la vez.** Más de 1.000 comprobantes en un mes se anulan por
   trámite (Res. 25-14, disposición general cuarta).
7. **Sin servicio web.** La ficha v2.34 no trae un servicio web para anular
   comprobantes (los suyos son de recepción, autorización, consultas y la
   devolución del IVA a adultos mayores): la anulación es manual en el
   portal. El sistema puede registrarla y comprobarla con la consulta de
   validez.

**Fuentes desactualizadas (no usar).** La guía de anulación (marzo de 2025)
dice en su nota 7 que se anula «dentro de los 90 días»; las preguntas
frecuentes del SRI dicen 90 días y transmisión en 72 horas
([preguntas frecuentes][faq], preguntas 29, 36 y 37). Las dos son anteriores
a la Res. 25-14 y la contradicen.

**Para el sistema.** Una factura CF autorizada es definitiva: su devolución
sigue la sección 3. Con datos del comprador, si la venta no llegó a darse y
estamos antes del día 7, el dueño puede anularla a mano en el portal;
después, solo nota de crédito (la que ya emite el sistema).

## 3. Devolución de dinero a consumidor final sin nota de crédito

### 3.1 ¿La venta y su IVA quedan declarados?

**Sí.** No hay nota de crédito ni anulación que los reduzca, y la ley solo
permite restar de la base del IVA lo que consta en la factura y los bienes
devueltos. **Confianza: alta.**

- LRTI, art. 58 [P] ([LRTI][lrti]): «Del precio así establecido sólo podrán
  deducirse los valores correspondientes a: 1. Los descuentos y
  bonificaciones normales concedidos a los compradores según los usos o
  costumbres mercantiles y que consten en la correspondiente factura; 2. El
  valor de los bienes y envases devueltos por el comprador; y, 3. Los
  intereses y las primas de seguros en las ventas a plazos.»
- La factura ya salió con su IVA al cobrar (el hecho generador está en la
  sección 4) y la única vía para corregirla está cerrada (sección 1).

Ejemplo: un pedido de USD 23,00 con IVA 15 % tiene base 20,00 e IVA 3,00. Si
se devuelven los 23,00 al cliente, los 3,00 de IVA se pagan igual.

### 3.2 ¿Lo devuelto es gasto deducible del impuesto a la renta?

**Régimen general: casi seguro no.** La ley pide que costos y gastos estén
«sustentados en comprobantes de venta», y el reglamento solo acepta las
devoluciones que constan en una nota de crédito con el comprador
identificado. La devolución a CF no tiene ninguna de las dos cosas.
**Confianza: alta** (la norma es explícita; la conciliación la firma el
contador).

- LRTI, art. 10, num. 1 [P] ([LRTI][lrti]): «Los costos y gastos imputables
  al ingreso, que se encuentren debidamente sustentados en comprobantes de
  venta que cumplan los requisitos establecidos en el reglamento
  correspondiente;»
- LRTI, art. 16: la base es «la totalidad de los ingresos ordinarios y
  extraordinarios gravados con el impuesto, menos las devoluciones,
  descuentos, costos, gastos y deducciones, imputables a tales ingresos.»
- RLRTI, art. 27, num. 2 [P] ([RLRTI][rlrti]): se deducen «Las devoluciones o
  descuentos comerciales, concedidos bajo cualquier modalidad, que consten en
  la misma factura o en una nota de venta o en una nota de crédito siempre
  que se identifique al comprador.»
- RLRTI, art. 35, num. 7: no son deducibles «Los costos y gastos no
  sustentados en los comprobantes de venta autorizados por el Reglamento de
  Comprobantes de Venta y de Retención.»
- RLRTI, art. 28, num. 8, letra a (y LRTI, art. 10, num. 5): las pérdidas
  deducibles son las de «destrucción, daños, desaparición y otros eventos que
  afecten económicamente a los bienes del contribuyente [...] y que se deban
  a caso fortuito, fuerza mayor o delitos». Una devolución a un cliente no
  encaja ahí.
- Absolución del SRI, oficio 917012016OCON002504, 9-jul-2018 [P]
  ([extractos 2018][ext2018]): «para que opere la deducibilidad de los
  descuentos otorgados [...] se requiere la emisión de una nota de crédito
  respecto del valor total del servicio prestado y facturado».
- Matiz para el contador: el SRI citó en 2025 el precedente obligatorio de la
  Corte Nacional (Res. 07-2016) y dijo que un gasto deducible requiere
  «secuencialidad formal y material» (oficio 917012024OCON0006569,
  20-ago-2025 [P], [extractos 2025][ext2025]). Podría servir para defender
  una devolución bien probada (transferencia, recibo firmado), pero choca
  con el art. 27 del RLRTI: no es una base segura.

**RIMPE (emprendedor y negocio popular): no cambia nada.** El impuesto se
calcula sobre los ingresos brutos y no se restan gastos; las devoluciones
solo se restan con comprobante o nota de crédito. **Confianza: alta.**

- RLRTI, art. 228 [P] ([RLRTI][rlrti]): «a estos ingresos se restarán las
  devoluciones o descuentos comerciales, concedidos bajo cualquier modalidad,
  que consten en el mismo comprobante de venta o nota de crédito.»

**Conclusión de 3.1 y 3.2.** La propuesta del sistema es correcta y
conservadora: la venta y el IVA quedan como se declararon y lo devuelto va a
«Cortesías y pérdidas de servicio». Para los libros está bien (muestra la
pérdida real), pero en el régimen general esa cuenta debe tratarse como **no
deducible** en la conciliación tributaria, salvo que el contador decida otra
cosa. En RIMPE no cambia el impuesto.

### 3.3 ¿Hay absolución o guía del SRI sobre este caso?

**No encontré ninguna sobre devoluciones a CF desde 2026.** Revisé los
extractos de absoluciones del SRI de 2015 a junio de 2026, sus guías y sus
preguntas frecuentes. Las del segundo semestre de 2026 aún no se publican.
**Confianza: media** (búsqueda amplia, pero puede haber consultas no
publicadas). Lo más cercano [P]:

- Oficio 917012016OCON002392, 18-may-2018 ([extractos 2018][ext2018]):
  cuando el servicio pagado no se presta, el cliente «puede solicitar la
  devolución de lo pagado, en cuyo caso, es procedente que su representada
  emita una nota de crédito para anular dicha operación o aceptar la
  devolución». Es anterior a la prohibición de 2026.
- Oficio 917012017OCON000412, 2-jul-2018 ([extractos 2018][ext2018]): «Para
  anular operaciones, aceptar devoluciones y conceder descuentos o
  bonificaciones, se debe emitir notas de crédito.»
- Oficio 917012023OCON0003163, 14-nov-2023 ([extractos 2023][ext2023];
  también en el R.O. 545 del 25-abr-2024): hasta USD 50 se puede consignar
  «CONSUMIDOR FINAL»; «caso contrario, la misma debe emitirse con la
  información del adquiriente».

### 3.4 ¿La nota de crédito va al mismo comprador? ¿Se piden datos al devolver?

**No se puede pedir la cédula al devolver y emitir la nota a su nombre.** La
prohibición de 2026 es sobre la factura CF («En estos casos, no procede la
emisión de notas de crédito»), sin importar qué datos se tengan después. La
nota de crédito, además, siempre se ata a una factura concreta (RCVRDC,
art. 15) y anota al adquirente de esa venta. Volver a facturar la misma venta
con otros datos sería duplicarla. **Confianza: alta.**

- Absolución, oficio 917012024OCON0006954, 12-may-2025 [P]
  ([extractos 2025][ext2025]): «la nota de crédito es un documento
  complementario que modifica individualmente a un comprobante de venta
  singularizado».
- Antes de 2026 el SRI permitió cambiar un boleto sin comprador por una
  factura con datos, anulando el boleto con nota de crédito (oficio
  917012016OCON000523, 25-ene-2019 [P], [extractos 2019][ext2019]). Esa
  salida no sirve para una factura CF desde 2026.

**Para el sistema (sección 3).**

- Mantener el bloqueo y la cuenta «Cortesías y pérdidas de servicio», marcada
  por defecto como no deducible, con la prueba de cada devolución (quién la
  pidió y autorizó, monto, medio, motivo y hora), como ya pide R3.
- Prevenir: al cobrar un pedido que todavía puede devolverse (web pagado por
  adelantado, reserva), ofrecer poner la cédula o el RUC en la factura. Con
  datos, una devolución sí lleva nota de crédito y recupera el IVA. Por
  debajo de USD 50 es opcional para el cliente; por encima es obligatorio.

## 4. ¿Cuándo se factura el anticipo de una reserva?

### 4.1 Hecho generador del IVA (LRTI, art. 61)

Texto vigente en la codificación del SRI (última reforma de la ley:
2026-04-01). Los numerales 1 y 2 vienen de la sustitución de 2009 y en 2019
se agregaron los numerales 7 y 8; según las notas de la codificación, las
reformas de 2021 a 2024 no los tocaron [P] ([LRTI][lrti]):

> «1. En las transferencias locales de dominio de bienes, sean éstas al
> contado o a crédito, en el momento de la entrega del bien, o en el momento
> del pago total o parcial del precio o acreditación en cuenta, lo que suceda
> primero, hecho por el cual, se debe emitir obligatoriamente el respectivo
> comprobante de venta.
> 2. En las prestaciones de servicios, en el momento en que se preste
> efectivamente el servicio, o en el momento del pago total o parcial del
> precio o acreditación en cuenta, a elección del contribuyente, hecho por el
> cual, se debe emitir obligatoriamente el respectivo comprobante de venta.»

En bienes manda «lo que suceda primero»; en servicios, el contribuyente
elige. **Confianza: alta.** El SRI lo repite y le pone una condición:

- Circular NAC-DGECCGC24-00000002, 28-mar-2024 (S.R.O. 529, 1-abr-2024)
  [P] ([circular 24-02][c2402]): «En las prestaciones de servicios, el hecho
  generador del IVA ocurre en el momento en que se preste efectivamente el
  servicio, o en el momento del pago total o parcial del precio o
  acreditación en cuenta, a elección del contribuyente.»
- Absolución, oficio 917012016OCON001455, 10-ago-2016 [P]
  ([extractos 2016][ext2016]): la elección vale «con la condición de que la
  opción seleccionada por el agente de percepción tenga un comportamiento
  habitual; es decir, que lo haya hecho en periodo anteriores, los mismos que
  regirán en periodos futuros.» Lo mismo dice el oficio
  917012017OCON001379, 8-feb-2018 ([extractos 2018][ext2018]).

### 4.2 ¿Comer en el restaurante es servicio o venta de bienes?

**Servicio**, para la comida servida en el local (mesa y reservas).
**Confianza: alta.** Ninguna norma lo dice en una frase, pero todas lo
tratan así:

- LRTI, art. 56: grava «todos los servicios [...] sin importar que en la
  misma predomine el factor material o intelectual». RLRTI, art. 140,
  num. 4: servicio es «toda actividad, labor o trabajo [...] que se concreta
  en una obligación de hacer».
- RLRTI, art. 145: «La propina legal, esto es el 10% del valor de servicios
  de hoteles y restaurantes calificados, no será parte de la base imponible.
  Si con la prestación de servicios gravados con el IVA tarifa 12% se
  suministran mercaderías también gravadas con esta tarifa, se entenderá que
  el valor de tales mercaderías sin incluir el IVA forma parte de la base
  imponible de este servicio aunque se facture separadamente.» La comida
  servida es parte del servicio.
- RCVRDC, art. 19, num. 7: «los servicios prestados por hoteles bares y
  restaurantes».
- LRTI, artículo innumerado a continuación del art. 65: el IVA del 8 % en
  feriados es para «la prestación de los servicios definidos como
  actividades turísticas de conformidad con el artículo 5 de la Ley de
  Turismo», que incluye alimentos y bebidas, y se aplica a las prestaciones
  «cuyo hecho generador ocurra en las fechas que detalle el decreto
  ejecutivo».
- Reglamento Turístico de Alimentos y Bebidas (Acuerdo 2018-053), art. 5 [P]
  ([reglamento turístico][rtab]): el cliente tiene derecho a «Recibir la
  factura correspondiente por el servicio de alimentos y bebidas».

**Pedidos para llevar o a domicilio: dudoso** (confianza: baja). Pueden verse
como venta de un bien preparado, y entonces manda «lo que suceda primero»:
si se paga antes, se factura al cobrar, que es lo que el sistema hace hoy.
El reglamento turístico llama «servicio a domicilio» a esta modalidad, pero
no es una norma tributaria. No encontré criterio del SRI para restaurantes.

### 4.3 Qué dice el RCVRDC

- Art. 17, letra a [P] ([RCVRDC][rcvrdc]): «De manera general, los
  comprobantes de venta serán emitidos y entregados en el momento en el que
  se efectúe el acto o se celebre el contrato que tenga por objeto la
  transferencia de dominio de los bienes o la prestación de los servicios;»
- Art. 17, letra b: en bienes pactados por medios electrónicos y pagados con
  tarjeta, transferencia o contra entrega, «el comprobante de venta será
  entregado conjuntamente con el bien o a través de mensajes de datos».
- Art. 8: hay que emitir comprobante «a pesar de que el adquirente no los
  solicite o exprese que no los requiere».
- **Sobre anticipos, el RCVRDC no dice nada** (revisé todo su texto). La
  frase «o se celebre el contrato» del art. 17 podría leerse como «facturar al
  reservar»; pero el art. 61 de la LRTI es ley y prevalece sobre el
  reglamento (Constitución, art. 425), y el SRI aplica la elección del
  art. 61 en sus circulares y absoluciones.
- Por analogía: el SRI dijo que el anticipo de un contrato de fabricación por
  etapas «no constituye transferencia de dominio de bienes, por lo tanto no
  cabe la emisión de comprobantes de venta» y que se factura al cumplir cada
  etapa (oficio 917012015OCON001947, 22-sep-2015 [P],
  [extractos 2015][ext2015]).

### 4.4 Conclusión: ¿es legal la regla R4 del dueño?

**Sí, con condiciones. Confianza: alta** en que la ley lo permite; los
casos raros del punto 5 quedan para el contador.

1. **Que sea un servicio en el local.** Si la reserva fuera para retirar
   comida, podría verse como venta de un bien (4.2) y entonces el anticipo
   obligaría a facturar al cobrarlo.
2. **Que el local elija facturar sus servicios «al prestarlos» y lo haga
   siempre.** No caso por caso: la elección debe ser habitual (absolución de
   2016). Dejarlo escrito como política y que el contador la apruebe.
3. **Una sola factura al consumir, por el total** (anticipo y saldo), con la
   fecha y la tarifa de IVA de ese día (8 % si es un feriado decretado y el
   local está en el catastro turístico), transmitida en el acto. Por encima
   de USD 50 lleva los datos del cliente, como casi toda reserva.
4. **El anticipo es un pasivo** («anticipos de clientes») hasta el consumo.
   Para el impuesto a la renta el SRI aceptó registrar anticipos «como pasivos
   por ingresos diferidos» y aclaró que «el momento del cobro o pago no tienen
   incidencia para efectos del reconocimiento del ingreso» (oficio
   917012023OCON000416, 17-abr-2023 [P], [extractos 2023][ext2023]; era un
   caso de bienes, por eso es analogía). En RIMPE la ley habla de ingresos
   «percibidos» (LRTI, art. 97.3): un anticipo cobrado en diciembre y
   consumido en enero es una duda para el contador. El recibo del anticipo
   es interno y no debe parecer factura.
5. **Falta una regla para la reserva cancelada si el local se queda con el
   anticipo.** Hoy el dueño devuelve o cambia la fecha (`docs/39` §5.9), así
   que no hay factura que anular. Si algún día retiene el anticipo, hay que
   decidir con el contador si es precio de un servicio (factura con IVA) o
   una penalidad. El SRI dijo que las multas contractuales «no causan el
   hecho generador del IVA» (oficio 917012023OCON0002771, 17-nov-2023 [P],
   [extractos 2023][ext2023]), pero era un contrato con el Estado.

**Para el sistema.** R4 se mantiene: la reserva se factura una sola vez, al
cerrarse, y el anticipo no entra a ventas. Conviene que la configuración
diga «servicios: se facturan al prestarlos» para que la regla sea constante.
Es coherente con lo demás: la mesa se cobra al final (servicio y cobro
coinciden) y el pedido web pagado antes se factura al cobrar, que es lo
seguro si el contador lo trata como bien.

## 5. Defensa del consumidor

Base: la LODC en la compilación de 2011 publicada por el Ministerio de
Producción [P] ([LODC 2011][lodc]), más la reforma de 2022 leída en el
Registro Oficial: Ley Orgánica para Defender los Derechos de los Clientes del
Sistema Financiero Nacional y Evitar Cobros Indebidos y Servicios No
Solicitados, Suplemento N.º 1 del 11-feb-2022, disposición reformatoria
primera [P] ([R.O. de 2022][ro1]).

### 5.1 Cuando el cliente es quien cancela (R1 y R2)

**La política «no se devuelve si la cocina ya empezó» es defendible, si se
informa antes de cobrar.** Antes de que la cocina empiece, el cliente puede
cancelar y se le devuelve el dinero, no un vale. **Confianza: media** (la ley
no habla de restaurantes; es la lectura más razonable de su texto).

- LODC, art. 45, sustituido en 2022 [P] ([R.O. de 2022][ro1]):
  > «Artículo 45.- Procedimiento de Devolución o Cambio.- El consumidor que
  > adquiere bienes o servicios por cualquier medio, gozará del derecho de
  > devolución o cambio, el mismo que deberá ser ejercido dentro del término
  > de quince (15) días posteriores a la recepción del bien o servicio,
  > siempre y cuando lo permita su naturaleza y el estado del bien sea el
  > mismo en el que se lo recibió. En el caso de servicios, el derecho de
  > devolución se ejercerá mediante la cesación inmediata del contrato de
  > provisión del servicio. No se entregará notas de crédito, bienes o
  > servicios compensatorios, por el valor pagado.»
- LODC, art. 2, definición sustituida en 2022: «Derecho de devolución, cambio
  o suspensión.- Facultad del consumidor para devolver o cambiar un bien, o
  para suspender, cambiar o modificar un servicio, cuando no se encuentra
  satisfecho o no cumple sus expectativas.»
- Lectura: un plato hecho a pedido, por su naturaleza, no puede volver en el
  mismo estado; antes de prepararlo, el cliente puede hacer cesar el
  servicio. Las «notas de crédito» del art. 45 son vales o saldos a favor,
  no el comprobante del SRI: la devolución debe ser en dinero.

Condiciones para que la política se sostenga:

- **Avisarla antes de cobrar, clara y completa.** LODC, art. 4, num. 4:
  derecho a la información «adecuada, veraz, clara, oportuna y completa»
  sobre los bienes y servicios, «sus precios, características, calidad,
  condiciones de contratación». Art. 17: el proveedor debe informar «de tal
  modo que éste pueda realizar una elección adecuada y razonable».
- **Legible y sin remitir a textos ocultos.** Art. 41, sustituido en 2022: el
  contrato de adhesión «podrá celebrarse por cualquiera de los medios
  permitidos por la ley, incluyendo el uso de medios electrónicos», con
  caracteres «no menores a un tamaño de fuente de diez puntos», «en términos
  claros y comprensibles y no podrá contener remisiones a textos o documentos
  que, no siendo de conocimiento público, no se faciliten al consumidor
  previamente a la celebración del contrato.»
- **En la web, además:** Ley de Comercio Electrónico, art. 50 [P]
  ([LCE][lce]): «el oferente deberá informar sobre todos los requisitos,
  condiciones y restricciones para que el consumidor pueda adquirir y hacer
  uso de los bienes o servicios promocionados.»
- **El reglamento turístico la respalda:** el local puede «Determinar y
  comunicar políticas de cobro y tarifas para la prestación de sus
  servicios» (art. 7, letra c) y el cliente debe «Cumplir con las normas y
  políticas del establecimiento» (art. 6, letra c) [P]
  ([reglamento turístico][rtab]).
- **Límites (LODC, art. 43):** son nulas las cláusulas que «Eximan,
  atenúen o limiten la responsabilidad de los proveedores por vicios de
  cualquier naturaleza de los bienes o servicios prestados», las que
  «Impliquen renuncia a los derechos que esta ley reconoce a los
  consumidores o de alguna manera limiten su ejercicio» y las que «Inviertan
  la carga de la prueba en perjuicio del consumidor». Por eso la política no
  cubre fallas del restaurante, y el sistema debe poder probar a qué hora
  empezó la cocina.

### 5.2 Cuando la falla es del restaurante

**Hay que devolver el dinero** si el plato salió mal, se acabó un insumo
después de cobrar o el pedido no se entregó. Ofrecer rehacerlo o cambiarlo
está bien si el cliente acepta. **Confianza: alta** (el art. 75 es
explícito; no hallé fallos judiciales sobre restaurantes).

- LODC, art. 75 [P] ([LODC 2011][lodc]):
  > «Cuando los servicios prestados sean manifiestamente defectuosos,
  > ineficaces, causen daño o no se ajusten a lo expresamente acordado, los
  > consumidores tendrán derecho, además de la correspondiente indemnización
  > por daños y perjuicios, a que le sea restituido el valor cancelado.
  > Además, el proveedor de tales servicios, será sancionado con una multa de
  > cincuenta a quinientos dólares de los Estados Unidos de América o su
  > equivalente en moneda de curso legal, sin perjuicio de las demás acciones
  > a que hubiere lugar.»
- LODC, art. 71: derecho a «la reparación gratuita del bien y, cuando no sea
  posible, a su reposición o a la devolución de la cantidad pagada, en un
  plazo no superior a treinta días», entre otros casos «Cuando cualquier
  producto, por sus deficiencias de fabricación, elaboración, estructura,
  calidad o condiciones sanitarias, en su caso, no sea apto para el uso al
  cual está destinado». Si no cumple, multa de al menos USD 120.
- LODC, art. 18: el proveedor debe «entregar o prestar, oportuna y
  eficientemente el bien o servicio, de conformidad a las condiciones
  establecidas de mutuo acuerdo con el consumidor.» Art. 30: la mora del
  proveedor permite al consumidor «pedir la resolución del contrato, sin
  perjuicio de las indemnizaciones».
- Reglamento turístico, art. 5, letra c: el cliente tiene derecho a
  «Recibir el servicio conforme lo ofertado por el establecimiento».

**Para el sistema (sección 5).**

- Mostrar la política antes del pago, en la web y en caja, con aceptación
  registrada; y mostrar al cliente cuándo su pedido pasa a «en preparación».
- Guardar la hora exacta en que empezó la cocina (ya está en
  `order_events`): es la prueba de R1.
- Antes de cocinar: devolver en dinero por el mismo medio, sin vales.
- Motivo aparte para «falla del restaurante»: ahí la devolución es
  obligatoria si no se rehace. Es la única excepción a R1, como preveía
  `docs/39` §6.

## 6. RIMPE: lo esencial

**Las reglas de anulación, nota de crédito y consumidor final son las mismas
en los tres regímenes.** La Res. 25-14, la Res. 25-17 y el art. 19 del RCVRDC
no distinguen por régimen. Cambian el IVA y la forma del impuesto a la renta.
**Confianza: alta** (salvo el punto de las notas de venta, que es baja).

- **Negocio popular** (persona natural con ingresos brutos de hasta
  USD 20.000 al año, LRTI art. 97.3): «Los negocios populares podrán emitir
  notas de venta o facturas electrónicas a su elección» (LRTI, art. 97.7,
  letra c). Sus ventas tienen IVA 0 % y no declaran IVA (art. 97.9). Si emite
  facturas electrónicas, también puede emitir notas de crédito: RLRTI,
  art. 223, «podrán emitir notas de venta o facturas y demás documentos
  electrónicos, a su elección» [P] ([RLRTI][rlrti]). La prohibición de 2026
  para CF le aplica igual. Como no cobra IVA, una devolución a CF no le
  cuesta IVA; el ingreso sigue en su base del impuesto a la renta.
- **Notas de venta** (solo negocio popular, RCVRDC art. 12): no tienen tope
  de CF. Solo piden los datos del comprador cuando este debe sustentar
  costos y gastos, «por cualquier monto» (RCVRDC, art. 21). La Res. 25-14
  habla de «facturas» con la leyenda CF. No verifiqué cómo se emite una nota
  de crédito sobre una nota de venta física (confianza baja); no aplica si se
  factura en electrónico.
- **Emprendedor:** factura electrónica obligatoria e IVA normal (LRTI,
  art. 97.9; [página RIMPE del SRI][sririmpe]). Todo lo de las secciones 1 a
  3 le aplica igual, incluido el costo del IVA en una devolución a CF.
- **Impuesto a la renta en RIMPE:** sobre ingresos brutos; las devoluciones
  solo restan con comprobante o nota de crédito (RLRTI, art. 228; sección
  3.2).
- **Contradicción encontrada:** un blog de software [S] ([Factuplan][fplan],
  12-may-2026) dice que el negocio popular puede facturar a CF hasta
  USD 200, sin citar norma. El art. 19 del RCVRDC fija USD 50 para toda
  factura y no hace excepción; USD 200 era el tope anterior a noviembre de
  2022 (absolución 917012015OCON002391, 7-ene-2016 [P],
  [extractos 2016][ext2016]). Hay que seguir con USD 50.
- **El tope de CF.** RCVRDC, art. 19, num. 1, reformado por el art. 31 del
  D.E. 586 (3.er S. R.O. 186, 10-nov-2022) [P] ([RCVRDC][rcvrdc]): «si la
  transacción no supera los US $50,00 (cincuenta dólares de los Estados
  Unidos de América), podrá consignar la leyenda “CONSUMIDOR FINAL”». Rige
  desde el 10-nov-2022 [S] ([NMS 2022][nms22]). USD 50,00 exactos todavía
  van a CF. La ficha v2.34 (§9.10) lo repite: «Si el valor de la factura es
  mayor a 50 USD se deberá especificar obligatoriamente los datos del
  adquirente.»
- **Ojo con el régimen del restaurante:** si factura más de USD 20.000 al año
  no puede ser negocio popular. Las pruebas con el RUC personal del dueño
  (negocio popular) emiten con IVA 0 %; en producción manda el régimen real.

## Qué confirmar con el contador

| # | Qué confirmar | Por qué importa |
| --- | --- | --- |
| 1 | Régimen real del RUC del restaurante | Cambia IVA, IR y leyenda |
| 2 | Política escrita: servicios al prestarlos | Sostiene R4 (art. 61) |
| 3 | Domicilio y retiro: ¿bien o servicio? | Momento de la factura |
| 4 | Devolución a CF como gasto no deducible | Conciliación tributaria |
| 5 | Anticipo que el local se queda | ¿Factura con IVA o penalidad? |
| 6 | Recibo del anticipo y anticipos RIMPE | Formato interno; año fiscal |
| 7 | Cortesías (plato gratis) | ¿Autoconsumo con IVA? |
| 8 | Precedente CNJ 07-2016 | ¿Deducir devoluciones probadas? |
| 9 | Reformas 2025-2026 al RLRTI | Aquí se usó el texto de 2024 |
| 10 | Texto de la política de no devolución | Que la revise el abogado |
| 11 | Publicidad con productos ultraprocesados | RLRTI art. 28, num. 11.4 |

Notas de la tabla:

- Fila 7: el RCVRDC (art. 8) obliga a emitir comprobante «aún cuando se
  realicen a título gratuito, autoconsumo», y el RLRTI (art. 140, num. 2)
  trata como transferencia «toda entrega o distribución gratuita» de bienes
  con fines promocionales. Afecta a la cuenta de cortesías.
- Fila 11: hallazgo colateral. El RLRTI (art. 28, num. 11.4) no deja deducir
  publicidad a quien expende «alimentos preparados» hechos con productos
  ultraprocesados.

## Fuentes consultadas (todas el 2026-10-20)

### Primarias

- [ficha] SRI, Ficha técnica de comprobantes electrónicos, esquema offline,
  v2.34 (julio de 2026). §5.7 (Tabla 6), §9.10, §11.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/f8d9bb36-5632-4f96-b463-b9265b55338c/FICHA%20TE%CC%81CNICA%20COMPROBANTES%20ELECTRO%CC%81NICOS%20ESQUEMA%20OFFLINE%20Versio%CC%81n%202.34.pdf>
- [xsdnc] SRI, XML y XSD de nota de crédito 1.0.0 y 1.1.0 (feb-2022).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/dfc944cd-5f18-4433-a626-3cc64cfc4549/XML%20y%20XSD%20Nota%20de%20Cr%c3%a9dito.zip>
- [r14] Res. NAC-DGERCGC25-00000014, 27-jun-2025 (3.er S. R.O. 70,
  30-jun-2025).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=137046a6-787c-47fb-a2d7-176595d292dc&nombre=NAC-DGERCGC25-00000014.pdf>
- [r17] Res. NAC-DGERCGC25-00000017, 29-jul-2025 (3.er S. R.O. 92,
  30-jul-2025).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=e98fc8a6-299e-4ea9-8de7-2f6c70dbb4f5&nombre=NAC-DGERCGC25-00000017.pdf>
- [catastro] SRI, Catastro Regulatorio 2026 (corte al 5-oct-2026), desde
  la Gaceta Tributaria.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/28c3f114-1dde-4bc9-94c4-1435a1a16572/CATASTRO%20REGULATORIO%202026.xlsx>
- [b033] SRI, Boletín NAC-COM-25-033, 10-jul-2025.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/142630d3-569f-4cd2-a5a5-58557b7fc342/BOLET%C3%8DN%20033%20-%20SRI%20ESTABLECE%20NUEVAS%20REGLAS%20PARA%20LA%20ANULACI%C3%93N%20DE%20COMPROBANTES%20ELECTR%C3%93NICOS%20COMO%20PARTE%20DE%20SU%20ESTRATEGIA%20DE%20CONTROL.pdf>
- [ganul] SRI, Guía para contribuyentes: anulación de comprobantes
  electrónicos (marzo de 2025; su plazo de 90 días quedó desactualizado).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/c97242e6-c271-4eb8-8f6a-f687313118ba/Guia%20para%20contribuyentes%20de%20anulaci%c3%b3n%20de%20comprobantes%20electr%c3%b3nicos.pdf>
- [faq] SRI, Preguntas frecuentes de facturación electrónica (sin fecha;
  desactualizada en plazos).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/cef82829-f261-4374-a45c-96adb2c3ace8/Preguntas+frecuentes+facturaci%F3n+electr%F3nica.pdf>
- [rcvrdc] RCVRDC (D.E. 430), codificación del SRI, última modificación
  29-dic-2023. Arts. 1, 2, 8, 12, 15, 17, 19 y 21.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf>
- [lrti] LRTI, codificación del SRI, última reforma 2026-04-01. Arts. 10,
  16, 56, 58, 61, 64, innumerado tras el 65, 97.3, 97.7 y 97.9.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf>
- [rlrti] RLRTI (D.E. 374), codificación del SRI, última modificación
  23-ago-2024. Arts. 27, 28, 35, 140, 145, 223 y 228.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/41354cb5-485f-4205-9cb2-33ebb1e13ce8/RLRTI_23082024.pdf>
- [c2402] Circular NAC-DGECCGC24-00000002, 28-mar-2024 (S.R.O. 529,
  1-abr-2024; número y fecha confirmados en el Catastro). Copia alojada por
  Asobanca.
  <https://asobanca.org.ec/wp-content/uploads/2024/04/Circular-No.-NAC-DGECCGC24-00000002%E2%80%93-Aclaraciones-tarifa-del-IVA-Ley-Organica-para-Enfrentar-el-Conflicto-Armado.pdf>
- [ext2015] SRI, extractos de absoluciones, enero a diciembre de 2015.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/fd4c7aff-52c7-4b9d-b0c6-29f53b314893/Extractos+consultas+enero+-+diciembre+2015.pdf>
- [ext2016] SRI, extractos de absoluciones, enero a diciembre de 2016.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/5e828f65-743f-49a4-a769-bf3af882bdb2/Extractos+consultas+enero+-+diciembre+2016.pdf>
- [ext2018] SRI, extractos de absoluciones, enero a diciembre de 2018.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/40977c93-2ffd-4b64-9077-0fe3cade0218/Extractos%20consultas%20enero%20-%20diciembre%202018.pdf>
- [ext2019] SRI, extractos de absoluciones, enero a diciembre de 2019.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9c3cdf84-5102-4cba-9344-129a6ab5be62/Extractos%20consulta%20enero%20-%20diciembre%202019.pdf>
- [ext2023] SRI, extractos de consultas tributarias formales de 2023.
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/4dd8cd7f-ba47-4206-b6c2-8ed4c367b46c/EXTRACTOS_CONSULTAS_TRIBUTARIAS_FORMALES%202023.pdf>
- [ext2025] SRI, extractos de absoluciones de 2025 (ZIP con los dos
  semestres).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/b46e4455-5271-4c75-b5a4-ec0ff66f2c93/EXTRACTOS%20DE%20ABSOLUCIONES%20DE%20CONSULTAS%202025.zip>
- SRI, extractos de absoluciones, enero a junio de 2026 (revisados; sin
  nada sobre el tema).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/188834c3-3bac-4305-aaa0-879da7e91d7e/EXTRACTOS%20DE%20ABSOLUCIONES%20DE%20LAS%20CONSULTAS%202026%20ENERO%20-%20%20JUNIO-signed-signed-signed.pdf>
- [sririmpe] SRI, página «RIMPE».
  <https://www.sri.gob.ec/rimpe>
- SRI, página «Facturación electrónica» (lista de documentos vigentes).
  <https://www.sri.gob.ec/facturacion-electronica>
- [ro1] Registro Oficial, Suplemento N.º 1, 11-feb-2022: Ley Orgánica para
  Defender los Derechos de los Clientes del Sistema Financiero Nacional y
  Evitar Cobros Indebidos y Servicios No Solicitados (reforma a la LODC).
  Copia escaneada publicada por la Asamblea Nacional.
  <https://www.asambleanacional.gob.ec/sites/default/files/private/asambleanacional/filesasambleanacionalnameuid-29/Leyes%202013-2017/687-pmu%C3%B1oz/RO-1-Supl-11-02-2022.pdf>
- [lodc] LODC (Ley 21, R.O. S. 116, 10-jul-2000), compilación con última
  modificación 13-oct-2011, publicada por el Ministerio de Producción.
  <https://www.produccion.gob.ec/wp-content/uploads/2019/08/A2-LEY-ORGANICA-DE-DEFENSA-DEL-CONSUMIDOR.pdf>
- Reglamento a la LODC (D.E. 1314, R.O. 287, 19-mar-2001), compilación
  publicada por la Gobernación del Guayas (sin reglas para restaurantes).
  <https://www.goberguayas.gob.ec/pdf/LOTAIP/Leyes/5-5-Reglamento-LODC.pdf>
- [lce] Ley de Comercio Electrónico, Firmas Electrónicas y Mensajes de
  Datos, art. 50, en la copia que publica el SRI (sin fecha de
  actualización).
  <https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/43309918-66eb-4bbb-9101-a825b5dafbde/LeyComercioElectronico.doc>
- [rtab] Reglamento Turístico de Alimentos y Bebidas (Acuerdo 2018-053,
  R.O. E.E. 575, 5-oct-2018; última reforma 3.er S. R.O. 50, 26-abr-2022),
  copia de Quito Turismo.
  <https://www.quito-turismo.gob.ec/wp-content/uploads/2023/02/REGLAMENTO-TURISTICO-DE-ALIMENTOS-Y-BEBIDAS.pdf>

### Secundarias

- [nms22] NMS Law, facturas de más de USD 50 con identificación
  (20-nov-2022).
  <https://nmslaw.com.ec/blog/2022/11/20/facturas-identificacion-adquiriente/>
- NMS Law, anulación de comprobantes desde 2026 (4-ene-2026). Coincide con
  las resoluciones.
  <https://nmslaw.com.ec/blog/2026/01/04/anulacion-comprobantes-electronicos-2026-ecuador/>
- [fplan] Factuplan (blog de software), tope de CF en 2026 (12-may-2026).
  Afirma USD 200 para negocio popular sin citar norma.
  <https://factuplan.com.ec/blog/monto-factura-consumidor-final-ecuador-2026>
- El Diario, 15 días para devolver (2-abr-2026). Confirma que el art. 45
  seguía igual en abril de 2026.
  <https://www.eldiario.ec/negocios/compraste-algo-y-ya-no-te-gusto-en-ecuador-hay-una-ley-que-te-da-15-dias-para-arrepentirte-y-proceder-con-la-devolucion-02042026/>

### Límites de esta investigación

- No hallé una compilación oficial de la LODC posterior a 2022. Se usó la de
  2011 más la reforma de 2022 leída en el Registro Oficial. Una copia
  secundaria menciona además una reforma de mayo de 2019 que no pude
  verificar, y hay un proyecto de reforma en la Asamblea (2025).
- El RLRTI se leyó en la codificación del SRI de agosto de 2024. Existen
  copias de mayo y junio de 2026 en un repositorio universitario que no
  respondió; no sé si cambiaron los arts. 27, 28, 35 o 228.
- El Catastro Regulatorio tiene corte al 5-oct-2026; lo publicado del 6 al
  20 de octubre no aparece en él (la búsqueda en prensa no mostró nada).
- El texto del art. 5 de la Ley de Turismo se tomó de las normas que lo
  citan, no del Registro Oficial.
- No uso el Código Civil (contrato de obra): no verifiqué el artículo.
- Los nombres de quienes consultaron al SRI se omiten a propósito; cada
  absolución se identifica por su número de oficio y su fecha.

[ficha]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/f8d9bb36-5632-4f96-b463-b9265b55338c/FICHA%20TE%CC%81CNICA%20COMPROBANTES%20ELECTRO%CC%81NICOS%20ESQUEMA%20OFFLINE%20Versio%CC%81n%202.34.pdf
[xsdnc]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/dfc944cd-5f18-4433-a626-3cc64cfc4549/XML%20y%20XSD%20Nota%20de%20Cr%c3%a9dito.zip
[r14]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=137046a6-787c-47fb-a2d7-176595d292dc&nombre=NAC-DGERCGC25-00000014.pdf
[r17]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=e98fc8a6-299e-4ea9-8de7-2f6c70dbb4f5&nombre=NAC-DGERCGC25-00000017.pdf
[catastro]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/28c3f114-1dde-4bc9-94c4-1435a1a16572/CATASTRO%20REGULATORIO%202026.xlsx
[b033]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/142630d3-569f-4cd2-a5a5-58557b7fc342/BOLET%C3%8DN%20033%20-%20SRI%20ESTABLECE%20NUEVAS%20REGLAS%20PARA%20LA%20ANULACI%C3%93N%20DE%20COMPROBANTES%20ELECTR%C3%93NICOS%20COMO%20PARTE%20DE%20SU%20ESTRATEGIA%20DE%20CONTROL.pdf
[ganul]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/c97242e6-c271-4eb8-8f6a-f687313118ba/Guia%20para%20contribuyentes%20de%20anulaci%c3%b3n%20de%20comprobantes%20electr%c3%b3nicos.pdf
[faq]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/cef82829-f261-4374-a45c-96adb2c3ace8/Preguntas+frecuentes+facturaci%F3n+electr%F3nica.pdf
[rcvrdc]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf
[lrti]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf
[rlrti]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/41354cb5-485f-4205-9cb2-33ebb1e13ce8/RLRTI_23082024.pdf
[c2402]: https://asobanca.org.ec/wp-content/uploads/2024/04/Circular-No.-NAC-DGECCGC24-00000002%E2%80%93-Aclaraciones-tarifa-del-IVA-Ley-Organica-para-Enfrentar-el-Conflicto-Armado.pdf
[ext2015]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/fd4c7aff-52c7-4b9d-b0c6-29f53b314893/Extractos+consultas+enero+-+diciembre+2015.pdf
[ext2016]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/5e828f65-743f-49a4-a769-bf3af882bdb2/Extractos+consultas+enero+-+diciembre+2016.pdf
[ext2018]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/40977c93-2ffd-4b64-9077-0fe3cade0218/Extractos%20consultas%20enero%20-%20diciembre%202018.pdf
[ext2019]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9c3cdf84-5102-4cba-9344-129a6ab5be62/Extractos%20consulta%20enero%20-%20diciembre%202019.pdf
[ext2023]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/4dd8cd7f-ba47-4206-b6c2-8ed4c367b46c/EXTRACTOS_CONSULTAS_TRIBUTARIAS_FORMALES%202023.pdf
[ext2025]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/b46e4455-5271-4c75-b5a4-ec0ff66f2c93/EXTRACTOS%20DE%20ABSOLUCIONES%20DE%20CONSULTAS%202025.zip
[sririmpe]: https://www.sri.gob.ec/rimpe
[ro1]: https://www.asambleanacional.gob.ec/sites/default/files/private/asambleanacional/filesasambleanacionalnameuid-29/Leyes%202013-2017/687-pmu%C3%B1oz/RO-1-Supl-11-02-2022.pdf
[lodc]: https://www.produccion.gob.ec/wp-content/uploads/2019/08/A2-LEY-ORGANICA-DE-DEFENSA-DEL-CONSUMIDOR.pdf
[lce]: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/43309918-66eb-4bbb-9101-a825b5dafbde/LeyComercioElectronico.doc
[rtab]: https://www.quito-turismo.gob.ec/wp-content/uploads/2023/02/REGLAMENTO-TURISTICO-DE-ALIMENTOS-Y-BEBIDAS.pdf
[nms22]: https://nmslaw.com.ec/blog/2022/11/20/facturas-identificacion-adquiriente/
[fplan]: https://factuplan.com.ec/blog/monto-factura-consumidor-final-ecuador-2026
