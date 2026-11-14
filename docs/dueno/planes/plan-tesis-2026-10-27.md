# Plan de la tesis · documento final del Capstone

**27 de octubre de 2026, tarde (hora de Quito).** Este plan dice qué va en el
documento final, con qué evidencia del repositorio se escribe cada parte, qué
se puede afirmar y qué no, cómo debe sonar, qué tienes que responder antes de
empezar y en qué orden se hace. Lo escribió Fable (planificación); el texto
lo redactará Opus con este plan a la mano. **No escribe la tesis: la planifica.**

Reglas que manda el plan de cierre (`docs/dueno/planes/plan-cierre-2026-10-23.md`,
bloque B12 y §8): cada cifra con su comando y su fecha, re-medida el día de la
entrega; cero frases de la lista «lo que no se puede decir» (§8.4, ampliada
aquí en §4); las figuras nuevas nacen en `docs/46-arquitectura-c4.md` (que
todavía no existe) y de ahí pasan al documento; la numeración RF-01…06 y
RNF-01…08 del anteproyecto manda.

## 0. Dónde estamos hoy

| Qué | Estado al 27-oct |
| --- | --- |
| Anteproyecto v2 FINAL | Entregado el 22-oct: 54 páginas, capítulos 1 a 5 y referencias (9). Texto en el scratchpad, `tesis/contenido-v2-final.md` (ruta completa en el Anexo B) |
| Capítulos 6 a 11 | Nada escrito. Los documentos base sí existen: `docs/43`, `docs/44`, `docs/45`, `docs/23`, `docs/41`, `docs/historial/`, `AI-USAGE.md` |
| Figuras nuevas (C4 L3, L4, estados, secuencias, pipeline) | No existen. `docs/46` no existe. Hay herramientas probadas en el scratchpad (Anexo B) |
| Producción | `main` = PR #127 (21-oct) + PR #128 (27-oct, solo parches de seguridad). Última migración aplicada en producción: `20261016170000` |
| Local, sin publicar | Rama `fase/b9-cierre`: 155 commits por delante de `main`, migraciones hasta `20261027630000`. Es todo el plan de cierre (B1 a B11.5) |
| Cifras | Las del anteproyecto son del 22-oct y ya cambiaron (Anexo A). Se vuelven a medir el día de la entrega |
| Lo que espera a otras personas | SRI real (contador, firma), PayPhone (tus llaves, abogado), política v2 (abogado), F-200…F-205 y F-215 (contador), tu semana con el manual y el SUS, tus pruebas del SRI (destraban la `ci:local` final y las publicaciones) |

## 1. El entregable: qué pide el formato y qué se hace con cada parte

Fuente: `Formato Documento CapstoneFebrero2026.docx` (raíz del repo), ya
extraído en `tesis/formato.txt`. La numeración de capítulos sale del orden de
los títulos de nivel 1 en la plantilla.

| # | Sección del formato | Límite o instrucción del formato | Qué hay en el anteproyecto | Qué se hace |
| --- | --- | --- | --- | --- |
| — | Portada | Título, autor, tutor, fecha, Quito | Lista (fecha «10-21-2026») | **Actualizar** la fecha; revisar la tilde del apellido del tutor (pregunta 17) |
| — | Índice, índice de figuras, índice de tablas | «normativa APA 7» | Índice sí; los otros dos **no se generaron como campos** en la v2 (ver `tesis/resultados/plantilla-word.md`, hallazgo 9) | **Crear** los campos `TOC \c "Figura"` y `TOC \c "Tabla"` y rótulos `SEQ` (tarea del ensamblado, §7) |
| — | Resumen | ≤ 350 palabras: contexto y problema; qué se construyó; objetivos alcanzados; metodología y técnica; métricas, pruebas y aceptación; resultados y conclusiones. No se llena en el anteproyecto | Hay un borrador prospectivo en `tesis/resumen-abstract.md` («se espera que…») | **Reescribir** en pasado y con resultados, al final |
| — | Abstract | El mismo en inglés | Borrador | **Reescribir** |
| 1.1 | Problema o necesidad | ≤ 3 páginas; BPMN del proceso actual, Ishikawa 6M; sin nombrar la solución | Hecho (2 BPMN + Ishikawa) | **Reusar** tal cual. Solo tocar si confirmas un dato del negocio (pregunta 10) |
| 1.2 | Organización | ≤ 1 página; identificación, misión y visión, organigrama, productos, segmento, área del problema | Hecho (organigrama) | **Reusar**; confirmar misión/visión y organigrama (pregunta 10) |
| 2.1 | Funcionalidades: contexto C4 L1, RF (5 a 7), RNF (ISO 25010) | Formato de tabla por RF y RNF | Hecho: C4 L1, 6 RF, 8 RNF con métricas del 22-oct | **Actualizar** las cifras dentro de las métricas de los RNF (Anexo A) y una incoherencia: RF-01 dice «60 platos en 15 categorías» y 2.2.1 dice «14 categorías» |
| 2.2 | Alternativas (C4 L2) y matriz | Dos alternativas, matriz ponderada 100 % | Hecho (A: Next.js + Supabase; B: Odoo; 4,60 frente a 3,45) | **Reusar**; actualizar cifras de las justificaciones si cambian (no cambia el puntaje) |
| 2.3 | Impacto STEEP | Tabla STEEP | Hecho | **Reusar**; una frase sobre lo que ya se midió (axe en 18 pantallas, no 14) |
| 3 | Objetivos | General sin mejorar/optimizar/reducir/incrementar; específicos en infinitivo, un párrafo cada uno | Hecho (general + 5 específicos) | **Reusar sin cambios**: las conclusiones se escriben uno a uno contra ellos |
| 4.1 | Alcance | Casos de uso general **y por módulo**, declaración del alcance, exclusiones, **prototipo de alta fidelidad (MVP)** | Hecho el general y las exclusiones. **Faltan los casos de uso por módulo y el prototipo** | **Completar**: 4 a 6 diagramas de casos de uso por módulo y el «prototipo» como capturas del sistema real (pregunta 16) |
| 4.2 | Limitaciones y restricciones | Lista | Hecho | **Actualizar** (video con IA, multi-tenant como plantilla, panel en 2 idiomas, SUS) |
| 5 | Planificación y costos | Backlog, releases por iteración, plan CI/CD | Hecho al 22-oct (It-0 a It-8, costos) | **Actualizar**: iteraciones It-8 a It-10 con lo del plan de cierre; estados del backlog; costos con horas reales (pregunta 11); corregir «#128 a #130» (no existen como PR) |
| 6 | Descripción de estudios realizados | 3 a 5 páginas de investigación documental | Nada | **Escribir** (§2.1) |
| 7 | Desarrollo del proyecto | Un párrafo de apertura | Nada | **Escribir** (§2.2) |
| 7.1 | Diseño de la solución | C4 L1 a L4; UML o ER con cardinalidades y reglas; diseño de datos (normalización, índices, integridad, auditoría); patrón arquitectónico; SOLID; stack | Solo L1 y L2 | **Escribir** (§2.3) |
| 7.2 | Desarrollo de la solución | Evidencia **auditable** de la metodología: backlog priorizado, historias con criterios de aceptación, iteraciones, tableros, evidencia por iteración | Nada | **Escribir** (§2.4) |
| 7.3 | Pruebas y evaluación | Estrategia ≤ 1 página; trazabilidad requisito → prueba → evidencia con estado; casos representativos; resultados por iteración con defectos por severidad y regresión; evidencia de CI/CD | Nada | **Escribir** (§2.5) |
| 7.4 | Resultados y discusión | Qué se logró, hallazgos, qué significan; métricas de calidad | Nada | **Escribir** (§2.6) |
| 7.5 | Implicaciones éticas | Temas éticos de la solución y del desarrollo | Nada | **Escribir** (§2.7) |
| 8 | Conclusiones y recomendaciones | Derivadas de los objetivos | Nada | **Escribir** (§2.8) |
| 9 | Trabajo futuro | Proyectos que se derivan | Nada | **Escribir** (§2.8) |
| 10 | Referencias | ≥ 10, APA 7, actualizadas y de calidad | 9 | **Completar y verificar** (§2.9) |
| 11 | Anexos | Lo complementario y «todos los documentos generados por la metodología» | Nada | **Armar** (§2.10) |

## 2. Plan por sección

Para cada sección: para qué sirve, qué se escribe, de dónde sale (rutas
reales que se abrieron al planificar), qué figuras y tablas lleva y con qué
herramienta, cuánto debe ocupar y dónde está el riesgo de exagerar.

### 2.1 Capítulo 6 · Descripción de estudios realizados (3 a 5 páginas)

**Para qué.** Mostrar qué se leyó y verificó antes de decidir, no un repaso
general de tecnologías. Cada tema cierra con «qué decisión del sistema salió
de esto».

**Qué se escribe (seis temas, media página a una página cada uno).**

1. La facturación electrónica del SRI en 2026: transmisión inmediata, consumidor
   final, notas de crédito, ficha técnica 2.34, sanciones. Fuente:
   `docs/22-facturacion-electronica.md` §2 «Lo que dice la norma» y §8
   «Riesgos y fuentes»; `docs/investigacion/sri/devoluciones-y-anticipos.md`.
   Decisión que salió: D44 de `docs/09` (toda venta cobrada se factura sola).
2. Protección de datos personales (LOPDP, su reglamento, la guía de EIPD de la
   SPDP) y cómo se cruza con ISO/IEC 27701. Fuente: `docs/30` §5,
   `docs/investigacion/seguridad/iso-27701-y-lopdp.md`, `docs/31`, `docs/47`.
   Decisión: consentimiento versionado, conservación (tabla D10 de `docs/02`),
   k ≥ 3.
3. Seguridad: ISO/IEC 27001/27002 (alineación, no certificación), OWASP ASVS 5.0
   y Top 10:2025, y la seguridad por fila de Postgres. Fuente: `docs/30` §0 a
   §4, `docs/investigacion/seguridad/iso-27001-27002.md` y
   `owasp-y-lineas-base.md`. Decisión: D1 (la seguridad vive en Postgres).
4. Los modelos de calidad y de pruebas: ISO/IEC 25010:2023 (qué cambió en la
   segunda edición: 9 características, «capacidad de interacción»,
   «protección») e ISO/IEC/IEEE 29119 partes 1 a 4 con el glosario ISTQB.
   Fuente: `tesis/normas-split/c25010-para_la_tesis.md`,
   `c29119-para_la_tesis.md` y sus `*-referencias.md`; `docs/44` §Alcance;
   `docs/43` cabecera. **Cuidado:** la nota de `plan-referencias_apa.md` avisa
   que una fuente secundaria (arc42) contradice al prólogo oficial sobre dónde
   va «testability»; se cita la norma, no el blog.
5. El modelo C4 y la descripción de arquitectura (ISO/IEC/IEEE 42010 solo como
   marco de «vistas y decisiones», sin afirmar conformidad). Fuente: Brown
   (c4model.com), `docs/01`, `docs/09` (47 decisiones).
6. El mercado ecuatoriano de sistemas para restaurantes y la nómina 2026 (lo
   justo para sostener la alternativa B y el RF-06). Fuente:
   `docs/dueno/negocio/precios-por-modulo-2026-10-15.md` (comparación de
   precios del 15-oct, con su crítica) y `docs/investigacion/gerencia/`
   (`nomina-2026.md`, `nomina-casos-especiales.md`). Sin nombres de personas.

**Figuras y tablas.** Una tabla «Tema → fuentes primarias → decisión del
sistema que sostiene» (nueva, en markdown). Ninguna figura.

**Riesgo de exagerar.** Decir «el sistema cumple la norma X». Se dice
«adoptada como marco de referencia en la documentación; las prácticas
existían antes de nombrarla» (fórmula de `docs/44`). No citar blogs ni
Wikipedia cuando hay texto oficial (tu regla del 22-oct para el SRI).

### 2.2 Capítulo 7 · párrafo de apertura

Un solo párrafo (el formato lo pide así): qué se diseñó (dos caras sobre una
base que decide), cómo se construyó (iteraciones cortas, PR, `ci:local`),
cómo se probó (niveles de `docs/43` §2) y con qué resultado (una cifra:
las verificaciones del esquema y las pruebas en verde el día de la entrega).

### 2.3 Sección 7.1 · Diseño de la solución (8 a 12 páginas)

**Para qué.** Demostrar diseño de ingeniería, no solo que «funciona».

**Qué se escribe.**

- C4 nivel 1 y 2: se reusan las figuras del anteproyecto (`c4-contexto`,
  `c4-contenedores-a`) con una lectura nueva: qué cambió desde el 22-oct
  (20 Edge Functions, no 18; el motor de traducción en el servidor; el
  pipeline con `ci:local`).
- C4 nivel 3: el contenedor crítico es **Postgres**, no el frontend. Se
  descompone por familias de funciones y disparadores: pedidos y cobros
  (`create_order`, pagos, estados), inventario y recetas, SRI (secuencial,
  firma, cola de reintentos), caja y turnos, contabilidad (asientos
  automáticos, cuatro ojos, cierres), RRHH y nómina, marketing e IA (topes y
  candado), conservación y derechos LOPDP, auditoría (bitácora,
  `deleted_rows`). Fuente para armarlo: `npm run sql:vigente -- --lista`,
  `scripts/funciones-publicas.json` (lista blanca por rol), `docs/02`,
  `docs/03`, `docs/36`, `docs/22` §3, `docs/28` (19 procesos con diagrama).
- C4 nivel 4: el modelo ER **regenerado desde la base local**
  (`information_schema` del contenedor), en dos niveles: un ER del núcleo
  (negocio, sucursal, pedido, ítem, pago, factura, insumo, receta, asiento) y
  uno por módulo (reservas por cuentas; caja y contabilidad; RRHH; SRI).
  Fuente de nombres y reglas: `docs/29-modelo-de-datos-objetivo.md` (ERD
  actual y por módulo, 8 bloques mermaid, fichas por tabla con D10) y
  `docs/02` (159 apartados de tablas). Más una **máquina de estados del
  pedido** (estado de cocina × estado de pago; qué transiciones rechaza el
  disparador) y dos **diagramas de secuencia**: `create_order` desde el
  navegador hasta la base, y cobro → factura → SRI → correo. Fuente: `docs/03`
  (léelo completo si tocas estados), `docs/22` §3, `docs/42`.
- Diseño de datos y persistencia: dinero en `numeric`, enums, `tenant_id`,
  índices y retención (D10), auditoría (`order_events`, bitácora,
  `deleted_rows`), idempotencia (`client_ref`, una factura por orden),
  secuencial sin huecos en la misma transacción. Fuente: `docs/29` §1
  Principios, `docs/02`, `docs/03`.
- Patrón arquitectónico: «aplicación web con la lógica en la base de datos»
  (RLS + RPC `SECURITY DEFINER` + Edge Functions para lo externo), con sus
  consecuencias y sus límites (dependencia de un proveedor; una persona lo
  mantiene). Fuente: `docs/01` «El punto más importante», `docs/09` D1, D21,
  D43, D44, D45.
- SOLID y acoplamiento: una tabla principio → regla del proyecto → prueba que
  la vigila (por ejemplo: responsabilidad única → componentes de 300 líneas
  como máximo → ESLint `max-lines` y `medir-calidad`; inversión de
  dependencias → proveedores detrás de Edge Functions con interfaz → módulos
  simulados `sri-simulado`, `payphone-simulado`, `push-simulado`). Fuente:
  `docs/00`, `docs/27`, `supabase/functions/`.
- Stack y herramientas: tabla con versiones **tomadas de `package.json` el
  día de la entrega** (Next.js 16.4.3 hoy, React 19, TypeScript, Tailwind 4,
  Supabase CLI, Vitest, Playwright, axe-core, Husky, GitHub Actions, Vercel).
  Fuente: `docs/01` §Stack, `package.json`.

**Figuras y tablas.** Figuras: C4 L1 y L2 (reusadas, `bonito.mjs`), C4 L3
(nueva, `bonito.mjs` para que se vea igual que L1 y L2), ER núcleo + 3 o 4 ER
por módulo (mermaid `erDiagram`, `render.mjs`), máquina de estados
(`stateDiagram-v2`), 2 secuencias (`sequenceDiagram`). Tablas: SOLID →
regla → prueba; stack; decisiones de diseño clave (6 a 8 filas de `docs/09`
con su id D). Todas nacen primero en `docs/46-arquitectura-c4.md` (se crea) y
`docs/29` §2.1 se regenera desde ahí.

**Extensión.** 8 a 12 páginas con figuras. **Riesgo.** Un ER de 150 tablas
es ilegible: por eso núcleo + módulos. No llamar «microservicios» a las Edge
Functions ni «hexagonal» a lo que no lo es; el patrón se nombra como lo que
es.

### 2.4 Sección 7.2 · Desarrollo de la solución (6 a 8 páginas)

**Para qué.** Evidencia **auditable** de la metodología, no su declaración.

**Qué se escribe.**

- La metodología real, con nombre honesto: iterativa e incremental con
  prácticas ágiles (flujo Kanban, backlog priorizado, PR por incremento,
  revisión adversaria, `ci:local`, bitácora diaria, el dueño como Product
  Owner que prueba cada bloque). **No** Scrum: no hubo sprints fijos ni
  ceremonias. Cómo entró la IA en el método (Claude Code programa y audita;
  el autor decide, revisa, prueba e integra): se declara aquí y se profundiza
  en 7.5.
- Backlog priorizado: la tabla por bloques del anteproyecto (capítulo 5)
  actualizada, más una vista del backlog real: `docs/21-hoja-de-ruta.md` (fases
  H01…H40 y G01…G16 con tamaño, dependencias y «Terminado cuando») y los
  bloques B1…B12 del plan de cierre.
- Historias de usuario con criterios de aceptación: 10 a 15, escritas desde
  las fases reales («Como encargado de caja quiero… para…») con el
  «Terminado cuando» literal de `docs/21` o del plan de cierre como criterio.
  Elegir las que cubren los 6 RF: pedido guiado (6.1 A), reservas por cuentas
  (6.1 B), cobro con comprobante (3.3), factura sola al cobrar (3.1),
  devolución en dos pasos (P4b), inventario por receta (H31), libro diario
  (G16), nómina (G12), traducción en el servidor (B7), topes de IA (fila 1.8),
  manual (B10.1).
- Iteraciones: la tabla It-0…It-8 del anteproyecto se extiende con It-8
  (plan de cierre, 23–25-oct: B1–B10), It-9 (revisión a detalle y B11.5,
  25–27-oct) e It-10 (cierre y tesis, hasta la entrega), con fechas del
  `git log`, PR o commits, pruebas corridas y defectos. Fuente:
  `docs/dueno/bitacora.md` (cada día con hora), `CHANGELOG.md` (2 502
  líneas), `git log --format=%ad --date=short | sort | uniq -c` (20 días con
  commits: 15 y 16-ago; 23 y 24-sep; 7 a 15, 20 a 25 y 27-oct),
  `docs/historial/10-estado-hasta-2026-10-20.md`, `docs/10`.
- Tablero: no hubo Trello ni GitHub Projects. El tablero fue `docs/10` (qué
  está en producción, en curso, pendiente) + `docs/21` (estados por fase) +
  `CHANGELOG`. Se dice así. Opcional: una figura «instantánea del tablero»
  armada desde los estados de `docs/21` (script chico nuevo) o una captura de
  la lista de PR en GitHub.
- Control de versiones y flujo: ramas `fase/*`, Conventional Commits en
  español, trailer `Co-Authored-By` (436 de 520 commits al 25-oct; se re-mide),
  Husky pre-commit, plantilla de PR (`.github/PULL_REQUEST_TEMPLATE.md`),
  `CONTRIBUTING.md`, `LICENSE`.
- Qué cambió respecto al anteproyecto (tabla corta): el jurado va a comparar.

**Figuras y tablas.** Figura: cronograma real (Gantt) actualizado
(`h-gantt-real.mmd` + `render.mjs`); figura: commits por día (barra simple,
desde el `git log`; herramienta nueva de 30 líneas o mermaid `xychart`);
capturas: una corrida de GitHub Actions en verde (las del 13-oct, ids
anotados en `tesis/resultados/evidencia-proyecto.md`; y la del 1-nov si hay
minutos), la lista de PR, un registro de `ci:local --guardar`
(`docs/historial/pruebas/`). Tablas: historias (10 a 15), iteraciones, PR por
iteración.

**Extensión.** 6 a 8 páginas. **Riesgo.** Decir «Scrum», «sprints de dos
semanas», «la CI de GitHub validó octubre» (sin minutos desde el 13-oct; la
evidencia es `ci:local` + humos). Decir «125 PR» sin re-contar: hoy `git log
main --merges` da 74 fusiones y los números de PR llegan a #128 (hubo PR
cerrados sin fusionar y fusiones por squash). Se cuenta con un método y se
dice cuál.

### 2.5 Sección 7.3 · Pruebas y evaluación (10 a 14 páginas)

**Para qué.** Proceso de pruebas planificado, trazable y repetible, con
mejora por iteraciones (ISO/IEC/IEEE 29119 como marco, sin «cumple»).

**Qué se escribe.**

1. **Estrategia (≤ 1 página, lo exige el formato).** Resumen de `docs/43` §1
   y §2: niveles (unitario Vitest; integración SQL en transacción; integración
   por la API `verify:schema`; privilegios; extremo a extremo Playwright en
   Chromium y WebKit; carga), la pirámide invertida y por qué (la lógica vive
   en Postgres), tipos, técnicas 29119-4 con un ejemplo cada una, qué **no**
   se prueba y por qué (`docs/43` §3: SRI real, PayPhone real, Firefox,
   100 pedidos sobre la base del dueño), entorno (`docs/43` §5) y datos de
   prueba (§6, el sembrador reproducible por semilla).
2. **Trazabilidad requisito → prueba → evidencia → estado.** Una tabla por
   RF y RNF: `docs/45` (filas N/R de `docs/23` por requisito) cruzado con los
   CP-01…CP-34 de `docs/43` §9 y la evidencia (archivo de prueba, registro de
   corrida, fecha). Estado: Aprobado/Fallido/Pendiente **con la fecha de la
   corrida**. Regla de aceptación de B12: `grep -c "en la rama"
   docs/23-matriz-de-trazabilidad.md` tiene que dar 0 (hoy da **35**): antes
   de citar la matriz se actualizan esos estados (a «publicado» cuando se
   publique, o a «terminado en local, sin publicar» con fecha).
3. **Casos de prueba representativos.** 10 a 12 de los 34 (ID, requisito,
   precondiciones, pasos, entrada, esperado, obtenido), elegidos por riesgo:
   CP-01 precio manipulado, CP-02 concurrencia de stock, CP-03 idempotencia,
   CP-04 topes por IP, CP-06 sin captura no hay cocina, CP-13 panel sin
   sesión, CP-15 una factura por orden, CP-18 cancelar cuenta de reserva,
   CP-22 nómina, CP-23 rol × función, CP-28 WCAG, CP-33 derechos LOPDP. El
   «resultado obtenido» sale de la corrida real (`verify:schema` imprime cada
   verificación; las suites SQL, su bloque).
4. **Resultados por iteración + mejoras + regresión.** Tabla: iteración →
   pruebas ejecutadas por nivel → % aprobadas → defectos por severidad →
   qué se corrigió → prueba de regresión que lo cubre. Fuentes: la columna
   «Pruebas» de la tabla de iteraciones del anteproyecto (57/57 el 8-oct;
   1 972 → 2 080 verificaciones; e2e 106 → 129 → 212 → 230/231; unitarias
   639 → 915 → 1 049 → 1 165), los 25 registros de
   `docs/historial/pruebas/2026-10-*.md` (15, 20 y 22-oct),
   `docs/historial/pruebas/informe-b9.md` (25-oct, forma de informe por
   iteración de `docs/43` §7), y `docs/41` para los defectos (F-01…F-73 del
   20 al 22-oct; F-74…F-135 del 23 y 24; F-136…F-186 auditoría final del
   25; F-187…F-223 revisión a detalle del 25 al 27). Gravedad: alta/media/baja
   como en `docs/41`. La regresión se evidencia con la regla «cada falla
   cerrada tiene su prueba» (`tests/unit/registro-de-fallas.test.ts` la
   vigila) y con las corridas que fallaron y se arreglaron en la siguiente
   (por ejemplo `2026-10-22-0246…` → `0333…`: Órdenes en 266 kB, tope 265).
5. **Automatización y CI/CD.** Qué corre y cuándo: pre-commit (Husky), `npm
   run check` en cada PR (job `check` de `.github/workflows/ci.yml`: tipos,
   lint, formato, unitarias con umbral de cobertura, secretos, i18n, código
   muerto, auditoría de dependencias, build), revisión pesada a pedido (job
   `schema`: Supabase local, migraciones, privilegios, suites SQL, candados
   con dos sesiones, `verify:schema`, build, Playwright en Chromium y
   WebKit), `npm run ci:local -- --guardar` en la laptop con su registro,
   humos de solo lectura tras publicar, respaldo nocturno (`respaldo.yml`) y
   vigilante normativo (`vigilante.yml`). Evidencia: capturas de Actions
   (13-oct y 1-nov), un registro de `ci:local`, el `playwright-report`.
   Jenkins local (`ci/jenkins/`, builds #1 a #5 del 24-oct) se menciona
   como evidencia complementaria de la materia de DevOps, si decides
   incluirlo (pregunta 19).
6. **Auditorías y revisiones independientes** (lo que hace al proceso
   repetible): `docs/11` (90 hallazgos), `docs/26` (132), auditoría final por
   partes `docs/historial/auditoria-final-1-rls.md` … `-6-panel.md`
   (F-136…F-186), revisiones adversarias de lo que mueve dinero (F-58…F-70,
   F-187…F-198, F-219…F-223), la revisión a detalle de nómina, finanzas y
   contabilidad (`docs/dueno/informes/revision-2026-10-25/README.md`, con
   `revision-nomina.sql` y `sondas-b115/`).

**Figuras y tablas.** Figura: pirámide de pruebas invertida (una figura
simple, `svg-propio/gen.js` o mermaid); figura: pipeline CI/CD (local Docker
→ PR → `check` → `schema`/`ci:local` → respaldo → migración → Vercel → humo),
nueva, en `bonito.mjs` o mermaid; capturas de Actions y de un registro
`ci:local`; gráfico de defectos por iteración y severidad (barras apiladas).
Tablas: trazabilidad (la grande, puede ir resumida aquí y completa en anexo),
casos CP, resultados por iteración, qué corre en cada etapa del pipeline.

**Extensión.** 10 a 14 páginas (la tabla completa de trazabilidad va al
anexo). **Riesgo.** «231/231» o «12/12 pasos»: se cita la cifra del registro
con fecha (los pasos son 11/11; 12/12 solo con `--con-vigilante`). «Cobertura
del N %» sin fecha ni alcance: es cobertura de `lib/` (65,8 % de sentencias
el 25-oct) y la lógica crítica vive en SQL, cubierta por `verify:schema` y las
suites. Las cifras de unitarias cambian según el método (`it(`, `vitest list`,
`vitest run`): se dice cuál se usó.

### 2.6 Sección 7.4 · Resultados y discusión (6 a 8 páginas)

**Para qué.** Qué se logró, qué se encontró y qué significa, con métricas de
calidad del software. **Enfoque (Q-B12.2):** validación técnica completa +
aceptación del dueño (+ SUS cuando exista); validación operativa con ventas
reales **pendiente** mientras no la haya, y se dice.

**Qué se escribe.**

- Qué se logró, RF por RF: lo que hoy hace el sistema frente al proceso
  actual del capítulo 1 (la factura al cobrar frente a los lunes de carga;
  el stock por receta frente al «al ojo»; el libro diario automático frente
  a los papeles para el contador). Con su estado honesto: en producción, en
  local o esperando a un tercero.
- Métricas del modelo de calidad: la tabla de 40 subcaracterísticas de
  `docs/44` **re-medida el día de la entrega** (`node scripts/medir-calidad.mjs
  --db`, `npm run test:coverage`, `rendimiento.spec.ts`,
  `scripts/medir-lighthouse.mjs`, `scripts/carga/create-order.mjs`), con su
  estado ✅/🟡/⬜ y «dónde se mide» (repositorio, base local, build local,
  producción, el dueño). Las ⬜ se dicen tal cual (disponibilidad sin monitor;
  SUS si no se hizo).
- Antes y después, solo donde hay dos mediciones honestas: Lighthouse de la
  portada 44 (inicio) → 75 (producción, antes del 22-oct) → el valor del día
  de la entrega (en local 83 el 25-oct; **local y producción no se comparan
  entre sí**); JavaScript inicial por página contra su tope; `verify:schema`
  57 → 2 372; pruebas por nivel por iteración; fallas abiertas por
  prioridad (hoy P1 = 0).
- Rendimiento y carga: 20 pedidos contra 10 unidades en 1,15 s; la factura
  autorizada en el ambiente de pruebas en 4 s; p95 de `create_order` de a uno
  y 100 a la vez (solo sobre base nueva, en la `ci:local` final).
- Aceptación del dueño: las revisiones en local del 21, 22 y 23-oct y lo que
  pidió (bitácora), formalizadas en actas (**la carpeta `docs/dueno/actas/`
  no existe todavía**: hay que crearla con la retroactiva del 22-oct y la de
  la revisión final). El SUS con el dueño y 2 o 3 personas del personal
  (B10.1), con su fecha y su puntaje, si se hace antes de la entrega.
- Hallazgos y qué significan: patrones de los defectos (dónde se concentran:
  dinero y estados; quién los encontró: revisiones adversarias y pruebas,
  más que el dueño), fortalezas (reglas en la base, trazabilidad) y
  debilidades (dependencia de una persona y un proveedor; sin operación real;
  Firefox fuera; disponibilidad sin medir).

**Figuras y tablas.** Tabla de 40 filas (puede ir en anexo y aquí un resumen
por característica); gráfico antes/después del JS inicial y de Lighthouse;
tabla de fallas por gravedad y estado; tabla «RF → qué cambió para el
restaurante → estado». Capturas del sistema con datos de demostración y tema
claro (`scripts/capturas-manual.mjs` ya genera las 17 de
`docs/dueno/manual/capturas/`).

**Extensión.** 6 a 8 páginas. **Riesgo.** Resultados de negocio (ventas,
horas ahorradas) que no se midieron: se escriben como lo que el sistema
**hace posible**, y la validación operativa queda declarada pendiente.
Mezclar Lighthouse local con el de producción. Decir «pruebas con usuarios»
cuando fue aceptación del dueño.

### 2.7 Sección 7.5 · Implicaciones éticas (2 a 3 páginas)

**Qué se escribe.**

- El uso de IA en el desarrollo y en la redacción de esta tesis: qué hizo la
  IA y qué decidió el autor, cómo se revisó, límites conocidos. Fuente:
  `AI-USAGE.md` (ya dice que los documentos de la tesis y los scripts de
  diagramas también se hicieron con IA). Trailers `Co-Authored-By` como
  evidencia verificable.
- El doble rol del autor (desarrollador y parte del negocio que acepta el
  producto): por qué la «aceptación del dueño» no basta como validación y
  qué lo compensa (revisiones independientes, SUS del personal, revisión del
  contador pendiente). Cómo se nombra tu relación con el restaurante lo
  decides tú (pregunta 10).
- Datos personales: clientes (alergias, direcciones, teléfonos) y personal
  (datos sensibles de RRHH): minimización, consentimiento versionado,
  conservación, derechos, EIPD (`docs/31`, `docs/47` en borrador), k ≥ 3,
  cifrado de la cédula propuesto (D47, DR40, pendiente).
- Seguridad alimentaria y alcohol como «advertencia de peligro» (25010
  protección): aviso de alérgenos con confirmación expresa; bebidas solo a
  mayores de 18.
- IA dentro del producto: propone, una persona decide; imágenes con etiqueta
  «Hecho con IA» y el plato real sin cambiar; topes de gasto que hace cumplir
  la base.
- Lo legal que no es asesoría: los borradores de política y términos los
  revisa un abogado antes de operar; la nómina y la contabilidad las revisa
  el contador. Se dice qué está pendiente.

**Riesgo.** Reproducir datos personales (RUC, cédulas, cuentas, nombres de
terceros): ninguno en texto, figuras ni anexos. Afirmar «cumple la LOPDP»:
se dice qué medidas se implementaron y qué falta (política v2 publicada).

### 2.8 Capítulos 8 y 9 · Conclusiones, recomendaciones y trabajo futuro (3 a 4 páginas)

- Conclusiones: una por objetivo (el general y los cinco específicos del
  capítulo 3), cada una con la evidencia que la sostiene y lo que no se
  alcanzó dentro del semestre (SRI real, PayPhone, operación real, panel en
  7 idiomas). Después, dos o tres lecciones de ingeniería que salieron del
  proyecto (la seguridad en la base; probar con quien tiene menos permisos,
  lección 1 de `docs/41` §Lecciones; medir en vez de copiar cifras).
- Recomendaciones para el restaurante (orden de encendido: textos legales →
  SRI real → tarjeta; cargar recetas; monitor; plan de pago de Vercel y
  Supabase antes de vender) y para quien siga el código.
- Trabajo futuro, desde lo ya diseñado: multi-tenant real (H37/H38, F-128,
  `docs/13`, `docs/34`), video con IA por API, modelos 3D de toda la carta,
  integración con aplicaciones de reparto, impresora de comandas, modo sin
  conexión, Firefox, monitor de disponibilidad, SUS con más personas, auditoría
  externa del SGSI.

### 2.9 Capítulo 10 · Referencias (≥ 10, APA 7)

Hoy hay 9 en el anteproyecto. Candidatas ya redactadas y marcadas con su
estado de verificación en `tesis/normas-split/plan-referencias_apa.md` (59
entradas; muchas dicen `[SIN VERIFICAR]`). Regla: entran solo las que se
citan en el texto y están verificadas. Mínimo propuesto (14): las 9 del
anteproyecto + ISO/IEC/IEEE 29119-1/-2/-3/-4, ISO/IEC 27001:2022, OWASP ASVS
5.0, W3C WCAG 2.2, PostgreSQL (row security), Anderson (Kanban, si se nombra),
SPDP (guía de EIPD), Reglamento de la LOPDP (Decreto 904). Los documentos
internos del repositorio **no** van como referencias: van como anexos
(pregunta 18). Ordenar alfabéticamente; citas en el texto con la forma larga
la primera vez (`[SRI]`, `[ISO]`).

### 2.10 Capítulo 11 · Anexos (propuesta; tú eliges, pregunta 15)

| Anexo | Contenido | Fuente |
| --- | --- | --- |
| 1 | Matriz de trazabilidad completa (RF/RNF → N/R → código → prueba → CP → estado con fecha) | `docs/23`, `docs/45`, `docs/43` §9 |
| 2 | Casos de prueba CP-01…CP-34 completos | `docs/43` §9 |
| 3 | Registro de fallas (resumen por id, gravedad, estado; sin reproducir detalles con datos) | `docs/41` |
| 4 | Informes de corridas `ci:local` (3 o 4 representativas) e informe de iteración B9 | `docs/historial/pruebas/` |
| 5 | Modelo de calidad: las 40 subcaracterísticas con valor y fecha | `docs/44` |
| 6 | Glosario y actores | `docs/45` §Actores y §Glosario |
| 7 | Manual del dueño (índice y 3 o 4 páginas de muestra) | `docs/dueno/manual/` |
| 8 | Actas de aceptación del dueño y cuestionario SUS con resultados | `docs/dueno/actas/` (por crear) |
| 9 | Fórmulas de finanzas y el caso resuelto a mano | `docs/38` (está pensado «para el anexo de la tesis») |
| 10 | Decisiones de arquitectura (lista D1…D47 con una línea cada una) | `docs/09` |
| 11 | Declaración de uso de IA | `AI-USAGE.md` |
| 12 | EIPD (resumen) y lo legal pendiente | `docs/31`, `docs/47` |

Sin RUC, cédulas, cuentas, correos personales ni referencia del proyecto de
Supabase en ningún anexo ni figura.

## 3. Mapa de evidencia: afirmación → archivo → comando el día de la entrega

Valores de referencia: `docs/44` (25-oct) y lo medido hoy al planificar
(27-oct). **Ninguno se copia al documento: se vuelve a medir.** Antes de
medir con `--db`, levantar el Supabase local (`npx supabase start`); la carga
de 100 pedidos y `verify:schema` solo sobre una base nueva (F-106; respaldo
→ `db reset` → correr → restaurar, `docs/08`).

| Afirmación | Evidencia (archivo) | Comando el día de la entrega | Referencia |
| --- | --- | --- | --- |
| Tablas con RLS, policies, funciones definer sin `search_path`, lista blanca, disparadores | `docs/44` §Mediciones | `node scripts/medir-calidad.mjs --db --salida <archivo>` | 150/150; 165; 687/0; 719; 147 (25-oct) |
| Privilegios de la API = lista blanca | `scripts/funciones-publicas.json` | `npm run verify:privileges` | igual al catálogo (25-oct) |
| Verificaciones del esquema | `scripts/verificar-esquema.mjs` | `npm run verify:schema` (base nueva) | 2 372/2 372 (22-oct) |
| Suites SQL | `scripts/sql/suite.json` | `npm run ci:local -- --solo sql` | 56 suites (25-oct) |
| Pruebas unitarias y cobertura de `lib/` | `vitest.config.ts` (umbral) | `npx vitest list \| wc -l`; `npm run test:coverage` | 1 335; 65,8 % sentencias (25-oct) |
| Pruebas e2e por navegador | `tests/e2e/` (71 archivos) | `npx playwright test --list` | 370 (262 Chromium + 108 WebKit) (25-oct) |
| JavaScript inicial por página | `tests/e2e/rendimiento.spec.ts` | `npx playwright test tests/e2e/rendimiento.spec.ts` sobre el build | portada 246, `/pedido` 254, Órdenes 262, Finanzas 247 kB (23-oct) |
| Lighthouse (local) | `docs/historial/pruebas/lighthouse-local-2026-10-25.json` | `node scripts/medir-lighthouse.mjs` | 83/84/72 rendimiento; 100 a11y/SEO (25-oct, laptop) |
| Lighthouse (producción) | — | Solo con tu permiso, el mismo día | 75 / 91–92 (antes del 22-oct) |
| Accesibilidad WCAG 2.2 AA | `tests/e2e/accesibilidad.spec.ts` | `npx playwright test tests/e2e/accesibilidad.spec.ts` | 0 violaciones, 18 pantallas × 2 temas (25-oct) |
| Concurrencia de stock | `verify:schema` §6 | incluido en `verify:schema` | 20 vs 10 en 1,15 s |
| Carga (p95 de a uno; 100 a la vez) | `scripts/carga/create-order.mjs` | paso `carga` de `ci:local` (base nueva) | 52 ms en pequeño (25-oct); la de 100 falta |
| Idiomas y claves | `messages/`, `scripts/verificar-i18n.mjs` | `npm run i18n:check`; `medir-calidad` | 7 idiomas, 5 971 textos (25-oct) |
| Migraciones | `supabase/migrations/` | `ls supabase/migrations/*.sql \| wc -l` | **182** hoy (`docs/44` decía 139 el 25-oct: corregir ahí) |
| Edge Functions | `supabase/functions/` | `ls supabase/functions \| grep -vc _shared` | 20 |
| Commits, días, IA declarada | `git` | `git rev-list --count HEAD`; `git log --format=%ad --date=short \| sort \| uniq -c`; `medir-calidad` | 577; 20 días; 436/520 con IA (25-oct) |
| PR fusionados | GitHub | `git log main --merges --oneline \| wc -l` (74 hoy) y `gh pr list --state merged --limit 300` (con red) | anteproyecto: 125 (revisar el método) |
| Decisiones de arquitectura | `docs/09` | `medir-calidad` (cuenta `## D`) | 47 |
| Fallas por gravedad y estado | `docs/41` | `medir-calidad`; `grep -o '^\| F-[0-9]*[a-z]*' docs/41-registro-de-fallas.md \| sort -u \| wc -l` | 225 ids únicos hoy (F-01…F-223 con letras) |
| Estados viejos en la matriz | `docs/23` | `grep -c "en la rama" docs/23-matriz-de-trazabilidad.md` | **35 hoy; debe ser 0** |
| Archivos de más de 300 líneas, `any` | ESLint, `medir-calidad` | `npm run check`; `medir-calidad` | 0 |
| Registro de corridas por iteración | `docs/historial/pruebas/*.md` | `npm run ci:local -- --guardar` | 25 registros (15 a 22-oct) + `informe-b9.md` |
| Factura autorizada por el SRI (pruebas) | `docs/22`, bitácora 20-oct | no se repite contra el SRI sin tu permiso | AUTORIZADA en 4 s (20-oct, ambiente de pruebas) |
| Disponibilidad | — | monitor externo sobre `/api/health` (Q-B4.2) | **sin medir** |
| SUS y aceptación | `docs/dueno/actas/` (por crear) | cuestionario de 10 preguntas con el dueño y 2 o 3 del personal | **sin hacer** |

Propuesta para no equivocar una cifra: `medir-calidad.mjs --salida` deja un
archivo con todas; el texto final usa marcadores (`{{cifra:tablas_rls}}`) que
un paso del ensamblado reemplaza desde ese archivo. Así cada número del
documento tiene una sola fuente y una sola fecha.

## 4. El marco honesto: qué se puede decir y qué no

### 4.1 Dónde está cada cosa

| En producción (desde el 21-oct, más el parche del 27) | Terminado en local, sin publicar (rama `fase/b9-cierre`) | No hecho o parcial |
| --- | --- | --- |
| Web pública en 7 idiomas; pedido en 4 modalidades (flujo anterior al guiado); seguimiento; panel en es/en; caja por turnos; facturación al cobrar contra el **ambiente de pruebas** del SRI; cancelar, anular, devolver en dos pasos, corregir, cortesía; inventario y recetas; contabilidad automática; RRHH y nómina; activos; marketing con IA con topes; visor 3D (Oveja Negra); PayPhone construido y **apagado**; 11 módulos con interruptor; respaldo nocturno; CSP, MFA, RLS | Pedido guiado, reservas por cuentas con anticipo, «Nueva orden» guiada; RRHH anonimiza; avisos push (apagados); evidencia (`ci:local --guardar`, `/api/health`, `medir-calidad`); sembrador por módulo; pulido B6; traducción en el servidor (motor gratuito; la IA espera tu clave); IA de marketing con historial, edición, prompts, imágenes con Gemini y Configuración → IA; deuda y auditoría final (F-136…F-186); manual del dueño (16 páginas) e importador de recetas; herramienta de limpieza; anticipos en los libros (B11.5); revisión a detalle de nómina, finanzas y contabilidad | SRI en producción (firma y contador); tarjeta en línea encendida (llaves y abogado); política y términos v2 publicados (abogado); panel en los otros 5 idiomas (B7.7, tu clave); multi-tenant real (plantilla `docs/34`; F-128); video con IA (solo «copiar prompt»); modelos 3D de toda la carta y recetas reales (tú); SUS y actas; monitor de disponibilidad; cifrado de la cédula (D47/DR40); F-200…F-205 y F-215 (contador/abogado); limpieza final de producción (F-18, F-20, F-22); `ci:local` final sobre base nueva; corrida de 100 pedidos; operación real con ventas |

### 4.2 Lo que no se dice y cómo se dice (de §8.4 del plan de cierre, más lo visto hoy)

| No decir | Decir |
| --- | --- |
| «Cumple / certificado en ISO 25010 / 29119 / 27001», «se diseñó según la norma desde el inicio» | «Los RNF se especificaron y se miden conforme al modelo de ISO/IEC 25010:2023, adoptado como marco de referencia en la fase de documentación; las prácticas existían antes de nombrarlo» (igual para 29119 y 27001: «alineado», nunca «certificado») |
| «Scrum», «sprints» | «Iterativo e incremental con prácticas ágiles (Kanban); iteraciones de uno a tres días» |
| «Facturación electrónica en producción» | «Ambiente de pruebas del SRI, con una entidad de pruebas; la emisión real espera la firma del restaurante y la confirmación del contador» |
| «146/146 (o 150/150) tablas con RLS en producción» | «En la base local, que nace de las mismas migraciones; en producción se verifican los privilegios de las funciones» |
| «La CI de GitHub validó los despliegues de octubre» | «`npm run ci:local` en la laptop con su registro, más humos de solo lectura en producción; GitHub Actions sin minutos desde el 13-oct» |
| «231/231 e2e», «12/12 pasos», «1 165 unitarias» como cifra fija | La cifra del registro del día, con fecha y método (`vitest list` / `vitest run` dan números distintos) |
| «Cobertura del N %» | «Cobertura de `lib/` de N % de sentencias el día X, con umbral que hace fallar `check`; la lógica crítica vive en SQL y la cubren `verify:schema` y las suites» |
| «Disponibilidad del 99,9 %» | El porcentaje del monitor desde su alta, con fecha; si no hay monitor, «sin medir» |
| «Pruebas con usuarios» | «Aceptación del dueño (actas con fecha)» y «SUS con el dueño y N personas del personal» |
| «Compatible con todos los navegadores» | «Chromium completo y WebKit en tres escenarios; Firefox fuera por alcance» |
| «Plataforma multi-tenant», «se vende a otros restaurantes» | «La base admite varias sucursales de un negocio; otro restaurante es otra copia con la plantilla de `docs/34`; el multi-negocio queda como trabajo futuro (F-128)» |
| «Video con IA», «imágenes y video» como hecho | «Guion y prompt listos para copiar; imágenes con Gemini construidas y pendientes de la clave; el video por API queda fuera» |
| «7 idiomas» a secas | «7 idiomas en la web pública; el panel en español e inglés (los otros 5 esperan la corrida con IA)» |
| «125 pull requests» | El conteo re-medido con su método |
| «El dueño opera el sistema», resultados de negocio (ventas, horas ahorradas) | «Validación técnica completa y aceptación del dueño en local; validación operativa pendiente» y lo que el sistema **hace posible** |
| «La nómina y la contabilidad validadas por el contador», «EIPD aprobada», «política publicada» | «Revisadas por el autor y un revisor independiente con casos numéricos; las preguntas al contador y al abogado están abiertas (F-200…F-205, F-215); EIPD en borrador; política v2 en borrador» |
| «PR #128 a #130» como el pedido guiado | Son commits de la rama (`0da208a`/`1eb54d4`, `e32eec0`, `0c3537f`); el PR #128 real es el parche de seguridad del 27-oct |
| «Safety cumplida» | «Aplicabilidad parcial: alérgenos y alcohol como advertencias de peligro» |
| Lighthouse local comparado con producción | Cada medición con su entorno y fecha; no se comparan entre sí |
| «60 platos en 15 categorías» y «14 categorías» en el mismo documento | Una sola cifra, contada en la base el día de la entrega |

Además: sin RUC, cédulas, cuentas bancarias, nombres de terceros ni la
referencia del proyecto de Supabase en texto, figuras o anexos; la numeración
RF/RNF del anteproyecto manda; `AI-USAGE.md` ya declara que la tesis se
redactó con IA, y la tesis lo repite en 7.5.

## 5. La voz de Mateo: guía corta para el redactor

Base: el perfil medido en `tesis/resultados/estilo-de-mateo.md` (30 reglas,
hechas con `tesis/voz/medir_voz.py` sobre tus mensajes y tu texto formal
propio) y el texto del anteproyecto v2 FINAL, que ya está reescrito en esa
voz y es el **modelo a imitar** para los capítulos nuevos.

**Ritmo y persona.**

- Oraciones de 15 a 25 palabras; ninguna pasa de 35. Una idea por oración.
  Párrafos de 4 a 7 oraciones que empiezan por la situación concreta y
  terminan con un dato o una decisión.
- Impersonal con «se» o el sistema como sujeto para describir («la base
  rechaza», «se diseñó»). Primera persona singular, con moderación, donde el
  formato pide un juicio del estudiante («decidí», «no pude confirmar»):
  selección, limitaciones, ética, conclusiones. Nunca «el autor» ni
  «nosotros».
- El restaurante en tercera persona: el dueño, el personal, la cocina, la
  caja, el cliente, el contador.

**Cómo explica.** Del caso a la regla (la parrillada de pollo a 4,50 USD →
especiales con o sin mínimo; nueve mesas hoy → mesas por sucursal). Hoy
frente a mañana («por ahora un local; a futuro, sucursales»). Orden
cronológico con fechas reales de la bitácora. Las reglas del dueño primero
en sus palabras, entre comillas, y luego su traducción técnica: «nada se
borra» → se archiva o se cancela con motivo; «no se toca lo que tiene
comprobante» → nota de crédito; «ya se usa» → lo que la cocina empezó no se
devuelve en automático; «quién, qué cosa» → bitácora con usuario y hora.
Dice lo que no se logró con naturalidad («quedó para después», «espera la
respuesta del contador»).

**Léxico.** El del restaurante: el local, la Matriz, la carta, el plato,
cobrar, el comprobante, el datáfono, el motorizado, el domicilio, para
llevar, el insumo, la receta, la merma, la cortesía, el turno de caja, el
SRI, consumidor final. Giros suyos que pasan: «a futuro», «por ahora», «hay
que», «de ahí que», «a limpio», «pulir», «de punta a punta», «cargar»
(datos), «que no se pierda», «encender y apagar un módulo». Conectores:
«Por eso», «Es decir», «En cambio», «A partir de ahí», «Por ejemplo» (muchas
veces, siempre con un caso del restaurante). Fuera: aja, chuta, capaz, de
una, okey, dale, súper, «y así», «y demás».

**Para que no parezca IA.** Sin tríadas de adjetivos; sin «robusto»,
«escalable», «innovador», «sólido» salvo con el número al lado; sin «En el
presente documento», «Cabe destacar», «Es importante mencionar», «Hoy en
día», «Asimismo»; sin gerundios de cierre («permitiendo así…»); sin cierres
grandilocuentes; sin rayas largas como paréntesis; viñetas solo donde el
formato las pide; un «pero» o «sin embargo» por párrafo como máximo; no
empezar dos párrafos seguidos con «El sistema».

**Ejemplos (bien / mal).**

| Mal (suena a IA) | Bien (suena a Mateo) |
| --- | --- |
| «Se implementó una arquitectura robusta, escalable y segura que garantiza la integridad de los datos.» | «Nada que afecte dinero, inventario, estados o permisos se decide en el navegador. La base valida, calcula y registra; la pantalla solo muestra el resultado.» |
| «Cabe destacar que el sistema cumple con la norma ISO/IEC 25010.» | «Los ocho requerimientos no funcionales se nombran con la norma ISO/IEC 25010:2023 y cada uno tiene una métrica que se mide hoy.» |
| «Se realizaron exhaustivas pruebas que validaron exitosamente la solución.» | «La corrida del 22 de octubre dio 36 de 36 suites SQL, 2 372 de 2 372 verificaciones y 230 de 231 pruebas de punta a punta. La que falló fue Órdenes, con 266 kB de JavaScript inicial frente al tope de 265; se arregló sacando el enlace del comprobante a su propio módulo.» |
| «El proyecto representa un aporte significativo para la transformación digital del sector gastronómico.» | «La factura que se cargaba el lunes se emite al cobrar. Ese tiempo vuelve a la cocina y a la atención.» |
| «Asimismo, se garantiza la trazabilidad mediante mecanismos de auditoría avanzados.» | «Toda acción de dinero queda en la bitácora con quién, qué y cuándo. Una devolución la pide la caja y la autoriza el gerente: dos personas distintas.» |

**Control antes de cerrar cada capítulo.** Correr `python -I
tesis/voz/medir_voz.py` sobre el texto (largo medio de oración entre 15 y
22, máximo 35); buscar las muletillas prohibidas con `grep`; leer un párrafo
en voz alta y preguntarse si lo dirías así en la reunión con el tutor.

## 6. Preguntas que debes responder antes de escribir

La respuesta recomendada va en negrita; un «sí a todo» alcanza para empezar.
Las que bloquean la redacción llevan **[bloquea]**.

> **27-oct, 12:35.** Mientras respondes, se trabaja con las respuestas en
> negrita. Siguen abiertas y no frenan E1 a E6: las fechas (1), si habrá
> ventas reales (4), la fecha del SUS (5), las publicaciones (6) y los datos
> de las preguntas 10, 11, 12, 14, 15 y 17.

1. **[bloquea] DR1 · Fechas.** ¿Cuándo se entrega el documento final y cuándo
   es la defensa? Con eso se fija el **día de medición** (el día anterior a la
   entrega) y el congelamiento del código (dos semanas antes, como dice 4.2).
2. **[bloquea] Alcance declarado (Q-B12.1).** ¿La tesis declara el
   multi-negocio como trabajo futuro y la plantilla `docs/34` como lo que hay?
   **Sí (plantilla).**
3. **Numeración RF/RNF (Q-B4.3).** `docs/45` ya usa la del anteproyecto: 6 RF
   y 8 RNF. ¿Se mantiene? **Sí.**
4. **[bloquea] Enfoque de 7.4 (Q-B12.2).** ¿Validación técnica + aceptación
   del dueño + SUS, y la operación real declarada pendiente si no ocurre?
   **Sí.** ¿Habrá ventas reales antes de la entrega? Si crees que sí, di
   desde cuándo: cambia la sección de resultados.
5. **SUS y actas (B10.1).** ¿Cuándo haces la semana con el manual y el SUS
   con 2 o 3 personas del personal? **Antes del día de medición**; si no
   alcanza, 7.4 lo dice y la subcaracterística «aprendizaje» queda ⬜.
6. **Publicaciones.** ¿Cuáles de las publicaciones 1 a 5 saldrán antes de la
   entrega? Define qué se escribe «en producción» y qué «en local».
   **Al menos la 1 y la 2** antes del día de medición; depende de tus pruebas
   del SRI (Q-B3.3).
7. **Monitor de disponibilidad (Q-B4.2).** ¿Creas hoy la cuenta de un monitor
   gratuito sobre `/api/health`? **Sí**, para tener al menos dos semanas de
   datos; si no, «sin medir».
8. **Lighthouse en producción.** ¿Permiso para medir en producción (solo
   lectura) el día de medición? **Sí.**
9. **Corrida pesada en GitHub.** ¿Lanzamos `ci-completa` el 1-nov, cuando
   vuelvan los minutos, para la captura en verde? **Sí.**
10. **Organización y tu relación con el negocio.** El anteproyecto dice:
    negocio familiar de persona natural, un local en Carcelén con nueve
    mesas, misión y visión redactadas para este trabajo, organigrama
    dueño-gerente / cocina / caja y salón / motorizado / contador externo.
    ¿Se confirma todo? ¿«Carcelén» o «Carcelén Alto»? Y para 7.5: ¿cómo se
    nombra tu rol (parte de la familia propietaria y responsable del sistema,
    o desarrollador para el negocio)? **Confirmar lo del anteproyecto; en 7.5,
    «desarrollador y parte del negocio que acepta el producto», con lo que lo
    compensa.**
11. **Costos.** Para actualizar la tabla del capítulo 5: horas reales (hoy el
    `git log` da 20 días con commits), costo mensual de la suscripción de IA
    (si quieres citarlo), valor hora referencial para valorar el desarrollo.
    **Por sesiones y días con commits, con una tarifa referencial declarada;
    la suscripción como «suscripción mensual del estudiante» sin monto.**
12. **El tutor.** ¿Pidió algo más desde la reunión del 15-oct
    (`docs/dueno/negocio/reunion-tutor-2026-10-15.md`: código congelado en la
    semana 6, uso real en las semanas 7 y 8)? ¿Las imágenes y el video con IA
    van dentro o fuera de la tesis (la nota se contradice)? **Imágenes dentro
    como construidas y apagadas; video fuera.**
13. **Persona gramatical.** ¿Sigue la decisión del anteproyecto (impersonal
    + «decidí» en los juicios)? **Sí.**
14. **Declaración de IA.** ¿La tesis dice en 7.2 y 7.5 que el código y la
    redacción se hicieron con asistencia de IA revisada por ti? **Sí** (ya lo
    dice `AI-USAGE.md`; retirarlo sería incoherente). ¿La universidad tiene
    una política escrita sobre esto que haya que citar? Si la tienes, pásala.
15. **Anexos y tamaño.** ¿Hay tope de páginas para el documento final? ¿Qué
    anexos de la tabla de §2.10 quieres? **Todos salvo el manual completo
    (solo índice y muestra); cuerpo de 90 a 110 páginas más anexos.**
16. **Capturas («prototipo de alta fidelidad»).** ¿Las toma Claude en local con
    datos de demostración, tema claro, sin barra del navegador y sin ningún
    dato personal (`scripts/capturas-manual.mjs`)? **Sí.**
17. **Portada.** La plantilla trae el apellido del tutor con la tilde en una
    posición distinta a la de la carta de aceptación y la fecha
    «10-21-2026». ¿Cuál es la forma correcta y qué fecha va? **La de la
    carta de aceptación; la fecha de entrega, en el formato de la plantilla.**
18. **Referencias internas.** ¿Los documentos del repositorio van como anexos
    y no como referencias APA? **Sí.**
19. **Jenkins.** ¿Se menciona como evidencia complementaria de CI (materia de
    DevOps, builds #1 a #5 del 24-oct) o se deja fuera? **Una mención y una
    captura en 7.3, sin detalles de configuración.**
20. **Qué cambió desde el anteproyecto.** ¿Incluimos una tabla explícita
    «cifra del 22-oct → cifra del día de la entrega» (Anexo A de este plan)
    en el capítulo 5 o 7.2? **Sí**: el jurado va a comparar los dos
    documentos.

## 7. Plan de ejecución

Esfuerzos en días de trabajo de Claude (sesiones largas). Lo tuyo va aparte.
Total: **7 a 9 días**, con dos frentes en paralelo donde se indica. El plan
de cierre decía 5; el detalle de arriba justifica más.

| Paso | Qué | Entrada | Salida | Esfuerzo | En paralelo con |
| --- | --- | --- | --- | --- | --- |
| E0 | Tus respuestas a §6 | este plan | respuestas anotadas aquí mismo (§6, en negrita → tu respuesta) | 1 h (tú) | — |
| E1 | Saneamiento de cifras y documentos: `docs/23` sin «en la rama» (35 → 0), `docs/44` con las migraciones reales y el nombre correcto de la prueba (`tests/unit/trazabilidad.test.ts`, no `requisitos.test.ts`), la cifra única de categorías y platos, carpeta `docs/dueno/actas/` con la retroactiva del 22-oct | repo | commits de docs | ½ día | E2 |
| E2 | Figuras nuevas (B12.1): C4 L3 Postgres (`bonito.mjs`), ER núcleo + por módulo desde `information_schema` (mermaid, `render.mjs`), máquina de estados, 2 secuencias, pipeline CI/CD, casos de uso por módulo (`gen.js`), Gantt actualizado, commits por día; **`docs/46-arquitectura-c4.md`** y `docs/29` §2.1 regenerado | base local levantada; `docs/03`, `docs/22`, `docs/28`, `docs/29` | PNG legibles (≤ 907 × 1 247 px a 16 px, regla de `render.mjs`), `docs/46` | 1 a 1½ días | E1, E3 |
| E3 | Capítulo 6 y referencias verificadas (≥ 14) | `docs/22` §2, `docs/30`, `docs/investigacion/`, `normas-split/` | `tesis/final/06-estudios.md`, `referencias.md` | 1 día | E2 |
| E4 | 7.1 Diseño | E2, `docs/01`, `docs/02`, `docs/09`, `docs/29` | `07-1-diseno.md` | 1 día | E5 |
| E5 | 7.3 Pruebas (estrategia, trazabilidad, CP, resultados por iteración, CI/CD) | `docs/43`, `docs/45`, `docs/23`, `docs/41`, `docs/historial/` | `07-3-pruebas.md` + tabla completa para el anexo | 1 día | E4 |
| E6 | 7.2 Desarrollo (metodología, historias, iteraciones It-0…It-10, PR, tablero, qué cambió) | `docs/21`, bitácora, `CHANGELOG`, `git log` | `07-2-desarrollo.md` | ¾ día | — |
| E7 | 7.4 Resultados y 7.5 Ética (con cifras provisionales marcadas `{{cifra:…}}`) | `docs/44`, `AI-USAGE.md`, `docs/31`, `docs/47`, actas, SUS si existe | `07-4-resultados.md`, `07-5-etica.md` | 1 día | — |
| E8 | Capítulos 8 y 9; Resumen y Abstract (≤ 350 palabras, en pasado) | todo lo anterior | `08-09.md`, `resumen.md` | ½ día | E9 |
| E9 | Actualizar capítulos 1 a 5 (cifras, It-8…It-10, backlog, costos, exclusiones y limitaciones, casos de uso por módulo y capturas en 4.1, «#128–#130») sin tocar el texto del problema ni la matriz | `contenido-v2-final.md` | `01-05.md` | ½ día | E8 |
| E10 | Ensamblado: extender `armar.py` (títulos de los capítulos 6 a 11 y 7.x, rótulos con campo `SEQ`, índices `TOC \c`, saltos de página), `figuras.json` ampliado, `exportar.ps1` (Word en segundo plano: actualizar campos, PDF, una PNG por página), revisión página por página (límites: problema ≤ 3 p., organización ≤ 1 p., estudios 3 a 5 p., estrategia ≤ 1 p., resumen ≤ 350 palabras; marcas sueltas = 0; cada figura y tabla anunciada en el texto antes de aparecer) | todos los `.md` | `tesis-vN.docx` + PDF + `paginas-final/` | 1 día | — |
| E11 | Pasada de voz y de afirmaciones: `medir_voz.py`, `grep` de muletillas y de la lista de §4.2, lectura tuya de un capítulo al día; una revisión adversaria por otra sesión (Sonnet) contra §4 y la rúbrica | docx | lista de correcciones y segunda versión | 1 día (½ tú) | — |
| E12 | **Día de medición** (el anterior a la entrega): `medir-calidad.mjs --db --salida`, `test:coverage`, `rendimiento.spec.ts`, `medir-lighthouse.mjs`, Lighthouse en producción (con permiso), `ci:local --guardar` si hay base nueva; reemplazar los `{{cifra:…}}`; regenerar docx y PDF; releer 7.3 y 7.4 | repo al día | documento final con fecha | ½ día | — |

**Dónde vive el trabajo.** Los textos nuevos en el scratchpad,
`tesis/final/*.md`, unidos en `contenido-final.md` como se hizo con
`contenido-v2-final.md` (ver `tesis/ensamblar-v2.sh`); los documentos del
repositorio que la tesis cita (`docs/46`, `docs/23`, `docs/44`, actas) sí se
commitean porque son evidencia. El `.docx` final va al escritorio y a la raíz
del repo, ignorado por git, como la v2.

**El flujo del .docx (ya probado el 22-oct).**

1. `python -I armar.py "Formato Documento CapstoneFebrero2026.docx" salida.docx contenido-final.md figuras.json`: clona moldes de la plantilla (títulos por texto normalizado, tablas `[[TABLA: título]]`, figuras `[[FIGURA: clave | título]]`), inserta PNG con su relación y el `Default png`.
2. `python -I poner-resumen.py` para Resumen y Abstract.
3. `powershell -ExecutionPolicy Bypass -File exportar.ps1 <docx> <carpeta-png>`: Word por COM actualiza campos e índices, guarda, exporta PDF y una PNG por página, e imprime en qué página cae cada título y rótulo (para controlar los límites).
4. `python -I leer.py` extrae el texto y se cuentan marcas sueltas, rótulos y citas (`ensamblar-v2.sh` ya hace esos conteos).
5. Lo que **falta** en `armar.py`: campos `SEQ` en los rótulos y los dos índices (`TOC \h \z \c "Figura"` y `\c "Tabla"`) para que el índice muestre «Figura 1 Título … pág.»; detalle de cómo debe ir el rótulo (un solo párrafo con salto de línea manual) en `tesis/resultados/plantilla-word.md` §5. Guardar y editar la plantilla **solo con Word** (la universidad la guardó con WPS; los estilos tienen ids numéricos).

**Reglas de calendario.** Nunca `ci:local` y Word pesado el mismo día en la
laptop sin cerrar Opera y las apps de fondo; el día de medición no se
programa nada; cada paso termina con un aviso de tres líneas.

## 8. Riesgos y cómo se mitigan

| Riesgo | Qué pasaría | Mitigación |
| --- | --- | --- |
| Las cifras cambian a diario (hoy 182 migraciones; `docs/44` dice 139) | Un número distinto en cada capítulo; el jurado lo nota | Una sola fuente (`medir-calidad --salida`) y marcadores `{{cifra:…}}`; todo se re-mide el día de medición (E12); tabla «qué cambió desde el anteproyecto» |
| Afirmar más de lo hecho | Pierde credibilidad justo donde el proyecto es fuerte | Lista de §4.2 como checklist; `grep` de las frases prohibidas antes de ensamblar; revisión adversaria (E11) con la rúbrica en mano |
| Tus pruebas del SRI no terminan a tiempo | Sin `ci:local` final sobre base nueva: sin `verify:schema` fresco, sin carga de 100 ni Publicación 1 | 7.3 cita la última corrida sobre base nueva (22-oct) con fecha y explica por qué; las publicaciones se describen como «terminado en local» |
| Terceros (contador, abogado, firma) no responden | SRI real, PayPhone y política v2 fuera | Ya está previsto: se escriben como pendientes con su interruptor construido; conclusiones honestas |
| SUS y actas no se hacen | 7.4 sin aceptación formal | Actas retroactivas del 22 y 23-oct desde la bitácora (con tu firma de conformidad); SUS mínimo con el dueño y una persona; si no, ⬜ declarado |
| El documento se vuelve enorme (anteproyecto: 54 páginas) | Difícil de leer y de defender | Cuerpo de 90 a 110 páginas; lo largo (trazabilidad completa, 40 filas, CP, fallas) va a anexos; cada figura con su párrafo y nada más |
| Figuras ilegibles (ER de 150 tablas, C4 L3 con 700 funciones) | Pierden el sentido | Núcleo + por módulo; L3 por familias, no por función; regla de legibilidad de `render.mjs` (≤ 907 × 1 247 px a 16 px) y revisión de las PNG por página |
| La plantilla de Word se rompe (estilos de WPS, campos, png) | Índices vacíos, recuadros rojos | Solo Word para guardar; `exportar.ps1` actualiza campos; `Default png` en `[Content_Types]`; probar el ensamblado con dos capítulos antes de todo |
| Datos personales en figuras, capturas o anexos | Falta grave en una tesis que habla de LOPDP | Capturas solo con datos de demostración; `npm run scan:secrets`; `grep` de patrones de 10 y 13 dígitos y de correos en el texto final; sin referencia del proyecto de Supabase |
| El texto suena a IA | El jurado desconfía; incoherente con tu voz del anteproyecto | Guía de §5; `medir_voz.py`; tú lees un capítulo al día y marcas lo que no dirías; se reescribe |
| Referencias sin verificar | Observación del jurado por APA | Solo entran las verificadas (`plan-referencias_apa.md` marca cuáles); verificar las que falten con la fuente oficial, no con blogs |
| GitHub Actions sigue sin minutos | Sin captura de CI en verde reciente | Captura de las corridas del 13-oct (ids en `evidencia-proyecto.md`) + registros de `ci:local` + Jenkins como complemento; la de 1-nov si hay minutos |
| Memoria de la laptop (Word + Chromium + Docker) | Corridas que se cortan (F-44, lección) | Cerrar Opera y apps de fondo antes de `ci:local` y del ensamblado; nunca dos pesadas el mismo día |
| El tutor espera «uso real en las semanas 7 y 8» | Expectativa no cumplida | Pregunta 12: hablar con él antes de escribir 7.4; si no habrá uso real, el enfoque declarado (Q-B12.2) lo cubre |
| Incoherencias con el anteproyecto (15 vs 14 categorías; «#128–#130»; 18 vs 20 Edge Functions) | El jurado compara los dos documentos | E9 corrige; Anexo A lista cada cambio con su porqué |

## Anexo A · Cifras del anteproyecto (22-oct) que ya cambiaron

Para actualizar los capítulos 1 a 5 y para la tabla «qué cambió». Los valores
de la columna derecha son del 25 o del 27-oct y **se vuelven a medir el día de
la entrega**.

| Dónde aparece | Anteproyecto (22-oct) | Hoy (25/27-oct) |
| --- | --- | --- |
| RNF-01, 2.2 | 146 tablas con RLS, 150 policies; 727 funciones, 647 definer | 150/150, 165 policies; 687 definer, 0 sin `search_path`; lista blanca 719 |
| RNF-02, RNF-06, 2.2, 5 | 110 migraciones | 182 archivos en `supabase/migrations/` (en producción solo hasta `20261016170000`) |
| 2.2.1, C4 L2 | 18 Edge Functions | 20 |
| RNF-03 | Órdenes 264 kB, `/pedido` 256 kB; Lighthouse 75 / 91–92 (producción) | Órdenes 262, `/pedido` 254 (23-oct); Lighthouse local 83/84/72 y 100 en a11y y SEO (25-oct) |
| RNF-04 | WCAG 2.1 AA, 14 pantallas; 360 a 1 440 px | WCAG 2.2 AA, 18 pantallas, dos temas; 320 a 1 440 px; también WebKit |
| RNF-05 | 5 388 claves | 5 971 textos en español; traducción en el servidor construida |
| RNF-06, 2.2, 5 | 1 165 unitarias en 127 archivos; 234 e2e en 66 archivos; 37 suites SQL; 45 decisiones; 75 fallas | 1 335 unitarias (158 archivos); 370 e2e en 71 archivos (262 Chromium + 108 WebKit); 56 suites; 47 decisiones; 225 ids de fallas (F-01…F-223), 0 P1 abiertas |
| 5 | 443 commits, 125 PR, 16 días con commits | 577 commits (155 sin publicar), 20 días con commits; PR: re-contar con método |
| 5, tabla de iteraciones | It-7 «#128 a #130 apilados» | Son commits de la rama; PR #128 = parche de seguridad del 27-oct; It-8 a It-10 nuevas |
| 4.1, 4.2 | «generación de video» excluida; panel es/en | Igual, más: imágenes con IA construidas (pendiente la clave); multi-negocio como trabajo futuro; SUS pendiente |
| RF-01 vs 2.2.1 | «60 platos en 15 categorías» y «14 categorías» | Una sola cifra, contada en la base. En la base local, el 27-oct: 63 platos activos en 15 categorías, una de ellas «especiales_reserva» con 1 plato (`select count(*), count(distinct category) from menu_items where is_active and archived_at is null`). En producción se cuenta el día de medición |
| 5, costos | Vercel 20, Supabase 25, IA 6 USD/mes tope | Igual; añadir Gemini (tope aparte, Q-B8.2) y las horas reales |
| Backlog, estados | «En producción» para casi todo | Distinguir: producción (hasta #127 + #128) / local sin publicar / pendiente de terceros |

## Anexo B · Herramientas y archivos que ya existen (rutas)

Carpeta de trabajo de la tesis (no está en el repo):
`WORK SPACE\OjoDelAmo\herramientas-claude\tesis\`. En este plan, `tesis/…`
se refiere a esa carpeta. Se copió el 27-oct a las 12:35 desde el scratchpad
de la sesión (`C:\Users\mateo\AppData\Local\Temp\claude\C--Users-mateo-WORK-SPACE-OjoDelAmo-Ojo-Del-Amo\25efdbcb-21cb-43f0-8933-24c22f0736a9\scratchpad\tesis\`),
que es temporal; desde entonces se trabaja solo en la copia.

| Qué | Dónde | Para qué sirve |
| --- | --- | --- |
| Formato extraído | `tesis/formato.txt` | Las instrucciones de cada sección |
| Rúbrica de la primera presentación | `tesis/rubrica.txt` (y el `.xlsx` en la raíz del repo) | Criterios del jurado para los capítulos 1 y 2 |
| Texto entregado | `tesis/contenido-v2-final.md`; `tesis/anteproyecto-final.docx`, `.pdf`, `.txt`; páginas en `tesis/paginas-final/` | Base de los capítulos 1 a 5 y modelo de voz |
| Ensamblado | `tesis/armar.py`, `poner-resumen.py`, `leer.py`, `exportar.ps1`, `ensamblar-v2.sh`, `figuras.json`, `limpiar-final.py`, `arreglar-costos.py` | El flujo .md → .docx → PDF |
| Análisis de la plantilla | `tesis/resultados/plantilla-word.md`, `tesis/plantilla/` | Estilos, campos, rótulos, índices |
| Voz | `tesis/resultados/estilo-de-mateo.md`, `tesis/voz/medir_voz.py`, `tesis/voz/lexico-mateo.json`, `tesis/voz/muestras/` | Guía y medición del estilo |
| Diagramas C4 «bonitos» | `tesis/diagramas/bonito/bonito.mjs` + `c4-contexto.json`, `c4-contenedores-a.json`, `c4-contenedores-b.json` | L1, L2 y, nuevo, L3 y pipeline |
| Mermaid | `tesis/diagramas/mermaid/render.mjs`, `resumen.mjs`, `fuentes/*.mmd` (C4, BPMN, ER `c-er-diagrama.mmd`, `c3a-er-ventas-reservas.mmd`, `c3b-er-caja-contabilidad.mmd`, clases `e-clases.mmd`, Gantt `h-gantt-real.mmd`, procesos actuales `j1`, `j2`), salidas en `salida-tesis/` | ER, estados, secuencias, Gantt |
| SVG propio | `tesis/diagramas/svg-propio/gen.js` | Casos de uso, Ishikawa, organigrama (datos al final del archivo) |
| BPMN y PlantUML | `tesis/diagramas/bpmn/`, `tesis/diagramas/plantuml/src/*.puml` | Alternativas si hacen falta |
| Normas y referencias | `tesis/normas-split/` (`c25010-*`, `c29119-*`, `otras-*`, `plan-referencias_apa.md`, `plan-piezas_para_la_tesis.md`) | Capítulo 6 y referencias |
| Evidencia medida el 22-oct | `tesis/resultados/evidencia-proyecto.md` (ids de las corridas de Actions del 13-oct) | Comparación y capturas de CI |
| Resumen prospectivo | `tesis/resumen-abstract.md` | Punto de partida del Resumen final |
| En el repo | `scripts/medir-calidad.mjs`, `scripts/medir-lighthouse.mjs`, `scripts/carga/create-order.mjs`, `scripts/capturas-manual.mjs`, `scripts/ci-local.mjs`, `docs/historial/`, `docs/43`, `docs/44`, `docs/45`, `docs/23`, `docs/41`, `AI-USAGE.md`, `.github/workflows/ci.yml` | Las mediciones y la evidencia |
