# Prompt para los modelos 3D de El Ojo del Amo

> **Desde el 2026-10-21, los prompts vigentes están en
> [`especificaciones-3d-para-gpt.txt`](especificaciones-3d-para-gpt.txt).**
> Con el pedido guiado (6.1), la web arma cada hamburguesa según su receta:
> ya no hay un archivo por hamburguesa, sino un kit con cada ingrediente una
> vez, y el origen de cada pieza va en el plano donde se apoya. Aquí siguen
> valiendo la ficha técnica (sección 1), las fuentes y el paso a paso con
> Meshy o Tripo.

Preparado el 2026-10-14 para la fase 2 (H30) y corregido esa misma noche
según tu boceto («oveja_negra_personalizador (1).html») y el plan de la
fase 2: todo se puede quitar o agregar, y cada extra se ve como una capa
más. Las fuentes están al final.

**Antes de modelar, confirma con la cocina:**

1. El orden real de las capas, de abajo hacia arriba (sección 3). ¿La
   lechuga va abajo o arriba de la carne?
2. «Doble» y «Triple»: ¿son 2 y 3 carnes?
3. La Big Smash: ¿una carne de 200 g o dos de 100 g?
4. Qué lleva la Hamburguesa de Res (Infantil).
5. Si el huevo y la piña se pueden agregar a las 7 hamburguesas.

**Empieza con una sola, la Oveja Negra**, hecha por ChatGPT con formas
sencillas (gratis). La probamos en tu iPhone cuando el visor nuevo esté
listo (fila 5.2 del plan). Si convence, haces las demás.

---

## 0. En corto

- **¿ChatGPT puede entregar el archivo?** Sí, pero solo con formas sencillas
  (cilindros, cúpulas, láminas onduladas). Lo hace programando en Python y te
  da el `.glb` para descargar. Queda con estilo de dibujo, no de foto. Sirve
  para probar ya el visor, los nombres y el peso.
- **¿Y uno que parezca comida real?** ChatGPT no genera 3D realista. Para eso
  se usa un generador «de imagen a 3D» (Meshy, Tripo, Rodin o Hunyuan3D),
  **un ingrediente a la vez**. Después se unen y se nombran en Blender
  (gratis). Algunos de esos generadores ya parten un modelo en piezas, pero
  ninguno separa bien una hamburguesa por capas y con textura. Por eso
  conviene generar cada ingrediente por separado.
- **Antes de subir los modelos reales hay que ajustar el visor** (sección 4).
  Hoy un modelo a tamaño real se vería diminuto. Además, las capas se
  separan según el orden del archivo (nuestro archivo de prueba lo hace al
  revés), con 9 o 10 capas «Ver qué lleva» se sale de la pantalla, y el
  «extra queso» no se ve.

---

## 1. Ficha técnica: lo que pide nuestro visor

| Punto | Regla | Por qué (dónde está en el código) |
|---|---|---|
| Formato | glTF 2.0 binario, **un `.glb` por hamburguesa**, con las texturas adentro | El panel solo acepta `.glb` (`lib/viewer-pure.ts:77-84`) |
| Peso | **máximo 1,5 MB (1.572.864 bytes)**; ideal menos de 800 KB | Lo exigen el bucket y el panel (`migración h29:40-46`, `viewer-pure.ts:24`); ideal en `docs/14:28` |
| Un objeto por ingrediente | Cada ingrediente es **un objeto (nodo con su malla)** con el **nombre exacto** de la sección 2 | La web esconde o muestra cada pieza por su nombre (`viewer-pure.ts:57-74`, `DishViewer.tsx:54-56`) |
| Nombres | Minúsculas, números y guion bajo; **sin tildes, sin ñ, sin espacios**, hasta 40 letras (`pina`, no `piña`) | Es la regla de la «clave de capa» (`migración h28:28`) |
| Un material por objeto | **Un solo material** por ingrediente | Con dos materiales, el cargador parte el objeto en dos piezas que se llaman como la malla y no como el ingrediente, y la web ya no lo encuentra (`three-stdlib GLTFLoader.js:2140, 2153-2163`) |
| Cada ingrediente, una sola vez | **Una sola pieza por ingrediente** (una lámina de queso, una carne, una porción de tocino), aunque la hamburguesa lleve dos. Con el visor nuevo (fila 5.2 del plan), la web repite la pieza tantas veces como pida la receta o el cliente, como en tu boceto | Dos objetos con el mismo nombre se renombran `queso_cheddar_1`, y el segundo ya no se controlaría (`GLTFLoader.js:2044-2052`) |
| Todo puesto | El archivo trae **todos** los ingredientes posibles, también los opcionales (huevo, piña), en su sitio, como si el cliente los hubiera pedido | La web esconde lo que no se pide; si una pieza no está en el archivo, no puede aparecer |
| Orden | Apilados **de abajo hacia arriba** como en la sección 3; cada uno apoyado en el anterior, sin huecos ni cruces (se pueden tocar o montar 1 mm) | Al despiezar, cada capa sube según su orden |
| Escala | **Tamaño real en metros**: pan de unos 0,11 m de ancho; la hamburguesa completa de 0,10 a 0,14 m de alto | glTF mide en metros. El visor ajustado (sección 4) lo encuadra solo |
| Ejes y origen | **Y hacia arriba** (en Blender se trabaja con Z arriba y el exportador lo convierte con «+Y Up»). La cara de abajo de `pan_abajo` en altura 0, centrada en el medio | El visor separa las capas hacia +Y (`viewer-pure.ts:37-50`) |
| Transformaciones | Cada objeto con **rotación 0 y escala 1 aplicadas**; su origen en el **centro de su cara de abajo**. Sin objetos padre | Las capas se mueven sumando a su posición de reposo (`DishViewer.tsx:59-74`); un padre escalado cambiaría la distancia |
| Triángulos | **Máximo 50.000 en total** (por ingrediente, ver la sección 2) | Celulares de gama media (`docs/14:28`). Hoy nadie lo controla al subir |
| Texturas | JPEG (PNG solo si hace falta), **máximo 1024 × 1024 px**. Panes y carne a 1024 (los dos panes comparten una), el resto a 512, las salsas sin imagen (solo color). **Nada de KTX2 ni Basis** | Sin el lector de KTX2 el cargador falla (`GLTFLoader.js:732-735`; `drei Gltf.js:9-24` no lo activa) |
| Materiales | Metálico = 0. Rugosidad de 0,5 a 0,9 (salsas 0,3 para que brillen). **Opacos, sin transparencias.** Las láminas finas (lechuga, queso) con grosor o de doble cara | Comida, no metal. Las transparencias se ven mal al girar |
| Compresión | **Draco sí** (`KHR_draco_mesh_compression`, nivel 6). **Meshopt no.** Si no se puede comprimir (por ejemplo, el que haga ChatGPT en Python), sin compresión, siempre que pese menos de 1,5 MB | El visor trae Draco (`DishViewer.tsx:10,14`). El cargador no entiende `KHR_meshopt_compression`, que Blender 5.x ofrece como opción (`GLTFLoader.js:238-261`) |
| Prohibido | Cámaras, luces, animaciones, plato, mesa, texto | El visor pone su cámara y sus luces (`DishViewer.tsx:126-138`) |
| Imagen para la carta (opcional) | Un PNG de 1024 × 1024 con fondo transparente, de la hamburguesa armada en vista 3/4 | En la carta conviene una imagen fija; el 3D se abre al tocar el plato |

**Cómo comprobarlo antes de subir:** el **glTF Validator** de Khronos
(revisa el archivo en tu navegador, no lo sube) y, en Blender, volver a
importar el `.glb`. En el Outliner se ven los nombres, y en Overlays →
Statistics, los triángulos. Si comprimes con *glTF-Transform*, usa solo
`draco` o `resize`. **Nunca uses `optimize`**: puede unir las capas en una
sola y borrar los nombres.

---

## 2. Claves de capa: el vocabulario

Son las mismas claves para las 7 hamburguesas, así cada ingrediente se
modela una sola vez. Las medidas son aproximadas: ajústalas a las reales del
local.

| Clave exacta | Ingrediente | Medida real aproximada | Triángulos máx. | Textura máx. |
|---|---|---|---|---|
| `pan_abajo` | Pan, base | 0,11 m de ancho × 0,02 m de alto | 5.000 | 1024 (compartida con `pan_arriba`) |
| `pan_arriba` | Pan, tapa | 0,11 × 0,04 m | 8.000 | 1024 |
| `carne_cordero` | Carne de cordero 160 g | 0,11 × 0,018 m | 8.000 | 1024 |
| `carne_res` | Carne de res (140 g; 200 g en Big Smash) | 0,105 × 0,016 m (Big Smash: 0,12 × 0,02 m) | 8.000 | 1024 |
| `pollo` | Pollo 140 g (filete) | 0,12 × 0,09 × 0,015 m | 8.000 | 1024 |
| `queso_cheddar` | Queso cheddar (lámina derretida) | 0,09 × 0,09 × 0,003 m por lámina | 2.000 por lámina | 512 |
| `queso_provolone` | Queso provolone ahumado | igual que el cheddar | 2.000 | 512 |
| `tocino` | Tocino (2 tiras crocantes) | 0,10 × 0,025 × 0,004 m por tira | 3.000 por porción | 512 |
| `lechuga` | Lechuga fresca (hoja ondulada) | 0,12 m de ancho × 0,01 m | 6.000 | 512 |
| `cebolla_caramelizada` | Cebolla caramelizada | 0,09 × 0,01 m | 4.000 | 512 |
| `pina` | Piña a la parrilla (rodaja) | 0,09 m, agujero de 0,025 × 0,012 m | 3.000 | 512 |
| `huevo` | Huevo frito, yema entera | 0,11 × 0,015 m | 3.000 | 512 |
| `salsa_casa` | Salsa de la casa | capa de 0,09 × 0,003 m con gotas en el borde | 1.500 | sin imagen (color) |
| `salsa_jack` | Salsa Jack Daniel's | igual | 1.500 | sin imagen |
| `salsa_bbq` | Salsa BBQ | igual | 1.500 | sin imagen |
| `salsa_honey_mustard` | Salsa honey mustard | igual | 1.500 | sin imagen |

Peso esperado de una hamburguesa (cálculo aproximado): 2 texturas de 1024
(150–250 KB cada una), hasta 7 de 512 (40–70 KB cada una) y la geometría con
Draco (100–250 KB). En total, entre **0,7 y 1,3 MB**.

---

## 3. Capas por hamburguesa (de abajo hacia arriba)

`[opcional]` = va en el archivo, pero la web lo muestra solo si el cliente
lo agrega. Las opcionales van siempre justo debajo de `pan_arriba`; si
están las dos, primero la piña y encima el huevo. **Este orden es una
propuesta: confírmalo con el armado real de la cocina.**

1. **Oveja Negra** (`oveja_negra.glb`), 10 capas:
   `pan_abajo` · `salsa_casa` · `lechuga` · `carne_cordero` · `queso_cheddar` · `tocino` · `cebolla_caramelizada` · `pina` [opcional] · `huevo` [opcional] · `pan_arriba`
2. **Jack Daniel's Cordero** (`jack_daniels_cordero.glb`), 10 capas:
   `pan_abajo` · `salsa_casa` · `lechuga` · `carne_cordero` · `salsa_jack` · `queso_provolone` · `tocino` · `pina` [opcional] · `huevo` [opcional] · `pan_arriba`
3. **Piña Lamb** (`pina_lamb.glb`), 10 capas:
   `pan_abajo` · `salsa_casa` · `lechuga` · `carne_cordero` · `queso_provolone` · `tocino` · `pina` · `salsa_bbq` · `huevo` [opcional] · `pan_arriba`
4. **Big Smash** (`big_smash.glb`), 10 capas:
   `pan_abajo` · `salsa_casa` · `lechuga` · `carne_res` (200 g, o 100 g si son dos carnes) · `queso_cheddar` · `tocino` · `cebolla_caramelizada` · `pina` [opcional] · `huevo` [opcional] · `pan_arriba` (la receta lleva 2 de queso y 2 de tocino: la web repite la pieza)
5. **Jack Daniel's Res** (`jack_daniels_res.glb`), 10 capas:
   `pan_abajo` · `salsa_casa` · `lechuga` · `carne_res` (140 g) · `salsa_jack` · `queso_provolone` · `tocino` · `pina` [opcional] · `huevo` [opcional] · `pan_arriba`
6. **Piña Grill** (`pina_grill.glb`), 10 capas:
   `pan_abajo` · `salsa_casa` · `lechuga` · `carne_res` (140 g) · `queso_provolone` · `tocino` · `pina` · `salsa_bbq` · `huevo` [opcional] · `pan_arriba`
7. **Hamburguesa de Pollo** (`hamburguesa_pollo.glb`), 9 capas:
   `pan_abajo` · `salsa_honey_mustard` · `lechuga` · `pollo` · `queso_cheddar` · `tocino` (ahumado) · `pina` [opcional] · `huevo` [opcional] · `pan_arriba` (la receta lleva 2 de queso: la web repite la pieza)

8. **Hamburguesa de Res (Infantil)** (`hamburguesa_infantil.glb`): falta saber
   qué lleva. Usa las mismas piezas; probablemente `pan_abajo` · `carne_res`
   · `queso_cheddar` · `pan_arriba`. Confírmalo antes de hacerla.

### Qué se puede quitar, agregar o pedir extra

Ya no se configura aparte: sale de la receta del plato, con el − y el +
de tu boceto (fila 5.1 del plan): también los panes y la carne. Para el
modelo solo importa una cosa: que cada pieza se llame exactamente como su
ingrediente.

---

## 4. Qué hace la web con cada capa cuando el cliente personaliza

### Hoy (código actual)

- **Quitar** (lechuga, salsa…): la pieza con esa clave se esconde
  (`viewer-pure.ts:57-74`). Las de arriba **no bajan**: queda el hueco.
- **Agregar** (huevo, piña): la pieza aparece. Si no se agregó, está
  escondida desde el inicio. Las de arriba **no suben**: por eso el archivo
  ya debe traer el espacio reservado (todo puesto).
- **Extra** (más queso, más tocino): **no cambia nada en el 3D**. Solo
  cambia el precio.
- **Pieza sin ingrediente en el panel**: siempre visible. **Ingrediente sin
  clave de capa**: no afecta al 3D.
- **«Ver qué lleva»**: cada pieza sube 0,35 unidades por puesto, **según el
  orden del archivo**, no según su altura (`viewer-pure.ts:22, 37-50`). Las
  piezas escondidas también ocupan su escalón. Con movimiento reducido, la
  vista sale ya abierta y sin animación (`DishViewerFrame.tsx:41-48`).
- **Escala**: no se ajusta. La cámara está a unos 3,2 unidades y ve unas
  2,35 de alto (`DishViewer.tsx:126, 138`). Una hamburguesa de 0,12 m
  ocuparía unos 13 píxeles del recuadro.
- **Tocar una pieza**: no hace nada todavía (`docs/14` lo planeaba).

### Con el ajuste del visor propuesto para la fase 2

- **Orden por altura**: las capas se ordenan por su altura real, no por el
  orden del archivo.
- **Tamaño**: el visor encuadra cualquier modelo; la distancia entre capas
  es proporcional a su alto, y la vista abierta se recentra para no salirse.
- **Quitar**: esconde la pieza y baja las de arriba lo que esa capa ocupaba
  (la distancia entre su base y la base de la siguiente).
- **Agregar**: muestra la pieza y sube las de arriba.
- **Extra ×N**: repite la pieza N veces encima de la original y sube el
  resto (el tope de cada ingrediente sale de la receta; en tu boceto, hasta
  6 carnes); en la vista abierta, cada copia es un escalón más.
- **Capas con varios materiales**: se reconocen por el nombre del nodo, no
  de la malla.
- **Doble y Triple** (si DR27 los pasa a «extra carne»): se ven solos, con la
  misma mecánica del extra.
- **Opcional**: tocar una capa la resalta y muestra su nombre, sus alérgenos
  y su precio extra.

---

## 5. PROMPT para pegar en ChatGPT

Copia todo lo que está dentro del recuadro. Adjunta fotos reales de las
hamburguesas, solo del plato y sin personas.

```text
Hola. Necesito tu ayuda para crear los modelos 3D de 7 hamburguesas de mi restaurante (El Ojo del Amo, en Quito) para mi página web. Primero te explico para qué son, porque eso decide cómo tiene que ser cada archivo.

PARA QUÉ SON
En la web, cuando un cliente abre una hamburguesa, la ve en 3D, la gira con el dedo y puede tocar «Ver qué lleva»: los ingredientes se separan hacia arriba como una torre abierta. Además personaliza: si quita la lechuga, la web esconde la pieza que se llama «lechuga»; si agrega huevo, muestra la pieza «huevo»; si pide queso extra, repite la pieza del queso. La web reconoce cada ingrediente SOLO por el nombre del objeto dentro del archivo: si un nombre está mal escrito, ese ingrediente ya no se puede esconder ni mostrar. Por eso los nombres tienen que ser EXACTOS. Se ve en celulares (iPhone y Android de gama media, con datos móviles), por eso cada archivo tiene que pesar poco.

LO QUE TIENE QUE CUMPLIR CADA ARCHIVO (uno por hamburguesa)
1. Formato glTF 2.0 binario (.glb), un solo archivo con las texturas adentro.
2. Peso máximo 1,5 MB (1.572.864 bytes); ideal, menos de 800 KB.
3. Un objeto (nodo con su malla) por ingrediente, con el nombre exacto de la lista: minúsculas, sin tildes, sin ñ y sin espacios (es «pina», no «piña»). La malla de cada objeto se llama igual que el objeto.
4. Un solo material por objeto. Si un objeto tiene dos materiales, el archivo lo parte en dos pedazos con otros nombres y la web no lo encuentra.
5. Cada ingrediente va UNA sola vez (una lámina de queso, una carne, una porción de tocino), aunque la hamburguesa lleve dos: la web repite la pieza las veces que haga falta. Dos objetos no pueden llamarse igual.
6. Incluye TODOS los ingredientes posibles de esa hamburguesa, también los opcionales (huevo, piña), puestos en su lugar como si el cliente los hubiera pedido. La web esconde los que no se piden.
7. Apila los ingredientes de abajo hacia arriba en el orden de la lista, cada uno apoyado sobre el anterior, sin huecos y sin que se atraviesen (se pueden tocar o montar 1 mm).
8. Tamaño real en metros: el pan mide unos 0,11 m de ancho y la hamburguesa completa, de 0,10 a 0,14 m de alto.
9. Eje Y hacia arriba (la convención de glTF). La cara de abajo de «pan_abajo» va en Y = 0, centrada en X = 0 y Z = 0. Cada objeto con rotación 0 y escala 1 aplicadas, y su origen en el centro de su cara de abajo. Sin objetos padre.
10. Máximo 50.000 triángulos en total, respetando el máximo de cada ingrediente de la lista.
11. Texturas en JPEG (PNG solo si hace falta), de 1024 × 1024 px como máximo: los panes (los dos comparten una textura) y la carne a 1024, el resto a 512 y las salsas sin imagen (solo color). Nada de KTX2 ni Basis.
12. Materiales: metálico = 0, rugosidad de 0,5 a 0,9 (las salsas, 0,3 para que brillen), todo opaco y sin transparencias. La lechuga y el queso con grosor o con material de doble cara.
13. Compresión Draco (KHR_draco_mesh_compression) si puedes. NO uses Meshopt. Si no puedes comprimir con Draco, entrégalo sin compresión, siempre que pese menos de 1,5 MB.
14. Sin cámaras, sin luces, sin animaciones, sin plato ni mesa y sin texto.

INGREDIENTES (nombre exacto · cómo se ve · medida real aproximada · triángulos máximos)
- pan_abajo · base de pan de hamburguesa dorado (como en mis fotos) · 0,11 m de ancho × 0,02 m de alto · 5.000
- pan_arriba · tapa del mismo pan, dorada y abombada · 0,11 × 0,04 m · 8.000
- carne_cordero · medallón de cordero a la parrilla, con marcas · 0,11 × 0,018 m · 8.000
- carne_res · medallón de res a la parrilla · 0,105 × 0,016 m (en Big Smash, 200 g: 0,12 × 0,02 m) · 8.000
- pollo · filete de pollo a la plancha · 0,12 × 0,09 × 0,015 m · 8.000
- queso_cheddar · lámina naranja derretida que cae por los bordes · 0,09 × 0,09 × 0,003 m por lámina · 2.000 por lámina
- queso_provolone · lámina de provolone ahumado derretida, blanca amarillenta · 0,09 × 0,09 × 0,003 m · 2.000
- tocino · dos tiras crocantes onduladas · 0,10 × 0,025 × 0,004 m cada tira · 3.000 por porción
- lechuga · hoja verde ondulada · 0,12 m de ancho × 0,01 m · 6.000
- cebolla_caramelizada · montoncito de tiras doradas brillantes · 0,09 × 0,01 m · 4.000
- pina · rodaja de piña a la parrilla con marcas · 0,09 m de ancho, agujero de 0,025 m, 0,012 m de alto · 3.000
- huevo · huevo frito con la yema entera · 0,11 × 0,015 m · 3.000
- salsa_casa, salsa_jack, salsa_bbq, salsa_honey_mustard · capa fina con gotas en el borde · 0,09 × 0,003 m · 1.500 cada una. Colores: salsa de la casa como en mis fotos; Jack Daniel's, café oscuro brillante; BBQ, rojo oscuro; honey mustard, amarillo mostaza.

LAS 7 HAMBURGUESAS (nombre del archivo: capas de abajo hacia arriba; [opcional] = va en el archivo en su sitio, pero la web lo muestra solo si el cliente lo agrega)
1) oveja_negra.glb: pan_abajo, salsa_casa, lechuga, carne_cordero, queso_cheddar, tocino, cebolla_caramelizada, pina [opcional], huevo [opcional], pan_arriba
2) jack_daniels_cordero.glb: pan_abajo, salsa_casa, lechuga, carne_cordero, salsa_jack, queso_provolone, tocino, pina [opcional], huevo [opcional], pan_arriba
3) pina_lamb.glb: pan_abajo, salsa_casa, lechuga, carne_cordero, queso_provolone, tocino, pina, salsa_bbq, huevo [opcional], pan_arriba
4) big_smash.glb: pan_abajo, salsa_casa, lechuga, carne_res (200 g), queso_cheddar, tocino, cebolla_caramelizada, pina [opcional], huevo [opcional], pan_arriba
5) jack_daniels_res.glb: pan_abajo, salsa_casa, lechuga, carne_res (140 g), salsa_jack, queso_provolone, tocino, pina [opcional], huevo [opcional], pan_arriba
6) pina_grill.glb: pan_abajo, salsa_casa, lechuga, carne_res (140 g), queso_provolone, tocino, pina, salsa_bbq, huevo [opcional], pan_arriba
7) hamburguesa_pollo.glb: pan_abajo, salsa_honey_mustard, lechuga, pollo, queso_cheddar, tocino, pina [opcional], huevo [opcional], pan_arriba

LO QUE TE PIDO, EN ORDEN
Paso 1. Antes de empezar, dime con sinceridad: (a) ¿puedes crear tú mismo el .glb con Python y darme el enlace para descargarlo, con formas sencillas pero cumpliendo los nombres, el orden, la escala y los límites de arriba? (b) ¿puedes hacerlo con aspecto de comida real? Si no puedes hacer (b), dímelo; igual hacemos (a) para probar y después seguimos con el Paso 3.

Paso 2 (prueba). Si puedes hacer (a), haz SOLO oveja_negra.glb. Usa formas suaves (al menos 48 lados en lo redondo), colores parecidos a mis fotos y, si puedes, texturas sencillas hechas con Python (ruido para la miga, marcas de parrilla en la carne). Después de crearlo, vuelve a abrir el archivo y muéstrame este informe: la lista de objetos en orden con su altura (Y mínima y Y máxima en metros); los triángulos de cada uno y el total; cuántos materiales tiene cada uno; las texturas con su tamaño en píxeles; las extensiones de glTF que usa, y el peso del archivo en bytes. Si algo no cumple la lista de arriba, corrígelo antes de dármelo. Cuando yo lo apruebe, haz las otras 6 reutilizando las mismas piezas.

Paso 3 (camino realista). (i) Hazme una imagen de referencia por ingrediente (los 12 de la lista, sin las salsas) para subirla a un generador de 3D a partir de imagen (Meshy o Tripo). Cada imagen: el ingrediente solo, entero y centrado, sin tocar los bordes; vista 3/4 desde un poco arriba; fondo blanco liso; luz suave y pareja, sin sombras fuertes; aspecto de foto real de comida; sin plato, sin texto y sin otros objetos; cuadrada, de 1024 × 1024. Mantén el mismo estilo y la misma luz en todas. (ii) Dime qué opciones elijo en el generador (triángulos y no cuadriláteros; cantidad de triángulos según la lista; exportar en GLB). (iii) Escríbeme un script de Python para Blender (bpy, Blender 4.2 LTS o más nuevo) que haga todo esto:
- importe los .glb de cada ingrediente desde una carpeta (un archivo por ingrediente, llamado con su nombre exacto) y cree las 4 salsas como capas finas con su color;
- renombre cada objeto (y su malla) con su nombre exacto y una en un solo objeto las piezas de un mismo ingrediente;
- deje un solo material por objeto (si trae varios, que avise);
- escale cada uno a su medida real, aplique rotación y escala, y ponga el origen en el centro de su cara de abajo;
- reduzca los triángulos al máximo de cada ingrediente (Decimate) y las texturas a 1024 o 512 px; ponga metálico = 0;
- arme cada hamburguesa según su lista, apilando cada ingrediente sobre el de abajo según su altura real (que se monten 1 mm como máximo), con la base en altura 0 y centrada;
- borre cámaras, luces y objetos vacíos;
- exporte un .glb por hamburguesa con: formato glb, +Y Up, modificadores aplicados, imágenes JPEG de calidad 85, compresión Draco nivel 6 y SIN Meshopt;
- al final imprima el mismo informe del Paso 2 para cada archivo y avise en mayúsculas si alguno pasa de 1.572.864 bytes o de 50.000 triángulos.

Reglas para ti: no cambies ningún nombre de la lista, no agregues ni quites ingredientes, no inventes medidas distintas sin avisarme, y si algo de esta ficha no se puede cumplir, dime cuál y por qué.
```

### 5b. Prompt corto para los otros platos (sin capas)

Para los platos que no se personalizan por capas: Rack de Cordero, T-Bone
de Cordero, Corte de Brazo y Pierna, Seco de Chivo, Yaguarlocro, Bife de
Res, Costillas de Cerdo Baby Back, Filete de Pollo, Salmón, Super
Parrillada Personal, Picada de Pollo, Picada de Chorizo, Picada Mixta y
Nuggets de Pollo (Infantil). Te recomiendo hacer solo 3 a 5 «platos
estrella»; las porciones y las bebidas van con foto.

```text
Necesito el modelo 3D de un plato de mi restaurante para mostrarlo en mi web, en celulares. El plato es [NOMBRE DEL PLATO], servido como en la foto que te adjunto.

Cómo tiene que ser el archivo:
1. Formato glTF 2.0 binario (.glb), un solo archivo con las texturas adentro.
2. Peso máximo 1,5 MB (1.572.864 bytes); ideal, menos de 800 KB. Máximo 50.000 triángulos.
3. Dos objetos: «plato» (el plato, la tabla o el recipiente donde se sirve) y «comida» (todo lo demás, en un solo objeto). Nombres exactos, en minúsculas.
4. Tamaño real en metros (el plato mide unos [MEDIDA] cm de ancho). Eje Y hacia arriba; la base del plato en Y = 0, centrada en X = 0 y Z = 0. Rotación 0 y escala 1 aplicadas. Sin objetos padre.
5. Texturas JPEG de 1024 × 1024 px como máximo. Materiales opacos, metálico = 0. Nada de KTX2 ni Basis.
6. Compresión Draco si puedes; NO uses Meshopt.
7. Sin cámaras, sin luces, sin animaciones, sin mesa y sin texto.
8. La comida tiene que verse igual a la de la foto: no agregues ingredientes que el plato no lleva.

Antes de empezar, dime con sinceridad si puedes hacerlo con aspecto de comida real. Si no, hazlo con formas sencillas para probar, o hazme una imagen de referencia del plato (fondo blanco, vista 3/4, luz pareja, 1024 × 1024) para subirla a un generador de 3D como Meshy o Tripo. Al terminar, vuelve a abrir el archivo y dime: los objetos con su tamaño, los triángulos, las texturas con su tamaño y el peso en bytes.
```

### 5c. Prompt para las capas en 2D (mientras no haya modelo 3D)

```text
Necesito dibujos en capas de los ingredientes de una hamburguesa, para una web donde el cliente arma su hamburguesa: la web apila las capas una sobre otra, esconde las que el cliente quita y repite las que pide extra.

Hazme una imagen PNG por ingrediente, con fondo transparente, vista de lado ligeramente desde arriba (como una hamburguesa vista de frente a la altura de la mesa), todas con el mismo ancho (1200 px), el mismo estilo y la misma luz, y aspecto de comida real (no caricatura). Cada imagen recortada justo al borde del ingrediente, sin sombra en el suelo, sin plato y sin texto. Nombre de archivo = nombre exacto del ingrediente, en minúsculas y sin tildes:
pan_arriba, pan_abajo, carne_cordero, carne_res, pollo, queso_cheddar, queso_provolone, tocino, lechuga, cebolla_caramelizada, pina, huevo, salsa_casa, salsa_jack, salsa_bbq, salsa_honey_mustard.

Que el queso caiga un poco por los bordes y que la salsa tenga gotas en el borde. Mantén las proporciones reales: el pan mide unos 11 cm de ancho y la carne unos 2 cm de alto. Entrégame las imágenes en un .zip y una tabla con el alto de cada una en píxeles.
```

---

## 6. Si ChatGPT no puede hacer el modelo realista: paso a paso

1. **Fotos o imágenes de referencia.** Usa fotos tuyas de cada ingrediente
   o las imágenes que te dé ChatGPT en el Paso 3 (i). El ingrediente solo,
   fondo blanco, vista 3/4, luz pareja y 1024 px o más: es lo que recomienda
   Meshy.
2. **Generador de 3D, un ingrediente a la vez.**
   - **Meshy** (meshy.ai): Image to 3D, topología de triángulos, «Remesh»
     con la cantidad de triángulos de la tabla. Descarga en GLB. Las
     texturas salen a 2K: se reducen en Blender.
   - **Tripo**: tiene un límite de caras (para web recomienda de 10.000 a
     50.000), «Smart Low Poly» (de 500 a 20.000, para formas simples) y
     tamaño en metros («auto size»). Ojo: si eliges cuadriláteros, solo
     entrega FBX.
   - Las **salsas** no se generan: el script de Blender las hace como capas
     finas de color.
3. **Blender** (gratis, blender.org). Corre el script del Paso 3 (iii) en
   la pestaña *Scripting*. Si lo haces a mano: Archivo → Importar → glTF por
   ingrediente; doble clic en el Outliner para renombrar con la clave exacta;
   panel N → Dimensiones para la medida real; Ctrl+A → Rotación y escala;
   modificador Decimate hasta el número de triángulos (Overlays →
   Statistics); en el editor de imágenes, Imagen → Redimensionar a 1024 o
   512; mover en Z para apilar.
4. **Exportar.** Archivo → Exportar → glTF 2.0: formato «glTF Binary
   (.glb)», «+Y Up» marcado, «Apply Modifiers» marcado, imágenes en JPEG de
   calidad 85, compresión **Draco** marcada (nivel 6) y **Meshopt sin
   marcar**. Sin cámaras, luces ni animaciones.
5. **Revisar.** Pasa el archivo por el glTF Validator de Khronos, mira que
   pese menos de 1.572.864 bytes y vuelve a importarlo en Blender para ver
   los nombres en el Outliner.
6. **Subir** (después del visor nuevo, fila 5.2). Panel → Carta → Editar
   plato → «Modelo 3D» → Subir modelo. El panel revisa el archivo antes de
   guardarlo: peso, triángulos y que cada pieza coincida con un ingrediente
   de la receta.
7. **Probar en tu iPhone.** Abre /pedido, toca el plato, gíralo, toca «Separar
   ingredientes», quita la lechuga (debe desaparecer) y agrega huevo (debe
   aparecer).

**Primero una sola** (Oveja Negra). Si sale bien, las otras 6 salen de las
mismas piezas: unas 12 piezas generadas (la carne de res sirve para las dos
medidas) más 4 salsas hechas en Blender.

**Mientras no haya modelo**, la web mostrará la hamburguesa por capas en
2D, como tu boceto (fila 5.3 del plan). Esas capas dibujadas también las
puede hacer ChatGPT: el prompt está en la sección 5c.

---

## 7. Lista de control antes de subir

- [ ] Un `.glb` por hamburguesa, de menos de 1.572.864 bytes.
- [ ] Los nombres de los objetos son exactamente los de la sección 3; ni uno
      más ni uno menos (salvo, si quieres, una base o plato llamado
      `base_plato`, que siempre se ve).
- [ ] Un material por objeto; cada ingrediente una sola vez (la web repite
      el queso, el tocino o la carne extra).
- [ ] Están los opcionales (`huevo` y, donde no viene, `pina`).
- [ ] De pie (Y arriba), a tamaño real, la base en altura 0 y centrada.
- [ ] 50.000 triángulos o menos; texturas de 1024 px o menos, en JPEG.
- [ ] Draco sí; Meshopt no; KTX2 no; sin cámaras, luces ni animaciones.
- [ ] El glTF Validator no marca errores.

---

## 8. Fuentes (consultadas el 2026-10-14)

- glTF 2.0, Khronos (metros, +Y arriba, frente +Z): https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html
- Exportador glTF de Blender, manual 5.2 LTS (Draco; Meshopt con EXT o KHR; +Y Up; «cada ranura de material equivale a una primitiva de glTF»; JPEG recomendado para web): https://docs.blender.org/manual/en/latest/addons/scene_gltf2.html
- Meshy, formatos de exportación (GLB, FBX, OBJ, STL, 3MF, USDZ; el GLB lleva las texturas adentro): https://docs.meshy.ai/en/webapp/guides/platform/export-formats
- Meshy, API Image to 3D (triángulos de 100 a 300.000, 30.000 por defecto; textura de 2K por defecto): https://docs.meshy.ai/en/api/image-to-3d
- Meshy, precios (Free: 0 USD, 100 créditos y hasta 10 modelos al mes, licencia CC BY 4.0; Pro: 20 USD al mes, 10 USD el primer mes, 1.000 créditos, licencia privada): https://www.meshy.ai/pricing
- Meshy, Auto Split (solo modelos sin textura; 10 créditos; publicado el 2026-07-09): https://www.meshy.ai/tutorials/auto-split-3d-model-into-parts
- Meshy, consejos para la imagen de entrada: https://help.meshy.ai/en/articles/15723519-how-to-get-better-image-to-3d-results-in-meshy
- Tripo, API de imagen a modelo (límite de caras; Smart Low Poly de 500 a 20.000; cuadriláteros obligan a FBX; auto_size en metros; versión v3.1-20260211): https://developers.tripo3d.com/en/docs/generation-image-to-model/standard.md
- Tripo, segmentación de mallas (v1 geométrica; v2 semántica en beta del 2026-04-30; GLB): https://developers.tripo3d.com/en/docs/mesh-segment.md
- Rodin / Hyper3D (Gen-2.5; STL, FBX, OBJ, GLB, GLTF y USDZ; créditos gratis; precios no confirmados): https://hyper3d.ai/
- Hunyuan3D-Part (P3-SAM y X-Part; la versión abierta es «ligera»): https://huggingface.co/tencent/Hunyuan3D-Part
- Licencia de Hunyuan3D 2.0 (no rige en la UE, el Reino Unido ni Corea del Sur; más de 1 millón de usuarios al mes pide licencia aparte): https://huggingface.co/tencent/Hunyuan3D-2/blob/main/LICENSE
- TRELLIS.2 (MIT; tarjeta NVIDIA de 24 GB o más; GLB): https://huggingface.co/microsoft/TRELLIS.2-4B
- Contenedor de Python de ChatGPT (bash, pip y npm; 2026-01-26): https://simonwillison.net/2026/Jan/26/
- glTF-Transform (inspect, draco, optimize): https://gltf-transform.dev/cli · unión de mallas: https://gltf-transform.dev/modules/functions/functions/join
- glTF Validator de Khronos (revisa el archivo en el navegador, no lo sube): https://github.khronos.org/glTF-Validator/
- No se pudo confirmar: si Luma Genie sigue activo; los precios oficiales de Tripo (la página respondió 403) y de Rodin; y una función oficial de OpenAI para generar 3D (no se encontró ninguna).
