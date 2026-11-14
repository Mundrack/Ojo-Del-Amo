# Protección de datos para Gerencia (Empleados, Clientes) y RRHH: LOPDP Ecuador aplicada

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal ni contable. Resumen y diseño en `docs/25`.

Investigación del 2026-10-09. No es asesoría legal; antes de producción conviene que lo revise un abogado.

**Leyenda.** CONFIRMADO = lo leí en el texto de la norma (copia oficial o compilación de Lexis o Ediciones Legales).
PROBABLE = viene de fuente secundaria seria, o la norma está firmada pero no verifiqué su publicación en el Registro Oficial.
DUDOSO = no encontré fuente, las fuentes chocan o es mi interpretación.

---

## 0. Lo esencial en 10 líneas

1. Cada restaurante cliente del sistema (tenant) es el **responsable** de los datos. Quien opera la plataforma es el **encargado**: hace falta un contrato de encargo, borrar o devolver los datos en 5 días al terminar y avisar de incidentes en 2 días.
2. Los datos de empleados se tratan **sin consentimiento**, por contrato y obligación legal (LOPDP Art. 7.2 y 7.5). Los datos de salud del empleado se tratan por la base laboral del Art. 26.b.
3. El Código del Trabajo **obliga** a llevar un registro de trabajadores (Art. 42.7). Las acciones laborales prescriben en 3 años desde la salida y en 5 como máximo (Arts. 635 y 637).
4. Entregar datos a autoridades **no requiere consentimiento** (LOPDP Art. 36.3 y Art. 7.2 y 7.3), pero debe haber un requerimiento con competencia legal y se entrega solo lo pedido (Art. 11: legalidad, proporcionalidad y necesidad).
5. "Guardarlo por si alguna autoridad lo pide" **no es una finalidad válida por sí sola** para acumular perfiles de clientes. Se entrega lo que se tiene legítimamente; no se construyen expedientes de antemano.
6. La política de privacidad debe decir que puede haber comunicaciones a autoridades (Art. 12.10) y fijar plazos de conservación por categoría (Art. 12.4).
7. La LOPDP no menciona el MFA de forma literal. La SPDP sí lo pone como ejemplo de medida técnica, junto con el "registro y trazabilidad de accesos" (Res. 0041-R, anexo). Exigirlo es defendible por "estado de la técnica" (Art. 37).
8. Suscribir acuerdos de confidencialidad con el personal que conoce datos es una **obligación** (Art. 47.10). Omitirla es **infracción grave** (Art. 68.9): multa de 0,7 % a 1 % del volumen de negocio (Art. 72).
9. Plazos ante un incidente: 5 días para avisar a la SPDP y a ARCOTEL, 3 días para avisar a los titulares, y 2 días del encargado al responsable.
10. La biometría (reloj de asistencia con huella) y la geolocalización son tratamiento "a gran escala" de forma directa (Res. 2026-0005-R, Art. 14.4; aunque la Res. 2026-0039-R, Art. 19, dice que el reconocimiento facial no lo es "por sí mismo", ver 5.3). Eso trae delegado de protección de datos, evaluación de impacto y auditoría anual, y la SPDP ya cuestionó en 2025 la biometría para controlar asistencia, así que **no** van en el producto base.

---

## 1. Marco normativo vigente

| Norma | Datos | Estado | Fuente | Marca |
|---|---|---|---|---|
| LOPDP | RO Suplemento 459, 26-may-2021. El régimen sancionatorio rige 2 años después de la publicación (Disp. Trans. 1.ª), es decir desde may-2023 | Vigente | [copia Lexis, UTPL](https://procuraduria.utpl.edu.ec/sitios/documentos/NormativasPublicas/Ley%20de%20Org%C3%A1nica%20de%20Protecci%C3%B3n%20de%20Datos.pdf) · [gob.ec](https://www.gob.ec/regulaciones/ley-organica-proteccion-datos-personales-0) | CONFIRMADO |
| Reglamento General (RGLOPDP), DE 904 | Tercer Suplemento RO 435, 13-nov-2023 | Vigente, "no reformado" | [copia Ediciones Legales, ESPOL](https://www.dspace.espol.edu.ec/bitstream/123456789/58917/3/REGLAMENTO%20DE%20LA%20LEY%20ORG%C3%81NICA%20DE%20PROTECCI%C3%93N%20DE%20DATOS%20PERSONALES.pdf) · [gob.ec](https://www.gob.ec/regulaciones/reglamento-general-ley-organica-proteccion-datos-personales-0) | CONFIRMADO |
| Superintendencia de Protección de Datos Personales (SPDP) | Funciona y emite resoluciones desde 2024; la normativa de 2026 está firmada por el Superintendente | Operativa | [índice de resoluciones](https://spdp.gob.ec/resoluciones2/) | CONFIRMADO |
| Res. SPDP-SPD-2025-0003-R, guía de riesgos y evaluación de impacto (EIPD) | 29-abr-2025. El capítulo I es obligatorio y el II, orientativo | Vigente desde su suscripción | [PDF](https://spdp.gob.ec/wp-content/uploads/2025/05/03.01.01-SPDP-SPD-2025-0003-R-Guia-Gest-de-Riesg-y-Ev-Imp-signed.pdf) | CONFIRMADO |
| Res. SPDP-SPD-2025-0006-R, contenidos mínimos de las cláusulas de protección de datos en contratos | 30-abr-2025. El reglamento es obligatorio (incluye 12 defectos prohibidos); las cláusulas modelo del Anexo I son referenciales | Vigente desde su suscripción | [PDF](https://spdp.gob.ec/wp-content/uploads/2025/05/06.01.01-SPDP-SPD-2025-0006-R-clausulas-para-contratos-en-Ecuador-signed.pdf) | CONFIRMADO |
| Res. SPDP-SPD-2025-0030-R, seudonimización, anonimización, bloqueo y eliminación | 7-ago-2025 | Vigente desde su suscripción | [PDF](https://spdp.gob.ec/wp-content/uploads/2025/08/0030-R.pdf) | CONFIRMADO |
| Res. SPDP-SPD-2025-0041-R, interés legítimo (incluye mercadotecnia directa y videovigilancia) | 7-nov-2025 | Vigente desde su suscripción | [PDF](https://spdp.gob.ec/wp-content/uploads/2025/11/41.01.01-SPSP-SPD-2025-0041-R-Normativa-general-para-la-aplicacion-del-interes-legitimo-y-su-anexo.pdf) | CONFIRMADO |
| Res. SPDP-SPD-2026-0005-R, tratamiento a gran escala (método de puntaje MTGE) | 2-feb-2026. Rige "a partir de su publicación en el RO", y esa publicación no la verifiqué | Probablemente vigente | [PDF](https://spdp.gob.ec/wp-content/uploads/2026/02/Resolucion0005.pdf) | PROBABLE |
| Res. SPDP-SPD-2026-0039-R, datos biométricos | 9-sep-2026. Rige desde su publicación en el RO y da 12 meses de adecuación | Firmada; publicación no verificada | [PDF](https://spdp.gob.ec/wp-content/uploads/2026/09/SPDP-SPD-2026-0039-R.pdf) | PROBABLE |
| Res. SPDP-SPD-2026-0040-R, notificación de vulneraciones | 9-sep-2026. Rige desde su publicación en el RO | Firmada; publicación no verificada | [PDF](https://spdp.gob.ec/wp-content/uploads/2026/09/SPDP-SPD-2026-0040-R.pdf) | PROBABLE |
| Código del Trabajo, codificación 2005 | Compilación con última reforma del 9-abr-2026 | Vigente | [PDF alojado por SERCOP](https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf) | CONFIRMADO |

Contexto de aplicación real: en dic-2025 la SPDP impuso sus primeras multas por infracción grave del Art. 68, a LigaPro (USD 259.644) y a la FEF (USD 194.856), por el Fan ID con biometría. Fuentes: [Primicias](https://www.primicias.ec/deportes/futbol/superintendencia-datos-sanciona-ligapro-fef-infracciones-tratamiento-datos-personales-110763/) y [ECIJA](https://www.ecija.com/actualidad-insights/primeras-sanciones-por-vulneracion-de-datos-en-ecuador/). PROBABLE (prensa y firma de abogados).

---

## 2. Quién es quién en un sistema vendido a varios restaurantes

| Actor | Figura LOPDP | Obligaciones clave | Marca |
|---|---|---|---|
| Cada restaurante o cadena (tenant) | **Responsable** (Art. 4) | Bases legales, política de privacidad, derechos de los titulares, registro de actividades, notificar incidentes, contratos de confidencialidad | CONFIRMADO |
| Quien opera la plataforma (SaaS) | **Encargado** (Art. 4 y 34; RGLOPDP Art. 40-47) | Contrato escrito con objeto, duración, naturaleza, finalidad, categorías de datos, titulares y obligaciones (RGLOPDP Art. 41). Avisar incidentes al responsable en **2 días** (LOPDP Art. 43; Res. 2026-0040 Art. 11, por correo salvo que el contrato fije otro canal). Devolver o borrar los datos en **5 días término** al terminar, con un documento que lo acredite (Res. 0030 Art. 24). Llevar registro de actividades si el responsable está obligado (RGLOPDP Art. 44). Permitir auditorías (RGLOPDP Art. 47) | CONFIRMADO |
| Proveedores de la plataforma (base de datos, hosting, correo, IA) | Sub-encargados | Solo se permiten si el contrato con el responsable lo prevé o hay autorización escrita (RGLOPDP Art. 45). Si alojan datos fuera de Ecuador hay **transferencia internacional** (LOPDP Art. 55-60; Res. 2026-0004-R) | CONFIRMADO (regla) / DUDOSO (no revisé la Res. 2026-0004-R) |
| Una cadena con varias razones sociales o RUC (por país o por franquicia) | Cada RUC es un responsable distinto. Si comparten datos hay transferencia (Art. 33) o son **responsables conjuntos** con contrato (RGLOPDP Art. 37) | Lo resuelve el diseño del árbol de sucursales (ver R3) | CONFIRMADO (regla) / DUDOSO (aplicación a franquicias) |

---

## 3. (a) Datos de empleados

### 3.1 Base legal por tipo de dato

| Dato | Base legal | ¿Sensible? | Quién lo ve (propuesta) | Marca |
|---|---|---|---|---|
| Nombre, edad, procedencia, estado civil, cargo, remuneración, fechas de ingreso y salida, dirección, correo | **Obligación legal**: el CT Art. 42.7 obliga a llevar un "registro de trabajadores" con esos datos y mantenerlo actualizado | No | RRHH, dueño, gerente de su sucursal (sin remuneración) | CONFIRMADO |
| Cédula, datos para el aviso de entrada al IESS, avisos de salida, sueldos | Obligación legal: inscribir en el IESS desde el primer día y avisar la entrada en 15 días (CT Art. 42.31) | No | RRHH y contabilidad | CONFIRMADO |
| Cuenta bancaria para pagar el sueldo | Ejecución del contrato (LOPDP Art. 7.5) | No es sensible en la ley, pero es un dato financiero de alto riesgo | Solo RRHH y nómina, enmascarado en pantalla | CONFIRMADO (base) |
| Horarios, turnos, horas extra, sucursal asignada | Ejecución del contrato y obligación legal de pagar lo que corresponde (CT Art. 42.1) | No | RRHH, gerente de sucursal y el propio empleado | CONFIRMADO |
| Certificados médicos, discapacidad, enfermedades catastróficas | LOPDP Art. 26.b (necesario en el ámbito del derecho laboral y la seguridad social). El CT Art. 42.38 (reforma de RO Supl. 64 del 20-jun-2025) obliga a registrar ante el Ministerio del Trabajo y el IESS las enfermedades raras o catastróficas, "garantizando la confidencialidad" | **Sí** (salud) | Solo un rol "RRHH sensible" | CONFIRMADO |
| Resultados de exámenes médicos laborales | El trabajador tiene derecho a la confidencialidad de sus resultados (CT, artículo innumerado a continuación del Art. 154) | **Sí** | Médico ocupacional o RRHH sensible | CONFIRMADO |
| Récord policial ("pasado judicial") | Es dato **sensible** por definición (LOPDP Art. 4) | **Sí** | Preferible **no guardarlo**: basta con "verificado sí/no, fecha y quién verificó" | CONFIRMADO (es sensible) / la regla de diseño es propia |
| Huella o rostro para marcar asistencia | Sensible y biométrico. Si se basa en consentimiento hay asimetría por subordinación laboral, así que el patrono debe ofrecer una **alternativa no biométrica** (Res. 2026-0039 Art. 7 y 8.1). Además exige EIPD previa, revisada cada 12 meses (Art. 15), y es "gran escala" directa según la Res. 2026-0005 Art. 14.4 (la Res. 2026-0039 Art. 19 matiza que el reconocimiento facial no lo es "por sí mismo"). En 2025 la SPDP respondió por oficio de consulta (SPDP-IRD-2025-0031-O, ratificado por el SPDP-IRD-2025-0065-O) que la biometría para controlar asistencia no tenía base legítima | **Sí** | No incluirlo en el producto base | PROBABLE (resoluciones firmadas, vigencia pendiente de verificar; los oficios de 2025 solo se vieron en prensa y bufetes: [Primicias](https://primicias.ec/economia/ecuador-datos-biometricos-asistencia-empleados-trabajo-92211), [nmslaw](https://nmslaw.com.ec/blog/2025/06/02/spdp-requisitos-uso-datos-biometricos-asistencia-laboral-ecuador/)) |
| Cédula y correo de quien tiene credenciales del sistema | Seguridad e identificación del usuario: contrato o interés legítimo (Art. 7.8). Documentarlo en el registro de actividades | No | Dueño y administrador | PROBABLE (es interpretación) |

Consentimiento del empleado: como base principal es débil por la subordinación. La propia SPDP reconoce esa "asimetría significativa" en la Res. 2026-0039 Art. 8.1. Conviene usar contrato y obligación legal, y dejar el consentimiento solo para lo realmente opcional, como la foto en el directorio interno. DUDOSO fuera del ámbito biométrico, pero es buena práctica.

### 3.2 Conservación (Art. 10.i: el responsable debe fijar plazos de supresión o de revisión)

| Registro | Plazo legal de referencia | Propuesta de diseño | Marca |
|---|---|---|---|
| Ficha del trabajador y registro del CT Art. 42.7 | Las acciones laborales prescriben en **3 años** desde la terminación (CT Art. 635). Tras **5 años** desde que la obligación se hizo exigible no se admite suspensión (Art. 637) | Mientras dure la relación, más 5 años desde la salida; luego **bloqueo** (Res. 0030 Art. 12-14) y borrado | CONFIRMADO (plazos) / el plazo de diseño es propio |
| Roles de pago y soportes contables de nómina | Código Tributario Art. 96.1.c: conservar los registros "mientras la obligación tributaria no esté prescrita". La prescripción del cobro es de 5 años (Art. 55). La caducidad para determinar (Art. 94) suele citarse como 3 años desde la declaración o 6 si no se declaró, pero las fuentes secundarias no coinciden sobre el texto vigente, y la Asamblea aprobó el 6-oct-2026 una reforma al Código Tributario que aún no consta publicada | **7 años**, igual que los comprobantes | PROBABLE (Art. 55 y 96) / DUDOSO (plazos exactos del Art. 94) (fuentes secundarias: [Corte Constitucional](https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/eyJjYXJwZXRhIjoicm8iLCJ1dWlkIjoiYzg5M2FjMjQtMjk1OC00ODg3LWFkNGItZjQ5NjM1ZTBiNTM4LnBkZiJ9), [tesis ESPOL](https://www.dspace.espol.edu.ec/bitstream/123456789/11233/1/SUSTENTACION_TESIS.pdf)) |
| Avisos y planillas del IESS | **No encontré** un plazo de prescripción expreso para las obligaciones patronales con el IESS ([tesis UTPL](https://dspace.utpl.edu.ec/handle/123456789/16354)) | 7 años como mínimo; confirmarlo con un abogado laboral | DUDOSO |
| Historial de servicio (fechas, cargos, remuneración) | Jubilación patronal tras **25 años** de servicio, "continuada o interrumpidamente" (CT Art. 216) | Guardar un historial **mínimo** bloqueado a largo plazo para el cálculo de años de servicio | CONFIRMADO (Art. 216) / el plazo es DUDOSO |
| Postulantes no contratados | Sin plazo legal | Borrar a los 6 meses, salvo consentimiento para futuras vacantes | Diseño propio |
| Datos de salud | Lo que exija la obligación laboral concreta | Los más cortos posibles y en tabla separada | Diseño propio |

Excepción: el borrado no aplica si el tratamiento sigue siendo necesario por razones de interés público en materia laboral o para reclamaciones (RGLOPDP Art. 11). Los derechos de eliminación y similares **no proceden** si hay una obligación legal o contractual (LOPDP Art. 18.2). CONFIRMADO.

---

## 4. (b) Historial de compras de clientes y autoridades

### 4.1 Por qué se guarda cada cosa (finalidades separadas)

| Finalidad | Base legal | Qué datos | Conservación propuesta | Marca |
|---|---|---|---|---|
| Atender el pedido (cocina, entrega, cobro) | Contrato (Art. 7.5) | Nombre, contacto, dirección de entrega, ítems y monto | Mientras dure el pedido, más el plazo de reclamos | CONFIRMADO (base) |
| Facturación electrónica | Obligación legal (Art. 7.2) | Datos del comprobante (identificación, montos, fecha) | **7 años**: el Reglamento de Comprobantes de Venta, Retención y Documentos Complementarios (Art. 41, reformado por el DE 99, RO 467-2S, 29-dic-2023) obliga a conservarlos "durante el plazo mínimo de 7 años" | CONFIRMADO ([codificación del SRI](https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf)) |
| Analítica interna: platos más vendidos, horas y días pico | Interés legítimo (Art. 7.8; Res. 0041). Mejor aún si es **agregada** | Datos agregados o seudonimizados | Indefinida si son anónimos | CONFIRMADO (marco) |
| Perfil del cliente: platos favoritos y frecuencia | Interés legítimo con ponderación documentada (Res. 0041 Art. 18, con revisión anual) o consentimiento | Historial vinculado al cliente | Por ejemplo, **24 meses desde la última compra** y luego anonimizar (diseño propio) | PROBABLE |
| Mercadotecnia directa | Res. 0041 Art. 11: sin datos de menores ni sensibles, solo a clientes con relación previa o expectativa razonable, aviso previo en lenguaje claro y **mecanismo de oposición en cada comunicación** con efecto inmediato. Se admite segmentar y perfilar si no hay efectos jurídicos significativos. El cliente puede oponerse siempre (LOPDP Art. 16.2) | Contacto y segmento | Hasta que se oponga | CONFIRMADO |
| "Tenerlo por si una autoridad lo pide" | **No es una finalidad autónoma**. El Art. 10.d y 10.e (finalidad, minimización) y el 10.i (conservación) impiden guardar más tiempo o más datos "por si acaso". Ante un requerimiento se entrega **lo que ya existe** por otras finalidades | — | — | CONFIRMADO (principios) / la conclusión es interpretación |

Conclusión para el dueño: el módulo Gerencia > Clientes puede mostrar compras, montos, horas, días y platos favoritos, pero solo de los clientes y durante el tiempo que justifiquen las finalidades de arriba. Los registros fiscales se conservan 7 años porque la ley lo exige, y eso ya cubre la mayoría de pedidos de las autoridades.

### 4.2 Qué puede pedir cada autoridad

| Autoridad | Fundamento | Qué debe exigir el sistema antes de entregar | Marca |
|---|---|---|---|
| **Jueces** | Tratamiento por orden judicial (LOPDP Art. 7.3; datos sensibles, Art. 26.e). Entrega sin consentimiento (Art. 36.3) | Copia de la providencia, número de proceso y alcance exacto | CONFIRMADO |
| **SRI** | Deber del contribuyente de exhibir libros y documentos (Código Tributario Art. 96.3). Deber de terceros de dar "informes o exhibir documentos" sobre otro contribuyente (Art. 98). Según resoluciones del SRI, ante la Administración Tributaria "no habrá reserva ni sigilo que le sea oponible" | Oficio o requerimiento firmado, con la base legal y el período | PROBABLE ([RO 751 en Derecho Ecuador](https://derechoecuador.com/registro-oficial-no-751-martes-10-de-mayo-de-2016-suplemento/)) |
| **Fiscalía** | En la práctica cita el COIP Art. 444 (diligencias) y el Art. 499 num. 2 (prueba documental) para pedir documentos. La propia Fiscalía sostiene que para *extraer* contenido digital hace falta orden judicial | Oficio con número de investigación. Si piden contenido más allá de registros de venta, pedir orden judicial o consultar a un abogado | PROBABLE (práctica, [tesis PUCE](https://repositorio.puce.edu.ec/bitstreams/df036890-5e99-4760-90ae-4df3d52e5d63/download)) / DUDOSO dónde está el límite exacto |
| **SPDP** | Supervisión, auditorías y reclamos (LOPDP Art. 76.1, 76.3 y 76.4). El responsable debe "permitir y contribuir" a las auditorías (Art. 47.14) y la SPDP puede requerir información (RGLOPDP Art. 11) | Oficio de la SPDP | CONFIRMADO |
| Ministerio del Trabajo e IESS (datos de **empleados**) | Inspecciones de trabajo e IESS: el empleador debe facilitar la inspección, dar los informes indispensables y puede exigir credenciales (CT Art. 42.17). Aparte, las planillas del IESS deben exhibirse a los trabajadores en un lugar visible (CT Art. 42.32) | Credencial o oficio del inspector | CONFIRMADO |

Reglas comunes:
- Los datos que se dan a autoridades quedan sujetos a las normas propias de cada una y, además, a los principios de la LOPDP, como mínimo **legalidad, proporcionalidad y necesidad** (Art. 11). CONFIRMADO.
- Avisar al cliente de que se entregaron sus datos: la LOPDP no lo exige caso por caso. Los derechos no proceden si "se pueda obstaculizar actuaciones judiciales o administrativas en curso" (Art. 18.6). Recomendación: **no avisar de forma automática**; que lo decida el responsable legal. DUDOSO; consultar a un abogado.
- Hace falta saber a quién se comunicó cada dato, porque cuando el titular rectifica o pide eliminar algo, el responsable debe avisar al tercero destinatario (RGLOPDP Art. 23; Res. 0030 Art. 23). El encargado o el tercero debe ejecutar la eliminación en 3 días término (Res. 0030 Art. 23). Eso **obliga en la práctica a llevar un registro de las comunicaciones**. CONFIRMADO (norma) / la conclusión es inferencia.

### 4.3 Cómo decirlo en la política de privacidad (LOPDP Art. 12)

Contenido mínimo que la ley enumera (Art. 12, CONFIRMADO): fines; base legal; tipos de tratamiento; **tiempo de conservación**; existencia de la base de datos; tratamientos ulteriores; identidad y contacto del responsable (domicilio, teléfono y correo); delegado de protección de datos si existe; **transferencias o comunicaciones con destinatarios y sus clases, finalidades y garantías**; consecuencias de entregar o negar los datos; posibilidad de revocar el consentimiento; cómo ejercer los derechos; portabilidad; dónde reclamar (al responsable y a la SPDP); valoraciones automatizadas y **perfiles**.

Texto sugerido para la parte de autoridades (redacción propia):
> "Podremos comunicar tus datos a autoridades administrativas o judiciales competentes (por ejemplo, el SRI, la Fiscalía, jueces o la Superintendencia de Protección de Datos Personales) **solo cuando exista una obligación legal o una orden de autoridad competente**, y únicamente los datos requeridos (art. 36.3 LOPDP)."

Si el tratamiento resulta "a gran escala", la política debe identificarlo de forma expresa, con sus finalidades, categorías y titulares (Res. 2026-0005 Art. 18). PROBABLE.

---

## 5. (c) Bitácoras, MFA y demás medidas de seguridad

### 5.1 Qué dice la norma

| Medida | ¿Exigida literalmente? | Fundamento | Marca |
|---|---|---|---|
| Medidas de seguridad "aceptadas por el estado de la técnica" | Sí, en términos generales | LOPDP Art. 10.j, 37, 41 y 47.2 y 47.7; RGLOPDP Art. 33-36 (el costo no excusa el incumplimiento, Art. 35) | CONFIRMADO |
| **Poder demostrar** que las medidas se aplicaron | Sí | LOPDP Art. 10.k y 47.2; RGLOPDP Art. 36 (indicadores) y 58 | CONFIRMADO |
| **MFA** | **No** aparece de forma literal en la LOPDP ni en el RGLOPDP | La SPDP lo cita como medida técnica de ejemplo ("Autenticación multifactor para acceso") en el anexo de la Res. 0041 | CONFIRMADO (ejemplo) / DUDOSO como obligación literal |
| **Bitácora de accesos** | No como regla general literal. **Sí** en casos puntuales: registro de las solicitudes de derechos y de su atención (RGLOPDP Art. 15); registro de **toda reidentificación** de datos seudonimizados (Res. 0030 Art. 7); registro de las ponderaciones de interés legítimo (Res. 0041 Art. 18) | La SPDP pone el "registro y trazabilidad de accesos" como medida técnica de ejemplo (anexo de la Res. 0041) | CONFIRMADO |
| Cifrado y seudonimización | Recomendados ("se podrán incluir") | LOPDP Art. 37.1 | CONFIRMADO |
| Protección desde el diseño y por defecto | Sí. Por defecto, los datos no deben ser accesibles "a un número indefinido de personas" | LOPDP Art. 39; RGLOPDP Art. 59-60. No implementarla es **infracción leve** (Art. 67.2) | CONFIRMADO |
| Análisis de riesgos y EIPD | El análisis de riesgos siempre. La EIPD cuando es obligatoria: perfiles con efectos jurídicos, gran escala de datos especiales o vigilancia de zonas públicas | LOPDP Art. 40 y 42; Res. 0003 | CONFIRMADO |
| Registro de actividades de tratamiento (RAT) | Sí si hay 100 o más trabajadores, **o** con menos si el tratamiento implica riesgo, **no es ocasional** o incluye datos especiales | RGLOPDP Art. 38-39. Un restaurante trata clientes y empleados de forma continua, así que **probablemente está obligado** | CONFIRMADO (norma) / PROBABLE (aplicación) |
| Inscripción en el Registro Nacional de Protección de Datos | Sí, en **10 días término** desde que empieza el tratamiento | LOPDP Art. 51; RGLOPDP Art. 86 | CONFIRMADO (norma) / DUDOSO si el registro ya opera para bases privadas |

### 5.2 Plazos ante un incidente

| Quién | A quién | Plazo | Fuente | Marca |
|---|---|---|---|---|
| Encargado (la plataforma) | Responsable (el restaurante) | **2 días** | LOPDP Art. 43; Res. 2026-0040 Art. 11 | CONFIRMADO / PROBABLE (vigencia de la resolución) |
| Responsable | SPDP y ARCOTEL | **5 días término**, por el sistema SISPDP (https://servicios.spdp.gob.ec) | LOPDP Art. 43; RGLOPDP Art. 24-26; Res. 2026-0040 Art. 8, 11 y 12 | CONFIRMADO / PROBABLE (canal) |
| Responsable | Titulares afectados | **3 días** si hay riesgo, en lenguaje claro y por sus canales habituales | LOPDP Art. 46; Res. 2026-0040 Art. 10 | CONFIRMADO |

No notificar es infracción grave (Art. 68.7-8; Res. 2026-0040 Art. 9.4). CONFIRMADO.
Contenido de la notificación (RGLOPDP Art. 26): naturaleza; titulares afectados; sistemas; causa; volumen y tipos de datos; medidas; evaluación del riesgo. CONFIRMADO.

### 5.3 ¿El sistema es "gran escala"? (Res. 2026-0005, MTGE)

Puntaje = titulares (1 a 4) + volumen (0,5 a 3) + categorías (0,5 a 3) + frecuencia (0,5 a 2) + permanencia (0,5 a 2) + alcance geográfico (1 a 3). Con **6 puntos o más** es gran escala, lo que obliga a EIPD, **delegado de protección de datos**, RAT, medidas reforzadas, **auditoría cada 12 meses** (informe conservado 5 años, Art. 17), mención en la política de privacidad e informe anual de cumplimiento conservado 5 años (Art. 18). CONFIRMADO (texto).

Ejemplo con El Ojo del Amo, un local en Quito con entre 1.001 y 10.000 clientes al año: 2 (titulares) + 0,5 (hasta 10 tipos de dato) + 0,5 (datos básicos) + 1 o 2 (frecuencia) + 2 (permanencia prolongada) + 1 (alcance local) = **7 a 8 puntos**. Sale "gran escala".
**Advertencia:** el Art. 11.2 de la misma resolución dice que los tratamientos pequeños (hasta 1.000 titulares, 10 tipos de dato, sin datos sensibles) "no alcanzan" el umbral, pero aplicando sus propios números sí lo alcanzan. La norma parece **internamente inconsistente**. DUDOSO. Convendría hacer una consulta formal a la SPDP (RGLOPDP Art. 53 la prevé para dudas sobre la designación del delegado, y su decisión es "de cumplimiento obligatorio para los consultantes").

Casos de gran escala **directa**, sin hacer el cálculo (Art. 14): datos de salud y otros sensibles, **biometría**, **geolocalización** de titulares, videovigilancia sistemática de zonas públicas, perfiles automatizados con efectos jurídicos, sistemas de información crediticia, tratamiento sistemático de datos de niñas, niños y adolescentes, transferencias sistemáticas y mensajería o courier. Esto toca a los módulos de geoanalítica, delivery con rastreo y asistencia con huella. PROBABLE (vigencia).
Ojo: la Res. 2026-0039 (biométricos, posterior) dice en su Art. 19 que el reconocimiento facial "no constituye, por sí mismo, un tratamiento de datos a gran escala", lo que choca con el Art. 14.4 de la Res. 2026-0005 ("todo tratamiento de datos biométricos"). DUDOSO cuál prevalece; para el diseño se mantiene la regla prudente (biometría apagada).

---

## 6. (d) Empleados que ven datos de clientes: confidencialidad

| Regla | Fuente | Marca |
|---|---|---|
| El responsable **debe** suscribir "contratos de confidencialidad y manejo adecuado de datos personales con el encargado y el personal a cargo del tratamiento... o que tenga conocimiento de los datos" | LOPDP Art. 47.10 | CONFIRMADO |
| No suscribirlos es **infracción grave**: multa del 0,7 % al 1 % del volumen de negocio del ejercicio anterior | LOPDP Art. 68.9 y 72 | CONFIRMADO |
| El encargado (la plataforma) tiene la misma obligación con *su* personal | LOPDP Art. 70.3; anexo de la Res. 0006, cláusula x.9 | CONFIRMADO |
| Toda cláusula de datos debe ser clara: finalidad, base, seguridad, **plazo de conservación** y respeto de los derechos | Res. 0006 Art. 4 (12 defectos prohibidos) | CONFIRMADO |
| Uso para otro fin = infracción grave | LOPDP Art. 68.2 | CONFIRMADO |
| Riesgo penal personal por filtrar una base: revelación ilegal de base de datos, de 1 a 3 años de prisión (algunas fuentes citan de 3 a 5 años si lo comete un servidor público o un empleado bancario; no verificado en el texto oficial) | COIP Art. 229 (texto citado por [El Telégrafo, 2019](https://www.eltelegrafo.com.ec/noticias/judicial/12/ecuador-leyes-cibercrimen)). Hay una reforma al COIP en trámite en 2026 que endurece las penas por filtrar bases | PROBABLE |
| La confidencialidad sigue vigente después de terminar la relación | Literal solo para el delegado de protección de datos (RGLOPDP Art. 57). Para el resto del personal se recomienda pactarlo así | CONFIRMADO para el delegado / diseño para el resto |
| Capacitar al personal con acceso | Medida organizativa de ejemplo (anexo de la Res. 0041) | CONFIRMADO (ejemplo) |

Contenido mínimo propuesto del acuerdo (redacción propia sobre las normas anteriores): qué datos verá; para qué puede usarlos (y nada más); prohibición de copiar, exportar o fotografiar pantallas; que sus accesos quedan registrados; que el deber de reserva dura después de terminar la relación; deber de reportar incidentes de inmediato; consecuencias laborales, civiles y penales; versión y fecha de aceptación.

---

## 7. Reglas de diseño para el sistema (Gerencia, RRHH, Sucursales)

**Arquitectura y roles**
- **R1. Contrato de encargo al alta del tenant.** Incluye los campos del RGLOPDP Art. 41 y la lista de sub-encargados (Art. 45). Al dar de baja: exportación completa, borrado en 5 días término y acta de eliminación (Res. 0030 Art. 24).
- **R2. Ficha del responsable por tenant.** Razón social, RUC, domicilio, teléfono, correo y delegado si existe. Con esos datos se arma la política de privacidad del tenant (Art. 12.8-9).
- **R3. Árbol de sucursales (país > ciudad > sucursal).** Cada fila con datos personales lleva `tenant_id` y `branch_id`, y la RLS filtra por el alcance del rol. Si la cadena tiene varios RUC, cada RUC es un **responsable**: el árbol debe marcar a qué entidad legal pertenece cada nodo. Ver datos entre entidades distintas es transferencia (Art. 33), o requiere un contrato de responsables conjuntos (RGLOPDP Art. 37). Entre países se aplican las reglas de transferencia internacional.
- **R4. Módulos que se activan por tenant.** Marketing, RRHH-nómina, biometría y geolocalización vienen apagados. Mientras un módulo está apagado no se recogen datos para esa finalidad, y la política de privacidad se ajusta sola (Art. 39: por defecto, solo los datos necesarios).

**Empleados (Gerencia > Empleados y RRHH)**
- **R5. Separar tres niveles de datos.**
  - `employees`: datos del registro del CT Art. 42.7.
  - `employee_payroll`: sueldo, cuenta e IESS.
  - `employee_sensitive`: salud y discapacidad.

  Cada tabla tiene su propia RLS. El gerente de sucursal ve horarios y roles, pero **no** sueldos ni datos sensibles.
- **R6. No guardar el récord policial ni la biometría.** Del récord, solo "verificado sí/no", la fecha y quién verificó.
- **R7. Cuenta bancaria enmascarada** en la interfaz (últimos 4 dígitos). El dato completo solo sale en el archivo de pago, y cada exportación queda en la bitácora.
- **R8. Plazos de conservación como datos en la tabla.** Columnas `retention_until` y `blocked_at`, y un job que bloquea y luego borra según la tabla 3.2. Todo parametrizable por país.
- **R9. Autoservicio del empleado.** Puede ver sus propios datos (Art. 13, 15 días para responder) y pedir que se rectifiquen. Las solicitudes se registran (RGLOPDP Art. 15).
- **R10. Registro de quién tiene credenciales.** Cédula, correo, rol, sucursal, fecha de alta y de baja, y quién lo autorizó. Al terminar la relación, **la baja del acceso es el mismo día**.

**Clientes (Gerencia > Clientes)**
- **R11. Ficha de cliente solo para roles de gerencia.** Ver una ficha individual queda en la bitácora (quién, cuándo, qué cliente). Los reportes generales usan datos **agregados**.
- **R12. Retención en dos capas.**
  - Registros fiscales: 7 años, **bloqueados** (solo contabilidad o legal).
  - Perfil de comportamiento (favoritos, horas): hasta 24 meses desde la última compra; después se anonimiza para estadística.

  Si el cliente borra su cuenta, se elimina el perfil y se conservan bloqueadas las facturas (Art. 18.2).
- **R13. Marketing solo con oposición fácil.** Enlace de baja en cada mensaje, con efecto inmediato (Res. 0041 Art. 11.4). No usar datos de menores ni sensibles. Ponderación documentada y revisada cada año (Art. 18).

**Requerimientos de autoridad (submódulo de Gerencia)**
- **R14. Flujo formal.** Se registra:
  - autoridad, número de oficio o proceso, fundamento citado, fecha, plazo;
  - alcance pedido y alcance entregado;
  - quién aprobó;
  - el PDF del oficio y el hash del archivo entregado.

  Solo el rol dueño o legal puede generar la exportación, y esta se limita a los titulares y al período pedidos (Art. 11). Hay que verificar que el oficio sea auténtico (firma electrónica FirmaEC o canal oficial). No se avisa al titular de forma automática.
- **R15. Registro de comunicaciones** (a quién, qué y cuándo). Permite cumplir el RGLOPDP Art. 23 y llenar el RAT.

**Seguridad**
- **R16. MFA obligatorio (app autenticadora TOTP)** para dueño, administrador, RRHH y gerencia. Debe exigirse en Postgres, no solo en React: la RLS de las tablas sensibles pide sesión con nivel aal2. Supabase Auth expone el claim `aal` en el JWT; es un dato técnico, conviene verificarlo en la documentación.
- **R17. Bitácora inmutable** (`audit_log`, solo inserción por función SECURITY DEFINER, sin policies de UPDATE ni DELETE). Registra:
  - inicios de sesión y MFA;
  - lecturas de fichas de cliente y de tablas de sueldo o datos sensibles;
  - exportaciones;
  - cambios de roles y permisos;
  - requerimientos de autoridad;
  - reidentificaciones (Res. 0030 Art. 7);
  - solicitudes de derechos.

  La bitácora también es un dato personal: debe ser mínima y tener su propio plazo, por ejemplo 5 años. Ese plazo es diseño propio. Referencias cercanas: el anexo de la Res. 0041 pide conservar la evaluación de ponderación al menos 5 años (o la duración del tratamiento más 2 años), y la Res. 2026-0005 pide 5 años para los informes de auditoría y de cumplimiento; ninguna norma fija un plazo para bitácoras.
- **R18. Mínimo privilegio y denegar por defecto** en la RLS (RGLOPDP Art. 60).
- **R19. Registro de incidentes y guía de respuesta** con los plazos 2/5/3 de la sección 5.2, y una plantilla con los campos del RGLOPDP Art. 26.
- **R20. RAT y calculadora MTGE como funciones del producto.** El RAT se genera desde la configuración del tenant (campos del RGLOPDP Art. 38). La calculadora avisa cuando el tenant llega a "gran escala" y debe designar delegado.
- **R21. EIPD obligatoria antes de activar** biometría, geolocalización o videovigilancia. La videovigilancia **sin audio**: la Res. 0041 prohíbe grabar audio con base en interés legítimo y para controlar el desempeño laboral.

**Confidencialidad**
- **R22. Acuerdo de confidencialidad antes del acceso.** El empleado lo acepta (o sube el PDF firmado) antes de que el sistema le dé acceso a datos de clientes. Se guardan la versión, la fecha y la evidencia, y se vuelve a aceptar cada año junto con una capacitación corta. Sin aceptación vigente, la RLS niega el acceso.

---

## 8. Pendientes por verificar (DUDOSO)

1. Si las Res. 2026-0005, 0039 y 0040 ya se publicaron en el Registro Oficial (hoy sabemos que están firmadas).
2. La aparente inconsistencia del MTGE (Art. 10 frente al 11.2), que haría "gran escala" a casi cualquier restaurante, y el choque entre la Res. 2026-0005 Art. 14.4 y la Res. 2026-0039 Art. 19 sobre biometría. Hacer una consulta formal a la SPDP (su respuesta obliga al consultante, RGLOPDP Art. 53) o pedir criterio a un abogado.
3. El plazo de prescripción de las obligaciones patronales con el IESS.
4. Cuánto tiempo guardar datos para una posible jubilación patronal (CT Art. 216).
5. El límite entre lo que la Fiscalía puede pedir por oficio y lo que requiere orden judicial.
6. Si el Registro Nacional de Protección de Datos ya recibe la inscripción de bases privadas (RGLOPDP Art. 86).
7. La Res. 2026-0004-R sobre transferencias (dónde se alojan los datos de la plataforma y qué garantías hacen falta).
8. El texto oficial vigente del COIP (Arts. 178 y 229) y de los Arts. 55, 94, 96 y 98 del Código Tributario. Solo los vi en fuentes secundarias, y hay una reforma al Código Tributario aprobada por la Asamblea el 6-oct-2026 pendiente de publicación ([Asamblea Nacional](https://www.asambleanacional.gob.ec/es/node/120015)).
9. La guía de riesgos completa de la Res. 0003 (PDF de 118 páginas): no se pudo descargar entera, así que no verifiqué qué dice del MFA y las bitácoras.

## 9. Fuentes (consultadas el 2026-10-09)

- LOPDP, copia Lexis: https://procuraduria.utpl.edu.ec/sitios/documentos/NormativasPublicas/Ley%20de%20Org%C3%A1nica%20de%20Protecci%C3%B3n%20de%20Datos.pdf
- LOPDP en gob.ec: https://www.gob.ec/regulaciones/ley-organica-proteccion-datos-personales-0
- Reglamento General (DE 904): https://www.dspace.espol.edu.ec/bitstream/123456789/58917/3/REGLAMENTO%20DE%20LA%20LEY%20ORG%C3%81NICA%20DE%20PROTECCI%C3%93N%20DE%20DATOS%20PERSONALES.pdf
- Índice de resoluciones de la SPDP: https://spdp.gob.ec/resoluciones2/
- Res. 0003-R: https://spdp.gob.ec/wp-content/uploads/2025/05/03.01.01-SPDP-SPD-2025-0003-R-Guia-Gest-de-Riesg-y-Ev-Imp-signed.pdf
- Res. 0006-R: https://spdp.gob.ec/wp-content/uploads/2025/05/06.01.01-SPDP-SPD-2025-0006-R-clausulas-para-contratos-en-Ecuador-signed.pdf
- Res. 0030-R: https://spdp.gob.ec/wp-content/uploads/2025/08/0030-R.pdf
- Res. 0041-R: https://spdp.gob.ec/wp-content/uploads/2025/11/41.01.01-SPSP-SPD-2025-0041-R-Normativa-general-para-la-aplicacion-del-interes-legitimo-y-su-anexo.pdf
- Res. 2026-0005-R: https://spdp.gob.ec/wp-content/uploads/2026/02/Resolucion0005.pdf
- Res. 2026-0039-R: https://spdp.gob.ec/wp-content/uploads/2026/09/SPDP-SPD-2026-0039-R.pdf
- Res. 2026-0040-R: https://spdp.gob.ec/wp-content/uploads/2026/09/SPDP-SPD-2026-0040-R.pdf
- Código del Trabajo (SERCOP, reforma del 9-abr-2026): https://portal.compraspublicas.gob.ec/sercop/wp-content/uploads/2026/08/CODIGO-DEL-TRABAJO.pdf
- Comprobantes de venta, 7 años: https://primicias.ec/noticias/economia/facturacion-electronica-sri-comprobantes-iva
- Reglamento de Comprobantes de Venta, codificación del SRI al 29-dic-2023 (Art. 41): https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/9fb49475-f058-49a1-b08a-f31bf4deb074/Reglamento_Comprobantes_Venta_RetencionYDC_29122023.pdf
- Oficios de la SPDP sobre biometría y asistencia (2025): https://primicias.ec/economia/ecuador-datos-biometricos-asistencia-empleados-trabajo-92211 · https://nmslaw.com.ec/blog/2025/06/02/spdp-requisitos-uso-datos-biometricos-asistencia-laboral-ecuador/
- Reforma al Código Tributario aprobada el 6-oct-2026: https://www.asambleanacional.gob.ec/es/node/120015
- Código Tributario Art. 98 (citado en el RO 751): https://derechoecuador.com/registro-oficial-no-751-martes-10-de-mayo-de-2016-suplemento/
- Código Tributario Art. 96 (documento de la Corte Constitucional): https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/eyJjYXJwZXRhIjoicm8iLCJ1dWlkIjoiYzg5M2FjMjQtMjk1OC00ODg3LWFkNGItZjQ5NjM1ZTBiNTM4LnBkZiJ9
- Código Tributario Art. 94 (tesis ESPOL): https://www.dspace.espol.edu.ec/bitstream/123456789/11233/1/SUSTENTACION_TESIS.pdf
- IESS y prescripción (tesis UTPL): https://dspace.utpl.edu.ec/handle/123456789/16354
- COIP Art. 499 en la práctica (tesis PUCE): https://repositorio.puce.edu.ec/bitstreams/df036890-5e99-4760-90ae-4df3d52e5d63/download
- COIP Art. 229 (prensa): https://www.eltelegrafo.com.ec/noticias/judicial/12/ecuador-leyes-cibercrimen
- Sanciones a LigaPro y FEF: https://www.primicias.ec/deportes/futbol/superintendencia-datos-sanciona-ligapro-fef-infracciones-tratamiento-datos-personales-110763/ · https://www.ecija.com/actualidad-insights/primeras-sanciones-por-vulneracion-de-datos-en-ecuador/
- Guía de protección desde el diseño (oct-2025, reseña): https://nmslaw.com.ec/blog/2025/10/27/spdp-ecuador-guia-proteccion-datos-personales-diseno-defecto/

---

## Verificación (2026-10-09)

Verificación adversarial contra los textos primarios: LOPDP (copia Lexis del RO-S
459), RGLOPDP (DE 904), Res. SPDP 2025-0003, 0006, 0030, 0041 y 2026-0005, 0039,
0040 (PDF de spdp.gob.ec), Código del Trabajo (compilación al 9-IV-2026) y
Reglamento de Comprobantes de Venta (codificación del SRI). Se confirmaron, entre
otros: Arts. 4 (pasado judicial sensible), 7, 10, 11, 12, 13 (15 días), 16.2, 18,
26.b y e, 33, 34, 36.3, 37, 39, 42, 43 (5 y 2 días término), 46 (3 días), 47.2, 47.10,
47.14, 51, 67.2, 68, 70.3 y 72 (0,7 % a 1 %) de la LOPDP; Disp. Trans. 1.ª (sanciones
desde mayo de 2023); RGLOPDP Arts. 11, 15, 23, 24, 26, 35-39, 41, 44, 45, 47, 57,
58, 60 y 86 (10 días término); fechas de firma y cláusulas de vigencia de las
siete resoluciones; CT Arts. 42.7, 42.31, 42.38 (RO-S 64, 20-jun-2025), el
innumerado de exámenes médicos, 216, 635 y 637. No se encontró ninguna reforma
publicada a la LOPDP (hay un proyecto de julio de 2026). El cálculo MTGE del
ejemplo (7 a 8 puntos) está bien sumado.

| Punto | Qué cambió | Antes → después |
|---|---|---|
| 5.3 (consulta a la SPDP) | **Error corregido** | "las respuestas a consultas son referenciales" → según el RGLOPDP Art. 53, la decisión es "de cumplimiento obligatorio para los consultantes" |
| 4.1 (facturación, 7 años) | Leído el Art. 41 del Reglamento de Comprobantes | PROBABLE → CONFIRMADO; se añade la reforma (DE 99, RO 467-2S, 29-dic-2023) |
| 4.2 (MDT e IESS) | Cita imprecisa | CT Art. 42.32 (exhibir planillas a los trabajadores) → se añade el CT Art. 42.17 (facilitar inspección, dar informes, exigir credenciales) |
| 1 (Res. 0006) | Título impreciso | "cláusulas de datos obligatorias" → reglamento obligatorio de contenidos mínimos; cláusulas modelo referenciales |
| 3.1 y 5.3 (biometría) | Contradicción no señalada | se añade que la Res. 2026-0039 Art. 19 dice que el reconocimiento facial no es "por sí mismo" gran escala (DUDOSO cuál prevalece) y los oficios SPDP-IRD-2025-0031-O y 0065-O (PROBABLE) |
| 3.2 (Código Tributario) | Plazos del Art. 94 no verificables | PROBABLE → DUDOSO para el Art. 94; se avisa de la reforma aprobada el 6-oct-2026 (PROBABLE, pendiente de publicación) |
| 5.3 (gran escala) | Omisiones | se añaden los casos directos de información crediticia y de NNA, y los informes anuales y de auditoría conservados 5 años (Arts. 17-18) |
| R17 (bitácora) | Referencia imprecisa | "5 años del anexo de la Res. 0041" → ese plazo es para la evaluación de ponderación; se añade la Res. 2026-0005; ninguna norma fija plazo de bitácoras |
| 4.2 (comunicaciones) | Omisión | se añade el plazo de 3 días término del encargado o tercero para eliminar (Res. 0030 Art. 23) |
| 6 (COIP 229) | Posible agravante | se añade que algunas fuentes citan 3 a 5 años para servidores públicos o bancarios (no verificado); sigue PROBABLE |

Sin cambios de estado: la publicación en el RO de las Res. 2026-0005, 0039 y 0040
sigue sin verificarse (PROBABLE); sanciones a LigaPro y FEF (PROBABLE, prensa y
bufetes coinciden en USD 259.644 y 194.856); Fiscalía y límites del oficio (DUDOSO);
prescripción ante el IESS (DUDOSO); Res. 2026-0004-R (DUDOSO, no revisada).
