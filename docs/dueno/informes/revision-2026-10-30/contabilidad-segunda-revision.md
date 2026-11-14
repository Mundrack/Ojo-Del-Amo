# Contabilidad · segunda revisión contra la norma (3-nov-2026)

Tu respuesta 7 del 30-oct: «lo que diga la ley… revisado, contrastado y recontra revisado; revisar
bien todo lo de contabilidad porque esto es penal». Esta es esa segunda revisión, hecha en el lote 2b
(frente «Contabilidad recontra revisada»).

**Cómo se hizo.** Regla por regla: qué dice la norma (leída hoy en su fuente oficial, con la URL y la
fecha), qué hace el sistema (la función vigente, con `npm run sql:vigente`, y su archivo y línea),
un ejemplo calculado a mano y una sonda que lo comprueba con el código de hoy. Las sondas corren en tu
base local dentro de una transacción que siempre se deshace (`node ../herramientas-claude/sonda-rollback.mjs`),
con datos «PRUEBA …» y sin datos personales; las de solo lectura miran tus libros tal como están. No
se dio por bueno nada de la revisión del 29-oct (E4a) ni del lote 1: todo se volvió a mirar.

**Qué cambió con esta revisión** (en el mismo frente, cada uno con su prueba):

| Arreglo | Qué hace | Decisión |
| --- | --- | --- |
| El ejercicio se cierra completo y en orden (F-281, F-282) | Un mes no cierra sin su nómina cerrada ni con salidas sin aprobar; diciembre no cierra sin las utilidades (si tu RUC lleva contabilidad y hubo nómina) ni con resultados fuera del cierre; el cierre se rearma como complemento; lo que nace en otro mes lo avisa | D102, migración `20261030160000` |
| Los sueldos solo en RRHH, también en los datos de prueba (F-285) | El sembrador ya no siembra «PRUEBA · Sueldos del personal» como gasto fijo | D103 |
| La depreciación en su propio grupo (F-286) | 5.2.11 bajo «Gastos de personal» pasa a 5.4.01 bajo 5.4 «Depreciaciones y amortizaciones» | D104, migración `20261030165000` |

**Tu base hoy (solo lectura, 3-nov):** 217 migraciones (la última `20261029345000`); libros desde el
1-jul-2026, método permanente, plan validado; julio, agosto y septiembre cerrados; 426 asientos
aprobados y 0 borradores; tu RUC es **RIMPE negocio popular y no lleva contabilidad**
(`legal_entities.regime = rimpe_popular`, `keeps_books = false`): todas tus ventas van al 0 % (4.1.02,
24 727,90; sin IVA en ventas); 0 nóminas, 0 utilidades, 4 salidas anuladas.

## Fuentes leídas hoy (3-nov-2026)

| Fuente | Dónde | Versión |
| --- | --- | --- |
| Ley de Régimen Tributario Interno (LRTI) | [sri.gob.ec](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/12c884d5-c8d9-4171-becc-1513b990b87a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf) | Última reforma 2026-04-01 |
| Reglamento de la LRTI (RLRTI) | [sri.gob.ec](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/7169103f-f014-4bf2-bf24-fb29b34e8d07/REGLAMENTO_PARA_APLICACION_LEY_DE_REGIMEN_TRIBUTARIO_INTERNO.pdf) | Última reforma 2026-05-22 |
| Código del Trabajo (CT) | [compraspublicas.gob.ec](https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf) (copia del 29-oct, la misma URL) | Última reforma 2026-04-09 |
| Ley de Seguridad Social (LSS) | [casadelacultura.gob.ec](https://casadelacultura.gob.ec/lotaip/4/2021/Enero/Ley-de-Seguridad-Social.pdf) (copia del 29-oct) | Última modificación 21-ago-2018 |
| Tasas de aportación del IESS | [iess.gob.ec](https://www.iess.gob.ec/documents/13718/54965/Tasasdeaportacion.pdf) | Tabla de 2014 (sin fecha de vigencia) |
| Acuerdo Ministerial MDT-2023-140 | [trabajo.gob.ec](https://www.trabajo.gob.ec/wp-content/uploads/2024/01/MDT-2023-140-AM-Obligaciones-empleador-y-procedimientos-de-inspeccion-14-11-23-signed.pdf) | 14-nov-2023 (reformado por MDT-2025-053, que no tocó su art. 13) |
| Taxonomía NIIF ilustrada 2021, «Una visión de la Norma NIIF para las PYMES» | [ifrs.org](https://www.ifrs.org/content/dam/ifrs/standards/taxonomy/translations/spanish/2021/spanish-taxonomy-iti-2021-smes.pdf) | Noviembre de 2021 (Fundación IFRS) |

**No se pudo leer hoy:** el texto de la NIIF para las PYMES (la norma completa pide registro en
ifrs.org; la Superintendencia de Compañías publica presentaciones, no la norma), el acuerdo del 10 %
de servicio y la ficha técnica del SRI (v2.34; citada en `docs/22`, no releída). Lo que depende de
ellas dice **«por verificar»** y no se construyó nada nuevo sobre ellas.

## Las reglas, una por una

Resultado: **✓** cumple; **✗** no cumple (con su arreglo o su fila de `docs/41`); **criterio** lo
decide el contador; **por verificar** falta leer la fuente.

| Id | Regla | Qué dice la norma | Qué hace el sistema | A mano | Sonda | Resultado |
| --- | --- | --- | --- | --- | --- | --- |
| R1 | Partida doble, castellano, dólares | LRTI art. 20: «por el sistema de partida doble, en idioma castellano y en dólares… para… determinar el estado de situación financiera y los resultados imputables al respectivo ejercicio impositivo». RLRTI art. 39: lo mismo, y los estados según «el marco normativo exigido por el organismo de control» | Cada línea al debe o al haber (`check ((debit > 0) <> (credit > 0))`, `20261013110000:300`); no se aprueba si no cuadra (`acct_approve_entries`, `20261013110000:1163`); todo en USD | — | `verificar-contabilidad.sql` §1 (corrida hoy, en verde) | ✓ |
| R2 | Quién lleva contabilidad; tu régimen | LRTI art. 19: las sociedades, y las personas naturales con ingresos del año anterior de más de USD 300 000 (o el capital o los gastos del reglamento). RLRTI art. 37: capital propio de más de USD 180 000 o ingresos de más de 300 000; «bajo la responsabilidad y con la firma de un contador». LRTI art. 97.7 a: un negocio popular lleva «un registro de ingresos y gastos»; art. 97.9: sus ventas van «con tarifa 0 %» y no declara IVA | El régimen y «lleva contabilidad» por RUC y por fecha (`legal_entity_tax_profile`, `20261013080000:193`); el negocio popular factura al 0 % (`sri_tax_rate`, `20261012190000:281`, línea 12: `p_regime = 'rimpe_popular'`) | Tus ventas: 24 727,90 en 4.1.02, 0 en IVA | Consulta de solo lectura del 3-nov | ✓ (los libros completos son voluntarios para ti: `docs/25`, «Contabilidad completa para todos») |
| R3 | Devengo y ejercicio anual | LRTI art. 7: el ejercicio «es anual y comprende el lapso que va del 1o. de enero al 31 de diciembre». Devengo: NIIF para las PYMES 2.36 (por verificar) | Cada origen va a su fecha (`acct_source_target`, `20261029278000:109`); el cierre del ejercicio al 31-dic (`acct_close_year`, `20261030160000:47`) | — | contabilidad2-7 | ✓ desde D102 (antes ✗: F-281) |
| R4 | La venta y el anticipo de la reserva | LRTI art. 61.2: en los servicios, el IVA nace «en el momento en que se preste efectivamente el servicio, o en el momento del pago total o parcial… a elección del contribuyente». NIIF para las PYMES 23 (por verificar) | El cobro de la venta, a su fecha de pago (`acct_order_target` v7, `20261029275000:333`); el anticipo verificado a 2.1.16 sin IVA (`acct_reservation_payment_target`, `20261017030000:1920`) y se consume al entregar | — | contabilidad2-2: lo verificado de julio a septiembre es exactamente el haber de 2.1.16 (131,89; 456,26; 634,86); 2.1.16 queda en 0,00 (1 440,91 = 1 440,91); lo verificado después del 23-oct (240,50) aún no está aprobado | ✓ en las cifras; **criterio** en la opción del art. 61.2 (abajo, pregunta 1) |
| R5 | IVA de la venta, por fecha y por línea | LRTI art. 64: la factura lleva «por separado» el precio y el IVA; art. 65: tarifa general 13 %, que el Presidente sube hasta el 15 % (D.E. 198: 15 % desde el 1-abr-2024; D.E. 470: se mantiene en 2025); art. innumerado tras el 65: 8 % para servicios turísticos en los feriados del decreto | `order_tax_lines` (`20261016120000:100`), la misma función que la factura: precio sin IVA con 6 decimales, base e IVA por línea a 2; la tarifa por fecha y régimen (`tax_rate_periods`, D78) | 2 × 8,50 = 17,00 → 14,78 + 2,22; 3,10 → 2,70 + 0,41 (redondeo 0,01); 11,50 + 1,00 de envío → 10,00 + 0,87 + 1,63 de IVA | contabilidad2-1: los tres casos exactos | ✓ |
| R6 | El 10 % de servicio, fuera de la base | Ficha técnica del SRI, campo `propina` (por verificar: no releída hoy); el acuerdo del 10 % (por verificar) | El 10 % a 2.1.17 «Servicio por distribuir al personal», ni en la base ni en el ingreso (F-136) | 23,00 + 2,00 → 20,00 + 3,00 de IVA + 2,00 = 25,00 | contabilidad2-1 d) | ✓ en las cifras; la norma, por verificar |
| R7 | El centavo de redondeo | Sin artículo propio: la factura redondea por línea (`docs/22` §3.9) | A 5.3.04 «Diferencias de redondeo», con aviso si pasa de 0,05 | 2,70 + 0,41 = 3,11 frente a 3,10 cobrado: 0,01 | contabilidad2-1 b) | ✓ (**criterio**: la cuenta) |
| R8 | Devoluciones y notas de crédito | La venta declarada se corrige con su nota de crédito autorizada (`docs/investigacion/sri/devoluciones-y-anticipos.md` §3; no releído hoy) | Con factura autorizada en producción, los libros llevan la factura menos sus notas; lo devuelto sin nota a 5.3.05 o 4.1.09 con aviso (F-24) | — | `verificar-contabilidad.sql` §3 y §4 (en verde) | ✓ |
| R9 | Devolución y retención del anticipo | Igual que R4 | Devuelto: Bancos o 2.1.14 (`20261027590000:567`); retenido (el cliente no llegó): 4.2.04 sin IVA (`20261027580000:500`) | — | En tu base no hay devoluciones ni retenciones aprobadas (2.1.14 y 4.2.04 sin movimientos) | ✓ en el código; **criterio**: el IVA de lo retenido (pregunta 1) |
| R10 | El IVA de las compras | LRTI art. 66: crédito tributario por el IVA de lo que se destina a ventas gravadas, si «consta por separado» en el comprobante | La compra entra entera al costo o al inventario; 1.1.07 «IVA en compras» existe y nada la usa (`acct_purchase_target`, `20261016110000:744`) | — | Tu base: 1.1.07 sin movimientos | ✗ en régimen general (F-215, abierta); ✓ para ti (con ventas al 0 % no hay crédito que usar) |
| R11 | Compras: periódico o permanente | NIIF para las PYMES 13 (por verificar) | Permanente → 1.1.06; periódico → 5.1.01; el método no cambia con asientos aprobados (D70) | — | `verificar-contabilidad.sql` §11 | ✓; con el periódico nada recuerda el ajuste del inventario final (**hallazgo nuevo 2**) |
| R12 | Costo de ventas al costo promedio | NIIF para las PYMES 13 (por verificar) | El costo de cada movimiento del día, al promedio (`acct_inventory_day_target`, `20261016050000:550`) | Compra 10 kg a 2,00 y 5 kg a 3,00 → promedio 2,3333; venta de 3 kg → 7,00 | No se corrió sonda nueva: lo cubren `verificar-inventario.sql` y la revisión del 29-oct (91 días de tu base iguales a los movimientos) | ✓ (no reverificado hoy) |
| R13 | Mermas y cortesías | NIIF para las PYMES 13 (por verificar) | La merma de un pedido y las cortesías a 5.3.05 «Cortesías y pérdidas de servicio» | — | — | ✓ por lectura |
| R14 | Gasto fijo devengado y anulado | Devengo (R3) | El último día del mes (`expense_amount_between`, `20261016110000:150`, gemela de `amountOnDay`); anulado («fue un error»), se revierte con la fecha de la anulación (D70) | 100,00 al mes desde el 1-mar-2025 | contabilidad2-8: 31-mar «5.3.02 D 100,00 · Gastos por pagar H 100,00»; anulado el 10-abr, la reversión al revés el 10-abr, una sola vez | ✓ |
| R15 | Aportes al IESS | LSS art. 11: la materia gravada es «todo ingreso susceptible de apreciación pecuniaria»; art. 15: los aportes individual y patronal «se calcularán sobre la materia gravada»; tabla del IESS, sector privado: personal 9,45 %, patronal 11,15 %. IECE 0,5 % y SECAP 0,5 %: provisionales (Código Orgánico Monetario y Financiero, disposición general 11.ª, citada en `parametros-2026.md`; no releída hoy) | `payroll_calculate_slip` (`20261029270000:60`); a los libros, `acct_payroll_target` v3 (`20261029270000:658`) | Sobre 482,00: 45,55; 53,74; 2,41 + 2,41 | contabilidad2-3: los mismos | ✓ (IECE y SECAP, por verificar) |
| R16 | Décimo tercero y cuarto | CT arts. 111 y 113 (verificado el 30-oct en `parametros-2026.md`, P12; el texto local es la misma copia) | Mensual o acumulado por persona; provisión a 2.1.09 y 2.1.10 y, el mes del pago, se liquida contra ella (D68) | 482/12 = 40,17 cada uno | contabilidad2-3: A acumula (2.1.09 y 2.1.10 H 40,17), B los cobra cada mes | ✓ |
| R17 | Fondos de reserva | CT art. 196: «una suma equivalente a un mes de sueldo… por cada año completo posterior al primero» (1/12 = 8,33 %) | Desde el segundo año, al trabajador cada mes o al IESS | 8,33 % × 482 = 40,15 | contabilidad2-3 | ✓ |
| R18 | Vacaciones | CT art. 69: quince días al año; art. 71: se pagan con «la veinticuatroava parte de lo percibido por el trabajador durante un año completo»; art. 76: las no gozadas se compensan «sin recargo» | Provisión de 1/24 a 2.1.11; lo gozado sale de ella (D68) | 482/24 = 20,08; 15 días gozados = 241,00 | contabilidad2-3 (20,08); `verificar-contabilidad.sql` §2f (241,00) | ✓; pagar a 1/24 de lo percibido (F-200) es **criterio** |
| R19 | Retención del IR en la nómina | LRTI art. 43: las remuneraciones se retienen «con base en las tarifas establecidas en el artículo 36» | El IR del rol a 2.1.06 | Con 482,00 no hay IR | contabilidad2-3 (sin `income_tax`) | ✓ (la tabla del IR la revisó `verificar-nomina-revision.sql` §1) |
| R20 | Multas y faltantes descontados | CT art. 44 b (multas del reglamento interno; no releído hoy) | Multas a 4.2.03 (otros ingresos); faltantes a 5.3.03 | — | — | **criterio** (pregunta 22 del PDF: tu Excel las lleva a un pasivo) |
| R21 | Desahucio y despido | CT art. 185: «el veinticinco por ciento del equivalente a la última remuneración mensual por cada uno de los años de servicio»; art. 188: «hasta tres años… tres meses de remuneración»; después uno por año hasta 25; «la fracción de un año se considerará como año completo» | `termination_compute` (`20261027610000:466`); a los libros, 5.2.08 (`acct_termination_target` v2, `20261029270000:784`) | Dos años con 482,00: desahucio 241,00; despido 1 446,00 | contabilidad2-4: los mismos | ✓ |
| R22 | Utilidades | CT art. 97: el 15 % de «las utilidades líquidas»: 10 % por días y 5 % por cargas; art. 105: se liquidan «hasta el 31 de marzo» y se pagan en quince días; MDT-2023-140 art. 13: pagan utilidades «los empleadores que sean personas naturales o jurídicas obligadas a llevar contabilidad»; art. 15: sobre la utilidad «de conformidad al impuesto a la renta declarado». CT art. 97.1: tope de 24 SBU por persona, con la nota de la Corte Constitucional (RO 40, 6-abr-2018) que moduló sus efectos | `profit_sharing_compute` v2 (`20261029255000:120`): sin contabilidad, 0; asiento al 31-dic a 5.2.09 y 5.2.10 (`acct_profit_sharing_target`, `20261013120000:1099`). Desde D102, diciembre no cierra sin ellas | 1 000,00 → 100,00 + 50,00 = 150,00 | contabilidad2-5: 150,00 (100,00 + 50,00) y «5.2.09 D 150,00 · 2.1.15 H 150,00» al 31-dic-2025 | ✓; el tope del art. 97.1 no se aplica (**hallazgo nuevo 1**, para el abogado) |
| R23 | Depreciación contable y deducible | RLRTI art. 28.6 a: se deprecia «de acuerdo con la naturaleza de los bienes, la duración de su vida útil y la técnica contable» y, para deducir, no más de: inmuebles 5 %, instalaciones, maquinaria, equipos y muebles 10 %, vehículos 20 %, cómputo y software 33 % anual | `asset_schedule` (`20261013130000:371`): lo contable por la vida útil y lo deducible con el tope; la diferencia va a la conciliación tributaria, no al libro (`acct_depreciation_target`, `20261013140000:1092`) | Un equipo de cómputo de 1 200,00 a 36 meses: 33,33 contable y 33,00 deducible al mes (33 %) | contabilidad2-6: en tu base, lo contable de julio a septiembre (742,91; 764,57; 753,74) es lo que está en los libros; el POS dado de baja (cómputo, 36 meses) llevaba 533,28 contables (16 × 33,33) y 528,00 deducibles (16 × 33,00) | ✓ (vehículos y bajas en mes cerrado los cambia otro frente: F-320, F-321) |
| R24 | La baja de un bien | NIIF para las PYMES 17 (por verificar) | El costo, la depreciación acumulada, lo cobrado y el resultado en 5.5.01, el día de la baja (`acct_asset_event_target`, `20261013140000:1135`) | Costo 1 200,00 − acumulada 533,28 (33,33 × 16) = 666,72; vendido en 150,00 → pérdida 516,72 | contabilidad2-6: tu POS vendido el 5-oct, «5.5.01 D 516,72 · 1.2.03 D 533,28 · 1.1.03 D 150,00 · 1.2.01 H 1 200,00» | ✓; una sola cuenta para pérdida y ganancia es **criterio** (pregunta 3) |
| R25 | Impuesto diferido | NIIF para las PYMES 29 (por verificar) | Provisional, al 31-dic, por la diferencia temporal de la depreciación | En tu base, 9,08 de diferencia temporal cada mes | contabilidad2-6 | **criterio** (pregunta 4) |
| R26 | Cierre de cada mes, en orden y numerado | LRTI art. 20 y RLRTI art. 39 (partida doble y resultados del ejercicio) | Un mes cierra terminado, en orden, sin borradores ni «por clasificar», y numera sus asientos sin huecos (`acct_set_period_status`, `20261030160000:145`; `acct_number_period`, `20261013110000:727`). Desde D102, también con su nómina cerrada y sus salidas aprobadas | — | contabilidad2-7: antes, la nómina de enero cerrada con enero cerrado nacía el 1-feb sin aviso; después, con el aviso, y al reabrir enero vuelve al 31-ene sin aviso | ✓ desde D102 (antes ✗: F-282) |
| R27 | Cierre del ejercicio completo | LRTI art. 7 y art. 20 | Desde D102, el cierre incluye lo ya cerrado y se rearma como complemento; diciembre no cierra con resultados fuera | Una venta de 14,78 aprobada después del cierre | contabilidad2-7: **antes**, diciembre cerraba con 14,78 fuera de 3.3 y el cierre no se rehacía; **después**, diciembre no cierra, nace el complemento «4.1.01 D 14,78 · 3.3 H 14,78» y el resultado sin cerrar al 31-dic es 0,00 | ✓ desde D102 (antes ✗: F-281) |
| R28 | Lo aprobado no cambia; se corrige con otro asiento | Pregunta 62 del dueño («un asiento aprobado no se borra: se revierte con un asiento contrario») | Guardianes de los libros (`20261013110000:382` y `:413`); TRUNCATE rechazado (D70); un manual se revierte (`acct_reverse_entry`, `20261013110000:1235`) | — | `verificar-contabilidad.sql` §1 y §12 | ✓ |
| R29 | Conciliaciones | — | Cada fila compara lo mismo (D69): ventas, caja, IVA, nómina, motorizados, Finanzas | — | `verificar-contabilidad.sql` §2g y §10 | ✓ |
| R30 | Estados y CSV | RLRTI art. 39 | Activo = Pasivo + Patrimonio + resultado sin cerrar; el CSV con los totales (F-287) | — | contabilidad2-7 (`balanced`) | ✓ |
| R31 | El hogar fuera | Regla E5 de `docs/00` | Compras y gastos del hogar nunca entran a los libros | — | Revisión del 29-oct (C14); no reverificado hoy | ✓ por lectura |
| R32 | Conservar 7 años | RLRTI art. 37: «Los documentos sustentatorios de la contabilidad deberán conservarse durante el plazo mínimo de siete años» | Los libros no se borran (R28); la conservación de las facturas, `docs/22` | — | — | ✓ por lectura |

## Hallazgos

**Arreglados en este frente:** F-281 y F-282 (D102), F-285 (D103) y F-286 (D104). Cada uno con su
prueba, que falla sin el arreglo (`verificar-contabilidad.sql` §15 y §16, con quince y dos mutantes;
`verificar-sembrador-contabilidad.sql` §3b) y su ensayo con rollback en tu base.

**Encontrado al arreglar:** si lo que falta cerrar en el ejercicio suma cero (un ingreso y un gasto
iguales aprobados tarde), armar el cierre fallaba con el error de la restricción de las líneas
(una línea en cero). Va arreglado en D102 y probado.

**Siguen abiertos (ya en `docs/41`):** F-215 (el IVA de las compras, R10), F-200 (vacaciones a 1/24 de
lo percibido), F-320 y F-321 (vehículos y bajas en mes cerrado; los trabaja otro frente).

**Nuevos (van al registro de fallas con su número):**
1. El tope de 24 SBU por persona del CT art. 97.1 no se aplica en las utilidades. El texto del CT de
   2026 anota que la Corte Constitucional (RO 40, 6-abr-2018) moduló sus efectos y que no se invoca
   para el ejercicio 2017: si rige para los demás lo confirma el abogado.
2. Con el método periódico, nada pide ni recuerda el ajuste del inventario final al cerrar el mes o el
   ejercicio: el costo de ventas queda en las compras hasta el asiento manual.
3. El resultado del ejercicio se queda en 3.3 año tras año: el traspaso a 3.2 «Resultados
   acumulados» lo hace el contador con un asiento manual del 1 de enero (el manual ya lo dice).
4. La depreciación de un mes también va a su último día: si Activos cierra el mes después que
   Contabilidad, nace en el mes siguiente (ahora con el aviso de D102). Un candado como el de la
   nómina es de ese frente.
5. Una nómina o una salida de un mes cuyos libros ya cerraron no avisa en RRHH al crearla: solo su
   asiento avisa.

## Preguntas para tu contador

1. **Anticipos de reservas:** el sistema trata el anticipo como un pasivo sin IVA hasta consumirlo y
   factura la venta al cobrarla (LRTI art. 61.2 deja elegir «al prestar el servicio» o «al pago»;
   la elección debe ser la misma siempre). ¿Confirma esa opción, y que lo retenido cuando el cliente
   no llega (4.2.04) no lleva IVA ni comprobante?
2. **Multas descontadas en el rol:** ¿a otros ingresos (4.2.03, hoy) o a un pasivo (su Excel)?
3. **La baja de un bien:** pérdida y ganancia en una sola cuenta (5.5.01); una ganancia queda como
   saldo acreedor de una cuenta de gasto. ¿Dos cuentas (pérdida en gastos, ganancia en otros
   ingresos)?
4. **Impuesto diferido:** una sola tarifa; para una persona natural el IR es progresivo y hoy tu RUC
   no lleva contabilidad. ¿Se lleva o se apaga?
5. **La depreciación en 5.4.01** (D104): ¿le sirve así o la prefiere en otro grupo? Se cambia en Plan
   de cuentas sin tocar las cifras.
6. **El orden del año** (D102): diciembre se cierra después de las utilidades y del cierre del
   ejercicio, y mientras tanto enero espera. ¿Le acomoda o prefiere una provisión estimada de las
   utilidades al 31-dic?

## Lo que no se verificó hoy

- El texto de la NIIF para las PYMES (pide registro): sus secciones 2, 13, 17, 23, 28 y 29 quedan
  «por verificar»; la de 5.11 a se apoya en la Taxonomía de la Fundación IFRS.
- El acuerdo del 10 % de servicio y la ficha técnica del SRI v2.34 (campo `propina`).
- IECE y SECAP (0,5 % cada uno, provisionales): la fuente es el Código Orgánico Monetario y
  Financiero, no la tabla del IESS.
- R12, R13 y R31 se revisaron por lectura y con las pruebas existentes, sin sonda nueva.
- Las formalidades del libro diario para sociedades (Superintendencia de Compañías): tu RUC es una
  persona natural, así que no aplican hoy.

## Sondas

En `sondas/`: `contabilidad2-0-ayudantes.sql` (no es una sonda: va delante de las demás) y
`contabilidad2-1.sql` a `contabilidad2-8.sql`. Las 2 y 6 son de solo lectura sobre tus libros; la 7 se
corre antes y después de la migración `20261030160000`. Cómo correrlas, desde el repositorio:

```sh
cd docs/dueno/informes/revision-2026-10-30/sondas
cat contabilidad2-0-ayudantes.sql contabilidad2-1.sql > /tmp/sonda.sql
cd ../../../../.. && node ../herramientas-claude/sonda-rollback.mjs /tmp/sonda.sql
```

Las salidas del 3-nov quedaron en la carpeta de trabajo del frente
(`scratchpad/lote2b/contabilidad-recontra/sondas-salidas/`); lo que dicen está en la tabla de arriba.
