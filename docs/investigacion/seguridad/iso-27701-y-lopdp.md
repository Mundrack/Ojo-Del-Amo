# ISO/IEC 27701 (gestión de la privacidad) y su cruce con la LOPDP ecuatoriana

> **Nota de investigación** (asistente de IA, verificada contra fuentes primarias el 2026-10-09). No es asesoría legal. ISO cobra por sus textos: aquí solo van números y títulos de los controles y explicaciones propias. Resumen y diseño en `docs/27` y `docs/30`.

> **Nota de investigación** (asistente de IA, 2026-10-09). No es asesoría legal.
> Complementa, **sin repetir**, `docs/investigacion/gerencia/proteccion-de-datos.md`
> (en adelante «nota PD») y `documentos-del-empleado.md` («nota DE»). Lo que esas
> notas ya confirmaron (artículos de la LOPDP y del RGLOPDP, plazos 2/5/3 días,
> MTGE, DPD, RAT, confidencialidad 47.10) se cita y no se vuelve a demostrar.

**Leyenda.** CONFIRMADO = leído en el texto primario (norma, Registro Oficial, PDF
firmado de la SPDP, documentación oficial del proveedor). PROBABLE = fuente
secundaria seria (BSI, DNV, estudios jurídicos ecuatorianos, prensa económica) o
norma firmada cuya publicación en el RO no verifiqué. DUDOSO = sin fuente, fuentes
que chocan o interpretación propia. Todas las URL se consultaron el 2026-10-09.

**Sobre ISO.** Los textos de las normas ISO son de pago y con derechos reservados.
Aquí se usan solo los **números y títulos** de cláusulas y controles (que ISO y los
organismos de certificación publican) y se explica con palabras propias. Las
páginas de iso.org devolvieron 403 a la descarga directa; sus fichas de catálogo se
leyeron a través de los resultados de búsqueda y de distribuidores oficiales (EVS).

---

## 0. Lo esencial en 12 líneas

1. **Rige ISO/IEC 27701:2025** (edición 2, publicada en octubre de 2025, 64 páginas). La
   edición 2019 está cancelada. CONFIRMADO el mes y la edición (catálogo de ISO: «2025-10»,
   edición 2; iso.org devolvió 403 a la descarga directa y se leyó vía buscador) /
   PROBABLE el día **14** (EVS «Valid from 14.10.2025», A-LIGN, Amtivo; UKAS dice
   31-oct-2025) / PROBABLE las 64 páginas (catálogo SIS; EVS no las indica).
   *Corregido el 2026-10-09: antes todo figuraba como CONFIRMADO.*
2. El cambio grande: la 2025 es una **norma de sistema de gestión independiente**
   (cláusulas 4 a 10 propias) y **se puede certificar sin ISO/IEC 27001**. La 2019
   era una extensión de 27001/27002. PROBABLE (BSI, DNV, Coalfire, isms.online).
3. Los controles van en el **Anexo A**: Tabla A.1 responsable (31), A.2 encargado
   (18) y A.3 compartidos (29) = 78 según isms.online y SGS; BSI cuenta 34/21/31.
   El total es DUDOSO; los títulos listados abajo son PROBABLES.
4. Los certificados 2019 valen hasta **octubre de 2028** (las fuentes dudan entre el
   1 y el 31). PROBABLE. ISO/IEC 27706:2025 (oct-2025) fija cómo auditan los
   certificadores. CONFIRMADO (ficha iso.org).
5. **La propia SPDP recomienda ISO/IEC 27001 y 27701** en su Guía de riesgos v2
   (pp. 11 y 31) y pone como ejemplos el mínimo privilegio (27002 5.15) y el borrado.
   CONFIRMADO. Eso vuelve defendible usar estas normas en la tesis.
6. **El encargo de tratamiento no es transferencia** (LOPDP Art. 34; Res.
   SPDP-SPD-2026-0004-R Art. 23). Alojar la base en Canadá con Supabase como
   sub-encargado **no exige** cláusulas modelo ni autorización; sí exige contrato,
   lista de sub-encargados y aviso en la política. CONFIRMADO (texto) / PROBABLE
   (aplicación a la nube; no hay criterio de la SPDP sobre hosting extranjero).
7. Las **cláusulas modelo responsable–encargado de la RIPD no aplican** en Ecuador
   (Art. 23) pero usarlas es «buena práctica» (Art. 24). CONFIRMADO.
8. **Res. 2026-0040-R** (vulneraciones): firmada el 9-sep-2026; RO 1.er Supl. 376
   del 24-sep-2026 (PROBABLE). Confirma 2 días encargado→responsable por correo
   (Art. 11), 5 días término al SISPDP (Art. 8 y 11), contenido mínimo al titular
   (Art. 10). CONFIRMADO (PDF firmado).
9. **Registro Nacional de Protección de Datos:** la Res. 2026-0004-R (Disp. Trans.
   Cuarta) dio 12 meses desde el 13-feb-2026 para implementarlo. El SISPDP hoy
   registra DPD, apoderados y vulneraciones; **no encontré** el módulo de bases de
   datos. CONFIRMADO (plazo) / DUDOSO (si ya abrió).
10. **No existe lista de países adecuados** emitida por la SPDP; solo la CAN por
    mandato comunitario (Art. 59). Canadá y EE. UU. no están declarados. PROBABLE.
11. La plataforma corre en **dos países**: base en `ca-central-1` (Canadá) y
    funciones de Vercel por defecto en `iad1` (EE. UU.). La política debe nombrar
    ambos. CONFIRMADO que la base está en `ca-central-1` (`docs/02`, `docs/08`) y
    que Vercel usa `iad1` por defecto en proyectos nuevos (docs de Vercel) / DUDOSO
    la región real configurada en este proyecto (no consta en `docs/08`; ver
    pendiente 11).
12. En la tesis se puede decir «**alineado con** ISO/IEC 27001:2022, 27002:2022 y
    27701:2025» con una matriz de controles y evidencias; **no** «certificado» ni
    «cumple la LOPDP» mientras falten RAT, EIPD, contrato de encargo, inscripción y
    revisión legal (P4 de `docs/21`).

---

## 1. Qué edición rige y qué cambió

| Punto | Dato | Fuente | Marca |
|---|---|---|---|
| Norma vigente | ISO/IEC 27701:2025, «Information security, cybersecurity and privacy protection — Privacy information management systems — Requirements and guidance». Edición 2, 2025-10, 64 pp., ICS 35.030, comité ISO/IEC JTC 1/SC 27, CHF 225 | ficha iso.org/standard/27701 (vista en resultados; 403 directo); EVS: «Valid from 14.10.2025»; SIS: 64 pp. | CONFIRMADO (título, edición, mes) / PROBABLE (día 14: EVS, A-LIGN, Amtivo; UKAS dice 31-oct-2025) / PROBABLE (64 pp.: SIS) |
| Edición anterior | ISO/IEC 27701:2019, cancelada / reemplazada | ficha iso.org; EVS (historial) | CONFIRMADO |
| Adopción europea | EN ISO/IEC 27701:2025 aprobada por CEN el 4-ago-2025; sustituye a EN ISO/IEC 27701:2021 | EVS | PROBABLE |
| Tipo | Norma de sistema de gestión «tipo A» (certificable), independiente de 27001/27002 | BSI (knowledge.bsigroup.com); DNV | PROBABLE |
| Estructura | Cláusulas 4–10 con la estructura armonizada de ISO (contexto, liderazgo, planificación, apoyo, operación, evaluación, mejora). Evaluación de riesgos de privacidad propia en la cláusula 6; declaración de aplicabilidad (SoA) propia sobre el Anexo A | isms.online (comparación 2025 vs 2019); BSI; Coalfire | PROBABLE |
| Anexos | A: controles (Tablas A.1, A.2, A.3). B: guía de implementación (normativa, en «should»). C: mapeo a ISO/IEC 29100. D: mapeo al RGPD. E: mapeo a ISO/IEC 27018 y 29151. F: correspondencia con la edición 2019 | isms.online; BSI | PROBABLE |
| Número de controles | 31 + 18 + 29 = 78 (isms.online, SGS) frente a 34 + 21 + 31 = 86 (BSI). Las listas de isms.online que leí suman exactamente 31, 18 y 29 | isms.online; BSI | DUDOSO (el total) |
| Controles nuevos o ampliados | A.1.3.11 toma de decisiones automatizada; A.1.4.6 desidentificación y borrado; A.3.27 ciclo de desarrollo seguro; A.1.2.9 y A.2.2.7 registros del tratamiento (más explícitos) | isms.online | PROBABLE |
| Clima | Las cláusulas 4.1 y 4.2 piden considerar el cambio climático (igual que la enmienda 2024 de las normas de gestión ISO) | isms.online | PROBABLE |
| Certificación sin 27001 | Sí: BSI dice que se puede implementar y auditar sin certificado 27001; combinarla con 27001 es opcional | BSI; Brand Compliance; isms.online | PROBABLE |
| Transición | Tres años desde la publicación; los certificados 2019 caducan en **octubre de 2028** (Brand Compliance: 1-oct-2028; Coalfire y CottGroup: 31-oct-2028; isms.online: «octubre 2028»; A-LIGN pide completar la auditoría de transición con ellos antes del 30-jun-2028). UKAS publicó un boletín técnico de transición el 18-mar-2026 (no pude leerlo: 403); según resúmenes de la verificación del 2026-10-09, UKAS da dos años a los **organismos de certificación** para demostrar conformidad (hasta 31-oct-2027), que es un plazo distinto al de los certificados. Pasos: análisis de brechas con el Anexo F, SoA nueva, auditoría interna, auditoría de transición | varias | PROBABLE (mes) / DUDOSO (día exacto) |
| Norma para certificadores | ISO/IEC 27706:2025 (edición 1, oct-2025, 24 pp., CHF 135) reemplaza a ISO/IEC TS 27006-2:2021: requisitos para los organismos que auditan y certifican un PIMS según 27701, además de ISO/IEC 17021-1 | ficha iso.org/standard/27706 (vista en resultados); catálogo SCC Canadá (publicada 2025-10-13); portal de normas de Bahréin (aprobada 14-oct-2025) | CONFIRMADO (existencia, edición, mes; catálogos de organismos nacionales de normalización) / PROBABLE (día exacto: 13 vs 14 de octubre) |
| Norma hermana para nube | ISO/IEC 27018:2025 (edición 3, ago-2025): protección de PII en nubes públicas que actúan como encargados; alineada con 27002:2022 y con nuevo Anexo B | ficha iso.org/standard/27018 (vista en resultados) | CONFIRMADO |

**Edición 2019, para la comparación (títulos públicos).** Cláusula 5: requisitos
PIMS relacionados con ISO/IEC 27001. Cláusula 6: guía PIMS relacionada con
ISO/IEC 27002. Cláusula 7: guía adicional para responsables (PII controllers).
Cláusula 8: guía adicional para encargados (PII processors). Anexo A: controles
para responsables (A.7.2 a A.7.5). Anexo B: controles para encargados (B.8.2 a
B.8.5). Anexos C–F: mapeos a 29100, RGPD, 27018/29151 y guía para aplicar 27701
sobre 27001/27002. PROBABLE (Wikipedia, que cita la tabla de contenidos del OBP
de ISO; isms.online).

**Qué significa para el proyecto.** Con la 2019 habría sido obligatorio tener
primero un SGSI 27001 completo. Con la 2025, un PIMS «pequeño» con cláusulas 4–10,
evaluación de riesgos de privacidad, SoA y los controles del Anexo A es un sistema
completo por sí mismo. Para una tesis eso permite construir la documentación como
si fuera un PIMS sin prometer certificación.

---

## 2. Requisitos para responsable (A.1), encargado (A.2) y compartidos (A.3)

Títulos tomados de isms.online (PROBABLE en cuanto a numeración exacta; la
numeración salta el «.1» de cada grupo, que parece ser el objetivo del grupo).
Hay que verificarlos contra la norma comprada antes de citarlos como texto oficial.

### 2.1 Tabla A.1 · controles para el **responsable** (31)

| Grupo | Controles (número · título oficial en inglés) |
|---|---|
| A.1.2 Condiciones para la recogida y el tratamiento | A.1.2.2 Identify and document purpose · A.1.2.3 Identify lawful basis · A.1.2.4 Determine consent · A.1.2.5 Obtain and record consent · A.1.2.6 Privacy impact assessment · A.1.2.7 Contracts with PII processors · A.1.2.8 Joint PII controller · A.1.2.9 Records related to processing PII |
| A.1.3 Obligaciones con los titulares | A.1.3.2 Obligations to PII principals · A.1.3.3 Determining information for PII principals · A.1.3.4 Providing information to PII principals · A.1.3.5 Modify or withdraw consent · A.1.3.6 Object to PII processing · A.1.3.7 Access, correction or erasure · A.1.3.8 Obligations to inform third parties · A.1.3.9 Providing copy of PII processed · A.1.3.10 Handling requests · A.1.3.11 Automated decision making |
| A.1.4 Privacidad desde el diseño y por defecto | A.1.4.2 Limit collection · A.1.4.3 Limit processing · A.1.4.4 Accuracy and quality · A.1.4.5 PII minimization objectives · A.1.4.6 PII de-identification and deletion · A.1.4.7 Temporary files · A.1.4.8 Retention · A.1.4.9 Disposal · A.1.4.10 PII transmission controls |
| A.1.5 Compartición, transferencia y comunicación | A.1.5.2 Basis for PII transfer between jurisdictions · A.1.5.3 Countries and international organizations for PII transfer · A.1.5.4 Records of transfer of PII · A.1.5.5 Records of PII disclosures to third parties |

### 2.2 Tabla A.2 · controles para el **encargado** (18)

| Grupo | Controles |
|---|---|
| A.2.2 Condiciones para la recogida y el tratamiento | A.2.2.2 Customer agreement · A.2.2.3 Organization's purposes · A.2.2.4 Marketing and advertising use · A.2.2.5 Infringing instruction · A.2.2.6 Customer obligations · A.2.2.7 Records related to processing PII |
| A.2.3 Obligaciones con los titulares | A.2.3.2 Comply with obligations to PII principals |
| A.2.4 Privacidad desde el diseño y por defecto | A.2.4.2 Temporary files · A.2.4.3 Return, transfer or disposal of PII · A.2.4.4 PII transmission controls |
| A.2.5 Compartición, transferencia y comunicación | A.2.5.2 Basis for PII transfer between jurisdictions · A.2.5.3 Countries and international organizations for PII transfer · A.2.5.4 Records of PII disclosures · A.2.5.5 Notification of PII disclosure requests · A.2.5.6 Legally binding PII disclosures · A.2.5.7 Disclosure of subcontractors used to process PII · A.2.5.8 Engagement of a subcontractor to process PII · A.2.5.9 Change of subcontractor to process PII |

### 2.3 Tabla A.3 · controles **compartidos** (29), alineados con ISO/IEC 27002:2022

A.3.3 Policies for information security · A.3.4 Information security roles and
responsibilities · A.3.5 Classification of information · A.3.6 Labelling of
information · A.3.7 Information transfer · A.3.8 Identity management · A.3.9 Access
rights · A.3.10 Addressing information security within supplier agreements ·
A.3.11 Incident management planning and preparation · A.3.12 Response to
information security incidents · A.3.13 Legal, statutory, regulatory and
contractual requirements · A.3.14 Protection of records · A.3.15 Independent review
of information security · A.3.16 Compliance with policies, rules and standards ·
A.3.17 Information security awareness, education and training · A.3.18
Confidentiality or non-disclosure agreements · A.3.19 Clear desk and clear screen ·
A.3.20 Storage media · A.3.21 Secure disposal or re-use of equipment · A.3.22 User
endpoint devices · A.3.23 Secure authentication · A.3.24 Information backup ·
A.3.25 Logging · A.3.26 Use of cryptography · A.3.27 Secure development life cycle ·
A.3.28 Application security requirements · A.3.29 Secure system architecture and
engineering principles · A.3.30 Outsourced development · A.3.31 Test information.

**Dónde encaja cada actor del producto.** El restaurante (tenant) es responsable:
le tocan A.1 y A.3. Quien opera el SaaS es encargado: A.2 y A.3. El Ojo del Amo,
como primer cliente y a la vez dueño del sistema, cumple **los dos papeles** y por
eso la matriz de abajo cubre A.1, A.2 y A.3.

---

## 3. Tabla de cruce LOPDP ↔ ISO/IEC 27701:2025 / 27002:2022 ↔ evidencia del sistema

Columnas: la obligación (con su artículo), el control 27701:2025 que la cubre,
el control 27002:2022 relacionado (títulos oficiales, 93 controles en 4 temas:
CONFIRMADO vía isms.online), la evidencia que el sistema ya produce o debe
producir, y el estado real hoy. «Hoy» se refiere al repositorio al 2026-10-09
(`docs/02`, `docs/11`, `docs/21`, `lib/legal.ts`, migración
`20261009160000_fase4_lopdp_consentimiento_y_retencion.sql`).

| Obligación LOPDP / RGLOPDP | Control 27701:2025 | 27002:2022 | Evidencia que produce (o debe producir) el sistema | Estado hoy | Marca |
|---|---|---|---|---|---|
| **Bases legítimas** (Art. 7; interés legítimo con ponderación, Res. 0041 Arts. 6 y 18) | A.1.2.2 propósito · A.1.2.3 base lícita · A.1.2.4/A.1.2.5 consentimiento | 5.31 requisitos legales · 5.34 privacidad y protección de PII | Columna `legal_basis` por tratamiento en el RAT; `profiles.consent_version/consent_at` y `orders.consent_version/consent_at` (prueba de qué política se aceptó); `health_consent_at` para alergias; registro de ponderaciones (nota PD R13) | Consentimiento y dato de salud: **hecho** (Fase 4). RAT con base por finalidad: pendiente (G01) | CONFIRMADO (código) |
| **Información al titular** (Art. 12, numerales 1–17, incl. 12.4 conservación, 12.8–9 contacto y DPD, 12.10 transferencias y garantías, 12.17 perfiles) | A.1.3.3 determinar la información · A.1.3.4 entregarla | 5.34 | `app/(public)/privacidad` y `terminos` con textos en `messages/es.json` (`legal.*`), `PRIVACY_VERSION` en `lib/legal.ts`; versiones v1.1 (H07), v2 (H18), v3 (H27). La v1.1 debe nombrar sub-encargados y países (Canadá, EE. UU.) | Política v1 publicada; `legalName`, `ruc`, `privacyEmail` en `null` hasta que el dueño los confirme | CONFIRMADO |
| **Derechos** (Arts. 13–20: acceso 15 días, rectificación, eliminación, oposición, portabilidad, suspensión, no decisiones automatizadas; RGLOPDP Arts. 14–16 registro de solicitudes) | A.1.3.5 a A.1.3.11 · A.2.3.2 (el encargado asiste) | 5.34 · 8.10 borrado · 8.11 enmascaramiento | `export_my_data()` (acceso y portabilidad desde «Mi cuenta»); tabla `data_subject_requests` con vencimiento a 15 días y bitácora (nota DE R15); el encargado avisa al responsable en 2 días (Res. 0006 Anexo I, modelo 2, x.3) | Exportación: **hecha**. Tabla de solicitudes y flujo de 15 días: pendiente | CONFIRMADO |
| **Registro de actividades (RAT)** (RGLOPDP Art. 38: obligatorio para responsables con **cien o más trabajadores**; Art. 39: también con menos si el tratamiento entraña riesgo, **no es ocasional** o incluye categorías especiales, por lo que un restaurante que trata clientes y empleados de forma continua **probablemente** está obligado, como ya concluye la nota PD; el encargado lo lleva **cuando el responsable está obligado**, Art. 44; actualización anual, Res. 2026-0005 Art. 6) | A.1.2.9 · A.2.2.7 records related to processing PII · A.2.5.4 records of disclosures | 5.9 inventario · 5.12 clasificación · 5.33 protección de registros | RAT generado desde la configuración del tenant con los 9 campos del Art. 38 (nota PD R20); registro de comunicaciones (R15); exportable para la SPDP | Pendiente (G01/H07) | CONFIRMADO (norma) |
| **Análisis de riesgos y EIPD** (Arts. 40–42; RGLOPDP Arts. 29–32: previa, presentada a la SPDP, 4 contenidos mínimos; consulta con respuesta en 5 días término, Art. 31) | A.1.2.6 privacy impact assessment; cláusula 6 (evaluación de riesgos de privacidad) | 5.7 inteligencia de amenazas · 8.8 gestión de vulnerabilidades | Documento de riesgos con la metodología de la Guía v2 (cap. I obligatorio); EIPD antes de biometría, geolocalización, videovigilancia o si el MTGE da «gran escala» (nota PD R21; nota DE R16); `npm audit` y Dependabot como evidencia técnica (docs/11 §SEC) | Pendiente; docs/11 es un insumo | CONFIRMADO |
| **Delegado (DPD)** (Art. 48; RGLOPDP Arts. 49–57; Res. 2025-0028-R Art. 10.13 prestadores de TI; Oficio SPDP-IRD-2026-0283-O) | Cláusula 5.3 roles · A.3.4 roles y responsabilidades | 5.2 roles · 5.4 responsabilidades de la dirección | Acta de designación, registro en el SISPDP, contacto en la política (Art. 12.9). Decisión documentada de por qué sí o no (consulta formal, RGLOPDP Art. 53) | Pendiente. Ver nota DE §5.3: el SaaS como prestador de TI **probablemente** necesita DPD propio | PROBABLE |
| **Seguridad** (Art. 37: estado de la técnica, verificación continua, evidenciar que mitigan; 37.4 «podrán acogerse a estándares internacionales»; RGLOPDP Arts. 33–36) | A.3.8 identidad · A.3.9 accesos · A.3.23 autenticación segura · A.3.25 logging · A.3.26 criptografía · A.3.27–A.3.29 desarrollo seguro · A.3.24 respaldo | 5.15–5.18 acceso · 8.2 privilegios · 8.3 restricción · 8.5 autenticación · 8.15 logging · 8.16 monitoreo · 8.24 criptografía · 8.25–8.29 desarrollo · 8.31 separación de entornos · 8.32 cambios · 8.13 respaldo | RLS en 11/11 tablas, 13/13 funciones `SECURITY DEFINER` con `search_path`, revoke/grant explícito (docs/11 §métricas); cifrado AES-256 en reposo y TLS 1.2+ (Supabase DPA Sch. 1; Vercel DPA); MFA TOTP con `aal2` exigido en Postgres (nota PD R16); `audit_log` solo inserción (R17); cabeceras HTTP (docs/11 SEC); `npm run check` y pre-commit como ciclo seguro | RLS y funciones: **hecho**. MFA, bitácora inmutable, cabeceras: pendientes (docs/12 fases 5+) | CONFIRMADO |
| **Notificación de vulneraciones** (Arts. 43–46; RGLOPDP Arts. 24–28; Res. 2026-0040 Arts. 8–13) | A.3.11 preparación · A.3.12 respuesta · A.2.2.6 obligaciones con el cliente (avisar) | 5.24 preparación · 5.25 evaluación · 5.26 respuesta · 5.27 aprender · 5.28 evidencia | Runbook con plazos 2 (encargado→tenant, por correo salvo otro canal en el contrato) / 5 término (tenant→SISPDP) / 3 término (titulares) y plantilla con los 8 campos del RGLOPDP Art. 26; registro interno de incidentes; canal de contacto del tenant guardado en su ficha | Pendiente (nota PD R19, nota DE R19) | CONFIRMADO |
| **Encargado y contrato** (Art. 34: contrato con instrucciones, sin otros fines, «ni los transferirá ni comunicará **ni siquiera para su conservación** a otras personas»; RGLOPDP Arts. 40–47; Res. 0006 Art. 4 y Anexo I modelo 2; Oficio SPDP-IRD-2026-0112-O) | A.1.2.7 contracts with PII processors · A.2.2.2 customer agreement · A.2.2.5 infringing instruction · A.2.5.7–A.2.5.9 subcontratistas · A.2.4.3 devolución o disposición | 5.19–5.23 proveedores y nube · 5.14 transferencia de información | Contrato de encargo por tenant (plantilla de §5), lista pública de sub-encargados con país, aviso de cambios con derecho de objeción, acta de devolución o borrado en 5 días término (Res. 0030 Art. 24; nota PD R1) | Pendiente (R1 de la nota PD; H07 «Configuración») | CONFIRMADO |
| **Transferencias internacionales** (Arts. 55–61; RGLOPDP Arts. 71–78; Res. 2026-0004 Arts. 4, 18, 20–27, 59–66) | A.1.5.2/A.1.5.3 · A.2.5.2/A.2.5.3 base y países · A.1.5.4 registro de transferencias | 5.14 · 5.31 | Campo «ubicación» por sub-encargado en el RAT; si algún día hay transferencia real (destinatario que decide fines: franquicia en otro país, proveedor de IA que use datos para sí), CCM de la RIPD (Anexo 1 de la Res. 2026-0004) + inscripción o reporte anual (Art. 64) + 3 años de documentación (Art. 4) | Hoy no hay transferencia (ver §5.3); sí hay encargados en Canadá y EE. UU. que la política debe nombrar | CONFIRMADO (texto) / PROBABLE (aplicación) |
| **Confidencialidad del personal** (Art. 47.10 responsable; Art. 70.3 encargado; infracción grave 68.9) | A.3.18 confidentiality or NDA · A.3.17 concienciación | 6.6 acuerdos de confidencialidad · 6.3 formación · 6.2 términos de empleo | Acuerdo aceptado antes del acceso, versión y fecha guardadas, renovación anual; sin aceptación vigente la RLS niega el acceso (nota PD R22) | Pendiente | CONFIRMADO |
| **Registro Nacional de Protección de Datos** (Art. 51: 9 datos; RGLOPDP Arts. 84–86: por cada base o tratamiento, 10 días término desde el inicio) | A.1.2.9 (los mismos registros sirven de insumo) | 5.31 | El RAT exporta los 9 datos del Art. 51 en el formato que pida el SISPDP | El registro no parece operar aún para bases privadas (§4.6) | CONFIRMADO (norma) / DUDOSO (operación) |
| **Privacidad desde el diseño y por defecto** (Art. 39; RGLOPDP Arts. 59–60: datos no accesibles «a un número indefinido de personas»; infracción leve 67.2) | A.1.4.2–A.1.4.5 limitar recogida y tratamiento, minimización · A.1.4.7/A.2.4.2 archivos temporales | 8.3 · 8.11 · 8.12 DLP | Módulos apagados por defecto (nota PD R4); `handle_new_user` retira teléfono y cédula de los metadatos de Auth; bucket privado y URL firmadas de 60 s (nota DE §8); sin datos de terceros en el bundle (docs/11 SEC) | Parte hecha (Fase 4); el resto por módulo | CONFIRMADO |
| **Conservación y borrado** (Art. 10.i; Res. 0030 bloqueo y eliminación; comprobantes 7 años) | A.1.4.8 retention · A.1.4.9 disposal · A.1.4.6 de-identification and deletion | 8.10 borrado · 5.33 registros | `CONTACT_RETENTION_DAYS = 90`, `BILLING_RETENTION_YEARS = 7`, `orders.anonymized_at`, índice `orders_retention_idx`; job `pg_cron` (H08) y columnas `retention_until` / `legal_hold` (nota DE R1, R13) | Constantes y columnas: **hechas**; job: pendiente (H08) | CONFIRMADO |
| **Comunicaciones a autoridades** (Art. 36.3; Art. 11 proporcionalidad) | A.1.5.5 · A.2.5.4–A.2.5.6 registros y comunicaciones legalmente vinculantes | 5.28 evidencia · 5.31 | Submódulo de requerimientos con oficio, alcance, aprobador y hash del archivo entregado (nota PD R14) | Pendiente (G06) | CONFIRMADO |
| **Decisiones automatizadas e IA** (Art. 20; Art. 12.17; Res. 2026-0009-R sobre sistemas de IA, existe en el índice de la SPDP pero no la leí) | A.1.3.11 automated decision making | 5.34 | Marcar en el RAT cada uso de IA (módulos de marketing y analítica de `docs/16`); sin decisiones con efecto jurídico sin intervención humana | No hay IA en producción | CONFIRMADO (Art. 20) / DUDOSO (Res. 0009) |

**Lectura rápida.** Lo que ya está hecho vive en la capa de datos (RLS, funciones,
consentimiento, exportación, retención). Lo que falta es casi todo **documental y
organizativo**: RAT, EIPD, DPD, contrato de encargo, runbook, acuerdos de
confidencialidad, política v1.1. Eso es exactamente lo que un PIMS 27701 llama
«cláusulas 4 a 10»: contexto, roles, riesgos, competencia, operación, medición y
mejora. Conviene que la hoja de ruta (`docs/21`) le ponga una fase propia.

---

## 4. Guías y resoluciones de la SPDP sobre seguridad (fecha, URL, estado)

### 4.1 Res. SPDP-SPD-2025-0003-R · Guía de gestión de riesgos y EIPD (v1 y v2)

- **v1:** firmada el 29-abr-2025; RO 4.º Supl. 41 del 19-may-2025 (PROBABLE, NMS).
  Capítulo I (principios) obligatorio; capítulo II (procedimiento) orientativo
  (nota PD, CONFIRMADO). Preveía revisión técnica a los 12 meses. PROBABLE.
- **v2:** PDF de 118 páginas en
  https://spdp.gob.ec/wp-content/uploads/2026/03/ggrispdp2026v2.pdf, elaborado por
  la Intendencia de Innovación Tecnológica (IIT). CONFIRMADO (leído). **Qué
  resolución aprobó la v2:** la nota DE cita «Res. 2026-0012-R, RO 254 del
  30-mar-2026»; yo **no lo pude confirmar** (no aparece en el índice de resoluciones
  de la SPDP ni en búsquedas; una ficha de la SMV de Perú la fecha el 7-abr-2026).
  DUDOSO.
- **Lo que dice de ISO (CONFIRMADO, texto leído):**
  - p. 11 (§6.3, auditorías organizacionales): recomienda que las políticas de
    seguridad «se fundamenten en normas y modelos tales como la ISO/IEC 27001,
    ISO/IEC 27702, ISO/IEC 27005, COBIT, FAIR, FAIR-CAM». *No existe una norma
    «27702»: parece errata por 27701 o 27002.* DUDOSO (la errata).
  - p. 31 (vulnerabilidades organizacionales): «es recomendable utilizar, como guía,
    normas de buenas prácticas como la ISO/IEC 27001, ISO/IEC 27701»; ISO/IEC 42001
    para IA; PCI-DSS para tarjetas. Pone de ejemplo el mínimo privilegio de la
    «cláusula 5.15 (a) de ISO/IEC 27002:2022» y el borrado de información que
    atribuye a «Anexo 1 cláusula 8.13» de 27001:2022. *El título oficial de 8.13 es
    «Information backup»; el de borrado es 8.10 «Information deletion». Parece
    errata.* DUDOSO (la errata).
  - §4.1: la EIPD es obligatoria en los casos del Art. 42, pero «se recomienda
    realizar la evaluación de impacto por defecto en cualquier tratamiento».
  - Ejemplo de EIPD (p. ~85): lista como estándares aplicables «ISO/IEC 27701,
    DAMA-DMBOK, ISO/IEC 27001, ISO/IEC 27002, Modelo FAIR, FAIR-CAM, FAIR-TAM,
    OWASP ASVS, CoBiT 19, PCI-DSS, DoD 5220.22»; y NIST SP 800-88 para borrado.
  - La guía **no fija** MFA ni bitácoras como obligación; los trata dentro del
    análisis de riesgos. El MFA y la «trazabilidad de accesos» aparecen como
    ejemplos en la Res. 0041 (abajo).
- **Para la tesis:** la autoridad ecuatoriana nombra 27001, 27701, 27002, 27005 y
  OWASP ASVS como referencia. Esa es la cita que justifica el marco elegido.

### 4.2 Res. SPDP-SPD-2025-0041-R · interés legítimo (7-nov-2025)

CONFIRMADO (PDF firmado leído). Lo nuevo frente a la nota PD:
- **Anexo, sección «Tipos de medidas de seguridad»** (p. 9 del anexo): técnicas
  («cifrado de datos en tránsito y en reposo», «seudonimización o anonimización»,
  «autenticación multifactor para acceso», «registro y trazabilidad de accesos»);
  organizativas (políticas, «capacitación específica del personal con acceso»);
  administrativas (control de uso); jurídicas («cláusulas de confidencialidad con
  proveedores», «acuerdos de encargo de tratamiento que incluyan medidas
  específicas»). Es la lista más concreta que ha publicado la SPDP y calza con
  A.3.23, A.3.25, A.3.26, A.3.17, A.3.18 y A.3.10 de la 27701:2025.
- Art. 18: registro «ordenado, accesible y actualizado» de todas las ponderaciones,
  disponible para el titular y la SPDP; revisión obligatoria cada año; pierde
  validez si cambia finalidad, categoría, titulares o riesgos.
- Anexo (firma): la ponderación y sus anexos se conservan **mínimo 5 años, o la
  duración del tratamiento más 2 años, lo que sea mayor**. *Verificación 2026-10-09:*
  esa frase **no aparece** en el texto extraído del PDF firmado (se buscó «cinco»,
  «(5)», «dos (2)», «lo que sea mayor»); puede estar en una tabla o imagen del anexo
  que la extracción no recoge. Queda DUDOSO hasta releer el anexo en un visor.
- Art. 11 (mercadotecnia directa): sin NNA ni datos sensibles; solo relación previa
  o expectativa razonable; aviso previo en español; segmentación y perfiles solo
  sin efectos jurídicos significativos; mecanismo de oposición «en cada
  comunicación», gratuito y con efecto inmediato.

### 4.3 Res. SPDP-SPD-2026-0040-R · norma técnica de notificación de vulneraciones

- **Firma:** 9-sep-2026. **Vigencia:** desde su publicación en el RO (Disp. Final).
  CONFIRMADO (PDF firmado, 7 páginas). **RO:** 1.er Supl. 376 del 24-sep-2026 según
  Lexis y NMS. PROBABLE. Esto cambia el estado de la nota PD («publicación no
  verificada») a PROBABLE-publicada.
- Art. 3: definiciones. 3.1 «incidente» = evento que vulneró o probablemente vulnere
  confidencialidad, integridad o disponibilidad. 3.2 **AIxSPDP**: sistema experto
  de la SPDP con IA «agéntica con intervención humana» para triaje; no toma
  decisiones automatizadas. 3.3 **SISPDP** = Sistema Nacional de Registro de Datos
  Personales en https://servicios.spdp.gob.ec.
- Arts. 4–5: tres tipos (confidencialidad, integridad, disponibilidad) y dimensiones
  (temporal, permanente, irreversible). Las de confidencialidad son «esencialmente
  permanentes».
- Art. 6: se notifica cuando hay riesgo para derechos y libertades (concuerda con
  RGLOPDP Art. 24, que da 4 causales).
- Art. 8: el responsable notifica por el SISPDP; **la ausencia de notificación es
  infracción grave**; solo si el sistema no está disponible se admiten otros
  canales oficiales.
- Art. 9.4: no notificar a los titulares también es infracción grave.
- Art. 10: notificación al titular en lenguaje claro con, al menos, naturaleza,
  fecha o periodo estimado, medidas adoptadas y recomendaciones; por los canales
  habituales (web, correo, mensaje directo); medio masivo solo si no hay canal.
- **Art. 11:** encargado → responsable en **máximo dos días**, con la información
  del RGLOPDP, **por correo electrónico salvo que el contrato de encargo fije otro
  medio**; el responsable notifica a la SPDP en **cinco días término** desde que
  recibe la comunicación.
- Arts. 12–16: formulario en https://servicios.spdp.gob.ec; constancia automática
  por correo; triaje por AIxSPDP, revisión humana de la IIT; remisión a Control y
  Sanción con informe motivado o estado de «monitoreo».
- Disp. Generales: la SPDP publicará sus modelos de riesgo en 6 meses; y dice que
  los mantendrá según su propio «sistema de gestión de protección de datos
  personales (PIMS)» y su «SGSI». (La propia autoridad usa el vocabulario 27701/
  27001.)
- Trámite oficial en gob.ec (actualizado 2026-05-21): en línea, gratuito, resultado
  «respuesta oficial de la SPDP». CONFIRMADO.
- **Qué debe hacer el sistema:** guardar en la ficha de cada tenant el correo (o el
  canal pactado) para avisos de incidentes; runbook con los 8 campos del RGLOPDP
  Art. 26 (el encargado entrega todo menos la evaluación de riesgo, Art. 27);
  plantilla para titulares con los 4 contenidos del Art. 10.

### 4.4 Res. SPDP-SPD-2026-0005-R · tratamiento a gran escala (MTGE)

Firmada el 2-feb-2026; RO 1.er Supl. 231 del 25-feb-2026 (PROBABLE, Lexis). Texto
CONFIRMADO en la nota DE (§5.2). Lo nuevo: el Oficio SPDP-IRD-2026-0221-O (según
NMS, 11-may-2026) aclara que el MTGE se aplica **por tratamiento**, sin consolidar
bases distintas, y que tratar datos sensibles **no implica por sí solo** gran
escala. PROBABLE. ECIJA publicó una calculadora gratuita. PROBABLE. La
inconsistencia entre el Art. 11.2 y la fórmula sigue DUDOSA (nota PD §5.3).

### 4.5 Res. SPDP-SPD-2026-0004-R · transferencias nacionales e internacionales

- **Firma:** 28-ene-2026. **RO:** Tercer Suplemento N.º 225, viernes 13-feb-2026,
  49 páginas. **Vigencia:** desde la publicación. CONFIRMADO (leí el RO completo,
  copia de la Corte Constitucional). Esto cierra el pendiente 7 de la nota PD.
- Art. 2: obliga a responsables y a los encargados que transfieran «a nombre y por
  cuenta del responsable».
- Art. 4: conservar **al menos 3 años** la documentación que acredite la legalidad
  de cada transferencia (contratos, EIPD, medidas).
- Arts. 6–10 (nacionales): finalidad, base, consentimiento salvo excepción; el
  destinatario se vuelve responsable (Art. 10).
- Arts. 11–17: procedimiento para declarar «nivel adecuado» (vigencia máxima 4 años,
  revisión anual, inscripción en el Registro Nacional).
- Art. 18: a países adecuados, el responsable (y el encargado que transfiera por
  él) verifica la lista, pacta medidas, **lleva registro de transferencias**,
  informa a los titulares y las inscribe en el Registro Nacional.
- Art. 20: garantías adecuadas = cláusulas tipo reconocidas por la SPDP (20.1),
  normas corporativas vinculantes (20.2), códigos de conducta (20.3), certificación
  por entidades acreditadas (20.4). Art. 21: 7 condiciones, entre ellas aceptar la
  jurisdicción ecuatoriana (21.6).
- Art. 22: la SPDP reconoce como propias las **CCM de la RIPD** «responsable a
  responsable» (Anexo 1).
- **Art. 23: «el encargo de tratamiento no constituye una transferencia ni
  comunicación de datos personales. En consecuencia, las CCM entre responsables y
  encargados, emitidas por la RIPD, no son aplicables en la República del
  Ecuador».** Art. 24: usarlas en un encargo es «buena práctica».
- Art. 59: la CAN (Decisión 897) cuenta como nivel adecuado automático.
- Art. 64: inscripción **individual** (autorizaciones excepcionales e Intra-CAN; 10
  días término antes) o **reporte agregado anual** en el primer trimestre (países
  adecuados o garantías). Art. 65: la inscripción o reporte es requisito de licitud.
- Disp. Trans. Primera y Segunda: transferencias previas se regularizan con
  notificación y plan de adecuación en 12 meses, sin sanción si se cumple.
- **Disp. Trans. Cuarta: «La IIT implementará el Registro Nacional de Datos
  Personales y el portal electrónico correspondiente en un plazo máximo de doce
  (12) meses»** desde la vigencia (→ hasta ~13-feb-2027).
- Relación con la Res. 2025-0024-R (25-jul-2025): esa solo aclaraba qué capítulos
  de la LOPDP y del RGLOPDP se aplican juntos; no vi que la 2026-0004 la derogue.
  PROBABLE (NMS).

### 4.6 Registro Nacional de Protección de Datos: ¿ya opera?

- Norma: LOPDP Art. 51 (9 datos a reportar), RGLOPDP Arts. 84–86 (registro público,
  por cada base o tratamiento, **10 días término** desde el inicio) y Art. 80.2.
  CONFIRMADO.
- Realidad: el índice de resoluciones de la SPDP no tiene ninguna sobre inscripción
  de bases; la Res. 2026-0004 (feb-2026) dice que el registro y su portal **aún
  debían implementarse** en 12 meses. El SISPDP (https://servicios.spdp.gob.ec)
  hoy ofrece registro de DPD (10 159 DPD privados registrados al 31-dic-2025 según
  una publicación de la SPDP reproducida por NMS; PROBABLE), apoderados especiales
  (desde 2024) y vulneraciones. **No encontré** el módulo de bases de datos ni
  reglas de la SPDP para ese reporte (RGLOPDP Art. 85 dice que las dictará). DUDOSO
  (lo más probable: todavía no opera para bases privadas).
- Diseño: generar el RAT con los 9 campos del Art. 51 y el campo de transferencias
  del RGLOPDP Art. 78, para inscribir en 10 días cuando abra el módulo. Cómo se
  cuentan los 10 días para tratamientos que ya existían antes del portal: DUDOSO.

### 4.7 Otras piezas útiles

| Norma | Fecha | Para qué sirve aquí | Marca |
|---|---|---|---|
| Res. SPDP-SPD-2025-0006-R (cláusulas en contratos) | 30-abr-2025; vigente desde la firma | §5 | CONFIRMADO |
| Res. SPDP-SPD-2025-0028-R (reglamento del DPD) | 30-jul-2025; RO 105, 19-ago-2025 | Art. 10.13: prestadores de servicios de TI deben designar DPD; Oficio SPDP-IRD-2026-0283-O (jul-2026) lo lee en sentido amplio: alcanza a quien ofrece TI como responsable o encargado y trata datos, sin umbral de tamaño | PROBABLE (NMS, EY; no vi el PDF oficial) |
| Res. SPDP-SPD-2025-0030-R (seudonimización, bloqueo, eliminación) | 7-ago-2025 | Art. 24: devolución o borrado en 5 días término al terminar el encargo | CONFIRMADO (nota PD) |
| Res. SPDP-SPD-2026-0009-R (sistemas de IA) y 2026-0037-R (reforma) | 2026 | Existen en el índice (https://spdp.gob.ec/resol_ia_02_2026/ y /r37/); la página no trae el PDF. Corrige la nota DE («no se encontró»): existe, pero no la leí | DUDOSO (contenido) |
| Res. SPDP-SPD-2026-0039-R (biometría) | 9-sep-2026 | Nota PD §3.1 | PROBABLE |
| Oficio SPDP-IRD-2026-0112-O (criterios sobre encargados) | feb-2026 | El contrato de encargo es «obligación legal imperativa» (LOPDP 34–35, RGLOPDP 40–41); debe fijar instrucciones, obligaciones, finalidad y duración; quien decide fines y medios es responsable (RGLOPDP 43) | PROBABLE (NMS) |
| Primeras multas (LigaPro y FEF, dic-2025) | | Contexto de aplicación real | PROBABLE (nota PD) |

---

## 5. Contrato de encargo para vender el SaaS

### 5.1 Qué exige la norma (CONFIRMADO salvo marca)

- **LOPDP Art. 34:** el acceso del encargado para prestar un servicio «no se
  considerará transferencia o comunicación»; el tratamiento «deberá estar regulado
  por un contrato» que diga que el encargado sigue las instrucciones del
  responsable, no usa otros fines **y «no los transferirá o comunicará ni siquiera
  para su conservación a otras personas»**. Ese último inciso es el que obliga a
  nombrar a Supabase y Vercel en el contrato: sin autorización expresa, alojar la
  base en un tercero sería un incumplimiento literal.
- **RGLOPDP Art. 41:** contrato escrito con instrucciones y, al menos, objeto,
  duración, naturaleza, finalidad, categorías de datos, titulares, obligaciones y
  responsabilidades del encargado; medidas «equiparables» a las del responsable.
  Art. 42: el encargado asiste en los derechos. Art. 43: si decide fines y medios,
  es responsable. Art. 44: RAT propio. **Art. 45: subcontratar solo si consta
  expresamente en el contrato o con autorización escrita; el tercero asume las
  obligaciones del encargado.** Art. 46: devolver o eliminar al terminar, salvo
  obligación legal. Art. 47: permitir revisión de registros y procesos.
- **Res. 2025-0006-R.** Art. 2: el reglamento es obligatorio; el Anexo I es
  «meramente referencial». Art. 3: las cláusulas «no corresponden a las cláusulas
  tipo, estándar o modelo». **Art. 4 (obligatorio): 12 defectos prohibidos** en
  toda cláusula de datos: ambigüedad; fines no legítimos; sin base; sin
  transparencia (identidad del responsable y del encargado, derechos, fines);
  omitir la responsabilidad por medidas de seguridad; exceso de datos; limitar
  derechos; transferencias sin garantías o sin informar; exenciones de
  responsabilidad; **sin plazo de conservación**; restricciones u omisiones
  esenciales; otros. **Anexo I, modelo 2 (responsable–encargado), x.1 a x.9:**
  finalidad cerrada; garantía del responsable sobre la licitud de los datos;
  obligaciones del encargado (instrucciones, medidas físicas/técnicas/legales/
  administrativas/organizativas, no transferir sin autorización escrita, **avisar
  vulneraciones en 2 días término**, **avisar solicitudes de derechos en 2 días**,
  permitir auditorías con intervalos razonables; si usa los datos para sus fines
  pasa a responsable); **subcontratación solo con autorización previa y escrita**,
  mismas obligaciones para el sub-encargado, el encargado sigue respondiendo si el
  sub-encargado sufre una brecha; **derecho de repetición e indemnidad** del
  responsable contra el encargado; cooperación en los 15 días de los derechos;
  devolución o eliminación segura al terminar, con excepción de conservar
  **bloqueado y en base distinta** lo que exija una obligación legal; conservación
  limitada; confidencialidad con el personal. La cláusula «no exime a las partes de
  suscribir un contrato de encargo».

### 5.2 Cómo queda el contrato del SaaS con cada restaurante (redacción propia)

Estructura mínima, pensada para firmarse al dar de alta un tenant (nota PD R1) y
para generarse desde la ficha del responsable (R2):

1. **Partes y papeles.** Restaurante = responsable; operador del SaaS = encargado.
   Si el restaurante tiene varios RUC, un contrato por responsable (nota PD R3).
2. **Objeto, duración, naturaleza, finalidad, categorías, titulares, obligaciones**
   (RGLOPDP Art. 41, los 7 puntos). Las «instrucciones documentadas» son la
   configuración del tenant y los módulos encendidos; cambiar un interruptor es
   cambiar una instrucción, y queda en la bitácora.
3. **Sub-encargados autorizados (Art. 45), con país y función:**
   - Supabase Pte. Ltd. (Singapur): base de datos, Auth y Storage del proyecto,
     alojados en AWS región `ca-central-1` (Canadá). Su DPA (versión 1, 1-ago-2026)
     dice que si el cliente elige una región, los datos se almacenan y procesan
     «principalmente» allí; usa a su vez AWS, Cloudflare, Google y Fly.io para
     alojamiento, y a Upstash y Vercel para «comunicación con usuarios autorizados y
     soporte», entre otros (lista del 1-jun-2026). CONFIRMADO. *Precisión 2026-10-09:*
     antes se listaba a Upstash y Vercel como alojamiento; la lista los clasifica
     como comunicación/soporte.
   - Vercel Inc. (EE. UU.): ejecución de la aplicación Next.js. Funciones por
     defecto en Washington D. C. (`iad1`) para todo proyecto nuevo; el DPA
     (actualizado 17-mar-2026, vigente 31-mar-2026) dice que sus «instalaciones
     primarias de procesamiento» están en EE. UU. y nombra como alojamiento a AWS,
     Google Cloud y Microsoft Azure; Datadog y Honeycomb figuran en la lista de
     sub-encargados del centro de confianza (security.vercel.com), **no** en el DPA.
     CONFIRMADO (las dos páginas se leyeron). *Precisión 2026-10-09:* antes se
     atribuían los cinco al DPA.
   - Los que se añadan por fase: proveedor de correo (DR25), Sentry (DR8), mapas
     (OpenFreeMap, Photon), motorizados (`docs/21` v1.1).
   - Cláusula de **cambios**: el SaaS avisa al tenant con al menos 30 días (el
     mismo plazo que Supabase da a sus clientes, con objeción en 5 días) y el
     tenant puede objetar o terminar.
4. **Seguridad.** Medidas «equiparables» (Art. 41): RLS por tenant, MFA para roles
   de gerencia, cifrado en reposo y en tránsito del proveedor, bitácora inmutable,
   acceso de emergencia (break-glass) solo con autorización del tenant (nota DE
   §8). Referencia a la lista de medidas de la Res. 0041.
5. **Incidentes.** El SaaS avisa al tenant **≤ 2 días término** por correo o por el
   canal pactado (Res. 2026-0040 Art. 11), con los campos del RGLOPDP Art. 26 salvo
   la evaluación de riesgo (Art. 27). Encadenamiento real: Supabase avisa a su
   cliente «sin demora indebida y, cuando sea factible, dentro de 48 horas»
   (DPA §); Vercel «sin demora indebida» sin horas fijas. El runbook debe contar
   las 48 h dentro de los 2 días. CONFIRMADO (DPA).
6. **Derechos.** El SaaS reenvía al tenant toda solicitud que reciba en 2 días y da
   herramientas (exportación, borrado, bloqueo) para responder en 15 días.
7. **Auditoría.** El tenant puede revisar registros y procesos (RGLOPDP Art. 47); el
   SaaS entrega su bitácora y los informes de sus proveedores (Supabase: SOC 2
   Tipo 2, certificado ISO 27001 y BAA para planes Team/Enterprise; Vercel: SOC 2
   Tipo 2, ISO/IEC 27001:2022, PCI DSS, DPF). Aviso honesto: en el plan gratuito o
   Pro de Supabase el informe SOC 2 no se descarga; los DPA se aceptan al aceptar
   los términos (Supabase, cláusula 12.2). CONFIRMADO (páginas de los proveedores).
8. **Terminación.** Exportación completa al tenant, borrado en **5 días término**
   con acta (Res. 0030 Art. 24), **y declaración de que los respaldos del proveedor
   pueden persistir**: Supabase conserva los datos 30 días tras terminar el acuerdo
   y luego borra, incluidas copias en sub-encargados. Lo que exija la ley (facturas
   7 años) queda bloqueado en base distinta (Anexo I x.7). CONFIRMADO (DPA).
9. **Conservación** por categoría, con plazo escrito (defecto 4.10 de la Res. 0006).
10. **Confidencialidad** del personal del SaaS (LOPDP 70.3) y **repetición e
    indemnidad** (Anexo I x.5).
11. **Transferencias:** declarar que no hay; si el tenant pide un destinatario en
    el extranjero (franquicia, matriz), se activa §5.3.
12. **Región y jurisdicción:** ley y tribunales ecuatorianos; región de datos y
    cómo se avisa si cambia (DR10 de `docs/21`).

### 5.3 ¿Alojar en Canadá (y ejecutar en EE. UU.) es transferencia internacional?

- **Regla:** LOPDP Art. 34 y Res. 2026-0004 Art. 23 dicen que el encargo **no es**
  transferencia ni comunicación. La cadena restaurante → SaaS → Supabase → AWS es
  encargo → sub-encargo → sub-encargo (RGLOPDP Art. 45; definición de
  «sub encargado» en el Anexo 1 de la Res. 2026-0004). Ningún eslabón decide fines
  propios sobre los datos del restaurante, así que no hay «destinatario» que se
  vuelva responsable (Art. 10). **Conclusión: no es transferencia; no hacen falta
  CCM, normas corporativas, certificación ni autorización; no se inscribe en el
  Registro de Transferencias.** CONFIRMADO (texto) / PROBABLE (aplicación: no hay
  pronunciamiento de la SPDP sobre nube extranjera, y el Art. 2 somete a la norma
  a los encargados «que transfieran» por cuenta del responsable, lo que algún
  lector podría estirar al hosting).
- **Pero sí hay cuatro deberes que se mantienen:**
  1. Contrato de encargo que autorice a los sub-encargados y diga dónde están
     (LOPDP 34 «ni siquiera para su conservación»; RGLOPDP 45).
  2. Política de privacidad que informe «destinatarios y sus clases, finalidades y
     garantías» (Art. 12.10) y que diga, en lenguaje llano, que los servidores están
     en Canadá (base) y EE. UU. (aplicación). `docs/21` ya lo prevé («servidores en
     Canadá») para la v1.1; falta añadir EE. UU. por Vercel.
  3. RAT con la ubicación de cada sub-encargado (RGLOPDP 38.6 pide describir
     transferencias a terceros países; aunque no sea transferencia, anotarlo evita
     la discusión).
  4. Evidencia de garantías del sub-encargado, por responsabilidad proactiva
     (LOPDP 10.k): DPA firmado o aceptado, lista de sub-encargados con fecha,
     certificados SOC 2 / ISO 27001, región elegida. Guardarla **3 años** por
     analogía con el Art. 4 de la Res. 2026-0004 (ese plazo es para transferencias;
     aplicarlo aquí es diseño propio). PROBABLE.
- **Qué garantía pediría la Res. 2026-0004 si sí fuera transferencia** (plan B):
  Canadá no tiene declaración de nivel adecuado de la SPDP (no existe lista salvo
  la CAN), así que tocaría «garantías adecuadas» del Art. 20. Las CCM de la RIPD
  solo existen «responsable a responsable» (Art. 22) y las de encargo están
  excluidas (Art. 23); Supabase y Vercel no van a firmar normas corporativas
  ecuatorianas ni tienen certificación acreditada por la SPDP (20.4). Quedaría la
  **autorización excepcional** (LOPDP 59; Res. 2026-0004 Arts. 49–58: análisis de
  riesgos, EIPD, medidas y contrato con sometimiento a jurisdicción ecuatoriana;
  vigencia limitada). Eso sería desproporcionado para un restaurante: por eso
  conviene **una consulta formal a la SPDP** (RGLOPDP Art. 31 y 53; reglamento de
  consultas 2024, reformado por la Res. 2026-0020-R) preguntando si el hosting en
  nube extranjera bajo encargo requiere alguna garantía. Su respuesta obliga al
  consultante. DUDOSO (resultado).
- **Qué sí es transferencia y hay que diseñar:** (a) una cadena con RUC en otro
  país que vea datos de la sucursal ecuatoriana (responsable a responsable → CCM
  del Anexo 1 + reporte anual Art. 64.3 + registro Art. 18.3); (b) un proveedor de
  IA o analítica que use los datos para entrenar o para sus fines (pasa a
  responsable → transferencia); (c) comunicar datos a una autoridad extranjera.
- **Los DPA de Supabase y Vercel** cubren RGPD (SCC 2021/914, UK Addendum, Suiza) y
  no mencionan Ecuador ni la LOPDP. Sirven como evidencia de medidas y de
  obligaciones de sub-encargado, no como «cláusulas tipo reconocidas por la SPDP».
  CONFIRMADO.

---

## 6. Qué se puede afirmar en la tesis con honestidad

**Se puede afirmar (con evidencia en el repositorio o en fuente primaria):**
- «El sistema está **alineado con** ISO/IEC 27001:2022 / 27002:2022 y con la
  estructura de controles de ISO/IEC 27701:2025; la tabla X mapea cada obligación
  de la LOPDP a un control y a la evidencia que lo prueba.» (la matriz de §3 es
  esa tabla; es el equivalente de una declaración de aplicabilidad reducida).
- «La propia SPDP recomienda ISO/IEC 27001 y 27701 como referencia en su Guía de
  gestión de riesgos v2 (pp. 11 y 31) y lista OWASP ASVS entre los estándares
  aplicables a una EIPD.»
- «La seguridad se decide en Postgres: RLS en todas las tablas, funciones
  `SECURITY DEFINER` con `search_path` fijo y privilegios explícitos» (docs/11,
  métricas verificables con `grep`).
- «Los proveedores de infraestructura declaran certificaciones: Supabase SOC 2
  Tipo 2 e ISO 27001; Vercel SOC 2 Tipo 2 e ISO/IEC 27001:2022.» Decir «declaran»
  o «según sus páginas oficiales», porque los certificados no se descargaron.
- «El encargo de tratamiento no constituye transferencia internacional según la
  LOPDP Art. 34 y la Res. SPDP-SPD-2026-0004-R Art. 23; la base se aloja en Canadá
  bajo contrato de encargo y se informa al titular.»
- «El consentimiento, la versión de política aceptada, la retención de contacto a
  90 días, la exportación de datos del titular y el consentimiento separado para
  alergias están implementados en la base» (migración de la Fase 4).

**No se debe afirmar:**
- «Certificado ISO 27001 / 27701» ni «cumple ISO». La certificación la emite un
  organismo acreditado bajo ISO/IEC 27706 (PIMS) o 27006 (SGSI), con auditoría de
  etapas 1 y 2; nada de eso ha ocurrido. Tampoco «conforme a ISO» sin auditoría
  independiente (A.3.15).
- «Cumple la LOPDP» o «sistema de gestión de privacidad implantado». Faltan el RAT,
  el análisis de riesgos y la EIPD presentable, la decisión sobre el DPD, el
  contrato de encargo, los acuerdos de confidencialidad, la política v1.1 revisada
  por la persona experta (P4), la inscripción en el Registro Nacional y el runbook
  de incidentes.
- «Datos alojados en Ecuador» (están en Canadá y la aplicación corre en EE. UU.).
- Que ISO/IEC 27701:2025 «exige» tal control con tal texto: los textos no se
  reproducen y los títulos vienen de fuentes secundarias (PROBABLE).

**Frases sugeridas para la defensa (redacción propia):**
> «Este trabajo no certifica el sistema; lo **alinea** con ISO/IEC 27001:2022,
> 27002:2022 y 27701:2025 y con la LOPDP y su normativa secundaria vigente a
> octubre de 2026. La matriz de controles indica, para cada obligación, el control
> que la cubre, la evidencia técnica o documental que lo prueba y lo que sigue
> pendiente. Las afirmaciones sobre proveedores provienen de sus páginas y acuerdos
> públicos y no fueron auditadas.»

**Límites a declarar en el capítulo de metodología:** las fichas de iso.org se
leyeron de forma indirecta (403); los títulos de los controles 27701:2025 vienen
de isms.online, BSI y SGS y pueden diferir en numeración; la publicación en el RO
de las Res. 2026-0005, 0039 y 0040 se conoce por Lexis y estudios jurídicos; la
operación del Registro Nacional no se pudo verificar.

---

## 7. Puntos DUDOSOS y pendientes

1. **Número total de controles** de 27701:2025 (78 vs 86) y la numeración exacta de
   cada tabla: comprar la norma (CHF 225) o leer el OBP antes de citar números.
2. **Fecha exacta del fin de transición** 2019→2025 (1 vs 31 de octubre de 2028) y
   si el IAF publicó regla propia; el boletín UKAS del 18-mar-2026 no se pudo leer.
   Añadido el 2026-10-09: también es DUDOSO el **día** de publicación de la norma
   (14-oct según EVS/A-LIGN/Amtivo; 31-oct según UKAS; el catálogo ISO solo da
   «2025-10»), y la cláusula de **conservación 5 años / +2 años** de la Res.
   2025-0041 no se localizó en el texto extraído del PDF (§4.2).
3. **Resolución y RO que aprobaron la Guía v2** (¿2026-0012-R, RO 254 del
   30-mar-2026?). Dos erratas probables en la guía («ISO/IEC 27702»; «8.13» por
   «8.10»).
4. **Si el hosting en nube extranjera bajo encargo necesita alguna garantía** de la
   Res. 2026-0004 (el texto dice que no es transferencia; no hay criterio de la
   SPDP). Recomendación: consulta formal (RGLOPDP 31/53).
5. **Si el Registro Nacional ya recibe bases privadas** y cómo cuentan los 10 días
   para tratamientos previos al portal. Plazo de implementación: hasta ~feb-2027.
6. **Res. 2026-0009-R (IA)**: existe, no leída.
7. **Res. 2025-0028-R Art. 10.13** (DPD para prestadores de TI) y el Oficio
   0283-O: vistos solo en NMS y EY; afecta a si el SaaS necesita DPD propio desde el
   primer cliente.
8. **Publicación en el RO** de la Res. 2026-0040-R (1.er Supl. 376, 24-sep-2026) y
   de la 2026-0005-R (1.er Supl. 231, 25-feb-2026): según Lexis y NMS, no vistas en
   el RO.
9. **Guardar 3 años la evidencia de sub-encargados**: es analogía con el Art. 4 de
   la Res. 2026-0004, no una obligación literal.
10. **Lista de países adecuados**: no encontré ninguna declaración de la SPDP;
    conviene revisar el portal cada trimestre (vigilancia normativa, `docs/25`).
11. **Vercel Functions en `iad1`**: `docs/08` no documenta la región de funciones;
    hay que confirmarla en el panel de Vercel y, si se cambia, anotarlo en la
    política.

---

## Fuentes

Todas consultadas el 2026-10-09.

**ISO y certificación**
- Ficha ISO/IEC 27701:2025 (iso.org; 403 a descarga directa, leída vía resultados): https://www.iso.org/standard/27701 · https://www.iso.org/standard/85819.html
- EVS, ISO/IEC 27701:2025 (válida desde 14.10.2025): https://www.evs.ee/en/iso-iec-27701-2025
- DNV, revisión de ISO/IEC 27701: https://www.dnv.com/assurance/Management-Systems/new-iso/transition/revision-of-iso-iec-27701/
- BSI, key changes: https://www.bsigroup.com/en-SE/products-and-services/standards-services/iso-iec-27701-key-changes-and-guidance/ · https://knowledge.bsigroup.com/articles/reimagining-data-privacy-compliance-with-bs-en-iso-iec-27701-2025
- Coalfire (estructura, 31-oct-2028, ISO/IEC 27706): https://coalfire.com/the-coalfire-blog/iso-iec-277012025-the-standalone-privacy-information-management-system-is-here-with-more-control-than-ever-before
- isms.online, comparación 2025 vs 2019: https://www.isms.online/iso-27701/iso-27701-2025-vs-2019-comparison/
- isms.online, controles A.1: https://www.isms.online/iso-27701/annex-a-2025/pii-controller-controls-2025/
- isms.online, controles A.2: https://www.isms.online/iso-27701/annex-a-2025/pii-processor-controls-2025/
- isms.online, controles A.3: https://www.isms.online/iso-27701/annex-a-2025/shared-security-controls-2025/
- isms.online, transición: https://www.isms.online/iso-27701/transition-from-2019-to-2025/
- isms.online, controles ISO/IEC 27002:2022: https://www.isms.online/iso-27002/
- Brand Compliance (1-oct-2028): https://brandcompliance.com/en/docs/transition-to-iso-277012025/
- UKAS, boletín técnico 18-mar-2026 (403, no leído): https://www.ukas.com/wp-content/uploads/2026/03/2026.03.18-Technical-Bulletin-Transition-Arrangements-for-Privacy-Information-Management-Systems.pdf
- SGS, white paper (403, no leído): https://www.sgs.com/-/media/sgscorp/documents/corporate/white-papers/sgs-ba-the-key-changes-in-isoiec-27701-2025-en.cdn.en.pdf
- Wikipedia, ISO/IEC 27701 (estructura 2019): https://en.wikipedia.org/wiki/ISO/IEC_27701
- Ficha ISO/IEC 27706:2025: https://www.iso.org/standard/27706 · SCC: https://scc-ccn.ca/standardsdb/standards/2057786
- Ficha ISO/IEC 27018:2025: https://www.iso.org/standard/27018

**Ecuador: ley, reglamento y SPDP**
- LOPDP, copia Ediciones Legales (ESPE): https://usgn.espe.edu.ec/wp-content/uploads/2025/06/LEY-ORGANICA-DE-PROTECCION-DE-DATOS-PERSONALES.pdf
- RGLOPDP (DE 904), copia en gob.ec: https://www.gob.ec/sites/default/files/regulations/2025-01/02%20Reglamento%20General%20a%20la%20Ley%20Org%C3%A1nica%20de%20Protecci%C3%B3n%20de%20Datos%20Personales_0.pdf
- Índice de resoluciones de la SPDP: https://spdp.gob.ec/resoluciones2/
- Res. SPDP-SPD-2026-0004-R, RO 3.er Supl. 225 (13-feb-2026), copia Corte Constitucional: https://esacc.corteconstitucional.gob.ec/storage/api/v1/10_DWL_FL/eyJjYXJwZXRhIjoicm8iLCJ1dWlkIjoiM2FjZmZhNTEtZmUzZi00NGJiLWI4NmUtNDQ2YWQzYTk5NWYxLnBkZiJ9 · página SPDP: https://spdp.gob.ec/resolucion-4/ · reseñas: https://nmslaw.com.ec/blog/2026/02/02/spdp-transferencias-comunicaciones-datos-personales-ecuador-internacionales/ · https://allende.com/privacidad-y-ciberseguridad/ecuador-adopta-normas-para-regular-las-transferencias-y-tratamientos-a-gran-escala-de-datos-personales-02-11-2026/
- Res. SPDP-SPD-2026-0040-R (PDF firmado): https://spdp.gob.ec/wp-content/uploads/2026/09/SPDP-SPD-2026-0040-R.pdf · RO según Lexis: https://www.lexis.com.ec/noticias/registro-oficial-del-dia-spdp-expide-norma-tecnica-de-notificacion-de-vulneraciones-de-datos · NMS: https://nmslaw.com.ec/?p=16486 · trámite gob.ec: https://www.gob.ec/spdp/tramites/notificacion-vulneracion-seguridad-datos-personales
- Res. SPDP-SPD-2025-0006-R (PDF firmado): https://www.primicias.ec/uploads/files/2025/05/03/06.01.01-SPDP-SPD-2025-0006-R-clausulas-para-contratos-en-Ecuador-signed.pdf · copia SPDP: https://spdp.gob.ec/wp-content/uploads/2025/05/06.01.01-SPDP-SPD-2025-0006-R-clausulas-para-contratos-en-Ecuador-signed.pdf
- Res. SPDP-SPD-2025-0041-R con anexo (PDF firmado): https://spdp.gob.ec/wp-content/uploads/2025/11/41.01.01-SPSP-SPD-2025-0041-R-Normativa-general-para-la-aplicacion-del-interes-legitimo-y-su-anexo.pdf
- Guía de gestión de riesgos y EIPD v2 (PDF, 118 pp.): https://spdp.gob.ec/wp-content/uploads/2026/03/ggrispdp2026v2.pdf · Res. 0003-R: https://spdp.gob.ec/wp-content/uploads/2025/05/03.01.01-SPDP-SPD-2025-0003-R-Guia-Gest-de-Riesg-y-Ev-Imp-signed.pdf · reseña NMS: https://nmslaw.com.ec/blog/2025/05/04/guia-obligatoria-riesgo-impacto-proteccion-datos-personales-ecuador/ · ficha SMV Perú sobre la v2: https://www.gob.pe/institucion/smv/informes-publicaciones/7974429-guia-de-gestion-de-riesgos-y-evaluacion-de-impacto-del-tratamiento-de-datos-personales-v2-ecuador-2026
- Res. SPDP-SPD-2026-0005-R: https://spdp.gob.ec/wp-content/uploads/2026/02/Resolucion0005.pdf · Oficio 0221-O (NMS): https://nmslaw.com.ec/blog/2026/05/11/ecuador-spdp-criterios-tratamiento-datos-personales-gran-escala/ · calculadora ECIJA: https://www.ecija.com/actualidad-insights/ecija-gpa-lanza-herramienta-sobre-tratamientos-de-datos-a-gran-escala/
- Res. SPDP-SPD-2025-0028-R (DPD): NMS https://nmslaw.com.ec/blog/2025/08/04/reglamento-delegado-proteccion-datos-personales-ecuador/ · EY: https://www.ey.com/content/dam/ey-unified-site/ey-com/es-ec/technical/tax/documents/ey-legal-alert-13agos-proteccion-de-datos-reglamento-dpo.pdf · Oficio 0283-O: https://nmslaw.com.ec/blog/2026/07/05/spdp-prestadores-servicios-ti-designar-dpd-ecuador/ · plazo y cifra de DPD: https://nmslaw.com.ec/blog/2025/12/15/recordatorio-plazo-delegado-proteccion-datos-personales-ecuador/ · trámite: https://www.gob.ec/spdp/tramites/registro-delegado-proteccion-datos-dpd
- Oficio SPDP-IRD-2026-0112-O (contrato de encargo): https://nmslaw.com.ec/blog/2026/02/23/spdp-criterios-encargados-finalidad-plazos-contrato-encargo/
- Res. SPDP-SPD-2025-0024-R: https://nmslaw.com.ec/blog/2025/08/04/alcance-transferencias-datos-personales-ecuador/
- Res. SPDP-SPD-2026-0009-R (IA), página sin PDF: https://spdp.gob.ec/resol_ia_02_2026/
- SISPDP: https://servicios.spdp.gob.ec/ · Plan Regulatorio 2026 (NMS): https://nmslaw.com.ec/blog/2026/01/04/spdp-plan-regulatorio-institucional-2026-ecuador/

**Proveedores**
- Supabase DPA (v1, 1-ago-2026): https://supabase.com/legal/dpa · sub-encargados: https://supabase.com/legal/subprocessors · lista PDF 1-jun-2026: https://supabase.com/legal/subprocessor-list/June-1-2026.pdf · seguridad y certificaciones: https://supabase.com/security · regiones (incluye `ca-central-1`): https://supabase.com/docs/guides/platform/regions
- Vercel DPA (17/31-mar-2026): https://vercel.com/legal/dpa · seguridad: https://vercel.com/security · centro de confianza (sub-encargados, ISO/IEC 27001:2022): https://security.vercel.com/ · región por defecto `iad1`: https://vercel.com/docs/functions/configuring-functions/region

**Repositorio (solo lectura)**
- `docs/02-base-de-datos.md`, `docs/08-entorno-y-despliegue.md`, `docs/11-auditoria-capstone-2026-10.md`, `docs/21-hoja-de-ruta.md`, `lib/legal.ts`, `supabase/migrations/20261009160000_fase4_lopdp_consentimiento_y_retencion.sql`, `docs/investigacion/gerencia/proteccion-de-datos.md`, `docs/investigacion/gerencia/documentos-del-empleado.md`.

---

## Verificación (2026-10-09)

Revisión adversarial hecha por un segundo agente el mismo día. Se abrieron las URL citadas, se extrajo o reutilizó el texto de los PDF firmados (`res-2026-0040.txt`, `ro-2026-0004.txt`, `lopdp.txt`, `rglopdp.txt`, `res-2025-0006.txt`, `res-2025-0041.txt`, `guia-riesgos-v2.txt`, `supabase-subprocessors.Los archivos descargados no se versionan. iso.org siguió devolviendo 403; sus fichas se cotejaron con catálogos de organismos nacionales (EVS, SIS, SCC, Bahréin) y con el buscador.

**Qué se revisó.** (1) Versión y fecha de ISO/IEC 27701:2025, 27706:2025 y 27018:2025 (catálogos nacionales y buscador). (2) La numeración de la Tabla A.1 (31 controles, empieza en «.2») y los conteos 31/18/29 (isms.online) frente a 34/21/31 (BSI): el choque es real, se mantiene DUDOSO. (3) 22 afirmaciones legales contra el texto: LOPDP Art. 34 («ni que los transferirá o comunicará ni siquiera para su conservación a otras personas») y Arts. 37, 43, 47, 51; RGLOPDP Arts. 26, 38, 39, 41, 44, 45, 84–86 («término de diez días contados a partir del día siguiente al inicio del tratamiento»); Res. 2026-0040-R Art. 11 («plazo máximo de dos días … por correo electrónico, a menos que … hubieren designado otro medio electrónico … en el contrato de encargo»; «cinco (5) días» a la SPDP), Art. 3 (AIxSPDP, SISPDP), firma 9-sep-2026, 7 páginas; RO 2026-0004 Art. 23 (texto literal), Art. 24, Disp. Trans. Cuarta, cabecera «Tercer Suplemento … viernes 13 de febrero de 2026»; Res. 2025-0006 (30-abr-2025, «meramente referencial», «4.1. Ambigüedad o vaguedad», «no exime a las partes»); Res. 2025-0041 (7-nov-2025, «cifrado de datos en tránsito y en reposo», «autenticación multifactor para acceso», «registro y trazabilidad de accesos»); Guía v2 («ISO/IEC 27702», «Anexo1 cláusula 8.13 … borrar la información», «cláusula 5.15 (a)», lista con «OWASP ASVS»); Lexis (RO 1.er Supl. 376, 24-sep-2026). (4) Proveedores: Supabase DPA v1 del 1-ago-2026 (48 h, 30 días, «primarily», aviso 30 días / objeción 5 días, AES-256, TLS 1.2), lista de sub-encargados del 1-jun-2026, supabase.com/security, regiones; Vercel DPA (17/31-mar-2026, EE. UU., «without undue delay», AWS/GCP/Azure), security.vercel.com (Datadog, Honeycomb, Microsoft, Google, AWS), región `iad1` por defecto. (5) Repo: `lib/legal.ts` (`CONTACT_RETENTION_DAYS = 90`, `BILLING_RETENTION_YEARS = 7`, `PRIVACY_VERSION`, `legalName`/`ruc`/`privacyEmail` en `null`), migración `20261009160000` (`anonymized_at`, `orders_retention_idx`, `health_consent_at`, `handle_new_user` retira `phone` y `cedula` de `raw_user_meta_data`, `delete_my_account`), `export_my_data`, `docs/02` y `docs/08` (`ca-central-1`), `docs/11` (11 tablas con RLS, 13/13 funciones con `search_path`): todo cierto. (6) Datos personales o secretos: ninguno (la cadena `eyJ…` de la URL de la Corte Constitucional es un parámetro codificado del enlace, no un token).

| Dónde | Antes | Después |
|---|---|---|
| §0.1 y §1 «Norma vigente» | «publicada el 14-oct-2025, 64 páginas … CONFIRMADO (ficha de iso.org y EVS)» | Mes y edición CONFIRMADO (catálogo ISO «2025-10»); día 14 PROBABLE (EVS/A-LIGN/Amtivo; UKAS dice 31-oct); 64 pp. PROBABLE (SIS) |
| §1 «Norma para certificadores» | «CONFIRMADO (ficha iso.org vista en resultados; SCC)» | Se precisa la fuente real: SCC (publicada 2025-10-13) y Bahréin (14-oct-2025), 24 pp.; día exacto PROBABLE |
| §1 «Transición» | boletín UKAS no leído | Se añade: UKAS da a los **organismos de certificación** hasta 31-oct-2027 (plazo distinto al de los certificados 2019, oct-2028); A-LIGN cierra sus auditorías de transición el 30-jun-2028 |
| §3 fila RAT | «RGLOPDP Arts. 38–39; el encargado también, Art. 44» (sin condiciones) | Se escribe el umbral real: Art. 38 = responsables con **100 o más trabajadores**; Art. 39 = también con menos si hay riesgo, el tratamiento **no es ocasional** o hay categorías especiales; Art. 44 = el encargado solo cuando el responsable está obligado (coherente con la nota PD, que ya lo decía) |
| §4.2 Res. 0041, conservación de la ponderación | «mínimo 5 años, o la duración del tratamiento más 2 años» (CONFIRMADO implícito) | **DUDOSO**: la frase no aparece en el texto extraído del PDF firmado; puede estar en una tabla o imagen del anexo |
| §5.2 sub-encargados de Supabase | «AWS, Cloudflare, Google, Fly.io, Upstash y Vercel para alojamiento» | Upstash y Vercel figuran como «comunicación con usuarios autorizados y soporte», no como alojamiento |
| §5.2 sub-encargados de Vercel | «el DPA … sub-encargados AWS, Google, Microsoft, Datadog, Honeycomb» | El DPA nombra AWS, GCP y Azure; Datadog y Honeycomb vienen de security.vercel.com. Ambas páginas leídas: CONFIRMADO con la atribución corregida |
| §0.11 región de Vercel | «CONFIRMADO (docs del proyecto y de Vercel)» | CONFIRMADO que `iad1` es el valor por defecto; DUDOSO la región real de este proyecto (no consta en `docs/08`) |
| §7 DUDOSO 2 | fecha de fin de transición | Se agregan el día de publicación de la norma y la cláusula de conservación de la Res. 0041 |

**Confirmado sin cambios (muestra).** Art. 11 de la Res. 2026-0040-R y su encadenamiento con las 48 h de Supabase; Art. 23 de la Res. 2026-0004-R y Art. 24 («buena práctica»); Disp. Trans. Cuarta (12 meses para el Registro Nacional); LOPDP Art. 34 literal; RGLOPDP Art. 86 (10 días término); las dos erratas de la Guía v2 existen tal cual en el texto («27702»; «Anexo1 cláusula 8.13 … borrar»); EVS «Valid from 14.10.2025»; BSI: «34 controller controls, 21 processor controls, and 31 shared controls» y «stand-alone standard»; isms.online A.1: 31 controles, numeración desde «.2»; Coalfire: 31-oct-2028 y 27706:2025; A-LIGN: 14-oct-2025, independiente, octubre 2028; Supabase DPA: «within forty-eight (48) hours», «within thirty (30) days», «primarily Processed in that region», «at least thirty (30) days' notice», objeción en cinco días; Vercel DPA: «primary processing facilities are in the United States»; Vercel: `iad1` «for all new projects»; Lexis: RO Año II 1.er Supl. 376 del 24-sep-2026; trámite gob.ec de notificación de vulneraciones.

**Sigue DUDOSO.** 1 (78 vs 86 controles y numeración exacta de 27701:2025), 2 (día del fin de transición y día de publicación), 3 (resolución y RO de la Guía v2), 4 (hosting extranjero bajo encargo), 5 (Registro Nacional operativo), 6 (Res. 2026-0009-R), 7 (Art. 10.13 de la Res. 2025-0028-R), 8 (RO de las Res. 2026-0040 y 2026-0005, solo vía Lexis/NMS), 9, 10, 11 (región de Vercel del proyecto). Nuevo: la cláusula de conservación «5 años / +2 años» de la Res. 2025-0041 (no localizada en el texto extraído).
