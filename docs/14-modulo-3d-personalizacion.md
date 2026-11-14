# 14 · Módulo: visualización 3D y personalización del plato

**Estado:** la personalización en 2D está hecha (H28, 2026-10-13: `menu_item_components`, `order_item_modifiers`, el selector y el editor; `docs/02`); el visor 3D está hecho como piloto (H29, 2026-10-13: `menu_item_models`, el bucket `menu-models`, el visor en el selector y «Modelo 3D» en el editor del plato; ver «Lo construido» al final); desde el 23-oct el visor v2, parte 1 (5.2): los platos servidos con su opción y sus porciones en las ranuras (ver «Lo construido en el visor v2, parte 1»); los modelos de la carta (H30) los aporta el dueño · **Prioridad:** última de los módulos (ver doc 13) ·
**Depende de:** carta con componentes (este doc), recetas (doc 04), `create_order` (doc 03)

## Qué verá el cliente

1. En la carta, al tocar un plato, aparece el **modelo 3D** que puede girar y
   acercar (en el celular, con el dedo).
2. Un botón **"Ver qué lleva"** hace la **vista explosionada**: las capas se
   separan verticalmente con una animación (pan superior, salsa especial,
   lechuga, carne, queso, tocino, pan inferior…).
3. Cada capa es un **componente**: al tocarla muestra su nombre, si es
   opcional, su precio extra y sus **alérgenos** (íconos: gluten, lácteos,
   huevo…).
4. Desde ahí **personaliza**: quitar lechuga, agregar huevo, doble queso. El
   precio se actualiza y el resumen del pedido dice exactamente qué lleva.
5. Si el navegador o el celular no soportan 3D, ve una **ilustración
   explosionada en 2D** con la misma información y la misma personalización.
   La personalización **nunca depende del 3D**.

## Tecnología

| Capa | Elección | Por qué |
| --- | --- | --- |
| Render 3D | **React Three Fiber** (`@react-three/fiber`) + `@react-three/drei` sobre Three.js | Estándar en React, carga de glTF, controles de órbita y animación con poco código |
| Formato de modelo | **glTF/GLB** con compresión Draco; una malla por componente, nombrada (`bun_top`, `patty`, `lettuce`…) | Formato web estándar; la vista explosionada solo mueve mallas por nombre |
| Presupuesto por modelo | ≤ 1,5 MB (ideal < 800 KB), ≤ 50 k triángulos, texturas 1024 px | Celulares de gama media en 4G |
| Carga | Solo al abrir el detalle del plato (`next/dynamic`, `Suspense`), nunca en la carta completa | No penaliza la página principal |
| Fallback | Ilustración 2D por capas (SVG/PNG) con la misma estructura de componentes | Accesibilidad y dispositivos sin WebGL |

### Cómo se producen los modelos (el verdadero cuello de botella)

| Vía | Costo | Calidad | Cuándo |
| --- | --- | --- | --- |
| **Modelo paramétrico por capas** (una biblioteca de mallas reutilizables: panes, carnes, quesos, vegetales, salsas) armada en Blender | Bajo (se construye una vez) | Buena y consistente | **Hamburguesas** (7 platos, todas sus variantes) — MVP |
| Fotogrametría / escaneo con celular (Polycam, Luma) | Medio | Realista pero sin capas separables | Platos "de una pieza": racks, cortes, parrilla |
| Generación 3D con IA (p. ej. Meshy, Tripo) | Bajo | Variable; requiere limpieza | Prototipos y porciones |
| Encargar a un artista 3D | Alto | Alta | Platos insignia para marketing |

**Decisión propuesta:** MVP con el modelo paramétrico de hamburguesas (donde
la personalización tiene sentido: pan, carne, queso, tocino, lechuga, piña,
huevo, salsas). Los demás platos conservan su foto y, si tienen componentes
opcionales (porciones, extras), usan la vista 2D.

## Modelo de datos

```mermaid
erDiagram
  menu_items ||--o{ menu_item_components : tiene
  menu_item_components }o--|| inventory_items : consume
  menu_item_components ||--o{ component_allergens : declara
  menu_items ||--o| menu_item_models : "modelo 3D"
  orders ||--o{ order_items : contiene
  order_items ||--o{ order_item_modifiers : personaliza
  menu_item_components ||--o{ order_item_modifiers : referencia

  menu_item_components {
    uuid id
    uuid menu_item_id
    text name "Lechuga, Huevo, Queso cheddar"
    text layer_key "malla del GLB"
    bool default_included
    bool removable
    bool addable
    numeric extra_price "precio al agregar"
    uuid inventory_item_id "para descontar stock"
    numeric quantity_needed
    int sort_order "orden de la capa"
  }
  component_allergens {
    uuid component_id
    allergen allergen
  }
  menu_item_models {
    uuid menu_item_id
    text glb_url
    jsonb layer_offsets "desplazamiento de cada capa"
    int size_kb
  }
  order_item_modifiers {
    uuid order_item_id
    uuid component_id
    text action "add | remove | extra"
    numeric price_delta
  }
```

- Los **alérgenos pasan del plato al componente**: la tabla actual
  `menu_item_allergens` se deriva (un plato es alérgeno a algo si alguno de
  sus componentes incluidos lo es). Así "sin queso" deja de mostrar lácteos.
- `inventory_item_id` + `quantity_needed` en el componente convierte la
  personalización en **consumo real de inventario**: agregar huevo descuenta
  huevos; quitar lechuga no la descuenta.

## Cambios en `create_order`

- `p_items[i].modifiers = [{component_id, action}]`.
- El servidor **recalcula** el precio: precio base + Σ `extra_price` de los
  `add/extra` (lo que mande el cliente se ignora, como hoy). Desde D127
  (5-nov, `create_order` v32), dentro de un grupo de cambio
  (`menu_item_components.swap_group`, «tocino_queso») cada quitar deja en 0
  un agregar o extra del mismo grupo, el más caro primero; se marca en el
  editor del plato («Grupo de cambio sin costo»).
- Valida que cada componente pertenezca al plato, que sea `removable` o
  `addable` según la acción, y máximo N modificadores por línea.
- El cálculo de stock suma/resta los componentes modificados a la receta
  base, dentro del mismo bloqueo ordenado por `id`; desde F-488, por línea
  (una línea no le resta a otra).
- `order_item_modifiers` se inserta en la misma transacción; cocina ve
  "Oveja Negra · sin lechuga · + huevo".

## Flujo de la interfaz

```mermaid
sequenceDiagram
  participant C as Cliente
  participant UI as Detalle del plato (R3F)
  participant DB as Supabase
  C->>UI: toca el plato
  UI->>DB: componentes + modelo (solo este plato)
  UI-->>C: modelo 3D (o 2D) + lista de componentes
  C->>UI: "Ver qué lleva" (explosión)
  C->>UI: quita lechuga, agrega huevo
  UI-->>C: precio actualizado, alérgenos recalculados
  C->>UI: agregar al carrito (modifiers)
  UI->>DB: create_order(items con modifiers)
  DB-->>UI: ok + total recalculado en el servidor
```

## Accesibilidad y rendimiento

- La información (componentes, alérgenos, precios) existe **siempre en HTML**
  (lista con `aria`), el 3D es una capa visual encima: lectores de pantalla y
  teclado funcionan sin WebGL.
- `prefers-reduced-motion` desactiva la animación de explosión (las capas se
  muestran ya separadas).
- Métricas objetivo: detalle del plato interactivo en < 2,5 s en 4G; LCP de la
  carta sin cambios (el 3D no se carga allí).

## Pruebas

- Unitarias: cálculo de precio con modificadores; derivación de alérgenos.
- Integración: `create_order` con modificadores válidos/inválidos; consumo de
  inventario con `+huevo` y `−lechuga`; concurrencia como hoy.
- E2E (Playwright): personalizar y pedir; fallback 2D forzando sin WebGL.
- Manual: 3 celulares de gama media (tiempo de carga, calor, batería).

## Esfuerzo y entregables

| Entregable | Esfuerzo |
| --- | --- |
| Migración: componentes, alérgenos por componente, modelos, modificadores; `create_order` extendido; pruebas | 2 sesiones |
| Biblioteca de capas en Blender + 7 hamburguesas exportadas a GLB | 2–3 sesiones (trabajo de modelado, no de código) |
| Visor R3F con explosión, selección de capas y fallback 2D | 3 sesiones |
| Admin: editor de componentes por plato (incluido/removible/agregable, precio, alérgenos, capa) | 2 sesiones |

## Riesgos

| Riesgo | Mitigación |
| --- | --- |
| Modelos pesados o feos | Presupuesto por modelo y revisión en celular real antes de publicar |
| Personalizaciones que cocina no puede hacer | Solo componentes marcados `removable`/`addable` por el admin |
| Complejidad en `create_order` | Pruebas de integración por cada regla; límite de modificadores por línea |

## Lo construido (H28 y H29, 2026-10-13)

Lo que quedó distinto del plan de arriba, para no confundir al leerlo:

- **La personalización (H28) es la fuente.** `menu_item_components` guarda
  los ingredientes de cada plato y `create_order` cobra en el servidor
  (`docs/02`, `docs/03`). El 3D es una capa encima: cada malla del GLB se
  llama como el `layer_key` del ingrediente (`pan_arriba`, `carne`,
  `queso`…), y quitar o agregar el ingrediente esconde o muestra su capa.
- **La vista de respaldo es la lista de ingredientes en HTML**
  (`PickerComponents` el 13-oct; desde el pedido guiado, `f3ef6e79`, es
  `DishIngredients`, debajo del plato), no una ilustración por capas: tiene la
  misma información y la misma personalización, y es lo que ve quien no tiene
  WebGL (el visor deja solo una nota, `DishViewerFrame`) o un plato sin modelo
  (desde 5.3, `DishVisual` le suma arriba sus capas en 2D o su foto).
- **El modelo se sube desde el editor del plato** («Modelo 3D», parte de
  H30 adelantada): un GLB con Draco de hasta 1,5 MB, al bucket público
  `menu-models` (`modelos/<uuid>.glb`). La fila va a `menu_item_models`
  por `save_menu_item_model`; el archivo anterior se borra después. Los
  desplazamientos de cada capa (`layer_offsets`) salen por defecto del
  orden de las mallas (cada una sube 0,35 unidades más que la anterior).
- **Visor:** `DishViewerFrame` (decide WebGL, respeta
  `prefers-reduced-motion`, botón «Ver qué lleva») → `DishViewerLazy`
  (`next/dynamic`, solo al abrir el plato) → `DishViewer` (React Three
  Fiber + drei, órbita sin desplazamiento, `dpr` ≤ 1,5). El decodificador
  Draco se sirve desde `/public/draco` (`scripts/copiar-draco.mjs`, lo copia
  `predev`/`prebuild`; la carpeta no va al repositorio) y la CSP pública
  suma `'wasm-unsafe-eval'` (`lib/csp.ts`).
- **Cómo prepara un modelo el dueño:** un GLB por plato, **una malla por
  ingrediente** con el nombre exacto de la clave de capa escrita en el
  editor (minúsculas, dígitos y guion bajo), de abajo hacia arriba en el
  orden del archivo; 1,5 MB y 50 mil triángulos como máximo, texturas de
  1024 px. `scripts/crear-glb-de-prueba.mjs` genera el GLB mínimo de las
  pruebas (`tests/fixtures/hamburguesa.glb`, dos cajas: `pan_arriba` y
  `carne`).
- **Pendiente (H30, del dueño):** los modelos de las 7 hamburguesas y, con
  un modelo real, medir Lighthouse de `/menu` y la carga en un celular de
  gama media (el GLB de prueba pesa 1 KB y no sirve para esa medición).

## Lo construido en el visor v2, parte 1 (5.2, 2026-10-23)

Con la segunda y la tercera tanda de modelos de GPT (los platos servidos y el
kit de porciones), el visor aprendió a mostrar un plato servido además de una
hamburguesa por capas. Todo vive en `lib/viewer-pure.ts` (lo puro, probado en
`tests/unit/visor-3d.test.ts`) y en `components/public/viewer/`.

- **Plato servido = tiene una malla `plato`.** El recipiente nunca se mueve
  ni se esconde; al separar, todo lo demás sube lo mismo (`SERVED_GAP`). Una
  hamburguesa sigue separándose capa por capa.
- **La opción elegida muestra su parte.** En la Parrillada de pollo
  (opciones `cocinadas` y `fritas`), la malla que termina en `_fritas` se ve
  con «Papas fritas» y se esconde con «Papas cocinadas»
  (`optionHiddenNodes`).
- **Lo agregado con «Agrégale» va a las ranuras.** `ranura_1` y `ranura_2`
  marcan los lugares libres del plato (no se dibujan); cada plato agregado
  busca su pieza del kit por sus palabras («Chorizo cuencano (3 unidades)» →
  `chorizo`; `portionPiece`) y se pone una por ranura, sin repetir
  (`portionsForSlots`). El kit se sirve con la web en
  `/modelos/kit-porciones.glb` (35,7 kB, Draco) y solo se baja si hay algo
  que poner.
- **Dónde cae cada porción (F-74 y F-75 de `docs/41`).** Los modelos de GPT
  traen la posición en los vértices y no en el nodo: las ranuras y las piezas
  tienen su origen en 0,0,0, y las piezas del kit están corridas hasta 1,15 en
  X. Por eso se miden cajas y no orígenes: la pieza se centra sobre su ranura
  en X y Z y se apoya encima (`portionOffset`). Visto en la app el 23-oct con
  el Corte de brazo y pierna (arroz y papas salteadas) y el Seco de chivo
  (chorizo y papas fritas).
- **Cualquier modelo se encuadra igual** (`fitScale`): el lado mayor mide
  2,2 en el visor, venga en metros (un plato mide 0,37) o en otras unidades.
- **En la pantalla del plato** (6.2, `docs/42`) el botón dice «Separar
  ingredientes» / «Juntar», como las capas 2D; con foto, «Ver la foto» y
  «Ver en 3D» se alternan. Con modelo, las capas 2D no se ofrecen: «Ver en
  3D» ya vuelve del todo (antes un botón «Ver por capas» volvía al 3D, el
  hallazgo F del plan de cierre; Q-B1.5 decidió que basta el 3D).
- **El panel revisa el GLB al subirlo** (`lib/glb-pure.ts`): si no es un GLB
  2.0 no lo sube; avisa, sin impedir la subida, si no trae `plato` ni
  `pan_arriba` (se verá entero), si es un plato servido sin ranuras o si pasa
  de 50 mil triángulos (`MAX_MODEL_TRIANGLES`, propuesto con los modelos de
  hoy, de 2 a 26 712 triángulos; se ajusta con el primero con texturas).
- **Cargados en la base local el 23-oct** (por el panel): Corte de Brazo y
  Pierna, Seco de Chivo y Parrillada de pollo. Producción espera la
  revisión del dueño (Q-B1.1). La Oveja Negra apilada sigue en producción.
- **Pruebas:** `tests/e2e/visor-3d.spec.ts` (hamburguesa: separa, esconde la
  capa quitada, movimiento reducido y Draco con la CSP; plato servido: la
  opción, la porción en su ranura con el kit bajado del mismo origen y foto ↔
  3D; sin modelo: las capas 2D se separan y se juntan) con
  `tests/fixtures/plato-servido.glb` (`crear-glb-de-prueba.mjs --servido`,
  la posición en los vértices como los de GPT).

**Lo que queda de 5.2, escrito a propósito:**
- **Ranuras de los modelos de GPT:** en `corte_brazo_pierna.glb` y
  `parrillada_pollo.glb` la `ranura_2` está encima de las papas, y en
  `seco_de_chivo.glb` toca el borde del seco: lo agregado tapa esa parte. Es
  del modelo, no del visor; entra en la lista de correcciones si el dueño
  pide otra tanda (Q-B1.4).
- **5.5 Oveja Negra:** la piña y el huevo vuelven con el visor v2 cuando la
  cocina confirme el orden real de las capas (Q-B1.3).
- **No empezados:** ordenar las capas por altura, bajar las de arriba al
  quitar una, que cada extra sea una capa más y armar las hamburguesas desde
  el kit según la receta. Esperan 5.1 (la personalización desde la receta) y
  un kit de hamburguesas aceptado: el de la primera tanda salió tosco y las 7
  hamburguesas siguen en capas 2D (5.3).
