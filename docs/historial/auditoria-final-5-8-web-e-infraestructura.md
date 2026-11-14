# Auditoría final · partes 5 y 8: la web pública y la infraestructura

**Fecha:** 25-oct-2026 (B9.3 del plan de cierre). **Rama:** `fase/b9-cierre`.
**Base:** la local del dueño (sembrada), con las migraciones hasta
`20261027480000` al empezar los arreglos. **Quién:** un revisor independiente
(Claude Opus 5.5 en un agente aparte, sin ver los arreglos) probó cada punto
en transacciones que se deshacen y con lecturas a la app local; producción no
se tocó. Claude (Opus 5.5) verificó cada hallazgo, escribió la prueba que
fallaba y lo corrigió. Cada uno va a `docs/41`.

## Método

Parte 5, la web pública: cada RPC que puede llamar `anon`, el registro y los
perfiles, las redirecciones, el XSS, las cabeceras en vivo, las acciones de
servidor y las rutas `/api`. Parte 8, la infraestructura: el Storage y sus
policies, las Edge Functions y sus dependencias, los secretos (árbol e
historial), la CI, Jenkins y la configuración de Next y Vercel.

## Hallazgos y arreglos

| Falla | Severidad | Qué pasaba | Arreglo |
| --- | --- | --- | --- |
| F-174 | Media | Cualquiera, también sin sesión, subía capturas de 5 MB al bucket de comprobantes sin límite, y nada borraba las que nadie usó (R11) | La base reserva la ruta, con tope por conexión y entre todos; la limpieza diaria se lleva lo que nadie usó en 24 horas (`20261027490000`) |
| F-175 | Media | Las librerías `npm:` de las Edge Functions no pasaban por la auditoría: nodemailer 6.9.16 tenía unos 19 avisos altos y supabase-js iba sin versión | nodemailer 10.2.1, supabase-js 2.117.3 fijo, la auditoría junta y revisa los `npm:` y el correo de una factura sale solo a una dirección simple |
| F-176 | Baja | Tres scripts que escriben en la base no tenían la guardia «solo local» (regla B13) | `scripts/solo-local.mjs` en los tres y una prueba que corre cada script contra una base inventada |
| F-177 | Media (encontrada al arreglar F-176) | `npm run recetas:importar` no arrancaba desde F-133: un import con el alias `@/lib` | El import va relativo y con `.ts` |
| F-178 | Baja | Unsplash permitido en el optimizador de imágenes y en la CSP sin uso, `X-Powered-By` y `.env*` sin ignorar; además, una URL de otro host rompía la carta | Fuera Unsplash, `poweredByHeader: false`, `.env*` ignorados y la carta muestra la silueta |

Un detalle de F-174 que vale para el futuro: **una policy de Storage no puede
contar nada.** Storage prueba el permiso en una transacción que se deshace y
escribe el archivo después como superusuario; se comprobó en la pila local
con una policy de prueba que anotaba lo que veía (y no quedó nada). Por eso el
tope va en una RPC aparte, que sí guarda su conteo.

## Lo que se revisó y está bien

- **Las RPC del público:** `create_order` y `create_reservation` tienen tope
  por IP, por teléfono y entre todos; `client_ip` toma `cf-connecting-ip`, que
  no se falsifica; el seguimiento pide un uuid v4, 20 por vez y 60 por minuto;
  las capturas no se reemplazan; los avisos push solo aceptan los servicios
  conocidos (sin SSRF); los `get_*` dan solo datos públicos.
- **Registro y perfiles:** `handle_new_user` fuerza el rol `cliente` y
  `guard_profile` no deja cambiarse el rol ni el correo.
- **Redirecciones:** `safeInternalPath` resiste `//evil`, `/%5Cevil` y
  `https://…`.
- **XSS:** solo dos `dangerouslySetInnerHTML` (el script del tema, con nonce,
  y el JSON-LD con `<` escapado); los enlaces de redes deben empezar con
  `https://`.
- **Cabeceras en vivo:** CSP con nonce y `strict-dynamic`, `frame-ancestors
  'none'`, `object-src 'none'`, HSTS, `nosniff`, `X-Frame-Options` y
  `Referrer-Policy`.
- **Servidor:** cada acción de servidor revisa permisos; las sesiones se
  validan con `getUser()`; `/api/csp-report` tiene tope de tamaño y de
  frecuencia y `/api/health` no da datos.
- **Edge Functions:** las 12 sin `verify_jwt` se autorizan con el token de
  Vault o `is_admin()`; las `*-simulado` responden 404 fuera de la pila local.
- **Storage:** `menu-images` y `menu-models` son públicos a propósito; los
  otros 8 son privados, con tipo y tamaño máximos.
- **Secretos y CI:** el escáner está limpio en el árbol y en el historial; la
  CI usa `pull_request` (no `pull_request_target`) con `contents: read`; el
  respaldo solo sube `*.gz.age`; Jenkins escucha solo en 127.0.0.1.

## Pruebas

`verificar-capturas-con-tope.sql` (falla sin la migración), `verify:schema` §3
(sin reservar no se sube), `entradas-externas.test.ts`, `sri-recepcion.test.ts`
(el destinatario), `scripts-solo-local.test.ts`, `csp.test.ts` y
`menu-images.test.ts`; `npm run audit:deps` con las librerías de las
funciones; `npm run check` (1 428 pruebas), el build y las e2e de pagos,
reservas por cuentas, pedido guiado, retención, integraciones (nodemailer 10
contra Mailpit), imágenes y rutas contra la base local. En vivo: sin
`X-Powered-By` y el optimizador responde 400 a una URL de Unsplash.

## Para el dueño

- **La lista de tus paneles** (Supabase, Vercel, GitHub y la IA) está en
  `docs/dueno/guias/revisar-paneles-de-cuentas.md`: es la parte B11.6.
- **Las capturas de pago** se suben igual que antes para el cliente; si
  alguien sube muchas seguidas desde la misma conexión, la web le pide
  esperar unos minutos.
- **Las funciones del servidor** usan versiones nuevas de sus librerías: se
  publican con la próxima publicación.
