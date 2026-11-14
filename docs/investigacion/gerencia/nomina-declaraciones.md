# Nómina Ecuador 2026 · Declaraciones y registros periódicos del empleador (IESS, MDT, SRI)

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

- Fecha de investigación: 2026-10-09 (todas las fuentes consultadas ese día).
- Alcance: empleador privado bajo Código del Trabajo (restaurante; cadena con locales en varias ciudades, posiblemente Galápagos). No cubre sector público.
- Autoría: subagente de investigación (IA). **Debe revisarlo un contador y un abogado laboral antes de programar reglas.**
- Leyenda de estado:
  - **CONFIRMADO**: lo leí en el texto oficial (norma, archivo descargado de sri.gob.ec / trabajo.gob.ec / iess.gob.ec, o ficha de gob.ec).
  - **PROBABLE**: fuente secundaria seria y coherente con otras, u oficial pero con fecha antigua.
  - **DUDOSO**: no verificado, fuentes en conflicto, o deducción mía.

---

## 0. Lo esencial

1. **Ninguna entidad (IESS, Ministerio del Trabajo, SRI) ofrece una API pública** para que un sistema de nómina presente declaraciones o registros. Todo termina en un portal con usuario y clave del empleador. (PROBABLE: no encontré ninguna; el único web service público del SRI es el de comprobantes electrónicos, que no sirve para nómina.)
2. **Sí existen formatos de archivo oficiales** que el sistema puede generar listos para subir:
   - SRI · Anexo RDEP: **XML con esquema XSD público** y ficha técnica (CONFIRMADO).
   - MDT · Sistema de Salarios en Línea: **CSV** para décimo tercero, décimo cuarto y utilidades (CONFIRMADO en manual oficial, pero el manual es de 2016 → PROBABLE vigente).
   - IESS · "Cargas batch" de novedades: un archivo por tipo de novedad, con formatos que **solo se descargan dentro del portal** (estructura no publicada → DUDOSO).
3. El **noveno dígito del RUC** del empleador decide los plazos del SRI (103 y RDEP) y del MDT (registro de décimos y utilidades). Es un dato por empresa (tenant), no por local.
4. La **región** del trabajador cambia el calendario del décimo cuarto: Costa e **Insular (Galápagos)** paga hasta el 15-mar; Sierra y Amazonía (Quito) hasta el 15-ago (CONFIRMADO).
5. **Domicilio tributario en Galápagos** mueve el plazo del formulario 103 al día 28 (CONFIRMADO, calendario SRI 2026).
6. Desde el **3-nov-2025** la declaración de retenciones (103) se tiene por no presentada si no se paga completa en el mismo proceso (PROBABLE, Res. NAC-DGERCGC25-00000030).
7. El **A.M. MDT-2025-053** (12-may-2025, vigente desde su firma) reformó el MDT-2023-140. El MDT ya no conserva los documentos que se suben; se pudieron descargar del SUT durante 12 meses (hasta ≈ may-2026). La custodia física y digital es solo del empleador, que además debe entregar al trabajador el original o una copia certificada de contratos, adendas, roles, utilidades y finiquito (Art. 6.1). También cambió plazos: registro del trabajador hasta **1 mes** después del ingreso y acta de finiquito en **15 días** (CONFIRMADO, texto oficial). El sistema debe guardar esos PDF firmados.
8. Hoy (9-oct-2026) está **abierta** la ventana de registro del décimo cuarto Sierra/Amazonía para RUC terminados en 6, 7, 8, 9, 0 (21-sep a 21-oct) (CONFIRMADO, cronograma de MDT-2023-140).
9. Automatizable con seguridad: calcular, generar archivos (XML, CSV, PDF), validar contra el esquema, recordar plazos, cuadrar contra lo que devuelve el portal y guardar evidencia. **Manual siempre:** entrar al portal con la clave, enviar, pagar y firmar.
10. Las normas cambian todos los años por resoluciones y acuerdos sueltos (ejemplos reales 2025-2026 en §5). Un vigilante semanal de fuentes oficiales es viable y útil.

---

## 1. Calendario maestro de obligaciones periódicas (empleador privado)

### 1.1 IESS

| # | Obligación | Periodicidad | Plazo | Canal / formato | ¿API? | Estado |
|---|---|---|---|---|---|---|
| I1 | Afiliar al trabajador y enviar el **aviso de entrada** | Por evento | Afiliado **desde el primer día de labor**; aviso **dentro de los primeros 15 días** | Portal IESS > Empleadores (uno por uno) o Cargas Batch | No | CONFIRMADO (Art. 73 LSS, citado textual en IESS-DG-2026-0090-R y en C.D. 677) |
| I2 | Avisos de **novedades**: modificación de sueldo, enfermedad, **separación (aviso de salida)** u otra novedad de la historia laboral | Por evento | **3 días término** desde el hecho | Portal IESS > Registro de novedades, o Cargas Batch | No | CONFIRMADO (Art. 73 LSS) |
| I3 | Tipos de novedad en el portal: nuevo sueldo, **variación de sueldo por extras**, modificación del número de días, aviso de salida, licencia sin remuneración, cambio de actividad sectorial | Mensual en la práctica (antes de generar la planilla) | Igual que I2 | Portal o batch | No | PROBABLE (ficha gob.ec citada por el buscador; no leí la lista completa) |
| I4 | **Pago de la planilla de aportes** (personal + patronal) | Mensual | **Dentro de 15 días posteriores al mes** que corresponde | El IESS genera la planilla con lo registrado (sueldo + novedades); el empleador genera el comprobante en el portal y paga en banco o por débito | No | CONFIRMADO (Art. 73 LSS; pieza IESS abr-2026; C.D. 677) |
| I5 | **Fondos de reserva** (8,33 % de la remuneración de aportación, desde el mes 13 con el mismo empleador) | Mensual | Si el trabajador pidió acumular: se deposita **junto con la planilla mensual**; si no: se paga en el rol | Planilla de fondos de reserva en el portal | No | PROBABLE (prensa + Res. C.D. 316 citada; no leí la ley de 2009) |
| I6 | **Regeneración de planillas** por errores u omisiones de novedades | Por evento | **Hasta el 15 del mes subsiguiente** | Portal o presencial (solicitud firmada a mano) | No | CONFIRMADO (gob.ec, act. 2024-10-10) |
| I7 | Novedades **extemporáneas** (más de 45 días) | Por evento | — | Presencial en Centro de Atención Universal | No | PROBABLE |

Notas IESS:
- Excepción: los empleadores del **sector agrícola** no envían avisos de entrada y salida (Art. 73 LSS). No aplica a restaurantes. CONFIRMADO.
- **Responsabilidad patronal**: si el empleador no paga dentro de **30 días plazo desde que está en mora**, responde por las prestaciones que el IESS no pueda dar (Art. 94 LSS, citado en IESS-DG-2026-0090-R). CONFIRMADO.
- Interés de mora: tasa máxima convencional del BCE + 4 puntos (Art. 89 LSS). PROBABLE (fuente secundaria).
- Si el día 15 cae en fin de semana o feriado, pagar el primer día hábil siguiente no se considera mora (Res. C.D. 517). PROBABLE: C.D. 517 es anterior a C.D. 625 (2021); verificar vigencia.
- Sentencia de la Corte Constitucional 105-21-IN/25 (abr-2026): el IESS debe pagar subsidio de maternidad y seguro de desempleo aunque el empleador esté en mora. CONFIRMADO (pieza informativa oficial del IESS).
- **No hay un "archivo de planilla" que el empleador suba**: la planilla sale de la historia laboral. El trabajo del sistema es asegurar que todas las novedades del mes estén registradas **antes** de generar el comprobante, y luego cuadrar el valor del IESS contra el cálculo propio. (DUDOSO: deducción mía a partir de las fichas de trámite.)
- Cargas Batch: ruta Trámites virtuales > Empleadores > Cargas Batch > "Procesos batch, novedades por procesos batch y formatos"; "un archivo por cada novedad"; sin costo. La estructura (campos, separador) **no está publicada fuera del portal**. CONFIRMADO lo primero (gob.ec, act. 2024-07-31); DUDOSO cualquier estructura.

### 1.2 Ministerio del Trabajo (MDT): SUT y Sistema de Salarios en Línea

Norma marco vigente: **Acuerdo Ministerial MDT-2023-140** (14-nov-2023, RO 447 de 29-nov-2023), "Normas generales aplicables al control de las obligaciones del empleador y los procedimientos de inspección". Derogó MDT-2019-199, MDT-2021-246 y capítulos de MDT-2017-0135 y MDT-2020-079. Fue **reformada por el A.M. MDT-2025-053** (12-may-2025: Arts. 5.1, 6, 6.1, 12, 12.1, 19, 20 y 24) y seguía vigente en jun-2026 (MDT-2026-0155 le añadió una transitoria). CONFIRMADO.

| # | Obligación | Periodicidad | Plazo | Canal / formato | ¿API? | Estado |
|---|---|---|---|---|---|---|
| M1 | **Registrar al trabajador / contrato** en la plataforma del MDT (SUT) | Por evento | **Hasta 1 mes** posterior al ingreso (Art. 6, sustituido por MDT-2025-053; antes: 15 días término) | SUT: formulario web por trabajador; subir el contrato en PDF es **optativo** | No | CONFIRMADO el plazo (corregido); PROBABLE que no existe carga masiva (no la encontré) |
| M2 | **Acta de finiquito**: elaborarla en la plataforma, firmarla y subir el PDF | Por evento | **15 días** desde la terminación (Art. 19, sustituido por MDT-2025-053; antes: 30 días). El acta firmada se sube **junto con el comprobante de pago** y el sistema genera un código hash | SUT + PDF firmado + comprobante | No | CONFIRMADO (corregido) |
| M3 | **Consignación** si el trabajador no cobra la liquidación | Por evento | 15 días para ubicar al extrabajador y pagarle directamente; si no se logra, consignación **en línea** en máximo 15 días más (Art. 20, sustituido por MDT-2025-053) | SUT + inspector + comprobante + roles de los últimos 3 meses | No | CONFIRMADO (corregido) |
| M4 | **Décimo tercero**: pago y registro | Anual | Pago hasta **24-dic**. Registro: dígitos **1-5: 05-ene a 05-feb**; **6-0: 06-feb a 06-mar** (Art. 11) | Salarios en Línea: de 1 a 10 trabajadores a mano; más de 10, **CSV** | No | CONFIRMADO |
| M5 | **Décimo cuarto, Costa e Insular** (incluye Galápagos) | Anual | Pago hasta **15-mar**. Registro: 1-5: **20-mar a 20-abr**; 6-0: **21-abr a 21-may** | Igual que M4 | No | CONFIRMADO |
| M6 | **Décimo cuarto, Sierra y Amazonía** (Quito) | Anual | Pago hasta **15-ago**. Registro: 1-5: **20-ago a 20-sep**; 6-0: **21-sep a 21-oct** | Igual que M4 | No | CONFIRMADO |
| M7 | **Utilidades** (solo si el empleador está obligado a llevar contabilidad; sin fines de lucro, no) | Anual | Liquidar hasta **31-mar**; pagar en **15 días** (≈15-abr). Registro: 1-5: **20-abr a 20-may**; 6-0: **21-may a 21-jun** (Arts. 13, 14 y 18). En 2026 el grupo 6-0 se amplió **una sola vez al 24-jun-2026** (MDT-2026-0155) | CSV con columnas extra (cargas familiares, RUC de empresa complementaria) | No | CONFIRMADO |
| M8 | Recibir la **solicitud escrita** del trabajador para acumular o mensualizar décimos | Anual / ingreso | Hasta el **15-ene**; trabajador nuevo: **15 días** desde el inicio (Art. 9) | Documento interno (el sistema debe guardarlo) | — | CONFIRMADO |
| M9 | **Reglamento interno de trabajo** (si hay **más de 10** trabajadores) | Una vez / al superar 10 | **30 días** desde superar 10 trabajadores (Art. 22) | Plataforma MDT + PDF firmado; tras la aprobación hay **15 días** para descargarlo, luego el MDT lo elimina (Art. 24, MDT-2025-053) | No | CONFIRMADO |
| M10 | Cuota de **inclusión de personas con discapacidad** (4 % desde 25 trabajadores) | Continua | — | Registro en SUT | No | CONFIRMADO (CT Art. 42 num. 33; LOPD Arts. 52-53); multa: ver tabla |

Período de cálculo (Art. 10, CONFIRMADO): décimo tercero 1-dic a 30-nov; décimo cuarto Costa/Insular 1-mar al último día de febrero; Sierra/Amazonía 1-ago a 31-jul.
Los empleadores del **servicio doméstico** registran sin cronograma (Art. 12). CONFIRMADO.
Disposición general 4.ª: los décimos **no** forman parte de la remuneración para aportes IESS, fondo de reserva, jubilación, indemnizaciones, vacaciones ni impuesto a la renta. CONFIRMADO.
Disposición general 5.ª: en el rol deben aparecer como "pago mensual de la decimotercera remuneración" / "pago mensual de la decimocuarta remuneración". CONFIRMADO.

**Sanciones especiales del MDT (Art. 36, MDT-2023-140), CONFIRMADO:**

| Infracción | Multa |
|---|---|
| No registro de contrato | USD 50 por contrato |
| Registro tardío de contrato | USD 25 por contrato |
| No registro de acta de finiquito | USD 200 por acta |
| Registro tardío de acta de finiquito | USD 50 por acta |
| No registro de décimo tercero / décimo cuarto / utilidades | USD 200 cada uno |
| Registro tardío de décimo tercero / décimo cuarto / utilidades | USD 100 cada uno |
| No registro de reglamento interno | USD 200 |
| No cumplir el porcentaje de inclusión de personas con discapacidad | 10 SBU |

Tope acumulado: 20 SBU (Art. 37). Reincidencia: hasta el doble (Art. 38). Pagar la multa no libera de cumplir (Art. 39).

**Formato CSV de Salarios en Línea** (manual IT-GET-GTE-REC-01, fecha 2016-04-13, rev. 00) · PROBABLE vigente:
- De 1 a 10 trabajadores: registro a mano. Más de 10: CSV. El archivo de ejemplo se descarga **dentro del sistema**; el encabezado no se modifica.
- Separador: coma. Decimales con punto (435.45), sin separador de miles. Celdas numéricas vacías → 0.
- Nombres y apellidos sin tildes ni ñ, sin espacios al inicio.
- Extranjeros: `#UIO` + pasaporte. Trabajador registrado dos veces: `#` + cédula + letra (A, B…).
- Columnas citadas: cédula, nombres, apellidos, género, **ocupación = código sectorial de 13 dígitos**, días laborados, tipo de pago (P directo / A acreditación / E depósito en cuenta del empleador), jornada parcial permanente (X) y horas semanales (menos de 39), **discapacidad (X)**, mensualiza décimos (X); valores: décimos, utilidades, salarios percibidos, fondos de reserva, comisiones, beneficios adicionales en efectivo, anticipo de utilidad, retención judicial, impuesto retenido; "Información MDT" (no llenar); forma de pago del salario digno.
- Utilidades agrega: **cargas familiares** y RUC de empresa complementaria o unificada (prefijos `###`, `#`, `@`).
- Después se sube el respaldo del pago en PDF.
- DUDOSO: si la compensación por "salario digno" sigue vigente en 2026 (la columna existe en el manual de 2016; no lo verifiqué).

### 1.3 SRI

| # | Obligación | Periodicidad | Plazo | Canal / formato | ¿API? | Estado |
|---|---|---|---|---|---|---|
| S1 | **Declaración de retenciones en la fuente** (formulario 103; incluye la retención de IR a empleados) | **Mensual** (mes siguiente) | Según noveno dígito del RUC **desde el día 10**; contribuyentes especiales hasta el **11**; **domiciliados en Galápagos hasta el 28** | **Formulario en línea** en SRI en Línea (desde 1-nov-2018); no se documenta carga de archivo | No | CONFIRMADO (calendario SRI 2026) |
| S1b | Detalle por dígito: 1→10, 2→12, 3→14, 4→16, 5→18, 6→20, 7→22, 8→24, 9→26, 0→28 | | | | | PROBABLE (prensa; el calendario oficial solo dice "desde el día 10") |
| S1c | **Declaración y pago en un solo proceso**: si no se paga todo, la declaración se tiene por no presentada | Desde 3-nov-2025 | — | SRI en Línea | — | Resolución: CONFIRMADO (Catastro del SRI: emitida el 23-sep-2025, 4.º Supl. RO 132 del 25-sep-2025). Fecha 3-nov-2025 y efecto "no presentada": PROBABLE (Lexis y NMS) |
| S2 | **RIMPE**: retenciones declaradas **semestralmente** (julio: ene-jun; enero: jul-dic). El RIMPE no es agente de retención en general, **pero sí retiene a sus empleados** (Art. 92 num. 2 lit. d RLRTI) | Semestral | Mismos días por dígito | Formulario en línea | No | CONFIRMADO (calendario SRI 2026 + considerandos de Res. NAC-DGERCGC24-00000037) |
| S3 | **Anexo RDEP** (retenciones en relación de dependencia del año anterior); se presenta **aunque no haya retenciones** | Anual | **1: 21-ene · 2: 23-ene · 3: 25-ene · 4: 27-ene · 5: 29-ene · 6: 31-ene · 7: 01-feb · 8: 03-feb · 9: 05-feb · 0: 07-feb** | **XML** según XSD, **comprimido**, por SRI en Línea; si pesa más de 8 MB, FTP u oficinas | No | CONFIRMADO (Res. NAC-DGERCGC24-00000002 reformada por NAC-DGERCGC24-00000037; ficha técnica) |
| S4 | **Formulario 107** (certificado de ingresos y retenciones) **a cada trabajador**, también a quien ganó menos de la fracción básica | Anual | **Durante enero** | Lo genera el empleador; el SRI publica un formato Excel ("Formulario_107 - Formato 2023") | No | CONFIRMADO el plazo (Art. 96 RLRTI, citado en Res. 00000037); PROBABLE que el formato siga vigente |
| S5 | Recibir del trabajador la **proyección de gastos personales (SRI-GP)** y usarla para retener | Anual + 2 actualizaciones | Hasta la fecha que fije el empleador, **máximo 28-feb**; nueva proyección **hasta 30-jun y/o 30-sep** | Formulario SRI-GP (hay versión Galápagos); lo guarda el empleador, no lo presenta | — | CONFIRMADO (calendario SRI 2026, Res. NAC-DGERCGC23-00000020) |

Regla de feriados del calendario SRI 2026 (CONFIRMADO): si el vencimiento cae en día de descanso o feriado nacional o local, pasa al siguiente día hábil **siempre que siga en el mismo mes**; si no, se adelanta al último día hábil del mes. Para el RDEP la resolución solo dice "siguiente día hábil" → usar la regla del calendario y confirmarla cada año.

Base legal del 103 (según el calendario SRI): Arts. 45/50 LRTI; Arts. 92, 93 y 100 RLRTI. El empleador retiene según el Art. 43 LRTI y el Art. 104 RLRTI. CONFIRMADO (citas del propio SRI).

**Anexo RDEP: estructura (CONFIRMADO; ficha técnica "vigente 2024 y 2025", XSD "Esquema RDEP 2023" del 14-dic-2023, ejemplo XML oficial):**
- Codificación del ejemplo oficial: `ISO-8859-1`. Raíz `<rdep>`: `numRuc` (13 dígitos, termina en 001), `anio`, `tipoEmpleador` (PRIVADO_MIXTO / PUBLICO), `enteSegSocial` (IESS / ISSFA_ISSPOL).
- Por trabajador (`retRelDep/datRetRelDep/empleado`): `benGalpg` (beneficio Galápagos SI/NO), `enfcatastro` (trabajador con o a cargo de personas con discapacidad o enfermedad catastrófica, rara u huérfana SI/NO), `numCargRebGastPers` (0, 1, 2, 3, 4, 5 = 5 o más), `tipIdRet`, `idRet`, `apellidoTrab`, `nombreTrab`, **`estab` (código de establecimiento, 3 dígitos → por local)**, `residenciaTrab`, `paisResidencia`, `aplicaConvenio`, `tipoTrabajDiscap` (trabajador con discapacidad / sustituto / no aplica, desde 2024), `porcentajeDiscap`, `tipIdDiscap`, `idDiscap` (persona a quien sustituye).
- Valores: `suelSal`, `sobSuelComRemu`, `partUtil`, `intGrabGen`, `impRentEmpl`, `decimTer`, `decimCuar`, `fondoReserva`, `salarioDigno`, `otrosIngRenGrav`, `ingGravConEsteEmpl`, `sisSalNet`, `apoPerIess`, `aporPerIessConOtrosEmpls`, deducciones por rubro (vivienda, salud, educación/arte/cultura, alimentación, vestimenta, turismo), `exoDiscap`, `exoTerEd`, `basImp`, `impRentCaus`, `rebajaGastosPersonales`, `impuestoRentaRebajaGastosPersonales`, `valRetAsuOtrosEmpls`, `valImpAsuEsteEmpl`, `valRet`, y un bloque de contribución solidaria (histórico).
- Montos en dólares, máximo 2 decimales, siempre positivos; los campos obligatorios no pueden ir vacíos.
- **Rebaja por gastos personales que valida el anexo** (ficha técnica): `menor(CFB × k ; TGP) × 18 %`, con k = 7 (0 cargas), 9 (1), 11 (2), 14 (3), 17 (4), 20 (5 o más), **100** (trabajador con o a cargo de personas con discapacidad o enfermedad catastrófica). En Galápagos se multiplica además por el **IPCEG**. CFB 2024 = USD 789,57 (CONFIRMADO, ficha). CFB enero 2026 = USD 821,80 (CONFIRMADO: valor impreso en el formulario SRI-GP 2026). IPCEG = 1,803 (PROBABLE: Vistazo 6-feb-2026; es el valor del INEC de 2016).
- **Resuelto (antes DUDOSO):** se usa la canasta de **enero del ejercicio fiscal** (2026: USD 821,80). Lo dicen la LRTI (artículo innumerado a continuación del Art. 10: "al mes de enero del ejercicio fiscal respecto del que se liquida el impuesto") y la nota 2 del formulario SRI-GP 2026. El párrafo de la ficha que menciona "diciembre del ejercicio fiscal anterior" contradice su propia tabla ("CFB a enero del período") y la ley; no se usa. CONFIRMADO.
- Versiones publicadas en sri.gob.ec > Formularios e instructivos (CONFIRMADO al 9-oct-2026): plugin DIMM RDEP v3.19.0 (listado como "Programa RDEP – período fiscal 2026", actualizado el 17-mar-2026), ficha técnica "vigente para el ejercicio fiscal 2025", catálogo y plantilla Excel 2024, ejemplo XML 2023, XSD 2023. **Para el ejercicio 2026 (se presenta en enero 2027) puede salir una versión nueva: vigilar.**

---

## 2. Datos del empleado que alimentan las declaraciones

(Responde a "todo parte de cuando ingresamos un empleado".)

| Dato en la ficha del empleado | Lo exige | Para qué |
|---|---|---|
| Tipo y número de identificación, nombres, apellidos, género | IESS, SUT, RDEP, CSV MDT | Identificar en todos los reportes (en el CSV, sin tildes ni ñ) |
| Fecha de ingreso; fecha y causa de salida | IESS (aviso de entrada ≤15 días, de salida ≤3 días término), SUT (≤1 mes), finiquito (≤15 días) | Disparar recordatorios por evento |
| Sueldo y cada cambio con su fecha | IESS (aviso ≤3 días), RDEP | Novedad de sueldo |
| Horas extra / comisiones del mes | IESS (variación de sueldo por extras) | Novedad mensual antes de la planilla |
| Cargo y **código sectorial (13 dígitos)** | CSV MDT; actividad sectorial en IESS | Validar contra el salario mínimo sectorial |
| **Región donde trabaja** (Costa/Insular vs Sierra/Amazonía) | Décimo cuarto (fechas y período distintos) | Dos calendarios en una misma empresa |
| **Local / código de establecimiento SRI (3 dígitos)** | RDEP `estab` | Cadena con varios locales |
| **Beneficio Galápagos** (sí/no) | RDEP `benGalpg`, SRI-GP versión Galápagos | Rebaja con IPCEG |
| **Discapacidad**: condición (trabajador / sustituto / no aplica), **porcentaje**, identificación de la persona sustituida | RDEP; columna "discapacidad" del CSV MDT; cuota de inclusión | Exoneración y reportes |
| Enfermedad catastrófica, rara u huérfana (del trabajador o de sus cargas) | RDEP `enfcatastro` | Rebaja con k = 100 |
| **Cargas familiares para el SRI** (0 a 5+) | RDEP, SRI-GP | Rebaja de gastos personales |
| **Cargas familiares para utilidades** (cónyuge o conviviente, hijos menores de 18, hijos con discapacidad de cualquier edad; acreditadas hasta el 31-mar) | 5 % de utilidades (Art. 97 CT; Arts. 15-16 MDT-2023-140); CSV MDT | **Definición distinta a la del SRI → guardar dos campos** |
| Opción de décimos: mensualizados o acumulados (solicitud escrita hasta el 15-ene o 15 días desde el ingreso) | Rol, CSV MDT | Evidencia documental |
| Opción de fondos de reserva: mensual o acumulado en el IESS | Planilla IESS, rol | Desde el mes 13 |
| Jornada parcial permanente y horas semanales | CSV MDT; décimos proporcionales | |
| Forma de pago (acreditación / directo) | CSV MDT | Respaldo del pago |
| Proyección de gastos personales (SRI-GP) y sus actualizaciones | Retención mensual, RDEP | Adjuntar PDF firmado |
| Ingresos y retenciones con otros empleadores (si el trabajador los informa) | RDEP | Campos "con otros empleadores" |
| Residencia fiscal y país; convenio de doble imposición | RDEP | Casos de extranjeros |

Datos **por empresa (tenant)** que cambian los plazos: RUC (noveno dígito), tipo de contribuyente (régimen general / RIMPE / especial), domicilio en Galápagos, obligación de llevar contabilidad (utilidades), número de trabajadores (más de 10: reglamento interno; 25 o más: inclusión).

---

## 3. Qué se puede automatizar y qué no

| Tarea | ¿Automatizable? | Cómo (propuesta) | Confirmación humana |
|---|---|---|---|
| Calcular roles, aportes, fondos de reserva, décimos, utilidades y retención de IR | Sí | Funciones en Postgres con tablas de parámetros versionadas por fecha (no en el navegador) | RRHH revisa; contabilidad aprueba |
| Calendario de vencimientos por tenant (noveno dígito, región, Galápagos, RIMPE) | Sí | Tabla de reglas + feriados; recordatorios a 7, 3 y 1 días | — |
| Recordatorios por evento (ingreso → aviso IESS ≤15 días y SUT ≤1 mes; salida → aviso IESS ≤3 días término, finiquito ≤15 días y, si no cobra, consignación en 15 + 15 días) | Sí | Tareas generadas al guardar el evento | RRHH marca "hecho" y adjunta el comprobante |
| Hoja de datos para avisos IESS y registro SUT | Sí (archivo de apoyo) | PDF o pantalla con los datos en el orden del portal, para copiar | RRHH lo ingresa en el portal |
| Archivos batch de novedades IESS | Parcial | Solo después de obtener los formatos oficiales del portal (los descarga el contador del tenant; el sistema **no** guarda su clave) | RRHH sube y revisa el resultado |
| Cuadre de la planilla IESS | Sí | Comparar el valor calculado contra el comprobante del IESS (ingreso manual o PDF) y avisar diferencias | Contabilidad |
| CSV de décimos y utilidades para Salarios en Línea | Sí | Generarlo con las reglas del manual; validar sin tildes, decimales con punto, sin vacíos; usar el encabezado del ejemplo descargado del sistema | RRHH sube; contabilidad confirma montos |
| PDF del acta de finiquito para firmar | Sí (borrador) | Generar la liquidación y el borrador; el firmado se guarda como evidencia junto con el comprobante de pago (custodia solo del empleador, MDT-2025-053) | RRHH y trabajador firman; RRHH registra en el SUT |
| XML del Anexo RDEP | Sí | Generarlo contra el XSD oficial, validarlo y comprimirlo en ZIP; versión del esquema por año fiscal | Contabilidad lo sube en SRI en Línea |
| Formulario 107 por trabajador | Sí | PDF con los mismos datos del RDEP; registro de entrega (acuse) en enero | RRHH entrega; el trabajador confirma recepción |
| Valores de nómina para el formulario 103 | Sí (borrador) | Resumen mensual de bases y retenciones de relación de dependencia | Contabilidad llena el formulario en línea y **paga en el mismo proceso** |
| Recepción del SRI-GP | Sí | Autoservicio del empleado: subir el formulario firmado; recordatorios en febrero, junio y septiembre | RRHH valida |
| Enviar declaraciones, pagar, firmar | **No** | Requiere la clave del empleador, firma y medios de pago | Siempre humano |
| Robots que entren al portal con la clave (RPA) | **No recomendado** (opinión) | Riesgo de custodiar credenciales de terceros, cambios de portal y captchas; choca con la regla del repo de no manejar secretos ajenos | — |

Flujo propuesto para cada obligación (opinión): `borrador` → `revisado_rrhh` → `aprobado_contabilidad` → `presentado` (con número de formulario o comprobante y PDF adjunto) → `cerrado`. Con bitácora, dos personas distintas (quien revisa no aprueba) y bloqueo de cambios después de `presentado`.

---

## 4. Riesgos y matices para un sistema multiempresa

- Un mismo tenant puede tener **dos calendarios de décimo cuarto** (local en Quito y local en Galápagos). En Salarios en Línea se elige región, período y formulario → probablemente un registro por región (PROBABLE).
- El RIMPE cambia el 103 a semestral, pero **no** exime de retener a los empleados (CONFIRMADO).
- Utilidades: no aplica a personas naturales no obligadas a llevar contabilidad (CONFIRMADO, Art. 13 MDT-2023-140).
- La planilla del IESS no se sube: si falta una novedad, la planilla sale mal y la corrección (regeneración) solo se puede pedir hasta el 15 del mes subsiguiente.
- Desde el MDT-2025-053 (y sin descarga posible del SUT desde ≈ may-2026), si el sistema pierde un contrato o finiquito firmado, no hay copia en el MDT → almacenamiento con respaldo y RLS.

---

## 5. Vigilancia normativa (alerta al desarrollador)

Fuentes oficiales a revisar cada semana y qué cambio detectar:

| Fuente | Qué vigilar | Señal de cambio |
|---|---|---|
| SRI · Calendario tributario (xlsx) | Plazos de 103, RDEP, SRI-GP | Celda "Actualización: …" (la de 2026 dice 23-dic-2025) o hash del archivo |
| SRI · Formularios e instructivos > RDEP | Ficha técnica, XSD, catálogo, plugin DIMM | Nombre, fecha o versión de los archivos (hoy: plugin v3.19.0; XSD 2023) |
| SRI · Gaceta tributaria > Resoluciones | Tabla de IR, canasta, retenciones, declaración y pago | Resoluciones nuevas NAC-DGERCGC… |
| MDT · Acuerdos ministeriales (trabajo.gob.ec) | Cronogramas de décimos y utilidades, anticipos, ampliaciones, SBU | Acuerdos MDT-AAAA-… nuevos con palabras clave |
| IESS · Resoluciones C.D. y DG (iess.gob.ec) | Plazos, mora, responsabilidad patronal, formatos | Resoluciones nuevas |
| gob.ec · fichas de trámites (IESS, MT, SRI) | Pasos y requisitos | "Fecha de última actualización" |
| Registro Oficial | Leyes y reformas (Código del Trabajo, LSS, LRTI) | Búsqueda por palabras clave |

Cambios reales de 2025-2026 que este vigilante habría detectado (ejemplos):
- MDT-2025-164 (28-oct-2025): permitió adelantar el décimo tercero 2025 en el sector privado (opcional). CONFIRMADO.
- NAC-DGERCGC25-00000030 (4.º Supl. RO 132, 25-sep-2025): declaración y pago conjunto de retenciones desde el 3-nov-2025. Resolución CONFIRMADA; fecha de aplicación PROBABLE.
- MDT-2025-053 (12-may-2025): el MDT deja de custodiar documentos y cambia plazos (registro del trabajador: 1 mes; finiquito: 15 días). CONFIRMADO.
- MDT-2026-0155 (23-jun-2026): amplió por única vez el registro de utilidades (dígitos 6-0) al 24-jun-2026. CONFIRMADO.
- IESS-DG-2026-0090-R (20-jul-2026): nuevo Manual del Proceso de Gestión de Responsabilidad Patronal v1.1. CONFIRMADO.
- Sentencia CC 105-21-IN/25 (abr-2026): prestaciones aunque haya mora patronal. CONFIRMADO.

Propuesta (opinión): un trabajo semanal guarda el hash y la fecha de cada fuente; si algo cambia, crea una alerta para el desarrollador con la fuente, el enlace, la fecha, qué parámetro del sistema podría afectar (por ejemplo "cronograma décimo cuarto Sierra" o "XSD RDEP") y el estado `pendiente_revision`. El parámetro solo cambia cuando el desarrollador lo aprueba y crea la migración; nunca se aplica solo.

---

## 6. Dudas abiertas (verificar antes de programar)

1. Estructura de los archivos de **Cargas Batch del IESS** (pedir al contador que descargue los formatos del portal).
2. Si el **encabezado CSV** de Salarios en Línea cambió desde el manual de 2016 (bajar el ejemplo actual del sistema).
3. Si el SUT ofrece hoy **carga masiva** de contratos (no la encontré).
4. Tabla oficial día por día del noveno dígito para el 103 (el calendario SRI solo dice "desde el día 10").
5. Resuelto: la canasta es la de enero del ejercicio (LRTI y SRI-GP 2026).
6. Resuelto: el salario digno sigue vigente; el de 2025 se fijó en USD 506,99 (A.M. MDT-2026-087, pago hasta el 31-mar-2026).
7. Texto oficial de NAC-DGERCGC25-00000030 (el MDT-2025-053 ya se leyó).
8. Versión del RDEP para el ejercicio 2026 (enero 2027).
9. Reporte de la inclusión laboral en el SUT (la regla del 4 % desde 25 trabajadores ya está confirmada).
10. Si el IESS maneja planillas separadas por sucursal del empleador (no verificado).

---

## 7. Fuentes (consultadas el 2026-10-09)

Oficiales leídas (CONFIRMADO):
- SRI · Calendario tributario 2026 (xlsx, "Actualización: 23 de diciembre de 2025"): https://www.sri.gob.ec/calendario-responsabilidades-tributarias → https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/2c35dc3d-0ee6-497a-b5b1-1c1110a745ce/Calendario%20Tributario%202026.xlsx
- SRI · Res. NAC-DGERCGC24-00000037 (04-dic-2024), reforma el Art. 4 de NAC-DGERCGC24-00000002: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=73679b20-66be-4568-871a-a7801072c9e4&nombre=NAC-DGERCGC24-00000037.pdf
- SRI · Ficha técnica RDEP (vigente 2024 y 2025): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/b19da703-5b63-4e4b-8222-10d8e3d21c89/Ficha%20Tecnica%20RDEP%202024.pdf
- SRI · Esquema RDEP 2023 (XSD, 14-dic-2023): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/62837cc4-2de7-472c-9108-9b61bce8a38e/Esquema%20RDEP%202023.xsd
- SRI · Ejemplo XML RDEP 2023: https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/43c21fbf-f73a-4255-a12e-b01742dfcf68/Ejemplo%20XML%202023.xml
- SRI · Formularios e instructivos (listado RDEP, plugin v3.19.0, formato 107): https://www.sri.gob.ec/formularios-e-instructivos1
- gob.ec · Formulario de retenciones en la fuente (act. 2022-03-10): https://www.gob.ec/sri/tramites/formulario-retenciones-fuente
- gob.ec · Anexo RDEP (act. 2022-03-10): https://www.gob.ec/sri/tramites/anexo-retenciones-fuente-relacion-dependencia-rdep
- MDT · Acuerdo MDT-2023-140 (14-nov-2023): https://www.trabajo.gob.ec/wp-content/uploads/2024/01/MDT-2023-140-AM-Obligaciones-empleador-y-procedimientos-de-inspeccion-14-11-23-signed.pdf
- MDT · Acuerdo MDT-2026-0155 (23-jun-2026): https://www.trabajo.gob.ec/wp-content/uploads/2026/07/ACUERDO-MINISTERIAL-MDT-2026-155.pdf
- MDT · Acuerdo MDT-2025-164 (28-oct-2025): https://www.trabajo.gob.ec/wp-content/uploads/2025/10/Acuerdo-Ministerial-Nro.-MDT-2025-164-signed.pdf
- MDT · Manual del Sistema de Salarios (IT-GET-GTE-REC-01, 2016-04-13): https://salarios.trabajo.gob.ec/documentos/manualSalarios.pdf
- gob.ec · Registro del formulario de decimotercera en Salarios en Línea (act. 2026-01-01): https://www.gob.ec/mt/tramites/registro-formulario-decimotercera-remuneracion-parte-usuario-sistema-salarios-linea
- gob.ec · Registro de datos del trabajador en el SUT (act. 2026-01-01): https://www.gob.ec/mt/tramites/registro-datos-trabajadores-vinculacion-laboral-parte-empleador-sistema-unico-trabajo-sut
- IESS · Res. IESS-DG-2026-0090-R (20-jul-2026; cita los Arts. 73, 75 y 94 LSS): https://www.iess.gob.ec/documents/10162/38617676/IESS-DG-2026-0090-R.pdf
- MDT · Acuerdo MDT-2025-053 (12-may-2025), reforma del MDT-2023-140: https://www.trabajo.gob.ec/wp-content/uploads/2025/06/ACUERDO-MINISTERIAL-MDT-2025-053.pdf
- MDT · Acuerdo MDT-2026-087 (30-mar-2026), salario digno 2025: https://www.trabajo.gob.ec/wp-content/uploads/2026/04/2.3-Acuerdo-Ministerial-MDT-2026-087.pdf
- IESS · Res. C.D. 677 (RO 683, 14-nov-2024), reforma del Reglamento General de Responsabilidad Patronal (copia del RO alojada por Asobanca): https://asobanca.org.ec/wp-content/uploads/2024/11/Res-No.-C.D.-677-Reforma-el-Reglamento-General-de-Responsabilidad-Patronal.pdf
- IESS · Pieza informativa, Sentencia 105-21-IN/25 (23-abr-2026): https://www.iess.gob.ec/documents/10162/39761080/Pop_up_IESS_Sentencia_No_105-21-IN-25_23_abril_2026.pdf
- gob.ec · IESS Cargas batch (act. 2024-07-31): https://www.gob.ec/iess/tramites/registro-masivo-novedades-empleadores-carga-batch
- gob.ec · IESS Regeneración de planillas (act. 2024-10-10): https://www.gob.ec/iess/tramites/regeneracion-planillas-aportes
- gob.ec · IESS Planillas declaradas (act. 2024-12-02): https://www.gob.ec/iess/tramites/registro-aprobacion-planillas-declaradas
- gob.ec · IESS Comprobantes de planillas (act. 2024-07-31): https://www.gob.ec/iess/tramites/generacion-consulta-impresion-comprobante-pago-planillas-aportes-planillas-fondos-reserva-extension-salud-titulos-credito-acuerdos-pagos-parciales

Secundarias (PROBABLE / DUDOSO):
- IESS C.D. 517 (excepción de mora si el 15 es feriado): https://www.iess.gob.ec/documents/10162/33703/C.D.+517
- Derecho Ecuador, mora (Art. 89 LSS): https://derechoecuador.com/mora-y-responsabilidad-patronal/
- Primicias, acumulación de fondos de reserva: https://primicias.ec/noticias/economia/solicitud-acumulacion-fondos-reserva-iess-tramite
- Lexis, declaración y pago conjunto de retenciones desde nov-2025: https://www.lexis.com.ec/noticias/sri-exige-declaracion-y-pago-conjunto-de-retenciones-y-autorretenciones-desde-noviembre-de-2025
- NMS Law, misma norma: https://nmslaw.com.ec/blog/2025/11/05/noviembre-nuevas-reglas-sri-ecuador-impuestos-retenidos-y-percibidos/
- El Diario, MDT-2025-053 y custodia de contratos y finiquitos: https://www.eldiario.ec/negocios/ministerio-del-trabajo-contratos-y-finiquitos-se-conservaran-hasta-mayo-de-2026-29052025/
- Vistazo, SRI-GP 2026 (CFB 821,80; IPCEG 1,803; umbral USD 12.208): https://www.vistazo.com/actualidad/nacional/2026-02-06-sri-formulario-proyeccion-gastos-personales-reducir-impuesto-renta-IA10670833
- Vistazo, RDEP y formulario 107 (ene-2026): https://www.vistazo.com/actualidad/nacional/2026-01-12-sri-trabajadores-formulario-impuesto-renta-empleadores-ecuador-NE10637039
- NMS Law, cronograma RDEP 2026: https://nmslaw.com.ec/blog/2026/01/26/presentacion-anexo-rdep-ecuador/
- NMS Law, formulario de retenciones en línea (nov-2018): https://nmslaw.com.ec/blog/2018/11/05/nuevo-formulario-retenciones-fuente/
- Boletín UTPL 09-2026, utilidades 2026: https://procuraduria.utpl.edu.ec/Boletines/BOLET%C3%8DN_09-2026.pdf
- Guía de terceros sobre los web services de comprobantes electrónicos del SRI (celcer/cel …Offline?wsdl): https://www.mintlify.com/miguelangarano/open-factura/concepts/sri-endpoints

---

## Verificación (revisión adversarial del 2026-10-09)

Método: se volvió a leer cada plazo y referencia en el texto oficial (copias locales, no versionadas). Todas las URL citadas respondieron HTTP 200 el 2026-10-09.

| Afirmación | Resultado | Fuente principal |
|---|---|---|
| LSS Art. 73: afiliación desde el primer día, aviso de entrada en 15 días, novedades en 3 días término, pago en 15 días del mes siguiente; excepción agrícola | CONFIRMADO | IESS-DG-2026-0090-R y C.D. 677 (citas textuales) |
| LSS Art. 94: responsabilidad patronal a los 30 días de mora | CONFIRMADO | idem |
| IESS-DG-2026-0090-R (20-jul-2026), manual v1.1 | CONFIRMADO | iess.gob.ec |
| C.D. 517: el día 15 en fin de semana o feriado | CONFIRMADO el texto; vigencia frente a la C.D. 625: PROBABLE | iess.gob.ec |
| Sentencia CC 105-21-IN/25 | CONFIRMADO | pieza del IESS (23-abr-2026) |
| Regeneración de planillas hasta el 15 del mes subsiguiente | CONFIRMADO | gob.ec (act. 2024-10-10) |
| MDT-2023-140 (14-nov-2023; RO 447, 29-nov-2023) | CONFIRMADO; AÑADIDO que fue reformado por MDT-2025-053 | trabajo.gob.ec |
| M1 registro del trabajador en el SUT | CORREGIDO: 15 días término → hasta 1 mes (Art. 6 sustituido) | MDT-2025-053 |
| M2 acta de finiquito | CORREGIDO: 30 días → 15 días, con comprobante de pago | MDT-2025-053 |
| M3 consignación | CORREGIDO: 15 días término tras M2 → 15 días para pagar directo + 15 días para consignar en línea | MDT-2025-053 |
| Custodia de documentos solo del empleador | CORREGIDO: PROBABLE → CONFIRMADO | MDT-2025-053 |
| Cronogramas de registro de décimos y utilidades (Arts. 11 y 18), periodos (Art. 10), solicitud hasta 15-ene (Art. 9), RIT (Art. 22) | CONFIRMADO | MDT-2023-140 |
| Multas especiales (Art. 36), tope 20 SBU, reincidencia, Art. 39 | CONFIRMADO (tabla revisada en imagen del PDF; también 0,5 SBU por no tener la autorización del CT Art. 47.1) | MDT-2023-140 |
| MDT-2026-0155: utilidades 6-0 hasta 24-jun-2026 | CONFIRMADO | trabajo.gob.ec |
| MDT-2025-164: anticipo opcional del décimo tercero 2025 | CONFIRMADO | trabajo.gob.ec |
| Inclusión 4 % (M10) | CORREGIDO: PROBABLE → CONFIRMADO | CT Art. 42 num. 33; LOPD Arts. 52-53 |
| Calendario SRI 2026: 103 desde el día 10, especiales día 11, Galápagos día 28, regla de feriados, RIMPE semestral | CONFIRMADO | Calendario Tributario 2026 (act. 23-dic-2025) |
| Día exacto por dígito del 103 (10 a 28) | PROBABLE (sin cambio) | prensa |
| RDEP: fechas 21-ene a 07-feb por dígito | CONFIRMADO | NAC-DGERCGC24-00000037 (firmada 4-dic-2024; 5.º Supl. RO 698, 5-dic-2024) |
| Formulario 107 durante enero | CONFIRMADO | RLRTI Art. 96 citado en la Res. 24-00000037 |
| SRI-GP hasta 28-feb y nuevas proyecciones hasta 30-jun / 30-sep | CONFIRMADO | Calendario SRI 2026 |
| NAC-DGERCGC25-00000030 | CORREGIDO: PROBABLE → CONFIRMADO su existencia (RO 132, 25-sep-2025); fecha 3-nov-2025: PROBABLE | Catastro del SRI; Lexis |
| Canasta que usa el empleador (diciembre vs enero) | CORREGIDO: DUDOSO → enero del ejercicio, CONFIRMADO | LRTI; SRI-GP 2026 nota 2 |
| CFB enero 2026 = 821,80 | CORREGIDO: PROBABLE → CONFIRMADO | SRI-GP 2026 |
| Fórmula del RDEP con k = 7…100 e IPCEG | CONFIRMADO | ficha técnica RDEP |
| Salario digno vigente en 2026 | CORREGIDO: DUDOSO → CONFIRMADO (USD 506,99 para 2025) | MDT-2026-087 |
| Estructura de las Cargas Batch del IESS y encabezado CSV actual del MDT | DUDOSO (sin cambio) | no publicados fuera de los portales |
| "No hay API pública" en IESS, MDT y SRI para nómina | PROBABLE (sin cambio) | — |
