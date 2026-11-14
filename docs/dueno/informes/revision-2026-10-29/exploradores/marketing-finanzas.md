# Explorador «marketing-finanzas» (plan maestro, 29-oct madrugada)

> Informe de solo lectura de un agente Fable/Opus del flujo de planificación. Lo que dice se verifica antes de darlo por hecho (plan, §14.6).

# Scout «marketing-finanzas»: informe (solo lectura, 28-oct-2026)

## 0. Método y límites
- Leí código, docs y migraciones. Para el SQL vigente usé `node scripts/sql-vigente.mjs` (solo lee `supabase/migrations/`). Las Edge Functions las leí con `git show HEAD:` y `git grep HEAD`: no abrí `supabase/functions` del árbol de trabajo. Los tipos de la base los saqué de `git show HEAD:lib/database.types.ts`, porque el archivo del árbol está a medio cambiar por F-247.
- No me conecté a ninguna base. No corrí tsc, lint, pruebas ni build. No toqué ningún archivo del repo. No leí el Excel del contador (no es de este frente).
- Lo marcado **(sin verificar)** necesita una consulta a la base local o la documentación oficial.
- Para la búsqueda web usé la referencia del skill `claude-api` (caché del 06-oct-2026).

---

## 1. Finanzas → Resumen: el bloque «Con el stock actual podrías generar…»

### 1.1 Dónde vive (no es una función SQL)
| Pieza | Archivo |
|---|---|
| La página lo dibuja siempre, sin mirar si quien entra es el dueño | `app/admin/(panel)/finanzas/page.tsx:44,71` |
| Componente `StockSection` (máximo 15 filas) | `components/admin/finance/summary/OverviewSections.tsx:167-240` |
| Lectura: 4 consultas directas con RLS (`inventory_items`, `menu_items`, `recipes`, `expenses`) | `lib/finance.ts:200-224` (`fetchStockProjection`) |
| Cálculo en TypeScript | `lib/finance-totals-pure.ts:106-154` (`stockProjection`) y `lib/finance-pure.ts:18-28` (`monthlyBurn`) |
| Textos | `messages/es.json:2985-2998` (`admin.finance.summary.stock`) |
| Documentación | `docs/04-inventario-recetas.md:137-157`, `docs/05-finanzas.md:131` |
| Prueba | `tests/unit/finanzas-lib.test.ts:239-261` |

La fórmula actual es esta. Por plato: `posibles = min(floor(stock/cantidad))` sobre su receta base (sin variantes ni combo, F-133). El precio es `price`, o el promedio simple de las variantes. El potencial es la suma de `posibles × precio` de todos los platos. Gasto mensual = `monthlyBurn` (restaurante y hogar). Cobertura = potencial ÷ (restaurante + hogar).

Además, `financeSummary` usa `stock.monthlyExpensesRestaurante` como «fijos del mes» (`app/admin/(panel)/finanzas/page.tsx:53`, `lib/finance-summary-pure.ts:106-134`). Por eso los fallos de `monthlyBurn` también mueven la **Meta del mes** y la **Salud financiera**.

### 1.2 ¿Son correctas las cifras? No. Hallazgos verificados en el código
1. **El potencial cuenta varias veces los insumos compartidos (gravedad sugerida: Media, muy visible).**
   - Cada plato se calcula como si tuviera todo el stock para él solo, y después se suman todos los platos.
   - La propia prueba lo muestra (`tests/unit/finanzas-lib.test.ts:240-261`): hay 10 unidades de i1, el Rack usa 2 y la Hamburguesa 4. La prueba espera 25. Lo máximo que de verdad se puede preparar es 20: 3 Rack y 1 Hamburguesa.
   - En la semilla, `lib/demo/recipes.ts:36-105` reparte el mismo `BURGER_BASE` (pan, queso, tocino, lechuga) entre 7 o más hamburguesas, y «Papas» entre 10 o más platos (líneas 50-78 y 122-123). Con la base sembrada, el potencial puede salir **varias veces** más alto de lo posible.
   - El texto «Estimado vendiendo todo lo posible» promete algo que no se cumple.
2. **El precio y la receta no hablan del mismo plato (Media).**
   - El precio es el promedio de las variantes, pero los «posibles» salen de la receta base. Ejemplo de `supabase/seed.sql:137`: Oveja Negra cuesta 5,50 / 7,00 / 8,50 (normal, doble, triple). Se cobra 7,00 (+27 %) por cada unidad calculada con la receta de una sola carne.
   - Además la regla de recetas se repite en TypeScript, en lugar de usar `recipe_lines_for` (la única fuente desde F-133, `docs/04:106-120`). CLAUDE.md pide «sin duplicar reglas de negocio».
3. **Usa el precio con IVA (Media).**
   - El resto de Finanzas quita el IVA. El antecedente es F-209: `finance_budget_report` v4 usa la proporción `net_sales/gross_sales` (migración `20261027600000`). El bloque compara ventas con IVA (que se le deben al SRI) contra los gastos.
4. **`monthlyBurn` no mira las fechas (Media).**
   - No usa `start_date` ni `end_date`: `lib/finance-pure.ts:18-28`. En cambio `amountOnDay` sí las respeta (líneas 31-36 y 59-60).
   - El formulario sí guarda una fecha de fin (`components/admin/ExpenseForm.tsx:84`).
   - Resultado: un gasto que ya terminó, o que todavía no empieza, infla el «Gasto mensual», la Meta del mes y la Salud financiera. Ninguna prueba cubre `end_date` en `monthlyBurn` (`tests/unit/finance-pure.test.ts:76-88`).
5. **La cobertura no cuadra con las decisiones del dueño (Media/Baja).**
   - (a) **No cuenta la nómina.** La decisión F-212 (27-oct) dice que los sueldos van solo en RRHH; la meta y el punto de equilibrio ya la suman, el bloque no.
   - (b) **Mezcla el hogar en un número del negocio**, contra ETI-07.
   - (c) **El hogar sale aunque no sea el dueño.** `StockSection` muestra «Gasto mensual hogar» a cualquiera con `finance.view` (`OverviewSections.tsx:184`). Por RLS, ese usuario no lee los gastos del hogar (`supabase/migrations/20261027260000_hogar_fuera_de_finanzas.sql:22-27`), así que ve **0 USD** y una cobertura distinta a la del dueño. Las otras dos secciones sí esconden el hogar (`page.tsx:67-70`). No filtra datos, pero es incoherente con DR34 y F-150.
6. **Platos inactivos o archivados (Baja, sin verificar en datos).**
   - `fetchStockProjection` lee `menu_items` sin `is_active` ni `archived_at` (`lib/finance.ts:206`). La pantalla de Inventario sí filtra `is_active` (`lib/inventory.ts:41`).
   - Si un plato archivado conserva su receta, entra en el potencial.
7. **Un fallo se ve como pantalla vacía, contra la regla C11 (Baja).**
   - `fetchStockProjection` no revisa `.error` y no tiene `degraded`. Si falla, sale el mensaje «Configura recetas…».
   - Igual pasa con `fetchExpenseBreakdown`, que ignora el error de `expenses` (`lib/finance.ts:116-124`), y con `fetchPayrollEstimate`, que devuelve 0 si falla (líneas 231-241). La regla C11 está en `docs/00:200`.
8. **La tabla corta en 15 filas (Baja).** El total suma todos los platos y no avisa cuántos quedan fuera (`OverviewSections.tsx:167,207`).
9. **La documentación se desvió (Baja).**
   - `docs/05:131` lo llama «Valor del inventario parado» (no lo es: es venta a precio de carta). El valor a costo es `stockValue` en Inventario.
   - `docs/04:157` habla de «meses», pero la pantalla muestra «× gastos».

### 1.3 Dónde viven Inventario y Stock
- **Inventario:** `app/admin/(panel)/inventario/page.tsx` y `movimientos/page.tsx`. Componentes en `components/admin/inventory/`. Lectura en `lib/inventory.ts` (insumos, platos activos y recetas: ya trae todo lo que el bloque necesita). Reglas en `lib/inventory-pure.ts` (`stockLevel`, `computedMinimums`, `stockValue` a costo promedio). La entrada la controla `SectionGate` con `inventory.view` y la escritura pide `inventory.manage`.
  - Hoy **no tiene barra de pestañas**: solo un enlace a «Movimientos». El patrón para agregarla es `SectionTabs` con `buildSectionTabs`, como `components/admin/FinanzasNav.tsx`.
- **Gastos → Stock** (`app/admin/(panel)/gastos/stock/page.tsx`) es el **registro de compras**, no el inventario.
- **Marketing → Compras** ya calcula, con lo que cada pedido descontó, los días de cobertura, la demanda diaria y la compra sugerida por insumo (`inventory_coverage_rows`, `20261027240000:1394`; solo el dueño).

### 1.4 Opciones para decidir dónde va
- **Restricción:** la cobertura contra gastos mezcla datos financieros y el hogar (DR34). No puede mostrarse a quien solo ve Inventario.
- **Opción recomendada (la decisión es del planificador):**
  - **Una sola función SQL**, que use `recipe_lines_for` y el guardia adecuado.
  - **Inventario, pestaña «Producción posible»:**
    - por plato, «porciones si solo se preparara ese plato» (no se suman);
    - una cifra que sí se puede lograr, por la mezcla de ventas de las últimas N semanas: el mayor k tal que k × consumo de la mezcla ≤ stock de cada insumo. Da «alcanza para D días o $X sin IVA; el primero en acabarse es Y», coherente con `inventory_coverage_rows`;
    - opcional: costo del stock a costo promedio y margen posible.
  - **Finanzas → Resumen:** solo una tarjeta compacta que enlace a esa pestaña. La cobertura se calcula sobre fijos del mes + nómina, sin el hogar; el hogar va en una línea aparte, solo para el dueño. La venta va sin IVA y `monthlyBurn` debe respetar las fechas.
- **Impacto en pruebas:**
  - `finanzas-lib.test.ts` exige el 25 imposible. Cambiarla pide una decisión registrada, por la regla «las pruebas no se ajustan».
  - Ninguna e2e mide el bloque.

---

## 2. Mapa de calor en Finanzas

### 2.1 Lo que ya existe
- **Marketing → Días y horas** (`app/admin/(panel)/marketing/dias-horas/page.tsx`, `components/admin/marketing/Heatmap.tsx`, `mkt_sales_heatmap` en `20261016080000:682` sobre `mkt_orders` en `20261011000000:149`).
  - Es una cuadrícula de día × hora dibujada en el servidor, con `color-mix(var(--ojo-gold) a%)`.
  - Mide **unidades y pedidos**, no dinero. Usa la fecha `created_at`, no `order_sale_at`.
  - Solo la ve el dueño (`is_admin`).
  - No tiene filtro de sucursal ni normaliza por cuántas veces cae cada día de la semana en el rango.
  - El valor solo aparece en `title`: sin leyenda ni tabla accesible.
  - La e2e depende de `data-testid="heatmap"` (`tests/e2e/marketing.spec.ts:36`).
- **Marketing → Explorador** (`mkt_explore`) ya puede cruzar día de la semana × hora × «revenue», pero suma `order_items_sold.subtotal` por `created_at` y también es solo del dueño.
- **Marketing → Sectores** es el mapa geográfico (MapLibre, k-anonimato): el «mapa de calor de envíos» de `docs/15:22` ya existe.

### 2.2 Hoy conviven tres definiciones de «ventas»
| Dónde | Qué suma | Por qué fecha |
|---|---|---|
| Finanzas: `daily_points` (`20261027600000:24`) y `finance_projection` | `total − service_charge` de pedidos no cancelados | `order_sale_at` (la fecha de la reserva si es reserva) |
| Marketing: `mkt_explore` y `mkt_sales_by_item` | `subtotal` de las líneas «normal» | `created_at` |
| Lote de la IA: `ai_week_input` | `subtotal` de **todas** las líneas | `created_at` |

Un mapa de calor de Finanzas debe usar la definición de Finanzas, para cuadrar con el Resumen y el Diario.

### 2.3 Datos disponibles
- En `orders`:
  - `created_at`, `reservation_at` (dentro de `order_sale_at`);
  - `paid_at`, que fija el trigger del servidor (`docs/02:6561`);
  - `branch_id`, obligatorio desde 8.2;
  - `channel` real (dine_in, takeaway, delivery, web), `order_type`, `total`, `service_charge` y `payment_status`.
- Otras fuentes:
  - `order_items_sold` (línea `normal`, `20261016080000:19`);
  - `business_hours` (día, abre, cierra, cerrado; por negocio, no por sucursal);
  - `inventory_movements` (las mermas por hora);
  - `daily_points`, por día.
- La semilla reparte los pedidos con pesos por hora y respeta `business_hours` (`lib/demo/calendar.ts:48-121`): la base local va a mostrar patrones.

### 2.4 Convenciones de gráficos del repo
- Recharts 3 con carga diferida (`components/admin/charts/*Lazy.tsx`, `next/dynamic` con `ssr:false` y un hueco del mismo alto).
- Colores: `BRAND_COLORS` (`lib/brand.ts:35-49`) solo para Recharts; en lo demás, tokens `--ojo-*` y nunca hex (`docs/07:295,527`).
- Las tablas se desplazan de lado dentro de su caja (`docs/07:541`).
- Texto `admin.*` en `es` y `en`.
- Un fallo se avisa con `LoadErrorAlert` o `MarketingDegraded` (regla C11).

### 2.5 Definición recomendada
1. **Vista principal, «¿Cuándo vendo?»:** día (lunes a domingo, hora de Quito) × hora, por `order_sale_at`.
   - Métricas: ventas (`total − service_charge`, igual que `daily_points.revenue`), pedidos y ticket promedio. Opcional: «promedio por día», que divide por cuántas veces cae ese día de la semana en el rango.
   - Rango por defecto: 8 semanas, como `finance_projection`.
   - Filtros: sucursal, tipo y canal.
   - Eje de horas acotado con `business_hours`.
   - Nueva RPC, por ejemplo `finance_sales_heatmap(p_from, p_to, p_filters)`: con `finance_guard()`, `security definer`, `search_path` fijo, `revoke` a public y anon, y respuesta `{ok, data, sample}`.
   - Invariante de cuadre: la suma de las celdas = la suma de `daily_points.revenue` del mismo rango (agregarla a `verificar-finanzas.sql`).
2. **Vista secundaria, calendario día a día:** sin SQL nuevo (`fetchDailyPointsResult`). Al tocar un día se abre el `DayDetailModal` que ya existe (`components/admin/finance/ClickableDayStat.tsx`).
3. **Componente:** sacar un `HeatGrid` compartido de `Heatmap.tsx`, con leyenda, tabla accesible (`th scope`, valor visible al enfocar) y `overflow-x-auto`. Marketing pasaría a usarlo.
4. **Pestaña nueva en Finanzas** (`lib/finance-advanced-pure.ts:12-23`). Ojo: `tests/unit/roles-y-permisos.test.ts:104-110` exige 10 y 9 pestañas, y el hogar al final. Cambiar esa prueba pide una decisión registrada.

---

## 3. Marketing e IA

### 3.1 Qué existe de punta a punta (verificado)
- **Recolección:**
  - El cron `sources-weekly` corre los lunes a las 05:30 de Quito (`20261013230000:352`). La Edge Function `sources-collect` (HEAD) trae YouTube Data API v3 e Instagram Business Discovery. Sin clave usa un simulado local. Pide likes, comentarios, tipo y caption, **sin `media_url` ni miniatura** (`git show HEAD:.../instagram.ts:63-65`).
  - La captura asistida y las cuentas se escriben directo con RLS (`lib/services/competition.ts`). Plataformas posibles: instagram, tiktok y youtube; **no hay facebook** (`lib/competition-pure.ts:9`).
  - El tema, el gancho y el tono los pone el formulario (DR24, `docs/21:3015`); los que llegan por la API quedan vacíos.
- **Medición en SQL:** `competitor_board_rows` calcula el engagement (`post_engagement`) y marca un outlier si supera media + 2σ en 8 semanas, con n ≥ 5.
- **Lote:** el cron `ai-weekly` corre los lunes a las 06:00 de Quito (`20261013220000:566`), o el botón «Preparar».
  - La Edge Function `ai-weekly` (HEAD) llama a `ai_week_input` y arma el payload (`lib/ai/payload.ts`).
  - Hace el resumen con Opus 5.5 (`lib/ai/brief.ts:191`), comprueba la evidencia B1, pasa el crítico, reescribe una vez y guarda con `ai_save_week`.
  - Al final manda un correo de texto (`lib/ai/notice.ts`).
- **Guion y variante:** acciones `script` y `variant` (cupo de 5 y 3 por semana).
- **Imágenes:** `ai_request_media` → Edge Function `ai-media` (HEAD) → Gemini `gemini-nano-banana-2.1` (4:5, 1K o 2K), con la foto del plato tomada del bucket `menu-images` por su ruta (nunca de una URL de afuera) → bucket privado `marketing-media`.
- **Topes y gasto:** `ai_reserve` y `ai_log_run`, por proveedor y paso. Configuración → IA tiene las claves en Vault, los topes, el modo del video, el tamaño de imagen y el gasto (`app/admin/(panel)/configuracion/ia/page.tsx`).
- **Pruebas:** hay unitarias `ia-*.test.ts`, e2e `contenido*`, `competencia` y `configuracion-ia`, y los SQL `verificar-ia-*.sql`.

### 3.2 Qué recibe la IA
- **Claude recibe solo texto.**
  - En el sistema: las skills de estratega, competencia, ejemplos y rúbrica, el perfil y la regla de entrega (`lib/ai/skills-pure.ts:45-66`).
  - En el mensaje: el JSON de la semana, que lleva el perfil **otra vez**, hasta 120 publicaciones, los 10 platos más vendidos, 10 alertas de stock y la calidad del dato (`lib/ai/payload.ts:70-148`; `lib/ai/weekly.ts:177-190`).
  - **No recibe imágenes**, ni de la competencia ni de los platos.
  - Tampoco recibe historial de decisiones, margen ni zonas, aunque `docs/16 §7` (paso 4) dice que sí.
- **El perfil de marca no tiene pantalla.**
  - La tabla `marketing_profile` (`20261011120000:101-112`) solo guarda voz, público, pilares, never_say, metas y equipo.
  - Ningún componente del panel la edita. Se buscó en lib, components y app: solo la usan `lib/ai/weekly.ts` y los tipos.
  - Si está vacía, se manda `ai/business-profile.md`, una plantilla con «[competidor 1]», «[sector]» y otros corchetes (`lib/ai/weekly.ts:152-160`).
  - Ese archivo dice además que el perfil vive en `business_profiles` y que se llena con una entrevista que no existe (`ai/business-profile.md:4`).
- **El guion recibe** la propuesta sin pilar, CTA ni razón de negocio (`ai_proposal_context`, `20261013220000:381`). La skill dice que también recibe la plataforma y el comentario del equipo (`ai/skills/short-video-scripts/SKILL.md:16-24`); ninguno de los dos existe.
- **Gemini recibe** la foto del plato y el prompt de la escena, con las 5 reglas fijas al final (`lib/ai/media-rules.ts`).

### 3.3 Qué devuelve, qué se guarda, qué se ve y qué se pierde
- **Se pierde, ya pagado:**
  - El esquema obliga a la IA a escribir `pillar`, `cta`, `business_reason` y `success_metric` (`lib/ai/schemas.ts:129-160`). `proposalRow` no los guarda y la tabla no tiene esas columnas (`lib/ai/proposal-rows.ts:34-58`).
  - `data_quality_note` no se guarda en la semana.
  - Esto contradice el «Nada se pierde (B8.2)» de `docs/16`.
- **Se guarda pero no se muestra:** los patrones, con su «por qué funciona», quedan en `weekly_briefs.evidence`. `lib/content.ts:103,112` no los lee.
- **No queda lo que se envió ni la respuesta cruda.** `ai_runs` guarda solo paso, modelo, tokens, costo, duración, estado y nota. Rearmar el payload después no da lo mismo: las publicaciones se actualizan por URL.
- **Imágenes:**
  - Se ve la miniatura, con URL firmada de 5 minutos (`MediaTile.tsx:55-63`), sin ampliar ni descargar.
  - La foto de entrada no se muestra al lado, aunque la casilla pregunta «El plato se ve igual al real».
  - `proposal_media.prompt`, `model` y `cost_usd` existen pero no se leen (`lib/content-media.ts:31`).
- **Conservación:** la limpieza borra **todo** a los 90 días, también lo publicado, y lo descartado a los 7 (`ai_media_to_remove`, `20261026040000:420-432`). Choca con «guardar el video».

### 3.4 Inconsistencias de datos
- `ai_week_input` (`20261015060000:413`) suma `order_items` completos: las cortesías y los platos quitados cuentan como unidades en los «platos más vendidos».
  - P5b (`20261016080000`) cambió el resto de Marketing a `order_items_sold`, pero esta función quedó como estaba.
  - `npm run ai:week` usa `mkt_sales_by_item` (`scripts/ai-semana.mjs:141`): los dos caminos le mandan a la IA ventas distintas.
- El enlace a la propuesta se hace solo por nombre, contra los platos vendidos la semana anterior (`proposal-rows.ts:20-26`). El editor permite corregirlo a mano.

### 3.5 Lo que pide el dueño frente a lo que hay
| Pedido | Hoy | Falta y viabilidad |
|---|---|---|
| Competencia directa y nicho | Cuentas sociales y métricas de publicaciones. **Sin búsqueda web** en ningún lado (lib, ai, components, scripts, functions en HEAD: 0 resultados). `docs/16:111` aprobó la «búsqueda web del modelo sobre sitios públicos» y `docs/16:131-133` dice que no se implementó | Una entidad «negocio competidor» con sector, tipo de cocina, rango de precios, platos, apps de domicilio y rating, más el nicho en el perfil y su editor: se puede en local con migración, RLS y pantalla. Un estudio con IA y búsqueda web cambia **DR24** («ningún endpoint de pregúntale a la IA») |
| Ver lo enviado y lo devuelto | Parcial (§3.3) | Guardar el payload y la respuesta por corrida, con su plazo de conservación, y mostrarlos. Mostrar lo descartado, los patrones, la foto de entrada junto a la salida, el prompt completo, el modelo y el costo |
| Video con Gemini y guardarlo | B8.7 no hecho. `ai_request_media` rechaza todo lo que no sea imagen (`20261026040000:123-126`). El modo `api` se puede elegir, pero la pantalla avisa que no hace nada (`messages/es.json:1628`). El bucket ya acepta MP4 de hasta 50 MB y `kind='video'` existe | Opción sin API: «subir el video hecho», a 0 USD. Por la API: clave y prepago de Google, el límite de 150 s del worker y la latencia sin medir (`docs/16:450-459`); docs/16 estima ≈ 0,80 USD por 8 s (sin verificar). En los dos casos hay que revisar la conservación de 90 días |
| Elegir redes y el formato completo | El formato (video corto, carrusel…) y `best_time` es texto libre. **No hay campo de red.** El guion trae escenas, caption (máx. 2 200), hashtags, duración y prompts (`lib/ai/script-schema.ts:33-46`). La skill pide plataforma, audio, materiales, tiempo de grabación, métrica y verificaciones de marca (`SKILL.md:142-160`), pero el esquema estricto lo impide | Campo `platforms` y una publicación por red (texto, hashtags, CTA, audio, proporción, hora, alt text). Ajustar la skill exige correr la evaluación (`docs/16 §9`). Faltan las redes activas en el perfil |
| Estudio completo | 3 líneas, patrones ocultos y 3 a 5 propuestas | Paso nuevo, a pedido, con su propio tope. Salida estructurada con fuentes, guardada en una tabla nueva |
| Informes en PDF | El correo de la semana es solo texto. Lo que ya usa el proyecto: una página imprimible con `PrintButton` (`components/admin/PrintButton.tsx`, «Guardar como PDF») y `@media print` en `app/globals.css:289`, usado en RRHH y Contabilidad. `pdf-lib` está solo en devDependencies | Rutas imprimibles para la semana y para el estudio, sin dependencias nuevas |

### 3.6 Búsqueda web en la API de Claude (referencia del skill `claude-api`)
- Opus 5.5 admite `web_search_20260209` (`name: web_search`) y `web_fetch_20260209`.
  - Parámetros: `max_uses`, `allowed_domains` o `blocked_domains`, y `user_location` (sirve para fijar Quito).
  - `web_fetch` solo abre URLs que ya están en la conversación.
  - Los errores llegan con HTTP 200 dentro del bloque de resultado.
  - Un turno puede terminar en `pause_turn`.
- La referencia de Managed Agents cobra la búsqueda a 10 USD por 1 000, como precio de lista: **confirmar en la página oficial** antes de construir.
- Cambios que pide el adaptador:
  - `lib/ai/anthropic.ts:79-86` manda una sola herramienta, con `tool_choice: auto` y `disable_parallel_tool_use`, y no maneja `pause_turn`.
  - Hay que sumar la tarifa por búsqueda a `costUsd` y al peor caso que reserva `ai_reserve`, para que el tope siga siendo verdad.
  - Falta verificar cómo se combinan `strict` y `disable_parallel_tool_use` con una herramienta de servidor.
- Límites del proyecto:
  - La Edge Function tiene 130 s útiles y el tope por llamada es 0,50 USD (`lib/ai/models.ts:116`).
  - La guardia de privacidad rechaza las claves `lat`, `lng`, `address`, teléfonos y correos (`lib/ai/privacy.ts:9-10`): el nicho debe ir por sector, sin coordenadas.

### 3.7 Otros hallazgos
- **Enlace roto en Marketing → Compras** (`app/admin/(panel)/marketing/compras/page.tsx:40`, `messages/es.json:2681`): dice «Se cambian en Configuración → Marketing», pero esos dos ajustes viven en Configuración → IA desde B8.5 (`lib/ai-settings-pure.ts:18-19`; la página de Marketing solo tiene los clientes frecuentes).
- **`docs/16` desactualizado:**
  - Sigue nombrando `business_profiles` y `thumbnail_url`, engagement y outlier como columnas.
  - Sigue hablando de clasificar y redactar compras con Haiku (§2, §7 y §11), aunque DR24 lo quitó.
- **Tres botones de CSV casi iguales** (`components/admin/finance/advanced/CsvButton.tsx`, `components/admin/marketing/CsvButton.tsx`, `components/admin/inventory/MovementsCsvButton.tsx`). Contabilidad importa el de Marketing.
- **El perfil va dos veces en cada llamada** (sistema y payload): tokens de más.
- **Seguridad: sin problemas encontrados en este frente.**
  - Las funciones internas están revocadas y concedidas solo a `service_role` (`ai_week_input`, `ai_proposal_context`).
  - La Edge Function autoriza con el token de los jobs o con `is_admin` (aal2 si el MFA es obligatorio).
  - La foto sale del bucket, no de una URL externa.
  - El token de Meta va en la URL, que es lo estándar de Graph, y no se registra.

### 3.8 Qué se puede hacer en local sin claves de producción
- **Se puede:**
  - todo lo de UI, SQL, RLS, el mapa de calor, arreglar la proyección del stock y los informes imprimibles;
  - la IA simulada (`providerFor`, solo en local), las imágenes simuladas (40×50) y el recolector simulado.
- **No se puede:**
  - la calidad real de la IA, la búsqueda web (no hay simulado: habría que escribir uno), las imágenes y el video reales, ni la recolección real.
- **Nunca usar** `.env.local`, que apunta a producción. `npm run ai:week` tiene una guardia «solo local» (`scripts/ai-semana.mjs:93`), pero entra con contraseña: si `admin_mfa_required` está encendido, `is_admin` lo rechaza y conviene usar el botón del panel (sin verificar en su base).

## 4. Hallazgos para `docs/41` (desde F-248, gravedad sugerida)
- **Media:** 1.2-1, 1.2-2, 1.2-3, 1.2-4, 1.2-5, 3.3 (campos pagados que se pierden), 3.2 (perfil sin editor y entradas que `docs/16` promete pero no se envían).
- **Baja:** 1.2-6 a 1.2-9, 3.4 (`order_items` contra `order_items_sold`), 3.7 (enlace roto, documentación, CSV duplicados), y la accesibilidad del mapa de calor de Marketing.

## Preguntas abiertas

- Cobertura del stock: ¿se compara contra los fijos del mes más la nómina, sin el hogar (ETI-07, DR34), y el hogar va aparte solo para el dueño? ¿La venta posible se muestra sin IVA, como F-209?
- Bloque «Con el stock actual»: ¿el dueño acepta moverlo a una pestaña nueva de Inventario («Producción posible») y dejar en Finanzas → Resumen solo una tarjeta que enlace allá? ¿Acepta cambiar la cifra por una que sí se puede lograr, calculada con la mezcla de ventas de las últimas N semanas y no como suma de máximos por plato?
- Pruebas: cambiar la que exige el potencial imposible (25 en tests/unit/finanzas-lib.test.ts) y la que exige 10 y 9 pestañas en Finanzas (tests/unit/roles-y-permisos.test.ts) pide una decisión registrada. ¿Quién la aprueba y dónde se anota?
- Mapa de calor: ¿la métrica por defecto son las ventas por hora de venta (order_sale_at, igual que daily_points) o lo cobrado por hora de cobro (paid_at)? ¿Debe filtrar por sucursal aunque module_sucursales esté apagado?
- Competencia y nicho: ¿autoriza el dueño un «estudio» con IA y búsqueda web? Cambia DR24 («ningún endpoint de pregúntale a la IA») y necesita su propio tope mensual; confirmar el precio oficial por búsqueda antes.
- ¿Qué redes usa de verdad el negocio (Instagram, TikTok, Facebook, YouTube Shorts)? ¿Se agrega Facebook a las plataformas de competitors?
- Video: ¿se queda «Copiar prompt» más un botón para subir el video hecho (0 USD), o se enciende la API de Gemini (B8.7: tope de 0 a 4 USD al mes, prepago, latencia sin medir)?
- Conservación de medios: hoy todo se borra a los 90 días, también lo publicado. ¿Lo publicado y los videos se guardan más tiempo? ¿Cuánto?
- ¿Se guarda por corrida lo que se mandó a la IA y lo que respondió (solo agregados y publicaciones públicas), para mostrarlo en el panel? ¿Con qué plazo de conservación?
- Informes en PDF: ¿basta una página imprimible con «Guardar como PDF», como en RRHH y Contabilidad, o el dueño quiere archivos PDF guardados en el sistema?
- Perfil de marca: ¿se crea una pantalla para llenar marketing_profile, con nicho, redes activas, platos insignia y restricciones, y quién la llena? Hoy la IA recibe una plantilla con corchetes.
- ¿La base local del dueño tiene cargadas las claves de Anthropic y Google en Configuración → IA, y hay permiso para gastar en corridas reales? ¿Está encendido admin_mfa_required? Si lo está, npm run ai:week -- --local no pasa is_admin.
- Para verificar con una consulta de solo lectura en la base local, con permiso: cuántas recetas comparten insumos, si hay platos archivados o inactivos con receta y si hay gastos recurrentes con end_date pasada o start_date futura. Eso mide cuánto se desvían hoy las cifras del Resumen.
