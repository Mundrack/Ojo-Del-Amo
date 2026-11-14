# Decisiones pendientes · El Ojo del Amo · 14 de octubre de 2026

Cada punto tiene tres líneas de qué es, qué necesito de ti y un espacio para tu respuesta. Escribe la respuesta al lado de «Tu respuesta» y me pasas el archivo (o me lo dictas en el chat).

## A · Decisiones de minutos que destraban fases enteras

**1. DR30 · Ajustes visuales de accesibilidad**
Qué es: cinco cambios de color y de texto para que la web pase la norma de contraste (dorado más oscuro en el tema claro, grises del texto de apoyo, enlaces subrayados, pie de página de 24 px y el título principal sin JavaScript). La maqueta está en tu escritorio: «El Ojo del Amo - Ajustes visuales (DR30).html».
Qué necesito: sí o no a cada uno de los cinco puntos (puedes aprobar unos y rechazar otros).
Tu respuesta: 1 ___ 2 ___ 3 ___ 4 ___ 5 ___

**2. DR43 · Qué queda cuando quito los datos fijos del negocio del código**
Qué es: hoy el código trae un respaldo fijo (BUSINESS) con nombre, RUC y correo por si la base no responde. La regla dice que esos datos viven en Configuración → Negocio, así que ese respaldo sobra.
Qué necesito: «mínimo fijo» (recomendado: solo el nombre del restaurante y el correo de privacidad, lo demás vacío) o «completo a mano» (tú escribes todos los valores de respaldo).
Tu respuesta: ___

**3. DR40 · Cifrar la cédula y el dato de facturación en la base**
Qué es: hoy la cédula del cliente y el identificador de facturación se guardan en texto normal dentro de la base (protegidos por permisos, pero no cifrados). Cifrarlos cuesta un día de trabajo y hace más lentas algunas búsquedas.
Qué necesito: «cifrar» o «dejar como riesgo aceptado con fecha» (y escribirlo así en la documentación).
Tu respuesta: ___

**4. DR34 · Qué puede hacer cada rol, en detalle**
Qué es: Empleado, Caja, Contabilidad, RRHH… Hoy hay una tabla propuesta en docs/25 §6.2. Las pantallas viejas todavía dicen «solo el administrador»; con tu tabla confirmada paso cada una a permisos.
Qué necesito: que confirmes la tabla o me digas qué cambiar (por ejemplo: «Caja también ve el inventario»).
Tu respuesta: ___

**5. DR37 · Antivirus para los documentos del personal**
Qué es: los PDF que sube el personal quedan «en revisión» hasta que tú los liberas a mano. Un servicio de escaneo (de pago, unos USD 5 al mes) los revisaría solo.
Qué necesito: «contratar» (te digo cuál) o «seguir a mano».
Tu respuesta: ___

**6. DR2 · Dominio propio o seguir en vercel.app**
Qué es: hoy la web vive en ojo-del-amo.vercel.app. Con dominio propio (unos USD 12 al año) hay que mover el correo de Auth, la configuración de Vercel y Search Console.
Qué necesito: «vercel.app por ahora» o el dominio que quieres comprar.
Tu respuesta: ___

**7. DR8 · Sentry para ver los errores de producción**
Qué es: una cuenta gratis que recibe los errores que pasan en la web y el panel, sin datos personales. Sin eso, un error en producción solo se ve si alguien lo cuenta.
Qué necesito: «crear la cuenta» (la creas tú con tu correo y me das el DSN) o «no por ahora».
Tu respuesta: ___

**8. DR25 · Proveedor de correo**
Qué es: el sistema manda correos (confirmación de cuenta, avisos de la IA, facturas). Hoy Integraciones acepta Gmail (puerto 465 con clave de aplicación) o Resend. Con dominio propio conviene Resend.
Qué necesito: «Gmail» o «Resend», y cargarlo en Integraciones con «Probar conexión».
Tu respuesta: ___

**9. DR32 · Licencia del repositorio**
Qué es: el archivo LICENSE dice bajo qué términos se puede usar el código. Para una tesis suele pedirse una licencia concreta o «todos los derechos reservados».
Qué necesito: lo que diga tu universidad (o «todos los derechos reservados» si no exige nada).
Tu respuesta: ___

**10. DR1 · Fecha de la defensa y alcance mínimo**
Qué es: con la fecha sé cuántas semanas quedan y qué entra sí o sí (la Fase F de la IA necesita 8 semanas de datos reales).
Qué necesito: fecha (aunque sea aproximada) y si el tutor exige multi-tenant o acepta la plantilla.
Tu respuesta: ___

## B · Preguntas cortas que salieron de tus pruebas

**11. «Matriz hija»**
Qué es: anoche dijiste que no podías crear «matrices hijas». Puede ser otra sucursal colgada de la Matriz en el árbol (ya se puede, con Sucursales encendido) u otra empresa con su propio RUC (eso es una entidad legal nueva en Gerencia → Sucursales).
Qué necesito: cuál de las dos.
Tu respuesta: ___

**12. Orden de los bloques del árbol**
Qué es: en el tablero nuevo los niveles hermanos se ordenan por nombre. Ordenarlos a mano (arrastrando para cambiar la posición) necesita una columna más y otra migración.
Qué necesito: «por nombre está bien» o «quiero ordenar a mano».
Tu respuesta: ___

**13. R35 · Volver un pedido de «pagado» a «sin pagar»**
Qué es: ya queda registrado quién lo hizo. Falta pedir un motivo de lista cerrada y un permiso aparte.
Qué necesito: ¿el administrador también debe dar motivo? ¿Se avisa al cliente?
Tu respuesta: ___

**14. Traducir lo pendiente con la clave de IA (regla 12)**
Qué es: el panel en francés, italiano, alemán, portugués y chino está en inglés (2 241 textos por idioma marcados como pendientes). Tu regla 12 dice «sin IA de pago para traducir». Con la clave que ya cargaste costaría menos de USD 2 traducirlo todo.
Qué necesito: «usa la clave para traducir» o «sigue la regla, se queda en inglés».
Tu respuesta: ___

**15. Tope de gasto de la IA (tu pedido de hoy)**
Qué es: un valor en dólares por semana y por mes; cuando se llega, la IA deja de llamar al modelo hasta el siguiente periodo y el panel muestra cuánto va gastado.
Qué necesito: los dos valores (por ejemplo USD 3 por semana y USD 10 por mes). Igual conviene poner un límite en la consola de Anthropic como segunda barrera.
Tu respuesta: semana ___ mes ___

**16. Segundo proyecto de Supabase («el que sí es»)**
Qué es: la CLI quedó conectada con tu cuenta personal y mencionaste otra base. Mi recomendación: transferir ese proyecto a la cuenta del negocio y usar la base limpia como entorno de pruebas (así las vistas previas de Vercel dejan de apuntar a producción).
Qué necesito: cuál es el proyecto real y si aceptas la transferencia.
Tu respuesta: ___

**17. R36 · Pulido para teléfono y tableta**
Qué es: pediste que el panel se vea bien en el celular. Sin una lista de pantallas no puedo acotarlo.
Qué necesito: las 3 a 5 pantallas que más usas desde el celular.
Tu respuesta: ___

**18. Las facturas que no cargaron al cambiar de idioma**
Qué es: lo reportaste el 12 de octubre; no he podido reproducirlo.
Qué necesito: en qué pantalla pasó y a qué idioma cambiaste.
Tu respuesta: ___

## C · Confirmaciones formales de protección de datos (ya están implementadas así; solo necesito tu «sí»)

**19. DR16 · Encendido por partes**: mapa y envíos con la política v1.1; clientes frecuentes con la v2. Tu respuesta: ___
**20. DR19 · Cómo se identifica al cliente frecuente**: con su cuenta web o con la cédula (guardada como huella, no en claro). Tu respuesta: ___
**21. DR20 · Qué se guarda de cada motorizado y por cuánto tiempo**: alias y teléfono, 30 días después de su último envío. Tu respuesta: ___
**22. DR23 · Ventana de 24 meses y umbral de «frecuente»**: 24 meses de historial y 3 pedidos para ser frecuente. Tu respuesta: ___

## D · Dos acciones que solo tú puedes hacer (no son decisiones)

**23. Contraseña mínima de 10 en Supabase**: Dashboard → Authentication → Providers → Email → «Minimum password length» = 10. Hecho: ___
**24. Confirmar que el proyecto Supabase anterior sigue eliminado**: si existiera, hay que rotar su clave sb_secret_. Hecho: ___
**25. Facturación de GitHub**: github.com → tu foto → Settings → Billing and plans → Plans and usage; revisa «Actions» (minutos usados del plan) y «Payment information»; si los minutos gratis se acabaron, agrega una tarjeta y en «Spending limits» pon un tope para Actions (USD 5 alcanza). Hecho: ___
