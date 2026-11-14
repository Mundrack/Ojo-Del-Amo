# Textos legales: lo que se corrigió el 4-nov y lo que revisa el abogado (E10)

**Para qué es esta nota.** La revisión visual de la web del 3-nov encontró
frases de los términos que no decían lo que el sistema hace. Se corrigieron
el 4-nov en la rama local `lote4/p6` (sin publicar), **sin cambiar la versión**
de los términos y la política (sigue «2026-10-09»). La versión nueva completa
sigue siendo el borrador `docs/48-borrador-terminos-v2.md`, que espera tus
respuestas (TC-1 a TC-31) y al abogado. La decisión técnica es la D112 de
`docs/09-decisiones.md`.

## Actualización del 4-nov por la tarde: los servidores pasan a Estados Unidos y la versión sí sube (D122)

La producción se muda al proyecto de Supabase que administras tú
(`pbfzrteqrbbbzzordvgp`), que está en **Estados Unidos** (región
`us-east-1`), no en Canadá. La política decía «Supabase (base de datos y
archivos, servidores en Canadá)»: el día de la mudanza eso sería falso. Por
eso, en la rama local `lote7/produccion-pbfz` (sin publicar):

| Dónde | Antes | Ahora |
| --- | --- | --- |
| Política → Quién puede ver tus datos | «Supabase (base de datos y archivos, servidores en Canadá)» | «Supabase (base de datos y archivos, servidores en Estados Unidos, región us-east-1)» |
| La versión de la política y los términos | «2026-10-09» | **«2026-11-04»** («Versión del 4 de noviembre de 2026») |
| «Qué cambió», al confirmar un pedido | No había lista: enlazaba los términos | Dos puntos: los servidores pasan de Canadá a Estados Unidos, y el costo del envío (la corrección de arriba) |

**Esta vez la versión sube** (D122 de `docs/09-decisiones.md`), a diferencia
de la corrección del envío:
- cambia lo que el sistema hace con los datos (el país donde se guardan), no
  solo cómo se dice;
- la propia política promete «Si cambia, te pediremos aceptar la nueva»;
- un mismo número de versión no puede nombrar dos textos: la constancia de
  qué aceptó cada persona tiene que decir si leyó Canadá o Estados Unidos.

Quien aceptó la «2026-10-09» (con su cuenta o, sin cuenta, en su teléfono)
vuelve a ver la casilla en su siguiente pedido, con «Qué cambió». La
corrección del envío de arriba tampoco se había publicado, así que entra con
esta versión. El borrador completo (`docs/48`) sigue igual, ahora con
Estados Unidos, y su versión tendrá que ser posterior a la «2026-11-04».

En francés, italiano, alemán, portugués y chino solo se cambió el país en la
frase que ya estaba traducida, marcada como traducción automática sin
revisar; esas páginas avisan que prevalece el español.

### Lo que el abogado debe mirar de este cambio

1. **El país nuevo.** ¿Sigue valiendo que Supabase es un encargado y no una
   transferencia internacional (`docs/30` §6.3), ahora con la base en Estados
   Unidos? Estados Unidos no tiene declaración de nivel adecuado de la SPDP
   (tampoco la tenía Canadá). Las garantías siguen siendo el acuerdo de
   tratamiento de datos de Supabase.
2. **La reaceptación.** ¿Basta con pedir aceptar la versión nueva en el
   siguiente pedido (con «Qué cambió»), o hay que avisar antes, por ejemplo
   con un aviso en la web unos días antes? En el proyecto nuevo no hay
   ninguna cuenta de clientes todavía; la única cuenta de cliente que existe
   está en el proyecto anterior, y qué se hace con ella lo decides tú antes
   de apagarlo.
3. **Lo que la v1 todavía no nombra:** el país de Vercel (Estados Unidos),
   el correo de la factura, PayPhone, los avisos y el mapa. Se dejaron para
   la versión nueva (`docs/48`), para que este cambio sea solo el del país de
   la base. ¿Puede esperar, o conviene nombrar ya a Vercel con su país?

## Qué cambió en la web

| Dónde | Antes | Ahora | Por qué |
| --- | --- | --- | --- |
| Términos → Entregas a domicilio | «El costo de envío no está incluido en el total de la web: se acuerda por WhatsApp al despachar, según la distancia.» | «Si la web te muestra el costo del envío, se calcula por la distancia y se suma al total antes de que confirmes el pedido. Si no lo muestra, el costo de envío no está incluido en el total de la web: se acuerda por WhatsApp al despachar, según la distancia.» | Con el mapa encendido y las tarifas por distancia (Configuración → Envíos), la web cobra el envío y lo suma al total. El texto viejo decía lo contrario de lo que el cliente paga. El nuevo vale con el mapa encendido o apagado |
| Términos → Reservas | «Si pre-ordenas platos…» | «Si pides platos por adelantado…» | Ortografía: el prefijo no lleva guion. El sentido no cambia |
| Términos y Política → la versión | «Versión 2026-10-09» | «Versión del 9 de octubre de 2026» (en cada idioma) | Que se lea como fecha. Lo que se guarda como prueba de lo que aceptó cada persona sigue siendo «2026-10-09» |

En inglés se corrigió igual, a mano. En francés, italiano, alemán, portugués
y chino esas frases quedaron en inglés, marcadas para traducir
(`npm run i18n:completar`); las páginas legales ya avisan que en esos idiomas
la traducción es automática y prevalece el español.

**No se agregó ninguna obligación nueva.** Solo se corrigió lo que el texto
decía de más o de menos frente al sistema.

## Lo que el abogado debe mirar

1. **Corregir el texto sin subir la versión.** Las personas que aceptaron la
   versión «2026-10-09» antes del 4-nov leyeron la frase vieja del envío. La
   corrección no les pide aceptar de nuevo. ¿Basta así, o el cambio del envío
   pide subir la versión (y que todos acepten otra vez)? Subirla hoy obliga a
   publicar la versión nueva entera (`docs/48`), porque la prueba de los
   textos legales exige sus 8 temas.
2. **El resto de los términos vigentes** sigue con las frases que el
   borrador corrige (la tarjeta «aún no está disponible», «las reservas se
   confirman por WhatsApp», las cancelaciones sin el anticipo…): se arreglan
   con la versión nueva, no con correcciones sueltas.

## Datos que corriges tú en Configuración → Negocio

La revisión vio en el bloque «Responsable del tratamiento» de las dos
páginas legales datos que **no** vienen del código y que solo tú puedes
poner bien (no se cambiaron aquí):

- **Responsable: «Persona Natural».** Es el tipo de contribuyente, no un
  nombre. En «Razón social» va el nombre tal como consta en el RUC: si eres
  persona natural, tus apellidos y nombres; si la dejas vacía, la web pone el
  nombre comercial. Desde el 4-nov el campo lo dice debajo.
- **Correo: una dirección de pruebas** (terminada en `@ci.test`). Pon el
  correo real de privacidad o déjalo vacío (la web omite la fila).
