# 25 · Gerencia, RRHH, nómina y activos fijos

> **Avance (al 4-nov-2026):**
> - G01 a G16 están en producción, con sus migraciones en `origin/main`
>   (`git ls-tree`, 4-nov): G01–G05 el 12-oct; G05b y G06 a G16 el 13-oct
>   (G07 parámetros legales, G08 el vigilante normativo, G09 a G13 la ficha,
>   los documentos, los horarios, la nómina y las liquidaciones, G14 las
>   declaraciones, G15 los activos fijos y G16 la contabilidad), y G02b
>   (cajas y árbol, con la confirmación única de todo el panel) en el PR #79
>   (`CHANGELOG.md`; `docs/historial/10-estado-hasta-2026-10-20.md`).
> - Lo que cambió después está en sus decisiones de `docs/09` y en `docs/10`:
>   la nómina revisada con la ley (D114 y D115) y cada cosa en su sucursal
>   (D116) son del lote 5, en `integracion/2026-10-29`, sin publicar.
>
> **Origen (2026-10-09):** requisitos del dueño (R18–R33), sus decisiones,
> la investigación verificada y el diseño, en la hoja de ruta como fases
> **G01–G15** (`docs/21`). El dueño dio el «ahora sí» el 2026-10-12.
>
> **No es asesoría legal ni contable.** Cada dato lleva su estado:
> CONFIRMADO (leído en el texto oficial), PROBABLE (fuente secundaria seria)
> o DUDOSO (fuentes en conflicto o sin texto oficial). Lo PROBABLE y lo DUDOSO
> lo confirma el contador o un abogado antes de usarse con un negocio real
> (§8). Las notas completas, con cada fuente y su fecha, están en
> `docs/investigacion/gerencia/` (§9).

Este documento existe para que ningún pedido viva solo en la conversación.
Cada pedido tiene un id (R18 en adelante, seguido de R1–R17 de `docs/21`)
que también aparece en la matriz `docs/23`.

## 1. Qué pidió el dueño

| Id | Pedido (en palabras del dueño, ordenado) | Notas de diseño y de ley | Fase |
| --- | --- | --- | --- |
| R18 | **Un solo inicio de sesión.** El cliente se queda en la página; el admin, con sus credenciales, va al panel. Se quita «Acceso administración» del pie de página (DR6) | El servidor decide a dónde va cada uno según el rol guardado en la base | G01 |
| R19 | **Empleados creados por el admin**, que les entrega las credenciales y registra de quién es cada una (nombre, cédula, correo, teléfono) | Nadie ve contraseñas: temporal visible una vez, cambio obligatorio, restablecer con huella (§4) | G04 |
| R20 | **El personal entra al panel con permisos limitados**, «con seguro» | Bloqueo en Postgres con `has_permission()`, no solo escondiendo botones. Solo el encargado de caja crea y cobra (§4) | G03 |
| R21 | **Doble autenticación obligatoria** (app autenticadora) para el admin y para todo el personal | Amplía H09 a todo el personal: sin sesión `aal2`, la base niega todo | G03, G04 |
| R22 | **Gerencia → Clientes:** ver a los clientes registrados, sus datos, compras, platos más comprados, montos, días y horas, para entregar información a las autoridades cuando la pidan | Acceso con permiso y MFA, huella de cada ficha abierta, entrega solo con requerimiento formal; el perfil por persona solo con consentimiento (§5.1) | G06 |
| R23 | **Sucursales en forma de árbol** (cadena → país → ciudad → sucursal → caja), con responsable de caja; saber qué sucursal vende qué y qué cliente compró dónde | Cada sucursal = un establecimiento del SRI y cada caja = un punto de emisión (§5.2). Desde G02b el árbol se arma con bloques (quién cuelga de quién) que se mueven arrastrando o con «Mover», los hermanos van por nombre, y una caja mal creada se renombra o se borra solo si nunca se usó (§6.1) | G02, G02b, G05 |
| R24 | **RRHH:** empleados por sucursal, roles, horarios y la ficha completa desde el ingreso, con todo lo que cambia los cálculos (discapacidad, cargas familiares, región como Galápagos o Costa/Sierra, tipo de contrato…) | §5.4 y §6.5 | G09, G11 |
| R25 | **Documentos del empleado:** certificados médicos, carné de discapacidad, CV | Bucket privado, URL firmadas de vida corta, solo RRHH y admin, cada apertura con huella (§5.7) | G10 |
| R26 | **Nómina completa y bien calculada:** sueldo, horas extra, décimo tercero, décimo cuarto, fondos de reserva, aportes IESS, vacaciones, utilidades, liquidación | Fórmulas con la ley en la mano, casos de libro como pruebas, el contador valida (§5.3) | G12, G13 |
| R27 | **Declaraciones automatizadas** (IESS, Ministerio del Trabajo, SRI), siempre con confirmación de RRHH y contabilidad | No hay API pública: el sistema genera los archivos, recuerda las fechas y guarda la evidencia; presentar y pagar es humano (§5.5) | G14 |
| R28 | **Vigilancia normativa semanal:** si cambia, por ejemplo, el sueldo básico, **le llega una alerta al desarrollador** con qué cambió, por qué, desde cuándo y qué cálculos afecta, para actualizar a todos los negocios de una sola vez | Parámetros con vigencia, consola del desarrollador para aprobar, nóminas cerradas inmutables. Sin IA de pago para decidir valores (§5.6) | G07, G08 |
| R29 | **Activos fijos:** mesas, computadoras y demás, con depreciación, vida útil y su reporte («casi un ERP, pero desde nuestra perspectiva») | §5.8 | G15a, G15b |
| R30 | **«Crear nueva opción» en toda lista** de opción múltiple (roles, cargos, categorías…), como ya existe en las categorías del inventario | Catálogos por negocio con `SelectWithCreate`; lo que fija la ley no se amplía desde el panel (regla 19 de `docs/21`) | G03 en adelante |
| R31 | **Venta por módulos:** si un negocio no quiere nómina o marketing, no lo tiene | Interruptores por negocio (H14): no aparece en el menú, sus pantallas dicen «no disponible» y la base rechaza sus funciones | H14 y cada fase G |
| R32 | **Contacto del desarrollador que nunca se pueda cambiar desde el sistema,** para las alertas de la plataforma | Secreto del servidor (Vercel, Supabase o el runner del vigilante), **nunca en el repositorio**. Ninguna pantalla lo muestra ni lo edita (regla 21 de `docs/21`) | G07 |
| R33 | **El módulo se llama Gerencia,** con Personal y Clientes; RRHH y Activos como módulos propios | §2 | G01–G06 |

## 2. Cómo se organiza

```
Gerencia (dueño o gerente, con MFA)
├── Sucursales        árbol cadena → país → ciudad → sucursal → caja        G02
├── Personal          cuentas, roles, permisos por sucursal, MFA             G03, G04
├── Caja              turnos, conteo ciego, revisión de diferencias          G05
├── Clientes          fichas con huella, requerimientos de autoridad         G06
└── Bitácora          quién hizo qué y cuándo                                G01

RRHH (módulo vendible, apagado por defecto)
├── Ficha             tres niveles de datos, cargas, discapacidad, región    G09
├── Documentos        certificados, CV, contratos firmados (privados)        G10
├── Horarios          turnos, horas clasificadas, novedades                  G11
├── Nómina            rol mensual, liquidaciones, utilidades                 G12, G13
└── Declaraciones     IESS, Ministerio de Trabajo, SRI: archivos + aprobación G14

Activos fijos (módulo vendible)
└── Registro, depreciación, bajas, impuesto diferido, reportes              G15a, G15b

Plataforma (solo el desarrollador, fuera del panel de los negocios)
├── Módulos por negocio (interruptores y planes)                             H14, H39a
├── Parámetros legales con vigencia (SBU, IESS, IR, canasta, feriados…)      G07
└── Vigilante normativo + alertas al desarrollador                           G08
```

## 3. Reglas que ya se saben

1. **La seguridad vive en Postgres.** Los roles y permisos, los
   interruptores de módulos y el alcance por sucursal se hacen cumplir en
   SQL, como todo lo demás (CLAUDE.md).
2. **Datos sensibles** (salud, discapacidad, sueldos, cédulas, cuentas
   bancarias): tabla o bucket aparte, acceso por permiso, huella de cada
   lectura y plazos de conservación. Evaluación de impacto (EIPD) antes de
   encender RRHH en un negocio real.
3. **Ningún valor legal escrito fijo en el código:** todo parámetro (SBU,
   porcentajes, tablas, topes, fechas) vive en `legal_parameter_versions` con
   su vigencia y su fuente (G07).
4. **El sistema calcula, las personas aprueban:** la nómina y las
   declaraciones pasan por RRHH (revisa) y contabilidad (aprueba), dos
   personas distintas, antes de darse por hechas. Presentar, firmar y pagar en
   los portales del Estado lo hace siempre una persona.
5. **Cada módulo nuevo nace con su interruptor** por negocio, apagado por
   defecto (R31).
6. **Todo tiene que funcionar con una sola sucursal y sin empleados**, que es
   el caso de El Ojo del Amo hoy.
7. **Bitácora para todo lo sensible** (G01): permisos, contraseñas,
   exportaciones, fichas de clientes, datos de salud y dinero. Guarda
   identificadores, nunca contenidos sensibles.
8. **Ni biometría ni récord policial en el producto base** (§5.1).

## 4. Decisiones del dueño (2026-10-09)

| Tema | Decisión | Estado |
| --- | --- | --- |
| Cómo entra el personal | Con **su correo** y su contraseña (no con usuario) | ✅ decidido |
| Quién crea y confirma pedidos | **Solo el encargado de caja** crea los pedidos y confirma los cobros: es el responsable. Los demás empleados solo **ven** los pedidos. Si el encargado falta (por ejemplo, enfermo), se puede dar a otro empleado un **permiso temporal** de caja, con fecha de inicio y fin y con registro de quién lo dio | ✅ decidido |
| Contraseñas | **Nadie ve contraseñas** (recomendación aceptada): se guardan con hash. Quien crea la cuenta entrega una contraseña temporal y el usuario la cambia al primer ingreso. **Restablecer** una contraseña: RRHH y el admin para los empleados; RRHH, contabilidad y el admin para los encargados de caja. Cada restablecimiento deja huella (quién, a quién, cuándo) y la clave nueva se ve una sola vez | ✅ decidido |
| Recuperar credenciales | **Todos los usuarios** recuperan su acceso con su correo, verificándolo | ✅ decidido |
| Sucursales y roles | Se crean **desde el panel** (o desde la sucursal). Hoy El Ojo del Amo tiene **una sola sucursal**, atendida por la familia (0 empleados); una cadena grande tendrá muchos | ✅ decidido |
| Documentos sensibles | Solo **RRHH y el admin** los ven, y **cada apertura deja huella** (quién, qué documento, cuándo) | ✅ decidido |
| Contabilidad | **Completa para todos los negocios**, estén o no obligados ante el SRI. El dato «obligado a llevar contabilidad» queda en Configuración solo para saber qué se declara y quién firma | ✅ decidido |
| Tema del celular (DR7) | **Sí:** si la persona no eligió tema, la web sigue el modo claro u oscuro de su celular; el botón sol/luna manda después | ✅ decidido (va en G01) |
| Vender el sistema | **Sí** («como esto es para vender»): el multi-tenant deja de ser condicional (DR31 de `docs/21`) | ✅ decidido |
| Libro diario (DR35) | **Completo** (2026-10-12/13): el sistema lleva el libro diario de partida doble; lo automático nace en borrador y lo aprueba contabilidad (D41, `docs/36`) | ✅ decidido |

**Decisiones que quedan abiertas** (detalle y recomendación en `docs/21` §6):

- **DR33:** dónde se crean las cuentas del personal. Propuesta: una Edge
  Function de Supabase con la clave secreta solo en Supabase.
- **DR34:** qué puede hacer cada rol en detalle. Por ejemplo, si la cocina
  marca «en preparación» y «listo». La tabla de §6.2 es la propuesta.
- **DR36:** dónde corre el vigilante normativo. Propuesta: GitHub Actions
  programado.
- **DR37:** qué antivirus revisa los documentos antes de liberarlos (Supabase
  no lo trae). Propuesta: un servicio aparte (ClamAV en un contenedor o una
  API) avisado por webhook; hasta entonces, el archivo queda «en revisión».

## 5. Lo que dice la ley (resumen verificado al 2026-10-09)

Cada investigación pasó por un verificador que la cotejó con el texto
oficial y corrigió errores (§9). Aquí va lo que cambia el diseño; el detalle,
las fórmulas completas y las fuentes están en las notas.

### 5.1 Protección de datos de empleados y clientes

- **Quién responde:** cada negocio es el **responsable** de sus datos, y quien
  opera la plataforma es el **encargado**. Hace falta un contrato de encargo;
  al terminar, los datos se devuelven o se borran en 5 días término, y un
  incidente se avisa al negocio en 2 días. CONFIRMADO (LOPDP arts. 4, 34 y 43;
  Res. SPDP 2025-0030).
- **Datos de empleados:** se tratan sin consentimiento, por contrato y
  obligación legal (LOPDP art. 7). La salud, por la base laboral del art. 26.b.
  El Código del Trabajo obliga a llevar el registro de trabajadores (art. 42.7).
  CONFIRMADO.
- **Conservación:** las acciones laborales prescriben a los 3 años de la
  salida, y a los 5 ya no se suspenden (CT arts. 635 y 637): ficha + 5 años y
  luego bloqueo. Facturas, 7 años (Reglamento de Comprobantes, art. 41).
  CONFIRMADO. Roles de pago, 7 años (PROBABLE).
- **Autoridades:** entregar datos no necesita consentimiento (LOPDP art. 36.3),
  pero solo ante un requerimiento con competencia legal y solo lo pedido
  (art. 11). Jueces y SPDP, CONFIRMADO; SRI y Fiscalía, PROBABLE.
- **«Guardarlo por si lo pide una autoridad» no es una finalidad válida.** Se
  entrega lo que ya existe por otras finalidades. El perfil del cliente
  (favoritos, horarios) necesita su propia base: el consentimiento de cliente
  frecuente (H16) y un plazo (24 meses). CONFIRMADO como principio.
- **Política de privacidad:** debe nombrar las comunicaciones a autoridades y
  los plazos por categoría (LOPDP art. 12). CONFIRMADO.
- **MFA y bitácora:** la ley no los nombra literalmente, pero la SPDP los da
  como medidas de ejemplo y la ley exige el «estado de la técnica» y poder
  demostrar las medidas (art. 37). Exigirlos es defendible. CONFIRMADO como
  ejemplo.
- **Acuerdos de confidencialidad** con todo el personal que ve datos: es
  **obligatorio** (art. 47.10); no hacerlo es infracción grave, con multa del
  0,7 % al 1 % del volumen de negocio (arts. 68.9 y 72). CONFIRMADO.
- **Incidentes:** 5 días término para avisar a la SPDP, 3 días término a los
  afectados y 2 días término del encargado al negocio. CONFIRMADO.
- **Biometría** (marcar con huella o rostro): exige alternativa no
  biométrica, EIPD y cuenta como «gran escala»; la SPDP ya cuestionó su uso
  para la asistencia. **Fuera del producto base.** PROBABLE (resoluciones de
  2026 firmadas; su publicación no se verificó).
- **Récord policial:** es dato sensible. Solo se guarda «verificado sí/no»,
  la fecha y quién lo verificó. CONFIRMADO que es sensible.
- **Alerta:** con la fórmula de «gran escala» de la Res. SPDP 2026-0005, un
  solo restaurante podría pasar el umbral, lo que obligaría a tener delegado
  de protección de datos y auditoría anual. La norma parece contradecirse.
  DUDOSO: conviene una consulta formal a la SPDP, cuya respuesta obliga
  (Reglamento, art. 53).

### 5.2 Sucursales, SRI y caja

- **Un RUC puede tener varios establecimientos.** Abrir o cerrar una sucursal
  se avisa al SRI en 30 días; es gratis y en línea. CONFIRMADO.
- **Cada establecimiento puede tener varios puntos de emisión**, numerados
  desde 001; el punto de emisión no se registra en el SRI. Número del
  comprobante: `estab-ptoEmi-secuencial` (3 + 3 + 9 dígitos). El secuencial va
  por punto de emisión y por tipo de comprobante. CONFIRMADO (Reglamento de
  Comprobantes, art. 26; ficha técnica v2.34).
- **El SRI no autoriza** comprobantes de un establecimiento cerrado.
  CONFIRMADO.
- **Desde el 1 de enero de 2026** la transmisión es inmediata y las facturas a
  consumidor final no se anulan. CONFIRMADO.
- **Quito:** la LUAE es **una por local**, se renueva cada año según el noveno
  dígito del RUC y no tiene costo. La patente es por contribuyente y cantón.
  CONFIRMADO.
- **Caja:** no hay norma de arqueos; es control interno. Buenas prácticas:
  un cajón por responsable, fondo inicial, conteo ciego, no cerrar con cuentas
  abiertas. PROBABLE.
- **Faltantes de caja:** el empleador no puede imponer multas que no estén
  en un reglamento interno aprobado, ni retener más del 10 % de la
  remuneración (CT art. 44). CONFIRMADO. Por eso el sistema registra los
  faltantes pero no los descuenta solo.
- **Diseño que sale de aquí:** el árbol de la cadena es libre; la estructura
  fiscal es rígida. Se modelan aparte y se unen en la sucursal y en la caja
  (§6.1).

### 5.3 Nómina 2026

| Concepto | Regla | Estado |
| --- | --- | --- |
| SBU 2026 | USD 482 desde el 1-ene-2026 (Acuerdo MDT-2025-195) | CONFIRMADO |
| Jornada | 8 h diarias y 40 semanales; se pueden repartir en 5 días de hasta 10 h con adenda registrada (MDT-2026-059) | CONFIRMADO |
| Valor hora | sueldo / 240 | PROBABLE (el Código no fija el divisor) |
| Recargos | nocturno (19:00–06:00) +25 %; suplementarias +50 % (máx. 4 al día y 12 a la semana), +100 % de 24:00 a 06:00; sábado, domingo y feriado +100 %; también una jornada suspendida por decreto (2-ene, 30-abr, 26-jun y 20-nov-2026; D66 y D114, sin mover los plazos) | CONFIRMADO (feriado: PROBABLE; jornada suspendida: provisional, el criterio del MDT del 1-jul-2026) |
| Décimo tercero | lo ganado de dic a nov / 12; **mensual por defecto**, acumulado solo a pedido escrito (pago hasta el 24-dic) | CONFIRMADO |
| Décimo cuarto | SBU / 12 por mes; Sierra y Amazonía pagan hasta el 15-ago, Costa y Galápagos hasta el 15-mar; mensual por defecto | CONFIRMADO |
| Pedir décimos acumulados | por escrito del 1 al 15 de enero (o en los 15 días desde el ingreso) | CONFIRMADO |
| Fondos de reserva | desde el mes 13: 8,33 %; mensual en el rol salvo que el trabajador pida acumular en el IESS | CONFIRMADO (8,33 % PROBABLE) |
| IESS | personal 9,45 %; patronal 11,15 %; más IECE y SECAP 0,5 % cada uno | CONFIRMADO (IECE y SECAP: DUDOSO, hay un proyecto de ley) |
| Planilla del IESS | se paga en los 15 días siguientes al mes | CONFIRMADO |
| Vacaciones | 15 días al año; +1 por año desde el sexto (hasta 15 más); valor = lo ganado en el año / 24; las no gozadas se pagan sin recargo (salvo el art. 74) | CONFIRMADO |
| Utilidades | 15 % de la utilidad: 10 % por días y 5 % por cargas (hijos menores de 18, cónyuge); pago hasta el 15-abr; solo sociedades y personas obligadas a llevar contabilidad | CONFIRMADO |
| Salario digno 2025 | USD 506,99, pagado con las utilidades; la compensación vence el 31-mar y en el ingreso cuentan las utilidades del ejercicio anterior pagadas en el año (MDT-2026-087, arts. 5 e y 7; D67, 30-oct) | CONFIRMADO (el 31-mar, provisional: lo fija el acuerdo de cada año) |
| Salida | desahucio 25 % del sueldo por año; despido: 3 sueldos hasta 3 años o 1 por año hasta 25, más el desahucio | CONFIRMADO (fracción de año del desahucio: DUDOSO) |
| 10 % de servicio | se reparte por local, en partes iguales, sin mezclar locales (Acuerdo 00365 de 2006) | DUDOSO (vigencia) |
| Salarios sectoriales 2026 (turismo y alimentación) | no se encontró la tabla oficial | DUDOSO |
| Retención del IR | base libre de USD 12.208 al año; rebaja por gastos personales | CONFIRMADO (tabla de la Res. NAC-DGERCGC25-00000043) |

**Casos de libro** (recalculados por el verificador; son pruebas de G12 en
`verificar-rrhh.sql` §4a y de G13 en §5):

- **Mesero en Quito**, sueldo de 482, 2 años de antigüedad, décimos y fondos
  mensuales, con 10 horas suplementarias, 8 horas un sábado y 20 horas
  nocturnas en el mes: hora = 2,0083; base del IESS = 554,30; **neto =
  634,45**; **costo para el empleador = 777,27**.
- **Solo con el SBU:** neto 556,94; costo 681,13 (≈ 1,41 veces el sueldo).
- **El costo para el empleador es el gasto del mes** (D68, NIC 19 §11-16):
  lo ganado − las vacaciones gozadas (ya se provisionaron mes a mes, lo
  ganado / 24) + el gasto del mes de los décimos y los fondos + lo
  patronal. Un mes con 15 días de vacaciones con el SBU: costo 440,13
  (681,13 − 241,00). El mes del pago de un décimo acumulado, el gasto del
  décimo es lo pagado menos lo provisionado en el periodo (noviembre con el
  SBU: 441,83 − 10 × 40,17 = 40,13; el D14 de julio con el SBU de 470 a 482
  en el periodo: 482,00 − 436,87 = 45,13).
- **Liquidación por despido** tras 2 años y 3 meses, con décimos acumulados:
  **2.470,25** más las utilidades proporcionales (con la fracción del
  desahucio como años completos).

**Errores frecuentes de la prensa** que el sistema no debe repetir: los
décimos se pagan **mensuales por defecto** (no al revés); el IECE es 0,5 % (no
0,05 %); las cargas de utilidades son hijos menores de 18 (el límite de 21 es
del SRI).

### 5.4 Lo que cambia los cálculos de cada empleado

- **Hay una ley de discapacidad nueva:** la Ley Orgánica de las Personas con
  Discapacidad (julio de 2025) derogó la de 2012. Mantiene la deducción del
  empleador del **150 %**, la cuota del 4 % (desde 25 trabajadores; multa de
  10 SBU al mes) y la indemnización de 18 sueldos, ahora con reinserción. Su
  reglamento no se ha publicado: la tabla 60/70/80/100 % sale del reglamento
  de la ley vieja. CONFIRMADO (ley) / PROBABLE (tabla).
- **Exoneración del IR por discapacidad:** hasta 2 fracciones básicas según el
  porcentaje; no se suma con la de tercera edad (65 años: 1 fracción básica).
- **Cargas familiares, dos definiciones:**
  - **SRI** (rebaja por gastos personales): padres, cónyuge e hijos hasta el
    año en que cumplen 21 (RLRTI art. 34; desde D114 el sistema cuenta así)
    o con discapacidad. La rebaja es el 18 % de los gastos, con un tope
    de 7 canastas sin cargas, 9, 11, 14, 17 o 20 con cargas, y 100 con
    discapacidad o enfermedad catastrófica (canasta de enero de 2026: USD
    821,80). CONFIRMADO;
  - **utilidades** (5 %): cónyuge o conviviente, hijos menores de 18 e hijos
    con discapacidad; los padres no cuentan. CONFIRMADO.
- **Región de la sucursal:** cambia el calendario del décimo cuarto.
  **Galápagos** además ajusta los sueldos con el IPCEG (1,803, en revisión por
  el INEC), cambia la rebaja del IR y mueve el formulario 103 al día 28.
  PROBABLE (cómo se aplica el IPCEG en el sector privado: DUDOSO).
- **Edad:** menores de 15, prohibido; de 15 a 17, máximo 6 horas al día y 30
  a la semana, sin noche y con 18 o 20 días de vacaciones; contrato juvenil de
  18 a 29 años; cuota de mayores de 40 (nueva, 2025). CONFIRMADO.
- **Licencias:** maternidad 12 semanas (IESS 75 %, empleador 25 %);
  **paternidad 15 días** (no 10); **lactancia de 6 horas durante 15 meses**
  desde el fin de la maternidad. CONFIRMADO (reparto 75/25: PROBABLE).
- **Enfermedad:** los 3 primeros días los paga el empleador (50 % o 100 %:
  DUDOSO, hay un pronunciamiento de 2025); desde el cuarto, el IESS. Desde
  D65 (30-oct) el sistema registra la enfermedad repartida por omisión y
  paga esos 3 días al 100 %, provisional: la LSS (art. 106) dice 50 %, la
  Procuraduría (Oficio 10097, 2025, leído en una nota de bufete) 100 % por el
  CT art. 54, y la Constitución (art. 326 num. 3) manda la lectura más
  favorable. Lo confirma el contador (pregunta 27).
- **Enfermedad catastrófica** del trabajador o de una carga: ajustes
  razonables y registro ante el ministerio y el IESS con confidencialidad (CT
  art. 42, reforma de 2025). CONFIRMADO. Para el SRI es la misma casilla del
  formulario SRI-GP (trabajador o carga, también enfermedades raras o
  huérfanas) y sube el tope de los gastos personales a 100 canastas; en la
  ficha es una sola marca de la parte sensible (F-295).
- **Contrato y jornada:** indefinido con 90 días de prueba; eventual u
  ocasional con recargo del 35 %; jornada parcial proporcional; el contrato
  por horas no existe (rechazado en 2024). CONFIRMADO o PROBABLE según el caso.
- **Más de un empleador:** retiene el que más paga, sobre todo lo que gana.
  **Por verificar** (4-nov-2026; antes decía CONFIRMADO): ninguna de las dos
  investigaciones del 4-nov encontró esa regla en el RLRTI vigente (arts. 96
  y 104); el art. 96 manda que quien cambia de empleador entregue su 107 al
  nuevo y que quien tiene dos o más empleadores declare. El sistema la sigue
  aplicando mientras el contador no responda (pregunta H6 de
  `docs/dueno/informes/revision-2026-10-29/preguntas.md`).

### 5.5 Declaraciones y registros

- **Ninguna entidad tiene una API pública** para presentar declaraciones de
  nómina; todo termina en un portal con la clave del empleador. PROBABLE.
- **Lo que sí tiene formato oficial:**
  - SRI: el **anexo RDEP** en XML con esquema XSD público, cada enero según
    el noveno dígito, aunque no haya retenciones; el **formulario 107** a cada
    trabajador en enero; el **formulario 103** mensual (semestral en el RIMPE),
    que desde noviembre de 2025 se tiene por no presentado si no se paga
    entero (la resolución existe: CONFIRMADO; que rija desde el 3 de noviembre
    de 2025: PROBABLE);
  - Ministerio de Trabajo: **CSV** de décimos y utilidades en Salarios en
    Línea (manual de 2016: PROBABLE vigente), con ventanas de registro por
    noveno dígito;
  - IESS: no hay archivo de planilla; la planilla sale de las novedades
    registradas. Aviso de entrada en 15 días (afiliación desde el primer día),
    novedades y salida en 3 días término. CONFIRMADO.
- **Plazos del ministerio** (Acuerdo MDT-2023-140 reformado por MDT-2025-053):
  registrar al trabajador en el SUT **hasta un mes** después del ingreso;
  registrar el acta de finiquito en **15 días** desde la terminación, con el
  comprobante de pago; si el trabajador no cobra, 15 días para pagar directo y
  15 más para consignar en línea. CONFIRMADO (texto leído).
- **Desde mayo de 2026 el ministerio ya no guarda contratos ni finiquitos:**
  la custodia es solo del empleador (MDT-2025-053). CONFIRMADO.
- **Multas del ministerio** por no registrar: USD 50 por contrato, 200 por
  finiquito, 200 por décimos o utilidades; tope de 20 SBU. CONFIRMADO.
- **Automatizable:** calcular, generar archivos, validarlos, recordar fechas,
  cuadrar contra lo que devuelve el portal y guardar la evidencia. **Siempre
  humano:** entrar al portal, enviar, pagar y firmar. No se guardan claves de
  portales ni se usan robots con ellas.

### 5.6 Vigilancia normativa

- **La fuente maestra es el Registro Oficial:** tiene RSS y cada PDF trae un
  sumario en la página 1. CONFIRMADO.
- **Los sitios de cada institución están incompletos** (el acuerdo del SBU 2026
  no aparece en el listado del ministerio) y cambian: el **Ministerio del
  Trabajo pasó a llamarse Ministerio de Trabajo y Desarrollo Humano (MTDH)**
  en 2026. CONFIRMADO.
- **La canasta cambió:** desde julio de 2026 el INEC publica la CFBC, que
  reemplaza a la canasta de 1982, con base nueva del IPC; los datos no son
  comparables. Habrá que decidir cuál usa cada cálculo. CONFIRMADO (el
  cambio) / DUDOSO (el criterio del SRI y del ministerio).
- **Diciembre es crítico:** el SBU y la tabla del IR salen en la segunda
  quincena de diciembre y rigen el 1 de enero (en 2025, la tabla salió el 30
  de diciembre). Una revisión semanal no basta: del 1 de diciembre al 15 de
  enero se revisa dos veces al día. CONFIRMADO.
- **Se puede validar con aritmética:** la fracción básica del año siguiente sale
  del IPC de noviembre (12.081 × 1,0105 ≈ 12.208). CONFIRMADO.
- **El IVA del 8 % en feriados** (incluye alimentos y bebidas) se fija por
  decreto unos 10 días antes. PROBABLE.
- **Diseño:** parámetros con vigencia, vigilante diario y semanal, bandeja de
  cambios con evidencia, correo al desarrollador, consola para teclear,
  simular y aprobar, y confirmación de RRHH y contabilidad en cada negocio. Una
  IA solo podría resumir; nunca fija valores (§6.6).

### 5.7 Documentos sensibles del empleado

- **Base legal:** los certificados médicos y el documento de discapacidad son
  categoría especial (salud y discapacidad, LOPDP arts. 4 y 25); se tratan por
  la **obligación laboral y de seguridad social** (art. 26.b), nunca por
  consentimiento, que en la relación laboral no es libre. CONFIRMADO para la
  salud; para la discapacidad, PROBABLE (entra como dato de salud).
- **Del certificado médico se guardan solo fechas, días y si el IESS lo
  validó; nunca el diagnóstico ni el código CIE-10** en columnas. Los
  supervisores ven «ausencia justificada» y nada más. El empleador puede pedir
  el certificado para justificar la ausencia (CT art. 42.19), no el
  diagnóstico (Constitución art. 66.11). CONFIRMADO / PROBABLE.
- **Exámenes médicos ocupacionales:** la historia clínica no es del
  empleador; queda en el servicio de salud en el trabajo. En una inspección
  solo se puede pedir el certificado de salud, sin diagnósticos (Reglamento
  SISAT, 2026). PROBABLE.
- **Discapacidad:** desde el 1 de enero de 2025 la cédula con su anotación
  reemplaza al carné; se guardan el porcentaje, la fecha y quién verificó; la
  imagen es opcional. PROBABLE.
- **Cédula:** se guarda el número, validado. **No se pide la imagen por
  defecto y nunca el código dactilar**, que la SPDP considera biométrico y
  desproporcionado si ya se tiene el número. PROBABLE.
- **CV:** en la selección solo se pueden pedir competencias y capacidades (CT
  art. 42.1); el formulario no pide foto, edad, estado civil, religión, salud
  ni antecedentes (MDT-2025-102). CONFIRMADO / PROBABLE.
- **CV de postulantes no contratados:** al cerrar la vacante se agota la base
  legal; se borran a los 90 días. Una bolsa de talento exige casilla aparte,
  sin marcar, y máximo 12 meses. Sin norma ecuatoriana: DUDOSO (diseño propio).
- **Plazos propuestos** (nadie fija uno por materia; la SPDP dijo que los
  regulará): expediente laboral, terminación + 5 años; nómina y avisos al
  IESS, ejercicio + 7 años; archivos médicos y de discapacidad, relación + 3
  años; bitácora de accesos, 5 años. Si hay un reclamo o una inspección en
  curso, el borrado se suspende (retención legal). PROBABLE.
- **Contratos y finiquitos firmados:** desde mayo de 2026 los custodia solo
  el empleador (§5.5); los repositorios digitales valen como el papel
  (MDT-2023-140 art. 4). CONFIRMADO.
- **Registro de actividades de tratamiento (RAT):** obligatorio aunque el
  negocio tenga menos de 100 trabajadores, porque hay categorías especiales y
  porque la nómina no es un tratamiento ocasional (Reglamento LOPDP arts. 38 y
  39); se actualiza cada año. CONFIRMADO.
- **EIPD antes de empezar y delegado de protección de datos:** obligatorios
  si el tratamiento es «gran escala» de categorías especiales (LOPDP arts. 42
  y 48); la EIPD se presenta a la SPDP. Con la fórmula vigente, un expediente
  con datos de salud suma 7 a 10 puntos (umbral 6), así que lo PROBABLE es que
  aplique (§5.1). Quien venda el sistema, como encargado y prestador de TI,
  probablemente necesita **su propio delegado** (Res. SPDP 2025-0028-R).
  PROBABLE.
- **Antivirus:** Supabase no escanea archivos; nada se descarga hasta que un
  servicio aparte lo marque limpio (DR37). PROBABLE (documentación del
  proveedor).

### 5.8 Activos fijos

- **Topes de depreciación que acepta el SRI:** inmuebles 5 %; instalaciones,
  maquinaria, equipos y muebles 10 %; vehículos 20 %; cómputo y software 33 %;
  terrenos no se deprecian. CONFIRMADO (RLRTI art. 28, reforma de 2026).
- **La depreciación acelerada ya no existe** (Decreto 586 de 2022). Varios
  blogs de 2026 todavía la ofrecen: están desactualizados. CONFIRMADO.
- **Exceso sobre el tope:** no es deducible, pero genera impuesto diferido
  (activos comprados desde 2023), que se recupera después de que termina la
  vida contable. CONFIRMADO.
- **No deducible nunca:** la depreciación del revalúo y la de un vehículo con
  avalúo de más de USD 35 000 (con excepciones). CONFIRMADO.
- **Umbral para capitalizar:** no hay uno legal; lo fija la política contable
  del negocio. DUDOSO (no se pudo probar que no exista).
- **Contable:** NIIF para PYMES, sección 17. Se deprecia desde que el bien
  está **disponible para uso**, por componentes, con prueba de deterioro.
  CONFIRMADO.
- **RIMPE:** el impuesto se calcula sobre los ingresos brutos, así que la
  depreciación no lo baja. CONFIRMADO.
- **Quito:** el 1,5 por mil se paga sobre los **activos totales**, así que el
  registro de activos también toca un impuesto municipal (junio). CONFIRMADO.
- **Casos de libro** (serán pruebas de G15a y G15b): una cocina de USD 5.700
  con residual de 300 a 8 años deprecia **56,25** al mes en libros y deduce
  **47,50** (tope del 10 %); la diferencia se recupera en 2034 y 2035 (420 por
  año). Un POS de 1.200 a 36 meses: **33,33** y **33,00**.

## 6. Diseño propuesto

### 6.1 Dos ejes: la organización y el SRI

```
EJE ORGANIZATIVO (libre, lo arma el dueño)      EJE FISCAL (lo fija el SRI)
tenants (la cadena o el restaurante)            legal_entities (cada RUC)
  └─ org_units (país / región / ciudad / zona)     └─ sri_establishments (001, 002…)
       └─ branches (sucursal = local) ─────────────────┘  una sucursal = un establecimiento
            └─ cash_registers (cajas) ─────────── sri_emission_points (001, 002…)
                 └─ cash_sessions (turnos)            └─ secuencia por ambiente y tipo
```

Un restaurante de una sola sucursal es un negocio con **una** sucursal y
**una** caja, creadas solas; el árbol no se muestra mientras
`module_sucursales` esté apagado. Las tablas del SRI las crea H25 colgadas de
`branches` y `cash_registers`.

**Cómo se arma en el panel (G02b, 2026-10-14):** el árbol es un tablero de
bloques con solo el nombre; un nivel o una sucursal se cuelga de otro nivel
arrastrándolo con el ratón o con «Mover» y un toque en el destino (celular y
teclado), siempre con pregunta antes. El tablero acomoda quién cuelga de quién,
no la posición: los hermanos van por nombre (ordenarlos a mano exigiría
`sort_order`; solo si el dueño lo pide). Crear y editar niveles y crear
sucursales va en ventanas emergentes. Una caja mal creada se renombra desde su
ventana, o se borra solo si nunca se usó (sin turnos, sin punto de emisión del
SRI, sin asientos); la caja web y la única caja activa de una sucursal abierta
no se borran ni se desactivan. La bitácora guarda los nombres: qué caja, qué
nivel, de dónde a dónde.

### 6.2 Roles y permisos (G03; el dueño la confirmó el 23-oct, DR34 y Q-B9.1)

En el panel ya rige para pedidos, caja, Gerencia, RRHH, contabilidad, activos,
Finanzas y el inventario (B9.1, migración `20261027120000`), y la carta y los
gastos del local para los roles propios que tengan `menu.manage` o
`expenses.manage` (migración `20261027130000`). Siguen del dueño: el inicio,
los datos personales, la configuración, los gastos y compras del hogar
(también en Finanzas → Hogar desde F-149, migración `20261027210000`, y en
las tablas, el Resumen y los totales por día desde F-150, `20261027260000`) y
Marketing (gasta la IA y analiza a los clientes), aunque `marketing.view`
exista.

| Permiso | Dueño o admin | RRHH | Contabilidad | Encargado de caja | Empleado |
| --- | --- | --- | --- | --- | --- |
| Ver pedidos de su sucursal: los de hoy, los abiertos y las reservas que vienen | ✅ | — | ✅ | ✅ | ✅ |
| Ver el historial de órdenes (2.3, `orders.history`) | ✅ | — | ✅ | — | — |
| Crear pedidos y confirmar cobros | ✅ | — | — | ✅ | solo con permiso temporal |
| Abrir y cerrar turnos de caja | ✅ | — | — | ✅ | solo con permiso temporal |
| Dar el permiso temporal de caja | ✅ | ✅ | — | — | — |
| Supervisar la caja: autorizar salidas grandes y cerrar el turno de otra persona (F-154, `cash.supervise`) | ✅ | — | — | — | — |
| Inventario y compras | ✅ | — | ver | — | — |
| Finanzas | ✅ | — | ✅ | — | — |
| Crear y dar de baja cuentas del personal | ✅ | ✅ | — | — | — |
| Restablecer contraseñas de empleados | ✅ | ✅ | — | — | — |
| Restablecer contraseñas de encargados de caja | ✅ | ✅ | ✅ | — | — |
| Ficha del empleado | ✅ | ✅ | solo datos de nómina | — | solo la suya |
| Datos y documentos de salud | ✅ | ✅ | — | — | — |
| Nómina y declaraciones | aprueba o revisa (no las dos) | revisa | aprueba | — | solo su rol |
| Ficha de clientes | ✅ | — | — | — | — |
| Exportar para autoridades | ✅ (con MFA) | — | — | — | — |
| Bitácora | toda | la de su área | la de su área | — | — |
| Libros contables: ver | ✅ | — | ✅ | — | — |
| Libros contables: llevar, aprobar y cerrar meses | ✅ (aprueba también lo suyo) | — | ✅ (un manual lo aprueba otra persona) | — | — |
| Configuración y módulos | ✅ | — | — | — | — |

«Solo datos de nómina» (F-156, migración `20261027310000`): Contabilidad ve
de cada ficha la identidad, el cargo, las fechas, la edad, las cargas
contadas y el sueldo; la dirección, el teléfono, el correo, el estado civil,
la fecha de nacimiento, las cargas una por una y las notas de los permisos
son de RRHH. Del personal, ve solo a los encargados de caja.

Los roles operativos (Empleado, Encargado de caja o uno propio que solo
tenga ver y crear pedidos, cambiar su estado, confirmar cobros y operar la
caja) los da y los administra RRHH aunque no tenga esos permisos (F-153,
migración `20261027280000`); los demás roles, solo quien tiene sus permisos
(D31): RRHH no crea ni asigna Contabilidad.

Cada negocio puede crear roles propios (por ejemplo «cocina» o «gerente de
Quito») con «crear nueva opción», armados con estos mismos permisos, y
asignarlos para una sucursal o un nodo del árbol. **Excepción (D31):** los
permisos de RRHH y de nómina (`hr.manage`, `hr.sensitive`, `payroll.review`,
`payroll.approve`) valen para todo el negocio; asignados a una sola sucursal
no abren nada, porque la nómina y las fichas no se parten por sucursal.
`hr.view` sí funciona por sucursal.

### 6.3 Acceso del personal

- Un solo login (`/login`); el servidor manda al personal al panel (G01).
- El admin o RRHH crea la cuenta; la contraseña temporal se ve una vez y se
  cambia al primer ingreso; luego se registra la app autenticadora (G04).
- Restablecer genera otra temporal, con huella; recuperar por correo es para
  todos (necesita el SMTP propio, DR25).
- Baja el mismo día: cuenta bloqueada y sesiones cerradas.
- La cuenta de Auth se crea con la clave secreta de Supabase, solo dentro de
  una Edge Function que comprueba el permiso primero (DR33).

### 6.4 Bitácora

`audit_log`, solo inserción, sin UPDATE ni DELETE para nadie. Guarda quién,
cuándo, qué acción y sobre qué registro, sin contenidos sensibles. Las
entradas y salidas las registra Supabase Auth. Plazo propuesto: 5 años
(ninguna norma fija uno para bitácoras).

«La de su área» (F-152, migración `20261027270000`): RRHH ve las fichas, la
nómina y las cuentas del personal; Contabilidad, la contabilidad, los
activos, los gastos del local, la caja, la facturación, los pedidos, el
inventario y la nómina (la aprueba). Cada uno ve además lo que hizo. La
configuración, las integraciones, las sucursales, lo legal y el hogar son
solo del dueño; el hogar se decide por el registro (D60, migración
`20261029190000`): una fila sobre un gasto o una compra del hogar no la ve
nadie más, aunque no haya guardado el `scope`. El mapa completo está en
`docs/02`.

### 6.5 Ficha del empleado

- **Tres tablas con permisos distintos:** `employees` (registro del Código
  del Trabajo), `employee_payroll` (sueldo, contrato, jornada, cuenta
  enmascarada, opciones de décimos y fondos) y `employee_sensitive` (salud y
  discapacidad).
- **Grupos del formulario de alta** (lista completa en
  `docs/investigacion/gerencia/nomina-casos-especiales.md` §3): identidad y
  residencia; relación laboral (sucursal → región, contrato, fechas, jornada,
  cargo y código sectorial, registro en el ministerio y aviso al IESS);
  discapacidad y salud; cargas familiares (una fila por persona, con las dos
  definiciones); impuesto a la renta (proyección de gastos personales, otros
  empleadores); opciones escritas del trabajador; reglas de menores de 18;
  incentivos del empleador (los calcula el sistema).

### 6.6 Parámetros legales y vigilante

```
Fuentes oficiales ─► vigilante (diario, semanal y ventanas críticas)
   ─► bandeja de cambios con evidencia ─► correo al desarrollador
   ─► consola: teclear el valor ─► simular con casos de libro ─► aprobar
   ─► rige para todos los negocios desde su fecha (sin deploy)
   ─► aviso a RRHH y contabilidad de cada negocio ─► confirman antes de cerrar la nómina
```

Las nóminas cerradas guardan la versión de cada parámetro y no se recalculan;
un cambio retroactivo se paga como ajuste. Si cambia una **fórmula** y no solo
un valor, hace falta código nuevo, y la alerta lo dice.

### 6.7 Módulos por negocio

| Interruptor | Apagado significa |
| --- | --- |
| `module_sucursales` | Una sola sucursal, sin árbol |
| `module_caja` | Ventas sin turnos de caja |
| `module_rrhh` | Sin ficha, documentos, horarios ni nómina |
| `module_declaraciones` | Sin calendario ni archivos para las entidades |
| `module_activos` | Sin registro de activos |
| `module_contabilidad` | Sin libros contables (G16) |

Se suman a los de H14 (`module_mapa`, `module_clientes`, `module_envios`,
`module_facturacion`, `module_personalizacion`). Nacen por negocio, con
`tenant_id` (regla 13 de `docs/21`).

## 7. Fases (detalle en `docs/21`)

| Fase | Qué | Bloque | Tamaño | Depende de |
| --- | --- | --- | --- | --- |
| G01 | Bitácora y login único (cierra DR6 y DR7) | 3b | M | H04 |
| G02 | Sucursales y cajas | 3b | L | H07 |
| G02b | Cajas y árbol: borrar cajas sin uso, bitácora con nombres, tablero de bloques y la confirmación única del panel (pedido del 14-oct) | 3b | M | G02, G03 |
| G03 | Roles y permisos en Postgres | 3b | L | G02, H09 |
| G04 | Cuentas del personal | 3b | L | G03, DR33 |
| G05 | Turnos de caja | 3b | M | G02–G04 |
| G06 | Gerencia → Clientes y requerimientos de autoridad | 6 | M | G03, H18, H19 |
| G07 | Parámetros legales y consola del desarrollador | 11b | M | G01, G03 |
| G08 | Vigilante normativo y alertas | 11b | L | G07, DR25, DR36 |
| G09 | Ficha del empleado | 11b | L | G04, G07, H14 |
| G10 | Documentos del empleado | 11b | M | G09 |
| G11 | Horarios, marcaciones y novedades | 11b | M | G09 |
| G12 | Nómina mensual | 11b | L | G07, G09, G11 |
| G13 | Liquidaciones, vacaciones, utilidades y salario digno | 11b | L | G12 |
| G14 | Declaraciones y calendario | 11b | L | G12, G13, H25 |
| G15a | Activos fijos 1: registro y depreciación | 11c | M | G02, G07 |
| G15b | Activos fijos 2: bajas, impuesto diferido y reportes | 11c | M | G15a |
| G16a | Contabilidad 1: el libro diario, el mayor y el balance | 11d | L | G03, G09, H14 |
| G16b | Contabilidad 2: los asientos automáticos | 11d | L | G16a, G12 |

Total: unas **40 sesiones** (bloque 3b: 13; G06: 2; RRHH: 21; activos: 4).

## 8. Preguntas para el contador y el abogado

**Contador (nómina y declaraciones)**

1. Si los artículos de jornada, décimos, utilidades y salida del Código del
   Trabajo siguen iguales en la codificación oficial vigente.
2. La carga patronal de 2026: 11,15 % más IECE y SECAP (0,5 % cada uno), y si
   se aprobó el proyecto de ley del SECAP.
3. El divisor del valor hora (240) y sobre qué se aplica el recargo nocturno.
4. Cómo se paga un feriado trabajado.
5. La fracción de año en el desahucio, y el proporcional del décimo cuarto
   (por meses o por días).
6. La tabla de salarios sectoriales 2026 (turismo y alimentación).
7. Si sigue vigente el Acuerdo 00365 del 10 % de servicio y si cuenta para
   el IESS.
8. Si los turnos rotativos del restaurante necesitan autorización del
   ministerio.
9. Confirmar en la práctica del SUT los plazos de MDT-2025-053 (un mes para
   registrar al trabajador; 15 días para el finiquito).
10. Qué canasta usarán el SRI y el ministerio desde 2027, cuando la canasta de
    enero ya sea la CFBC nueva del INEC (la de 2026 es la de enero: confirmado).
11. Los días 1 a 3 de enfermedad: ver la pregunta 27 (es la misma).
12. Cómo se aplica el IPCEG de Galápagos en el sector privado y si aporta al
    IESS.
13. Bajar del portal los formatos que no son públicos: las cargas batch del
    IESS y el encabezado vigente del CSV de Salarios en Línea.

**Contador (activos fijos)**

14. El umbral de capitalización y si el menaje (vajilla, ollas) va a gasto o
    a inventario.
15. Si las adecuaciones en un local arrendado van al 10 % o se amortizan.
16. Qué pasa con el impuesto diferido si un bien se vende antes de que
    termine su vida contable.

**Contador (sucursales)**

17. Qué establecimientos están abiertos en el RUC y cuál es la matriz.
18. Si un kiosco en otra dirección es un establecimiento nuevo.
19. El umbral de diferencia de caja y si hay un reglamento interno aprobado.

**Abogado (datos personales)**

20. La aparente contradicción de la fórmula de «gran escala» de la SPDP (una
    consulta formal obliga a la SPDP a responder).
21. El límite entre lo que la Fiscalía puede pedir por oficio y lo que exige
    una orden judicial.
22. El plazo de prescripción de las obligaciones patronales con el IESS.
23. El contrato de encargo y la lista de proveedores (sub-encargados) para
    vender la plataforma.
24. Si el negocio debe designar un delegado de protección de datos y presentar
    la EIPD a la SPDP antes de guardar certificados médicos, y si quien vende
    el sistema necesita un delegado propio desde el primer cliente.

**Contador (nómina, agregadas al programar G11 y G12)**

25. Jornada parcial: las horas que pasan de lo pactado (sin pasar de 8 al
    día ni de 40 a la semana), ¿son suplementarias al 50 % (como calcula hoy
    el sistema, a favor del trabajador) o se pagan como ordinarias?
26. Lactancia: las horas después de las 6 de la jornada reducida, ¿son
    suplementarias? Hoy el sistema las paga así.
27. Enfermedad: ¿el empleador paga los 3 primeros días al 100 % (valor
    actual, provisional) o al 50 %? Decidido de forma provisional el 30-oct
    (D65): 100 %, con la enfermedad repartida por omisión; si el contador
    elige 50 %, es una versión nueva de `sick_employer_pct`, sin código.
    Sigue con él, con el texto del oficio de la Procuraduría.
28. Contratos eventual y ocasional: ¿el 35 % es del valor hora del SBU o del
    salario sectorial, y por las horas pactadas o las trabajadas?
29. Décimos acumulados: ¿se pagan con el rol del último mes del periodo
    (noviembre y julio o febrero, como hace hoy el sistema, antes de la fecha
    límite) o en un pago aparte?
30. IR: ¿la proyección con el sueldo de la ficha para los meses que faltan y
    la retención presunta de los meses previos al sistema son aceptables, o
    el contador prefiere cargar lo acumulado del año al empezar?
31. Exoneración por discapacidad: ¿sigue la tabla 60/70/80/100 % del
    reglamento anterior mientras no hay reglamento de la ley de 2025?

**Contador y abogado (agregadas al programar G13 y en la segunda revisión)**

32. Utilidades sin cargas: si nadie tiene cargas, ¿el 5 % se reparte por
    días (como hace hoy el sistema, PROBABLE) o queda de otra forma?
33. Cuota de mayores de 40 (nueva, 2025): ¿qué porcentaje y desde cuántos
    trabajadores? El sistema todavía no la avisa.
34. Salario digno: ¿el tope de la compensación es lo que queda de la
    utilidad después del 15 % (como hace hoy el sistema, DUDOSO) u otra
    base? Sigue abierta (el art. 6 del MDT-2026-087 remite a los formularios
    101 y 102). Desde D67 (30-oct) el ingreso cuenta las utilidades del
    ejercicio anterior pagadas en el año y la corrida avisa el plazo del
    31 de marzo.
35. Feriados locales: ¿la fundación de Quito en 2026 se observa el lunes 7
    de diciembre (lo que usa hoy el sistema, provisional)? ¿Qué otros
    cantones necesita el negocio?
36. Contrato juvenil: confirmar la norma vigente y el rango de edad (de 18 a
    29 años, §5.4).
37. Faltantes de caja: con reglamento interno aprobado, ¿comparten con las
    multas el tope del 10 % de lo ganado (como hace hoy el sistema)?

**Abogado (agregada en la tercera revisión de G13)**

38. Despido de una persona con discapacidad: los 18 meses se calculan sobre
    «la mejor remuneración». ¿Es la mejor de todo el tiempo de servicio (lo
    que usa hoy el sistema, porque la ley no pone ventana) o la del último
    año? El despido ineficaz usa 12 remuneraciones (CT art. 195.3), no 18.

**Contador (agregadas al programar G14b)**

39. Anexo RDEP: ¿en qué casillas van los rubros de la liquidación? Hoy el
    sistema pone las vacaciones como gravadas («sobresueldos y otras
    remuneraciones»), los décimos en su casilla, y el desahucio y las
    indemnizaciones como «otros ingresos que no constituyen renta gravada»
    (PROBABLE). Los décimos de meses anteriores al sistema van en el décimo
    tercero.
40. Salarios en Línea: ¿el tipo de pago se deduce bien de la ficha
    (acreditación si tiene cuenta bancaria, si no pago directo)? ¿Qué otras
    columnas del archivo de ejemplo actual debe llenar el sistema?

**Agregadas con el crítico de la revisión de G14a**

41. Contador: las novedades del mes (horas extra, recargos, bonos y días
    sin sueldo) se registran en el portal del IESS antes de que genere la
    planilla. ¿Hasta qué día del mes? Hoy el sistema las avisa en el cuadre
    de la planilla, sin una fecha propia en el calendario.
42. Abogado: si una persona pasa a una sucursal de otro RUC del mismo
    negocio, el sistema pide el aviso de salida al IESS en el primero y el
    de entrada y el registro en el SUT en el segundo (PROBABLE). ¿Es una
    sustitución patronal (art. 171 del Código del Trabajo, sin liquidación)
    o una salida con su liquidación y finiquito?
43. Abogado: pagar o consignar la liquidación (Acuerdo MDT-2023-140, art.
    20): 15 días para pagarla directo y 15 más para consignarla en línea.
    ¿Son días hábiles (término) o calendario (plazo)? Hoy el sistema cuenta
    30 días calendario (valor provisional).

**Agregadas con la revisión adversarial de G14b**

44. Contador: si el negocio pasa al RIMPE (o sale de él) en un ejercicio
    que ya tiene 103 mensuales hechos o presentados, ¿cómo se declara el
    resto del año? Hoy el sistema no deja anotar el cambio para ese
    ejercicio y pide decidirlo con el contador.
45. Contador: Salarios en Línea. (a) Quien cambia de región o de RUC con el
    décimo acumulado: la nómina paga todo con el rol de la región o del RUC
    nuevo. ¿En qué registro va cada mes? (b) Los meses del periodo antes de
    usar el sistema (y los «décimos de meses anteriores»): ¿se registran en
    el portal a mano? Hoy el sistema bloquea esos registros para que se
    hagan en el portal con el contador.

**Agregadas con la contabilidad (G16a)**

46. Contador: valida el plan de cuentas provisional y la cuenta de cada rol
    del sistema (si el negocio es una sociedad, con el catálogo de la
    Superintendencia de Compañías).
47. Contador: el método de inventario mientras no hay recetas: periódico (las
    compras van al costo y se ajusta con el conteo del mes; lo que hace hoy
    el sistema) o permanente.
48. Contador: ¿el ingreso se reconoce al cobrar (lo que hará el sistema) o al
    servir (reservas pagadas por adelantado)? ¿Qué se hace con los centavos
    de redondeo (`docs/22` §3.9)?
49. Contador: los faltantes de caja (¿gasto o cuenta por cobrar?, CT art. 44),
    las multas y los descuentos de nómina, las propinas y el 10 % de
    servicio, y las retenciones que hacen las tarjetas.
50. Contador: las formalidades del libro diario (numeración, firma, formato)
    y si El Ojo del Amo está obligado a llevar contabilidad, con su régimen.

**Contador (activos fijos, agregadas al programar G15)**

51. Contador: el primer mes que se deprecia un bien. El sistema usa la
    convención mensual: el mismo mes si quedó disponible el día 1; si no, el
    siguiente (PROBABLE; NIIF para PYMES solo dice «desde que está disponible
    para uso»).
52. Contador: la tarifa con que se mide el impuesto diferido de una persona
    natural obligada a llevar contabilidad (el sistema arranca con 25 %, la de
    sociedades; se cambia en Activos fijos → Ajustes).
53. Contador: la base del 1,5 por mil de Quito (activo total menos pasivo
    corriente y contingente, COOTAD art. 553): confirmar qué pasivos se
    restan y a qué fecha. El sistema muestra los activos fijos netos y, con
    libros aprobados, el activo total y el pasivo corriente.
54. Contador: la depreciación acumulada de los bienes anteriores al primer
    mes del sistema (el sistema la calcula con el mismo calendario; si los
    libros anteriores llevaban otra cifra, va en el asiento de apertura).
55. Contador (B11.5): el anticipo que se retiene cuando el cliente de una
    reserva no llega, ¿se factura (y con qué IVA) o es una indemnización sin
    factura? Hoy va a «Anticipos retenidos» (4.2.04, otros ingresos), sin
    factura.
56. Abogado (B11.5, Q-B11.3): la política de devolución del anticipo:
    devolución total hasta 48 horas antes; después, y si el cliente no llega,
    se queda, salvo culpa del restaurante. ¿Está bien así para la LOPDC y
    cómo se dice en los términos?

**Contador (agregada con el rol general, D54, 29-oct)**

57. Contador: el rol general que se descarga de RRHH → Nómina (CSV con
    «;», coma decimal y una fila por persona con las 52 columnas —55 desde
    D68— de
    `docs/dueno/informes/revision-2026-10-29/excel-del-contador.md` §10.3,
    con el gasto del mes de los décimos y el costo del empleador). ¿Le
    sirve así o prefiere las columnas de su hoja «ROL GRAL.»? ¿CSV o XLSX?
    ¿Su Excel usa coma decimal (F-300)? ¿Al abrirlo, la cédula y el RUC le
    salen bien o los toma como números? Es la pregunta 17 del PDF; si pide
    otra cosa, se cambia el archivo, no la base.

## 9. Investigaciones de respaldo

Las notas completas, con cada dato, su estado, su fuente y su fecha, están en
`docs/investigacion/gerencia/` (índice en su `README.md`). Cada una termina
con una sección «Verificación» que dice qué corrigió el verificador.

| Nota | Tema |
| --- | --- |
| `nomina-2026.md` | 42 reglas de nómina con fórmula, el caso del mesero y la liquidación |
| `nomina-casos-especiales.md` | Lo que cambia los cálculos de cada empleado y los campos del formulario de alta |
| `nomina-declaraciones.md` | Calendario de IESS, ministerio y SRI; formatos; qué se automatiza |
| `vigilancia-normativa.md` | Fuentes oficiales, cómo detectar cambios, arquitectura del vigilante |
| `proteccion-de-datos.md` | LOPDP aplicada a empleados, clientes, autoridades y seguridad |
| `sucursales-y-caja.md` | RUC, establecimientos, puntos de emisión, permisos de Quito y caja |
| `activos-fijos.md` | Topes del SRI, NIIF, impuesto diferido, modelo de datos y ejemplo |
| `documentos-del-empleado.md` | Documentos sensibles: base legal, plazos y almacenamiento |

## 10. Cómo se documenta para no perder el hilo

| Dónde | Qué guarda |
| --- | --- |
| `docs/README.md` | El índice: qué documento leer para cada tema |
| `docs/21-hoja-de-ruta.md` | **El orden** de todo lo que falta (fases H01–H40 y G01–G15) |
| `docs/22`, `docs/24`, `docs/25`… | Un documento por módulo: requisitos, diseño, estado |
| `docs/investigacion/` | Las investigaciones completas, con sus fuentes |
| `docs/09-decisiones.md` | Cada decisión con su porqué (D1–D25…) |
| `docs/10-estado-y-pendientes.md` | Qué está hecho y publicado, y qué falta |
| `docs/23-matriz-de-trazabilidad.md` | Cada pedido (R1…) → código → prueba |
| `CHANGELOG.md` | Qué cambió en cada fase |
| Memoria del asistente (fuera del repo) | Resumen y punteros a estos documentos |

**Regla:** todo pedido nuevo recibe su id el mismo día, entra a este tipo de
documento, a la matriz y a la hoja de ruta. Al retomar una sesión se leen
`docs/10` y `docs/21` y se sigue desde ahí.
