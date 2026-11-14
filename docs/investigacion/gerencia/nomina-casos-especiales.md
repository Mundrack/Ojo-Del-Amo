# Nómina Ecuador 2026 · atributos del empleado que cambian los cálculos

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

Investigación para el módulo de nómina/RR. HH. (El Ojo del Amo, multi-tenant, sucursales en varias
ciudades, incluida Galápagos). Fecha de corte: **2026-10-09**. No es asesoría legal: todo lo DUDOSO
debe validarlo un contador o abogado laboral antes de programarlo.

**Estados:** CONFIRMADO = leído en el texto de la norma o en un documento oficial ·
PROBABLE = fuente secundaria seria, o norma leída cuya vigencia/aplicación no está cerrada ·
DUDOSO = fuentes en conflicto o sin texto oficial. Todas las URL se consultaron el 2026-10-09.
Los PDF y textos extraídos se consultaron en local y no se versionan; cada fila trae su URL.

Hallazgos que cambian lo que "se sabía":

1. La **Ley Orgánica de Discapacidades (2012) está derogada**. Rige la **Ley Orgánica de las
   Personas con Discapacidad (LOPD)**, 4.º Supl. RO 73, 3-jul-2025 (fe de erratas RO 85,
   21-jul-2025). Mantiene:
   - la deducción del empleador del **150 %** (un resumen de prensa decía 50 %; el texto dice 150 %);
   - la cuota del 4 %;
   - la indemnización de 18 meses, a la que ahora se suma la **reinserción**.

   Su reglamento (plazo de 90 días) **no aparece publicado** (nueva búsqueda el 2026-10-09, sin
   resultado). La tabla proporcional 60/70/80/100 % viene del reglamento de la ley derogada
   (D.E. 194, Art. 21).
2. **Paternidad = 15 días** (no 10). **Lactancia = jornada de 6 h durante 15 meses** contados desde
   que termina la licencia de maternidad (no 12 meses desde el parto). Fuente: RO 309, 12-may-2023.
3. La rebaja por gastos personales con discapacidad o enfermedad catastrófica es de **100 canastas**
   (no 20) desde el RO S 461 del 20-dic-2023.
4. Dos obligaciones nuevas en el Código del Trabajo:
   - **cuota de mayores de 40 años** (Art. 42.3, RO S 38, 14-may-2025);
   - deberes con trabajadores con **enfermedades catastróficas** (Art. 42 num. 37-38, RO S 64,
     20-jun-2025).
5. **Hay dos definiciones distintas de "carga familiar"**: una para el impuesto a la renta (SRI) y
   otra para el 5 % de utilidades (Código del Trabajo). El formulario de alta necesita las dos.

---

## 0. Parámetros base 2026 (los usan todas las fórmulas)

| Parámetro | Valor 2026 | Fuente | Estado |
|---|---|---|---|
| SBU | USD 482,00 desde 1-ene-2026 | Acuerdo MDT-2025-195 (15-dic-2025): https://procuraduria.utpl.edu.ec/NormativaExterna/ACUERDO%20MINISTERIAL%20MDT%202025%20195.pdf | CONFIRMADO |
| Fracción básica desgravada (FB) del IR | USD 12.208 (tabla en §0.1) | Res. SRI NAC-DGERCGC25-00000043 (29-dic-2025): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar?id=bb7aac3c-251d-4243-9477-10a3ba8e7355&nombre=NAC-DGERCGC25-00000043.pdf | CONFIRMADO |
| Canasta familiar básica (CFB), enero de 2026 | USD 821,80 | Formulario SRI-GP 2026, copia publicada: https://www.primicias.ec/uploads/files/2026/02/06/Formulario-SRI-GP-CONTINENTE.xlsx.pdf | CONFIRMADO |
| Aporte al IESS, relación de dependencia privada | Personal 9,45 % · patronal 11,15 % (total 20,60 %) | Tabla de tasas del IESS: https://www.iess.gob.ec/documents/13718/54965/Tasasdeaportacion.pdf | CONFIRMADO (resumen del documento oficial) |
| +0,5 % IECE y +0,5 % SECAP (patronal) | Hay conflicto: en abr-2026 el MDT dijo que el aporte al IECE "se eliminó" y luego que se redirige al SECAP | https://www.primicias.ec/economia/proyectos-ley-financiamiento-secap-iess-aportes-empleadores-ministerio-trabajo-121033/ | DUDOSO: dejarlo como parámetro configurable |
| Aporte sobre 1 SBU | 45,55 (personal) · 53,74 (patronal) | https://www.vistazo.com/actualidad/nacional/2025-12-17-aportes-iess-suben-2026-incremento-sueldo-basico-unificado-usd-482-ED10575274 | CONFIRMADO (482 × tasa) |
| IPCEG (Galápagos) | 1,803 (cálculo de 2016). El INEC lo está actualizando (levantamiento abr-2025 a abr/jun-2026); aún no hay valor nuevo publicado | INEC: https://www.ecuadorencifras.gob.ec/galapagos-ya-cuenta-con-indice-de-precios-al-consumidor/ · https://www.ecuadorencifras.gob.ec/institucional/el-inec-presenta-en-galapagos-los-avances-del-indice-de-precios-al-consumidor-espacial-ipceg/ | PROBABLE (1,803 vale hasta que salga el nuevo) |
| Salarios mínimos sectoriales 2026 | No se encontró la tabla oficial 2026. La prensa dice que siguen los de 2025 y que los que estaban bajo el SBU suben a 482 | https://www.eldiario.ec/ecuador/salarios-minimos-sectoriales-en-ecuador-2026-habra-alza-07022026/ · al 9-oct-2026 el sitio del MTDH solo tiene las tablas 2025 (A.M. MDT-2024-301, archivos del 18-dic-2024) | DUDOSO |

### 0.1 Tabla del IR 2026 para personas naturales (Art. 36 LRTI, NAC-DGERCGC25-00000043) · CONFIRMADO

| Desde | Hasta | Impuesto sobre la fracción básica | % sobre el excedente |
|---|---|---|---|
| 0 | 12.208 | 0 | 0 % |
| 12.208 | 15.549 | 0 | 5 % |
| 15.549 | 20.188 | 167 | 10 % |
| 20.188 | 26.700 | 631 | 12 % |
| 26.700 | 35.136 | 1.412 | 15 % |
| 35.136 | 46.575 | 2.678 | 20 % |
| 46.575 | 62.005 | 4.965 | 25 % |
| 62.005 | 82.679 | 8.823 | 30 % |
| 82.679 | 109.956 | 15.025 | 35 % |
| 109.956 | en adelante | 24.572 | 37 % |

Todas las filas se verificaron en el PDF oficial de la resolución (firmada el 29-dic-2025, 2.º Supl.
RO 194 del 30-dic-2025; usa una inflación urbana a noviembre de 2025 de 1,0534712934405 %). La
prensa coincide: https://www.eluniverso.com/noticias/economia/lo-que-debe-saber-sobre-el-impuesto-a-la-renta-de-2026-nota/

### 0.2 Retención mensual del IR en relación de dependencia (base de todo lo demás)

Fuentes:
- Nota 1 del formulario SRI-GP 2026 (CONFIRMADO).
- Resumen de EY de la Res. NAC-DGERCGC23-00000020 (RO 344, 3-jul-2023), PROBABLE:
  https://www.ey.com/content/dam/ey-unified-site/ey-com/es-ec/technical/tax/documents/ey-tax-alert-jul3-normas-aplicacion-gastos-personales-final.pdf

```
ingreso_anual = Σ ingresos gravados proyectados con este empleador
                (+ los de otros empleadores, si este es el que más paga)
                sin décimo 13.º ni 14.º (CT Arts. 112 y 114)
base          = ingreso_anual
                − aporte_personal_IESS (salvo que lo asuma el empleador: "salario neto")
                − UNA sola exoneración, la más favorable:
                    discapacidad   = 2·FB·%grado
                    tercera edad   = 1·FB
IR_causado    = tabla_Art36(base)
IR_neto       = max(0, IR_causado − rebaja_gastos_personales)   # si la rebaja supera, no hay devolución
retención_mes = IR_neto / 11
                # o / meses que quedan, si el trabajador entra después de enero
                # en enero no se retiene (según EY)
```

Se reliquida cada vez que cambian el sueldo, las cargas o la proyección. Ventanas de 2026 para
actualizar la proyección: febrero, junio y septiembre.

---

## 1. Tabla maestra: atributo → qué cálculo cambia → fórmula → fuente

| # | Atributo de alta | Qué cálculos cambia | Regla o fórmula (2026) | Fuente principal | Estado |
|---|---|---|---|---|---|
| 1a | **Discapacidad del trabajador** (calificación del MSP; % y grado; desde 2025 el documento es la cédula) | IR (exoneración) | Base −= `2 × FB × factor`. Factor según %: 30-49 % → 0,60 · 50-74 % → 0,70 · 75-84 % → 0,80 · 85-100 % → 1,00. En 2026: 14.649,60 / 17.091,20 / 19.532,80 / 24.416,00. El documento se entrega al empleador **hasta el 15 de enero**. No se suma con la de tercera edad: se aplica la más favorable | LOPD Art. 81; LRTI Art. 9 num. 12; RLRTI Art. 50; Regl. LOD (D.E. 194, 2017) Art. 21; el extracto del SRI lo cita como "Art. 6", numeración del reglamento anterior (D.E. 171) | Tope 2·FB: CONFIRMADO. Tabla de %: PROBABLE (reglamento de una ley derogada; falta el de la LOPD) |
| 1b | Discapacidad (del trabajador o de una carga) | IR (rebaja por gastos personales) | `rebaja = 18 % × min(gastos, 100 × CFB)`; máximo 14.792,40 en 2026 | LRTI Art. innumerado tras el Art. 10, lit. c (RO S 461, 20-dic-2023) | CONFIRMADO |
| 1c | Discapacidad / sustituto / cónyuge o hijo con discapacidad a cargo | Deducción del IR **del empleador** | +150 % de remuneraciones y beneficios aportados al IESS, salvo si se le contrató para cumplir el 4 %. No aplica si fue dependiente del empleador, pariente o parte relacionada en los 3 años anteriores | LOPD Art. 54; LRTI Art. 10 num. 9 | CONFIRMADO |
| 1d | Discapacidad / sustituto / quien mantiene a una persona con discapacidad | Liquidación por despido | Despido injustificado → `18 × mejor remuneración mensual` + indemnización ordinaria + reinserción si la pide | LOPD Art. 56; Res. CNJ 01-2025 (8-ene-2025; 3.er Supl. RO 734, 31-ene-2025, según prensa): no hace falta notificar antes la condición; interpreta el Art. 51 de la LOD derogada | Ley: CONFIRMADO. Precedente: PROBABLE (que se aplique igual a la LOPD: DUDOSO) |
| 1e | Discapacidad | Jornada y permisos | Jornada completa; medio tiempo solo por excepción y con certificado médico (Art. 52). Permiso para tratamiento (Art. 57). Quien cuida a una persona con discapacidad severa, grave, muy grave o completa y trabaja 8 h → **2 h diarias** (Arts. 57-58). Maternidad **+3 meses** si el hijo nace con discapacidad (Art. 57). Prohibido bajar el sueldo por la condición | LOPD Arts. 52, 57, 58 | CONFIRMADO |
| 1f | Discapacidad / sustituto (cuenta para la cuota) | Cumplimiento del empleador | Empleador con ≥25 trabajadores → mínimo **4 %** de personas con discapacidad. Los sustitutos cubren como máximo el 25 % de esa cuota. Los contratos no estables no cuentan para el cálculo. Multa: **10 SBU por mes** | LOPD Arts. 52-53; CT Art. 42 num. 33 | CONFIRMADO (regla de redondeo: DUDOSO) |
| 2a | **Cargas para el SRI** (padres, cónyuge o pareja, hijos hasta 21 años o con discapacidad de cualquier edad; sin ingresos gravados; dependientes) | IR (rebaja por gastos personales) | `rebaja = 18 % × min(gastos, N × CFB)`. N = 7 (sin cargas), 9 (1), 11 (2), 14 (3), 17 (4), 20 (5 o más), 100 (discapacidad o enfermedad catastrófica). Una carga no puede declararla más de un contribuyente | LRTI Art. innumerado tras el Art. 10 (RO 335, 20-jun-2023); SRI-GP 2026 nota 3; ficha RDEP | CONFIRMADO |
| 2b | **Cargas para utilidades** (cónyuge o conviviente, hijos menores de 18, hijos con discapacidad de cualquier edad; **los padres no cuentan**) | 5 % de utilidades | `pago_i = 5 %·U × (cargas_i × días_i) / Σ(cargas × días)`. El otro 10 % se reparte por días trabajados. Las cargas se acreditan ante el empleador hasta el 31-mar; el hijo que cumplió 18 en el ejercicio ya no cuenta, salvo que tenga discapacidad | CT Art. 97; A.M. MDT-2023-140 Arts. 15-16 (factor A = días × cargas) | CONFIRMADO |
| 2c | Cónyuge o conviviente que se quiere cubrir en el IESS | Descuento de nómina | +3,41 % de la base de aportación, a cargo del afiliado. Los hijos menores de 18 no tienen costo | Res. IESS C.D. 334 (2010, según el instructivo del Ministerio de Finanzas: https://esigef.finanzas.gob.ec/eSIGEF/ayuda/INSTRUCTIVO_DE_CARGA_DE_EXTENSION_SALUD_CONYUGES.pdf); https://primicias.ec/noticias/economia/extension-salud-iess-conyuges | PROBABLE (el 3,41 % coincide en varias fuentes y no da derecho a subsidios; falta leer la C.D. 334 y confirmar el cobro por planilla en el sector privado) |
| 3a | **Sucursal en Galápagos** (región Insular) | Décimo cuarto | Si lo pidió acumulado, se paga hasta el **15 de marzo**, igual que en la Costa | CT Art. 113 | CONFIRMADO |
| 3b | Galápagos + fecha en que empezó a trabajar allí | Sueldo | Quien empezó después de la LOREG (RO 520, 11-jun-2015) recibe un incremento por IPCEG (1,803 → +80 %; en el sector privado desde la nómina de junio de 2016). Quien ya trabajaba conserva su régimen (antes: privado +75 %, público +100 %). Hipótesis: `sueldo_gal = sueldo_cont × IPCEG` | LOREG Disposición General 4.ª (2.º Supl. RO 520, 11-jun-2015, texto leído: "Las remuneraciones de los trabajadores del sector público y privado de la provincia de Galápagos se pagarán con un incremento que se calculará multiplicando el índice de precios anual al consumidor con respecto a los precios del Ecuador continental"; aplica a quien ingrese desde la expedición de la ley); INEC 19-may-2016; folleto del MDT de 2015 | Mecanismo y no retroactividad: CONFIRMADO. Sobre qué base se aplica (SBU, sectorial o total) y desde qué nómina rige en el privado: DUDOSO |
| 3c | Galápagos | Si el incremento aporta al IESS | No hay regla clara. Hubo proyectos de reforma de la Disposición Especial Única de la Ley de Seguridad Social (2020 y 2024) | https://www.asambleanacional.gob.ec/es/node/67966 | DUDOSO |
| 3d | Galápagos con ≥183 días de permanencia en el año (o 12 meses entre 2 años) | IR (rebaja) | `rebaja = 18 % × min(gastos, N × CFB × IPCEG)`. En el RDEP se marca "Beneficio provincia de Galápagos" = Sí. Existe un formulario GP propio para Galápagos | Ficha RDEP (SRI); LOREG Disp. Gral. 8.ª (tabla diferenciada del SRI); NAC-DGERCGC23-00000020 (según EY) | Mecanismo: CONFIRMADO. IPCEG que se debe usar: DUDOSO (la prensa de feb-2026 dice 1,803) |
| 3e | Galápagos: estatus de residencia (permanente o temporal) | Contratación | Preferencia por residentes permanentes. El residente temporal necesita oferta de empleo y auspicio | LOREG Arts. 41 y 46 (citados por el CGREG en 2025); Disp. Gral. 1.ª: el residente temporal solo trabaja para el patrono que pidió su ingreso y su residencia se extingue al terminar esa relación | Arts. 41 y 46: PROBABLE. Disp. Gral. 1.ª: CONFIRMADO |
| 4 | **Región de la sucursal** (Costa/Insular o Sierra/Amazonía) | Décimo cuarto | Mensual por defecto: `SBU/12` = 40,17. Acumulado solo con pedido escrito: Costa/Insular hasta el 15-mar (periodo 1-mar a 28/29-feb); Sierra/Amazonía hasta el 15-ago (periodo 1-ago a 31-jul). Proporcional al tiempo trabajado. Se sigue el régimen escolar **del lugar de trabajo** | CT Art. 113; periodos: A.M. MDT-2023-140 Art. 10 (y https://www.primicias.ec/economia/decimo-cuarto-sueldo2026-marzo-fecha-calculo-ecuador-116637/) | CONFIRMADO |
| 5a | **Fecha de nacimiento → menor de 15** | Bloqueo de la contratación | Prohibido. Si ocurre: doble remuneración y multa | CT Art. 134 | CONFIRMADO |
| 5b | 15 a 17 años | Jornada, vacaciones, turnos | Máximo 6 h diarias y 30 h semanales (5 días); **sin trabajo nocturno**; 2 h diarias para estudiar si no terminó la educación básica; vacaciones de **20 días** (menor de 16) o **18** (16-17); contrato escrito; nada peligroso | CT Arts. 48, 69, 135-138, 19 lit. h; A.M. MDT-2015-0131 | CONFIRMADO. Lista aplicable a cocinas y a locales con alcohol: DUDOSO |
| 5c | 18 a 29 años | Costo patronal y deducción del empleador | Contrato juvenil: el Estado paga el aporte patronal hasta 2 SBU durante un año, si los contratos juveniles son ≤20 % de la nómina estable. Además, deducción adicional del IR del **50 %** (o 75 % si se graduó en una institución pública) por aumento neto de plazas | CT Arts. 34.1-34.4; LRTI Art. 10 num. 9.2 | Ley: CONFIRMADO. Si el IESS lo aplica hoy: DUDOSO |
| 5d | Mayor de 40 años | Cumplimiento del empleador | Con 25 trabajadores, 1 mayor de 40; con más de 25, el 1 % de la nómina (el texto añade "no podrá ser menor del 4 %"). Multa de USD 10 a 20 por día | CT Arts. 42.3-42.4 (RO S 38, 14-may-2025). La misma ley añadió el Art. 42.2: capacitación obligatoria de mínimo 10 h a toda la nómina (acoso, discriminación por edad) | CONFIRMADO (redacción ambigua) |
| 5e | 65 años o más | IR | Exención de **1 FB** (12.208). No se suma con la de discapacidad | LRTI Art. 9 num. 12; RLRTI Art. 49 | CONFIRMADO |
| 5f | **Sexo o género** (plaza nueva para mujer) | Deducción del empleador | Hasta +140 % según los meses de permanencia (6 meses → 100 %, 7 → 120 %, 8 → 130 %, 10 → 140 %), durante 12 a 36 meses según el peso en la nómina. No se suma con los numerales 9 y 9.2 | LRTI Art. 10 num. 9.1 (RO S 234, 20-ene-2023) | CONFIRMADO (escala por meses: PROBABLE, viene de EY) |
| 6a | **Maternidad** (evento) | Licencia, subsidio, estabilidad | 12 semanas (+10 días si es parto múltiple; +3 meses si el hijo tiene discapacidad). El IESS paga el 75 % si hay ≥12 aportes consecutivos y el empleador el 25 %; sin ese requisito, el empleador paga el 100 %. No se puede despedir por embarazo | CT Arts. 152-154; LOPD Art. 57 | Licencia y requisito de 12 aportes consecutivos: CONFIRMADO (CT; página del IESS). Reparto 75/25: PROBABLE |
| 6b | Paternidad (evento) | Licencia pagada | 15 días (+5 si es parto múltiple o cesárea; +8 si es prematuro; 25 días si hay enfermedad degenerativa o discapacidad severa). Licencia sin sueldo de hasta 15 meses. Adopción: 30 días | CT Arts. 152, 152.1, 152.2 | CONFIRMADO |
| 6c | Lactancia (evento) | Jornada | 6 h diarias durante **15 meses** desde el fin de la licencia de maternidad. Guardería obligatoria con ≥50 trabajadores | CT Art. 155 | CONFIRMADO (que el sueldo no se reduce: PROBABLE) |
| 6d | Enfermedad común (evento) | Pago de los días de reposo | Días 1 a 3: el empleador paga el **50 %** (instructivo de 2017) o el **100 %** (pronunciamiento de la PGE, oficio 10097 de 2025, según NMS). Desde el día 4: el IESS paga el 75 % hasta el día 70 y luego el 66 %, con un máximo de **185 días** (página del IESS), si hay ≥6 aportes continuos; si no, paga el empleador | IESS; https://spryn.finanzas.gob.ec/esipren-web/archivos_html/file/Instructivo%20Subsidios%20de%20Enfermedad%2024022017.pdf | Días 1-3: DUDOSO (la PGE dice 100 %). Desde el día 4, 6 aportes y tope de 185 días: CONFIRMADO (IESS). 75 %/66 %: PROBABLE |
| 6e | Enfermedad catastrófica, rara o huérfana (del trabajador o de una carga) | IR y obligaciones del empleador | Rebaja con 100 canastas (igual que 1b). El empleador debe hacer ajustes razonables (horario, teletrabajo, menos jornada) y **registrar el caso ante el MDT y el IESS** con confidencialidad | LRTI lit. c; CT Art. 42 num. 37-38 (RO S 64, 20-jun-2025) | CONFIRMADO |
| 7a | **Tipo de contrato: indefinido** | Periodo de prueba y estabilidad | Periodo de prueba de 90 días; como máximo el 15 % de la plantilla puede estar a prueba a la vez | CT Arts. 14-15 | CONFIRMADO (90 días y 15 %, CT Art. 15) |
| 7b | Eventual, ocasional o de temporada | Sueldo | Eventual: máximo 180 días en 365. Ocasional: máximo 30 días al año. Recargo: `+35 % × valor_hora(salario básico sectorial)`; en la práctica, valor hora = básico/240 | CT Art. 17 | 35 %: CONFIRMADO. Divisor 240: PROBABLE |
| 7c | Jornada parcial permanente (horas por semana) | Sueldo, décimos, beneficios | `sueldo ≥ mínimo × horas/40`. Los beneficios son proporcionales, salvo los que no se pueden dividir. Límite de 36 h semanales | CT Art. 82; A.M. MDT-2018-0135 | Proporcionalidad: CONFIRMADO. Límite y base del IESS: DUDOSO |
| 7d | Jornada en 4 días de 10 h, turno nocturno, horas extra | Recargos | Solo hay recargo por encima de 40 h semanales. El consentimiento del trabajador se registra en el sistema del MDT en máximo 30 días. Nocturna (19:00-06:00): +25 %. Suplementarias: +50 % hasta las 24:00 y +100 % de 24:00 a 06:00. Extraordinarias: +100 % | A.M. MDT-2026-059 (firmado el 27-feb-2026; 4.º Supl. RO 240, 10-mar-2026; Arts. 3, 9 y 10); CT Arts. 47.2, 49, 55 | CONFIRMADO |
| 7e | Contrato de emprendimiento | Jornada y plazo | Solo para empleadores inscritos en el Registro Nacional de Emprendimiento. Contrato escrito y registrado en el SUT | LOEI Art. 44 (RO S 151, 28-feb-2020); A.M. MDT-2020-222 (su reforma de 2023 fue revocada) | PROBABLE |
| 7f | Contrato por horas | — | Fue rechazado en el referéndum de abril de 2024; no hay base legal para ofrecerlo | Prensa | PROBABLE |
| 8 | **Más de un empleador** | Retención del IR | El trabajador entrega el SRI-GP al empleador que más le paga. Ese empleador retiene sobre **todos** los ingresos y aportes. Los demás reciben una copia certificada y no retienen. En el RDEP se informan los ingresos y el aporte personal con otros empleadores | SRI-GP 2026 nota 1; ficha RDEP | CONFIRMADO. En el IESS cada empleador aporta sobre lo que paga: PROBABLE |
| 9a | **Extranjero** | Alta y afiliación | Necesita una visa que le permita trabajar, contrato escrito registrado en el SUT y un **código de identificación de extranjero** del IESS (lo pide el empleador con el registro SUT y el pasaporte; trámite presencial) | https://www.gob.ec/iess/tramites/asignacion-codigo-identificacion-extranjeros-relacion-dependencia | IESS: CONFIRMADO. Visa: PROBABLE |
| 9b | Residencia fiscal (183 días) | IR | Residente: tabla del Art. 36. No residente que presta servicios ocasionales: **tarifa única de sociedades (25 %) sobre el total**. En el RDEP: residencia 01 o 02, país y convenio de doble tributación | LRTI Arts. 36 lit. b, 37 y 39 | Tarifas: CONFIRMADO. Cuál aplica a un empleado no residente: DUDOSO |
| 10 | Fecha de ingreso (antigüedad) | Vacaciones, fondos de reserva, jubilación patronal | Vacaciones: 15 días + 1 por año desde el sexto (máximo 15 adicionales). Fondos de reserva: **8,33 % desde el mes 13**, pagados cada mes salvo que el trabajador pida por escrito acumularlos en el IESS. Jubilación patronal: con 25 años en la empresa | CT Arts. 69, 196, 216; Ley para el Pago Mensual del Fondo de Reserva (RO 644, 2009) | CT: CONFIRMADO. Pago mensual o acumulado: PROBABLE |
| 11 | Opciones del trabajador por escrito | Forma de pago | Décimo tercero y décimo cuarto: **mensuales por defecto**; acumulados solo con pedido escrito. Ninguno cuenta para el IESS, los fondos de reserva, las vacaciones, las indemnizaciones ni el IR | CT Arts. 111-114 | CONFIRMADO |
| 12 | Salario neto (el empleador asume el IR o los aportes del trabajador) | IR | Se informa en el RDEP como "sistema de salario neto"; lo que el empleador asume pasa a ser ingreso del trabajador | Ficha RDEP | El campo: CONFIRMADO. La fórmula para "subir" el bruto: por verificar |

---

## 2. Notas por tema

### 2.1 Discapacidad (LOPD 2025)

- **Personas amparadas** (Arts. 5-9):
  - Persona con discapacidad, calificada por equipos autorizados por el MSP.
  - **Sustituto directo**: parientes hasta el 4.º grado de consanguinidad o 2.º de afinidad,
    cónyuge o pareja, representante, o quien cuida a una persona con discapacidad grave, muy grave
    o completa. Los padres de un menor con discapacidad son sustitutos sea cual sea el grado.
  - Solo puede haber un sustituto por persona. No puede serlo quien adeuda pensiones alimenticias
    ni quien recibe una prestación económica del Estado.
  - También existen el **sustituto por solidaridad humana** y el **cuidador**.
- **Umbral para los beneficios:**
  - El D.E. 194 fija el 30 %.
  - La LOPD (Art. 13) dice que las medidas de acción afirmativa se aplican "en cuanto la persona
    presente una discapacidad moderada". El manual del MSP de 2018 ubica la moderada en 25-49 %.
  - Si eso se confirma, el umbral bajaría al 25 %. **DUDOSO**: confirmar con el reglamento de la
    LOPD o con el SRI.
- **Documento:** desde 2025 la cédula es el único documento que acredita el porcentaje (PROBABLE):
  https://primicias.ec/sociedad/carne-discapacidad-caduca-ecuador-fecha-cedula-identidad-86393
- **Contradicción en la prensa:** El Comercio (jun-2026) habla de "una rebaja del 18 % de una
  fracción básica adicional". Eso no coincide con la LOPD ni con la LRTI. **DUDOSO**:
  https://www.elcomercio.com/actualidad/beneficios-tributarios-sri-trabajadores-discapacidad/
- **Textos oficiales leídos:**
  - LOPD, copia del SRI:
    https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/d62849ad-7ecd-4435-98b4-4070fedb1917/Ley%20Org%C3%A1nica%20de%20las%20Personas%20con%20Discapacidad.pdf
  - Compilación de abril de 2026, que incluye el D.E. 194:
    https://legalcloud.ec/wp-content/uploads/2026/04/LEY-ORGANICA-DE-LAS-PERSONAS-CON-DISCAPACIDAD-28-04-2026-Normativa-Ecuatoriana.pdf
  - Extracto del SRI con la LRTI (Art. 9 num. 12), el RLRTI (Arts. 49-50) y el reglamento de la
    LOD (Art. 6):
    https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/c766ad17-157b-47dd-a17d-cdd3ed3a3d54/Art.+49+y+50+Base+imponible+tercera+edad+y+personas+con+discapacidad.pdf
- **Precedente de la Corte Nacional** 01-2025 (8-ene-2025), PROBABLE:
  https://nmslaw.com.ec/blog/2025/01/27/indemnizacion-ley-organica-discapacidades-ecuador/
- **IESS:** jubilación especial con 300 aportaciones (240 si la discapacidad es intelectual), sin
  límite de edad (LOPD Art. 103, CONFIRMADO).

### 2.2 Cargas familiares

- **Para el SRI (IR).** Texto de la LRTI publicado por el SRI, última reforma 28-ago-2025:
  https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/10fbf82c-1eff-4061-8538-de0341431461/Ley%20de%20R%C3%A9gimen%20Tributario%20Interno.pdf
  - La condición de carga debe cumplirse en el año fiscal. Las cargas declaradas cuentan aunque
    dejen de serlo durante el año.
  - Documentos que guarda el empleador (PROBABLE, según EY sobre la NAC-DGERCGC23-00000020):
    cédulas; documento de discapacidad de los hijos; certificado de enfermedad catastrófica; y
    **consentimiento expreso de los padres** si se los declara como carga.
  - Ventanas de 2026 para entregar o actualizar el SRI-GP: febrero, junio (hasta el 30) y
    septiembre (PROBABLE):
    https://www.primicias.ec/economia/proyeccion-gastos-personales-impuesto-renta-trabajadores-empleadores-sri-cargas-familiares-124912/
  - Gastos que cuentan: vivienda (incluidos intereses de préstamos), educación, arte y cultura,
    salud (incluida la veterinaria), vestimenta, alimentación, turismo nacional, pensiones
    alimenticias y sueldos de trabajadores domésticos afiliados.
- **Rebaja máxima 2026** (CFB 821,80; calculada con la fórmula de la ley, CONFIRMADO):

| Cargas | Canastas | Tope de gasto | Rebaja máxima (18 %) |
|---|---|---|---|
| 0 | 7 | 5.752,60 | 1.035,47 |
| 1 | 9 | 7.396,20 | 1.331,32 |
| 2 | 11 | 9.039,80 | 1.627,16 |
| 3 | 14 | 11.505,20 | 2.070,94 |
| 4 | 17 | 13.970,60 | 2.514,71 |
| 5 o más | 20 | 16.436,00 | 2.958,48 |
| Discapacidad o enfermedad catastrófica (propia o de una carga) | 100 | 82.180,00 | 14.792,40 |
| Galápagos sin cargas, con IPCEG 1,803 (ejemplo) | 7 × 1,803 | ≈10.371,94 | ≈1.866,95 (DUDOSO) |

### 2.3 Galápagos (resumen operativo)

- **Dato de la sucursal:** provincia = Galápagos → región Insular (mismo calendario de décimo cuarto
  que la Costa) y factor IPCEG.
- **Datos del empleado:**
  - fecha en que empezó a trabajar en la provincia (antes o después del 11-jun-2015; en el sector
    privado el IPCEG rige desde la nómina de junio de 2016);
  - estatus de residencia: permanente o temporal (el temporal necesita oferta de empleo y auspicio);
  - días de permanencia en el año, para el beneficio del IR (≥183).
- **Pendiente crítico:** el texto de la Disposición General 4.ª ya se leyó (ver 3b; copia del 2.º
  Supl. RO 520 en FAOLEX: https://faolex.fao.org/docs/pdf/ecu166165.pdf). Falta su reglamento.
  Falta saber sobre qué base se aplica el IPCEG en el sector privado y si el incremento aporta al
  IESS. Hay que consultarlo con el MDT y el CGREG.
  - Folleto del MDT de 2015:
    https://www.gobiernogalapagos.gob.ec/wp-content/uploads/downloads/2015/06/ley-de-gal%C3%A1pagos.pdf
  - CGREG: https://www.gobiernogalapagos.gob.ec/en-vigencia-nuevo-ipceg/
- **Propuesta para el producto:** el IPCEG como parámetro con versión por año, y una marca por
  empleado de "régimen anterior a 2015".

### 2.4 Contratos y jornada

- Código del Trabajo, compilación con última reforma del 2026-04-09:
  https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf
- A.M. MDT-2026-059:
  https://www.trabajo.gob.ec/wp-content/uploads/2026/03/2.7-ACUERDO-MINISTERIAL-MDT-2026-059.pdf
  Los horarios rotativos (diurnos, nocturnos o mixtos, continuos o discontinuos) necesitan
  autorización del MDT (Art. 4, CONFIRMADO). También los "turnos especiales": más de 5 días seguidos
  o descansos de menos de 2 días consecutivos (Art. 3). Un horario de 8 h sin rotación solo necesita
  consentimiento escrito (Art. 4).
- A.M. MDT-2018-0135 (jornada parcial):
  https://asobanca.org.ec/wp-content/uploads/2021/06/MDT-2018-0135.pdf
- Contrato de emprendimiento:
  https://ec.andersen.com/wp-content/uploads/2020/11/TIPS-60-2020-Normas-que-regulan-el-contrato-de-trabajo-emprendimiento.pdf
- Reducción temporal de jornada (CT Art. 47.1, hasta 30 h semanales): el aporte patronal se sigue
  pagando sobre 8 h, y las indemnizaciones se calculan con la remuneración anterior (CONFIRMADO).

### 2.5 Subsidios del IESS (enfermedad y maternidad)

- Página del IESS sobre subsidios:
  https://www.iess.gob.ec/es/web/mobile/afiliado/-/asset_publisher/l1qX/content/subsidios-por-enfermedad-o-maternid-1/10174
- La nómina debe poder marcar:
  - los **días que cubre el IESS**: el empleador no paga sueldo esos días, pero sigue aportando
    (PROBABLE);
  - la **parte que paga el empleador**: los 3 primeros días de enfermedad y el 25 % de maternidad.

---

## 3. Campos del formulario de alta (onboarding)

Marcas: [C] = lo usa algún cálculo · [D] = requiere documento adjunto con fecha de vigencia ·
[S] = dato de salud sensible (aplica la LOPDP: acceso restringido, PROBABLE).

**A. Identidad y residencia**

1. Tipo de identificación (cédula, pasaporte o identificación tributaria del exterior) y número.
   [C: RDEP]
2. Nacionalidad. Si es extranjero: tipo de visa, fecha de vencimiento y código del IESS. [D]
3. Fecha de nacimiento. [C] Define:
   - menor de 15: bloquea la contratación;
   - 15 a 17: reglas de adolescentes;
   - 18 a 29: contrato juvenil y deducción 9.2;
   - mayor de 40: cuota;
   - 65 o más: exención del IR.
4. Sexo y género. [C: deducción 9.1, maternidad, lactancia]
5. Residencia fiscal (01 local / 02 exterior), país y convenio de doble tributación. [C: IR]
6. Solo si la sucursal está en Galápagos: [C]
   - estatus de residencia (permanente, temporal u otro) [D];
   - fecha en que empezó a trabajar en la provincia;
   - régimen salarial anterior a la LOREG (sí/no);
   - días de permanencia en el año (contador).

**B. Relación laboral**

7. Sucursal; de ella salen la provincia y la región (Costa/Insular o Sierra/Amazonía).
   [C: décimo cuarto, IPCEG]
8. Tipo de contrato: indefinido, eventual, ocasional, temporada, obra cierta, obra o servicio del
   giro, juvenil, emprendimiento o aprendizaje; y si es teletrabajo. [C]
9. Fechas: ingreso, fin del periodo de prueba y fin previsto (eventual: máximo 180 días;
   ocasional: máximo 30). [C: antigüedad, fondos de reserva desde el mes 13, vacaciones]
10. Jornada: [C]
    - completa o parcial (horas por semana);
    - si se reparte en 4 días de 10 h (MDT-2026-059), fecha de registro del consentimiento
      (máximo 30 días);
    - turno nocturno (sí/no);
    - horario especial autorizado (número de autorización).
11. Cargo y código de la estructura ocupacional del sector "Turismo y alimentación".
    [C: sueldo mínimo] El sueldo pactado debe ser ≥ el mayor entre el SBU y el sectorial,
    multiplicado por la fracción de jornada.
12. Número de registro del contrato en el SUT y fecha del aviso de entrada al IESS (desde el
    primer día). [D]
13. Relación previa con el empleador en los últimos 3 años: ex dependiente, pariente hasta el 4.º
    grado de consanguinidad o 2.º de afinidad, accionista o parte relacionada.
    [C: excluye las deducciones 9, 9.1, 9.2 y 9.3]

**C. Discapacidad y salud** [S]

14. Condición, con el catálogo del RDEP: [C]
    - ninguna;
    - trabajador con discapacidad;
    - sustituto (directo o por solidaridad humana);
    - tiene a su cargo a una persona con discapacidad.
15. Porcentaje y grado (leve, moderada, grave, muy grave o completa) de la persona calificada. Si
    no es el trabajador, tipo y número de identificación de esa persona. [C][D]
    Fecha de entrega al empleador: hasta el 15 de enero, para el IR del año.
16. ¿Se le contrató para cumplir la cuota del 4 %? (sí/no) [C: si es sí, no hay deducción del 150 %]
    Certificado médico si trabaja medio tiempo por excepción. [D]
17. Enfermedad catastrófica, rara o huérfana del trabajador o de una carga (sí/no), con
    certificado. [C][D] Obliga a registrar el caso ante el MDT y el IESS (CT Art. 42 num. 38).

**D. Cargas familiares** (una fila por persona)

18. Relación (cónyuge, conviviente, hijo o hija, padre, madre), identificación, fecha de
    nacimiento y discapacidad (sí/no y %). [C]
19. Depende económicamente (sí/no); tiene ingresos gravados (sí/no); consentimiento firmado si es
    padre o madre. [D]
20. Cuenta para el SRI (sí/no), con un control de que nadie más la declara. [C]
    El número para la rebaja lo calcula el sistema: hijos hasta 21 años o con discapacidad,
    padres y cónyuge.
21. Cuenta para utilidades: lo calcula el sistema (cónyuge o conviviente, hijos menores de 18,
    hijos con discapacidad), con la acreditación ante el empleador. [C]
22. Extensión de la cobertura del IESS al cónyuge (sí/no → 3,41 %). [C]

**E. Impuesto a la renta**

23. Formulario SRI-GP recibido: fecha, año fiscal, gastos por rubro, número de cargas para la
    rebaja y marca de discapacidad o enfermedad catastrófica. Se guarda el archivo firmado por las
    dos partes. [C][D]
24. Otros empleadores: [C]
    - sí/no;
    - si este empleador es el que más paga (si no lo es, se adjunta la copia certificada y aquí no
      se retiene);
    - ingresos y aportes proyectados con los otros empleadores.
25. Salario neto (sí/no y tipo). [C]
26. Beneficio de Galápagos en el IR (sí/no; sale del campo 6). [C]

**F. Elecciones del trabajador por escrito**

27. Décimo tercero acumulado (sí/no) y décimo cuarto acumulado (sí/no), con la fecha de la
    solicitud escrita. [C][D]
28. Fondos de reserva: pago mensual o acumulación en el IESS (a partir del mes 13). [C][D]

**G. Menores de 18 años** (solo si aplica)

29. Si terminó la educación básica (si no, tiene 2 h diarias para estudiar) y que el puesto no esté
    en la lista de trabajos peligrosos. Desde los 15 años firma sin autorización de nadie y cobra
    directamente (CT Art. 35); el contrato debe ser escrito (CT Art. 19 lit. h). [C]
    El sistema bloquea turnos nocturnos y más de 6 h al día o 30 h a la semana.

**H. Incentivos del empleador** (marcas calculadas; RR. HH. no las llena)

30. Se calculan solas y se validan en el cierre anual:
    - plaza nueva para mujer (9.1);
    - joven de 18 a 29 años, graduado o no en una institución pública (9.2);
    - persona obligada a pagar pensión alimenticia (9.2);
    - persona que cumplió una pena de más de un año, o su cónyuge (9.3);
    - cuota de discapacidad;
    - cuota de mayores de 40.

---

## 4. Parámetros con versión que el sistema debe vigilar (insumo para las alertas al desarrollador)

| Parámetro | Quién lo publica | Cuándo |
|---|---|---|
| SBU | MDT (acuerdo ministerial) | Diciembre |
| Tabla del IR (FB y tramos) | SRI (resolución) | Diciembre |
| CFB de enero | INEC; aparece en el SRI-GP | Febrero |
| Multiplicadores de canastas (7, 9, 11, 14, 17, 20 y 100) y el 18 % | LRTI (reforma legal) | Cuando se reforme la ley |
| Tasas del IESS, IECE/SECAP y extensión al cónyuge | IESS (Consejo Directivo) o ley | Sin fecha fija |
| IPCEG | INEC, CGREG y MDT (hay un índice nuevo en curso) | Sin fecha fija |
| Salarios sectoriales | MDT | Enero o febrero, si los hay |
| Tabla 60/70/80/100 y umbral (30 % o "moderada") | Reglamento de la LOPD, pendiente | Pendiente |
| Cuotas del 4 % y de mayores de 40, y sus multas | LOPD y Código del Trabajo | Cuando se reformen |
| Jornadas | Acuerdos del MDT (por ejemplo, MDT-2026-059) | Sin fecha fija |
| Fechas límite: décimo tercero (24-dic), décimo cuarto (15-mar / 15-ago), SRI-GP y RDEP | Código del Trabajo y SRI | Fijas, salvo reforma |

Pendientes de verificar antes de programar:

- LOREG, Disposición General 4.ª: texto ya leído; falta su reglamento y si el incremento de Galápagos aporta al IESS.
- Reglamento de la LOPD: si ya existe y qué tabla de grados usa.
- Pago de los días 1 a 3 de enfermedad: 50 % o 100 %.
- Base de aportación al IESS en jornada parcial.
- IECE y SECAP: si siguen vigentes y cuánto.
- Tabla de salarios sectoriales 2026.
- Si el contrato juvenil sigue funcionando en el IESS.
- Lista de trabajos peligrosos para adolescentes que se aplica a cocinas.
- Tarifa de retención para un empleado no residente.

---

## Verificación (revisión adversarial del 2026-10-09)

Método: cada dato se volvió a leer en el texto oficial. Se usaron las copias locales de
copias locales no versionadas (su tamaño coincide con la descarga oficial) y descargas nuevas en
copias locales no versionadas. Las 104 URL de los tres informes respondieron HTTP 200 el 2026-10-09.

| Afirmación | Resultado | Fuente principal |
|---|---|---|
| SBU 2026 = USD 482 desde el 1-ene-2026 (A.M. MDT-2025-195, firmado el 15-dic-2025, R.O. Supl. 187 del 18-dic-2025) | CONFIRMADO | PDF del R.O. (UTPL) |
| Tabla del IR 2026 (FB 12.208 hasta 109.956 / 37 %) | CORREGIDO: "filas 3 a 10 de prensa" → todas leídas en el PDF oficial | NAC-DGERCGC25-00000043 (sri.gob.ec) |
| Inflación a nov-2025 que usó el SRI | CONFIRMADO: 1,0534712934405 % | misma resolución |
| CFB de enero de 2026 = 821,80; canasta de enero; IR/11 o meses restantes | CONFIRMADO | formulario SRI-GP 2026, notas 1 y 2 |
| "En enero no se retiene" | PROBABLE (sin cambio; solo EY) | EY, jul-2023 |
| Tasas IESS 9,45 / 11,15 / 20,60 % | CONFIRMADO | Tasasdeaportacion.pdf (IESS) |
| 45,55 · 53,74 · 40,17 · tabla de rebajas · 14.649,60 a 24.416,00 · Galápagos 1.866,95 | CONFIRMADO (recalculado) | aritmética |
| IECE/SECAP 0,5 % | DUDOSO (sin cambio): proyecto de ley de abr-2026 sin aprobación hallada | Primicias, Expreso |
| LOPD: 4.º Supl. RO 73 (3-jul-2025), fe de erratas RO S 85 (21-jul-2025), deroga la LOD de 2012 | CONFIRMADO | texto de la LOPD en sri.gob.ec |
| LOPD Arts. 7, 13, 52, 53, 54 (150 %), 56 (18 meses), 57-58, 81, 103 | CONFIRMADO | idem |
| Umbral del 25 % por "discapacidad moderada" | DUDOSO (sin cambio) | LOPD Art. 13 + manual MSP 2018 |
| Reglamento de la LOPD | DUDOSO: no publicado al 9-oct-2026 (búsqueda web) | — |
| Cita de la tabla 60/70/80/100 % | CORREGIDO: "D.E. 194 Art. 6/21" → D.E. 194 Art. 21 (el Art. 6 era del reglamento anterior, D.E. 171) | compilación legalcloud; extracto del SRI |
| LRTI Art. 9 num. 12 (2 FB; 1 FB desde los 65; no acumulables) y RLRTI Art. 50 (15-ene) | CONFIRMADO | extracto del SRI, Arts. 49-50 |
| LRTI Art. 10 num. 9 (150 %, 3 años), 9.1 (hasta 140 %), 9.2 (50/75 %), 9.3 | CONFIRMADO | LRTI del SRI (última reforma 28-ago-2025) |
| Gastos personales: 18 %; 7/9/11/14/17/20 canastas; 100 canastas (RO S 461, 20-dic-2023); definición de carga SRI | CONFIRMADO | LRTI + SRI-GP 2026 |
| 5 % de utilidades ponderado por cargas × días | CORREGIDO: PROBABLE → CONFIRMADO | A.M. MDT-2023-140 Arts. 15-16 |
| Periodos del décimo cuarto | CORREGIDO: PROBABLE → CONFIRMADO | A.M. MDT-2023-140 Art. 10 |
| LOREG Disp. Gral. 4.ª | CORREGIDO: "no se pudo leer" → texto leído; mecanismo CONFIRMADO; base de cálculo DUDOSO | 2.º Supl. RO 520 (copia en FAOLEX) |
| LOREG Disp. Gral. 1.ª (residente temporal ligado al patrono) | AÑADIDO, CONFIRMADO | idem |
| Antes de la LOREG: privado +75 %, público +100 % | CONFIRMADO | folleto del MDT, 2015 |
| IPCEG 1,803 | PROBABLE (sin cambio) | INEC 2016; Vistazo 6-feb-2026 |
| CT Arts. 15 (90 días, 15 %), 17, 19, 34.1-34.4, 47.1, 47.2, 49, 55, 69, 82, 97, 111-114, 134-138, 152-155, 196, 216 | CONFIRMADO (90 días: antes PROBABLE) | CT, compilación con última reforma del 2026-04-09 |
| Campo 29: "autorización o representante" del adolescente | CORREGIDO: desde los 15 años no necesita autorización (CT Art. 35) | CT |
| CT Art. 42.3-42.4 (mayores de 40) | CONFIRMADO; AÑADIDO el Art. 42.2 (capacitación ≥ 10 h) | CT (RO S 38, 14-may-2025) |
| CT Art. 42 num. 33 (4 %, multa mensual de 10 SBU) y num. 37-38 (RO S 64) | CONFIRMADO | CT |
| Maternidad: 12 aportes consecutivos / reparto 75-25 | CONFIRMADO / PROBABLE | página de subsidios del IESS |
| Enfermedad: desde el día 4, 6 aportes continuos | CONFIRMADO; CORREGIDO "182-185 días" → máximo 185 | página de subsidios del IESS |
| Enfermedad, días 1 a 3 (50 % o 100 %) | DUDOSO (la PGE, 2025, dice 100 %) | NMS sobre el oficio PGE 10097 |
| A.M. MDT-2026-059 | CORREGIDO: PROBABLE → CONFIRMADO (firmado 27-feb-2026; 4.º Supl. RO 240, 10-mar-2026); rotativos con autorización | trabajo.gob.ec; copia del R.O. en Asobanca |
| LRTI Arts. 36 lit. b y 39 (no residentes: tarifa de sociedades) | CONFIRMADO; cuál aplica a un empleado: DUDOSO | LRTI |
| Extensión de salud al cónyuge 3,41 % | PROBABLE (base: Res. C.D. 334 de 2010) | instructivo del Ministerio de Finanzas; prensa |
| Res. CNJ 01-2025 | PROBABLE; AÑADIDO 3.er Supl. RO 734 (31-ene-2025) | prensa jurídica |
| Sectoriales 2026 | DUDOSO: no publicadas al 9-oct-2026 en el sitio del MTDH | API de media de trabajo.gob.ec |
