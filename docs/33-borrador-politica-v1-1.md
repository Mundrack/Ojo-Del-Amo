# 33 · Borrador de la política de privacidad v1.1 (mapa y envíos)

> **Borrador, sin publicar (H15b, 2026-10-11).** La política vigente es la
> versión `2026-10-09` en `messages/es.json` (`legal.privacy`, nueve
> secciones). La v1.1 es la que permite **encender** el mapa de entregas
> (`module_mapa`, H15b) y los envíos asistidos (H17): su base legal es
> cumplir el pedido, así que no pide un consentimiento nuevo, pero sí hay que
> informarlo (regla 8 de `docs/21`). Se publica después de la revisión LOPDP
> pendiente (P4) y con la aprobación del dueño. Publicar = cambiar el texto
> de `legal.privacy` en los siete idiomas, subir `PRIVACY_VERSION`
> (`lib/legal.ts`) y `app_settings.privacy_version`; la web ya pide volver a
> aceptar cuando la versión cambia (H06b).

## Cambios por sección

### 2 · «Qué datos recogemos y para qué» (se agrega)

> **Ubicación de entrega (opcional).** Si pides a domicilio, puedes marcar
> en un mapa dónde entregamos, moviendo un pin o usando la ubicación de tu
> teléfono (solo cuando tocas «Usar mi ubicación»). Guardamos ese punto
> redondeado a unos 11 metros, junto con la parroquia y una cuadrícula de
> unos 550 metros, para llegar a tu puerta y para saber, de forma agregada,
> en qué zonas de Quito pedimos más. Nunca guardamos el historial de
> ubicación de tu teléfono. La dirección escrita sigue siendo necesaria.

### 3 · «Cuánto tiempo los conservamos» (fila nueva)

| Dato | Se conserva | Después |
| --- | --- | --- |
| Punto del mapa (ubicación de entrega) | 90 días desde el pedido | Se borra; queda solo la parroquia y la cuadrícula, sin tu nombre |

### 4 · «Quién puede ver tus datos» (se agrega)

> - **OpenFreeMap** sirve las imágenes del mapa: tu navegador le pide las
>   imágenes de la zona que ves, y con eso recibe tu dirección IP, como
>   cualquier sitio web. No recibe tu nombre, tu pedido ni el punto que
>   marcas.
> - **El motorizado** que lleva tu pedido recibe la dirección y el punto de
>   entrega para llegar (cuando se activen los envíos asistidos).
> - Si se activan: el servicio de registro de errores (sin datos personales,
>   DR8) y el proveedor de correo (DR25).

### 9 · «Cambios en esta política»

Sin cambios de texto: el aviso de reaceptación ya existe. Se actualiza la
fecha de la versión.

## Lo que no cambia

- No hay finalidades nuevas de publicidad ni perfilamiento (eso es la v2,
  `docs/32`).
- El consentimiento del pedido sigue siendo el mismo: la ubicación es
  opcional y se usa para cumplir la entrega.

## Pendiente antes de publicar

- Revisión de la persona experta en LOPDP (P4) y aprobación del dueño.
- Traducir los cambios a los otros seis idiomas (`npm run i18n:sync` y
  revisión).
- Prueba del dueño del mapa con el GPS de su celular (H15b) y, después,
  encender `module_mapa` en Configuración → Módulos.
