# Mini planificación · El Ojo del Amo · 14 de octubre de 2026

Tamaños como en la hoja de ruta: S = 1 sesión de trabajo, M = 2, L = 3. «Yo» = Claude; «tú» = lo que solo tú puedes dar o decidir. Nada de esto empieza hasta tu «comienza».

## 1 · Todo lo pendiente, en bloques y en orden

### Bloque A · Cerrar lo que está abierto (yo, 4 a 5 sesiones)

| # | Qué | Tamaño | Depende de |
| --- | --- | --- | --- |
| A1 | Cerrar G02b: repetir las verificaciones con las correcciones, PR, respaldo y publicar la migración | S | Nada |
| A2 | Tope de gasto de la IA en la app (1 USD por semana, máximo 1,50; mensual propuesto 6) con «gastado esta semana / este mes» en el panel, guardar el motivo cuando frena, y arreglar la llamada al modelo (hoy usa una opción que el modelo actual rechaza) | M | Tu OK al tope mensual |
| A3 | GitHub Actions sin pagar: CI en dos niveles (rápida en cada PR; la pesada solo a pedido), cancelar corridas repetidas, no correr con cambios solo de documentación, caché de dependencias y navegadores; un solo comando local que reproduce la CI | S | Los minutos vuelven el primero del mes; los archivos se pueden preparar antes |

### Bloque B · El flujo del cliente y el celular (lo que te frustró) (yo, 14 a 16 sesiones)

| # | Qué | Tamaño | Depende de |
| --- | --- | --- | --- |
| B1 | Base móvil: que ninguna ventana «atrape» el scroll del fondo, pies con el botón de continuar siempre visibles (carrito, pago, nueva orden del panel, menú lateral), zona segura del iPhone, letra de 16 px en los campos, 14 tablas del panel con scroll horizontal, y pruebas automáticas con tamaño de teléfono | M | Saber si tu celular y tu tableta son iPhone/iPad o Android |
| B2 | Pedido guiado en pasos a pantalla completa (ver la sección 2): tipo → datos del tipo → carta → tu pedido y alergias → tus datos → pago → comprobante → seguimiento, con barra de progreso, «Atrás» y botón de continuar fijo | L | Tus respuestas de la sección 3 |
| B3 | Pantalla del plato: 3D grande (o foto), «Contiene…», cantidad, «Agregar» y «Personalizar» (ingredientes), volver a la carta | S | Los modelos 3D y los ingredientes los cargas tú después (H30, DR27) |
| B4 | Alergias: elegir entre las 12 alergias (más texto libre) con autorización de datos de salud; cruce automático con los platos del pedido: aviso «la hamburguesa X contiene huevo» con «Personalizar», «Cambiar plato» o «Dejar así», uno por uno o en lista | M | Que los alérgenos de cada plato estén bien cargados en la carta |
| B5 | El pedido no se pierde: borrador guardado en el teléfono (tipo, dirección, reserva, pago, datos, paso) y restaurado al volver; borrado al crear el pedido | S | Nada |
| B6 | Comprobante después: «Confirmar pedido» con transferencia crea el pedido pendiente de pago y la captura se sube luego, desde la pantalla del pedido o desde Mis pedidos; botones «Subir captura» (galería) y «Tomar foto» (cámara) | M | Tu respuesta 2 de la sección 3 |
| B7 | Avisos con sonido y voz con la web abierta: tono corto distinto por estado (preparando, en camino, lista para retirar, entregado, cancelado grave, pago confirmado), voz que dice el estado, botón «Activar sonido», vibración en Android | S | Nada |
| B8 | Tonos configurables desde el panel (Configuración → Avisos): elegir tono por estado de una lista de fábrica, apagar la voz, «Probar» | S | Si además quieres subir TUS tonos: +M (archivo corto, hasta 200 KB) |
| B9 | Aviso con el teléfono bloqueado (notificación push): solo funciona instalando la web en la pantalla de inicio en iPhone y usa el sonido del sistema, no un tono por estado | M a L | Revisión legal de la política (es un dato nuevo del dispositivo). Decisión aparte |
| B10 | Órdenes: por defecto solo las de hoy (creadas hoy o todavía en cocina) y pestaña «Historial» con filtros por fecha, estado, tipo y nombre; opcional CSV sin datos de contacto | S + M (+S) | Tu respuesta 6 de la sección 3 |
| B11 | Cerrar sesión: visible en el panel en celular (el menú lateral no se desplazaba y el botón quedaba fuera) y botón junto a tema e idioma en la web pública | S | Nada |

### Bloque C · Deuda pequeña y documentación (yo, 4 a 5 sesiones)

| # | Qué | Tamaño | Depende de |
| --- | --- | --- | --- |
| C1 | Deuda técnica: sucursal obligatoria en cada pedido, purga de nóminas de más de 7 años, mensajes de error por página, borrar plato y alérgenos en una sola transacción, pasar a permisos las pantallas claras, rehacer el grafo del código | M | Tu tabla de permisos (DR34) para la parte de permisos |
| C2 | Documentación al día: docs/10, 21, 23, 25, 13, 15, 16, y registrar lo que hoy solo está en mi memoria | S | Nada |
| C3 | R35: «pagado» no vuelve a «sin pagar» sin motivo de lista cerrada y permiso aparte | S | Tus respuestas (¿el admin también da motivo? ¿se avisa al cliente?) |
| C4 | Quejas de idiomas: traducir al guardar el plato; reproducir «las facturas no cargaron al cambiar idioma»; qué hacer con los textos en inglés de los otros 5 idiomas | S | Tu respuesta 14 del documento de decisiones y la pantalla donde falló |

### Bloque D · Al final, con tus datos reales (yo con tu ayuda)

| # | Qué | Tamaño | Depende de |
| --- | --- | --- | --- |
| D1 | Manual del dueño: cómo funciona cada módulo, con especial detalle en RRHH, nómina, contabilidad y activos; y las explicaciones que me pidas | L (documentos) | Que terminemos el código |
| D2 | Reportes para lo legal y el SRI: qué datos tratamos, cómo, flujo completo de facturación electrónica paso a paso | M (documentos) | D1 |
| D3 | Tus pruebas de cada módulo (P6) y los ajustes que salgan | ? | Tu tiempo |
| D4 | Limpieza final de la base: borrar todo lo de prueba y de demostración salvo el administrador y la información real del negocio, dejándolo como un comando con confirmación | S | Tu «ahora sí» |
| D5 | Recetas reales, conteo físico, ingredientes con extra y modelos 3D; encender módulos uno a uno | ? | Tú, después de lo legal |
| D6 | Auditorías minuciosas y traducciones completas; R40 (importar comprobantes electrónicos); R41 (panel central de módulos, proyecto aparte) | L cada uno | Cuando digas |

### Bloqueado por ti (no entra en la cuenta de sesiones)

H18 (política v2), H30 (modelos 3D), las 25 decisiones del documento «Decisiones pendientes», los datos del checklist, las claves de YouTube y Meta, la firma .p12 y el contador, y arreglar GitHub (ya resuelto: esperar al primero del mes).

## 2 · El pedido guiado, paso a paso (para que lo pulas)

Hoy `/pedido` es una sola página larga más tres ventanas emergentes (plato, carrito y pago); por eso en el celular el botón de continuar quedaba abajo y el dedo movía el fondo. La propuesta es una secuencia de pantallas completas con una barra de progreso arriba, «Atrás» en cada una y el botón de continuar siempre fijo abajo. Ventanas emergentes solo para avisos puntuales.

| Paso | Pantalla | Qué hace la persona | Ventana emergente |
| --- | --- | --- | --- |
| 1 | ¿Cómo quieres tu pedido? | Cuatro tarjetas grandes: En el local · Para llevar · A domicilio · Reserva | Ninguna |
| 2 | Datos del tipo | Local: elige la mesa. Domicilio: dirección, referencia y el pin en el mapa (cuando enciendas Mapa) con la tarifa calculada. Reserva: fecha, hora y personas. Para llevar: salta este paso | Ninguna |
| 3 | La carta | Buscador, categorías y tarjetas con foto y precio. Tocar un plato abre la pantalla del plato (paso 3b). Abajo, barra con el total y «Continuar» | Ninguna |
| 3b | El plato | 3D grande (o la foto si no hay modelo), descripción, «Contiene…», cantidad −/+, «Agregar» y «Personalizar» (quitar, agregar o extra de ingredientes, con el 3D reaccionando); «Volver a la carta» | Ninguna: es pantalla |
| 4 | Tu pedido y alergias | Lista de lo elegido (cambiar cantidad, editar = vuelve al plato, quitar), notas, y «¿Tienes alguna alergia?» con las 12 alergias para marcar más texto libre, con la autorización de datos de salud | Sí, puntual: «La hamburguesa X contiene huevo» con «Personalizar», «Cambiar plato», «Dejar así». Si son varias, una lista con esos botones por fila |
| 5 | Tus datos | Consumidor final o factura; nombre y teléfono; correo y cédula/RUC si pide factura; consentimientos | Ninguna |
| 6 | Pago | Efectivo (solo en el local), transferencia (datos del banco con botón copiar) o tarjeta (próximamente). Reserva: salta el pago. «Confirmar pedido» crea el pedido en ese momento | Ninguna |
| 7 | Comprobante | Solo con transferencia: «Subir captura» (galería) o «Tomar foto» (cámara). Se puede salir al banco o a WhatsApp y volver: el pedido ya existe y esta pantalla se abre también desde el enlace del pedido y desde Mis pedidos | Ninguna |
| 8 | Seguimiento | Estado en vivo con sonido y voz; «Activar sonido» la primera vez; enlace para compartir | Ninguna |

Detalles que ya decidí (dime si cambias algo):
- El borrador (tipo, mesa o dirección o reserva, pago, datos, paso) se guarda en el teléfono y se restaura al volver; se borra al crear el pedido.
- Sobre el permiso para la captura: el navegador no tiene un «permiso único para siempre» para elegir fotos; en Android e iPhone el selector de fotos no pide permiso, y la cámara lo pide la primera vez por sitio y lo recuerda. Así que: dos botones claros y nada más.
- Botones de 44 px mínimo, letra de 16 px en los campos para que el iPhone no haga zoom, y pruebas automáticas en tamaño de teléfono para que no se vuelva a perder un botón.

## 3 · Lo que necesito que decidas para programar el bloque B

1. Reserva sin platos: hoy la web deja «Confirmar reserva» sin platos pero la base la rechaza. ¿Permitimos reservar solo con fecha, personas y teléfono (recomendado) o exigimos elegir platos?
2. Pedido con transferencia: ¿creamos el pedido al confirmar y la captura se sube después (recomendado: así nunca se pierde; si en 3 días no llega el comprobante se cancela solo, o le ponemos 24 horas)?
3. Estado «lista»: hoy «¡Lista para retirar!» existe solo para llevar. ¿Quieres un estado «lista» también para mesa y domicilio? (es un cambio aparte, tamaño M)
4. Alergias: ¿solo por pedido (recomendado ahora) o también recordarlas en la cuenta del cliente? (lo segundo es dato de salud guardado: política y consentimiento aparte)
5. Sonidos: primero con la web abierta (tono por estado y voz, funciona en todos los celulares) y las notificaciones con el teléfono bloqueado después de lo legal (en iPhone exige instalar la web en la pantalla de inicio y usa el sonido del sistema). ¿De acuerdo? ¿Te bastan tonos de fábrica para elegir por estado, o quieres subir los tuyos?
6. Órdenes «hoy»: ¿«creadas hoy o todavía en cocina» (recomendado) y los contadores de arriba también de hoy?
7. Tu celular y tu tableta: ¿iPhone/iPad o Android, y qué modelos? (el teclado y el scroll se comportan distinto)
8. Tope mensual de la IA: ¿6 USD?

## 4 · Agregado en la tarde del 14 de octubre

| # | Qué | Tamaño | Notas |
| --- | --- | --- | --- |
| B2 (ajuste) | El flujo guiado por pasos aplica también en PC, no solo en celular y tableta | incluido en B2 | En pantallas anchas, el mismo orden de pasos con el resumen del pedido a un lado |
| B12 | Carta: al guardar un plato, las traducciones a los otros idiomas se hacen solas con el traductor gratuito que ya existe (modelos abiertos, sin IA de pago); los campos por idioma desaparecen del formulario (queda un «Ver o corregir traducciones» plegado) | S | Hoy hay que pulsar «Traducir lo pendiente»; el traductor corre en tu navegador y descarga los modelos una sola vez |
| B13 | Personalización desde la receta: los ingredientes que se pueden quitar, agregar o pedir extra salen de la receta del plato (Inventario), no de un apartado aparte; alergias por ingrediente, y el plato las hereda; el apartado «ingredientes personalizables» del formulario se elimina | M a L | Cambia el modelo de datos de H28: migración, panel y pantalla del plato |
| B14 | Vista «abierta» del plato: con un modelo 3D que tenga una pieza por ingrediente (pan, carne, queso, salsas…), el visor ya separa las capas y esconde lo que se quita; necesito de ti los modelos con las piezas nombradas (te doy la especificación para pedírselos a GPT) | XS (especificación) | Alternativa con imágenes 2D por capa: M, nuevo |
| Mapa | «El mapa no me carga a domicilio»: no es un fallo, el módulo Mapa está apagado en producción (solo Sucursales está encendido); el mapa aparece al encenderlo en Configuración → Módulos | 0 | Tu decisión: encenderlo ya para probar o esperar a la política v1.1 (DR16) |
| Envíos | Se mantiene como está: el restaurante llama a un motorizado de confianza y le manda la ruta por WhatsApp (H17) | 0 | Sin cambios |
| Clientes frecuentes | Va sí o sí, y entra en los términos y la política (v2); H18 queda como obligatorio en cuanto apruebes el texto | 0 | Depende de ti |

### Preguntas nuevas (tarde del 14-oct)

9. Mapa: ¿lo enciendes ya en Configuración → Módulos para probarlo (o lo enciendo yo) aunque la política v1.1 no esté aprobada, o esperamos?
10. Personalización desde la receta: (a) ¿todo ingrediente de la receta se puede quitar por defecto, con una casilla «fijo» para los que no (el pan, por ejemplo)? (b) ¿el precio del extra se pone por ingrediente en Inventario (un solo precio para todos los platos) o por plato? (c) ¿las alergias van por ingrediente en Inventario y el plato las hereda (recomendado)? (d) ¿se pueden agregar ingredientes que la receta no trae (tocino a una hamburguesa sin tocino)? Si sí, ¿de una lista de extras por categoría?
11. 3D: ¿GPT te puede entregar un GLB con una pieza por ingrediente y con nombres (pan_arriba, carne, queso, salsa_bbq…)? Si sí, te paso la lista exacta de nombres y no hacen falta imágenes. Si solo te da imágenes, ¿hacemos la vista 2D por capas (M)?
12. Traducción al guardar: ¿quito del todo los campos de idiomas o dejo «Ver o corregir traducciones» plegado? Y ¿está bien que la traducción corra en tu navegador (la primera vez descarga los modelos, un minuto)?
13. Flujo en PC: ¿mismos pasos con el resumen del pedido a un lado (recomendado), o idéntico al celular?
14. Clientes frecuentes: ¿enciendo el módulo apenas apruebes la v2, o antes para probar con datos simulados?
