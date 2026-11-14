# 49 · Ideas para la versión 2 del sistema

> Aquí se guardan los pedidos del dueño que son demasiado grandes para la
> versión 1. Antes de empezar la v2, la v1 tiene que estar abierta al público y
> funcionando bien. Cada idea dice quién la pidió y cuándo, qué existe hoy,
> qué se pide (con las observaciones del dueño) y qué hay que resolver antes
> de programarla. Ninguna está decidida ni programada.

## V2-1 · Estudio de contenido: de la propuesta al video

**Pedido por el dueño el 5-nov-2026.** En sus palabras: que sea «un flujo para
que la gente no se pierda y sea fácil de entender».

### Lo que hay hoy (v1, `docs/16`)

- Cada semana llegan propuestas de contenido. El equipo las aprueba o las
  rechaza en Marketing → Contenido.
- Con una propuesta aprobada, la IA escribe el guion escena por escena, con el
  texto y los hashtags.
- Hay hasta 3 imágenes con IA por propuesta, hechas a partir de la foto real
  del plato. Antes de publicar se marca «el plato se ve igual al real» y se
  pone la etiqueta «Hecho con IA».
- El video por la API está **apagado a propósito** (D88): el modelo de video
  de Google no deja fijar la duración, y sin ella no se conoce el peor caso
  que el tope tiene que apartar antes de llamar. Hoy se copia el texto, el
  video se hace afuera y se sube el MP4.

### El flujo que pide el dueño, en cinco etapas

1. **Elegir y pulir las propuestas.**
   - El equipo elige las propuestas que le gustan.
   - Cada una se puede **editar a mano** o **pedirle a la IA que la
     corrija**, con una instrucción del tipo «más corta», «más cercana» o
     «nombra la promoción del jueves».
   - Cada versión queda guardada, con quién la cambió y cómo.
2. **Planificar el video antes de generarlo.** La IA arma un plan de rodaje
   escena por escena:
   - **La secuencia de tomas**, en un orden que tenga lógica.
   - **El movimiento de cámara:** fija, paneo, acercamiento, travelling o
     cenital.
   - **El tipo de toma:** plano general, plano medio o detalle del plato.
   - **El fondo:** tiene que ser **el restaurante real** o el fondo que
     corresponda a la propuesta, nunca un lugar inventado. Para eso, el
     sistema guarda fotos de referencia del local (fachada, salón, barra,
     mesas y cocina) y las usa en cada escena.
   - **Las personas:** inventadas y adultas, como ya pide el guion.
   - **Cada escena:** qué hacen, cuánto dura, el texto en pantalla y el
     sonido.
3. **Generar.** Se mandan los planes aprobados, y el sistema genera de cada
   propuesta lo que se pidió: el video, la imagen, el panfleto o la historia.
   Todo dentro del tope de gasto.
4. **Revisar.**
   - El equipo mira cada resultado y lo **aprueba**, lo **descarta** con
     motivo o **pide otra versión** con una instrucción.
   - Antes de publicar se marca «el plato se ve igual al real» y, si sale el
     local, «el local se ve como el real».
5. **Publicar y guardar** en la galería (más abajo).

### La continuidad: lo que falló en la prueba del dueño

El dueño hizo un video con los guiones de la v1, y el resultado **salía del
restaurante y luego la persona aparecía adentro comiendo la hamburguesa**: la
secuencia no tenía lógica. La v2 tiene que impedirlo:
- **Cada escena guarda dónde pasa** (afuera, la entrada, el salón, la mesa o
  la cocina) **y en qué momento** (antes de entrar, al pedir, al llegar el
  plato o al comer).
- **El orden sigue el mundo real.** Si la persona entra, se la ve entrar:
  afuera → entra → se sienta → pide → llega el plato → come. Un salto
  (cortar del salón a la calle, o del plato terminado al plato lleno) tiene
  que estar justificado en el plan y marcado como tal.
- **El mismo plato y la misma persona en todas las escenas:** la ropa, la
  mesa y la hamburguesa correcta, con la foto real del plato como
  referencia.
- **Una revisión automática de continuidad** antes de gastar en generar,
  como el crítico de las propuestas. Comprueba cada transición de lugar y de
  momento. Un plan con un salto sin justificar vuelve a la IA con el motivo,
  y el equipo aprueba el plan final.
- **Cuando sea posible, una escena = un clip de duración fija.** Así se
  revisa y se rehace solo la escena que falló, y se sabe el costo antes de
  pedirla.

### Estados claros, para que nadie se pierda

- **La propuesta:** nueva → elegida → editada (por una persona o por la IA)
  → plan aprobado → en producción → resultado listo → aprobada → publicada.
  En cualquier punto se puede **cancelar** o **descartar**, siempre con
  motivo.
- **Cada pieza** (video, imagen o panfleto): pedida → generando → lista →
  aprobada o descartada, o fallida con su motivo, por ejemplo «frenado por el
  tope».
- **Un tablero por columnas,** una por estado, con el historial de quién hizo
  qué y cuándo.

### La galería

- **Todo lo que se genera o se sube queda guardado:** videos, imágenes,
  panfletos, guiones y planes de rodaje. Sirve para volver a usarlo en otra
  ocasión.
- **Filtros:** por fecha, plato, propuesta, tipo, estado y red social.
- **Descargar a la PC.**
- **Compartir como en cualquier aplicación:** el botón «Compartir» del
  celular (WhatsApp y las demás) y un enlace temporal, firmado y con fecha de
  vencimiento, para mandárselo a alguien.
- **Favoritos** que la limpieza no borra. Para lo demás hay que decidir
  cuánto tiempo se guarda (espacio y costo del almacenamiento).

### Lo que hay que resolver antes de programarla

- **El costo:**
  - un tope por video y otro por mes, en la base, como los de hoy (reservar
    el peor caso antes de llamar);
  - clips de duración fija para conocer ese peor caso;
  - prepago en el proveedor sin recarga automática.
- **El proveedor de video:** el 3-nov-2026 el de Google no fijaba la
  duración (D88). Hay que volver a leer la documentación oficial al empezar.
- **Las referencias del local:** dónde se suben las fotos del restaurante y
  cómo se pasan al modelo («imagen a video» desde la foto real).
- **Lo legal:**
  - la etiqueta «Hecho con IA» y la marca de agua del proveedor;
  - el permiso por escrito si aparece una persona real (por ejemplo, alguien
    del personal);
  - que la política de privacidad lo cuente si se suben fotos con personas.
- **El almacenamiento:** el bucket privado `marketing-media` ya existe; falta
  ver el tamaño y la conservación.

## Otras ideas de la v2 ya registradas en otros documentos

| Idea | Dónde está |
| --- | --- |
| El video por la API, dentro del tope | `docs/16` (D88; B8.7 del plan de cierre) |
| La personalización armada desde la receta, el orden por altura y el extra como capa en 3D | `docs/10`, filas 5.1 y 5.2 (decisión del 25-oct) |
| El panel en los otros 5 idiomas | `docs/10`, fila 8.1 (F-23) |
