# 22 · Facturación electrónica del SRI con sistema propio

**Estado:** investigación cerrada el 2026-10-09. Es la base de H25, H26 y H27 de `docs/21` (bloque 8); todavía no hay código ·
**Depende de:** pedidos (`docs/03`), base (`docs/02`), Configuración (H07), conservación de datos (H14) ·
**Reemplaza:** lo dicho en `docs/17:106-108` (integrarse con un proveedor externo). La decisión nueva se registra en `docs/09` al empezar H25.

> Esto no es asesoría tributaria. Donde dice **«preguntar al contador»**, manda lo que él responda. Cada dato lleva su estado y su fuente; las URL están en la sección 8.

**Cómo se marca cada dato**

- **CONFIRMADO:** fuente oficial, o dos o más fuentes independientes y recientes.
- **PROBABLE:** una sola fuente aceptable, o un resumen de prensa.
- **DUDOSO:** sin norma clara, fuentes que se contradicen, solo blogs o inferencia propia.

Los PDF oficiales (ficha técnica, reglamento, LORTI y resoluciones) se leyeron completos, extrayendo su texto. Cuando un dato viene solo de prensa, de firmas de abogados o de blogs, la fila lo dice.

**Revisión cruzada del 09/10/2026.** Cada dato concreto (tarifas, códigos, plazos, versiones, servicios web, algoritmos, resoluciones y precios) se volvió a comprobar contra la fuente primaria: la ficha v2.34, los XSD, los WSDL de `celcer` consultados en vivo, las resoluciones, la LORTI, el registro npm y GitHub. Las correcciones quedaron en su propia fila.

---

## 1. Resumen en 6 líneas

1. **Qué es.** Una factura electrónica es un XML firmado con la firma `.p12` del restaurante, que se envía al SRI en el mismo momento de la venta. El SRI la autoriza y el cliente recibe el XML y su versión en PDF (el RIDE) por correo.
2. **Qué hará el sistema.** Cuando una venta queda cobrada (con datos de factura o a consumidor final; así desde la fila 3.1), Postgres le da número sin huecos y una clave de acceso de 49 dígitos. Un firmador en el servidor, que la base despierta en el acto, arma el XML, lo firma, lo envía al SRI, consulta la autorización, reintenta si algo falla y envía el correo.
3. **Qué cuesta.** La autorización del SRI es gratis. La firma `.p12` con RUC cuesta unos USD 21 a 36 por 1 o 2 años (en el Registro Civil, USD 31,05 la primera vez). Las librerías son gratuitas. El costo real son unas 8 sesiones de desarrollo (`docs/21`).
4. **Reglas que mandan el diseño.** Desde el 01/01/2026 el envío es inmediato, y una factura a «consumidor final» (hasta USD 50) ya no se anula ni se corrige. El IVA es 15 % (código 4), y 8 % (código 8) en los feriados decretados, solo si el local está en el catastro turístico. Cada comprobante no transmitido puede costar 10 RBU (USD 4.820) a una sociedad u obligado a llevar contabilidad.
5. **Qué falta para empezar.** Las respuestas del contador (régimen del RUC, catastro turístico, 10 % de servicio, puntos de emisión en uso), la firma `.p12` con RUC vigente, el convenio de débito y la autorización del ambiente de pruebas.
6. **Plan.** H25: emisor, numeración, clave de acceso y Configuración → Facturación con la carga de la firma. H26: XML 1.1.0, firma y envío al SRI de pruebas, con cola de reintentos. H27: RIDE, correo, notas de crédito y paso a producción, solo con permiso del dueño y del contador.

---

## 2. Lo que dice la norma

Las letras entre corchetes son las fuentes de la sección 8.

### 2.1 Régimen y tipo de comprobante

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| RIMPE | Cubre a personas naturales y sociedades con ingresos brutos anuales de hasta USD 300.000. «Negocio popular» es la persona natural con hasta USD 20.000; el resto del RIMPE son «emprendedores». | CONFIRMADO | [L] art. 97.3 (2026-04-01); [P] (sin fecha) |
| ¿Un restaurante puede ser RIMPE? | Sí, si cumple el monto: los restaurantes no están entre las actividades excluidas. | CONFIRMADO | [L] art. 97.4 (2026-04-01) |
| Negocio popular | «Podrán emitir notas de venta o facturas electrónicas a su elección». Sus ventas llevan IVA 0 % y no declaran IVA. | CONFIRMADO | [L] arts. 97.7 c) y 97.9; [P]; [B046] (08/08/2024) |
| Nota de venta electrónica | **No existe.** El catálogo electrónico solo tiene factura (01), liquidación de compra (03), nota de crédito (04), nota de débito (05), guía de remisión (06) y retención (07). Un negocio popular que quiera emitir en electrónico emite **factura**. Un blog (Siigo) dice lo contrario, sin respaldo oficial. | CONFIRMADO | [F] Tabla 3 (27/07/2026); [R18] art. 2 (tipos electrónicos, sin nota de venta); [B046] (08/08/2024) |
| Quién emite notas de venta | «Exclusivamente» los negocios populares del RIMPE. Que sean solo en papel preimpreso se deduce de que no hay nota de venta electrónica (fila anterior). | CONFIRMADO | [R] art. 12 (sustituido por el D.E. 304, 30/12/2021; codificación al 29/12/2023) |
| Emprendedor RIMPE | Cobra IVA normal, emite factura, retención y documentos complementarios **electrónicos**, y declara IVA cada semestre. | CONFIRMADO | [L] art. 97.9 (IVA normal); [P] (declaración semestral, con opción de declarar cada mes); [B046] |
| Leyenda RIMPE en el XML | `<contribuyenteRimpe>` dentro de `<infoTributaria>`, después de `<agenteRetencion>`, con el texto `CONTRIBUYENTE RÉGIMEN RIMPE` o `CONTRIBUYENTE NEGOCIO POPULAR - RÉGIMEN RIMPE`. | CONFIRMADO | [F] Anexo 22 |
| Régimen general (sociedades y obligados a llevar contabilidad) | Emiten comprobante en **todas** las ventas, sin importar el monto y aunque el cliente no lo pida. | CONFIRMADO | [R] art. 8 |
| Obligación electrónica | Todos emiten comprobantes electrónicos desde el 29/11/2022, salvo los negocios populares (lo dispuso la Ley de Desarrollo Económico y Sostenibilidad Fiscal, R.O. 587, 3.er Supl., 29/11/2021). | CONFIRMADO | [R24b] considerandos (30/10/2024); [NMS-22] (02/10/2022) |
| Periodicidad de la declaración de IVA en régimen general | **Mensual**, dentro del mes siguiente. Es semestral solo para quien vende únicamente con tarifa 0 % o no gravado, o tiene retención total del IVA, y no es agente de retención. El RUC indica la periodicidad de cada contribuyente: se confirma con el contador (pregunta 14). | CONFIRMADO la regla; el caso del restaurante, con el contador | [L] art. 67 |

### 2.2 Tarifa de IVA

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Tarifa del restaurante | El servicio de restaurante paga la tarifa general: no está en la lista de tarifa 0 %. | CONFIRMADO | [L] art. 56 |
| Tarifa general en 2026 | **15 %.** La ley dice 13 % y deja al Presidente moverla entre 13 y 15 %. El D.E. 198 la subió al 15 % desde el 01/04/2024 y el D.E. 470 la mantuvo en 2025. Para 2026 no hubo decreto nuevo y la Circular NAC-DGECCGC25-00000006 (26/12/2025) dice que sigue la última fijada. | CONFIRMADO (la circular no se leyó; lo confirman prensa y abogados) | [L] art. 65 y notas; [NMS-25a] (29/12/2025); [EXP-25] (dic-2025) |
| Base legal de «sigue la última tarifa» | Último inciso del art. 141 del Reglamento de la LORTI: «si no existe una modificación de la tarifa general se mantendrá vigente la última establecida». Lo agregó el D.E. 213 (R.O. 166, 6.º Supl., 18/11/2025). | CONFIRMADO el art. 141 (2 medios que citan la circular); PROBABLE el D.E. 213 (solo El Universo) | [ED-25a] (29/12/2025); [EU-25] (29/12/2025) |
| IVA del 8 % para turismo | Con dictamen del Ministerio de Economía, el Presidente puede bajar el IVA al 8 % para las actividades turísticas «durante los feriados nacionales o locales, y los días sábado y domingo que los preceden o siguen». La reforma de julio de 2025 (Ley Orgánica para el Fortalecimiento de las Áreas Protegidas, R.O. 80, 4.º Supl., 14/07/2025) **quitó el tope de 12 días al año**: borró «sin superar cada año 12 días en total». La nota 3 de la ficha aún dice «hasta 12 días»: está desactualizada. | CONFIRMADO | [L] art. innumerado tras el 65 y su nota de reforma; [F] p. 30; [TEL-AP] (jul-2025) |
| Decreto 513 | 8 % del viernes **9 al domingo 11 de octubre de 2026** (incluye hoy), en todo el país, para servicios turísticos, incluidos alimentos y bebidas. Firmado el 29/09/2026; su art. 3 ordena emitir los comprobantes con esa tarifa esos días. Rige desde su publicación en el Registro Oficial. | CONFIRMADO (Lexis y varios medios); la publicación en el R.O. no se verificó | [LEX-513] (29/09/2026); [PRI-513] (29/09/2026); [COM-513] (2026); [TEL-513] (2026) |
| Otros decretos del 8 % en 2026 | 271 (1–4 ene), 304 (14–17 feb), 348 (3–5 abr), 368 (30 abr–3 may), 391 (23–25 may) y 465 (8–10 ago). **El aviso es corto y variable:** el 391 se firmó el 22/05 para el 23/05 (1 día); el 271, el 304, el 348 y el 368 llegaron con 2 o 3 días; el 465, con unos 4; solo el 513 llegó con 10. | CONFIRMADO que existieron y sus fechas (2 o más medios cada uno; los textos del R.O. no se leyeron); los días de aviso son cálculo propio con las fechas de firma | [ED-271] (30/12/2025); [LEX-304] (feb-2026); [VIS-348] (31/03/2026); [VIS-368] (27/04/2026); [PRI-391] (22/05/2026); [VIS-465] (04/08/2026) |
| Quién aplica el 8 % | Solo quien consta en el **catastro nacional de establecimientos con registro de turismo** del Ministerio de Turismo, y solo para servicios turísticos. Ese ministerio ya no es una cartera aparte: hoy el trámite del catastro lo publica en gob.ec el Ministerio de Desarrollo Económico y Productivo (MDEP). | CONFIRMADO la regla; PROBABLE el cambio de ministerio (una página oficial) | [R22] art. 2 (09/02/2022); [GOB-CAT] (act. 29/09/2025) |
| LUAF | Además se exigen el Registro de Turismo y la LUAF vigentes; la LUAF debe estar a la vista del cliente. | PROBABLE (prensa; no está en el texto de la Res. 22-10) | [EXP-465] (06/08/2026); [EU-CAT] (22/05/2024) |
| ¿Es obligatorio aplicarlo? | Para los del catastro, sí, esos días. Si se aplica sin cumplir los requisitos, se paga el IVA no cobrado con intereses y multas, y puede haber una multa por contravención de hasta USD 1.500. | PROBABLE (el art. 3 del D.E. 513 ordena emitir con el 8 %; en 2024 El Universo lo describía como una facultad; la multa de USD 1.500 es un recordatorio del SRI citado por prensa) | [LEX-513]; [TEL-513]; [EU-CAT] (22/05/2024) |
| Qué fecha manda | La **fecha de emisión** del comprobante. | CONFIRMADO | [R23] art. 2 (15/02/2023), que reforma el art. 3 de [R22] |
| Código y notas de crédito | Se usa el código de tarifa diferenciada de la ficha. La nota de crédito usa la tarifa reducida si la factura original la tuvo. | CONFIRMADO | [R22] art. 3 |
| Códigos del XML | Impuesto (Tabla 16): IVA `2` (ICE `3`, IRBPNR `5`). Tarifa (Tabla 17): 0 % `0`; 12 % `2`; 14 % `3`; **15 % `4`**; 5 % `5`; no objeto `6`; exento `7`; **IVA diferenciado (8 %) `8`**; 13 % `10`. | CONFIRMADO | [F] Tablas 16 y 17 |
| Base imponible | Precio del servicio menos los descuentos de la factura. Base, tarifa e IVA van por separado. | CONFIRMADO | [L] arts. 58 y 64 |
| Precio de la carta | El precio al público incluye impuestos y recargos (Ley de Defensa del Consumidor, art. 9): la carta va con IVA incluido, y con el 10 % si se cobra. | PROBABLE (citado en documentos oficiales; la ley no se leyó) | [FIELWEB] (2024) |
| Decimales | Punto decimal. Valores con **máximo 2 decimales**; `cantidad` y `precioUnitario` con hasta **6** desde la versión 1.1.0. | CONFIRMADO | [F] §9.17 |
| Cuadre | Si los cálculos no cuadran, el SRI rechaza con el error **52**. El emisor debe validar lo mismo en su sistema. | CONFIRMADO | [F] §11 |
| Tolerancia y redondeo | Cuántos centavos tolera el SRI y si el IVA se calcula por línea o sobre el total. | DUDOSO (no hay norma pública; solo blogs y librerías) | — |

### 2.3 Propina o 10 % de servicio

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Fuera de la base del IVA | En hoteles, bares y restaurantes «debidamente calificados» se consigna la propina del D.S. 1269 (1971): «no será parte de la base imponible del IVA». | CONFIRMADO | [R] art. 19 num. 7 y art. 21 num. 3 |
| En el XML | `<infoFactura><propina>`: obligatorio (`0.00` si no hay) y fuera de `totalConImpuestos`. `importeTotal` = subtotal + ICE + IRBPNR + IVA + propina. Ojo: la ficha lo marca obligatorio, pero el XSD 1.1.0 lo deja `minOccurs="0"`; validar contra el XSD no detecta que falte, así que lo exige el propio sistema. | CONFIRMADO | [F] Anexo 3 y Tabla 21; [XSD-F] |
| Tope | El Facturador del SRI valida que no pase del 10 % del subtotal sin impuestos. El sistema usa el mismo tope. | CONFIRMADO en el Facturador; PROBABLE en el servicio web | [F] Tabla 21 |
| Quién lo cobra | Era para hoteles, bares y restaurantes de lujo, primera y segunda categoría, y se reparte entre los trabajadores (sin dueños ni administradores). | PROBABLE (acuerdo de 2006; no se sabe si sigue vigente) | [DE-06] (05/06/2006) |
| En el sistema | F-136 (decisión del dueño, 25-oct): solo los pedidos en el local (restaurante y reserva). `create_order` lo calcula sobre la suma de las bases sin IVA y lo guarda en el pedido (`orders.service_charge`, dentro del total); la factura lleva ese monto en `propina`, sin recalcularlo; no es venta (pasivo 2.1.17). El porcentaje va de 0 a 10 (hoy 0) y la web lo avisa antes de pedir. | DECIDIDO | `docs/03`, «El 10 % de servicio en el local» |
| ¿El Ojo del Amo puede cobrarlo? | Depende de su calificación turística; el reglamento de alimentos y bebidas de 2018 cambió las categorías. No se halló norma de 2025–2026 que lo aclare. Una carta de lector en Expreso (16/01/2026) habla de una «eliminación» sin respaldo. | DUDOSO | — |

### 2.4 Comprador y consumidor final

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Tope de «consumidor final» | Solo si la transacción **no supera USD 50,00** (50,00 exactos sí) y el cliente no necesita sustentar gastos. Si pasa de ahí, o si el cliente lo pide, se identifica con nombre y RUC, cédula o pasaporte. | CONFIRMADO | [R] art. 19 num. 1 (D.E. 586, 10/11/2022); [F] §9.10; [PRI-CF] (2022) |
| ¿Contra qué valor? | La norma dice «transacción» y el Facturador del SRI dice «valor de la factura». Lo prudente es comparar contra `importeTotal`, propina incluida. | DUDOSO (interpretación) | — |
| Tipos de identificación | 04 RUC, 05 cédula, 06 pasaporte, **07 consumidor final con `9999999999999`**, 08 identificación del exterior. Notas de crédito, notas de débito y retenciones **no** aceptan el 07. | CONFIRMADO | [F] Tabla 6 |
| Consumidor final sin vuelta atrás | Desde el **01/01/2026** una factura a consumidor final **no se anula ni admite nota de crédito**. El SRI puede anularla de oficio en controles con fedatarios. | CONFIRMADO | [R25a] art. 3 (27/06/2025); [R25b] (29/07/2025); [NMS-26a] (04/01/2026) |
| RUC de sociedades | El SRI dice que los RUC de sociedades y de extranjeros sin cédula «no tienen una validación con un algoritmo específico» y que «ningún establecimiento está autorizado a desconocer la validez del RUC». «Identificación no existe» e «identificación incorrecta» son **advertencias**: el comprobante se autoriza igual. | CONFIRMADO | [SRI-FE] (consultada 09/10/2026); [F] §11 |

### 2.5 Formas de pago

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Bloque de pagos | `<pagos><pago>` es obligatorio, con `formaPago`, `total` y, si aplica, `plazo` y `unidadTiempo`. Admite varios pagos (pago dividido). Igual que la propina, el XSD 1.1.0 lo deja opcional: lo exige el sistema. | CONFIRMADO | [F] Anexo 3; [XSD-F] |
| Códigos (Tabla 24) | 01 sin sistema financiero (efectivo); 15 compensación de deudas; 16 tarjeta de débito; 17 dinero electrónico; 18 tarjeta prepago; 19 tarjeta de crédito; 20 otros con sistema financiero (transferencia); 21 endoso de títulos. Ninguno tiene fecha de fin. | CONFIRMADO | [F] Tabla 24 |
| Más de USD 500 | La ley obliga a pagarlo por el sistema financiero, y sin eso el **comprador** no deduce el gasto ni usa el crédito de IVA. El restaurante igual factura con el código real. | CONFIRMADO | [L] art. 103 (Ley R.O. 461, 20/12/2023) |

### 2.6 Emisión, envío, autorización y contingencia

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Cuándo se emite | «En el momento en el que se efectúe el acto». En ventas pactadas por medios electrónicos y pagadas con tarjeta, transferencia o contra entrega, el comprobante se entrega con el bien o por mensaje de datos. | CONFIRMADO | [R] art. 17 a y b |
| Envío en tiempo real | Desde el **01/01/2026** se transmite «en el momento mismo» de generar el comprobante. Se eliminó el margen de 4 días hábiles. La norma **no fija** minutos de tolerancia. La ficha tiene el error 65 «fecha de emisión extemporánea» (comprobante no enviado a tiempo), pero tampoco dice cuánto margen da: se observa en las pruebas de `celcer`. | CONFIRMADO | [R25a] (27/06/2025); [R25b] (29/07/2025); [R24b] (30/10/2024); [B072] (30/12/2025); [ED-26] (05/01/2026) |
| Autorización | Es asíncrona: el SRI puede tardar hasta **24 h** después de «RECIBIDA». Ante el error **70** («clave en procesamiento») no se reenvía ni se genera otra clave. | CONFIRMADO | [F] §5.12, §7.4–7.5 y §11 |
| Rechazos | Si sale devuelto o no autorizado, se corrige y se reenvía en **24 h** con la **misma clave de acceso y el mismo secuencial**, y se avisa al receptor. | CONFIRMADO | [R18] art. 9; [F] §5.10 |
| Clave = autorización | En el esquema offline la clave de acceso es el número de autorización. Lo emitido en producción «cuenta con el requisito de autorización, sin perjuicio de su posterior transmisión». | CONFIRMADO | [R18] art. 4; [F] §5.9 |
| Contingencia | Las claves de contingencia desaparecieron en 2015: el tipo de emisión es siempre `1` (normal). Por fuerza mayor se pueden usar facturas **preimpresas** de un talonario autorizado, hasta el **1 %** de los comprobantes del año anterior. Notas de crédito y retenciones, solo electrónicas. | CONFIRMADO | [F] Tabla 2 e historial (v2.0, 05/08/2015); [R18] art. 8 reformado, que citan los considerandos de [R24a] (06/06/2024) |
| Tope del 5 % | Durante la emergencia eléctrica (MEM-MEM-2024-0027-AM) ese tope sube al 5 %. No se sabe si la emergencia sigue vigente: no se halló un acto que la dé por terminada (búsqueda del 09/10/2026). | DUDOSO | [R24b] transitoria |
| Si el que falla es el SRI | No se halló norma ni comunicado que exima de multa la transmisión tardía por caída del SRI. | DUDOSO (vacío normativo) | — |
| Mantenimientos | El SRI programa cortes de casi un día entero, en sábado: el 05/09/2026 (02:00–23:00), con la facturación electrónica de producción y de certificación y sus servicios web; y el 03/10/2026 (05:00–21:00), con los «servicios de facturación electrónica». | CONFIRMADO (2 cortes, 2 medios) | [MERC-MANT] (03/09/2026); [PRI-MANT] (03/10/2026) |

### 2.7 Anulación y notas de crédito

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Cómo se anula | Comprobantes de venta: en línea (portal del SRI o Facturador SRI, si se emitieron ahí) o con nota de crédito. Retenciones y documentos complementarios: solo en línea. | CONFIRMADO | [R25a] art. 2 |
| Plazo en línea | Hasta el **día 7 del mes siguiente** (o el siguiente día hábil). Después, solo con nota de crédito. Rige para comprobantes desde el 01/08/2025, también los físicos. | CONFIRMADO | [R25a] art. 3; [R25b] |
| Facturas | Se anulan sin aceptación del receptor: al confirmar la solicitud, la anulación se ejecuta sin otro paso. El estado «PENDIENTE DE ANULAR» (que conserva la validez) es de los comprobantes que esperan la aceptación del receptor. La solicitud pide tipo, fecha de autorización, clave de acceso, identificación y correo del receptor. | CONFIRMADO | [G-ANUL] §1.2.1 (mar-2025) |
| Notas de crédito, de débito y retenciones | Su anulación necesita que el receptor la acepte en **5 días hábiles**; si no responde, siguen válidas (salvo pasaporte, identificación del exterior o fallecidos). | CONFIRMADO | [R25a] art. 4; [R25b] |
| Cuándo cabe nota de crédito | Solo en los casos del Reglamento: anular operaciones, devoluciones y descuentos. La Res. 25-17 quitó el límite de 12 meses. | CONFIRMADO | [R25b] art. 1 c; [R] art. 15 |
| Muchas anulaciones | Más de 1.000 comprobantes en un mes se anulan por trámite. | CONFIRMADO | [R25a] disp. gral. 4.ª |
| Aviso | El emisor avisa al receptor de cada cambio de estado. | CONFIRMADO | [R25a] reformatoria 1.ª |
| Corregir la forma de pago (D100, 3-nov-2026) | Ningún documento del SRI «cambia» una factura autorizada: se anula y se emite otra. Antes de autorizarse (por enviar, devuelta o no autorizada) se rectifica la misma y se transmite con la misma clave y el mismo secuencial. Autorizada con datos: nota de crédito por el total (anula la operación) y factura nueva con la forma correcta; la anulación en línea también vale hasta el día 7 del mes siguiente, pero se hace en el portal y el sistema no la registra. Autorizada a consumidor final: ni anulación ni nota de crédito; se corrige solo lo de adentro. | CONFIRMADO (leído el 03/11/2026) | [R18] art. 9; [F] §5.10; [R] art. 15; [R25a] arts. 1 a 3; [R25b] |

### 2.8 Entrega, RIDE y conservación

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Entrega válida | Solo cuenta como entregado si se envían **el XML y el RIDE** al correo del comprador, o si ambos quedan en un portal. Si falta uno, **no se entregó**. El RIDE impreso sirve si no hay correo, si no se identificó al comprador o si el cliente lo pide. | CONFIRMADO | [R18] art. 6 |
| Consentimiento del consumidor | Hace falta para emitir y entregar en electrónico, y hay que decirle cómo acceder. Es un consentimiento tributario, distinto del de la LOPDP. La obligación de emitir y transmitir existe aunque el cliente no pida factura. | CONFIRMADO | [R18] art. 5 (reformado por [R25a]) |
| RIDE | Tiene la misma validez que el XML. El código de barras es opcional; la fecha y hora de autorización no son obligatorias; se pueden mostrar solo los subtotales con valor y añadir datos. | CONFIRMADO | [F] §9.19–9.20 y Anexo 2; [R18] art. 6 |
| Conservación | Comprobantes, complementarios y retenciones se guardan **mínimo 7 años**; si son electrónicos, el archivo electrónico. Los anulados también. Lo emitido en el ambiente de pruebas no es un comprobante: desde D101 se guarda lo que el contacto de un pedido (90 días por omisión) y la limpieza diaria lo borra con sus archivos. | CONFIRMADO | [R] art. 41 (reformado por el D.E. 99, R.O. 467, 29/12/2023) y art. 50; [R18] art. 11 |

### 2.9 Sanciones

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Rango | No entregar o no transmitir comprobantes: de 1 a 30 RBU. | CONFIRMADO | [L] art. innumerado tras el 103 (Ley R.O. 461, 20/12/2023) |
| Por tipo de contribuyente (no entregar / no transmitir, RBU por infracción) | Sociedad con fines de lucro o persona natural obligada a llevar contabilidad **7 / 10**; persona natural no obligada o sociedad sin fines de lucro **4 / 5**; negocio popular o no inscrito en el RUC **1 / 1**; contribuyente especial 10 / 15; gran contribuyente o gran patrimonio 20 / 30. | CONFIRMADO | [R24a] art. 2 (06/06/2024) |
| Qué cuenta como «no transmitido» | Lo enviado fuera de plazo, lo que no pasó las validaciones y lo que **no tiene los mismos valores de la venta real**. No se sanciona si se cumplen las tres: a tiempo, validado y con los mismos datos. | CONFIRMADO | [R24a] art. 1 |
| RBU 2026 | **USD 482.** 7 RBU = USD 3.374; 10 RBU = USD 4.820. | CONFIRMADO | Acuerdo Ministerial MDT-2025-195 (15/12/2025), según [EXP-SBU]; [ED-SBU] (15/12/2025); [EU-SBU] (sin fecha exacta) |
| Clausura | Existe la clausura de 7 días por no entregar comprobantes (10 si reincide); en comercio electrónico se aplica bloqueando la web. Ya no es automática. | CONFIRMADO la clausura; PROBABLE que no sea automática | [R24a] considerandos; [PRI-MUL] (dic-2023) |

### 2.10 Autorización, establecimiento y punto de emisión

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Autorización de emisión | El SRI autoriza **de oficio** a todos los obligados. Se comprueba en SRI en Línea → Facturación electrónica → «Consulta de emisores autorizados», o en el buzón del contribuyente. | CONFIRMADO | [SRI-FE] (consultada 09/10/2026); [G-AUT] (25/04/2020) |
| Ambiente de pruebas | Su solicitud es **obligatoria**, se hace una vez por ambiente y es gratis. Lo emitido en pruebas no tiene valor tributario. No hay duración mínima de pruebas. | CONFIRMADO | [F] §4.3; [R18] art. 3; [GOB-PRU] (10/03/2022) |
| Requisitos | RUC activo, al día en obligaciones y **convenio de débito** registrado (Res. NAC-DGERCGC18-00000108, R.O. 202, 1.er Supl., 16/03/2018). | CONFIRMADO | [F] §4.3, nota 1 |
| Solicitud manual | SRI en Línea → Facturación electrónica → Pruebas o Producción → Autorización → «Solicitud de emisión». Da al momento un PDF de aprobación o de rechazo con el motivo. | PROBABLE (guía de 2020, aún enlazada) | [G-AUT] |
| Producción | La autorización tiene vigencia indefinida. | CONFIRMADO | [R18] art. 3 b; [GOB-PROD] (10/03/2022) |
| Numeración | 15 dígitos: establecimiento (3) «conforme consta en el RUC», punto de emisión (3) «asignado por el contribuyente» y secuencial (9). Puede haber varios puntos por establecimiento. | CONFIRMADO | [R] arts. 18 num. 5 y 26 |
| Puntos exclusivos | Los emisores electrónicos asignan puntos de emisión exclusivos para esa modalidad. | CONFIRMADO (texto de 2018; no se halló reforma) | [R18] art. 3 |
| Sin trámite | El punto de emisión no se registra en el SRI: el SRI valida que el RUC y el **establecimiento** estén activos (error 56). | PROBABLE (deducción; algunos blogs dicen lo contrario) | [R] art. 18; [F] §11; [M-FSRI] §4.3 |
| Secuencial | Único y sin duplicados por tipo de comprobante y punto de emisión (error 45). | CONFIRMADO | [F] §9.18 y §11 |
| Vender por la web | No exige abrir otro establecimiento si se despacha desde el mismo local; si se despacha desde otra dirección, esa sí sería otro establecimiento. | PROBABLE (no se halló norma que lo exija) | — |

**En el sistema (D130, 5-nov-2026).** El código del punto de emisión y sus
secuenciales deciden el número de cada comprobante, y un número repetido o
fuera de orden lo rechaza el SRI (error 45). Después de la primera factura de
un punto ya no cambian (F-311, D77); antes, desde D130, fijarlos o cambiarlos
en Configuración → Facturación pide la reautenticación fuerte (la contraseña y
el código de la app autenticadora de hace menos de 5 minutos) y un motivo,
cuando la cuenta tiene app autenticadora, como el régimen o la categoría de
IVA; el motivo queda en la bitácora (`save_sri_emission_point` v3, migración
`20261105140000`).

### 2.11 Firma electrónica

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Quién firma | Los comprobantes van «firmados electrónicamente, únicamente por el emisor», que responde por la vigencia de su certificado. | CONFIRMADO | [R18] art. 4 |
| RUC en el certificado | La firma debe ser un certificado «obtenido con RUC». El validador rechaza con «No existe el RUC en el certificado digital». | CONFIRMADO | [G-AUT]; [F] preguntas frecuentes |
| Formato técnico | XAdES-BES 1.3.2, envuelta (*enveloped*), UTF-8, **RSA-SHA1** con digest **SHA1**, clave RSA de 2048 bits en archivo PKCS#12 (`.p12`). El ejemplo oficial usa C14N inclusiva. | CONFIRMADO | [F] §6.1–6.8 y Anexo 14 |
| ¿SHA-256? | Solo un paquete npm dice que el SRI lo acepta; la ficha sigue en SHA1. | DUDOSO: usar SHA1 | npm `@betalyx/facturacion-ec` (consultado 09/10/2026) |
| ¿C14N exclusiva? | Una librería de Python dice usarla «según requisitos del SRI»; el ejemplo oficial usa la inclusiva. | DUDOSO: usar la inclusiva | [PYPI] (sin fecha) |
| Persona natural o sociedad | Persona natural con RUC: certificado de persona natural con su RUC. Sociedad: el del representante legal o uno de «miembro de empresa». | PROBABLE | [GOB-ICERT] (sin fecha) |
| Certificados de 7 días | Sin RUC, no sirven para facturar. | DUDOSO (lo dice un revendedor) | [FIRMAR] (16/09/2026) |
| Token o archivo | Un servidor en la nube necesita el certificado en **archivo `.p12`**; un token USB no sirve. | Inferencia propia | [F] §6.8 |

### 2.12 Proveedores de software (Res. NAC-DGERCGC26-00000027)

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Campo «RUC Proveedor» | Quien use un sistema de facturación **de terceros** pone `<campoAdicional nombre="RUC Proveedor">` en `<infoAdicional>` (alfanumérico, hasta 300). Obligatorio a los **60 días calendario** de la publicación. Se escribe `campoAdicional` en minúscula, como en el XSD (la tabla del anexo lo pone con mayúscula). | CONFIRMADO | [F] Anexo 26, p. 135; [XSD-F] (feb-2022) |
| Publicación y plazo | Firmada el 27/07/2026 y publicada el 28/07/2026; el número (RO 335, 5.º Suplemento) solo lo da [BURO]. Los 60 días son **calendario** (lo dice la ficha; El Mercurio dice «hábiles», sin respaldo): el campo es exigible desde el 26/09/2026 para quien usa un sistema de terceros. | Fecha CONFIRMADA (Moore, Buró y prensa del 28/07); n.º de RO PROBABLE (una fuente); el texto del RO no se leyó; la fecha del plazo es cálculo propio | [F] Anexo 26; [BURO] (28/07/2026); [BC] (29/07/2026); [MOORE] (sep-2026); [PRI-PROV] (28/07/2026); [MERC-PROV] (28/07/2026) |
| Registro de proveedores | Se registran quienes desarrollan (CIIU **J62021002**) o revenden (CIIU **J62021003**) sistemas de facturación **para comercializarlos**, con un **establecimiento exclusivo** en su RUC. El SRI publica la lista cada mes desde octubre de 2026. | CONFIRMADO | [MOORE]; [NMS-26c] (03/08/2026); [VIS-PROV] (30/07/2026); [BURO] |
| Uso propio | Quien usa el sistema solo para sus operaciones no se registra como proveedor. Pero Moore pone a los sistemas «para uso interno» entre los aspectos pendientes de aclaración. | PROBABLE | [MOORE]; [AVL]; [BC]; [CYP] |
| Qué va en «RUC Proveedor» con sistema propio | AVL lo considera indefinido y sugiere que «lo razonable sería el propio» RUC. | DUDOSO | [AVL] (jul–ago 2026) |
| Plazo de los proveedores | 30 días: 27/08/2026 si son calendario, o el 09/09/2026 si son hábiles (descontando el feriado del lunes 10/08/2026). | DUDOSO (las fuentes no coinciden) | [BC]; [NMS-26c]; [VIS-PROV] |
| Cómo se registra | En persona, en una agencia del SRI, con cédula y planilla de servicios básicos (las sociedades, además, el nombramiento). | PROBABLE (un solo blog) | [COBRA] (26/08/2026) |
| Sanción específica | Las fuentes no la mencionan; aplicaría la contravención general del Código Tributario (USD 30 a 1.500). | DUDOSO (inferencia) | [R24a] considerandos |

### 2.13 Datos personales (LOPDP)

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Base legal | Facturar es cumplir una obligación legal (LOPDP art. 7 num. 2): no necesita consentimiento LOPDP. | CONFIRMADO | [SPDP-24] (2024) |
| Plazo | No guardar datos más de lo necesario; el responsable fija los plazos de supresión. Para facturas, la norma tributaria fija 7 años (2.8). | PROBABLE | [CC] (sin fecha) |
| Transferencia internacional | Res. SPDP-SPD-2026-0004-R (R.O. 225, 3.er Supl., 13/02/2026): si el país de destino no tiene nivel adecuado declarado, hacen falta garantías como las cláusulas tipo. No se halló la lista de países adecuados. | PROBABLE el contenido; CONFIRMADA la publicación | [NMS-26b] (02/02/2026); [LEX-SPDP] (13/02/2026) |

**Nota propia (28-oct): los datos del comprador por su cédula al cobrar.** Traer el nombre, el correo y la dirección de la última factura de un comprador (`billing_buyer_lookup`) es la misma finalidad con que se recogieron, facturar a esa persona, y no un uso nuevo. Lo hace solo quien cobra, solo con la cédula o el RUC exactos (sin búsquedas parciales que permitan listar compradores) y solo de ventas cobradas del mismo negocio. Hasta el 30-oct no reusaba la factura de un pedido anonimizado (desde que la conservación le retiraba el contacto, la factura se guardaba solo por la obligación tributaria). Desde D64 (respuesta del dueño del 30-oct a la pregunta 8, migración `20261029240000`) la reusa **mientras se conserva por la obligación tributaria** (`billing_retention_years`, 7 años), aunque la conservación ya le haya retirado el contacto al pedido: los 90 días son del contacto (teléfono, dirección de entrega, notas, alergias, captura), no de la factura; y no reusa la de más de ese plazo aunque la conservación todavía no la haya borrado. Si esa identificación no facturó en el negocio, trae el nombre y el correo de la cuenta de cliente que la tiene, que la web ya usa para llenar sus facturas. Busca en todas las sucursales del negocio, aunque la cajera no vea esos pedidos por la RLS: el dueño lo confirmó el 30-oct. Cada consulta queda en la bitácora con el origen (factura o cuenta) y la identificación enmascarada (sus 3 últimos dígitos). Que reusar la factura o la cuenta en la caja sea la misma finalidad, y no un uso nuevo, es una decisión de diseño, no una regla de la fuente: conviene que el abogado la confirme y que la política v2 lo diga (TC-11 de `docs/48`).

### 2.14 Facturador SRI (respaldo)

| Tema | Regla | Estado | Fuente (fecha) |
|---|---|---|---|
| Facturador SRI en línea | Gratis y sin límite de comprobantes: genera, firma, envía, notifica por correo y anula. No lo pueden usar los grandes contribuyentes. Pide firma en archivo y autorización en producción. Sus puntos de emisión se crean dentro de la aplicación y deben ser distintos de los físicos. | CONFIRMADO | [SRI-FS]; [SRI-FE]; [M-FSRI] |
| Facturador de escritorio | Se puede descargar hasta el **31/12/2026**; lo reemplaza el Facturador en línea. | CONFIRMADO | [SRI-FE] |
| Si el SRI se cae | El Facturador SRI usa los mismos servidores, así que también se cae. | PROBABLE (deducción y blogs) | [BLOG-SRI] (2025–2026) |

---

### 2.15 Cuándo se factura una reserva (R4, 21-oct)

El dueño decidió que el anticipo de una reserva no se factura: se factura
una sola vez, por el total, cuando la cuenta de la reserva está terminada.
La investigación (`docs/investigacion/sri/devoluciones-y-anticipos.md` §4)
concluye que **es legal con condiciones**:

- Comer en el local es un servicio. La LRTI (art. 61) deja elegir facturar
  un servicio **al prestarlo**, si el local lo hace siempre y lo deja
  escrito (absolución de 2016).
- Una sola factura al consumir, por el total, con la fecha y la tarifa de
  ese día.
- El anticipo es un pasivo («anticipos de clientes») hasta entonces.
- Domicilio y retiro son dudosos: se siguen facturando al cobrar.

En el sistema (migración `20261016049800`):
- `orders_auto_invoice` v3 no factura una reserva al cobrarla: la factura
  cuando pasa a «entregado». Si se cancela antes, no queda factura que
  anular, y la devolución va en dos pasos (P4b).
- En los libros, `acct_order_target` v2 deja el anticipo en «Anticipos de
  clientes» (`customer_advances`, cuenta 2.1.16) hasta la entrega. Ese día
  el motor deja la diferencia: el anticipo pasa a ventas e IVA, con la fecha
  de la factura (`docs/36` §5).

**Falta que el contador lo confirme y que la política quede escrita** (fila
2 de su lista).

## 3. Cómo funciona técnicamente

### 3.1 Quién hace qué

| Pieza | Qué hace | Por qué ahí |
|---|---|---|
| Postgres: `prepare_invoice(order_id)` | Revisa que el pedido esté pagado, elige la tarifa de IVA según la fecha, calcula montos, numera sin huecos, arma la clave de acceso y congela al comprador y los totales. | Regla 1 de `docs/21`: dinero, tarifa y numeración se deciden en SQL. |
| Postgres: `orders_auto_invoice` y `sri_dispatch_now` (3.1) | Al confirmarse el cobro (o al reactivar un pedido cobrado), factura la venta (cualquier comprobante) y despierta al firmador con `pg_net`, con el id de esa factura para que vaya primero; si no se puede facturar, deja la «venta cobrada sin comprobante» (`uninvoiced_sales`) con el mensaje de la base. | La petición sale después del commit: si el cobro se deshace, no sale nada, y ninguna llamada HTTP frena la caja. |
| Postgres: `sri_claim_invoices` (3.1) | Reserva cada factura antes de tocarla (`for update skip locked`), por 2 minutos que cada paso renueva; el firmador reserva de una en una. | Dos corridas a la vez (el cobro, el reloj, una persona) no firman ni mandan la misma mientras la reserva esté vigente. |
| Firmador: Edge Function de Supabase (plan B: ruta Node, DR28) | Lee la firma en Vault, arma el XML 1.1.0, lo firma, lo envía al SRI y consulta la autorización. | Es la única pieza que toca el `.p12`. Postgres no puede firmar XAdES. |
| Postgres: `record_invoice_result` | Guarda el estado, la fecha de autorización, los mensajes del SRI y cada intento, con su origen y quién lo pidió; desde 3.1 nunca saca a una factura de «autorizada» y libera su reserva. | Grant solo a `service_role` (regla 2 de `docs/21`). |
| Storage, bucket privado | XML autorizado y RIDE durante 7 años. | Obligación tributaria (2.8). |
| Correo: SMTP por el puerto 465 (TLS desde el inicio) o la API HTTP de Resend (DR25) | Envía el XML y el RIDE juntos. | La entrega solo vale con los dos (2.8). Las Edge Functions tienen bloqueados los puertos 25 y 587 de salida; el 465 no, y es el que usa `_shared/smtp.ts` (corregido el 27-oct: antes decía que SMTP no servía) [SUPA-LIM]. |
| pg_cron | De respaldo cada minuto (3.1): manda lo que quedó en cola y reintenta, como máximo cada 15 minutos. Avisa del vencimiento de la firma. | Ya previsto en H08. |

### 3.2 El flujo, de punta a punta

**Cuándo se emite.** Desde la fila 3.1, **toda venta cobrada** se factura sola cuando se confirma su pago (al cobrar en caja, al verificar una transferencia, o al entregar si se cobra contra entrega), con datos del comprador o a consumidor final; nunca al crearla. Una factura a consumidor final ya no se puede anular (2.4), así que no se emite hasta que la venta es firme. Un pedido con pago `pendiente` no se factura, ni uno cancelado. Reactivar un pedido cobrado (de «cancelada» a «nueva» o «en preparación») también lo factura, o reabre su venta sin comprobante. Hasta F-18 (migración `20261028017000`) la semilla de demostración R37 quedaba fuera; desde entonces un pedido con su marca (`client_ref`) se factura como cualquiera.

- **En el acto.** La factura se numera al final de la transacción del cobro (el trigger diferido `orders_auto_invoice`) y la base despierta al firmador con `pg_net` (`sri_dispatch_now`): la petición sale uno o dos segundos después del commit y lleva el id de la factura, que el firmador reserva antes que el resto de la cola (no espera detrás de un atraso). El reloj (`sri-dispatch`) queda de respaldo cada minuto. Sin la URL y el token en Vault (la pila local) no sale nada y la factura queda en la cola.
- **Antes de cobrar (fila 3.3):** por encima del tope de consumidor final de Configuración → Facturación (50 USD por defecto; 50,00 exactos todavía van a consumidor final), con Facturación encendida, el cobro pide la cédula o el RUC del cliente: `confirm_payment` y `create_order` responden `billing_required`, y la web y el cuadro «Cobrar» del panel no dejan elegir consumidor final. Desde la revisión de P2 la regla es una sola: se compara el importe de la factura (`sri_invoice_amount`: la base y el IVA de cada línea y el envío, la cuenta de `prepare_invoice`, más el servicio en el local desde F-136), no el total del pedido, con el tope de la entidad legal de la sucursal del pedido (`get_charge_rule` para el cuadro de la tarjeta). Las identificaciones de consumidor final (13 y 10 nueves) no valen como cédula ni RUC. El cuadro advierte que una factura a consumidor final ya no se anula y, en una reserva, que se factura al cobrarla (`docs/03`, «Cobrar y revertir»).
- **Los datos del comprador por su cédula (28-oct):** con «Factura con datos», al completar una cédula o un RUC válidos, el cuadro «Cobrar» trae el nombre, el correo y la dirección de la última venta cobrada con factura de ese comprador en el negocio (`billing_buyer_lookup`, migración `20261028019000`) y solo llena lo que la caja no escribió en el cuadro (un campo vacío o el nombre que trae el pedido), con el aviso de revisarlos. Desde D64 (respuesta del dueño del 30-oct) reusa la factura mientras se conserva (7 años), aunque el pedido ya no tenga su contacto, y si esa identificación no facturó aquí, trae el nombre y el correo de su cuenta de cliente. Solo quien cobra, solo la identificación exacta, nunca de otro negocio, con tope por persona y cada consulta en la bitácora con el origen y la identificación enmascarada (`docs/02`, «Los datos de la factura por la cédula, al cobrar»; la nota LOPDP en 2.13).
- **Con factura, el cobro ya no se revierte** (fila 3.4, `has_invoice`): la devolución se hace cancelando el pedido, con su nota de crédito si hay datos del comprador (2.7).
- **Si no se puede facturar** (falta el RUC, el emisor o el punto de emisión, o no hay tarifa de IVA vigente; desde la revisión de P2 el tope se pide al cobrar con el mismo importe de la factura, así que solo llega aquí si la configuración cambió después, por ejemplo al reactivar un pedido), el cobro sigue y la venta queda como **«venta cobrada sin comprobante»** (`uninvoiced_sales`), con el mensaje de la base. No se reintenta sola, porque la fecha de emisión sería otra: se emite a mano (con los datos del comprador, `add_billing_to_order` y `prepare_invoice`) y la fila se resuelve sola. Si el pedido se cancela o se revierte su cobro, también.
- **Quién envía.** El dueño, o quien tiene «Enviar facturas» (`invoices.send`) y **no** cobra ni opera la caja en ninguna sucursal (separación de funciones, `invoice_send_allowed`). Quien cobra en caja nunca envía: el envío del cobro lo hace el sistema.

```mermaid
sequenceDiagram
  autonumber
  participant PE as Pedido
  participant DB as Postgres
  participant FI as Firmador
  participant VA as Vault
  participant RE as SRI Recepcion
  participant AU as SRI Autorizacion
  participant ST as Storage privado
  participant CO as Correo
  PE->>DB: queda pagado o entregado, con datos de factura o a consumidor final
  DB->>DB: prepare_invoice numera, arma la clave de 49 digitos y congela comprador y totales
  DB-->>FI: factura pendiente, en el acto con pg_net o por el job de respaldo de pg_cron
  FI->>DB: sri_claim_invoices reserva la factura de una en una, nadie mas la toma
  FI->>VA: lee el .p12 y su clave, solo con service_role
  FI->>FI: arma el XML 1.1.0, lo valida contra el XSD y lo firma XAdES-BES
  FI->>RE: validarComprobante con el XML firmado en base64
  alt RECIBIDA
    RE-->>FI: RECIBIDA
    FI->>AU: autorizacionComprobante con la clave de acceso, una vez por corrida
    AU-->>FI: AUTORIZADO, NO AUTORIZADO o en proceso
    opt en proceso o sin respuesta
      FI->>DB: vuelve a la cola con espera de 1, 2, 4 u 8 minutos, como mucho 15 (sri_retry_delay)
    end
  else DEVUELTA
    RE-->>FI: DEVUELTA con mensajes de error
  end
  FI->>DB: record_invoice_result con estado, fecha, mensajes y el intento
  opt solo si quedo AUTORIZADO
    FI->>ST: guarda el XML autorizado y el RIDE en PDF
    FI->>CO: envia XML y RIDE al correo del cliente
  end
```

Si queda DEVUELTA, NO AUTORIZADO o sin respuesta, no se genera RIDE ni sale correo: la factura pasa a la cola de la sección 3.8 y el panel lo muestra.

**El correo al cliente (revisado el 29-oct, D77).** Ya autorizada, `sri-invoices` arma el RIDE, lo guarda en Storage y, si la factura tiene el correo del comprador, le manda el XML y el RIDE juntos (2.8). Del cliente solo hace falta ese correo: lo escribe quien cobra en «Factura con datos» o el cliente en la web, y `prepare_invoice` lo copia a la factura solo si el comprador no es consumidor final. **A consumidor final no hay correo**: el intento queda «sin correo del comprador» y el comprobante está en Gerencia → Facturación. El correo sale por lo que el dueño configura una sola vez en Configuración → Integraciones → Correo de salida (su correo por SMTP en el puerto 465, por ejemplo Gmail con una contraseña de aplicación, o un dominio propio en Resend); en la pila local va a Mailpit; en producción, sin nada configurado, la factura se autoriza igual pero el correo no sale y la fila dice «sin proveedor de correo (DR25)». Si Configuración → Facturación tiene la copia al restaurante, el mismo envío la lleva como **copia oculta (BCC)** y el intento dice «enviado · copia al restaurante»; una copia que no es una dirección simple se descarta y el del cliente sale igual (F-175). «Reenviar el correo» rehace el RIDE y lo manda otra vez, con la copia.

### 3.3 Clave de acceso (49 dígitos)

| # | Campo | Dígitos | Valor |
|---|---|---|---|
| 1 | Fecha de emisión | 8 | `ddmmaaaa` |
| 2 | Tipo de comprobante | 2 | 01 factura, 04 nota de crédito (también 03, 05, 06 y 07) |
| 3 | RUC del emisor | 13 | |
| 4 | Ambiente | 1 | 1 pruebas, 2 producción |
| 5 | Serie | 6 | establecimiento (3) + punto de emisión (3) |
| 6 | Secuencial | 9 | con ceros a la izquierda |
| 7 | Código numérico | 8 | lo elige el emisor |
| 8 | Tipo de emisión | 1 | siempre 1 (normal) |
| 9 | Dígito verificador | 1 | módulo 11 |

**CONFIRMADO** [F] §5.2–5.5, Tablas 1 a 4. Suma: 8 + 2 + 13 + 1 + 6 + 9 + 8 + 1 + 1 = 49.

**Dígito verificador (módulo 11).** Se calcula sobre los 48 dígitos anteriores. Los pesos son 2, 3, 4, 5, 6 y 7, de derecha a izquierda y en ciclo. El dígito es 11 menos el residuo de la suma entre 11; si da 11 queda **0** y si da 10 queda **1**. Ejemplo de la ficha: `41261533` da **6**. Se recalcularon las 21 claves de 49 dígitos que trae la ficha v2.34 (sin contar una de ceros): 19 cuadran y 2 traen el dígito mal. Son la factura del Anexo 3 (`0403201301176815353000110015010000000081234567816`: da 0, no 6; se repite más adelante en la ficha) y la respuesta «RECHAZADA» de ejemplo del §8 (`2111202401176001321000110010010000011171234567810`: da 5, no 0). Por eso **no se copian los ejemplos de la ficha como datos de prueba sin revisarlos**.

Gemela en TypeScript (para las pruebas y para mostrar en el panel):

```ts
function digitoVerificadorMod11(digitos: string): number {
  const pesos = [2, 3, 4, 5, 6, 7];
  let suma = 0;
  [...digitos].reverse().forEach((d, i) => { suma += Number(d) * pesos[i % 6]; });
  const r = 11 - (suma % 11);
  return r === 11 ? 0 : r === 10 ? 1 : r;
}
```

Boceto en SQL (la versión que manda; valida antes de castear, como pide `CLAUDE.md`):

```sql
create or replace function public.sri_access_key_check_digit(p_digits text)
returns smallint
language plpgsql immutable
set search_path = ''
as $$
declare
  v_sum int := 0;
  v_weight int := 2;
  v_rest int;
begin
  if p_digits is null or p_digits !~ '^[0-9]{1,48}$' then
    raise exception 'sri_access_key_check_digit: se esperaban de 1 a 48 dígitos';
  end if;
  for i in reverse length(p_digits)..1 loop
    v_sum := v_sum + substr(p_digits, i, 1)::int * v_weight;
    v_weight := case when v_weight = 7 then 2 else v_weight + 1 end;
  end loop;
  v_rest := 11 - (v_sum % 11);
  return case v_rest when 11 then 0 when 10 then 1 else v_rest end;
end $$;
```

Reglas de la clave en el sistema:

- La clave y el secuencial se asignan **una sola vez**, en Postgres y en la misma transacción que crea la factura. Un reintento **nunca** genera clave nueva (errores 43 «clave ya registrada», 45 «secuencial ya registrado», 58 «la clave no coincide con el comprobante» y 80 «clave mal formada»; [F] §11).
- El código numérico de 8 dígitos lo genera Postgres al azar al preparar la factura.
- La fecha de emisión forma parte de la clave, así que al corregir un rechazo no se cambia (si cambiara, saldría el error 58). Esto es inferencia propia a partir de la estructura de la clave.
- `ruc_mod11_ok` no sirve para esto: es otro algoritmo (`docs/21`, H25).

### 3.4 Ambientes y servicios web

| Servicio | Pruebas (`ambiente` 1) | Producción (`ambiente` 2) |
|---|---|---|
| Recepción | `https://celcer.sri.gob.ec/comprobantes-electronicos-ws/RecepcionComprobantesOffline?wsdl` | `https://cel.sri.gob.ec/comprobantes-electronicos-ws/RecepcionComprobantesOffline?wsdl` |
| Autorización | `https://celcer.sri.gob.ec/comprobantes-electronicos-ws/AutorizacionComprobantesOffline?wsdl` | `https://cel.sri.gob.ec/comprobantes-electronicos-ws/AutorizacionComprobantesOffline?wsdl` |
| Consulta de validez (desde la v2.31) | `https://celcer.sri.gob.ec/comprobantes-electronicos-ws/ConsultaComprobante?wsdl` | `https://cel.sri.gob.ec/comprobantes-electronicos-ws/ConsultaComprobante?wsdl` |

**CONFIRMADO** [F] §7.2 y §8.2. Los WSDL de pruebas se consultaron en vivo el 2026-10-09:

- **Recepción:** espacio de nombres `http://ec.gob.sri.ws.recepcion`, operación `validarComprobante`, con el hijo `xml` de tipo `xs:base64Binary`: el XML firmado va en base64. Responde `RECIBIDA` (sin mensajes) o `DEVUELTA` (con `identificador`, `mensaje`, `informacionAdicional` y `tipo` ERROR o ADVERTENCIA). CONFIRMADO.
- **Autorización:** espacio de nombres `http://ec.gob.sri.ws.autorizacion`, operación `autorizacionComprobante(claveAccesoComprobante)`. Responde `estado` (`AUTORIZADO` o `NO AUTORIZADO`), `numeroAutorizacion` (en offline es la misma clave), `fechaAutorizacion`, `ambiente`, el XML autorizado dentro de un CDATA y `mensajes`. CONFIRMADO.
- El ejemplo de «no autorizado» de la ficha muestra `RECHAZADO`, que no coincide con su propia tabla: el código acepta los dos valores (DUDOSO cuál sale hoy).
- Si se consulta demasiado pronto, la respuesta puede venir en proceso (PPR) o, quizá, sin autorizaciones (DUDOSO): se espera un tiempo parametrizable antes de volver a consultar, como recomienda [F] §7.4; que la espera crezca en cada intento es decisión propia.
- **Consulta de validez:** espacio de nombres `http://ec.gob.sri.ws.consultas`, operación `consultarEstadoAutorizacionComprobante(claveAcceso)`. Devuelve `AUTORIZADO`, `NO AUTORIZADO`, `PENDIENTE DE ANULAR` o `ANULADO`. Sirve para saber si una factura fue anulada en el portal del SRI. CONFIRMADO.

Sobres SOAP armados a partir de los WSDL y del ejemplo de [F] §8.2.3. **PROBABLE: no se han probado todavía contra el SRI.**

```xml
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ec="http://ec.gob.sri.ws.recepcion">
  <soapenv:Header/><soapenv:Body>
    <ec:validarComprobante><xml>BASE64_DEL_XML_FIRMADO</xml></ec:validarComprobante>
  </soapenv:Body></soapenv:Envelope>

<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ec="http://ec.gob.sri.ws.autorizacion">
  <soapenv:Header/><soapenv:Body>
    <ec:autorizacionComprobante><claveAccesoComprobante>CLAVE_DE_49_DIGITOS</claveAccesoComprobante></ec:autorizacionComprobante>
  </soapenv:Body></soapenv:Envelope>
```

Límites y cuidados (CONFIRMADO, [F]):

- Un comprobante pesa como máximo **320 KB** (error 26).
- No se fija en el código el certificado TLS del SRI, porque puede cambiar sin aviso (§7.1.4).
- En pruebas siempre llega la advertencia 60 («ambiente de pruebas»), y se puede usar como comprador «PRUEBAS SERVICIO DE RENTAS INTERNAS» (§5.6).
- El `&` se escribe `&amp;`; si no, el XML sale «mal estructurado».
- El SRI valida en este orden: XML (tamaño, esquema activo, bien formado), emisor (RUC y establecimiento activos, autorización), unicidad (clave y secuencial únicos, clave bien formada), firma (cadena de confianza y OCSP), verificaciones adicionales (fecha de emisión, identificación del receptor, documentos de sustento) y diferencias de cálculo.

**El SRI de pruebas desde la PC del autor (22-oct).** En la pila local y la CI, `sri-invoices` manda todo al SRI simulado. Para probar con el SRI de pruebas de verdad sin publicar, `functions serve` se arranca con un archivo de variables fuera del repositorio que trae `SRI_REAL_TEST_FROM_LOCAL=1`. Así el ambiente 1 va a `celcer` y el 2 sigue yendo al simulado: el SRI de producción nunca recibe nada desde local (`sriBaseUrl`, probada en `sri-xml.test.ts`). Fuera de la pila local la variable no cambia nada. El correo sigue cayendo en Mailpit. Cuidados:

- Usar una serie distinta de la 001-001 de la entidad de pruebas de producción, porque el SRI rechaza un secuencial repetido.
- La firma que se cargue en la base local se borra al terminar.

### 3.5 El XML que se arma: factura 1.1.0

El SRI publica XSD de factura 1.0.0, 1.1.0, 2.0.0 y 2.1.0, y de nota de crédito 1.0.0 y 1.1.0, todos de feb-2022 [XSD-F] [XSD-NC]. La **1.1.0** permite 6 decimales en `cantidad` y `precioUnitario`; la 2.0.0 agrega rubros de terceros y la factura sustitutiva de guía de remisión, y la 2.1.0 les suma los 6 decimales; el restaurante no usa nada de eso (el bloque de retenciones ya está en la 1.1.0). Una versión retirada da el error 36. **Recomendación: factura 1.1.0 y nota de crédito 1.1.0** (que existan está CONFIRMADO; la elección es propia).

Campos de la factura que usa el restaurante ([F] Anexos 3 y 14, y el XSD; entre corchetes, los opcionales):

- `<factura id="comprobante" version="1.1.0">`. La firma apunta a `id="comprobante"`. El XSD oficial usa `id` en minúscula; el README de `ec-sri-invoice-signer` escribe `Id` en sus ejemplos, pero su código no revisa el atributo (apunta siempre a `#comprobante`), así que se usa `id`, como en el XSD.
- **infoTributaria:** `ambiente`, `tipoEmision` (1), `razonSocial`, [`nombreComercial`], `ruc`, `claveAcceso`, `codDoc` (01), `estab`, `ptoEmi`, `secuencial`, `dirMatriz`, [`agenteRetencion`], [`contribuyenteRimpe`].
- **infoFactura:** `fechaEmision` (`dd/mm/aaaa`), [`dirEstablecimiento`], [`contribuyenteEspecial`], [`obligadoContabilidad`], `tipoIdentificacionComprador`, `razonSocialComprador`, `identificacionComprador`, [`direccionComprador`], `totalSinImpuestos`, `totalDescuento`, `totalConImpuestos`, **`propina`**, `importeTotal`, [`moneda` = DOLAR], `pagos`.
- **detalles/detalle:** `codigoPrincipal` (hasta 25), `descripcion` (hasta 300), `cantidad`, `precioUnitario`, `descuento`, `precioTotalSinImpuesto` e `impuestos/impuesto` (`codigo`, `codigoPorcentaje`, `tarifa`, `baseImponible`, `valor`).
- **infoAdicional:** hasta 15 `campoAdicional`. Recomendación propia: no meter teléfono ni datos personales de más.
- **Firma** `ds:Signature` dentro de la raíz, después de `infoAdicional`. El XSD la marca opcional, pero sin ella el comprobante no vale.

La **nota de crédito 1.1.0** (`codDoc` 04) agrega `codDocModificado` (01), `numDocModificado` (patrón `000-000-000000000`), `fechaEmisionDocSustento`, `valorModificacion` y `motivo` ([XSD-NC], CONFIRMADO). Siempre identifica al comprador: **no hay nota de crédito sobre una factura a consumidor final** (2.4).

### 3.6 La firma por dentro

CONFIRMADO salvo donde se indica, según [F] §6 y Anexo 14:

- `ds:SignedInfo` con **3 referencias**: a las `SignedProperties` (con `Type="http://uri.etsi.org/01903#SignedProperties"`), al `KeyInfo` del certificado y a `#comprobante` con la transformación `enveloped-signature`.
- `ds:KeyInfo` con el `X509Certificate` en base64 y el `RSAKeyValue`. El certificado también va firmado, para que no se pueda cambiar.
- `etsi:SignedProperties` con `SigningTime` con zona horaria (por ejemplo `-05:00`), `SigningCertificate` (digest SHA1 e `IssuerSerial` con el número de serie en **decimal**) y `DataObjectFormat` con `MimeType` `text/xml`.
- Errores típicos: firmar el archivo entero en vez del nodo `comprobante`; firmar con la hora mal (el SRI se sincroniza con `south-america.pool.ntp.org`); un certificado sin RUC; y tocar el XML después de firmarlo. Que darle formato rompa la firma es inferencia propia.
- **Qué certificado firma (CONFIRMADO en la prueba real del 20-oct).** Un `.p12` de Ecuador trae varios certificados: el de firmar y los de la entidad que la emite (a veces también uno de cifrado con su propia llave). `ec-sri-invoice-signer` toma el primer certificado y la primera llave del archivo, y la primera factura de pruebas volvió **NO AUTORIZADA, error 39 «FIRMA INVALIDA: el certificado utilizado, no es del tipo firma digital»**. Desde entonces, `supabase/functions/_shared/p12.ts` elige la llave cuyo certificado sirve para firmar (no de autoridad, con firma digital o no repudio, y de esa misma llave) y le pasa a la librería una copia del `.p12` con ese certificado primero. Lo usan `sri-invoices` al firmar y `sri-certificate` para el resumen que se guarda; lo prueba `tests/unit/sri-firma-p12.test.ts`, que reproduce el error con un `.p12` hecho en la prueba.

### 3.7 Estados de una factura

```mermaid
stateDiagram-v2
  [*] --> pendiente: prepare_invoice numera y arma la clave
  pendiente --> firmada: el firmador arma y firma el XML
  firmada --> firmada: sin respuesta del SRI, reintento con la misma clave
  firmada --> recibida: RECIBIDA
  firmada --> devuelta: DEVUELTA con errores
  recibida --> autorizada: AUTORIZADO
  recibida --> no_autorizada: NO AUTORIZADO o RECHAZADO
  devuelta --> firmada: el admin corrige y se vuelve a firmar con la misma clave
  devuelta --> pendiente: D100, se corrige la forma de pago y vuelve a la cola con la misma clave
  no_autorizada --> pendiente: D100, igual
  pendiente --> pendiente: D100, la forma de pago se corrige antes de salir
  autorizada --> autorizada: D100, queda sin pedido; factura nueva y nota de credito por el total
  no_autorizada --> firmada: el admin corrige y se vuelve a firmar con la misma clave
  autorizada --> anulada: el emisor la anula en el portal del SRI hasta el dia 7, nunca si es consumidor final; el sistema todavia no lo registra (F-445)
  devuelta --> reemplazada: reissue_invoice emite otra con el siguiente secuencial (F-166)
  no_autorizada --> reemplazada: reissue_invoice emite otra con el siguiente secuencial (F-166)
  autorizada --> [*]
  anulada --> [*]
  reemplazada --> [*]
```

Cada factura guarda también sus intentos (hora, servicio llamado, respuesta), `attempts` y `next_attempt_at`. Esa bitácora es la evidencia de que se transmitió a tiempo si algún día hay una sanción (2.9).

### 3.8 Reintentos y contingencia

| Situación | Qué hace el sistema | Fuente |
|---|---|---|
| Recepción no responde o hay corte de red | Cada llamada al SRI tiene **tiempo límite de 20 s** (`SRI_TIMEOUT_MS`): pasado, se corta y el intento queda como un corte («El SRI no respondió en 20 s»). Queda en `firmada`; pg_cron reintenta **el mismo XML firmado** con espera creciente: 1, 2, 4, 8 y, desde 3.1, **como máximo 15 minutos** (antes, 6 horas). Tras un corte la tanda se para (las demás chocarían con lo mismo) y «enviar todo lo pendiente» responde `stalled: true`. Botón «Reintentar» en el panel. | [F] §7.4 |
| Dos procesos a la vez (el envío del cobro, el reloj, una persona) | Cada factura se reserva en la base justo antes de tocarla, de una en una (`sri_claim_invoices`, `for update skip locked`): mientras la reserva esté vigente nadie más la firma ni la manda. La reserva dura 2 minutos y cada paso la renueva; como cada llamada al SRI corta a los 20 s, un paso siempre cabe. Si la corrida muere a mitad, la factura vuelve a la cola cuando vence la reserva. Antes de firmar se vuelve a mirar el estado: una autorizada o anulada nunca se firma ni se manda otra vez. Si una persona pide enviar una que otro proceso tiene, la respuesta es «se está enviando»; si la base no pudo reservar, «No se pudo reservar la factura». Una respuesta tardía no saca a una factura de «autorizada» (`record_invoice_result` monotónica). | Decisión propia (3.1, D44; revisión de 3.1) |
| Tope de CPU de la Edge Function (2 s por petición) | Medido el 20-oct con una llave RSA de 2048 bits: firmar cuesta ~61 ms de CPU, armar el RIDE ~12 ms, y rearmar el `.p12` (`_shared/p12.ts`) ~39 ms. El `.p12` se rearma **una vez por corrida** y no en cada factura, y ninguna llamada procesa más de **5 facturas** (`QUEUE_BATCH`, también cada llamada de «enviar todo lo pendiente»): ~0,4 s de CPU por corrida, con margen para varias a la vez en el mismo worker. Si aun así el runtime corta una corrida, sus facturas vuelven a la cola cuando vence la reserva. | Decisión propia (revisión de P1+P2, 20-oct) [SUPA-LIM] |
| Una venta cobrada no se puede facturar | El cobro sigue; queda como «venta cobrada sin comprobante» con el mensaje de la base, para emitirla a mano. | Decisión propia (3.1, D44) |
| DEVUELTA con error 43 (clave ya registrada) | El comprobante ya entró: solo se consulta la autorización. | [F] §11 |
| Error 70 (clave en procesamiento) | No se reenvía ni se genera otra clave: se consulta hasta 24 h. | [F] §11 |
| Autorización «en proceso» o vacía | Se vuelve a consultar con espera creciente, hasta 24 h. | [F] §7.4–7.5 |
| DEVUELTA o NO AUTORIZADO por el contenido (35 XSD, 39 firma, 52 cálculos, 58 clave…) | No se reintenta solo. Alerta en el panel; el admin corrige; se vuelve a firmar con **la misma clave y el mismo secuencial** y se reenvía **en 24 h**; se avisa al cliente. | [R18] art. 9; [F] §5.10 |
| Errores del emisor (2 RUC no activo, 10 establecimiento clausurado, 28 acuerdo de medios electrónicos no aceptado, 37 sin autorización, 56 establecimiento cerrado, 57 autorización suspendida, 63 RUC clausurado) | Se detiene toda la cola y se avisa al admin: no es un problema de esa factura. Desde F-170 la factura no queda devuelta: sigue en la cola con el mensaje del SRI (que el panel muestra) y la tanda se corta (`receptionOutcome` en `soap.ts`). | [F] §11 |
| Error 40 (certificado) o firma vencida | El firmador no firma; la factura queda en cola con un mensaje claro hasta que se cargue una firma vigente. | [F] §11 |
| El SRI cae por horas (fuerza mayor) | Cola y bitácora. Si la venta no puede esperar, factura preimpresa del talonario autorizado (hasta el 1 %; DUDOSO si sigue el 5 %). No hay exención clara de multa (DUDOSO). | [R24a] considerandos; [R24b] |
| Se cae nuestro sistema y el SRI funciona | Facturador SRI en línea, con **su propio punto de emisión**, distinto del de la web. | [SRI-FS]; [M-FSRI] |

### 3.9 Montos: precio con IVA incluido y redondeo

La carta guarda precios con IVA incluido (DR26). No hay norma pública sobre redondeo (2.2, DUDOSO), así que esta es una **recomendación propia que se prueba en `celcer`**:

1. `precioUnitario` = PVP / (1 + tarifa), con 6 decimales.
2. `precioTotalSinImpuesto` = cantidad × `precioUnitario` − descuento, redondeado a 2 decimales.
3. IVA de cada línea = base × tarifa, redondeado a 2 decimales.
4. Los totales son la suma exacta de las líneas.
5. La propina (si se activa) se calcula aparte, sobre el subtotal sin impuestos, con tope del 10 %. Desde F-136 la calcula `create_order` al crear el pedido (solo en el local) y la factura copia ese monto.

Ejemplo propio: 2 hamburguesas de USD 8,50 con IVA 15 %. `precioUnitario` = 7,391304; base = 14,78; IVA = 2,22; total = **17,00**, igual al PVP. Con otros precios el total puede salir con ±0,01 frente a la carta: hay que decidir con el contador cómo se maneja y dejarlo escrito.

En un día de 8 % hay dos lecturas, y la norma consultada no dice cuál aplica (DUDOSO, pregunta 9 de la sección 6):

- Si se **mantiene el PVP** de la carta: `precioUnitario` = 7,870370; base = 15,74; IVA = 1,26; total = 17,00. El cliente paga lo mismo.
- Si se **mantiene la base**: base = 14,78; IVA = 1,18; total = 15,96. El cliente paga menos.

---

## 4. Configuración → Facturación en el panel

Es un subpanel de Configuración (H07), solo para el admin, con RLS y una fila por negocio (`tenant_id`, regla 13 de `docs/21`). Respeta el interruptor `module_facturacion` (H14). Todo lo que sale aquí se valida en Postgres; el formulario solo muestra.

**Desde la fila 3.2 (P3, 20-oct)**, las facturas y las notas de crédito ya no están aquí: se mudaron a **Gerencia → Facturación electrónica** (§4.5). Configuración se queda con lo que se configura (el emisor, la firma, los establecimientos y puntos, las tarifas y la carta) y un enlace.

**Varias entidades legales (20-oct):** si el negocio tiene más de una (por ejemplo, la entidad de pruebas del SRI), un selector arriba elige cuál se configura (`?entidad=` en la URL; sin él, la principal). El emisor, la firma y los puntos de emisión de sus sucursales son los de esa entidad; las tarifas y la carta son del negocio. **«Pasar a producción» solo aparece en la principal** (`enable_sri_production` actúa sobre ella), así una entidad de pruebas nunca pasa a producción desde el panel.

### 4.1 Datos del emisor

| Campo | Para qué sirve | Regla en Postgres | Fuente |
|---|---|---|---|
| RUC | `ruc` y clave de acceso | 13 dígitos. Si es de sociedad y no pasa el módulo 11, **aviso, no bloqueo** (2.4). | [F] Anexo 3; [SRI-FE] |
| Razón social | `razonSocial` y RIDE | 1 a 300 caracteres; el `&` se escapa al armar el XML. | [F] Anexo 3 |
| Nombre comercial (opcional) | `nombreComercial` y RIDE | Hasta 300 caracteres. | [F] Anexo 3 |
| Dirección de la matriz | `dirMatriz` y RIDE | Obligatoria. | [F] Anexo 3 |
| Establecimiento: código y dirección | `estab`, `dirEstablecimiento` y RIDE | 3 dígitos, tal como consta en el RUC y activo (error 56). | [R] art. 18; [F] §11 |
| Punto de emisión de la web | `ptoEmi` y clave de acceso | 3 dígitos; exclusivo para la web: ni la caja, ni el Facturador SRI, ni un talonario lo usan. | [R] art. 26; [R18] art. 3 |
| Punto de emisión de respaldo (informativo) | Recordar cuál usa el Facturador SRI | Distinto del de la web. | [M-FSRI] §4.3 |
| Obligado a llevar contabilidad (sí o no) | `obligadoContabilidad` y RIDE | Obligatorio. | [F] Anexo 3 y Anexo 2 |
| Régimen: general, RIMPE emprendedor o RIMPE negocio popular | Leyenda `contribuyenteRimpe`; en negocio popular, IVA 0 % (código 0) | La leyenda la pone Postgres según el régimen, nunca a mano. | [F] Anexo 22; [L] art. 97.9 |
| Contribuyente especial (n.º de resolución, opcional) | `contribuyenteEspecial` y RIDE | Vacío si no aplica. | [F] Anexo 3 |
| Agente de retención (n.º de resolución, opcional) | `agenteRetencion` y RIDE | Sin ceros a la izquierda. | [F] Anexo 21 |
| Ambiente: pruebas o producción | `ambiente` y clave de acceso; URL de `celcer` o `cel` | Arranca en pruebas. Pasar a producción exige la lista de control de H27 y una confirmación escrita; solo con permiso del dueño y del contador. El panel muestra el ambiente que tiene el emisor (D77). | [F] §4.3; `docs/21` H27 |
| Secuencial inicial, por punto de emisión, ambiente y tipo (factura, nota de crédito) | Primer número | 1 por defecto. Desde D77 (migración `20261029320000`) se fijan los cuatro de cada caja: en pruebas el panel muestra los de pruebas y los primeros de producción (para fijarlos antes de pasar, por ejemplo si ya se facturaba con otro sistema); en producción, los de producción. Cada uno cambia solo mientras su punto no haya emitido; lo dice la vista `sri_emission_point_status`, y el que no se manda no cambia. Un número ya usado lo rechaza el SRI (error 45). | [F] §9.18 |
| En el catastro turístico (sí o no) y LUAF vigente hasta | Habilita el 8 % en los días decretados | Apagado por defecto. Si está apagado, nunca se aplica el 8 %. | [R22] art. 2 |
| 10 % de servicio (sí o no) y porcentaje | `propina` | Apagado por defecto hasta que el contador lo confirme; tope del 10 % del subtotal. | [R] art. 19 num. 7; [F] Tabla 21 |
| Tope de consumidor final | Bloquea `9999999999999` por encima | USD 50,00 por defecto, comparado contra `importeTotal`. | [R] art. 19 num. 1 |
| «RUC Proveedor» (sí o no) y RUC | `campoAdicional nombre="RUC Proveedor"` | Apagado por defecto (sistema propio). Se enciende según lo que diga el contador, o si el sistema se vende. Sale en cada factura: desde D77 cambiarlo o borrarlo pide la reautenticación fuerte y el motivo, con el antes y el después en la bitácora (F-314). | [F] Anexo 26 |
| Correo remitente y copia al restaurante | Envío del XML y el RIDE | El remitente sale de Configuración → Integraciones (el correo del dominio verificado de DR25, por SMTP o Resend) y, si no hay, de «Correo remitente de respaldo» (`sender_email`): sin los dos y con `RESEND_API_KEY`, saldría de `facturas@localhost` y Resend lo rechazaría. «Copia oculta de cada factura a tu correo» (`copy_email`) viaja como BCC del correo del comprador: sale cuando sale el suyo, nunca a consumidor final. Los dos se validan como un correo simple y guardar el emisor ya no los borra (D77, F-312). | [R18] art. 6 |
| Días de aviso antes del vencimiento de la firma | Banner en el panel | Configurable, sin número fijo en el código (por ejemplo, 30). | Regla de `CLAUDE.md` |

### 4.2 IVA por plato y tarifas por fecha

- **En cada plato** (editor de la carta, no en este subpanel):
  - **código SRI** de hasta 25 caracteres (`codigoPrincipal`);
  - **categoría de IVA**: «tarifa general» por defecto, o 0 %, no objeto o exento si el contador lo indica.
  - El plato **no** guarda «15 %»: guarda la categoría.
- **Tarifas por fecha** (`tax_rate_periods`): desde, hasta, porcentaje, código de la Tabla 17 y el decreto que la respalda.
  - Arranca con 15 %, código 4, sin fecha de fin.
  - Cada decreto del 8 % se carga aquí con su rango de días, código 8. Llegan con 1 a 10 días de aviso, casi siempre 1 a 4 (2.2): el panel tiene que permitir cargarlos el mismo día.
  - Desde D78 (migración `20261029320000`, F-313) el panel ofrece los pares de la Tabla 17 como lista y la base los exige (0 → 0 %, 2 → 12 %, 3 → 14 %, 4 → 15 %, 5 → 5 %, 8 → 8 %, 10 → 13 %); el código 8 es solo para un periodo del catastro turístico, y todo periodo turístico lo lleva. Un periodo no se cruza con otro del mismo tipo. Para cambiar la tarifa general se carga la nueva **sin fecha de fin**: la base cierra la vigente el día anterior y lo deja en la bitácora. Una general con fin dentro de la vigente se rechaza (dejaría sin tarifa los días de después).
  - Una función de Postgres elige la tarifa por la **fecha de emisión** en `America/Guayaquil`: categoría general + negocio en el catastro + fecha dentro de un decreto = 8 %; si no, la general vigente.
  - Negocio popular: todo a 0 %, código 0.
  - Nada de esto se calcula en el navegador.

### 4.3 La firma `.p12` y su clave

Lo pidió el dueño: la firma se carga **desde el panel**, no por el chat ni por un archivo en el servidor (ajuste 1 y regla 11 de `docs/21`).

**Lo que ve el admin**

- Sin firma: «No hay firma cargada», un botón «Cargar firma (.p12)» y un campo para la clave.
- Con firma: «Firma cargada · vence el 12/03/2028 · cargada el … por …». Botones «Reemplazar» y «Quitar». El archivo y la clave **nunca se vuelven a mostrar**, ni siquiera al admin. La fecha del ejemplo es inventada.
- Si faltan menos días que el aviso configurado: banner en todo el panel. Si venció: «La firma venció; las facturas quedan en cola hasta cargar una nueva».

**Cómo viaja**

```mermaid
sequenceDiagram
  autonumber
  participant AD as Admin en el panel
  participant FI as Firmador, endpoint de carga
  participant DB as Postgres
  participant VA as Vault
  AD->>FI: archivo .p12 y clave, por HTTPS con su sesion
  FI->>DB: comprueba que es admin, con su JWT
  FI->>FI: abre el .p12 con la clave y lee vencimiento y titular
  alt no abre, vencido o sin RUC legible
    FI-->>AD: ok false con error y message, no se guarda nada
  else valido
    FI->>DB: store_signing_certificate, solo service_role
    DB->>VA: guarda el .p12 en base64 y la clave como dos secretos
    DB->>DB: guarda solo metadatos, vencimiento, huella, fecha y quien
    FI-->>AD: firma cargada, vence el dia indicado
  end
```

**Reglas**

1. El `.p12` y la clave nunca van al repositorio, al chat, a una tabla en claro, a Storage ni a los registros. El endpoint de carga no registra el cuerpo de la petición, tampoco en Sentry (regla 11).
2. Solo `service_role` lee los secretos. `store_signing_certificate` y la función que entrega la firma al firmador tienen `grant` solo a `service_role` y `revoke` a `public`, `anon` y `authenticated` (regla 2, «función de servicio»).
3. La tabla de metadatos (`sri_signing_certificates` o columnas en la configuración) tiene RLS solo para el admin y nunca guarda el secreto. Guarda los id de los secretos de Vault, el vencimiento, la huella del certificado, cuándo y quién lo cargó.
4. **Reemplazar** crea secretos nuevos y borra los anteriores en la misma transacción. **Quitar** los borra. Ambos quedan en la bitácora de auditoría: quién y cuándo, nunca el contenido.
5. Un job diario de pg_cron revisa el vencimiento y enciende el aviso.
6. Una firma por negocio (`tenant_id`), lista para H39b. Se usa Vault y no los secretos de la Edge Function, porque estos tienen un tope de 48 KiB cada uno y de 100 por proyecto, y son del proyecto, no de cada negocio [SUPA-LIM].
7. Por verificar en el spike de H26 (DR28):
   - que el `.p12` en base64 se guarda y se lee bien desde Vault;
   - que node-forge abre los `.p12` con cifrado moderno (PBES2 o AES; DUDOSO);
   - cómo trae el RUC el certificado de cada entidad, para avisar si falta;
   - el nombre exacto de las funciones de Vault en la versión de Supabase del proyecto.

### 4.4 Quién puede qué

| Acción | anon | cliente | admin | `service_role` (firmador) |
|---|---|---|---|---|
| Ver y editar datos del emisor y tarifas | no | no | sí | sí |
| Cargar, reemplazar o quitar la firma | no | no | sí, por el endpoint de carga | sí |
| Leer la firma o su clave | no | no | **no** | sí |
| Preparar una factura (`prepare_invoice`) | no | no | sí | sí |
| Registrar la respuesta del SRI (`record_invoice_result`) | no | no | no | sí |
| Reservar facturas de la cola (`sri_claim_invoices`, 3.1) | no | no | no | sí |
| Ver su propia factura (Mis pedidos, URL firmada) | no | sí, solo la suya | sí | sí |

**El personal (fila 3.1).** Dos permisos nuevos, para todo el negocio (no se
parten por sucursal) y que ningún rol del sistema trae: el dueño los da en
Gerencia → Roles.

| Permiso | Qué abre en la base |
|---|---|
| «Ver facturas electrónicas» (`invoices.view`) | Leer las facturas y notas de crédito, sus líneas e intentos, las solicitudes de nota de crédito, las ventas cobradas sin comprobante y el XML y el RIDE del bucket. No envía nada |
| «Enviar al SRI y emitir notas de crédito» (`invoices.send`) | Pedir el envío de una factura o de la cola (`sri_send_authorize`, `sri_queue_authorize`) y preparar una factura (`prepare_invoice`). Desde la fila 3.2 también emitir y descartar notas de crédito (`issue_credit_note`, `dismiss_credit_note_request`), los datos del comprador (`add_billing_to_order`), emitir o descartar una venta sin comprobante (`prepare_uninvoiced`, `dismiss_uninvoiced_sale`) y ver la lista de Gerencia → Facturación |

**Quien cobra en caja nunca envía:** con `payments.confirm` o `cash.operate`
en cualquier sucursal (también un permiso temporal), «enviar facturas» no
sirve (`invoice_send_allowed`, que se mira en cada envío), y Gerencia → Roles
no deja guardar un rol que junte los dos (`save_role`). El envío del cobro lo
hace el sistema, no la persona que cobra.

### 4.5 Gerencia → Facturación electrónica (fila 3.2, P3)

Una pestaña de Gerencia (`/admin/gerencia/facturacion`) que abren el dueño, «Ver facturas» o «Enviar al SRI». La lista la arma la base (`invoices_list`, migración `20261016030000`), de 50 en 50, con filtros en la URL (fechas, número o comprador, ambiente) y la cuenta de cada grupo:

| Grupo | Qué trae | Urgencia (`invoice_urgency`) |
|---|---|---|
| Por enviar | Pendientes y firmadas | Azul los primeros 5 minutos, ámbar hasta la hora y rojo después |
| Esperan autorización | Recibidas por el SRI | Igual |
| Autorizadas | Autorizadas y anuladas | Al día |
| Devueltas o no autorizadas | Hay que corregirlas y reenviarlas en 24 h ([R18] art. 9) | Ámbar, y rojo cuando faltan menos de 6 h; se muestra hasta cuándo |
| Ventas sin comprobante | Cobradas que no se pudieron facturar solas (3.1), con el mensaje de la base | Siempre rojo |
| Notas de crédito por revisar | Solicitudes de un pedido facturado que se canceló o reembolsó, al que se le quitó un plato o, desde D100, al que se le corrigió la forma de pago («Forma de pago corregida»: anula por el total la factura que se reemplazó) | Ámbar, y rojo al día; bloqueada (consumidor final) en azul |

- **Cada factura** muestra su estado con el color de la urgencia, cuándo la autorizó el SRI y su número de autorización (la clave de 49 dígitos, que se selecciona entera con un clic o, en el teléfono, manteniendo el dedo encima) o, devuelta o no autorizada, la primera vez que la rechazó junto al plazo (desde el 28-oct, `invoices_list` v3, migración `20261028018000`; es `rejected_at`, de donde corren las 24 h, y no cambia con otro rechazo, del mismo tipo o del otro, que queda en sus intentos: por eso el texto no la junta con el estado de hoy), el último mensaje del SRI, el próximo intento, el correo y sus **últimos 10 intentos** (servicio, respuesta y quién lo despertó: el cobro, el reloj, una persona o un reintento). Las acciones (enviar, reintentar, reenviar el correo, nota de crédito) solo a quien puede enviar; el XML y el RIDE, a quien ve la lista; borrar una de pruebas, solo el dueño.
- **«Confirmar envío al SRI»** manda ahora lo pendiente, de tanda en tanda (5 por llamada, §3.8), hasta 20 vueltas, y muestra el avance. **No es una aprobación previa:** el SRI autoriza cada factura y el reloj las manda solo cada minuto. Se para si el SRI no responde o no hay firma vigente.
- **Ventas sin comprobante:** «Emitir comprobante» pide o confirma los datos del comprador (por encima del tope de consumidor final, obligatorios) y emite la factura con la misma regla del cobro (`prepare_uninvoiced` → `prepare_invoice`); sale al SRI en el acto. «Descartar» exige el motivo (por ejemplo, la factura hecha a mano durante la transición, `docs/39` §5.1) y deja quién y cuándo.
- **Notas de crédito:** se emiten desde la factura o desde su solicitud; desde 3.2 salen al SRI en el acto (`sri_dispatch_now`), sin que el navegador las envíe. Desde el 28-oct cada solicitud dice cuándo se canceló o se reembolsó el pedido, o se quitó el plato, cuándo se emitió la factura, qué respondió el SRI y sus intentos; la bloqueada (consumidor final) tiene «Entendido» como botón, bajo la nota de la base que ya da la regla del SRI, con una línea que aclara que solo quita la solicitud de la lista y que queda guardado quién y cuándo (`dismiss_credit_note_request`: `decided_at`, `decided_by` y la bitácora).
- **En Órdenes**, la tarjeta del pedido ya no ofrece «Facturar»: muestra la **etiqueta de su factura** («Factura 001-001-000000003 · Autorizada» o «Sin comprobante») a todo el personal que ve el pedido (`order_invoice_badge`, solo número y estado, sin datos del comprador). Con factura, el cobro no se revierte (3.4).

---

## 5. Plan por pasos (H25, H26 y H27 de `docs/21`)

### 5.0 Ajustes que esta investigación pide a `docs/21`

Se aplican al empezar H25, en el mismo commit que este documento.

1. **Versión del XML.** H26 dice «XML v2.1.0». Se cambia a **factura 1.1.0 y nota de crédito 1.1.0** (3.5).
2. **Librerías.** H26 nombra `xadesjs`. Su repositorio original está archivado (último cambio 12/08/2025); el paquete sigue publicándose desde el monorepo `PeculiarVentures/xmldsigjs` (2.6.8, 28/07/2026), pero no lee `.p12` [NPM]. El spike prueba `ec-sri-invoice-signer` con node-forge (5.2).
3. **Prueba del dígito verificador.** H25 pide que «los ejemplos de la ficha» den el mismo dígito en SQL y en TypeScript. El ejemplo del Anexo 3 y uno del §8 traen el dígito incorrecto: se usan `41261533` → 6 y las 19 claves que sí cuadran (3.3).
4. **Negocio popular.** El riesgo de H25 dice «se emiten notas de venta y no facturas». En realidad puede elegir: las notas de venta son solo en papel; si quiere emitir en electrónico, emite **factura** con IVA 0 % y la leyenda de negocio popular (2.1).
5. **IVA por plato.** «La tarifa de IVA de cada plato» pasa a ser la **categoría** de IVA. El porcentaje sale de `tax_rate_periods` según la fecha de emisión (4.2).
6. **Correo del RIDE.** Si sale desde una Edge Function, va por SMTP en el puerto 465 o por la API HTTP de Resend (3.1).
7. **Hallazgo para `create_order` (✅ corregido el 2026-10-09, D23).** `invalid_billing_id` rechazaba los RUC de sociedad que no pasan el módulo 11, pero el SRI dice que esos RUC no tienen algoritmo (2.4). La migración `20261009200000` valida el RUC solo por formato y el checkout avisa sin bloquear.
8. **Pasaporte.** El tipo 06 hoy no se admite (`tablas.sql:242`). Se decide en H25 si se abre.

### 5.1 H25 · SRI-1: emisor, numeración y clave de acceso (M · 2 sesiones)

> **Hecho (2026-10-12, rama `fase/h25-sri`, migración `20261012190000`).**
> - El emisor se apoya en la entidad legal de G02, el establecimiento en la
>   sucursal y el punto de emisión en la caja.
> - La firma se carga por la Edge Function `sri-certificate` (no por una ruta
>   de Vercel), así que la clave secreta no sale de Supabase.
> - Se aplicaron los ajustes 1, 3, 5 y 8 de §5.0. El pasaporte (06) sigue
>   cerrado.
> - Resuelto de §4.3: **node-forge abre los `.p12` con cifrado moderno** (AES y
>   PBKDF2, el formato por defecto de OpenSSL 3), además del antiguo.
> - El código SRI y la categoría de IVA de cada plato se editan en
>   Configuración → Facturación (el formulario del plato espera el refactor de
>   H28). Desde 2.5 (migración `20261015100000`), cambiar la categoría, el
>   catastro turístico o su licencia, o el régimen del RUC pide la contraseña,
>   el código de la app (con más de 24 horas) y un motivo, porque cambian el
>   IVA de la factura (`docs/02`, «Automatizaciones y reautenticación
>   fuerte»).

**Qué se hace**

- Configuración → Facturación completa (4.1), con la pantalla de la firma (4.3).
- En cada plato: código SRI y categoría de IVA. Tabla de tarifas por fecha (4.2).
- `prepare_invoice(order_id)`: la factura queda numerada, con su clave y con comprador y totales congelados.
- La revisión de `invalid_billing_id` (5.0, punto 7).
- Documentos: decisión nueva en `docs/09` (sistema propio), este `docs/22`, `docs/02` y `supabase/README.md`, y tipos regenerados.

**Cómo (mini)**

- **Migración** (idempotente, con RLS solo admin, `tenant_id` y respetando `module_facturacion`):
  - `sri_issuer_settings` (4.1) y metadatos de la firma;
  - `sri_establishments` y `sri_emission_points` (clave `estab` + `pto` + `ambiente` + `codDoc`, con `next_sequential`);
  - `tax_rate_periods`;
  - `electronic_invoices` (`order_id` único y sin cascade; `access_key char(49)` única; estados de 3.7; `sri_messages`; rutas al bucket privado);
  - `electronic_invoice_lines` y `electronic_invoice_attempts` (bitácora de 3.7);
  - `menu_items.sri_code` y `menu_items.tax_category`.
- **`prepare_invoice`**, solo admin, en una transacción. Devuelve `{ok, error, message}`:
  1. el pedido está pagado (o entregado, si es contra entrega) y no tiene factura;
  2. comprador: 04 si son 13 dígitos, 05 si son 10, 07 si no hay datos; el 07 se rechaza si `importeTotal` pasa del tope;
  3. tarifa según la fecha de emisión en `America/Guayaquil` y la categoría de cada plato (4.2);
  4. montos como en 3.9, con la propina solo si está activada;
  5. `formaPago` según el método de pago del pedido: 01, 16, 19 o 20;
  6. secuencial con `select … for update` sobre la fila de `sri_emission_points`, nunca con `SEQUENCE`;
  7. código numérico al azar y dígito con `sri_access_key_check_digit` (3.3);
  8. copia congelada del comprador, las líneas y los totales, porque `anonymize_old_orders` borra los `billing_*`.
- **Carga de la firma.** El endpoint vive junto al firmador (DR28). Hay dos caminos:
  - En H25, como ruta del servidor de Next con runtime Node (`server-only`, nunca importada desde un `"use client"`). Verifica la sesión de admin, abre el `.p12` con node-forge y llama a `store_signing_certificate` con `service_role`. Es un secreto nuevo en Vercel (regla 11).
  - Si no se quiere ese secreto en Vercel, en H25 quedan la pantalla, la tabla y la función de guardado, y el endpoint se hace en H26 dentro de la Edge Function.
  - Lo decide el autor al empezar H25.
- Lo de datos personales y plazos de `docs/21` H25 queda igual: 7 años solo en producción, `export_my_data` y `delete_my_account`.

**Pruebas**

- Unitarias: el dígito en TypeScript da 6 con `41261533` y cuadra con las 19 claves válidas de la ficha. El ejemplo de 3.9 da 17,00.
- `verify:schema`:
  - el dígito en SQL coincide con el de TypeScript;
  - no hay huecos con transacciones simultáneas en el mismo punto de emisión;
  - 07 con `importeTotal` de 50,00 pasa y con 50,01 se rechaza;
  - en un día de decreto, el negocio en el catastro sale al 8 % (código 8) y sin catastro al 15 % (código 4);
  - el secuencial inicial no se puede cambiar después de emitir;
  - anon y los clientes no ven nada; el admin no puede leer los secretos de la firma y `service_role` sí;
  - las pruebas de conservación que ya lista `docs/21` H25.
- e2e: cargar una firma de prueba **generada dentro de la prueba** muestra «firma cargada, vence el …» y nunca devuelve el archivo ni la clave.

### 5.2 H26 · SRI-2: XML, firma y envío al ambiente de pruebas (L · 3 sesiones)

> **Hecho (2026-10-12, rama `fase/h26-sri-envio`, migración `20261012200000`).**
> - **DR28, resultado del spike:** se firma en la Edge Function `sri-invoices`
>   con `ec-sri-invoice-signer@1.8.2` y la firma de Vault.
> - El XML 1.1.0 valida contra el XSD oficial: se descargó del SRI y se
>   guarda en `supabase/functions/sri-invoices/xsd/`.
> - La firma se verifica con un certificado generado en la prueba.
> - Están hechos la recepción y la autorización por SOAP, la cola con espera
>   creciente, el despertador con pg_cron y pg_net, la factura automática al
>   cobrar y el XML autorizado en el bucket privado.
> - En local y en la CI todo corre contra un SRI simulado (autorizada, caído y
>   reintento, devuelta).
> - **Falta, del dueño:** las 5 facturas autorizadas en `celcer` necesitan su
>   `.p12` real cargado por él y el ambiente de pruebas habilitado en el SRI.
> - **Riesgo aceptado:** `node-forge` tiene un aviso alto sin arreglo
>   (GHSA-86w9-cpqp-85rv). Afecta a la *verificación* de firmas RSA PKCS#1
>   v1.5. Aquí `node-forge` solo abre el `.p12` y firma; la verificación de
>   las pruebas usa `xml-crypto` con el cripto de Node.

**Qué se hace**

- **Spike de una sesión (DR28).**
  1. Edge Function `firmar-y-enviar` con `npm:ec-sri-invoice-signer@1.8.2` (versión exacta, fijada).
  2. `.p12` real del titular, cargado por él en el panel, contra `celcer`; la factura debe salir AUTORIZADA.
  3. Medir la CPU: el límite es de 2 s por petición [SUPA-LIM].
  4. Plan B: lo mismo en una ruta Node del servidor de Next o en un worker pequeño de Node.
- Armar el XML 1.1.0, validarlo contra el XSD 1.1.0 oficial, firmarlo, enviarlo, consultar la autorización y guardar el XML autorizado en el bucket privado.
- Envío automático cuando el pedido con factura queda pagado o entregado.
- Cola de reintentos con pg_cron y botón «Reintentar» (3.8). Estado y mensajes del SRI visibles en el panel.
- `record_invoice_result` con `grant` solo a `service_role` y `revoke` a `public`, `anon` y `authenticated`.
- El ambiente de producción queda bloqueado por configuración.
- CI con `edge-runtime`, y lo pendiente de H08 con `receipt_cleanup_queue`, como dice `docs/21`.

**Librerías revisadas** (registro npm y GitHub, consultados el 2026-10-09):

| Paquete | Licencia | Versión | Qué hace | Estado |
|---|---|---|---|---|
| `ec-sri-invoice-signer` | MIT | 1.8.2 (02/09/2026) | **Solo firma** (factura, nota de crédito, nota de débito, guía y retención) con SHA1. Dependencias JS puras: node-forge, xml-crypto, @xmldom/xmldom y fast-xml-parser. Probada con certificados de Uanataca, Security Data, Lazzate y BCE. Mantenimiento activo. **Recomendada para el spike.** | PROBABLE |
| `osodreamer-sri-xml-signer` | npm dice MIT; el repo no tiene licencia | 0.3.0 (08/09/2026) | Genera, firma, valida y autoriza. | PROBABLE |
| `sri-ec` | MIT | 0.3.0 (06/08/2026) | Firma, 6 comprobantes y envío SOAP; repo de agosto de 2026, muy nuevo. | PROBABLE |
| `@betalyx/facturacion-ec` | MIT | 1.4.0 (18/08/2026) | Dice firmar con SHA-256, lo que contradice la ficha. | DUDOSO |
| `facturacion-electronica-ec` | MIT | 1.0.1 (01/07/2026) | Comprobantes en TypeScript; no se revisó. | DUDOSO |
| `open-factura` | MIT en GitHub (el paquete npm no la declara) | 0.1.1 (19/11/2023) | Flujo completo; **abandonado** (último cambio 15/08/2024). | CONFIRMADO que está inactivo |
| `factura-electronica-ec-ride` | MIT | 0.2.0 (31/08/2026) | RIDE en HTML y PDF; no se revisó. | PROBABLE |
| `xadesjs` | MIT | 2.6.8 (28/07/2026) | XAdES genérico sobre WebCrypto. El repo original está archivado (último cambio 12/08/2025) y el paquete se publica ahora desde `PeculiarVentures/xmldsigjs`, que sí está activo; **no lee PKCS#12**. | CONFIRMADO |

Ninguna menciona el Anexo 26; no hace falta, porque es un `campoAdicional` que se agrega antes de firmar. Todas son de mantenedores individuales: para la defensa se fija la versión exacta, se lee su código de firma y se prueba contra `celcer`.

Lo que `ec-sri-invoice-signer` pide al XML de entrada: raíz con `id="comprobante"` y `version`, UTF-8, sin `xmlns` propios, sin DOCTYPE y sin atributos `xml:` (PROBABLE, según su README).

**Pruebas**

- El XML valida contra el XSD 1.1.0.
- La firma se verifica con un certificado de prueba generado dentro de la propia prueba, que nunca se guarda en el repo.
- En `celcer` quedan autorizadas 5 facturas: consumidor final de hasta USD 50, con cédula, con RUC, pagada por transferencia y pagada con tarjeta.
- Escenarios de error:
  - rechazo y reenvío con la misma clave;
  - error 70;
  - secuencial duplicado (45) y clave ya registrada (43);
  - respuesta `RECHAZADO` en lugar de `NO AUTORIZADO`;
  - SRI simulado caído: la factura queda en cola y se autoriza cuando vuelve.
- La CI corre la Edge Function. Pasan `npm run check` y `npm run build`.

### 5.3 H27 · SRI-3: RIDE, correo, notas de crédito y producción (L · 3 sesiones)

> **Primera parte hecha (2026-10-12, rama `fase/h27-sri-ride`, migración `20261012210000`).**
> - **RIDE en PDF:** lo arma `pdf-lib` dentro de `sri-invoices` (`ride.ts`),
>   con los campos del Anexo 2.
> - **Correo con el XML y el RIDE:** va por Resend si hay clave (DR25) y por
>   Mailpit en local y en la CI. Se puede reenviar.
> - **Pedidos del local:** «Facturar» pide o confirma los datos del comprador
>   (`add_billing_to_order`), prepara la factura y la envía.
> - **Mis pedidos:** la factura se ve ahí, con un enlace firmado.
> - **Conservación:** la purga de los 7 años la hace `receipt-cleanup`.
> - **Paso a producción:** queda listo con la lista de control, pero no se
>   activó.
>
> **Segunda parte hecha (2026-10-12, rama `fase/h27b-notas-credito`, migración `20261012220000`).**
> - **Notas de crédito 1.1.0:** cancelar o reembolsar un pedido facturado deja
>   una solicitud. El dueño revisa el motivo en Configuración → Facturación y
>   la emite, o emite una desde cualquier factura autorizada.
> - **Mismo camino que la factura:** cola, firma (`signCreditNoteXml`),
>   envío al SRI, RIDE «NOTA DE CRÉDITO» y correo.
> - **Validada contra el XSD oficial** `notaCredito_V1.1.0.xsd`, también
>   firmada.
> - **A consumidor final se bloquea**, con la explicación.
> - **Por el total, sin propina** (D28); las parciales llegaron con P6b
>   (abajo).
> - **Notas de crédito parciales (P6b, 2026-10-21, migración `20261016120000`).**
>   Cada línea de la factura guarda su plato (`order_item_id`). Quitar un
>   plato de un pedido con factura con datos deja una solicitud con sus
>   líneas; `issue_credit_note` v3 emite por solicitud solo esas líneas, con
>   sus totales (lo último de una línea va exacto). Una factura admite
>   varias notas: `trg_credit_note_sum_guard` impide que su suma pase la
>   factura (sin propina). Cancelar después pide una nota por lo que queda.
>   Validada contra el XSD (`sri-xml.test.ts`) y autorizada en el SRI
>   simulado (`verify:schema`).
> - **Quedan:**
>   - los términos v3, que esperan el visto bueno del dueño y del abogado;
>   - el proveedor de correo (DR25) con dominio propio, y comprobar que llega
>     a Gmail y Outlook;
>   - la primera factura real.

**Qué se hace**

- **RIDE en PDF** con `pdf-lib`, con el modelo del Anexo 2 de [F]:
  - Cabecera derecha: RUC, «FACTURA», número `estab-ptoEmi-secuencial`, número de autorización (la clave), ambiente, emisión NORMAL y clave de acceso. La fecha y hora de autorización y el código de barras son opcionales.
  - Cabecera izquierda: logo, razón social, nombre comercial, direcciones de la matriz y del local, contribuyente especial, «obligado a llevar contabilidad SI/NO», agente de retención y leyenda RIMPE, si aplican.
  - Comprador, detalle, información adicional (correo y, si aplica, «RUC Proveedor»), forma de pago, subtotales por tarifa (el «Subtotal tarifa especial» del modelo es el del 8 % de turismo; se pueden mostrar solo los que tengan valor), descuentos, IVA, **propina** y **valor total**.
- **Correo** con el XML **y** el RIDE juntos, por la API HTTP del proveedor de DR25, con dominio verificado (SPF y DKIM). Sin los dos no cuenta como entregado (2.8).
- **Pedidos del local:** `add_billing_to_order`, solo admin, con las mismas validaciones.
- **Notas de crédito 1.1.0** (`codDoc` 04): cuando un pedido facturado se cancela o pasa a `reembolsada`, el sistema la prepara y el admin la revisa y la envía.
  - Usa la misma numeración sin huecos, con su propio `codDoc` en `sri_emission_points`.
  - Usa la tarifa de la factura original, también si fue la del 8 % (2.2).
  - **Se bloquea si la factura fue a consumidor final** (2.4): el panel explica por qué.
- **Anulación en línea:** se hace en el portal del SRI hasta el día 7 del mes siguiente (2.7). El sistema la registra y la confirma con la consulta de validez (`ANULADO` o `PENDIENTE DE ANULAR`).
- **Mis pedidos:** la factura se ve ahí, con URL firmada.
- **Conservación:** el XML autorizado se guarda **íntegro** (no se anonimiza, porque alteraría la firma) y un job lo borra junto con el RIDE al cumplir 7 años.
- **Política y términos v3** (regla 8 de `docs/21`):
  - explican la emisión electrónica, el correo con el RIDE y los 7 años;
  - la base legal es la obligación tributaria;
  - piden el consentimiento tributario para entregar en electrónico (2.8);
  - cubren la transferencia internacional, porque la base está en `us-east-1`, Estados Unidos, desde D122 (antes `ca-central-1`; `docs/02`; 2.13).
- **«RUC Proveedor»:** se configura según la respuesta del contador (pregunta 12).
- **Paso a producción** con la lista de control de abajo.

**Lista de control para pasar a producción** (con permiso explícito del dueño y del contador):

1. El contador aprobó régimen, leyendas, tarifas, propina, tope de consumidor final, formas de pago y redondeo.
2. El emisor aparece autorizado en producción («Consulta de emisores autorizados»).
3. El punto de emisión de la web es exclusivo y su primer número de producción está fijado (1 si el punto es nuevo; desde D77 se fija en Configuración → Facturación mientras se está en pruebas).
4. La firma vigente está cargada y el aviso de vencimiento está configurado.
5. En pruebas hay 5 facturas y 1 nota de crédito autorizadas, y los reintentos funcionaron.
6. El correo con XML y RIDE llega a Gmail y a Outlook sin caer en spam.
7. Hay un talonario preimpreso para fuerza mayor y un punto de emisión de respaldo en el Facturador SRI.
8. Los términos v3 están publicados.
9. La primera factura real se supervisa y se verifica en el portal del SRI.

**Pruebas**

- Las de `docs/21` H27: `mailpit` en la CI recibe XML y RIDE; cancelar un pedido facturado genera su nota de crédito, autorizada en pruebas; el job de 7 años borra solo lo vencido (fechas simuladas); un cliente ve la v3.
- Además: una nota de crédito sobre una factura a consumidor final se rechaza en SQL; el RIDE tiene todos los campos obligatorios del Anexo 2.

### 5.4 Más adelante, solo si el sistema se vende (H39b y H39c)

- Cada negocio carga **su propio** `.p12`: cada comprobante lo firma solo su emisor, nunca un certificado del proveedor ([R18] art. 4).
- Cada negocio tiene su autorización del SRI, sus puntos de emisión y su numeración.
- Quien venda (Mateo con su RUC o una sociedad) abre un establecimiento exclusivo con el CIIU J62021002 **antes de la primera venta** (2.12).
- Cada restaurante cliente pone ese RUC en «RUC Proveedor». Si El Ojo del Amo también debería ponerlo al pasar a usar un sistema que se comercializa es DUDOSO.
- Contrato de encargado del tratamiento con cada restaurante (LOPDP; el número de artículo no se verificó) y garantías para la transferencia internacional.
- El IVA de la venta del software, con el contador.

---

## 6. Preguntas para el contador

1. **¿El RUC es de persona natural o de sociedad, y en qué régimen está: general, RIMPE emprendedor o RIMPE negocio popular?**
   - *Por qué importa:* define la leyenda RIMPE, si se cobra IVA (el negocio popular vende con 0 %), si hay que emitir en todas las ventas y el tamaño de las multas (2.1 y 2.9).
   - *Mientras tanto asumimos:* factura electrónica con IVA, sin leyenda RIMPE; el régimen queda como campo configurable.
   - *Qué cambia:* emprendedor → leyenda «CONTRIBUYENTE RÉGIMEN RIMPE». Negocio popular → puede seguir con notas de venta en papel, o emitir facturas electrónicas con IVA 0 % y su leyenda. General → sin leyenda.
2. **¿Está obligado a llevar contabilidad? ¿Es contribuyente especial o agente de retención, y con qué número de resolución?**
   - *Por qué importa:* van en el XML y en el RIDE, y cambian la multa (7 / 10 RBU frente a 4 / 5).
   - *Mientras tanto asumimos:* no obligado, no especial y no agente; los tres campos quedan configurables.
   - *Qué cambia:* solo datos de Configuración; el diseño no cambia.
3. **¿El Ojo del Amo consta en el catastro turístico del Ministerio de Turismo, con la LUAF vigente?**
   - *Por qué importa:* si consta, aplicar el 8 % en los días decretados es obligatorio, **incluido hoy** (Decreto 513, 9 a 11 de octubre). Si no consta y lo aplica, paga la diferencia con intereses y multas (2.2).
   - *Mientras tanto asumimos:* no consta; el 8 % queda apagado.
   - *Qué cambia:* se enciende «catastro turístico», se cargan los decretos y conviene revisar cómo se facturó este feriado.
4. **¿Su categoría le permite o le obliga a cobrar el 10 % de servicio?**
   - *Por qué importa:* la propina va fuera de la base del IVA, en su propio campo, y la carta tendría que mostrarla (2.3).
   - *Mientras tanto asumimos:* no se cobra; `propina` = 0.00.
   - *Qué cambia:* se activa el 10 % en Configuración, se muestra en la carta y en el checkout (con textos en `messages`), y su reparto entre trabajadores queda fuera del sistema.
5. **¿Qué establecimientos están activos en el RUC y qué puntos de emisión ya se usan (caja, Facturador SRI, talonario)?**
   - *Por qué importa:* la web necesita un punto exclusivo; un número repetido da el error 45 (2.10).
   - *Mientras tanto asumimos:* establecimiento 001; el punto de la web y el de respaldo se eligen entre los libres.
   - *Qué cambia:* solo la Configuración.
6. **¿El restaurante ya figura como emisor electrónico autorizado, tiene convenio de débito y ha usado el ambiente de pruebas?**
   - *Por qué importa:* sin autorización sale el error 37; sin convenio, la solicitud se rechaza (2.10).
   - *Mientras tanto asumimos:* está autorizado de oficio en producción y falta pedir el ambiente de pruebas.
   - *Qué cambia:* el orden de los trámites de la sección 7.
7. **¿Quién es el titular de la firma `.p12`, la tiene en archivo, lleva el RUC y cuándo vence?**
   - *Por qué importa:* debe ser del emisor y con RUC; si el RUC es de una sociedad, se usa la del representante legal o una de «miembro de empresa» (2.11).
   - *Mientras tanto asumimos:* no hay firma en archivo; hay que comprarla.
   - *Qué cambia:* el costo y el tiempo del trámite 4.
8. **¿Está bien calcular la base como precio de la carta / (1 + tarifa), redondeando por línea? ¿Cómo manejamos una diferencia de ±0,01 con el precio de la carta?**
   - *Por qué importa:* si no cuadra, el SRI rechaza (error 52), y facturar un valor distinto del real cuenta como «no transmitido» (2.2 y 2.9).
   - *Mientras tanto asumimos:* el método de 3.9.
   - *Qué cambia:* el cálculo de `prepare_invoice` y sus pruebas.
9. **En los días del 8 %, ¿se mantiene el precio de la carta o baja para el cliente?**
   - *Por qué importa:* cambia lo que se cobra y lo que la web muestra esos días (3.9).
   - *Mientras tanto asumimos:* no aplica mientras el local no conste en el catastro (pregunta 3).
   - *Qué cambia:* el precio mostrado en esos días, calculado en SQL.
10. **¿El tope de USD 50 para consumidor final se compara contra el total con propina?**
    - *Por qué importa:* la norma dice «transacción» y el Facturador del SRI dice «valor de la factura» (2.4).
    - *Mientras tanto asumimos:* sí, contra `importeTotal`.
    - *Qué cambia:* el valor que compara `sri_invoice_amount` (desde la revisión de P2 de 3.3, el mismo importe en `prepare_invoice`, `confirm_payment`, `create_order` y el cuadro «Cobrar»).
11. **¿Cómo distinguimos al cobrar una tarjeta de débito (16) de una de crédito (19)? ¿Transferencias y depósitos van como 20? ¿Aceptamos pagos divididos?**
    - *Por qué importa:* `formaPago` es obligatorio (2.5).
    - *Mientras tanto asumimos:* efectivo 01, transferencia 20 y, con tarjeta, el cajero elige débito o crédito.
    - *Qué cambia:* los métodos de pago del pedido.
12. **Con sistema propio, ¿qué va en «RUC Proveedor»: nada o el RUC del propio restaurante? ¿Conviene una consulta escrita al SRI? ¿Cambia algo si el sistema lo desarrolla una persona distinta del titular del RUC?**
    - *Por qué importa:* el Anexo 26 habla de sistemas «de terceros» y nadie ha aclarado el caso del sistema propio (2.12, DUDOSO).
    - *Mientras tanto asumimos:* no se incluye; queda configurable.
    - *Qué cambia:* un interruptor y un RUC en Configuración.
13. **¿Hay un talonario preimpreso autorizado para fuerza mayor? ¿Sigue vigente el tope del 5 % de la emergencia eléctrica?**
    - *Por qué importa:* es el único respaldo legal si el SRI se cae por horas (2.6).
    - *Mientras tanto asumimos:* tope del 1 %.
    - *Qué cambia:* el procedimiento de contingencia del local.
14. **¿Cada cuánto declara IVA: cada mes o cada semestre?**
    - *Por qué importa:* define los cortes de los reportes que el panel le preparará.
    - *Mientras tanto asumimos:* cada mes, que es la regla general del art. 67 de la LORTI (2.1).
    - *Qué cambia:* los filtros del reporte.
15. **¿Cuándo prefiere que se emita la factura: al pagar o al entregar? ¿Qué hacemos si un pedido a consumidor final se cancela después de facturado?**
    - *Por qué importa:* la factura a consumidor final ya no se anula ni admite nota de crédito (2.4).
    - *Mientras tanto asumimos:* al pagar, o al entregar si se cobra contra entrega; nunca antes.
    - *Qué cambia:* el disparador del envío automático de H26.
16. **Si más adelante se vende el sistema: ¿quién lo vende, con qué IVA se factura la suscripción y cómo se hace el registro J62021002?**
    - *Por qué importa:* el registro va antes de la primera venta (2.12).
    - *Mientras tanto asumimos:* no se vende; se ve en H39c.
    - *Qué cambia:* H39c.

---

## 7. Trámites del dueño, en orden

| # | Trámite | Dónde | Tiempo aproximado | Costo aproximado | Estado del dato |
|---|---|---|---|---|---|
| 1 | Reunión con el contador con las preguntas de la sección 6 | — | 1 reunión | Honorarios del contador (no investigado) | — |
| 2 | Revisar «Consulta de emisores autorizados» y que el convenio de débito esté registrado | SRI en Línea → Facturación electrónica | Minutos | Gratis | CONFIRMADO [SRI-FE]; [F] §4.3 |
| 3 | Si falta, registrar el convenio de débito (Res. NAC-DGERCGC18-00000108) | SRI | No investigado | No investigado | CONFIRMADO que se exige |
| 4 | Comprar la firma `.p12` **con RUC**, o revisar la vigente y anotar su vencimiento | Una entidad acreditada (tabla de abajo) | No investigado | USD 21 a 36 aprox. | Ver tabla |
| 5 | Pedir la autorización del **ambiente de pruebas** | SRI en Línea → Facturación electrónica → Pruebas → Autorización → «Solicitud de emisión» | Al momento (PDF de respuesta) | Gratis | PROBABLE [G-AUT]; CONFIRMADO que es gratis y obligatoria [F] §4.3 |
| 6 | Elegir con el contador el punto de emisión de la web y el de respaldo | — | En la reunión | Gratis | PROBABLE que no requiere trámite (2.10) |
| 7 | Cargar la firma y su clave en Configuración → Facturación, **él mismo, nunca por el chat** | Panel | Minutos | — | Diseño (4.3) |
| 8 | Cuenta del proveedor de correo con el dominio verificado (DR25) | Proveedor de correo | — | Plan gratuito, según `docs/21` | Recomendación |
| 9 | Prueba del dueño (P6): 5 facturas en pruebas, cancelar una para ver su nota de crédito y revisar el RIDE en su correo | Panel | 1 sesión | Gratis | `docs/21` |
| 10 | Tener un talonario preimpreso autorizado para fuerza mayor | Imprenta autorizada | No investigado | No investigado | CONFIRMADO que se permite hasta el 1 % |
| 11 | Si consta en el catastro turístico: mantener la LUAF vigente y cargar cada decreto del 8 % en el panel | Quito Turismo y panel | Entre 1 y 10 días de aviso por decreto | No investigado | PROBABLE |
| 12 | Confirmar o pedir la autorización de **producción** | SRI en Línea | Al momento | Gratis | CONFIRMADO: vigencia indefinida |
| 13 | Supervisar la primera factura real y verificarla en el portal del SRI | Portal del SRI | Minutos | — | `docs/21` H27 |
| 14 | Renovar la firma antes de que venza (el panel avisa) | La misma entidad | No investigado | Registro Civil: USD 20,70 la renovación | PROBABLE |
| 15 | **Solo si se vende:** registrar el establecimiento J62021002 antes de la primera venta | Agencia del SRI, en persona | No investigado | No investigado | PROBABLE (un blog) |

**Precios del archivo `.p12` en 2026**

| Entidad | Precio | Vigencia | Estado | Fuente (fecha) |
|---|---|---|---|---|
| Registro Civil (tercero vinculado del BCE) | USD 31,05 la primera vez y USD 20,70 la renovación, con IVA | 2 años | PROBABLE (oficial, pero la página es de 2025) | [GOB-RC] (14/01/2025) |
| BCE | La página oficial no da montos; otra fuente dice USD 22 + IVA = 25,30 | 2 años | DUDOSO (choca con el valor del Registro Civil) | [GOB-BCE] (19/12/2025); [FACTUPLAN] (27/05/2026) |
| ICERT-EC (Consejo de la Judicatura) | USD 27,60 con IVA | 2 años | DUDOSO | [FIRMAR] (16/09/2026) |
| Uanataca y Namirial | USD 23,60 (1 año) y 35,90 (2 años), con IVA | 1 o 2 años | DUDOSO (tienda del mismo sitio que publica la tabla) | [FIRMAR] (16/09/2026) |
| Security Data | «Desde USD 35»; su lista oficial es de 2020 | 1 a 3 años | DUDOSO | [FACTUPLAN] (27/05/2026) |
| ANF AC | «Desde USD 30» | 1 a 3 años | DUDOSO | [FACTUPLAN] (27/05/2026) |
| Lazzate, Datil y Eclipsoft | No se hallaron precios | — | DUDOSO | — |

Hay unas 13 o 14 entidades acreditadas por ARCOTEL; no se halló una lista oficial de 2026 (PROBABLE, [VIS-FIRMA] 21/07/2025; [DE-FIRMA] sin fecha).

---

## 8. Riesgos y fuentes

### 8.1 Riesgos

| Riesgo | Qué pasa | Cómo se mitiga |
|---|---|---|
| Factura a consumidor final con un error | No se anula ni se corrige (2.4). | Se emite solo con la venta firme; todo se valida en SQL antes de firmar; el panel pide confirmación en los casos dudosos. |
| Transmisión tardía | Hasta 10 RBU (USD 4.820) por comprobante, si es sociedad u obligado (2.9). | Envío inmediato, cola, alertas y bitácora de cada intento como evidencia. |
| Valores distintos de la venta real | Cuenta como «no transmitido» (2.9). | Montos calculados y congelados en Postgres desde el pedido; nada viene del navegador. |
| 8 % mal aplicado | IVA no cobrado, más intereses y multas (2.2). | Apagado por defecto; tabla de tarifas por fecha con su decreto; pregunta 3. |
| Firma vencida | No se puede facturar. | Aviso con días configurables y bloqueo claro en la cola. |
| Fuga del `.p12` o su clave | Alguien podría firmar a nombre del restaurante. | Vault, solo `service_role`, nunca en registros ni en el chat; fuera de la base va al firmador (`sri-invoices` la pide con `signing_certificate_for` para cada factura que firma) y, cifrada con age, dentro de los respaldos (R38, F-185), salvo las carpetas de antes de publicar que quedaron en claro en la laptop hasta el 28-oct (F-234, `docs/08`); si se expone ella, la clave `service_role`, la URL de la base, la llave privada de age o una de esas carpetas, se reemplaza por una firma nueva (regla 11, `docs/30` §8.2). |
| El SRI se cae | No se puede transmitir; no hay exención clara (2.6, DUDOSO). | Cola, talonario del 1 % y Facturador SRI solo si el caído es nuestro sistema. |
| Librerías de un solo mantenedor | Un cambio o un error de firma. | Versión exacta fijada, código de firma leído, pruebas contra `celcer`. |
| CPU de la Edge Function (2 s) | La firma no termina. | Medido el 20-oct: ~75 ms por factura con el `.p12` ya rearmado; tandas de 5 (§3.8). Plan B en Node (DR28) solo si crece. |
| SHA1 | WebCrypto lo desaconseja [MDN]. | Firmar con node-forge; revisar la ficha antes de cada fase por si cambia el algoritmo. |
| La ficha cambia seguido | Cuatro versiones entre mar-2025 y jul-2026 (2.31 a 2.34). | Revisar la versión vigente al empezar H25, H26, H27 y antes de producción. |
| `create_order` rechaza RUC válidos de sociedades | Un cliente no puede pedir factura. | Revisión en H25 (5.0, punto 7). |
| El correo cae en spam | La entrega no cuenta si no llegan XML y RIDE (2.8). | Dominio propio con SPF y DKIM (DR25). |
| Datos personales | La base está en Estados Unidos (`us-east-1`) desde D122; antes en Canadá (`ca-central-1`). | Garantías de transferencia y términos v3 en H27 (2.13). |
| Régimen distinto del supuesto | Cambian leyendas, IVA o hasta el tipo de comprobante. | Pregunta 1 antes de H25; todo configurable. |
| Facturar en dos lados (3.1) | Desde la fila 3.1 **cada cobro** emite su factura: si el local factura también con otra caja, el Facturador SRI o un talonario, la venta queda facturada dos veces. | Pregunta al dueño (bloque 3, pregunta 1): por defecto este sistema factura todo; «Descartar» (fila 3.2) deja constancia de lo facturado aparte. |
| Facturación encendida sin firma vigente (3.1) | Cada cobro numera una factura que queda en cola, con un intento cada 15 minutos. | Antes de publicar 3.1, una lectura de producción (con permiso) de `module_facturacion`; apagarlo hasta tener la firma real (fila 9.4) si conviene. |

### 8.2 Pendientes por verificar

- El texto oficial de la Res. NAC-DGERCGC26-00000027 en el Registro Oficial, y si el Anexo 26 alcanza a los sistemas propios.
- Si el SRI acepta hoy SHA-256 o C14N exclusiva. Hasta saberlo, se usa lo del Anexo 14: SHA1 y C14N inclusiva.
- Si sigue vigente la emergencia eléctrica y, con ella, el tope del 5 %.
- Si el SRI ya publicó la lista de proveedores de octubre de 2026.
- El precio vigente de la firma del BCE.
- La Circular NAC-DGECCGC25-00000006 en su texto original.
- La publicación del D.E. 513 en el Registro Oficial y el número de R.O. de la Res. NAC-DGERCGC26-00000027.
- Si el 10 % de servicio sigue vigente y para qué categorías.
- El número de artículo de la LOPDP sobre el encargado del tratamiento.
- En el spike: Vault con el `.p12`, `.p12` con cifrado moderno, la CPU y los sobres SOAP contra `celcer`.

**Revisión del flujo completo (29-oct, D77 y D78).** El frente t7 de la orden del 29-oct leyó el flujo de punta a punta, del cobro al correo: `prepare_invoice` (el correo del comprador solo si no es consumidor final), `invoice_for_signing` (trae el remitente y la copia de hoy), `jobs_post` y `jobs_dispatch`, y en `sri-invoices` el paso de entrega, el transporte del correo y «Reenviar el correo»; su plan revisó además la cola y los reintentos, el XML, la firma y el RIDE, las notas de crédito, Gerencia → Facturación, Mis pedidos y la conservación de 7 años, sin hallazgos nuevos. Lo que no estaba como lo decía este documento lo corrigieron D77 y D78 (F-311 a F-314 y F-336). En la base local del dueño ese día: 4 correos enviados y 42 «sin correo del comprador» (a consumidor final no se manda), ninguno «sin proveedor» (en local va a Mailpit), y 2 facturas de pruebas en cola que el reloj no manda porque falta el token del despertador en Vault (F-336). Queda por verificar con el servidor de funciones reiniciado: una factura de prueba con la copia puesta, para ver en Mailpit el BCC (la API de Mailpit sí lo acepta como lista de direcciones: se probó con un mensaje que se borró). No se revisó producción: su correo de salida y los secretos de Vault (`jobs_base_url`, `jobs_dispatch_token`, `RESEND_API_KEY`) van en la lista de control antes de pasar.

### 8.3 Fuentes

**Oficiales**

| ID | Fuente | Fecha | URL |
|---|---|---|---|
| F | SRI, Ficha técnica de comprobantes electrónicos, esquema offline, v2.34 | 27/07/2026 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/f8d9bb36-5632-4f96-b463-b9265b55338c/FICHA%20TE%CC%81CNICA%20COMPROBANTES%20ELECTRO%CC%81NICOS%20ESQUEMA%20OFFLINE%20Versio%CC%81n%202.34.pdf |
| XSD-F | SRI, XML y XSD de factura (1.0.0 a 2.1.0) | feb-2022 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/05546998-6f29-4870-be3b-62650f312a6c/XML%20y%20XSD%20Factura.zip |
| XSD-NC | SRI, XML y XSD de nota de crédito (1.0.0 y 1.1.0) | feb-2022 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/dfc944cd-5f18-4433-a626-3cc64cfc4549/XML%20y%20XSD%20Nota%20de%20Cr%c3%a9dito.zip |
| R | Reglamento de Comprobantes de Venta, Retención y Documentos Complementarios (D.E. 430), codificación del SRI | última modificación 29/12/2023 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf |
| L | Ley de Régimen Tributario Interno, codificación del SRI | última reforma 01/04/2026 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf |
| P | SRI, página RIMPE | sin fecha | https://www.sri.gob.ec/rimpe |
| B046 | SRI, Boletín NAC-COM-24-046 (RIMPE) | 08/08/2024 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/b16f977b-e36b-44c4-942d-35104cbdd59d/BOLETI%CC%81N%20046%20-%20RESOLUCI%C3%93N%20DEL%20SRI%20ESTABLECE%20CONDICIONES%20CLARAS%20PARA%20EL%20R%C3%89GIMEN%20SIMPLIFICADO%20RIMPE.pdf |
| B072 | SRI, Boletín NAC-COM-25-072 (transmisión obligatoria) | 30/12/2025 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/871db08d-cefa-467e-b418-4e4b24427334/BOLET%C3%8DN%20072%20-%20SRI%20FORTALECE%20LA%20MODERNIZACI%C3%93N%20TRIBUTARIA%20CON%20LA%20TRANSMISI%C3%93N%20OBLIGATORIA%20DE%20COMPROBANTES%20DE%20VENTA.pdf |
| R18 | Res. NAC-DGERCGC18-00000233, normas de comprobantes electrónicos (texto original; copia del Ministerio, que advierte posibles errores de transcripción) | RO 255, 2.º Supl., 05/06/2018 | https://www.economicoproductivo.gob.ec/wp-content/uploads/downloads/2020/10/NORMAS_PARA_LA_EMISION_DE_COMPROBANTES_DE_VENTA_ELECTRONICOS.pdf |
| R22 | Res. NAC-DGERCGC22-00000010 (tarifa reducida para turismo) | 09/02/2022 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=7eb4a5dd-e705-431c-ad11-a4ceb50ae248&nombre=NAC-DGERCGC22-00000010.pdf |
| R23 | Res. NAC-DGERCGC23-00000005 (fecha de emisión y tarifa reducida) | 15/02/2023 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=33db5c92-3131-4183-8ed5-bcb391f427b6&nombre=NAC-DGERCGC23-00000005.pdf |
| R24a | Res. NAC-DGERCGC24-00000022 (sanciones) | 06/06/2024 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=02272baf-02db-4b03-bf07-67b85a46629b&nombre=NAC-DGERCGC24-00000022.pdf |
| R24b | Res. NAC-DGERCGC24-00000035 (reforma de emisión y transmisión; texto alojado por Asobanca) | 30/10/2024 | https://asobanca.org.ec/wp-content/uploads/2024/11/Res.-NAC-DGERCGC24-00000035-Reforma-normas-emision-entrega-y-transmision-comprobantes-electronicos.pdf |
| R25a | Res. NAC-DGERCGC25-00000014 (anulación y tiempo real) | 27/06/2025; RO 70, 3.er Supl., 30/06/2025 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=137046a6-787c-47fb-a2d7-176595d292dc&nombre=NAC-DGERCGC25-00000014.pdf (copia firmada: https://guru-soft.com/wp-content/uploads/2025/07/NAC-DGERCGC25-00000014-2.pdf) |
| R25b | Res. NAC-DGERCGC25-00000017 | 29/07/2025 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=e98fc8a6-299e-4ea9-8de7-2f6c70dbb4f5&nombre=NAC-DGERCGC25-00000017.pdf |
| SRI-FE | SRI, página «Facturación electrónica» | consultada 09/10/2026 | https://www.sri.gob.ec/facturacion-electronica |
| SRI-FS | SRI, página «Facturador SRI» | consultada 09/10/2026 | https://www.sri.gob.ec/facturador-sri |
| G-AUT | SRI, Guía para solicitar la autorización de emisión | 25/04/2020 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/522a42ed-89c4-4ecd-978f-88c1afcd926c/Gu%c3%ada%20para%20solicitar%20autorizaci%c3%b3n%20de%20emisi%c3%b3n%20de%20comprobantes%20electr%c3%b3nicos%2025042020%5b3052%5d%20(1)-1.pdf |
| G-ANUL | SRI, Guía de anulación de comprobantes electrónicos | mar-2025 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/c97242e6-c271-4eb8-8f6a-f687313118ba/Guia%20para%20contribuyentes%20de%20anulaci%c3%b3n%20de%20comprobantes%20electr%c3%b3nicos.pdf |
| M-FSRI | SRI, Manual de usuario del Facturador SRI | posterior a sep-2023 | https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/016ec0eb-6c25-445c-b929-6ca971cf1df1/Manual%20de%20usuario%20-%20facturador_SRI.pdf |
| GOB-PRU | gob.ec, autorización del ambiente de pruebas | act. 10/03/2022 | https://www.gob.ec/sri/tramites/autorizacion-ambientes-pruebas-comprobantes-electronicos |
| GOB-PROD | gob.ec, autorización del ambiente de producción | act. 10/03/2022 | https://www.gob.ec/sri/tramites/autorizacion-ambientes-produccion-comprobantes-electronicos |
| GOB-RC | gob.ec, Registro Civil, certificado de firma en archivo | act. 14/01/2025 | https://www.gob.ec/dgrcic/tramites/adquisicion-certificado-firma-electronica-archivo |
| GOB-BCE | gob.ec, BCE, emisión y renovación de certificados | act. 19/12/2025 | https://www.gob.ec/bce/tramites/emision-renovacion-certificados-digitales-firma-electronica |
| GOB-ICERT | gob.ec, ICERT-EC, persona jurídica y miembro de empresa | sin fecha | https://www.gob.ec/cj/tramites/emision-certificado-firma-electronica-persona-juridica-contenedor-token-archivo-pkcs12-remoto-hsm-parte-entidad-certificacion-consejo-judicatura-icert-ec y https://www.gob.ec/cj/tramites/emision-certificado-firma-electronica-miembro-empresa-contenedor-token-archivo-pkcs12-remoto-hsm-parte-entidad-certificacion-consejo-judicatura-icert-ec |
| SPDP-24 | Res. SPDP-SPDP-2024-0002-R, que transcribe el art. 7 de la LOPDP (alojada por Asobanca) | 2024 | https://asobanca.org.ec/wp-content/uploads/2024/09/Res.-SPDP-SPDP-2024-0002-R-Guia-Tecnica-Obligatoria-para-el-registro-de-los-apoderados-especiales-1-64-70.pdf |
| CC | Documento de la Corte Constitucional que cita el art. 10 de la LOPDP | sin fecha verificada | https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/e2NhcnBldGE6J2VzY3JpdG8nLCB1dWlkOicwZTE5OGNhZi01NTU1LTQ3YmMtYjRlZi1jMDYzMTM5OTZkYjUucGRmJ30= |
| FIELWEB | Res. MPCEIP-MPCEIP-2024-0038-A, que cita la Ley de Defensa del Consumidor | 2024 | https://www.fielweb.com/App_Themes/InformacionInteres/MPCEIP-MPCEIP-2024-0038-A.pdf |
| GOB-CAT | gob.ec, emisión del catastro turístico nacional (responsable: MDEP) | act. 29/09/2025 | https://www.gob.ec/mpcei/tramites/emision-catastro-turistico-nacional-actividades-modalidades-turisticas-centros-turisticos-comunitarios |
| WSDL | WSDL de `celcer` (recepción, autorización y consulta), consultados en vivo | 09/10/2026 | https://celcer.sri.gob.ec/comprobantes-electronicos-ws/RecepcionComprobantesOffline?wsdl, https://celcer.sri.gob.ec/comprobantes-electronicos-ws/AutorizacionComprobantesOffline?wsdl y https://celcer.sri.gob.ec/comprobantes-electronicos-ws/ConsultaComprobante?wsdl |

**Técnicas**

| ID | Fuente | Fecha | URL |
|---|---|---|---|
| SUPA-DEP | Supabase, dependencias de Edge Functions | consultada 09/10/2026 | https://supabase.com/docs/guides/functions/dependencies |
| SUPA-LIM | Supabase, límites de Edge Functions | consultada 09/10/2026 | https://supabase.com/docs/guides/functions/limits |
| MDN | MDN, RsaHashedImportParams | 24/06/2025 | https://developer.mozilla.org/en-US/docs/Web/API/RsaHashedImportParams |
| NPM | Registro npm y API de GitHub para las librerías de 5.2 (`ec-sri-invoice-signer`: https://github.com/bryancalisto/ec-sri-invoice-signer; `osodreamer-sri-xml-signer`: https://github.com/JoseGusnay/osodreamer-sri-xml-signer; `sri-ec`: https://github.com/JonathanTeran/teran-sri-ec-node; `@betalyx/facturacion-ec`: https://www.npmjs.com/package/@betalyx/facturacion-ec; `facturacion-electronica-ec`: https://www.npmjs.com/package/facturacion-electronica-ec; `open-factura`: https://github.com/miguelangarano/open-factura; `factura-electronica-ec-ride`: https://www.npmjs.com/package/factura-electronica-ec-ride; `xadesjs`: https://github.com/PeculiarVentures/xadesjs) | consultados 09/10/2026 | (en la celda) |
| PYPI | `sri-xades-signer` en PyPI | sin fecha clara | https://pypi.org/project/sri-xades-signer/ |

**Prensa, firmas de abogados y blogs** (no son norma; se usan para fechas, decretos y contexto)

| ID | Fuente | Fecha | URL |
|---|---|---|---|
| NMS-22 | NMS Law, circular del SRI sobre comprobantes | 02/10/2022 | https://nmslaw.com.ec/blog/2022/10/02/circular-sri-comprobantes-vigencia/ |
| NMS-25a | NMS Law, vigencia del IVA en 2026 | 29/12/2025 | https://nmslaw.com.ec/blog/2025/12/29/sri-ecuador-vigencia-iva/ |
| NMS-25b | NMS Law, reforma de la anulación | 04/08/2025 | https://nmslaw.com.ec/blog/2025/08/04/sri-reforma-reglas-anulacion-comprobantes-electronicos-ecuador/ |
| NMS-26a | NMS Law, anulación en 2026 | 04/01/2026 | https://nmslaw.com.ec/blog/2026/01/04/anulacion-comprobantes-electronicos-2026-ecuador/ |
| NMS-26b | NMS Law, norma de la SPDP sobre transferencias | 02/02/2026 | https://nmslaw.com.ec/blog/2026/02/02/spdp-transferencias-comunicaciones-datos-personales-ecuador-internacionales/ |
| NMS-26c | NMS Law, registro de proveedores | 03/08/2026 | https://nmslaw.com.ec/blog/2026/08/03/registro-obligatorio-proveedores-sistemas-facturacion-electronica-ecuador/ |
| EXP-25 | Expreso, sigue el 15 % de IVA | dic-2025 | https://www.expreso.ec/actualidad/economia/sri-ante-la-ausencia-de-un-nuevo-decreto-seguira-rigiendo-el-15-de-iva-269423.html |
| ED-25a | El Diario, IVA del 15 % en 2026 (cita el art. 141, no el D.E. 213) | 29/12/2025 | https://www.eldiario.ec/centro/iva-ecuador-15-por-ciento-2026-20251229/ |
| EU-25 | El Universo, circular del IVA del 15 % (cita el art. 141 y el D.E. 213) | 29/12/2025 | https://www.eluniverso.com/noticias/economia/iva-tarifa-15-sri-circular-2025-nota/ |
| ED-26 | El Diario, transmisión en tiempo real | 05/01/2026 | https://www.eldiario.ec/centro/en-que-consiste-la-nueva-resolucion-vigente-del-sri-sobre-la-transmision-en-tiempo-real-de-comprobantes-electronicos-20260105/ |
| ED-SBU | El Diario, salario básico de USD 482 en 2026 | 15/12/2025 | https://www.eldiario.ec/ecuador/el-salario-basico-unificado-de-ecuador-sera-de-482-dolares-para-2026-el-aumento-es-de-12-dolares-15122025/ |
| EU-SBU | El Universo, salario básico 2026 | sin fecha exacta | https://www.eluniverso.com/noticias/economia/salario-basico-unificado-2026-482-ecuador-servicio-incrementos-multas-nota/ |
| EXP-SBU | Expreso, el Ministerio del Trabajo fija el SBU 2026 por acuerdo | dic-2025 | https://www.expreso.ec/actualidad/economia/alario-basico-unificado-2026-ministerio-del-trabajo-fijo-el-nuevo-monto-con-acuerdo-267925.html |
| PRI-513 | Primicias, IVA del 8 % en el feriado de octubre | 29/09/2026 | https://www.primicias.ec/economia/ecuador-reduccion-iva-feriado-octubre-turismo-guayaquil-133715/ |
| COM-513 | El Comercio, reducción del IVA en el feriado de octubre | 2026 (fecha exacta no vista) | https://www.elcomercio.com/actualidad/negocios/daniel-noboa-reduce-iva-durante-feriado-octubre-quienes-aplica/ |
| TEL-513 | Teleamazonas, IVA del 8 % desde el 9 de octubre | 2026 | https://www.teleamazonas.com/actualidad/noticias/ecuador/noboa-reduce-iva-8-feriado-9-octubre-129180/ |
| LEX-513 | Lexis (editorial jurídica), D.E. 513 | 29/09/2026 | https://www.lexis.com.ec/noticias/presidente-noboa-decreta-iva-del-8-para-turismo-en-feriado-de-octubre |
| TEL-AP | Teleamazonas, la Ley de Áreas Protegidas quita el límite de días del 8 % | jul-2025 | https://www.teleamazonas.com/actualidad/noticias/economia/reduccion-iva-feriados-gobierno-ley-areas-protegidas-98774/ |
| ED-271 | El Diario, D.E. 271 (Año Nuevo) | 30/12/2025 | https://www.eldiario.ec/centro/gobierno-reduce-iva-al-8-en-servicios-turisticos-para-feriado-de-ano-nuevo-2026-20251230/ |
| LEX-304 | Lexis, D.E. 304 (Carnaval) | feb-2026 | https://www.lexis.com.ec/noticias/decreto-ejecutivo-304-reduccion-del-iva-para-el-sector-turistico-durante-el-feriado-de-carnaval-2026 |
| VIS-348 | Vistazo, D.E. 348 (Semana Santa) | 31/03/2026 | https://www.vistazo.com/actualidad/nacional/2026-03-31-feriado-viernes-santo-daniel-noboa-reduce-iva-8-para-sector-turistico-HL10821969 |
| VIS-368 | Vistazo, D.E. 368 (Día del Trabajo) | 27/04/2026 | https://www.vistazo.com/actualidad/nacional/2026-04-27-daniel-noboa-ordena-reduccion-iva-feriado-actividades-AI10906305 |
| PRI-391 | Primicias, D.E. 391 (24 de Mayo) | 22/05/2026 | https://www.primicias.ec/economia/decreto391-iva-impuesto-feriado-24mayo-ecuador-presidente-daniel-noboa-123469/ |
| VIS-465 | Vistazo, Decreto 465 | 04/08/2026 | https://www.vistazo.com/actualidad/2026-08-04-daniel-noboa-reduce-iva-feriado-descuento-FF11146157 |
| EXP-465 | Expreso, cómo aplica el IVA del 8 % (Registro de Turismo y LUAF) | 06/08/2026 | https://www.expreso.ec/tramites-y-servicios/decreto-465-como-solicitar-iva-8-feriado-10-agosto-ecuador-291624.html |
| EU-CAT | El Universo, el 8 % solo para establecimientos del catastro | 22/05/2024 | https://www.eluniverso.com/noticias/economia/iva-feriado-ecuador-catastro-establecimientos-turismo-nota |
| LEX-SPDP | Lexis, R.O. 225 (3.er Supl.) con la norma de transferencias de la SPDP | 13/02/2026 | https://www.lexis.com.ec/noticias/registro-oficial-del-dia-superintendencia-expide-norma-general-sobre-transferencias-nacionales-e-internacionales-de-datos-personales |
| PRI-CF | Primicias, facturas a consumidor final | 2022 | https://primicias.ec/noticias/economia/facturas-consumidor-final |
| PRI-MUL | Primicias, multas y clausura | dic-2023 | https://primicias.ec/noticias/economia/reforma-tributaria-multas-sanciones-facturas-clausura |
| PRI-PROV | Primicias, registro de proveedores | 28/07/2026 | https://www.primicias.ec/economia/sri-facturacion-electronica-proveedores-contribuyentes-registro-comprobantes-129013/ |
| DE-06 | Derecho Ecuador, Registro Oficial del 05/06/2006 (10 % de servicio) | 05/06/2006 | https://derechoecuador.com/registro-oficial-5-de-junio-del-2006-suplemento/ |
| DE-FIRMA | Derecho Ecuador, firma electrónica | sin fecha | https://derechoecuador.com/firma-electronica/ |
| VIS-FIRMA | Vistazo, firma electrónica | 21/07/2025 | https://www.vistazo.com/enfoque/2025-07-21-firma-electronica-tramites-identidad-digital-ecuador-DH9801360 |
| VIS-PROV | Vistazo, proveedores de facturación | 30/07/2026 | https://www.vistazo.com/negocios/economia/2026-07-30-proveedores-sistemas-facturacion-electronica-deberan-registrarse-sri-ecuador-NC11138036 |
| MOORE | Moore Ecuador, Conectados n.º 168 | sep-2026 (PDF del 03/09/2026) | https://ec.moore-global.com/wp-content/uploads/sites/12/2026/09/Conectados-Moore-No.-168-SRI-crea-el-Registro-de-Proveedores-de-Sistemas-Informaticos-y-Servicios-de-Facturacion-Electronica.pdf |
| BURO | Buró Tributario, resumen de la Res. 26-27 | 28/07/2026 | https://burotributario.com.ec/el-sri-mediante-la-resolucion-no-nac-dgercgc26-00000027-establece-normas-para-el-registro-de-proveedores-de-sistemas-informaticos-o-servicios-de-facturacion-electronica-en-el-ruc/ |
| AVL | AVL Abogados, alerta sobre el registro de proveedores | jul–ago 2026 | https://avl.com.ec/el-sri-crea-el-registro-de-proveedores-de-sistemas-informaticos-y-de-servicios-de-facturacion-electronica/ |
| BC | Boletín Contable (blog) | 29/07/2026, act. 07/09/2026 | https://boletincontable.com/2026/07/29/proveedores-facturacion-electronica-registro-sri/ |
| COBRA | Cobra (blog de un proveedor) | 26/08/2026 | https://facturacobra.com/blog/registro-proveedor-facturacion-electronica-sri-j62021002/ |
| CYP | Coronel & Pérez (blog) | 2026 | https://coronelyperez.com/blog-coronel-perez-ecuador/derecho-tributario/registro-proveedores-facturacion-electronica-sri/ |
| MERC-PROV | El Mercurio, registro de proveedores (dice «60 días hábiles») | 28/07/2026 | https://elmercurio.com.ec/nacional/2026/07/28/sri-registro-ruc-proveedores-facturacion-electronica-ecuador/ |
| MERC-MANT | El Mercurio, mantenimiento del SRI del sábado 5 de septiembre (leída el 09/10/2026) | 03/09/2026 | https://elmercurio.com.ec/?p=1277810 |
| PRI-MANT | Primicias, mantenimiento del SRI del sábado 3 de octubre | 03/10/2026 | https://www.primicias.ec/economia/sri-online-mantenimiento-programado-acceso-servicios-facturacion-134058/ |
| FIRMAR | firmar.ec, precios (revendedor) | 16/09/2026 | https://firmar.ec/precios/ |
| FACTUPLAN | Factuplan, cómo obtener la firma (blog) | 27/05/2026 | https://factuplan.com.ec/blog/como-obtener-firma-electronica-sri |
| BLOG-SRI | facturadorsri.com (blog) | 2025–2026 | https://facturadorsri.com/blog/que-hacer-sri-caido-facturar-urgente |

Los textos extraídos de los PDF oficiales quedaron fuera del repositorio, en la carpeta temporal de la sesión del 2026-10-09.
