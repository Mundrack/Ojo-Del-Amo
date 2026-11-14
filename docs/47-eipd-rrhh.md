# 47 · Evaluación de impacto (EIPD): los datos del personal (RRHH y nómina)

> **Borrador (B11, 2026-10-25).** Lo escribió el desarrollador para que el
> dueño, el contador y la persona experta en LOPDP lo revisen **antes de
> cargar datos reales del personal**. El módulo de RRHH nace apagado
> (Configuración → Módulos) y hoy no tiene datos reales. Sigue el método de
> riesgos de `docs/30` §3 y la forma de la EIPD breve de `docs/31`. Lo legal
> sale de la investigación de `docs/25` (con su estado: CONFIRMADO,
> PROBABLE o DUDOSO); nada de aquí reemplaza la opinión del abogado.

## 1. Qué se evalúa

El tratamiento de los datos de quienes trabajan en el restaurante, desde la
contratación hasta 7 años después de la salida (G09 a G14).

| Tratamiento | Datos | Base legal | Para qué |
| --- | --- | --- | --- |
| **Ficha y contrato** (`employees`, `employee_branch_history`) | Nombres, cédula o pasaporte, nacimiento, contacto, dirección, cargo, sucursal, fechas de ingreso y salida | Relación laboral y obligaciones legales del empleador (Código del Trabajo, IESS) | Contratar, registrar en el IESS y el ministerio, cumplir la relación |
| **Datos sensibles** (`employee_sensitive`) | Discapacidad y su porcentaje, sustituto, enfermedad catastrófica, récord policial (solo «verificado sí/no»), cuenta bancaria | Obligaciones legales (beneficios por discapacidad, pago del sueldo); categoría especial en salud | Aplicar los beneficios de ley y pagar |
| **Cargas familiares** (`employee_dependents`) | Nombres, parentesco, nacimiento y discapacidad de las cargas | Obligación legal (utilidades por cargas, gastos personales del impuesto a la renta) | Calcular utilidades y el impuesto |
| **Asistencia y horarios** (`work_shifts`, `time_entries`, `employee_leaves`) | Turnos, marcaciones, permisos y licencias (con su nota) | Relación laboral (jornada, horas extra, recargos) | Pagar bien las horas y los permisos |
| **Nómina y salidas** (`payroll_*`, `employee_terminations`, `profit_sharing_*`, `employee_tax_years`) | Sueldos, descuentos, aportes, impuesto a la renta, liquidaciones, utilidades, con una foto de los datos de la persona en cada rol cerrado | Obligaciones legales (IESS, SRI, ministerio) | Pagar, declarar y conservar la prueba |
| **Documentos** (`employee_documents`, bucket privado) | Contrato, aviso de entrada, certificados médicos y otros que suba RRHH | Relación laboral y obligación de custodia (MDT-2023-140) | Guardar el expediente |
| **Pedidos de corrección o copia** (`employee_requests`) | Lo que pide la persona y la respuesta | Derechos del titular (LOPDP) | Responder en plazo |
| **Cuenta del panel** (`staff_members`, Auth) | Nombre, cédula, correo, teléfono | Relación laboral (acceso al trabajo) | Entrar al panel con su rol |

**Fuera del producto:** la biometría (huella o rostro) para la asistencia
(exige alternativa, EIPD propia y cuenta como gran escala; `docs/25`), la IA
sobre datos del personal y cualquier envío a terceros que no sean los
portales del Estado, que siempre los usa una persona.

## 2. Riesgos identificados

| # | Riesgo | Probabilidad | Impacto | Medida |
| --- | --- | --- | --- | --- |
| R1 | Alguien del personal lee datos de salud, la cuenta bancaria o la nómina de otra persona sin necesidad | Media | Alto | Permisos separados (`hr.view`, `hr.manage`, `hr.sensitive`, `payroll.review`, `payroll.approve`); lo sensible en una tabla aparte que se lee solo con `hr.sensitive`, con un motivo y su huella en la bitácora (`read_employee_sensitive`); Contabilidad ve de la ficha solo lo de la nómina (F-156); RLS por sucursal (F-158) |
| R2 | Una persona con acceso no firmó el acuerdo de confidencialidad (infracción grave, art. 47.10) | Media | Alto | RRHH no abre nada sin el acuerdo firmado (`confidentiality_required`, G09) |
| R3 | Conservar datos más de lo necesario | Alta sin medida | Medio | Plazos como parámetros legales: salud 3 años desde la salida, ficha 5, nómina 7, candidatos 90 días; lo vencido se anonimiza, no se borra (`hr_anonymize_expired`, cada mes), también la cuenta del panel (F-179); un documento con juicio pendiente se retiene (`legal_hold`) |
| R4 | Un error de cálculo de la nómina o de la liquidación afecta los derechos de la persona | Media | Alto | Ningún valor legal fijo en el código (G07, con vigencia y fuente); dos personas revisan y aprueban (`payroll.review` y `payroll.approve`, separación de funciones); avisos y bloqueos antes de cerrar; la revisión a detalle de los cálculos pedida por el dueño (después del plan de cierre) |
| R5 | La cédula o la cuenta bancaria se leen en claro en un respaldo o una consulta directa | Baja | Alto | Respaldos cifrados con la llave del dueño: el nocturno (R38) y, desde el 28-oct-2026, el de antes de cada publicación (`docs/08`). El cifrado protege las copias que salen de la laptop (los artefactos de GitHub); las de la laptop están tan protegidas como su disco y nada más, porque la llave privada sigue en un archivo de su escritorio hasta que el dueño la guarde fuera (`docs/30`, A.7.10), y una corrida cortada puede dejar volcados en claro hasta la corrida siguiente. Los de antes de publicar anteriores a esa fecha siguen en claro en la laptop hasta que el dueño autorice borrarlos; de la cuenta bancaria la nómina usa solo los 4 últimos dígitos; el cifrado de la cédula en la base es DR40 (espera la decisión, `docs/10`) |
| R6 | Un certificado médico o un documento sale del bucket | Baja | Alto | Bucket privado sin policies: solo la Edge Function, después de que la base valide permiso y motivo, con URL de 60 segundos; tipo real por sus primeros bytes y metadatos de las fotos fuera (G10) |
| R7 | Incidente sin aviso a tiempo (5 días término a la SPDP, 3 a los afectados; `docs/25`) | Baja | Alto | Bitácora de lecturas y cambios; el procedimiento de incidentes de `docs/30` §7 |
| R8 | Datos en servidores fuera del país (Supabase en Estados Unidos, `us-east-1`, desde D122; antes en Canadá; Vercel) sin informarlo | Media | Medio | Transferencia internacional en la política y en el contrato de encargo (pendiente, §4); proveedores con certificaciones (heredado, `docs/30` §6) |

## 3. Medidas por diseño (resumen)

- **Minimización:** del récord policial solo «verificado sí/no»; de la cuenta
  bancaria, en la nómina, los 4 últimos dígitos; nada de biometría; las cargas
  solo con lo que pide la ley (nacimiento y discapacidad para las utilidades y
  el impuesto).
- **Separación:** lo sensible en su tabla (`employee_sensitive`) y su permiso
  (`hr.sensitive`); los documentos en su bucket; RRHH revisa y Contabilidad
  aprueba (dos personas, `docs/25` §3.4).
- **Huella:** cada lectura de lo sensible y cada apertura de un documento pide
  motivo y queda en la bitácora; la bitácora dura 5 años.
- **Plazos:** los de §2 R3, como parámetros legales con vigencia y fuente;
  la anonimización deja montos y fechas (la prueba de lo pagado) y quita a la
  persona.
- **Derechos:** la persona pide corrección o copia desde el panel
  (`employee_requests`) y RRHH responde en plazo.
- **Seguridad de la plataforma:** la de `docs/30` (RLS, funciones con
  `search_path` fijo y sin privilegios de más, reautenticación fuerte para lo
  crítico, respaldo cifrado).

## 4. Lo que falta decidir (dueño, contador y revisión LOPDP)

- Aprobar este documento antes de cargar datos reales del personal.
- Si el tratamiento es «gran escala» de categorías especiales: con la fórmula
  vigente, un expediente con datos de salud suma 7 a 10 puntos (umbral 6), así
  que lo **PROBABLE** es que aplique (`docs/25` §5.1). Si aplica: presentar la
  EIPD a la SPDP y designar un delegado de protección de datos (LOPDP arts. 42
  y 48; pregunta 24 de `docs/25`).
- El registro de actividades de tratamiento (RAT), obligatorio aunque haya
  menos de 100 trabajadores (Reglamento LOPDP arts. 38 y 39), actualizado cada
  año.
- El contrato de encargo con quien opera la plataforma y la lista de
  sub-encargados (Supabase, Vercel, GitHub; pregunta 23).
- DR40: cifrar la cédula en la base (espera la respuesta del dueño).
- Que los acuerdos de confidencialidad firmados se guarden en el expediente.

## 5. Cuándo se revisa

Cada año, o antes si cambia un tratamiento (un dato nuevo, un proveedor, la
biometría) o la norma (las resoluciones de la SPDP de 2026). La revisión queda
en `docs/41` si encuentra una falla y en este archivo si cambia el análisis.
