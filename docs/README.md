# Documentación interna — El Ojo del Amo

Esta carpeta existe para que cualquiera que retome el proyecto (incluido yo
en una sesión futura, sin memoria de lo anterior) entienda **cómo funciona,
por qué está hecho así, y qué no se debe romper** sin leer todo el código
(al 4-nov, unas 116 000 líneas de TypeScript en la app, sin los tipos
generados de la base, y unas 135 000 de SQL en las migraciones; cómo se
cuentan, en «Estado del proyecto en una línea»).

## Cómo usar esta carpeta

**Antes de tocar código**, lee el documento del módulo que vas a modificar.
Cada uno termina con una sección **"Invariantes"**: reglas que el sistema
asume ciertas. Romper una invariante no da error de compilación — da pérdida
de plata, datos inconsistentes o un agujero de seguridad.

| Documento | Cuándo leerlo |
| --- | --- |
| [00 · Estándares de desarrollo](00-estandares-de-desarrollo.md) | **Antes de escribir código.** Las reglas del proyecto y su estado real |
| [01 · Arquitectura](01-arquitectura.md) | Primera vez que tocas el proyecto |
| [02 · Base de datos](02-base-de-datos.md) | Antes de cualquier cambio de esquema, RLS o consulta |
| [03 · Pedidos](03-pedidos.md) | **El módulo crítico.** Antes de tocar checkout, precios o estados |
| [04 · Inventario y recetas](04-inventario-recetas.md) | Stock, recetas, objetivos de producción |
| [05 · Finanzas](05-finanzas.md) | Contabilidad, metas, proyecciones, cualquier cálculo de plata |
| [06 · Auth y roles](06-auth-y-roles.md) | Login, perfiles, proteger rutas |
| [07 · Frontend](07-frontend.md) | Componentes, tema claro/oscuro, estilos |
| [08 · Entorno y despliegue](08-entorno-y-despliegue.md) | Variables, Supabase, correr local, Vercel |
| [09 · Decisiones](09-decisiones.md) | **Antes de "mejorar" algo raro.** Puede que ya se haya decidido así a propósito |
| [10 · Estado y pendientes](10-estado-y-pendientes.md) | Al empezar una sesión: qué está hecho y qué falta |
| [Historial de `docs/10`](historial/10-estado-hasta-2026-10-20.md) | El detalle de cada fila terminada hasta el 20-oct-2026 (qué se hizo, su revisión y su «Antes de publicar») |
| [Historial de `docs/10`, del 20 al 27-oct](historial/10-estado-hasta-2026-10-27.md) | Lo publicado el 20 y el 21-oct (los PR #93 a #127) y en el PR #129 (27-oct), tal como lo decía `docs/10` hasta el 4-nov |
| [La rama sin publicar, frente por frente](historial/10-integracion-2026-10-29-por-frente.md) | Cada integración y cada frente de `integracion/2026-10-29` (sin publicar): decisiones, fallas, migraciones y su ensayo con rollback; el resumen por lote está en `docs/10` |
| [11 · Auditoría capstone 2026-10](11-auditoria-capstone-2026-10.md) | Hallazgos verificados por dimensión, fortalezas y métricas (insumo del plan) |
| [12 · Plan de remediación](12-plan-de-remediacion.md) | **Qué se corrige, en qué orden y cuándo está hecho.** Fases 1, 2, 2b, 3 y 4 ejecutadas |
| [13 · Visión de plataforma](13-vision-plataforma.md) | **Hacia dónde va el proyecto.** Multi-tenant, mapa de módulos nuevos, orden de construcción y riesgos |
| [14 · Módulo 3D y personalización](14-modulo-3d-personalizacion.md) | Plato en 3D por capas, componentes, alérgenos por componente y modificadores en `create_order` |
| [15 · Módulo geoanalítica](15-modulo-geoanalitica.md) | Mapa de domicilios por zona, tarifa de envío y privacidad de la ubicación |
| [16 · Módulo inteligencia de marketing](16-modulo-inteligencia-marketing.md) | Competencia por APIs oficiales, propuestas de contenido con IA, recomendación de compras |
| [17 · Módulo finanzas avanzadas](17-modulo-finanzas-avanzadas.md) | Movimientos de inventario con costo, estado de resultados, flujo de caja, proyección |
| [18 · Presentación para el tutor](18-presentacion-tutor.md) | **Resumen completo del capstone** para revisión: objetivos, módulos, evaluación, ética, cronograma |
| [19 · Propuesta de módulos para el tutor](19-propuesta-modulos-tutor.md) | **Documento entregable** que consolida 13–18 en un solo texto (fuente del PDF/HTML que se entrega al tutor) |
| [20 · Internacionalización](20-internacionalizacion.md) | Español e inglés primero, más idiomas después; botón "Idioma / Language" estándar; **Fase 2b ejecutada** (diseño, decisiones y estado) |
| [21 · Hoja de ruta](21-hoja-de-ruta.md) | **Qué sigue, en qué orden y por qué.** Aprobada el 2026-10-09. Fases H01–H40 (SEO, idioma, Configuración, Marketing sin IA, mapas, envíos asistidos, SRI, 3D, calidad, multi-tenant y tesis) y G01–G15 (Gerencia, RRHH, nómina, declaraciones, vigilancia normativa y activos fijos). Bloques 1 y 2 publicados |
| [22 · Facturación electrónica](22-facturacion-electronica.md) | Norma del SRI verificada con fuentes, flujo técnico, Configuración → Facturación (firma en Vault), plan de H25–H27, 16 preguntas para el contador y trámites del dueño |
| [23 · Matriz de trazabilidad](23-matriz-de-trazabilidad.md) | Cada requisito con el código que lo cumple y la prueba que lo vigila; la completa cada fase |
| [24 · SEO](24-seo.md) | Informe de H02 (sitemap, robots, metadata, JSON-LD) y pasos en Search Console; cómo no romper el SEO |
| [25 · Gerencia, RRHH y activos](25-gerencia-rrhh-activos.md) | **Pedidos R18–R33, decisiones del dueño, ley verificada y diseño** (fases G01–G15): login único, bitácora, sucursales y cajas, roles y permisos en Postgres, cuentas del personal con MFA, clientes y autoridades, parámetros legales con vigilante, RRHH, nómina, declaraciones y activos fijos. Construidas y en producción: G01–G05 el 12-oct, G06 a G15 el 13-oct y G02b entre el 15 y el 21-oct (`CHANGELOG.md`); el «Avance» del principio del documento se quedó en el 13-oct |
| [25 · Auditoría SEO y Google (17-oct)](25-auditoria-seo-google-2026-10-17.md) | Auditoría del 17-oct hecha con Codex: estado de Search Console (portada indexada, `/menu` sin rastrear), decisión de no pedir indexaciones hasta terminar el desarrollo y correcciones pendientes. Comparte el número 25 con el documento anterior |
| [26 · Auditoría profunda nº 2](26-auditoria-profunda-2.md) | **132 hallazgos verificados (2026-10-09)** con archivo, línea, impacto, arreglo y prueba que falta; patrones y reglas nuevas; reparto en el bloque 2c de `docs/21` |
| [27 · Manual de ingeniería](27-manual-de-ingenieria.md) | **Antes de programar una fase:** patrones de código con ejemplo real, catálogo de 29 casos borde (CB-01…) con comportamiento esperado y prueba, lista de verificación de seguridad por PR (ASVS 5.0), plantilla de PR y definición de «terminado» ampliada |
| [31 · EIPD breve: perfilamiento y geolocalización](31-eipd-perfilamiento-y-geolocalizacion.md) | **Borrador (H14)** para el dueño y la revisión LOPDP: riesgos, medidas (k ≥ 3, plazos, casillas sin marcar, interruptores) y quién accede a qué |
| [32 · Borrador de la política v2](32-borrador-politica-v2.md) | **Sin publicar (H14):** las finalidades opcionales del programa de clientes frecuentes, para la revisión LOPDP; se publica en H18 |
| [33 · Borrador de la política v1.1](33-borrador-politica-v1-1.md) | **Sin publicar (H15b):** lo que la política debe decir para encender el mapa y los envíos (ubicación, 90 días, OpenFreeMap, motorizados) |
| [34 · Plantilla para otro restaurante](34-plantilla-nuevo-restaurante.md) | Cómo copiar el sistema para otro restaurante (DR31): marca en `lib/brand.ts`, textos, carta, base nueva, Vercel, respaldo y `npm run plantilla:revisar` |
| [35 · Graphify](35-graphify.md) | Herramienta de desarrollo: el grafo local del código para ver qué afecta un cambio, cómo se rehace, qué excluye y cómo se quita |
| [36 · Contabilidad](36-contabilidad.md) | El libro diario de partida doble (G16, DR35): plan de cuentas con roles del sistema, cuatro ojos, meses que cierran en orden, reportes, invariantes y preguntas al contador |
| [38 · Cálculo de las finanzas avanzadas](38-calculo-finanzas.md) | Las fórmulas de H34–H36 (costo promedio, estado de resultados de gestión con el IVA de la factura, margen por plato, flujo de caja, punto de equilibrio, proyección por día de la semana, hogar) y el caso de junio de 2025 resuelto a mano, para el anexo de la tesis |
| [37 · Activos fijos](37-activos-fijos.md) | El registro de bienes y su depreciación mensual (G15): el calendario contable y deducible con los casos de libro, el cierre en orden, las bajas, los documentos, el impuesto diferido, los reportes, la toma física con QR y los asientos del libro diario |
| [39 · Bloque 3: SRI y cancelaciones](39-bloque-3-sri-y-cancelaciones.md) | Diseño técnico de la fase 2, bloque 3 (2026-10-15): factura sola e inmediata al cobrar, «Venta cobrada sin comprobante», permisos de facturas con separación de funciones, cobro con comprobante, R35, cancelar, anular, corregir plato, cortesía y devolución; piezas P1 a P6 y las respuestas del dueño |
| [42 · El pedido guiado](42-pedido-guiado.md) | Diseño del pedido en pasos (6.1–6.6, 4.1, 4.3 y lo del 21-oct): los cuatro caminos, la pantalla del plato con «Agrégale» y alergias por plato, mesas por sucursal, especiales para reservas, reservas por cuentas y «Nueva orden» del panel; partes A-1 a A-4, B y C |
| [43 · Estrategia de pruebas](43-estrategia-de-pruebas.md) | **Antes de escribir una prueba:** niveles, técnicas (ISO/IEC/IEEE 29119), qué no se prueba y por qué, el entorno y los datos de prueba |
| [44 · Modelo de calidad](44-modelo-de-calidad.md) | Las cifras del modelo ISO/IEC 25010:2023 con su fecha y cómo se miden (`scripts/medir-calidad.mjs`) |
| [45 · Requisitos](45-requisitos.md) | RF-01…06 y RNF-01…08 con la numeración del anteproyecto, cada uno con sus filas de `docs/23` y sus pruebas |
| [46 · Arquitectura C4](46-arquitectura-c4.md) | Las figuras de la tesis (7.1): C4 niveles 1 a 4 con la base de datos como contenedor crítico, ER generados desde la base local, estados del pedido y secuencias, con la fuente de cada figura y cómo se rehace |
| [47 · EIPD de RRHH](47-eipd-rrhh.md) | Borrador de la evaluación de impacto de los datos del personal (RRHH y nómina), para el dueño y la revisión LOPDP antes de cargar datos reales |
| [49 · Ideas para la versión 2](49-version-2.md) | Los pedidos del dueño que son para la v2: el estudio de contenido de Marketing (de la propuesta al video, con continuidad, estados y galería) y lo que ya estaba como trabajo futuro |
| [Historial de pruebas](historial/pruebas/README.md) | El resumen de cada corrida de `ci:local` (`--guardar`), desde el 15-oct |
| [41 · Registro de fallas](41-registro-de-fallas.md) | Cada falla encontrada desde el 20-oct (por el dueño, una revisión, una prueba o la operación): gravedad, arreglo, prueba que la cubre y estado; para las auditorías |
| [40 · Gastar menos tokens](40-optimizar-tokens.md) | En qué se van los tokens en este proyecto (agentes, archivos gigantes), qué cambiar en el repositorio y en la forma de trabajar, y herramientas (ccusage, Graphify, Serena) |
| [dueno/ · Documentos del dueño](dueno/README.md) | Bitácora diaria, informes, plan de la fase 2, decisiones pendientes, precios, reunión con el tutor y archivos del 3D (antes en el escritorio; desde el 15-oct viven aquí) |
| [28 · Procesos y flujos](28-procesos-y-flujos.md) | 11 actores y 19 procesos (pedido web y del panel, cobro, cocina, entregas, compras, derechos LOPDP, personal, caja, factura, autoridades, nómina, incidentes, despliegue) con diagrama, dónde se decide cada regla, errores, bitácora, datos personales y pruebas; «hoy» contra el código y «planificado» por fase |
| [29 · Modelo de datos objetivo](29-modelo-de-datos-objetivo.md) | ERD actual sacado de las migraciones y ERD objetivo por módulo, ficha por tabla con datos personales y retención (D10), matriz RLS tabla × rol, catálogo de funciones con sus permisos, índices, retención y jobs, orden de migraciones por fase, anomalías y decisiones abiertas |
| [30 · Seguridad de la información](30-seguridad-de-la-informacion.md) | **SGSI alineado con ISO/IEC 27001:2022, 27002, 27701:2025 y la LOPDP** (alineación, no certificación): alcance, política para firmar, 30 riesgos reales, declaración de aplicabilidad de los 93 controles, cruce LOPDP ↔ 27701, proveedores y encargo, runbook de incidentes (2/5/3 días término), operación, indicadores y tareas del dueño |
| [investigacion/](investigacion/README.md) | Las notas de investigación completas, con cada dato, su estado (CONFIRMADO, PROBABLE, DUDOSO), su fuente y su fecha; empieza por `investigacion/gerencia/` |
| [ai/ · Conocimiento del agente](../ai/README.md) | Skills, rúbrica, perfil de negocio, ejemplos y evaluación del módulo de IA (Fase A del doc 16) |

## Reglas de esta documentación

1. **Solo se documenta lo verificado.** Si algo no se comprobó contra el
   código o la base real, se marca como `(sin verificar)`. Documentación que
   miente es peor que no tener documentación.
2. **Rutas y nombres reales.** Siempre `lib/finance.ts`, nunca "el archivo de
   finanzas". Así se puede comprobar en segundos si sigue siendo cierto.
3. **El porqué importa más que el qué.** El código ya dice qué hace. Lo que
   se pierde con el tiempo es por qué se hizo de esa forma.
4. **Se actualiza en el mismo commit que el cambio.** Si cambias el flujo de
   pedidos y no tocas `03-pedidos.md`, la próxima sesión trabaja con un mapa
   equivocado.

## Estado del proyecto en una línea

**Producción** es `main` hasta el PR #129 (27-oct, `cde65b44`) y el #130 (solo
documentación, `f78f0cde`), con 183 migraciones; la base de producción
(`ewsjwcqnklixhgfstrix`, región `ca-central-1`) quedó vacía de datos de prueba
el 27-oct. El 4-nov el dueño decidió que la producción pase al proyecto
`pbfzrteqrbbbzzordvgp` (`us-east-1`; D122): el orden está en `docs/08`,
«Publicar en un proyecto nuevo». **Sin publicar**, en la rama local `integracion/2026-10-29` (sin
push): 246 migraciones, 63 de ellas fuera de producción, con los lotes 1, 2a,
2b, 4 y 5 de la revisión integrados (el 3 está en curso); antes de publicar
falta la corrida completa de E11 (`docs/10`). El esquema vive en
`supabase/migrations/` y la suite contra un Supabase local lo verifica a
pedido, en la CI pesada o con `npm run ci:local` en la laptop (B10 de
`docs/00`): `scripts/verificar-esquema.mjs` imprime «N/N verificaciones
correctas». Las cifras del principio, al 4-nov (`7c34564f`): 116 070 líneas de
TypeScript (`git ls-files app components lib proxy.ts`, los `.ts` y `.tsx` sin
`lib/database.types.ts`, sumados con `wc -l`) y 134 712 de SQL (las 246
migraciones, igual).
El flujo de pedidos es transaccional y seguro; la hoja de ruta aprobada está en
[21 · Hoja de ruta](21-hoja-de-ruta.md) y el estado en
[10 · Estado y pendientes](10-estado-y-pendientes.md). La visión de plataforma
y los módulos nuevos están **diseñados** (docs 13–18): la IA de contenido tiene
luz verde y su Fase A hecha (carpeta `ai/`); Gerencia, RRHH y activos (G01–G15)
tuvieron el «ahora sí» del dueño el 12-oct y están construidos. Las reglas para asistentes de IA están en `CLAUDE.md`
(raíz); `AGENTS.md` es una copia idéntica para otras herramientas y una prueba
unitaria lo garantiza.
