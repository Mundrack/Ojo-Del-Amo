# Documentos sensibles de empleados: marco legal (Ecuador) y reglas de diseño

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

> Notas de investigación del 2026-10-09. **No es asesoría legal.** Sirven para el módulo de
> RR. HH. / expediente del empleado de El Ojo del Amo y del producto multi-tenant.
> Estados: **CONFIRMADO** = leído en el texto oficial o en su copia íntegra · **PROBABLE** =
> fuente secundaria seria o inferencia directa del texto · **DUDOSO** = sin norma expresa,
> fuentes contradictorias o interpretación abierta. Todas las URL se consultaron el 2026-10-09.

---

## 0. Lo esencial (resumen ejecutivo)

1. Certificados médicos y documentos de discapacidad son **categoría especial** (salud y
   discapacidad). El tratamiento está prohibido salvo excepción, y la que aplica al
   empleador es la **obligación laboral y de seguridad social** (LOPDP Art. 26 b), **no el
   consentimiento**. CONFIRMADO.
2. CV, copia de cédula, contrato y avisos IESS son **datos personales comunes**, con base en
   la obligación legal o en la ejecución del contrato (LOPDP Art. 7.2 y 7.5). CONFIRMADO.
3. **Nadie fija un plazo de conservación específico** para documentos de RR. HH. Se deduce
   de la prescripción laboral (3 años desde que termina la relación; CT Art. 635) y de la
   tributaria (7 años para los comprobantes). PROBABLE.
4. El **CV de un candidato no contratado** se borra al cerrar el proceso. Guardarlo para una
   bolsa de talento exige un consentimiento separado y con plazo. No hay norma ecuatoriana
   expresa, así que el plazo es DUDOSO.
5. Si el sistema guarda datos de salud o discapacidad, la propia LOPDP exige un **registro
   de actividades de tratamiento (RAT)**, aunque la empresa tenga menos de 100 trabajadores
   (RGLOPDP Art. 39.3). CONFIRMADO.
6. Es **PROBABLE que el sistema cuente como “gran escala”**, por dos vías: la calificación
   directa de la Res. SPDP-SPD-2026-0005-R (Art. 14.1) y la fórmula MTGE, que da 7 a 10
   puntos frente a un umbral de 6. Si es así, se vuelven obligatorios la **evaluación de
   impacto (EIPD) antes de usarlo**, un **delegado de protección de datos (DPD)**, una
   auditoría cada 12 meses y un informe anual que se guarda 5 años. Conviene confirmarlo
   con una consulta formal a la SPDP.
7. La empresa que venda el SaaS **actúa como encargado del tratamiento** de cada
   restaurante. Necesita un contrato de encargo por restaurante y, como prestador de
   servicios de TI, probablemente debe designar un **DPD propio** (Res. 2025-0028-R,
   Art. 10.13). PROBABLE.
8. Ante una brecha de seguridad: aviso a la SPDP y a ARCOTEL en **5 días término**, a los
   titulares en **3 días término**, y del encargado al responsable en **2 días término**. CONFIRMADO.
9. El trabajador puede ejercer **acceso, rectificación, eliminación y oposición** con
   respuesta en 15 días. Los límites durante la relación laboral están en LOPDP Art. 18: la
   empresa no borra lo que necesita por obligación legal o contractual, ni lo que sirve para
   defenderse de reclamos. CONFIRMADO.
10. Diseño: bucket privado, URL firmadas de 60 s emitidas solo por el servidor tras
    comprobar el rol y escribir en un log de accesos que no se puede modificar, tipos y
    tamaños limitados, antivirus antes de liberar el archivo, guardar solo los metadatos que
    hacen falta y un job de retención.

---

## 1. Normas base

| Norma | Publicación | Estado | Fuente |
|---|---|---|---|
| LOPDP (Ley Orgánica de Protección de Datos Personales) | 5.º Supl. RO 459, 26-may-2021; régimen sancionatorio vigente desde may-2023 (Disp. Trans. 1.ª: 2 años) | CONFIRMADO (texto íntegro “Vigente, no reformado”) | usgn.espe.edu.ec (copia Ediciones Legales) · faolex.fao.org/docs/pdf/ecu213345.pdf |
| RGLOPDP (Reglamento General), DE 904 | 3.er Supl. RO 435, 13-nov-2023 | CONFIRMADO | gob.ec (PDF Lexis) + RO 435 (Corte Constitucional) |
| Res. SPDP-SPD-2026-0005-R, Norma general de tratamiento a gran escala | firmada 2-feb-2026; 1.er Supl. RO 231, 25-feb-2026 | texto CONFIRMADO; fecha RO PROBABLE (Lexis) | fielweb (PDF firmado) · lexis.com.ec |
| Res. SPDP-SPD-2025-0028-R, Reglamento del DPD | 30/31-jul-2025; RO 105, 19-ago-2025 | PROBABLE (resúmenes de estudios jurídicos) | nmslaw.com.ec · pbplaw.com · lexis.com.ec |
| Res. SPDP-SPD-2025-0003-R y Guía de gestión de riesgos y EIPD v2 (Res. 2026-0012-R) | v2 en RO 254, 30-mar-2026 | Guía CONFIRMADA (PDF SPDP); RO PROBABLE | spdp.gob.ec |
| Res. SPDP-SPD-2025-0030-R: seudonimización, anonimización, bloqueo y eliminación | 7-ago-2025 | PROBABLE | nmslaw.com.ec · fielweb |
| Res. SPDP-SPD-2025-0006-R: cláusulas de protección de datos en contratos | 30-abr/1-may-2025 | PROBABLE | primicias.ec (PDF firmado) · nmslaw.com.ec |
| Res. SPDP-SPD-2026-0004-R: transferencias nacionales e internacionales | 28-ene-2026; 3.er Supl. RO 225, 13-feb-2026 | PROBABLE | nmslaw.com.ec · allende.com |
| Res. SPDP-SPD-2026-0040-R: norma técnica de notificación de vulneraciones | 2026 | **solo vi el título** (DUDOSO en su contenido) | spdp.gob.ec/resoluciones2 |
| Código del Trabajo (Codificación 17) | RO S. 167, 16-dic-2005; última reforma 2026-04-09 | CONFIRMADO | portal.compraspublicas.gob.ec (PDF Lexis) |
| AM MDT-2023-140: obligaciones del empleador e inspección | 14-nov-2023 | texto CONFIRMADO; vigencia a oct-2026 PROBABLE (no revisé derogatorias) | trabajo.gob.ec |
| AM MDT-2025-102: discriminación, violencia y acoso (sector privado), reformado por MDT-2025-186 | 22-ago-2025; RO 117, 4-sep-2025 | PROBABLE | ec.andersen.com · primicias.ec |
| AM MSP 00004-2026: Reglamento SISAT (salud en el trabajo) | 2.º Supl. RO 304, 12-jun-2026 | PROBABLE | avl.com.ec |
| AM MSP 5216: información confidencial en el Sistema Nacional de Salud | RO S. 427, 29-ene-2015 (reforma 2021) | CONFIRMADO (aplica a prestadores de salud; aquí sirve por analogía) | salud.gob.ec |

---

## 2. Qué es cada documento y por qué se puede guardar

| Documento | Categoría LOPDP | Base para guardarlo | Norma que lo pide o lo limita | Estado |
|---|---|---|---|---|
| **Certificado médico** (para justificar una ausencia) | **Sensible / categoría especial: salud** (Art. 4, 25 c). El RGLOPDP Art. 4.2 incluye “enfermedad, discapacidad… historial” | Art. 26 b: obligación laboral y de seguridad social. **No el consentimiento** | CT Art. 42 num. 19: si el trabajador **no tiene derecho a la prestación del IESS**, el empleador paga el 50 % de la remuneración por enfermedad no profesional, hasta 2 meses al año, “previo certificado médico”. CT Arts. 174 num. 1 y 175: no se puede despedir por enfermedad no profesional que no pase de 1 año. El certificado que valida el IESS **lleva diagnóstico y código CIE-10** | CONFIRMADO |
| **Discapacidad** (antes carné; hoy la cédula con anotación y el certificado del MSP) | **Categoría especial**: discapacidad (Art. 25 d) y salud (RGLOPDP Art. 4.2) | Art. 26 b: obligación laboral. El Art. 26 regula los “datos sensibles”; la discapacidad entra porque el RGLOPDP Art. 4.2 la trata como dato de salud (PROBABLE) | CT Art. 42 num. 33: cuota del 4 % con ≥25 trabajadores. Deducción adicional del 150 % en IR sobre remuneraciones y beneficios con aporte al IESS (LRTI art. 10 num. 9). Según la LOD Art. 49, no se aplica a quienes se contrató para cumplir la cuota | 4 % y 150 %: CONFIRMADO · condición de la cuota: PROBABLE |
| — su documento vigente | — | — | El carné **dejó de valer el 1-ene-2025**: la **cédula** con la anotación (tipo, %) es el documento único y el MSP emite el certificado de calificación. **Novedad:** la Corte Constitucional (Sentencia 4-23-IN/26, sep-2026) permite pedir que la discapacidad **no se vea** en la cédula y dio 6 meses al Registro Civil para un soporte alternativo. El sistema no debe depender de la anotación visible | PROBABLE (CONADIS y prensa; sentencia según NMS, 28-sep-2026: https://nmslaw.com.ec/blog/2026/09/28/ecuador-corte-constitucional-discapacidad-oculten-condicion-cedula/) |
| **CV de un trabajador contratado** | Personal (puede traer datos sensibles que nadie pidió) | Art. 7.5: precontractual y contractual. Después de contratar se puede pedir información “para crear un expediente” (CT Art. 42.1) | CT Art. 42.1 (artículo innumerado “Prácticas prohibidas en la contratación de personal”, agregado por R.O. 234-S, 20-ene-2023; no es el numeral 1 del Art. 42): en la selección solo se pueden pedir requisitos de **competencias y capacidades** y está prohibido pedir “documentos distintos” | CONFIRMADO |
| **CV de un candidato no contratado** | Personal | Art. 7.5 mientras dura el proceso. **Al cerrar, la base se agota**; para una bolsa de talento hace falta consentimiento (Art. 7.1 y 8) | MDT-2025-102: prohíbe pedir estado civil, embarazo, edad, religión, VIH, antecedentes, etc. | Base: CONFIRMADO · MDT: PROBABLE |
| **Copia de cédula** | Personal. El **código dactilar** es un **dato biométrico sensible** según la SPDP | Art. 7.2: el número de cédula sirve para el IESS y el registro de trabajadores | La SPDP calificó como desproporcionado exigir el código dactilar si ya se tiene el número | PROBABLE (consulta absuelta por la SPDP, vía nmslaw) |
| **Contrato de trabajo** | Personal | Art. 7.2 y 7.5 | Registro en la plataforma del MDT (SUT) **en 15 días término** desde el ingreso (MDT-2023-140 Art. 6). Ojo: el texto codificado del CT Art. 20 dice “No se registrarán los contratos… en el Ministerio” | MDT: CONFIRMADO · contradicción con el CT: DUDOSO, consultar |
| **Avisos IESS de entrada y salida, roles de pago, planillas** | Personal (financiero) | Art. 7.2 | Sustentan aportes y gastos deducibles | PROBABLE |
| **Acta de finiquito** | Personal | Art. 7.2 | Se registra en la plataforma del MDT en ≤30 días desde la terminación (MDT-2023-140 Art. 19) | CONFIRMADO |
| **Registro de trabajadores** | Personal | Art. 7.2 | CT Art. 42 num. 7: nombre, edad, procedencia, estado civil, clase de trabajo, remuneraciones, ingreso y salida, domicilio, correo. Incumplirlo es infracción leve: 1 SBU (1-9 trabajadores) o 4,17 SBU (10-25) (MDT-2023-140 Art. 35) | CONFIRMADO |
| **Exámenes y fichas médicas ocupacionales** | Salud | La historia clínica **no es del empleador**: queda con el servicio de salud en el trabajo (SISAT) | En inspecciones “solo se podrá requerir el Certificado de Salud en el Trabajo, sin acceso a diagnósticos específicos” (AM MSP 00004-2026). Las pruebas toxicológicas requieren consentimiento firmado y deben constar en el reglamento interno (preguntas frecuentes del MDT, nov-2025) | PROBABLE |

**Sobre el consentimiento:** la SPDP sostiene que, en la relación laboral, el
consentimiento del trabajador **no es plenamente libre** por la asimetría de poder (criterio
emitido sobre biometría; Expreso). Conclusión práctica: los documentos de salud y
discapacidad se apoyan en el Art. 26 b, y el consentimiento queda solo para lo opcional
(bolsa de talento, foto de perfil, etc.). PROBABLE.

**Constitución, Art. 66.11:** prohíbe “exigir o utilizar sin autorización… datos referentes
a su salud… salvo por necesidades de atención médica”. Se concilia así: la ley laboral
(CT Art. 42 num. 19) habilita a pedir el certificado para justificar la ausencia, pero **no el
diagnóstico**. PROBABLE (el texto constitucional lo vi citado en fuentes secundarias).

---

## 3. Qué piden el MDT y el IESS (y qué no)

| Obligación | Plazo | Norma | Estado |
|---|---|---|---|
| Cuenta en la plataforma del MDT (SUT) e información actualizada | permanente | MDT-2023-140 Arts. 3 y 7 | CONFIRMADO |
| Registrar a los trabajadores activos y sus contratos | 15 días término desde el ingreso | MDT-2023-140 Art. 6 | CONFIRMADO |
| Acta de finiquito, suscrita y cargada en PDF | ≤30 días desde la terminación | MDT-2023-140 Art. 19 | CONFIRMADO |
| Los documentos **pueden guardarse en repositorios digitales**, con el mismo valor que el papel; el empleador responde por su conservación | — | MDT-2023-140 Art. 4 | CONFIRMADO |
| Certificado de trabajo cuando el trabajador lo pida y al salir (tiempo de servicio, labor, salarios) | cuando se pida | CT Art. 42 num. 14 | CONFIRMADO |
| Validar en el IESS el certificado médico externo (de 1 a 30 días de reposo) para justificar la ausencia y, si corresponde, la prestación económica | hasta **8 días** después de terminado el reposo (modalidad parcialmente en línea) | Trámite oficial del IESS (gob.ec, actualizado 2025-12-22) | CONFIRMADO |
| El empleador puede **consultar en el portal del IESS** si un certificado está validado | — | prensa y guías | PROBABLE |
| Registro de **sustitutos** de personas con discapacidad en el SUT | 30 días | MDT-2025-105 (22-ago-2025) | PROBABLE |
| Ningún texto revisado **obliga a archivar** la copia del certificado médico ni la de la cédula | — | — | DUDOSO (ausencia de norma) |

---

## 4. Plazos de conservación (cuando termina la relación o el proceso)

Principio: los datos se guardan “durante un tiempo no mayor al necesario”, con plazos de
supresión o revisión periódica (LOPDP Art. 10 i). La SPDP **todavía no fija plazos por
materia**: el RGLOPDP Art. 8 dice que los regulará. El plazo debe constar en el registro de
la base de datos (RGLOPDP Art. 10). No se elimina lo que se necesite por razones
de interés público en materia “laboral” o “para la formulación, el ejercicio o la defensa de reclamaciones”
(RGLOPDP Art. 11). CONFIRMADO.

| Documento | Referencia legal | **Regla propuesta para el sistema** | Estado |
|---|---|---|---|
| Contrato, adendas, acta de finiquito, registro de trabajadores | CT Art. 635: las acciones prescriben en **3 años** desde la terminación. CT Art. 637: tope absoluto de **5 años** desde que la obligación fue exigible | Terminación + **5 años** y luego eliminar o anonimizar. Lo tributario va aparte | PROBABLE |
| Roles de pago, avisos IESS, planillas, comprobantes de pago | Soportes contables y de ingresos y egresos: **7 años** como mínimo (RLRTI arts. 37 y 38, texto del SRI 2026-05-22). Código Tributario Art. 55: el cobro prescribe en 5 años desde que es exigible, o en 7 si no se declaró o se declaró incompleto | Fin del ejercicio fiscal + **7 años** | 7 años: CONFIRMADO · regla propuesta: PROBABLE |
| Certificado médico (el **archivo**) | Sirve para justificar la ausencia; el reclamo prescribe en 3 años | Mientras dure la relación + **3 años**. Los **metadatos** (fechas, días, validado por el IESS sí/no) se quedan con la nómina 7 años | PROBABLE |
| Discapacidad (archivo o anotación) | Cuota del 4 % y deducción del 150 % (sustento tributario) | Archivo: relación + 3 años. Metadato (≥30 % sí/no, %, fecha de verificación): ejercicio + 7 años | PROBABLE |
| CV de un trabajador contratado | Forma parte del expediente (CT 42.1) | Relación + 3 años | PROBABLE |
| **CV de un candidato no contratado** | No hay norma ecuatoriana. Referencia comparada: la AEPD (España) borra al cerrar el proceso salvo consentimiento, y un código tipo usa 1 año | **Borrar a los 90 días de cerrada la vacante**. Bolsa de talento solo con casilla aparte (no marcada) y **máximo 12 meses**. Se puede guardar un registro mínimo **sin el CV** (vacante, fecha, decisión) 12 meses por si hay reclamos | DUDOSO |
| Copia de cédula | Ninguna norma la exige | No guardar la imagen por defecto. Si hace falta, **solo el anverso, nunca el código dactilar**, con el mismo plazo que el expediente | PROBABLE |
| Log de accesos a documentos sensibles | Gran escala: auditorías e informes anuales se conservan **5 años** (Res. 2026-0005-R Arts. 17-18) | **5 años** | PROBABLE (por analogía) |
| Registro de solicitudes de derechos (RGLOPDP Art. 15) | El RGLOPDP no fija plazo | 5 años | DUDOSO |
| Respaldos (backups) | — | Documentar en el RAT que lo borrado puede seguir en los respaldos hasta que estos venzan | PROBABLE |

**Retención legal (legal hold):** si hay un juicio, una inspección o un reclamo en curso,
se suspende el borrado de ese expediente (RGLOPDP Art. 11.2; LOPDP Art. 18.4 y 18.6).
CONFIRMADO.

---

## 5. Gran escala, EIPD, DPD y RAT: el punto que más cambia el proyecto

### 5.1 Qué dicen las normas
| Tema | Texto | Estado |
|---|---|---|
| EIPD obligatoria | LOPDP Art. 42 b: “Tratamiento a gran escala de las categorías especiales de datos”, **antes de empezar** el tratamiento | CONFIRMADO |
| EIPD presentada a la SPDP | RGLOPDP Art. 32: “será presentada ante la Autoridad”, con descripción, necesidad, riesgos y medidas | CONFIRMADO |
| EIPD siempre | La Guía v2 de la SPDP “recomienda realizar la evaluación de impacto **por defecto en cualquier tratamiento**” | CONFIRMADO (es recomendación) |
| Duda sobre si es obligatoria | Se puede consultar a la SPDP, que responde en **5 días término** (RGLOPDP Art. 31) | CONFIRMADO |
| DPD | LOPDP Art. 48.3: gran escala de categorías especiales | CONFIRMADO |
| Calificación directa de gran escala | Res. 2026-0005-R Art. 14.1: “Los tratamientos relativos a la salud… así como los relativos a otras categorías especiales… como los que realicen tratamientos de datos sensibles” | Texto CONFIRMADO. **Alcance DUDOSO**: Lexis lo resume como salud “dentro de sistemas sanitarios o de seguridad social” y AVL dice “cuando corresponda” |
| Efectos de calificar como gran escala | EIPD previa, DPD obligatorio, RAT, medidas reforzadas (Art. 12); auditoría cada 12 meses (Art. 17); política de privacidad que lo identifique e informes anuales guardados 5 años (Art. 18) | CONFIRMADO |
| Plazo de transición | 90 días desde la vigencia (publicación en el RO) para designar y registrar el DPD. No corre para quien ya debía tenerlo por el RGLOPDP. Si el RO fue el 25-feb-2026, vencía alrededor del 26-may-2026 | Texto CONFIRMADO · fecha PROBABLE |
| RAT | Obligatorio con ≥100 trabajadores (RGLOPDP Art. 38). Con menos, también si hay riesgo, si el tratamiento **no es ocasional** o si “incluya categorías especiales” (Art. 39 nums. 1 a 3). La nómina no es ocasional, así que el RAT aplica aun sin datos de salud. Debe actualizarse al menos 1 vez al año (Res. 0005-R Art. 6) | CONFIRMADO |

### 5.2 Fórmula MTGE aplicada a un restaurante (Res. 0005-R, Art. 8)
| Variable | Valor para El Ojo del Amo | Puntos |
|---|---|---|
| Titulares en 12 meses | ≤1.000 | 1 |
| Tipos de dato por titular | 11 a 30 (identificación, contacto, cargo, salario, IESS, banco, ausencias…) | 1 |
| Categorías | salud **y** discapacidad, que son 2 categorías especiales y además un grupo vulnerable | 3 (2 si solo hay salud) |
| Frecuencia | periódica (nómina mensual) o continua (asistencia diaria) | 1 a 2 |
| Permanencia | desde 3 años = prolongada (Art. 3.11); menos de 3 = temporal | 1 a 2 |
| Alcance | local | 1 |
| **Total** | | **7 a 10 (umbral: 6)** |

**Ojo:** con la fórmula tal como está escrita, **incluso un expediente sin datos sensibles**
suma 1 + 1 + 0,5 + 1 + 2 + 1 = 6,5. El ejemplo del propio Art. 11.2 (“hasta 1.000
titulares, 10 tipos de datos y datos no sensibles… no alcanzan… aun cuando el tratamiento
fuere prolongado o de alcance nacional”) solo se cumple si el tratamiento es **puntual**:
1 + 0,5 + 0,5 + 0,5 + 2 + 1 = 5,5. Con frecuencia periódica ya suma 6 (llega al umbral), y
prolongado **y** nacional suma 6,5. La norma es ambigua, así que la clasificación es DUDOSA, aunque lo PROBABLE es que el
sistema califique como gran escala.

### 5.3 Consecuencias para cada rol
| Rol | Qué haría falta | Estado |
|---|---|---|
| **El Ojo del Amo como responsable** (su propio personal) | RAT, **EIPD antes del lanzamiento**, política de privacidad para trabajadores, contratos de confidencialidad con quien acceda (LOPDP 47.10; no hacerlo es infracción grave, Art. 68.9) y **probablemente un DPD** | RAT: CONFIRMADO · DPD: PROBABLE |
| — quién puede ser DPD | Título de tercer nivel en Derecho, Sistemas, Comunicación o TI y **5 años de experiencia** (RGLOPDP Art. 55). **No pueden** serlo los miembros de los órganos de administración y control, los socios o accionistas, ni los cónyuges o parientes (hasta 4.º de consanguinidad o 2.º de afinidad) de administradores, directores o comisarios (Art. 56). Puede ser externo, por contrato de servicios (Art. 49). Desde el 1-ene-2029 deberá además aprobar el Programa Profesionalizante de la SPDP (Res. 2025-0028-R, según NMS) | CONFIRMADO · Programa Profesionalizante: PROBABLE |
| **La empresa SaaS como encargada** (otros restaurantes) | Contrato escrito con cada restaurante (RGLOPDP Art. 41; contenido mínimo según la Res. 2025-0006-R). Los subencargados (Supabase y otros) deben figurar en ese contrato (Art. 45). Devolver o eliminar los datos al terminar (Art. 46; la Res. 2025-0030-R habla de 5 días). Notificar brechas al responsable en 2 días término. **DPD propio** como prestador de TI (Res. 2025-0028-R Art. 10.13; el Oficio SPDP-IRD-2026-0283-O da una lectura amplia) | PROBABLE |
| Datos alojados fuera del país (Supabase) | Si Supabase solo presta el servicio como encargado, según la doctrina no hay “transferencia”, pero la Res. 2026-0004-R alcanza a los encargados que operan fuera del territorio. Hay que documentar la región y el DPA de Supabase | PROBABLE |
| Sanciones | Leves: 0,1 % a 0,7 % del volumen de negocio. Graves: 0,7 % a 1 % (LOPDP Arts. 71-72). No hacer la EIPD o no designar el DPD cuando corresponde es **grave** (Art. 68.5 y 68.12) | CONFIRMADO |

---

## 6. Medidas de seguridad: qué exige la norma y qué hacer

| Medida | Base | ¿Obligatoria? | Estado |
|---|---|---|---|
| Medidas según el riesgo, la categoría y el volumen; verificación continua de su eficacia y evidencia de que mitigan los riesgos | LOPDP Art. 37 | Sí | CONFIRMADO |
| **Cifrado**, seudonimización y anonimización | LOPDP Art. 37.1 (“se podrán incluir”). Datos de salud “siempre que sea posible… anonimizados o seudonimizados” (Art. 31.2) | El cifrado lo vuelve exigible el riesgo, no la letra de la ley | Texto CONFIRMADO · exigibilidad PROBABLE |
| **Acceso por rol** (solo dueño y RR. HH.) | Confidencialidad (Art. 10 g). Por defecto, los datos no deben ser accesibles “a un número indefinido de personas” (RGLOPDP Art. 60) | Sí | CONFIRMADO |
| **Registro de accesos** | Responsabilidad proactiva y demostrada (Art. 10 k; RGLOPDP Art. 36). La Res. 2025-0030-R pide un “control estricto del registro de cualquier reidentificación” | La ley no lo nombra, pero es la forma práctica de **demostrar** cumplimiento | PROBABLE |
| **Minimización** | LOPDP Art. 10 e y f; CT Art. 42.1 | Sí | CONFIRMADO |
| Privacidad desde el diseño y por defecto | LOPDP Art. 39; RGLOPDP Arts. 59-60. Si falta, es infracción leve (Art. 67.2) | Sí | CONFIRMADO |
| Análisis de riesgos con metodología | LOPDP Arts. 40-41 y 47.5; si falta, es grave (Art. 68.4) | Sí | CONFIRMADO |
| Contratos de confidencialidad con el personal que accede | LOPDP Art. 47.10 | Sí | CONFIRMADO |
| Deber de confidencialidad que **sigue después de la relación** | LOPDP Art. 30 (datos de salud) | Sí | CONFIRMADO |
| Notificación de brechas | A la SPDP y ARCOTEL: 5 días término (Art. 43). Al titular: 3 días término (Art. 46). Contenido mínimo: RGLOPDP Art. 26 | Sí | CONFIRMADO |
| Registro Nacional de Protección de Datos | Reportar cada base de datos en **10 días término** desde el inicio del tratamiento (RGLOPDP Art. 86; LOPDP Art. 51) | Sí. No verifiqué si la plataforma ya está operativa | Texto CONFIRMADO · operación DUDOSA |
| Cifrado en reposo en Supabase | AES-256 en reposo y TLS en tránsito (página de seguridad de Supabase). Lo de llaves en HSM FIPS 140-2 y TLS 1.2+ **no aparece** en esa página y el DPA no se revisó | — | AES-256 y TLS: CONFIRMADO (dicho por el proveedor) · HSM/FIPS y versión de TLS: DUDOSO |
| Antivirus | Supabase **no trae** escaneo de malware (no aparece en su documentación) | Recomendado | PROBABLE |

---

## 7. Derechos del trabajador y sus límites

| Derecho | Plazo | Límite durante la relación laboral | Estado |
|---|---|---|---|
| Acceso (Art. 13): gratuito, sin justificar | 15 días | Que no sea abusivo | CONFIRMADO |
| Rectificación y actualización (Art. 14) | 15 días; avisar también a los destinatarios | El trabajador presenta los justificativos | CONFIRMADO |
| Eliminación (Art. 15) | 15 días, gratuito, borrado definitivo y seguro | **No procede** si el dato es necesario por obligación legal o contractual (Art. 18.2), por orden de autoridad (18.3), para defender reclamos (18.4) o si hay actuaciones en curso (18.6). Sí procede para lo basado en consentimiento (foto, bolsa de talento) y para lo que ya cumplió su fin | CONFIRMADO |
| Oposición (Art. 16) | 15 días | No aplica a lo que ordena la ley | CONFIRMADO |
| Portabilidad (Art. 17) | — | **Sí procede** cuando el tratamiento es necesario “en el ámbito del derecho laboral y seguridad social” (17.4): hay que poder exportar en formato estructurado. Ojo: el Art. 18 incluye la portabilidad entre los derechos que no proceden si el dato es necesario por obligación legal o contractual, así que el alcance es discutible; exportar igual es lo prudente | Texto CONFIRMADO · alcance DUDOSO |
| Suspensión (Art. 19) | — | Mientras se verifica una impugnación de exactitud | CONFIRMADO |
| No ser objeto de decisiones automatizadas (Art. 20) | — | Importa si se usa IA para filtrar CV. La Res. SPDP 2026-0009-R sobre IA **no se pudo verificar** | Art. 20: CONFIRMADO · Res. 2026-0009-R: DUDOSO |
| Procedimiento | Pedir aclaración en 5 días término; el titular tiene 10 días para responder (RGLOPDP Art. 14). **Registrar todas las solicitudes** (Art. 15). Si no hay respuesta, reclamo ante la SPDP (Art. 16) | — | CONFIRMADO |
| Cómputo de los “15 días” | La LOPDP dice “plazo”. Lo conservador es contarlos como **días calendario** | — | DUDOSO |

---

## 8. Diseño del sistema (Next.js + Supabase)

| Componente | Decisión concreta | Por qué |
|---|---|---|
| Bucket | `employee-docs` **privado** (`public=false`), con `fileSizeLimit` de 10 MB y `allowedMimeTypes`: `application/pdf`, `image/jpeg`, `image/png` | Un bucket público se salta el RLS en las lecturas (documentación de Supabase) |
| Rutas | `{tenant_id}/{employee_id}/{doc_type}/{uuid}.{ext}`, **sin nombre ni cédula** en la ruta | Minimización. La AM 5216 tiene la misma idea: el asunto no lleva datos de identificación |
| Políticas de storage | **Ninguna** política SELECT para `authenticated` sobre este bucket. La lectura solo pasa por el servidor | Así cada acceso se puede registrar |
| Descarga | Una RPC `SECURITY DEFINER` (con `search_path` fijo, `revoke` de public, anon y authenticated, y `grant` solo donde haga falta) comprueba el rol (dueño o RR. HH. del tenant), pide un **motivo** e inserta en el log. Después el route handler llama a `createSignedUrl(path, 60)` | URL firmada de corta duración y trazabilidad |
| Subida | La RPC registra los metadatos con estado `pending_scan` y entrega una URL de subida firmada. El archivo no se puede descargar hasta quedar `clean` | Antivirus antes de liberar |
| Validación | Tipo MIME **y magic bytes** en el servidor, tamaño, rechazo de PDF con JavaScript o adjuntos, EXIF eliminado de las imágenes, SHA-256 guardado | Integridad y malware |
| Antivirus | Servicio externo (ClamAV en un host o contenedor aparte, o una API). Un webhook o Edge Function cambia el estado a `clean` o `infected` y el archivo infectado va a cuarentena | Supabase no lo ofrece y ClamAV necesita 3-4 GB de RAM |
| Tabla `employee_documents` | RLS por `tenant_id`. Columnas: `doc_type` (enum), `sensitivity` (`personal`/`special`), `legal_basis` (enum: `labor_obligation`, `contract`, `consent`, `legitimate_interest`), `retention_until`, `legal_hold`, `status`, `sha256`, `uploaded_by` | Para el RAT y la retención |
| Tabla `document_access_log` | **Solo inserción**: sin políticas de UPDATE ni DELETE y revocadas para todos. Columnas: `doc_id`, `actor`, `action` (`view`/`download`/`upload`/`delete`/`export`), `reason`, `ts`. Se conserva **5 años** | Responsabilidad proactiva |
| Cifrado | **Fase 1:** el cifrado en reposo de Supabase, más acceso por RPC y log. **Fase 2:** cifrado en la aplicación (sobre por tenant, con la llave en Supabase Vault) para `special` | La guía de responsabilidad compartida de Supabase sugiere cifrar en la aplicación los datos de salud. pgsodium está por descontinuarse |
| Certificados médicos | Se guardan **fecha de inicio y fin, días, validado por el IESS (sí/no) y el estado de la justificación**. **Nunca el diagnóstico ni el CIE-10 en columnas.** El archivo es opcional y solo lo ven dueño y RR. HH. Los supervisores solo ven “ausencia justificada” | LOPDP 10 e, 31.2; Constitución 66.11 |
| Discapacidad | Se guardan `has_disability_30plus`, el %, la fecha de verificación y quién verificó, para la cuota y la deducción. La imagen es opcional | Minimización |
| Cédula | Se guarda el número, validado con módulo 10. **Sin imagen por defecto y nunca el código dactilar** | Criterio de la SPDP |
| Formulario de CV | Sin foto, edad o fecha de nacimiento, estado civil, religión, salud ni antecedentes. Aviso de privacidad. Casilla **aparte y no marcada** para la bolsa de talento (12 meses) | CT 42.1, MDT-2025-102 |
| Job de retención | `pg_cron` diario: lo que tenga `retention_until < now()` y no tenga `legal_hold` se borra del storage (Edge Function con service role), la fila pasa a `deleted` y se escribe en el log. CV de candidatos: vacante cerrada + 90 días | LOPDP 10 i; RGLOPDP 9, 11 |
| Derechos del titular | Tabla `data_subject_requests` con el vencimiento calculado (15 días) y una exportación en JSON + archivos (acceso y portabilidad) | LOPDP 13, 17; RGLOPDP 15 |
| Multi-tenant | La plataforma (el encargado) **no ve el contenido por defecto**. Un acceso de emergencia (break-glass) requiere autorización del tenant y queda en el log | Encargado: solo bajo instrucciones (RGLOPDP 41, 43) |
| Brechas | Runbook: detectar → contener → avisar al tenant en ≤2 días término → el tenant avisa a la SPDP y ARCOTEL en 5 días término y a los titulares en 3 días término | LOPDP 43, 46 |

---

## 9. Reglas (para llevar a `docs/`)

- **R1.** Todo documento lleva `doc_type`, `sensitivity`, `legal_basis` y `retention_until`
  desde que se sube. Sin ellos no se acepta.
- **R2.** Salud y discapacidad tienen como base `labor_obligation` (LOPDP 26 b), **no el
  consentimiento**. El consentimiento queda para lo opcional.
- **R3.** No se guardan diagnósticos ni códigos CIE-10 en columnas. Del certificado médico
  se guardan solo fechas, días y la validación del IESS.
- **R4.** El bucket es privado. No hay políticas SELECT directas para el cliente. Toda
  lectura pasa por una RPC con control de rol, motivo y log, y una URL firmada de 60 s.
- **R5.** Solo `owner` y `hr` del mismo `tenant_id` ven documentos `special`. Ningún otro
  rol ve los archivos, ni siquiera en el panel.
- **R6.** El log de accesos es de solo inserción y se guarda 5 años.
- **R7.** Se aceptan PDF, JPEG y PNG de hasta 10 MB, verificando magic bytes. Las imágenes
  van sin EXIF.
- **R8.** Nada se puede descargar hasta que el antivirus lo marque `clean`.
- **R9.** Nunca se guarda el código dactilar. La imagen de la cédula no se pide por defecto.
- **R10.** El formulario de CV no pide foto, edad, estado civil, religión, salud ni
  antecedentes.
- **R11.** CV de candidatos: se borran con la vacante cerrada + 90 días. Para la bolsa de
  talento: consentimiento aparte y 12 meses como máximo.
- **R12.** Expediente laboral: terminación + 5 años. Nómina e IESS: ejercicio fiscal +
  7 años. Archivos médicos y de discapacidad: relación + 3 años.
- **R13.** Si hay `legal_hold`, se suspende todo borrado.
- **R14.** El job de retención corre a diario y deja constancia en el log.
- **R15.** Las solicitudes de derechos se registran y se responden en 15 días calendario,
  con exportación estructurada.
- **R16.** Antes de activar el módulo en producción: RAT, EIPD (presentable a la SPDP) y
  política de privacidad para trabajadores.
- **R17.** Quien accede a documentos firma un acuerdo de confidencialidad que sigue vigente
  al terminar la relación.
- **R18.** El SaaS firma un contrato de encargo con cada restaurante y lista ahí a sus
  subencargados (Supabase y el antivirus).
- **R19.** El runbook de brechas tiene plazos de 2, 3 y 5 días término (hábiles) y responsables con nombre.
- **R20.** Fase 2: cifrado en la aplicación para `special`, con la llave por tenant en Vault.

---

## 10. Preguntas abiertas (para abogado o consulta formal a la SPDP)

1. ¿Un restaurante que guarda certificados médicos y datos de discapacidad de su personal
   está en la calificación directa del Art. 14.1 de la Res. 2026-0005-R? ¿Debe designar un
   DPD? Se puede consultar por escrito a la SPDP (RGLOPDP Arts. 31 y 53; la decisión obliga
   a quien consulta).
2. ¿Cómo se resuelve la inconsistencia de la fórmula MTGE con el ejemplo del Art. 11.2?
3. ¿El SaaS, como encargado y prestador de TI, debe tener su propio DPD desde el primer
   cliente externo?
4. ¿Qué dice la norma técnica de vulneraciones (Res. 2026-0040-R)? Solo verifiqué su título.
5. ¿El Registro Nacional de Protección de Datos ya recibe inscripciones?
6. ¿Sigue vigente el registro de contratos en 15 días del MDT-2023-140 frente al texto
   codificado del CT Art. 20?
7. ¿Cuál es el plazo de prescripción de las obligaciones con el IESS? No lo encontré
   (DUDOSO); podría justificar guardar los avisos más tiempo.

---

## 11. Fuentes (todas consultadas el 2026-10-09)

- LOPDP, texto íntegro: https://usgn.espe.edu.ec/wp-content/uploads/2025/06/LEY-ORGANICA-DE-PROTECCION-DE-DATOS-PERSONALES.pdf · RO 459: https://faolex.fao.org/docs/pdf/ecu213345.pdf
- RGLOPDP (DE 904): https://www.gob.ec/sites/default/files/regulations/2025-01/02%20Reglamento%20General%20a%20la%20Ley%20Org%C3%A1nica%20de%20Protecci%C3%B3n%20de%20Datos%20Personales_0.pdf · ficha: https://www.gob.ec/regulaciones/reglamento-general-ley-organica-proteccion-datos-personales-0
- Res. SPDP-SPD-2026-0005-R (gran escala): https://www.fielweb.com/App_Themes/InformacionInteres/Tratamiento%20a%20gran%20escala.pdf · RO 231: https://www.lexis.com.ec/noticias/registro-oficial-del-dia-la-superintendencia-de-proteccion-de-datos-personales-regula-el-tratamiento-de-informacion-a-gran-escala-en-ecuador · lectura de AVL: https://avl.com.ec/nueva-resolucion-de-la-spdp-redefine-el-tratamiento-de-datos-personales-a-gran-escala/
- Índice de resoluciones de la SPDP: https://spdp.gob.ec/resoluciones2/
- Guía de riesgos y EIPD v2: https://spdp.gob.ec/wp-content/uploads/2026/03/ggrispdp2026v2.pdf
- Reglamento del DPD (2025-0028-R): https://nmslaw.com.ec/blog/2025/08/04/reglamento-delegado-proteccion-datos-personales-ecuador/ · https://www.pbplaw.com/publicaciones/reglamento-del-delegado-de-proteccion-de-datos-personales-en-ecuador/ · RO 105: https://www.lexis.com.ec/noticias/registro-oficial-del-dia-reglamento-del-delegado-de-proteccion-de-datos-personales
- DPD de prestadores de TI (Oficio SPDP-IRD-2026-0283-O): https://nmslaw.com.ec/blog/2026/07/05/spdp-prestadores-servicios-ti-designar-dpd-ecuador/
- Transferencias (2026-0004-R): https://nmslaw.com.ec/blog/2026/02/02/spdp-transferencias-comunicaciones-datos-personales-ecuador-internacionales/ · https://allende.com/en/privacy-and-cybersecurity/ecuador-adopts-new-rules-to-regulate-cross-border-data-transfers-and-large-scale-processing-of-personal-data-02-11-2026/
- Seudonimización y eliminación (2025-0030-R): https://nmslaw.com.ec/blog/2025/08/12/spdp-reglamento-datos-personales-ecuador/
- Cláusulas en contratos (2025-0006-R): https://www.primicias.ec/uploads/files/2025/05/03/06.01.01-SPDP-SPD-2025-0006-R-clausulas-para-contratos-en-Ecuador-signed.pdf
- Código dactilar como dato sensible (SPDP): https://nmslaw.com.ec/blog/2025/02/17/spdp-absuelve-consultas-proteccion-datos-ecuador/
- Consentimiento laboral y biometría (SPDP): https://www.expreso.ec/actualidad/economia/superintendencia-desaconseja-datos-biometricos-empresas-ecuador-235689.html
- Código del Trabajo (reforma 2026-04-09): https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf
- MDT-2023-140: https://www.trabajo.gob.ec/wp-content/uploads/2024/01/MDT-2023-140-AM-Obligaciones-empleador-y-procedimientos-de-inspeccion-14-11-23-signed.pdf
- Preguntas frecuentes de SST del MDT (nov-2025): https://www.trabajo.gob.ec/wp-content/uploads/2025/11/Preguntas-Frecuentes_Nov2025.pdf
- MDT-2025-102: https://ec.andersen.com/wp-content/uploads/2025/09/TIPS-34-Norma-para-la-prevencion-y-atencion-de-casos-de-discriminacion-violencia-y-acoso-laboral-en-el-sector-privado-5.pdf
- Sustitutos (MDT-2025-105): https://nmslaw.com.ec/blog/2025/09/01/certificacion-sustitutos-directos-discapacidad-ecuador/
- Validación de certificados médicos en el IESS: https://www.gob.ec/iess/tramites/solicitud-validacion-certificados-medicos-afiliados-relacion-dependencia
- Cédula en lugar del carné: https://www.consejodiscapacidades.gob.ec/la-cedula-reemplazara-al-carne-como-documento-habilitante-para-identificar-la-discapacidad/ · https://www.primicias.ec/sociedad/carne-discapacidad-caduca-ecuador-fecha-cedula-identidad-86393/
- Deducción del 150 % (LOD Art. 49): https://derechoecuador.com/contratacion-de-personas-con-discapacidad/
- SISAT (AM MSP 00004-2026): https://avl.com.ec/nuevo-reglamento-de-los-servicios-integrales-de-salud-en-el-trabajo/
- AM MSP 5216: https://www.salud.gob.ec/wp-content/uploads/2016/09/AM-5216-A-Confidencialidad.pdf
- SRI, 7 años para comprobantes: https://primicias.ec/noticias/economia/facturacion-electronica-sri-comprobantes-iva
- AEPD, relaciones laborales (referencia comparada): https://www.aepd.es/guias/la-proteccion-de-datos-en-las-relaciones-laborales.pdf
- Supabase: https://supabase.com/docs/guides/storage/buckets/fundamentals · https://supabase.com/docs/guides/storage/buckets/creating-buckets · https://supabase.com/security · https://supabase.com/docs/guides/deployment/shared-responsibility-model · https://supabase.com/docs/guides/database/extensions/pgsodium
- Patrón de antivirus con ClamAV: https://docs.cloud.google.com/architecture/automate-malware-scanning-for-documents-uploaded-to-cloud-storage

---

## 12. Verificación (revisión adversarial, 2026-10-09)

Método: se descargaron y leyeron los textos íntegros de la LOPDP (Ediciones Legales, "No
reformado"), el RGLOPDP (Lexis, DE 904, R.O. Supl. 435 del 13-nov-2023), la Res.
SPDP-SPD-2026-0005-R (PDF firmado el 2-feb-2026), el Código del Trabajo (Lexis, última
reforma 2026-04-09), el AM MDT-2023-140, la LRTI y el RLRTI del SRI, y la Guía de riesgos v2
de la SPDP. Las 39 URL citadas respondieron HTTP 200 el 2026-10-09. Lo que solo tiene prensa o
estudios jurídicos como fuente sigue PROBABLE.

### 12.1 Confirmado contra el texto primario

| Afirmación | Fuente leída | Resultado |
|---|---|---|
| Categorías especiales: sensibles, NNA, salud y discapacidad | LOPDP Art. 25 a) a d) | CONFIRMADO |
| Excepción laboral para datos sensibles | LOPDP Art. 26 b) | CONFIRMADO |
| Bases legítimas: obligación legal (7.2) y contrato o precontrato (7.5) | LOPDP Art. 7 | CONFIRMADO |
| Salud incluye "enfermedad, discapacidad… historial médico" | RGLOPDP Art. 4.2 | CONFIRMADO |
| Confidencialidad que sigue tras la relación; salud seudonimizada "siempre que sea posible" | LOPDP Arts. 30 y 31.2 | CONFIRMADO |
| Derechos con 15 días (acceso, rectificación, eliminación, oposición); excepciones 18.2, 18.3, 18.4 y 18.6; portabilidad laboral 17.4 | LOPDP Arts. 13 a 18 | CONFIRMADO |
| Aclaración en 5 días término y respuesta del titular en 10; registro de solicitudes; reclamo | RGLOPDP Arts. 14 a 16 | CONFIRMADO |
| Plazos de conservación: no los fija aún la SPDP; deben constar en el fichero; excepciones laboral y de reclamaciones | LOPDP Art. 10 i; RGLOPDP Arts. 8 a 11 | CONFIRMADO |
| EIPD obligatoria y previa en gran escala de categorías especiales; consulta con respuesta en 5 días término; EIPD presentada a la SPDP | LOPDP Art. 42 b); RGLOPDP Arts. 31 y 32 | CONFIRMADO |
| EIPD recomendada "por defecto en cualquier tratamiento" | Guía de riesgos y EIPD v2, SPDP | CONFIRMADO |
| DPD en gran escala de categorías especiales; requisitos (título de tercer nivel, 5 años); impedimentos; contratación externa; la respuesta a una consulta sobre el DPD obliga | LOPDP Art. 48.3; RGLOPDP Arts. 49, 53, 55 y 56 | CONFIRMADO |
| RAT con ≥ 100 trabajadores, o con menos si hay categorías especiales | RGLOPDP Arts. 38 y 39 | CONFIRMADO |
| Brechas: 5 días término a SPDP y ARCOTEL; encargado → responsable en 2 días término; titular en 3 días término; contenido mínimo | LOPDP Arts. 43 y 46; RGLOPDP Art. 26 | CONFIRMADO (el "término" del titular se agregó) |
| Contrato de encargo, subencargados, devolución o eliminación al terminar | RGLOPDP Arts. 41, 45 y 46 | CONFIRMADO |
| Registro Nacional en 10 días término | RGLOPDP Art. 86; LOPDP Art. 51 | CONFIRMADO (texto) |
| Privacidad desde el diseño; datos no accesibles "a un número indefinido de personas" | LOPDP Art. 39; RGLOPDP Arts. 59 y 60 | CONFIRMADO |
| Infracciones 67.2, 68.4, 68.5, 68.9 y 68.12; multas del 0,1-0,7 % y del 0,7-1 % del volumen de negocio | LOPDP Arts. 67, 68, 71 y 72 | CONFIRMADO |
| Régimen sancionatorio a los 2 años de la publicación | LOPDP Disp. Transitoria Primera | CONFIRMADO |
| MTGE: puntajes de las 6 variables, umbral 6, efectos (Art. 12), calificación directa 14.1, auditoría cada 12 meses, informes guardados 5 años, RAT actualizado una vez al año, 90 días de transición | Res. 2026-0005-R Arts. 3, 6, 8 a 12, 14, 17 y 18; Disp. Transitoria | CONFIRMADO |
| Art. 42.1 del CT (selección por competencias; expediente después de contratar) | CT Art. 42.1, agregado por R.O. 234-S, 20-ene-2023 | CONFIRMADO |
| 50 % por enfermedad no profesional con certificado; cuota del 4 %; registro de trabajadores; certificado de trabajo | CT Art. 42 nums. 19, 33, 7 y 14 | CONFIRMADO |
| Prohibido despedir por enfermedad no profesional de hasta 1 año | CT Arts. 174 num. 1 y 175 | CONFIRMADO |
| "No se registrarán los contratos… en el Ministerio" frente a "registrarse hasta en un término de quince (15) días" | CT Art. 20 frente a MDT-2023-140 Art. 6 | Las dos citas CONFIRMADAS; cuál prevalece sigue DUDOSO |
| Prescripción laboral de 3 años y tope de 5 desde que la obligación es exigible | CT Arts. 635 y 637 | CONFIRMADO |
| MDT-2023-140: plataforma, repositorio digital con igual valor, 15 días término, finiquito en 30 días, multa leve por el num. 7 de 1 SBU (1-9 trabajadores) y 4,17 SBU (10-25) | AM MDT-2023-140 Arts. 3, 4, 6, 7, 19 y 35 | CONFIRMADO |
| Certificado médico validado por el IESS: diagnóstico y código CIE-10; validación hasta 8 días después del reposo | gob.ec, trámite del IESS (actualizado 2025-12-22) | CONFIRMADO |
| Pruebas toxicológicas con consentimiento firmado y en el reglamento interno | MDT, Preguntas frecuentes (nov-2025) | CONFIRMADO |
| Deducción adicional del 150 % por trabajadores con discapacidad | LRTI art. 10 num. 9 | CONFIRMADO |
| Soportes tributarios: 7 años | RLRTI arts. 37 y 38 | CONFIRMADO |
| Bucket público: se salta el control de acceso al leer; pgsodium por descontinuarse (usar Vault); AES-256 y TLS | Documentación y página de seguridad de Supabase | CONFIRMADO (dicho por el proveedor) |

### 12.2 Corregido en el texto

| Afirmación | Antes | Después |
|---|---|---|
| Aviso al titular por brecha | "3 días" | "3 días **término**" (LOPDP Art. 46), en el resumen, la tabla 6, el diseño y R19 |
| Citas del CT | "Art. 42.19", "42.33", "42.7", "42.14" | "Art. 42 num. 19 / 33 / 7 / 14". El "Art. 42.1" sí es un artículo aparte (innumerado de 2023) y ahora se aclara |
| Pago del 50 % por enfermedad | Siempre que haya certificado | Solo cuando el trabajador **no tiene derecho a la prestación del IESS** (Art. 42 num. 19) |
| Validación del certificado en el IESS | "reposos de más de 3 días, para el pago y el subsidio" | Certificados de **1 a 30 días** de reposo, para justificar la ausencia y, si corresponde, la prestación; 8 días en la modalidad parcialmente en línea |
| 150 % por discapacidad | PROBABLE (LOD Art. 49) | CONFIRMADO en LRTI art. 10 num. 9; la condición "fuera de la cuota" (LOD 49) sigue PROBABLE |
| Discapacidad en la cédula | Cédula con anotación como documento único | Se agrega la Sentencia CC 4-23-IN/26 (sep-2026): la persona puede pedir que no se vea (PROBABLE, vía NMS) |
| Base del Art. 26 b para discapacidad | CONFIRMADO sin matices | PROBABLE: el Art. 26 rige los "datos sensibles" y la discapacidad entra como dato de salud (RGLOPDP 4.2) |
| 7 años para nómina | "Reglamento de Comprobantes Art. 41, según prensa" | RLRTI arts. 37 y 38 (primario). Código Tributario Art. 55: 5 años, o 7 si no se declaró |
| RAT | Solo por el Art. 39.3 | Arts. 38 y 39 nums. 1 a 3: la nómina "no es ocasional", así que aplica aun sin salud |
| "Prolongada" en el MTGE | "más de 3 años" | "desde 3 años" (Art. 3.11) |
| Inconsistencia del Art. 11.2 | "no cuadra con la aritmética" | El ejemplo solo se cumple para tratamientos puntuales (5,5 puntos); con frecuencia periódica ya da 6. Es ambigüedad, no contradicción total |
| Impedimentos del DPD | "socios, administradores ni sus parientes" | Texto exacto del Art. 56; se suma el Programa Profesionalizante desde 2029 (PROBABLE) |
| Excepción de borrado (RGLOPDP 11) | "razones laborales" | "razones de interés público en materia laboral" |
| Cifrado de Supabase | HSM FIPS 140-2 y TLS 1.2+, PROBABLE | AES-256 y TLS CONFIRMADO; HSM/FIPS y versión de TLS no aparecen en la página de seguridad: DUDOSO |
| Portabilidad | "Sí procede", CONFIRMADO | El Art. 18 también la exceptúa por obligación legal: alcance DUDOSO |
| Res. SPDP 2026-0009-R (IA) | CONFIRMADO / PROBABLE | DUDOSO: no se encontró |

### 12.3 Sigue PROBABLE o DUDOSO

| Afirmación | Estado | Motivo |
|---|---|---|
| Res. 2025-0028-R: fecha 30-jul-2025, RO 105 del 19-ago-2025, Art. 10 num. 13 (prestadores de TI) y Oficio SPDP-IRD-2026-0283-O | PROBABLE | NMS (4-ago-2025 y 5-jul-2026); no se vio la resolución |
| Res. 2025-0030-R: devolución o borrado en 5 días al terminar el encargo | PROBABLE | NMS (12-ago-2025) |
| MDT-2025-105: registro de sustitutos en el SUT en 30 días | PROBABLE | NMS (1-sep-2025); R.O. 110, 3.er Supl., 26-ago-2025 |
| Código dactilar como dato biométrico sensible | PROBABLE | NMS resume el Oficio SPDP-IGRPD-2024-008-O-C, que trata nombramientos de la Supercias y no empleo |
| SISAT (AM MSP 00004-2026, R.O. 304 2.º Supl., 12-jun-2026): en las inspecciones solo se pide el Certificado de Salud en el Trabajo | PROBABLE | AVL; no se vio el acuerdo |
| Carné de discapacidad sin validez desde el 1-ene-2025 | PROBABLE | Primicias (27-dic-2024) y CONADIS |
| Fecha de RO de la Res. 2026-0005-R (25-feb-2026), Guía v2 en RO 254 y Res. 2026-0004-R | PROBABLE | Lexis y estudios jurídicos |
| Constitución Art. 66.11 (salud solo "por necesidades de atención médica") | PROBABLE | No se leyó el texto oficial en esta revisión |
| Res. 2026-0040-R (vulneraciones): contenido | DUDOSO | Solo se vio el título |
| Plazo para borrar CV de candidatos (90 días; bolsa de 12 meses) | DUDOSO | No hay norma ecuatoriana; es una propuesta |
| Contar los "15 días" de la LOPDP como calendario | DUDOSO | La ley dice "plazo"; la regla conservadora sigue siendo la propuesta |
| Si el restaurante cae en la calificación directa del Art. 14.1 | DUDOSO | El texto incluye "otras categorías especiales", pero el RGLOPDP Art. 4.7 piensa la gran escala como "elevado número de titulares" y "amplia diversidad geográfica". Hay que consultar a la SPDP (RGLOPDP Arts. 31 y 53) |
