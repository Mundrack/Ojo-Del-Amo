# 30 · Seguridad de la información y privacidad

> **Estado (2026-10-09; §4 y §8.3 revisadas el 2026-10-25, B9.5):** primera versión del sistema de gestión de seguridad
> de la información y privacidad (SGSI) del proyecto, **alineado con**
> ISO/IEC 27001:2022 (NTE INEN-ISO/IEC 27001:2023), ISO/IEC 27002:2022,
> ISO/IEC 27701:2025 y la LOPDP. Es un documento de gestión: ordena lo que el
> repositorio ya hace, lo que falta y quién decide. **No es una
> certificación ni asesoría legal.** Cada dato sale de las notas de
> `docs/investigacion/seguridad/` y `docs/investigacion/gerencia/` (con su
> marca CONFIRMADO, PROBABLE o DUDOSO) o del código; lo que no se pudo
> verificar se dice. ISO cobra por sus textos: aquí solo van números, títulos
> y explicaciones propias. Pendientes del dueño en §11; puntos DUDOSOS en §13.

Convenciones: las reglas S1…, D1…, C1… son de `docs/00`; las fases Hxx y Gxx,
de `docs/21`; los hallazgos (`seguridad-bd-1`, `pruebas-11`…), de `docs/26`.
Estados: **hecho** (visto en el código o las migraciones), **parcial**,
**planificado (Hxx/Gxx)** (está en `docs/21`), **falta** (no está en ningún
lado), **heredado** (lo hace el proveedor y se guarda su evidencia).

---

## 0. Qué es y qué no es este documento

### 0.1 Alineación, no certificación

| Pregunta | Respuesta | Marca |
| --- | --- | --- |
| ¿Qué norma es certificable? | ISO/IEC 27001:2022 (3.ª ed., 2022-10-25): dice *qué* debe tener un SGSI. ISO/IEC 27002:2022 es la guía de *cómo* aplicar los 93 controles del Anexo A y no se certifica | CONFIRMADO |
| ¿Qué se puede excluir? | Nada de las cláusulas 4 a 10. Los controles del Anexo A sí, con justificación escrita en la Declaración de Aplicabilidad (§4) | CONFIRMADO |
| ¿Qué pasos tiene una certificación acreditada? | Análisis de brechas → implantar el SGSI → operar y juntar evidencia varios meses → auditoría interna y revisión por la dirección → elegir un organismo acreditado (miembro del IAF MLA) → etapa 1 (documentos, 0,5–2 días) → etapa 2 (implantación) → cerrar no conformidades mayores → emisión del documento de certificación, con vigencia de 3 años → seguimiento anual → recertificación al tercer año | PROBABLE |
| ¿Cuánto cuesta? | Unos 5 días de auditor en el ciclo inicial para 1–10 personas (PROBABLE; la edición de la tabla ISO/IEC 27006 de la que sale es DUDOSA) a ~1 250 £/día (PROBABLE). Costo total del primer año con consultoría: 10 000–20 000 € o 25 000–50 000 USD según la fuente; seguimiento anual 30 % o 6 000–7 500 USD; de «listo» a la emisión 3–6 meses | DUDOSO (fuentes comerciales que chocan) |
| ¿Hay organismos acreditados por el SAE para 27001 en Ecuador? | No se encontró ninguno; la única certificación 27001:2022 ecuatoriana vista la emitió un organismo de EE. UU. No se revisó el registro en línea del SAE | DUDOSO |
| ¿Qué cuesta alinearse? | 0 USD (42 USD si se compra la NTE INEN-ISO/IEC 27001:2023); 60–120 horas de trabajo estimadas para los documentos de gestión | CONFIRMADO (precio INEN) / DUDOSO (horas) |

**Lo que puede decir la tesis** (redacción sugerida en la nota
`iso-27001-27002.md` §7):

> El sistema se diseñó **alineado con ISO/IEC 27001:2022** (adoptada en
> Ecuador como NTE INEN-ISO/IEC 27001:2023): se definió el alcance del SGSI,
> una política de seguridad, un método de riesgos, la Declaración de
> Aplicabilidad con los 93 controles del Anexo A y una auditoría interna
> documentada. No se busca certificación, que exige un organismo acreditado y
> auditorías externas periódicas. Las medidas técnicas responden además a la
> obligación de la LOPDP (Art. 37) de aplicar medidas «según el estado de la
> técnica» y de poder demostrarlas.

**Lo que no se dice:** ninguna de las fórmulas que las notas
`iso-27001-27002.md` §4.3 e `iso-27701-y-lopdp.md` §6 marcan como
prohibidas: afirmar que el sistema tiene certificación o conformidad con ISO,
o que satisface la LOPDP, mientras falten la auditoría independiente, el RAT,
la EIPD, el DPD, el contrato de encargo y la inscripción. Tampoco «datos
alojados en Ecuador» (la base está en EE. UU., `us-east-1`, desde D122, antes
en Canadá, y la aplicación corre en EE. UU.).

### 0.2 Por qué es defendible ante un jurado

1. La propia SPDP recomienda ISO/IEC 27001 y 27701 en su Guía de gestión de
   riesgos v2 (pp. 11 y 31) y lista OWASP ASVS entre los estándares aplicables
   a una EIPD. CONFIRMADO (texto leído). Qué resolución aprobó esa v2 es
   DUDOSO (§13).
2. Ecuador adoptó la 27001:2022 de forma idéntica (IDT) por Resolución
   MPCEIP-SC-2023-0072-R del 28-nov-2023, RO Cuarto Suplemento 455 del
   12-dic-2023, con carácter **voluntario** (Art. 1). CONFIRMADO.
3. La mitad de la evidencia técnica ya existe en el repositorio (RLS, RPC,
   CI, escaneo de secretos, derechos LOPDP) y es verificable con `grep`.
4. Los estados de este documento son honestos: lo que falta se llama «falta».

### 0.3 Qué exige de verdad la ley ecuatoriana

| Norma | Qué pide sobre seguridad | ¿Obliga a este proyecto? | Marca |
| --- | --- | --- | --- |
| **LOPDP** (RO Supl. 459, 26-may-2021) y RGLOPDP (DE 904, 13-nov-2023) | Medidas de seguridad «según el estado de la técnica» (Art. 37; Art. 37.4: «podrán acogerse a estándares internacionales»), verificación continua, poder demostrarlas (Arts. 10.k y 47.2), notificar vulneraciones (Arts. 43–46) | **Sí, a medidas demostrables; no a una certificación** | CONFIRMADO |
| **EGSI 3.0** (Acuerdo MINTEL-MINTEL-2024-0003, 8-feb-2024; RO 3.er Supl. 509) | SGSI para el sector público y concesionarios de servicios públicos; alineado con 27001/27002:2022 | **No.** Sirve de referencia en español. La fecha del RO es DUDOSA (ARCOTEL dice 1-mar-2024; gob.ec, 10-mar-2024) | CONFIRMADO (ámbito) |
| **Ley Orgánica para la Transformación Digital y Audiovisual** (RO Supl. 245, 7-feb-2023) | Art. 19: SGSI en la Administración Pública | No a privados | CONFIRMADO (RO) / PROBABLE (contenido del Art. 19) |
| **Ley Orgánica para el Fortalecimiento de la Ciberseguridad** (RO 5.º Supl. 290, 22-may-2026) | Sistemas de gestión «basados en estándares internacionales», monitoreo, respuesta a incidentes y auditorías para entidades públicas, operadores de infraestructura crítica y «prestadores de servicios digitales»; no nombra la ISO 27001 | **DUDOSO**: si un SaaS de pedidos de restaurante es «prestador de servicios digitales» depende del texto y del reglamento, que no se leyeron; el plazo de 72 h para notificar solo aparece en un comunicado de prensa | PROBABLE (ley y fecha) / DUDOSO (alcance) |

Conclusión: ninguna norma ecuatoriana obliga hoy a un restaurante o a un SaaS
pequeño a certificarse. La obligación real es la de la LOPDP; alinearse con
la 27001 es la forma ordenada de atenderla. Queda por leer la Ley de
Ciberseguridad y su reglamento cuando salga (vigilancia normativa, G08).

---

## 1. Contexto y alcance (cláusulas 4.1–4.4)

### 1.1 La organización (4.1)

| Asunto | Descripción |
| --- | --- |
| Quién | Un restaurante en Quito (El Ojo del Amo, una sucursal, atendida por la familia, 0 empleados hoy) y su desarrollador (el autor, que trabaja desde casa con un portátil). Futuro: la plataforma se vende a otros restaurantes como SaaS (DR31, decidido) |
| Qué sistema | Web pública (carta, pedidos, seguimiento, Mi cuenta), panel administrativo y base de datos. Next.js 16 en Vercel; Postgres, Auth y Storage en Supabase; código en GitHub (repositorio privado) |
| Asuntos externos | LOPDP y su normativa secundaria (SPDP activa, primeras multas en dic-2025, PROBABLE); facturación electrónica del SRI (`docs/22`); dependencia de tres proveedores cloud; planes gratuitos con límites (§3); cambios de precios y términos de los proveedores; Ley de Ciberseguridad 2026 (alcance DUDOSO) |
| Asuntos internos | Una sola persona desarrolla y opera; el dueño decide por escrito (tablas DR de `docs/21` §6); asistencia de IA declarada en `AI-USAGE.md`; capstone con fecha de defensa (DR1 pendiente); reglas no negociables en `CLAUDE.md` y `docs/00` |
| Cambio climático (Enmienda 1:2024) | Se evaluó. Para una plataforma alojada en la nube no es un asunto relevante para la seguridad de la información, salvo la **disponibilidad ante cortes de energía o conectividad en Quito**, que se cubre con el catálogo estático de respaldo (`FALLBACK_MENU` en `lib/menu-catalog.ts`) y con los proveedores cloud. Una declaración razonada de «no relevante» es aceptable (PROBABLE). La enmienda (23-feb-2024, 1 página) solo agrega una frase a 4.1 y una nota a 4.2; ISO e IAF dicen que la intención no cambia (CONFIRMADO) |

### 1.2 Partes interesadas (4.2)

| Parte | Qué espera | Cómo lo atiende el SGSI |
| --- | --- | --- |
| Dueño (dirección) | Que la plata, el stock y los datos de sus clientes estén a salvo; no quedar fuera del panel; poder vender el sistema | Política (§2), riesgos (§3), MFA con recuperación (H09), revisión por la dirección (§9) |
| Clientes e invitados (titulares) | Que sus datos se usen solo para el pedido, que puedan verlos y borrarlos, y enterarse si algo sale mal | Fase 4 LOPDP (D1–D10), runbook (§7), política de privacidad |
| Personal futuro del panel | Credenciales que nadie ve, permisos claros, acuerdo de confidencialidad | G03, G04, A.6.6 |
| Otros restaurantes (tenants futuros) | Contrato de encargo, aislamiento por `tenant_id`, aviso de incidentes en 2 días | §6.4, bloque 11, §7 |
| SPDP, el organismo de control competente y el CSIRT | Notificación de vulneraciones en 5 días término; RAT; DPD si corresponde; inscripción en el Registro Nacional cuando opere | §5, §7 |
| SRI | Comprobantes conservados 7 años; facturación electrónica | D8, `docs/22` |
| Supabase, Vercel, GitHub | Uso dentro de sus términos (plan Hobby de Vercel no admite uso comercial) | §6 |
| Universidad, tutor, jurado | Un SGSI documentado, honesto y verificable | Este documento, `docs/23`, `docs/26` |
| Contador y abogado | Preguntas concretas (`docs/22` §preguntas, `docs/25` §8) | §11 |

### 1.3 Alcance del SGSI (4.3)

**Dentro:** la plataforma (web pública, panel, base de datos, Auth y Storage
en Supabase, despliegue en Vercel, repositorio y CI en GitHub) y su desarrollo
y operación por el desarrollador desde su equipo. Incluye lo que el proyecto
hereda de Supabase y Vercel (centro de datos, red, cifrado de disco, copias
internas) como controles **heredados**, con la evidencia pública que esos
proveedores declaran (§6).

**Fuera:** el local del restaurante, su caja física, sus redes y sus equipos
(son del dueño, parte interesada), salvo las reglas de uso del panel por su
personal (A.5.10, A.6.x). Los procesos de nómina y RRHH entran cuando se
enciendan sus módulos (G09–G14) y traerán su propia EIPD.

### 1.4 El sistema de gestión (4.4)

Es el conjunto de documentos y rutinas de este archivo más los que ya
existen: `docs/00` (reglas), `docs/21` (plan), `docs/23` (trazabilidad),
`docs/26` (auditoría), `docs/02` y `docs/08` (inventario técnico), la CI y
el historial de git como control de versiones (7.5). La tabla completa está
en §10.

---

## 2. Liderazgo y política (5.1–5.3)

### 2.1 Política de seguridad de la información y privacidad (5.2, A.5.1)

Texto corto, listo para que el dueño lo firme. Las reglas de detalle viven en
`docs/00` §5 y en `CLAUDE.md`; esta política es la que las aprueba.

> **Política de seguridad de la información y privacidad · El Ojo del Amo**
>
> 1. Protegemos la confidencialidad, la integridad y la disponibilidad de los
>    datos de nuestros clientes, de nuestro personal y de nuestro negocio.
> 2. Tratamos datos personales solo para finalidades claras y por el tiempo
>    necesario, conforme a la LOPDP, y atendemos los derechos de las personas
>    en los plazos de ley.
> 3. Las decisiones de dinero, inventario, estados y permisos se toman en la
>    base de datos, nunca en el navegador.
> 4. Toda cuenta con poder (dueño, administrador, proveedores) usa un segundo
>    factor de autenticación; nadie ve contraseñas ajenas.
> 5. Ningún secreto ni dato personal real se escribe en el código, en la
>    documentación ni en el chat; lo que se expone, se rota.
> 6. Un incidente se registra, se contiene y se notifica: al restaurante
>    afectado en 2 días término, a la SPDP en 5 días término y a las personas
>    afectadas en 3 días término cuando haya riesgo para ellas.
> 7. Medimos, auditamos y revisamos este sistema al cerrar cada bloque del
>    plan y corregimos la causa de lo que falla.
> 8. Quien tenga acceso a datos firma un acuerdo de confidencialidad y recibe
>    una explicación corta de estas reglas antes de entrar.
>
> Aprobada por: ____________________ (dueño) · Fecha: ____________ ·
> Versión 1.0 · Se revisa al cerrar cada bloque de `docs/21`.

### 2.2 Compromiso de la dirección (5.1)

Evidencia que ya existe: las decisiones DR1–DR42 de `docs/21` §6 están
escritas (las que el dueño ya tomó llevan fecha; las demás son recomendaciones
pendientes) y las de `docs/25` §4 están fechadas el 2026-10-09; el dueño
prueba cada bloque en producción (P6); autoriza cada migración y cada deploy
(regla 4 y 10 de `docs/21`). Lo que falta: la firma de la política y las actas de revisión
(§9.3).

### 2.3 Roles y responsabilidades (5.3, A.5.2)

| Rol | Quién | Responde de | Estado |
| --- | --- | --- | --- |
| Dirección y **responsable del tratamiento** (LOPDP Art. 4) | El dueño | Aprobar la política, decidir riesgos, dar permisos, firmar contratos, revisar el SGSI; es quien notifica a la SPDP | Hecho en la práctica; firma pendiente |
| **Responsable del SGSI** y **encargado del tratamiento** (operación de la plataforma) | El desarrollador | Riesgos, SoA, controles técnicos, CI, incidentes, documentación; avisar al responsable en 2 días término | Hecho en la práctica |
| Contador | Externo | Facturación, retención de 7 años, nómina (preguntas en `docs/22` y `docs/25` §8) | Pendiente de consulta |
| Abogado | Externo | Contrato de encargo, acuerdos de confidencialidad, consulta a la SPDP sobre «gran escala», DPD (`docs/25` §8 preguntas 20–24) | Pendiente de contratar |
| **Delegado de protección de datos (DPD)** | Por decidir | Punto de contacto con la SPDP y los titulares (LOPDP Art. 48) | **Pendiente** (abajo) |
| Personal del panel (futuro) | Encargado de caja, empleados, RRHH, contabilidad | Usar el panel según su rol; reportar eventos (A.6.8) | G03/G04 |

**Qué pide la ley para el DPD** (RGLOPDP Arts. 55–56, CONFIRMADO; Art. 49,
puede ser externo por contrato): título de tercer nivel en Derecho, Sistemas,
Comunicación o TI y **5 años de experiencia**; **no** puede serlo quien
integre los órganos de administración o control, sea socio o accionista, ni
el cónyuge o pariente (hasta 4.º grado de consanguinidad o 2.º de afinidad)
de administradores, directores o comisarios. Desde el 1-ene-2029 deberá
aprobar el Programa Profesionalizante de la SPDP (PROBABLE). ¿Es obligatorio
aquí? Depende de dos puntos DUDOSOS/PROBABLES: si el tratamiento es «gran
escala» (Res. 2026-0005-R; la fórmula parece contradecirse) y si quien vende
el SaaS es «prestador de servicios de TI» (Res. 2025-0028-R Art. 10.13 y
Oficio SPDP-IRD-2026-0283-O, vistos solo en fuentes secundarias). Decisión
documentada: consulta formal a la SPDP (RGLOPDP Art. 53; su respuesta obliga
al consultante). El dueño mismo no puede ser DPD (Art. 56).

---

## 3. Riesgos (6.1)

### 3.1 Método (6.1.2)

- **Activo:** lo que vale (datos, dinero, stock, disponibilidad, cuentas,
  reputación, continuidad de la tesis).
- **Probabilidad (P)** 1–5: 1 = casi nunca; 3 = puede pasar en un año de uso
  normal; 5 = pasa hoy si alguien lo intenta.
- **Impacto (I)** 1–5: 1 = molestia; 3 = pérdida de dinero o datos de pocas
  personas, recuperable; 5 = pérdida total de datos, infracción grave de la
  LOPDP (multa del 0,7 % al 1 % del volumen de negocio, Arts. 68 y 72) o
  acceso indebido a datos de salud.
- **Nivel = P × I.** 1–4 bajo; 5–9 medio; 10–14 alto; 15–25 crítico.
- **Criterios de aceptación:** bajo se acepta por escrito; medio se trata en
  la fase prevista de `docs/21`; alto se trata dentro del bloque siguiente;
  crítico detiene el trabajo. Un riesgo ≥ 10 solo lo acepta el dueño con
  firma y fecha (p. ej. DR40).
- **Tratamientos:** reducir (control), transferir (proveedor o contrato),
  evitar (no hacer), aceptar.
- **Cuándo se repite (8.2):** al cerrar cada bloque de `docs/21`, después de
  una auditoría (`docs/26` es la primera corrida completa) y ante un
  incidente. Cada corrida se fecha en §9.

### 3.2 Registro inicial de riesgos (2026-10-09)

Insumos: hallazgos altos y medios de `docs/26`, la nota
`owasp-y-lineas-base.md` (planes de Supabase, Vercel y claves) y las notas
ISO y LOPDP.

| # | Activo | Amenaza | Control existente | P | I | Nivel | Tratamiento | Dónde se trata |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| R01 | Pedidos y stock reales | `scripts/verificar-esquema.mjs` borra pedidos de clientes eliminados y pone stock en 0 si corre fuera del Supabase local (`pruebas-11`) | `IS_LOCAL` solo en §7b; regla B10 | 3 | 4 | 12 alto | Reducir: guardia `IS_LOCAL`/`--allow-remote`, borrados por id, `try/finally` (B13) | H06b |
| R02 | Límites de intentos, stock | `client_ip()` toma el primer valor de `x-forwarded-for`, que escribe el cliente (`seguridad-bd-1`); pedidos falsos sin freno | S8 en Postgres | 4 | 3 | 12 alto | Reducir: `cf-connecting-ip` o último valor; tope global; DR41 | H06b |
| R03 | Funciones internas y RPC de admin | Una regresión del `revoke` pasa la CI porque la matriz rol × función está incompleta (`pruebas-4`); ya pasó una vez (D21) | Migración `20261009170000` | 3 | 4 | 12 alto | Reducir: matriz con tres tokens + catálogo contra lista blanca | H06c |
| R04 | Seguimiento del pedido | `track_orders` sin prueba directa (`pruebas-1`): una regresión deja a los invitados sin ver su pedido | e2e mira solo la URL | 3 | 2 | 6 medio | Reducir: sección 5c de la suite | H06c |
| R05 | Panel, cédulas, alergias, dinero | Contraseña del admin filtrada; `is_admin()` no exige segundo factor; TOTP apagado (`supabase/config.toml:310`, `seguridad-bd-7`) | Mínimo 10 caracteres; límites de Auth | 2 | 5 | 10 alto | Reducir: MFA con `aal2` en `is_admin()` e interruptor | H09 (DR14) |
| R06 | Toda la base y el Storage | Plan Free de Supabase: sin copia diaria, pausa tras 1 semana sin uso (CONFIRMADO en la página de precios); el plan real del proyecto es DUDOSO | Respaldo manual con `pg_dump` antes de migraciones de riesgo (regla 4); **desde el 2026-10-12, respaldo nocturno cifrado de 30 días con restauración ensayada** (R38, `docs/08`) | 2 | 5 | 10 alto | Reducir: falta la copia de los archivos del bucket y el ensayo mensual; decidir plan | R38 hecho; dueño |
| R07 | Servicio en producción, contrato con Vercel | El plan Hobby es «solo uso personal, no comercial» (CONFIRMADO); vender el sistema sin pasar a Pro incumple los términos | Ninguno | 3 | 4 | 12 alto | Transferir/reducir: plan Pro antes de vender | H39c, dueño |
| R08 | Conexión app ↔ Supabase | Las claves legadas `anon`/`service_role` (JWT) se deprecan a fines de 2026 (CONFIRMADO); la variable se llama `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `docs/08` muestra el formato `sb_publishable_`, el valor real en Vercel es DUDOSO | `escanear-secretos.mjs` ya detecta `sb_secret_` | 2 | 4 | 8 medio | Reducir: confirmar y migrar a `sb_publishable_`/`sb_secret_`; renombrar la variable | H06f |
| R09 | Datos de producción | Los previews de Vercel usan la base de producción (regla 10 de `docs/21`); un preview abierto es producción abierta (A.8.31) | Permiso explícito para probar en previews | 3 | 3 | 9 medio | Reducir: Vercel Authentication en previews (gratis) o proyecto de staging | falta (decisión del dueño) |
| R10 | Comprobantes bancarios de clientes | Bucket `payment-receipts` público: cualquiera con la URL lee el archivo | Ruta no adivinable; listar solo admin | 2 | 3 | 6 medio | Reducir: bucket privado + URL firmada | H14 |
| R11 | Cuota de Storage, reputación | Subida de comprobantes abierta a anon sin tope ni vínculo con un pedido (`seguridad-bd-2`) | Patrón de ruta y 5 MB; desde F-174, ruta reservada por la base con tope por conexión (10 por hora) y entre todos (120), y la limpieza diaria de lo que nadie usó en 24 horas | 3 | 1 | 3 bajo | Reducido con F-174 (B9.3); queda revisar el uso de Storage en el panel de Supabase (B11.6) | F-174 |
| R12 | Cédulas y RUC | `profiles.cedula` y `orders.billing_id` en claro (`seguridad-bd-15`); regla «columnas sensibles» ⬜ | RLS y cifrado de disco del proveedor | 2 | 4 | 8 medio | Reducir con Vault o aceptar por escrito | H16 (DR40) |
| R13 | Stock y dinero | Reintento tras corte de red crea el mismo pedido dos veces (`rutas-errores-5`) | Doble clic cubierto | 3 | 3 | 9 medio | Reducir: `client_ref` idempotente | H06b (DR42) |
| R14 | Aplicación | Dependencia con CVE (ya pasó: cuatro alertas de `postcss` que traía Next 15, cerradas al subir a Next 16.3.8 en H06; `docs/09` D25) | `auditar-dependencias.mjs` falla cerrado en CI; Next 16.3.8 | 3 | 4 | 12 alto | Reducir: Dependabot y plazos de corrección escritos (ASVS 15.1.1) | parcial → H06f |
| R15 | Cadena de suministro de la CI | Action de GitHub secuestrada: `ci.yml` fija por tag (`@v7`), no por SHA; sin Dependabot | `permissions: contents: read`; CLI 2.120.0 fijada | 2 | 4 | 8 medio | Reducir: fijar por SHA + `dependabot.yml` | falta (propuesta §12) |
| R16 | Credenciales | Secretos expuestos (ya ocurrió: contraseña del admin en el README antiguo y una `sb_secret_` del proyecto anterior, `docs/10` §3) | Escáner en pre-commit y CI; `.gitignore`; rotación; proyecto anterior eliminado | 2 | 5 | 10 alto | Reducir: una corrida de `gitleaks` sobre el historial; confirmar que el proyecto anterior sigue eliminado | H06f |
| R17 | Continuidad del desarrollo | Una sola persona desarrolla y opera (A.5.3, persona clave) | CI que bloquea, PR por fase, documentación extensa, revisión del dueño | 3 | 4 | 12 alto | Reducir (compensación) y aceptar el resto por escrito | §4 A.5.3 |
| R18 | Obligaciones LOPDP | Sin procedimiento de incidentes: se incumplen los plazos 2/5/3 (infracción grave, Res. 2026-0040-R Art. 8 y 9.4) | Plazos documentados en las notas | 3 | 4 | 12 alto | Reducir: runbook y registro (§7) | este documento; simulacro en H06f |
| R19 | Datos de clientes vistos por el personal | Sin acuerdos de confidencialidad (LOPDP Art. 47.10; infracción grave 68.9). Hoy 0 empleados; el riesgo nace con G04 | Ninguno | 2 | 4 | 8 medio | Reducir: acuerdo antes del acceso, versión y fecha guardadas | G04, H06f (plantilla) |
| R20 | Obligaciones formales LOPDP | DPD no decidido; «gran escala» DUDOSO; prestador de TI PROBABLE | Ninguno | 3 | 4 | 12 alto | Reducir: consulta formal a la SPDP; abogado | dueño (§11) |
| R21 | Venta del SaaS | Sin contrato de encargo ni autorización escrita de sub-encargados (LOPDP Art. 34 «ni siquiera para su conservación»; RGLOPDP Art. 45) | Diseño en §6.4 | 3 | 4 | 12 alto | Reducir: contrato con abogado antes del primer tenant | H39c |
| R22 | Transparencia con los titulares | Política de privacidad con responsable en `null` (`lib/legal.ts`: `legalName`, `ruc`, `privacyEmail`) y sin nombrar Canadá, EE. UU. ni sub-encargados (Art. 12.10) | Política v1 publicada; campos omitidos, no inventados | 4 | 3 | 12 alto | Reducir: datos del dueño + v1.1 | H07 (P4) |
| R23 | Web pública | XSS facilitado por `script-src 'unsafe-inline'` (`lib/csp.ts`) | React escapa; `object-src 'none'`; `frame-ancestors 'none'` | 2 | 3 | 6 medio | Reducir: nonces | H32 |
| R24 | Evidencia de incidentes | Logs de 1 día en Supabase Free y 1 h en Vercel Hobby (CONFIRMADO); sin Sentry: un ataque pasa sin rastro | `order_events`; `lib/log.ts` sin datos personales | 3 | 3 | 9 medio | Reducir: `audit_log` (G01), Sentry sin PII (DR8), inventario de logs | G01, H04 (cuenta del dueño) |
| R25 | Acceso del dueño | Al activar MFA sin plan de recuperación o con una sola cuenta admin, el dueño queda fuera | Acceso al SQL Editor | 2 | 4 | 8 medio | Reducir: segundo admin o procedimiento de recuperación antes de encender el interruptor | H09 |
| R26 | Cuentas de GitHub, Vercel y Supabase | Sin 2FA en las cuentas del dueño/desarrollador (DUDOSO: no consta en el repo); una sola contraseña abre todo | Desconocido | 2 | 5 | 10 alto | Reducir: confirmar y activar 2FA, guardar códigos de recuperación | dueño, H06f |
| R27 | Portátil del desarrollador | Robo o pérdida con `.env.local`, sesiones y respaldos; BitLocker DUDOSO | Desconocido | 2 | 3 | 6 medio | Reducir: cifrado de disco, bloqueo de pantalla, sin respaldos en claro y la llave privada de age fuera de la laptop (A.7.10) | H06f |
| R28 | Disponibilidad | Supabase en una sola región (`us-east-1` desde D122; antes `ca-central-1`) sin alta disponibilidad contratada; sin plan escrito de continuidad (A.5.30) | `FALLBACK_MENU`; redundancia de Vercel (heredado; «multi-AZ» es DUDOSO, sin fuente) | 1 | 4 | 4 bajo | Aceptar por escrito + plan de 1 página (RTO/RPO) | §8.6 |
| R29 | Datos de salud y contacto | Pedidos abandonados (`nueva`, `preparando`…) conservan teléfono, dirección y alergias sin plazo (`seguridad-bd-5`) | Desde D63 (F-273, migración `20261029240000`) la conservación retira el contacto y las alergias de todo pedido a los N días, cerrado o no, y la tarea diaria `contact-retention-daily` avisa de los cobrados sin cerrar (D64) | 3 | 3 | 9 medio | Reducir: cancelar y anonimizar a los N días. Hecho para los que no se cobraron (DR39; `docs/02`, «Pedidos abandonados»); desde D63 un pedido cobrado que nadie cerró sigue abierto pero pierde su contacto y sus alergias al plazo (sonda `revision-2026-10-29/sondas/ordenes-permisos-datos-5.sql`, `verificar-pedidos-vencidos.sql` §7). Falta la corrida completa de E11 | H06b/H08 (DR39), D63 |
| R30 | Versión de la política aceptada | El navegador manda la versión y el servidor no la contrasta (`seguridad-bd-6`) | `PRIVACY_VERSION` en `lib/legal.ts` | 2 | 3 | 6 medio | Reducir: `privacy_version` en `app_settings` | H06b |
| R31 | Contacto y salud de los pedidos de hoy | Los roles con `orders.view` (cocina, caja, contabilidad) leen por la API la cédula o el RUC, el correo, la dirección, el teléfono y las alergias de los pedidos de hoy y abiertos, más de lo que un cocinero o un contador necesita (B9.3, parte 4, F-186). Además, desde F-245 quien cobra (`payments.confirm`) trae con la cédula o el RUC exactos el nombre, el correo y la dirección de la última venta facturada de ese comprador, de cualquier sucursal, mientras la facturación se conserva (7 años), aunque el pedido ya no tenga su contacto, y si esa identificación no facturó aquí, el nombre y el correo de la cuenta de cliente que la tiene (`billing_buyer_lookup` v2, D64: respuesta del dueño del 30-oct; sonda `ordenes-permisos-datos-3`) | RLS por sucursal y por día (`order_visible_without_history`); lo de días anteriores, solo con `orders.history`. La consulta por cédula: solo la identificación exacta, tope de 60 en 10 minutos por persona y cada consulta en la bitácora (`sri.billing_lookup`), con su origen. La rama de la cuenta trae solo el nombre y el correo de una cuenta «cliente»: nunca el teléfono ni la dirección, y nunca una cuenta del personal | 2 | 2 | 4 bajo | Aceptar por ahora: la cocina necesita las alergias y el despacho la dirección; separar las columnas por rol (vistas) queda como trabajo futuro. La rama de la cuenta la pidió y la aceptó el dueño el 30-oct (D64); el nivel no se volvió a calcular con ella | F-186 |

Resumen: 0 críticos, 14 altos, 14 medios, 3 bajos (al 25-oct: R11 bajó con F-174 y R31 entró con F-186). Los altos se tratan en el
bloque 2c (R01–R03), H07 (R22), H09 (R05), H39c (R07, R21), este documento
(R18: runbook §7, con simulacro en H06f), la fase H06f propuesta en §12 (R06,
R14, R16, R26) o con el dueño y el abogado (R20); R17 se compensa y lo que
queda se acepta por escrito.

### 3.3 Plan de tratamiento (6.1.3 e) y objetivos (6.2)

El plan de tratamiento es la columna «Dónde se trata» de la tabla: cada
riesgo apunta a una fase de `docs/21` o a la propuesta de §12. Objetivos
medibles del SGSI para 2026-2027:

| Objetivo | Medida | Meta | Hoy |
| --- | --- | --- | --- |
| Sin riesgos altos abiertos | Riesgos ≥ 10 sin tratamiento iniciado | 0 al cerrar el bloque 3 | 14 |
| Dependencias sanas | Avisos altos/críticos en producción | 0 (la CI falla si hay) | 0 (S10) |
| Suite en verde | `verify:schema` y e2e en CI | 100 % | 100 % |
| Privilegios cerrados | Funciones de `public` fuera de la lista blanca | 0 | sin medir (H06c) |
| Copia probada | Restauraciones de prueba al año | ≥ 1 | 0 |
| Incidentes a tiempo | Notificaciones fuera de plazo | 0 | sin incidentes registrados |

---

## 4. Declaración de aplicabilidad (6.1.3 d)

Los 93 controles del Anexo A de ISO/IEC 27001:2022, con los números y
títulos oficiales en inglés (cotejados en tres fuentes secundarias que
coinciden al 100 %; el texto original no se leyó: PROBABLE) y una traducción
libre. **★ = uno de los 11 controles nuevos de 2022.** «Aplica»: sí / no /
heredado (lo hace el proveedor; se guarda su evidencia). Regla seguida: «no
lo hacemos» no es «no aplica»; solo se excluye lo que la organización no
tiene (sin oficinas, sin red corporativa, sin desarrollo subcontratado).

### 4.1 Controles organizacionales (A.5, 37)

| Nº | Título (traducción libre) | Aplica | Cómo lo cubre o cubriría | Estado | Evidencia |
| --- | --- | --- | --- | --- | --- |
| A.5.1 | Policies for information security (políticas) | sí | `docs/00` §5 y `CLAUDE.md` como reglas; política general en §2.1 | parcial | §2.1 firmada con fecha |
| A.5.2 | Information security roles and responsibilities (roles) | sí | Tabla §2.3; contrato de encargo | parcial | §2.3; contrato (H39c) |
| A.5.3 | Segregation of duties (separación de funciones) | sí | Una persona hace todo; se compensa con CI que bloquea, PR por fase (regla 15), bitácora inmutable (G01) y revisión del dueño | parcial | `.github/workflows/ci.yml`; G01 |
| A.5.4 | Management responsibilities (responsabilidades de la dirección) | sí | El dueño decide y queda escrito (DR de `docs/21` §6, `docs/25` §4) | parcial | Actas §9.3 |
| A.5.5 | Contact with authorities (contacto con autoridades) | sí | SISPDP, ARCOTEL, SRI (§7.5) | parcial | Ficha de contactos §7.5 |
| A.5.6 | Contact with special interest groups (grupos de interés) | sí | Avisos de seguridad de Next.js, Supabase, `npm audit`, OWASP | falta formal | Lista de fuentes §8.3 |
| A.5.7 ★ | Threat intelligence (inteligencia de amenazas) | sí | `auditar-dependencias.mjs` falla cerrado (S10); Next subido en H06 para cerrar las alertas de `postcss` (D25) | parcial | CI; Dependabot falta (§12) |
| A.5.8 | Information security in project management (seguridad en proyectos) | sí | Cada fase de `docs/21` lleva «Riesgos», «Toca producción» y «Terminado cuando» | hecho | `docs/21` |
| A.5.9 | Inventory of information and other associated assets (inventario de activos) | sí | Tablas y buckets en `docs/02`; servicios y variables en `docs/08`; faltan cuentas (GitHub, Vercel, Supabase, correo, Sentry) y equipos | parcial | Inventario en §8.9 y H06f |
| A.5.10 | Acceptable use of information and other associated assets (uso aceptable) | sí | `/terminos` para usuarios; falta uso aceptable del personal del panel | parcial | Texto aceptado por cada cuenta (G04) |
| A.5.11 | Return of assets (devolución de activos) | sí | La baja del empleado revoca su cuenta el mismo día (G04) | hecho | `personal.spec.ts` (alta, cambio obligatorio y baja); bitácora de la baja |
| A.5.12 | Classification of information (clasificación) | sí | Alergias = salud (D9); cédula y cuenta bancaria = alto riesgo (`docs/25` §3); esquema de tres niveles en §8.8 | parcial | §8.8 |
| A.5.13 | Labelling of information (etiquetado) | sí | Sin etiquetado formal; la tabla de conservación de `docs/02` (D10) dice de cada dato personal su plazo y su sensibilidad | parcial | Tabla de `docs/02` («Conservación de datos personales») |
| A.5.14 | Information transfer (transferencia de información) | sí | TLS en todo; derechos de invitados por WhatsApp o correo según la política | parcial | Reglas de canal en la política |
| A.5.15 | Access control (control de acceso) | sí | RLS por verbo (S2); permisos finos por rol y sucursal en Postgres (G03, `has_permission`); Finanzas, Inventario, Carta y Gastos por permiso (DR34, B9.1) | hecho | `verify:schema` §4b; `roles.spec.ts`; `verificar-permisos-finanzas-inventario.sql` y `verificar-permisos-carta-gastos.sql` |
| A.5.16 | Identity management (identidades) | sí | Supabase Auth; `handle_new_user` crea el perfil siempre como `cliente`; las cuentas del personal las crea el dueño con una contraseña temporal que se cambia al primer ingreso (G04) | hecho | `personal.spec.ts`; Edge Function `staff-accounts`; bitácora de altas |
| A.5.17 | Authentication information (información de autenticación) | sí | bcrypt gestionado por Supabase; mínimo 10 caracteres en formularios y en `supabase/config.toml` (local y CI); el ajuste del proyecto alojado sigue pendiente (`docs/08`); contraseña temporal visible una sola vez (G04) | parcial | `docs/06`; captura del ajuste del dashboard |
| A.5.18 | Access rights (derechos de acceso) | sí | Permisos por rol y sucursal (G03); la revisión periódica de quién tiene qué es manual | parcial | Revisión trimestral anotada (falta la primera) |
| A.5.19 | Information security in supplier relationships (proveedores) | sí | Lista de proveedores con lo que declaran (§6.1) | parcial | §6.1 con fecha de revisión |
| A.5.20 | Addressing information security within supplier agreements (acuerdos con proveedores) | sí | DPA de Supabase y Vercel aceptados con sus términos; contrato de encargo con cada tenant (§6.4) | planificado (H39c) | Copias de los DPA; contrato firmado |
| A.5.21 | Managing information security in the ICT supply chain (cadena de suministro TIC) | sí | `package-lock.json`, `npm ci`, auditoría de dependencias, CLI de Supabase fijada en 2.120.0 | hecho | `ci.yml`; `package-lock.json` |
| A.5.22 | Monitoring, review and change management of supplier services (seguimiento de proveedores) | sí | Nadie vigila cambios de planes, términos o sub-encargados | falta | Revisión anual en §9.3 |
| A.5.23 ★ | Information security for use of cloud services (uso de la nube) | sí | Modelo de responsabilidad compartida (§6.2) | parcial | §6.2 |
| A.5.24 | Information security incident management planning and preparation (preparación para incidentes) | sí | Runbook §7 | parcial | §7; registro vacío; simulacro falta |
| A.5.25 | Assessment and decision on information security events (evaluación de eventos) | sí | Criterio de §7.2 | parcial | §7.2 |
| A.5.26 | Response to information security incidents (respuesta) | sí | Pasos y responsables de §7.3 | parcial | §7.3; simulacro anotado |
| A.5.27 | Learning from information security incidents (aprender) | sí | Hallazgos de `docs/11` cerrados en `docs/12`; `docs/26` con causa y patrón | parcial | Tabla de no conformidades §9.4 |
| A.5.28 | Collection of evidence (recolección de evidencia) | sí | `order_events` sin FK sobrevive al borrado (S7); `audit_log` solo inserción (G01); logs de Auth de Supabase | parcial | `verify:schema` §7; retención de logs §8.5 |
| A.5.29 | Information security during disruption (seguridad durante una interrupción) | sí | `FALLBACK_MENU` si la base no responde; aviso en finanzas; el silencio del catálogo de respaldo se corrige (`rutas-errores-8`) | parcial | e2e del modo degradado (H06d) |
| A.5.30 ★ | ICT readiness for business continuity (preparación de las TIC para la continuidad) | sí | Sin plan escrito; una región | falta | Plan de 1 página §8.6 |
| A.5.31 | Legal, statutory, regulatory and contractual requirements (requisitos legales) | sí | LOPDP, Código del Trabajo y SRI verificados en `docs/investigacion/`; vigilante normativo (G07/G08) | parcial | §5.3 con fechas; registro de requisitos |
| A.5.32 | Intellectual property rights (propiedad intelectual) | sí | `LICENSE` (DR32) y `CONTRIBUTING.md` desde B4.6; las licencias de las dependencias, sin revisar | parcial | `LICENSE`; salida de un revisor de licencias (H40) |
| A.5.33 | Protection of records (protección de registros) | sí | Comprobantes 7 años, contacto 90 días (D8); `order_events` inmutable; `anonymize_old_orders` | hecho (prueba parcial, `pruebas-7`) | `docs/02` conservación; `verify:schema` §7b |
| A.5.34 | Privacy and protection of PII (privacidad y datos personales) | sí | Fase 4 LOPDP: D1–D9 y D11 hechas; D10, la tabla de conservación, al día (B9.2) y su revisión columna por columna en B9.3; §5 de este documento | parcial | `docs/00` §5; `/privacidad`; §5 |
| A.5.35 | Independent review of information security (revisión independiente) | sí | Auditorías `docs/11` y `docs/26` (autor + IA); revisión del tutor y del jurado | parcial | Informe de auditoría interna §9.2; opcional: revisión de un par |
| A.5.36 | Compliance with policies, rules and standards for information security (conformidad con políticas y reglas) | sí | La CI hace valer las reglas: lint, secretos, `max-lines`, i18n, tipos al día, auditoría de dependencias | hecho | `ci.yml`; `scripts/` |
| A.5.37 | Documented operating procedures (procedimientos operativos) | sí | `supabase/README.md`, `docs/08`, `CLAUDE.md`; regla T9 corrige lo desactualizado | parcial | Procedimientos con fecha de revisión (H06e) |

### 4.2 Controles de personas (A.6, 8)

| Nº | Título (traducción libre) | Aplica | Cómo lo cubre o cubriría | Estado | Evidencia |
| --- | --- | --- | --- | --- | --- |
| A.6.1 | Screening (verificación de antecedentes) | sí, reducido | La ficha del empleado guarda solo «récord policial verificado: sí o no, fecha y quién» (G09): el récord es dato sensible y no se guarda | hecho | Migración `20261013030000`; `docs/25` §5 |
| A.6.2 | Terms and conditions of employment (condiciones del empleo) | sí | Cláusulas de datos en el contrato laboral (Res. 2025-0006-R) | planificado (G09) | Contrato modelo revisado por abogado |
| A.6.3 | Information security awareness, education and training (concienciación) | sí | Nada formal; los `docs/` sirven de material | falta | Charla de 30 min con asistencia y versión leída (H06f) |
| A.6.4 | Disciplinary process (proceso disciplinario) | sí, reducido | Lo define el reglamento interno de trabajo del restaurante (CT Art. 44: sin multas fuera del reglamento) | falta | Referencia al reglamento |
| A.6.5 | Responsibilities after termination or change of employment (al terminar) | sí | La baja revoca la cuenta el mismo día (G04); el recordatorio de confidencialidad al salir, falta | parcial | `personal.spec.ts`; acta de salida (falta) |
| A.6.6 | Confidentiality or non-disclosure agreements (confidencialidad) | sí | **Obligación legal** (LOPDP Art. 47.10; infracción grave 68.9): acuerdo aceptado antes del acceso, versión y fecha guardadas, renovación anual; sin aceptación vigente la RLS niega el acceso (R22 de la nota PD) | falta | Plantilla (H06f); acuerdo por cuenta (G04) |
| A.6.7 | Remote working (trabajo remoto) | sí | El desarrollador trabaja desde casa | falta | Reglas de media página: red, pantalla, disco cifrado (H06f) |
| A.6.8 | Information security event reporting (reporte de eventos) | sí | Cómo reporta un empleado algo raro (p. ej. un comprobante falso) | falta | Canal en §7.5 |

### 4.3 Controles físicos (A.7, 14)

| Nº | Título (traducción libre) | Aplica | Cómo lo cubre o cubriría | Estado | Evidencia |
| --- | --- | --- | --- | --- | --- |
| A.7.1 | Physical security perimeters (perímetros) | heredado | Sin oficinas ni centro de datos propios; lo cubren los centros de datos de Supabase (AWS) y Vercel | heredado | Páginas de seguridad de los proveedores con fecha (§6.1) |
| A.7.2 | Physical entry (entrada física) | heredado | Igual que A.7.1 | heredado | Igual |
| A.7.3 | Securing offices, rooms and facilities (oficinas) | heredado | Igual | heredado | Igual |
| A.7.4 ★ | Physical security monitoring (vigilancia física) | heredado | Igual | heredado | Igual |
| A.7.5 | Protecting against physical and environmental threats (amenazas físicas y ambientales) | heredado | Igual | heredado | Igual |
| A.7.6 | Working in secure areas (áreas seguras) | heredado | Igual | heredado | Igual |
| A.7.7 | Clear desk and clear screen (escritorio y pantalla despejados) | sí, reducido | Bloqueo de pantalla en el portátil y en las tablets o PC del panel; nada impreso con datos | falta | Regla en el documento de trabajo remoto y de uso del panel |
| A.7.8 | Equipment siting and protection (ubicación de equipos) | sí, reducido | Un portátil de desarrollo; equipos del restaurante para el panel | falta | Inventario de equipos con responsable (§8.9) |
| A.7.9 | Security of assets off-premises (activos fuera de las instalaciones) | sí, reducido | El portátil sale de casa | falta | Mismo inventario |
| A.7.10 | Storage media (medios de almacenamiento) | sí, reducido | Disco cifrado (BitLocker: DUDOSO si está activo); sin USB con datos; respaldos cifrados con age (regla 4): el nocturno y, desde el 28-oct-2026, el de antes de publicar (`respaldar-prod.sh`, `docs/08`). Si un paso de ese script falla, borra los `.sql` en claro al salir; si la corrida se corta, lo volcado puede quedar en claro hasta que la corrida siguiente lo borra al empezar. La llave privada de age sigue en un archivo del escritorio de esa misma laptop: age protege las copias que salen de ella (los artefactos de GitHub), no las de la laptop, que solo están tan protegidas como su disco (R27) | falta | Captura del estado de BitLocker; la llave privada fuera de la laptop (gestor de contraseñas y USB, `docs/08`) y el archivo del escritorio borrado; borrar las 44 carpetas de antes de publicar sacadas hasta el 27-oct-2026, que siguen en claro (con permiso del dueño); el plazo de las copias cifradas de antes de publicar (dueño, §8.6) |
| A.7.11 | Supporting utilities (servicios de apoyo) | heredado | Energía y climatización del centro de datos | heredado | Proveedores |
| A.7.12 | Cabling security (cableado) | heredado | Igual | heredado | Proveedores |
| A.7.13 | Equipment maintenance (mantenimiento) | heredado | Igual | heredado | Proveedores |
| A.7.14 | Secure disposal or re-use of equipment (eliminación de equipos) | sí, reducido | Borrado seguro al cambiar el portátil | falta | Regla escrita |

### 4.4 Controles tecnológicos (A.8, 34)

| Nº | Título (traducción libre) | Aplica | Cómo lo cubre o cubriría | Estado | Evidencia |
| --- | --- | --- | --- | --- | --- |
| A.8.1 | User endpoint devices (dispositivos de usuario) | sí | Portátil del desarrollador: actualizaciones, cifrado, antivirus del sistema | falta formal | Lista de comprobación del equipo (H06f) |
| A.8.2 | Privileged access rights (acceso privilegiado) | sí | `service_role` nunca va al navegador (`docs/08`); el admin se asciende solo por SQL; `guard_profile` impide el auto-ascenso (S3); MFA del admin (H09); 2FA de las cuentas de GitHub/Vercel/Supabase DUDOSO | parcial | `verify:schema` (PATCH role → 403); captura del 2FA |
| A.8.3 | Information access restriction (restricción de acceso) | sí | RLS en todas las tablas y buckets (S2); funciones internas revocadas a `anon` y `authenticated` (S4, D21) | hecho | `verify:schema` §2 y §4; migración `20261009170000_fase4_privilegios_de_funciones.sql` |
| A.8.4 | Access to source code (acceso al código) | sí | Repositorio privado en GitHub; commits de la cuenta del negocio (G5) | hecho | Configuración del repositorio; `git log` |
| A.8.5 | Secure authentication (autenticación segura) | sí | Límites de Supabase Auth; MFA TOTP del dueño y del personal (H09; `enroll_enabled = true` en `supabase/config.toml`); reautenticación fuerte con contraseña, código y motivo en los ajustes sensibles (S15) | hecho | `mfa.spec.ts`; `verify:schema` con JWT `aal1`/`aal2`; `verificar-reautenticacion-ajustes.sql` |
| A.8.6 | Capacity management (capacidad) | sí | Escalado por los proveedores; límites propios (S6, S8); agregaciones en SQL por el tope de 1 000 filas (B9) | parcial | Panel de uso de Supabase/Vercel |
| A.8.7 | Protection against malware (malware) | sí | Los documentos del personal quedan «en revisión» (`pending_scan`) hasta que los libere un antivirus (DR37, sin decidir) o el dueño con una nota (G10, interino); los comprobantes de pago, sin escaneo | parcial | Migración `20261013040000`; resultado del escaneo por archivo cuando exista |
| A.8.8 | Management of technical vulnerabilities (vulnerabilidades técnicas) | sí | `npm audit` en CI que falla cerrado; excepciones con fecha de vencimiento en `scripts/auditar-dependencias.mjs`. El 23-oct encontró tres avisos en Next 16.3.8, la versión de producción (F-78): el arreglo (16.4.3) está listo en `fix/next-16-4` y espera el permiso del dueño para publicarse; faltan plazos escritos (crítico 7 días, alto 30, medio 90, ASVS 15.1.1) | parcial | `docs/41` F-78; salida de `npm run audit:deps` |
| A.8.9 ★ | Configuration management (configuración) | sí | `supabase/config.toml` versionado; `next.config.ts`; `lib/csp.ts`; `lib/env.ts` valida el entorno; ajustes del dashboard listados en `docs/08` | parcial | Tabla «Configuración pendiente en Supabase» con estado real |
| A.8.10 ★ | Information deletion (borrado) | sí | `anonymize_old_orders`, `delete_my_account`, cola de comprobantes; job mensual con `pg_cron` (H08) | hecho manual; automático planificado (H08) | `verify:schema` §7b; `retention_runs` |
| A.8.11 ★ | Data masking (enmascaramiento) | sí | `track_orders` devuelve solo campos seguros; `show_holder_id`; cédula del programa de clientes como HMAC y enmascarada (H16); k ≥ 3 en marketing (H14) | parcial | Pruebas de `track_orders` (H06c); EIPD breve de H14 |
| A.8.12 ★ | Data leakage prevention (fuga de datos) | sí | Exportación solo del propio titular (`export_my_data`); para una autoridad, solo el periodo pedido, con segundo factor, motivo y huella del archivo (G06) | hecho | `gerencia-clientes.spec.ts`; bitácora de exportaciones |
| A.8.13 | Information backup (copias de respaldo) | sí | Respaldo nocturno propio (R38, 2026-10-12): `supabase db dump` + extras, cifrado con age, 30 días en GitHub Actions, restauración ensayada (`docs/08`); respaldo con `pg_dump` antes de migraciones de riesgo. Sin los archivos de Storage | parcial (falta Storage) | Política de respaldo y prueba de restauración (§8.6, H06f) |
| A.8.14 | Redundancy of information processing facilities (redundancia) | heredado | Redundancia del proveedor (que Vercel sea multi-AZ lo dice la nota ISO §8.4 sin fuente: DUDOSO); Supabase en una sola región sin HA | heredado / parcial | Página de seguridad y conformidad de Vercel; R28 aceptado |
| A.8.15 | Logging (registro de eventos) | sí | `order_events` (S7); `lib/log.ts` sin datos personales (H04); logs de Auth (1 día en Free); `audit_log` (G01, **hecho el 2026-10-12**: solo agregar, 5 años, triggers de rol, módulos, configuración, datos bancarios y anonimizaciones); `retention_runs` (H08) | parcial | `verify:schema` §7; inventario §8.5 |
| A.8.16 ★ | Monitoring activities (monitoreo) | sí | `/api/health` listo (B4.3); faltan el monitor externo y Sentry sin datos personales (DR8, Q-B4.2) | falta | Captura del monitor y de Sentry con un error de prueba |
| A.8.17 | Clock synchronization (sincronización de relojes) | heredado | Hora del servidor (`now()`) para consentimientos y eventos; NTP lo dan los proveedores | hecho / heredado | `guard_profile` fija `consent_at`; trigger de `paid_at` (H06b) |
| A.8.18 | Use of privileged utility programs (utilidades privilegiadas) | sí | SQL Editor y `psql` solo por dueño y desarrollador; nada a mano en el dashboard (B1) | parcial | Regla B1; bitácora de Supabase |
| A.8.19 | Installation of software on operational systems (instalación de software) | sí | `npm ci` con lock; Vercel construye desde git; sin instalación manual | hecho | `ci.yml`; `package-lock.json` |
| A.8.20 | Networks security (seguridad de redes) | heredado | Redes del proveedor; «Enforce SSL» y «Network Restrictions» de Supabase sin confirmar (DUDOSO) | heredado | Captura de la configuración de red |
| A.8.21 | Security of network services (servicios de red) | heredado | TLS 1.2/1.3 y HTTPS obligatorio en Vercel; pooler de Supabase | heredado | Páginas de los proveedores |
| A.8.22 | Segregation of networks (segregación de redes) | heredado | La hace el proveedor; lo propio es separar entornos (A.8.31) | heredado | — |
| A.8.23 ★ | Web filtering (filtrado web) | no | No hay red corporativa que filtrar; a lo sumo, filtrado DNS en el portátil. Se revisa si hay oficina | no aplica | Justificación aquí |
| A.8.24 | Use of cryptography (criptografía) | sí | TLS en tránsito, AES-256 en reposo (declarado por los proveedores), bcrypt; `.p12` del SRI en Vault (H25); HMAC de cédula (H16); las cédulas siguen en claro: su cifrado está diseñado (D47, DR40) y espera Q-B9.2b | parcial | «Política de cifrado» de `docs/00` §5; inventario de llaves §8.2; D47 en `docs/09` |
| A.8.25 | Secure development life cycle (ciclo de desarrollo seguro) | sí | `docs/00` (reglas), `docs/21` (fases con riesgos), definición de «hecho» (§12 de `docs/00`), PR por fase | hecho | `docs/00` §12 |
| A.8.26 | Application security requirements (requisitos de seguridad) | sí | Reglas S1–S11 y D1–D10; matriz `docs/23`; selección ASVS en §8.3 | hecho | `docs/23` |
| A.8.27 | Secure system architecture and engineering principles (arquitectura segura) | sí | «La seguridad vive en Postgres»; tres clientes no intercambiables; sin backend propio que toque datos (`docs/01`) | hecho | `docs/01`; decisiones en `docs/09` |
| A.8.28 ★ | Secure coding (codificación segura) | sí | TypeScript estricto sin `any`, ESLint 9, `max-lines` 300, límites de entrada, mensajes sin detalle técnico (C4–C6; C6 parcial); regla «no confiar en cabeceras» tras `seguridad-bd-1` | hecho (C6 parcial) | CI; `scripts/excepciones-max-lines.json` |
| A.8.29 | Security testing in development and acceptance (pruebas de seguridad) | sí | `verificar-esquema.mjs` (RLS por rol, precios, concurrencia, límites) con la matriz rol × función completa (§4b) y `verificar-privilegios.mjs`; e2e de cabeceras y CSP en Chromium y WebKit; revisión adversaria de RLS y de dinero (B9.3); sin pentest externo | parcial | Salidas de `ci:local`; `docs/historial/auditoria-final-1-rls.md` y `-2-dinero.md`; opcional: pentest de un par con alcance escrito |
| A.8.30 | Outsourced development (desarrollo externalizado) | no | No hay desarrollo subcontratado. La asistencia de IA **no** se considera desarrollo externalizado (interpretación propia, DUDOSO), pero se declara en `AI-USAGE.md` y todo el código se revisa | no aplica (con nota) | `AI-USAGE.md` |
| A.8.31 | Separation of development, test and production environments (separación de entornos) | sí | CI contra Supabase local en Docker; **los previews de Vercel usan la base de producción** (regla 10) | parcial | Decisión: Vercel Authentication en previews o staging (R09) |
| A.8.32 | Change management (gestión de cambios) | sí | Migraciones idempotentes con timestamp, `docs/02` en el mismo commit, orden seguro con respaldo y rollback (regla 4), Conventional Commits, `CHANGELOG.md` | hecho | `supabase/migrations/`; `CHANGELOG.md` |
| A.8.33 | Test information (datos de prueba) | sí | `seed.sql` solo catálogo; las suites se niegan fuera del Supabase local (`ci:local`, `e2e-dev`, `--allow-remote` en `verify:schema`); la suite completa, solo sobre una base nueva (F-106); el sembrador de B5 con semilla y borrado | hecho | `docs/08`; `docs/43` §6 |
| A.8.34 | Protection of information systems during audit testing (protección durante auditorías) | sí | La suite nunca corre contra producción desde CI; en local solo con permiso (B10); las auditorías `docs/11` y `docs/26` fueron de solo lectura | hecho | `docs/00` B10; cabecera de `docs/26` |

### 4.5 Resumen

| Estado | Controles |
| --- | --- |
| hecho (incluye «hecho manual» y «hecho con nota») | 22 |
| parcial | 39 |
| planificado (Hxx/Gxx) | 2 |
| falta (incluye «falta formal») | 15 |
| heredado | 13 |
| no aplica | 2 |

Revisado el 25-oct-2026 (B9.5): cambiaron 17 filas con lo hecho desde el
12-oct (MFA, cuentas y permisos del personal, ficha del empleado, oficios de
autoridades, datos de prueba) y lo que se encontró (F-78 en A.8.8).
Conteo propio sobre las tablas (algunos controles tienen dos marcas; se contó
la primera). Con 2 exclusiones y 13 heredados (9 de ellos los físicos del
centro de datos), quedan 15 controles fuera de aplicación directa, cerca del
rango que las fuentes dan para un SaaS remoto pequeño (9–11 no aplicables; en
una startup remota, 15–25; PROBABLE).

---

## 5. Privacidad (ISO/IEC 27701:2025 y LOPDP)

ISO/IEC 27701:2025 (edición 2, octubre de 2025: mes CONFIRMADO; día 14
PROBABLE) ya no es extensión de la 27001: es una norma de gestión
independiente, certificable sola (PROBABLE). Sus controles van en tres
tablas: A.1 responsable, A.2 encargado y A.3 compartidos; el total (78 u 86)
y la numeración exacta son DUDOSOS (fuentes secundarias que chocan). El Ojo
del Amo es **responsable** de sus clientes y, como operador del SaaS,
**encargado** de los demás restaurantes: le tocan A.1, A.2 y A.3. Ecuador
vende la versión anterior (NTE INEN-ISO/IEC 27701:2021, 115,50 USD).

### 5.1 Cruce obligación ↔ control ↔ evidencia

Fuente: `iso-27701-y-lopdp.md` §3 (títulos de 27701 PROBABLES; artículos
CONFIRMADOS salvo marca).

| Obligación LOPDP / RGLOPDP | 27701:2025 | 27002:2022 | Evidencia del sistema | Estado |
| --- | --- | --- | --- | --- |
| Bases legítimas (Art. 7; interés legítimo con ponderación, Res. 2025-0041-R Arts. 6 y 18) | A.1.2.2, A.1.2.3, A.1.2.4, A.1.2.5 | 5.31, 5.34 | `profiles.consent_version/consent_at`, `orders.consent_version/consent_at`, `health_consent_at`; columna `legal_basis` en el RAT (§5.2) | consentimiento y salud: hecho; RAT: borrador aquí, producto en G01/H07 |
| Información al titular (Art. 12, numerales 1–17) | A.1.3.3, A.1.3.4 | 5.34 | `/privacidad` y `/terminos` en `messages/*.json` (`legal.*`); `PRIVACY_VERSION = "2026-10-09"` en `lib/legal.ts`; v1.1 (H07) debe nombrar sub-encargados y países | política v1 publicada; responsable en `null` |
| Derechos (Arts. 13–20; RGLOPDP Arts. 14–16 registro de solicitudes) | A.1.3.5–A.1.3.11, A.2.3.2 | 5.34, 8.10, 8.11 | `export_my_data()`, `delete_my_account()` desde Mi cuenta; tabla `data_subject_requests` con vencimiento a 15 días (pendiente) | exportación y supresión: hechas (prueba columna por columna en H06c); registro de solicitudes: falta |
| RAT (RGLOPDP Art. 38: ≥ 100 trabajadores; Art. 39: también con menos si no es ocasional o hay categorías especiales → **probablemente obligado**; Art. 44 encargado; actualización anual, Res. 2026-0005-R Art. 6) | A.1.2.9, A.2.2.7, A.2.5.4 | 5.9, 5.12, 5.33 | Borrador §5.2; generado desde la configuración del tenant con los 9 campos (nota PD R20) | borrador aquí; planificado (G01/H07) |
| Análisis de riesgos y EIPD (Arts. 40–42; RGLOPDP Arts. 29–32; consulta en 5 días término, Art. 31) | A.1.2.6; cláusula 6 | 5.7, 8.8 | §3 de este documento con el método; EIPD breve del perfilamiento y la geolocalización (H14); EIPD de RRHH antes de G09; `npm audit` como evidencia técnica | riesgos: hecho aquí; EIPD: planificado (H14, G09) |
| DPD (Art. 48; RGLOPDP Arts. 49–57; Res. 2025-0028-R Art. 10.13; Oficio SPDP-IRD-2026-0283-O) | cláusula 5.3; A.3.4 | 5.2, 5.4 | Acta de designación, registro en el SISPDP, contacto en la política (Art. 12.9) | pendiente (§2.3) — PROBABLE que haga falta |
| Seguridad (Art. 37; RGLOPDP Arts. 33–36) | A.3.8, A.3.9, A.3.23–A.3.29 | 5.15–5.18, 8.2, 8.3, 8.5, 8.13, 8.15, 8.16, 8.24, 8.25–8.29, 8.31, 8.32 | RLS en todas las tablas, funciones `SECURITY DEFINER` con `search_path` y privilegios explícitos; cabeceras HTTP; CI | RLS y funciones: hecho; MFA, bitácora, respaldo: planificado |
| Notificación de vulneraciones (Arts. 43–46; RGLOPDP Arts. 24–28; Res. 2026-0040-R Arts. 8–13) | A.3.11, A.3.12, A.2.2.6 | 5.24–5.28 | Runbook §7 con plazos 2/5/3 y plantilla con los campos del RGLOPDP Art. 26 | runbook aquí; registro vacío |
| Encargado y contrato (Art. 34; RGLOPDP Arts. 40–47; Res. 2025-0006-R; Oficio SPDP-IRD-2026-0112-O) | A.1.2.7, A.2.2.2, A.2.2.5, A.2.5.7–A.2.5.9, A.2.4.3 | 5.19–5.23, 5.14 | Contrato por tenant (§6.4), lista pública de sub-encargados con país, acta de devolución o borrado en 5 días término (Res. 2025-0030-R Art. 24) | planificado (H39c) |
| Transferencias internacionales (Arts. 55–61; RGLOPDP Arts. 71–78; Res. 2026-0004-R) | A.1.5.2–A.1.5.4, A.2.5.2, A.2.5.3 | 5.14, 5.31 | Columna «ubicación» por sub-encargado en el RAT; hoy no hay transferencia (§6.3) | hecho (análisis); CONFIRMADO texto / PROBABLE aplicación |
| Confidencialidad del personal (Art. 47.10; Art. 70.3 encargado; infracción grave 68.9) | A.3.18, A.3.17 | 6.6, 6.3, 6.2 | Acuerdo aceptado antes del acceso con versión y fecha; sin aceptación vigente la RLS niega | falta (G04; plantilla en H06f) |
| Registro Nacional de Protección de Datos (Art. 51; RGLOPDP Arts. 84–86: 10 días término) | A.1.2.9 | 5.31 | El RAT exporta los 9 datos del Art. 51 | el módulo para bases privadas no parece operar aún (DUDOSO; plazo de la SPDP hasta ~feb-2027) |
| Privacidad desde el diseño y por defecto (Art. 39; RGLOPDP Arts. 59–60; infracción leve 67.2) | A.1.4.2–A.1.4.5, A.1.4.7, A.2.4.2 | 8.3, 8.11, 8.12 | Módulos apagados por defecto (H14); `handle_new_user` retira teléfono y cédula de los metadatos de Auth; bucket privado y URL firmadas (H14, G10); sin datos de terceros en el bundle (D6) | parte hecha (Fase 4); el resto por módulo |
| Conservación y borrado (Art. 10.i; Res. 2025-0030-R; comprobantes 7 años) | A.1.4.8, A.1.4.9, A.1.4.6 | 8.10, 5.33 | `CONTACT_RETENTION_DAYS = 90`, `BILLING_RETENTION_YEARS = 7`, `orders.anonymized_at`, `orders_retention_idx`; job `pg_cron` (H08) | constantes y columnas: hechas; job: planificado (H08) |
| Comunicaciones a autoridades (Art. 36.3; Art. 11 proporcionalidad) | A.1.5.5, A.2.5.4–A.2.5.6 | 5.28, 5.31 | Submódulo de requerimientos con oficio, alcance, aprobador y hash (G06) | planificado (G06) |
| Decisiones automatizadas e IA (Art. 20; Art. 12.17; Res. 2026-0009-R no leída) | A.1.3.11 | 5.34 | Cada uso de IA marcado en el RAT; sin decisiones con efecto jurídico sin intervención humana (`docs/16`) | no hay IA en producción; Res. DUDOSA |

### 5.2 Registro de actividades de tratamiento (RAT), borrador

Campos del RGLOPDP Art. 38, con las tablas reales de `docs/02`. Responsable:
El Ojo del Amo (razón social y RUC pendientes, `lib/legal.ts`). Encargado:
el desarrollador (operación de la plataforma). Sub-encargados con ubicación:
Supabase (base, Auth y Storage, AWS `us-east-1`, EE. UU., desde el 4-nov-2026 por
D122; antes `ca-central-1`, Canadá) y Vercel
(aplicación, EE. UU.; región exacta DUDOSA). Sin transferencias
internacionales (§6.3). Se actualiza al menos una vez al año.

| # | Tratamiento | Base legal | Datos y dónde | Titulares | Conservación | Quién accede |
| --- | --- | --- | --- | --- | --- | --- |
| T1 | Atender pedidos (web y panel) | Ejecución del contrato (Art. 7.5) | Nombre, teléfono, dirección, referencia, notas, mesa, personas, reserva: `orders`, `order_items.notes` | Clientes e invitados | 90 días desde el pedido, cerrado o no (D63), retirados cada madrugada por `contact-retention-daily` y también por la corrida mensual y «Aplicar ahora» (`anonymize_expired_contact`, D64; R29) | Admin; el cliente los suyos |
| T2 | Facturar | Obligación legal (Art. 7.2; Reglamento de Comprobantes Art. 41) | `billing_name`, `billing_id`, `billing_email`, `billing_address` en `orders`; `billing_email` también en consumidor final (`seguridad-bd-14`, se corrige en H06b) | Clientes que piden factura | 7 años | Admin; contador; quien cobra, solo los datos de la última venta cobrada de una cédula o un RUC exactos, mientras se conservan, para la misma factura (`billing_buyer_lookup`, 28-oct; v2, D64; auditado, `docs/22` 2.13) |
| T3 | Alergias (dato de salud) | Consentimiento expreso (Art. 26; `health_consent_at`, constraint `orders_allergy_needs_consent`) | `orders.allergy_notes` | Clientes que lo autorizan | 90 días con el contacto | Admin y cocina (visible en `OrderCard`) |
| T4 | Cuentas de clientes | Ejecución del contrato; consentimiento de la política | `profiles`: `email`, `full_name`, `phone`, `cedula`, `consent_version`, `consent_at`; `auth.users` (correo, hash bcrypt, logs de Auth) | Clientes registrados | Mientras exista la cuenta; `delete_my_account` | El titular y el admin; quien cobra, el nombre y el correo con la cédula o el RUC exactos de la cuenta, para llenar su factura (`billing_buyer_lookup` v2, D64; auditado) |
| T5 | Comprobantes de transferencia | Ejecución del contrato | Imagen o PDF en el bucket `payment-receipts` (puede contener datos bancarios del cliente); `orders.payment_receipt_url` | Clientes que pagan por transferencia | 90 días; cola `receipt_cleanup_queue` | Admin; hoy cualquiera con la URL (R10) |
| T6 | Prueba del consentimiento | Obligación de demostrar (Arts. 10.k, 47.2) | `consent_version`, `consent_at` en `profiles` y `orders` | Clientes e invitados | Con el registro al que pertenecen | Admin |
| T7 | Auditoría de pedidos | Interés legítimo (seguridad y contabilidad) | `order_events`: actor (uuid), evento, fecha; `note` guarda `customer_name` al borrar (`seguridad-bd-4`, se corrige en H11) | Clientes; admin | Sin límite (sin datos personales, salvo el hallazgo) | Admin |
| T8 | Límites de intentos | Interés legítimo (seguridad, Art. 7.8) | `rate_limits.key`: IP o teléfono | Visitantes | 1 día (se limpia sola) | Nadie por la API; solo `rate_limit_hit` |
| T9 | Datos bancarios para cobrar | Ejecución del contrato; dato de un tercero (D6) | `payment_settings`: banco, cuenta, titular, cédula del titular (`show_holder_id`) | Titular de la cuenta | Mientras se use | Admin; el público solo lo imprescindible |
| T10 | Cuentas del personal (futuro) | Contrato laboral y obligación legal (Art. 7.2 y 7.5) | `staff_members` (G04): nombre, cédula, correo, teléfono, rol | Personal | Relación + 5 años, luego bloqueo (`docs/25` §5.1) | Admin, RRHH |
| T11 | Bitácora de acciones (futuro) | Obligación de demostrar (Art. 10.k) | `audit_log` (G01): quién, cuándo, qué, identificadores | Personal y clientes | 5 años (diseño propio) | Admin; `audit.view` |

Fuera del RAT del restaurante: los datos del desarrollador en GitHub, Vercel
y Supabase (cuentas propias) y los errores en Sentry (sin datos personales,
DR8).

### 5.3 Resoluciones y oficios de la SPDP que aplican

| Norma | Fecha | Para qué sirve aquí | Marca |
| --- | --- | --- | --- |
| Res. SPDP-SPD-2025-0003-R (Guía de riesgos y EIPD, v1) | 29-abr-2025; RO 4.º Supl. 41 del 19-may-2025 | Capítulo I obligatorio; método de §3 | CONFIRMADO (texto) / PROBABLE (RO) |
| Guía de riesgos y EIPD **v2** (118 pp.) | 2026 | Recomienda 27001, 27701 y OWASP ASVS; EIPD «por defecto» | CONFIRMADO (texto) / DUDOSO (resolución y RO que la aprobaron) |
| Res. SPDP-SPD-2025-0006-R (cláusulas en contratos) | 30-abr-2025 | 12 defectos prohibidos; modelo 2 responsable–encargado (§6.4) | CONFIRMADO |
| Res. SPDP-SPD-2025-0024-R (alcance de transferencias) | 25-jul-2025 | Qué capítulos se aplican juntos | PROBABLE |
| Res. SPDP-SPD-2025-0028-R (reglamento del DPD) | 30-jul-2025; RO 105 del 19-ago-2025 | Art. 10.13: prestadores de TI designan DPD | PROBABLE (no se vio el PDF oficial) |
| Res. SPDP-SPD-2025-0030-R (seudonimización, bloqueo, eliminación) | 7-ago-2025 | Devolución o borrado en 5 días término al terminar el encargo (Art. 24); registro de reidentificaciones (Art. 7) | CONFIRMADO |
| Res. SPDP-SPD-2025-0041-R (interés legítimo) | 7-nov-2025 | Lista de medidas de seguridad de ejemplo (cifrado, MFA, trazabilidad, confidencialidad con proveedores); mercadotecnia (Art. 11); registro de ponderaciones (Art. 18) | CONFIRMADO (la cláusula de conservación «5 años / +2» no se localizó: DUDOSO) |
| Res. SPDP-SPD-2026-0004-R (transferencias) | 28-ene-2026; RO 3.er Supl. 225 del 13-feb-2026 | Art. 23: el encargo no es transferencia; Art. 4: 3 años de documentación; Disp. Trans. Cuarta: Registro Nacional en 12 meses | CONFIRMADO (RO leído) |
| Res. SPDP-SPD-2026-0005-R (gran escala, MTGE) | 2-feb-2026; RO 1.er Supl. 231 del 25-feb-2026 | Puntaje ≥ 6 = gran escala → DPD, EIPD, auditoría anual; fórmula inconsistente | CONFIRMADO (texto) / PROBABLE (RO) / DUDOSO (resultado) |
| Oficio SPDP-IRD-2026-0112-O | feb-2026 | El contrato de encargo es «obligación legal imperativa» | PROBABLE |
| Oficio SPDP-IRD-2026-0221-O | 11-may-2026 | El MTGE se aplica por tratamiento; datos sensibles no implican gran escala por sí solos | PROBABLE |
| Oficio SPDP-IRD-2026-0283-O | jul-2026 | Lectura amplia del DPD para prestadores de TI | PROBABLE |
| Res. SPDP-SPD-2026-0009-R (sistemas de IA) y 2026-0037-R (reforma) | 2026 | Existen en el índice; sin PDF | DUDOSO (contenido) |
| Res. SPDP-SPD-2026-0039-R (biometría) | 9-sep-2026 | Biometría fuera del producto base | PROBABLE (publicación) |
| Res. SPDP-SPD-2026-0040-R (notificación de vulneraciones) | 9-sep-2026; RO 1.er Supl. 376 del 24-sep-2026 | Plazos y canal de §7 | CONFIRMADO (PDF firmado) / PROBABLE (RO) |

---

## 6. Proveedores y encargo del tratamiento (A.5.19–5.23, LOPDP Art. 34)

### 6.1 Lista de proveedores

Solo lo que las notas confirmaron en las páginas oficiales el 2026-10-09; los
documentos de certificación no se descargaron, así que se escribe «declara».

| Proveedor | Qué hace | Dónde | Qué declara | DPA y sub-encargados | Avisos |
| --- | --- | --- | --- | --- | --- |
| **Supabase** (Supabase Pte. Ltd., Singapur) | Postgres, Auth, Storage, Realtime | AWS `us-east-1` (EE. UU.) desde el 4-nov-2026 (D122; antes `ca-central-1`, Canadá), CONFIRMADO por la API del proyecto (`docs/02`, `docs/08`); los datos se procesan «principalmente» en la región elegida (DPA) | ISO 27001 y SOC 2 Type 2 (informes solo en planes Team/Enterprise); AES-256 en reposo, TLS 1.2+ en tránsito; HIPAA solo con add-on | DPA v1 del 1-ago-2026, aceptado con los términos (cláusula 12.2); lista del 1-jun-2026: AWS, Cloudflare, Google, Fly.io (alojamiento), Upstash y Vercel (comunicación y soporte) | Brecha: «sin demora indebida y, cuando sea factible, dentro de 48 horas»; cambios de sub-encargados con 30 días de aviso y 5 días para objetar; conserva los datos 30 días tras terminar y luego borra |
| **Vercel** (Vercel Inc., EE. UU.) | Ejecuta la aplicación Next.js; CDN; firewall y DDoS | «Instalaciones primarias de procesamiento» en EE. UU. (DPA); funciones por defecto en `iad1` para proyectos nuevos; la región real del proyecto es DUDOSA (no consta en `docs/08`) | ISO/IEC 27001:2022 (aparece en el directorio de Schellman), SOC 2 Type 2, PCI DSS (AOC), EU-U.S. DPF; AES-256 y TLS 1.3; copias internas cada 2 h por 30 días, no disponibles al cliente | DPA del 17-mar-2026, vigente desde el 31-mar-2026: AWS, Google Cloud, Azure; en su centro de confianza figuran además Datadog y Honeycomb | Brecha: «sin demora indebida», sin horas fijas |
| **GitHub** | Repositorio privado y CI (GitHub Actions) | — | Las notas no verificaron sus certificaciones; no se afirma nada | Términos del servicio; sin DPA revisado | En repos privados, CodeQL, dependency review y secret scanning no son gratis |
| Proveedor de correo (DR25) | SMTP de Supabase Auth, avisos, RIDE | El definitivo, por elegir; hoy el código manda por Resend (`api.resend.com`) o por el SMTP que el dueño pone en Configuración → Integraciones | — | Se nombra en la política v1.1 (H07) | — |
| Sentry (DR8) | Errores de la aplicación | No está conectado: `lib/log.ts` escribe en la consola (los registros de Vercel) hasta que exista la cuenta | — | `sendDefaultPii: false`, `beforeSend`, sin IP; se nombra en la v1.1 | — |
| Futuros (`docs/21`) | Motorizados | — | — | Entran a la lista del contrato de encargo al activarse | — |

**En uso desde entonces** (revisado contra el código el 29-oct, F-363; sus
contratos y certificaciones no se revisaron todavía, así que no se afirma
nada de ellos):

- **Anthropic** (`api.anthropic.com`): la IA de Marketing y la traducción,
  con la clave de Configuración → IA (`ai-weekly`, `translate`).
- **Google**: Gemini para las imágenes con IA
  (`generativelanguage.googleapis.com`, `ai-media`) y YouTube para la
  recolección de la competencia (`www.googleapis.com`, `sources-collect`).
- **Meta** (`graph.facebook.com`): Instagram para la recolección de la
  competencia (`sources-collect`).
- **PayPhone** (`pay.payphonetodoesposible.com`): la tarjeta en línea, apagada
  hasta tener sus claves (`payphone`).
- **Resend** (`api.resend.com`): el correo de las facturas y los avisos, si el
  dueño no pone su SMTP (`_shared/text-mail.ts`, `sri-invoices/email.ts`).
- **Hugging Face** (`MODEL_HOSTS` de `lib/csp.ts`): de ahí descarga el
  navegador del panel los modelos del traductor.
- **OpenFreeMap** (`MAP_HOSTS` de `lib/csp.ts`): los mosaicos del mapa. Photon
  no se usa.
- **Los servicios de avisos de cada navegador** (Web Push con VAPID,
  `push-order`): los avisos con el teléfono bloqueado, apagados (6.9).
- **El SRI** (`cel.sri.gob.ec`, `celcer.sri.gob.ec`) recibe las facturas por
  obligación tributaria: es la autoridad, no un encargado.

Revisión de esta lista: una vez al año en la revisión por la dirección
(§9.3) y cada vez que un proveedor avise un cambio.

### 6.2 Responsabilidad compartida (A.5.23)

| Lo hace el proveedor | Lo hace el proyecto |
| --- | --- |
| Centro de datos, red, hardware, hipervisor, cifrado de disco, parches del sistema, Postgres gestionado, TLS, DDoS, copias internas | RLS, policies y funciones; qué datos se guardan y por cuánto tiempo; claves y secretos; cuentas y MFA; CSP y cabeceras; dependencias; respaldos propios (en Free no hay otros); configuración del dashboard (contraseña mínima, Enforce SSL, Network Restrictions, OTP); contratos y avisos a titulares |

### 6.3 Por qué el encargo no es transferencia internacional

- **Regla:** LOPDP Art. 34 y Res. 2026-0004-R Art. 23: «el encargo de
  tratamiento no constituye una transferencia ni comunicación de datos
  personales». La cadena restaurante → SaaS → Supabase → AWS es encargo →
  sub-encargo → sub-encargo (RGLOPDP Art. 45). Nadie decide fines propios, así
  que no hay destinatario que se vuelva responsable. **No hacen falta
  cláusulas modelo, normas corporativas, certificación ni autorización, ni
  inscripción en el Registro de Transferencias.** CONFIRMADO (texto) /
  PROBABLE (aplicación a la nube: no hay criterio de la SPDP).
- **Cuatro deberes que sí quedan:** (1) contrato de encargo que autorice a
  los sub-encargados y diga dónde están (Art. 34 «ni siquiera para su
  conservación»); (2) política de privacidad que diga en lenguaje llano que
  los servidores están en EE. UU., la base (`us-east-1`, D122; la versión
  2026-11-04 ya lo dice) y la aplicación (Art. 12.10; falta nombrar el país
  de Vercel); (3) RAT con la ubicación de cada sub-encargado;
  (4) evidencia de garantías (DPA, lista de sub-encargados con fecha,
  certificaciones declaradas, región) guardada 3 años por analogía con el
  Art. 4 de la Res. 2026-0004-R (diseño propio, PROBABLE).
- **Plan B si la SPDP lo leyera como transferencia:** EE. UU. (y Canadá,
  donde estuvo la base hasta D122) no tiene declaración de nivel adecuado (solo la CAN, Art. 59); las CCM de la
  RIPD solo existen responsable a responsable (Art. 22) y las de encargo
  están excluidas (Art. 23); quedaría la autorización excepcional (LOPDP
  Art. 59; Res. 2026-0004-R Arts. 49–58), desproporcionada para un
  restaurante. Por eso: **consulta formal a la SPDP** (RGLOPDP Arts. 31 y 53),
  cuya respuesta obliga al consultante. DUDOSO (resultado).
- **Qué sí sería transferencia:** una cadena con RUC en otro país que vea
  datos de la sucursal ecuatoriana; un proveedor de IA o analítica que use los
  datos para sí; comunicar datos a una autoridad extranjera.
- Los DPA de Supabase y Vercel cubren RGPD (SCC 2021/914) y no mencionan
  Ecuador: valen como evidencia de medidas, no como cláusulas reconocidas por
  la SPDP. CONFIRMADO.

### 6.4 Contrato de encargo para vender el SaaS (cláusulas mínimas)

Base: LOPDP Art. 34; RGLOPDP Arts. 41–47; Res. 2025-0006-R Art. 4 (12
defectos prohibidos: ambigüedad, fines no legítimos, sin base, sin
transparencia, omitir la responsabilidad por seguridad, exceso de datos,
limitar derechos, transferencias sin garantías, exenciones de responsabilidad,
**sin plazo de conservación**, omisiones esenciales, otros) y Anexo I modelo
2 (referencial). Se firma al dar de alta cada tenant (nota PD R1) y lo revisa
un abogado antes del primer cliente (H39c).

1. Partes y papeles: restaurante = responsable; operador del SaaS =
   encargado; un contrato por RUC.
2. Objeto, duración, naturaleza, finalidad, categorías de datos, titulares y
   obligaciones (RGLOPDP Art. 41). Las «instrucciones documentadas» son la
   configuración del tenant y sus módulos encendidos; cambiar un interruptor
   queda en la bitácora.
3. Sub-encargados autorizados con país y función (Art. 45): Supabase
   (EE. UU., `us-east-1`, D122), Vercel (EE. UU.) y los que se sumen por fase; aviso de cambios
   con 30 días y derecho a objetar o terminar.
4. Seguridad «equiparable» (Art. 41): RLS por tenant, MFA para gerencia,
   cifrado del proveedor, bitácora inmutable, acceso de emergencia solo con
   autorización del tenant; referencia a la lista de medidas de la Res.
   2025-0041-R.
5. Incidentes: aviso al tenant en ≤ 2 días término por correo o el canal
   pactado (Res. 2026-0040-R Art. 11) con los campos del RGLOPDP Art. 26
   salvo la evaluación de riesgo (Art. 27); las 48 h de Supabase cuentan
   dentro de los 2 días.
6. Derechos: toda solicitud se reenvía al tenant en 2 días; herramientas
   para responder en 15 días.
7. Auditoría: el tenant puede revisar registros y procesos (Art. 47); se
   entregan la bitácora y los informes públicos de los proveedores (aviso
   honesto: en Free o Pro el informe SOC 2 de Supabase no se descarga).
8. Terminación: exportación completa, borrado en 5 días término con acta
   (Res. 2025-0030-R Art. 24), declaración de que los respaldos del proveedor
   persisten 30 días; lo que exija la ley queda bloqueado en base distinta.
9. Conservación por categoría, con plazo escrito.
10. Confidencialidad del personal del SaaS (Art. 70.3) y repetición e
    indemnidad (Anexo I x.5).
11. Transferencias: se declara que no hay; si el tenant pide un destinatario
    en el extranjero, se activa §6.3.
12. Ley y tribunales ecuatorianos; región de datos y cómo se avisa si cambia
    (DR10).

---

## 7. Incidentes y vulneraciones (A.5.24–5.28, LOPDP Arts. 43–46, Res. 2026-0040-R)

### 7.1 Definiciones y plazos

- **Incidente** (Res. 2026-0040-R Art. 3.1): evento que vulneró o
  probablemente vulnere la confidencialidad, integridad o disponibilidad de
  datos personales. Tipos (Arts. 4–5): confidencialidad, integridad,
  disponibilidad; dimensión temporal, permanente o irreversible.
- **Cuándo se notifica** (Art. 6; RGLOPDP Art. 24): cuando hay riesgo para
  los derechos y libertades de las personas.
- **No notificar es infracción grave** (Art. 8 y 9.4; LOPDP 68.7–8).

| Quién | A quién | Plazo | Canal | Fuente |
| --- | --- | --- | --- | --- |
| Encargado (desarrollador / SaaS) | Responsable (el dueño o el tenant) | **≤ 2 días término** | Correo electrónico, salvo que el contrato fije otro medio | LOPDP Art. 43; Res. 2026-0040-R Art. 11 |
| Responsable | SPDP, el organismo de regulación y control competente y el CSIRT (LOPDP Art. 43, reformado por la Ley de Ciberseguridad (R. O. 5.º Supl. 290, 22-may-2026)) | **5 días término** desde que recibe la comunicación | Formulario del SISPDP (otros canales solo si el sistema no está disponible); constancia automática por correo; triaje con AIxSPDP y revisión humana | LOPDP Art. 43; RGLOPDP Arts. 24–26; Res. 2026-0040-R Arts. 8, 11–16 |
| Responsable | Titulares afectados | **3 días término** cuando haya riesgo | Canales habituales (web, correo, mensaje directo); medio masivo solo si no hay canal | LOPDP Art. 46; Res. 2026-0040-R Art. 10 |

El cómputo exacto de «días término» no está verificado: la nota DE (R19) lo
equipara a días hábiles sin citar fuente, y el resto de notas no lo define
(DUDOSO: consultar al abogado). **Encadenamiento:** Supabase avisa en hasta 48 h; el
runbook cuenta esas 48 h dentro de los 2 días del encargado, así que quedan
como máximo 2 días menos lo que tardó el proveedor. Vercel no fija horas.

### 7.2 Criterio para decidir si un evento es incidente (A.5.25)

| Evento | ¿Incidente? | Ejemplos |
| --- | --- | --- |
| Lectura o copia de datos personales por quien no debía | Sí (confidencialidad) | Bucket público listado; cuenta de admin usada por un tercero; secreto en un commit; cédulas en un log |
| Cambio o borrado no autorizado | Sí (integridad) | Pedidos borrados por la suite fuera del local (R01); `profiles.role` cambiado |
| Base o web caída más de 1 h con pedidos en curso | Sí (disponibilidad) | Proyecto de Supabase pausado por inactividad |
| Intento bloqueado sin acceso | Evento, no incidente: se anota | `rate_limited`, 403 por RLS, intento de PATCH de `role` |
| Vulnerabilidad en una dependencia sin explotación conocida | Evento con plazo de parche (A.8.8) | Aviso de `npm audit` |

### 7.3 Runbook (A.5.26)

| Paso | Qué se hace | Quién | Plazo |
| --- | --- | --- | --- |
| 1. Detectar y anotar | Abrir una fila en el registro (§7.4) con hora, fuente (aviso de Supabase/Vercel, Sentry, cliente, personal, auditoría) y primera descripción | Desarrollador | Al momento |
| 2. Contener | Rotar la clave o contraseña expuesta; cerrar sesiones; apagar el interruptor del módulo; poner el bucket en privado; `rate_limits` más estrictos; si hace falta, desactivar temporalmente `create_order` | Desarrollador | Horas |
| 3. Evidencia (A.5.28) | Guardar sin editar: `order_events`, `audit_log`, logs de Auth y de Vercel (caducan en 1 día / 1 h: exportarlos ya), commits, capturas con fecha; nunca borrar la fila del registro | Desarrollador | Antes de las 24 h |
| 4. Clasificar | Tipo (C/I/D), dimensión, datos y titulares afectados, ¿hay riesgo para las personas? | Desarrollador + dueño | ≤ 1 día |
| 5. Avisar al responsable | Correo al dueño (o al tenant) con los campos del RGLOPDP Art. 26 menos la evaluación de riesgo (Art. 27) | Desarrollador | **≤ 2 días término** |
| 6. Notificar a la SPDP, al organismo de control competente y al CSIRT | Formulario del SISPDP; guardar la constancia | Dueño (responsable) o su DPD | **≤ 5 días término** desde el aviso |
| 7. Avisar a los titulares | Texto claro con, al menos: naturaleza, fecha o periodo estimado, medidas adoptadas y recomendaciones (Res. 2026-0040-R Art. 10), por la web, el correo o WhatsApp | Dueño | **≤ 3 días término** si hay riesgo |
| 8. Corregir la causa | Hallazgo en `docs/26` o sucesor, migración o cambio de código con su prueba, regla nueva en `docs/00` si aplica | Desarrollador | Según la severidad (§8.4) |
| 9. Cerrar y aprender (A.5.27) | Lección en el registro; revisar el riesgo en §3; acta en la revisión por la dirección | Dueño + desarrollador | Al cerrar |

### 7.4 Plantilla de registro

Un archivo privado del dueño (no va al repositorio porque contiene datos del
incidente); el repositorio solo guarda el número y la lección sin datos
personales.

| Campo | Contenido |
| --- | --- |
| Id y fechas | `INC-AAAA-NN`; detección, contención, avisos (2/5/3), cierre |
| Naturaleza | Tipo (confidencialidad / integridad / disponibilidad), dimensión (temporal / permanente / irreversible) |
| Titulares afectados | Número y categorías (clientes, invitados, personal) |
| Sistemas | Tablas, buckets, cuentas, proveedor |
| Causa | Técnica y humana |
| Volumen y tipos de datos | Columnas y cantidad de filas |
| Medidas | Contención, corrección, prevención |
| Evaluación del riesgo | La hace el responsable (RGLOPDP Art. 27) |
| Notificaciones | A quién, cuándo, constancia del SISPDP, texto enviado a los titulares |
| Evidencia | Dónde se guardó y hasta cuándo |
| Lección | Qué cambia en el SGSI |

Los campos de «Naturaleza» a «Evaluación del riesgo» son los del RGLOPDP
Art. 26. CONFIRMADO.

### 7.5 Contactos y canal interno (A.5.5, A.6.8)

| Quién | Para qué | Dato |
| --- | --- | --- |
| SPDP | Notificación de vulneraciones, consultas, registro del DPD | SISPDP: servicios.spdp.gob.ec; trámite gratuito en gob.ec |
| Organismo de control competente y CSIRT | Notificación de la vulneración (LOPDP Art. 43, reformado por la Ley de Ciberseguridad (R. O. 5.º Supl. 290, 22-may-2026); antes decía ARCOTEL) | Por confirmar cuáles son y su canal (pregunta para el abogado) |
| SRI | Comprobantes y requerimientos | `docs/22` |
| Supabase y Vercel | Avisos de brecha del proveedor, soporte | Correo de la cuenta del dueño (la cuenta debe tener un correo que alguien lea a diario) |
| Personal del panel | Reportar un evento (comprobante falso, pantalla rara, pedido que no cuadra) | Al dueño, que avisa al desarrollador el mismo día; canal exacto por definir en G04 |

Simulacro: una vez antes de la defensa (fecha en §9.2), con un incidente de
mesa (p. ej. «una `sb_secret_` apareció en un commit»), para medir si los 2
días se cumplen.

---

## 8. Operación (controles tecnológicos)

### 8.1 Identidades y accesos (A.5.15–5.18, A.8.2, A.8.5)

| Cuenta o rol | Hoy | Falta | Fase |
| --- | --- | --- | --- |
| `anon` (visitantes) | Solo `create_order`, `track_orders`, `get_payment_settings`, lectura de la carta; funciones internas revocadas (D21) | Matriz completa en la suite (`pruebas-4`) | H06c |
| `cliente` | Lee y edita lo suyo; `guard_profile` protege rol y correo | Prueba del cliente contra funciones internas | H06c |
| `admin` | Un solo rol, ascendido a mano por SQL; `is_admin()` sin segundo factor | MFA TOTP con `aal2` y recuperación; helper `isAdmin` único | H09, G03 |
| Personal del panel | No existe | Roles y permisos en Postgres, permisos temporales con vigencia, cuentas creadas por el admin con contraseña temporal visible una vez, baja el mismo día | G03, G04 |
| Cuentas del dueño y del desarrollador en GitHub, Vercel y Supabase | 2FA **pendiente de confirmar** (DUDOSO) | Activar 2FA, guardar códigos de recuperación, varios dueños en la organización de Supabase (lista de producción de Supabase) | §11, H06f |
| `service_role` / `sb_secret_` | No se usa en la app (`docs/08`); Supabase responde 401 si llega desde un navegador | Vivirá solo en los secretos de Supabase para la Edge Function de G04 (DR33) | G04 |
| Mínimo privilegio | RLS por verbo; `revoke` explícito; `permissions: contents: read` en la CI | Grants por columna en tablas nuevas; revisión trimestral de derechos | G03 |

**Reautenticación fuerte para los cambios críticos (fila 2.5 del plan de la
fase 2, 2026-10-15, corregida tras la revisión adversaria; A.8.5, A.8.2 y
A.8.32).** Una sesión abierta no basta para cambiar estas cosas, y lo exige
**la base** (`recent_strong_auth`; `docs/02`, «Automatizaciones y
reautenticación fuerte»): pausar o cambiar la hora de una automatización
(`set_automation`); agregar o borrar una tarifa de IVA
(`save_tax_rate_period`, `delete_tax_rate_period`); lo demás que cambia el
IVA de la factura, solo cuando ese valor cambia: la categoría de IVA de un
plato (`save_menu_item_tax`, y un trigger cierra el PATCH directo a
`menu_items.tax_category`), el régimen de una entidad legal
(`save_legal_entity`) y el catastro turístico o su licencia
(`save_sri_issuer`); y aprobar o rechazar un valor legal en la consola de la
plataforma (`platform_param_decide`). Cada uno pide un motivo de 3 a 300
caracteres que queda en la bitácora con el antes y el después. Desde D55
(29-oct) las tablas de configuración (`app_settings`, `payment_settings`) no
se escriben por la API, tampoco el dueño: antes un PATCH directo se saltaba
la RPC que pide todo esto (F-333, F-335).

Qué comprueba la base: (1) el JWT está en `aal2` y su `amr` trae `password` y
`totp` de los últimos 5 minutos (Supabase Auth los firma; refrescar el token
no los cambia); y (2) **el código salió de la app del dueño**: la sesión del
JWT (`session_id`) existe en `auth.sessions`, es de la misma persona y su
factor (`auth.sessions.factor_id`, el que la subió a `aal2`) es su TOTP
verificado **más viejo**, registrado hace **más de 24 horas**. Sin (2), quien
tenía una sesión robada (o solo la contraseña de una cuenta sin app)
registraba su propia app y cumplía (1) con ella (hallazgo SA-1); ahora esa
app es más nueva que la del dueño o tiene menos de 24 horas, y la base
responde `reauth_required`. Cerrar una sesión borra su fila, así que un JWT
de una sesión cerrada deja de servir aunque no haya vencido. **Consecuencia
para el dueño:** una app recién registrada (también si la vuelve a
registrar) espera 24 horas antes de servir para estos cambios; el cuadro lo
avisa con la hora exacta (`docs/08`, «Automatizaciones»).

El panel lo cumple con un cuadro (`StrongAuthDialog`) que vuelve a entrar con
la contraseña y pasa el código **en un cliente de Supabase aparte, en
memoria** (sin cookies ni canal entre pestañas), llama la RPC con ese cliente
y al final cierra esa sesión (`signOut` local): si el código falla, la sesión
del navegador y las otras pestañas siguen igual, y «Salir» sigue cerrando la
sesión de siempre (hallazgos REAUTH-01 y REAUTH-02).

Límites honestos: el control depende de que Supabase Auth firme `amr` con sus
tiempos y guarde `factor_id` en la sesión (documentado por Supabase, «JWT
fields» y «Multi-Factor Authentication»; lo prueban
`scripts/sql/verificar-automatizaciones.sql` §1 y §5 con sesiones y apps
sembradas, `verify:schema` §8u con sesiones firmadas que no alcanzan y la e2e
`automatizaciones.spec.ts` con una app real recién registrada); solo cuenta la
app TOTP (no un código por correo); una sesión fuerte vale para cualquier
cambio de esos 5 minutos; y queda un camino lento: la edad de la app se
cuenta desde que se registró, así que desde una sesión `aal2` robada se puede
**registrar una segunda app, dejarla envejecer 24 horas** (mientras la del
dueño siga puesta no sirve: no es la más vieja) y después **quitar la del
dueño y usarla en el acto**. Para que esa espera no pase en silencio, el
panel muestra en todas sus pantallas un aviso cuando la cuenta tiene más de
una app (el panel registra una sola), Configuración → Seguridad las lista con
su fecha y deja quitar la que sobra, y el cuadro de la reautenticación
también lo dice; con los avisos de Auth encendidos, además llega un correo al
registrarla (pasos del dueño en `docs/10`, fila 2.5). Al quitar la app del
dueño, él se queda sin una app que le sirva para entrar al panel, y cada
cambio crítico queda en la bitácora con su motivo. Sin aplicar todavía en el proyecto alojado:
pedir la contraseña actual al cambiarla (punto 21 de §13 y ASVS 6.2.3) y los
avisos por correo de cambio de contraseña y de factores (§11, punto 11).
Desde B9.1 (2026-10-25, respuestas del dueño a Q-B9.3 y Q-B8.4) la
reautenticación cubre también los plazos de conservación y subir un tope de
la IA (`set_app_setting`), el tope de consumidor final y el recargo de
servicio del emisor (`save_sri_issuer`) y mover una sucursal a otra entidad
legal (`save_branch`; una entidad nueva nace con su régimen sin
reautenticación, y para que el SRI autorice facturas con ella hacen falta
sus datos de emisor y una firma de ese RUC). Desde D56 (29-oct) también
apagar la exigencia del código (`admin_mfa_required`, `staff_mfa_required`;
encenderla no) y cambiar el banco, el tipo, el número, el titular o la
cédula de la cuenta bancaria ya guardada (`update_payment_settings`, con la
bitácora enmascarada): con una sesión robada en aal2, apagar la exigencia
dejaba el panel a una contraseña de distancia, y la cuenta es a donde
transfieren los clientes. Desde D79 (30-oct, migración `20261029330000`;
F-351) también ponerle una fecha a `rate_limits_disabled_until`, que apaga
los límites de intentos de la web pública: con una sesión robada se apagaba
la defensa contra la fuerza bruta (volver a encenderlos no la pide; la suite
de verificación los pausa con `service_role`). Apagar Facturación ya no deja sin efecto
`sri-dispatch`: `set_module_switch` lo niega mientras haya comprobantes de
producción en cola para el SRI (hallazgo SA-3). Una cuenta sin la app
registrada no puede hacer ninguno de estos cambios.

### 8.2 Secretos y llaves (A.8.24, regla 11 de `docs/21`)

| Llave o secreto | Dónde vive | Quién la ve | Rotación | Estado |
| --- | --- | --- | --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` y `NEXT_PUBLIC_SUPABASE_ANON_KEY` | `.env.local` (ignorado), Vercel | Es pública por diseño (limitada por RLS) | Al migrar a `sb_publishable_` (R08) | hecho; migración de nombre pendiente |
| Clave secreta de Supabase | Dashboard de Supabase; futuro: secretos de Supabase para la Edge Function | Dueño y desarrollador | Si se expone (la del proyecto anterior circuló: proyecto eliminado) | hecho |
| Llave raíz de Vault | La gestiona Supabase por proyecto; hay que copiarla al migrar con `pg_dump` | Nadie | — | aplica desde H25 |
| Firma `.p12` del SRI y su clave | Supabase Vault; se carga desde Configuración → Facturación (la guarda la función `sri-certificate`); el panel solo muestra «firma cargada, vence el…»; `.gitignore` bloquea `*.p12` y `*.pfx`; el escáner bloquea `P12_PASSWORD`; sale de la base hacia el firmador (`sri-invoices` la pide con `signing_certificate_for`, solo `service_role`, para cada factura que firma) y, cifrada con age, dentro de los respaldos (el nocturno y el de antes de cada publicación; R38, F-185, `docs/08`), salvo las 44 carpetas de antes de publicar sacadas hasta el 27-oct-2026, que siguen en claro en la laptop mientras el dueño no permita borrarlas (A.7.10, F-234): 43 traen `extras.sql` con los secretos de Vault que había ese día | En la app, solo el firmador con `service_role`; fuera de ella, quien tenga la clave `service_role`, quien entra al proyecto de Supabase o tiene la URL de la base (`DATABASE_URL` de `.env.local`, `SUPABASE_DB_URL` de GitHub), la máquina que saca el respaldo hasta que lo cifra (el runner de GitHub o la laptop), quien tenga la llave privada de age y quien pueda leer esas carpetas en claro | Al vencer la firma; una firma nueva si se expone ella, la clave `service_role`, la URL de la base, la llave privada de age (`docs/08`) o una de esas carpetas (regla 11 de `docs/21`) | hecho (H25/H26); falta borrar las copias en claro |
| Claves HMAC de la cédula del programa de clientes (`loyalty_hmac_key`, H16) y de los topes de intentos (`rate_limit_hmac_key`, F-184) | Vault: las crea su migración en la base y salen de ella solo dentro de los respaldos (el nocturno y el de antes de cada publicación), cifradas con age (R38, F-185, `docs/08`), salvo las 44 carpetas de antes de publicar sacadas hasta el 27-oct-2026, que siguen en claro en la laptop mientras el dueño no permita borrarlas (A.7.10, F-234): 43 traen `extras.sql` con los secretos de Vault que había ese día, entre ellos la llave del programa (en producción desde el 11-oct) | En la app, nadie: ninguna función ni pantalla las devuelve; fuera de ella, quien entra al proyecto de Supabase o tiene la URL de la base (`DATABASE_URL` de `.env.local`, `SUPABASE_DB_URL` de GitHub), la máquina que saca el respaldo hasta que lo cifra (el runner de GitHub o la laptop), quien tenga la llave privada de age y quien pueda leer esas carpetas en claro | Si se expone la llave privada de age (`docs/08`), la URL de la base o una de esas carpetas (regla 11 de `docs/21`); rotar la del programa obliga a volver a registrar a sus miembros (`supabase/README.md`) | hecho; falta borrar las copias en claro |
| Variables de Vercel | Tipo Secret (solo escritura) para lo sensible; ninguna `NEXT_PUBLIC_` con un secreto | Dueño | — | revisar que estén como Secret (DUDOSO) |
| Contacto del desarrollador (R32) | Secreto del servidor; nunca en el repo ni en pantalla | Nadie | — | G07 |
| Contraseñas de personas | bcrypt en `auth.users`; nadie las ve; temporal visible una vez | — | Al primer ingreso; si se expone | hecho / G04 |

Controles: `scripts/escanear-secretos.mjs` en pre-commit y CI (claves de
Supabase, JWT, URLs con contraseña, claves privadas, contraseñas en texto
plano, `.p12`, cédulas junto a la palabra «cédula»); `.gitignore` con
`.env*.local`, `*.p12`, `*.pfx`, `env.download`. Pendiente: una corrida única
de `gitleaks` sobre todo el historial (hubo credenciales en commits viejos,
`docs/10` §3) y `secretlint` como segunda red (ambas gratuitas).

### 8.3 Desarrollo seguro (A.8.25–8.29): ASVS 5.0 nivel 2 como objetivo

OWASP ASVS 5.0.0 (mayo de 2025; 17 capítulos, ~350 requisitos; L1 ≈ 20 %,
L2 ≈ 50 %, L3 ≈ 30 %; CONFIRMADO). Para un sistema con dinero, datos
personales y datos de salud, **L2 es la meta y L1 el piso verificable hoy**.
No aplican V10 (OAuth lo gestiona Supabase) ni V17. Los 92 ids que cita la
nota existen en la rama `v5.0.0` con el nivel indicado (verificado). Selección
(paráfrasis propia; estado visto en el código el 2026-10-09 y revisado el
2026-10-25, B9.5):

| ID | Nivel | Qué pide | Estado | Dónde |
| --- | --- | --- | --- | --- |
| 6.2.1 | L1 | Contraseña de 8+ (15 recomendados) | parcial | 10 en formularios y `config.toml`; dashboard pendiente |
| 6.2.3 | L1 | Cambiar la contraseña exige la actual | ❓ | `actualizar-contrasena` llama `updateUser` sin pedirla (DUDOSO 1 de la nota); desde 2.5 un cambio de contraseña ya no alcanza para la reautenticación fuerte (falta la app del dueño), pero el ajuste de Auth sigue pendiente (`docs/10`, fila 2.5) |
| 6.2.4 / 6.2.12 | L1 / L2 | Rechazar contraseñas comunes y filtradas | falta | «Leaked password protection» requiere Pro |
| 6.3.1 | L1 | Anti fuerza bruta, documentado | hecho | Límites de Auth + S8; falta el documento 6.1.1 |
| 6.3.3 | L2 | MFA | hecho | H09: TOTP del dueño y del personal (`mfa.spec.ts`) |
| 6.4.1 | L1 | Secretos iniciales aleatorios de un solo uso | hecho | G04: contraseña temporal que se ve una vez y se cambia al primer ingreso (`personal.spec.ts`) |
| 6.4.3 | L2 | El reset no salta la MFA | parcial | El enlace crea sesión `aal1`; las policies con `aal2` protegen (probar en H09) |
| 7.2.1 | L1 | Toda sesión se valida en el servidor | hecho | `proxy.ts` → `lib/supabase/middleware.ts` con `auth.getUser()` |
| 7.1.1 / 7.3.1 | L2 | Tiempo de inactividad y vida máxima documentados | falta | JWT de 1 h; time-box e inactividad requieren Pro: documentar la decisión |
| 7.4.1 | L1 | Tras cerrar sesión el token no sirve | parcial | `signOut` revoca el refresh; el JWT vale hasta 1 h (documentar) |
| 7.4.2 | L1 | Borrar la cuenta mata sus sesiones | hecho | `delete_my_account` |
| 8.2.1 / 8.2.2 / 8.3.1 | L1 | Acceso por función y por objeto decidido en capa confiable | hecho | RLS, `is_admin()`, `customer_id = (select auth.uid())` |
| 8.2.3 | L2 | Acceso por campo | hecho | `guard_profile`; grants por columna en tablas nuevas |
| 8.4.1 | L2 | Multi-tenant aislado | planificado | H37/H38 (`docs/34`); hoy una instalación es de un solo negocio (F-128) |
| 2.2.1 / 2.2.2 | L1 | Validar por lista blanca en capa confiable | hecho | `CHECK` + `create_order` (B12 cierra los huecos en 2c) |
| 2.3.3 | L2 | Operaciones transaccionales | parcial | `MenuItemForm` hace dos llamadas (H28) |
| 2.3.4 | L2 | Anti doble reserva | hecho | 20 pedidos vs 10 de stock |
| 2.4.1 | L2 | Anti automatización | parcial | Límites ✅; CAPTCHA falta |
| 1.2.1 / 1.2.2 / 1.2.4 | L1 | Codificar salida; URLs seguras; consultas parametrizadas | hecho | React; `safe-redirect.ts`; PostgREST + RPC |
| 1.5.1 | L1 | Parser XML sin entidades externas | planificado | H25 (XML del SRI) |
| 3.4.1 | L1/L2 | HSTS ≥ 1 año con subdominios | hecho | `next.config.ts` (`max-age=63072000; includeSubDomains; preload`) |
| 3.4.3 | L2 | CSP con nonces, `object-src 'none'`, `base-uri 'none'` | parcial | H32: `script-src` con nonce y `'strict-dynamic'` y `object-src 'none'`; quedan `base-uri 'self'` y `'unsafe-inline'` en los estilos |
| 3.3.3 / 3.3.4 | L2 | Cookies de sesión `HttpOnly` y `__Host-` | desviación documentada | `@supabase/ssr` las lee en el navegador; se compensa con CSP (DUDOSO 3) |
| 3.5.1–3.5.3 | L1 | Anti CSRF | hecho | Bearer desde JS; a la única Server Action (`setLocale`) la protege la comparación Origin/Host que hace Next |
| 5.2.1 / 5.2.2 | L1 | Tamaño y tipo real del archivo | parcial | 5 MB ✅; el MIME lo declara el cliente (firma por bytes en H14) |
| 11.5.1 | L2 | Tokens no adivinables ≥ 128 bits; un UUID no cuenta | desviación documentada | `track_orders` usa el id del pedido (122 bits); riesgo bajo con 60/min |
| 11.1.1 / 11.1.2 | L2 | Política e inventario de llaves | parcial | §8.2 |
| 12.1.1 / 12.2.1 | L1 | Solo TLS 1.2/1.3 | heredado | Vercel |
| 13.3.1 / 13.3.2 | L2 | Secretos en gestor, mínimo privilegio | parcial | §8.2 |
| 14.1.1 / 14.1.2 | L2 | Clasificación de datos con protección por clase | parcial | §8.8 |
| 14.2.1 / 14.3.3 | L1 / L2 | Nada sensible en URL ni en `localStorage` | hecho | D5 |
| 14.2.3 | L2 | Nada sensible a terceros | hecho hoy | Sentry con `sendDefaultPii: false` (DR8) |
| 15.1.1 / 15.2.1 | L1 | Plazos de corrección; nada fuera de plazo | parcial | CI falla con alto/crítico; plazos escritos en §8.4 |
| 15.3.4 | L2 | IP real desde un campo confiable | parcial | `client_ip()` lee la cabecera que escribe Cloudflare y, si falta, la que pone el proxy; el tope global cubre lo que se invente (N18) |
| 16.2.5 | L2 | Sin credenciales ni PII en logs | hecho | `lib/log.ts` con lista blanca |
| 16.4.2 / 16.4.3 | L2 | Logs a prueba de manipulación y en sistema aparte | parcial | `audit_log` solo de inserción (G01, hecho); Sentry aparte (DR8, falta) |
| 16.5.1 / 16.5.3 | L2 | Mensajes genéricos; fallar cerrado | parcial / hecho | C6 pendiente en el panel; RPC `{ok:false}` |

Lista de verificación por PR: 26 puntos con su id de ASVS en
`owasp-y-lineas-base.md` §4, resumidos en `docs/27`; están en
`CONTRIBUTING.md` desde B4.6 (T6, regla G6). OWASP Top 10:2025 (final, CONFIRMADO): el repo cubre bien
A01, A05 y buena parte de A07; lo que más pesa por cerrar es A02 (CSP, bucket,
claves, previews), A03 (actions por SHA, Dependabot), A07 (MFA) y A09 (Sentry,
`audit_log`).

### 8.4 Gestión de cambios y de vulnerabilidades (A.8.8, A.8.32)

- **Cambios:** rama y PR por fase (regla 15); CI con `check` (tipos, lint,
  formato, unitarias, secretos, i18n, auditoría de dependencias, build) y
  `schema` (Supabase local en Docker, tipos al día, suite y e2e);
  migraciones idempotentes y no destructivas; **orden seguro** (regla 4: CI
  en verde → permiso → respaldo cifrado si toca pedidos, dinero o inventario
  → aplicar → tipos → docs → prueba del dueño → borrar datos de prueba →
  plan de rollback escrito antes). Hecho.
- **Vulnerabilidades:** `scripts/auditar-dependencias.mjs` (`npm audit
  --omit=dev`) falla con alto o crítico sin excepción fechada; Next 16.3.8
  sin avisos (S10). **Plazos de corrección que se adoptan** (ASVS 15.1.1,
  propuesta para `docs/00`): crítico 7 días, alto 30, medio 90; una excepción
  fechada solo si no hay versión corregida (hoy `braces` en desarrollo). Falta
  Dependabot (npm y `github-actions`, semanal) y fijar las actions por SHA
  (A03 del Top 10).

### 8.5 Registro y monitoreo (A.8.15–8.17)

| Qué se registra | Dónde | Cuánto dura | Datos personales | Estado |
| --- | --- | --- | --- | --- |
| Cambios de estado, pago, creación, anonimización y borrado de pedidos | `order_events` (sin FK, solo lectura del admin) | Sin límite | `note` con `customer_name` al borrar (`seguridad-bd-4`, H11) | hecho |
| Errores de la aplicación | `lib/log.ts` → consola de Vercel | 1 h en Hobby, 1 día en Pro | No (lista blanca: ámbito, tipo, `digest`) | hecho; Sentry pendiente (DR8) |
| Entradas, salidas y MFA | `auth.audit_log_entries` y logs de Supabase | 1 día en Free, 7 en Pro, 28 en Team | Correo, IP | heredado; retención corta (R24) |
| Acciones sensibles del negocio (permisos, contraseñas, exportaciones, fichas, dinero) | `audit_log` solo inserción, `log_audit` interna | 5 años (diseño propio) | Identificadores, nunca contenidos | planificado (G01) |
| Corridas de conservación | `retention_runs` | — | No | planificado (H08) |
| Tráfico bloqueado | Firewall de Vercel (alertas y consulta) | Según plan | IP | heredado; sin regla propia (rate limit para `/admin/login` y `/registro` es gratis) |
| Relojes | `now()` del servidor para `consent_at`, eventos, `paid_at` (trigger en H06b); NTP de los proveedores | — | — | hecho / heredado |

### 8.6 Respaldo y continuidad (A.8.13, A.8.14, A.5.29, A.5.30)

| Punto | Qué hay | Qué falta |
| --- | --- | --- |
| Copias de Supabase | Free: **ninguna** (usar `supabase db dump` y guardar fuera); Pro: diaria con 7 días; Team: 14; Enterprise: hasta 30; PITR ≈ 100 USD/mes por cada 7 días (RPO 2 min); **los objetos de Storage nunca entran** (CONFIRMADO). El plan real del proyecto es DUDOSO | **Hecho el 2026-10-12 (R38):** `db dump` nocturno cifrado, fuera del repo, 30 días (`docs/08`). Falta la copia de los archivos del bucket y decidir el plan (dueño) |
| Respaldo antes de migraciones | Regla 4: respaldo cifrado si toca pedidos, dinero o inventario, borrado al terminar (hecho en H05). Después lo saca `respaldar-prod.sh`, que hasta el 28-oct-2026 dejaba los volcados en claro en la laptop; desde ese día los cifra como el nocturno y deja `manifiesto.json` con la fecha, el tamaño y la huella (`docs/08`). Ni antes ni ahora los borra al terminar: las copias cifradas se guardan sin plazo, no 30 días como el nocturno | El plazo de esas copias cifradas (dueño); hasta que lo fije, no se cumple el «borrado al terminar» de la regla 4.3 de `docs/21`. Borrar las 44 carpetas que quedaron en claro (con permiso del dueño); guardar la constancia del manifiesto en el registro de operación |
| Prueba de restauración | **Ensayada el 2026-10-12** en un Supabase local vacío: 70 tablas y 36 813 filas idénticas, pg_cron, funciones, policies, RLS y Vault iguales (`docs/08`) | Repetirla cada mes con el último respaldo de producción y anotar fecha y resultado |
| RPO / RTO | Sin definir | Propuesta para que el dueño apruebe: RPO 24 h (Free con dump diario) o 2 min (PITR); RTO 4 h (recrear proyecto + `db push` + restaurar + reapuntar Vercel, procedimiento de `docs/08`) |
| Pausa por inactividad | Free pausa tras 1 semana sin uso | Relevante para la demo de tesis: visita semanal o plan Pro |
| Degradación | `FALLBACK_MENU` si la base no responde; aviso en finanzas; con `rutas-errores-8` la carta degradada no permitirá confirmar pedidos | e2e del modo degradado (H06d) |
| Una región | `us-east-1` (D122; antes `ca-central-1`) sin HA; redundancia de Vercel heredada (que sea multi-AZ es DUDOSO: no está en la evidencia pública que recogieron las notas) | Riesgo R28 aceptado por escrito; plan de continuidad de 1 página con contactos de proveedores |

### 8.7 Configuración segura (A.8.9)

| Elemento | Qué hay | Estado | Evidencia |
| --- | --- | --- | --- |
| Cabeceras HTTP | CSP, HSTS (2 años, subdominios, preload), `nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`; `X-Robots-Tag: noindex` en `/admin` | hecho; e2e comprueba parte (HSTS y `Permissions-Policy` faltan, `pruebas-16`) | `next.config.ts`; `tests/e2e/smoke.spec.ts` |
| CSP | `script-src 'self' 'unsafe-inline'` (H32 pasa a nonces); `object-src 'none'`; `frame-ancestors 'none'`; `connect-src` cerrado a Supabase | parcial | `lib/csp.ts`; `tests/unit/csp.test.ts` |
| `supabase/config.toml` versionado | `jwt_expiry = 3600`, rotación de refresh con reuso de 10 s, `minimum_password_length = 10`, `double_confirm_changes = true`, TOTP apagado | hecho (local y CI) | Repositorio |
| Ajustes del dashboard (no versionables) | Contraseña mínima 10 en el proyecto alojado: **pendiente**; «Confirm email» activo (DR21); Enforce SSL, Network Restrictions, OTP ≤ 1 h, SMTP propio, CAPTCHA, Security Advisor: sin confirmar (DUDOSO) | parcial | Tabla de `docs/08` con capturas con fecha |
| Imágenes remotas | `remotePatterns` cerrado al Storage del proyecto (y a Unsplash sin uso, `i18n-a11y-perf-21`) | hecho | `next.config.ts` |
| Vercel | `/_src` y `/_logs` solo equipo; Git fork protection; previews con `noindex`; **Vercel Authentication en previews: por activar** (R09) | parcial | Panel de Vercel |
| Security Advisor de Supabase en CI | `supabase db advisors` contra el local (comando documentado; existencia en la CLI 2.120.0 sin probar) | falta | Propuesta §12 |

### 8.8 Clasificación de la información (A.5.12, ASVS 14.1.1)

| Nivel | Qué entra | Protección mínima |
| --- | --- | --- |
| **Público** | Carta, precios, horarios, textos legales, código abierto si se publica | Integridad: solo el admin escribe |
| **Interno** | Finanzas, inventario, recetas, compras, `app_settings`, código del repositorio | RLS solo admin; repo privado |
| **Personal** | Nombre, teléfono, dirección, correo, cédula/RUC, comprobantes, IP en `rate_limits`, bitácoras | RLS por titular; minimización; plazo de conservación; cifrado de columna para cédulas (DR40) |
| **Sensible** | Alergias (salud); futuros: datos de salud y discapacidad del personal, cuenta bancaria | Consentimiento o base laboral; tabla o bucket aparte; acceso con permiso y MFA; huella de cada lectura; EIPD antes de encender |
| **Secretos** | Claves, `.p12`, contraseñas, llaves HMAC | §8.2 |

### 8.9 Datos de prueba y separación de entornos (A.8.33, A.8.31)

- **Entornos:** desarrollo (portátil, `npm run dev` contra el Supabase local o,
  con permiso, producción), CI (Supabase local en Docker con `config.toml`
  del repo), previews de Vercel (**comparten la base de producción**) y
  producción. La CI nunca toca producción (B10). Decisión pendiente para los
  previews (R09).
- **Datos de prueba:** `seed.sql` solo catálogo; cuentas `admin@ci.test` y
  `cliente@ci.test` solo en la CI; los datos que se crean en producción con
  permiso se borran al terminar (regla 10). Hallazgo `pruebas-11`: la suite
  borra pedidos reales y pisa stock si corre fuera del local → regla B13 y
  H06b.
- **Inventario de activos** (A.5.9), para completar en H06f: cuentas (GitHub
  `ojodelamo`, Vercel, Supabase, correo DR25, Sentry DR8, dominio si DR2),
  equipos (portátil del desarrollador; equipos del local que abren el panel),
  datos (`docs/02` y §5.2), código (`docs/01`), proveedores (§6.1),
  documentos (§10).

---

## 9. Evaluación del desempeño y mejora (9.1–10.2)

### 9.1 Indicadores (9.1)

| Indicador | Cómo se mide | Frecuencia | Meta |
| --- | --- | --- | --- |
| Hallazgos abiertos por severidad | Tabla de `docs/26` (y auditorías futuras) menos lo cerrado en `docs/10` | Al cerrar cada bloque | 0 altos; medios en su fase |
| Cobertura de la matriz rol × función | Funciones de `public` con fila en la matriz / total (H06c) | Cada PR con migración | 100 % |
| Tiempo de parche de dependencias | Días entre el aviso y la versión corregida en `main` | Por aviso | ≤ 7 / 30 / 90 según severidad |
| Riesgos altos abiertos | §3.2 | Al cerrar cada bloque | 0 al cerrar el bloque 3 |
| Pruebas | `npm run test:unit`, `npx playwright test --list`, `verify:schema` en CI | Las unitarias en cada PR; `verify:schema` y las e2e a pedido (etiqueta `ci-completa`, «Run workflow» o `npm run ci:local`) y siempre en un PR con migración (desde 2026-10-15, `docs/08`) | Sin cifras fijas en los docs (T8): se citan los comandos |
| Intentos bloqueados | Filas de `rate_limits` por `scope` (hoy se limpian a diario); con G01, eventos en `audit_log` | Mensual | Solo tendencia |
| Restauraciones probadas | Registro de operación | Semestral | ≥ 1 al año |
| Incidentes | Registro §7.4; notificaciones fuera de plazo | Por incidente | 0 fuera de plazo |

### 9.2 Auditoría interna (9.2)

- **Programa:** una auditoría interna al cerrar cada dos bloques de
  `docs/21` y siempre antes de la defensa; alcance: cláusulas 4–10 y la SoA
  (§4); método: lectura del código y las migraciones, `grep` de las reglas,
  corrida de la CI, muestreo de hallazgos anteriores; de solo lectura, nunca
  contra producción (A.8.34).
- **Primera auditoría interna:** `docs/26` (2026-10-09, 132 hallazgos sobre
  el commit `4bdc315`, con verificadores independientes). `docs/11` (octubre
  de 2026) es su antecedente. Independencia: el autor no puede auditarse
  solo; se compensa con agentes verificadores y con la revisión del tutor;
  opcional, un par externo con alcance escrito (A.5.35).
- **Calendario:** nº 3 al cerrar el bloque 3b (Gerencia básica), nº 4 antes
  de H40 (tesis), nº 5 antes de vender (H39c).

### 9.3 Revisión por la dirección (9.3)

El dueño revisa, al cerrar cada bloque (coincide con la prueba P6), con acta
corta en un archivo privado y una línea en `docs/10`:

| Entradas | Salidas |
| --- | --- |
| Estado de las acciones anteriores; cambios en leyes y proveedores (§5.3, §6.1); indicadores (§9.1); hallazgos abiertos; incidentes; riesgos (§3.2); decisiones DR pendientes | Decisiones tomadas (quedan como DR en `docs/21`); riesgos aceptados con firma; recursos (plan de Supabase/Vercel, abogado, contador, DPD); cambios a esta política |

### 9.4 No conformidades y acciones correctivas (10.2)

El registro es la tabla de hallazgos de `docs/26` (id, archivo:línea,
impacto, pista de arreglo, prueba que falta, fase) más su sección 4
(patrones = causa raíz) y las reglas nuevas de `docs/00` v1.6 (C11, C12,
S11, D10, B12, B13, T8, T9, F2). Cada corrección cita el hallazgo en el
commit (definición de «hecho» de `docs/00` §12, punto 5) y agrega la prueba
que lo habría detectado.
Lo cerrado se anota en `docs/10`. Mejora continua (10.1): la lista de cierre
de fase (T9) y la revisión de `docs/00` al cerrar cada fase.

---

## 10. Documentos del SGSI y dónde viven

Los documentos mínimos que exige la 27001 (PROBABLE, dos fuentes coinciden)
y dónde está cada uno. Las notas de investigación proponían varios archivos
(`docs/27-riesgos`, `docs/28-soa`…); esos números ya tienen otro uso, así que
este documento los consolida. El resumen operativo de OWASP y de los casos
borde vive en `docs/27` (manual de ingeniería), escrito el mismo día.

| Documento ISO | Cláusula | Archivo del repositorio | Estado |
| --- | --- | --- | --- |
| Alcance del SGSI | 4.3 | Este documento §1.3 | hecho |
| Política de seguridad | 5.2, A.5.1 | §2.1 (firma pendiente); reglas de detalle en `docs/00` §5 y `CLAUDE.md` | parcial |
| Roles | 5.3, A.5.2 | §2.3 | parcial (DPD) |
| Método de riesgos y registro | 6.1.2, 8.2 | §3 | hecho (primera corrida) |
| Declaración de Aplicabilidad | 6.1.3 d) | §4 | hecho |
| Plan de tratamiento | 6.1.3 e), 8.3 | §3.2 columna «Dónde se trata» + `docs/21` | hecho |
| Objetivos de seguridad | 6.2 | §3.3 | hecho |
| Evidencia de competencia | 7.2 | Carpeta privada del autor (cursos, lecturas, la tesis); no va al repo | fuera del repo |
| Concienciación | 7.3, A.6.3 | Charla y lista de asistencia (H06f) | falta |
| Información documentada y control de versiones | 7.5 | `docs/` con historial de git; `docs/README.md` como índice; T9 | hecho |
| Registros de operación | 8.1 | CI de GitHub Actions, `CHANGELOG.md`, commits, `docs/10` | hecho |
| Resultados de riesgos | 8.2, 8.3 | §3.2 con fecha; corridas siguientes se agregan | hecho |
| Seguimiento y medición | 9.1 | §9.1; `docs/10` | parcial |
| Auditoría interna (programa y resultados) | 9.2 | §9.2; `docs/26`; `docs/11` | parcial (programa recién escrito) |
| Revisión por la dirección | 9.3 | Actas privadas + línea en `docs/10` | falta |
| No conformidades | 10.2 | `docs/26` + `docs/10` | hecho |
| Inventario de activos | A.5.9 | `docs/02`, `docs/08`, §5.2, §8.9; cuentas y equipos en H06f | parcial |
| Requisitos legales | A.5.31 | §0.3, §5.3; `docs/investigacion/`; `docs/22`; `docs/25` | hecho (con marcas) |
| Procedimientos operativos | A.5.37 | `supabase/README.md`, `docs/08`, `CLAUDE.md` | parcial |
| Registro de incidentes | A.5.24–5.28 | Plantilla §7.4; registro privado del dueño | falta (vacío) |
| Respaldo | A.8.13 | §8.6; constancias en el registro de operación | parcial |
| Cambios | A.8.32 | `supabase/migrations/`, `CHANGELOG.md`, regla 4 | hecho |
| RAT | LOPDP | §5.2 (borrador) | parcial |
| EIPD | LOPDP | H14 (perfilamiento, geolocalización) y antes de G09 (RRHH) | planificado |
| Contrato de encargo y DPA | A.5.20 | §6.4; copias de los DPA en carpeta privada | falta |
| Acuerdos de confidencialidad | A.6.6 | Plantilla (H06f); aceptación por cuenta (G04) | falta |
| Matriz requisito → código → prueba | A.8.26 | `docs/23` | parcial |
| Uso de IA | A.8.30 (nota) | `AI-USAGE.md` | hecho |
| Licencia | A.5.32 | `LICENSE` (DR32, H40) | falta |

---

## 11. Qué debe hacer el dueño

1. **Firmar la política** de §2.1 (nombre, fecha) y guardar el PDF.
2. **Confirmar y activar 2FA** en sus cuentas de GitHub, Vercel y Supabase;
   guardar los códigos de recuperación; agregar un segundo dueño en la
   organización de Supabase.
3. **Decidir el plan de Supabase** (Free sin copias y con pausa semanal, o
   Pro con copia diaria de 7 días) y aprobar la política de respaldo y los
   RPO/RTO de §8.6.
4. **Plan Pro de Vercel** antes de vender el sistema (Hobby es solo uso
   personal) y activar Vercel Authentication en los previews.
5. **Decidir el DPD:** consulta formal a la SPDP (RGLOPDP Art. 53) sobre
   «gran escala» y sobre el DPD del prestador de TI; recordar que él mismo
   no puede serlo (Art. 56).
6. **Abogado:** contrato de encargo (§6.4), acuerdos de confidencialidad,
   preguntas 20–24 de `docs/25` §8.
7. **Consulta a la SPDP** sobre si el hosting en nube extranjera bajo
   encargo necesita alguna garantía (§6.3).
8. **Datos del responsable** para la política (razón social, RUC, correo de
   privacidad, `lib/legal.ts` en `null`) y aprobar la v1.1 (H07).
9. **Confirmar la región de Vercel** del proyecto y anotarla en `docs/08`.
10. Mantener lo ya pedido en `docs/21` §7: contraseña mínima en el dashboard,
    confirmar que el proyecto anterior de Supabase sigue eliminado, cuenta
    de Sentry y del proveedor de correo, app autenticadora para H09.
11. **Ajustes de Auth para la reautenticación fuerte (fila 2.5, sin aplicar):**
    en el dashboard de Supabase, pedir la contraseña actual al cambiarla y
    encender los avisos por correo de contraseña cambiada y de app
    autenticadora agregada o quitada (los pasos, en `docs/10`, fila 2.5).
    Con eso, registrar una segunda app o quitar la del dueño desde una
    sesión robada llega también por correo (el panel ya lo avisa en
    pantalla). No conviene registrar la app de nuevo sin necesidad: una app
    nueva espera 24 horas antes de servir para los cambios críticos.

---

## 12. Propuesta para `docs/21` (no se edita aquí)

### 12.1 Fase nueva «H06f · SGSI mínimo»

- **Qué es:** cerrar en una sesión lo que ningún código cierra: documentos
  firmados, cuentas protegidas, respaldo probado e inventario. Va justo
  después de H06e y antes del bloque 3, porque H07 (v1.1), H09 (MFA) y G04
  (personal) dependen de varias de sus piezas.
- **Qué se hace:**
  1. Política de §2.1 firmada por el dueño; acta de la primera revisión por la
     dirección (§9.3).
  2. 2FA confirmado en GitHub, Vercel y Supabase (captura con fecha, sin
     secretos); segundo dueño en Supabase.
  3. Política de respaldo: script de `supabase db dump` + copia del bucket,
     cifrados y fuera del repo; **una restauración probada** en el Supabase
     local con `verify:schema` en verde; RPO/RTO aprobados.
  4. Inventario de activos (cuentas, equipos, proveedores con fecha de
     revisión) en este documento §8.9 y §6.1.
  5. Plantilla de acuerdo de confidencialidad (contenido de la nota PD §6) y
     reglas de trabajo remoto y de uso del panel (media página cada una);
     charla de 30 minutos con lista de asistencia cuando haya personal.
  6. Claves nuevas de Supabase: confirmar el formato de la clave actual,
     migrar a `sb_publishable_`/`sb_secret_` y renombrar la variable; corrida
     única de `gitleaks` sobre el historial; `secretlint` en lint-staged.
  7. Cadena de suministro: `.github/dependabot.yml` (npm y `github-actions`)
     y actions fijadas por SHA; plazos de parche en `docs/00` (S10).
  8. Simulacro de incidente de mesa con el registro de §7.4 lleno.
  9. Ajustes del dashboard de Supabase con captura: contraseña mínima,
     Enforce SSL, revisar Security Advisor; `supabase db advisors` en el job
     `schema` si la CLI 2.120.0 lo trae.
- **Depende de:** H06e. **Toca producción:** solo ajustes del dashboard y
  variables de Vercel, con permiso. **Aporta el dueño:** los puntos 1–4 y 9
  de §11.
- **Terminado cuando:** la política está firmada; hay una restauración con
  fecha; `gitleaks` no encuentra secretos vivos; la CI corre Dependabot y
  actions por SHA; el registro de incidentes tiene el simulacro.
- **Tamaño:** S · 1 sesión (más el tiempo del dueño).
- **Riesgos:** que el dueño no complete sus puntos; la fase se cierra igual y
  los pendientes quedan en §11 con fecha.

### 12.2 Qué controles cierra cada fase existente

| Fase | Controles que cierra o avanza |
| --- | --- |
| H06b | A.8.28 (no confiar en cabeceras), A.8.33 y A.8.34 (suite segura), A.8.6 (tope global), A.8.17 (`paid_at` por trigger), A.5.34 (`privacy_version`, abandonados) |
| H06c | A.8.29 (matriz rol × función, `track_orders`, derechos columna por columna), A.5.33 (prueba de 7 años) |
| H06d | A.5.29 (modo degradado visible), A.8.28 (C6, `no-console`), A.8.26 (S11) |
| H06e | A.5.37 (procedimientos veraces), 7.5 |
| H07 | A.5.34 (v1.1 con sub-encargados y países), A.5.19 (Sentry y correo nombrados), A.8.9 (`privacy_version` en SQL), A.5.9 (datos del negocio en la base) |
| H08 | A.8.10 (borrado automático), A.8.15 (`retention_runs`) |
| H09 | A.8.2, A.8.5 (MFA con `aal2`), A.5.17; cierra R05 y R25 |
| H14 | A.8.3 (bucket privado), A.8.11 (k ≥ 3), A.5.34 (EIPD breve, interruptores), A.8.7 parcial (firma por bytes) |
| H16 | A.8.24 (cifrado de cédulas, HMAC), A.8.11 (enmascarado); cierra R12 |
| H25–H27 | A.8.24 (Vault para el `.p12`), 1.5.1 de ASVS (XML) |
| H32 | A.8.26 (CSP con nonces); cierra R23 |
| H33 | E7 (accesibilidad); pruebas automáticas |
| H39c | A.5.20 (contrato de encargo), A.5.19 (lista para tenants); cierra R07 y R21 |
| H40 | A.5.32 (`LICENSE`), 7.5 (artefactos de tesis) |
| G01 | A.8.15, A.5.28 (`audit_log` inmutable), A.8.16 parcial |
| G03 | A.5.15, A.5.18 (permisos temporales), A.8.2, A.8.5 (MFA del personal) |
| G04 | A.5.11, A.5.16, A.5.17, A.6.5, A.6.6 (acuerdo antes del acceso), A.5.10 |
| G06 | A.8.12 (exportaciones con bitácora), A.5.28 |
| G07/G08 | A.5.31 (vigilancia normativa), A.5.6 |
| G09 | A.6.1, A.6.2; EIPD de RRHH |
| G10 | A.8.7 (escaneo de documentos, DR37) |

---

## 13. Puntos DUDOSOS heredados de las notas

No se afirman en la tesis sin verificar. Fuente entre paréntesis.

1. Fecha del Registro Oficial del EGSI 3.0: 1-mar-2024 (ARCOTEL) o
   10-mar-2024 (gob.ec) (ISO §9.2).
2. Si un SaaS de pedidos es «prestador de servicios digitales» para la Ley
   Orgánica para el Fortalecimiento de la Ciberseguridad (2026) y el plazo de
   72 h para notificar (ISO §9.3).
3. Contenido exacto del Art. 19 de la Ley de Transformación Digital (ISO §9.4).
4. Costos de certificación y de seguimiento; de qué edición de la ISO/IEC
   27006 sale la tabla de 5 días de auditor (ISO §9.5–9.6).
5. Organismos acreditados por el SAE para 27001 en Ecuador (ISO §9.7).
6. Horas de alineación (60–120) y los valores del atributo «tipo de control»
   de la 27002 (ISO §9.8–9.9).
7. Que la Enmienda 1:2024 no tiene periodo de transición (ISO §9.10).
8. Estado real de: plan de Supabase, 2FA en las cuentas del dueño, BitLocker
   en el portátil, Enforce SSL y Network Restrictions, variables de Vercel
   como Secret, región de Vercel del proyecto, formato de la clave actual
   (ISO §9.11; 27701 §7.11; OWASP §3).
9. Que la asistencia de IA no es «desarrollo externalizado» (A.8.30)
   (ISO §9.12).
10. Número total y numeración de los controles de ISO/IEC 27701:2025 (78 u
    86); día exacto de publicación (14 o 31 de octubre de 2025); fecha del fin
    de transición 2019 → 2025 (27701 §7.1–7.2).
11. Resolución y RO que aprobaron la Guía de riesgos v2 de la SPDP, y sus dos
    erratas («ISO/IEC 27702»; «8.13» por «8.10») (27701 §7.3).
12. Si el hosting en nube extranjera bajo encargo necesita alguna garantía de
    la Res. 2026-0004-R (27701 §7.4).
13. Si el Registro Nacional ya recibe bases privadas y cómo cuentan los 10
    días para tratamientos previos (27701 §7.5).
14. Res. SPDP-SPD-2026-0009-R (IA): existe, no leída (27701 §7.6).
15. Res. 2025-0028-R Art. 10.13 y Oficio 0283-O (DPD del prestador de TI),
    vistos solo en fuentes secundarias (27701 §7.7).
16. Publicación en el RO de las Res. 2026-0040-R y 2026-0005-R, solo vía
    Lexis y NMS (27701 §7.8).
17. Guardar 3 años la evidencia de sub-encargados es analogía, no obligación
    literal (27701 §7.9).
18. Lista de países adecuados de la SPDP: no se encontró ninguna (27701 §7.10).
19. Cláusula de conservación «5 años / +2 años» de la Res. 2025-0041-R: no
    localizada en el texto extraído (27701 §7.2).
20. Inconsistencia interna del MTGE (Res. 2026-0005-R Art. 11.2 contra la
    fórmula) y choque con la Res. 2026-0039-R Art. 19 sobre biometría
    (PD §8.2).
21. Cambio de contraseña sin pedir la actual (ASVS 6.2.3); IP confiable en
    el gateway de Supabase (15.3.4); atributos de las cookies `sb-*`; si
    Storage inspecciona bytes; OpenAPI de PostgREST; Cron en Free y su zona
    horaria; `supabase db advisors` en la CLI 2.120.0; rulesets de Semgrep;
    `gitleaks-action` para organizaciones; `Cache-Control` del panel
    (OWASP §6).
22. Cómputo de «días término» y de los «15 días» de los derechos (DE §7;
    añadido aquí).
23. Que Supabase no escanea malware ni inspecciona archivos: ausencia en la
    documentación, no afirmación oficial (casos borde §6.1).
24. Que Vercel sea «multi-AZ»: lo dice la tabla de mapeo de la nota ISO (§8.4)
    sin fuente; no aparece en la evidencia pública de Vercel que recogieron
    las notas (añadido el 2026-10-10).
25. Cuántos campos tiene la notificación del RGLOPDP Art. 26: la nota PD
    (verificada contra el texto) enumera siete, que son los de §7.4; la nota
    27701 habla de «8 campos». Se mantienen los siete (añadido el
    2026-10-10).

---

*Versión 1.0 del 2026-10-09. Se revisa al cerrar cada bloque de `docs/21` y
en cada revisión por la dirección. Las fuentes completas, con URL y fecha de
consulta, están en `docs/investigacion/seguridad/` y
`docs/investigacion/gerencia/`.*

---

## Verificación (2026-10-10)

Revisión hecha por un segundo agente, de solo lectura sobre el resto del
repositorio, contra las notas de `docs/investigacion/seguridad/` y
`docs/investigacion/gerencia/`, `docs/00` v1.6, `docs/21` (§2, §4, §6 y §7),
`docs/25`, `docs/26`, las 13 migraciones en orden y el código citado. No se
tocó producción ni `.env.local`; aquí no hay datos personales ni secretos.

**Qué se revisó (unas 300 afirmaciones).** (1) Los **93 controles** de la
Declaración de Aplicabilidad (número y título en inglés) y las **11 marcas ★**
contra `iso-27001-27002.md` §2, con un script: los 93 coinciden uno a uno, en
el mismo orden, y las 11 ★ son exactamente 5.7, 5.23, 5.30, 7.4, 8.9, 8.10,
8.11, 8.12, 8.16, 8.23 y 8.28; el resumen de §4.5 (16/36/10/16/13/2 = 93) se
recontó y es correcto. (2) Los **16 controles «hecho»** abriendo su evidencia:
`ci.yml` (actions `@v7`, `supabase/setup-cli@v3` con 2.120.0, `permissions:
contents: read`, `npm ci`, escáner de secretos, `i18n:check`, auditoría de
dependencias), `package.json` (`next ^16.3.8`), `scripts/auditar-dependencias.mjs`
(falla cerrado, `EXCEPTIONS` con vencimiento, vacía), `scripts/escanear-secretos.mjs`
(`sb_secret_`, JWT, URLs con contraseña, `P12_PASSWORD`, `.p12`/`.pfx`,
cédulas), `scripts/excepciones-max-lines.json`, `CHANGELOG.md`, `AI-USAGE.md`,
ausencia de `LICENSE` y de `.github/dependabot.yml`, migración
`20261009170000` (revocaciones a `anon, authenticated` y a `anon`),
`20261007100100` (`order_events` sin FK), `20261009160000`
(`orders_allergy_needs_consent`, `health_consent_at`, `anonymized_at`,
`orders_retention_idx`, `guard_profile` fija `consent_at` con `now()`,
`handle_new_user` retira `phone` y `cedula` de los metadatos,
`anonymize_old_orders` solo `entregado`/`cancelada` e `invalid_input` bajo 30
días, `delete_my_account` borra en `auth.users`), `20261008190000`
(`client_ip()` con el primer valor de `x-forwarded-for`, `rate_limits` que se
limpia al día, `show_holder_id default true`), `20261007100400` (bucket
`payment-receipts` público, 5 MB), `docs/00` §12 y §5–§10 (reglas S1–S11,
D1–D10, B1, B9, B10, B12, B13, C4–C6, C11, C12, T6, T8, T9, G5, E7),
`docs/01`, `docs/09` (D21, D25), `docs/23`, cabecera de `docs/26`. Los **10
controles «planificado»** citan G03, G04, G06, G09, G10, H09, H39c y el bloque
2c, que existen en `docs/21`; H06f aparece siempre como propuesta (§12), nunca
como fase existente. (3) Las **16 filas del cruce** LOPDP ↔ 27701 ↔ 27002
contra `iso-27701-y-lopdp.md` §3: todos los números de control coinciden (solo
se quitó un `A.3.24` repetido dentro del rango `A.3.23–A.3.29`); las **15
resoluciones y oficios** de §5.3 (fechas, RO y marcas) coinciden con §4 y §4.7
de esa nota; los detalles del DPD (RGLOPDP Arts. 49, 53, 55, 56; 2029), el
MTGE (≥ 6 puntos; Art. 11.2 inconsistente), las multas (Arts. 68 y 72), el RO
de la LOPDP y del RGLOPDP, el Art. 41 del Reglamento de Comprobantes y los
siete campos del RGLOPDP Art. 26 coinciden con las notas PD y DE y con
`docs/25` §5.1 y §8 (preguntas 20–24). (4) Las 23 líneas con «certific»,
«cumpl» o «conform»: ninguna afirma certificación ni cumplimiento del sistema;
todas hablan de alineación, de lo que no se dice o de lo que declaran los
proveedores (la política de §2.1 dice «conforme a la LOPDP» como compromiso,
no como estado). (5) Los plazos de incidentes son 2 / 5 / 3 días término en
§1.2, §2.1, §2.3, §6.4, §7.1, §7.3 y R18, igual que las notas PD (Art. 43 «5 y
2 días término», Art. 46) y 27701 (Res. 2026-0040-R Art. 11). (6) Los 30
riesgos: `P × I` y el nivel se recalcularon (sin errores); los 16 hallazgos
citados (`seguridad-bd-1`, `-2`, `-4`, `-5`, `-6`, `-7`, `-14`, `-15`,
`pruebas-1`, `-4`, `-7`, `-11`, `-16`, `rutas-errores-5`, `-8`,
`i18n-a11y-perf-21`) existen en `docs/26` con ese contenido; las fases y
decisiones (H06b–H06e, H07, H08, H09, H11, H14, H16, H32, H39c, G01, G04,
DR8, DR14, DR39–DR42) existen; las cifras de proveedores (Hobby no comercial,
pausa a la semana en Free, logs 1 h / 1 día y 1 / 7 / 28 días, claves legadas
a fines de 2026, PITR, Vault) están en `owasp-y-lineas-base.md` §3 y en la nota
ISO con la marca que aquí se repite. (7) Markdown: 60 encabezados, 0 bloques
de código sin cerrar y todas las tablas con el mismo número de columnas en
cada fila, salvo una (abajo).

| Dónde | Antes | Después |
| --- | --- | --- |
| §3.2, resumen de los altos | Listaba 13 de los 14 riesgos altos: faltaba R18 | Se agrega R18 (runbook §7; simulacro en H06f) |
| §4.4 A.8.8 | «excepciones fechadas (D25)»; D25 de `docs/09` trata de Next 16 y `--max-warnings`, no de `npm audit` | Se cita el lugar real: `scripts/auditar-dependencias.mjs`, lista con fecha de vencimiento, vacía desde H06 |
| §4.4 A.8.7 | «Supabase no lo trae: PROBABLE» | DUDOSO (ausencia en la documentación), igual que §13.23 y la nota de casos borde |
| §8.7, tabla | Encabezado de 3 columnas con filas de 4: markdown inválido en 6 filas | Encabezado de 4 columnas («Elemento · Qué hay · Estado · Evidencia») y la primera fila repartida en 4 celdas |
| §2.2 | «las decisiones DR1–DR42 … están escritas con fecha» | Solo las ya decididas por el dueño llevan fecha; las demás son recomendaciones pendientes; `docs/25` §4 sí está fechado |
| §9.4 | «regla G5 de `docs/00` §12» (G5 está en §9 y trata de secretos) | Punto 5 de la definición de «hecho» de `docs/00` §12 |
| §8.3, ASVS 3.5.1–3.5.3 | «la única Server Action compara Origin/Host» | La comparación la hace Next; `app/actions/locale.ts` solo valida el idioma (como dice la nota OWASP) |
| §8.3, ASVS 7.2.1 | «`proxy.ts` con `auth.getUser()`» | `auth.getUser()` está en `lib/supabase/middleware.ts`, que `proxy.ts` usa |
| §7.1 | «El cómputo de “días término” no se define en las notas» | La nota DE (R19) lo equipara a días hábiles sin fuente; sigue DUDOSO |
| R28, A.8.14 y §8.6 | «Vercel multi-AZ (heredado)» como hecho | Marcado DUDOSO: sale de la tabla de mapeo de la nota ISO sin fuente; nuevo §13.24 |
| §5.1, fila Seguridad | «A.3.23–A.3.29, A.3.24» | «A.3.23–A.3.29» (A.3.24 ya está en el rango; mismo conjunto que la nota) |
| R14 y A.5.7 | «Dependencia con CVE (ya pasó con Next…)», «Next actualizado por CVE» | Lo que pasó: cuatro alertas de `postcss` que traía Next 15, cerradas al subir a 16.3.8 en H06 (`docs/09` D25) |
| §13 | 23 puntos | Se añaden 24 (multi-AZ) y 25 (7 u 8 campos del RGLOPDP Art. 26: las notas PD y 27701 no coinciden) |

**Confirmado sin cambios (muestra).** `lib/csp.ts`: `script-src 'self'
'unsafe-inline'`, `object-src 'none'`, `frame-ancestors 'none'`, `base-uri
'self'`, `connect-src` cerrado a Supabase, `img-src` con Unsplash sin uso;
`next.config.ts`: HSTS `max-age=63072000; includeSubDomains; preload`,
`nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`,
`X-Robots-Tag: noindex, nofollow` en `/admin`, `remotePatterns` a Unsplash y al
Storage del proyecto; `tests/e2e/smoke.spec.ts` comprueba CSP, `X-Frame`,
`nosniff` y `Referrer-Policy`, no HSTS ni `Permissions-Policy`
(`pruebas-16`); `supabase/config.toml`: `jwt_expiry = 3600`, rotación de
refresh con reuso de 10 s, `minimum_password_length = 10`,
`double_confirm_changes = true`, `[auth.mfa.totp] enroll_enabled = false` en la
línea 310; `.gitignore`: `.env*.local`, `*.p12`, `*.pfx`, `env.download`;
`lib/legal.ts`: `legalName`, `ruc`, `privacyEmail` en `null`,
`PRIVACY_VERSION = "2026-10-09"`, `CONTACT_RETENTION_DAYS = 90`,
`BILLING_RETENTION_YEARS = 7`; `lib/log.ts` con lista blanca (`scope`,
`name`, `digest`, `orderId`, `code`); `lib/env.ts` valida las variables;
`lib/menu-catalog.ts` exporta `FALLBACK_MENU`; `scripts/verificar-esquema.mjs`:
`IS_LOCAL` solo gatea §7b y existen las secciones 2, 4, 5b, 7 y 7b que cita este
documento; `app/(public)/actualizar-contrasena/page.tsx` llama `updateUser`
sin la contraseña actual; `docs/08` muestra `sb_publishable_` y tiene la tabla
«Configuración pendiente en Supabase» con la contraseña mínima pendiente;
`docs/10` §3 («Credenciales que hay que rotar») y la constancia del respaldo
de H05 (`docs/10`, migración `20261009210000`); `docs/25` §1: una sucursal
atendida por la familia, 0 empleados; CT Art. 44 sobre multas en `docs/25` §5;
la nota OWASP verificó los 92 ids de ASVS en la rama `v5.0.0`; la Res.
2025-0030-R Art. 7 (reidentificaciones) está en la nota PD §5.1.

**Sigue DUDOSO.** Todo lo de §13 (1–23) tal como estaba, más los dos puntos
nuevos (24 y 25). En particular, nada de este documento permite afirmar el
estado real del plan de Supabase, el 2FA de las cuentas, BitLocker, los ajustes
del dashboard, la región de Vercel ni el formato de la clave en producción:
siguen siendo tareas de §11 y de la fase H06f propuesta.
