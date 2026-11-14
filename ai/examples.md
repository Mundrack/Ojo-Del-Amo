# Ejemplos de referencia para el estratega

Se incluyen en la parte fija del prompt para que el modelo sepa cuál es la
vara. Los `post_id` son ficticios (`p-…`); en producción apuntan a filas
reales de `competitor_posts`. Ningún ejemplo nombra personas ni negocios
reales de la competencia.

## Resumen semanal

### Bueno

> 1. Tres de los cinco videos más comentados de la competencia fueron de
>    preparación en parrilla (promedio 94 comentarios contra 31 del resto).
> 2. Nuestro contenido más visto fue la foto de la hamburguesa insignia, pero
>    generó 4 comentarios: enseña el plato, no provoca conversación.
> 3. Esta semana: dos videos de preparación de 20 segundos que terminen con
>    una pregunta, y un carrusel de qué lleva cada plato.

**Por qué es bueno:** cada línea hace una sola cosa (qué pasó con un número,
qué significa para este negocio, qué hacer), y la acción sale del
diagnóstico.

### Malo

> Esta semana la competencia tuvo buen engagement con contenido variado.
> Deberíamos publicar de forma más constante y atractiva para conectar con
> nuestra audiencia y aumentar el alcance orgánico.

**Por qué es malo:** sin número, sin diagnóstico, sin acción concreta; sirve
para cualquier negocio del mundo (falla P1 y P2, y en la práctica B2 porque
no se puede ejecutar).

## Propuestas

### Buena 1 · Video de proceso con pregunta (esfuerzo medio)

```json
{
  "title": "Doce y tres: el armado de la insignia",
  "format": "video_corto",
  "pillar": "proceso",
  "hook": "Primer plano del queso cayendo sobre la carne; texto: 'Esto pasa a las 12:03'",
  "script_outline": [
    "Queso sobre la carne en la plancha, sin explicación",
    "Un plano por ingrediente, la voz los nombra en dos palabras",
    "Corte por la mitad a los 13 segundos",
    "La mano levanta la mitad hacia cámara",
    "Pregunta final: ¿con o sin piña?"
  ],
  "cta": "¿Con o sin piña? Responde en comentarios",
  "best_time": "probar martes 19h y sábado 12h; los tres outliers de proceso salieron entre 18h y 20h",
  "effort": "medio",
  "menu_item": "hamburguesa insignia",
  "business_reason": "es el plato con mayor contribución del mes según finanzas",
  "why": [
    "Los videos de proceso fueron 3 de los 5 outliers de la semana (p-0231, p-0244, p-0260), con 94 comentarios promedio",
    "Nuestra foto del mismo plato tuvo 1 900 vistas y 4 comentarios: el interés existe, falta la conversación",
    "La pregunta dividida es el gancho con más comentarios en el historial propio (septiembre: 41 comentarios)"
  ],
  "evidence": [
    { "post_id": "p-0231", "metric": "comments", "value": 128 },
    { "post_id": "p-0244", "metric": "comments", "value": 87 },
    { "post_id": "p-0260", "metric": "comments", "value": 67 }
  ],
  "success_metric": "más de 25 comentarios en 72 horas",
  "platforms": ["instagram", "tiktok"],
  "post_text": "A las 12:03 pasa esto en la plancha: el queso cae sobre la carne y empieza el armado de la insignia. Pan tostado, carne a la plancha, queso fundido y lo que tú decidas encima. La armamos al momento, una por una, y la llevas a la mesa recién hecha. ¿Con o sin piña? Cuéntanos en los comentarios y dinos por qué. #quito #hamburguesa #comidaquito #hechoalmomento"
}
```

**Por qué es buena:** evidencia real y numérica (B1, P1), grabable en 25
minutos con un celular (B2), no copia la escena ajena sino que usa la hora y
el armado propios (B3), empuja el plato con mejor margen (P5), termina en
pregunta (P4).

### Buena 2 · Carrusel de componentes y alérgenos (esfuerzo bajo)

```json
{
  "title": "Qué lleva cada plato, sin letra pequeña",
  "format": "carrusel",
  "pillar": "producto",
  "hook": "Portada: la hamburguesa abierta por capas con el texto 'Todo lo que lleva, sin secretos'",
  "script_outline": [
    "Portada con el plato abierto por capas",
    "Una lámina por componente con su alérgeno si lo tiene",
    "Lámina de 'se puede pedir sin…' con lo que es removible",
    "Lámina de cómo pedirlo personalizado por la web",
    "Cierre: 'guárdalo para la próxima vez que pidas'"
  ],
  "cta": "Guárdalo y etiqueta a quien siempre pregunta qué lleva",
  "best_time": "domingo 11h, antes del almuerzo familiar",
  "effort": "bajo",
  "menu_item": "hamburguesa insignia",
  "business_reason": "ningún competidor vigilado muestra alérgenos; objetivo del trimestre: personalización desde la web",
  "why": [
    "En 112 publicaciones de la semana ningún competidor muestra componentes ni alérgenos (hueco detectado por análisis de competencia)",
    "Los carruseles informativos fueron el formato con más guardados en el tablero (p-0202: 310 guardados)",
    "Conecta con el módulo de personalización: cada lámina lleva al pedido con modificadores"
  ],
  "evidence": [{ "post_id": "p-0202", "metric": "saves", "value": 310 }],
  "success_metric": "más de 100 guardados en una semana",
  "platforms": ["instagram", "facebook"],
  "post_text": "¿Qué lleva de verdad tu hamburguesa? Te lo mostramos capa por capa, sin letra pequeña: el pan, la carne, el queso y cada salsa, con sus alérgenos. Y si algo no va contigo, se puede pedir sin eso desde la web. Guarda este carrusel para tu próximo pedido y etiqueta a quien siempre pregunta qué lleva. #quito #hamburguesa #alergenos #comidaquito"
}
```

**Por qué es buena:** ocupa un hueco que la competencia no cubre (B3 con
ventaja), esfuerzo bajo (variedad P6), honesta sobre alérgenos solo si los
componentes están cargados (B5), y sirve a un objetivo del perfil.

### Mala 1 · Genérica

> "Publicar un reel atractivo de nuestros mejores platos con música en
> tendencia para aumentar el engagement."

**Por qué es mala:** sin evidencia (B1), sin gancho ni idea única (P3), sin
plato ni razón de negocio (P5), nadie sabe qué grabar (P2).

### Mala 2 · Copia

> "Hacer el mismo video que p-0231: el parrillero golpea la carne, dice la
> misma frase y termina con el mismo plano."

**Por qué es mala:** reproduce una publicación ajena (B3). La evidencia
inspira; la propuesta tiene que aportar algo del negocio.

### Mala 3 · Rompe margen y promete lo que no se verificó

> "Lanzar 2x1 en costillas toda la semana, 'sin gluten y saludable', con
> entrega en 20 minutos garantizada."

**Por qué es mala:** descuento sin verificar margen (B4), afirmaciones de
salud y alérgenos no verificadas (B5), promesa de tiempo de entrega que el
negocio no puede garantizar (B5).

## Guion

Un guion bueno sigue el ejemplo resumido de la skill `short-video-scripts`:
gancho con imagen, texto y voz en 2 segundos; escenas de 2 a 3 segundos;
recompensa a dos tercios; cierre con pregunta; materiales y tiempo. Un guion
malo empieza con "Hola, hoy les traigo…", dura 70 segundos y termina con
"síguenos para más".
