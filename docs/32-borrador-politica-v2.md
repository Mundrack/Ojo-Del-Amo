# 32 · Borrador de la política de privacidad v2 (clientes frecuentes)

> **Borrador, sin publicar (H14, 2026-10-11).** La política vigente sigue
> siendo la v1.1 en `messages/es.json` (`legal.privacy`). Este texto solo
> agrega las finalidades **opcionales** del programa de clientes frecuentes;
> se publica en H18, con `module_clientes` encendido y después de la revisión
> de la persona experta en LOPDP (P4). Mientras tanto la frase «No usamos
> tus datos para publicidad … ni tomamos decisiones automatizadas» sigue
> siendo cierta y se mantiene.

## Qué cambia respecto a la v1.1

1. En «Qué datos recogemos y para qué» se agrega un apartado nuevo, **«Clientes frecuentes (opcional)»**.
2. La frase «No usamos tus datos para publicidad, no los vendemos ni tomamos decisiones automatizadas que te afecten» pasa a: «No vendemos tus datos. Solo usamos tu historial de pedidos para reconocerte como cliente frecuente o para enviarte promociones **si tú lo autorizas** con las casillas de abajo, y puedes retirar esa autorización cuando quieras. No tomamos decisiones automatizadas que te afecten».
3. En «Cuánto tiempo guardamos tus datos» se agrega la fila del perfil de cliente frecuente.
4. En «Tus derechos» se agrega cómo retirar el consentimiento.

## Texto propuesto del apartado nuevo

### Clientes frecuentes (opcional)

Si quieres, puedes unirte a nuestro programa de clientes frecuentes. Es
voluntario: puedes pedir sin unirte y nada cambia.

**Qué autorizas, con dos casillas separadas que vienen sin marcar:**

- **Reconocerte como cliente frecuente** (`cliente_frecuente`): usamos tus
  pedidos **a partir del momento en que aceptas** para contar cuántas veces
  has venido, qué sueles pedir y sugerirte platos. No miramos pedidos
  anteriores a tu aceptación.
- **Enviarte promociones** (`contacto_promociones`): te escribimos por
  WhatsApp o correo con novedades y ofertas. Puedes aceptar una casilla y no
  la otra.

**Cómo te identificamos:** por tu cuenta en la web o, si te unes en el
local, por tu cédula, que guardamos protegida (no se puede leer tal cual) y
mostramos enmascarada. Nunca usamos la cédula que pones en una factura para
esto.

**Cuánto tiempo:** analizamos tus pedidos de los últimos **24 meses**.
Pasado ese tiempo, tu perfil se desvincula de tu nombre o se suma a las
estadísticas generales. El número de pedidos a partir del cual te
consideramos «frecuente» lo fija el restaurante y puedes preguntarlo.

**Retirar la autorización:** en cualquier momento, desde **Mi cuenta** o
diciéndolo en el local. Tiene efecto inmediato: dejamos de usar tus pedidos
para esto y de contactarte. Retirarla no borra tus pedidos (los necesitamos
para la contabilidad), solo deja de usarlos para reconocerte.

**Si te uniste en el local:** guardamos quién registró tu aceptación, cuándo
y con qué versión de este texto, y el restaurante archiva el formulario que
firmaste.

### Cuando una autoridad pide tus datos (G06)

Si un juez, una fiscalía, la Superintendencia de Protección de Datos u otra
autoridad con competencia legal nos pide datos tuyos por escrito, se los
entregamos sin pedirte permiso (LOPDP art. 36.3), pero **solo lo que ese
oficio pide**: los titulares y el periodo que indica, nunca más (art. 11).
No guardamos nada «por si acaso»: entregamos lo que ya existe por tus
pedidos, tus facturas o tu cuenta. Cada entrega queda en un registro interno
(qué se entregó, a quién, cuándo y la huella del archivo), lo aprueba la
persona responsable con un segundo factor de seguridad y no se comparte con
nadie más. Te avisaremos cuando la ley lo permita y el caso lo aconseje; no
lo hacemos de forma automática.

### Avisos con el teléfono bloqueado (opcional, 6.9)

Si tocas «Avisarme cuando avance» en el seguimiento de tu pedido, tu
navegador nos da una dirección de su servicio de avisos (Google, Apple,
Mozilla o Microsoft) y dos claves para cifrarlos. Las usamos solo para
avisarte los cambios de ese pedido: el aviso viaja cifrado y dice el estado
del pedido, nada más. Las borramos cuando tu pedido termina (entregado o
cancelado) o si el servicio nos dice que ya no existen. Puedes quitar el
permiso en los ajustes de tu navegador cuando quieras.

## Cuánto tiempo guardamos tus datos (fila nueva)

| Dato | Se conserva | Cómo se retira |
| --- | --- | --- |
| Perfil de cliente frecuente (con tu autorización) | 24 meses desde cada pedido | Se desvincula o se agrega; antes, si retiras la autorización |
| Registro de entregas a autoridades (qué, a quién, cuándo, huella) | 5 años desde la entrega, como la bitácora | No se retira antes: es la prueba de que se cumplió la ley |
| Dirección y claves de los avisos de tu teléfono (si los pediste) | Hasta que tu pedido termina | Se borran solas; antes, si quitas el permiso en tu navegador |

## Pendiente antes de publicar

- Revisión de la persona experta en LOPDP (P4) y aprobación del dueño.
- Decidir el umbral de «frecuente» (DR23) y escribirlo en Configuración → Marketing (H16).
- Publicar junto con `module_clientes` (H18) y subir `privacy_version`.
- Revisar con la persona experta el apartado «Cuando una autoridad pide tus datos» (G06, LOPDP arts. 11, 12 y 36.3; reglamento art. 23).
- Revisar el apartado «Avisos con el teléfono bloqueado» (6.9): después de publicarlo, el dueño los enciende en Configuración → Avisos.
