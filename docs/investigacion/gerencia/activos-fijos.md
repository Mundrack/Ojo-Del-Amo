# Activos fijos (propiedad, planta y equipo) de un restaurante en Ecuador, 2026

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

> Notas de investigación para el módulo "Activos fijos" de El Ojo del Amo (Next.js + Supabase, multi-tenant).
> Todas las fuentes se consultaron el **2026-10-09**. Estados: **CONFIRMADO** (texto oficial o compilación
> legal leída), **PROBABLE** (fuente secundaria seria, sin el texto oficial) y **DUDOSO** (no
> verificado, contradictorio o interpretación propia). **No es asesoría tributaria: validar con el contador.**

---

## 0. Resumen en 10 líneas

1. Los topes de depreciación que el SRI acepta siguen siendo **5 % inmuebles, 10 % instalaciones/maquinaria/equipos/muebles, 20 % vehículos y 33 % cómputo y software** (RLRTI art. 28 num. 6 a). **CONFIRMADO** con el PDF del SRI marcado "ÚLTIMA REFORMA: 2026-05-22".
2. La **depreciación acelerada ya no existe**. El Decreto 586 (R.O. 186-S, 10-nov-2022) sustituyó el numeral y eliminó ese literal. Varios blogs de 2026 todavía la describen y están desactualizados.
3. Si la depreciación contable supera el tope fiscal, el exceso es **no deducible**, pero genera **impuesto diferido** para activos comprados desde 2023. Ese impuesto diferido se usa **después** de que termina la vida útil contable.
4. La depreciación de un **revalúo no es deducible**. El deterioro de PPE tampoco lo es al registrarse, aunque genera impuesto diferido.
5. Si el avalúo de un vehículo supera **USD 35 000**, **ninguna** de sus depreciaciones es deducible (salvo blindados, eléctricos y otros casos).
6. No encontré un umbral legal de capitalización. Lo fija la **política contable**, y NIIF permite enviar a gasto lo inmaterial.
7. En lo contable rige NIIF para PYMES Secc. 17 (o NIC 16). Se deprecia desde que el bien está **disponible para uso**, por componentes, y con prueba de deterioro.
8. Las **sociedades** siempre llevan registro formal. Las personas naturales lo llevan si superan USD 300 000 de ingresos, 180 000 de capital o 240 000 de costos. En RIMPE el impuesto a la renta se calcula sobre **ingresos brutos**, así que la depreciación no lo baja.
9. Fechas: IR de sociedades (Form. 101) del 10 al 28 de abril; personas naturales del 10 al 28 de marzo; Supercias hasta el 30 de abril (en 2026 se prorrogó al 4 de mayo). En Quito, patente y 1,5 por mil en **junio** según el noveno dígito del RUC.
10. El 1,5 por mil se calcula sobre los **activos totales**, así que el registro de activos también afecta un impuesto municipal.

---

## 1. Marco tributario (SRI)

### 1.1 Topes: RLRTI art. 28, numeral 6, literal a) (texto vigente)

| Clase (texto literal) | Tope anual | Vida mínima fiscal implícita | Estado |
|---|---|---|---|
| i. Inmuebles (excepto terrenos), naves, aeronaves, barcazas y similares | 5 % | 20 años | CONFIRMADO |
| ii. Instalaciones, maquinarias, equipos y muebles | 10 % | 10 años | CONFIRMADO |
| iii. Vehículos, equipos de transporte y equipo caminero móvil | 20 % | 5 años | CONFIRMADO |
| iv. Equipos de cómputo y software | 33 % | 3,03 años (1/0,33) | CONFIRMADO |
| Terrenos | no se deprecian | — | CONFIRMADO (excluidos en i.) |

- Texto: "La depreciación de los activos fijos se realizará de acuerdo con la naturaleza de los bienes, la duración de su vida útil y la técnica contable. Para que este gasto sea deducible, no podrá superar los siguientes porcentajes…". Si la técnica contable da un porcentaje **menor**, se usa el menor. **CONFIRMADO**.
- Fuente principal: SRI, *Reglamento para la Aplicación de la LRTI*, PDF con "ÚLTIMA REFORMA: 2026-05-22". Sus notas dicen "Numeral sustituido por artículo 4 del Decreto Ejecutivo No. 586, R.O. Suplemento 186 de 10-nov-2022" y "Literal g) sustituido por art. 78 del D.E. 176, R.O. 507-S, 28-feb-2024".
  https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/7169103f-f014-4bf2-bf24-fb29b34e8d07/REGLAMENTO_PARA_APLICACION_LEY_DE_REGIMEN_TRIBUTARIO_INTERNO.pdf
- Base legal: LRTI art. 10 num. 7 ("La depreciación y amortización, conforme a la naturaleza de los bienes, a la duración de su vida útil, a la corrección monetaria, y la técnica contable…"). **CONFIRMADO** en la compilación de Ediciones Legales con "Última reforma: R.O. 256-3S, 1-IV-2026", vía ESPOL: https://www.dspace.espol.edu.ec/bitstream/123456789/68095/1/LEY_DE_R%c3%89GIMEN_TRIBUTARIO_INTERNO_LRTI_2026.pdf

### 1.2 Resto del numeral 6 y reglas conexas

| Tema | Regla | Fuente | Estado |
|---|---|---|---|
| Depreciación acelerada | **Eliminada**. El texto vigente ya no tiene el antiguo literal c), que permitía al Director Regional autorizar hasta el doble del tope, solo para bienes nuevos con al menos 5 años de vida útil. | RLRTI vigente (SRI 2026-05-22). EY Tax Alert nov-2022 (Decreto 586): "Se elimina la posibilidad de solicitar la depreciación acelerada de activos". https://www.ey.com/content/dam/ey-unified-site/ey-com/es-ec/technical/tax/documents/ey-tax-alert-nov20-reglamento-lrti-decreto-no586.pdf | CONFIRMADO |
| Blogs que aún la ofrecen | factuplan (15-may-2026) y CONFIA dicen que el SRI "puede autorizar depreciación acelerada". tinsa (28-jul-2026) da 20 % para cómputo. Ambos contradicen el texto oficial. | https://factuplan.com.ec/blog/porcentajes-depreciacion-activos-fijos-sri-ecuador · https://www.tinsa.com.ec/depreciacion-activos-fijos-sri-nic16-ecuador/ | DUDOSO (desactualizados) |
| Repuestos (lit. b) | Se cargan a gasto al usarse, o se deprecian según la vida restante del activo, **nunca en menos de 5 años**. Cambiar de sistema requiere autorización del **Director Zonal** del SRI. | RLRTI art. 28 num. 6 b) | CONFIRMADO |
| Bienes usados (lit. c) | El comprador estima la vida restante. Esa vida más la ya usada no puede ser menor que la de un bien nuevo. | RLRTI art. 28 num. 6 c) | CONFIRMADO |
| Aportes en especie, fusiones y escisiones (lit. d) | Se valoran según las normas aplicables. Aportante, socios y peritos responden por una sobrevaloración. | RLRTI art. 28 num. 6 d) | CONFIRMADO |
| **Revaluación** (lit. e) | La depreciación del revalúo **no es deducible**. Un activo completamente depreciado al que se le asigna nuevo valor no se vuelve a depreciar. Al vender, el ingreso gravable es el precio menos el **valor residual sin revalúo**. | RLRTI art. 28 num. 6 e) | CONFIRMADO |
| Internación temporal y fideicomiso (lit. f) | La depreciación es deducible si se pagó el IVA. Si hay fideicomiso de arriendo, el constituyente y el arrendatario no pueden ser partes relacionadas. | RLRTI art. 28 num. 6 f) | CONFIRMADO |
| Deducción adicional "verde" (lit. g y LRTI art. 10 num. 7) | **100 % adicional** sobre la depreciación de equipos de producción más limpia, energía renovable (p. ej., paneles solares para autoabastecimiento) o reducción del impacto ambiental. Requiere certificación de la Autoridad Ambiental antes de la primera declaración. **Tope: el gasto adicional no puede superar el 5 % de los ingresos totales.** No aplica si la compra la exigía la autoridad ambiental o la licencia, y la norma aclara que "no constituye depreciación acelerada". | LRTI art. 10 num. 7; RLRTI art. 28 num. 6 g) y art. 46 num. 13 | CONFIRMADO (tope del 5 % agregado en la verificación) |
| Vehículos > USD 35 000 | Si el avalúo SRI a la fecha de compra supera USD 35 000, **no aplica ninguno** de los 4 deducibles: depreciación, leasing/renting, intereses del préstamo e impuestos a la propiedad. Excepciones: blindados, 100 % eléctricos o cero emisiones para transporte, exonerados y empresas de alquiler. | LRTI art. 10 num. 18 (sustituido por Ley R.O. 461-S, 20-dic-2023) | CONFIRMADO |
| Pérdidas por destrucción o robo | Son deducibles si hubo caso fortuito, fuerza mayor o delito, en la parte que no cubrió el seguro. Los documentos se conservan **al menos 6 años**. | RLRTI art. 28 num. 8 a) | CONFIRMADO |
| Conservación de soportes | La regla general es 7 años (art. 37). Para bienes depreciables, el plazo **se cuenta desde el ejercicio en que terminó la deducción** del gasto. El archivo puede ser físico o electrónico. | RLRTI art. 37 y art. innumerado posterior al 38 | CONFIRMADO |

### 1.3 Impuestos diferidos (RLRTI, art. innumerado posterior al art. 28)

| Caso | Regla | Estado |
|---|---|---|
| Num. 14: depreciación contable mayor que el tope | El exceso "deberá ser considerado como no deducible. Sin embargo, se reconocerá un impuesto diferido…, el cual deberá ser utilizado **a partir del período fiscal siguiente al que finalice la vida útil establecida financieramente**". Su uso se reparte de manera uniforme durante "los años restantes de vida útil del bien, conforme lo establecido en el presente Reglamento". | Texto CONFIRMADO. Leer esos años como los que faltan de la vida mínima fiscal (tope %) es PROBABLE |
| Vigencia del num. 14 | La Disposición Transitoria Vigésima Novena lo aplica a **activos adquiridos a partir del ejercicio 2023**. | CONFIRMADO |
| Num. 4: deterioro de PPE | No es deducible al registrarse. Genera impuesto diferido, que se usa al transferir el activo, al revertir el deterioro o al terminar la vida útil. | CONFIRMADO |
| Num. 6: activos no corrientes mantenidos para la venta | Las ganancias o pérdidas por medición no tributan cuando se registran. Generan impuesto diferido. | CONFIRMADO |
| Num. 3: desmantelamiento | La depreciación del valor activado por la provisión de desmantelamiento (y su actualización financiera) no es deducible al registrarse. Genera impuesto diferido, que se usa cuando se paga de verdad la obligación. Aplica si el arriendo obliga a devolver el local como estaba. | CONFIRMADO (agregado en la verificación) |
| Revalúo | **No** está en la lista cerrada ("únicamente en los siguientes casos"). Para el SRI es entonces una **diferencia permanente**. Contablemente, NIC 12 o la Secc. 29 podrían exigir un pasivo diferido; consultar al contador. | PROBABLE |

### 1.4 ¿Activo fijo o gasto? (umbral)

| Pregunta | Respuesta | Estado |
|---|---|---|
| ¿El SRI fija un monto mínimo para capitalizar? | No encontré ninguna norma tributaria ni de la Supercias con un umbral para el sector privado. | DUDOSO (no se pudo probar que no exista) |
| ¿Qué dice NIIF? | Secc. 17.4: se reconoce como activo si es probable que dé beneficios y su costo se mide con fiabilidad. La nota educativa del Módulo 17 dice que la entidad aplica **juicios de materialidad en su política de capitalización** y puede enviar a gasto lo inmaterial, por ejemplo repuestos y herramientas. | CONFIRMADO (IFRS Foundation, Módulo 17, 3.ª ed., 2026) |
| ¿Qué hacer? | Política escrita por tenant con `capitalization_threshold` (USD) y vida mínima de más de un año. La fija el contador. **No inventar un monto por defecto.** | Recomendación |

### 1.5 Inicio de la depreciación, valor residual y método

| Tema | SRI | NIIF | Estado |
|---|---|---|---|
| Inicio | El RLRTI no lo dice y remite a la "técnica contable". | Secc. 17.20: cuando el bien está **disponible para uso**, es decir, en el lugar y la condición previstos; no al pagarlo ni al facturarlo. No se detiene por estar ocioso, salvo con métodos por uso. | NIIF CONFIRMADO; SRI DUDOSO |
| Prorrateo mensual | En la práctica se toman los meses de uso del primer año (una compra en julio da 6 meses). | Una convención mensual es aceptable si su efecto es inmaterial. | PROBABLE |
| Valor residual | El RLRTI no lo define. En la práctica, el tope (%) se aplica sobre el **costo**, y la deducción total no puede superar lo registrado (costo − residual). | Secc. 17.18–17.19: importe depreciable = costo − residual. En PYMES se revisa si hay indicios; NIC 16 exige revisarlo **en cada cierre anual**. | SRI PROBABLE; NIIF CONFIRMADO; NIC 16 CONFIRMADO (comparativo del Módulo 17) |
| Método | La línea recta está implícita en los "% anuales". | Secc. 17.22: el método que refleje el consumo (línea recta, saldo decreciente o unidades). Está **prohibido** basarlo en ingresos (texto nuevo de la 3.ª ed., que rige desde 2027; NIC 16 ya lo prohibía). | NIIF CONFIRMADO |

### 1.6 Venta y baja

| Evento | Contable (NIIF) | Tributario | Estado |
|---|---|---|---|
| Venta | Se da de baja cuando el comprador obtiene el control (17.29). La ganancia o pérdida va a resultados y **no se presenta como ingreso de actividades ordinarias** (17.28). | La ganancia es ingreso gravado. Si hubo revalúo, se calcula precio − residual **sin** revalúo. La factura de venta lleva IVA a la tarifa vigente. | NIIF y revalúo CONFIRMADO; IVA PROBABLE |
| Baja por obsolescencia o desuso | 17.27(b): se da de baja cuando ya no se esperan beneficios; antes se prueba el deterioro (Secc. 27). | El deterioro no es deducible y genera impuesto diferido (num. 4). Para el valor pendiente de un bien destruido, conviene respaldarse con acta, fotos y destino del bien. | Deterioro CONFIRMADO; resto DUDOSO (consultar) |
| Robo, incendio o daño | Baja y pérdida. | Deducible por caso fortuito o delito, descontando lo que pague el seguro. Hay que conservar la denuncia y los documentos al menos 6 años. | CONFIRMADO |

---

## 2. Marco contable: NIIF para PYMES Secc. 17 / NIC 16

| Punto | Regla | Fuente | Estado |
|---|---|---|---|
| Quién usa qué | Las PYMES (activos < USD 4 M, ventas ≤ USD 5 M, < 200 trabajadores) **pueden** usar NIIF para PYMES. Las inscritas en el mercado de valores y las constituyentes de fideicomisos usan NIIF completas. | Res. SCVS-INC-DNCDN-2019-0009 (R.O. 39, 13-sep-2019), según resumen de Ferrere: https://www.ferrere.com/en/news/ecuador-nuevos-montos-para-pymes/ | PROBABLE |
| Edición vigente | La 3.ª edición (IASB, feb-2025) rige para ejercicios **desde el 1-ene-2027** y permite aplicación anticipada. No encontré una resolución de la SCVS que la adopte. | IFRS Foundation, Módulo 17 (2026): https://www.ifrs.org/content/dam/ifrs/supporting-implementation/smes/2026-modules/module-17.pdf | IASB CONFIRMADO; adopción en Ecuador DUDOSO |
| Definición de PPE | Bien tangible para producir o prestar servicios, arrendar o administrar, que se usa **más de un período** (17.2). Repuestos y equipo de reserva entran si cumplen la definición; si no, son inventario (17.5). | Módulo 17 | CONFIRMADO |
| Costo inicial | Precio neto de descuentos, más lo necesario para dejarlo operativo (instalación, transporte), más el desmantelamiento estimado. El IVA recuperable como crédito tributario no forma parte del costo. | 17.10; NIC 16 (ifrs.org) | CONFIRMADO (17.10 a: solo los impuestos **no recuperables** son costo) |
| Componentes | Si partes importantes se consumen a ritmos distintos, el costo se reparte y cada parte se deprecia por separado (17.16); por ejemplo, el compresor de un cuarto frío. Un reemplazo se capitaliza y la parte vieja se da de baja (17.6). | Módulo 17 | CONFIRMADO |
| Mantenimiento diario | Va a resultados (17.15). | Módulo 17 | CONFIRMADO |
| Medición posterior | Modelo de **costo** o de **revaluación**, aplicado a toda la clase (17.15–17.15D). El superávit va a ORI. | Módulo 17 | CONFIRMADO |
| Vida útil | Considera el uso esperado, el desgaste (turnos), la obsolescencia y los límites legales, como el plazo del arriendo (17.21). Se revisa si hay indicios (17.19); NIC 16 la revisa cada año. | Módulo 17 | CONFIRMADO (también lo de NIC 16, por el comparativo del Módulo 17) |
| Deterioro | En cada cierre se aplica la Secc. 27 (17.24). | Módulo 17 | CONFIRMADO |
| Bien que se piensa vender | La Secc. 17 **no** detiene la depreciación porque se planee vender el bien; no hay un equivalente a NIIF 5 (con NIIF completas sí se detiene). En PYMES el estado `held_for_sale` no debe frenar la corrida. | Módulo 17, comparativo con NIIF completas | CONFIRMADO (agregado en la verificación) |
| Revelaciones | Por clase: bases de medición, métodos, vidas o tasas, valor bruto, depreciación acumulada y conciliación de saldos (17.31). | Módulo 17 | CONFIRMADO |

### 2.1 Diferencias entre lo tributario y lo contable (lo que debe calcular el sistema)

| Situación | Tipo de diferencia | Efecto |
|---|---|---|
| Vida contable menor que la mínima fiscal (cocina a 8 años con tope del 10 %) | Temporaria deducible | Hoy el exceso no se deduce y se registra un activo por impuesto diferido. Se recupera cuando termina la vida contable. |
| Vida contable mayor que la mínima fiscal (muebles a 12 años) | Ninguna | La depreciación queda bajo el tope y se deduce completa. No se puede deducir más de lo contabilizado (PROBABLE). |
| Revalúo | Permanente (SRI) | La depreciación del revalúo se suma como no deducible y no genera impuesto diferido tributario. |
| Vehículo > USD 35 000 | Permanente | Toda su depreciación es no deducible. |
| Deterioro | Temporaria (num. 4) | No deducible, con impuesto diferido. |
| Cómputo a 3 años (33,33 %) con tope del 33 % | Temporaria mínima | USD 0,33 al mes por cada USD 1 200. Se puede configurar 37 meses o aceptar la diferencia (DUDOSO que el SRI la observe). |

---

## 3. Quién debe llevar estos registros

| Sujeto | Obligación contable | Efecto de la depreciación en el IR | Formularios y entes | Estado |
|---|---|---|---|---|
| **Sociedad** (S.A., Cía. Ltda., **SAS**) | Siempre lleva contabilidad (LRTI art. 19), firmada por un contador (RLRTI art. 37), bajo NIIF. | Deducible dentro de los topes. Tarifa general del 25 % (LRTI art. 37). | Form. 101; Supercias (estados financieros anuales); en Quito, patente + 1,5 por mil | CONFIRMADO |
| **Persona natural obligada** | Si el año anterior tuvo ingresos > **USD 300 000**, capital propio al 1-ene > **USD 180 000**, o costos y gastos > **USD 240 000**. Si ya llevó contabilidad, solo puede dejarla con autorización previa del Director Regional del SRI. | Deducible dentro de los topes; se usa la tabla de personas naturales. | Form. 102 (obligados); patente + 1,5 por mil | CONFIRMADO (RLRTI art. 37) |
| **Persona natural no obligada** (régimen general) | Lleva una **cuenta de ingresos y egresos** con fecha, concepto, comprobante y valor, y conserva los respaldos 7 años (RLRTI art. 38). | La norma no distingue, así que deducir la depreciación con respaldo es plausible, pero no encontré una regla explícita. | Form. 102; en Quito **solo patente** (USD 15 fijos desde 2025) | DUDOSO |
| **RIMPE negocio popular** (persona natural, ingresos ≤ USD 20 000) | Registro de ingresos y gastos (LRTI art. 97.7 a). | **Ninguno**: paga una cuota fija según **ingresos brutos** (USD 0 a 60). | Declaración RIMPE; patente | CONFIRMADO |
| **RIMPE emprendedor** (ingresos ≤ USD 300 000, persona natural o sociedad) | Contabilidad "cuando la normativa así lo disponga": las sociedades siempre y las personas naturales según el art. 37. Si no, registro de ingresos y gastos (art. 97.7 b). | **Ninguno** en el IR. Hasta USD 20 000 paga una cuota fija de USD 0 a 60. Desde USD 20 000 paga una fracción básica (USD 60 a 2 797,50) más un tipo marginal del 1 % al 2 % sobre el excedente, siempre sobre ingresos brutos (art. 97.6, reformado por la Ley R.O. 461-S, 20-dic-2023). Se declara y paga hasta junio (art. 97.8). El registro sirve para la gestión, para el 1,5 por mil y, si es sociedad, para la Supercias. | Declaración RIMPE; Supercias si es sociedad | CONFIRMADO |

Notas: la actividad de restaurante **no** está excluida del RIMPE (art. 97.4). El RIMPE es obligatorio por 3 años mientras los ingresos no superen USD 300 000 (art. 97.5). **CONFIRMADO** en la compilación LRTI del 1-IV-2026.

---

## 4. Qué se declara, dónde y cuándo

| Obligación | Qué incluye de activos fijos | Plazo | Fuente | Estado |
|---|---|---|---|---|
| **IR de sociedades, Form. 101** | Balance: PPE por clase (muebles y enseres; maquinaria, equipo, instalaciones y adecuaciones; equipo de computación y software; vehículos), separando **costo histórico** y **ajuste por revalúo**, más depreciación y deterioro acumulados. Resultados: **costo** y **gasto** de "depreciación no acelerada de PPE" y "depreciación del reavalúo de PPE", cada una con su "valor no deducible", más una línea heredada de "depreciación acelerada". Conciliación: **generación y reversión** de diferencias temporarias, en valores brutos. | Del **10 al 28 de abril**, según el noveno dígito del RUC (1 → 10 abr … 0 → 28 abr) | RLRTI art. 72; SRI, guía XML/JSON Renta Sociedades: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/882062c2-0874-49de-8f9c-3d1622025a24/Gu%C3%ADa%20para%20el%20contribuyente%20llenado%20de%20XML%20y%20JSON%20formulario%20Renta%20Sociedades.pdf | Plazos y nombres de líneas CONFIRMADO. **No incluyo números de casillero**: la guía no tiene fecha visible y la numeración cambia cada ejercicio. |
| **IR de personas naturales, Form. 102** | Lo mismo que la 101 si lleva contabilidad. | Del **10 al 28 de marzo**, según el noveno dígito | RLRTI art. 72 | CONFIRMADO |
| **Conciliación tributaria** | Suma los gastos no deducibles (exceso sobre el tope, revalúo, vehículos > USD 35 000) y resta las deducciones adicionales, como el 100 % verde. | Con el Form. 101/102 | RLRTI art. 46 | CONFIRMADO |
| **Supercias** (solo compañías) | Estados financieros anuales con notas (movimiento de PPE, Secc. 17.31), informe de gerencia y actas. | Primer cuatrimestre: **30 de abril**. Para el ejercicio 2025 se prorrogó al **4-may-2026** (Res. SCVS-INPAI-2026-00009783). Multa de hasta 12 SBU para el representante legal. | Boletines UTPL 05 y 10 de 2026; KCH; Moore Ecuador No. 154 (mar-2026): https://ec.moore-global.com/wp-content/uploads/sites/12/2026/03/Conectados-Moore-No.-154-Superintendencia-de-Companias-recuerda-plazo-para-presentar-Estados-Financieros-2025-2.pdf | PROBABLE |
| Auditoría externa | Obligatoria para compañías nacionales con activos > **1 366 SBU** (antes USD 500 000), desde el ejercicio 2025. | Contratar hasta el 30 de septiembre | Res. SCVS-INC-DNCDN-2025-0005 (R.O. 118-S, 5-sep-2025), según NMSLaw: https://nmslaw.com.ec/blog/2025/09/14/ecuador-nuevos-umbrales-auditoria-externa-companias/ | PROBABLE |
| **Quito: 1,5 por mil sobre activos totales** | **Activos totales** del año anterior (corrientes, fijos netos y diferidos) **menos obligaciones de hasta un año y pasivos contingentes** (COOTAD arts. 552–555; las ordenanzas cantonales ubican esa deducción en el art. 553, inciso 2). Lo pagan los **obligados a llevar contabilidad** con actividad permanente. | **Junio**, junto con la patente, según el noveno dígito. En 2026 el dígito 1 vencía el 10 de junio y luego cada dos días, hasta el dígito 9 el 26 de junio. El dígito 0 vencía el 28 de junio según Primicias y Elyex, o el 30 según Expreso; el 28 cayó domingo, así que la **fecha final es DUDOSA**. Desde 2026 se declara **por separado** de la patente. Multa del 3 % mensual del impuesto (Código Municipal, art. 1542, según Expreso). | gob.ec, trámite DMQ (actualizado 2024-08-21): https://www.gob.ec/gaddmq/tramites/declaracion-impuestos-patente-15-x-mil-activos-totales-quito · Expreso (19-jun-2026): https://www.expreso.ec/quito/pago-patente-quito-municipio-descarta-fallas-reporta-20-000-declaraciones-286303.html | Sujetos y mes de junio CONFIRMADO; base COOTAD PROBABLE (citada por ordenanzas cantonales); multa PROBABLE |
| **Quito: patente de obligados** | Se calcula sobre el patrimonio según la tabla del Código Municipal (COOTAD art. 548: mínimo USD 10, máximo USD 25 000). | Junio, según el noveno dígito | gob.ec DMQ; ordenanzas de Rumiñahui y Daule | PROBABLE |
| **Quito: patente de no obligados** | **USD 15 fijos**, sin declaración: el título se genera a partir del RUC. Aplica con RUC activo al menos 183 días en el año. | Del 10 de julio al 31 de diciembre de 2026 | El Comercio y Primicias (jun/jul-2026): https://www.primicias.ec/quito/declaracion-patente-municipal-junio-pago-calendario-124363/ | PROBABLE. La exención de artesanos calificados y el número de la Ord. Metropolitana 086-2024 **no se pudieron verificar**: DUDOSO |

---

## 5. Activos típicos de un restaurante

Las vidas "contables sugeridas" son una **propuesta inicial** para configurar cada tenant, no una norma. El contador las ajusta.

| Activo | Clase fiscal | Tope | Vida contable sugerida | ¿Diferencia temporaria? | Nota |
|---|---|---|---|---|---|
| Terreno | — | 0 % | No se deprecia | — | Separar terreno y edificio (17.8) |
| Local propio (edificio) | Inmuebles | 5 % | 20–40 años | Solo si la vida es < 20 años | Componentes: techo, instalaciones |
| Adecuaciones en local **arrendado** (cocina, baños, extractor de obra) | Instalaciones | 10 % | La menor entre vida útil y plazo del arriendo (17.21 d) | Sí, si el arriendo es < 10 años | Tratamiento fiscal DUDOSO; consultar |
| Cocina industrial, hornos, planchas, freidoras, campana | Maquinaria y equipos | 10 % | 8–10 años | Sí, si es < 10 | El gas y la instalación son parte del costo |
| Refrigeración (cuarto frío, refrigeradoras, congeladores, vitrinas) | Equipos | 10 % | 7–10 años | Sí, si es < 10 | El compresor puede tratarse como componente |
| Lavavajillas industrial, licuadoras industriales, cafetera espresso | Equipos | 10 % | 5–10 años | Sí, si es < 10 | |
| Mesas, sillas, barras, estanterías de acero inoxidable | Muebles | 10 % | 5–10 años | Sí, si es < 10 | Las sillas de alto uso duran menos |
| Generador eléctrico, UPS | Maquinaria | 10 % | 10 años | — | Muy relevante por los cortes de luz |
| Paneles solares de autoabastecimiento | Instalaciones o equipos | 10 % | 10–20 años | — | **+100 % de deducción** con certificación ambiental, con tope del 5 % de los ingresos totales |
| Computadoras, tablets, impresoras de comandas, **POS**, servidor | Cómputo | 33 % | 3 años (con 37 meses no hay diferencia) | Mínima | |
| Software con licencia perpetua | Software | 33 % | 3 años | — | Las suscripciones **SaaS son gasto**, no activo |
| Cámaras, TV, audio | Equipos | 10 % | 3–5 años | Sí | Clasificar una cámara IP como "cómputo" es DUDOSO |
| Rótulo luminoso, letrero | Instalaciones | 10 % | 5–10 años | Sí, si es < 10 | |
| Moto o camioneta de reparto | Vehículos | 20 % | 5 años | — | Con avalúo > USD 35 000, nada es deducible |
| Vajilla, cristalería, cubiertos, ollas pequeñas | — | — | Gasto o **inventario de menaje** | — | Por materialidad y roturas; lo decide el contador (PROBABLE) |

---

## 6. Modelo de datos propuesto (Supabase, multi-tenant)

Reglas del repo que aplican: RLS en toda tabla; el cálculo de dinero se hace **en Postgres** con una función `SECURITY DEFINER` que fija `search_path` y hace `revoke … from public, anon, authenticated`; identificadores en inglés; migración idempotente.

### 6.1 Tablas

| Tabla | Campos clave | Notas |
|---|---|---|
| `asset_categories` | `id, tenant_id, code, name, tax_class` (enum: `real_estate_5, machinery_equipment_furniture_10, vehicles_20, computers_software_33, land_0`), `tax_max_annual_rate numeric(5,4), default_useful_life_months, default_residual_pct, asset_account, accum_dep_account, dep_expense_account, dep_cost_account` | Los topes viven en datos, no en código. Semilla con los 4 topes del RLRTI. |
| `fixed_assets` | `id, tenant_id, branch_id` (sucursal), `code` (único por tenant, para el QR), `category_id, name, brand, model, serial_number, location, custodian_employee_id` (responsable), `supplier_id, invoice_number, invoice_access_key` (clave de acceso SRI de 49 dígitos), `purchase_date, available_for_use_date, cost_price, cost_installation, cost_transport, cost_other, nonrecoverable_vat, total_cost` (columna generada), `residual_value, useful_life_months, method` (`straight_line, units_of_production, declining_balance`), `tax_max_annual_rate` (copiada de la categoría; editable con motivo), `is_vehicle_over_tax_cap bool, vehicle_sri_appraisal, cost_center` (`cost_of_sales, selling, admin`), `parent_asset_id` (componentes), `status` (`in_transit, in_use, idle, under_repair, held_for_sale, disposed, sold`), `warranty_until, insurance_policy, accumulated_dep, accumulated_tax_dep, accumulated_impairment, revaluation_surplus, book_value` (estos últimos los mantiene la función) | `available_for_use_date` marca el inicio de la depreciación (17.20). Restricción: `residual_value <= total_cost`. |
| `asset_documents` | `id, tenant_id, asset_id, kind` (`invoice, photo, warranty, disposal_act, police_report, appraisal, insurance`), `storage_path, mime, sha256, uploaded_by, uploaded_at, retain_until` | Bucket **privado** con URL firmadas. `retain_until` = fin de la deducción + 7 años. |
| `asset_events` (solo inserción) | `id, tenant_id, asset_id, type` (`acquired, placed_in_service, transfer_branch, custodian_change, improvement, revaluation, impairment, impairment_reversal, estimate_change, held_for_sale, disposal, sale`), `event_date, amount, from_branch_id, to_branch_id, data jsonb, reason, created_by` | Pista de auditoría. Una mejora aumenta el costo y puede alargar la vida. |
| `depreciation_periods` | `tenant_id, period` (`YYYY-MM`), `status` (`open, calculated, posted, closed`), `run_at, run_by, journal_entry_id` | Bloqueo de período: un mes cerrado no se recalcula. |
| `asset_depreciation_lines` | `tenant_id, period, asset_id, branch_id, accounting_dep, tax_deductible_dep, nondeductible_temp, nondeductible_perm, revaluation_dep, accumulated_after, book_value_after` | Única por `(asset_id, period)`, así que repetir la corrida no duplica. |
| `deferred_tax_ledger` | `tenant_id, fiscal_year, asset_id, generation, reversal, tax_rate, dta_balance` | Num. 14 del RLRTI; la reversión empieza el año siguiente al fin de la vida contable. |
| `asset_disposals` | `asset_id, date, type` (`sale, scrap, donation, theft, casualty`), `proceeds, vat, book_value_at_date, gain_loss, tax_gain_loss, buyer_id, act_document_id, insurance_recovery` | La venta se hace con factura; el robo exige denuncia. |
| `asset_policies` | `tenant_id, capitalization_threshold, first_month_rule` (`full_month_if_before_day_16` / `next_month`), `review_cycle` | Política de cada tenant; la fija el contador. |

### 6.2 Fórmulas (línea recta)

- `depreciable = total_cost − residual_value`
- `accounting_dep_month = round(depreciable / useful_life_months, 2)`. El **último mes absorbe** el redondeo para cerrar exacto en `depreciable`.
- `tax_cap_month = round(total_cost × tax_max_annual_rate / 12, 2)`
- `tax_deductible_dep` es 0 si `is_vehicle_over_tax_cap`; en otro caso, `min(accounting_dep_month, tax_cap_month)`. El revalúo nunca es deducible.
- `nondeductible_temp = accounting_dep_month − tax_deductible_dep`. Si es vehículo > USD 35 000 o revalúo, el monto va a `nondeductible_perm`.
- Reversión: al terminar la vida contable, el saldo temporario acumulado se deduce en partes iguales durante los años fiscales que faltan de la vida mínima fiscal, sin pasar el tope anual.
- `book_value = total_cost − accumulated_dep − accumulated_impairment (+ revaluation)`

### 6.3 Cierre mensual

1. Capitalizar las compras del mes: pasan de `in_transit` a `in_use` con su `available_for_use_date`.
2. Ejecutar `run_depreciation(tenant, period)`. Es una función definer que valida el rol (admin o contador), que el período esté abierto y que no se salten meses. Inserta las líneas con `on conflict do nothing`.
3. Generar el asiento agrupado por sucursal, categoría y centro de costo.
4. Marcar el período como `posted` y luego `closed`. Reabrirlo exige un evento con motivo.
5. En el cierre anual: prueba de deterioro (Secc. 27), revisión de vidas si hay indicios, libro de impuesto diferido, conciliación y **toma física** con QR para cuadrar el registro con el mayor.

### 6.4 Datos personales (LOPDP)

El "responsable" es un empleado: se guarda solo su id, sin cédula. Las fotos de activos no deben mostrar personas. Las facturas de proveedores que son personas naturales contienen RUC o cédula, así que van en bucket privado con acceso por rol. (PROBABLE; ver la investigación LOPDP aparte.)

---

## 7. Ejemplo resuelto: "Sucursal Centro" (sociedad SAS, IR 25 %, ejercicio 2026)

Política: la depreciación mensual empieza en el mes de `available_for_use_date` si esa fecha es el día 15 o antes, y en el mes siguiente si es después. Para simplificar se ignora el 15 % de participación laboral.

### 7.1 Activos

| Código | Activo | Costo total | Residual | Vida contable | Puesta en uso | Dep. contable/mes | Tope fiscal/mes | Diferencia/mes |
|---|---|---|---|---|---|---|---|---|
| CEN-MAQ-001 | Cocina industrial (5 200 + instalación de gas 400 + flete 100) | 5 700,00 | 300,00 | 96 meses (8 años) | 2026-01-02 | **56,25** | 5 700 × 10 % / 12 = **47,50** | 8,75 (temporaria) |
| CEN-COM-001 | POS + computadora | 1 200,00 | 0 | 36 meses | 2026-03-20 → abril | **33,33** (último mes 33,45) | 1 200 × 33 % / 12 = **33,00** | 0,33 (temporaria) |
| CEN-VEH-001 | Moto de reparto | 2 400,00 | 400,00 | 60 meses | 2026-02-01 | **33,33** (último mes 33,53) | 2 400 × 20 % / 12 = **40,00** | 0 |
| CEN-VEH-002 | Camioneta con avalúo SRI de USD 38 000 | 38 000,00 | 8 000,00 | 60 meses | 2026-07-01 | **500,00** | 0 (art. 10 num. 18) | 500 (**permanente**) |

### 7.2 Asiento de depreciación de abril de 2026 (sin la camioneta)

| Cuenta | Centro de costo | Debe | Haber |
|---|---|---|---|
| Costo de ventas – depreciación de maquinaria y equipo de cocina | Cocina Centro | 56,25 | |
| Gasto de ventas – depreciación de equipo de cómputo | Salón Centro | 33,33 | |
| Gasto de ventas – depreciación de vehículos | Delivery Centro | 33,33 | |
| (−) Depreciación acumulada de maquinaria y equipo | | | 56,25 |
| (−) Depreciación acumulada de equipo de cómputo | | | 33,33 |
| (−) Depreciación acumulada de vehículos | | | 33,33 |
| **Total** | | **122,91** | **122,91** |

Desde julio se suman 500,00 por la camioneta en las cuentas de vehículos.

### 7.3 Resumen anual de 2026 y conciliación

| Activo | Meses | Dep. contable | Deducible | No deducible temporaria | No deducible permanente |
|---|---|---|---|---|---|
| Cocina | 12 | 675,00 | 570,00 | 105,00 | — |
| POS/PC | 9 | 299,97 | 297,00 | 2,97 | — |
| Moto | 11 | 366,63 | 366,63 | — | — |
| Camioneta | 6 | 3 000,00 | 0,00 | — | 3 000,00 |
| **Total** | | **4 341,60** | **1 233,63** | **107,97** | **3 000,00** |

- En la conciliación se suman 3 107,97 como gastos no deducibles. Los 107,97 se registran como **generación** de diferencia temporaria.
- Activo por impuesto diferido: 107,97 × 25 % = **26,99**. Asiento al 31-dic: débito a *Activo por impuesto diferido* 26,99 y crédito a *Ingreso por impuesto a la renta diferido* 26,99.

### 7.4 Ciclo completo de la cocina

| Años | Dep. contable por año | Deducible por año | Diferencia acumulada | Saldo del activo diferido |
|---|---|---|---|---|
| 2026–2033 (8 años) | 675,00 | 570,00 | Sube 105 por año hasta 840,00 | Sube 26,25 por año hasta 210,00 |
| 2034 | 0 (terminó la vida contable) | **420,00** (840 ÷ 2 años que faltan de la vida fiscal de 10 años; no pasa el tope de 570) | 420,00 | 105,00 |
| 2035 | 0 | **420,00** | 0 | 0 |
| **Total** | **5 400,00** | **5 400,00** | — | — |

### 7.5 Baja: venta del POS el 31-mar-2028 por USD 200 + IVA

- Contable: 24 meses × 33,33 = 799,92 de depreciación acumulada; valor en libros 400,08; **pérdida de 200,08**.
- Asiento: débitos a *Bancos* 200,00 + IVA, *Depreciación acumulada de cómputo* 799,92 y *Pérdida en venta de PPE* 200,08; créditos a *Equipo de cómputo* 1 200,00 e *IVA por pagar* (tarifa vigente).
- Fiscal: se dedujeron 24 × 33 = 792,00, así que la base fiscal es 408,00 y la pérdida fiscal 208,00. El num. 14 no regula qué pasa con el saldo diferido (7,92 × 25 %) si el bien se vende antes de que termine la vida contable; el num. 4 sí lo aclara, pero solo para el deterioro. **DUDOSO: confirmar con el contador.**

---

## 8. Preguntas abiertas para el contador o el SRI

1. ¿Cuál es el umbral de capitalización (USD) y el menaje va a gasto o a inventario?
2. ¿Las adecuaciones en local arrendado son "instalaciones" al 10 % o se amortizan según el art. 28 num. 7?
3. ¿Puede una persona natural no obligada deducir depreciación, y cómo la sustenta en el Form. 102?
4. ¿Qué pasa con el impuesto diferido del num. 14 si se vende o se da de baja un activo antes de que termine su vida contable?
5. ¿Qué números de casillero tendrá el Form. 101 del ejercicio 2026? Tomarlos del formulario vigente cuando el SRI lo publique.
6. ¿Adoptará la SCVS la 3.ª edición de NIIF para PYMES para 2027?

## 9. Fuentes (consultadas el 2026-10-09)

| # | Fuente | Fecha del documento | Uso |
|---|---|---|---|
| 1 | SRI – Reglamento LRTI (última reforma 2026-05-22): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/7169103f-f014-4bf2-bf24-fb29b34e8d07/REGLAMENTO_PARA_APLICACION_LEY_DE_REGIMEN_TRIBUTARIO_INTERNO.pdf | 2026-05-22 | Arts. 28, innumerado posterior al 28, 37, 38, 46, 72; Transitoria 29.ª |
| 2 | SRI – Reglamento LRTI (última reforma 2025-11-18): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/0a735a5a-a79c-4cef-851c-c135ad3c322a/REGLAMENTO_PARA_APLICACION_LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_LRTI.pdf | 2025-11-18 | Contraste |
| 3 | LRTI codificada (Ediciones Legales, vía ESPOL): https://www.dspace.espol.edu.ec/bitstream/123456789/68095/1/LEY_DE_R%c3%89GIMEN_TRIBUTARIO_INTERNO_LRTI_2026.pdf | Última reforma 1-IV-2026 | Arts. 10, 19, 37, 65, 97.1–97.10 |
| 4 | EY Tax Alert sobre el Decreto 586: https://www.ey.com/content/dam/ey-unified-site/ey-com/es-ec/technical/tax/documents/ey-tax-alert-nov20-reglamento-lrti-decreto-no586.pdf | nov-2022 | Eliminación de la depreciación acelerada |
| 5 | EY Tax Alert, comparativo del RLRTI: https://ey.com/content/dam/ey-unified-site/ey-com/es-ec/technical/tax/documents/ey-tax-alert-nov1-reformas-reglamento-aplicacion-ley-regimen-tributario-interno.pdf | nov-2022 | Texto antes y después de la reforma |
| 6 | IFRS Foundation – Módulo educativo 17 (texto completo de la Secc. 17, 3.ª ed.): https://www.ifrs.org/content/dam/ifrs/supporting-implementation/smes/2026-modules/module-17.pdf | 2026 | 17.2–17.33; vigencia 2027 |
| 7 | IFRS – NIC 16: https://www.ifrs.org/issued-standards/list-of-standards/ias-16-property-plant-and-equipment/ | Vigente | Reconocimiento y costo |
| 8 | SRI – Guía XML/JSON Renta Sociedades (Form. 101): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/882062c2-0874-49de-8f9c-3d1622025a24/Gu%C3%ADa%20para%20el%20contribuyente%20llenado%20de%20XML%20y%20JSON%20formulario%20Renta%20Sociedades.pdf | Sin fecha visible | Líneas de PPE y depreciación |
| 9 | gob.ec – Patente y 1,5 por mil en Quito: https://www.gob.ec/gaddmq/tramites/declaracion-impuestos-patente-15-x-mil-activos-totales-quito | Actualizado 2024-08-21 | Sujetos, requisitos y base legal |
| 10 | Expreso: https://www.expreso.ec/quito/pago-patente-quito-municipio-descarta-fallas-reporta-20-000-declaraciones-286303.html | 2026-06-19 | Calendario 2026, declaraciones separadas, multa |
| 11 | Primicias: https://www.primicias.ec/quito/declaracion-patente-municipal-junio-pago-calendario-124363/ | 2026-06-10 | Ventana del 10 al 28 de junio; USD 15 desde julio |
| 12 | El Comercio, patente de USD 15: https://www.elcomercio.com/actualidad/negocios/quito-establece-patente-municipal-dolares-ruc/ | jul-2026 | No obligados |
| 13 | Ordenanzas cantonales que transcriben el COOTAD 548/553/555 (Mejía, Rumiñahui, Durán): https://www.gob.ec/regulaciones/ordenanza-reglamenta-determinacion-recaudacion-cobro-15-mil-activos-totales-gobierno-autonomo-descentralizado-municipal-canton-mejia-provincia-pichincha | Varias | Base del 1,5 por mil y rango de la patente |
| 14 | Ferrere, Res. SCVS 2019-0009: https://www.ferrere.com/en/news/ecuador-nuevos-montos-para-pymes/ | 2019-09 | Umbrales PYMES/NIIF |
| 15 | Moore Ecuador No. 154: https://ec.moore-global.com/wp-content/uploads/sites/12/2026/03/Conectados-Moore-No.-154-Superintendencia-de-Companias-recuerda-plazo-para-presentar-Estados-Financieros-2025-2.pdf | 2026-03 | Plazo de la Supercias |
| 16 | NMSLaw, auditoría externa: https://nmslaw.com.ec/blog/2025/09/14/ecuador-nuevos-umbrales-auditoria-externa-companias/ | 2025-09-14 | Umbral de 1 366 SBU |
| 17 | factuplan (2026-05-15) y tinsa (2026-07-28) | 2026 | **Ejemplos de fuentes desactualizadas; no usar** |

---

## 10. Verificación (revisión adversarial, 2026-10-09)

Método: se descargaron y leyeron los textos primarios (RLRTI del SRI con última reforma
2026-05-22; LRTI de Ediciones Legales con última reforma R.O. 256-3S, 1-IV-2026; Módulo 17 de
la IFRS Foundation, 3.ª ed.; guía XML del Form. 101 del SRI) y se buscó cada artículo citado.
Las 18 URL del documento respondieron HTTP 200 el 2026-10-09. Lo que solo tiene prensa o
estudios jurídicos como fuente sigue PROBABLE.

### 10.1 Confirmado contra el texto primario

| Afirmación | Fuente leída | Resultado |
|---|---|---|
| Topes 5 / 10 / 20 / 33 %, terrenos excluidos, "se aplicarán estos últimos" si la técnica da menos | RLRTI art. 28 num. 6 a) | CONFIRMADO |
| Depreciación acelerada eliminada (numeral sustituido por D.E. 586, R.O. 186-S, 10-nov-2022) | RLRTI, nota del num. 6; EY nov-2022 ("Se elimina la posibilidad de solicitar la depreciación acelerada") | CONFIRMADO |
| Literales b) a g): repuestos (mín. 5 años, Director Zonal), usados, aportes, revalúo, internación temporal, certificación ambiental; g) sustituido por D.E. 176 (R.O. 507-S, 28-feb-2024) | RLRTI art. 28 num. 6 | CONFIRMADO |
| Pérdidas por caso fortuito o delito, documentos ≥ 6 años | RLRTI art. 28 num. 8 a) | CONFIRMADO |
| Conservación 7 años y plazo contado desde que termina la deducción (físico o electrónico) | RLRTI art. 37 y art. innumerado posterior al 38 | CONFIRMADO |
| Impuesto diferido nums. 4, 6 y 14; "únicamente en los siguientes casos" | RLRTI art. innumerado posterior al 28 | CONFIRMADO |
| Num. 14 solo para activos comprados desde 2023 | RLRTI, Disposición Transitoria Vigésima Novena | CONFIRMADO |
| Vehículos con avalúo > USD 35 000: ninguno de los 4 deducibles; excepciones | LRTI art. 10 num. 18 (sustituido por R.O. 461-S, 20-XII-2023) | CONFIRMADO |
| Revalúo no deducible | RLRTI art. 28 num. 6 e) y LRTI art. 10 num. 7 | CONFIRMADO |
| Obligados a llevar contabilidad: 300 000 / 180 000 / 240 000 | RLRTI art. 37; LRTI art. 19 | CONFIRMADO |
| Tarifa de sociedades 25 % | LRTI art. 37 | CONFIRMADO |
| RIMPE: ≤ USD 300 000; negocio popular ≤ USD 20 000 y cuota de USD 0 a 60; obligatorio 3 años; restaurantes no excluidos | LRTI arts. 97.3 a 97.7 | CONFIRMADO |
| Plazos del IR: sociedades 10 a 28 de abril; personas naturales 10 a 28 de marzo, por noveno dígito | RLRTI art. 72 | CONFIRMADO |
| Líneas del Form. 101: depreciación acelerada / no acelerada / del reavalúo con su "valor no deducible"; generación y reversión de la diferencia por límites de depreciación | Guía XML/JSON Renta Sociedades | CONFIRMADO |
| Conciliación: se resta el 100 % adicional "verde" | RLRTI art. 46 num. 13 | CONFIRMADO |
| Secc. 17: 17.2, 17.4, 17.5, 17.6, 17.8, 17.10, 17.15–17.15D, 17.16, 17.18–17.22, 17.24, 17.27–17.29, 17.31; juicio de materialidad en la política de capitalización; vigencia desde el 1-ene-2027 con aplicación anticipada | Módulo 17 (texto íntegro de la Secc. 17) | CONFIRMADO |
| Aritmética de los ejemplos 7.1 a 7.5 (56,25; 47,50; 33,45; 33,53; 122,91; 4 341,60; 1 233,63; 107,97; 26,99; 840/2 = 420; 799,92; 200,08; 208,00) | Recalculado | CONFIRMADO |

### 10.2 Corregido en el texto

| Afirmación | Antes | Después |
|---|---|---|
| Deducción verde | 100 % adicional, sin límite | 100 % adicional con **tope del 5 % de los ingresos totales**; no aplica si la compra la exigía la autoridad ambiental; "no constituye depreciación acelerada" (LRTI art. 10 num. 7; RLRTI art. 46 num. 13) |
| Uso del diferido del num. 14 | "años restantes de la vida útil (fiscal)", CONFIRMADO | Texto literal CONFIRMADO; leerlo como vida fiscal es PROBABLE |
| Desmantelamiento | No se mencionaba | Su depreciación no es deducible y genera diferido (num. 3) |
| NIC 16, revisión anual de residual y vida | PROBABLE | CONFIRMADO (comparativo del Módulo 17) |
| IVA en el costo | PROBABLE | CONFIRMADO: 17.10 a) solo incluye impuestos no recuperables |
| Método basado en ingresos | Prohibido, sin más | Prohibido en la 3.ª ed. (rige en 2027); NIC 16 ya lo prohibía |
| Bien que se piensa vender | No se mencionaba | En PYMES se sigue depreciando (no hay NIIF 5) |
| Salida de la contabilidad (persona natural) | "autorización del SRI" | "autorización previa del Director Regional del SRI" (RLRTI art. 37) |
| Tarifa RIMPE emprendedor | "tabla progresiva del 1 % al 2 %" | Cuota fija de USD 0 a 60 hasta USD 20 000; después, fracción básica + 1 % a 2 % sobre el excedente; se paga hasta junio (arts. 97.6 y 97.8). La compilación imprime 2 797,52 como fracción del último tramo, pero el cálculo da 2 797,50 |
| Plazo del 1,5 por mil en Quito, 2026 | "del 10 al 30 de junio" | Dígito 1 → 10 jun … dígito 9 → 26 jun; el dígito 0 vence el 28 (Primicias, Elyex) o el 30 (Expreso): DUDOSO. Además, la tabla de fuentes ya decía "10 al 28", lo que contradecía el texto |
| Patente de USD 15 | Artesanos exentos y Ord. 086-2024, PROBABLE | DUDOSO: no se encontró respaldo |
| Base del 1,5 por mil | COOTAD 552–555 | La deducción de obligaciones de hasta un año y de pasivos contingentes está en el art. 553, inciso 2, según las ordenanzas cantonales (PROBABLE) |

### 10.3 Sigue PROBABLE o DUDOSO (sin texto oficial a mano)

| Afirmación | Estado | Motivo |
|---|---|---|
| Prórroga de la Supercias al 4-may-2026 (Res. SCVS-INPAI-2026-00009783) | PROBABLE | KCH (1-may-2026) cita número y fecha; no se vio la resolución |
| Multa de hasta 12 SBU por no presentar estados financieros | PROBABLE | Moore No. 154 (mar-2026) |
| Auditoría externa con activos > 1 366 SBU; contratar hasta el 30 de septiembre | PROBABLE | NMSLaw y Elyex; el 30-sep sale de la regla de "90 días antes del cierre" (Ley de Compañías art. 321, según una Procuraduría universitaria) |
| Umbrales de PYMES (< USD 4 M de activos, ≤ USD 5 M de ventas, < 200 trabajadores) | PROBABLE | Ferrere (17-sep-2019) cita la Res. SCVS-INC-DNCDN-2019-0009, R.O. 39 |
| Patente de COOTAD art. 548: mínimo USD 10, máximo USD 25 000 | PROBABLE | La reproducen ordenanzas de Rumiñahui (2025) y Pedro Vicente Maldonado (2024) |
| Adopción en Ecuador de la 3.ª edición de NIIF para PYMES | DUDOSO | No se encontró una resolución de la SCVS |
| Umbral de capitalización fijado por ley | DUDOSO | No se encontró ninguno; es una ausencia, no una prueba |
| Qué pasa con el diferido del num. 14 si el bien se vende antes del fin de la vida contable | DUDOSO | La norma no lo dice |
