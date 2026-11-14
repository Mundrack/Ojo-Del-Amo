# 16 · Módulo: inteligencia de marketing y compras (asistida por IA)

**Estado:** diseño **aprobado por el autor el 2026-10-08** ("luz verde"); Fases A y B hechas (B = H21) la C en código (H22, 2026-10-11; falta la corrida real con la clave del dueño) y la D a la mitad: el panel (H23a) está; el cron, el correo y «pedir variante» (H23b) esperan la clave y DR25 (B a E agendadas en `docs/21` como H21–H24) ·
**Depende de:** ventas y recetas (docs 03/04), finanzas (17), geoanalítica (15, opcional) ·
**Carpeta de conocimiento:** `ai/` (skills, rúbrica, perfil de negocio, ejemplos, evaluación)

> Este documento es la fuente de verdad del módulo. Si el contexto de una
> conversación se pierde, aquí está todo lo decidido y el porqué.

## 1. El problema que resuelve

El marketing de un negocio pequeño depende de intuición y de mirar redes a
mano. La idea: que **cada semana** el sistema mire lo que publica la
competencia directa, detecte qué contenido funciona (vistas y, sobre todo,
**comentarios**), y entregue a un equipo de **máximo dos personas** un resumen
de tres líneas con el porqué, más propuestas concretas de contenido con su
guion. Y que, mirando las ventas, diga **qué comprar** para que el stock no
falle.

**Principio rector: la IA propone, el sistema ejecuta, las personas deciden.**
Nada se publica ni se compra automáticamente.

## 2. Decisiones tomadas el 2026-10-08

| Decisión | Por qué |
| --- | --- |
| La "IA" es un **agente**, no un modelo entrenado por nosotros | Entrenar o afinar un modelo cuesta GPUs, miles de ejemplos y mantenimiento, y aprende estilo, no conocimiento nuevo. Lo que el agente necesita cambia cada semana y se le entrega como contexto |
| Modelo por API: **Claude Opus 5.5** para síntesis, propuestas y guiones; **Claude Haiku 5.5** para clasificar en lote (cambió con DR24: la clasificación la hace el formulario con reglas, sin IA; desde B7.2 Haiku 5.5 solo traduce la carta, `TRANSLATE_MODEL` de `lib/ai/models.ts`) | Máxima calidad sin infraestructura; costo por uso menor a 1 USD por semana por negocio |
| **Adaptador de proveedor** en `lib/ai/provider.ts` | El módulo es independiente del proveedor: cambiar a otro modelo es cambiar una pieza |
| **Sin YOLO** | Es visión por computador para detectar objetos; no lee publicaciones ni escribe. Claude ya analiza imágenes por API si hiciera falta |
| **Sin Graphify** | Es un grafo de conocimiento de código para asistentes de programación; no aplica a datos de marketing |
| **Sin base vectorial al inicio**; `pgvector` en el mismo Postgres cuando haga falta memoria semántica | 100 publicaciones por semana caben en el contexto del modelo; una base aparte sería complejidad sin beneficio |
| Fuentes: **solo APIs oficiales y captura asistida**; nunca scraping | Términos de servicio de Instagram y TikTok; defendible ante el jurado |
| Las **skills viven en el repo** (`ai/skills/*/SKILL.md`) y se cargan como prompt | Conocimiento versionado, editable por el equipo de marketing sin tocar código, replicable a cada negocio |
| Calidad por **rúbrica + pasada de crítico + conjunto de evaluación + retro mensual** | Mismo rigor que el código: reglas escritas, revisión, pruebas y mejora continua |
| **Tope de gasto** semanal por negocio y registro de costo por corrida | Previsibilidad; el panel muestra lo gastado |
| Toda tabla nace con `tenant_id` (tenant por defecto hasta que exista multi-tenant) | El módulo se construye antes que el multi-tenant sin tener que migrarlo después |
| **Nada de lo que escribe la IA se pierde** (D85, 30-oct): lo enviado y lo recibido en cada llamada se conservan 180 días (`ai_run_io`), cada propuesta guarda su red, su texto listo y lo que escribió la IA, y las imágenes publicadas y los videos se conservan 365 días | El dueño ve limpio qué se le mandó a la IA y qué volvió, y lo que se pagó como tokens queda guardado |

## 3. Reparto de responsabilidades

| El sistema (nuestro código) | La IA (modelo por API) | El equipo (1 o 2 personas) |
| --- | --- | --- |
| Recoge datos por APIs oficiales y formulario de captura asistida | Clasifica cada publicación: formato, tema, gancho, tono | Lee el resumen del lunes |
| Guarda todo en tablas con RLS | Explica por qué algo funcionó, con evidencia | Aprueba, descarta con motivo o pide variante |
| Calcula engagement, outliers y crecimiento en SQL | Redacta el resumen de tres líneas | Graba y publica lo aprobado |
| Calcula demanda, cobertura y cantidad a comprar en SQL | Propone 3 a 5 contenidos con su porqué | Compra lo recomendado o lo ajusta |
| Arma el prompt: perfil + skills + datos + historial | Escribe los guiones de lo aprobado | Alimenta el historial con sus decisiones |
| Llama a la API, valida el JSON, aplica la rúbrica, guarda y avisa | Redacta el porqué de cada compra | Revisa la skill cada mes con los motivos de rechazo |

En una frase: **datos y números los hace el sistema; palabras e ideas las
hace la IA; decisiones las toma el equipo.**

## 4. Qué verá el equipo de marketing

1. **Resumen semanal** (lunes), tres líneas concretas con el porqué.
   > *Esta semana la competencia creció en comentarios con videos cortos de
   > preparación en parrilla (tres de los cinco más comentados). Nuestro
   > contenido más visto fue el de la hamburguesa insignia, pero generó pocos
   > comentarios. Propuesta: dos videos de preparación con pregunta al final.*
2. **Tablero de competencia**: publicaciones de la semana por competidor con
   vistas, likes y comentarios, formato, tema, gancho y hora; ordenable por
   comentarios; outliers marcados.
3. **Propuestas** (3 a 5 por semana): título, formato, gancho, guion resumido,
   mejor horario, esfuerzo, plato relacionado y el porqué con evidencia.
   Botones: aprobar al calendario, descartar con motivo, pedir variante.
4. **Guiones** completos de lo aprobado, listos para grabar.
5. **Recomendación de compras**: ingredientes, cantidad sugerida y la razón en
   tres líneas.
6. **Historial y aprendizaje**: qué se aprobó, qué se publicó, cómo rindió y
   cuánto costó la IA esa semana.
   - **Desde B8.2 la base guarda todo** (migración `20261026010000`,
     `docs/02`): cada versión de una propuesta y de su guion (la 1 de la IA,
     las siguientes del equipo), lo que la rúbrica rechazó con su motivo, las
     originales que el crítico mandó a reescribir y lo que se reemplazó al
     rehacer la semana. Cada propuesta dice de qué paso (`origin`) y de qué
     llamada (`run_id`) salió.
   - El estado `enviada` marca que la propuesta salió a producir. Es
     opcional: quien graba por su cuenta pasa de aprobada a publicada.
   - **El panel (B8.3):** cada propuesta tiene «Editar» (y «Editar el
     guion» si ya lo tiene), «Ver versiones» (quién escribió cada una, la IA o
     el equipo, cuándo y qué cambió), «Copiar prompt» (lo que hay que
     producir, para pegarlo en la herramienta que use el equipo, a 0 USD) y la
     insignia «Editada». Las decisiones suman «Marcar enviada». Debajo de las
     propuestas, plegadas, «Rechazadas por la rúbrica (n)» con su motivo y
     «Reemplazadas al rehacer (n)» con su fecha; no se deciden ni se editan.
     El historial de semanas cuenta también las enviadas. Componentes:
     `ProposalCard`, `ProposalActions`, `ProposalEditor`, `ScriptEditor`,
     `ProposalVersions` y `ProposalHistory`; la lógica pura, en
     `lib/content-history-pure.ts`.
   - **Las imágenes con IA (B8.6):** en una propuesta elegida, «Pedir
     imagen» por cada escena con prompt; Google la genera a partir de la foto
     real del plato. Cada imagen trae la casilla «El plato se ve igual al
     real» y «Descartar» con motivo; publicar con imágenes pide las dos
     cosas y la etiqueta «Hecho con IA» (§8, «Las imágenes con IA»).
   - **Nada se pierde (D85):** cada propuesta dice sus redes (Instagram,
     TikTok, Facebook o YouTube; «Sin red» en las anteriores), su pilar, la
     llamada a la acción, la razón de negocio, cómo saber si funcionó y el
     **texto listo para pegar** con sus hashtags y «Copiar texto» (con
     imágenes listas, lo copiado termina con la línea «Hecho con IA»). El
     editor corrige ese texto y acepta el formato «historia». Plegados bajo
     las propuestas: «Patrones que vio la IA (n)» con su nota sobre los datos
     y «Qué se envió y qué volvió (n)», cada llamada de la semana con su
     paso, su modelo, su costo y hasta cuándo se guarda; al abrirla, el
     prompt tal como viajó y la respuesta. Cada imagen trae plegado «Cómo se
     hizo»: la foto del plato con que se pidió, el prompt, el modelo, el
     costo y hasta cuándo se guarda el archivo. «Guardar como PDF» abre
     `/admin/marketing/contenido/imprimir?semana=`, el informe de la semana
     (sin la cabecera ni las pestañas al imprimir). Componentes nuevos:
     `PostTextBlock`, `CopyTextButton`, `WeekPatterns`, `RunIoList`,
     `RunIoCopy`, `MediaDetails` y `ContentPrintSheet`; la lógica pura,
     en `lib/content-io-pure.ts` y `lib/content-media-pure.ts`.

## 5. Fuentes de datos y la línea legal

Raspar (scraping) Instagram, TikTok o Facebook viola sus términos de servicio,
puede bloquear las cuentas del negocio y es un flanco ético en una tesis. Las
skills públicas de "investigación de competencia" que revisamos obtienen sus
datos con scrapers (Apify y similares); de ellas solo reutilizamos la parte de
análisis y redacción.

| Fuente | Vía oficial | Qué da | Qué no da |
| --- | --- | --- | --- |
| Instagram (cuentas de negocio de la competencia) | Graph API, *Business Discovery* (requiere app de Meta y cuenta de negocio propia) | Publicaciones públicas recientes, likes, cantidad de comentarios, tipo, fecha, portada | El texto de los comentarios ajenos |
| Instagram y Facebook propios | Graph API | Alcance, impresiones, comentarios con texto | — |
| YouTube | Data API v3 | Videos, vistas, likes, comentarios con texto | — |
| TikTok | Display API solo cuenta propia; Research API académica, sujeta a aprobación y región | Métricas propias; competencia solo con aprobación | Competencia sin aprobación |
| Cualquier red | **Captura asistida**: el analista pega el enlace y registra las métricas que ve | Lo que una persona registra en un minuto por publicación | Automatización total |
| Web pública de la competencia | Búsqueda web del modelo sobre sitios públicos | Promociones y precios publicados | Contenido tras inicio de sesión |

Se guardan solo métricas y texto público de marcas, nunca datos de las
personas que comentan: los comentarios propios se analizan y se descartan, se
conserva el resumen.

**Lo construido (H24, 2026-10-13):** la Edge Function `sources-collect`
recolecta cada lunes a las 05:30 de Quito (antes del lote de la IA) los
videos recientes de los canales de YouTube vigilados (API de datos v3: canal
→ subidas → videos, con vistas, me gusta y comentarios; hasta 60 s es video
corto) y las publicaciones públicas recientes de las cuentas de Instagram de
negocio vigiladas (Business Discovery de Meta, desde la cuenta propia: me
gusta, cantidad de comentarios, tipo; sin vistas de terceros ni texto de
comentarios). Las claves las carga el dueño en Configuración → Integraciones
(YouTube: clave de API de Google Cloud; Meta: token de larga duración más el
ID de la cuenta de Instagram de negocio). Lo traído entra a
`competitor_posts` por la misma URL que la captura asistida (se actualiza,
no se duplica) y cada corrida queda en `source_runs` (Marketing →
Competencia muestra la última por red y tiene «Recolectar ahora»). Sin
clave, la pila local usa un recolector simulado y producción anota la
corrida como «sin clave». **TikTok** queda con la captura asistida: su
Research API es académica y sujeta a aprobación; la «búsqueda web del
modelo» no se implementó (la IA solo recibe el tablero, `docs/16` §7).

## 6. El agente: cómo se especializa y cómo se mantiene la calidad

El agente es: modelo por API + skills + perfil del negocio + datos de la
semana + memoria de decisiones. "Entrenarlo" significa escribir y afinar sus
skills, ejemplos y rúbrica; "crecer" significa acumular historial y mejorar
las instrucciones con lo que el equipo aprobó o rechazó. Crece en
instrucciones y memoria, no en pesos de una red.

| En el desarrollo de software tenemos | En el agente de marketing tenemos |
| --- | --- |
| `CLAUDE.md` y `docs/00` con las reglas | **Skills** (`ai/skills/`): el manual del experto, versionado |
| Estándares de la industria | **Marcos reconocidos de marketing** dentro de las skills: gancho, retención y cierre; pilares de contenido; reglas por plataforma; qué provoca comentarios |
| Contexto del proyecto | **Perfil de marca**: la tabla `marketing_profile` (voz, público, nicho, pilares, lo que nunca se dice, metas, redes en las que publica el negocio, platos insignia de la carta y una nota del equipo), que el dueño llena en Configuración → Marketing con `update_marketing_profile` (reautenticación fuerte y motivo; D87, F-344). Mientras esté vacía, la IA recibe la nota «perfil de marca vacío» de `ai/business-profile.md` (`profileOrFallback` de `lib/ai/weekly.ts`), nunca una plantilla, y `data_quality.profile` dice `vacio` |
| Ejemplos de código bueno | **Ejemplos de referencia** (`ai/examples.md`): propuestas buenas y malas con el porqué |
| Linter y revisión de código | **Rúbrica** (`ai/rubric.md`) aplicada por una **pasada de crítico** antes de mostrar nada |
| Pruebas automáticas y CI | **Conjunto de evaluación** (`ai/eval/`): semanas reales guardadas; cada cambio de skill se mide |
| Retro al cerrar una fase | **Retro mensual de la skill** con los motivos de rechazo del equipo |

De dónde sale el conocimiento, si el equipo no es de marketing: de los
marcos publicados y de las skills MIT revisadas (`anthropics/skills`,
`bradautomates/head-of-content`, `vyralcontent/content-skills`,
`manojbajaj95/claude-gtm-plugin`, `kostja94/marketing-skills`); de los datos
del propio mercado (qué provoca comentarios en Quito); y de una persona de
marketing real que valide la rúbrica una vez.

## 7. El pipeline semanal en seis pasos

```mermaid
flowchart TB
  A["1 · Recolectar<br/>APIs oficiales + captura asistida"] --> B["2 · Medir en SQL<br/>engagement · outliers · demanda"]
  B --> C["3 · Clasificar<br/>el formulario, con reglas (DR24)"]
  C --> D["4 · Sintetizar y corroborar<br/>Opus 5.5 + crítico con rúbrica"]
  B --> E["5 · Recomendar compras<br/>fórmula SQL y plantilla (DR24)"]
  D --> F["Panel Marketing<br/>el equipo decide"]
  E --> F
  F -->|aprobado| G["6 · Guiones<br/>Opus 5.5"]
  G --> F
  F -. "decisiones y rendimiento" .-> D
```

| Paso | Quién | Entrada | Salida |
| --- | --- | --- | --- |
| 1 · Recolectar | Sistema | Cuentas vigiladas, formulario | `competitor_posts` de la semana |
| 2 · Medir | Sistema (SQL) | Publicaciones, ventas, recetas, stock | Engagement por plataforma, outliers (media + 2σ), crecimiento, demanda y cobertura por ingrediente |
| 3 · Clasificar | Quien captura, en el formulario (DR24: sin IA) | La publicación | `post_type`, `topic`, `hook_type`, `tone` por publicación |
| 4 · Sintetizar y corroborar | IA, Opus 5.5 | El perfil, las skills, hasta 120 publicaciones del tablero (también las propias), los platos más vendidos por la fecha de venta y solo lo vendido (D86: lo mismo que Marketing → Platos y Finanzas → Platos), las alertas de stock, desde D87 hasta 10 fichas de la competencia (`competitors`: sector, cocina, precios, platos, apps, rating y su fuente, cómo se presenta; sin las notas) y la calidad del dato (`lib/ai/payload.ts`); el historial de decisiones, el margen y las zonas todavía no van | `weekly_briefs` (con la nota de calidad, D85) y `marketing_proposals` en JSON validado, cada propuesta con sus redes, su formato (también «historia»), su texto listo para pegar con hashtags, el pilar, el CTA, la razón y la métrica (D85); el sistema comprueba que cada evidencia exista; el crítico aplica la rúbrica y reescribe lo que falla; lo enviado y lo recibido quedan en `ai_run_io` |
| 5 · Recomendar compras | Sistema (SQL) y una plantilla (DR24) | Demanda, stock, plazo de reposición | `purchase_recommendations` con cantidad (`inventory_coverage_rows`) y razón de tres líneas armada por `purchaseReason` (`lib/ai/purchases.ts`) |
| 6 · Guiones | IA, Opus 5.5 | Propuesta aprobada + skill de guiones + perfil | Guion completo por escena, caption y hashtags |

**Fórmulas de engagement** (adaptadas de `head-of-content`, MIT), calculadas
en SQL y auditables:

- Instagram: `likes + 3·comentarios + 0,1·vistas`
- TikTok: `likes + 3·comentarios + 2·compartidos + 2·guardados + 0,05·vistas`
- YouTube: `z-score del engagement × factor de recencia`
- Outlier: puntaje mayor que `media + 2·desviación estándar` del competidor
  en las últimas 8 semanas.

## 8. Arquitectura técnica

- **Dónde corre (H23b):** en la Edge Function `ai-weekly` de Supabase, con
  `service_role`; la despierta `pg_cron` los lunes a las 06:00 de Quito por
  `jobs_dispatch` (token en Vault) o el dueño desde Marketing → Contenido con
  su sesión. Nunca en el navegador. La ruta de Vercel con cron quedó
  descartada: la clave de la IA vive en Vault y las llamadas salen solo de
  Edge Functions (regla S14 de `docs/00`).
- **Acceso a datos:** la función lee la semana con `ai_week_input` y escribe
  con las RPC de H22 (`ai_actor_allowed`: dueño o `service_role`); las tablas
  siguen con RLS para los usuarios del panel. Cada llamada a la IA reserva
  antes su peor caso con `ai_reserve` y `ai_log_run` la cierra con el costo
  real (`supabase/functions/ai-weekly/ledger.ts`; `npm run ai:week` hace lo
  mismo). La clave la carga el dueño en Configuración → Integraciones; sin
  clave, la pila local usa el proveedor simulado y producción deja la semana
  «fallido» con el motivo.
- **`lib/ai/`:**
  - `provider.ts`: interfaz `AiProvider` (`complete`); `anthropic.ts` la
    implementa con `fetch` (sin SDK, con reintentos) para correr igual en Node
    y en Deno; `simulated.ts`, sin red ni costo.
  - `skills.ts` lee los `SKILL.md` de `ai/` (Node) y `skills-pure.ts` arma el
    prompt con la parte fija al inicio (para caché de prompt); la Edge
    Function recibe los mismos textos empaquetados (`skills-text.ts`).
  - `brief.ts`, `scripts.ts`, `variant.ts`, `purchases.ts`: el resumen con
    propuestas, el guion, la variante y el porqué de la compra; `critic.ts`:
    la pasada con rúbrica; `weekly.ts`: la semana de punta a punta (lo
    comparten la Edge Function y `npm run ai:week`); `notice.ts`: el aviso
    por correo (desde F-03, aparte).
  - `schemas.ts`: esquemas JSON de cada salida; `tool-schema.ts`: su
    versión estricta para la API, las mayúsculas de los valores de lista y
    la validación de la respuesta contra el original; `budget.ts`,
    `models.ts`, `run-step.ts` y `step-reply.ts`: topes, precios, el
    respaldo ante negativas, cómo se pide y se juzga cada respuesta y el
    registro de tokens, USD y duración por llamada en `ai_runs` (detalle en
    «Cómo se llama a Claude Opus 5.5», abajo).
  - **Espejo para Deno:** los módulos puros se copian a
    `supabase/functions/_shared/ai/` con `npm run ai:espejo`;
    `tests/unit/ai-espejo.test.ts` falla si el espejo quedó viejo.
- **Salida estructurada** con esquema JSON: una propuesta sin `evidencia[]`
  válida se descarta antes de llegar al panel.
- **Lotes y caché:** clasificación por Batches API (50 % de descuento); la
  parte fija del prompt (skills) se cachea.
- **Idempotencia:** una corrida por negocio y semana (`unique(tenant_id,
  week_start)`); reintentos con backoff; si la IA falla, el tablero y las
  compras (SQL) siguen disponibles y el resumen queda "pendiente".
- **Tope de gasto:** `ai_weekly_budget_usd` (Configuración → IA desde B8.5, de 0
  a 1,50 USD: el máximo que fijó el dueño, `ai_weekly_cap_max`); al
  superarlo el trabajo se detiene y avisa. Desde el arreglo del 2026-10-15 el
  tope se cuida **en la base**: lo gastado es el de la semana real de Quito
  (`ai_spent_this_week`, por la hora de cada corrida y no por la semana a la
  que se anotó) y cada llamada reserva su peor caso bajo un candado
  (`ai_reserve`), así dos invocaciones a la vez no pasan juntas el tope
  (`docs/02`, «El tope de la IA en la base»). Desde la **fila 1.8** (migración
  `20261015060000`) hay además un **tope mensual**, `ai_monthly_budget_usd`
  (de 0 a 6 USD, `ai_monthly_cap_max`; 6 de fábrica), contado por el mes
  calendario de Quito (`ai_spent_this_month`, desde el día 1 a las 00:00):
  `ai_reserve` frena si la llamada no cabe en el semanal **o** en el mensual y
  dice cuál (`cap`), así ninguna llamada pasa ninguno de los dos; la reserva
  queda a nombre de la **sesión** que la abrió (`ai_runs.reserved_by`, con
  el `session_id` del token: `ai_reservation_owner`) y solo esa sesión la
  cierra, ni siquiera otra del mismo dueño. Cada corrida que se frena o no
  sirve guarda su motivo (`ai_runs.note`), también la semana que queda
  «fallido» sin llamar a la IA (una semana sin publicaciones no falla: queda
  «sin_datos» con su paso «omitido», F-03), y Marketing → Contenido lo muestra junto al
  estado de la semana (o que la corrida se cortó, si la última es una
  reserva huérfana), con el gasto de la semana y del mes (`docs/02`, «Los
  topes de la IA»). **Cupos** (H23b): 5 guiones y 3 variantes pedidos a
  mano por semana (`ai_quotas`). **Aviso:** al quedar lista la semana, un
  correo al de `ai_notify_email` por Integraciones → Correo (DR25), sin datos
  personales, con el gasto de la semana y del mes.

### Cómo se llama a Claude Opus 5.5 (arreglo del 2026-10-15)

El código forzaba la herramienta (`tool_choice: {type: "tool"}`) y Claude
Opus 5.5 lo rechaza con un 400: toda corrida real fallaba antes de gastar.
El arreglo (rama `fase/ia-arreglo`) sigue la guía oficial de migración a
Opus 5.5 y sigue con `fetch`, sin SDK (corre igual en Node y en Deno). Una
revisión del mismo día corrigió el respaldo, el peor caso, los reenvíos, las
instrucciones de las skills y el tope (migración `20261015040000`). Una
segunda revisión adversaria (20 hallazgos, también del 2026-10-15) corrigió
los montos de la caché que la base rechazaba, la semana lista que se pisaba al
rehacerla, el tiempo mínimo de cada llamada, la hora límite por worker, las
negativas que no se cobran, el contrato único de los lectores y la reserva del
crítico de la variante. Una segunda ronda de esa revisión (5 hallazgos) quitó
los largos de texto del juicio de la respuesta (se recortan al guardar), separó
la parte del crítico en la reserva, dejó el motivo real cuando un reintento no
cabe en el tiempo y mantuvo la página de Contenido aunque no se pueda leer el
gasto.

| Qué | Cómo | Por qué |
| --- | --- | --- |
| La herramienta | `tool_choice: {type: "auto", disable_parallel_tool_use: true}`, la herramienta con `strict: true` y, al final del prompt de cada paso, la instrucción de responder llamándola por su nombre. Si la respuesta no la trae, **un** reintento (en la Edge Function, el del resumen solo cabe si el primer intento tardó unos 40 s o menos: 60 s de su mínimo más 30 del crítico dentro de los 130) | Opus 5.5 no deja forzarla; `strict` garantiza que los argumentos respeten el esquema |
| Las instrucciones | Las skills de `ai/` dicen «responde solo con JSON que cumpla el esquema…» y sus ejemplos usan otros nombres de campo (`post_id`, `start_s`…). `buildSkills` cierra cada prompt del sistema con una regla fija (`TOOL_DELIVERY_RULE`): ese formato es el contenido, se entrega llamando a la herramienta y, si un nombre no coincide, manda el del esquema; desde la segunda ronda, también que los largos de la descripción de cada campo mandan sobre los ejemplos (el `best_time` de «Buena 1» en `ai/examples.md` tiene 85 caracteres y la base guarda 60). Los textos de `ai/` no se tocaron (§9: cambiar una skill exige correr la evaluación) | Con la herramienta sin forzar, una instrucción opuesta hace más probable el JSON escrito como texto, que cuesta un reintento entero. La regla es constante: no rompe la caché |
| El esquema | `tool-schema.ts` manda el subconjunto estricto: `additionalProperties: false` en todo objeto y sin mínimos, máximos, largos de texto, patrones ni tamaños de lista (salvo `minItems` 0 o 1). Lo quitado se anuncia en la descripción y la respuesta se valida contra el esquema original (B7), después de corregir las mayúsculas de los valores de lista (`normalizeEnums`: «Mostrar» → «mostrar»); fuera del esquema, un reintento que cita el problema. Los **largos de texto** (título 200, gancho 300, momento 60, cada línea del resumen 180, texto de la publicación del guion 2 200) no van en el esquema que se valida: se anuncian en la descripción del campo y lo que los pase se recorta al largo de la base al guardar (`fitText`, `proposalRow`; también las líneas del esquema de la propuesta y las del porqué, juntas, 2 000 y 1 200, y las tres del resumen, 1 200) | El modo estricto rechaza con 400 lo que no admite y no garantiza las mayúsculas de un `enum`. Y la base tiene `check` (puntaje 0–100, duración 1–600): un valor fuera de rango haría fallar el guardado de la semana entera. Un largo de más en una propuesta, en cambio, costaba el reintento de la respuesta entera, que en la Edge Function casi nunca cabe: la semana quedaba «fallido» con el resumen ya pagado |
| El pensamiento | Siempre activo (no se puede apagar). Esfuerzo por paso en `output_config.effort` y `max_tokens` con lugar para pensar (tabla de abajo) | El pensamiento cuenta dentro de `max_tokens` y se cobra como salida |
| La lectura | Primero `stop_reason`: `refusal` → «La IA no quiso responder (categoría X)»; `max_tokens` → «Respuesta cortada», sin reintento. Después los bloques por tipo, nunca por posición (`thinking` y `text` pueden venir antes del `tool_use`). Una respuesta 200 sin modelo, sin uso legible o con otra forma es de costo desconocido | Una negativa llega con HTTP 200 y contenido vacío |
| El respaldo | **Sin** `fallbacks` del proveedor. Ante una negativa, `run-step.ts` repite la llamada **una vez** en el modelo que recomienda el proveedor para esa categoría (`fallbackModelFor`: `cyber` → Opus 4.8; lo demás → Opus 5), con el mismo prompt, como `<paso>_respaldo`, solo si su propio peor caso cabe en los topes y en el tiempo. Solo `reasoning_extraction` no se repite (la guía no le recomienda respaldo: hay que cambiar el prompt); una negativa sin categoría sí, porque es un valor normal y la guía del reintento propio («Writing the retry yourself») no la excluye. El «fallback credit» (que abarata la escritura de caché del respaldo) no se usa todavía | El respaldo del proveedor hace los dos intentos en una sola llamada, sin pasar por los topes: con él, una llamada podía cobrar hasta ~1,8 veces su peor caso anotado y la semana pasarse del tope. Así se mantiene la guía (que un falso positivo no tumbe la semana) y el tope sigue siendo verdad |
| El costo real | Al precio del modelo de la llamada, con la entrada por partes: normal, escritura de caché (1,25×) y lectura (0,20 USD por millón en Opus 5.5); si el proveedor informa varios intentos (`usage.iterations`), cada uno a su modelo. Cada reintento y cada respaldo quedan en `ai_runs` y cuentan para los topes. Un conteo inválido se anota a su peor caso. Una negativa **antes de cualquier salida** (0 tokens de salida y sin contenido) en `cyber`, `general_harms` o sin categoría no se cobra (documentación oficial de negativas, «How refusals are billed», lista a septiembre de 2026): sus tokens quedan en `ai_runs` con costo 0 (`refusalIsFree`); `bio`, `frontier_llm`, `reasoning_extraction`, una categoría nueva o una negativa a medias se anotan a su costo | Antes la caché se cobraba como entrada normal, y una negativa que el proveedor no cobra restaba margen justo antes del respaldo |
| El peor caso | La entrada estimada, (sistema + prompt + herramienta en JSON) / 2,5 más 1 000 tokens por el texto que agrega la API con herramientas, al precio de escritura de caché del modelo que se llama, más `max_tokens` a su precio de salida. Como cada llamada es un solo intento, acota lo que puede cobrar **mientras los tokens reales no pasen la estimación**: es una cota estimada, sin medir; se mira contra el tope por llamada (0,50) y contra el semanal | 3 caracteres por token no estaba medido para el tokenizador nuevo, que en español o en JSON con números puede dar menos. Falta medirlo con `count_tokens` (no se cobra) cuando haya clave; si la entrada real pasara la estimación, la diferencia (centavos) podría pasar el tope |
| El tope en la base | Antes de cada llamada, `ai_reserve` aparta su peor caso en `ai_runs` (estado `reserva`) bajo un candado por negocio, solo si cabe con lo de todas las invocaciones en la **semana real** de Quito; `ai_log_run` la cierra con el costo real y devuelve lo gastado, que pasa a la cuenta local; también cuando la llamada falla. Si la base no responde o no se puede anotar, el paso se detiene (motivo «registro»). Los montos van hacia arriba: el cliente manda 6 decimales como mucho (`ledgerUsd`) y la base acepta un número JSON con cualquier cantidad de decimales y lo anota hacia arriba a 4 (`ai_usd_ceil`). La variante y la reescritura reservan **junto con el peor caso de su crítico** (`followUp`), en su propia columna (`ai_runs.followup_usd`): `ai_log_run` la suelta al anotar la llamada y, si la reserva queda huérfana (la función murió, el registro falló o se cortó `npm run ai:week`), deja de contar a los 10 minutos, porque ese crítico nunca corrió; la parte de la llamada sí queda a su peor caso | Dos invocaciones a la vez partían del mismo saldo; un guion de una propuesta vieja se anotaba al saldo de su semana vieja; y un costo con lectura de caché (0,20 por millón) o un peor caso del respaldo (escritura a 6,25) tienen 7 u 8 decimales, que la base rechazaba: se perdía lo ya pagado y la reserva quedaba a su peor caso toda la semana |
| Los topes y la nota del freno (fila 1.8) | `ai_reserve` mira también el **tope mensual** (`ai_monthly_budget_usd`, de 0 a 6 USD) con lo gastado en el **mes calendario de Quito** (`ai_spent_this_month`; la regla de lo gastado vive en `ai_spent_since`, la misma para la semana y el mes): si la llamada no cabe en el semanal o en el mensual, `{error: 'tope', cap: 'semanal' | 'mensual'}` y, si se pasan los dos, el mensual. La cuenta local de cada invocación (`createBudget` con `MonthlyBudget`, desde `ai_week_input` o `ai_budget_status`) mira lo mismo antes de reservar. Toda corrida que se frena o no sirve lleva su motivo en `note` (un tope, el paso que no empieza por tiempo, la reescritura que se salta, un fallo del proveedor, una respuesta fuera del esquema, la falta de clave); la semana que queda «fallido» sin llamar a la IA (con datos personales en el tablero —la nota dice dónde, nunca el dato— o con un resumen que no se pudo leer) anota su motivo como un paso sin costo (`brief.ts`, `logSkippedStep`); la que no tiene publicaciones queda «sin_datos» y su paso «omitido» (F-03: no es un fallo, el panel no lo muestra como freno y el correo dice que no hubo publicaciones): `ai_log_run` lo guarda en `ai_runs.note` (hasta 300 caracteres; `ledger.ts` lo recorta antes) y Marketing → Contenido muestra el de la última corrida de la semana junto a su estado, con la fecha y los montos en el idioma del panel; si la última es una reserva de hace más de 10 minutos (huérfana), dice que la corrida se cortó sin anotar su costo. La reserva queda a nombre de la **sesión** que la abrió (`ai_runs.reserved_by` = `ai_reservation_owner()`: el `session_id` del token, o `service_role` para la Edge Function) y solo esa sesión la cierra, ni siquiera otra del mismo dueño (IA-TOPE-01). Configuración → IA (`app/admin/(panel)/configuracion/ia/page.tsx:31`, desde B8.5; antes Marketing) muestra y guarda solo los campos que la base devolvió (`aiSettingsFrom`) | El dueño fijó 6 USD por mes además del semanal; sin la nota, una semana «fallido» del lunes no decía por qué (tampoco la del tablero vacío); la sesión del dueño (o un XSS del panel) podía cerrar a costo 0 la reserva de la función o la de `npm run ai:week`, que entra con la misma cuenta, con lo que el costo real nunca entraba en el tope; y con la web publicada antes que la migración, el formulario se trababa en el mensual sin guardar lo demás |
| Los reenvíos | `anthropic.ts` vuelve a mandar solo lo que seguro no se cobró: una respuesta 408, 409, 429, 5xx o 529, o un `fetch` que no llegó a conectar (`ECONNREFUSED`, `ENOTFOUND`, `EAI_AGAIN`, `UND_ERR_CONNECT_TIMEOUT`; en Deno, «client error (Connect)»). Si la conexión se corta después de mandar la petición, el costo no se conoce: se anota el peor caso y no se repite. Los scripts de Node cortan cada llamada a los 240 s (`callTimeoutMs`), antes de los 300 s con que se rinde el `fetch` de Node | Un reenvío de algo que ya llegó a la API podía cobrarse dos veces sin quedar en `ai_runs` |
| El tiempo | El plan gratuito corta cada **worker** de la Edge Function a los 150 s desde que arrancó, y un worker atiende varias peticiones (documentación de Supabase, «functions/limits»). `ai-weekly` fija una hora límite de 130 s (`EDGE_RUN_BUDGET_MS`) contada desde que arrancó el worker (`edgeDeadline`; en la pila local, que corta a los 400 s, por petición). Ninguna llamada empieza sin el mínimo de su paso (`minStartMs`: resumen 60 s, crítico 30, reescritura, guion y variante 45; también la primera de cada paso y el respaldo), y el resumen, la reescritura y la variante dejan además el mínimo de su crítico. Una llamada que se pasa se corta (y anota su peor caso, porque no se sabe cuánto cobró) y la reescritura se salta si no alcanza; la semana se guarda con lo que ya pasó el crítico. Si lo que no cabe es el reintento o el respaldo, el motivo dice por qué falló el intento anterior («No quedó tiempo para reintentar el paso «resumen» (…). El intento anterior falló: La IA respondió sin la herramienta…»), y cada intento que no sirvió deja ese motivo en los registros de la función y, desde la fila 1.8, en `ai_runs.note` (también la reescritura que se salta por tiempo, como una corrida sin costo). Cada llamada guarda su duración (`ai_runs.duration_ms`) y la deja en los registros de la función. Los mínimos se ajustan con esas duraciones, leyendo esos motivos para no tomar un formato fallido por un problema de tiempo | Que el corte no deje la semana sin guardar, que no se pague una llamada que no puede terminar y medir el tiempo de verdad |
| Rehacer una semana lista | Si la corrida de «Preparar otra vez» termina «fallido» (el tope, el tiempo, la IA o el registro del gasto), no se guarda: la función responde el error con su motivo y la semana queda como estaba (`keepsReadyWeek`); `ai_save_week` tampoco deja pasar una semana de «listo» a «fallido» ni a «sin_datos» (`invalid_state`), ni desde `npm run ai:week` ni en una carrera | Antes se guardaba encima: la semana ya pagada quedaba sin resumen y sin las propuestas por decidir |
| Un solo contrato | Los lectores (`parseWeeklyBrief`, `parseRewrites`, `parseScript`, `parseVerdicts`) validan con el mismo `schemaProblems` que el juicio de la respuesta: lo que pasa uno pasa el otro. Una propuesta sin título se descarta sola (queda en `dropped` con su motivo) sin rechazar las demás, y los largos se recortan al guardar (fila «El esquema»); `menu_item` vacío es «sin plato». El guion y la variante dicen por qué no los hubo (tope, tiempo, formato o registro del gasto) | Antes los lectores medían el largo en unidades UTF-16 (el validador, en caracteres) y exigían textos no vacíos que el esquema no pedía: una respuesta válida se perdía en silencio, ya pagada |
| Nada se pierde (B8.2) | Cada propuesta lleva su paso (`origin`) y la llamada que la escribió (`run_id`: la reserva del intento que se aceptó, `runStepTracked`). Lo que no entra al panel (`dropped`: el formato, la evidencia B1, el crítico, la segunda revisión, el tiempo o el cupo de 5) y las originales que el crítico mandó a reescribir (`rewritten`) llegan a `ai_save_week` como `rejected`, con lo que mandó la IA y su motivo, y quedan `descartada` con `ai_rejected_reason`; si el crítico no llega a responder, sus candidatas también («el crítico no llegó a revisarla»). Rehacer la semana marca `superseded_at` en vez de borrar. Una respuesta sin forma la rechaza entera el juicio y se reintenta: el «formato» de `dropped` es, sobre todo, el título en blanco. La variante que no pasa la rúbrica sigue sin guardarse: el panel recibe su motivo y no gasta el cupo. Lo que sí se pierde: el esquema le pide a la IA, y la base no guarda, el `pillar`, el `cta`, la `business_reason` y la `success_metric` de cada propuesta (`proposalRow` de `lib/ai/proposal-rows.ts`) y la `data_quality_note` del resumen (sus `patterns` sí quedan, en `weekly_briefs.evidence`); y `ai_runs` guarda el costo, los tokens y la nota de cada llamada, no lo que se mandó ni la respuesta | Antes solo quedaban las 5 o menos que pasaban la rúbrica: lo demás, ya pagado, se perdía, y rehacer la semana borraba lo que no se había decidido |

| Paso | Esfuerzo | `max_tokens` | Por qué |
| --- | --- | --- | --- |
| Resumen | `low` | 10 000 | Corre con el crítico en la invocación de los lunes (130 s): ~3 000 tokens de JSON más un pensamiento corto |
| Crítico (los tres) | `low` | 8 000 | Marcar casillas de una rúbrica es casi clasificar; B1 y B7 ya los hace el código |
| Reescritura | `low` | 10 000 | Misma invocación que el resumen |
| Guion | `medium` | 8 000 | Una sola llamada que pide el dueño: hay tiempo y la calidad del texto se nota |
| Variante | `medium` | 8 000 | Una sola propuesta, más su crítico |

`medium` es el valor por defecto de Opus 5.5. Peores casos por llamada con
la estimación de arriba (script de la revisión del 2026-10-15 sobre los
casos de `ai/eval` y la semana cargada de `ia-costos.test.ts`): en una
semana normal (21 a 23 publicaciones), resumen 0,29, crítico 0,23, guion
0,20 y variante 0,25 USD en Opus 5.5 (la reescritura, como el resumen), y de
0,25 a 0,37 si la llamada se repite en el respaldo; con 60 publicaciones de
texto mediano, de 0,20 a 0,36 en Opus 5.5 y hasta 0,45 en el respaldo.
Todo bajo el tope por llamada de 0,50 (`ia-costos.test.ts` lo exige en los
dos modelos); un tablero mucho más grande puede pasarlo y el tope lo detiene
antes de gastar. Si las cuatro llamadas del lunes llegaran a su tope de
tokens, sus peores casos sumarían ≈ 1,05 USD en una semana normal: el tope
no se pasa igual, porque se mira llamada por llamada con lo gastado de
verdad, y en el peor de los casos se frena la última (el crítico de la
reescritura). Si la evaluación (`npm run ai:eval`) muestra que el
crítico deja pasar propuestas flojas, se sube a `medium`; si el lote se
parte en una llamada por invocación, el resumen y la reescritura también.
La reescritura pasa a ser opcional: si no cabe en el tiempo, llega a un
tope o falla, la semana se guarda «listo» con las propuestas que ya pasaron
el crítico y la nota lo dice (antes la semana entera quedaba «fallido»).

**Riesgo abierto, el tiempo:** el lote hace de 2 a 4 llamadas seguidas en
una sola invocación. A unos 70–90 tokens por segundo, el resumen tarda
~40–90 s y cada crítico ~15–45 s: el resumen con su crítico cabe en 130 s;
la reescritura, casi nunca. A eso se suma la **compilación de la gramática**
del modo estricto: la primera petición con un esquema tarda más y la
gramática compilada se guarda 24 h desde su último uso; como el lote es
semanal, cada lunes el resumen, el crítico y la reescritura compilan en
frío. Una negativa con su respaldo suma otra llamada. Se mide en la primera
corrida real con `ai_runs.duration_ms` (y en los registros de la función).
La salida de fondo, para aprobar: una llamada por invocación (el estado en
la base y `pg_cron` que vuelve a despertar la función), o el plan Pro de
Supabase (400 s), o la API de lotes (mitad de precio, sin respaldo en el
servidor y con respuesta en minutos u horas).

### Gemini: imágenes y video (B8.1, verificado el 24-oct-2026)

Antes de escribir una línea de B8 se leyó la documentación oficial de Google
(precios y retiros actualizados el 22-oct-2026; facturación, el 28-sep; la
clave, el 6-oct). Cambió casi todo lo que el plan suponía:

| Tema | Lo que dice Google hoy | Qué cambia en B8 |
| --- | --- | --- |
| Modelos de imagen | Imagen está retirado (el último, `imagen-4.0-*-generate-001`, el 17-ago-2026). Los vigentes son de la familia «Nano Banana»: `gemini-nano-banana-2.1` (el recomendado; 1K, 2K y 4K), `gemini-3.1-flash-lite-image` (solo 1K), `gemini-3.1-flash-image` y `gemini-3-pro-image`. `gemini-2.5-flash-image` está por retirarse (la página de precios dice 2-oct-2026 y la de retiros, 15-mar-2027: no se usa) | B8.6 usa `gemini-nano-banana-2.1` en 1K |
| Precio de una imagen | `gemini-nano-banana-2.1`: 30 USD por millón de tokens de imagen, ≈ 0,034 USD por imagen 1K (0,050 en 2K). `gemini-3.1-flash-lite-image`, lo mismo en 1K. Sin capa gratis. La API de lotes cobra la mitad | Con 0,50 USD por semana salen ≈ 14 imágenes (4 propuestas con 3) |
| Modelos de video | Veo está retirado (Veo 3.0 el 30-jun-2026; las vistas previas de Veo 3.1 el 22-oct-2026). El vigente es `gemini-omni-1.1-flash` | B8.7 usa `gemini-omni-1.1-flash`, no Veo |
| Precio del video | ≈ 0,10 USD por segundo en 720p (1,50 USD por millón de tokens de entrada y 17,50 por millón de tokens de video). Sin capa gratis | Un video vertical de 8 s ≈ 0,80 USD: con 4 USD al mes, unos 5 |
| Cómo se llama | La documentación usa la **API de interacciones**: `POST https://generativelanguage.googleapis.com/v1beta/interactions` con `model`, `input` y `response_format`; la imagen vuelve en la misma respuesta, en base64. El video también, o con `delivery: "uri"` se consulta el archivo hasta que esté `ACTIVE` y se baja. No `generateContent` ni `predictLongRunning` + `operations/<id>`, como decía el plan | El cliente de `ai-media` se escribe contra `interactions`; el «poller» de B8.7 consulta el archivo, no una operación larga |
| Formatos | Imagen: `aspect_ratio` en `response_format` (1:1, 3:2, 2:3, 3:4, 4:3, **4:5**, 5:4, **9:16**, 16:9, 21:9 en `gemini-3.1-flash-lite-image`; en `gemini-nano-banana-2.1` la página solo muestra ejemplos) e `image_size` con K mayúscula (`"1K"`). Video: `aspect_ratio` `"9:16"` o `"16:9"`, `resolution` `"720p"` por defecto, sonido por defecto | 4:5 en `nano-banana-2.1`, a confirmar con la primera llamada; si no, `flash-lite` |
| La foto del plato | Se manda como parte de `input` (`{"type": "image", "mime_type": …, "data": <base64>}`); el video acepta `task: "image_to_video"`. Google no promete que el plato quede igual | Se mantiene la casilla «El plato se ve igual al real» antes de publicar |
| Marca de agua y reglas | Toda imagen y todo video llevan SynthID (invisible). Hay filtros de contenido; en la UE, Suiza y el Reino Unido no se aceptan fotos de menores, y no se aceptan personas reconocibles | Las reglas fijas del guion (personas inventadas y adultas) siguen |
| La clave | Va en la cabecera `x-goog-api-key` (o `?key=`). Google no documenta su forma (hay claves «standard» y de autorización): **no se valida con `^AIza…`**. Verificarla sin gastar: `GET /v1beta/models`. Restringirla a «Gemini API only» | `checkGoogleAi` lista los modelos; `integration_input_error` solo mira largo y caracteres |
| El tope en Google | Pagar exige una cuenta de facturación y **prepago** (mínimo 5 USD): con el saldo en 0 las llamadas fallan con HTTP 402, así que sin recarga automática es un tope duro. Además hay un tope mensual por proyecto (`Monthly spend cap`, experimental: puede pasarse unos 10 minutos) y el tope de la cuenta por nivel (250 USD en el nivel 1). No hay tope por clave | Recomendación al dueño: prepago de 5 a 10 USD **sin** recarga automática y tope del proyecto en 7 USD |

**Respuestas a Q-B8.1 (pregunta 13) con estos datos:** (a) el video, «copiar
prompt» primero: por API cuesta ≈ 0,80 USD cada 8 s y el modelo cambió hace
dos días; (b) las imágenes, sí: 0,50 USD por semana, 3 por propuesta, 1K;
(c) en Google AI Studio, prepago sin recarga automática (es el tope duro) y
el tope del proyecto en 7 USD; la clave, restringida a la API de Gemini y
cargada en Configuración → Integraciones (Vault).

Fuentes: [precios](https://ai.google.dev/gemini-api/docs/pricing),
[retiros](https://ai.google.dev/gemini-api/docs/deprecations),
[facturación](https://ai.google.dev/gemini-api/docs/billing),
[imágenes](https://ai.google.dev/gemini-api/docs/image-generation),
[video](https://ai.google.dev/gemini-api/docs/omni) y
[la clave](https://ai.google.dev/gemini-api/docs/api-key).

**Los prompts del guion (B8.4).** El paso «guion» devuelve, además de las
escenas, tres prompts de imagen (cada uno con la escena que ilustra:
normalmente el gancho, la recompensa y el cierre) y uno de video con el video
entero (`SCRIPT_TOOL`, `lib/ai/script-schema.ts`; la skill
`short-video-scripts` explica cómo escribirlos). Las **reglas fijas** no las
escribe la IA ni el equipo: `withMediaRules` (`lib/ai/media-rules.ts`) las
agrega al final de cada prompt cuando se usa (Gemini en B8.6 y B8.7,
«Copiar prompt» en el panel), una sola vez aunque el texto ya las trajera:

1. Las personas que aparezcan son inventadas y adultas: nadie real ni
   reconocible, ningún menor de edad.
2. Sin testimonios ni opiniones de clientes.
3. El plato es el de la foto: no cambian sus ingredientes, su forma, su
   tamaño ni su color, y no se le agrega nada.
4. Sin marcas, logos ni productos de otras empresas.
5. Sin texto escrito dentro de la imagen.

Un prompt vacío se quita y uno de una escena que no existe se lleva a la más
cercana antes de guardar (la base los rechazaría y se perdería el guion). El
peor caso del paso, con el esquema más largo, sigue bajo el tope por llamada
(`ia-costos.test.ts`, con `max_tokens` de 8 000).

**Qué cambia en el plan de cierre.** B8.5: `checkGoogleAi` verifica la clave
con `GET /v1beta/models` (sin costo) y `integration_input_error` para
`google` solo mira el largo y los caracteres. B8.6: `gemini-nano-banana-2.1`
en 1K por la API de interacciones, en 4:5 (si la primera llamada no lo
acepta, `gemini-3.1-flash-lite-image`). B8.7: `gemini-omni-1.1-flash` con
`delivery: "uri"`; el «poller» consulta el archivo hasta que esté `ACTIVE`, no
una operación larga, y el video sigue en «copiar prompt» hasta el piloto
(Q-B8.1 a). La clave de YouTube (H24) se sigue validando con `^AIza`: se
revisa con el mismo criterio en B8.5.

### Las imágenes con IA (B8.6, migración `20261026040000`)

El dueño pide una imagen para una escena del guion desde Marketing →
Contenido. La base decide y la Edge Function `ai-media` hace el resto:

1. **Pedir** (`ai_request_media`, con la sesión del dueño): la propuesta
   tiene que estar elegida (`aprobada` o `enviada`) y sin publicar, con un
   plato con foto y la escena con su prompt. Hasta 3 imágenes activas por
   propuesta; lo fallido y lo descartado no cuentan.
2. **Tomar** (`ai_media_context`): el pedido pasa a «generando» una sola vez,
   así dos invocaciones no pagan dos veces lo mismo.
3. **Reservar** (`ai_reserve` con `provider: "google"`): el peor caso de una
   imagen (0,0621 USD en 1K y 0,0789 en 2K: la foto y el prompt, hasta 3 000
   tokens de pensamiento y la imagen) va al tope semanal de las imágenes
   (B8.5), no a los de Claude. Si no cabe, la imagen queda «fallido» con el
   mensaje del tope y el freno queda en «Últimos frenos».
4. **La foto del plato** se baja del bucket de la carta (`menu-images`) por
   su ruta, con `storagePathFromUrl`. Nunca se pide una URL de afuera: una
   foto que no está en la carta deja el pedido «fallido» con el motivo.
5. **Llamar a Google** (`lib/ai/gemini.ts`, espejado a Deno):
   `gemini-nano-banana-2.1`, 4:5, el tamaño de Configuración → IA, el prompt
   con las reglas fijas al final y la foto. A Google solo salen la foto y el
   prompt. Se espera hasta 100 s.
6. **Revisar y guardar**: la última imagen de la respuesta, con su tipo real
   por los primeros bytes (no por lo que dice la respuesta), va al bucket
   privado `marketing-media` como `negocio/propuesta/pedido.png`.
7. **Anotar**: la reserva pasa a ser la corrida con lo que de verdad costó
   (entrada a 1,50, texto y pensamiento a 7,50 e imagen a 30 USD por millón).
   Sin el uso en la respuesta se anota el peor caso; un HTTP de error no se
   cobra (Google no lo cobra) y su motivo dice qué hacer (la clave, el
   prepago en 0, demasiadas llamadas); sin respuesta a tiempo, el peor caso.
   El pedido se cierra «listo» o «fallido» con el motivo.

**Sin clave**, en la pila local responde el simulado (una imagen fija de
40 × 50, con el uso de una imagen real) y en producción el pedido queda
«fallido» con «Falta la clave de Google». Lo colgado más de 15 minutos pasa
a «fallido» (`ai_media_fail_stale`, al pedir otra y con `process_queue`).

**La conservación (B8.8; desde D85, pregunta 52):** la limpieza diaria
(`receipt-cleanup`, que despierta `jobs_dispatch` también por estos
archivos) borra del bucket lo descartado a los 7 días del descarte, lo
publicado (la propuesta en «publicada») y todo video a los 365 y lo demás a
los 90 (`ai_media_to_remove` v2); la fila queda con `file_removed_at` y el
panel dice «Sin vista previa». Desde D85 cada imagen guarda la foto del plato
con que se pidió (`source_photo_url`, la anota `ai_media_context` v2 al
tomar el pedido) y el panel muestra, plegado, la foto, el prompt, el modelo,
el costo y hasta cuándo se guarda.

**Lo que se mandó y lo que volvió (D85, F-343):** cada llamada del lote con
reserva (resumen, crítico, reescritura, guion y variante, también la que no
sirvió y la del reintento) deja, después de anotar su gasto, su copia en
`ai_run_io` por `ai_save_run_io` (solo `service_role`: la Edge Function
`ai-weekly`, por `onIo` de `ledgerFor`): lo enviado (el paso, el modelo,
el esfuerzo, el tope de tokens, la herramienta, el largo del sistema y el
prompt tal como viajó) y lo que volvió (los argumentos de la herramienta, la
negativa o el motivo del final, con cada texto sin correos ni números de 7 o
más dígitos, `maskPersonalData`). La base rechaza un correo como red de
seguridad, guarda una sola copia por corrida y borra lo vencido a los 180
días en cada guardado. Si la copia falla, el paso sigue (el gasto ya quedó)
y la función lo registra sin el contenido. `npm run ai:week`, con la sesión
del dueño, no deja copia. Para las imágenes, lo enviado ya queda en
`proposal_media` (el prompt, la foto de entrada, el modelo y el costo).

**El video por la API (B8.7) queda para después del piloto.** La respuesta a
Q-B8.1 a fue «copiar prompt primero, API tras el piloto», y el plan hace B8.7
solo con esa respuesta en «API». Además, la documentación de Google (25-oct)
muestra el video de `gemini-omni-1.1-flash` como llamada síncrona (con
`delivery: "uri"` para archivos grandes), y la ejecución en segundo plano
solo está documentada para los modelos de texto; un reporte del foro de
desarrolladores dice que consultar un video en segundo plano falla. Sin la
clave para medir cuánto tarda (el worker corta a los 150 s), escribir el
consultor sería adivinar. Hoy Configuración → IA lo dice junto al modo del
video, y el video se produce con «Copiar prompt» y, desde D88, se sube hecho
a la propuesta («El video subido», abajo).

**En el panel** (`ProposalMedia` y `MediaTile`): cada escena con prompt tiene
«Pedir imagen»; cada imagen lista muestra su miniatura (URL firmada de 5
minutos), la casilla «El plato se ve igual al real» y «Descartar» (pregunta
antes y pide el motivo, que sirve para mejorar los prompts; R6: se marca y el
archivo se borra a los 7 días). Lo descartado queda plegado con su motivo.
Con imágenes listas aparece la casilla de la etiqueta y el aviso de lo que
falta para publicar.

**Publicar con imágenes** (`ai_decide_proposal` v3): cada imagen lista se
confirma o se descarta, y la etiqueta «Hecho con IA» se confirma (el dueño la
activa en cada red al publicar). Al marcarla publicada, la base agrega al
final del texto «Hecho con IA: imágenes generadas a partir de la foto real
del plato.», una sola vez y dentro de los 2200 caracteres. Lo publicado ya
no se toca: las imágenes se ven, sin botones.

### El video subido (D88, migración `20261030035000`)

El dueño pidió el video de Gemini (28-oct). Leído otra vez el 3-nov-2026 en
las páginas oficiales de Google (`https://aistudio.google.com/docs/deprecations`,
`…/docs/pricing` y `…/docs/omni`; las de `ai.google.dev/gemini-api/docs/`
redirigen ahí): Veo está apagado y su reemplazo, `gemini-omni-1.1-flash`,
cuesta ≈ 0,10 USD por segundo en 720p (17,50 USD por millón de tokens de
video, a 5 792 tokens por segundo; sin capa gratis), pero **no tiene un
parámetro para la duración de un video nuevo** (solo extensiones de 3 a 10 s,
hasta 40 s) y la generación rápida es síncrona (`background=false`). Sin la
duración no se conoce el peor caso que `ai_reserve` tiene que reservar antes
de llamar (un vertical de 8 s ya son ≈ 0,81 USD contra un tope mensual de 4),
y una llamada síncrona de duración desconocida no cabe con seguridad en los
150 s del worker: **el video por la API sigue apagado** (`ai_video_mode`
`api` no tiene efecto y Configuración → IA lo dice). Lo que sí se puede hoy,
sin costo, es subir el video hecho:

1. **Reservar** (`ai_request_media` con `p_mode: "subido"`, la sesión del
   dueño): la propuesta elegida sin publicar, con guion (no pide la foto del
   plato: el equipo puede grabarlo), un video activo por propuesta. La base
   devuelve la ruta `negocio/propuesta/pedido.mp4`.
2. **Subir** el MP4 (hasta 50 MB) al bucket privado `marketing-media`: la
   policy `marketing_media_admin_insert` deja al dueño subir solo a esa ruta
   (`ai_media_upload_allowed`). El navegador revisa antes el tipo y el peso,
   para avisar sin gastar la subida.
3. **Cerrar** (`ai_media_mark_uploaded`): la base mira el archivo que quedó
   en el almacén (`storage.objects`: que exista, su peso real de 1 byte a
   50 MB y el tipo `video/mp4` con que se guardó, que sale del tipo declarado
   al subir; el códec no se revisa), no la respuesta del navegador, y lo deja
   «listo» con lo que el dueño declaró en
   «Este video se hizo con IA» y costo 0. Si no llegó, no sirve o la
   propuesta ya no está elegida, queda «fallido» con su motivo y el cupo
   libre; el archivo que llegó queda descartado para la conservación. El
   panel llama a cerrar siempre, también si la subida falló.

**Publicar con video** (`ai_decide_proposal` v4): cada medio listo, imagen o
video, pide «El plato se ve igual al real» (o descartarlo); la etiqueta se
pide solo si algo listo es IA, y la línea que se agrega al texto nombra lo que
hay (`ai_label_line`): la de las imágenes de siempre, «Hecho con IA: video
generado con inteligencia artificial.» o la de los dos. Un video grabado por
el equipo, sin imágenes, se publica sin etiqueta ni línea. En el panel
(`VideoUpload` y `VideoTile`), el reproductor usa una URL firmada de una
hora (el reproductor pide sus partes mientras se mira) y el descarte pide su
motivo, como el de una imagen.

Pruebas: `verificar-ia-video-subido.sql` (sin la migración falla; atrapa
catorce mutaciones del frente y las de la verificación del 3-nov: la ruta
sin el estado de la propuesta, la ruta y el cierre sin el negocio),
`ia-video.test.ts`, `ia-medios.test.ts` (cambia por
D88: el video listo se firma y se agrupa) y la e2e `contenido-video.spec.ts`.

## 9. La carpeta `ai/`

| Ruta | Qué es |
| --- | --- |
| `ai/README.md` | Cómo funciona la carpeta, cómo se cargan las skills, cómo se cambian |
| `ai/skills/content-strategist/SKILL.md` | El estratega: lee el tablero y propone, con evidencia |
| `ai/skills/competitor-analysis/SKILL.md` | Cómo clasificar publicaciones y leer patrones de la competencia |
| `ai/skills/short-video-scripts/SKILL.md` | Guiones de video corto: gancho, retención, cierre, por plataforma |
| `ai/skills/purchase-advisor/SKILL.md` | Cómo redactar el porqué de una compra sin cambiar los números |
| `ai/rubric.md` | Rúbrica de calidad: bloqueantes y puntaje |
| `ai/business-profile.md` | La nota «perfil de marca vacío» que recibe el modelo mientras el dueño no llene el perfil (D87, F-344); los campos del perfil están en el §10 |
| `ai/examples.md` | Propuestas buenas y malas con el porqué |
| `ai/eval/README.md` | Formato del conjunto de evaluación y métricas |

Regla: una skill cambia por *pull request*, con la evaluación corrida y sin
empeorar las métricas. Las skills se escriben en español porque las lee el
equipo de marketing; los identificadores van en inglés.

## 10. Modelo de datos

```mermaid
erDiagram
  tenants ||--|| marketing_profile : describe
  tenants ||--o{ competitors : vigila
  competitors ||--o{ competitor_posts : publica
  competitors ||--o| competitor_profiles : "ficha (D87)"
  tenants ||--o{ weekly_briefs : recibe
  weekly_briefs ||--o{ marketing_proposals : contiene
  marketing_proposals ||--o| proposal_scripts : "guion"
  marketing_proposals ||--o{ proposal_versions : "versiones (B8.2)"
  marketing_proposals ||--o{ proposal_media : "imágenes (B8.6)"
  ai_runs ||--o{ proposal_media : "la generó (run_id)"
  ai_runs ||--o{ marketing_proposals : "la escribió (run_id)"
  tenants ||--o{ purchase_recommendations : recibe
  tenants ||--o{ ai_runs : registra
  ai_runs ||--o| ai_run_io : "lo enviado y lo recibido (D85)"
  marketing_profile {
    uuid tenant_id
    jsonb voice
    text audience
    text niche "D87"
    jsonb pillars
    jsonb never_say
    jsonb goals
    jsonb active_networks "D87"
    jsonb signature_dishes "D87"
    jsonb team
    timestamptz updated_at
    uuid updated_by
  }
  competitor_profiles {
    uuid competitor_id
    uuid tenant_id
    text sector
    text cuisine
    text price_range "bajo, medio, alto"
    numeric typical_price_usd
    jsonb signature_dishes
    jsonb delivery_apps
    numeric rating
    int rating_count
    text rating_source "google, tripadvisor, facebook, instagram, otro"
    text positioning
    text notes "no va a la IA"
    date observed_on
  }
  competitors {
    uuid id
    uuid tenant_id
    text name
    text platform
    text handle
    text source "api o manual"
  }
  competitor_posts {
    uuid id
    uuid competitor_id
    text url
    text post_type
    timestamptz published_at
    int views
    int likes
    int comments
    int shares
    int saves
    text caption_public
    text topic
    text hook_type
    text tone
  }
  weekly_briefs {
    uuid id
    uuid tenant_id
    date week_start
    text summary_3_lines
    jsonb evidence
    text status "pendiente, listo, fallido, sin_datos"
    text data_quality_note "D85: la nota de la IA sobre los datos"
  }
  marketing_proposals {
    uuid id
    uuid brief_id
    text title
    text format
    text hook
    text script_outline
    text best_time
    text effort
    uuid menu_item_id
    text why
    jsonb evidence
    int rubric_score
    text status "propuesta, aprobada, enviada, descartada, publicada"
    text decided_by
    text decline_reason
    jsonb result_metrics
    uuid variant_of
    uuid run_id "B8.2: la llamada de ai_runs que la escribió"
    text origin "B8.2: resumen, reescritura o variante"
    text ai_rejected_reason "B8.2: por qué la rechazó la rúbrica"
    timestamptz superseded_at "B8.2: la reemplazó rehacer la semana"
    timestamptz edited_at
    timestamptz chosen_at
    timestamptz published_at
    bool ai_label_confirmed "B8.6: la etiqueta Hecho con IA"
    text pillar "D85: lo que escribió la IA"
    text cta "D85"
    text business_reason "D85"
    text success_metric "D85"
    text_array platforms "D85: instagram, tiktok, facebook, youtube"
    text post_text "D85: el texto listo para pegar, hasta 2200"
  }
  proposal_scripts {
    uuid proposal_id
    jsonb scenes
    text caption
    jsonb hashtags
    int duration_s
    timestamptz edited_at
    jsonb image_prompts "B8.4: hasta 3, cada uno con su escena"
    text video_prompt "B8.4: las reglas fijas las agrega el código"
  }
  proposal_versions {
    uuid proposal_id
    text kind "proposal o script"
    int version "1 = la IA; luego, cada edición"
    jsonb content "la foto completa de lo que se edita"
    text author "ia o equipo"
    uuid created_by
  }
  proposal_media {
    uuid id
    uuid proposal_id
    text kind "imagen; video subido desde D88"
    int scene_index
    text prompt "copiado del guion al pedir"
    text status "pedido, generando, listo, fallido"
    text storage_path "marketing-media: negocio/propuesta/pedido.png o .mp4"
    numeric cost_usd
    uuid run_id
    bool looks_real "El plato se ve igual al real"
    bool made_with_ai "D88: lo declara el dueño al subir el video"
    timestamptz discarded_at "R6: se marca, con su motivo"
    timestamptz file_removed_at "la conservación: 7, 90 o 365 días (D85)"
    text source_photo_url "D85: la foto del plato con que se pidió"
  }
  purchase_recommendations {
    uuid id
    uuid tenant_id
    date week_start
    uuid inventory_item_id
    numeric suggested_qty
    numeric coverage_days
    text reason
    text status
  }
  ai_runs {
    uuid id
    uuid tenant_id
    date week_start
    text step
    text model
    int input_tokens
    int output_tokens
    numeric cost_usd
    numeric followup_usd "parte del crítico, solo en una reserva"
    text status "ok, fallido, tope, reserva"
    int duration_ms
    text note "por qué se frenó o no sirvió (fila 1.8)"
    text reserved_by "qué sesión abrió la reserva (fila 1.8)"
  }
  ai_run_io {
    uuid run_id "D85: pk, la corrida de ai_runs"
    uuid tenant_id
    jsonb payload_json "lo enviado: el paso, el modelo, el prompt tal cual"
    jsonb response_json "lo que volvió, sin datos personales"
    timestamptz created_at
    timestamptz expires_at "180 días; lo borra ai_save_run_io"
  }
```

`competitor_posts` no guarda el engagement ni el outlier: los calcula
`competitor_board_rows` al leer (`post_engagement` y la media más dos
desviaciones de las 8 semanas), y la recolección no trae miniatura.

### El perfil de marca y las fichas de la competencia (D87; migraciones `20261030030000` y `20261030032000`)

`ai/business-profile.md` era una plantilla con corchetes («[sector]», «[por
día]») que decía que el perfil vivía en `business_profiles` y se llenaba con
una entrevista que no existe; con la tabla vacía, eso recibía el modelo
(F-344). Desde D87 el archivo es la nota que recibe el modelo **solo** cuando
el perfil está vacío, y los campos viven en `marketing_profile`, con pantalla
en Configuración → Marketing:

| Campo | Qué es | Límites (los de `update_marketing_profile`) |
| --- | --- | --- |
| `voice` | Tres adjetivos, una frase que la marca sí diría y una que no | Hasta 3 adjetivos distintos de 2–30 caracteres; frases hasta 200 |
| `audience` | Quién compra y en qué momentos | Hasta 2000 caracteres |
| `niche` | El lugar del negocio en su mercado | Hasta 500 |
| `pillars` | Pilares de contenido | Hasta 6, de 2–80, sin repetir |
| `never_say` | Lo que la marca nunca dice o hace | Hasta 10, de 2–120 |
| `goals` | Metas | Hasta 5, de 3–160 |
| `active_networks` | Las redes en las que publica el negocio | `instagram`, `tiktok`, `facebook`, `youtube` (Facebook entra aquí y no en `competitors`) |
| `signature_dishes` | Platos insignia | Hasta 5 platos de la carta sin archivar; el nombre se copia de la carta al guardar (información conectada) y el porqué va hasta 160 |
| `team` | Una nota del equipo (quién graba, con qué y cuándo) | Hasta 300, guardada como `[{note}]` |

Guardar un cambio pide siempre el motivo y la reautenticación fuerte (S15;
el modelo es D56) y deja `marketing.profile_updated` con los campos que
cambiaron; por la API la tabla solo se lee (D55). Al modelo el perfil va sin
los `menu_item_id` (un uuid con 7 dígitos seguidos lo frenaba la guardia de
datos personales) y con los textos limpios (`profileForModel`).

Las **fichas de la competencia** (`competitor_profiles`, una por cuenta
vigilada de la competencia) las llena el dueño en Marketing → Competencia con
`save_competitor_profile`: sector y cocina (hasta 120), rango de precios,
precio típico de un plato principal (0–500 USD), hasta 10 platos destacados
con su precio, hasta 5 apps de domicilio escritas a mano (no hay lista
cerrada: no se puede verificar desde aquí qué apps operan hoy en Quito),
rating de 1 a 5 con un decimal y su fuente, cómo se presenta (300), notas
(1000) y el día en que lo vio (nunca futuro, en Quito). Sin búsqueda web, sin
scraping y sin IA (DR24). `ai_week_input` v5 manda las 20 vistas más hace
poco de las cuentas activas, de la competencia y sin archivar, **sin las
notas**; `buildPayload` deja 8 (eran 10 hasta la integración del lote 2a: con el esquema y la skill de D85, 10 fichas al máximo pasaban el tope por llamada en el modelo de respaldo), con 5 platos y 5 apps cada una, y los textos
limpios como las publicaciones (`competitorsForModel`, en `lib/ai/competitors.ts`, espejado en `_shared/ai`). Las skills todavía
no nombran el bloque `competitors`: cambiarlas exige la evaluación de los §9 y §12
con clave real. El informe imprimible está en
`/admin/marketing/competencia/imprimir` (la marca, las fichas y las
publicaciones del rango).

## 11. Costos

Precios de lista por millón de tokens al 2026-10: Opus 5.5 = 4 USD entrada /
20 USD salida; Haiku 5.5 = 0,10 / 0,50. Supuesto: 100 publicaciones de la
competencia por semana, 5 propuestas, 3 guiones.

| Paso semanal | Modelo | Costo aproximado |
| --- | --- | --- |
| Clasificar 110 publicaciones con portada | Haiku 5.5 | 0,03 USD |
| Resumen y 5 propuestas con evidencia | Opus 5.5 | 0,30 USD |
| Pasada de crítico | Opus 5.5 | 0,15 USD |
| 3 guiones completos | Opus 5.5 | 0,25 USD |
| Razón de las compras | Haiku 5.5 | 0,01 USD |
| **Total por negocio y semana** | | **≈ 0,75 USD** (≈ 0,40 con lotes) |

Desde DR24 las dos filas de Haiku no se gastan: la clasificación la hace el
formulario y la razón de las compras, una plantilla (`purchaseReason`). El
total estimado baja en esos 0,04 USD.

| Escenario | Al mes |
| --- | --- |
| 1 negocio | 2 a 4 USD |
| 10 negocios | 20 a 40 USD |
| 100 negocios | 200 a 400 USD |

**Con el pensamiento siempre activo (2026-10-15):** el pensamiento se cobra
como salida y la tabla de arriba se hizo sin él. Estimación con los
esfuerzos de §8 (a confirmar con `ai_runs` después de la primera corrida
real): el lote del lunes ≈ 0,25–0,40 USD sin reescritura y ≈ 0,45–0,70 con
ella; cada guion ≈ 0,08–0,15; cada variante, con su crítico, ≈ 0,20–0,35.
Como el tope semanal mira el peor caso de cada llamada antes de hacerla,
con 1 USD por semana, después de un lote con reescritura quedan para unos
dos guiones. Desde la revisión del 2026-10-15 cada intento de la variante
(también el reintento y el respaldo) empieza solo si después cabe su crítico
(≈ 0,48 USD de peor caso entre las dos en una semana normal), y su reserva en
la base incluye el peor caso del crítico: otra invocación no le quita el
lugar mientras corre. Si no caben, se frena sin gastar y el panel dice que
fue el tope, no que la variante salió floja. Queda una ventana de
milisegundos entre que se anota la variante y se reserva el crítico: si otra
invocación gasta justo ahí, el crítico choca con el tope y la variante pagada
se descarta (el tope nunca se pasa). Lo mismo vale para la reescritura y su
crítico. La parte del crítico va en su propia columna de la reserva
(`ai_runs.followup_usd`): si la reserva queda huérfana (la función murió, el
registro del gasto falló o se cortó `npm run ai:week`), esa parte deja de
contar a los 10 minutos, porque ese crítico nunca corrió. Antes una variante
huérfana dejaba apartados ≈ 0,48 USD toda la semana en vez de ≈ 0,24, y una
reescritura ≈ 0,52 en vez de ≈ 0,29: con 1 USD, una sola dejaba la semana sin
saldo.
El máximo que fijó el dueño (1,50) lo hace cumplir la base
(`validate_app_setting` y `ai_weekly_cap`), y lo gastado se cuenta por la
semana real de Quito, con lo de todas las invocaciones (§8). **Tope mensual
(fila 1.8, 2026-10-15):** el dueño fijó además 6 USD por mes, también en
Configuración → IA desde B8.5 (`ai_monthly_budget_usd`, de 0 a 6, con centavos;
`ai_monthly_cap_max`), contado por el mes calendario de Quito: un mes toca 5
o 6 semanas, así que con 1 USD por semana no pasa de 6, pero con el semanal
en 1,50 podría llegar a 9, y el mensual lo frena en 6. Ninguna llamada puede
pasar ninguno de los dos: `ai_reserve` mira los dos con el mismo candado y,
si se pasan los dos, dice el mensual (que no se libera el lunes). Marketing →
Contenido muestra ese mismo gasto y esos mismos topes («Gasto de la IA esta
semana: X de Y · este mes: A de B», `ai_budget_status`) y, junto al estado de
la semana, por qué se detuvo la IA en su última corrida (`ai_runs.note`, o
que se cortó sin anotar su costo); el costo de cada semana del historial es
lo anotado a esa semana. El tope se
cumple mientras el peor caso estimado de cada llamada acote lo que cobra el
proveedor: la estimación de tokens de entrada todavía no se midió con
`count_tokens`. Bajar el
`max_tokens` del crítico (8 000 con esfuerzo «low») abarataría su reserva,
pero se decide con los `output_tokens` reales de `ai_runs`: si queda corto,
el crítico corta y la semana falla.

**El texto listo y la red (D85, 30-oct):** cada propuesta del resumen pide
ahora también sus redes y `post_text` (de 300 a 900 caracteres que pide la
skill, hasta 2 200 que guarda la base): con 5 propuestas son ≈ 1 300 tokens
más de salida en el paso «resumen» (≈ 0,03 USD con Opus 5.5) sobre su
`max_tokens` de 10 000. No se subió: se mide con los `output_tokens` de
`ai_runs` en la primera corrida real y, si queda corto, se sube a 12 000
(≈ +0,04 USD de peor caso por llamada). Guardar lo enviado y lo recibido
(`ai_run_io`) no llama a la IA: no cuesta tokens; ocupa ≈ 50–100 KB por
corrida del resumen (el tablero) y unos 15 MB en los 180 días que se guarda.

**La traducción de la carta (B7.2, 24-oct).** La cola de traducción del
servidor (`docs/20`, «La cola de traducción en el servidor») llama a la IA
con **Haiku 5.5** (`claude-haiku-5-5`: 0,10 USD por millón de tokens de
entrada y 0,50 de salida con prompts de hasta 100 000 tokens; caché 1,25× y
0,1×), esfuerzo «low» y sin modelo de respaldo ante una negativa (el
respaldo de Opus costaría 40 veces más: el texto vuelve a la cola). Pasa por
el mismo camino que el lote (`runStep`, `ai_reserve`, `ai_log_run`), con el
paso `translate` y su tope propio de 0,50 USD al mes además del semanal y el
mensual. Un plato con descripción, combo y aviso cuesta como mucho 0,0006 USD
en una tanda de seis platos (peor caso, `translate-batch-pure.test.ts`); lo
típico es la mitad. La carta entera (59 platos) cuesta ≈ 0,04 USD.

**Los textos de la interfaz (B7.6, 24-oct).** `npm run i18n:completar --
--engine ai` usa la acción `texts` de la misma función, con la sesión del
dueño: Haiku 5.5, esfuerzo «low», sin respaldo, hasta 20 mensajes por
llamada a los cinco idiomas que no se escriben a mano. El paso
`translate_texts` cuenta en el tope de la traducción (0,50 USD al mes) además
del semanal y el mensual. Cada texto cuesta como mucho 0,00015 USD en los
cinco idiomas (peor caso, `traducir-textos.test.ts`); los 3 591 del panel
que siguen en inglés, ≈ 0,54 USD en el peor caso y ≈ 0,20 USD en lo real
(`docs/20`, «Completar los idiomas»). El script tiene además su propio
`--max-usd`.

**Configuración → IA y los topes por proveedor (B8.5, 24-oct).** Las claves
(Anthropic para el texto, Google para las imágenes y el video), los topes y el
gasto están en su propia pestaña de Sistema (antes las claves estaban en
Integraciones y los topes en Marketing). Cada corrida anota su proveedor
(`ai_runs.provider`) y cada uno frena con lo suyo (Q-B8.2):

| Tope | Rango | Sin valor | Qué cuenta |
| --- | --- | --- | --- |
| Claude por semana (`ai_weekly_budget_usd`) | 0 a 1,50 | 1 | Lo de Claude en la semana de Quito |
| Claude por mes (`ai_monthly_budget_usd`) | 0 a 6 | 6 | Lo de Claude en el mes de Quito |
| Traducción por mes (`ai_translation_monthly_cap_usd`) | 0 a 0,50 | 0,50 | El paso `translate`, dentro de los dos de Claude |
| Imágenes por semana (`ai_image_weekly_budget_usd`) | 0 a 0,50 | 0,50 | El paso `imagen` de Google |
| Video por mes (`ai_video_monthly_budget_usd`) | 0 a 4 | 0 | El paso `video` de Google por la API, que sigue apagado (D88); subir el video hecho no cuesta |

Lo de Google no le quita lugar a Claude ni al revés (`ai_spent_since(desde,
proveedor, paso)`), y la pestaña muestra los seis montos de
`ai_budget_status` con su barra (los cinco topes y el **total del mes**,
todo junto) y los últimos frenos (`ai_recent_stops`). La clave de Google no se
valida por su forma: `checkGoogleAi` lista los modelos (sin costo) antes de
guardarla, con la clave en la cabecera. Además se elige cómo se hace el video
(`ai_video_mode`: copiando el prompt, de fábrica, o por la API) y el tamaño de
las imágenes (`ai_image_size`: 1K o 2K). El tope duro en Google sigue siendo
el prepago sin recarga automática y el tope del proyecto en 7 USD (§8).

Para desarrollar y probar, 10 USD de saldo cubren varias semanas. Lo que hay
que hacer cuando llegue la Fase C: cuenta de desarrollador en
`console.anthropic.com`, saldo, clave de API guardada **solo** como secreto
del servidor.

## 12. Evaluación

| Métrica | Cómo se mide |
| --- | --- |
| Rúbrica | % de propuestas que pasan todos los bloqueantes a la primera; puntaje medio |
| Aceptación | aprobadas ÷ propuestas, por semana |
| Rendimiento | comentarios y vistas de lo publicado contra el promedio previo del negocio |
| Compras | MAPE entre cantidad recomendada y consumo real |
| Tiempo del analista | minutos por semana antes y después |
| Costo | USD por semana por negocio (`ai_runs`) |

El **conjunto de evaluación** (`ai/eval/`) guarda semanas reales
anonimizadas (perfil, tablero, historial) y, para cada una, el veredicto de la
rúbrica y las decisiones del equipo. Un cambio de skill se corre contra todas
las semanas guardadas y se compara: si baja el puntaje o la aceptación
esperada, no entra. Un juez automático (el mismo modelo con la rúbrica)
califica; una muestra se revisa a mano.

## 13. Fases del módulo

| Fase | Qué se hace | Hecho cuando | Esfuerzo |
| --- | --- | --- | --- |
| **A · Conocimiento y diseño** (hecha) | Skills v1, rúbrica, perfil de negocio, ejemplos, formato de evaluación, este documento | El autor (y si se puede, una persona de marketing) leyó y aprobó las skills y la rúbrica | 1 a 2 sesiones |
| **B · Datos y números** (hecha el 2026-10-11, H21) | Migración con las tablas del módulo (RLS, `tenant_id`), captura asistida en el panel, SQL de engagement y outliers, SQL de demanda y cobertura, pruebas de integración | Con 20 publicaciones cargadas a mano el tablero muestra outliers y la recomendación de compras sale de SQL con datos reales | 2 sesiones |
| **C · El cerebro** (H22; en código el 2026-10-11, falta la corrida real) | `lib/ai` con adaptador, esquemas, cuatro funciones, crítico, registro de costo; script manual `npm run ai:week`; harness de evaluación | Con los datos de B produce resumen y 3 a 5 propuestas que pasan la rúbrica por menos de 1 USD, y la evaluación corre | 2 a 3 sesiones |
| **D · Automatización y panel** (H23) | Cron semanal, panel Marketing (resumen, tablero, propuestas con aprobar/descartar/variante, guiones, compras, historial, costo), aviso por correo | Un lunes corre solo y el equipo decide desde el panel | 3 sesiones |
| **E · Fuentes oficiales** (H24, flotante) | Recolectores de Instagram Business Discovery y YouTube Data API, app de Meta, solicitud académica a TikTok, retención de datos | El recolector trae la semana sin intervención | 2 sesiones + trámites |
| **F · Evaluación y cierre** (en paralelo desde H23) | 4 a 8 semanas de uso real, métricas, retro mensual de skills, capítulo de tesis | 8 semanas de datos y el capítulo escrito | en paralelo |

**Relación con el plan general.** Desde el 2026-10-09 el orden lo fija la hoja
de ruta (`docs/21`): B es H21, C es H22, D es H23 (ahí empieza la F) y E es
H24, flotante porque depende de los trámites. La fase 1 del plan de
remediación (`docs/12`, seguridad explotable), que D necesitaba antes de
correr en producción, ya está ejecutada. Las consultas sueltas de marketing
(qué se vende, qué día, a qué hora) **no usan IA**: se calculan con código en
H11 y en el Explorador de H12 (decisión del 2026-10-09); la única IA de pago
sigue siendo el lote semanal. El multi-tenant puede llegar después: las
tablas del módulo nacen con `tenant_id` y un tenant por defecto.

## 14. Riesgos y ética

| Riesgo | Mitigación |
| --- | --- |
| Scraping y bloqueo de cuentas | Prohibido por diseño; solo APIs oficiales y captura asistida |
| Datos de personas que comentan | No se almacenan; solo agregados y texto público de marcas |
| Propuestas genéricas o que copien a la competencia | Perfil del negocio obligatorio, rúbrica con criterio de originalidad, evidencia como inspiración y no plantilla |
| Alucinaciones | Salida estructurada; el sistema verifica que cada evidencia exista; sin evidencia no hay propuesta |
| Propuestas que dañen el margen o infrinjan normas | La rúbrica bloquea descuentos sin margen, alcohol a menores y afirmaciones de salud o alérgenos no verificadas |
| Dependencia del proveedor de IA | Adaptador de proveedor; el módulo funciona sin IA (tablero y compras siguen) |
| Costo descontrolado | Topes por negocio y semana (de 0 a 1,50 USD) y por mes (de 0 a 6 USD, fila 1.8), cuidados en la base: cada llamada reserva su peor caso antes de hacerse, solo la sesión que la abrió la cierra (no otra del mismo dueño) y lo gastado es el de la semana real y el del mes calendario de Quito; tope por llamada; registro por corrida con el motivo de cada freno; caché |
| Calidad que se degrada con el tiempo | Conjunto de evaluación y retro mensual con motivos de rechazo |
| Un video subido que no diga que es IA, o uno del equipo con una etiqueta falsa (D88) | El dueño declara al subirlo si se hizo con IA (la casilla nace marcada: olvidarla deja una etiqueta de más, no una que falte) y queda en la bitácora; la línea «Hecho con IA» nombra lo que hay; publicar pide «El plato se ve igual al real» también en el video |
