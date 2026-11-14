# 09 · Registro de decisiones

Por qué las cosas están como están. **Lee esto antes de "arreglar" algo que
parece raro** — puede estar así a propósito.

Formato: decisión · contexto · alternativas descartadas · consecuencias.

---

## D1 · La seguridad vive en Postgres, no en el frontend

**Contexto.** La app no tiene backend propio: el navegador habla directo con
Supabase. Cualquier validación en React se salta con F12.

**Decisión.** Toda regla que afecte plata, inventario o estados se implementa
como función de Postgres (`SECURITY DEFINER`) o como policy RLS.

**Descartado.** Añadir API routes de Next.js — habría funcionado, pero
duplicaría la capa de auth y dejaría a RLS como red de seguridad muerta.
Postgres ya tiene transacciones y locks, que es justo lo que hacía falta.

**Consecuencia.** Parte de la lógica de negocio vive en SQL, no en TypeScript.
Es menos cómodo de leer y no lo cubren los tipos. A cambio, **es imposible de
saltar desde el cliente**.

---

## D2 · El stock se reserva al CREAR el pedido, no al pagarlo

**Contexto.** La idea inicial era descontar al marcar el pedido como pagado.

**Decisión.** Se descuenta al crear el pedido. Al cancelar, se devuelve.

**Por qué.** En efectivo y transferencia el pago se confirma **después**,
a veces mucho después. Entre pedir y pagar, el sistema creería que todavía
hay ingredientes y aceptaría pedidos de más. Cocina compromete el ingrediente
cuando entra el pedido, no cuando entra la plata.

**Consecuencia.** Un pedido abandonado retiene stock hasta que alguien lo
cancele. Aceptable en un restaurante (los pedidos se resuelven en minutos);
en e-commerce haría falta expirar reservas.

**Revisión de 1.7 (2026-10-15).** La reserva no se resuelve en minutos: se
acepta hasta 90 días antes y, desde 1.7, la web siempre la crea con los
platos del grupo. Cada reserva web retiene el stock de sus platos desde que
se crea hasta su fecha (o hasta que DR39 la cancela por abandonada, contando
desde su fecha), y el movimiento «venta» del inventario (H34) queda fechado
el día en que se reservó. Con recetas reales, una reserva grande para
diciembre puede dar `out_of_stock` a los pedidos de hoy aunque el local
reponga antes. No se cambió la lógica de stock en 1.7: descontar el día de
la reserva (y contar la venta ese día en Finanzas) es la fila 4.4 del plan
de la fase 2, que el dueño ya aprobó (`docs/03`, «Cambios de 1.7»; `docs/10`).

---

## D3 · Un plato sin receta se vende sin límite

**Contexto.** El control de stock depende de que exista la receta del plato.
Cargar 59 recetas antes de activar el sistema habría bloqueado todo.

**Decisión.** Solo los platos con receta descuentan inventario y pueden
agotarse. Los demás se venden libremente.

**Descartado.** Bloquear los platos sin receta — más estricto, pero dejaba la
web sin vender hasta cargar todas las recetas.

**Consecuencia.** Mientras no haya recetas cargadas, **el control de stock no
hace nada**. No es un bug: es esta decisión. Tenerlo presente al diagnosticar
"por qué no se agota nunca".

---

## D4 · El admin usa la misma función que el público

**Contexto.** El panel podía seguir insertando directo (tiene policy propia).

**Decisión.** `NewOrderModal` también llama a `create_order`.

**Por qué.** En un restaurante la mayoría de los pedidos los crea el personal
en el local. Si esos fueran por otro camino, **no descontarían stock** y el
inventario quedaría inservible.

**Consecuencia.** Hubo que darle a `create_order` un modo admin: puede fijar
`status`/`payment_status` (cobra en caja al momento) y crear reservas sin
platos. Los valores se validan igual contra la lista permitida.

---

## D5 · Los locks de Postgres son la cola

**Contexto.** Se pidió manejar 100 pedidos simultáneos sin desbordar el
sistema ni dejar peticiones colgadas.

**Decisión.** No se construyó ningún sistema de colas. `SELECT … FOR UPDATE`
ordenado por `id` sobre las filas de inventario serializa los pedidos
concurrentes.

**Descartado.** Redis + workers, o una tabla de cola con polling. Ambos
añaden infraestructura, puntos de fallo y latencia, para resolver algo que
Postgres ya hace bien.

**Por qué el `ORDER BY id`.** Si dos pedidos tomaran los candados en orden
distinto (uno carne→pan, otro pan→carne) se bloquearían mutuamente:
deadlock. En el mismo orden, el segundo solo espera.

**Consecuencia.** Verificado: 20 simultáneos contra 10 unidades → 10 y 10,
stock exacto en 0, 1.15 s, cero colgados. **Si agregas otro bloqueo de
inventario, ordénalo igual.**

---

## D6 · `create_order` devuelve errores, no los lanza

**Contexto.** Un `RAISE EXCEPTION` en Postgres llega al cliente como error
genérico y obliga a parsear texto para saber qué pasó.

**Decisión.** Devuelve `{ok: false, error, message}` con HTTP 200, y el
`message` ya viene redactado en español.

**Consecuencia.** El cliente debe revisar **dos** cosas: `error` (fallo de red
o de Postgres) y `result.ok` (rechazo de negocio). Mirar solo `error` hace que
un pedido rechazado por stock pase como exitoso. Está documentado en
[03 · Pedidos](03-pedidos.md) porque es fácil de olvidar.

---

## D7 · `stock_consumed` guarda un snapshot y `stock_restored_at` dice si ya se devolvió

**Contexto.** Al cancelar un pedido hay que devolver el inventario; al
reactivarlo, volver a reservarlo; al borrarlo, devolverlo también.

**Decisión.** Guardar `{inventory_item_id: cantidad}` en la orden al crearla y
marcar con `stock_restored_at` cuándo se devolvió. El trigger
`order_status_guard` devuelve una sola vez al cancelar, vuelve a descontar al
reactivar (`cancelada → nueva | preparando`, rechazando si no alcanza) y
bloquea cualquier otra salida desde `cancelada`; `restore_stock_on_delete`
devuelve al borrar.

**Por qué.** Las recetas cambian: recalcular desde `recipes` devolvería
cantidades equivocadas. Y el snapshot **no se vacía** (como hacía la versión
anterior) porque hace falta para volver a reservar al reactivar; la marca de
fecha es la que evita devolver dos veces.

**Consecuencia.** `supabase/migrations/20261007100200_funciones.sql` es la
única fuente de esta lógica; `scripts/verificar-esquema.mjs` (sección 7) la
prueba en cada corrida: cancelar 10 devuelve 10, cancelar de nuevo no duplica,
reactivar 3 descuenta 3, reactivar sin stock se rechaza, borrar devuelve.

---

## D8 · Ingresos = órdenes no canceladas, no solo las pagadas

**Contexto.** Decisión contable, no técnica.

**Decisión.** La facturación cuenta todas las órdenes no canceladas por
`created_at`. Lo cobrado se muestra aparte.

**Por qué.** El dueño quiere ver la facturación del día apenas entran los
pedidos, no cuando cada cliente termina de pagar. "Cobrado" responde otra
pregunta: qué falta por cobrar.

**Consecuencia.** Ingresos y caja **no cuadran** entre sí, y está bien. Si
alguien reporta esa diferencia como bug, es esta decisión.

---

## D9 · `finance-pure.ts` separado de `finance.ts`

**Contexto.** `finance.ts` importa `lib/supabase/server.ts` → `next/headers`.
Importarlo desde un Client Component metía `next/headers` en el bundle del
navegador y **rompía el build en Vercel**.

**Decisión.** Los cálculos puros (`amountOnDay`, `monthlyBurn`) viven en
`finance-pure.ts`, sin dependencias de servidor. `finance.ts` los re-exporta.

**Consecuencia.** Regla permanente: **toda función de finanzas que un
componente de cliente pueda necesitar va en `finance-pure.ts`**. (Commit
`e1c6b07`.)

---

## D10 · Las funciones de finanzas nunca lanzan

**Contexto.** Un fallo de red al consultar Supabase tumbaba el panel entero.

**Decisión.** Todas capturan y devuelven ceros.

**Consecuencia — importante.** Un error se ve **exactamente igual** que un día
sin ventas. Si el dueño ve $0 y hubo ventas, hay que mirar los logs, no la
interfaz. Es la razón principal por la que el rastreo de errores está en el
plan (fase 5).

---

## D11 · Los nombres de color no significan colores

**Contexto.** El diseño nació oscuro; después se agregó tema claro.

**Decisión.** Mantener los nombres (`--ojo-black`, `--ojo-cream`) e invertir
sus **valores** según el tema.

**Consecuencia.** `--ojo-black` es **crema** en tema claro. Suena absurdo, pero
permite que `bg-ojo-black/60` sobre una foto la oscurezca en tema oscuro y la
aclare en tema claro, sin una sola condición en el código. Renombrarlo
tocaría cada componente.

---

## D12 · La carta de respaldo sirve para mirar, no para pedir

**Contexto.** `menu-loader.ts` cae a un catálogo estático si Supabase falla,
para que la web nunca se vea rota.

**Decisión.** Los ids del respaldo son `local-<nombre>`, no uuids.

**Consecuencia.** Si alguien intenta pedir con el respaldo activo,
`create_order` responde `invalid_items`. Aceptable: solo ocurre si Supabase
está caído, y en ese caso tampoco se podría guardar el pedido.

---

## D13 · Documentar solo lo verificado

**Contexto.** Esta carpeta.

**Decisión.** Lo que no se comprobó contra el código o la base real se marca
`(sin verificar)`.

**Por qué.** Documentación que miente es peor que no tener documentación:
lleva a decisiones equivocadas con confianza.

---

## D14 · La base de datos vive en `supabase/migrations/`, consolidada y con enums

**Contexto.** El esquema original nunca estuvo versionado; se parchó con
migraciones sueltas (v2…v8) en la raíz del repo, y el proyecto Supabase fue
recreado desde cero el 2026-10-07.

**Decisión.** Un solo esquema consolidado en cinco archivos con timestamp
(tipos, tablas, funciones, RLS, triggers/storage/realtime) + `seed.sql`
separado, todo idempotente y no destructivo. Los conjuntos cerrados son
`enum`; todo texto público tiene longitud máxima; toda FK tiene índice; toda
función valida la forma de la entrada **antes** de castear.

**Descartado.** Mantener los parches históricos como archivos (ya están en
git) y seguir con `text + CHECK` (admitía valores legacy que el código
seguía enviando).

**Consecuencia.** El código TypeScript que usaba valores legacy (`pendiente`
como estado de cocina) se tuvo que corregir; cualquier cambio futuro de
esquema es una migración nueva, nunca un cambio a mano.

---

## D15 · El admin se promueve con un paso explícito, nunca por correo

**Contexto.** El trigger de registro asignaba `role = 'admin'` al correo del
dueño. Con "Confirm email" desactivado (como recomendaba la guía), cualquiera
que se registrara con ese correo antes que el dueño entraba al panel.

**Decisión.** `handle_new_user` crea **siempre** `cliente`. El admin se crea
en el dashboard y se promueve con `update profiles set role='admin'` desde el
SQL Editor (el guardián de perfiles deja pasar a `postgres`).

**Consecuencia.** Un paso manual más al instalar, documentado en
`supabase/README.md`. A cambio, no existe ningún camino automático hacia el
rol admin.

---

## D16 · La pista de auditoría no tiene clave foránea y registra el borrado

**Contexto.** `order_events` nació con `references orders on delete cascade`:
al borrar un pedido desaparecía su historial, y el borrado —la operación más
sensible— no dejaba rastro.

**Decisión.** `order_events.order_id` sin FK; el trigger `log_order_delete`
(AFTER DELETE) registra `eliminado` con total y nombre del cliente.

**Descartado.** Soft delete (marcar en vez de borrar): más robusto, pero
cambia el panel y las consultas de finanzas; queda como mejora futura.

**Consecuencia.** Pueden existir eventos de pedidos que ya no existen; es
exactamente lo que se quiere de una auditoría.

---

## D17 · Comprobantes: público para leer por URL, listar y borrar solo el admin, cola de borrado

> **Cerrada en H14 (2026-10-11):** el bucket es privado (migración
> `20261011040000`); el admin abre cada comprobante con una URL firmada de
> vida corta (`ReceiptLink.tsx`). Lo demás de esta decisión sigue vigente.

**Contexto.** La policy `SELECT` del bucket para `anon` permitía **listar**
todos los comprobantes con la clave pública (leer por URL pública no pasa
por RLS, listar sí). Además Supabase prohíbe borrar objetos de Storage desde
SQL (`storage.protect_delete`), así que `delete_my_account` no puede
eliminarlos.

**Decisión.** Sin policy de lectura para `anon`; `SELECT` y `DELETE` solo para
el admin; la subida exige la forma exacta de ruta que genera la app; los
pedidos solo aceptan URLs de comprobante de este proyecto (`is_receipt_url`);
`delete_my_account` desvincula el comprobante y deja su ruta en
`receipt_cleanup_queue` para que el admin lo borre por la API.

**Riesgo aceptado (temporal).** El bucket sigue siendo público para leer por
URL porque el panel usa `getPublicUrl`. Pasarlo a privado con URL firmada
requiere cambiar `CheckoutSheet` y `OrderCard`; está en el plan.

---

## D18 · Las pruebas que sostienen la tesis se versionan como script reproducible

**Contexto.** Las verificaciones (concurrencia, RLS por rol, precios) se
hacían con scripts sueltos que no quedaban en el repo: los números del
capstone solo existían como texto.

**Decisión.** `scripts/verificar-esquema.mjs`: solo `fetch`, sin dependencias,
crea y borra sus propios datos, y cubre lectura pública, RLS por rol, bucket,
validaciones de `create_order`, 20 pedidos simultáneos contra 10 unidades,
cancelar/reactivar/borrar, auditoría y derechos LOPDP. 57 verificaciones.

**Consecuencia.** Cualquier evaluador puede repetir la evidencia con un
comando. Es el embrión de la suite de integración de la fase de pruebas.

---

## D19 · Idioma por cookie, textos por clave y la carta traducida como dato

**Contexto.** El autor exige la web en español e inglés (más idiomas después)
con un botón estándar siempre en el mismo lugar. Las opciones eran prefijar
las rutas (`/en/menu`), que cambia todas las URL y los enlaces de seguimiento
que ya circulan, o elegir el idioma por cookie sin tocar las rutas.

**Decisión.** `next-intl` sin prefijo: cookie `NEXT_LOCALE` escrita por una
acción de servidor, `Accept-Language` en la primera visita, español por
defecto (la primera visita por `Accept-Language` se retiró en H02, ver D22). Todo texto visible de la web pública vive en `messages/<idioma>.json`
y los componentes solo usan claves; `npm run i18n:check` lo exige en CI. La
carta se traduce como dato (`translations jsonb` por plato, editable desde el
panel) y el español es siempre el respaldo. Los mensajes de error se clasifican
por código y se redactan una sola vez en `messages/es.json`, que también lee
el panel. El pedido se guarda en español: cocina y panel ven el nombre
original del plato.

**Consecuencia.** Agregar un idioma es crear `messages/xx.json` y añadirlo a
`i18n/config.ts`; el editor de platos muestra el bloque nuevo solo. Migrar a
`/en/...` por SEO queda como cambio de configuración, no de código. Costo
aceptado: cada página envía al cliente los mensajes completos del idioma
activo (~30 KB) hasta que se recorte por espacio de nombres.

---

## D20 · Consentimiento versionado, alergias aparte y conservación manual (actualizada en H08: automática con pg_cron)

> **Actualización 2026-10-10 (H08, DR13):** la conservación ya no es solo
> manual. `pg_cron` corre `run_scheduled_retention('cron')` el día 1 de cada
> mes (03:00 de Ecuador) y el botón «Aplicar ahora» sigue existiendo; cada
> corrida queda en `retention_runs`. Lo que no cambia: los comprobantes se
> borran desde el panel, porque Storage no permite borrarlos por SQL. Lo que
> sigue abajo describe la decisión original.


**Contexto.** La auditoría (DAT-03, DAT-05, DAT-07, DAT-08, ETI-02, ETI-10)
encontró que la web recogía datos personales sin aviso ni consentimiento,
pedía datos sin finalidad (correo "para confirmarte el pedido" sin correos
reales), mezclaba alergias (dato de salud) con notas generales, guardaba los
datos sin plazo y tenía los derechos del titular solo en SQL.

**Decisión.**
- La política de privacidad y los términos viven en `messages/*.json`
  (español e inglés) y su versión es una fecha en `lib/legal.ts`
  (`PRIVACY_VERSION`). Registro y checkout piden una casilla sin marcar; la
  base guarda la versión aceptada y la hora del servidor, en el perfil y en
  cada pedido. Cambiar el texto obliga a subir la versión: las cuentas vuelven
  a aceptar.
- `create_order` rechaza al público sin consentimiento (`missing_consent`);
  el admin queda exento porque registra pedidos del local en persona.
- Las alergias van en una columna propia con su autorización, y un constraint
  impide guardarlas sin ella. Cocina las ve resaltadas.
- Minimización: teléfono y cédula opcionales en el registro, correo solo para
  factura, metadatos de Auth sin teléfono ni cédula.
- Conservación: contacto 90 días, facturación 7 años, montos para siempre sin
  datos personales; se ejecuta a mano desde el panel (`anonymize_old_orders`)
  porque `pg_cron` añade operación que este proyecto aún no necesita.
- Cédula y RUC se validan por algoritmo con las reglas de python-stdnum, la
  biblioteca de referencia, que ya incorpora casos reales reportados (RUC con
  tercer dígito 6 o 9 que cumplen el esquema alterno).

**Consecuencia.** Un jurado puede abrir `/registro` y `/pedido` y ver el
aviso; un cliente puede descargar o borrar sus datos sin escribir a nadie.
Costo aceptado: los textos legales son un borrador redactado con IA que el
autor revisa y que debe validar una persona experta en la LOPDP antes de
operar con clientes reales (`AI-USAGE.md`); faltan la razón social, el RUC y
el correo para derechos (`lib/legal.ts`), que la interfaz omite hasta tenerlos.

---

## D21 · En Supabase, revocar a PUBLIC no basta

**Contexto.** La regla S4 pedía `revoke … from public` en toda función
`SECURITY DEFINER`. Durante la Fase 4, la suite en CI mostró que el rol anon
podía llamar una función que solo se había otorgado a authenticated. Una
consulta de solo lectura al catálogo de producción
(`has_function_privilege('anon', …)`) confirmó que anon podía ejecutar las 23
funciones de `public`, incluida `rate_limit_hit`: con ella, cualquiera podía
inflar el contador de un teléfono ajeno y bloquearle los pedidos una hora.

**Decisión.** Supabase otorga EXECUTE a `anon` y `authenticated` por
privilegios por defecto. Las funciones internas se revocan explícitamente a
esos roles y las RPC que exigen sesión se revocan a anon (migración
`20261009170000`). La suite comprueba que anon no ejecuta `rate_limit_hit`,
`rate_limits_active` ni `set_app_setting`. `is_admin()` conserva el permiso
porque las policies de RLS la evalúan como el usuario que consulta.

**Consecuencia.** S4 y `CLAUDE.md` se actualizan: toda función nueva declara
a quién se otorga y revoca a los demás. Es un hallazgo que la auditoría de
octubre no vio y que salió de las pruebas automáticas: un buen argumento a
favor de tenerlas.

---

## D22 · Una URL, un idioma para Google: el servidor ya no lee `Accept-Language`

**Contexto.** En el diagnóstico de SEO (H02, 2026-10-09) las herramientas que
mandan `Accept-Language: en` (Lighthouse, PageSpeed, crawlers de SEO)
recibían la portada en inglés con el título y la descripción en español, y
la misma URL cambiaba de idioma según quién la pedía. Sin URLs distintas por
idioma no se puede declarar `hreflang`, y servirle español solo a Googlebot
por su user-agent se parece a cloaking.

**Decisión.** El servidor decide el idioma solo con la cookie `NEXT_LOCALE`;
sin cookie, español (`i18n/request.ts`). Google y cualquier herramienta
reciben siempre `lang="es"` en la misma URL. El multilenguaje sigue igual
para quien elige su idioma con el botón, y la sugerencia para visitantes de
otros países se hace en el navegador, después de cargar la página y sin
cambiar la cookie hasta que la persona haga clic (H03). No se emite
`hreflang` mientras todo se sirva en la misma URL: si algún día se quiere
indexar el inglés, va con `/en` (`localePrefix: "as-needed"`,
`localeDetection: false`, decisión DR3 de `docs/21`).

**Consecuencia.** Quien navega con el navegador en inglés ve la web en
español hasta que salga la sugerencia de H03 (por eso H02 y H03 se publican
juntas) o hasta que use el botón de idioma. La cabecera `Content-Language`
queda para H06, cuando el middleware pase a `proxy.ts`: H02 no toca el
middleware (restricción del pedido de SEO).

---

## D23 · El RUC se valida por formato, no por algoritmo

**Contexto.** La Fase 4 validaba la cédula y el RUC por algoritmo con las
reglas de python-stdnum, incluido el módulo 11 para sociedades y entidades
públicas. Al investigar la facturación electrónica (`docs/22` §2.4, 2026-10-09)
apareció que la página oficial del SRI dice que los RUC de sociedades y de
extranjeros sin cédula «no tienen una validación con un algoritmo
específico, debido a que no existe normativa vigente» y que «ningún
establecimiento está autorizado a desconocer la validez del RUC». Con la
regla anterior, un cliente con un RUC de empresa válido podía quedarse sin
factura.

**Decisión.** La cédula sigue con su módulo 10. El RUC se acepta con 13
dígitos y establecimiento distinto de `000` (migración `20261009200000`, en
`is_valid_billing_id` y en `lib/validation.ts`). La verificación habitual
queda en `rucPassesCheckDigit` solo para avisar en el checkout de un posible
error de tipeo, sin bloquear.

**Consecuencia.** Un RUC mal escrito puede llegar a una factura; en H26 el SRI
responde «identificación incorrecta» como advertencia y la factura se
autoriza igual, así que el aviso del checkout es la defensa. `ruc_mod11_ok`
queda sin uso y no se borra (migraciones no destructivas).

---

## D24 · Borrar una compra ya consumida deja el stock en 0

**Contexto.** Desde H05, `delete_purchase` resta del inventario lo que una
compra sumó. Si parte de ese insumo ya se usó en pedidos, restar todo dejaría
el stock en negativo (el `CHECK` de `inventory_items` lo impide).

**Decisión.** El stock no baja de 0 y el mensaje avisa: «Parte de ese insumo
ya se había usado: el stock quedó en 0». Borrar una compra mal cargada no se
bloquea. Las compras anteriores a H05 no saben si sumaron (`stock_applied`
es `NULL`), así que al borrarlas no se toca el stock y el mensaje pide
revisarlo a mano.

**Consecuencia.** El inventario puede quedar en 0 cuando en la realidad
quedaba algo; el aviso deja que el dueño lo corrija en Inventario. Si el
dueño prefiere bloquear el borrado en ese caso, es un cambio de una línea en
la función. El libro de movimientos de inventario (H34) lo resolverá con
precisión.

**Actualización (R6b-2, 21-oct-2026).** Las compras ya no se borran: se
anulan con su motivo (`void_purchase`), con la misma regla del stock (no
baja de 0 y el mensaje avisa). El stock vuelve como una compra en
negativo, no como ajuste, para que no cuente como costo (F-51).

---

## D25 · Next 16 sin cambiar comportamiento: las reglas nuevas de React avisan

**Contexto.** H06 subió de Next 15.5.27 a 16.3.8 para cerrar las cuatro
alertas de `postcss`. `eslint-config-next` 16 trae react-hooks 7, con reglas
pensadas para el React Compiler (`set-state-in-effect`, `refs`, `purity`) que
marcaron 17 casos en código que ya existía; casi todos leen `window` o
`localStorage` después de montar el componente.

**Decisión.** Esas tres reglas quedan como aviso y `npm run lint` acepta como
máximo los que quedan (17 al empezar; 5 desde el 23-oct-2026; 2 desde el
29-oct-2026, `--max-warnings` en `package.json`): ningún código nuevo puede
sumar avisos, y cada archivo se corrige al partirlo (regla del boy scout de
`docs/21`), bajando el tope. Se eligió 16.3.8 y no 16.4.0 (publicada el
2026-10-06) para no estrenar una versión de tres días.

**Consecuencia.** La actualización no cambió nada visible y las e2e lo
confirman. Lighthouse mejoró: la portada pasó de 44 a 75 en rendimiento y la
accesibilidad de 87–88 a 91–92.

## D26 · La CSP con nonces se hizo obligatoria sin la semana en modo informe

**Contexto.** `docs/21` (H32) pedía publicar primero la CSP con nonces como
`Content-Security-Policy-Report-Only` durante una semana y recién después
volverla obligatoria. En producción, los scripts de Next salían sin nonce
(1 de 25 con nonce; en local, 24 de 25), así que cada visita mandaba informes. Un
diagnóstico temporal (PR #43) mostró la causa: en Vercel, la CSP obligatoria de
`next.config.ts` reemplaza la cabecera `content-security-policy` de la petición
que pone el proxy, y Next lee el nonce de ahí (vercel/next.js#99360). Mientras la
obligatoria fuera distinta de la que lleva el nonce, Next nunca lo vería: la
semana en modo informe no se podía hacer en Vercel.

**Decisión.** Pasar directo al segundo paso: el proxy pone la misma política con
nonce en la petición y en la respuesta, y `next.config.ts` deja de mandar CSP a
las páginas. El riesgo de la semana saltada (un script legítimo bloqueado) se
cubre de otro modo: la suite e2e completa de la CI corre con la política
obligatoria y una e2e exige que todo script lleve el nonce; después del deploy se
recorren en producción la web, el panel y pedidos de prueba; y la política sigue
mandando informes al colector, ahora de lo que sí se bloqueó.

**Consecuencia.** La CSP ya no admite `'unsafe-inline'` en `script-src` (regla S9
✅). Si un informe aparece en los registros de Vercel, es un bloqueo real y se
revisa ese mismo día; volver atrás es revertir un commit.

## D27 · Facturación electrónica propia, sobre la sucursal y la caja de G02

**Contexto.** `docs/17` (líneas 106-108) decía que la factura del SRI no se
reimplementaba y que se integraría un proveedor autorizado. La investigación de
`docs/22` mostró que el sistema propio es viable y defendible: la ficha técnica
es pública, el ambiente de pruebas (`celcer`) es gratuito, la firma XAdES tiene
librerías activas, y la Resolución NAC-DGERCGC26-00000027 solo obliga a
registrarse como proveedor a quien **vende** el software (`docs/22` §2.12).

**Decisión.** Sistema propio (H25 a H27), con tres reglas:
- **Lo tributario lo decide Postgres:** la tarifa por fecha, los montos, la
  numeración sin huecos (`select … for update`) y la clave de acceso con su
  dígito módulo 11 (`prepare_invoice`). La gemela en TypeScript solo sirve para
  las pruebas y la pantalla.
- **Se apoya en G02:** el emisor es la entidad legal (el RUC), el
  establecimiento cuelga de la sucursal y el punto de emisión de la caja. No se
  duplican RUC ni razón social.
- **La firma (.p12) vive en Vault:** la carga una Edge Function
  (`sri-certificate`) con la clave secreta inyectada por Supabase (regla S14).
  Ni Vercel ni el navegador la ven después de cargarla.

Reemplaza lo dicho en `docs/17:106-108`.

**Consecuencia.** El restaurante no depende de un proveedor externo ni paga por
comprobante. A cambio, el sistema carga con la conservación de 7 años y con los
reintentos ante el SRI (H26). Producción queda bloqueada hasta la lista de
control de H27, con el contador. Si algún día el sistema se vende, quien lo
venda se registra como proveedor (`docs/22` §5.4).

## D28 · La nota de crédito se numera al emitirla, no al cancelar el pedido

**Contexto.** H27 pide que, al cancelar o reembolsar un pedido facturado, el
sistema prepare la nota de crédito y el dueño la revise antes de enviarla. Si
la nota tomara su número y su clave de acceso al cancelar, una nota que el
dueño descarta dejaría un hueco en la numeración.

**Decisión.**
- **La cancelación deja una solicitud** (`credit_note_requests`), no un
  comprobante.
- **El número y la clave se toman al emitir** (`issue_credit_note`), con el
  mismo bloqueo por punto de emisión que la factura.
- **La nota es por el total de la factura:**
  - copia sus líneas y sus tarifas;
  - la propina queda fuera, porque el esquema 1.1.0 no la tiene;
  - las notas parciales (devolver un plato) quedan para después.
- **Se bloquea a consumidor final** (docs/22 §2.4): la solicitud llega con la
  explicación y la función la rechaza.

**Consecuencia.** La numeración de las notas de crédito sigue sin huecos y el
dueño decide cada una. El motivo sugerido («Anulación de la venta: pedido
cancelado») se puede corregir antes de emitir. La devolución de la propina se
registra fuera del comprobante; el contador debe confirmar ese trato.

## D29 · Las claves de servicios externos las pone el dueño en el panel

**Contexto.** La clave de la IA vivía en `.env.local` y la del correo era un
secreto de la Edge Function: para cambiarlas hacía falta un desarrollador. El
dueño pidió ponerlas él mismo en Configuración y que se conecten enseguida.
También pidió poder mandar las facturas desde su correo personal, porque el
local puede no tener dominio propio.

**Decisión.**
- **Configuración → Integraciones**, con el mismo camino que la firma .p12:
  - la Edge Function `integrations` recibe la clave y prueba la conexión;
  - la guarda en Vault con una función que solo ejecuta `service_role`;
  - el panel solo ve los últimos 4 caracteres y el resultado de la prueba.
- **Si el proveedor rechaza la clave, no se guarda.** Si no hubo red, se
  guarda y queda anotado.
- **Correo de salida, uno a la vez:**
  - **el correo propio por SMTP** (Gmail con una contraseña de aplicación,
    puerto 465), con `nodemailer`;
  - **o un dominio propio en Resend.**
  - Supabase bloquea los puertos 25 y 587. El 465 no está en su lista, pero
    no está garantizado: la prueba de conexión lo dice el primer día.

**Consecuencia.** El dueño cambia o quita las claves sin tocar el servidor, y
ninguna clave queda en Vercel ni en el repo (S14). Gmail tiene un tope diario
de unos cientos de correos y peor entrega que un dominio verificado: sirve
para empezar, y el cambio a Resend es un clic. Las cuentas personales de
Outlook ya no aceptan contraseñas de aplicación, así que con Outlook el camino
es un dominio propio.

## D30 · Los documentos del empleado esperan la revisión del dueño mientras no haya antivirus

**Contexto.** G10 pide que ningún documento se libere sin pasar por un
antivirus (DR37), pero Supabase no escanea archivos y DR37 sigue sin decidir.
Bloquear todo hasta entonces dejaría a RRHH sin poder abrir un contrato.

**Decisión.**
- **Al subir,** la función revisa lo que sí puede revisar:
  - el tipo real por los primeros bytes (un `.pdf` que no es PDF se borra);
  - el tamaño;
  - los metadatos de las fotos, que se quitan;
  - la huella SHA-256.
- **El archivo queda «en revisión».** Solo el dueño lo libera, con una nota
  de cómo lo revisó, y la liberación queda en la bitácora.
- **Cuando haya antivirus,** se agrega en Integraciones y libera solo. La
  liberación manual queda para lo que el antivirus no pueda revisar.

**Consecuencia.** Nada se abre sin una persona responsable que lo miró. El
riesgo que queda (un PDF con contenido malicioso que pase la revisión manual)
es bajo para un restaurante que sube sus propios contratos, y está escrito.

## D31 · Los permisos de RRHH y de nómina son de todo el negocio

**Contexto.** G03 deja asignar un rol a una sucursal o a un nodo del árbol.
La nómina, en cambio, es una por mes y por negocio, y las fichas, los
documentos y los parámetros no se parten por sucursal. Un permiso de nómina
asignado solo a una sucursal actuaba sobre todo el negocio (la revisión de
G12 lo encontró).

**Decisión.** `hr.manage`, `hr.sensitive`, `payroll.review` y
`payroll.approve` exigen cubrir todas las sucursales
(`has_tenant_permission`). Asignados a una sola sucursal no abren nada.
`hr.view` sigue funcionando por sucursal (un gerente ve a su personal).

**Consecuencia.** Si algún día un negocio quiere una nómina por sucursal,
hará falta partir las nóminas por sucursal (otra fase). El menú puede
mostrar la pestaña a quien tiene el permiso en una sola sucursal, pero la
base le responde «sin permiso».

**Actualización (segunda revisión, 2026-10-13).** Dar permisos sigue la
misma regla: nadie da un permiso en un alcance mayor que el suyo
(`holds_permissions_in_scope`). Crear o cambiar un rol pide `staff.manage`
y sus permisos para todo el negocio; asignarlo o crear una cuenta, en el
alcance que se asigna; un permiso temporal de caja, en esa sucursal. La
ficha del personal y el detalle de RRHH y nómina en la bitácora tampoco se
abren con `hr.view` de una sola sucursal.

**Actualización (tercera revisión, 2026-10-13).** Quitar sigue la misma
regla que dar. Para quitar un rol, suspender, reactivar o dar de baja una
cuenta, o cambiarle la contraseña, hay que cubrir a esa persona: sus
sucursales y sus permisos (`covers_staff_member`). Así, `staff.manage` de
una sucursal ya no da de baja a contabilidad ni le cambia la contraseña.
Además:
- borrar un rol pide `staff.manage` para todo el negocio;
- para medir el alcance solo cuentan los roles permanentes (un permiso
  temporal no se reparte);
- un nodo del árbol sin sucursales pide el permiso para todo el negocio;
- la ficha del personal (cédula, correo, teléfono) pide el acuerdo de
  confidencialidad también a quien administra cuentas.

**Actualización (25-oct, F-153).** La tabla del dueño (`docs/25` §6.2,
DR34) dice que RRHH crea y da de baja las cuentas, restablece las
contraseñas de los empleados y de los encargados de caja y da el permiso
temporal de caja; con esta regla no podía, porque RRHH no tiene los permisos
de la operación. Excepción: un **rol operativo** (solo ver y crear pedidos,
cambiar su estado, confirmar cobros y operar la caja,
`operational_permission_keys`) lo da quien tiene `staff.manage` en ese
alcance aunque no tenga esos permisos, y esa persona restablece la
contraseña de quien solo tiene roles así. Dar el permiso temporal pide
`cash.grant_temporary` en la sucursal, sin tener el permiso que se da (la
lista ya es solo operativa). Los demás roles siguen con la regla: RRHH no
crea ni asigna Contabilidad, porque podría aprobar la nómina que ella misma
revisa. Riesgo que se acepta: quien crea una cuenta operativa conoce su
contraseña temporal hasta el primer ingreso (la persona la cambia al entrar
y la bitácora dice quién creó la cuenta).

## D32 · Los décimos acumulados se pagan en el último mes de su periodo

**Contexto.** Con los décimos acumulados (a pedido escrito), G12 solo los
provisionaba: nadie los pagaba en diciembre ni en agosto o marzo. La ley
fija fechas límite (24 de diciembre; 15 de agosto en la Sierra y la Amazonía;
15 de marzo en la Costa y Galápagos).

**Decisión.** Se pagan con el rol del último mes de su periodo: el décimo
tercero en noviembre (de diciembre a noviembre) y el décimo cuarto en julio o
en febrero según la región, con el SBU vigente. Así se pagan antes de la
fecha límite. Los meses que no pasaron por el sistema se agregan como
«décimos de meses anteriores», que no entran a la base del IESS ni del IR.

**Consecuencia.** Pregunta 29 de `docs/25` §8 para el contador: si prefiere
un pago aparte, se cambia sin tocar las provisiones.

**Actualización (segunda revisión, 2026-10-13).** Lo provisionado se paga en
ese mes aunque la persona haya pasado después a mensual (el cambio de enero
que permite la ley); el décimo cuarto, desde su último pago, para que un
cambio de región no lo pague dos veces ni lo pierda. Quien sale en el mes de
pago lo cobra en su liquidación (D34), no en el rol. Antes de pagar, las
nóminas del periodo deben estar cerradas.

## D33 · El IR se proyecta con el sueldo de la ficha y presume lo retenido antes del sistema

**Contexto.** La retención mensual del IR necesita proyectar el año. Un bono
o un mes incompleto no se repiten, y un negocio que empieza a usar el sistema
a mitad de año no tiene los meses anteriores.

**Decisión.** Lo cerrado en el sistema cuenta con su valor real; este mes,
con lo que de verdad ganó; los meses que faltan y los previos al sistema, con
el sueldo de la ficha; más lo ganado con otros empleadores. De los meses
previos se presume retenido lo que este empleador debía retener; lo que ya
retuvo otro empleador se descuenta; si otro empleador paga más, retiene él.
Quien sale liquida el año en su último rol.

**Consecuencia.** En diciembre el contador ajusta con el formulario 107 si
hubo diferencias (pregunta 30 de `docs/25` §8).

**Actualización (segunda revisión, 2026-10-13).** Lo de otros empleadores
entra como en el formulario 107: lo ganado menos su aporte al IESS. Los
gastos personales y lo de otros empleadores son de un año (`ir_year`): en
otro año no se usan y el rol lo avisa, para que enero no repita el 107 del
año anterior.

## D34 · La liquidación lleva solo lo propio de la salida

**Contexto.** Al salir una persona se le debe el último mes trabajado y lo
propio de la salida. Si la liquidación incluyera el sueldo del último mes,
la nómina de ese mes lo volvería a pagar (o habría que sacarla de la
nómina, y con ella el aporte al IESS y el IR del mes).

**Decisión.** El sueldo, las horas, el aporte, el IR y los décimos y fondos
mensuales del mes de salida van en la nómina de G12 de ese mes (prorrateada
hasta la fecha de salida). La liquidación de G13 lleva solo lo propio de la
salida: los décimos acumulados proporcionales (y los del periodo anterior si
no vencieron ni se pagaron), las vacaciones no gozadas y proporcionales, y
el desahucio y las indemnizaciones según la causa. Coincide con el caso de
libro de `docs/25` §5.3, que no incluye el sueldo de septiembre.

**Consecuencia.** La liquidación avisa si la nómina del mes de salida no
existe o ya no está en borrador, y el acta lo explica.

**Actualización (tercera revisión, 2026-10-13).**
- **Décimos acumulados:** se cuentan desde su último pago en cualquier
  nómina, no solo en las cerradas. Mientras la nómina que los paga esté
  abierta, la liquidación no se revisa ni se aprueba, para que no se paguen
  dos veces.
- **La mejor remuneración** (despido de una persona con discapacidad) es la
  de todo el tiempo de servicio, no la del último año. La ley no pone
  ventana; la pregunta 38 de `docs/25` §8 lo confirma con el abogado.
- **La cuenta del panel:** al registrar la salida, la cuenta de esa persona
  queda sin permisos. Se suspende, o sus roles terminan como en la baja de
  G04. Si la salida se cancela, vuelve a como estaba.
- **Reingreso:** cuando la salida está pagada, la persona puede volver
  (`rehire_employee`) con otra fecha de ingreso; la salida queda en la
  historia.

## D35 · Lo que mueve el pago propio lo registra otra persona

**Contexto.** La segunda revisión mostró que alguien de RRHH podía cambiar su
propio sueldo, marcar sus propias horas a mano, ponerse un bono o borrar un
descuento suyo, incluso dejando su ficha sin ligar a su cuenta. La
aprobación de contabilidad era el único control.

**Decisión.** La base niega a quien no es el dueño registrar lo que mueve su
propio pago: la ficha, las cargas, los datos sensibles, las marcaciones a
mano, las novedades, los ajustes (y borrarlos), «subir al mínimo» y la
salida (registrarla, revisarla, aprobarla, pagarla o cancelarla). La ficha es
propia si está ligada a su cuenta o si tiene la cédula de su cuenta del
personal (`is_own_employee`). La respuesta es la misma en todos los casos.

**Consecuencia.** En un negocio con una sola persona de RRHH, lo de ella lo
registra el dueño. Marcar entrada y salida desde el panel sigue siendo de
cada uno.

**Actualización (tercera revisión, 2026-10-13).**
- **Las cédulas conocidas de una persona** son la de su cuenta del personal y
  la de su perfil (`my_known_cedulas`). Así se reconoce también a quien
  recibió un rol por correo, sin ficha del personal.
- **Falla cerrada:** si no se conoce ninguna cédula, no se puede saber cuál
  ficha es la suya. Entonces, para la base, toda ficha cuenta como propia, y
  la respuesta pide registrar la cédula. El dueño no está sujeto a esta
  regla.
- **La regla también cubre:** poner la cédula propia en otra ficha, y
  borrar una línea o recalcular la liquidación propia.

**Actualización (25-oct, F-157).** La cédula del perfil ya no cuenta: la
persona la cambia en «Mi cuenta» y con otra su ficha dejaba de ser «suya».
Las cédulas conocidas son la de su cuenta del personal y la de las fichas
vinculadas a su cuenta (las vincula RRHH). Quien recibió un rol por correo,
sin cuenta del personal, queda en falla cerrada hasta que vinculen su ficha
(el aviso lo dice). Nadie cambia su propia cuenta del personal
(`save_staff_member`), y la de otra persona pide cubrirla (D31).

## D36 · El calendario de obligaciones empieza en la fecha que fija el negocio

**Contexto.** Un negocio empieza a usar el sistema con años de historia. Si
el calendario de G14a generara las obligaciones desde el primer empleado,
la pantalla se llenaría de «vencidas» que se presentaron por fuera, y
alguien podría marcarlas «hechas» sin evidencia, solo para limpiar.

**Decisión.** El negocio fija desde qué fecha el sistema lleva el
calendario (`compliance_settings.start_on`, contabilidad o el dueño, desde
2018 y hasta hoy). El calendario lleva lo que **vence** desde esa fecha,
periódico o de un evento (un aviso de entrada que vence después del inicio
cuenta aunque el ingreso sea anterior); lo que venció antes no se inventa.
Si la fecha se adelanta (solo el dueño), la base dice cuántas obligaciones
pendientes salen y pide confirmar; lo que tiene un comprobante o una
declaración queda «no aplica» con una nota, y lo hecho se conserva.

**Consecuencia.** Lo de antes del inicio sigue en los archivos del negocio,
fuera del sistema. Sin fecha de inicio, la pantalla pide ponerla y no hay
recordatorios.

## D37 · Los recordatorios por correo no llevan datos personales

**Contexto.** El correo no es un canal seguro: se reenvía, queda en
bandejas ajenas y en los servidores del proveedor. Los avisos de G14a salen
solos, sin que una persona revise cada uno.

**Decisión.**
- **Qué dice el correo:** qué vence, de qué RUC, cuándo y cuántas personas
  toca. Nunca un nombre, una cédula ni un monto; para eso está el panel.
- **Cuándo sale:** a 7, 3 y 1 días del vencimiento, una sola vez por
  umbral.
- **A quién va:** al dueño y a quien tiene nómina para todo el negocio.
- **Solo si el negocio lo activa** (`email_reminders`, apagado por defecto).

**Consecuencia.** El correo avisa, pero no reemplaza al panel: quien lo
recibe entra a ver el detalle con su sesión y sus permisos.

## D38 · El archivo de una declaración lo arma el servidor con los datos aprobados

**Contexto.** El anexo RDEP y el CSV de Salarios en Línea llevan cédulas y
montos de todo el personal. El SRI y el ministerio no tienen una API: el
archivo se sube a mano en su portal.

**Decisión.**
- **Lo arma la Edge Function `compliance-files`**, no el navegador, con las
  filas congeladas al calcular (las que revisó RRHH y aprobó contabilidad).
- **Generarlo pide un motivo y deja huella** en la bitácora, como abrir un
  documento del empleado.
- **La base guarda la huella SHA-256 y el contenido.** Presentada la
  declaración, el archivo ya no cambia: una corrección es otra versión.
- **El formulario 107 sale de la misma fila del anexo aprobado**, no de un
  cálculo aparte.
- **Se presenta con el archivo de lo aprobado** (revisión de G14b):
  recalcular o devolver borra el archivo guardado, y marcar presentada pide
  haberlo generado. Presentada, se entrega el guardado tal cual, aunque
  después cambien el encabezado del portal, el RUC o el armado.
- **La huella es la de los bytes que se descargan**, en la codificación
  del archivo de ejemplo del portal (UTF-8 o Windows-1252).
- **Lo de salud no se ve sin el permiso de datos sensibles**: el archivo
  lo lleva porque lo pide la ley, y generarlo pide motivo.

**Consecuencia.** Lo que se sube al portal es lo que se aprobó, y se puede
comprobar después con su huella. Si el portal cambia su formato, se cambia
el armado (y su prueba contra el esquema oficial), no los datos.

## D39 · El pasado se decide con su historia, no con la ficha de hoy

**Contexto.** El calendario de obligaciones mira meses pasados: quién tuvo
personal en cada RUC, qué régimen regía, si llevaba contabilidad. La
revisión de G14a mostró que, con la ficha de hoy, un traslado a otro RUC,
un reingreso o un cambio de régimen borraban obligaciones que seguían
vencidas.

**Decisión.**
- **Los roles mandan:** el RUC y la región que pagaron cada mes se copian
  en el rol y no cambian.
- **Sin rol, la historia:** cada cambio de sucursal tiene fecha
  (`employee_branch_history`), y el régimen y la contabilidad rigen por
  ejercicio (`legal_entity_tax_history`). Quien cambia dice desde cuándo;
  la fecha de ingreso (o «siempre fue así») es una corrección.
- **Lo que el sistema retira, revive** si vuelve a corresponder; lo que una
  persona marca «no aplica», no.
- **Un traslado no reescribe meses cerrados** (revisión de G14b): a otro
  RUC rige el día 1 de un mes, no cae en meses con la nómina revisada o
  cerrada, y la nómina de cada mes usa la sucursal de ese mes.
- **Lo anual también usa la historia:** el anexo pone lo de antes del
  sistema en el RUC donde empezó el año y el SRI-GP en el que terminó, y lo
  de otros empleadores se guarda por año.
- **Lo que el sistema no vio no se inventa:** meses antes del sistema o un
  décimo acumulado que cruzó de RUC o de región bloquean el registro, con
  su pregunta al contador.

**Consecuencia.** Un dato que se corrige hoy no rehace lo que ya pasó, y
una corrección de verdad se puede decir como tal. El dueño corrige la
historia del régimen con motivo y en la bitácora.

## D41 · El libro diario completo, con asientos automáticos en borrador que contabilidad aprueba

**Contexto.** El dueño pidió «contabilidad completa (ingresos, gastos, nómina
de varios tipos, personal)» para todos los negocios (DR35, `docs/25` §4). La
otra opción era entregar al contador asientos sugeridos y conciliaciones.

**Decisión.**
- **El sistema lleva el libro diario de partida doble** por RUC, con líneas
  por sucursal, y de él salen el mayor, el balance de comprobación y los
  estados financieros (`docs/36`).
- **Lo automático nace en borrador** y lo aprueba alguien con
  `accounting.approve`; un asiento manual lo aprueba otra persona (salvo el
  dueño).
- **Lo aprobado no cambia** (B14): una corrección es otro asiento, y los
  meses cierran en orden con números sin huecos.
- **Los generadores usan roles, no códigos de cuenta:** el contador rehace
  el plan sin tocar el código; el plan sembrado es provisional.
- **Lleva libros aunque el negocio no esté obligado:** «obligado a llevar
  contabilidad» solo cambia lo que se declara y quién firma.

**Consecuencia.** Los libros se pueden defender (cuatro ojos, inmutabilidad,
numeración, cada asiento automático reproducible desde su origen) y el
contador recibe libros, no hojas sueltas. A cambio, el contador tiene que
validar el plan y las políticas antes de que los libros valgan (preguntas 46
a 50 de `docs/25` §8).

## D40 · Las alertas del vigilante son issues de GitHub, y el vigilante no tiene la clave

**Contexto.** El vigilante normativo (G08) tiene que avisar al desarrollador
(R32) y escribir lo que encuentra en la base. Guardar un correo exigiría un
proveedor (DR25) y un dato personal más; darle al trabajo la clave secreta
de Supabase le daría acceso a todo.

**Decisión.**
- **El aviso es un issue de GitHub** en el repositorio: GitHub lo manda por
  correo a quien vigila el repositorio o está asignado. El sistema no guarda
  ningún correo, y queda la historia de cada aviso.
- **El trabajo solo tiene un token** (en Vault y en los secretos de GitHub)
  que abre la Edge Function `legal-watch`; con él guarda fotos, detecciones
  y copias, nada más. Aprobar exige el rol de plataforma con sesión.
- **El valor sugerido sale de una regla**, nunca de una IA, y el
  desarrollador lo teclea igual.

**Consecuencia (corregida con la revisión de G08, 2026-10-13).** Con el
token no se cambia ningún valor legal ni se lee la base: solo lo pendiente
de avisar y cifras nacionales agregadas (personas activas, nóminas
abiertas). Lo peor que puede hacer es meter detecciones falsas o intentar
callar un aviso, y eso se cierra en la base y en el vigilante:
- un evento esperado («SBU del año siguiente») solo se cumple con una
  versión APROBADA (o, si es de detección, con una que el desarrollador
  revisó); una detección cualquiera no lo apaga;
- marcar «avisado» pide la dirección de un issue y solo vale para lo
  pendiente; en cada corrida el vigilante comprueba que el issue de cada
  aviso crítico o alto exista en su propio repositorio con su marca, y si
  no, vuelve a avisar;
- los enlaces de una detección solo pueden ser de hosts oficiales y la
  copia guardada solo la pone la base después de comprobarla;
- los tokens van en archivos que el vigilante lee y borra: los programas
  que leen los PDF de afuera (pdftotext, tesseract) no los ven en su
  entorno, y el checkout no guarda la credencial de GitHub.

Lo que queda: esos programas leen documentos de afuera en el mismo
trabajo; un hijo comprometido no ve los tokens, pero sí la red. Si un token
se filtra, se rota (`docs/08`).

## D42 · La forma de pago del público es una regla de `create_order`

**Contexto.** Hasta 1.7 la forma de pago era una preferencia de la web:
`create_order` aceptaba cualquier forma en cualquier tipo y la web ofrecía
«Tarjeta (próximamente)», que no cobraba nada (`docs/26`, clean-code-19:
«preferencia de la web, no invariante»). El dueño decidió en la fila 1.7 del
plan de la fase 2 que la tarjeta se cobra con el datáfono del local (mesa y
para llevar), que domicilio y reserva se pagan por transferencia y que él
enciende o apaga la tarjeta en el local, el efectivo al retirar y el
efectivo contra entrega.

**Decisión.**
- **La regla vive en `create_order`** (sección 1b-quater) y solo para el
  público: la tabla de formas por tipo (`payment_not_allowed`) y la
  transferencia con comprobante (`receipt_required`). La web la espeja con
  `allowedPayments` para no ofrecer lo que la base va a rechazar.
- **Los interruptores viven en `payment_settings`**, junto a la cuenta, y
  los cambia solo el dueño (`update_payment_options`); cada cambio queda en
  la bitácora con la forma y cómo quedó.
- **El dueño y el personal con `orders.create` registran cualquier forma**:
  pedidos por teléfono, una reserva pendiente, una transferencia que ya
  vieron en el banco.

**Descartado.** Dejarlo solo en la web (se salta con F12 y es la regla con
la que se cobra: D1) y aplicarla también al personal (rompería los pedidos
por teléfono y el cobro en caja; por eso clean-code-19 la dejaba fuera).

**Consecuencia.** Revierte clean-code-19 y el párrafo viejo de `docs/03`. Si
un interruptor cambia mientras alguien pide, la base rechaza con su mensaje
y la pantalla lo muestra sin reescribirlo. Una forma o un tipo nuevo se
agrega primero en la función y después en el espejo y sus pruebas
(invariante 8 de `docs/03`). Mientras no exista el anticipo del 50 % (fila
4.3 del plan), la reserva paga el total.

## D43 · Los cambios críticos piden una reautenticación fuerte que exige la base

**Contexto.** El dueño pidió en la fila 2.5 del plan de la fase 2 ver y
manejar las tareas automáticas (pg_cron) desde Configuración y que «cambiar
una automatización o un valor legal (como el IVA) pida su contraseña, el
código de su app autenticadora de hace menos de 5 minutos y un motivo; que
quede en la bitácora y que lo exija la base de datos, no la pantalla». Hasta
aquí bastaba una sesión abierta del dueño (y, con `admin_mfa_required`, en
aal2 desde cualquier momento del día).

**Decisión.**
- **La base lee el JWT:** `recent_strong_auth()` exige `aal2` y, en `amr`,
  un `password` y un `totp` con `timestamp` de los últimos 5 minutos.
  Supabase Auth firma esos tiempos (uno por cada forma de entrar a la
  sesión) y refrescar el token no los cambia, así que no se fabrican desde
  el navegador ni se «rejuvenecen».
- **Y ata el código a la app del dueño (revisión adversaria, SA-1):** la
  sesión del JWT (`session_id`) tiene que existir en `auth.sessions`, ser
  de la misma persona y haber subido a `aal2` con su TOTP verificado **más
  viejo**, registrado hace **más de 24 horas** (`auth.sessions.factor_id`
  → `auth.mfa_factors`; constante `c_factor_min_age_hours`). La función que
  lee `auth.*` es SECURITY DEFINER, con `search_path` vacío y sin EXECUTE
  para la API. Sin esto, una sesión robada (o la contraseña de una cuenta
  sin app) registraba su propia app y cumplía lo anterior.
- **El panel lo cumple sin servidor propio y sin tocar la sesión del
  navegador:** vuelve a entrar con la contraseña y pasa el código de la app
  más vieja en un cliente de Supabase aparte, en memoria; llama a la RPC con
  ese cliente y al final cierra esa sesión (REAUTH-01/02). Un solo cuadro
  (`StrongAuthDialog`) para todo, que avisa si la app es nueva o si no se
  pudo comprobar (sin red).
- **Dónde se exige:** `set_automation`, la tarifa de IVA
  (`save_tax_rate_period`, `delete_tax_rate_period`: el IVA vive en
  `tax_rate_periods`, no en los parámetros de G07), lo demás que cambia el
  IVA de la factura cuando cambia (SA-2: la categoría de un plato con
  `save_menu_item_tax` y un trigger en `menu_items`, el régimen con
  `save_legal_entity` y el catastro turístico con `save_sri_issuer`) y
  `platform_param_decide` (la consola). El motivo es obligatorio y va a la
  bitácora; en la consola ya se pedía (la nota al rechazar, la base legal
  del borrador al aprobar).
- **Las tareas legales no se pausan** y `sri-dispatch` no cambia de hora;
  el catálogo vive en la base (`automation_catalog`) y el horario solo
  admite formas fijas por tipo, nunca una expresión libre. Tampoco se deja
  sin efecto por la puerta de atrás: Facturación no se apaga con
  comprobantes de producción en cola para el SRI (SA-3).

**Descartado.** `supabase.auth.reauthenticate()` (manda un código por
correo o SMS: no prueba ni la contraseña ni la app); exigir solo `aal2`
(una sesión de la mañana seguiría valiendo a la noche); aceptar cualquier
factor TOTP verificado (un intruso con la sesión registra el suyo);
reautenticar en el cliente del navegador (si el código fallaba, todas las
pestañas quedaban en una sesión `aal1` y «Salir» ya no cerraba la de
antes); validar en la pantalla (se salta con F12); abrir una puerta a
`service_role` (ningún flujo automático cambia un valor legal: el vigilante
nunca aprueba).

**Consecuencia.** El dueño necesita su app autenticadora registrada para
estos cambios, y **una app recién registrada espera 24 horas** (también si
la vuelve a registrar); si la pierde, queda el SQL Editor (`docs/08`, «Si el
admin pierde el segundo factor» y «Automatizaciones»). El límite que queda:
la edad se cuenta desde el registro de la app, así que desde una sesión
`aal2` robada se puede registrar una segunda app, dejarla envejecer 24 horas
con la del dueño todavía puesta y después quitar la del dueño y usarla en el
acto. Es lento y no silencioso: el panel avisa en todas sus pantallas cuando
la cuenta tiene más de una app (el panel registra una sola), Seguridad las
lista con su fecha y deja quitar la que sobra, el cuadro también lo dice y,
con los avisos de Auth que el dueño debe encender, llega un correo; al quitar
la del dueño, él se queda sin app para entrar al panel. Se descartó contar
las 24 horas desde que una app pasa a ser la más vieja: Supabase Auth borra
el factor quitado y la base no ve cuándo pasó.
Una migración que reprograma una tarea pisa lo que eligió el dueño: debe
conservarlo. Las pruebas: `scripts/sql/verificar-automatizaciones.sql`
siembra la sesión y la app en `auth.sessions` y `auth.mfa_factors` (el único
lugar donde se prueba el caso que sí cumple: por la API no se fabrica una
app de más de 24 horas); `verify:schema` §8u, §8o y §8q prueban que una
sesión firmada en `aal2` sin esa app no alcanza; la e2e
`automatizaciones.spec.ts`, el camino real con una app recién registrada.

## D44 · Toda venta cobrada se factura sola y se envía al SRI en el acto

**Contexto.** Desde el 01/01/2026 el comprobante se transmite «en el momento
mismo» de emitirlo, sin margen de días (`docs/22` §2.6). Hasta 3.1 solo se
facturaba solo un pedido cobrado con datos de factura: a consumidor final
hacía falta «Facturar» a mano, y si fallaba quedaba un aviso en el registro
de la base que nadie veía. Lo que salía en cola esperaba al reloj
(`sri-dispatch`, cada 5 minutos) y un corte llegaba a esperar 6 horas. Nada
impedía que el reloj y un envío manual firmaran y mandaran la misma factura
a la vez (correo doble), ni que una respuesta tardía devolviera una
autorizada a «firmada». Todo lo de facturación era solo del dueño. El dueño
decidió la fila 3.1 del plan de la fase 2: envío automático e inmediato, solo
al confirmarse el pago; toda venta cobrada se factura, también a consumidor
final; lo que no se pueda, a la vista; permisos «ver facturas» y «enviar
facturas»; y la base impide que quien cobra en caja envíe.

**Decisión.**
- **Al confirmarse el cobro** (el trigger diferido `orders_auto_invoice`, al
  final de la transacción) se numera la factura de toda venta cobrada, salvo
  las canceladas y la semilla de demostración, y se despierta al firmador con
  `pg_net` (`sri_dispatch_now`, una petición por transacción). `pg_net` solo
  encola la petición: sale después del commit, y si el cobro se deshace no
  sale nada. Ninguna llamada HTTP queda dentro del cobro.
  - F-18 (28-oct, migración `20261028017000`): la semilla ya no queda fuera;
    un pedido con su marca se factura como cualquier venta cobrada
    (`verificar-semilla-r37-fuera.sql`).
- **El reloj queda de respaldo cada minuto** y la espera entre reintentos
  tiene tope de 15 minutos.
- **Sin duplicados:** cada factura se reserva en la base antes de tocarla
  (`sri_claim_invoices`, `for update skip locked`); el resultado es
  monotónico (nunca sale de autorizada ni de anulada) y libera la reserva.
- **«Venta cobrada sin comprobante» es una fila** (`uninvoiced_sales`) con el
  mensaje real de la base, no un cálculo: no se reintenta sola (la fecha de
  emisión sería otra) y se resuelve sola al facturarse, cancelarse o
  revertirse el cobro.
- **Permisos y separación de funciones:** `invoices.view` e `invoices.send`
  valen para todo el negocio y no los recibe ningún rol del sistema. Envía
  el dueño o quien tiene `invoices.send` sin `payments.confirm` ni
  `cash.operate` en ninguna sucursal (`invoice_send_allowed`, mirado en cada
  envío, así que cubre también un permiso temporal o dos roles); `save_role`
  rechaza un rol que los junte.

**Descartado.** Solo la cola con el reloj (hasta un minuto de atraso con la
regla de transmisión inmediata); que el navegador llame al firmador después
de cobrar (quien cobra no envía, y la pestaña se puede cerrar); una llamada
HTTP dentro de la transacción del cobro (un SRI lento frenaría la caja);
reintentar sola la venta que no se pudo facturar (cambiaría la fecha de
emisión y, a consumidor final, no se puede anular después); calcular las
ventas sin comprobante en cada consulta (no guardaría el mensaje real ni
cuándo falló).

**Consecuencia.** Con Facturación encendida, **cada cobro** emite su factura:
si el negocio factura también por otro lado (otra caja, el Facturador SRI o
un talonario), se duplica; «Descartar» (fila 3.2) dejará constancia de lo
facturado aparte. Una factura a consumidor final ya no se anula, así que la
de una reserva cobrada por adelantado queda aunque la reserva se cancele (el
cuadro de cobro lo advertirá desde la fila 3.3). Sin una firma vigente, cada
factura queda en cola con un intento cada 15 minutos: antes de publicar se
revisa si `module_facturacion` está encendido en producción. Con el reloj
cada minuto, el historial de pg_cron crece unas 525 000 filas al año
(`docs/08`). Pruebas: `scripts/sql/verificar-sri.sql` §6–§8, la matriz §4b y
§8o de `verify:schema`, `tests/unit/sri-xml.test.ts` y
`automatizaciones.test.ts`.

## D45 · El cobro y su reversión van solo por RPC, y revertir deja rastro de quién lo autorizó y por qué

**Contexto.** Hasta las filas 3.3 y 3.4, «Cobrar», «Verificar pago» y
«Revertir pago» eran un PATCH directo de `orders.payment_status` desde la
tarjeta. El personal necesitaba `payments.confirm` (`orders_staff_guard`) y
el dueño no pasaba por ningún guardián. Así:
- se revertía un cobro sin motivo y sin que nadie más lo supiera, aunque el
  pedido ya tuviera factura;
- se cobraba sin elegir el comprobante;
- a consumidor final por más de 50 USD la factura no salía (desde 3.1 queda
  como «venta cobrada sin comprobante»).

R35 lo había anotado el 2026-10-10. El dueño decidió (15-oct, tarde):
- **todos, también él**, dejan rastro de quién lo hizo, con su contraseña
  confirmada y un motivo de la lista;
- sin aviso al cliente;
- autoriza solo él, hasta que dé el permiso en Gerencia → Roles;
- la reserva se factura al cobrarla, y el cuadro advierte que a consumidor
  final no se anula.

**Decisión.**
- **Un solo camino para el dinero.** `confirm_payment` cobra con el
  comprobante elegido y `revert_payment` revierte.
  - El disparador `orders_action_guard` rechaza por la API
    (`current_user = 'authenticated'`, el dueño incluido) todo cambio de
    `payment_status`, y el de `payment_method` de un pedido facturado.
  - Las RPC `SECURITY DEFINER` corren como su dueño y no pasan por él, igual
    que con `orders_staff_guard`.
  - La semilla de demostración queda exenta con la misma regla que
    `orders_auto_invoice` tras la revisión de 3.1: la marca (`is_demo_order`)
    más el dueño que fija el cobro junto con la fecha real. La marca sola la
    manda el navegador y no exime.
  - Revisión de P2 (20-oct): `client_ref` no cambia por la API (si no, el
    dueño le ponía la marca a un pedido real), la exención exige un pedido
    sin factura y nadie inserta pedidos por la API: el único camino para
    crearlos es `create_order`, también para el dueño.
  - F-18 (28-oct, migración `20261028017000`): la exención se quitó (también
    la del tope de consumidor final en `create_order`) e `is_demo_order` se
    borró; un pedido con la marca sigue todas las reglas del guardián,
    también para el dueño (`verificar-semilla-r37-fuera.sql`).
- **El tope de consumidor final, en un solo lugar.** `sri_buyer_required`
  (Facturación encendida e importe de la factura > `final_consumer_cap` de
  la configuración vigente) lo usan `confirm_payment` y `create_order`.
  - Reciben `billing_required` el público siempre, y el panel cuando el
    pedido llega cobrado.
  - Al principio se comparaba el total del pedido, el que ve quien cobra, y
    lo que pasaba del tope solo por el 10 % de servicio quedaba «sin
    comprobante». La revisión de P2 (20-oct) lo cambió: se compara el importe
    de la factura con la cuenta de `prepare_invoice` (`sri_invoice_amount`,
    con el recargo de servicio), así la venta de 48 USD con servicio pide los
    datos en el acto. El cuadro «Cobrar» de la tarjeta usa el tope de la
    sucursal del pedido (`get_charge_rule`).
- **La factura sale dentro del cobro.** `confirm_payment` pasa a inmediato
  el disparador diferido de 3.1 (`set constraints … immediate`) para
  devolver el número. Mismas reglas, y nada se duplica.
- **Autorizar es dar la contraseña de quien autoriza, de hace menos de 5
  minutos** (`recent_password_auth`: en `amr`, un `password` reciente, y la
  sesión viva en `auth.sessions`).
  - No pide el código TOTP de 24 horas de S15: eso queda para los valores
    legales.
  - Si la cuenta exige aal2, ya lo exigen `is_admin()` y
    `staff_permission_ok()`, y el cuadro pide el código.
  - El panel entra en un cliente aislado en memoria (`withAuthorizer`): en
    una caja compartida, el gerente autoriza sin tocar la sesión del cajero.
  - La RPC revisa el permiso de quien autoriza (`payments.refund`, nuevo,
    que no trae ningún rol del sistema) y guarda a quien lo pidió
    (`requested_by`) solo como dato.
- **Motivos en una tabla** (`order_action_reasons`, por acción y código, con
  `needs_note`). Las piezas P4 a P6 usan las suyas. El evento «pago» guarda el
  motivo (`order_events.reason_code`) y la bitácora, `orders.payment_reverted`.
- **Con factura, el cobro no se revierte** (`has_invoice`, con el número).
  Devolver el dinero es cancelar (pieza P4, con su nota de crédito o, a
  consumidor final, la pérdida).

**Descartado.**
- Dejar el PATCH y validar solo en la pantalla: el dueño no pasaba por
  ningún guardián, y R35 pide el rastro para todos.
- Pedir para revertir el TOTP de 24 horas de S15: un gerente sin app no
  podría autorizar.
- Que el cajero «pida» y otra pantalla apruebe después: el dueño quiere la
  autorización en el momento, en la misma caja.
- Un `enum` de motivos: cada acción tiene su lista, y una tabla deja que P4
  a P6 sumen las suyas sin tocar un tipo.
- Una función nueva para que la tarjeta lea su factura: la columna calculada
  `order_invoice_badge` es de 3.2. En P2 la tarjeta la lee por RLS, y a quien
  no puede ver facturas la base igual le responde `has_invoice`.

**Consecuencia.**
- Toda prueba, script o pantalla que cobraba por PATCH pasa por las RPC. La
  suite migró sus casos (§5, §8l, §8n, §8o, §8z, Marketing y G06) y suma
  §8u2 y `scripts/sql/verificar-reautenticacion-pedidos.sql`.
- Con Facturación encendida, por encima del tope ya no se cobra a
  consumidor final, tampoco desde la web.
- Revertir pide siempre la contraseña de quien autoriza. Hoy solo la tiene
  el dueño, hasta que él dé «Revertir cobros y devolver dinero» en Gerencia →
  Roles.
- Cancelar por PATCH sigue abierto hasta la pieza P4.

## D46 · Las imágenes con IA salen de la foto real del plato, las confirma el dueño y se conservan 7 o 90 días

**Contexto.** B8.6 (docs/16 §8) suma imágenes generadas con Google para las
propuestas de contenido. Una imagen de comida generada puede engañar al
cliente (un plato que no es el que se sirve), cuesta dinero en otra cuenta y
deja archivos que nadie revisa. El dueño eligió (24-oct, Q-B8.1 b) imágenes
en 1K, 3 por propuesta y un tope semanal de 0,50 USD aparte de Claude.

**Decisión.**
- **La foto real manda.** Google recibe la foto del plato de la carta y el
  prompt del guion con las reglas fijas al final (`withMediaRules`: el plato
  igual al de la foto, personas inventadas y adultas, sin marcas ni texto).
  La Edge Function baja la foto del bucket de la carta por su ruta; nunca
  pide una URL de afuera. A Google no sale nada más.
- **La base decide.** `ai_request_media` (propuesta elegida, plato con foto,
  escena con prompt, cupo de 3), el tope en `ai_reserve` con su propio
  candado y `ai_decide_proposal` v3 (publicar con imágenes pide la casilla
  «El plato se ve igual al real» en cada una, o su descarte, y la etiqueta
  «Hecho con IA»; la línea va al final del texto). El panel solo muestra.
- **Un archivo privado por pedido.** `marketing-media` es privado; el dueño
  lo ve con una URL firmada de 5 minutos y la policy deja firmar solo la
  carpeta de su negocio. La ruta (`negocio/propuesta/pedido.png`) la exige
  `ai_media_finish`.
- **Se marca, no se borra (R6).** Descartar pide un motivo, que sirve para
  mejorar los prompts. El archivo lo borra la conservación (B8.8, con
  `receipt-cleanup`): lo descartado a los 7 días y lo demás a los 90; la
  fila queda con `file_removed_at`.
- **El gasto se anota siempre.** La reserva del peor caso pasa a ser la
  corrida con lo que costó; sin el uso en la respuesta, o sin respuesta a
  tiempo, se anota el peor caso. Un HTTP de error no se cobra.

**Descartado.**
- Mandar a Google la URL pública de la foto: obligaba a Google a bajarla y,
  si la URL cambiara, la función pediría lo que dijera la base (SSRF).
- Guardar las imágenes en el bucket público de la carta: quedarían a la vista
  antes de que el dueño las confirme.
- Borrar al descartar: se pierde el motivo y la prueba de qué se generó.
- Generar sin la foto (solo el prompt): el plato saldría inventado.
- Que el navegador decida si se puede publicar: la regla vive en la base
  (D1).

**Consecuencia.**
- Sin clave de Google, en producción el pedido queda «fallido» con el
  motivo; en la pila local responde el simulado.
- La conservación corre en la limpieza diaria (`receipt-cleanup`, B8.8),
  que desde F-124 se despierta también por estos archivos.
- El video (B8.7) usa la misma tabla, el mismo bucket y las mismas reglas.

## D47 · La cédula y el RUC de facturación se guardan cifrados, con la clave respaldada fuera de Supabase (propuesta, DR40)

**Estado.** Propuesta del 25-oct (B9.1). El dueño decidió cifrar «antes de
operar con clientes reales» (Q-B9.2); el diseño espera su respuesta a
Q-B9.2b (abajo) y se implementa **después de sus pruebas del SRI**
(Q-B3.3), porque cambia lo que lee la factura.

**Contexto.** `profiles.cedula` (la del cliente, en «Mi cuenta») y
`orders.billing_id` (la cédula o el RUC de la factura) están en claro. La RLS
los protege por la API, pero no protege un volcado filtrado, una clave
`service_role` filtrada ni un respaldo abierto por quien no debe. Los tocan
34 funciones vigentes (crear el pedido y la reserva, agregar datos de
factura, cobrar, `prepare_invoice`, buscar clientes, exportar para
autoridades, conservación, fidelidad, RRHH…) y 41 archivos del panel, la web
y las Edge Functions. El programa de fidelidad ya guarda la cédula como HMAC
con una clave de Vault (`loyalty_cedula_hmac`, H16).

**Propuesta.**
- **Qué se cifra:** `profiles.cedula` y `orders.billing_id`. Cada una pasa a
  dos columnas: `*_enc` (pgcrypto `pgp_sym_encrypt` con una clave de Vault,
  `pii_key`) y `*_hmac` (HMAC-SHA256 con otra clave, para buscar por igual:
  clientes frecuentes, «mis cédulas conocidas», autoridades). La columna en
  claro queda vacía.
- **Quién descifra:** solo funciones `security definer` internas
  (`pii_decrypt`), llamadas por las RPC que ya deciden el permiso (la
  factura, la ficha del cliente para quien tiene `customers.view`, «Mi
  cuenta» de su dueño, la exportación con MFA). El panel no lee la columna:
  recibe el dato de la RPC, enmascarado salvo donde hace falta entero.
- **Qué no se cifra:** el XML de la factura (lo exige el SRI y se conserva 7
  años; vive en el bucket privado con su RLS) y la cédula del personal (RRHH
  ya la separa en `employee_sensitive`, con su permiso y su acuerdo de
  confidencialidad).
- **La clave no puede perderse:** sin ella, las cédulas no se recuperan. Vault
  no sobrevive a una restauración en otro proyecto (la cifra la llave raíz
  de Supabase). Por eso la clave viaja **dentro del respaldo nocturno**,
  cifrada con la llave pública age del dueño (R38), y `respaldo-abrir`
  la repone en el Vault del proyecto nuevo. El ensayo de restauración prueba
  que se descifra una cédula de prueba.
- **Tres migraciones:** (1) ampliar (columnas, funciones, claves; escribir
  en las dos formas), (2) rellenar las filas viejas y cambiar a las
  lectoras, (3) vaciar las columnas en claro cuando las pruebas pasen. Cada
  una idempotente; la tercera, solo con el respaldo del día verificado.
- **Pruebas:** `verificar-cifrado-cedula.sql` (cifrar y descifrar con la
  clave de Vault, HMAC estable, nadie más descifra, la factura sale igual) y
  `verify:schema` comprueba que ninguna cédula de prueba aparece en claro en
  ninguna tabla.

**Descartado.**
- Cifrar en el navegador o en Next: la clave saldría de la base y el SRI no
  podría facturar sin pasar por ahí (D1).
- Un hash sin cifrado: la factura necesita el número entero.
- pgsodium TCE: Supabase lo dejó de recomendar y ata la clave al proyecto.
- Cifrar ya, antes de las pruebas del SRI: cambiaría el camino de la factura
  en medio de sus pruebas.

**Pregunta para el dueño (Q-B9.2b).** ¿Está bien que la copia de la clave de
las cédulas viaje en el respaldo nocturno, protegida con tu llave privada
del respaldo? (Si la pierdes, se pierden las cédulas, como hoy se perdería
el respaldo.) ¿Quieres además una copia impresa en un sobre?

## D48 · «Producción posible» vive en Inventario y cuenta lo que se puede vender siguiendo la mezcla de ventas

**Estado.** Reservada por el plan maestro del 29-oct (§9.1) y tomada el
29-oct-2026 en el plan de arreglos (§7 y §11.1), por el pedido 5a del dueño
sobre «Con el stock actual podrías generar…»: «quizá debería ir en stock… o
quizá en los dos; revisa dónde es más correcto, no tengo problema con tu
decisión». Migración `20261029220000`; espera la corrida completa sobre una
base nueva (E11).

**Contexto.** Finanzas → Resumen calculaba la cifra en TypeScript
(`stockProjection`): cada plato como si todo el stock fuera suyo, y la suma.
Con insumos compartidos contaba la misma papa varias veces: la propia prueba
esperaba 25 (3 Rack × 5,00 + 2 Hamburguesas × 5,00) cuando lo mejor posible
era 20, y con la base del dueño del 29-oct daba 589,85 (43 platos, 131
porciones). Además usaba el precio con IVA, ignoraba las recetas de variante
y de combo, leía la carta con la RLS de quien miraba (con un plato oculto, el
dueño 749,85 y Contabilidad 589,85), comparaba con los gastos del hogar y sin
la nómina, y al personal le mostraba el hogar en 0 (F-307). Es un dato de
cocina (qué alcanza con lo que hay) y la cobertura contra los gastos, uno de
finanzas.

**Decisión.**
- La cifra la calcula la base: `inventory_production_possible(p_weeks)`, con
  la guardia de `inventory_valuation` (el dueño, `inventory.view`,
  `inventory.manage` o `finance.view`). Todos ven la misma cifra.
- Es **alcanzable**: lo que se vendería con el stock de hoy siguiendo la
  mezcla de ventas de las últimas 8 semanas (de 1 a 12; sin ventas, partes
  iguales entre los platos). Cuando un insumo se acaba, los platos que lo usan
  salen y los demás siguen en la misma proporción, hasta que no queda ninguno
  que se pueda preparar; las porciones se redondean sin pasar del stock (el
  entero de abajo y, de la mayor fracción a la menor, una más si alcanza).
- Sin IVA (`sri_tax_rate`, como la factura), con la receta de la variante
  vendida y lo del combo (F-133), solo platos activos y sin archivar.
- Vive en **Inventario → Producción posible**, con «si solo ese plato» al lado
  (lo de «Agotado») para ver la diferencia, el insumo que se acaba primero y
  en cuántos días. Inventario gana su barra: Stock, Movimientos y Producción
  posible.
- Finanzas → Resumen conserva una **tarjeta**: la cifra, su cobertura contra
  los gastos fijos del restaurante más la nómina (el hogar en una línea
  aparte, solo para el dueño) y el enlace a Inventario.
- `stockProjection`, `fetchStockProjection` y su prueba (el 25) se quitan; el
  caso pasa a `verificar-produccion-posible.sql` §1.

**Lo que el plan decía distinto, y por qué.**
- La regla del plan (una sola vuelta: `k` = el entero de las porciones de la
  mezcla hasta que se acaba el primer insumo, y el entero de `k × reparto` por
  plato) da **0** con la base del dueño: 864 de las 2 352 porciones vendidas
  son de platos que hoy no alcanzan para una porción, así que `k = 0`; y sin
  ellos, Papas (0,40 kg) alcanza para 6,2 porciones de una mezcla de 44
  opciones, menos de una por plato. Con el agotamiento progresivo y el
  redondeo da 42 porciones. En los casos del plan da lo mismo (§2: 3 Rack y 1
  Hamburguesa) o una porción más (§1: 1 Rack y 2 Hamburguesas en vez de 1 y 1,
  porque al redondear todavía alcanza una).
- Los platos que hoy no se pueden preparar salen de la mezcla; lo que se
  vendió de ellos se dice aparte.
- `days_covered` son los días hasta que se acaba el **primer** insumo, al
  ritmo al que se vendieron los platos que entran (= su stock ÷ su consumo
  diario, como la cobertura de `inventory_coverage_rows`), no «porciones
  alcanzables ÷ ritmo de toda la muestra» como decía el plan: con el
  agotamiento progresivo esa cuenta supondría que quien pide un plato agotado
  pide otro. Con la base del dueño, Papas en ≈ 0,2 días (la del plan habría
  dicho 1,0).
- El precio sin IVA se copió de `order_tax_lines` y `finance_vat_between`
  (`sri_tax_rate` por categoría y día), no de `finance_budget_report`, que usa
  la proporción del mes.
- Los textos van en `admin.inventory.possible.*`: `admin.inventory.production.*`
  ya es «Objetivos y recetas».
- La cobertura usa los fijos de `monthlyBurn`, los mismos de la meta del mes;
  que no cuenten los gastos que ya terminaron es F-302 (B6, D57).

**Descartado.**
- La suma de máximos (la de antes): cuenta varias veces los insumos que
  comparten los platos.
- El máximo posible (programación lineal; el 20 del ejemplo): supone que el
  restaurante decide qué piden los clientes.
- Una sola vuelta (la regla del plan): con un insumo en cero o escaso da 0
  aunque haya stock para muchos platos.
- Calcularla en el servidor de Next: escribiría otra vez la regla de las
  recetas (C2) y leería la carta con la RLS de cada uno.

**Consecuencia.**
- Con la base del dueño el 29-oct: de 589,85 a **160,85 sin IVA** (42
  porciones; Papas, 0,40 kg, se acaba primero, en ≈ 0,2 días); la cobertura,
  de 0,17× (contra 3 320 de fijos + 205 del hogar) a 0,05× (contra 3 320 de
  fijos; la base no tiene nóminas).
- F-322 entra en la misma migración: la compra sugerida de Marketing →
  Compras y del lote semanal usa el mínimo efectivo, sin insumos archivados.
- `finanzas-lib.test.ts` pierde la prueba del 25 (citando esta decisión) y
  gana la de los fijos del mes; la reemplaza `verificar-produccion-posible.sql`.
- **Cómo se revierte:** revertir los commits de A8 y una migración nueva que
  borre `inventory_production_possible` y cree `inventory_coverage_rows` como
  en `20261027240000`; no cambia datos.

## D49 · «Cuándo vendo» cuenta como el Resumen, y el mapa de calor es una cuadrícula compartida

**Estado.** Reservada por el plan maestro del 29-oct (§9.3) y tomada el
30-oct-2026 con la autorización del dueño para decidir lo técnico («puedes
decidir tú y hacerlo tú», 08:50), por su pedido 5b del 28-oct: «mapa de calor
en Finanzas». Migración `20261030010000`; espera la corrida completa sobre una
base nueva (E11). El 3-nov se revisó y se volvió a ensayar sobre el lote 1
integrado (`daily_points` v9 de D71 y D72): las celdas siguen sumando lo
mismo que `daily_points.revenue`, y la pantalla pasó a llamar a esa cifra
«Ingresos», como el Resumen y el Diario desde D72.

**Contexto.** El único mapa día × hora era Marketing → Días y horas
(`mkt_sales_heatmap`, `20261016080000`): exige `is_admin()`, cuenta unidades y
pedidos por `created_at` y deduce el canal de `created_by` (web o local).
Finanzas cuenta distinto desde F-211 y D50: lo vendido sin el 10 % de servicio
(`order_net_sale`) por la fecha y la hora de la venta (`order_sale_at`: una
reserva, cuando se consume), y lo ve también quien tiene `finance.view`. Un
mapa de Finanzas con otra cifra que el Resumen y el Diario volvería a abrir la
clase de falla de F-211 y F-260. Además, la rejilla de Marketing es de `div`,
sin leyenda y con el valor solo en el `title`: no llega por teclado ni a un
lector de pantalla.

**Decisión.**
- Una RPC de Finanzas, `finance_sales_heatmap(p_from, p_to, p_filters)`, con
  la guardia de `finance_pnl` (`finance_guard`: el dueño o `finance.view`) y
  las mismas funciones que `daily_points` (`order_net_sale`, `order_sale_at` y
  la ventana de días de Quito): la suma de sus celdas es la de
  `daily_points.revenue` del rango, y la suite lo exige.
- Esa cifra son los **ingresos**: lo que pagó el cliente, con el IVA incluido
  y sin el 10 % de servicio. Desde D72 el Resumen y el Diario la llaman
  «Ingresos» y dejan las «Ventas sin IVA» para la utilidad, el margen y la
  meta; el mapa usa el mismo nombre para que nadie compare una con la otra.
  Mientras las ventas lleven IVA 0 % las dos coinciden (con la base del
  dueño, el 3-nov, `daily_points.vat` suma 0,00).
- Cada celda (día de la semana de Quito × hora) trae los ingresos, los
  pedidos, el ticket promedio, `weeks` (cuántas veces cae ese día de la semana
  en el rango) y los ingresos por semana, para que un rango con 5 lunes y 4
  martes no engañe. Por omisión, los últimos 56 días incluido hoy: 8 semanas exactas,
  cada día de la semana 8 veces.
- Los filtros son la sucursal (validada contra las del negocio), el tipo de
  pedido y el canal de la columna `orders.channel` de G02 (en el local, para
  llevar, domicilio y web), no la regla de Marketing: la regla ya existe en la
  base y se usa una sola vez (C2).
- El eje de horas lo sugiere el servidor con el horario del negocio
  (`business_hours`, que por RLS solo lee el dueño; la RPC lo devuelve a quien
  ve Finanzas) y la pantalla lo ensancha si hubo ventas fuera de él: nunca se
  esconde una venta. Con la base del dueño, 5 pedidos (81,50) caen fuera.
- La cuadrícula es un componente compartido, `HeatGrid` (una tabla con
  `th scope`, la leyenda, el valor visible al enfocar o pasar el ratón, el
  deslizamiento de lado de `TableScroll` y los tokens `--ojo-*` con
  `color-mix`), con su módulo puro `lib/heat-grid-pure.ts`; Marketing lo
  adopta sin cambiar sus datos (la fecha de Marketing la decide F-342 aparte).
- Finanzas gana la pestaña «Cuándo vendo» (`FINANCE_TABS`, ruta
  `cuando-vendo`) antes del hogar, para todos los que ven Finanzas, con el
  CSV de las celdas.
- La pestaña tiene una segunda vista, el **calendario del mes**
  (`cuando-vendo/calendario?mes=AAAA-MM`, 3-nov): los ingresos y los pedidos
  de cada día de `daily_points` (la cifra del Diario, sumada en la base), en
  semanas que empiezan el lunes, con el mismo dorado y la misma leyenda
  (`HeatLegend`); tocar un día abre su detalle (`DayDetailModal`, el del
  Diario, que cuenta los mismos pedidos con `order_sale_at`). No hace falta
  otra función: lo lee `fetchMonthSales`, y si `daily_points` no trae un día
  por fecha es un fallo, nunca un mes sin ventas (C11). Es una subruta para
  que la navegación por meses sea la de siempre (`MonthNav`) sin tocarla.

**Descartado.**
- Reutilizar `mkt_sales_heatmap` con otra guardia: contaría por `created_at` y
  en unidades, otra cifra que el Resumen; y cambiar su fecha es la pregunta 47
  del frente de Marketing.
- Calcular las celdas en TypeScript desde `daily_points` o
  `finance_day_detail`: PostgREST corta en 1 000 filas y volvería a escribir
  la regla del 10 % (B9).
- Validar con `mkt_filters_error`: rechaza `branch_id`, acepta claves que aquí
  no existen y deja pasar 401 días.
- Esconder las horas fuera del horario: una venta fuera del horario es justo
  lo que el dueño quiere ver.
- Una tabla propia de horas: ya existe `business_hours`.
- «Cobrado por hora de cobro» como métrica del mapa: el mapa cuenta por la
  hora de la venta, como el Resumen y el Diario; queda como pregunta al dueño
  (plan maestro §9.3).
- Para el calendario, `fetchDailyPointsResult` (solo trae «los últimos N
  días») o `fetchPointsBetween` (lee además todos los gastos para
  prorratearlos y no trae los pedidos de cada día).

**Consecuencia.**
- `tests/unit/roles-y-permisos.test.ts` pasa de 10 y 9 a 11 y 10 pestañas,
  citando esta decisión (la única prueba existente que cambia de resultado).
- `verificar-finanzas-calor.sql` (suite nueva, en `suite.json`) prueba las
  celdas, la invariante con `daily_points`, los filtros, el eje y quién lo lee;
  `funciones-publicas.json`, la matriz §4b y `lib/database.types.ts` suman la
  función.
- Textos `admin.finance.heatmap.*`, `admin.finance.nav.heatmap` y
  `admin.heat_grid.*` en los siete idiomas (es y en a mano; los demás, en
  inglés con la marca `copia_en`); los días de la semana son los de
  `admin.marketing.weekdays`, como en la Proyección.
- Ensayo con rollback del 3-nov sobre la base del dueño con el lote 1 (217
  migraciones): la suite en verde, sin la migración falla y los dieciocho
  mutantes mueren; con sus datos, las celdas suman lo mismo que `daily_points`
  v9 (13 656,15 en 621 pedidos en las 8 semanas al 3-nov) y
  `verificar-finanzas.sql` da lo mismo con y sin esta migración.
- El calendario del mes: `tests/unit/finanzas-calendario.test.ts` (las
  semanas desde el lunes, la intensidad, el mejor día, las filas de
  `daily_points`, la lectura que trata una respuesta incompleta como fallo y
  la pantalla; falla con diez mutantes), la segunda prueba de
  `finanzas-calor.spec.ts` y tres rutas en `rutas-panel.spec.ts` (escritas,
  corren en E11). Textos `admin.finance.heatmap.views.*` y
  `admin.finance.heatmap.calendar.*`.
- **Cómo se revierte:** una migración nueva que haga `drop function
  public.finance_sales_heatmap(text, text, jsonb)`, quitar la pestaña de
  `FINANCE_TABS` (la prueba vuelve a 10 y 9) y revertir el commit de
  `HeatGrid` si Marketing vuelve a su rejilla; no cambia datos.

## D50 · La cabecera de Órdenes cuenta el dinero como Finanzas

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos de la revisión E3
(sección E de las preguntas al dueño: «si prefieres otra definición, se
cambia»). Migración `20261029120000`; espera la corrida completa sobre una
base nueva (E11).

**Contexto.** «Ingresos hoy» de Órdenes no era la cifra de Inicio ni la de
Finanzas (F-260): `loadOrdersKpis` sumaba `total`, con el 10 % de servicio,
de lo pagado desde las 00:00 por `paid_at`, por PostgREST (con su tope de
1 000 filas), mientras Finanzas cuenta `total − service_charge` por el día de
la venta (`order_sale_at`: la reserva, el día de la reserva). El 28-oct, en la
base del dueño, Órdenes decía 933,50 (37 cobros, 27 de ventas de julio a
septiembre) y Finanzas 134,35. Eran dos preguntas distintas («¿cuánto
vendí?» y «¿cuánto entró a la caja?») con un solo nombre.

**Decisión.**
- La cabecera muestra dos cifras de dinero, solo a quien ve Finanzas
  (`finance_guard`: el dueño o `finance.view` en todo el negocio):
  - **«Ventas de hoy»** = `daily_points(hoy, hoy).revenue`: lo no cancelado
    por el día de la venta, sin el 10 %;
  - **«Cobrado hoy»** = lo cobrado hoy (`coalesce(paid_at, created_at)`)
    menos lo que ya pagó el anticipo, más los anticipos verificados hoy (el
    `inflow` de `finance_cashflow`) **más** el 10 %, que la caja sí recibe;
    su pista dice cuántos cobros fueron.
- El día es el calendario de Quito (00:00 a 00:00), como Finanzas; la lista
  sigue cortando a las 06:00 y su pista lo explica.
- El dinero se cuenta sobre **todos** los pedidos, como Finanzas, no con la
  regla de la lista: esa regla corta a las 06:00, y quien pasa
  `finance_guard` ya ve en Finanzas esas mismas sumas de todo el negocio.
  «Activas», «Sin pagar» y los cobros del día cuentan lo que la lista le
  deja ver a quien llama (el dueño, todo; el personal, su sucursal).
- Una sola RPC, `orders_kpis()`, para la cabecera; `total − service_charge`
  vive en `order_net_sale`, que usan ella y `daily_points`.
- Quien no ve Finanzas sigue viendo «Activas», «Sin pagar» y «Pagadas hoy».

**Descartado.**
- Seguir sumando en el servidor de Next por PostgREST: con más de 1 000
  cobros en un día la suma se corta, y la regla de Finanzas quedaría escrita
  dos veces (C2).
- Filtrar también el dinero por la regla de la lista (lo que decía el plan):
  después de las 06:00, lo vendido y cerrado entre las 00:00 y las 06:00
  saldría de «Ventas de hoy» para Contabilidad y la cifra ya no sería la de
  Finanzas que dice su pista.
- Pedir `has_tenant_permission('orders.view')` (lo que decía el plan): con
  dos sucursales dejaba sin cifras a la caja que tiene el permiso en una sola,
  y la pantalla se abre con el permiso en alguna (`my_permissions`).
- Quitar «Pagadas hoy» a quien no ve Finanzas (el plan la pasaba a la pista
  de «Cobrado hoy»): es un conteo que la caja ya veía desde G03.

**Consecuencia.**
- El 28-oct la cabecera habría dicho «Ventas de hoy» 134,35 y «Cobrado hoy»
  933,50 (693,00 de cobros y 240,50 de anticipos, sin servicio): la cifra de
  antes era casi la de lo cobrado, con otro nombre.
- `verificar-finanzas.sql` §13 ata las dos cifras a `daily_points` y a
  `finance_cashflow` (para el dueño y para Contabilidad), y la e2e
  `ordenes.spec.ts` compara «Ventas de hoy» con `daily_points` del día. No
  cambió ninguna prueba existente.
- Otras funciones de Finanzas siguen escribiendo `total − service_charge` a
  mano (`finance_cashflow`, `finance_pnl` y las demás); pasarlas a
  `order_net_sale` es de la próxima vez que se toque cada una.
- **Cómo se revierte:** volver al commit anterior de
  `lib/admin-orders.ts` y de la página, y una migración nueva que cree
  `daily_points` como en `20261027600000` y borre `orders_kpis` y
  `order_net_sale`; no cambia datos.

## D51 · Por la API, a un pedido solo se le cambia el estado

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos de la revisión E3
(sección E de las preguntas al dueño: «dime si no estás de acuerdo»).
Migración `20261029110000`; espera la corrida completa sobre una base nueva
(E11).

**Contexto.** La revisión E3 del 29-oct encontró que, con la sesión del
dueño, un PATCH a `orders` cambiaba sin guardián, sin evento y sin bitácora
el turno de caja (también hacia uno cerrado, con lo que cambia lo esperado
del turno), la sucursal, el tipo, el canal, la captura y su plazo, la fecha
de la reserva, el cliente, los consentimientos, el permiso de salud, la
marca de anonimizado, `created_at` y `state_changed_at` (F-241, F-264). La
única policy de UPDATE admite al dueño, `orders_staff_guard` sale con
`is_admin()` y los demás guardianes miran columnas sueltas. El personal con
`orders.update_status` o `payments.confirm` apagaba `stock_deferred` de una
reserva y la cocina la empezaba sin descontar nada; y `create_order` acepta
del personal una reserva que nace ya en la cocina (F-265, los dos caminos).
`orders` conservaba SELECT y UPDATE para `anon` (sin policy: 0 filas) y
`order_events`, INSERT, UPDATE y DELETE para `anon` y `authenticated`: solo
la RLS frenaba la pista de auditoría (F-276). Verificado antes de decidir:
la única escritura del panel sobre `orders` es el PATCH del estado
(`lib/services/order-admin.ts`), ninguna Edge Function toca la tabla, y las
32 funciones que escriben `orders` y las 13 que escriben `order_events` son
`SECURITY DEFINER` de `postgres`.

**Decisión.**
- `authenticated` tiene UPDATE solo en `orders.status` (privilegio por
  columna) y conserva la lectura; `anon` no tiene ningún privilegio sobre
  `orders`. Un PATCH de otra columna da 42501 a todos, también al dueño, y
  antes que cualquier disparador. El PATCH del estado sigue con su policy y
  sus guardianes, que quedan como defensa en profundidad.
- Nadie escribe `order_events` por la API; la escriben los disparadores y
  las RPC `SECURITY DEFINER`, y el personal la sigue leyendo por su policy.
- Desde la API (con claims), una reserva con insumos por descontar no nace
  en un estado de cocina (`orders_birth_guard`, BEFORE INSERT). Una reserva
  sin insumos por descontar sí puede, y las sesiones sin claims
  (migraciones, semillas, restauración) no pasan por aquí.
- Lo que el dueño necesite corregir de un pedido, cuando haga falta, será
  una RPC con motivo y bitácora; no se agrega una columna al GRANT.

**Descartado.**
- Un disparador `BEFORE UPDATE` que rechace las columnas protegidas «salvo
  desde las RPC» (lo que pedía el plan maestro): habría que distinguir la vía
  RPC con `current_user` columna por columna y mantener la lista a mano; el
  privilegio por columna lo hace Postgres, antes de los disparadores, y una
  columna nueva nace protegida.
- Sacar `stock_deferred` de las columnas del personal en
  `orders_staff_guard` (la propuesta de F-265): rompía el paso de la reserva
  a la cocina, porque `order_status_guard` la apaga dentro del mismo UPDATE.
  Con el privilegio no hace falta: Postgres lo mira sobre las columnas del
  SET, no sobre lo que escribe un disparador.
- Cambiar `create_order` (1 080 líneas) para forzar «nueva» en una reserva
  del personal: el disparador cierra el camino sin tocarla.

**Consecuencia.**
- Ninguna pantalla cambia: el panel solo cambiaba el estado por PATCH. La
  forma de pago de un pedido sin cobrar ya no cambia por la API (se elige al
  cobrar, en «Cobrar»); la alerta «cambio de pago» de la caja nace igual del
  evento `metodo` al cobrar con otra forma (`confirm_payment` →
  `order_mark_paid`).
- La reserva rechazada por `orders_birth_guard` sale de `create_order` como
  `internal_error` (su `when others` atrapa el error; el mensaje queda en su
  WARNING). Ninguna pantalla la manda; si alguna vez hiciera falta decirlo
  con su propio código, se hace la próxima vez que se toque `create_order`.
- Las pruebas que movían fechas de pedidos de prueba con la sesión del dueño
  las mueven con `service_role` (con el `sub` del dueño para
  `state_changed_at`, la excepción de `orders_state_changed_at`):
  `verify:schema` y tres specs e2e (`ordenes`, `envios`,
  `marketing-sectores`, con `patchOrdersAsService`); sin el secreto del
  Supabase local no se pueden hacer, y las dos ya corren solo en local
  (CLAUDE.md). Cuatro suites SQL
  cambian lo que esperan, citando esta decisión: `verificar-auditoria-dinero`
  §4 y `verificar-reautenticacion-pedidos` §4 (la forma de pago de uno sin
  cobrar tampoco cambia), `verificar-decisiones-del-flujo` §2 y
  `verificar-semilla-r37-fuera` §1 (con otra columna que el estado, el
  mensaje es el del privilegio). Prueba nueva:
  `scripts/sql/verificar-columnas-protegidas.sql`.
- Queda de F-241 medir la ventana de deshacer y la de los vencidos con
  `order_events` en vez de `state_changed_at`, y de F-276 que
  `scripts/verificar-privilegios.mjs` falle si una tabla le da escritura a
  `anon`.
- **Cómo se revierte:** una migración nueva con `grant update on
  public.orders to authenticated` (y, si hiciera falta, los privilegios de
  antes para `anon` y en `order_events`) y `drop trigger
  trg_orders_birth_guard`; no destruye datos.

## D52 · Por la API, la cocina avanza solo al paso siguiente de su tipo; lo demás, por su RPC

**Estado.** Tomada el 30-oct-2026 en el lote 2b (frente «El orden de la
cocina en la base»), con la autorización que el dueño dio el 30-oct para
decidir lo técnico. Migración `20261030110000`; espera la corrida completa
sobre una base nueva (E11). Reversible.

**Contexto.** F-263 (revisión E3; sonda
`revision-2026-10-29/sondas/ordenes-estados-concurrencia-1.sql`): con
`orders.update_status`, o con la sesión del dueño, un PATCH de `status`
saltaba pasos (de «Nueva» a «Entregada»), ponía estados de otro tipo (una
mesa «En camino», un domicilio «Lista para retirar») o retrocedía (de
«Entregada» a «Lista para retirar», lo que dejaba correr
`close_not_picked_up` dos veces). `orders_action_guard` v10 solo frenaba
cancelar, volver a «Nueva», volver a la cocina desde entregado, listo o en
camino y reactivar lo cerrado; el orden por tipo vivía solo en el navegador
(`nextKitchen`), cuyo comentario decía que la base no tenía tabla. Verificado
antes de decidir: la tarjeta solo ofrece ese paso, el panel no tiene otro
PATCH de `orders`, ninguna Edge Function escribe la tabla y las funciones que
cambian `orders.status` son todas `SECURITY DEFINER` (no pasan por el
guardián, que sale si `current_user` no es `authenticated`).

**Decisión.**
- La tabla de la tarjeta vive también en la base: `order_kitchen_next(estado,
  tipo)`, un solo literal JSON (`nueva` → `preparando`; `preparando` →
  `entregado` en mesa y reserva, → `retirada` para llevar, → `motorizado` a
  domicilio; `retirada` y `motorizado` → `entregado`; de `entregado` y
  `cancelada`, ninguno). `tests/unit/orden-de-la-cocina.test.ts` la compara
  celda por celda con `nextKitchen`: si una cambia sin la otra, falla.
- `orders_action_guard` v11 la exige a `authenticated` (el PATCH del panel,
  también el dueño): un cambio de estado que no sea el paso siguiente da
  P0001 con un texto para el personal («La cocina va en orden: un pedido para
  llevar pasa de «Preparando» a «Lista para retirar», no a «Entregada». Para
  lo demás (cancelar, volver a la cocina, despachar o «No lo retiraron») usa
  «Más».»; desde «Entregada»: «Un pedido entregado ya no cambia de estado
  desde aquí. Si falta entregar algo, usa «Más» → «Volver a la cocina».»).
  Las reglas de la v10 quedan como están (42501) y van antes, así lo que ya
  esperan sus suites no cambia. Deshacer una cancelación sigue igual: lo
  decide `order_status_guard`.
- Las RPC `SECURITY DEFINER` (`reopen_order`, `dispatch_order`,
  `close_not_picked_up`, `cancel_order`, `void_order`, `decide_refund`,
  `create_order` al agregar platos, `correct_order_item`,
  `add_courtesy_item`, `cancel_expired_unpaid` y las de las reservas) y
  `service_role` no pasan por la tabla: cada una tiene su motivo y su
  bitácora.
- `order_kitchen_next` se ejecuta como `authenticated` (no `anon`): el
  guardián es `SECURITY INVOKER` y en el PATCH corre como quien lo manda, como
  ya pasa con `order_has_invoice`. Sin ese permiso cada paso de la cocina
  daría 42501 «permission denied for function» (lo comprobó un mutante en el
  ensayo). No lee datos.
- Es P0001 y no 42501 porque no falta un permiso, es el orden de la cocina:
  `friendlyError` (`lib/errors.ts`) muestra tal cual solo los P0001 y cambia
  un 42501 por el texto genérico de permisos, y el dueño pidió que todo sea
  fácil de usar para el personal.
- `order_kitchen_next` es `STABLE` y no `IMMUTABLE`: el cast entre el enum y
  el texto (`enum_in`, `enum_out`) es `STABLE` en Postgres.

**Descartado.**
- Poner la tabla en `order_status_guard` (`SECURITY DEFINER`, corre para
  todos): alcanzaría a las RPC que sí saltan pasos con su motivo («Volver a
  la cocina», despachar, «No retirado»).
- Revocar `order_kitchen_next` a `authenticated` (como una función interna):
  el guardián no podría llamarla.
- Una columna calculada `next_kitchen` para que la tarjeta lea la tabla de la
  base y se borre `nextKitchen`: es un cambio de pantalla aparte (tipos,
  consulta y tarjeta); la unitaria ya evita que las dos tablas se separen.
- Eximir a las pruebas que saltaban pasos por la API: nadie queda exento
  (F-18); avanzan en orden o mueven el estado con `service_role`.

**Consecuencia.**
- Ninguna pantalla cambia: la tarjeta ya ofrecía solo ese paso. Quien use la
  API a mano o una pantalla vieja ve el rechazo con su texto.
- Cuatro pruebas que saltaban pasos con una sesión de la API cambian,
  citando esta decisión: `verify:schema` §4 (tres pedidos web de «Nueva» a
  «Entregada») y §H15a (un domicilio de «Nueva» a «Entregada»), que mueven
  el estado con `service_role` junto con la fecha; §8z (un para llevar de
  «Preparando» a «Entregada»), que pasa por «Lista para retirar»; y la e2e
  `cancelar.spec.ts` («No lo retiraron»), que avanza en orden. Las 18
  sentencias de las suites SQL que cambian el estado como `authenticated` ya
  iban en orden o esperaban un 42501 de las reglas de antes (clasificadas una
  por una). `verificar-columnas-protegidas.sql` suma §8.
- `create_order` del panel todavía acepta registrar una orden en «En camino»,
  «Lista para retirar» o «Entregada» (el panel manda «Preparando» desde
  F-246, en TypeScript): queda diseñado aquí y pendiente en F-263 (la v30 que
  responde `invalid_input` y los 27 sitios de las pruebas que la crean así).
- **Cómo se revierte:** una migración nueva con la v10 de
  `orders_action_guard` (`20261028017000`) y `drop function
  order_kitchen_next` (y su fila en `funciones-publicas.json` y en la matriz
  §4b); no cambia datos.

## D53 · La reserva descuenta al empezar en la cocina, aunque la receta llegue después

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos de la revisión E3.
Migración `20261029130000`; espera la corrida completa sobre una base nueva
(E11). Lo que decide el dueño es solo si se ajusta el inventario de las 5
cuentas de prueba ya servidas (pregunta 13 del PDF).

**Contexto.** `create_order` decide al reservar si una reserva aplaza su
stock (`stock_deferred`), con las recetas de ese momento: solo si sus platos
ya tienen receta. La rama 4.4 de `order_status_guard` solo descontaba lo
aplazado. Una reserva hecha antes de que su plato tuviera receta nacía sin
aplazar y sin `stock_consumed`, y nunca descontaba nada (F-255): en la base
del dueño, 5 cuentas de dos reservas de prueba del 22-oct se sirvieron el
28-oct sin movimiento de inventario. `docs/03` 4.4 prometía descontar «con
los platos de ese momento».

**Decisión.**
- `order_status_guard` v6, igual a la v5 salvo la condición de la rama 4.4:
  además de lo aplazado, descuenta la reserva (o la cuenta de una reserva)
  que no descontó nada (`stock_consumed` nulo) cuando la cocina la
  **empieza** (desde «nueva», o desde «cancelada» al reactivarla), con las
  recetas de ese día. Si el plato sigue sin receta, no hay nada que
  descontar.
- Solo al empezar. Lo que faltó al empezar queda en su aviso y se corrige
  con un ajuste, como ya decía 4.4; servirla o volverla a la cocina no
  vuelve a descontar.

**Descartado.**
- Que toda reserva nazca aplazada (un `before insert`, o cambiar `v_defer` en
  `create_order`): cambia la regla de las cuentas de una reserva que
  descuentan al momento lo que se les agrega (`verificar-reservas.sql` §14a y
  §14d, de la que depende `add_order_items`) y obliga a copiar
  `create_order` (1 080 líneas).
- La condición del plan, `stock_consumed is null and (stock_deferred or
  order_type = 'reserva')` en cada cambio de estado a la cocina: una reserva
  que al empezar no tuvo stock volvería a descontar al servirla (lo que el
  dueño ya corrigió con un ajuste se descontaría dos veces), y una de las 5
  cuentas ya servidas descontaría si alguien la vuelve a la cocina, antes
  de que el dueño decida. Las dos cosas las prueba `verificar-reserva-stock.sql`
  §5b y §5c (con la condición del plan fallan).

**Consecuencia.**
- Una reserva del día descuenta su stock aunque la receta del plato se haya
  cargado después de reservar. Los pedidos que no son reserva no cambian
  (descuentan al crearse) y `create_order` no cambia.
- Una reserva que empezó sin receta no descuenta después, aunque la receta
  llegue mientras se prepara; es lo mismo que pasa con cualquier pedido de un
  plato sin receta.
- No cambió ninguna prueba existente; `verificar-reserva-stock.sql` suma §5
  (sin la migración falla §5a) y `reserva-descuenta-en-cocina.test.ts`
  cuida que la v6 sea la v5 con la condición nueva, y nada más.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v5 de
  `order_status_guard` (`20261027110000`); no cambia datos.

## D54 · El rol general se descarga en CSV, con motivo y bitácora, y el gasto del mes de los décimos sale de una sola función

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos de la revisión (A9,
pedido del dueño: «las nóminas… no se envían, pero se tienen que poder
descargar como guía para el contador»). Migración `20261029210000`; espera
la corrida completa sobre una base nueva (E11). El dueño y el contador
pueden pedir otra cosa (preguntas 17 del PDF y 1 a 3 de
`excel-del-contador.md` §13): se revierte el commit.

**Contexto.** El contador lleva la nómina en un Excel con una hoja «ROL
GRAL.»: una fila por persona y una columna por rubro. El sistema imprimía los
roles uno por uno (`PayslipSheet`) y no tenía nada para bajar (N8). La RPC
`payroll_run_detail` ya trae cada rubro con su cantidad, pero el mes en que
se paga un décimo acumulado (noviembre el D13; julio o febrero el D14) el
rol trae lo pagado (`d13_accumulated`) y no la provisión, mientras el costo
del empleador sí suma el D13 de ese mes: un rol general armado con las
líneas no cuadra con el costo (F-298). `acct_payroll_target` (G16b) ya lo
resolvía adentro con su regla (el D13 del mes es el del rol, el
provisionado o la doceava parte de lo ganado; los fondos, los del rol más
los del IESS; el D14, lo que queda del costo); calcularlo en el navegador la
duplicaba (C2).

**Decisión.**
- **Una sola regla:** `payroll_slip_month_costs(rol)` (interna) devuelve el
  gasto del mes del D13, del D14 y de los fondos con la regla de G16b, y
  `acct_payroll_target` v2 la usa (la v1 con esas tres cifras, y nada más;
  las dos comprobaciones contra G12 siguen).
- **La descarga:** `payroll_run_export` (con permiso de nómina:
  `payroll.review` o `payroll.approve`, el módulo y el acuerdo de
  confidencialidad) devuelve cada rol como `payroll_run_detail` más su
  `month_costs`; el panel arma el CSV («;», coma decimal, UTF-8 con BOM) con
  las 52 columnas de `excel-del-contador.md` §10.3, una fila de total por RUC
  si hay más de uno y la del total.
- **Con motivo y bitácora**, como el anexo RDEP y Salarios en Línea: lleva
  las cédulas y los sueldos de todos. Un motivo de 5 a 200 caracteres;
  `payroll.run.exported` guarda el mes, el estado, el motivo y cuántos roles,
  sin cédulas ni nombres.
- **En cualquier estado**, con el estado en el nombre
  (`rol-general-AAAA-MM-<estado>.csv`) y en una columna; **no** si la nómina
  está «vieja» (cambió algo después de calcular, la misma condición que el
  aviso de la pantalla) ni si no tiene roles. Una cerrada nunca está vieja.
- Las celdas de texto pasan por `csvSafeText` (S17): el rol nace con F-288
  resuelto.

**Descartado.**
- Calcular el gasto del mes de los décimos en el navegador: duplica la regla
  del asiento (C2) y la deja escrita en dos lenguajes.
- Dejar la v1 de `acct_payroll_target` y solo una prueba gemela: el plan lo
  dejaba como salida si la v2 cambiaba algo; no hizo falta, porque el ensayo
  con rollback comparó el asiento de la v1 y la v2 en las doce nóminas de
  2026 de nueve personas (100 roles: mensual, acumulado con fondos al IESS,
  el pago de julio y de noviembre, quien pasa a mensual, quien sale el mes
  del pago, ajustes, eventual) y dio el mismo texto.
- Bajarlo sin motivo, como «Imprimir todos los roles»: el archivo junta las
  cédulas y los sueldos de todos (recomendación 1 de `excel-del-contador.md`
  §13).
- Un XLSX: pide una librería nueva; el CSV con coma decimal se abre en el
  Excel en español (recomendación 2).
- Reutilizar el botón CSV de Marketing: no pide motivo y su texto es de otra
  sección.

**Consecuencia.**
- El contador recibe el mes entero en un archivo que cuadra fila por fila:
  total de ingresos, de descuentos, neto y costo del empleador (= ganado +
  gasto del mes de los décimos + fondos + lo patronal), también el mes del
  pago de un acumulado.
- El asiento de la nómina no cambia (lo prueba la gemela de
  `verificar-rol-general.sql` §3, `verificar-contabilidad.sql` §2 y la sonda
  `nomina-3`, iguales con y sin la migración).
- Al abrir un CSV con doble clic, Excel suele tomar como número una cédula o
  un RUC (sin el 0 inicial, o en notación científica): el manual dice cómo
  importarlo con esas columnas como texto. No se probó en un Excel real (como
  `excel-del-contador.md` §14); se le pregunta al contador (pregunta 57 de
  `docs/25`). No se escribe `="…"`, que es una fórmula (S17).
- No cambió ninguna prueba existente; las nuevas: `verificar-rol-general.sql`
  (sin la migración falla, y también con diez mutantes), `rol-general.test.ts`
  (la v2 es la v1 con su cambio, y nada más), `rol-general-csv.test.ts` y el
  paso de la descarga en `rrhh.spec.ts`.
- **Cómo se revierte:** revertir el commit del panel y una migración nueva
  que vuelva a crear la v1 de `acct_payroll_target` (`20261013120000`) y
  borre `payroll_run_export` y `payroll_slip_month_costs`; no cambia datos.

## D55 · La configuración no se escribe por la API, y `anon` no escribe ninguna tabla

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5). Migración `20261029170000`; espera la corrida completa sobre
una base nueva (E11).

**Contexto.** `app_settings` y `payment_settings` nacieron (Fase 1,
`20261008190000`) con una policy FOR ALL para el dueño, y `authenticated`
conservaba INSERT, UPDATE y DELETE. Con un PATCH, POST o DELETE de
PostgREST, la sesión del dueño (o una robada) cambiaba cualquier ajuste o la
cuenta bancaria donde transfieren los clientes sin pasar por
`set_app_setting` ni por `update_payment_settings`: sin la validación de la
base (rango, tipo y clave conocida), sin la reautenticación fuerte de S15 y
sin el motivo en la bitácora. Un DELETE no dejaba ninguna fila, y un texto
en `admin_mfa_required` apagaba la exigencia del código, porque `is_admin()`
solo la pide con `true` (F-333 y la parte directa de F-335). Además `anon`
conservaba escritura de tabla en siete tablas (`expenses`,
`inventory_items`, `menu_categories`, `menu_items`, `profiles`,
`receipt_cleanup_queue`, `recipes`), frenada solo por la RLS, porque los
privilegios por omisión de `postgres` en `public` le dan `anon=arwd` a toda
tabla nueva (F-350, que amplía F-276). Verificado antes de decidir: el panel
solo lee las dos tablas; las cuatro funciones que las escriben son
`SECURITY DEFINER`; de las 19 funciones que ejecuta `anon`, 18 lo son y la
otra no escribe; ninguna función `SECURITY INVOKER` escribe esas siete
tablas; las e2e escriben la configuración con `service_role`.

**Decisión.**
- `app_settings` y `payment_settings` se leen (solo el dueño, una policy
  FOR SELECT con `is_admin()`) y se escriben solo por sus RPC
  (`set_app_setting`, `update_payment_settings`, `update_payment_options`) o
  por funciones internas `SECURITY DEFINER`, como `module_switches` desde
  H14. `authenticated` no tiene INSERT, UPDATE ni DELETE en ellas.
- `anon` no tiene INSERT, UPDATE ni DELETE en ninguna tabla ni vista de
  `public`, y los privilegios por omisión de `postgres` en `public` ya no se
  los dan a las tablas nuevas. SELECT se queda: lo gobierna la RLS.
- `scripts/verificar-privilegios.mjs` falla si una tabla de `public` no
  tiene RLS, si `anon` puede escribir una tabla (de la tabla o de una
  columna) que no esté en `ANON_WRITE_ALLOWED` (vacía) o si esos privilegios
  por omisión vuelven a darle escritura.

**Descartado.**
- Dejar la policy FOR ALL y poner un disparador que rechace la escritura
  «salvo desde las RPC»: habría que distinguir la vía con `current_user` y
  mantenerlo a mano; el privilegio lo niega Postgres antes que la policy.
- Revocar solo las siete tablas que la revisión encontró: el bucle sobre
  todas las tablas y vistas de `public` deja la misma base hoy y, en una
  base nueva, cierra también lo que hubiera nacido distinto; la puerta de
  `verify:privileges` avisa si alguna vuelve a abrirse.
- Tocar los privilegios por omisión de `supabase_admin`: `postgres` no los
  puede cambiar y solo rigen lo que crea la plataforma.

**Consecuencia.**
- Ninguna pantalla cambia: el panel solo lee esas tablas y guarda por las
  RPC. Un PATCH, POST o DELETE directo da 42501 también al dueño. En una
  emergencia (el dueño perdió el celular), el SQL Editor entra como
  `postgres` y sigue pudiendo apagar la exigencia (`docs/08`).
- `verify:schema` borraba la cuenta bancaria de prueba y la clave
  `translation_engine` con la sesión del dueño: lo hace con `service_role`,
  citando esta decisión, y suma la aserción «el dueño recibe 42501 y
  `set_app_setting` sigue guardando». `verificar-reautenticacion-ajustes.sql`
  suma §6 (sin la migración falla). No cambió ninguna otra prueba: las 23
  suites SQL que escriben esas tablas lo hacen como `postgres`, y se
  ensayaron con la migración sobre la base del dueño.
- Las secuencias conservan su privilegio por omisión para `anon`
  (`anon=rwU`); queda para E9.
- **Cómo se revierte:** una migración nueva con `grant insert, update,
  delete on public.app_settings, public.payment_settings to authenticated`
  y las dos policies FOR ALL de antes (y, si hiciera falta, los privilegios
  de `anon` de antes y su privilegio por omisión); no destruye datos.

## D56 · Apagar la exigencia del código y cambiar la cuenta bancaria piden la reautenticación fuerte

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5), con la recomendación de los dos informes («sí para los
tres»); el dueño la confirma o la revierte (pregunta 31 del PDF, que
pregunta también si la primera cuenta debe pedirla). Migración
`20261029180000`; espera la corrida completa sobre una base nueva (E11).

**Contexto.** S15 pedía la contraseña, el código de la app y un motivo para
cambios de menos riesgo (subir un tope de la IA de centavos), pero no para
dos que abren la puerta a todo lo demás. Una sesión del dueño en aal2 sin
reautenticación reciente (una sesión robada o abierta) apagaba
`admin_mfa_required` con `set_app_setting`, y desde ahí bastaba la
contraseña, porque `is_admin()` solo pide aal2 con el interruptor en `true`;
`staff_mfa_required` igual (F-334). Y `update_payment_settings` cambiaba el
banco, el número, el titular y la cédula de la cuenta donde transfieren los
clientes con solo `is_admin()`: desde ese momento la web la muestra en cada
transferencia y cada anticipo de reserva, y la bitácora guardaba
`config.payment_updated` sin el antes, el después ni el motivo (F-335; la
sonda `modulos-web-marketing-config-3` lo reprodujo). El camino directo por
la API lo cerró D55.

**Decisión.**
- Apagar `admin_mfa_required` o `staff_mfa_required` (de `true` a otra
  cosa) pide `recent_strong_auth()` y un motivo de 3 a 300 caracteres
  (`setting_needs_strong_auth` v2; `set_app_setting` no cambia y deja
  `config.sensitive_setting_changed` con el antes, el después y el motivo).
  Encenderlas, o guardar `true` otra vez, no.
- Cambiar el banco, el tipo, el número, el titular o la cédula del titular de
  una cuenta **ya guardada** pide lo mismo (`update_payment_settings` v2, el
  motivo en `p.reason`). El correo, «mostrar la cédula» y la primera cuenta
  no. La bitácora guarda `config.payment_account_changed` con el motivo, la
  cuenta de antes y la de ahora enmascaradas (banco, tipo, titular y los
  últimos 4 dígitos) y si cambió la cédula, sin decir cuál.
- El panel abre `StrongAuthDialog` cuando la base responde
  `reauth_required` (Seguridad, por `useStrongSettings`; Pagos, con
  `updatePaymentSettingsStrong`).

**Descartado.**
- Pedirla también al encender la exigencia: encender protege, y obligaría a
  esperar 24 horas desde que se registra la app para poder activarla.
- Pedirla esta noche también para la primera cuenta: es el plan (pregunta
  31), porque las tres pruebas que crean la cuenta cuando falta
  (`verify:schema` ×2 y `tarjeta-en-linea.spec.ts`, con la sesión del
  dueño) tendrían que cambiar antes de la corrida. El riesgo que queda es
  real y está anotado: mientras no haya cuenta guardada (hoy, en la base
  local del dueño, no hay), una sesión robada podría crear la primera sin la
  reautenticación. La recomendación al dueño es pedirla también, en el
  siguiente ciclo.
- Guardar en la bitácora el número entero o la cédula: la bitácora dura 5
  años y la ve el dueño; los últimos 4 dígitos bastan para reconocer la
  cuenta.
- Sumar esta noche `rate_limits_disabled_until` (F-351): `verify:schema` la
  cambia con la sesión del dueño durante toda la corrida, y pasarla a la
  reautenticación pide revisar cada uso; queda para después de E11.

**Consecuencia.**
- Con una app recién registrada (menos de 24 horas), el dueño no puede
  apagar la exigencia desde el panel hasta que pasen; si perdió el celular,
  sigue el procedimiento del SQL Editor (`docs/08`), que entra como
  `postgres` y no pasa por aquí.
- `verify:schema` y `mfa.spec.ts` apagaban la exigencia con sesiones sin la
  reautenticación fuerte: con la regla nueva responderían `reauth_required` y
  la exigencia quedaría encendida para el resto de la corrida. Por eso
  `verify:schema` §7f, §8l y su limpieza final la apagan con `service_role`
  (§7f suma la aserción «sin la reautenticación responde
  `reauth_required`»), y la e2e ve que el clic abre el cuadro, lo cierra y
  la apaga con `service_role`, también en su limpieza; sin el secreto del
  Supabase local, esas partes no corren. Las pruebas nuevas:
  `verificar-reautenticacion-ajustes.sql` §7 y §8 y
  `reauth-mfa-y-cuenta.test.ts`.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v1 de
  `setting_needs_strong_auth` (`20261027070000`) y de
  `update_payment_settings` (`20261010190000`); no cambia datos.

**Actualización (D97, 3-nov).** Lo descartado para la primera cuenta se hizo:
el dueño respondió que la primera también la pide (pregunta 37 del PDF), y
desde la migración `20261030130000` (`update_payment_settings` v3) guardarla
pide la contraseña, el código y el motivo.

## D57 · «Gasto que corre hoy» es una sola regla

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5, bloque B6), con la recomendación de los informes. Sin
migración; espera la corrida completa sobre una base nueva (E11).

**Contexto.** `monthlyBurn` (`lib/finance-pure.ts`) sumaba todo gasto no
anulado sin mirar `start_date` ni `end_date`, y `runningExpenses`
(`lib/expenses-pure.ts`) quitaba los anulados y los terminados pero no los
que empiezan después. Con el mismo dato, Gastos → Restaurante decía 3 260,00
de costo mensual y Finanzas → Resumen 3 320,00 de «Fijos mensuales» (un
gasto de 60,00 que terminó el 31-ago; F-302), y un gasto que empieza el mes
que viene ya contaba hoy en Gastos (F-328 b). Lo mismo movía la meta, la
salud, la cobertura de la producción posible, el hogar fijo y el Inicio.

**Decisión.**
- `isExpenseActiveOn(e, día)` (`start_date ≤ día ≤ end_date`, los dos días
  incluidos) es la única regla de vigencia: la que ya usaba `amountOnDay` y
  la de su gemelo en SQL, `expense_amount_between`. Vive en
  `lib/expenses-pure.ts`, con `runningExpenses` (no anulado y vigente hoy).
- `monthlyBurn(lista, hoy)` exige la fecha y suma solo `runningExpenses`:
  nadie puede olvidarse de filtrar. Sus usuarios pasan
  `toEcuadorDateKey(new Date())`: Gastos → Restaurante y Hogar, el costo de
  cada rubro, `fetchMonthlyFixedCosts` (la meta, la salud y la cobertura) y
  el Inicio.
- La agenda del mes de Gastos («Lo que toca pagar este mes») recibe todas las
  filas: `nextPayment` ya deja fuera lo anulado y lo terminado, y un gasto
  que empieza más adelante en el mes sí toca pagarlo.

**Descartado.**
- Dejar la fecha opcional: seguiría habiendo dos costos mensuales.
- Que `monthlyBurn` repita el filtro (el plan ponía la regla en
  `finance-pure.ts` y la importaba desde `expenses-pure.ts`, así que el
  costo mensual no podía usar `runningExpenses` sin un ciclo): ahora
  `finance-pure.ts` importa de `expenses-pure.ts` y la regla se escribe una
  vez.
- Que la agenda siga con `runningExpenses`: con la regla nueva dejaría de
  mostrar el gasto que empieza el 20 y vence el 28.

**Consecuencia.**
- Con la base del dueño (29-oct), «Fijos mensuales» de Finanzas pasa de
  3 320,00 a 3 260,00, igual al costo mensual de Gastos → Restaurante; la
  meta, la salud y la cobertura bajan con él. El hogar no cambia (205,00).
- Las tres llamadas a `monthlyBurn` de las pruebas (dos de
  `finance-pure.test.ts` y una de `finanzas-lib.test.ts`) agregan la fecha,
  citando D57; sus gastos corren sin fin, así que el valor esperado no
  cambia. Casos nuevos en `finance-pure.test.ts` (terminado, futuro, el
  primero y el último día, anulado), `gastos-anulados.test.ts` (empieza
  mañana; la agenda) y `finanzas-lib.test.ts` (los fijos con uno terminado y
  uno futuro); sin el arreglo fallan cinco.
- Desde D71 (30-oct) el Inicio ya no usa `monthlyBurn`: resta, como el
  Resumen, lo que cada gasto pesa cada día hasta hoy (`amountOnDay`).
- **Cómo se revierte:** volver al commit anterior de `lib/finance-pure.ts`,
  `lib/expenses-pure.ts` y sus usuarios; no hay datos que corregir.

## D58 · Anular una compra deshace también su aporte al costo promedio

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5). Migración `20261029200000`; espera la corrida completa sobre
una base nueva (E11).

**Contexto.** `void_purchase` (R6b-2) saca del inventario lo que sumó la
compra como una compra en negativo (F-51: no es costo ni merma), por
`inventory_apply` y sin costo. En toda salida `inventory_apply` deja el
costo y el promedio como estaban, así que el promedio que había movido la
compra anulada se quedaba. El caso típico de anular es un precio mal
escrito: 10 kg a 1,00 más una compra de 10 kg escrita a 30,00 dan un
promedio de 15,50; anulada, seguía en 15,50, los 10 kg valían 155,00 en vez
de 10,00 y el costo de ventas de lo que se vendiera después salía inflado
(F-316; sonda `modulos-inventario-gerencia-2`, paso f3).

**Decisión.**
- La salida de una compra anulada va **al precio de la compra** y deja el
  promedio en `(saldo × promedio − q × precio) / (saldo − q)`, con piso 0
  (`inventory_apply` v3, una rama nueva; `void_purchase` v3 le pasa
  `purchases.unit_price`).
- Con saldo 0 (se anuló todo lo que quedaba) el promedio no cambia: no queda
  nada que valorar.
- Una compra a 0 no movió el promedio al entrar (`inventory_apply` usa el
  promedio cuando el costo es nulo o 0), así que anularla tampoco lo mueve.
- Las demás salidas (ventas, mermas, ajustes, cortesías) siguen al promedio
  vigente, aunque traigan un costo.

**Descartado.**
- La condición del plan, «una `compra` en negativo con costo no nulo»: con
  una compra a 0 el promedio subía al anularla (10 a 1,00 + 10 a 0,00 quedaba
  en 2,00 en vez de 1,00). Lo prueba `verificar-anular.sql` §4b d.
- Rehacer el promedio desde el libro de movimientos (recalcular sin la
  compra anulada): cambiaría también el costo de las ventas de esos días,
  que ya están en Finanzas y en los libros, y es mucho más caro.
- Volver al promedio anterior a la compra (`avg_cost_after` del movimiento
  de antes): no sirve si después hubo otras compras.

**Consecuencia.**
- El promedio y el valor del inventario vuelven a lo de antes de la compra
  mal escrita, y lo que se venda después sale a su costo real.
- Si parte del insumo ya se usó al promedio inflado, el costo de ventas de
  esos días se quedó con la diferencia y lo que queda puede valer menos que
  su costo real; si la cuenta da negativa, el promedio queda en 0 (el piso;
  `avg_cost` no acepta negativos, y sin el piso la anulación fallaría).
- El movimiento de la anulación muestra el valor que se deshace (q × precio
  de la compra). Sigue sin ser costo de ventas: `finance_pnl` y
  `acct_inventory_day_target` no cuentan las `compra`.
- Con saldo 0 el promedio se queda como estaba antes de anular (puede ser el
  inflado); no valora nada, y la próxima compra con precio lo reemplaza.
- No cambió ninguna prueba existente; `verificar-anular.sql` suma una
  aserción en §4 y el bloque §4b (sin la migración falla §4), y
  `anular-compra-promedio.test.ts` cuida que las v3 sean las v2 con su
  cambio, y nada más.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v2 de
  `inventory_apply` (`20261016050000`) y de `void_purchase`
  (`20261027130000`); no cambia datos (lo ya anulado se queda como quedó).

## D59 · Un plato nuevo nace oculto hasta tener sus alérgenos guardados

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5). Sin migración (solo el panel); espera la corrida completa
(E11).

**Contexto.** F-54 hizo atómico el reemplazo de los alérgenos
(`save_menu_item_allergens`), pero el alta de un plato siguió en dos
llamadas desde el navegador: `saveMenuItem` insertaba el plato por REST,
visible por omisión, y recién después guardaba sus alérgenos. Si la segunda
llamada fallaba (la red o la sesión), el plato quedaba a la venta en la carta
pública sin sus alérgenos, y el editor seguía en modo «nuevo»: volver a
guardar creaba otro plato (F-319). `docs/00` B8 lo daba por cumplido
(F-363).

**Decisión.**
- Un plato nuevo se escribe con `is_active = false`; con sus alérgenos
  guardados, `saveMenuItem` lo muestra (`is_active = true`) si el
  borrador lo pide visible. Un plato que el dueño crea oculto queda oculto.
- Si los alérgenos fallan, el plato queda oculto y vuelve su id con el
  error, tal cual lo dice la base. El editor guarda ese id: volver a guardar
  actualiza ese plato (otra vez oculto hasta los alérgenos), no crea otro, y
  avisa que quedó oculto (`admin.menu.form.created_hidden`). Si lo que
  falla son los ingredientes personalizables, el editor también sigue sobre
  ese plato.
- Editar un plato que ya existe no cambia: el reemplazo de sus alérgenos es
  atómico y, si falla, quedan los de antes.

**Descartado.**
- Una RPC transaccional `create_menu_item(p jsonb)` (la otra opción de la
  fila): `menu_items` tiene guardianes y disparadores propios (precio, IVA,
  archivo, traducción) que tendría que repetir o esquivar, y no se podía
  validar antes de la corrida de esta noche. Queda pendiente en B8.
- Pasar el editor a modo edición con el plato releído (`reloadAfterConflict`,
  como proponía el plan): ese camino mezcla el borrador con el plato de la
  base y espera un plato completo; para reintentar basta el id.

**Consecuencia.**
- Nunca hay un plato nuevo a la venta sin sus alérgenos; un alta que sale
  bien hace un UPDATE más (mostrarlo) y termina igual que antes: visible y
  con sus alérgenos. El mostrarlo no toca las columnas de la
  traducción (sus disparadores miran otras), así que la cola no cambia.
- B8 pasa a 🟡 en `docs/00` (1.64) con la nota: el alta sigue en dos
  llamadas.
- No cambió ninguna prueba existente: las e2e que crean platos por el
  formulario (`gastos-menu`, `idiomas`, `personalizacion`,
  `traducir-al-guardar`, `traducir-en-servidor`; `accesibilidad` no
  guarda) miran el estado final, que es el mismo, después de «Plato
  creado». Prueba nueva: `plato-nuevo-con-alergenos.test.ts` (con un
  cliente de Supabase de mentira, como `authorize.test.ts`; con el
  `saveMenuItem` de antes fallan tres casos) y el caso CP-36 de
  `docs/43`.
- **Cómo se revierte:** revertir el commit; no hay datos que corregir (un
  plato que quedó oculto por un error se muestra con el ojo).

## D60 · La bitácora decide «hogar» por el registro

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5). Migración `20261029190000`; espera la corrida completa sobre
una base nueva (E11).

**Contexto.** Desde B9.3 (`20261027270000`), quien no es el dueño ve la
bitácora de su área, y `audit_log_list` le escondía las filas del hogar solo
si el detalle traía `scope = 'hogar'` (o la foto de lo borrado). Cada
función tenía que acordarse de guardarlo: `void_expense` y `void_purchase`
lo guardaban; `end_expense` no, así que Contabilidad (`audit.view` +
`finance.view`) leía el nombre y el monto de un gasto del hogar que el dueño
terminaba (F-315; sonda `modulos-inventario-gerencia-1`, paso a3). Y
`set_expense_category` anotaba `expense.category_changed`, en singular, que
`audit_action_area` no conocía: caía en el área del dueño y Contabilidad no
veía los cambios de rubro ni del local, contra `docs/25` §6.4. La bitácora
es inmutable (`audit_log_immutable`): las filas que ya existen no se
corrigen con un UPDATE.

**Decisión.**
- `audit_log_list` v5 decide «hogar» también por el registro: esconde a
  quien no es el dueño la fila cuyo destino es un gasto (`expenses` o
  `expense`) o una compra (`purchases` o `purchase`) del hogar, además de
  lo que diga el detalle o la foto. Así cubre las filas viejas y cualquier
  función que olvide el `scope`.
- Las acciones de los gastos van en plural (`expenses.*`):
  `set_expense_category` v2 anota `expenses.category_changed` sobre
  `expenses`, con el `scope`, y `audit_action_area` v2 pone las viejas en
  singular (`expense.*`) en el área de finanzas. `end_expense` v3 guarda
  también el `scope`.

**Descartado.**
- Solo agregar el `scope` en `end_expense` y `set_expense_category`: las
  filas que ya existen seguirían visibles, y la próxima función que lo
  olvide volvería a abrir el hueco.
- Corregir las filas viejas con una migración (lo que proponía la fila de
  F-315): la bitácora no acepta UPDATE ni DELETE, y desarmar esa garantía
  para corregirla es peor que decidir al leer.
- Una función aparte para «¿es del hogar?»: sería otra interna con su
  permiso y su fila en la lista blanca, para una condición que vive en un
  solo lugar.

**Consecuencia.**
- Contabilidad y quien administra los gastos ven los cambios de rubro del
  local en el área de finanzas y ninguna fila de un gasto o una compra del
  hogar. El dueño ve lo mismo que antes; los cambios de rubro tienen su
  texto («Cambió el rubro de un gasto») y salen en el filtro «Gastos». Una
  fila vieja `expense.category_changed`, si la hubiera, se sigue pintando
  con su código.
- La lista tarda lo mismo (≈ 10 ms para Contabilidad en la base local del
  dueño).
- No cambió ninguna prueba existente; `verificar-bitacora-por-area.sql`
  suma §6 (sin la migración falla) y `bitacora-hogar-por-registro.test.ts`
  cuida que cada función sea la anterior con su cambio, y nada más.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v4 de
  `audit_log_list` y la v1 de `audit_action_area` (`20261027270000`), la v2
  de `end_expense` (`20261027130000`) y la v1 de `set_expense_category`
  (`20261027630000`); no cambia datos.

## D61 · Una orden o un plato registrados por error se deshacen sin merma, y con la cocina empezada solo el dueño lo autoriza

**Estado.** Tomada el 29-oct-2026 por el dueño (22:15: «cuando sea así una
orden por error, solo el admin puede cancelar esa orden creada por error para
que los ingredientes vuelvan al stock porque nunca se cocinó»; opción (a) de
la pregunta 1 de `docs/dueno/informes/revision-2026-10-29/preguntas.md`).
Confirmada el 30-oct (08:50): «solamente el admin puede cancelar con ese
método; él la cancela desde su cuenta y con sus credenciales, y solo ahí
regresa a stock, porque el admin especifica que no se cocinó». Migración
`20261029230000`, ensayada con rollback sobre la base del dueño y aplicada
a ella el 3-nov; espera la corrida completa sobre una base nueva (E11).

**Contexto.** Desde F-246 toda orden de «Nueva orden» nace «preparando»
(`lib/order-payload-pure.ts`). `cancel_order` responde «La cocina ya empezó»
aun con «Error al registrar el pedido», y `void_order` → `order_void_waste`
manda a merma todo lo descontado aunque nadie haya cocinado (F-253, sonda
`ordenes-dinero-stock-1`): el inventario quedaba con merma de insumos que
siguen en bodega. Cobrada al crearla, R1 (`request_refund`, `void_order`)
solo devolvía por «Error del local» o «Pedido duplicado». Y el aviso de
«Revertir pago» con factura mandaba a un camino que esas órdenes no tenían
(F-256).

**Decisión.**
- `order_action_reasons` suma `entry_error` («Error al registrar el pedido»,
  el mismo código y texto de `cancel`) en `void` (orden 5) y en `removal`
  (orden 4).
- Una sola regla de stock: con ese motivo lo descontado vuelve como
  devolución, al costo con que salió la venta (como al cancelar), y no hay
  merma (`order_void_waste` v2; `order_remove_item` v4 para un plato).
- Con la cocina empezada lo autoriza solo el dueño (`is_admin()`), que es
  quien afirma que nadie lo cocinó: `void_order` v8 (`forbidden` al personal)
  y `decide_refund` v7 al aprobar una devolución o un plato quitado con ese
  motivo (`payments.refund` no basta; retirarla o rechazarla, como siempre).
  Quien pide (`request_refund`, `request_item_removal`) sigue siendo quien
  cobra, y la orden queda en pausa hasta que el dueño decida o venza (72 h).
- R1 no lo rechaza: es culpa del restaurante (`request_refund` v4 y
  `void_order` v8 lo suman a su lista; el mensaje de R1 lo nombra).
- Cobrada y facturada, el dinero sigue la devolución en dos pasos y la
  factura su nota de crédito por el camino de siempre
  (`orders_credit_note_request`: pendiente con datos, bloqueada a consumidor
  final, F-24).
- `cancel_kind` sigue `void`: no hay «Deshacer» (`order_can_undo` lo
  excluye); si el dueño anuló por error, registra la orden otra vez. En
  «nueva» nada cambia: `cancel_order` con ese motivo ya devolvía el stock.
- En el panel el motivo se ofrece a todos en «Anular el pedido», «Devolver el
  dinero» y «Quitar un plato», con el aviso de que lo autoriza solo el dueño:
  esos cuadros piden el correo y la contraseña de quien autoriza (S16), que
  puede no ser la sesión de la caja, y la base lo exige a esa cuenta.

**Descartado.**
- (b) Un «Deshacer» sin contraseña los primeros minutos: no deja quién
  decidió que no se cocinó. (c) Que la orden del panel nazca «nueva»:
  deshace lo que el dueño pidió el 28-oct (F-246).
- Una acción nueva en `order_action_reasons` (cambia el CHECK, la lista de
  acciones y `motivos.test.ts` para lo mismo que resuelve un código), que
  `cancel_order` acepte la cocina empezada (serían dos caminos para una
  regla: la tarjeta ya abre `void_order` desde «preparando») o un
  `cancel_kind` propio (tocaría Pérdidas, que mira `cancel_kind = 'void'`, y
  el «Deshacer»).
- Esconder el motivo del cuadro a quien no tiene la sesión del dueño (lo que
  proponía el diseño del frente): impediría que la caja abra el cuadro y el
  dueño autorice ahí mismo con su contraseña.

**Consecuencia.**
- El inventario deja de registrar merma de insumos que siguen en bodega; una
  orden cobrada por error se devuelve aunque la cocina «haya empezado». El
  personal con «Anular, corregir y dar cortesías» ya no anula con ese motivo
  (otro motivo sigue yendo a merma). Que nadie lo cocinó no lo verifica la
  base: lo afirma el dueño, con su contraseña y la bitácora (`orders.voided` y
  `orders.item_removed` con `waste` en falso, y `orders.item_removed_unpaid`).
- Ningún dato viejo cambia: las mermas de anulaciones pasadas se corrigen, si
  el dueño quiere, con un ajuste de inventario.
- No cambió ninguna prueba existente: `verificar-cancelar.sql` §7 sigue
  encontrando «no se devuelve el dinero» y la e2e `cancelar.spec.ts` sigue
  viendo «merma» en el cuadro recién abierto. `verificar-registrada-por-error.sql`
  falla sin la migración en todos sus bloques menos §2 (la guardia de los
  otros motivos, que pasa con y sin ella), y detecta los cinco mutantes de
  D61 del ensayo (el gerente que aprueba, el personal que anula, la merma al
  anular, la merma al quitar y R1 sin el motivo);
  `registrada-por-error-sql.test.ts` cuida que cada función sea la anterior
  con sus cambios, y nada más.
- **Cómo se revierte:** una migración nueva que vuelva a crear
  `order_void_waste` v1 (`20261016047000`), `order_remove_item` v3
  (`20261027450000`), `void_order` v7 (`20261027160000`), `request_refund` v3
  (`20261017030000`) y `decide_refund` v6 (`20261027460000`) y borre las dos
  filas (`delete from order_action_reasons where code = 'entry_error' and
  action in ('void', 'removal')`); no cambia datos de pedidos.

## D62 · Un plato de una orden sin cobrar se quita de un paso: registrado por error, sin merma (con la cocina empezada, solo el dueño), o porque salió otro plato, como merma

**Estado.** Tomada el 30-oct-2026 con la respuesta del dueño a la pregunta 2
(08:50): «se le puede editar si aún no entra a cocina, sin problema; pero si
ya entró a cocina el plato, el mesero habla con la persona, se disculpa y, si
el cliente acepta, ese queda como su plato; si el cliente quiere el plato que
pidió, se le agrega ese plato (va otra vez a la cocina) y se selecciona qué
plato se dio por error, que queda como merma; todo queda guardado en el
historial y el administrador ve todo eso». Reemplaza la versión del 29-oct
(solo el error de registro, sin merma y solo el dueño), tomada con la opción
recomendada antes de esa respuesta. Migración `20261029230000`, ensayada con
rollback sobre la base del dueño y aplicada a ella el 3-nov; espera E11.

**Contexto.** F-247 abrió el ticket sin cobrar a más platos
(`append_order_items`, `order_items_blocker`) sin dar salida a un plato mal
agregado: `request_item_removal` exige el pedido cobrado, y la única salida
era cobrarlo y pedir la devolución (el insumo a merma y, a consumidor final,
la factura por lo que no se cobró, F-24) o anular la orden entera (F-254,
sonda `ordenes-dinero-stock-2`). La base no sabe si un plato concreto «entró
a la cocina»: la cocina trabaja por orden (`order_kitchen_started`;
`order_items` no tiene estado de cocina) y toda orden de «Nueva orden» nace
«preparando» (F-246).

**Decisión.**
- RPC nueva `remove_unpaid_item(p jsonb)` = `{order_id, item_id, quantity,
  reason_code, note}`, con la contraseña de quien autoriza (de hace menos de 5
  minutos; el cuadro deja escribirla en el equipo de la caja), en una orden
  sin cobrar ni cancelar que admite cambios con la regla de «Agregar platos»
  (`order_items_blocker`), de una línea `normal`, de 1 a `quantity` unidades y
  dejando al menos un plato. Dos motivos, y solo esos:
  - **«Error al registrar el pedido»** (`entry_error`): nadie lo preparó; los
    ingredientes vuelven al inventario sin merma. Como la base no sabe qué
    plato ya tomó la cocina, eso lo afirma quien autoriza: con la cocina
    empezada (siempre, en una orden de «Nueva orden») solo el dueño, la regla
    de D61 para la orden entera («solo ahí regresa a stock porque el admin
    especifica que no se cocinó»). En una orden que la cocina no empezó
    («nueva»), basta quien anula.
  - **«Salió otro plato»** (`wrong_dish`, el código y el texto de «Corregir un
    plato»): ya se preparó y el cliente no se lo queda porque quiere el que
    pidió. Sale de la cuenta y lo usado queda como merma. Lo autoriza el
    dueño o quien tiene «Anular, corregir y dar cortesías» (`orders.adjust`),
    como anular una orden sin cobrar (R35). Solo con la cocina empezada: en
    una orden «nueva» no salió nada (la base pide el error de registro).
  - Si el cliente se queda el plato que salió, no se hace nada: se cobra. El
    que sí quiere se agrega antes con «Agregar platos» (va a la cocina; una
    mesa servida vuelve a «Preparando»); por eso la base no deja la orden sin
    platos: pide agregar primero el correcto o, si ya no va nada, cancelarla.
- Reutiliza `order_remove_item` (v4) pasándole lo pedido como
  `refund_requests%rowtype` sin guardarlo (`id` nulo): el insumo vuelve (o
  queda como merma, con «Salió otro plato» y la cocina empezada), la línea
  baja o queda «quitada» a 0, bajan `subtotal`, `service_charge` (su parte,
  `order_service_share`) y `total`, y quedan el ajuste `removal` y el evento
  «ajuste» («Quitado N× plato (sin cobrar)», con el motivo). Sin dinero no hay
  solicitud, ni devolución, ni caja, ni factura. Bitácora
  `orders.item_removed_unpaid` con el motivo, si hubo merma y el total antes y
  después: el dueño la ve en Gerencia → Bitácora (área Órdenes); la merma, en
  los movimientos de Inventario; el ajuste, en la tarjeta de la orden.
- **El ajuste guarda `amount` y `service_share` en 0** (y
  `refund_request_id` nulo): esas columnas son lo devuelto. Con lo que bajó
  el total (lo que proponía el diseño del frente), Finanzas → Pérdidas lo
  sumaba como dinero devuelto (5,75 de un plato que nunca se cobró, en el
  ensayo) y `acct_order_target` lo restaba de lo devuelto de verdad. Lo que
  bajó el total queda en el evento y en la bitácora.
- «Salió otro plato» entra también en «Quitar un plato» de una orden cobrada
  (la tabla de motivos es una sola): la caja lo pide y lo aprueba quien tiene
  «Revertir cobros y devolver dinero» y «Anular, corregir y dar cortesías»
  (es falla del local: R1 no lo rechaza); el dinero vuelve en dos pasos y lo
  usado queda como merma, como con los demás motivos del local.
- La tarjeta lo ofrece en «Más» → «Quitar un plato sin cobrar» con la misma
  regla que «Agregar platos» (`order_accepts_items`: el dueño o quien registra
  pedidos en esa sucursal) y más de una unidad; el cuadro pide el plato,
  cuántos, el motivo (solo esos dos), con su aviso, y el correo y la
  contraseña de quien autoriza. La base vuelve a validar todo.
- El cuadro es su propia confirmación, como el de «Cancelar pedido»
  (`OrderAdjustDialog`): se abre desde «Más» y pide el motivo de la lista y
  la contraseña de quien autoriza, algo más fuerte que el `useConfirm` que
  `tests/unit/confirmaciones.test.ts` exige a lo que «quita» por un servicio.
  Por eso `RemoveUnpaidItemDialog` entra en su lista `DESTRUCTIVE_ALLOWED`,
  con esta decisión citada; no se le agrega una segunda pregunta.

**Descartado.**
- La versión del 29-oct (solo el error de registro, sin merma y solo el
  dueño): no daba salida al plato que ya salió y el cliente no quiere, que el
  dueño pidió dejar como merma.
- Que el personal sin el dueño afirme que un plato no se preparó, con la
  cocina empezada: el insumo volvería al inventario sin que nadie responda por
  ello, y se podría quitar plato por plato lo que D61 reserva al dueño para la
  orden entera. Es una línea de la función si el dueño lo quiere.
- Una marca «entró a la cocina» por plato: la cocina trabaja por orden; sería
  otro cambio de la pantalla de cocina y de las suites de estados.
- Un «Cambiar plato» que agregue y quite en un paso: «Agregar platos» y este
  cuadro ya existen, y cada uno deja su rastro y pide su permiso.
- Pasar por `request_item_removal` y `decide_refund`: no hay dinero que
  devolver (una solicitud en 0 no pasa `refund_requests_amount_check`) y las
  solicitudes falsas contarían en las alertas de caja.
- Copiar el cuerpo de `order_remove_item` en la RPC nueva: la regla de la
  línea, el servicio, el total y el ajuste viviría dos veces (C2).
- Otros motivos sin cobrar («El cliente lo pidió» antes de cocinar): el dueño
  describió esos dos casos.

**Consecuencia.**
- Un plato mal registrado sale de la cuenta antes de cobrar, sin merma ni
  factura equivocada; el que salió y el cliente no quiere sale como merma,
  con su rastro. En Finanzas → Pérdidas («Platos quitados» y los errores por
  turno) y en Marketing (`mkt_dish_quality`) cuenta como plato quitado, con 0
  devuelto. F-261 (el servicio redondeado por tanda) sigue igual: la parte
  del servicio se reparte en proporción, como en P6a.
- Lo que cuesta la merma de un plato quitado no suma en el costo de «Platos
  quitados» de Pérdidas: `order_remove_item` guarda `cost` 0 en el ajuste
  desde P6a, también en lo cobrado; la merma está en los movimientos de
  Inventario y en la bitácora. Queda como pendiente aparte (no cambia aquí:
  tocaría lo cobrado y las cifras de Pérdidas).
- `order_remove_item` documenta que lo pedido puede venir sin guardar.
- Pruebas: `verificar-registrada-por-error.sql` §5 (quién, con cada motivo y
  la cocina empezada o no; la forma; el error de registro sin merma; «Salió
  otro plato» con merma; lo último, lo cobrado, la contraseña vieja y la regla
  de «Agregar platos») y §7 (cobrada, «Salió otro plato» en dos pasos); sin la
  migración fallan, y detectan los once mutantes de D62 del ensayo (el ajuste
  con dinero, el personal que quita sin merma, sin la regla de agregar, sin
  contraseña, sin el mínimo, sin el permiso de anular, «Salió otro plato» sin
  la cocina, sin el motivo en la tabla, la bitácora sin la merma, solo el
  error de registro y cualquier motivo).
- **Cómo se revierte:** una migración nueva con `drop function
  public.remove_unpaid_item(jsonb)`, `order_remove_item` v3 y `delete from
  order_action_reasons where action = 'removal' and code = 'wrong_dish'`;
  quitar su fila de `funciones-publicas.json`, de la matriz §4b y de
  `lib/database.types.ts`, el motivo de `lib/order-reasons-pure.ts` y el
  botón. No cambia datos.

## D63 · El contacto y las alergias de un pedido se retiran al plazo aunque nadie lo haya cerrado

**Estado.** Tomada el 29-oct-2026 en el lote 1 del plan de arreglos (frente
«La conservación de los datos personales»): el dueño no respondió la
pregunta 5 del PDF del 29-oct y se toma la opción recomendada (privacidad por
defecto), reversible; el 30-oct confirmó esa opción («el contacto y las
alergias se retiran al plazo aunque nadie cierre el pedido»). Migración
`20261029240000`; espera la corrida completa sobre una base nueva (E11).

**Contexto.** La conservación (`run_scheduled_retention` v14, paso a) solo
retiraba el contacto de los pedidos «entregado» o «cancelada», y su paso 0
solo cancela los abandonados que no se cobraron (revisión de P4: uno cobrado
y cancelado quedaba sin devolución). Desde F-246 toda orden del panel nace
«Preparando», así que basta que nadie marque «Entregado» para que un pedido
cobrado guarde para siempre su teléfono, su dirección y sus alergias, un
dato de salud (F-273; sonda `ordenes-permisos-datos-5`: dos pedidos cobrados
de hace 100 días, uno «Preparando» y uno «Lista para retirar», conservaron
todo). Contra la invariante 15 de `docs/03` y R29 de `docs/30`. Además
(F-248, F-272), las alergias de una línea solo se borraban con el disparador
del permiso (`trg_orders_clear_line_allergens`), que no corre si el pedido
nunca tuvo la fecha del permiso.

**Decisión.**
- A `contact_retention_days` (90 por omisión) desde que se hizo el pedido,
  **esté cerrado o no**, se retiran el teléfono, la dirección, la
  referencia, las notas, las alergias y su permiso, el comprobante, las
  alergias y las notas de las líneas, los motivos escritos a mano y el
  texto libre de la bitácora; el nombre pasa a «Cliente» salvo factura.
  Quedan los montos, las fechas, el estado y el cobro: el pedido sigue
  abierto para que una persona lo marque «Entregado» o lo cancele (ningún
  guarda ni RPC mira `anonymized_at` para eso; «Agregar platos» ya no se
  ofrece, F-247).
- La regla vive en una sola función interna, `anonymize_expired_contact`
  (el bloque a–c de la v14 movido); `run_scheduled_retention` v15 la llama.
- **Las alergias de las líneas** se vacían en ese mismo paso, también las de
  una línea cuyo pedido no tiene la fecha del permiso (las cuentas que
  dejaron F-248 y F-272): al plazo se van aunque el disparador no corra.
- **La cuenta de una reserva abierta** cuenta el plazo también desde su
  fecha (`order_sale_at`, como el paso 0 y la reserva en el paso c-bis): se
  reserva hasta con 90 días, la fecha se puede mover y, con un plazo de 30
  días, una cuenta pedida con anticipación perdería su contacto y sus
  alergias antes de la cena si contara solo desde que se pidió. Un pedido
  cerrado cuenta, como siempre, desde que se hizo.
- **Lo que la regla de los abandonados todavía anula sola espera esa
  anulación:** un pedido nuevo sin cobrar ni comprobante (fuera de una
  reserva), que anula `cancel_expired_unpaid`, y uno en la cocina sin cobrar
  ni anticipo, que anula el paso 0 de la corrida mensual. Esas dos
  anulaciones no tocan lo anonimizado (`anonymized_at is null`): si la
  conservación se adelantara, el pedido quedaría abierto para siempre con su
  stock. Se anula (con su stock de vuelta) y al día siguiente, ya
  cancelado, pierde el contacto; la corrida mensual lo hace en la misma
  corrida, porque su paso 0 va antes. En la práctica llega al plazo solo si
  esas anulaciones no corrieron (por ejemplo, «Pedidos sin pagar vencidos»
  pausada: la mensual anula 25 por vez). Lo abierto que solo una persona
  cierra (cobrado, nuevo con comprobante por verificar, cuenta de una
  reserva, en la cocina con anticipo) sí pierde el contacto al plazo.
- Cada madrugada la tarea diaria de D64 deja un aviso por negocio con
  cuántos pedidos cobrados de días pasados (en Quito; la reserva, desde su
  fecha) nadie marcó «Entregado», para cerrarlos antes del plazo.

**Descartado.**
- Cerrarlos solos como «Entregado»: inventa un hecho operativo (nadie sabe
  si se sirvió) y dispara lo que cuelga de la entrega (el despacho, los
  ajustes, la factura de la reserva).
- Solo avisar: el dato de salud seguiría sin plazo si nadie hace caso.
- Cancelarlos: es lo que la revisión de P4 y D45 quitaron (cobrado y
  cancelado sin devolución).
- Contar el plazo desde la fecha de la reserva también para las cerradas:
  cambiaría sin necesidad lo que ya hacía la conservación con ellas.
- Retirar también el contacto de lo que la regla de los abandonados anula
  sola (lo que proponía el plan): quedaría abierto para siempre, con su
  stock, porque esa anulación no toca lo anonimizado. Cambiar esa anulación
  para que alcance lo anonimizado tampoco: un pedido nuevo que perdió su
  comprobante con el contacto se anularía con el motivo «el comprobante no
  llegó», que no es cierto.
- Que la tarea diaria no toque ningún pedido abierto sin cobrar: un pedido
  nuevo con el comprobante por verificar o una cuenta con anticipo no se
  anulan solos, y su contacto (y la captura bancaria) se quedarían hasta la
  corrida mensual.

**Consecuencia.**
- Un pedido cobrado y abierto pierde, pasado el plazo, su contacto y sus
  alergias: la cocina ya no las ve. Para eso está el aviso de cada mañana.
- La regla de quién espera repite lo que eligen `cancel_expired_unpaid` y
  el paso 0: si una de las dos cambia, cambia ésta (la unitaria
  `conservacion-diaria.test.ts` falla si sus filtros cambian).
- Datos personales cuenta «pedidos con contacto por retirar» con la fecha de
  venta de la regla (`expiredContactOr` en `lib/retention-pure.ts`): lo que
  retira «Aplicar ahora», que antes anula los abandonados; no descuenta los
  pocos que esa anulación deje para otra tanda. Sus textos dicen «desde que
  se hizo el pedido, esté cerrado o no».
- Pruebas: `verificar-pedidos-vencidos.sql` §7 y §8 (sin la migración fallan;
  §8 también prueba que lo que espera se anula en la corrida mensual y pierde
  ahí su contacto) y `conservacion-diaria.test.ts` (la v15 es la v14 con la
  llamada, y nada más). Ninguna prueba existente cambió por D63.
- Los textos del permiso de salud de la web («Se elimina {days} días después
  de cerrarlo») y los términos no cambian aquí: los decide el dueño con su
  abogado (E6b-Web, F-338). Con D63 el dato se borra a los N días del
  pedido, antes o igual que lo que hoy prometen.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v14 de
  `run_scheduled_retention` (`20261027590000`) y quite
  `anonymize_expired_contact`; no cambia datos.

## D64 · El contacto vence a lo sumo un día después del plazo; la cédula de «Cobrar» reusa la factura mientras se conserva por ley, y la cuenta del cliente

**Estado.** Tomada el 29-oct-2026 en el lote 1 del plan de arreglos. La
tarea diaria, con la opción recomendada de la pregunta 8 del PDF del 29-oct.
La cédula, con la respuesta del dueño a esa pregunta (30-oct, 08:50), que
cambia la opción recomendada («limitarla a 90 días exactos»): buscar en todas
las sucursales del negocio «es lo que se debe hacer»; al poner la cédula
deben salir el nombre, el correo y lo demás «de todo lo que esté guardado» y
también de «los usuarios que se crean su cuenta», «para solo poner cédula y
ya»; los 90 días son del contacto de cada pedido, otra cosa. Reversible.
Migración `20261029240000`; espera la corrida completa sobre una base nueva
(E11).

**Contexto.** El contacto vencido solo lo retiraba la tarea mensual
`retention-monthly` (`0 8 1 * *`): en la práctica entre 90 y unos 121 días
después del pedido (F-274). En la base local del dueño, el 29-oct, había 94
pedidos de más de 90 días sin anonimizar: la última corrida registrada en
`retention_runs` es del 23-oct y la próxima mensual sería el 1 de
noviembre. La cédula de «Cobrar» (`billing_buyer_lookup`, F-245) descartaba
lo anonimizado: reusaba la factura hasta que la conservación retiraba el
contacto del pedido (entre 90 y unos 121 días), aunque la conservación deja
el nombre, el correo y la dirección de una factura los 7 años de la
obligación tributaria (el paso c los conserva y el paso d los borra), y no
miraba las cuentas de los clientes, que la web ya usa para llenar sus
facturas (`profiles.cedula`, `use-checkout-form.ts`).

**Decisión.**
- Una tarea legal diaria, `contact-retention-daily` (`15 8 * * *`, 03:15 de
  Quito; no se pausa), corre `contact_retention_daily()`: lee el plazo,
  deja el aviso de D63 y retira el contacto vencido con
  `anonymize_expired_contact`, **la misma función** que usa la corrida
  mensual. `retention-monthly` y «Aplicar ahora» siguen igual (facturación,
  RRHH, reservas, topes y fotos de RRHH, además del contacto).
- `billing_buyer_lookup` v2: la última venta cobrada con factura de esa
  identificación exacta, de cualquier sucursal del negocio, **mientras la
  facturación se conserva** (`billing_retention_years`, 7 años), aunque la
  conservación ya le haya retirado el contacto; no la de más de ese plazo
  aunque el paso d todavía no la haya borrado (la promesa no depende de que
  corra la tarea). Si esa identificación no facturó aquí, **la cuenta de
  cliente** que la tiene: su nombre y su correo, sin dirección (la cuenta no
  la guarda); nunca una cuenta del personal ni una sin nombre, y la factura
  gana a la cuenta. Lo demás igual: solo quien cobra, la identificación
  exacta y válida, el tope de 60 en 10 minutos y la bitácora enmascarada,
  que ahora dice de dónde salieron los datos (`invoice` o `account`, y la
  cuenta como destino). Un índice parcial sobre `profiles.cedula` sirve la
  búsqueda.

**Descartado.**
- Pasar `retention-monthly` a diaria: toca seis bloques de
  `verificar-automatizaciones.sql`, `get_retention_status`, los textos en
  siete idiomas y la documentación, por lo mismo.
- Una tarea diaria que llame a toda `run_scheduled_retention`: serían dos
  tareas iguales con dos filas en `retention_runs` por día.
- Copiar el bloque del contacto en la tarea nueva: dos reglas que se
  separarían (C2).
- Limitar la cédula a los 90 días del contacto (la opción del plan): el
  dueño la descartó el 30-oct; la factura no es contacto.
- Buscar también en `electronic_invoices`: copia los mismos datos del pedido
  e incluye las facturas del ambiente de pruebas (la nota de la v1).

**Consecuencia.**
- El contacto vence a lo sumo un día después del plazo; la primera corrida
  después de aplicar la migración retira lo que ya venció (en la base del
  dueño, esos 94 pedidos: lo esperado, no una pérdida).
- Configuración → Automatizaciones muestra 21 tareas; las legales son diez.
- La caja ve el nombre, el correo y la dirección de la última factura de esa
  cédula hasta 7 años, y el nombre y el correo de la cuenta de un cliente
  registrado aunque nunca haya facturado aquí. «Eliminar mi cuenta» borra
  los datos de factura de sus pedidos y la cuenta: desde ahí no sale nada.
  El aviso de «Cobrar» dice «Datos guardados de esta cédula o RUC (su
  última factura o su cuenta): revísalos.».
- Con varios negocios por sesión (H37/H38), la rama de la cuenta pedirá el
  vínculo de la cuenta con el negocio: las cuentas son de la plataforma, que
  hoy tiene un solo negocio.
- La finalidad (si reusar la factura es la misma finalidad tributaria) sigue
  para el abogado con la política v2 (TC-11 de `docs/48`); la sucursal y el
  plazo ya los decidió el dueño.
- Pruebas existentes que cambian por D64 (con su comentario):
  `verificar-automatizaciones.sql` §3 (la lista de legales),
  `verificar-esquema.mjs` (`LEGAL_JOBS` y «las 21 tareas»), la e2e
  `automatizaciones.spec.ts` (21 filas y 10 legales) y
  `verificar-datos-por-cedula.sql` §3 (la venta ya anonimizada ahora se
  encuentra). Nuevas: `verificar-pedidos-vencidos.sql` §8 y
  `verificar-datos-por-cedula.sql` §5 (sin la migración fallan) y
  `conservacion-diaria.test.ts`. El `ci:local` y la CI corren la tarea una
  vez como `postgres`.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v14 de
  `run_scheduled_retention`, la v1 de `billing_buyer_lookup`
  (`20261028019000`) y la v11 de `automation_catalog` (`20261027580000`),
  haga `cron.unschedule` de `contact-retention-daily` y borre sus dos
  funciones (el índice de la cédula puede quedar); no cambia datos.

## D65 · La enfermedad se registra repartida por omisión y los 3 primeros días se pagan al 100 % (provisional)

**Estado.** Tomada el 30-oct-2026 en el frente «La nómina como dice la ley»
(F-293), con la respuesta del dueño del 29-oct: «para lo de la nómina en sí,
todo como diga la ley». Migración `20261029250000`; espera la corrida
completa sobre una base nueva (E11).

**4-nov-2026 (D114): el reparto queda confirmado; el 100 % sigue
provisional.** Las dos investigaciones independientes del 4-nov leen igual
el reparto: el 50 % de los tres primeros días a cargo del empleador en la
LSS art. 106 (copia del IESS, reforma al 26-jun-2025) y el subsidio del IESS
desde el cuarto día (Res. C.S. 318, art. 16). Ojo: el IESS publica la C.S.
318 rotulada «texto histórico ilustrativo para investigación jurídica»; la
regla de los tres días se sostiene en la LSS art. 106, y el reglamento de
subsidios vigente se le pide al contador. Sobre el 50 % o el 100 % no
coinciden (una da confianza baja; la otra leyó el Oficio 10097 de la
Procuraduría en pge.gob.ec, págs. 37-47, y le da media porque obliga al
sector público): sigue la pregunta 20 y `sick_employer_pct` sigue en 100,
provisional. D114 añadió el aviso del tiempo de espera del IESS (LSS art.
107).

**Contexto.**
- La LSS, art. 106 (compilación al 21-ago-2018; el mismo texto en la Res.
  IESS-DG-2022-0038-RA), pone a cargo del empleador «el cincuenta por ciento
  (50%) del sueldo o salario … durante los tres (3) primeros días de
  enfermedad no profesional», y el reglamento de subsidios del IESS (Res.
  C.S. 318, art. 16) paga «a partir del cuarto día».
- El Código del Trabajo da el 50 % del art. 42 num. 19 solo a quien **no**
  tiene derecho al IESS, y su art. 54 dice que el trabajador «no perderá la
  remuneración» por una falta por enfermedad comprobada. La Procuraduría
  (Oficio 10097, 2025; leído solo en la nota del bufete NMS Law del
  17-feb-2025, no en pge.gob.ec) concluyó 100 %. La Constitución (art. 326
  num. 3) manda, en caso de duda, la lectura más favorable al trabajador.
- El formulario de novedades ponía «Paga el empleador» primero para la
  enfermedad, y `save_employee_leave` toma el primero de `leave_payers` si no
  se elige: 10 días de enfermedad entraban como 30 días pagados (482,00 con
  el SBU) en vez de 23 (369,53). El reparto solo salía con «Paga el IESS»,
  cuya etiqueta no lo decía (sonda `nomina-1` de la revisión del 29-oct).

**Decisión.**
- `leave_payers()` lista primero `iess` para la enfermedad: la omisión del
  formulario y de `save_employee_leave` es el reparto (los primeros
  `sick_employer_days` el empleador, desde el siguiente el IESS).
- `employee_schedule_overview` manda `sick_employer_days` y
  `sick_employer_pct`, y la opción del formulario lo dice con los días
  vigentes: «Los primeros 3 días el empleador; desde el día 4, el IESS»
  (`admin.hr.schedule.sick_split`).
- `sick_employer_pct` sigue en 100 y provisional hasta leer el oficio de la
  Procuraduría en su sitio o tener el criterio del contador o del abogado.
  Si se decide 50 %, basta una versión nueva del parámetro por la consola
  (G07), sin código: `save_employee_leave` ya guarda esos días como «mixto»
  con la parte del empleador cuando el parámetro es menor que 100.

**Descartado.**
- Pasar hoy a 50 %: la LSS lo dice, pero el criterio oficial más reciente
  (Procuraduría, 2025) y la Constitución van al 100 %, y el sistema ya pagaba
  100.
- Cambiar solo la etiqueta: el formulario seguía trayendo «Paga el
  empleador» y pagaba los 10 días.
- Una versión nueva del parámetro solo para corregir la cita: sería otro
  aviso que RRHH y contabilidad deben confirmar, con el mismo valor.

**Consecuencia.**
- Una enfermedad de 10 días entra como 23 días pagados (369,53 con el SBU)
  salvo que RRHH elija «Paga el empleador» a sabiendas (para pagar todos los
  días). Las novedades ya guardadas no cambian.
- Ninguna prueba existente cambió. `verificar-nomina-revision.sql` §3 falla
  sin la migración (`leave_payers` trae el empleador primero) y con el
  mutante que quita los días de `employee_schedule_overview`;
  `nomina-como-dice-la-ley.test.ts` cuida que cada función sea la anterior
  con su cambio, y nada más.
- Sigue abierta para el contador la pregunta del verificador: si el décimo
  cuarto y la provisión de vacaciones bajan con los días que paga el IESS
  (no se tocó `payroll_calculate_slip`).
- **Cómo se revierte:** una migración nueva que vuelva a crear la v1 de
  `leave_payers` y de `employee_schedule_overview` (`20261013050000`), y
  quitar la clave `sick_split`; no cambia datos.

## D66 · Las suspensiones de jornada por decreto se pagan como descanso obligatorio y no mueven los plazos

**Estado.** Tomada el 30-oct-2026 en el frente «La nómina como dice la ley»
(F-294). Migración `20261029250000`; espera E11. Provisional: la confirman
el contador y el criterio del Ministerio del Trabajo para el 20-nov-2026.

**4-nov-2026 (D114): la lista tiene cuatro días; el pago sigue
provisional.** Las dos investigaciones del 4-nov encontraron un cuarto
decreto, el D.E. 354 (dado el 4-abr-2026; RO 3.er Supl. 258, 6-abr-2026),
que suspende «el día jueves 30 de abril de 2026» sin recuperación: la
migración `20261104100000` lo suma a la versión 2026 (2-ene, 30-abr,
26-jun y 20-nov). Una de ellas leyó el D.E. 507 en su copia firmada y ubicó
los D.E. 249, 431 y 507 en los índices del Registro Oficial. Cómo se paga lo
trabajado esos días no lo dice ningún decreto; para el 20-nov el MDT no se
pronunció al 4-nov-2026 y las dos le dan confianza baja o media: el 100 % y
los plazos que no se mueven siguen provisionales (pregunta 21; sección H de
`preguntas.md`).

**Contexto.**
- La Disposición General Quinta de la reforma al Código del Trabajo de 2016
  (RO Supl. 906, 20-dic-2016) permite al Presidente suspender la jornada
  «tanto para el sector público como para el privado, en días que no son de
  descanso obligatorio».
- En 2026 la suspendieron el D.E. 249 (2-ene), el D.E. 431 (26-jun) y el
  D.E. 507 (20-nov), sin recuperación. El texto del D.E. 431 se leyó en su
  PDF; el de los D.E. 249 y 507, no (boletín de la UTPL, Gobernación de Loja
  y prensa). Ninguno dice cómo se paga lo trabajado.
- El Ministerio del Trabajo (comunicado del 1-jul-2026, sobre el 26-jun)
  mandó pagar lo trabajado «como trabajo realizado en un día de descanso
  obligatorio», con el recargo del 100 % del CT art. 55 num. 4. Para el
  20-nov no se pronunció al 29-oct. Ninguna norma leída traslada un
  vencimiento del SRI o del IESS por una suspensión.
- El sistema no conocía esas fechas: el 20-nov eran 8 horas ordinarias. Y
  meterlas en `holidays` movería los plazos, porque `is_holiday` también
  decide los días hábiles del calendario de obligaciones (G14a).

**Decisión.**
- Una clave legal propia, `work_suspension_days` (`dates`, nacional, una
  versión por año, cargada por la consola). La de 2026 nace aprobada y
  **provisional** (2-ene, 26-jun y 20-nov), con su base legal, el PDF del
  D.E. 431 como enlace, el extracto y el aviso a RRHH y contabilidad de cada
  negocio.
- `is_non_working_day` (interna): un feriado (`is_holiday`) o una jornada
  suspendida. La usan solo `classify_work_hours` y `employee_hours_detail`:
  lo trabajado ese día lleva el recargo del 100 %, el mismo de un feriado.
- `is_holiday` e `is_business_day` no cambian: ningún plazo se mueve.
- La nómina guarda la versión usada (`work_suspension_days@EC`), su huella
  la incluye (si se aprueba otra, pide recalcular) y la pide en sus avisos
  legales. La clave no entra en `payroll_param_keys`: sin versión no hay
  suspensiones y la nómina no se bloquea.

**Descartado.**
- Poner las fechas en `holidays`: movería los plazos de G14a sin una norma
  que lo mande.
- Una lista obligatoria por año: bloquearía la nómina de enero sin una
  lista vacía cargada.
- Escribir las fechas en una función: cada decreto nuevo pediría una
  migración.

**Consecuencia.**
- 8 horas el 20-nov-2026 son 8 extraordinarias (32,13 con el SBU). Los 11
  feriados, la fundación de Quito y los plazos siguen igual.
- RRHH y contabilidad ven un aviso legal más que confirmar antes de aprobar
  una nómina de 2026 (en producción, además del de la tabla del IR).
- Ninguna prueba existente cambió (el fixture de 2027 de
  `verificar-rrhh.sql` sigue igual). `verificar-nomina-revision.sql` §4
  falla sin la migración y con cuatro mutantes (la clasificación o el
  detalle con `is_holiday`, la nómina que no guarda la versión, los avisos
  sin la clave).
- Si el Ministerio del Trabajo decide algo distinto para el 20-nov (por
  ejemplo, compensar con otro descanso, como la Disposición General
  Tercera), se decide de nuevo; si el SRI publica un traslado, basta agregar
  la fecha a `holidays` por la consola.
- **Cómo se revierte:** una migración que reponga `classify_work_hours` y
  `employee_hours_detail` (`20261013050000`) y `payroll_pending_notices`,
  `payroll_inputs_fingerprint` y `calculate_payroll` (`20261013060000`) en su
  versión anterior y cierre la versión del parámetro; los datos no cambian.

## D67 · El salario digno cuenta las utilidades del ejercicio anterior pagadas en el año y se paga hasta el 31 de marzo

**Estado.** Tomada el 30-oct-2026 en el frente «La nómina como dice la ley»
(F-296). Migraciones `20261029255000` (el cálculo y el plazo) y
`20261029258000` (la obligación del calendario); espera E11.

**4-nov-2026: confirmada.** Las dos investigaciones independientes del
4-nov leyeron entero el Acuerdo MDT-2026-087 (trabajo.gob.ec) y leen lo
mismo que esta decisión, con confianza alta: el ingreso suma las utilidades
«del ejercicio fiscal 2024 y pagadas en el año 2025» (art. 5 e) y la
compensación se paga hasta el 31-mar-2026 (art. 7). Sigue abierta, para el
contador, la base del tope: el art. 7 dice «hasta el 100% del valor de las
utilidades» con la definición del art. 6 (formularios 101 y 102) y el
sistema usa lo que queda después del 15 % (pregunta 5b de
`parametros-2026.md`).

**Contexto.**
- El Acuerdo MDT-2026-087 (leído entero) dice en su art. 5 e) que en el
  ingreso del año cuenta «La participación de utilidades a personas
  trabajadoras o extrabajadoras del ejercicio fiscal 2024 y pagadas en el
  año 2025», y en su art. 7 que la compensación «deberá pagarse … hasta el 31
  de marzo de 2026».
- `profit_sharing_compute` sumaba las utilidades de la misma corrida (las
  del ejercicio que se liquida) y solo existía el plazo de las utilidades
  (15 de abril).

**Decisión.**
- El ingreso de cada persona suma las utilidades (`share_total`) de la
  corrida del ejercicio anterior del mismo RUC con estado pagado y fecha de
  pago dentro del año: la misma regla «pagado en el año» que ya usa el RDEP
  (`rdep_dataset`). `sd_components` guarda cuánto (`profit_share`) y de qué
  ejercicio (`profit_share_year`).
- Si hay compensación, la corrida avisa cuando no consta ese pago (el
  ingreso las omite y la compensación sale mayor) y avisa el plazo. Sin
  compensación no avisa: contar esas utilidades solo subiría el ingreso.
- Parámetro `dignified_wage_payment_deadline` = «03-31» (desde 2016, como
  las demás fechas de G13), aprobado y **provisional** porque lo fija el
  acuerdo de cada año, con su aviso a RRHH y contabilidad. Entra en
  `profit_sharing_param_keys`, en la huella y en `params` de la corrida. La
  huella también mira las corridas del ejercicio anterior del RUC: pagarlas
  después de calcular deja la corrida «vieja».
- El calendario de obligaciones (G14a) suma `dignified_wage_payment`: anual,
  del empleador, con comprobante opcional, con la fecha del parámetro y sin
  traslado, y solo para el RUC que llevó contabilidad en el ejercicio y tuvo
  personal (la regla del pago de las utilidades; el art. 2 del acuerdo solo
  obliga a quien lleva contabilidad). Su nombre en el correo de
  recordatorio va en la Edge Function `compliance-reminders` (`text.ts`),
  igual al del panel.

**Descartado.**
- Un valor a mano para las utilidades pagadas fuera del sistema: es una
  columna y una pantalla nuevas; hoy se avisa, y va a E6b si el contador lo
  pide.
- Usar la fecha de las utilidades (15 de abril) para la compensación: llega
  tarde.

**Consecuencia.**
- La compensación sube cuando no hay una corrida anterior pagada en el
  sistema (con el aviso). La primera corrida real (2026) no tendrá la de 2025.
- Cambiaron las cifras esperadas de `verificar-rrhh.sql` §6 (el salario
  digno de prueba de 650): A pasa de 0 a 570,20, B de 240,29 a 526,00 y C de
  0 a 142,55, con el cálculo en el comentario de la prueba, que cita esta
  decisión. `verificar-nomina-revision.sql` §6 falla sin la migración (420,20
  en vez de 270,20) y con cinco mutantes (sin la fecha de pago, sin el
  estado, la huella sin las corridas anteriores, sin el plazo, la misma
  corrida); §6b, sin `20261029258000` y con tres mutantes (sin la clase en el
  calendario, sin la regla de la contabilidad, con la fecha de las
  utilidades).
- `declaraciones.test.ts` leía el catálogo de obligaciones solo de la
  migración de G14a; desde esta decisión lo lee también de
  `20261029258000`, y lo dice en su comentario.
- El calendario de cada RUC con contabilidad y personal muestra una
  obligación más cada año (el 31 de marzo, antes de las utilidades), en la
  próxima sincronización.
- Una corrida abierta de 2026 calculada antes de la migración pide
  recalcular (su huella cambia).
- **Cómo se revierte:** una migración que reponga `profit_sharing_compute`,
  `profit_sharing_param_keys` y `profit_sharing_inputs_fingerprint`
  (`20261013070000`) y `compliance_dates` y `compliance_sync`
  (`20261013080000`) y cierre la versión del parámetro. Con eso, la próxima
  sincronización retira las obligaciones `dignified_wage_payment`
  pendientes (`compliance_retire`: se borran, o quedan «no aplica» si tienen
  comprobante); las hechas se conservan, y por eso la clase se queda en el
  catálogo.

## D68 · Las provisiones de la nómina se liquidan contra su pasivo

**Estado.** Tomada el 30-oct-2026 en el lote 1 de arreglos («Contabilidad
según la norma»), con la decisión del dueño del 29-oct, 22:15: «para lo de la
nómina en sí, todo como diga la ley». Migración `20261029270000`; espera la
corrida completa sobre una base nueva (E11). Es la opción recomendada de las
preguntas 18 y 19 del PDF (`preguntas.md`): el contador puede pedir otra
cosa y se revierte con una migración nueva, sin tocar datos.

**Contexto.** NIC 19 §11-16: el costo de las ausencias remuneradas
acumulativas (las vacaciones) y de los beneficios a corto plazo se reconoce
cuando el empleado presta el servicio que genera el derecho; el pago después
cancela el pasivo. El sistema provisionaba cada mes lo ganado / 24 (5.2.07
contra 2.1.11) y, al gozar las vacaciones, esos días se pagaban otra vez
como sueldo (5.2.01): el costo entraba dos veces en los libros y en Finanzas
(`employer_cost` incluye la provisión), y 2.1.11 crecía sin tope (241,38 al
año en la sonda `contabilidad-4`; F-279). Y el mes en que se paga un décimo
acumulado, `acct_payroll_target` debitaba 2.1.09 / 2.1.10 por «lo pagado − el
décimo del mes» y no por lo provisionado: quedaban 0,02-0,04 por persona y
año o, si el SBU subía dentro del periodo del D14 (470 → 482), 4,96 al debe
que nunca llegaban a 5.2.05 ni al costo del empleador (F-278). La regla del
gasto del mes de los décimos ya vivía en una sola función
(`payroll_slip_month_costs`, D54), pero calculaba de nuevo lo que G12
decide.

**Decisión.**
- **G12 decide el gasto del mes y lo escribe en el rol** (CLAUDE.md, «sin
  duplicar reglas de negocio»); las funciones contables solo lo leen.
  `payroll_calculate_slip` v2:
  - `vacation_taken` (lado del empleador): de los días pagados del mes, los
    de vacaciones que paga el empleador, valorados como los paga G12 hoy
    (sueldo × días / 30; F-200 sigue abierta). Salen de la provisión 2.1.11 y
    no son gasto otra vez.
  - El mes del pago de un décimo acumulado (y el de quien pasó a mensual con
    meses provisionados), `d13_settlement` / `d14_settlement` = lo pagado −
    lo provisionado en el periodo (el décimo de este mes, los centavos del
    redondeo o el alza del SBU; puede ser negativo): es el gasto del mes.
  - `employer_cost` = lo ganado − lo gozado + el gasto del mes de los décimos
    + los fondos de reserva + lo patronal: el gasto del mes.
- `payroll_slip_month_costs` v2 suma las líneas del rol (`d13` = en el rol +
  provisión + liquidación; igual el D14; los fondos; las vacaciones gozadas,
  cifra nueva) y ya no recalcula.
- `acct_payroll_target` v3: Sueldos por lo ganado − lo gozado, y 2.1.11 por
  lo gozado − la provisión del mes (una línea neta); 2.1.09 y 2.1.10, con la
  fórmula de siempre, bajan el mes del pago exactamente por lo provisionado.
  La guarda compara el costo del empleador con sus piezas.
- `acct_termination_target` v2 (la salida): cada décimo sale de su provisión
  por lo provisionado en los meses que paga la liquidación (el «desde» y el
  «hasta» que `termination_compute` deja en sus líneas) y las vacaciones por
  lo que la persona provisionó desde su ingreso menos lo que gozó; solo lo de
  las nóminas cerradas de su RUC (lo que está en esos libros). La diferencia
  con lo pagado es gasto (5.2.04, 5.2.05, 5.2.07). Lo de antes del sistema,
  lo de otro RUC y lo que RRHH declaró pagado por fuera lo ajusta el
  contador.

**Desviaciones del plan, y por qué.**
- **La liquidación del mes del pago va en conceptos propios
  (`d13_settlement`, `d14_settlement`) y no en `d13_provision` /
  `d14_provision`**, como decía el plan: `mdt_dataset` (el registro del D13 y
  del D14 en el MDT) toma todo rol con `d1x_provision` como «mes
  aprovisionado» y busca quién lo pagó *después*; el rol de noviembre se paga
  a sí mismo, así que el registro se bloqueaba con «tiene décimo aprovisionado
  de este periodo que todavía no se paga» para cada persona que acumula.
  `employee_earnings_months` (la liquidación) y G12 leen esa línea igual.
  Comprobado: con el nombre del plan, `verificar-rrhh.sql` falla en «décimo
  cuarto acumulado de la Sierra en julio» y `verificar-rol-general.sql` §2
  también; con conceptos propios, `verificar-rrhh.sql` pasa sin cambiar
  ninguna aserción.
- **Las vacaciones de una salida no usan las fechas de la línea:** se gozan
  casi siempre en el año siguiente al que se ganaron, así que con la ventana
  del año que paga la liquidación lo gozado restaba de más. En la prueba (15
  días del primer año gozados en febrero del segundo, salida en marzo), la
  ventana del plan acreditaba 180,76 a 2.1.11 al salir; lo hecho debita
  60,20 y deja la provisión de la persona en cero (`verificar-contabilidad.sql`
  §2g; la mutante con la ventana del plan falla).
- **La salida filtra por las nóminas cerradas de su RUC**, como el asiento de
  la nómina: lo de otro RUC está en otros libros. No hay prueba de ese
  filtro (la mutante sin él pasa: ningún caso tiene dos RUC).

**Descartado.**
- Calcular la liquidación en las funciones contables: duplica las ventanas
  de periodo de G12 (el D14 mira hasta un periodo atrás si cambió la región).
- Dejar `employer_cost` con la provisión: Finanzas y la conciliación de
  nómina seguirían contando las vacaciones dos veces.
- Una línea de ingreso «vacaciones» en el rol: Salarios en Línea y el MDT
  leen el sueldo (`salary`), y lo gozado ya va en él.
- Pagar las vacaciones a 1/24 de lo ganado (F-200): lo decide el contador
  (pregunta 1 del informe de nómina); D68 libera 2.1.11 con lo que G12 paga
  hoy.

**Consecuencia.**
- Con todo aprobado, 2.1.09 y 2.1.10 vuelven a cero por persona y periodo, y
  la provisión de vacaciones de quien sale queda en cero (salvo lo de antes
  del sistema). El costo del empleador baja en los meses con vacaciones
  (Finanzas → Resultados, la conciliación de nómina y el CSV lo muestran) y
  sube o baja unos centavos el mes del pago de un acumulado; en el año, el
  gasto de las vacaciones se cuenta una sola vez. En la base del dueño y en
  producción no hay nóminas: nada cambia hoy.
- El rol general (D54) tiene 55 columnas: la liquidación de cada décimo y
  las vacaciones gozadas; el control del costo resta lo gozado.
- Un rol calculado con la v1 en el mes del pago de un acumulado no trae su
  liquidación: el asiento lo rechaza («revisa G12») en vez de armarlo mal.
  No hay ninguno (ni en la base del dueño ni en producción).
- Si la nómina del mes de la salida se cierra **después** de pasar la
  liquidación a los libros, la provisión de ese mes queda en 2.1.09/2.1.10/
  2.1.11: la salida se pasa a los libros con la nómina del mes cerrada
  (`docs/36` §7).
- F-359 (un CHECK ≥ 0 en los montos de la nómina) tiene que dejar fuera
  `d13_settlement` y `d14_settlement`, que pueden ser negativos.
- Pruebas que cambian, citando esta decisión: `verificar-rol-general.sql` §1
  (el costo con sus piezas resta lo gozado), §2 (noviembre 40,13 y 640,94;
  julio 40,15; quien pasó a mensual 40,15 con −0,02), §3 (la gemela, ahora
  la regla de D68) y §4 (`month_costs` con `vacation_taken`);
  `verificar-contabilidad.sql` §2d (la salida de la CI, sin fechas: el D13 es
  gasto y las vacaciones salen de los 20,08 provisionados);
  `rol-general.test.ts` (la v3 es la vigente); `rol-general-csv.test.ts` (55
  columnas, el costo menos lo gozado, el rol de noviembre de la v2) y
  `rrhh.spec.ts` (55 columnas). Nuevas: `verificar-contabilidad.sql` §2f (15
  días de vacaciones: 440,13 y el asiento 661,05) y §2g (un año y medio de
  dos personas: los pagos, el alza del SBU y una salida dejan las tres
  provisiones en cero), `verificar-rol-general.sql` (J con vacaciones y el
  registro del MDT del D13) y `provisiones-de-nomina.test.ts`. Sin la
  migración fallan, y también con nueve mutantes.
- **Cómo se revierte:** una migración nueva que vuelva a crear
  `payroll_calculate_slip` v1 (`20261013060000`), `payroll_slip_month_costs`
  v1 y `acct_payroll_target` v2 (`20261029210000`) y
  `acct_termination_target` v1 (`20261013120000`); los roles ya calculados
  con la v2 conservan sus líneas (no se borra nada).

## D69 · Lo comparable compara lo mismo

**Estado.** Tomada el 30-oct-2026 en el lote 1 de arreglos («Contabilidad
según la norma»), con la decisión del dueño del 30-oct: «lo que diga la
ley… revisado, contrastado y recontra revisado». Migración `20261029275000`;
espera la corrida completa sobre una base nueva (E11). No cambia datos: se
revierte con una migración nueva.

**Contexto.** Tres lugares comparaban cosas distintas. En Conciliaciones, la
fila de ventas ponía en «Libros» el movimiento de Caja, Bancos, Tarjetas y
Cobros por identificar de **todos** los asientos (la apertura, los retiros,
los depósitos, los pagos) frente a lo cobrado por pedidos y anticipos: nunca
cuadraba, y el panel decía que la diferencia era lo que faltaba aprobar; la
de nómina sumaba toda la familia 5.2 (también salidas y utilidades) frente
al costo de las nóminas (F-277). Finanzas fechaba la depreciación por el mes
programado y Contabilidad por el periodo de Activos en que se reconoció: en
la base del dueño, una línea de 10,83 programada para julio quedó en el
periodo de agosto (F-291). Y la rama «cancelada» del asiento de un pedido
acreditaba «Valores por devolver» por el total aunque el anticipo de la
reserva ya había pagado una parte: el asiento no cuadraba (F-292, latente).

**Decisión.**
- **Conciliaciones** (`acct_reconciliation` v5): en ventas, «Libros» es el
  dinero de los asientos de ventas y anticipos (familia `sales`); aparte, lo
  devuelto por la caja en el mes (a pedidos cobrados en otro turno, con su
  movimiento de caja, y anticipos devueltos en efectivo), que lo cobrado ya
  resta y los libros sacan por los asientos de caja. En nómina, 5.2.01 a
  5.2.07 de los asientos de las nóminas (`auto_key` `payroll:…`), que con D68
  suman el costo del empleador; aparte, los demás gastos de personal
  (salidas, utilidades, salario digno, lo clasificado a mano).
- **Finanzas** (`finance_pnl` v7) fecha la depreciación por el periodo de
  Activos en que se reconoció (`period_id`), como Contabilidad.
- **El pedido cancelado con anticipo** (`acct_order_target` v7) acredita
  «Valores por devolver» por el total menos el anticipo aplicado: el
  anticipo sigue en 2.1.16 y lo mueven la devolución o lo retenido.

**Desviaciones del plan, y por qué.**
- **Lo devuelto por la caja incluye los anticipos devueltos en efectivo**,
  no solo las devoluciones de pedidos desde otro turno: lo cobrado resta
  todo anticipo devuelto en el mes (F-187) y, en efectivo, su dinero sale
  por un asiento de caja (2.1.14 contra Caja), no por uno de ventas. Sin
  sumarlo, la fila de ventas no cuadraba aun con todo aprobado. El texto del
  panel lo dice así.
- **Las cuentas se toman por su rol** (`ledger_role_accounts`, como
  `acct_role_movement`) y una cuenta con dos roles se cuenta una vez; la
  suma de la familia de la nómina también (antes, `acct_role_movement` por
  rol la habría contado dos veces).
- **Las cifras de Finanzas en la base del dueño van al revés de como lo
  decía el plan:** hoy Finanzas muestra 753,74 en julio y en agosto (por mes
  programado) y Contabilidad 742,91 y 764,57; con D69, Finanzas muestra lo
  mismo que los libros (742,91 y 764,57). Comprobado con una sonda en un
  ensayo que se deshizo.
- La versión de `acct_order_target` es la 7 (había seis), no la 6.

**Descartado.**
- Cambiar «lo cobrado» para que no reste lo devuelto por la caja: dejaría
  de ser lo cobrado (lo decide el dueño); se dice aparte.
- Fechar los libros por el mes programado: un mes cerrado no admite líneas
  tardías (F-282).

**Consecuencia.**
- Con todo aprobado, la fila de ventas cuadra salvo lo devuelto por la caja
  (que se dice) y la de nómina cuadra al centavo. Lo cobrado se calcula con
  el estado de hoy de cada pedido: un pedido devuelto en un mes posterior al
  cobro deja la diferencia en el mes del cobro (`docs/36` §6).
- Finanzas → Resultados y el presupuesto cuentan la depreciación como los
  libros.
- Pruebas que cambian, citando esta decisión: `verificar-finanzas.sql` §11
  (la línea de depreciación de la prueba vieja apuntaba a un periodo que no
  existía; ahora tiene su periodo de junio). Nuevas:
  `verificar-contabilidad.sql` §10 (ventas 11,50; lo devuelto por la caja
  5,00), §2g (la nómina de tres meses cuadra y la salida va aparte, 5,01) y
  §3 (la reserva cancelada con anticipo cuadra), `verificar-finanzas.sql`
  §11 (la línea de junio reconocida en julio va en julio) y
  `contabilidad-norma.test.ts`. Sin la migración fallan, y también con ocho
  mutantes.
- **Cómo se revierte:** una migración nueva con `acct_reconciliation` v4
  (`20261027600000`), `finance_pnl` v6 (`20261027630000`) y
  `acct_order_target` v6 (`20261027450000`); no cambia datos.

## D70 · Los libros siguen a la operación y no se desarman

**Estado.** Tomada el 30-oct-2026 en el lote 1 de arreglos («Contabilidad
según la norma»): la opción recomendada de la pregunta 25 del PDF y de las
de F-284 y F-290 del informe de contabilidad, sin respuesta del dueño todavía
(su instrucción: lo que diga la ley, revisado y contrastado). Migración
`20261029278000`; espera la corrida completa sobre una base nueva (E11).
Reversible con una migración nueva.

**Contexto.** Cuatro huecos de la revisión E4a. Un gasto fijo anulado («fue
un error») se quedaba en los libros (100,00 en la sonda) mientras Finanzas
lo sacaba; la compra anulada, en cambio, se revierte (F-284). Periodos dejaba
cambiar el método de inventario con asientos aprobados y el costo de ventas
de cada día lee el método de hoy: al pasar a periódico, «Generar» revertía
todo el costo de ventas aprobado (F-280). El rol `tips_payable` (2.1.13) era
obligatorio para generar y ningún asiento lo usa desde que el 10 % va a
2.1.17 (F-136; F-290). Y los libros no tenían guardián de TRUNCATE: los
disparadores eran por fila (F-289, contra `docs/36` §3.2).

**Decisión.**
- **El gasto fijo anulado se revierte** con la fecha de la anulación (o el
  primer día abierto), como la compra anulada (R6b-2): para el motor
  contable, anulado es como borrado (`acct_expense_target` v2); la fecha del
  cambio es la de la anulación (`acct_source_target` v6); la generación
  recorre los gastos anulados que quedaron en los libros
  (`acct_generate_core` v8); el mensaje de `void_expense` lo dice.
- **El método de inventario no cambia con asientos aprobados**, como la fecha
  de inicio (`acct_save_settings` v2); si el contador lo necesita, se cambia
  al empezar un ejercicio con un asiento de ajuste del inventario (un cambio
  futuro: el método con fecha de vigencia). El panel deshabilita el método.
- **Un rol retirado** (`ledger_roles.retired_at`) no se exige para generar
  ni falta en el Resumen, y el plan de cuentas lo muestra solo si ya tenía
  cuenta, con la marca. `tips_payable` queda retirado; la cuenta 2.1.13
  sigue activa hasta que el contador decida unirla a 2.1.17.
- **Los seis libros rechazan TRUNCATE** (`acct_no_truncate`), como la
  nómina y las declaraciones.

**Desviaciones del plan, y por qué.**
- **Sin método en la llamada, `acct_save_settings` deja el que hay.** Antes,
  una llamada sin `inventory_method` lo pasaba a periódico sin avisar (el
  mismo daño de F-280, por la API); con el bloqueo nuevo esa llamada habría
  fallado con «el método no cambia» aunque nadie quisiera cambiarlo. El
  panel siempre lo manda: no cambia nada para el dueño.
- **El mensaje de `void_expense` dice «la próxima generación de borradores
  lo revierte con la fecha de hoy»** (el plan decía «Generar borradores»):
  también lo hace el cron de las 04:15, no solo el botón.

**Descartado.**
- Borrar la fila `tips_payable` del catálogo (destructivo) o desactivar
  2.1.13 desde la migración (`ledger_accounts_guard` lo impide con rol; lo
  decide el contador).
- Guardar el método en el costo de ventas de cada día: más estado por un
  caso que el bloqueo ya evita.

**Consecuencia.**
- En la base del dueño: el único gasto anulado no tiene asientos (no nace
  ninguna reversión); con 426 asientos aprobados, el método queda fijo en
  «permanente»; `tips_payable` sigue con su cuenta y sale con la marca
  «retirada». En una base con gastos anulados ya contabilizados, la primera
  generación crea sus reversiones, que alguien aprueba.
- Una herramienta que vacíe los libros con TRUNCATE sin modo replica ni
  apagar los disparadores fallará (el vaciado total y la restauración ya lo
  hacen).
- Pruebas: ninguna existente cambia. Nuevas: `verificar-contabilidad.sql` §8
  (la reversión del gasto anulado con su fecha, una sola vez), §11 (el
  método), §12 (TRUNCATE) y §13 (el rol retirado), y
  `contabilidad-norma.test.ts`. Sin la migración fallan, y también con once
  mutantes.
- **Cómo se revierte:** una migración nueva con `acct_expense_target` v1
  (`20261013120000`), `acct_source_target` v5 y `acct_generate_core` v7
  (`20261027580000`), `void_expense` v2 (`20261027130000`),
  `acct_save_settings` v1 y `acct_chart` v1 (`20261013110000`) y
  `acct_overview` v3 (`20261016110000`); `retired_at = null` para
  `tips_payable` y `drop trigger` de los seis guardianes.

## D71 · La «Utilidad del mes» es una sola cifra en el Inicio y en el Resumen, y «Pendiente» es lo que de verdad falta cobrar

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5) con la opción recomendada de la pregunta 45 de
`docs/dueno/informes/revision-2026-10-29/preguntas.md` («sí, misma regla y
mismo nombre»; el dueño todavía no la respondió, así que es reversible) y,
para F-310, la regla de D50. Migración `20261029290000` (`daily_points` v9);
espera la corrida completa sobre una base nueva (E11).

**Contexto.** La «Ganancia neta mes» del Inicio restaba el mes entero de los
gastos fijos con `monthlyBurn` desde el día 1 y 0 por un gasto único; la
«Utilidad del mes» del Resumen resta lo que cada gasto pesa cada día hasta
hoy (`amountOnDay`), con el único en su fecha: el 29-oct, con la base del
dueño, 2 649,93 frente a 2 710,40 (F-303; sonda
`modulos-facturacion-finanzas-1`). El manual del Inicio mandaba a cuadrarla
en el Resumen. Y el «Pendiente» del Inicio (ventas − cobrado de
`daily_points`) contaba como por cobrar lo que ya pagó el anticipo de una
reserva, mientras el flujo de caja lo resta del por cobrar y lo cuenta como
entrada el día que se verificó (F-310; sonda `modulos-facturacion-finanzas-3`:
una cuenta de 20,00 con 10,00 de anticipo sumaba 20,00 al «Pendiente» y
10,00 al por cobrar).

**Decisión.**
- El Inicio lee los mismos puntos por día que el Resumen
  (`fetchPointsBetween`) y los pasa por la misma función
  (`financeSummary`); la tarjeta se llama «Utilidad del mes», como en el
  Resumen, y su pista dice de qué sale.
- `daily_points.collected` suma lo cobrado entero y, de las cuentas sin
  cobrar, lo que ya pagó el anticipo (`order_advance_applied`, la regla del
  por cobrar de `finance_cashflow`, D50): «Cobrado» es lo que entró y
  «Pendiente», lo que falta.

**Descartado.**
- Que el Inicio diga «resta el mes completo» y siga con su cifra: dos
  definiciones con un mismo nombre.
- Una columna `receivable` aparte dejando `collected` como estaba: el
  «Cobrado» seguiría sin los anticipos que sí entraron.

**Consecuencia.**
- `DayPoint` gana `collected`; `FinanceSummary`, `collectedMonth` y
  `pendingMonth`; `loadDashboard` devuelve los puntos y deja de leer
  `expenses` y `daily_points` por su cuenta. El único lector de
  `daily_points.collected` era el Inicio.
- Pruebas nuevas: `inicio-cifras.test.ts` y `verificar-finanzas.sql` §14 (sin
  la migración, el cobrado sube 5 en vez de 15).
- Con la base del dueño (30-oct) el «Cobrado» y el «Pendiente» no cambian:
  toda venta está cobrada y ninguna cuenta sin cobrar tiene anticipo. La
  utilidad del Inicio pasa a ser la del Resumen.
- **Cómo se revierte:** `daily_points` v8 (`20261029120000`) en una
  migración nueva, y el commit anterior de `app/admin/(panel)/page.tsx` y
  `lib/dashboard.ts`; no cambia datos.

## D72 · La utilidad, el margen, la meta y los meses de costos se calculan sin IVA y con la nómina del mes

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(revisión E5) con las opciones recomendadas de las preguntas 46, 47 y 48 de
`preguntas.md` (sin IVA, como Resultados; restar la nómina del mes, como
Resultados; renombrar ya la «Salud financiera» y calcularla con la caja
cuando el flujo tenga saldo inicial). El dueño todavía no las respondió: son
reversibles. Para la 46 la pregunta dice «con tu contador»: la regla es la de
Resultados y la de la factura, que el contador ya revisa. Migración
`20261029290000`; espera E11.

**Contexto.** La utilidad, el margen, la «ganancia neta», la meta «Cubrir los
costos» y la salud usaban las ventas **con** IVA, que no es del negocio sino
del SRI (latente: la entidad del dueño es RIMPE al 0 %; F-304). Ninguna
restaba la nómina de RRHH aunque Resultados sí la resta desde F-212 (F-305).
La «Salud financiera» decía «con la caja neta actual» y dividía el resultado
de 60 días (con IVA y sin nómina) para los fijos más la nómina: ni era caja
ni ponía la nómina en los dos lados (F-306).

**Decisión.**
- `daily_points` trae por día el IVA incluido en las ventas (`vat`, con
  `finance_vat_between`, la regla de la factura que usa Resultados) y la
  nómina aprobada o cerrada cuyo periodo es el mes (`payroll`, la consulta de
  `finance_pnl`) prorrateada por los días del mes: el mes entero suma el
  costo del empleador exacto. La nómina sale solo con `finance_guard` (el
  dueño o `finance.view`): quien solo administra los gastos lee esta función
  para las compras del mes y la recibe en 0.
- `financeSummary`: «Utilidad del mes» = ventas − IVA − compras − gastos del
  restaurante vencidos − nómina del mes; el margen, sobre las ventas sin IVA;
  la meta y su ritmo, con las ventas sin IVA; los meses de costos = resultado
  de 60 días (sin IVA y con la nómina) ÷ (fijos vigentes + la última
  nómina). «Ingresos hoy, semana y mes» siguen con IVA: es lo que pagó el
  cliente.
- La tarjeta se llama «Meses de costos cubiertos» y su pista dice la fórmula
  y que no es la caja. Mientras el mes no tiene nómina aprobada, la meta lo
  avisa (la utilidad todavía no la resta; la meta usa la última).
- El Contraste, el Diario y los modales de desglose conservan su neto por día
  (ventas − compras − fijos, con IVA y sin nómina) hasta el ciclo siguiente;
  `docs/05` lo dice.

**Descartado.**
- Estimar la nómina del mes con la última: la utilidad dejaría de ser la de
  Resultados.
- Cargar la nómina entera el último día del mes: un rango de 60 días la
  cortaría por la mitad o la dejaría fuera.
- La proporción ventas netas ÷ ventas de `finance_budget_report`: D48 ya
  eligió la regla de la factura por día.
- Cambiar esta noche `DayPoint.net` y `comparePoints`: toca el Contraste, el
  Diario, las agrupaciones por semana y mes y los modales.

**Consecuencia.**
- `DayPoint` gana `vat` y `payroll`; `FinanceSummary`, `vatMonth`,
  `payrollMonth`, `netSalesMonth`, `costsMonth`, `totalNetSales` y
  `totalCosts`. Los puntos sin esas columnas (los viejos o `zeroPoints`) dan
  lo mismo que antes: `finanzas-resumen.test.ts` gana casos y no cambia
  ninguno.
- Textos `admin.finance.summary.*` y `admin.home.*` en los siete idiomas.
- Pruebas nuevas: `verificar-finanzas.sql` §15 y §16 (sin la migración no
  existen las columnas) y los casos de `finanzas-resumen.test.ts`.
- Con la base del dueño ninguna cifra cambia por esto (IVA 0 y sin nóminas);
  cambian los nombres y las pistas.
- Con IVA o con una nómina aprobada, la «Utilidad» del Contraste no es la
  «Utilidad del mes» del Resumen; queda escrito en `docs/05`.
- **Cómo se revierte:** `daily_points` v8 en una migración nueva y el commit
  anterior de `lib/finance-summary-pure.ts` y de los componentes del
  Resumen; no cambia datos.

## D73 · El flujo de caja no borra hacia atrás las devoluciones y resta la nómina cerrada; Resultados resta «Salidas y utilidades»

**Estado.** Tomada el 29-oct-2026 en la segunda pasada del plan de arreglos
(F-258, la regla de F-198) y, para F-283, con la respuesta del dueño del
30-oct a la pregunta 7: «lo que diga la ley… revisado, contrastado y
recontra revisado». Migración `20261029290000`; espera E11.

**Contexto.** `finance_cashflow` contaba como entrada solo lo cobrado que
sigue «pagada» y no cancelado, y sus devoluciones eran solo las de
anticipos: un pedido devuelto hoy desaparecía de las entradas del día en que
se cobró y no salía hoy (sonda `ordenes-dinero-stock-6`: la entrada de ayer
bajaba de 45,00 a 15,00 y hoy no salía nada; F-258, el gemelo de F-198). Y
Resultados no restaba las liquidaciones (desahucio, indemnizaciones) ni las
utilidades y el salario digno, que Contabilidad asienta en 5.2.08–5.2.10:
un mes con un despido salía mejor en Finanzas que en los libros, y el flujo
no tenía ningún sueldo (F-283, F-216).

**Decisión.**
- **Lo cobrado queda el día que entró.** `order_cash_collected(pedido)` es lo
  que entró por el pedido el día del cobro: sin el 10 %, sin lo que pagó el
  anticipo y con lo devuelto después al quitar un plato. `finance_cashflow`
  cuenta también los pedidos devueltos enteros («reembolsada») en su día de
  cobro y saca cada devolución (`order_refunds`) el día que se autorizó, sin
  el 10 %, que nunca entró como ingreso del restaurante (el pedido entero, su
  `service_charge`; un plato, el `service_share` de su ajuste:
  `order_refund_service`). «Cobrado hoy» de Órdenes usa la misma suma y el
  mismo predicado, con el 10 % que entró con cada cobro
  (`order_service_collected`): D50 sigue valiendo.
- **La nómina en el flujo, estimada.** La nómina cerrada en RRHH sale por su
  neto el último día de su mes (la fecha del asiento), como estimación: el
  pago real, el IESS y las retenciones todavía no se registran (F-216).
- **«Salidas y utilidades» en Resultados.** `finance_pnl` resta el
  desahucio y las indemnizaciones de las liquidaciones aprobadas o pagadas,
  por su fecha de salida, y la participación de utilidades y el salario digno
  aprobados o pagados, al 31-dic de su ejercicio. Finanzas no calcula nada
  nuevo de la ley: toma los montos que RRHH ya calculó y la misma lista de
  conceptos, la misma fecha y los mismos estados con que Contabilidad los
  asienta (`acct_termination_target`, `acct_profit_sharing_target`). Los
  décimos y las vacaciones de una liquidación no se restan: salen de sus
  provisiones, que ya están en el costo del empleador de cada nómina (desde
  D68, lo que la provisión no cubre va al gasto en los libros y aquí no se
  resta: D84, F-366).

**Descartado.**
- Sacar la devolución con el 10 %: ese dinero nunca entró como ingreso del
  restaurante (F-136).
- Solo decirlo en la pantalla: la cifra del día seguiría cambiando hacia
  atrás.
- La nómina en el flujo por el costo del empleador: el aporte patronal al
  IESS se paga el mes siguiente y no está registrado.
- Restar en «Salidas y utilidades» el sueldo pendiente de una liquidación: en
  los libros va a sueldos (5.2.01), no a indemnizaciones; el contador puede
  pedir otra regla.

**Consecuencia.**
- `CashflowDay` gana `payroll`, la columna «Nómina (estimada)» y su CSV;
  `PNL_LINES` gana `settlements` después de la nómina. `orders_kpis` v2.
- Pruebas: `verificar-finanzas.sql` §17 y §18 (sin la migración fallan, y
  también con doce mutantes); `verificar-sembrador-finanzas.sql` §2a cambia
  su fórmula del flujo citando esta decisión y suma la de las devoluciones
  día por día.
- Con la base del dueño (ensayo del 30-oct): el flujo del 1-jul al 29-oct
  pasa de 26 382,40 a 26 690,80 de entradas y de 0,00 a 308,40 de
  devoluciones (12 pedidos devueltos enteros y 12 platos quitados); como cada
  devolución se autorizó el mismo día del cobro, el neto de cada día queda
  igual. Resultados no cambia (no hay liquidaciones aprobadas ni
  utilidades).
- `finance_budget_report` (el punto de equilibrio) todavía no suma
  «Salidas y utilidades»: en un mes con una liquidación, Presupuesto y
  Resultados difieren en ese renglón.
- **Cómo se revierte:** `finance_cashflow` v6 (`20261027590000`),
  `finance_pnl` v7 (la de D69, `20261029275000`: D84) y `orders_kpis` v1 (`20261029120000`)
  en una migración nueva que borre las tres internas, y el commit anterior
  de lo puro del flujo y de Resultados; no cambia datos.

## D74 · «Nueva orden» cobra el total que vio la caja, con el servicio que calcula la base, y el servicio de un ticket es el de todas sus líneas

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos (frente «Órdenes:
cobro, servicio y avisos»). Migración `20261029300000`; espera la corrida
completa sobre una base nueva (E11). Reversible.

**Contexto.** «Nueva orden» → «Cobrar» mostraba y confirmaba los platos sin
el 10 % de servicio (`cartTotals` da total = subtotal) mientras
`create_order` cobraba con él, y `create_order` cobrado no recibía el total
que vio la caja: el hueco que F-249 cerró en el «Cobrar» de la tarjeta
(F-257; latente porque el servicio del dueño está en 0). Al agregar platos a
un ticket (F-247) el servicio se redondeaba por tanda: 6,25 + 6,25 daban
1,26 en dos tandas y 1,25 en una (sin IVA), o 1,08 y 1,09 con el 15 %
(F-261). La regla del servicio no es «subtotal × %», como decía el plan
§5.2: `order_lines_service` lo calcula sobre la base sin IVA de cada línea,
con la tarifa de su `tax_category` y el régimen del emisor. Con RIMPE
negocio popular (el dueño hoy) da lo mismo; en régimen general (15 %) la
fórmula del plan daría un total que la base rechazaría siempre.

**Decisión.**
- **La pantalla le pregunta a la base** (C2, una sola regla): la RPC
  `quote_service_charge` (el dueño u `orders.create` en la sucursal) da el
  servicio de las líneas con `order_lines_service`, y «Cobrar y guardar»
  abre el cuadro con platos + servicio + envío. Sin cotización no abre el
  cuadro y avisa (`quote_failed`), con la salida «Guardar sin cobrar» →
  «Cobrar» desde la tarjeta.
- **`create_order` v28:** el panel cobrado manda `expected_total` (texto con
  dos decimales, como F-249) y la base no crea el pedido cobrado si suma
  otra cosa (`invalid_state` con el total, el mismo mensaje de F-249;
  `invalid_input` si no es un número). La web y la API no lo mandan y nada
  cambia para ellas.
- **El servicio de un ticket es el de todas sus líneas:** en modo agregar,
  `service_charge` = `order_lines_service` de todas las líneas de la orden
  (un solo redondeo, igual que en una sola tanda); la escritura suma la
  diferencia. Una orden con el servicio viejo por tandas se corrige en su
  siguiente tanda. Vale también para la cuenta de una reserva.

**Descartado.**
- La fórmula del plan en TypeScript: equivocada con IVA.
- Copiar `sri_lines_totals` en TypeScript: duplica una regla fiscal que ya
  vive en la base (C2).
- Crear el pedido sin cobrar y cobrarlo después con `confirm_payment`: cambia
  un flujo que el dueño probó con el SRI, y las e2e no corren esta noche.
- Mostrar el servicio en el pie de «Nueva orden»: pediría cotizar en cada
  cambio de líneas (un viaje por plato); el pie sigue con el aviso y el
  cuadro trae el total con el servicio y su desglose.

**Consecuencia.**
- «Nueva orden» cobrada guarda exactamente lo que mostró el cuadro. Si un
  precio de la carta o la tarifa de envío cambiaron entre agregar el plato y
  cobrar, la base responde «El total cambió…» (antes cobraba en silencio por
  otro monto); la salida es «Guardar sin cobrar» y cobrar desde la tarjeta,
  que usa el total de la base (manual de Órdenes).
- Un viaje más a la base antes de abrir «Cobrar»; el botón muestra la espera.
- **Qué cambia de prueba:** `agregar-platos-ticket-sql.test.ts` deja de
  afirmar que la vigente de `create_order` y su último `comment` están en
  `20261028021000`: ahora pide que sean de esa migración o de una posterior
  (la copia la cuida `cobro-total-que-vio-la-caja-sql.test.ts`), y que su
  texto siga teniendo las frases de F-18, F-247 y F-248. Los dos casos de
  `cobro.test.ts` que arman un cobro de «Nueva orden» suman `expectedTotal`
  (cambio de tipo, no de resultado). Nuevas: `verificar-agregar-platos-ticket.sql`
  §10–§12, `cobro-total-que-vio-la-caja-sql.test.ts` y casos en
  `cobro.test.ts`.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v27 de
  `create_order` (`20261028021000`) y quite `quote_service_charge`; el panel
  vuelve a mandar sin `expected_total`. No cambia datos.

## D75 · El cuadro «Cobrar» cobra el total que mostró al abrirse y, en una cuenta de reserva, lo que faltaba cobrar

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos (frente «Órdenes:
cobro, servicio y avisos»). Migración `20261029300000` (`confirm_payment`
v6); espera la corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** El cuadro recibía el total vivo de la tarjeta y mandaba
`order.total` al confirmar: si el refresco en vivo llegaba con el cuadro
abierto, el monto mostrado y el `expected_total` cambiaban juntos sin aviso y
F-249 no saltaba (F-266, por lectura de código). Y en la cuenta de una
reserva F-249 compara el total, no lo que falta cobrar: un pago del anticipo
registrado o verificado con el cuadro abierto baja lo que falta sin cambiar
el total, y el cobro pasaba con el monto viejo (F-262; 5,00 de más en la
sonda `verif-dinero-stock-10`).

**Decisión.**
- `ChargeDialog` guarda el total con que se abrió, muestra ese y manda ese
  (`expectedTotal`). Si el total vivo difiere, avisa «El total cambió
  mientras tenías el cuadro abierto: ahora suma X. Revísalo antes de
  cobrar.» con «Usar el total nuevo» (vuelve a fijarlo y a leer la regla) y
  no cobra hasta entonces.
- Con la regla leída (`get_charge_rule`), manda también `expectedDue`: el
  total fijado menos lo que pagó el anticipo. `confirm_payment` v6 lo compara
  con `total − order_advance_applied` con la reserva y el pedido bloqueados:
  `invalid_state` («Lo que falta cobrar cambió mientras cobrabas: ahora falta
  X USD. Revísalo y vuelve a cobrar.») o `invalid_input` si no es un número;
  sin él, como antes (la API y las suites). Si la base no cobra, el cuadro
  vuelve a leer la regla.

**Descartado.**
- Cambiar el sentido de `expected_total` a «lo que falta»: rompe el contrato
  de F-249 ya documentado.
- No dejar cobrar una cuenta mientras haya pagos del anticipo de hoy:
  castiga el caso normal.

**Consecuencia.**
- Lo que se ve es lo que se cobra, también con dos cajas a la vez.
- **Límite conocido:** si se confirma antes de que `get_charge_rule`
  responda, `expected_due` no viaja y rige solo F-249. No hay librería de
  pruebas de componentes en el repositorio: la congelación se revisa en la
  app local y queda una e2e de dos pestañas para E11.
- **Qué cambia de prueba:** `agregar-platos-ticket-sql.test.ts` deja de
  afirmar que la vigente de `confirm_payment` y su último `comment` están en
  `20261028021000` (ahora: esa migración o una posterior, con las frases de
  6.1 B y F-249). Nuevas: `verificar-reservas.sql` §17, `expectedDueOf` en
  `cobro.test.ts` y la copia en `cobro-total-que-vio-la-caja-sql.test.ts`.
- **Cómo se revierte:** una migración nueva con la v5 de `confirm_payment`
  (`20261028021000`); el cuadro vuelve a pasar el total vivo. No cambia
  datos.

## D76 · Lo interno de un pedido lo leen el dueño y el personal, y los pagos que viven fuera de la orden la reescriben para el panel en vivo

**Estado.** Tomada el 29-oct-2026 en el plan de arreglos (frente «Órdenes:
cobro, servicio y avisos»). Migración `20261029305000`; espera la corrida
completa sobre una base nueva (E11). Reversible.

**Contexto.** El cliente leía por la API de su propio pedido
`order_adjustments` (el costo interno, la nota del personal y quién
autorizó), `order_delivery` (lo que se le paga al motorizado) y
`order_item_modifiers` (el insumo y la cantidad de la receta): las policies
decían «quien lee el pedido» o «el titular» (F-275). Y el panel en vivo
escucha solo `orders` (H33), así que `mark_driver_paid`,
`register_reservation_payment`, `verify_reservation_payment` y la rama de
reservas de `attach_order_receipt`, que no escriben `orders`, no se veían en
las otras pantallas hasta otro cambio o una recarga (F-270).

**Decisión.**
- `order_adjustments_select` y `order_item_modifiers_read` piden la regla de
  `order_events_select_admin_or_staff`: el dueño, o `orders.view` en la
  sucursal del pedido y lo que Órdenes muestra hoy (en `order_adjustments`,
  que tiene `tenant_id`, el dueño lee los de su negocio, como pide F-127;
  lo atrapó `verificar-policies-del-negocio.sql` §1 al integrar el lote);
  `order_delivery_owner_select` se elimina. El cliente sigue viendo su pedido
  y sus platos (`orders`, `order_items`, `track_orders_v2`) y sus
  coordenadas en `export_my_data`. «Mis pedidos» pide columnas, no `*`.
- Dos internas: `orders_touch` (`update orders set state_changed_at =
  state_changed_at`: Realtime entrega el UPDATE aunque la fila quede igual,
  y ningún disparador con lista de columnas mira esa columna) y
  `reservation_touch_orders` (lo mismo con los pedidos de las cuentas de una
  reserva). Las cuatro funciones las llaman; `mark_driver_paid`, antes de
  escribir la entrega, para tomar la orden primero, como el cambio de estado
  (su disparador escribe la entrega después de la orden).

**Descartado.**
- Escuchar `order_delivery` y `reservation_payments` en el panel: más tablas
  en la publicación de Realtime y más eventos, y la primera tiene
  coordenadas.
- Una columna `updated_at` en `orders`: cambio de esquema, de tipos, de las
  guardias y de las suites de columnas protegidas, por un aviso.
- El toque que ya usan `request_refund`, `request_item_removal` y
  `refund_requests_expire` (`set status = status`): dispara los disparadores
  del estado (`order_status_guard`, `orders_action_guard`,
  `log_order_event`, `orders_push_notify`, `orders_credit_note_request`,
  `uninvoiced_sales_resolve` en lo que no está cobrado…): cada uno tiene
  que darse cuenta de que el estado no cambió. Esos tres no se tocan aquí.
- Poner el toque dentro de `reservation_apply_advance`: la llaman unas veinte
  funciones, muchas ya escriben la orden.
- Tocar la orden en `mark_driver_paid` después de la entrega, como decía el
  plan: cruzaría los candados con el cambio de estado a «Entregado».

**Consecuencia.**
- El panel en vivo ve el pago al motorizado y los pagos del anticipo en las
  otras pantallas. Cada pago genera un evento por cuenta de la reserva, que
  `scheduleOrdersRefresh` junta en un refresco. El cliente no recibe avisos
  de más: `OrderNotifications` solo avisa si cambió el estado o el cobro.
- Un pedido que existe pero no tiene despacho (sin `dispatched_at`) también
  se reescribe antes de responder `not_found`, sin cambiar ningún valor.
- Una lectura futura de esas tablas desde la web, como cliente, devolvería
  0 filas sin error.
- **Qué cambia de prueba:** ninguna existente (`verify:schema` y las e2e
  leen `order_delivery` como el dueño). Nuevas: `verificar-reservas.sql`
  §18 (con el `ctid`: toda actualización deja otra versión de la fila),
  `verificar-ordenes-historial.sql` §4 y
  `avisos-en-vivo-y-lectura-del-cliente.test.ts`.
- **Cómo se revierte:** una migración nueva que recree las tres policies de
  antes y las versiones anteriores de las cuatro funciones, y quite las dos
  internas. No cambia datos.

## D77 · Configuración → Facturación sirve en producción: el ambiente real, los cuatro secuenciales, el remitente y la copia, y el RUC del proveedor como dato de la factura

**Estado.** Tomada el 29-oct-2026 en la revisión del flujo completo del SRI
(frente t7 de la orden del 29-oct; F-311, F-312 y F-314). Las preguntas 49 y
50 del dueño (`docs/dueno/informes/revision-2026-10-29/preguntas.md`) no
tuvieron respuesta: se toma la opción recomendada. Migración
`20261029320000`; espera la corrida completa sobre una base nueva (E11).

**Contexto.** Revisando el flujo de punta a punta (de la venta cobrada al
correo del cliente) quedaron tres huecos en Configuración → Facturación:
- **F-311:** la pantalla decía «Ambiente: pruebas» siempre, mostraba solo el
  secuencial de la factura en pruebas y `save_sri_emission_point` fijaba solo
  ese; el de producción y los de las notas de crédito nacían en 1 y nadie los
  alcanzaba. Si el restaurante ya facturó con otro sistema en un punto
  (001-002…), su primera factura de producción saldría con un número ya
  usado y el SRI la rechazaría (error 45). Un JSON sin `next_sequential` lo
  volvía a 1, y el panel adivinaba «ya emitió» con `next_sequential > 1`.
- **F-312:** `sri_issuer_settings` tiene `sender_email` y `copy_email`, pero
  el formulario no tenía campo para ninguno y `save_sri_issuer` los dejaba
  en NULL en cada guardado; nadie leía `copy_email`. docs/22 §4.1 prometía
  la copia al restaurante.
- **F-314:** el «RUC Proveedor» sale en cada factura como campo adicional
  del XML y del RIDE, y se cambiaba sin la reautenticación fuerte ni el
  antes y el después (F-164 lo había dejado fuera de su lista).

**Decisión.**
1. El panel muestra el ambiente que tiene `sri_issuer_settings.environment`
   y, por cada caja, los secuenciales de ese ambiente; mientras está en
   pruebas, también los primeros de producción (factura y nota de crédito),
   para fijarlos antes de pasar. `save_sri_emission_point` v2 acepta cuatro
   claves (`next_sequential`, `credit_next_sequential`,
   `production_next_sequential`, `production_credit_next_sequential`), cada
   una un entero de 1 a 999 999 999; **la que no viene no se toca**. Un
   punto que ya emitió no cambia su código ni su secuencial, y si uno no
   puede cambiar, no cambia ninguno (la v1 ya había cambiado los anteriores
   del bucle cuando respondía «ya emitió»). La vista
   `sri_emission_point_status` (`security_invoker`, solo lectura) dice si
   cada punto emitió.
2. **El remitente y la copia:** dos campos en el formulario del emisor. Se
   validan como un correo simple (la regla de `add_billing_to_order` y, sin
   `< > " ( ) , ; : [ ] \`, la de F-175), se guardan en minúsculas, y los que
   el JSON no trae se conservan; vacíos, se borran. No piden la
   reautenticación: no salen en la factura. **La copia al restaurante viaja
   como copia oculta (BCC) del correo del comprador**: sale cuando sale el
   suyo, en el mismo envío. A consumidor final no hay correo, ni copia: el
   XML y el RIDE quedan en Gerencia → Facturación y en Storage 7 años.
3. **El RUC del proveedor entra en la lista de F-164:** cambiarlo o borrarlo
   pide `recent_strong_auth()` y el motivo, y queda con el antes y el después
   en `sri.issuer_saved`. Como el remitente y la copia, si el JSON no lo trae
   se conserva.

**Descartado.**
- Un correo aparte al restaurante por cada comprobante: con 1 262 en la base
  de pruebas llena el buzón y dobla el tiempo del paso de entrega en la cola
  (`EMAIL_TIMEOUT_MS`).
- Copia visible (CC): mostraría el correo del restaurante a cada cliente
  (D37).
- Quitar `copy_email` con una migración (la fila F-312 lo ofrecía): la
  recomendación de la pregunta 50 era el campo.
- Que el RUC del proveedor ausente en el JSON lo borre (como el nombre
  comercial): lo propuso el plan, pero entonces una llamada que no lo manda
  (las pruebas `verificar-automatizaciones.sql` §8d y `verify:schema`)
  pediría la reautenticación en una base que ya lo tiene, como la del dueño;
  «lo que no viene no se toca» es la misma regla que los dos correos.
- El formato `Bcc: [{Email}]` para Mailpit que proponía el plan: la versión
  de la pila local (v1.31.3) responde HTTP 400 «cannot unmarshal object into
  .Bcc.0 of type string»; su API pide una lista de direcciones (verificado
  el 29-oct con un mensaje de prueba que se borró).

**Consecuencia.**
- En pruebas, cada caja muestra cuatro números (los de producción
  editables mientras no hayan emitido); en producción, los dos suyos. El
  intento de cambiar algo que ya emitió responde con el mensaje de la base
  («Ese punto de emisión ya emitió comprobantes (pruebas, factura)…»).
- Configuración → Facturación tiene «Correo remitente de respaldo» (evita
  que, sin Integraciones y con `RESEND_API_KEY`, salga de
  `facturas@localhost` y Resend lo rechace) y «Copia oculta de cada factura
  a tu correo». El intento de correo anota «enviado · copia al restaurante»
  cuando la copia fue. Del cliente solo hace falta su correo; el correo de
  salida se configura una vez en Integraciones.
- Las Edge Functions `sri-invoices` (`email.ts`, `index.ts`) y
  `_shared/smtp.ts` cambiaron: hay que reiniciar el servidor de funciones
  (en local) y desplegarlas al publicar.
- Pruebas: `verificar-sri-s15.sql` §7 a §9 (sin la migración fallan las
  tres; doce mutantes mueren, uno de ellos la variante del plan descartada
  arriba), `facturacion-configuracion.test.ts` (las claves del panel son las
  de la base), `sri-ride.test.ts` e
  `integraciones.test.ts` (la copia en Mailpit, Resend y SMTP; fallan sin el
  cambio de `email.ts`). No cambió ninguna prueba existente.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v1 de
  `save_sri_emission_point` (`20261012190000`) y la v4 de `save_sri_issuer`
  (`20261027380000`) y borre la vista; quitar `bcc` de `email.ts`,
  `index.ts` y `_shared/smtp.ts`; no cambia datos.

## D78 · Las tarifas de IVA por fecha son de la Tabla 17 y no se cruzan; el despertador sin su clave avisa en vez de callar

**Estado.** Tomada el 29-oct-2026 en la revisión del flujo completo del SRI
(frente t7; F-313 y F-336). La pregunta 52 del dueño no tuvo respuesta: se
toma la opción recomendada (no crear el token mientras prueba el SRI a mano,
y que Automatizaciones lo avise). Migraciones `20261029320000` (las tarifas)
y `20261029325000` (el despertador); esperan la corrida completa sobre una
base nueva (E11).

**Contexto.**
- **F-313:** `save_tax_rate_period` aceptaba un porcentaje con el código de
  otra tarifa (15 % con el código 2, que es el del 12 %) y periodos del
  mismo tipo que se cruzan. `sri_tax_rate` elige el más nuevo, así que el
  dato quedaba ambiguo para el contador, y el XML podía salir con un código
  que no corresponde a su porcentaje.
- **F-336:** `jobs_post` devuelve false si en Vault falta `jobs_base_url` o
  `jobs_dispatch_token`, y `jobs_dispatch` terminaba bien: pg_cron anotaba
  «succeeded» y Configuración → Automatizaciones decía «salió bien». En la
  base local del dueño falta el token: el reloj del SRI corre cada minuto
  «bien» con dos facturas en cola que nunca salen (verificado el 29-oct:
  60 corridas «succeeded» en una hora).

**Decisión.**
1. `save_tax_rate_period` v3 exige el par porcentaje–código de la Tabla 17
   de la ficha (0 → 0 %, 2 → 12 %, 3 → 14 %, 4 → 15 %, 5 → 5 %, 8 → 8 %,
   10 → 13 %; docs/22 §2.2; 6 y 7 son categorías del plato), el código 8
   solo en un periodo del catastro turístico y todo periodo turístico con el
   8, y rechaza el periodo que se cruce con otro del mismo tipo. La única
   excepción es **el cambio de la tarifa vigente**: un periodo nuevo **sin
   fecha de fin** cierra el día anterior la vigente sin fin que empezó
   antes (no existe otra forma de cerrarla), y la bitácora lo guarda en
   `closed_previous`. El panel ofrece los pares como lista
   (`SRI_TAX_RATE_CODES`, gemela de `c_table17` por prueba unitaria).
2. `jobs_dispatch` v11: si había trabajo y `jobs_post` devolvió false, deja
   un aviso en `automation_notices` en la tarea de pg_cron que la llama (el
   mapa función → tarea), uno por tarea cada 20 horas, que
   `list_automations` y la tarjeta de la tarea ya muestran (F-16b). El token
   no se crea en la base del dueño mientras prueba el SRI a mano; en
   producción se confirma que existe antes de pasar (lista de control).

**Descartado.**
- Una exclusion constraint en `tax_rate_periods`: las semillas y
  `verify:schema` insertan el decreto de hoy directo por la API con
  `service_role`, y un sobrante de otra corrida haría fallar la siguiente.
- Que un periodo nuevo **con** fecha de fin también cierre la vigente (lo
  proponía el plan): los días después de su fin quedarían sin tarifa y cada
  factura de esos días fallaría con «No hay una tarifa de IVA vigente». Una
  tarifa temporal se carga como dos cambios sin fin: la temporal y, desde su
  último día, la de después.
- Permitir los cruces y confiar en el orden de `sri_tax_rate`.
- `raise warning` en vez del aviso: pg_cron anota «succeeded» igual y nadie
  lo lee.
- Avisar cada 24 horas (lo proponía el plan): las tareas diarias corren cada
  24 horas justas, y el aviso de ayer, con milisegundos de diferencia,
  taparía el de hoy: avisarían día de por medio.
- Crear el token en la base local: el dueño quiere enviar a mano mientras
  prueba.

**Consecuencia.**
- Agregar una general nueva sin fin cambia una fila que ya existía (la del
  15 % del 1-abr-2024 queda con fecha de fin): es lo decidido, queda en la
  bitácora y lo dice el manual del dueño.
- Con la migración `20261029325000` aplicada, la base del dueño deja un
  aviso al día en «Envío de facturas al SRI (respaldo)» mientras tenga
  facturas en cola y no tenga el token, y en las demás tareas que despiertan
  funciones cuando tengan trabajo. Es lo pedido, no una regresión.
- Pruebas: `verificar-sri-s15.sql` §10 y `verificar-automatizaciones.sql`
  §10 (sin las migraciones fallan; once mutantes mueren, dos de ellos las
  variantes del plan descartadas arriba), `facturacion-configuracion.test.ts`
  y `automatizaciones.test.ts` (cada función que despierta tiene su tarea, la
  que de verdad la llama en pg_cron). No cambió ninguna prueba existente.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v2 de
  `save_tax_rate_period` (`20261015100000`) y la v10 de `jobs_dispatch`
  (`20261027250000`); los periodos cerrados por la v3 se reabren a mano con
  su id de la bitácora.

## D79 · Apagar los límites de intentos del público pide la reautenticación fuerte, y las pruebas los pausan con `service_role`

**Estado.** Tomada el 30-oct-2026 en el frente «Seguridad transversal» del
plan de arreglos de la revisión del 29-oct: adelanta el bloque
E6b-Configuración (§11.4), que D56 había dejado para después de E11.
Migración `20261029330000`; espera la corrida completa sobre una base nueva
(E11). Reversible.

**Contexto.** `validate_app_setting` acepta `rate_limits_disabled_until`
(una fecha y hora o null) y `setting_needs_strong_auth` v2 no la cubría:
`set_app_setting` la guardaba con ok:true desde una sesión del dueño en aal2
sin contraseña, código ni motivo. `rate_limits_active()` lee esa clave:
mientras la fecha sea futura, los límites de intentos del público
(`create_order`, el seguimiento, los comprobantes) quedan apagados. Con una
sesión robada en aal2, un intruso apagaba la defensa contra la fuerza bruta
de toda la web pública (F-351). La clave nació para la suite de
verificación (`pauseLimits` de `verificar-esquema.mjs`, que la cambiaba con
la sesión del dueño durante toda la corrida) y ninguna pantalla la muestra.

**Decisión.**
- `setting_needs_strong_auth` v3: ponerle una fecha (cualquier valor que no
  sea null, también una fecha ya pasada) pide `recent_strong_auth()` y un
  motivo de 3 a 300 caracteres. Volver a encender los límites (null) no la
  pide, como bajar un tope de la IA nunca espera. `set_app_setting` no
  cambia y deja `config.sensitive_setting_changed` con el antes, el después
  y el motivo.
- `verify:schema` pausa los límites escribiendo la fila de `app_settings`
  con `service_role` (PATCH por PostgREST; comprueba que cambió una fila),
  como el SQL Editor del procedimiento de `docs/08` y como D55 y D56 ya
  hacen con otras filas. Los reactiva como antes, con `set_app_setting`, null
  y la sesión del dueño: la fila queda en null y la suite comprueba de paso
  que encenderlos no pide nada. La aserción del principio («admin pausa los
  límites») cambia: la sesión del dueño sin la reautenticación fuerte recibe
  `reauth_required`, y `service_role` pausa.
- El panel no gana una pantalla: es un interruptor de pruebas. Si el dueño
  lo necesitara, iría por `StrongAuthDialog`, como los demás ajustes
  sensibles.

**Descartado.**
- Quitar la clave de `validate_app_setting` o negársela a `authenticated`:
  la suite tendría que usar `service_role` igual, y se perdería la bitácora
  del cambio cuando lo hace el dueño.
- Pedir la reautenticación también para null: encender los límites protege
  y nunca debe esperar.
- Dejar sin reautenticación una fecha ya pasada (que no apaga nada): sería
  una excepción más que explicar; la regla es «ponerle una fecha».
- Reactivar también con `service_role` y una fecha vencida (lo que proponía
  el plan del frente): después de cada corrida la fila quedaría con una
  fecha de 1970 en lugar de null, y se perdería la comprobación de que
  encender no pide nada.
- Una pantalla en Configuración: sin uso para el dueño.

**Consecuencia.**
- Una sesión robada en aal2 ya no apaga los límites de intentos del
  público; apagarlos queda en la bitácora con quién, cuándo y por qué.
- `verify:schema` necesita `SUPABASE_JWT_SECRET` y el Supabase local para
  pausar (`ci:local` y la CI lo pasan); sin él lo dice en una aserción, y las
  secciones de los límites fallarían. Desde la verificación del frente
  (3-nov), cada pausa o reactivación que no se aplicó lo avisa además en la
  salida, donde pasa («⚠ D79: …»): las secciones de los límites fallan
  después, lejos de la causa. Contra un Supabase que no es el local ya no
  puede pausarlos: es lo buscado.
- Pruebas: `verificar-reautenticacion-ajustes.sql` §9 y
  `reauth-limites-de-intentos.test.ts` (nuevas). `reauth-mfa-y-cuenta.test.ts`
  cambia, citando esta decisión: pedía que la vigente fuera la v2 y ahora
  pide que la v2 venga justo después de la v1 (la vigente la cuida la prueba
  nueva). `docs/00` S15, `docs/02` y `docs/30` §8.1 lo anotan.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v2 de
  `setting_needs_strong_auth` (`20261029180000`) y `pauseLimits` de vuelta a
  `set_app_setting` con la sesión del dueño; no cambia datos.

## D80 · En la laptop del dueño el build se arma con `ci:local`, y `servir-build` solo sirve ese build

**Estado.** Tomada el 30-oct-2026 en el frente «Seguridad transversal», con
la opción recomendada de la pregunta 56 de `preguntas.md` (el dueño no la
respondió; el 30-oct dio autorización para decidir lo técnico) y el bloque
B9 del plan de arreglos. Sin migración. La guardia vive en
`herramientas-claude/app-local.mjs`, fuera del repositorio. Reversible. La
línea de `CLAUDE.md` y `AGENTS.md` («`npm run check` … y `npm run build`»)
queda como está hasta que el dueño la apruebe: son sus reglas para los
asistentes.

**Contexto.** `npm run build` a secas en la laptop del dueño toma
`.env.local`, que apunta a producción, y Next mete las `NEXT_PUBLIC_*` en el
JavaScript del navegador (el comportamiento documentado de Next; `README.md`
ya lo avisaba). `servir-build` de `app-local.mjs` servía cualquier `.next`
sin comprobar contra qué Supabase se armó: una app «local» podía hablar con
la base de producción (F-352). `ci:local` ya dejaba el marcador
`.next/ci-local.json` y sus e2e lo exigen (`isLocalBuildMarker`), pero
`servir-build` no lo miraba. `docs/08` («Otros comandos»), `CONTRIBUTING.md`
y `CLAUDE.md` mandaban `npm run build`.

**Decisión.**
- `servir-build` exige el marcador con la misma regla de las e2e
  (`isLocalBuildMarker` de `scripts/ci-local-pure.mjs`, que importa del
  repositorio): el `apiUrl` igual al de `supabase status`, una URL local y
  un `builtAt` no anterior a `.next/BUILD_ID`. Si no, termina con código 3 y
  «corre npm run ci:local -- --solo build». `servir-build --comprobar` solo
  da el veredicto, sin arrancar Next.
- En esta laptop el build se arma con `npm run ci:local -- --solo build`;
  `npm run build` a secas queda para la CI y Vercel, que tienen su propio
  entorno. `docs/08`, `README.md` y `CONTRIBUTING.md` lo dicen.

**Descartado.**
- Cambiar o borrar `.env.local`: el dueño quiere un solo archivo de entorno.
- Que `prebuild` detecte un `.env.local` de producción y se niegue: tocaría
  `package.json` y la CI, que sí hace `npm run build` con su entorno; más
  riesgo que la guardia y la regla.
- Versionar `app-local.mjs`: es una herramienta personal, con rutas de esta
  laptop.

**Consecuencia.**
- `servir-build` ya no sirve en local un build que hable con producción. El
  ciclo del orquestador no cambia: ya sirve el build de `ci:local`.
  Comprobado el 30-oct sin arrancar Next: con el build de `ci:local` del
  29-oct en el repositorio, «Build válido» (código 0); con una copia sin
  `.next`, el rechazo (código 3).
- Si alguien rehízo `.next` después del marcador, `servir-build` se niega
  aunque el build sea bueno: es lo buscado, como en las e2e.
- **Cómo se revierte:** quitar la guardia de `app-local.mjs` y volver el
  texto de `docs/08`, `README.md` y `CONTRIBUTING.md`; nada en la base.

## D81 · El consentimiento vale solo en la versión vigente de la base

**Estado.** Tomada el 29-oct-2026 en el bloque E6b-Web del plan de arreglos
(revisión E5), sin pregunta al dueño: es técnica y la fila de F-339 la
proponía. Migración `20261029345000`; espera la corrida completa sobre una
base nueva (E11).

**Contexto.** `create_order` (`20261028021000`) y `guard_profile`
(`20261010090000`, al actualizar el perfil) rechazaban solo una versión de
la política ANTERIOR a `app_settings.privacy_version`. Un navegador
alterado mandaba `2999-12-31` y `orders.consent_version`, la prueba de qué
aceptó la persona (LOPDP, `docs/02`), guardaba una versión que nunca se
publicó; lo mismo el perfil de un cliente por un PATCH (F-339; sonda
`modulos-web-marketing-config-2.sql`, paso W2; el perfil, comprobado en el
ensayo con un cliente de verdad).

**Decisión.**
- `create_order` v29 (sobre la v28 de D74: D84) y `guard_profile` v4 aceptan **solo** la versión
  vigente (`<>` en lugar de `<`). El código sigue `consent_outdated` (la
  web ya muestra el mensaje del servidor); el mensaje dice «La política de
  privacidad cambió…» si es anterior y «La versión de los términos que
  aceptaste no es la vigente…» si no. `create_reservation` pasa por
  `create_order`, así que vale igual para las reservas.
- La regla D7 de `docs/00` cambia: el código (`PRIVACY_VERSION`) y la base
  suben la versión en la misma ventana; mientras no coincidan, la web
  responde `consent_outdated`.

**Descartado.**
- Una lista de versiones aceptadas en `app_settings`: más estado para una
  transición de minutos, una vez por cambio legal.
- Que la web mande la versión que diga la base: la persona acepta el texto
  que ve, que es el del código.

**Consecuencia.**
- Ninguna prueba existente cambia de resultado (todas mandan la vigente o
  una vieja). Nuevas: `verificar-pedido-guiado.sql` §8 (pedido y reserva;
  sin la migración falla), dos casos de `verify:schema` (`create_order` con
  2999-12-31 y el PATCH del perfil, que como postgres no se puede probar:
  `guard_profile` no corre con `session_user` postgres) y
  `web-terminos-y-transferencia-sql.test.ts`. Por la versión nueva de
  `create_order`, `agregar-platos-ticket-sql.test.ts` deja de exigir que la
  vigente esté en `20261028021000` (ahora: en esa o después), citando esta
  decisión.
- En un despliegue legal (E10), si el código sube antes que la base o al
  revés, ningún pedido de la web entra hasta que coincidan (antes solo
  fallaba con la base adelante). Si la versión de la base vuelve atrás, lo
  aceptado con la nueva deja de valer hasta aceptarla otra vez.
- Queda fuera, como hallazgo aparte: el alta del perfil (`handle_new_user`,
  INSERT con `ojo.bypass_profile_guard`) guarda `consent_version` con solo
  el formato de fecha, sin compararla con `privacy_version`.
- **Cómo se revierte:** una migración nueva que vuelva a `<` en las dos
  funciones; no cambia datos.

## D82 · Sin cuenta bancaria guardada, la web no ofrece ni la base acepta transferencias del público

**Estado.** Tomada el 29-oct-2026 en el bloque E6b-Web: es la opción
recomendada de la pregunta 55 de `preguntas.md`, que el dueño no respondió
(se aplica la recomendada, reversible). Migración `20261029345000`; espera
la corrida completa sobre una base nueva (E11).

**Contexto.** En la base del dueño `payment_settings` está vacía y, con
contra entrega y tarjeta en línea apagadas, la transferencia era la única
forma a domicilio y en las reservas. La web la ofrecía, `create_order` la
aceptaba con su plazo de captura de 2 horas y el cliente leía «Los datos de
la cuenta aún no están configurados» (F-349; sonda W4).

**Decisión.**
- `get_payment_options` v5 trae `transfer`: si existe la fila de
  `payment_settings` (banco, tipo, número y titular son NOT NULL).
- `create_order` v29 responde `payment_not_allowed` al público que elige
  transferencia sin cuenta, sin escribir nada; `create_reservation` v4 lo
  mismo para el anticipo (las cuentas de la reserva no miran las formas de
  pago). El dueño, el personal y las cuentas de una reserva registran
  cualquier forma, como siempre.
- La web: `allowedPayments` ofrece la transferencia solo con
  `transfer !== false` (sin la clave, una base anterior, vale) y
  `paymentFor` cae a la primera forma ofrecida. Un tipo sin ninguna forma
  (sin cuenta: domicilio sin contra entrega ni tarjeta en línea, y la
  reserva) sale apagado en «¿Cómo quieres tu pedido?», con un aviso arriba
  si llegó por la dirección (`?tipo=`), y ningún paso deja seguir
  (`payment_unavailable`). Configuración → Pagos lo avisa en color de alerta.
- La base nueva de las pruebas trae una cuenta de prueba que no es de nadie
  (`0000000001`): la pone la CI (paso «Crear admin y cliente de prueba») y
  `ci:local` (paso `limites`, que ahora también necesita `sql`), que la
  borra al terminar si la creó. **No va en `supabase/seed.sql`**: la semilla
  también se aplica al levantar un proyecto nuevo (`docs/08`, `docs/34`) y
  la web de ese restaurante ofrecería transferir a una cuenta que no existe.

**Descartado.**
- Frenar solo en el navegador: la regla de qué se cobra vive en Postgres.
- Frenar solo el domicilio y la reserva: la mesa y para llevar tampoco
  pueden transferir sin cuenta.
- La cuenta de prueba en `supabase/seed.sql` (lo que proponía el diseño):
  ver arriba.
- Que cada prueba que crea transferencias del público cree su cuenta (en
  el ensayo, sin cuenta fallan al menos `verificar-reservas`,
  `verificar-comprobante-despues` y `verificar-domicilio-cercano`; también
  las usan `verify:schema`, la prueba de carga y varias e2e): mucho cambio
  de prueba, contra «las pruebas no se ajustan».

**Consecuencia.**
- Cambian, citando esta decisión: la aserción de `verify:schema` que exige
  el conjunto exacto de claves de `get_payment_options` (suma `transfer`), y
  el arranque del bloque §6 de `verificar-reautenticacion-ajustes.sql`, que
  suponía una base sin cuenta (ahora pisa la de la CI con la suya, como
  `verificar-tarjeta-en-linea.sql`; la aserción no cambia). Nuevas:
  `verificar-pedido-guiado.sql` §9 (sin la migración falla), unitarias de
  `formas-de-pago`, `pedido-guiado`, `demo-plan` y `ci-local`, y
  `web-terminos-y-transferencia-sql.test.ts`. En la CI la rama «sin cuenta»
  de `verify:schema` (`not_configured` de `update_payment_options`) deja de
  correr; la cubre `verificar-reautenticacion-ajustes.sql` §8.
- En la base del dueño (sin cuenta) la web deja de ofrecer transferencia, y
  por eso el domicilio y las reservas por la web, hasta que guarde su cuenta
  en Configuración → Pagos (la primera no pide la reautenticación, D56).
  **Antes de publicar a producción:** confirmar que allí hay cuenta o
  cargarla.
  **Actualización (D97, 3-nov):** desde D97 la primera cuenta también pide
  la contraseña, el código de la app y el motivo.
- **Cómo se revierte:** una migración nueva que quite la condición en
  `create_order` y `create_reservation` y deje `transfer` siempre `true`
  (o lo quite: sin la clave, la web vuelve a ofrecerla).

## D83 · Dos arreglos que redefinen la misma función van en cadena: `acct_generate_core` v9 se arma sobre la v8 de D70

**Estado.** Tomada el 3-nov-2026 en el frente «Seguridad transversal», por
lo que pidió su verificación adversaria (el dueño dio autorización para
decidir lo técnico). Cambia la migración `20261029330000`, que todavía no
se aplicó en ninguna base; espera la corrida completa sobre una base nueva
(E11). Reversible.

**Contexto.** F-360 cambia el bloque de excepción de `acct_generate_core`
para que Contabilidad no reciba el texto de Postgres (migración
`20261029330000`, rama `lote1/t8`). El lote de Contabilidad (rama
`lote1/t4`) redefine la misma función en `20261029278000` (D70), que va
antes: la generación recorre los gastos fijos anulados que quedaron en los
libros y no exige los roles retirados, con la columna nueva
`ledger_roles.retired_at`. Las dos ramas salieron de la misma base y la de
Seguridad copiaba la v7. Integradas así, la de Seguridad quedaba última y
deshacía en la base los arreglos de D70, aunque aplicar las migraciones no
fallara. Juntas, sí fallaban dos pruebas: `asientos-sin-sqlerrm.test.ts`,
que compara con la definición inmediatamente anterior, y
`contabilidad-norma.test.ts`, que pedía que la v8 de D70 fuera la vigente.

**Decisión.**
- `acct_generate_core` v9 = la v8 de D70 con los mismos dos cambios de
  F-360: la constante `c_unexpected` y el bloque de excepción. La migración
  sigue siendo `20261029330000`, va después de la de D70 y usa su columna.
  Por eso la rama `lote1/t8` lleva dentro la `lote1/t4` (un merge) y se
  integra después de ella.
- Cuando dos arreglos redefinen la misma función, la prueba de «la anterior
  con su cambio, y nada más» del primero fija el lugar de su versión en la
  cadena (la anterior, la suya y la siguiente); solo la del último fija la
  vigente. `contabilidad-norma.test.ts` cambia así para
  `acct_generate_core`, citando esta decisión: `sameButChangesThen` pide que
  la v8 de D70 vaya justo después de la v7 y antes de la v9. Sus cambios
  exactos no cambian. `asientos-sin-sqlerrm.test.ts` fija que la vigente es
  la v9 y que es la v8 de D70 con los dos cambios.
- El bloque de F-360 en `verificar-contabilidad.sql` pasa de 11) a 14): D70
  ya usaba del 11 al 13.
- Por si el lote de Contabilidad no entrara: la rama `lote1/t8-sin-t4` es la
  de Seguridad sin él, con la versión anterior sobre la v7, y se integra
  sola.

**Descartado.**
- Renumerar la migración de Seguridad para que vaya antes de la de D70: D70
  la pisaría con su v8, sin F-360.
- Que la migración tome el cuerpo vigente con `pg_get_functiondef` y lo
  cambie con un reemplazo dinámico: `sql:vigente` no podría mostrarlo, no se
  ve qué se aplica y no se prueba con la copia exacta.
- Dejarlo para el orquestador al integrar: la rama no pasaría
  `npm run check` ni se podría ensayar junto a D70.

**Consecuencia.**
- Integradas las dos, la base tiene la v9, con los arreglos de D70 y el
  texto propio de F-360. Lo prueba `verificar-contabilidad.sql` en un mismo
  ensayo: los bloques 11) a 13) de D70 y el 14) de F-360.
- Si el lote de Contabilidad vuelve a cambiar el cuerpo de
  `acct_generate_core` en `20261029278000`, `asientos-sin-sqlerrm.test.ts`
  falla hasta rehacer la v9 sobre él.
- **Cómo se revierte:** antes de integrar, la rama `lote1/t8-sin-t4`; ya
  integrada, una migración nueva con la v8 de D70 (`20261029278000`).

## D84 · Al integrar el lote 1, la segunda migración que redefine una función se arma sobre la primera: `finance_pnl` v8 y `create_order` v29

**Estado.** Tomada el 3-nov-2026 al integrar el lote 1 (rama
`lote1/integracion`), con la autorización que el dueño dio para decidir sin
preguntar. Sigue la regla de D83. Cambia dos migraciones que todavía no se
aplicaron en ninguna base, `20261029290000` y `20261029345000`; espera la
corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** Las ramas del lote 1 salieron de la misma base y dos parejas
redefinen la misma función: `finance_pnl` (Contabilidad, D69, en
`20261029275000`, y Finanzas, D73, en `20261029290000`) y `create_order`
(Órdenes, D74, en `20261029300000`, y la web, D81 y D82, en
`20261029345000`). En cada pareja la segunda copiaba la versión de antes del
lote y, aplicada después, deshacía en la base a la primera sin que aplicar
las migraciones fallara: Resultados volvía a fechar la depreciación por el
mes programado (F-291), y «Nueva orden» volvía a cobrar sin comparar el
total que vio la caja (F-257) y a redondear el servicio por tanda (F-261).
Lo atraparon, al juntar las ramas, las pruebas de estructura:
`contabilidad-norma.test.ts` (la vigente de `finance_pnl` ya no era la de
D69), `cobro-total-que-vio-la-caja-sql.test.ts` (la vigente de
`create_order` ya no comparaba el total) y
`web-terminos-y-transferencia-sql.test.ts` (la anterior de `create_order` ya
no era la v27).

**Decisión.**
- `finance_pnl` v8, en `20261029290000`, es la v7 de D69 con el cambio de
  D73 («Salidas y utilidades»), y nada más; su comentario junta los dos.
  `create_order` v29, en `20261029345000`, es la v28 de D74 con los dos
  cambios de D81 y D82, y nada más; su comentario junta las frases de los
  dos. Los cuerpos salen de una fusión a tres vías de las dos versiones con
  su base común (`git merge-file`): en `create_order` no hubo choque, y en
  `finance_pnl` solo dos comentarios vecinos. Las migraciones conservan su
  número, su orden y sus permisos.
- Las pruebas siguen la regla de D83, citando esta decisión: la del primero
  fija el lugar de su versión en la cadena (la anterior, la suya y la
  siguiente) y la del último fija la vigente. `contabilidad-norma.test.ts`
  pasa a `sameButChangesThen` para `finance_pnl` y suma el bloque de D84 (la
  v8 es la v7 de D69 con los cambios de D73, y es la vigente);
  `cobro-total-que-vio-la-caja-sql.test.ts` pide que la v28 vaya entre la
  v27 y la de D81 y D82, y que el comentario vigente conserve F-257 y F-261;
  `web-terminos-y-transferencia-sql.test.ts` compara `create_order` con la
  v28 de D74 en vez de la v27. Los cambios exactos de cada frente no
  cambian.
- La cabecera de `20261029345000` decía que la cuenta de prueba para
  transferir venía en `supabase/seed.sql`; desde D82 la ponen la CI y
  `ci:local`, y el comentario se corrige.

**Descartado.**
- Una migración nueva de integración que vuelva a crear las dos funciones al
  final: entre medio la base quedaría con la versión que deshace, y
  `sql:vigente` mostraría una versión de más por cada función.
- Renumerar las migraciones: la segunda de cada pareja pisaría igual a la
  primera.
- Dejarlo para cuando se apliquen: aplicarlas en orden no lo arregla.

**Consecuencia.**
- Aplicadas en orden, la base tiene en Resultados la depreciación por
  periodo y «Salidas y utilidades», y en `create_order` el total que vio la
  caja, el servicio de todas las líneas, solo la versión vigente de los
  términos y la transferencia solo con la cuenta guardada.
- Al juntar D68 y D73 queda una diferencia que ninguna de las dos ramas
  veía: desde D68 una liquidación asienta como gasto lo que su provisión no
  cubre (los roles `payroll_d13`, `payroll_d14` y `payroll_vacation`; en la
  base del dueño, 5.2.04, 5.2.05 y 5.2.07), y «Salidas y utilidades» resta
  solo lo que va a `severance_expense` (el desahucio y las indemnizaciones).
  Es de la misma clase que el sueldo pendiente de una liquidación, que D73
  dejó fuera a propósito: queda para el contador (F-366). En la base del
  dueño no cambia ninguna cifra (sus 4 liquidaciones están anuladas).
- **Cómo se revierte:** para quitar uno solo de los cambios de una pareja,
  una migración nueva con la versión que lo deja fuera: la v7 de D69
  (`20261029275000`) sin «Salidas y utilidades», la v28 de D74
  (`20261029300000`) sin D81 ni D82, o la versión que traía cada rama antes
  de esta decisión (en su commit) sin el cambio del otro frente. No cambia
  datos.

## D85 · Nada de lo que escribe o genera la IA se pierde, y cada propuesta dice su red y trae el texto listo

**Estado.** Tomada el 30-oct-2026 con la autorización del dueño para lo
técnico (30-oct, 08:50) y su pedido del 28-oct (Marketing a fondo: ver
limpio qué se manda a la IA y qué vuelve, la red social y el formato
completo con hashtags); pregunta 52 del plan de arreglos con su
recomendación; plan maestro §9.4, punto 1 y la conservación del punto 4.
F-343 y F-345. Migración `20261030020000`; espera la corrida completa sobre
una base nueva (E11).

**Contexto.** El esquema estricto del lote semanal obligaba a la IA a
escribir el pilar, el CTA, la razón de negocio y la métrica de éxito de cada
propuesta y la nota sobre la calidad de los datos, y se pagaban como tokens:
ni `proposalRow` ni `ai_insert_proposal` los guardaban y la nota solo se
pegaba a la nota de la corrida. `ai_runs` anotaba el paso, el modelo, los
tokens y el costo, no lo que se mandó ni lo que volvió, así que el dueño no
podía ver qué recibió la IA. Una propuesta no decía para qué red era ni traía
el texto para pegar. Y `ai_media_to_remove` borraba a los 90 días toda
imagen, también la publicada (D46).

**Decisión.**
- **Lo que escribe la IA se guarda.** `marketing_proposals` guarda
  `pillar`, `cta`, `business_reason` y `success_metric` (recortados al largo
  de la base, que se le anuncia al modelo), `platforms` (lista cerrada:
  `instagram`, `tiktok`, `facebook` y `youtube`; las tres que vigila el
  negocio y Facebook, que pidió el dueño; al menos una, sin repetidos) y
  `post_text` (el texto listo para pegar, con 3 a 8 hashtags al final, hasta
  2 200, el tope del caption del guion). `weekly_briefs` guarda
  `data_quality_note`. Las versiones (`ai_proposal_snapshot`) y el contexto
  del guion y de la variante (`ai_proposal_context`) los llevan.
- **El formato «historia».** `FORMATS` gana `historia` (el dueño pidió reel,
  carrusel, historia y publicación: el reel es `video_corto` y la
  publicación, `foto`); el nombre en cada red lo pone el panel. El editor
  (`ai_edit_proposal` v2) acepta `historia` y corrige `post_text`.
- **Lo enviado y lo recibido, por corrida.** `ai_run_io` guarda lo que se le
  mandó a la IA (el paso, el modelo, el esfuerzo, el tope de tokens, la
  herramienta, el largo del sistema y el prompt tal como viajó: el tablero
  sale limpio de `buildPayload` y el del resumen pasa además por
  `personalDataIn`) y lo que volvió (cada texto del modelo
  pasa por `maskPersonalData`: un correo o un número de 7 o más dígitos
  quedan como «[correo]» o «[número]», sin recortar). La lee solo el dueño
  (RLS) y la escribe solo la Edge Function (`service_role`) por
  `ai_save_run_io`, que rechaza un correo como red de seguridad y borra lo
  vencido en cada guardado: se conserva **180 días** (la conservación vive
  en la función de escritura).
- **La copia es lo mejor posible.** Se guarda después de anotar el gasto de
  la llamada, también la que no sirvió y la del reintento; si
  `ai_save_run_io` falla, el paso sigue (el gasto ya quedó en `ai_runs`) y la
  Edge Function lo registra sin el contenido.
- **Las imágenes y el video se conservan según su uso** (pregunta 52; ajusta
  D46): lo descartado, a los 7 días del descarte; lo publicado (la propuesta
  en `publicada`) y todo video, a los 365; lo demás, a los 90. Cada imagen
  guarda la foto del plato con que se pidió (`source_photo_url`) y el panel
  muestra, plegado, la foto de entrada, el prompt, el modelo, el costo y
  hasta cuándo se conserva.

**Descartado.**
- Una segunda columna de formato por red: duplicaría `FORMATS`; el nombre
  por red lo pone el panel.
- Guardar el `system` completo en cada copia: son las skills del repo,
  versionadas en git; se guarda su largo.
- Revisar en SQL los números de 7 o más dígitos: el tablero trae vistas y
  métricas largas y daría falsos positivos; la guardia completa va en el
  código antes de enviar.
- Borrar lo vencido en `jobs_dispatch` o en `run_scheduled_retention`: son
  funciones de otros frentes y la tabla no tiene archivos en Storage.
- Rellenar las propuestas anteriores: la IA no escribió esos campos
  entonces y no hay respuesta guardada de la que sacarlos.

**Consecuencia.**
- Las propuestas que ya existían quedan con `platforms` vacío y los textos
  nuevos en null: el panel dice «Sin red» y omite lo vacío.
- Cambian los fixtures `proposal()` de `ia-historial`, `ia-lote`,
  `ia-semanal`, `ia-guion`, `ia-reserva` e `ia-tiempo` (ganan la red y el
  texto, con un comentario que cita esta decisión), el resultado vacío de
  `ia-semanal` (gana `data_quality_note`), la propuesta y las etiquetas de
  `contenido-historial` y el proveedor simulado; ninguna aserción cambia.
- El prompt del estratega cambia (esquema, `SKILL.md` y `ai/examples.md`)
  sin la evaluación de `docs/16` §9 con un modelo real: la base local no
  tiene clave. Se corre antes del primer lote real y se mide
  `output_tokens` del paso «resumen» frente a su tope de 10 000.
- `npm run ai:week` (la sesión del dueño) no deja copia: `ai_save_run_io`
  es solo de `service_role`.
- El editor todavía no cambia las redes (solo el texto).
- **Cómo se revierte:** una migración nueva que vuelva a crear
  `ai_insert_proposal` v1 y `ai_proposal_snapshot` v1 y `ai_edit_proposal`
  v1 (`20261026010000`), `ai_save_week` v5 (`20261026010000`),
  `ai_proposal_context` v1 (`20261013220000`) y `ai_media_context` v1 y
  `ai_media_to_remove` v1 (`20261026040000`), y que revoque
  `ai_save_run_io`; las columnas y la tabla se quedan (no destructiva).

## D86 · Marketing → Platos y el lote de la IA cuentan lo vendido por la fecha de venta, como Finanzas

**Estado.** Tomada el 30-oct-2026 con la recomendación de la pregunta 47 del
plan de arreglos (F-341, F-342) y el pedido del dueño de que la información
esté conectada («que no se duplique; todo de la mano»). Migración
`20261030025000`; espera la corrida completa sobre una base nueva (E11).

**Contexto.** Marketing (`mkt_orders`) contaba los pedidos por la hora en
que se hicieron (`created_at`) y Finanzas → Platos (`finance_dish_margin`,
desde F-211) por `order_sale_at`: una reserva cuenta el día de la reserva.
Para el 1 al 28 de octubre el dueño veía 1 115 platos y 7 056,65 en
Marketing → Platos y 1 105 y 7 055,65 en Finanzas → Platos (verificado en
su base el 30-oct). Además `ai_week_input` sumaba `order_items` entero
(cortesías y platos quitados, F-341), mientras Marketing y
`npm run ai:week` usan `order_items_sold`: la IA recibía otras unidades.

**Decisión.**
- `mkt_orders_by_sale` (nueva, interna) es `mkt_orders` con
  `order_sale_at` en los cortes del rango y en el día y la hora de los
  filtros (los de la venta).
- `mkt_sales_by_item` v3 (el ranking de Platos y su muestra) y
  `ai_week_input` v4 la usan; `ai_week_input` lee `order_items_sold`.
- «Días y horas» (y el Explorador, la afinidad, la calidad por plato, los
  clientes y los sectores) siguen por la hora en que se hizo el pedido, con
  una nota visible en Platos («por la fecha de venta, como Finanzas») y en
  Días y horas («por la hora en que se hizo el pedido»).

**Descartado.**
- Cambiar `mkt_orders` para todas: la pregunta 47 deja «Días y horas» por
  la hora del pedido, y movería el Explorador, la afinidad y los sectores
  sin que nadie lo pidiera.
- Solo rotular las dos pantallas: seguirían dos cifras distintas para
  «platos vendidos».

**Consecuencia.**
- Marketing → Platos, Finanzas → Platos, el lote de la IA y
  `npm run ai:week` dan las mismas unidades y los mismos ingresos.
- En Marketing → Platos, la tabla de platos cuenta por la fecha de venta y
  la afinidad y la calidad de la misma página siguen por la del pedido
  (queda como hallazgo, Baja).
- Ninguna prueba existente cambia: los pedidos que siembra
  `verificar-esquema.mjs` son del local, sin reserva (`order_sale_at` es
  `created_at`); `verificar-ia-datos.sql` suma un bloque que sin la
  migración falla.
- Al integrar el lote 2a (3-nov), `ai_week_input` v5 (D87, migración
  `20261030032000`) se armó sobre esta v4 y conserva sus dos líneas (D83,
  D84); `cadena-lote2a.test.ts` lo fija.
- **Cómo se revierte:** una migración nueva con `mkt_sales_by_item` v2
  (`20261016080000`) y `ai_week_input` como la v5 de D87 sin las dos líneas
  de esta decisión (`mkt_orders` y `order_items`: la v3 de
  `20261015060000` con las fichas); `mkt_orders_by_sale` puede quedar sin
  uso; no cambia datos.

## D87 · El perfil de marca y las fichas de la competencia se escriben solo por RPC; guardar el perfil pide la reautenticación fuerte; con el perfil vacío la IA recibe «perfil vacío», nunca una plantilla

**Estado.** Tomada el 30-oct-2026 y cerrada el 3-nov-2026 en el frente u3
del lote 2a («Marketing: perfil de marca, competencia y nicho»), con la
autorización que el dueño dio el 30-oct («puedes decidir tú y hacerlo tú»)
y lo que pidió el 28-oct (Marketing a fondo: datos de la competencia y del
nicho). Migraciones `20261030030000` y `20261030032000`; espera la corrida
completa sobre una base nueva (E11). Reversible.

**Contexto.** `marketing_profile` (H21) no tenía pantalla y en la base del
dueño tenía 0 filas: el lote semanal mandaba como perfil la plantilla de
`ai/business-profile.md`, con «[sector]», «[por día]» y otros corchetes, que
además decía que el perfil vivía en `business_profiles` y se llenaba con una
entrevista que no existe (F-344). La IA escribía para un negocio genérico. La
tabla tenía una policy FOR ALL: la sesión del dueño (o una robada) la
cambiaba por REST sin validación, sin reautenticación y sin bitácora, la
misma puerta que D55 cerró para la configuración. Y de la competencia solo
se guardaba nombre, red y usuario (`competitors`): nada del sector, la
cocina, los precios ni el rating. El plan maestro (§9.4, puntos 2 y 3) lo
dejó diseñado, con una pregunta sobre Facebook; el dueño la respondió:
Facebook entra en las redes que él elige como activas en su perfil.

**Decisión.**
- `marketing_profile` suma `niche`, `active_networks` (las redes en las que
  publica el negocio: `instagram`, `tiktok`, `facebook`, `youtube`) y
  `signature_dishes` (hasta 5 platos de la carta, con el nombre copiado de la
  carta al guardar). Por la API solo se lee (una policy FOR SELECT del dueño;
  `authenticated` sin INSERT, UPDATE ni DELETE) y se escribe con
  `update_marketing_profile`, que valida cada campo antes de castear, no
  escribe si nada cambió y, con cambios, exige **siempre** el motivo (un
  texto de 3–300; otro tipo es `invalid_input` antes de leerlo) y
  `recent_strong_auth()` (el modelo es D56) y deja
  `marketing.profile_updated` con los campos que cambiaron. La pantalla está
  en Configuración → Marketing.
- Con el perfil vacío (ningún campo escrito: `isProfileFilled`, la misma
  regla en el lote y en la pantalla) la IA recibe la nota «perfil de marca
  vacío» de `ai/business-profile.md` (no inventar voz, platos ni públicos;
  proponer con los datos de la semana) y `data_quality.profile` dice
  `vacio`. Al modelo el perfil va sin los `menu_item_id` y con los textos
  limpios (`profileForModel`).
- `competitor_profiles`: una ficha por cuenta vigilada de la competencia
  (sector, cocina, rango y precio típico, platos destacados, apps de
  domicilio escritas a mano, rating con su fuente y opiniones, cómo se
  presenta, notas y el día en que se vio, nunca futuro), con RLS del dueño y
  solo lectura por la API; se escribe con `save_competitor_profile` (ni
  cuentas propias ni archivadas ni de otro negocio; sin reautenticación:
  describe al otro, no cambia lo que publica la marca) y deja
  `marketing.competitor_profile_saved`. Sin búsqueda web, sin scraping y sin
  IA (DR24).
- `ai_week_input` v5 = la v4 de D86 (`20261030025000`) más
  `competitor_profiles` (las 20 vistas más
  hace poco de las cuentas activas, de la competencia y sin archivar), **sin
  las notas**, que no salen de la base; `buildPayload` deja 8 (eran 10 hasta
  la integración del lote 2a, ver abajo), con 5 platos y 5 apps cada una, con los textos limpios (`competitorsForModel`) y la
  guardia `personalDataIn` antes de cada llamada. El informe imprimible está
  en `/admin/marketing/competencia/imprimir`.

**Descartado.**
- Dejar el PATCH abierto y poner la reautenticación solo en la pantalla: se
  la saltaría cualquiera con la sesión (la lección de F-333).
- Pedir la reautenticación solo en algunos casos, como `set_module_switch`
  (solo con un emisor del SRI en producción): el perfil decide con qué voz
  habla la marca en todo lo que propone la IA; una sesión robada lo
  envenenaría en silencio.
- Poner la nota «perfil vacío» como constante en `lib/ai/payload.ts`: el
  texto que llega al modelo es el que `ai-weekly` pasa como
  `SKILL_TEXTS.businessProfile`; serían dos copias o tres cambios en la Edge
  Function.
- Sumar `facebook` a `competitors.platform`: cambia la lista cerrada de la
  skill `competitor-analysis`, su prueba y el recolector; queda como pregunta.
- Una lista cerrada de apps de domicilio: no se puede verificar desde aquí
  cuáles operan hoy en Quito.
- Mandar las notas de la ficha a la IA: son del dueño y pueden traer
  cualquier cosa.

**Consecuencia.**
- Ninguna prueba existente cambia de resultado (`ia-semanal.test.ts`,
  `ia-privacidad.test.ts` y `ia-lote.test.ts` siguen en verde). Suites
  nuevas: `verificar-perfil-de-marca.sql` y `verificar-fichas-competencia.sql`
  (sin sus migraciones fallan, y la segunda atrapa ocho mutaciones de la
  suya),
  `marketing-perfil.test.ts`, `competencia-perfil.test.ts` y las e2e
  `marketing-perfil.spec.ts` y `competencia-perfil.spec.ts` (escritas; corren
  en la CI).
- Cada guardado del perfil pide contraseña, código y motivo (5 minutos de
  ventana); la e2e no completa la reautenticación (el factor de la CI es
  nuevo), como `configuracion-ia.spec.ts`.
- Las skills todavía no nombran el bloque `competitors` del payload, y
  `content-strategist` sigue diciendo «`business_profiles`»: cambiarlas exige
  la evaluación de `docs/16` §9 y §12 con clave real.
- Otro frente del lote 2a (u2) también llevaba `ai_week_input` a una v4
  desde la v3 (las ventas por fecha de venta, D86, F-341 y F-342, migración
  `20261030025000`, que ordena antes): al integrar el lote 2a (3-nov) la de
  las fichas se armó sobre la suya con una fusión a tres vías de los cuerpos
  (D83, D84; `git merge-file` sin choques) y pasó a v5 con los dos cambios
  (las dos líneas de u2, `mkt_orders_by_sale` y `order_items_sold`, más las
  fichas); su comentario junta los dos y `cadena-lote2a.test.ts` fija la
  cadena y que la vigente conserve los dos. Desde la
  verificación del 3-nov, `competencia-perfil.test.ts` compara la de las
  fichas con la definición anterior en el orden de las migraciones (antes,
  con la v3 fija), así que con la de u2 integrada falla hasta rearmarla; y
  cuida que la vigente conserve las fichas. Ensayado el 3-nov con rollback
  sobre la base del dueño: con la de u2 y la de las fichas sin rearmar, el
  bloque D86 de `verificar-ia-datos.sql` de u2 falla (el lote cuenta la
  cortesía y la reserva en la semana en que se hizo); rearmada, pasa, y
  también las suites de este frente.
- Al integrar el lote 2a (3-nov) `buildPayload` deja **8 fichas, no 10**
  (`MAX_COMPETITORS`, `lib/ai/competitors.ts`). Con el esquema estricto y
  la skill más largos de D85, un lote con el perfil, las 10 fichas y el
  tablero al máximo dejaba el peor caso del paso «resumen» en el modelo de
  respaldo en 0,5028 USD, sobre el tope por llamada de 0,50
  (`competencia-perfil.test.ts`, que ninguna de las dos ramas veía sola);
  con 8 queda en 0,4957. Se prefirió una ficha menos entera a recortar lo
  que el dueño escribe en cada una o a bajar los tokens del resumen, que
  D85 necesita para el texto de cada propuesta. Por esta decisión cambian
  tres aserciones de `competencia-perfil.test.ts` (de 10 a 8, citada en
  sus comentarios); las demás siguen iguales.
- **Cómo se revierte:** una migración nueva que vuelva a crear
  `marketing_profile_admin_all` (FOR ALL) con sus privilegios, la v4 de
  `ai_week_input` (`20261030025000`, D86) y quite las dos RPC; las columnas y la
  tabla se quedan (no destructiva), y `ai/business-profile.md` vuelve a su
  versión anterior si se quiere la plantilla.

## D88 · El video se sube hecho, a 0 USD, y declara si se hizo con IA; la etiqueta «Hecho con IA» nombra lo que hay; el video por la API de Google sigue apagado

**Estado.** Tomada el 30-oct-2026 y cerrada el 3-nov-2026 en el frente u3
del lote 2a («Marketing: video»), con la autorización que el dueño dio el
30-oct («puedes decidir tú y hacerlo tú») y lo que pidió el 28-oct (el video
de Gemini). Migración `20261030035000`; espera la corrida completa sobre una
base nueva (E11). Reversible.

**Contexto.** El plan maestro (§9.4, punto 4) dejó diseñado el «video a 0
USD»: subir el video hecho a la propuesta y mantener «Copiar prompt», con la
API de Google apagada hasta tener clave y prepago (respuesta a Q-B8.1 a:
«copiar prompt primero»). Hasta aquí `ai_request_media` rechazaba todo video
(«el video se hace copiando su prompt»), el bucket `marketing-media` no
dejaba subir nada por la API y `ai_decide_proposal` v3 agregaba al publicar
«Hecho con IA: imágenes generadas a partir de la foto real del plato.» con
cualquier medio listo: un video grabado por el equipo habría salido con una
etiqueta falsa. Lo que dice Google, leído el 3-nov-2026 en sus páginas
oficiales (`https://aistudio.google.com/docs/deprecations`,
`…/docs/pricing` y `…/docs/omni`; las de `ai.google.dev/gemini-api/docs/`
redirigen ahí con un 301): Veo está apagado (`veo-3.0-*` y `veo-2.0` el
30-jun-2026; las vistas previas de `veo-3.1` el 22-oct-2026) y su reemplazo
es `gemini-omni-1.1-flash`, sin fecha de retiro; cuesta 17,50 USD por millón
de tokens de video, «calculated at a rate of 5,792 tokens per second of 720p
video» (≈ 0,10 USD por segundo), sin capa gratis; se llama con `POST
https://generativelanguage.googleapis.com/v1beta/interactions` y
`response_format` de video (`9:16` o `16:9`, `360p` a `4k`, `delivery:
"uri"`), pero **no tiene un parámetro para la duración de un video nuevo**
(solo extensiones de 3 a 10 s, hasta 40 s) y la generación rápida se
describe como síncrona («Set background=false, store=false, and
stream=false for faster, synchronous unary generation»).

**Decisión.**
- **Subir el video hecho** (MP4 de hasta 50 MB, sin costo): la base reserva
  la subida con `ai_request_media(…, 'video', null, 'subido')` (v2: suma
  `p_mode`, `generado` por omisión, y la escena pasa a tener `null` por
  omisión; la firma de tres argumentos se quita y la Edge Function
  `ai-media` sigue igual): una propuesta elegida sin publicar, con guion, un
  video activo, sin pedir la foto del plato (el equipo puede grabarlo); el
  prompt que queda es el del video del guion. La ruta
  `negocio/propuesta/pedido.mp4` la da la base, y el dueño sube solo a esa
  ruta (policy `marketing_media_admin_insert` con
  `ai_media_upload_allowed`). `ai_media_mark_uploaded` cierra el pedido
  mirando el archivo que quedó en `storage.objects` (que exista, su peso
  real de 1 byte a 50 MB y el tipo `video/mp4` con que Storage lo guardó,
  leídos de `metadata` y validados antes de castear), no la respuesta del
  navegador: si no llegó, no sirve o la
  propuesta ya no está elegida, el pedido queda `fallido` con su motivo (el
  cupo queda libre en el acto) y el archivo que llegó queda descartado para
  la conservación (R6). Bitácora `marketing.video_requested` y
  `marketing.media_uploaded`.
- **El dueño declara si el video se hizo con IA** al subirlo
  (`proposal_media.made_with_ai`; las imágenes generadas lo son siempre). Un
  CHECK fija que lo subido es solo video, sin escena, sin costo y sin
  corrida.
- **Publicar** (`ai_decide_proposal` v4) exige «El plato se ve igual al
  real» en todo medio listo, imagen o video (si falta una imagen, con el
  mensaje de la v3 tal cual), y la etiqueta solo si algo listo es IA; la
  línea la arma `ai_label_line` (interna): la de la v3 para las imágenes,
  «Hecho con IA: video generado con inteligencia artificial.» para el video y
  una que nombra los dos. Sin nada de IA no se pide la etiqueta ni se agrega
  línea. Su gemela es `aiLabelLine` (`lib/content-media-pure.ts`).
- **El video por la API de Google no se construye.** `ai_reserve` reserva el
  peor caso antes de cada llamada y la API no deja fijar la duración, así
  que el peor caso no se conoce (un vertical de 8 s ya son ≈ 0,81 USD contra
  un tope mensual de 4); y una llamada síncrona de duración desconocida
  dentro de un worker que corta a los 150 s sería adivinar. `ai_video_mode`
  `api` sigue sin efecto y Configuración → IA lo dice («apagado»).
- En el panel (Marketing → Contenido), «Subir el video hecho» con la casilla
  «Este video se hizo con IA» (marcada por omisión: olvidarla deja una
  etiqueta de más, no una que falte), el reproductor con la URL firmada (una
  hora: el reproductor pide sus partes mientras se mira) y el descarte con
  motivo.

**Descartado.**
- Generar el video por la API con una duración supuesta: la reserva sería
  inventada.
- Aceptar el MP4 por lo que dice el navegador (tipo y tamaño del `File`): el
  navegador solo avisa antes; manda lo que quedó en el almacén. El tipo que
  guarda Storage sale del tipo declarado al subir (no se revisa el códec):
  el dueño mira el video en el reproductor antes de marcar «El plato se ve
  igual al real».
- Exigir la foto del plato para subir: un video grabado por el equipo no la
  necesita.
- Reinterpretar `p_kind` sin un modo: la imagen y el video subido son flujos
  distintos y el video «generado» debe seguir rechazándose con su motivo.
- Una sola línea «Hecho con IA» para todo: un video grabado por el equipo
  saldría como IA y uno hecho con IA afuera saldría sin etiqueta.
- La conservación de los archivos (`ai_media_to_remove`, 365 días para lo
  publicado y los videos, pregunta 52): la cambia el arreglo de F-345 en
  otro frente; esta migración no la toca.

**Consecuencia.**
- `ia-medios.test.ts` cambia por esta decisión (citada en sus comentarios):
  la fila de prueba trae `made_with_ai` y el video listo ahora se firma y se
  agrupa (antes se saltaba); un tipo que no existe sigue saltándose. Ninguna
  otra prueba cambia: `verificar-ia-medios.sql` (los 7 bloques, también «el
  video sin modo es `invalid_input`» y «el dueño no sube un PNG por la API»)
  y `contenido-medios.spec.ts` (el mensaje de la imagen sin la casilla) siguen
  iguales. Pruebas nuevas: `verificar-ia-video-subido.sql` (sin la migración
  falla; atrapa catorce mutaciones del frente y, desde la verificación del
  3-nov, también la ruta sin el estado de la propuesta, la ruta sin el
  negocio y el cierre sin el negocio), `ia-video.test.ts` y la e2e
  `contenido-video.spec.ts` (escrita; corre en la CI).
- Un video subido que nadie cerró (la pestaña se cerró a mitad) lo cierra
  `ai_media_fail_stale` a los 15 minutos, como una imagen colgada.
- Al integrar el lote 2a (3-nov), «Copiar texto» de D85 (`postTextWithLabel`
  y la pista de `PostTextBlock`) usa la misma línea que `ai_decide_proposal`
  v4 agrega al publicar (`labelLineFor`): la de las imágenes, la del video o
  la de los dos, y ninguna si lo listo no es IA. Antes la agregaba solo con
  imágenes listas, y con un video hecho con IA lo copiado salía sin
  etiqueta. Lo cuida `copiar-con-etiqueta.test.ts`; en
  `contenido-io.test.ts` (D85) la fila de prueba suma `made_with_ai` y en
  `ia-video.test.ts` (esta decisión) la suya suma las columnas de D85, sin
  cambiar ninguna aserción.
- **Cómo se revierte:** una migración nueva con la v1 de `ai_request_media`
  (`20261026040000`) y sus permisos (quitando la de cuatro argumentos), la
  v3 de `ai_decide_proposal`, sin la policy `marketing_media_admin_insert` ni
  `ai_media_upload_allowed`, `ai_media_mark_uploaded` y `ai_label_line`; la
  columna `made_with_ai` y su CHECK se quedan (no destructiva).

## D89 · La fecha y la unidad de una compra las valida la base

**Estado.** Tomada el 30-oct-2026 con la opción recomendada que el dueño
eligió (preguntas 32 y 33 del plan de arreglos, §11.4; 38 y 39 en
`preguntas.md` del dueño) y la autorización para decidir lo técnico; armada
el 3-nov sobre el lote 1. Migración
`20261030040000`; espera la corrida completa sobre una base nueva (E11).
Reversible.

**Contexto.** `register_purchase` guardaba el `purchased_at` que mandaba el
navegador, sin límite: una compra fechada en 2027 se guardaba y contaba en
ese mes, y una de un mes que Contabilidad ya cerró se colaba en sus cifras
(F-317). `docs/00` B12 decía que la fecha la fijaba el servidor con un
disparador que `purchases` no tiene. Y la compra sumaba la cantidad tal cual
al insumo elegido aunque viniera en otra unidad: 3 «unidad» a un insumo en
kg sumaban 3 kg (F-318).

**Decisión.**
- La fecha la elige quien registra, dentro de una ventana que valida
  `register_purchase` v6 en días de Quito: nunca futura y, hacia atrás,
  hasta el primer día del mes en curso o hasta 7 días, lo que sea más
  antiguo (`least(primer día del mes, hoy − 7)`). Fuera de eso,
  `invalid_date` con la ventana en el mensaje; una compra más antigua se
  registra con el contador, como un ajuste.
- Las sesiones de mantenimiento (la semilla, un respaldo), que no entran
  por la API, cargan compras históricas con la bandera
  `ojo.purchase_backfill = 'on'`. La API entra como `authenticator` y la
  bandera no vale para ella (`session_user <> 'authenticator'`).
- Si la compra va ligada a un insumo (elegido, hallado por su nombre o sin
  sumar al stock), va en la unidad del insumo; si no, `invalid_unit`. La
  del hogar no se liga a ninguno.
- «Nueva compra» repite las dos reglas para avisar en su campo (espejo
  B12): `min` y `max` en la fecha, la unidad fija con el insumo elegido y,
  si la base las rechaza igual, su mensaje debajo del campo. B12 de
  `docs/00` se reescribe con la ventana.
- `register_purchase` v6 deja además su huella (`purchases.registered`, con
  el `scope` para que D60 esconda el hogar; F-323).

**Descartado.**
- La fecha del servidor siempre: el dueño registra compras del día anterior
  y de la semana (pregunta 32).
- Conversiones de unidades: una tabla aparte, con su decisión, cuando el
  dueño la pida (pregunta 33).
- `invalid_input` para los dos casos: con un código propio el formulario
  pone el mensaje en el campo que corresponde.

**Consecuencia.**
- En la base local del dueño no cambia ninguna fila: 0 compras futuras y 0
  en otra unidad que su insumo (483 compras, 30-oct).
- Una herramienta que cargue compras viejas por la API deja de poder
  fecharlas fuera de la ventana; las del repositorio (semilla, sembrador,
  suites) usan la bandera.
- Cambian, citando esta decisión, las pruebas que siembran compras de 2025
  a propósito: `verificar-finanzas.sql` (junio de 2025),
  `verificar-inventario.sql` §3 (marzo de 2025) y el sembrador
  (`sembrar-operacion.sql`) ponen la bandera. `errores-sql.test.ts`
  registra los dos códigos del panel.
- **Cómo se revierte:** una migración nueva con la v5 de
  `register_purchase` (`20261027130000`); la bandera deja de importar y no
  cambia datos.

## D90 · Lo que baja el stock lleva motivo, un insumo se archiva en cero y el objetivo de producción es del inventario

**Estado.** Tomada el 30-oct-2026 con las opciones recomendadas que eligió
el dueño (preguntas 34, 36 y 37 del plan de arreglos, §11.4; 40, 42 y 43
en `preguntas.md` del dueño) y la autorización para decidir lo técnico;
armada el 3-nov sobre el lote 1.
Migración `20261030040000`; espera la corrida completa sobre una base nueva
(E11). Reversible.

**Contexto.** `adjust_stock` pedía motivo solo en la merma: un ajuste que
bajaba la cantidad entraba sin motivo y, con los libros en perpetuo, iba al
costo de ventas (F-326; `docs/04` decía «un ajuste con motivo»). Un insumo
archivado con stock hacía que el valor del inventario no coincidiera entre
Inventario (sin archivados) y Movimientos (`inventory_valuation`, con
todos), y `set_recipe` lo aceptaba en una receta nueva (F-327). Y la policy
de `menu_items` dejaba a `menu.manage` cambiar por REST `target_batch`, el
objetivo del que sale el mínimo del inventario, mientras `set_recipe`
exigía `inventory.manage` (F-325).

**Decisión.**
- Todo ajuste que baja la cantidad lleva motivo de 3 a 300 caracteres, como
  la merma (`adjust_stock` v2); subirla o dejarla igual, no. El editor de
  la cantidad lo avisa en su campo.
- Un insumo se archiva solo con la cantidad en 0
  (`inventory_item_archive_guard` v2, P0001 con lo que queda): antes, un
  ajuste con motivo o una merma. Archivado, no se ajusta (`invalid_state`)
  y no entra en una receta (`set_recipe` v5, con el nombre en el mensaje);
  vuelve con una compra o con «Restaurar». `inventory_valuation` v3 deja
  fuera los archivados, así que Stock y Movimientos dan la misma cifra y el
  mismo conteo.
- `target_batch` lo cambia el dueño o quien tiene `inventory.manage`. Por
  REST lo cuida el disparador `menu_items_target_guard` (42501), que como
  `guard_menu_item_tax` deja pasar las sesiones directas sin claims
  (migraciones, semilla). `menu.manage` sigue cambiando el precio, las
  variantes y lo demás.
- `set_recipe` v5 deja además su huella (`inventory_items.recipe_saved`,
  F-323), en el área de Inventario.

**Descartado.**
- Corregir `docs/04` para aceptar ajustes a la baja sin motivo.
- Archivar con stock y mostrar una nota con lo archivado en las dos
  pantallas: el valor seguiría contando algo que nadie ve ni repone.
- Permisos por columna para sacar `target_batch` del UPDATE por REST: la
  policy es por fila, y el disparador sigue el patrón que ya usa la base.

**Consecuencia.**
- En la base local del dueño no hay insumos archivados ni platos con
  objetivo (30-oct): nada cambia hoy.
- Cambian, citando esta decisión: `verificar-anular.sql` §4b (sus dos
  ajustes a la baja llevan motivo), `verificar-archivar.sql` §3 (el insumo
  nace en 0; archivar con stock se prueba como rechazo en
  `verificar-inventario.sql` §4) y la e2e `inventario.spec.ts` (el motivo
  al bajar a 0 y la cantidad en 0 antes de archivar; escrita, no corrida).
- **Cómo se revierte:** una migración nueva con las versiones anteriores de
  `adjust_stock` (`20261013180000`), `set_recipe` (`20261027240000`),
  `inventory_item_archive_guard` (`20261016100000`) e
  `inventory_valuation` (`20261027120000`), y
  `drop trigger menu_items_target_guard`; no cambia datos.

## D91 · Los meses cerrados mandan: el último día de un gasto y la fecha de una baja

**Estado.** Tomada el 30-oct-2026 con las opciones recomendadas que eligió
el dueño (preguntas 35 y 38 del plan de arreglos, §11.4; 41 y 44 en
`preguntas.md` del dueño: «igual que F-284» y «la fecha de la baja va desde
el primer mes abierto») y la autorización
para decidir lo técnico; armada el 3-nov sobre el lote 1 (D70 no cambia
`end_expense` y nadie cambió `asset_dispose`). Migraciones `20261030040000`
(el gasto) y `20261030048000` (la baja); espera la corrida completa sobre
una base nueva (E11). Reversible.

**Contexto.** «Ya no se paga» aceptaba como último día cualquier fecha
desde el inicio del gasto. Finanzas recalcula desde `end_date`, así que un
último día de hace dos meses sacaba esos meses de Finanzas, mientras
Contabilidad dejaba congelado lo ya asentado: las dos pantallas dejaban de
coincidir en meses cerrados (F-324, que amplía F-284).

**Decisión.**
- En un gasto del restaurante, cambiar el último día no puede mover días
  que caen entre el inicio de los libros y el fin del último mes cerrado
  en `accounting_periods` de la entidad legal de la sucursal por omisión
  (la de `acct_expense_target`; la misma frontera que
  `acct_first_open_day`), aunque el módulo esté apagado: un mes cerrado
  está cerrado. Cambiar el último día mueve los días entre el de antes (o
  ninguno, si no tenía) y el nuevo: el último día va desde el fin del
  último mes cerrado (ese día no cambia nada de lo cerrado) y un gasto que
  terminó dentro de lo cerrado no se alarga ni se acorta. Lo de antes se
  corrige con un asiento del contador, como F-284.
- Lo de antes del inicio de los libros se mueve libre; el hogar no entra
  en los libros y solo mira su inicio.
- `end_expense` v4 lee `accounting_periods` directo: así no depende de las
  funciones `acct_*` que cambió el lote 1.
- «Ya no se paga» muestra el mensaje de la base debajo del campo.
- La baja de un bien que deprecia no cae en un mes que
  `depreciation_periods` ya cerró ni antes del primer mes del sistema
  (`asset_settings.start_period`; ese tiempo es saldo de apertura):
  `asset_dispose` v2 responde `invalid_state` con el primer mes abierto en
  el mensaje, y lo de un mes cerrado se corrige con un asiento del
  contador. Antes, la baja de un mes cerrado congelaba el valor en libros
  de `asset_balances()`, que suma todas las líneas cerradas, también las
  posteriores a la baja (F-321).

**Descartado.**
- Pedir el último día desde el primer día abierto: rechazaría el fin del
  último mes cerrado, que no cambia nada.
- Pedir motivo y dejar Finanzas y los libros distintos (la otra opción de
  la pregunta 35).
- Usar `acct_first_open_day`: corre el día al inicio de los libros y
  rechazaría un último día anterior a los libros, que no toca ningún
  asiento.
- En la baja, calcular con `asset_balances` del mes anterior y avisar (la
  otra opción de la pregunta 38): dejaría en la baja cifras distintas de
  las que los meses cerrados ya tienen.

**Consecuencia.**
- En la base local del dueño (julio a septiembre de 2026 cerrados), un
  gasto del local no puede terminar antes del 30/09/2026; hoy ninguno lo
  necesita.
- Cambia, citando esta decisión y la regla de D83,
  `tests/unit/bitacora-hogar-por-registro.test.ts`: la prueba de la v3 de
  `end_expense` (D60) fija su lugar en la cadena y la vigente, la v4, la
  cuida `gastos-inventario-sql.test.ts`.
- En la base local del dueño (depreciación cerrada de julio a septiembre
  de 2026), una baja va desde octubre de 2026; su única baja, del
  05-10-2026, ya cae en el primer mes abierto (la regla mira solo las bajas
  nuevas; 3-nov).
- No cambia pruebas existentes: `verificar-activos.sql` §2 suma la baja de
  febrero con enero a marzo cerrados y la de un bien de antes del sistema;
  el sembrador da su baja en el primer mes abierto y sigue igual.
- **Cómo se revierte:** una migración nueva con la v3 de `end_expense`
  (`20261029190000`) y la v1 de `asset_dispose` (`20261013140000`); no
  cambia datos.

## D92 · El tope del avalúo de los vehículos sigue el texto vigente de la LRTI

**Estado.** Tomada el 3-nov-2026 con la autorización para decidir lo
técnico (30-oct) y el texto de la ley leído en la fuente oficial; el
parámetro y los casos que no se modelan los confirma el contador (`docs/37`
§8). Migración `20261030048000`; espera la corrida completa sobre una base
nueva (E11). Reversible.

**Contexto.** `asset_schedule` marcaba como «bloqueado» a un bien anterior
a 2023 o a un vehículo con avalúo sobre el tope y, dentro de ese bloqueo,
dejaba en 0 el deducible de todo vehículo con avalúo cargado, sin volver a
mirar el tope: una camioneta de 20 000 disponible desde junio de 2022 (tope
35 000) deducía 0,00 al mes, y la misma sin avalúo, 333,33 (F-320).

**Texto leído** (30-oct-2026, PDF que publica el SRI en su biblioteca, una
compilación de Ediciones Legales con «Última Reforma: Suplemento del
Registro Oficial 525, 25-III-2024»:
`https://www.sri.gob.ec/o/sri-portlet-biblioteca-alfresco-internet/descargar/be41e8fa-cd33-4a47-b661-26a01673426a/LEY_DE_REGIMEN_TRIBUTARIO_INTERNO_-_LRTI_REFORMA2024.pdf`;
comprobado otra vez el 3-nov en el texto extraído):
- LRTI art. 10 num. 18, sustituido por el Art. 6 num. 2 de la Ley s/n, R.O.
  461-S, 20-XII-2023: son deducibles la depreciación, el arrendamiento
  mercantil, los intereses y los tributos de los vehículos; «Si el avalúo
  del vehículo a la fecha de adquisición, supera los USD 35,000.00 de
  acuerdo a la base de datos del SRI […] no aplicará ninguno de los
  deducibles enumerados en los 4 numerales anteriores», salvo vehículos
  blindados, 100 % eléctricos o de 0 emisiones para transporte público,
  comercial y de cuenta propia, los exonerados o con rebaja del impuesto a
  la propiedad, y quien tiene como única actividad el alquiler de
  vehículos.
- La codificación anterior (SRI, «Última modificación: Suplemento del
  Registro Oficial 335 de 20 de junio de 2023») decía «no aplicará esta
  deducibilidad sobre el exceso»: rigió hasta 2023.
- El RLRTI (SRI, «Última modificación: Tercer Suplemento del Registro
  Oficial 186 de 10 de noviembre de 2022»), art. 28 num. 6 a) iii: «Vehículos,
  equipos de transporte y equipo caminero móvil 20% anual»; no habla del
  avalúo. No se revisaron reformas del reglamento posteriores a esa versión:
  esta decisión no se apoya en él (el 20 % ya estaba en el sistema).

**Decisión.**
- «Sobre el tope» se calcula una vez (`v_over_cap`: vehículo con avalúo
  mayor que `legal_num('dep_vehicle_value_cap', fecha de disponibilidad)`)
  y solo ese caso deja el deducible en 0, como dice el texto vigente.
- Un vehículo bajo el tope deduce como los demás bienes de su fecha: si es
  de antes de 2023, sin impuesto diferido (lo que pase del 20 % anual se
  pierde como permanente), y si es de 2023 en adelante, con su diferido.
- `dep_vehicle_value_cap = 35 000` coincide con el texto y no cambia (sigue
  marcado como provisional hasta que lo confirme el contador).

**Descartado.**
- Aplicar el texto anterior («sobre el exceso») a los vehículos de antes de
  2024: el calendario se calcula con la regla vigente; la cifra de apertura
  de un caso así la fija el contador (`docs/37` §8).
- Modelar las excepciones del numeral: `fixed_assets` no tiene cómo marcar
  un vehículo blindado, eléctrico, exonerado o de alquiler, y el dueño no
  tiene ninguno; hace falta un campo, una pregunta al contador y una
  decisión.

**Consecuencia.**
- En la base local del dueño su único vehículo (2025, avalúo 42 000 sobre
  el tope) no cambia: sigue deduciendo 0.
- No cambia pruebas existentes; `verificar-activos.sql` §1 suma una
  camioneta de 2022 bajo el tope (300,00 contable y 300,00 deducible) y una
  sobre el tope (0 deducible). La vista previa del formulario de un bien
  todavía no conoce el tope (hallazgo aparte).
- **Cómo se revierte:** una migración nueva con la v1 de `asset_schedule`
  (`20261013130000`); no cambia datos.

## D93 · Con Caja encendida, un pedido sin cobrar no impide cerrar el turno: pasa al siguiente y lo cobra quien lo cobre

**Estado.** Tomada el 3-nov-2026 en el lote 2b (frente v1), con la respuesta
4 del dueño del 30-oct («lo recomendado»: la mesa pasa al turno siguiente y
la cobra quien la cobre) y la autorización que dio para decidir lo técnico.
Migración `20261030100000`, ensayada con rollback en la base del dueño y sin
aplicar; espera la corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** F-259: `submit_cash_count` v2 (`20261013010000`) rechazaba el
conteo con «Tienes pedidos sin cobrar ni cancelar: ciérralos antes de contar
la caja.», y la salida del manual (cancelarlos) no existe para una orden de
«Nueva orden», que nace en la cocina (F-246, F-253). F-138
(`20261027170000`) ya había sacado del conteo las reservas, no la mesa. El
turno de quien cobra ya lo pone la base: `orders_cash_session`
(`20261012180000`, disparador `trg_orders_turno_de_caja`) anota el cobro en
efectivo en el turno abierto de quien cobra en esa sucursal, y
`cash_expected` suma por ese turno.

**Decisión.**
- El conteo propio ya no mira los pedidos sin cobrar (`submit_cash_count`
  v3: la v2 sin ese bloque, y nada más). El bloqueo por un movimiento
  esperando autorización sigue.
- Los pedidos sin cobrar pasan a ser un aviso y un registro: la regla vive en
  la interna nueva `cash_open_tab_ids` (la de `cash_open_tabs` v2, con los
  ids) y `cash_open_tabs` v3 es su cuenta. Mi turno avisa cuántos hay; el
  cierre, propio o forzado (`cash_close` v4), devuelve `open_tabs` y anota en
  la bitácora (`cash.session_closed` o `cash.session_forced`) `open_tabs` y
  hasta 20 `open_tab_ids` (el detalle de `audit_log` no pasa de 2000 bytes;
  47 ids ya no cabrían y el cierre fallaría).
- Vale para todo pedido del panel sin cobrar del turno (mesa, para llevar o
  domicilio por cobrar): la trampa es la misma y el cobro cae igual en el
  turno de quien cobra. Las reservas siguen fuera (F-138).

**Descartado.**
- Contar solo la mesa y seguir bloqueando los demás tipos: la misma trampa
  con un domicilio en la calle o un para llevar que no vino a retirar.
- «Cierre forzado, Por revisar» como salida (la otra opción del PDF): castiga
  a la cajera y al supervisor por una mesa que sigue comiendo.
- Una columna `open_tabs_at_close` en `cash_sessions` para la lista de
  Gerencia → Caja: se agrega si el dueño la pide; hoy basta la bitácora.

**Consecuencia.**
- El control pasa del bloqueo a la trazabilidad: el dueño ve en la bitácora
  del cierre qué pedidos pasaron y, en cada pedido, en qué turno se cobró.
  `verificar-auditoria-dinero.sql` §5 sigue valiendo (cuenta la mesa y no la
  reserva); el manual de Caja ya no manda a anular con merma.
- La lista de turnos de Gerencia → Caja (`cash_sessions_overview`) no dice
  cuántos pasaron (queda como pendiente para cuando el dueño lo pida).
- **Cómo se revierte:** una migración nueva con `submit_cash_count` v2
  (`20261013010000`), `cash_close` v3 (`20261027230000`) y `cash_open_tabs`
  v2 (`20261027170000`); no cambia datos.

## D94 · Un domicilio que ya salió no vuelve a la cocina, y un viaje registrado no se pisa

**Estado.** Tomada el 3-nov-2026 en el lote 2b (frente v1), con la respuesta
6 del dueño del 30-oct («un domicilio despachado no vuelve a la cocina; se
entrega lo que piden») y su autorización para decidir lo técnico. Migración
`20261030105000`, ensayada con rollback en la base del dueño y sin aplicar;
espera la corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** F-268: tras «Volver a la cocina», despachar otra vez un
domicilio pisaba el primer viaje (`dispatch_order` v2, `20261027080000`:
`insert … on conflict (order_id) do update`): el motorizado, el costo, la
entrega y el pago, también en los libros (`acct_driver_cost_target`), sin
bitácora. `order_delivery` tiene una fila por pedido (`20261011060000`). La
pregunta 6 del PDF recomendaba un registro por viaje; el dueño eligió que el
domicilio no vuelva.

**Decisión.**
- `reopen_order` v3 rechaza con `invalid_state` un domicilio en
  `motorizado` («En camino») o `entregado`, también para el dueño. Va por el
  tipo y el estado, no por `order_delivery`: con Envíos apagado «En camino»
  lo da el botón de cocina y no hay despacho registrado. Un domicilio en
  `retirada`, que la cocina nunca le da, no salió y sigue la regla de
  siempre.
- La tarjeta no ofrece «Volver a la cocina» en ese caso
  (`lib/reopen-pure.ts`, la misma regla); la base la vuelve a exigir.
- `dispatch_order` v3 no pisa un viaje registrado: con el pedido ya
  bloqueado, si `order_delivery.dispatched_at` existe responde
  `invalid_state` con el motorizado; el `on conflict` solo completa la fila
  sin viaje (la del pin) y, si no escribió nada, lanza una excepción.
- `dispatch_order` y `mark_driver_paid` v4 dejan `orders.dispatched`,
  `orders.driver_paid` y `orders.driver_unpaid` en la bitácora (área
  Órdenes). El despacho guarda el id del motorizado y el costo, **no su
  alias**: la bitácora se guarda 5 años y no se corrige, y un motorizado
  desactivado se borra a los 30 días (DR20); el alias en la bitácora le
  ganaría a esa conservación.
- Las pruebas de F-46 que usaban un domicilio para «Volver a la cocina»
  (`verificar-decisiones-del-flujo.sql` §1c y §1e) pasan a una mesa, un para
  llevar y una reserva, y §1f prueba el domicilio; la prueba de estructura de
  D76 (`avisos-en-vivo-y-lectura-del-cliente.test.ts`) fija el lugar de la v3
  de `mark_driver_paid` en la cadena (entre la v2 y la v4), como D83 y D84.

**Descartado.**
- Un registro por viaje (la opción recomendada en el PDF): pide una tabla de
  viajes y el dueño eligió que el domicilio no vuelva a la cocina.
- Permitir el segundo despacho con el mismo motorizado: también pisaría el
  pago y la entrega del primero.
- Apoyar la regla en `order_delivery.dispatched_at`: con Envíos apagado no
  hay fila y el domicilio salió igual.
- Guardar el alias del motorizado en la bitácora (lo proponía el diseño):
  dato de una persona que se conservaría más que su ficha.

**Consecuencia.**
- Un toque equivocado a «En camino» en un domicilio es final: lo que falte
  va en una orden nueva. El manual de Órdenes y la guía de «Volver a la
  cocina» lo dicen.
- «Corregir un plato» (`correct_order_item`) todavía pasa a «Preparando» un
  domicilio en camino o entregado; con Envíos encendido esa orden queda sin
  botón de cocina ni de envío (pasaba igual antes con «Volver a la cocina»).
  Queda como hallazgo para su propio frente: cambia la regla de rehacer, que
  decide el dueño.
- **Cómo se revierte:** una migración nueva con `reopen_order` v2 y
  `dispatch_order` v2 (`20261027080000`) y `mark_driver_paid` v3
  (`20261029305000`); no cambia datos.

## D95 · La cocina marca el paso con la revisión de los platos que vio la pantalla

**Estado.** Tomada el 30-oct-2026 en el lote 2b (frente «El orden de la
cocina en la base»), con la autorización que el dueño dio el 30-oct para
decidir lo técnico. Migración `20261030110000` (la misma de D52); espera la
corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** F-267 (revisión E3; sonda
`revision-2026-10-29/sondas/ordenes-estados-concurrencia-6.sql`): la
precondición del PATCH de la tarjeta (`.eq("status", from)`, desde la Fase 2)
solo mira el estado. Una mesa en «Preparando» a la que otra pantalla le acaba
de agregar un plato (F-247), una cortesía (P5) o un rehacer sigue en
«Preparando», y una pantalla vieja la marcaba «Entregada» con el plato nuevo
sin preparar. `RealtimeOrders` refresca cuando llega el aviso, pero una
pantalla sin conexión en vivo, o un toque a la vez, no lo ve. Verificado: con
D51 el PATCH del estado es el único camino del panel para la cocina, y las
funciones que escriben las líneas de un pedido (`order_items`) o sus ajustes
(`order_adjustments`) son `SECURITY DEFINER`.

**Decisión.**
- `orders.items_revision` (entero, 0 al nacer, no negativo) sube con un
  disparador `SECURITY DEFINER` (`orders_items_revision_bump`) en `AFTER
  INSERT OR UPDATE` de `order_items` y `AFTER INSERT` de `order_adjustments`:
  una sola regla para `create_order` (al crear y al agregar platos),
  `add_courtesy_item`, `correct_order_item`, `order_remove_item` y las
  funciones de las reservas, sin tocar ninguna. Una línea que pasa a otro
  pedido sube los dos.
- No la sube lo que es solo dinero de una línea (lo que pagó el anticipo,
  `prepaid`, el precio y el subtotal) ni una escritura que no cambia nada:
  verificar el anticipo de una reserva (`reservation_apply_advance`) no
  obliga a la cocina a recargar. Una columna nueva de `order_items` cuenta
  por omisión.
- La tarjeta manda la revisión que leyó en la precondición
  (`.eq("items_revision", la que vio)`): si ya es otra, la base no cambia la
  fila (0 filas), y la tarjeta muestra el aviso de siempre («Este pedido
  cambió en otra pantalla. Se actualizó la lista.», `admin.orders.card.stale`,
  sin clave nueva) y recarga, con los platos nuevos y su marca «Agregado».
  Postgres evalúa la precondición sobre la fila bloqueada: si el agregado se
  confirma primero, el PATCH vuelve a mirar y no cambia nada.
- Nadie la escribe por la API: desde D51 `authenticated` solo cambia
  `status`, así que la columna nace sin privilegio de escritura.
- Sin `DELETE` en los disparadores: ninguna función borra líneas ni ajustes
  de un pedido (quitar un plato lo deja «quitada»); solo se van con el pedido
  entero, al borrarlo con `service_role` o SQL. El plan suponía que un
  `DELETE` haría fallar esa cascada; el ensayo con un mutante (el disparador
  también en `DELETE`, subiendo el pedido de la línea borrada) mostró que no:
  borrar el pedido con sus líneas siguió funcionando. Queda fuera porque no
  hace falta.

**Descartado.**
- Usar el total o el subtotal como versión: una cortesía (a 0) y un rehacer
  no los cambian.
- Una RPC de cocina que reciba lo que vio la pantalla: el PATCH es el único
  camino del panel desde D51 y la precondición la decide Postgres, como
  `expected_total` en «Cobrar» (D75).
- Subir la revisión con cada cambio de `orders`: un cobro obligaría a la
  cocina a recargar sin motivo (la §9 de la suite lo comprueba).
- Subirla también con lo que es solo dinero de la línea (lo que traía el
  plan): verificar un anticipo cambiaba la revisión de todas las cuentas de
  la reserva, la cocina recargaba sin motivo y `verificar-reservas.sql` §18a
  y §18b («reescribe las cuentas sin cambiar valores») habrían fallado.

**Consecuencia.**
- Una pantalla vieja ve «cambió en otra pantalla» después de que otra agregó,
  quitó o rehízo un plato aunque el estado sea el mismo: es lo buscado, un
  toque más con los platos a la vista.
- Cada cambio de platos reescribe la orden, así que el panel en vivo
  (`RealtimeOrders` escucha solo `orders`) se entera también de una cortesía
  o un rehacer. Un agregado de cinco platos son cinco avisos que
  `scheduleOrdersRefresh` junta en un refresco; si alguna vez pesara, se pasa
  a un disparador por sentencia.
- Una migración que reescriba muchas líneas de pedidos sube la revisión de
  cada uno (una actualización por línea); si no hace falta, se escribe sin
  disparadores (`session_replication_role = replica`).
- `lib/database.types.ts` lleva la columna escrita a mano hasta regenerarse
  con la migración aplicada; la consulta de Órdenes la pide, así que la
  migración se aplica antes de publicar la pantalla.
- **Cómo se revierte:** una migración nueva con `drop trigger` de los dos
  disparadores y `drop function orders_items_revision_bump()`, y la tarjeta
  deja de mandar la revisión; la columna puede quedar (nadie la escribe por
  la API). No cambia datos.

## D96 · Los datos de prueba siguen las reglas del negocio: sin sueldos como gasto, un teléfono por cliente y cada domicilio con su sector bajo la regla de privacidad del mapa

**Estado.** Tomada el 3-nov-2026 en el frente «Restos de pruebas y el
sembrador» del lote 2b, con la autorización que el dueño dio el 30-oct para
decidir lo técnico. Sin migración: cambia solo el sembrador de la base local
(`scripts/sql/sembrar-operacion.sql`) y la limpieza de sus restos
(`scripts/limpiar-restos-de-pruebas.mjs`), que no existen en producción (R6).
Espera la corrida completa sobre una base nueva (E11). Reversible.

**Contexto.**
- El sembrador llevaba «PRUEBA · Sueldos del personal» (2 100 al mes) como
  gasto fijo clasificado a 5.2.01, contra F-212 y la respuesta 14 del dueño
  («que no se duplique: los sueldos salen solo de RRHH»): en su base la
  conciliación de nómina mostraba 2 100 frente a 0 cada mes, y con RRHH
  encendido los sueldos se contarían dos veces (F-285, F-305).
- Ponía el mismo teléfono de ceros a todos sus pedidos con teléfono, así que
  Marketing → Clientes y Sectores contaban **una** persona y la regla k de
  D11 (un sector se ve con k pedidos de k personas) ocultaba casi todo.
- Escribía la distancia de cada domicilio pero no su punto: Sectores salía
  vacío en toda base sembrada. El 3-nov, para que el dueño pudiera probar el
  mapa, dos rellenos de una sola vez completaron su base.

**Decisión.**
- **Sin sueldos.** El sembrador no siembra ningún gasto que sea sueldo ni
  nómina: el mes sembrado sale sin sueldos, como una base sin nóminas
  aprobadas. Finanzas y Contabilidad leen la nómina de RRHH cuando exista
  (D72, D73).
- **Un teléfono por cliente de fantasía:** `0900002` y tres cifras, siempre
  el mismo para el mismo cliente (001 a 020 los nombres de quien pide, 021 a
  036 las familias de quien reserva; la mesa no deja teléfono). El prefijo
  0900 no está asignado (F-20); es el mismo formato del relleno del 3-nov.
- **Cada domicilio con su punto, su sector y su celda:** a la distancia
  sembrada desde la sucursal principal (o desde el negocio si la sucursal no
  tiene coordenadas, la misma caída que `delivery_origin`), con un rumbo fijo
  por pedido y, si cae fuera de los sectores activos, girando 90°. El sector
  y la celda los da `delivery_location_info`, la función de la app, nunca una
  copia de su regla. Al terminar, la siembra llama al propio job de
  privacidad, `clear_old_delivery_coords()` (las coordenadas solo quedan
  dentro de `contact_retention_days`, con `coords_cleared_at` en las más
  viejas), y refresca la vista del mapa con `refresh_zone_daily_stats()`;
  borrar lo sembrado también la refresca. En una base sin coordenadas de la
  sucursal ni del negocio (la CI) el domicilio queda sin sector, como antes.
- Los dos rellenos del 3-nov quedan versionados y documentados en `docs/08`
  (`scripts/sql/rellenar-sectores-de-domicilios.sql` y
  `rellenar-telefonos-sembrados.sql`), con la nota de que ya se aplicaron y
  no se corren otra vez.
- **La limpieza de los restos (F-331)** borra solo lo que es de las pruebas
  (decisión 51 del dueño), así que deja en «se queda», con su motivo, lo que
  puede ser del dueño: lo de la IA simulada (en la pila local toda la IA es
  simulada, también lo que él genere en Marketing) entra solo con
  `--incluir-ia-simulada`, y una cuenta de dueño (admin) no entra nunca,
  aunque su correo sea `@ci.test` como en la CI. Lo que se borra, anula,
  revierte, archiva o va a las API de Storage y de Auth sale del lote sin
  «se queda» (`restos_a_limpiar()`), y un bien de prueba que estuvo en un
  conteo físico se da de baja en lugar de borrarse (`docs/08`).

**Pruebas.**
- `verificar-sembrador-mapa.sql` (nueva): sector, celda y punto con la regla
  de la app, la privacidad, un teléfono por cliente y Marketing → Sectores
  con k pedidos de k personas sin datos de una persona. Sin el cambio falla
  §1 (ningún domicilio tiene sector); también la atrapan cinco mutantes: sin
  el job de privacidad (§2), con otro origen o con otra celda (§1), con un
  teléfono fijo (§3) y sin refrescar la vista (§4).
- §1e de la misma suite: el giro de 90°, con `sem_delivery_point` llamada
  directo a 20–45 km y a 150 km y comparada con `delivery_location_info` de
  cada rumbo (desde la sucursal, a las distancias sembradas, el primer rumbo
  siempre cae en un sector, así que §1 no lo ejercita). La atrapan cuatro
  mutantes que §1 deja pasar: un solo rumbo, girar 0°, girar 180° y devolver
  el primer rumbo sin mirar el «ok» de `delivery_location_info`.
- `verificar-sembrador-tickets.sql` §1b cambia su aserción del teléfono, con
  un comentario que cita esta decisión: antes exigía el número de ceros en
  todos los pedidos; ahora, `0900002NNN` o ninguno.
- `tests/unit/sembrador-operacion.test.ts`: el SQL no nombra «Sueldos del
  personal» ni `payroll_salaries`, usa las funciones de la app y no copia la
  celda, cada cliente tiene su teléfono, los dos rellenos solo tocan lo
  sembrado y el resumen dice cuántos domicilios tienen sector.
- `tests/unit/limpiar-restos-de-pruebas.test.ts`: lo simulado entra solo
  con la opción (los dos casos de `parseArgs` que ya existían suman
  `iaSimulada: false` y citan esta decisión), nunca una cuenta de dueño ni la
  de quien limpia, todo sale de `restos_a_limpiar()` y el bien con un conteo
  físico no se borra; y ensayos con rollback sobre la base del dueño (`docs/08`).

**Descartado.**
- Sembrar una nómina cerrada de empleados de prueba en lugar del gasto (la
  opción b de F-285): exige fichas con cédulas sintéticas (el riesgo de
  F-20), todo el flujo de RRHH por sus RPC y los parámetros legales por
  fecha. Queda anotado en F-285.
- Copiar en el sembrador la regla del sector o la de la privacidad: dos
  reglas que mantener a mano (CLAUDE.md, «sin duplicar reglas de negocio»).
- Teléfonos al azar: el mismo cliente tendría números distintos y Marketing
  lo contaría como varias personas.

**Consecuencia.**
- Una siembra nueva (`npm run demo:operacion`, o `--rehacer`) deja el mapa
  con sectores y clientes contados por persona, sin sueldos.
- El job de privacidad también quita las coordenadas viejas de los
  domicilios de verdad de esa base, lo mismo que hace cada día.
- La base del dueño conserva su gasto de sueldos sembrado hasta que la
  limpieza de restos de pruebas lo anule por el camino de la app
  (`void_expense`, D70; `docs/08`).
- **Cómo se revierte:** volver a poner la tupla del gasto, el teléfono fijo
  y el `insert` de `order_delivery` sin punto; la suite del mapa dejaría de
  pasar. No cambia datos.

## D97 · La primera cuenta bancaria también pide la reautenticación fuerte, y la cola de comprobantes y los ajustes dejan su rastro en la bitácora

**Estado.** Tomada el 3-nov-2026 en el lote 2b (frente «Configuración y
textos») con la respuesta del dueño del 30-oct a la pregunta 37 del PDF («La
primera cuenta bancaria también pedirá contraseña, código y motivo»,
`decisiones.md` §13), que cierra lo que D56 dejó abierto (pregunta 31), y
con la autorización del dueño para decidir lo técnico (30-oct) para la cola
de comprobantes y la bitácora de los ajustes (F-373), de la misma clase: lo
que fija a dónde va el dinero o qué se borra de los datos personales lo
decide la base y queda en la bitácora. Migraciones `20261030130000` (la
cuenta) y `20261030135000` (la cola y los ajustes); esperan la corrida
completa sobre una base nueva (E11). Reversible.

**Contexto.** D56 pidió `recent_strong_auth()` y un motivo para cambiar el
banco, el tipo, el número, el titular o la cédula de una cuenta ya guardada,
pero no para la primera (`update_payment_settings` v2: sin fila,
`v_strong = false`), porque tres pruebas creaban la cuenta con la sesión del
dueño y habría que cambiarlas antes de la corrida. Dejó anotado el riesgo:
mientras no haya cuenta (hoy, en la base local del dueño, no hay), una sesión
robada o abierta fija la primera, a donde la web manda cada transferencia y
cada anticipo de reserva (D82). Y Datos personales marcaba la cola de
comprobantes con un UPDATE desde el navegador (la policy FOR ALL del dueño;
D55 solo cerró `anon`), sin rastro de qué se borró, y un DELETE quitaba de la
cola un comprobante que nunca se borraba; `config.setting_changed` guardaba
solo la clave (G01: «la clave, nunca el valor»), así que el dueño no veía
qué cambió (F-373).

**Decisión.**
- `update_payment_settings` v3: sin cuenta guardada, guardar la primera pide
  `p.reason` (3–300) y `recent_strong_auth()`, igual que cambiarla, y sin
  ellos responde `reauth_required` sin escribir nada. El correo y «mostrar la
  cédula» de una cuenta ya guardada siguen sin pedirla.
- Su bitácora (`config.payment_account_changed`) lleva `first: true`, `from`
  nulo (no hay «antes») y la cuenta nueva enmascarada (banco, tipo, titular y
  los últimos 4 dígitos; ni el número entero ni la cédula), y
  `holder_id_changed` es falso: en la primera no hay «otra cédula». La
  Bitácora lo pinta como «primera cuenta».
- El panel no cambia de flujo: Pagos ya abre `StrongAuthDialog` ante
  `reauth_required`; cambian sus textos.
- La cola de comprobantes (`receipt_cleanup_queue`) no se escribe por la
  API, tampoco el dueño: la lee y la marca con `mark_receipts_removed`
  (`SECURITY DEFINER`, solo el dueño, de 1 a 200), que deja
  `data.receipts_removed` con cuántos y cuáles (los ids, sin las rutas).
- `config.setting_changed` guarda el valor de antes y el de ahora: ningún
  valor de `app_settings` es un secreto (D29), salvo el correo de avisos de
  la IA, que es de una persona y queda como «***»; un valor de más de 600
  caracteres queda como «[…]». Reemplaza la regla de G01.

**Descartado.**
- Pedirla solo con `admin_mfa_required` encendida: la regla tendría
  excepciones, y S15 se decide en la base, no por un interruptor.
- Que las pruebas sigan creando la cuenta con la sesión del dueño: ya no
  pueden (no tienen la reautenticación fuerte); la siembran como la CI y
  `ci:local`, con `service_role` o `psql` (D82).
- Dejarle al dueño el DELETE de la cola con un disparador que lo anote: un
  comprobante que sale de la cola nunca se borra del bucket; nadie lo
  necesita (solo las pruebas, que tienen `service_role`).
- Guardar en la bitácora todos los valores tal cual: el correo de avisos es
  de una persona del equipo y la bitácora dura 5 años.

**Consecuencia.**
- Cambian, citando esta decisión: `verificar-reautenticacion-ajustes.sql` §8a
  (afirmaba que la primera cuenta no la pedía; ahora la pide, y sin la
  migración falla: «la primera cuenta no pidió la reautenticación»),
  `reauth-mfa-y-cuenta.test.ts` («la vigente es la v2» pasa a «la v2 viene
  justo después de la v1», como hizo D79), `verify:schema` (los dos tramos
  que creaban la cuenta cuando faltaba la siembran con `service_role`; en la
  CI nunca falta) y la e2e `tarjeta-en-linea.spec.ts` (helper `insertTestRow`
  con `service_role`; sin el secreto se salta). Nuevas:
  `primera-cuenta-con-reauth.test.ts` (la v3 es la v2 con sus cinco cambios,
  y nada más) y el caso «primera cuenta» de `bitacora.test.ts`.
- De la cola y los ajustes cambia, citando esta decisión: `verify:schema`,
  que borraba sus filas de prueba de la cola con la sesión del dueño (ahora
  con `service_role`, como la cuenta de prueba de D55), y
  `servicios-datos.test.ts`, cuyo doble imitaba el UPDATE de la tabla (ahora
  imita la RPC y suma el `{ok:false}` de la base). Nuevas:
  `verificar-cola-y-ajustes-con-bitacora.sql` §2 a §4 (sin la migración
  fallan) y `cola-de-comprobantes-y-bitacora.test.ts`. Las 253 filas
  `config.setting_changed` que ya tiene la base local del dueño quedan con
  `{}`: no se tocan datos.
- Para cargar su primera cuenta, el dueño necesita su app autenticadora
  registrada hace más de 24 horas (`recent_strong_auth`, S15); si no la tiene,
  el cuadro dice «Primero activa tu app autenticadora» y, hasta guardarla, la
  web no ofrece transferencia (D82). En su base local hay una cuenta de admin
  con una app registrada hace más de 24 horas (consulta de solo lectura,
  3-nov).
  **Antes de publicar:** lo mismo en producción.
- **Cómo se revierte:** una migración nueva que vuelva a crear la v2 de
  `update_payment_settings` (`20261029180000`) y, para la cola y los
  ajustes, la policy FOR ALL de antes con `grant insert, update, delete` a
  `authenticated` y la v1 de `audit_app_setting` (`20261012120000`); no
  cambia datos.

## D98 · Los días de la compra sugerida viven en Configuración → Operación

**Estado.** Tomada el 3-nov-2026 en el lote 2b (frente «Configuración y
textos») con la respuesta del dueño del 30-oct a la pregunta 54 del PDF («Los
días de la compra sugerida pasan a Configuración → Operación»,
`decisiones.md` §13; F-340). Sin migración: los valores siguen en
`app_settings` con las mismas claves. Espera la corrida completa sobre una
base nueva (E11). Reversible.

**Contexto.** Desde B8.5 el plazo de reposición y el margen de seguridad de
la compra sugerida (`purchase_lead_days`, `purchase_safety_days`, sembrados
por `20261011120000`) se editaban en Configuración → IA, del grupo
«Sistema», aunque son un parámetro de inventario y la compra sugerida ya no
usa IA (DR24). Marketing → Compras decía y enlazaba «Configuración →
Marketing», que solo tiene los clientes frecuentes (M10 del informe de la
revisión). Dos unitarias llamaban «Configuración → Marketing» al formulario
de la IA.

**Decisión.**
- Una tercera tarjeta, «Compra sugerida», en Configuración → Operación
  (`PURCHASE_KEYS` en `lib/operation-pure.ts`, sección `purchases` de
  `OperationSettingsForm`, textos `admin.config.purchases.*`), con los topes
  de `validate_app_setting` (1–30 y 0–30, B12) y guardada con
  `set_app_setting`, que no pide la reautenticación para estas claves. Su
  botón dice «Guardar compra sugerida»: con «Guardar cambios» chocaría con
  el de la sugerencia de preparación en las e2e que lo buscan por su nombre.
- Configuración → IA deja de mostrarlas (`AI_SETTINGS_LIMITS` sin esas
  claves; su tarjeta pasa a llamarse «IA») y Marketing → Compras enlaza a
  Configuración → Operación.
- La base no cambia: `inventory_coverage_rows` y `mkt_inventory_coverage`
  leen las mismas claves.

**Descartado.**
- Lo mínimo de la fila (solo apuntar el enlace a Configuración → IA): deja un
  ajuste de inventario en el grupo «Sistema».
- Moverlos a Configuración → Marketing: no es su lugar (es de clientes
  frecuentes) y esa pestaña la trabaja el lote 2a.

**Consecuencia.**
- Cambian, citando esta decisión: `ia-datos.test.ts` (sus topes ya no se
  comparan desde `AI_SETTINGS_LIMITS`, y la prueba dice «Configuración →
  IA») e `ia-topes.test.ts` (`aiSettingsFrom` ya no devuelve las claves de
  compra; los casos lo dicen). Nuevas: `compra-sugerida-en-operacion.test.ts`
  (topes y semilla iguales a la base, el enlace, los textos en los 7 idiomas
  y el botón distinto) y la e2e «Operación muestra la compra sugerida» de
  `configuracion.spec.ts` (escrita, no corrida).
- `docs/02`, el manual (Operación e IA) y la captura de Operación (anotada
  como anterior a la tarjeta) al día.
- **Cómo se revierte:** devolver las dos claves a `AI_SETTINGS_LIMITS`, el
  enlace a la pestaña que corresponda y quitar la tarjeta; sin migración.

## D99 · Los CSV de Finanzas e Inventario llevan la coma decimal con el ayudante de Contabilidad, y la nómina enseña en pantalla y en el rol impreso lo que el rol general ya trae

**Estado.** Tomada el 3-nov-2026 en el lote 2b (frente «Nómina: lo que falta
en pantalla y en los CSV», rama `lote2b/v5`), con la autorización completa
que el dueño dio el 30-oct («puedes decidir tú y hacerlo tú») y su regla «que
no se duplique; todo de la mano: si en RRHH está un dato, en el otro lado se
ve ese dato». Sigue las recomendaciones de
`docs/dueno/informes/revision-2026-10-29/nomina.md`: el rol impreso con las
horas («la cantidad ya está guardada») y la coma de Contabilidad para
Finanzas e Inventario, la que pide `docs/36` §6. El separador decimal del
Excel del contador sigue preguntado (pregunta 17 del PDF). Sin migración;
espera la corrida completa de E11. Se revierte con sus dos commits.

**Contexto.**
- **La nómina (F-299, F-301).** RRHH → Nómina mostraba por persona Ganado,
  Descuentos, Neto y Costo. Con los décimos o los fondos de reserva en el
  rol, el neto suma ingresos que no son lo ganado (la base del IESS) y
  Ganado − Descuentos no da el Neto: en el caso N-2 (el SBU de agosto con los
  décimos y los fondos cada mes), 482,00 − 45,55 = 436,45, que es la base del
  impuesto a la renta, y el neto es 556,94. El rol impreso y el rol general
  (D54) sí traen el total de ingresos (602,49). El rol impreso, además,
  mostraba de cada rubro solo el nombre y el valor, sin las horas que la base
  guarda (`payroll_lines.quantity`) y que el rol general sí trae. La fila de
  totales de la tabla sumaba con los decimales de JavaScript.
- **Los CSV (F-300).** Contabilidad y el rol general bajan las cifras con la
  coma decimal (`csvAmount`), pero los cinco CSV de Finanzas (resultados,
  platos, pérdidas, flujo de caja y hogar) y los movimientos de Inventario
  las escribían tal cual, con punto: en un Excel con la coma decimal no se
  abren como números (no se probó en un Excel real, como en D54).
  `csvAmount` vivía en `lib/accounting-reports-pure.ts`.

**Decisión.**
- **La tabla** (`PayrollSlipsTable`) muestra «Total de ingresos»
  (`income_total`) entre Ganado y Descuentos, en cada fila y en la de
  totales, con la misma clave del rol impreso. Las columnas de dinero van en
  el orden del rol general (`PAYROLL_TABLE_TOTALS`) y los totales se suman en
  centavos (`slipTotals`), como en el rol general.
- **El rol impreso** (`PayslipSheet`: el de RRHH y el de Mi ficha) pone junto
  a cada rubro de horas cuántas se pagaron («Horas suplementarias · 10 h»):
  `lineHours` toma la `quantity` solo de `supplementary`,
  `late_supplementary`, `extraordinary` y `night_surcharge`, los rubros cuya
  cantidad son horas en `payroll_calculate_slip` (minutos / 60, a dos
  decimales); `salary` y `vacation_taken` guardan días.
- **Una sola fuente:** las dos pantallas leen el rol de `payroll_slip_json`
  (`payroll_slips` y `payroll_lines`), como el rol general y el asiento
  (`acct_payroll_target`); el navegador no recalcula ningún rubro, solo suma
  la fila de totales (C2). Lo puro vive en `lib/payroll-view-pure.ts`.
- **Un solo formato para las cifras de los CSV,** en `lib/csv-pure.ts`, junto
  a `csvSafeText` (S17): `csvAmount` para los montos (dos decimales, la coma
  y sin miles; el de siempre, que `lib/accounting-reports-pure.ts` reexporta
  para Contabilidad y el rol general) y `csvNumber` para las cantidades, los
  conteos, los porcentajes y los costos unitarios (la coma y los decimales
  con que los guarda la base, sin redondear). Los usan los cinco CSV de
  Finanzas y los movimientos de Inventario: en platos, el precio, el margen,
  el ingreso, el costo de ventas y la contribución van con `csvAmount`, y el
  costo de la receta (cuatro decimales, `round(…, 4)` en
  `finance_dish_margin`), el margen % (uno) y las unidades con `csvNumber`;
  en pérdidas, los conteos con `csvNumber`; en Inventario, todo número con
  `csvNumber` (la cantidad y el saldo, con hasta tres decimales; los costos,
  con hasta cuatro). Marketing sigue con punto: es del lote 2a.

**Descartado.**
- Una columna «Horas» aparte en el rol impreso: la hoja de los ingresos y la
  de los descuentos dejarían de ser simétricas y la hoja impresa cambiaría de
  ancho; junto al rubro se lee igual.
- Mostrar como cantidad los días del sueldo o de las vacaciones gozadas: el
  rol ya dice los días en su cabecera («Días») y las vacaciones gozadas son
  del lado del empleador, que el rol impreso no imprime.
- Calcular el total de ingresos en la pantalla (ganado + décimos + fondos):
  la base ya lo guarda en el rol.
- Cambiar «Ganado» por «Ganado (base del IESS)»: con la columna nueva no hace
  falta; el manual lo explica.
- Repetir las horas en la fila abierta de la tabla: ya salen en la fórmula
  que la base escribe para cada rubro.
- Redondear a dos decimales las cifras de Inventario y el costo de la receta:
  perdería los decimales que guarda la base (`numeric(14,3)` y
  `numeric(14,4)` en `inventory_movements`).
- Que `toCsv` (`lib/marketing-pure.ts`) formatee los números: es de
  Marketing, que trabaja el lote 2a.
- Una copia de `csvAmount` en Finanzas o en Inventario: dos reglas para lo
  mismo (C2). Un XLSX: ya descartado en D54.

**Consecuencia.**
- Quien revisa la nómina lee en la pantalla Total de ingresos − Descuentos =
  Neto, como en el rol impreso y en el rol general; cada persona ve en su rol
  cuántas horas se le pagaron.
- Los CSV del panel, salvo los de Marketing, escriben sus cifras con la coma
  decimal, la que un Excel en español toma como número (como en D54, no se
  probó en un Excel real); un negativo con coma («-751,40») sigue siendo
  número para `csvSafeText` (S17). Si el contador usa punto, se cambia en
  `lib/csv-pure.ts`. El archivo de Salarios en Línea no cambia: va con punto
  porque así lo pide el manual del MDT (`mdt-csv.ts`). Con los datos de la base del dueño (leídos en una
  transacción que se deshizo), el flujo, los resultados, los platos, las
  pérdidas y los movimientos de Inventario dan 2 844 cifras, todas con la
  coma, y los 55 costos de receta con cuatro decimales los conservan; el
  hogar no se leyó (son datos personales del dueño).
- Seis pruebas existentes cambian su resultado y cada una cita D99: en
  `finanzas-avanzadas.test.ts`, el estado de resultados, «Salidas y
  utilidades», el flujo de caja y el margen por plato; en
  `inventario-movimientos.test.ts`, el CSV de los movimientos y el de F-288.
  Las nuevas, `nomina-pantalla.test.ts` y `csv-coma-decimal.test.ts`, fallan
  sin el arreglo y con quince mutantes; `rrhh.spec.ts` suma «Total de
  ingresos» en la tabla (corre en E11). Las horas del rol impreso no tienen
  e2e: la ficha de esa prueba no tiene marcaciones.
- **Cómo se revierte:** revertir sus dos commits; no cambia datos ni
  esquema.

## D100 · La forma de pago de un cobro con factura se corrige como dice la ley, en dos pasos y con la caja al día

**Estado.** Tomada el 3-nov-2026 en el frente w1 del lote 2b, con la
respuesta del dueño a la pregunta 3 (30-oct, 08:50: corregir un cobro con
factura «como diga la ley», fácil de usar, explicado con sus casos en el
manual, y «la seguridad, sobre todo la seguridad») y la autorización que dio
para decidir lo técnico. Migración `20261030150000`, ensayada con rollback
sobre la base del dueño y sin aplicar; espera la corrida completa sobre una
base nueva (E11). Reversible.

**Contexto.** Con Facturación encendida todo cobro sale con su factura en el
acto (D44), y desde entonces una forma de pago mal anotada no tenía arreglo:
el PATCH lo rechaza `orders_action_guard` (D51, F-130), `request_revert` y
`decide_refund` (tipo `revert`) responden `has_invoice`, y en la base del
dueño 1 262 de 1 263 facturas de venta son de pedidos cobrados (F-256). La
norma, leída en sri.gob.ec el 3-nov-2026: la Res. NAC-DGERCGC18-00000233,
art. 9, y la ficha técnica de comprobantes electrónicos (offline, v2.34),
5.10, mandan rectificar un comprobante devuelto, rechazado o no autorizado y
transmitirlo en 24 horas con la misma clave de acceso y el mismo secuencial;
el Reglamento de Comprobantes de Venta, art. 15, dice que la nota de crédito
anula operaciones; la Res. NAC-DGERCGC25-00000014, arts. 1 a 3 (reformada
por la NAC-DGERCGC25-00000017), anula un comprobante emitido con errores en
línea (en el portal, hasta el día 7 del mes siguiente) o con nota de
crédito, y una factura a «consumidor final» no se anula ni admite nota de
crédito desde el 1-ene-2026. Ningún documento del SRI «cambia» la forma de
pago de una factura ya autorizada.

**Decisión.**
- Una acción, «Más» → «Corregir el cobro», en dos pasos como revertir: la
  caja la pide con su sesión (`request_payment_fix`, tipo `payment_fix` en
  `refund_requests`, con la forma correcta en `new_method` y qué pasó) y la
  autoriza otra persona con «Revertir cobros y devolver dinero», o el dueño,
  con su contraseña de hace menos de 5 minutos (`decide_refund`); nadie
  decide lo suyo salvo el dueño, vence a las 72 horas y no pausa la cocina.
  Va en dos pasos porque el turno de caja que recibe o pierde el efectivo es
  el de quien pide, y eso lo dice su sesión, no un dato del navegador (F-09,
  D45).
- La base mira la factura al autorizar, con ella bloqueada
  (`order_payment_fix_apply`): sin factura, cambian la forma de pago y la
  caja; por enviar, devuelta o no autorizada, la misma factura se rectifica
  (forma de pago y reparto con `sri_payment_code` y `sri_invoice_payments`,
  la misma regla de `prepare_invoice`) y vuelve a la cola con su número y su
  clave; en camino al SRI (firmada, recibida o reservada), no se toca nada y
  la solicitud sigue pendiente; autorizada con datos, sale una factura nueva
  al mismo comprador con la forma correcta (`prepare_invoice`, como factura
  del sistema) y queda la solicitud de la nota de crédito por el total de la
  anterior, que queda autorizada y sin pedido (`replaced_order_id`, como
  `reissue_invoice`); la emite quien envía al SRI, por el camino de siempre;
  autorizada a consumidor final, solo la caja, y una solicitud bloqueada con
  la regla del SRI para el contador. Si la factura ya dice la forma correcta,
  no se toca.
- La caja: si el cobro está en un turno (se cobró en efectivo), ese turno
  tiene que seguir abierto: uno cerrado ya se contó y la corrección va con el
  contador; si la forma correcta es efectivo y el cobro no está en un turno,
  entra al turno abierto de quien pide (sin turno, `cash_session_required`;
  el dueño sin turno, sin turno). `cash_session_id` lo fija la corrección,
  porque `orders_cash_session` solo corre al cambiar el estado del cobro.
- El rastro: el evento `metodo` guarda el motivo y la nota (`log_order_event`
  v4), la bitácora `orders.payment_fix_requested` y `orders.payment_fixed`, el
  intento `correccion` de la factura rectificada o reemplazada, y las alertas
  de caja cuentan el cambio desde efectivo a nombre de quien lo pidió
  (`cash_voids` v6).
- Como `decide_refund` vuelve a definirse después de D61, se sigue la regla
  de D83: `registrada-por-error-sql.test.ts` fija la v7 en la cadena y
  `corregir-cobro-sql.test.ts`, la vigente.

**Descartado.**
- Un solo paso con la contraseña de quien autoriza: el turno del efectivo
  sería un dato del navegador.
- Reemplazar siempre con otro secuencial: deja huecos y contradice el art. 9
  de la Res. 18-233 para lo que todavía no se autoriza.
- Borrar o «cambiar» la factura vieja: el SRI ya la tiene (R6 y los 7 años).
- Anular en el portal desde el sistema: no hay servicio web para eso; queda
  como falla nueva (registrar una anulada en el portal).
- Corregir también el comprador: con la factura autorizada la ley no lo
  permite a consumidor final, y antes de autorizarse la ventana es de
  segundos.

**Consecuencia.**
- D45 se afina: con factura el cobro no se revierte, pero su forma de pago sí
  se corrige. El aviso `revert.has_invoice` y el manual de Órdenes dicen el
  camino nuevo.
- Con la factura autorizada con datos quedan dos documentos más ante el SRI,
  con la fecha de la corrección (la factura nueva y la nota de crédito); los
  libros siguen con la venta en su fecha de cobro y el motor deja la
  diferencia en la fecha del cambio (D70). Si la corrección cae en otro mes,
  el IVA declarado cambia de mes: es pregunta para el contador.
- **Cómo se revierte:** una migración nueva con las versiones anteriores de
  las seis funciones (las de `20261029230000`, `20261016020000`,
  `20261016060000`, `20261027450000` y `20261027430000`) y sin las cinco
  nuevas; las solicitudes `payment_fix` que ya existan quedan como historia.

## D101 · Las facturas del ambiente de pruebas se guardan lo que el contacto de un pedido; producción sigue 7 años

**Estado.** Tomada el 3-nov-2026 en el frente w1 del lote 2b, con las
respuestas del dueño 51 y 62 (los restos de las pruebas se borran) y la
autorización que dio para decidir lo técnico. Migración `20261030155000`,
ensayada con rollback sobre la base del dueño y sin aplicar; espera la
corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** Una factura de pruebas nacía con `keep_until` nulo y la
limpieza diaria (`invoices_expired`, `purge_invoice`) solo miraba
producción: sus datos del comprador (nombre, cédula o RUC, correo y
dirección, también en su XML y su RIDE, F-182) se quedaban para siempre
(F-372); en la base del dueño hay 1 263, ninguna con fecha, y 172 tienen más
de 90 días. Lo emitido en el ambiente de pruebas no tiene valor tributario:
los 7 años del Reglamento de Comprobantes (arts. 41 y 50) son de los
comprobantes reales.

**Decisión.**
- Una factura o nota de crédito de pruebas nace con `keep_until` = su
  emisión más el plazo del contacto de un pedido (Configuración → Datos,
  `contact_retention_days`, 90 días por omisión), con un trigger de
  `electronic_invoices` (`invoice_test_keep_until`): vale para lo que emiten
  `prepare_invoice` e `issue_credit_note`, el sembrador y las pruebas. El
  plazo es el mismo dato que el del contacto, no una copia.
- `invoices_expired` y `purge_invoice` miran `keep_until` en los dos
  ambientes; producción sigue protegida por `electronic_invoices_keep`. La
  limpieza diaria (`receipt-cleanup`) borra primero los archivos y después la
  fila, de a 50 por corrida.
- La migración llena la fecha de las que ya existen; no borra nada.

**Descartado.**
- Borrarlas al pasar a producción: `enable_sri_production` no toca facturas
  y el dueño puede querer compararlas los primeros días.
- Borrar solo los archivos: la fila también lleva los datos del comprador.
- Un plazo propio de 90 días: sería otro número que se separa del plazo del
  contacto («información conectada», respuesta 14 del dueño).

**Consecuencia.**
- Un pedido de pruebas de más de 90 días queda sin factura cuando la
  limpieza la borra: su tarjeta vuelve a ofrecer «Revertir pago» y Gerencia →
  Facturación muestra menos facturas (es de pruebas). «Borrar factura de
  prueba» sigue para borrar una antes.
- En la base del dueño la limpieza diaria no corre mientras falte la clave
  del despertador (F-336): sus facturas de pruebas vencidas se quedan hasta
  que corra.
- **Cómo se revierte:** una migración nueva con las versiones anteriores de
  `invoices_expired` y `purge_invoice` (`20261012210000`) y sin el trigger;
  las fechas que se llenaron no hacen daño (nada las lee en el ambiente 1).

## D102 · El ejercicio se cierra completo y en orden

**Estado.** Tomada el 3-nov-2026 en el lote 2b de arreglos, frente
«Contabilidad recontra revisada», con la autorización completa del dueño
del 30-oct para lo técnico y su respuesta 7 («lo que diga la ley…
revisado, contrastado y recontra revisado»). Migración `20261030160000`;
espera la corrida completa sobre una base nueva (E11). Reversible con una
migración nueva. No cambia datos.

**Contexto.** Dos huecos de la revisión E4a (sonda `contabilidad-7` de
`docs/dueno/informes/revision-2026-10-29/`). F-281: el cierre del ejercicio
(`acct_close_year` v1) se arma con diciembre abierto; si después se aprobaba
algo más de diciembre y se cerraba el mes, esos resultados quedaban fuera
de 3.3 y el cierre no se podía rehacer («Ese ejercicio ya tiene su asiento
de cierre»): el año siguiente arrastraba un resultado sin cerrar. Cerrar
diciembre no pedía el cierre. F-282: un mes se cerraba con su nómina sin
cerrar o con sus salidas sin aprobar, y diciembre sin las utilidades; al
cerrarlas después, su asiento nacía sin aviso el primer día abierto (la
nómina de julio el 1-ago, las utilidades del año en enero): el gasto en un
mes y el asiento en otro, y la conciliación de nómina sin cuadrar en
ninguno de los dos.

**Decisión.** El orden de cada mes y del año lo exige la base:
- **Un mes no cierra con su nómina sin cerrar** (en borrador, revisada o
  aprobada) **ni con salidas del mes en borrador o revisadas**
  (`acct_set_period_status` v2). Una nómina es de todo el negocio: cuenta si
  tiene roles de ese RUC o si todavía no tiene ninguno; una salida, si es de
  ese RUC (la foto de la salida o la sucursal de la persona ese día, como su
  asiento). El mensaje dice dónde se resuelve (RRHH → Nómina; RRHH → Anual
  y salidas → Salidas) y que la nómina en borrador se puede borrar.
- **Diciembre**, además: si el RUC lleva contabilidad ese ejercicio
  (`entity_keeps_books`, con su historia) y tuvo nóminas cerradas en el año,
  **no cierra sin las utilidades del ejercicio aprobadas o pagadas** (con
  pérdida, con utilidad líquida 0); y **no cierra con ninguna cuenta de
  resultados con saldo al 31 de diciembre**, cuenta por cuenta (no el neto:
  un ingreso y un gasto iguales también quedarían fuera de 3.3). El mensaje
  dice cuántas cuentas y el resultado sin cerrar.
- **El cierre del ejercicio se rearma como complemento**
  (`acct_close_year` v2): los saldos incluyen los cierres ya aprobados, así
  que lo que nace es solo lo que faltaba («Cierre del ejercicio AAAA
  (complemento)»); sin nada que cerrar, «ya está completo». Si lo que falta
  suma cero, el asiento va sin la línea del resultado (una línea en cero no
  se puede guardar; la v1 fallaba ahí con el error de Postgres).
- **Un asiento automático que no puede ir a su fecha lo dice**
  (`acct_sync_source` v2): si su mes ya cerró o es anterior al inicio de los
  libros, nace el primer día abierto, como antes, con el aviso «Este origen
  es del DD/MM/AAAA, pero ese mes ya está cerrado en los libros: su asiento
  va el DD/MM/AAAA, el primer día abierto» (sin datos personales). El
  asiento junta los avisos y Asientos los muestra.

El orden del año queda: aprobar todo diciembre → (si toca) liquidar y
aprobar las utilidades → armar y aprobar el cierre del ejercicio (y su
complemento, si entró algo más) → cerrar diciembre. Mientras diciembre no
cierre, enero tampoco (los meses cierran en orden).

**Norma.** Código del Trabajo art. 97 (el 15 % de las utilidades líquidas)
y art. 105 (se liquidan hasta el 31 de marzo y se pagan en quince días):
la participación es gasto del ejercicio en que se ganó la utilidad, y su
asiento va al 31 de diciembre. LRTI art. 7 (el ejercicio impositivo es
anual, del 1 de enero al 31 de diciembre) y art. 20 (contabilidad por
partida doble que determine «los resultados imputables al respectivo
ejercicio impositivo»); texto del SRI con última reforma del 1-abr-2026,
consultado el 3-nov-2026. MDT-2023-140 art. 13: una persona natural no
obligada a llevar contabilidad no reparte utilidades (por eso la puerta de
las utilidades mira `entity_keeps_books`). El detalle, con las citas, está
en `docs/dueno/informes/revision-2026-10-30/contabilidad-segunda-revision.md`.

**Desviaciones del plan, y por qué.**
- **Las puertas de la nómina y de las salidas van antes de pasar el mes a
  borradores**, no después de «por clasificar»: cerrar la nómina crea un
  borrador nuevo, así que avisarlo primero ahorra una vuelta.
- **La puerta de diciembre mira cada cuenta, no el neto:** con el neto, una
  venta y un gasto tardíos iguales dejaban cerrar diciembre con dos cuentas
  de resultados con saldo (un mutante de la prueba lo mostró).
- **El complemento que suma cero va sin la línea del resultado:** el plan no
  lo veía; sin esto, armarlo fallaba con el error de la restricción de
  `journal_lines`.
- **La nómina cuenta por RUC:** el plan pedía cualquier nómina sin cerrar
  del mes; una de otro RUC con roles solo de ese otro no frena a este.

**Descartado.**
- Bloquear en RRHH la creación de una nómina o una salida de un mes cuyos
  libros ya cerraron: es de RRHH y queda como mejora (el asiento ya avisa).
- Pedir el cierre del mes en Activos (la depreciación también va al último
  día del mes): el frente de Activos lo trabaja aparte; el aviso nuevo ya lo
  muestra si pasa.
- Pasar solo el resultado de 3.3 a 3.2 al abrir el ejercicio: lo hace el
  contador con un asiento manual del 1 de enero (manual del dueño).

**Consecuencia.**
- En la base del dueño (RIMPE popular, sin contabilidad obligada, sin
  nóminas) la puerta de las utilidades no se activa; la del cierre del
  ejercicio sí, en enero de 2027, al cerrar diciembre de 2026. Ningún mes
  cerrado cambia.
- `sembrar-operacion.sql`, al cerrar un diciembre, arma y aprueba el cierre
  del ejercicio antes (sin eso, una siembra que cruza el fin de año ya no
  cierra diciembre: lo mostró la sonda del 24-nov-2025 al 8-ene-2026).
- Pruebas: ninguna existente cambia. Nueva: `verificar-contabilidad.sql` §15
  (las puertas, el complemento con su línea y el que suma cero, la
  numeración, el balance sin resultado abierto, la nómina y la salida de
  otro RUC y el aviso de la fecha movida, que no se repite) y
  `contabilidad-recontra.test.ts` (cada función es la anterior con su
  cambio; permisos iguales). Sin la migración, §15 falla, y también con
  quince mutantes. Dos los pidió la verificación adversaria: la puerta de
  diciembre con el saldo de solo diciembre y el cierre con los saldos del
  último mes. Para atraparlos, §15 aprueba una venta de marzo antes de
  cerrar enero a noviembre: el cierre la lleva (−810,57 al resultado) y la
  puerta mira el ejercicio entero.
- **Cómo se revierte:** una migración nueva con `acct_close_year` v1
  (`20261013120000:1874`), `acct_set_period_status` v1
  (`20261013110000:1301`) y `acct_sync_source` v1 (`20261013120000:421`).

## D103 · Los sueldos viven solo en RRHH, también en los datos de prueba

**Estado.** Tomada el 3-nov-2026 en el lote 2b, frente «Contabilidad
recontra revisada», por la respuesta 14 del dueño del 30-oct («que no se
duplique; todo de la mano: si en RRHH está un dato, en el otro lado se ve
ese dato»). Sin migración: cambia el sembrador (`scripts/sql/sembrar-operacion.sql`).
Espera la corrida completa de E11. Reversible.

**Al integrar el lote 2b (4-nov).** La primera parte de D96 (frente «Restos
de pruebas y el sembrador») tomó la misma regla en paralelo: las dos ramas
quitaban del sembrador las mismas líneas (el gasto y su clasificación), así
que quedó un solo cambio, con un comentario que cita D96 y D103. Las dos
decisiones se conservan con su número porque cada una trae lo suyo: D96, la
limpieza de la base del dueño (`limpiar-restos-de-pruebas.mjs` lo anula con
`void_expense`); D103, la prueba de la conciliación
(`verificar-sembrador-contabilidad.sql` §3b).

**Contexto.** F-285: el sembrador de datos de prueba llevaba «PRUEBA ·
Sueldos del personal» (2 100,00 al mes, día 28) como gasto fijo y lo
clasificaba a `payroll_salaries` (5.2.01), contra F-212 (los sueldos van
solo en RRHH → Nómina). En Contabilidad → Conciliaciones la fila de nómina
mostraba 2 100,00 de «otros gastos de personal» frente a una nómina de 0
cada mes, y con nóminas reales los sueldos se contarían dos veces (en
Finanzas también: F-305). En la base del dueño ese gasto
(`a35e5dd3…`, desde el 1-jul-2026) tiene asientos aprobados a 5.2.01 en
julio, agosto y septiembre (6 300,00), con esos meses cerrados.

**Decisión.**
- El sembrador ya no siembra ese gasto ni su clasificación a
  `payroll_salaries`: el restaurante de prueba no tiene sueldos en sus
  libros ni en Finanzas mientras no tenga nóminas cerradas (el sembrador no
  siembra nóminas). El comentario del sembrador lo dice (antes citaba
  `docs/43` §6, que no habla de sueldos).
- En una base que ya lo tenga (la del dueño), el camino es anularlo
  («fue un error», `void_expense`): la siguiente generación revierte lo
  aprobado con la fecha de la anulación o el primer día abierto (D70), sin
  borrar ningún asiento aprobado (pregunta 62). Lo hace el orquestador en
  la limpieza de restos de pruebas (preguntas 51 y 62), con respaldo antes;
  este frente no cambia la base.

**Descartado.**
- Sembrar una nómina cerrada de los empleados de prueba (lo que sugería
  F-285): la nómina pide fichas, parámetros legales y su flujo de cuatro
  ojos; es un trabajo de RRHH aparte, y los datos de prueba no necesitan
  sueldos para enseñar Contabilidad.
- Renombrar el gasto como otra cosa que no sea sueldo: inventaría un gasto
  que el restaurante de prueba no tiene.

**Consecuencia.**
- Finanzas y los libros de una siembra nueva bajan 2 100,00 al mes de
  gastos fijos; las suites del sembrador comparan con la fórmula calculada
  desde las tablas, así que ninguna aserción existente cambia.
- Prueba nueva: `verificar-sembrador-contabilidad.sql` §3b, sin nóminas
  sembradas ningún gasto de personal en la conciliación de cada mes (con el
  sembrador de antes falla: `other_books` 2 100,00 en febrero de 2025).
- **Cómo se revierte:** volver a poner la fila y su clasificación en
  `sem_expenses` y `sem_classify` (y quitar §3b).

## D104 · La depreciación tiene su propio grupo del plan de cuentas

**Estado.** Tomada el 3-nov-2026 en el lote 2b, frente «Contabilidad
recontra revisada»: la opción recomendada de la pregunta 24 del PDF
(F-286), con la autorización completa del dueño del 30-oct; la pregunta
sigue abierta para el contador, que puede moverla o renombrarla. Migración
`20261030165000`; espera la corrida completa de E11. Reversible.

**Contexto.** `asset_seed_accounts` (G15b) sembró la cuenta del rol
`depreciation_expense` como 5.2.11, hija de 5.2 «Gastos de personal». Los
estados financieros la agrupaban bien (por sección), pero en el plan de
cuentas, el mayor y cualquier lectura por grupo la depreciación salía como
gasto de personal. En la base del dueño esa cuenta tiene tres líneas
aprobadas (2 261,22, julio a septiembre de 2026).

**Decisión.**
- Un grupo nuevo, **5.4 «Depreciaciones y amortizaciones»** (de gasto, sin
  movimientos, sección «gastos de operación»), con **5.4.01 «Depreciación
  de propiedad, planta y equipo»** y el rol `depreciation_expense`
  (`asset_seed_accounts` v2).
- **La cuenta que ya existe se traslada**, en cada negocio cuyo rol está en
  5.2.11 bajo 5.2: la misma cuenta cambia de código y de madre (5.4 se crea
  si falta; si 5.4 ya existe y recibe movimientos o no es de gasto, no se
  toca). Es lo que el contador podría hacer en Plan de cuentas; las líneas
  de los asientos apuntan a la cuenta por su id, así que ningún asiento
  aprobado cambia de cifra, solo el código con que se ve.

**Norma.** En el desglose de los gastos por su naturaleza (NIIF para las
PYMES, párrafo 5.11 a), la Taxonomía NIIF para las PYMES de la Fundación
IFRS (Taxonomía NIIF ilustrada, noviembre de 2021, ifrs.org, consultada el
3-nov-2026) separa «Gastos por beneficios a los empleados» de «Gasto por
depreciación y amortización», cada uno con la referencia 5.11 a. El texto
del párrafo 5.11 no se leyó (la norma completa pide registro en ifrs.org):
queda «por verificar» en el informe de la segunda revisión.

**Descartado.**
- Moverla a 5.3 «Otros gastos de operación»: la mezclaría con los gastos
  que se pagan; un grupo propio deja sitio a la amortización de intangibles.
- Crear una cuenta nueva y dejar la vieja: los asientos aprobados seguirían
  en 5.2.11.

**Consecuencia.**
- En la base del dueño, el Plan de cuentas, el Libro diario, el Mayor y los
  CSV muestran 5.4.01 en lugar de 5.2.11, también en los meses cerrados; las
  cifras no cambian. Un CSV ya descargado conserva el código viejo.
- Pruebas: ninguna existente cambia (las suites miran el rol, no el
  código). Nueva: `verificar-contabilidad.sql` §16 (el rol en 5.4.01 bajo
  5.4, sembrar otra vez no cambia el plan, los estados la suman en los
  gastos); sin la migración falla, y también con dos mutantes (sin el
  traslado; la siembra con 5.2.11).
- **Cómo se revierte:** desde Plan de cuentas (5.4.01 vuelve a 5.2.11 bajo
  5.2) o con una migración que lo haga, y `asset_seed_accounts` v1
  (`20261013140000:1045`).

## D105 · La base dice la verdad de B4 y B5: CHECK de rango en toda columna numérica con rango e índice en toda clave foránea (salvo `tenant_id`)

**Estado.** Tomada el 3-nov-2026 en el frente E9 del lote 2b («La base:
índices, rangos y permisos por omisión»), con la autorización que el dueño
dio para decidir lo técnico. Migración `20261030170000` (§3 y §4); espera la
corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** La revisión E5 del 29-oct encontró que dos reglas de `docs/00`
decían ✅ sin serlo. B4: 123 de las 295 columnas numéricas no generadas de
`public` no tenían CHECK, entre ellas los montos de la factura y de la
nómina (F-359). B5: 158 de las 334 claves foráneas de `public` no tenían un
índice que empezara por sus columnas (F-358); sin él, borrar o cambiar la
fila madre (un usuario de Auth que se retira, una factura, un turno de caja)
recorre entera la tabla hija. Antes de decidir se leyó, función por función
(`sql:vigente`), el código que escribe cada columna, y se miraron en la base
del dueño los mínimos y los máximos de cada una (todos dentro de su rango).

**Decisión.**
- **B4.** Cada columna numérica con un rango que su código cumple lleva el
  CHECK `<tabla>_<columna>_range`: son 78 (los montos de la factura y de la
  nota de crédito y de sus líneas; la nómina: días pagados entre 0 y 31, lo
  ganado, lo que grava, la retención y los totales; las liquidaciones; las
  utilidades y el salario digno; las alertas de caja; el precio de un extra
  y el servicio de un plato devuelto; los contadores; el orden de las listas;
  y el ejercicio de la numeración contable, entre 2000 y 2100, como los
  activos). Entra NOT VALID y se valida con protección: si una base trae
  filas fuera de rango, queda NOT VALID (protege lo nuevo) y la migración
  avisa con un WARNING en vez de cortar la cadena.
- No llevan CHECK, con su porqué: las que admiten negativo por diseño
  (`payroll_slips.net`, el neto negativo es un estado bloqueado;
  `payroll_slips.employer_cost` y `payroll_lines.amount`, porque la
  liquidación de un décimo es pagado menos provisionado, D68;
  `employee_terminations.net`; `cash_sessions.difference` y `float_gap`;
  `inventory_movements.total_cost`; `order_events.total`, los ajustes;
  `order_item_modifiers.quantity_delta`, quitar un ingrediente); las 11
  identity, que genera la base; `online_payments.provider_tx_id`, un id de
  PayPhone, y, para el ciclo siguiente, las 24 de activos e impuesto diferido
  (`asset_*`, `asset_counts`, `deferred_tax_ledger`), porque el lote 2a
  cambia las funciones que las escriben.
- **B5.** Toda clave foránea de `public` sin un índice que empiece por sus
  columnas recibe `<tabla>_<columnas>_idx`, salvo las `tenant_id → tenants`
  (56): hay un solo negocio por base, nadie lo borra ni le cambia el id, el
  índice no filtraría nada y costaría en cada escritura; donde una consulta
  lo necesita, los compuestos ya empiezan por `tenant_id`. La regla se aplica
  sobre el catálogo al migrar: en la base del dueño crea 102 índices, la lista
  va en la cabecera de la migración.
- `verificar-indices-rangos-y-permisos.sql` §3 y §4 son la puerta: falla si
  una de las 78 pierde su CHECK o queda NOT VALID, si una columna numérica
  nueva llega sin CHECK y sin su porqué en esta decisión, o si una clave
  foránea nueva llega sin índice.

**Descartado.**
- Indexar también `tenant_id`: 56 índices que no filtran.
- Una lista a mano de «las tablas que crecen»: subjetiva y sin prueba.
- Pasar B4 y B5 a 🟡 con la lista y no arreglarlo.
- Validar sin protección: una fila vieja fuera de rango en producción
  tumbaría la cadena de migraciones.
- Escribir los 102 índices como sentencias sueltas (lo que proponía el
  diseño): si una migración anterior quitara o renombrara una de esas
  columnas, la sentencia fallaría y cortaría la cadena; la regla sobre el
  catálogo hace lo mismo hoy, alcanza también las claves foráneas del lote
  2a (como `competitor_profiles.updated_by`) y deja la lista a la vista en
  la cabecera.
- Dejar sin CHECK `order_item_modifiers.price_delta` y
  `order_adjustments.service_share` (el diseño las daba por «negativas» o
  «por verificar»): `create_order` pone el precio del extra (CHECK >= 0) o 0,
  `move_reservation_item` lo copia, y el servicio de un plato devuelto es
  `order_service_share` (>= 0) o `greatest(…, 0)` en `order_remove_item`.

**Consecuencia.**
- Nada cambia en lo que hoy hace la base: las 93 suites que se pueden
  preparar (las cinco del sembrador usan `\gset` y no se ensayaron; lo que
  siembran se revisó leyéndolo) dan lo mismo con y sin la migración, salvo la
  nueva, y las nueve que fallan en los dos casos por F-365 y D82 fallan igual
  bloque por bloque (ensayo con rollback sobre la base del dueño del 3-nov).
  Un valor fuera de rango que antes entraba ahora
  da 23514 («Alguno de los datos no cumple las reglas…» en el panel). En el
  editor de un plato, el orden ya no acepta un número negativo: el campo lleva
  `min={0}`, como los demás números del editor.
- Un caso extremo que antes guardaba un número negativo ahora lo rechaza la
  base: el reparto de utilidades suma el residuo de centavos a quien más
  recibe, y con un 10 % de unos pocos centavos repartido entre varias personas
  con los mismos días ese ajuste puede dejar −0,01 (sonda con rollback del
  3-nov con la misma aritmética de `profit_sharing_compute`: 0,03 entre cinco
  da −0,01, 0,01, 0,01, 0,01 y 0,01); con D105 el cálculo falla en vez de
  guardarlo (anotado para su propio arreglo).
- La migración toma, dentro de su transacción, bloqueos exclusivos breves en
  las tablas de los CHECK y de escritura en las de los índices: va en una
  ventana tranquila y, si choca con otra sesión (en el ensayo pasó con otros
  ensayos a la vez), se repite tal cual (es idempotente).
- No cambia ninguna prueba existente. Prueba nueva:
  `verificar-indices-rangos-y-permisos.sql` §3 (cada CHECK es el de esta
  decisión y está validado; ninguna otra numérica queda sin CHECK ni porqué;
  un valor fuera de rango no entra, también sin disparadores) y §4 (ninguna
  clave foránea sin índice, salvo `tenant_id`); sin la migración fallan, y
  mueren seis mutantes (falta un CHECK, sin validar, un rango flojo, una
  columna nueva sin CHECK, sin índices y la mitad de los índices).
- **Cómo se revierte:** en una migración nueva, `alter table … drop
  constraint if exists <tabla>_<columna>_range` y `drop index if exists
  <tabla>_<columnas>_idx` por nombre; no cambia datos.

## D106 · `anon` no recibe nada por omisión: ni secuencias ni lectura sin policy

**Estado.** Tomada el 3-nov-2026 en el frente E9 del lote 2b («La base:
índices, rangos y permisos por omisión»), con la autorización que el dueño
dio para decidir lo técnico. Migración `20261030170000` (§1 y §2); espera la
corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** D55 cerró la escritura de `anon` y dejó dos cosas para E9. Los
privilegios por omisión de `postgres` en `public` le dan `anon=rwU` a cada
secuencia nueva, y las 11 secuencias de la base lo tenían: `anon` podía
avanzarlas o fijarlas (`nextval`, `setval`) desde cualquier SQL que corriera
con su rol. Las 11 son de columnas `identity always`, que no exigen
privilegio sobre su secuencia al rol que inserta (sonda con rollback del
3-nov sobre la base del dueño), y `anon` no inserta en ninguna tabla desde
D55. Además, los mismos privilegios por omisión le dan SELECT a toda tabla
nueva: `anon` tenía SELECT en 14 tablas, y en 8 ninguna policy lo incluía a
él ni a PUBLIC (`expenses`, `inventory_items`, `order_events`, `order_items`,
`profiles`, `purchases`, `receipt_cleanup_queue` y `recipes`; F-374 lo vio
en la cola de comprobantes). La RLS le daba cero filas: el privilegio no
servía y bastaba una policy mal escrita para abrirlas. Verificado antes de
decidir: nada lee esas 8 tablas con la clave pública (el panel y la cuenta
del cliente lo hacen con sesión, la carta pública no las incluye y el tiempo
real escucha `orders` y `panel_access_signals`); las 20 funciones que
ejecuta `anon` son `SECURITY DEFINER` salvo `is_translations`, que no lee
tablas; ninguna policy de `storage.objects` para `anon` las mira, ni las
Edge Functions las leen con la clave pública.

**Decisión.**
- Ninguna secuencia de `public` le da nada a `anon` (ni a PUBLIC), y los
  privilegios por omisión de `postgres` en `public` ya no se lo dan a las
  secuencias nuevas. `authenticated` y `service_role` no cambian.
- `anon` no tiene SELECT (de la tabla ni de una columna) en una tabla de
  `public` que ninguna policy permisiva de lectura (SELECT o ALL) le abre a
  él o a PUBLIC; hoy, las 8 de arriba. Las 6 de la carta lo conservan. Los
  privilegios por omisión de `postgres` en `public` ya no le dan SELECT a
  las tablas nuevas: una tabla que la web lea nace con su policy para `anon`
  y `grant select … to anon` en la misma migración.
- `scripts/verificar-privilegios.mjs` falla si una secuencia de `public` le
  da algo a `anon`, si `anon` puede leer una tabla sin una policy de lectura
  para él o para PUBLIC (sin lista de excepciones: la excepción es la propia
  policy) o si los privilegios por omisión vuelven a darle SELECT en las
  tablas o algo en las secuencias.

**Descartado.**
- Revocar solo `receipt_cleanup_queue`, la que vio F-374: las otras siete
  son iguales y, con el privilegio por omisión, volvería a pasar en cada
  tabla nueva.
- Tocar `authenticated`: su SELECT lo usa el panel y la RLS decide las
  filas; sus privilegios sobre las secuencias tampoco se usan (identity),
  pero no están en el alcance de este frente.
- Tocar los privilegios por omisión de `supabase_admin` (ni en `public` ni
  en `storage`): `postgres` no los puede cambiar y solo rigen lo que crea la
  plataforma.

**Consecuencia.**
- Ninguna pantalla cambia. Para `anon`, una lectura de esas 8 tablas por
  PostgREST pasa de «200 y cero filas» a 42501, como `orders`
  desde D51.
- Cambia una prueba existente, citando esta decisión: `verify:schema` §1
  pedía «200 y cero filas» a `anon` en 7 de esas tablas (`order_items`,
  `profiles`, `inventory_items`, `purchases`, `recipes`, `expenses` y
  `order_events`) y ahora pide 42501, como a `orders`; lo que prueba («anon
  no lee esta tabla») no cambia. Las suites SQL que exigen «`anon` sin
  SELECT» en otras tablas siguen en verde, y `verificar-personalizacion.sql`
  sigue viendo que `anon` lee `menu_item_allergens` (tiene su policy).
- Prueba nueva: `verificar-indices-rangos-y-permisos.sql` §1 y §2 (sin la
  migración fallan; cinco mutantes mueren) y las tres puertas nuevas de
  `verify:privileges` (contra la base del dueño de hoy fallan con justo las
  11 secuencias, las 8 tablas y los dos privilegios por omisión; con la
  migración, en una sesión que se deshace, no queda nada).
- **Cómo se revierte:** una migración nueva con `grant usage, select, update
  on all sequences in schema public to anon`, `grant select on` las 8 tablas
  `to anon` y `alter default privileges for role postgres in schema public
  grant usage, select, update on sequences to anon` y `… grant select on
  tables to anon`; no cambia datos.

## D107 · Lo que solo usan las pruebas sale de `lib/`, y `knip --production` lo vigila en `npm run check`

**Estado.** Tomada el 4-nov-2026 en el frente x1 del lote 3 («Limpieza del
código muerto», E8a), con la respuesta del dueño a la pregunta 57 («el
código que solo usan las pruebas se mueve a `tests/`»;
`docs/dueno/informes/revision-2026-10-29/preguntas.md`, pregunta 57, y
`decisiones.md` §13). Espera la corrida completa sobre una base nueva
(E11). Reversible con `git revert` de los commits del frente.

**Contexto.** F-354, F-355, F-356 y F-361 (`docs/41`). `knip.json` tomaba
`tests/**/*.ts` como entrada y excluía los tipos: todo lo que una prueba
importaba contaba como usado, y `npm run dead-code` salía «sin hallazgos»
con 1 343 líneas de `lib/demo` que la app ya no usa y unas 30 exportaciones
que solo usaban las pruebas. `knip --production` no servía: sin entradas
marcadas con «!» daba 11 dependencias falsas. Con las entradas de
producción marcadas encuentra 7 archivos, 36 exportaciones y 5 tipos; sin
`lib/demo`, que queda fuera del análisis de producción (D107.7), 31
exportaciones y 5 tipos (medido el 4-nov). El temor de F-354 (que borrar dejara la cobertura de
`lib/` bajo el umbral) ya no vale con la cifra del 4-nov (69,37 % de
sentencias, umbral 65), pero la limpieza empieza igual por las pruebas de lo
puro vivo que no tenía ninguna.

**Decisión.**
- **(D107.1) Lo que la app no usa y no es oráculo de nada se borra con sus
  casos de prueba:** `lib/demo/{plan,orders,baskets,calendar,expenses,people,payments}.ts`
  y `tests/unit/demo-plan.test.ts`; `ingredientPrice` y `roundToPack` con
  sus constantes; `Rng.int`, `chance` y `poisson`; `detailsError`,
  `cartCountOf`, `adminDetailsError` y `checkoutFormError` con sus tipos;
  `toExplorerParams`; `daysBetween` de `lib/utils.ts`; `MODULE_PHASES`
  (D113 lo dejaba «como referencia»: la fase de cada módulo sigue en
  `docs/21` y en el historial de git); los tipos `OrderEvent`,
  `PendingReason` y `ProfileList`; y `DEFAULT_ERROR_MESSAGE`. Antes de
  borrar, cada regla que la app sí aplica en `guided-order-pure` o
  `panel-order-pure` y que no tenía prueba allí pasa a una prueba del
  módulo vivo.
- **(D107.2) Los gemelos** (reglas que manda la base o un archivo, escritas
  otra vez para comprobarlas) **se mueven a `tests/unit/oraculos-{sri,vigilante,pedido}.ts`**,
  o a la única prueba que los use, sin cambiar sus aserciones:
  `accessKeyCheckDigit`, `isValidAccessKey` e `invoiceAmounts` (gemelos de
  `sri_access_key_check_digit` y `prepare_invoice`); `quoteForDistance`
  (gemelo de la tarifa de `create_order`); el dígito verificador de la
  cédula (`cedulaCheckDigit`, escrito de nuevo y por separado de
  `isValidCedula`); `dignifiedWage`, `iessContribution` y
  `personalExpenseCap`; `decodeRoToken`; `belowQuery` (gemelo de
  `globals.css`); y `EMPTY_HISTORY_FILTERS` (un valor esperado). `docs/43`
  los nombra como oráculos, junto a `lib/csp.ts` (lo escribe el frente de
  documentación del mismo lote).
- **(D107.3) Una envoltura de una línea sobre una función viva sale de
  `lib/`** y la prueba la redefine como ayudante: `isValidBusinessHour`
  (`invalidHourPart(h) === null`) y `normalizeNorm`
  (`findNorms(normalizeText(t))[0]`). La prueba que comparaba la envoltura
  con la función viva («es la misma regla que valida el día»,
  `campos-del-panel.test.ts`) se borra porque queda tautológica.
- **(D107.4) Lista cerrada de excepciones con JSDoc.** `@internal` (knip
  `--production` no las cuenta): `getCart` (lee el estado privado del
  carrito), `detectOnPage` (entra a `detectInText`, que es privada) y
  `PANEL_BLOCKING_REASONS` (la regla de la puerta de idiomas del panel,
  que solo hace cumplir `i18n.test.ts`). `@public`: `runDishQueue`,
  `addSummaries` y `queueOutcome` (los usa `DishTranslationProvider.tsx`
  con `import()` dentro de `Promise.all`, un camino que knip no sigue).
  Agregar otra pide enmendar esta decisión, y
  `tests/unit/knip-etiquetas.test.ts` falla si aparece una etiqueta fuera
  de la lista o si una de la lista ya no está.
- **(D107.5) Las reexportaciones sin uso se quitan** (`AUDIT_ACTIONS` de
  `audit-pure`; `protect`, `restore`, `sameMarkers` y `TranslationRoute` de
  `lib/translate/index.ts`; `formatMonthName` de `lib/utils.ts`;
  `PeriodComparison` de `lib/finance.ts`). Las pruebas importan del módulo
  de origen.
- **(D107.6) `knip.json`:** `$schema` de knip 6; las entradas y el
  `project` de producción con «!»; `tests/**/*.ts` como entrada sin «!»;
  `lib/ai/*.ts!` como entrada de producción, porque corren también como
  copia en las Edge Functions, que knip no ve (Deno y `npm:`); `i18n/` en
  el `project`; `!lib/demo/**!` (la negación con «!» solo rige en
  producción: en el modo normal `lib/demo` se sigue analizando); sin
  `"exclude": ["types"]`; `ignoreExportsUsedInFile: true`. `npm run
  dead-code` es `knip && knip --production`, así que lo corren `npm run
  check`, la CI y Jenkins.
- **(D107.7) `lib/demo` conserva `recipes.ts`** (`scripts/sembrar-operacion.mjs`),
  **`locations.ts`** (`scripts/verificar-esquema.mjs`) **y `rng.ts`**, que
  ahora guarda `DEMO_CLIENT_REF_PREFIX`. Es utilería de las semillas y de
  `verify:schema`, no producto: queda fuera del análisis de producción de
  knip y dentro del normal.
- **(D107.8, F-361) `npm run check` corre al final `audit:deps:check`**
  (`auditar-dependencias.mjs --sin-red-avisa`). Si npm dice que la petición
  no llegó por la red («request to … failed, reason: …» con ENOTFOUND,
  EAI_AGAIN, ECONNREFUSED, ECONNRESET, ETIMEDOUT o ENETUNREACH, o «network
  timeout at: …»), avisa «sin red» y sale 0. Cualquier otro fallo sigue
  saliendo con 2, y un aviso alto o crítico, con 1. La CI la corre sin la
  bandera y sigue fallando cerrado.

**Pruebas.**
- Las pruebas cambian solo por la ruta de importación o por el lugar del
  ayudante; se borran solo los casos de código borrado o tautológicos;
  ninguna aserción sobre código vivo cambia. Si una falla tras un
  movimiento, se busca la causa en el código («las pruebas no se ajustan»).
- Nuevas: las de lo puro vivo sin prueba (`finanzas-perdidas`,
  `contabilidad-origenes`, `vigilante-dias-habiles`), las reglas vivas del
  pedido que solo probaban los validadores viejos
  (`validaciones-vivas-del-pedido`), la lista cerrada de etiquetas
  (`knip-etiquetas`) y la lectura del fallo de red de npm
  (`auditar-dependencias`).
- Guardas de lo que se juntó en el mismo frente: un solo botón de CSV
  (`un-solo-boton-csv`), un día en milisegundos escrito una vez
  (`un-solo-dia-en-ms`) y la web pública sin los servicios del panel
  (`web-publica-sin-servicios-del-panel`, W6). Cada lista de excepciones
  avisa si una ya no hace falta.
- La puerta es `npm run dead-code` en sus dos modos, en 0.

**Descartado.**
- Bajar el umbral de vitest.
- `ignoreIssues` por archivo: oculta todo el archivo.
- Marcar todo `@internal`.
- Meter `supabase/functions` en knip: Deno y `npm:` no se resuelven.
- `ignoreExportsUsedInFile` solo para los tipos: da 128 hallazgos, en su
  mayoría constantes y funciones vivas dentro de su módulo que las pruebas
  fijan.
- Mover `DEMO_CLIENT_REF_PREFIX` a `tests/`: el plan lo deja en `rng.ts`.

**Consecuencia.**
- Una exportación nueva que solo use su prueba hace fallar `npm run check`
  (`knip --production`): se borra, va a `tests/` o se justifica aquí.
- El modo normal deja de ver dos cosas que el `knip.json` anterior sí
  revisaba: las exportaciones de `lib/ai/*.ts`, que ahora son entrada en los
  dos modos (knip no revisa lo que exporta una entrada), y las que solo se
  usan dentro de su archivo (`ignoreExportsUsedInFile`; antes se marcaban,
  salvo los tipos, que se excluían). Medido el 4-nov con la configuración
  final: sin `ignoreExportsUsedInFile`, el modo normal da 96 tipos y
  ninguna otra exportación; con `--include-entry-exports`, el modo normal no
  da ninguna exportación de `lib/ai`, y `--production` da 25 sin importador
  de Node: 24 las usan las Edge Functions, y la reexportación de
  `rejectedRow` en `lib/ai/weekly.ts` solo la usa `ia-historial.test.ts`
  (queda para quien cambie los espejos de la IA).
- Sin el generador de R37 ya no hay cómo volver a armar esa semilla (B5 la
  reemplazó con F-18). La copia queda en git: `lib/demo/plan.ts`, último
  commit `72438fc9`.
- `npm run check` tarda unos 48 s más con red (la auditoría).
- **Cómo se revierte:** `git revert` de los commits del frente; lo borrado
  vuelve del historial y `knip.json` vuelve a su versión anterior.

## D108 · Las RPC del navegador pasan por una sola puerta tipada (`lib/services/rpc.ts`)

**Estado.** Tomada el 4-nov-2026 en el frente x2 del lote 3 («Una sola capa
de servicios, tipada», E8b del plan maestro), con la autorización que el
dueño dio para decidir lo técnico. Sin migración ni cambio en la base; espera
la corrida completa sobre una base nueva (E11), porque toca medio panel.
Reversible.

**Contexto.** F-357 (revisión E5, 29-oct), verificado otra vez el 4-nov en
`68c0a3bd`:
- `ServiceResult` estaba definido 5 veces (`content.ts`, `delivery.ts`,
  `inventory.ts`, `loyalty.ts` y `settings.ts`, en `lib/services`).
- 13 servicios tenían copiado un `call(fn: string, args: Record<string,
  Json>)` privado.
- Había 15 conversiones del nombre de la RPC a uno cualquiera (`fn as
  "<nombre>"`) y 23 `as never`. De esos 23, 17 apagaban los argumentos de una
  RPC: 15 en `lib/services` y 2 en lecturas del servidor (`lib/rrhh.ts` y
  `lib/finance-advanced.ts`). Los otros 6, de componentes, no tocan RPC.
- Con el nombre como texto y los argumentos convertidos, `tsc` aceptaba
  cualquier nombre y cualquier argumento: una RPC renombrada o un `p_reason`
  obligatorio nuevo se descubría en producción.
- Las RPC de esas llamadas ya están en `lib/database.types.ts` y devuelven
  jsonb (las de los 7 servicios que cambian, las de `strongRpc` y las de
  `authorizedRpc`, revisadas por `tsc`; las 75 de los 6 que esperan, por
  nombre): no hace falta ningún tipo escrito a mano.

**Decisión.**
1. `lib/services/rpc.ts` exporta `callRpc(fn, args)`, con el cliente del
   navegador, y `rpcWith(client, fn, args)`, con el cliente que recibe.
   - `fn` es un `JsonRpcName`: una RPC de `public` de los tipos generados que
     devuelve jsonb (una que devuelve un número, un booleano o filas no
     compila).
   - `args` es exactamente su `Args` (`RpcArgs<F>`).
   - Devuelven `ServiceResult`, con la respuesta y el error tal cual. El
     único cast es `data as RpcResult`, comentado: el generador escribe jsonb
     como `Json` y la forma `{ok, …}` es el contrato del proyecto.
   - No atrapan errores: si el cliente lanza, decide quien llama (por
     ejemplo, `withStrongAuth` responde `network`).
2. `ServiceResult<T = RpcResult>` y `failureMessage` viven solo en `rpc.ts`.
   `settings.ts` los reexporta para los 89 archivos del código que los
   importaban de ahí (9 de ellos, los servicios que cambian aquí, ya los
   importan de `rpc.ts`) y para `servicios-configuracion.test.ts`, que no se
   ajusta; el código nuevo los importa de `rpc.ts`.
3. `strongRpc` y `authorizedRpc` (con el tipo `AuthorizedRpcName`, las mismas
   10 RPC) se apoyan en `rpcWith` y quedan tipados igual: sus 25 llamadas
   (también las de `branches.ts` y `sri.ts`) se revisan sin editar esos
   archivos.
4. Ninguna llamada a una RPC desde `lib/services` apaga sus tipos: ni
   `as never`, ni el nombre convertido, ni el nombre como texto suelto. Si una
   RPC no está en los tipos, se corre `npm run types:gen` o, sin base, se
   escribe con la forma del generador, como en el lote 1 (después
   `types:gen` coincidió con lo escrito a mano) y con `asset_year_ready` en el
   lote 4 (`docs/10`); nunca un cast.
5. Dejan su `call()` `accounting`, `assets`, `asset-documents`, `compliance`,
   `customers`, `legal-params` y `roles` (49 llamadas), y Configuración pasa
   sus 4 RPC directas a `callRpc`.
6. Quedan con su `call()`, hasta un pase después del lote 5, `annual.ts`,
   `rrhh.ts`, `rrhh-documents.ts`, `branches.ts`, `cash.ts` y `sri.ts`: son
   las áreas de nómina y de sucursales, que el lote 5 tenía abiertas.
   `tests/unit/rpc.test.ts` los lista y **la lista solo se achica**, como
   `scripts/excepciones-max-lines.json`.

**Descartado.**
- Pasar los 80 importadores que quedan a `rpc.ts`: el mismo resultado, con choque
  seguro con el lote 5 (`components/admin/branches` y `rrhh`) y con los otros
  frentes.
- Un `try/catch` en `callRpc`: cambia lo que pasa hoy, que es que
  `withStrongAuth` responda `network` (`reautenticacion.test.ts`).
- Un genérico para el resultado: sería otro cast sin validar, porque la forma
  la leen los `parse*-pure`.
- `@ts-expect-error` en la prueba: se usa `expectTypeOf` de vitest, que `tsc`
  revisa sin directivas.
- Tipos a mano en `database.types.ts`: no hacen falta y los dos frentes del
  lote 5 editaban ese archivo.
- Pasar a `callRpc` las 88 llamadas `supabase.rpc("nombre")` directas que
  quedan en 34 archivos de `lib/services` (contadas el 4-nov): ya están
  tipadas por supabase-js, porque el nombre es literal y no hay cast; se
  pasan cuando se toque cada archivo.

**Consecuencia.**
- Si cambia la firma de una RPC y se regeneran los tipos, la compilación falla
  en cada llamada que no se actualice.
- C4 de `docs/00` («la capa de datos usa los tipos generados») queda verdadera
  también para las RPC del navegador; su texto lo suma el frente de la
  documentación o el integrador. Sin regla nueva.
- Ninguna pantalla cambia: las RPC se llaman con los mismos dos argumentos,
  la respuesta vuelve tal cual y `failureMessage` es el mismo código. No
  cambia ninguna prueba existente.
- **Cómo se verifica:** `tests/unit/rpc.test.ts` (los tipos, en `tsc`; la
  ejecución con el cliente de mentira, y la guarda sobre `lib/services`), las
  pruebas existentes de estos servicios sin cambios, `npm run check` y la
  corrida de E11.
- **Cómo se revierte:** `git revert` del commit; no hay nada en la base.

## D109 · Números, fechas y montos se escriben como en el idioma del panel, con un solo juego de formateadores

**Estado.** Tomada el 4-nov-2026 en el frente P1 del lote 4 («Números,
fechas y montos como se escriben en español»), con la autorización que el
dueño dio para decidir lo técnico. Migración `20261103120000` (la compra
sugerida); espera la corrida completa sobre una base nueva (E11). Reversible.
Dos puntos quedan para que el dueño los confirme: el signo de los negativos
(«-$15,00») y la compra entera de lo que se cuenta por piezas. El mismo día
se completó con lo que pidió la verificación del frente: los formateadores
que quedaban en `lib/` y en cuatro componentes, la guarda sobre `lib/` y el
espacio del «%» en `es.json`.

**Contexto.** La revisión visual del 3-nov (hallazgos 3, 7, 8, 11, 23, 26,
37, 38, 42, 47, 49, 52, 55, 74 y 82) vio en el panel en español:
«$-15,00» y «$-12.585,77» (Caja, Conciliaciones, Estados); «94.0%»,
«1.3 meses», «0.04× costos», «(72.8%)» (Finanzas); «0.64 kg», «-0.25 kg»
(Inventario); «350g» (Menú); «$3000» en el eje de los gráficos; meses como
«2026-06» y semanas como «2026-10-19»; «28-oct 11:25» junto a «28 oct 2026»
en la misma línea (Facturación); «Desde 22/10/2026» junto a «Desde 22 oct
2026» (Personal y Roles); «1.8», «43.8» (Marketing); «Comprar 59,571
unidad» de pan; «De 0 a 1.5.» (Configuración → IA). Las causas, verificadas
en el código de `integracion/2026-10-29`:
- cifras pintadas tal cual (`{m.quantity}`, `` `${n}%` ``) o con `toFixed`,
  que siempre escribe punto;
- un argumento simple de una frase ICU (`{max}`) sale con `String()`, sin
  formato del idioma;
- los formateadores de `lib/utils.ts` tenían el español por omisión: 103
  llamadas del panel no pasaban el idioma y el panel en inglés salía con
  formato español;
- CLDR de `es-EC` (la etiqueta de `i18n/config.ts`) escribe la moneda
  negativa «¤-#» («$-15,00»; en Node 22, `es`, `es-419`, `es-MX`, `es-CO`,
  `es-PE` y el inglés ponen el signo delante), une día y mes con guion
  («28-oct») y pega el signo de porcentaje («94,0%»);
- cada pantalla armaba lo suyo (`toLocaleDateString` con el código del
  idioma y no su etiqueta, un `Intl.NumberFormat` por componente, un
  `formatMonth` propio en Activos), y también `lib/`: la verificación del
  frente vio `formatPeriod` (la nómina y los periodos, con mayúscula inicial:
  «Octubre de 2026» junto a «noviembre de 2026» de Finanzas, y dentro de una
  frase «Nómina de Octubre de 2026»), `monthName` (gastos), `formatLegalValue`
  (la consola de la plataforma, con «es-EC» fijo y «filas»/«fechas» escritas
  en el código aunque el panel esté en inglés) y los días de la semana y las
  reservas de cuatro componentes.

**Decisión.**
- Un solo juego de formateadores en `lib/format.ts` (que `lib/utils.ts`
  reexporta), y todos piden el idioma
  (sin valor por omisión: TypeScript marca la llamada que lo olvida):
  - `formatMoney`: el signo delante del símbolo («-$15,00»); un monto que al
    redondear da cero no lleva signo; `maxDigits` para un gasto de milésimas.
    `formatMoneyShort`, sin centavos, para el eje de los gráficos («$3.000»).
  - `formatNumber` (decimales sueltos, con mínimo y máximo), `formatBounds`
    (la ayuda «De 0 a 1,5») y `formatQuantity` (hasta tres decimales, como el
    stock; con su unidad separada por un espacio que no se corta: «0,381
    kg», «350 g»; con signo para los movimientos y con decimales fijos para
    la distancia).
  - `formatPercent` para un porcentaje suelto: «94,0 %» en español (la
    Ortografía de la RAE separa el signo de la cifra) y «94.0%» en inglés.
    Una frase traducida que lleva un porcentaje pone ella el signo («{pct} %
    de la meta», como las once que ya lo hacían) y el número llega con
    `formatNumber`. En `messages/es.json` ese «%» va tras el mismo espacio
    que no se corta (U+00A0) que pone `formatPercent`: 36 líneas, una de ellas
    con «100%» pegado. Así hay una sola regla para el signo. Los mensajes que
    manda la base no se tocan aquí.
  - Fechas: `formatShortDate` sin el guion de es-EC («28 oct», como
    `formatDate` y `formatDateKey`); `formatDayKey` largo o corto («mié, 28
    oct»); `formatMonthKey` («jun 2026», «junio de 2026»), el único de los
    meses con su año: lo usan Activos, la nómina y los periodos contables
    (`formatPeriod` delega en él). `formatMonthName` (el mes suelto de un
    gasto anual), `formatWeekdayName` (los días de Configuración → Negocio y
    del pie de la web) y `formatDayMoment` (una reserva del panel: «vie, 23
    oct, 13:00»). Los momentos de una factura usan `formatDate` («28 oct
    2026, 11:25»), y la reserva del pedido guiado también, leída en hora de
    Ecuador como se tecleó.
  - Un mes se escribe en minúscula, como cualquier mes en español, también
    dentro de una frase («Nómina de octubre de 2026»). Cuando el mes es todo
    el título (la nómina abierta, el calendario de obligaciones, el rol
    impreso, el mes de Finanzas), la mayúscula la pone el título con
    `first-letter:uppercase`, como ya hacían el día de Finanzas y el resumen
    del calor: el texto no cambia y la regla vive en un solo lugar.
  - Los valores legales de la consola (`lib/legal-value-pure.ts`) usan
    `formatPercent` y `formatQuantity` (hasta cuatro decimales), y el tamaño
    de una tabla o de una lista de fechas va por clave
    (`admin.platform.value_rows` y `value_dates`). La unidad es la que
    guarda la base.
- Los meses y las semanas se leen como fecha en la pantalla; la clave ISO
  queda en la dirección (`?mes=`, `?semana=`), en `data-month` y en los CSV
  (que siguen con D99).
- La compra sugerida de lo que se cuenta por piezas (las unidades de conteo
  de `lib/purchase-catalog.ts`: unidad, botella, paquete y docena) es entera
  y hacia arriba: nunca queda corta (`inventory_coverage_rows` v4). Lo que se
  pesa o se mide (kg, g, litro, ml u otra unidad) sigue con tres decimales.
  La regla vive en la base: la tabla de Compras, la lista de Contenido y la
  frase de la IA salen del mismo número.
- `tests/unit/formatos-a-mano.test.ts` recorre `app/`, `components/` y
  `lib/`. Falla con `toFixed`, `toLocale*`, un `Intl.NumberFormat` o un
  `Intl.DateTimeFormat` propios (salvo las claves ISO `en-CA`, que no se
  muestran), un «%» pegado a una cifra interpolada o «350g», y con un «%» de
  `es.json` tras un espacio normal o pegado. Cada excepción está en la prueba
  con su motivo: una resta que no se muestra, una escala de CSS, los CSV
  (D99), el monto en texto que se manda a la base, las coordenadas de un
  local, el avance del traductor, el issue del vigilante y dos que quedan
  pendientes (abajo). Al integrar el lote 4 se sumó una más, para el «%»:
  el desplazamiento del carrusel de la portada (`lib/home-categories.ts`,
  D112), un porcentaje de CSS que no se muestra.
- Quedan fuera, anotados como hallazgos nuevos del frente:
  - `formatCap` (`lib/billing-rule-pure.ts`): espeja el mensaje SQL de
    `billing_required_response`, que escribe el tope sin punto de miles;
    cambiarlo pide cambiar los dos.
  - Los textos de la IA en `lib/ai/` (el correo semanal dice «1.20 USD»):
    son espejo de la Edge Function y piden su redespliegue (B10).

**Descartado.**
- Dejar «$-15,00»: es el patrón de una sola región; el panel en inglés ya
  decía «-$16.50». Los paréntesis de los estados financieros, si el contador
  los pide, irían solo en Estados financieros, no en `formatMoney`.
- `{min, number}` en las frases: next-intl formatea con «es» y no con
  `es-EC` (otro separador de miles), y quedarían dos reglas.
- Quitar el «%» de las frases traducidas: tocaba 16 textos en 7 idiomas
  (también traducciones automáticas que ya lo descolocaban, como el chino).
- Redondear la compra en la pantalla: la frase de la IA y la lista guardada
  dirían otra cifra. Dejar la docena con decimales: es una unidad de conteo
  como las otras; si un insumo se compra suelto, va en «unidad».
- Un `useLocale` por formateador: los de `lib/format.ts` son puros y los usa
  también el servidor; el idioma llega como argumento.

**Consecuencia.**
- Lo que el dueño ve: los negativos con el signo delante, las cifras con
  coma en español y punto en inglés, los porcentajes «94,0 %», «350 g», los
  meses y las semanas como fecha, y la compra de pan, gaseosa o vino en
  piezas enteras («Comprar 60 unidad»). Manual: `docs/dueno/manual/README.md`
  y `marketing.md`.
- Cambian pruebas existentes, citando esta decisión (lo que prueban no
  cambia): `tests/unit/utils.test.ts` y `tests/e2e/contenido-semana.spec.ts`
  pasan el idioma a `formatMoney`; `tests/unit/contabilidad.test.ts` espera
  «$17,00» en `sourceLabel` (antes «17.00»); `finanzas-avanzadas.spec.ts` y
  `finanzas-calor.spec.ts` leen el mes de `data-month`; `contenido.spec.ts`
  busca la semana en el enlace del historial; `inventario.spec.ts` espera
  «6,00 kg».
- Lo que cambia con la verificación del frente: en RRHH y Contabilidad el
  mes dentro de una frase va en minúscula («Conciliaciones de octubre de
  2026») y en los títulos sigue con mayúscula; la consola de la plataforma
  escribe «9,45 %», «12.208 USD/año» y «4 filas» (en inglés, «9.45%»,
  «12,208 USD/año» y «4 rows»).
- Pruebas nuevas, que fallan con el código de antes: `tests/unit/formatos.test.ts`
  (15 de sus 16 casos; el que pasa cuida que el inglés y lo positivo no
  cambien), `formatos-a-mano.test.ts` (la guarda de las pantallas),
  `compra-en-piezas.test.ts`, un caso nuevo en `explorer-pure`,
  `facturacion-fechas`, `contabilidad` y `activos`, y
  `scripts/sql/verificar-compra-en-piezas.sql` (sin la migración: «sugiere
  5.600 y debía 6»). De la verificación: `formatos-meses-y-valores.test.ts`
  (con el código de antes fallan `formatPeriod` y los cuatro casos de
  `formatLegalValue` que se pueden llamar) y los dos casos nuevos de
  `formatos-a-mano.test.ts` (`Intl.DateTimeFormat` y el «%» de `es.json`;
  con el código de antes la guarda nombra `payroll-pure`,
  `expense-schedule-pure`, `legal-params-pure` y los cuatro componentes).
- Al integrar el lote 4 (4-nov), `lib/format.ts` pasaba de 300 líneas con
  lo que sumaban los otros frentes: las fechas se mudaron a
  `lib/format-dates.ts`, que arma su `Intl` con `dateFormat` de
  `lib/format.ts`. Así el único `Intl.DateTimeFormat` que se muestra sigue
  en `lib/format.ts` y la guarda no cambia; `lib/utils.ts` reexporta los
  dos. El frente p3 (D111) había sumado a `formatPeriod` un `capitalize`
  para el mes dentro de una frase (hallazgo 73); con esta decisión el mes
  ya va en minúscula, así que el parámetro sobra: Conciliaciones, la salida
  de RRHH y Activos → Reportes lo llaman sin él y
  `contabilidad-presentacion.test.ts` lo prueba así.
- **Cómo se revierte:** los formateadores vuelven a su versión anterior
  (`lib/format.ts`: el signo y el guion de es-EC; `formatPeriod` con su
  mayúscula); la compra, con una migración
  nueva que vuelva a crear la v3 (`20261029220000:394`); no cambia datos.

## D110 · La bitácora se lee como habla el dueño: toda acción con su texto, cada objetivo con su nombre y sin el ruido de las automatizaciones

**Contexto.** La revisión visual del 3-nov (hallazgos 0 y 1, Gerencia →
Bitácora) vio que la columna «Qué hizo» pintaba el código de 76 acciones que
la base escribía y la lista del panel no conocía (2 013 de las 9 441 filas de
la base del dueño: Contabilidad, RRHH, nómina, activos, legal, integraciones,
`orders.cancelled`, `cash.alert`…), que el filtro «Tipo» no ofrecía esos
grupos y que cada rol borrado salía dos veces: «Borró un rol» sobre un uuid
(`staff.role_deleted`, sin nombre) y `roles.deleted` con la foto (P4c/F-49).
La columna «Sobre qué» mostraba claves internas (`module_contabilidad`,
`596`, uuids de facturas y de sucursales), y la tarea del mapa de sectores
dejaba cada madrugada «Sistema · Cambió un ajuste · zone_stats_refreshed_at».
Nada obligaba a sumar una acción nueva a la lista: `bitacora.test.ts` solo
revisa lista → texto. Verificado al decidir: leyendo las 237 migraciones salen
290 acciones; 159 no estaban en la lista (77 de ellas con filas en la base del
dueño); ninguna Edge Function escribe la bitácora.

**Decisión.**
- **Toda acción que escribe una migración tiene su texto** en
  `admin.management.audit.actions` (es y en a mano; de, fr, it, pt y zh con la
  copia en inglés marcada `copia_en`) y está en `AUDIT_ACTIONS` con su grupo
  en `AUDIT_GROUPS` (las de la trastienda, en
  `lib/audit-actions-back-office-pure.ts`). Se leen todas las migraciones, no
  solo la versión vigente de cada función: la bitácora es inmutable y sus
  filas viejas siguen en pantalla (por eso `expense.category_changed`, en
  singular, también tiene texto; D60 decía que se pintaba con su código).
- **Una prueba lee las migraciones** (`bitacora-acciones-de-la-base.test.ts`,
  con `tests/unit/acciones-de-la-bitacora.ts`) y falla si aparece una acción
  sin texto o sin grupo, o una forma de armar la acción que no sabe leer. Las
  formas que conoce: un literal o un `case` de literales en `log_audit(…)` o
  en `insert into public.audit_log (…) values (…)`; un prefijo más una
  variable que la función valida con `not in (…)`; una variable asignada con
  `:=`; y `tg_table_name || '.deleted'`, con las tablas que llevan el
  disparador. También falla si la lista del panel guarda una acción que
  ninguna migración escribe.
- **El objetivo se nombra** («Sobre qué»): el nombre del detalle, como antes;
  un módulo con su nombre de Configuración → Módulos; una corrida de la
  conservación como «Corrida n.º 596»; una cuenta del sistema de Contabilidad
  con su uso; una factura con su número (el del detalle, el de su foto o
  buscándola), y una sucursal con su nombre (buscándola). Lo que se busca se
  lee con los permisos de quien mira (`lib/audit.ts`, la RLS de
  `electronic_invoices` y `branches`): lo que no puede leer se queda con su
  id.
- **La foto de lo borrado se junta con la fila de su función:** cuando la
  página trae la fila de la función («Borró un rol») y la foto del
  disparador (`roles.deleted`) del mismo instante y sobre el mismo id, se
  muestra una sola, la de la función, con el nombre de la foto si ella no lo
  guardó (`foldDeletionPhotos`). Las dos filas siguen en la base; una foto
  sin pareja en la página se muestra sola, con su texto. Se juntan solo
  dentro de la página que devuelve `audit_log_list` (50 filas, de la más
  nueva a la más vieja): si la pareja queda partida en el borde de dos
  páginas, se ven las dos, la foto con el nombre y la de la función sin él.
  Es raro y no cambia lo que dice la bitácora; juntar también ese caso pide
  leer la fila siguiente y queda para otro ciclo (verificación del 4-nov).
- **Lo que escribe una automatización no es un ajuste del dueño:**
  `audit_app_setting` v3 no anota las claves de `c_machine_keys` (hoy
  `zone_stats_refreshed_at`, la marca de la tarea del mapa; migración
  `20261103121000`). Una clave que escriba otra tarea se suma ahí.
- **Los textos que la base escribe se leen bien** (migración
  `20261103122000`): el aviso de las reservas de días pasados en singular
  con una; el formulario 107 con un mensaje por caso (sin ficha propia,
  «No tienes una ficha de empleado en este negocio.»), y el resumen de las
  declaraciones con los cantones con feriados y las regiones de hoy de cada
  RUC, para elegir el cantón de una lista y proponer la región del décimo
  cuarto. Lo que la base guarda como código y el libro no deja corregir (la
  merma «pedido anulado (restaurant_error)», el motivo de la cola de
  comprobantes, la métrica de la IA, la categoría del inventario) se
  traduce en la pantalla, también en las filas viejas.
- **«Insumo», no «item»:** el inventario los llama insumos en todas sus
  pantallas («Nuevo insumo», «Insumos totales»), como Movimientos.
- **Un día suelto es un día de Ecuador:** `formatShortDate` lee un
  `YYYY-MM-DD` como ese día en Quito (antes, la medianoche UTC: «miércoles
  03-nov» para el 4), una sola vez para todas las pantallas; y
  `formatMoney` admite más decimales para lo que se gasta de a milésimas.
- **Al integrar el lote 4 con D109** (4-nov): el ramal del día suelto vive en
  el `formatShortDate` de `lib/format.ts`, y los decimales de más de
  `formatMoney` son el `maxDigits` de D109 (el `maxDecimals` de este frente
  sobraba). En «Lo que dicen los datos» los números llegan escritos con
  `formatNumber` y la frase usa `{pct}`, sin `number` (D109, «Descartado»);
  de este frente quedan el plural de los días (`weekdays_plural`) y el «On
  {weekday}» del inglés, con el «%» pegado («592.3%»), como escribe el
  inglés `formatPercent`. `textos-legibles.test.ts` pasa los números así.
  El aviso de Activos «1 bienes tienen…» (hallazgo 17) lo arreglaron este
  frente y p3 (D111): queda el de este, que concuerda también la segunda
  frase («1 bien tiene meses por poner al día: entra en el próximo
  cierre»), y `contabilidad-presentacion.test.ts` (de p3) lo espera así.

**Descartado.**
- Esconder la foto en `audit_log_list` (una v6 con un `exists` por fila) o
  calcular el nombre del objetivo en SQL: tocaría la función que decide qué
  ve cada área (B9.3, D60) para algo que es de la pantalla, y el nombre se
  leería con los permisos de la función y no con los de quien mira.
- Que `delete_role` guarde el nombre: arregla solo los roles nuevos; juntar
  la foto nombra también los 32 que ya están.
- Probar contra las acciones de la base del dueño: depende de qué se usó en
  esa base; las migraciones son lo que la base puede escribir.
- Corregir las filas viejas: la bitácora no acepta UPDATE (D60).

**Consecuencia.**
- El filtro «Tipo» suma 17 grupos (de 28 a 45): los de la trastienda y los
  de las fotos de lo borrado que faltaban.
- Cambian cuatro e2e, citando esta decisión, porque buscan el botón por su
  texto: `accesibilidad.spec.ts`, `celular-tableta.spec.ts`,
  `inventario.spec.ts` y `roles.spec.ts` dicen «Nuevo insumo» donde decían
  «Nuevo item» (lo que prueban no cambia; la de `roles` seguiría pasando sin
  el cambio, porque el botón viejo ya no existe). Ninguna prueba unitaria ni
  SQL existente cambia.
- **Cómo se revierte:** quitar de las listas las acciones y los grupos
  nuevos, `foldDeletionPhotos` y la búsqueda de nombres de `lib/audit.ts`
  (los textos sobran sin hacer daño), y una migración nueva que vuelva a
  crear `audit_app_setting` v2 (`20261030135000`), `compliance_overview` v1
  (`20261013080000`), `tax_certificate` v1 (`20261013090000`) y
  `reservations_closeout_daily` v2 (`20261027590000`).

## D111 · Finanzas: una sola proyección al cierre y el neto de hoy contra ayer en dólares

**Estado.** Tomada el 4-nov-2026 en el lote 4, frente p3 («Finanzas,
Contabilidad y Activos: cifras que cuadran y estados claros»), sobre la
revisión visual del 3-nov, con la autorización que el dueño dio para decidir
lo técnico y su orden del 3-nov («TODO AFINADO»). Migración
`20261103124000`; espera la corrida completa de E11. Reversible.

**Contexto.** Dos cifras de Finanzas se comparaban mal:
- **La proyección al cierre.** El Resumen decía «Al ritmo actual $165,00 ·
  proyección al cierre» (lineal: lo vendido sin IVA ÷ los días que van × los
  días del mes, `lib/finance-summary-pure.ts`) y la pestaña Proyección
  «Proyección al cierre $6.713,46» (`finance_projection`: lo real más, por
  cada día que falta, el promedio de su día de la semana en las 8 semanas
  anteriores), con la misma etiqueta. La pista de Proyección y `docs/38` §6
  decían que esta sustituía a la del Resumen, pero el Resumen seguía con la
  lineal. El día 3 del mes, la lineal multiplica por diez un solo pedido.
  Además `finance_projection` cuenta con IVA y la meta del Resumen se mide
  sin IVA (D72).
- **«Neto hoy · ▲ 5018.8 % vs ayer»** en el Diario: el porcentaje contra un
  ayer de −0,33 (solo la licencia prorrateada) no significa nada, y un día
  tranquilo casi siempre tiene un ayer así.

**Decisión.**
- **La proyección al cierre es una sola, la de `finance_projection`** (por
  día de la semana). La meta del Resumen la usa **sin IVA**:
  `finance_projection` v4 trae `actual_ex_vat` y `projected_ex_vat` (y
  `avg_ex_vat` por día de la semana), con el IVA de `finance_vat_between`,
  la regla de `daily_points` y `finance_pnl`. El Resumen dice «Proyección al
  cierre · por día de la semana (8 semanas) · sin IVA»; si esa lectura
  falla, cae a la lineal, la nombra «proyección lineal al cierre» y el aviso
  de lectura incompleta lo dice. Proyección muestra además la cifra sin IVA
  («la que usa la meta del Resumen»), así las dos pantallas cuadran. El
  ritmo diario («Ritmo actual: $5,50 por día») sigue siendo lo vendido ÷ los
  días que van: es el ritmo, no una proyección.
- **El Diario compara el neto de hoy con el de ayer en dólares**
  («Neto hoy · ▲ $16,50 vs ayer», `netChange`), siempre; sin el día de ayer,
  solo «Neto hoy».

**Descartado.**
- Dejar los dos métodos y solo cambiar los textos («Al ritmo actual
  (lineal)», «Complementa la proyección lineal»): seguirían dos cifras de
  cierre muy distintas para el mismo mes, y la lineal es la peor de las dos
  al empezar el mes.
- Proyectar sin IVA en TypeScript, escalando la cifra con IVA por la
  proporción de IVA del mes: el IVA depende de la tarifa de cada plato y del
  día, y esa regla vive en la base (`finance_vat_between`); repetirla
  duplicaría una regla de dinero.
- En el Diario, el porcentaje solo con un ayer positivo de al menos un
  dólar: necesita un umbral arbitrario y dos formatos para la misma tarjeta;
  la diferencia en dólares siempre se entiende.

**Consecuencia.**
- Finanzas → Resumen: la cifra y el color del ritmo de la meta y el
  marcador de la barra salen de la proyección por día de la semana sin IVA.
  En la base del dueño (régimen sin IVA) coincide con la de Proyección.
- Finanzas → Diario: la tarjeta del neto dice la diferencia en dólares.
- Ninguna prueba existente cambia: `financeSummary` sin la proyección sigue
  dando la lineal (`finanzas-resumen.test.ts` no cambia). Nuevas:
  `verificar-finanzas.sql` §19 (junio de 2025 con IVA general: 44,77 sin
  IVA, las ventas netas de Resultados y de `daily_points`; en el mes en
  curso, el IVA de cada día de la semana es el de `daily_points` y lo
  proyectado sin IVA es lo real sin IVA más esos promedios; sin la migración
  falla y mueren dos mutantes) y `finanzas-una-proyeccion.test.ts`.
- **Cómo se revierte:** `financeSummary` sin el quinto argumento (la página
  deja de pedir la proyección) y los textos de antes; `finance_projection`
  v3 (`20261027600000:240`) si se quieren quitar los campos sin IVA, que no
  cambian ninguna cifra con IVA. El Diario vuelve al porcentaje con el
  cálculo de antes en la página.

## D112 · La web pública: un `?tipo=` que no existe abre la elección del tipo, y la versión vigente de los términos dice cómo se cobra el envío sin cambiar de número

**Estado.** Tomada el 4-nov-2026 en el frente «La web pública» del lote 4
(revisión visual del 3-nov, hallazgos 93, 98, 100 y 101), con la
autorización que el dueño dio para decidir lo técnico. Sin migración; espera
la corrida completa de E11. La parte legal (§2) la revisa el abogado en E10
(nota en `docs/dueno/informes/revision-2026-11-03/textos-legales-para-el-abogado.md`).
Reversible.

**Contexto.**
1. `rutas-errores-9` (`docs/26`, H06d) decidió que un `?tipo=` desconocido
   cae a «restaurante» (`parseOrderType`, unitaria en
   `entradas-externas.test.ts`), con la e2e «con «En el restaurante»
   activa»: en el flujo de entonces el selector seguía a la vista. Desde el
   pedido guiado (6.1), `GuidedOrder.tsx` le pasaba ese valor a
   `useGuidedOrder` como tipo inicial y `use-guided-order.ts` salta el paso
   «tipo» con cualquier tipo inicial: `/pedido?tipo=delivery` arrancaba en
   «¿En qué mesa estás?» como si la persona hubiera elegido (hallazgo 98;
   las capturas de `delivery` y `restaurante` eran idénticas byte a byte).
2. Con el mapa encendido (`module_mapa`, la base del dueño el 4-nov) y
   tramos, `create_order` suma la tarifa por distancia al total
   (`v_fee` de `delivery_fee_quote`, DR22) y la web la muestra antes de
   confirmar; los términos que el cliente acepta decían «El costo de envío
   no está incluido en el total de la web» (hallazgo 93; F-337 arregló los
   pasos del pedido, no los términos). La versión nueva (`docs/48`, E10) lo
   corrige junto con todo lo demás, pero espera al dueño y al abogado, y
   subir `PRIVACY_VERSION` sin ella haría fallar `legal-textos.test.ts`
   (exige los 8 temas de la versión nueva) y, por D81, pide subir también
   `app_settings.privacy_version` en la misma ventana.

**Decisión.**
1. `parseKnownOrderType` (`lib/validation.ts`) devuelve el tipo real o
   `null`, y el pedido guiado usa solo esa: un tipo que no existe abre
   «¿Cómo quieres tu pedido?» sin ninguno elegido. `parseOrderType` queda
   como `parseKnownOrderType(value) ?? "restaurante"` para los filtros
   (`lib/marketing-pure.ts`), con su unitaria sin cambios.
2. La versión `2026-10-09` corrige su redacción sin cambiar de número, solo
   para decir lo que el sistema ya hace: el envío («si la web te muestra el
   costo del envío, se calcula por la distancia y se suma al total…; si no
   lo muestra, … se acuerda por WhatsApp»), «pre-ordenas» → «pides platos
   por adelantado» (ortografía) y la fecha de la versión escrita en el
   idioma («Versión del 9 de octubre de 2026»; `formatLongDateKey`). No
   agrega obligaciones nuevas. El identificador ISO sigue siendo el que se
   guarda como consentimiento (`orders.consent_version`,
   `profiles.consent_version`).

**Descartado.**
- Pedir «En el restaurante» marcado en el selector (lo que decía la e2e de
  `rutas-errores-9`): la persona no lo eligió; con nada marcado elige ella.
- Cambiar `parseOrderType` a `null`: la usan los filtros, donde el respaldo
  sí sirve.
- Subir la versión ahora: obligaría a publicar la versión nueva entera
  (`docs/48`), que espera las respuestas TC-1 a TC-31 y al abogado.
- Leer la configuración del envío desde `LegalDocument` para escribir un
  solo caso: la página legal quedaría cambiando con un interruptor del
  panel; el texto vale con el mapa encendido o apagado.

**Consecuencia.**
- Cambia una prueba existente, citando esta decisión: la e2e de
  `tests/e2e/rutas.spec.ts` «un ?tipo= desconocido cae a «en restaurante»»
  pedía «Mesa 3» a la vista; ahora pide los cuatro tipos sin elegir y
  ninguna mesa. Lo que prueba (el flujo no queda a medias) no cambia.
- Con un tipo que no existe, el pedido guiado se porta como `/pedido` sin
  tipo: si el teléfono guardó un borrador (6.3), vuelve
  (`use-guided-order.ts`: `initialType ? null : readDraft()`); antes, con
  «restaurante» como tipo inicial, el borrador no se leía.
- `legal-textos.test.ts` no cambia y sigue en verde: la versión vigente
  conserva «el costo de envío no está incluido», ahora solo para el caso sin
  tarifa, y «Las reservas se confirman por WhatsApp» (TC-23 lo decide el
  dueño); al subir la versión, la versión nueva no las trae.
- Prueba nueva: `tests/unit/web-publica-revision-visual.test.ts` (sin el
  arreglo, fallan 17 de sus 18 casos).
- Los textos cambiados en español e inglés llevan en francés, italiano,
  alemán, portugués y chino la copia del inglés con `copia_en` hasta
  `npm run i18n:completar` (`docs/20`); «Versión {version}» sale de
  `revisadas/igual-al-ingles.json` en francés y alemán.
- Al integrar el lote 4 (4-nov) con D109: el peso del plato (hallazgo 96)
  sale de `formatQuantity` con la unidad «g», el formateador de cantidades
  que el frente p1 ya había puesto en la carta y en el panel; de este
  frente queda la tarjeta sin `uppercase`. El `formatGrams` de este frente
  repetía la regla y se quitó, y `web-publica-revision-visual.test.ts`
  prueba el de D109. `formatLongDateKey` vive con las fechas, en
  `lib/format-dates.ts`, y pide el idioma como los demás.
- **Cómo se revierte:** el pedido guiado vuelve a
  `useGuidedOrder(wantedType ? parseOrderType(wantedType) : null, …)` y la
  e2e de `rutas.spec.ts` a «Mesa 3»; los textos, con `git revert` del
  commit de los términos (sin datos ni migración).

## D113 · Lo que la revisión visual del 3-nov vio de los lotes 2a y 2b: palabras de programador fuera del panel y los restos de pruebas que la limpieza no veía

**Estado.** Tomada el 4-nov-2026 en el frente «Lo que los lotes 2a y 2b
debían arreglar» del lote 4, con la autorización que el dueño dio el 30-oct
para decidir lo técnico. Espera la corrida completa sobre una base nueva
(E11). Reversible.

**Contexto.** La revisión visual del 3-nov (capturas sobre `625d3eb7`,
antes de los lotes 2a y 2b) marcó 26 hallazgos como «en lote». Revisados uno
por uno sobre la rama con los dos lotes, quedaban tres pantallas con
palabras de programador que F-347 no listaba: Datos personales y
Configuración → Datos («Borrar de Storage», «del bucket»), Configuración →
Idiomas («npm run i18n:add») y Configuración → Módulos («Se enciende en
H15b» en cada fila, «en el checkout»). Y, después de la limpieza de restos
de pruebas del 4-nov 00:34 (F-331), seguían a la vista en la base del
dueño restos que esa limpieza no reconocía: 16 369 eventos de 7 855
pedidos borrados por las pruebas (Caja → Anulaciones en efectivo), tres
presupuestos de prueba (uno tapaba el sembrado de octubre), 4 corridas del
recolector simulado (Competencia decía «1 cuentas» sin ninguna), el
cuadrito azul de 1×1 px del «Rack de Cordero» (F-72) con dos fotos de
prueba sueltas, el correo `privacidad@ci.test` en Política y Términos, la
dirección «VERIF … matriz/local» del emisor (va en cada factura) y 127
movimientos de inventario de las pruebas.

**Decisión.**
- **Los textos del panel no nombran el almacenamiento por su marca ni dan
  comandos:** el botón de Datos personales es «Borrar los comprobantes», los
  avisos dicen «borrado» o «del almacenamiento», Idiomas dice que los textos
  de la web los traduce el técnico y Módulos dice qué hace cada módulo, sin
  su fase de la hoja de ruta (`MODULE_PHASES` queda como referencia en
  `lib/modules-pure.ts`, sin pintarse; borrado el 4-nov con D107.1: la
  fase de cada módulo sigue en su encabezado de `docs/21`). En los 7
  idiomas: es y en a mano, y
  el inglés con `copia_en` en los otros cinco.
- **La limpieza de restos de pruebas reconoce lo que dejan las pruebas por
  su rastro exacto**, como pide D96, y no por fechas ni por parecido:
  - los eventos de un pedido que ya no existe y cuyo evento «eliminado» no
    tiene actor: desde R6 nadie borra un pedido por la API y
    `log_order_delete` anota `auth.uid()`, así que sin actor lo borró
    `service_role` o postgres (una prueba o el sembrador). Se borran;
  - los presupuestos «VERIF … prueba» y los de junio de 2025 con las cifras
    exactas de la e2e; las corridas simuladas del recolector anotadas
    mientras existía un canal de prueba (en `deleted_rows`) y sin ninguna
    cuenta de esa red en la base. Se borran;
  - las fotos de menu-images de menos de 1 KB con la ruta del panel (las
    de las pruebas son de 1×1 px); se borran por la API de Storage y el
    plato o insumo que las muestra queda sin foto, como al quitarla en el
    panel;
  - el correo de privacidad `privacidad@ci.test`, el que ponen las
    pruebas: queda vacío, como si el dueño borrara el campo.
- **Lo que no se puede limpiar sin inventar o sin romper un libro se
  lista en «se queda» con su motivo:** la dirección del emisor y del
  establecimiento que escribió `verify:schema` (la real la escribe el
  dueño en Configuración → Facturación) y los movimientos de inventario
  de las pruebas (el libro no se cambia, H34, y cada fila lleva el saldo y
  el costo promedio de después: borrar una descuadra las siguientes; salen
  al rehacer la base).
- **Las pruebas dejan lo suyo (B13):** `verify:schema` guarda el emisor y
  el establecimiento 001 antes de §8o y los restaura en la limpieza, y §8t
  deja el presupuesto de ventas del mes como estaba; `fuentes.spec.ts`
  borra sus corridas, `finanzas-avanzadas.spec.ts` su presupuesto e
  `imagenes.spec.ts` vuelve a poner la foto de antes también en un
  `afterAll`. En una base nueva (la CI) no había emisor ni presupuesto
  antes: nada cambia allí.
- **La nota de lo sembrado no da un comando:** es «PRUEBA · dato de
  demostración» (el dueño la veía en Gastos y Activos como «se borra con
  npm run demo:operacion -- --borrar»). El sembrador sigue reconociendo la
  nota de antes (`sem_note_vieja`, con `sem_con_nota` y `sem_es_nota`) en
  `--borrar` y `--estado`, para no dejar huérfano lo ya sembrado.

**Pruebas.**
- `tests/unit/textos-del-panel-sin-codigos.test.ts`: dos pruebas nuevas
  (ninguna cadena de los 7 idiomas con «bucket», «de Storage» ni «npm run»,
  ni «checkout» en español; la clave de la fase no existe y el panel no la
  pinta). Sin el cambio, fallan.
- Cambia una prueba existente, citando esta decisión: la e2e
  `tests/e2e/retencion.spec.ts` buscaba el botón «Borrar de Storage» y el
  aviso «1 comprobante borrado del bucket»; ahora busca «Borrar los
  comprobantes» y «1 comprobante borrado». Lo que prueba (el botón borra el
  comprobante de la cola y el archivo deja de existir) no cambia. Escrita,
  no corrida (la corre E11).
- `tests/unit/limpiar-restos-de-pruebas.test.ts`: los seis patrones nuevos
  con muestras y siete pruebas que atan cada regla a lo que escriben las
  pruebas (con el SQL de antes fallan las siete y la de «letra por
  letra»). Ensayo con rollback sobre la base del dueño (4-nov) de la lista
  y de la limpieza completa: después, 0 eventos huérfanos, 0 corridas, el
  plato sin foto y el correo vacío; al deshacer, la base queda igual.
- Las e2e y `verify:schema` cambiados: escritos, no corridos (E11).
- `tests/unit/sembrador-operacion.test.ts`: la nota no lleva comando y
  `sem_borrar` y `--estado` reconocen las dos (sin el cambio fallan). Ensayo
  con rollback de `sem_borrar()` sobre la base del dueño (sembrada con la
  nota de antes): encuentra y borra las 483 compras, 10 gastos, 7 bienes y
  11 presupuestos sembrados, y `--estado` cuenta 0 bienes propios.
- `tests/unit/limpiar-restos-de-pruebas.test.ts` («el gasto de sueldos
  lleva la nota exacta del sembrador») no cambia: el gasto de sueldos solo
  lo sembraba el sembrador de antes, con la nota de antes, que es la que
  ahora lee la prueba (`sem_note_vieja`).

**Descartado.**
- Borrar los movimientos de inventario de las pruebas, aunque sea con el
  disparador apagado: no suman cero por insumo (una compra anulada resta
  15 sin su compra en el conjunto) y el saldo encadenado de las filas que
  siguen quedaría mal.
- Que `cash_voids` deje fuera los eventos de un pedido que ya no existe:
  escondería en producción una eliminación de verdad de antes de R6.
- Poner una dirección en el emisor: no se sabe cuál es la de la matriz
  del RUC del dueño.

**Consecuencia.**
- El dueño ve en Datos personales el botón «Borrar los comprobantes»
  (`docs/dueno/manual/datos.md` lo nombra así).
- Con la próxima `--confirmar` (el orquestador, con respaldo), Caja →
  Anulaciones en efectivo muestra solo lo del negocio, Competencia no
  tiene corridas, el «Rack de Cordero» sale sin foto (como en la semilla),
  octubre no tiene presupuesto de ventas (el dueño lo pone en Finanzas →
  Presupuesto) y Política y Términos no muestran un correo de privacidad
  hasta que el dueño escriba el suyo en Configuración → Negocio.
- Lo que ya está sembrado en la base del dueño conserva la nota de antes
  hasta un `npm run demo:operacion -- --rehacer` (no se reescribe a mano:
  las compras y los gastos tienen sus candados y sus asientos).
- **Cómo se revierte:** volver a poner los textos de antes y la línea de la
  fase en `ModuleSwitches.tsx`, y quitar los grupos 12 a 16 y las filas
  nuevas de «se queda» de `scripts/sql/limpiar-restos-de-pruebas.sql`; lo
  ya limpiado vuelve solo desde el respaldo.

## D114 · La nómina cambia solo donde dos lecturas independientes de la ley coinciden: enero sin retención del IR, las cargas del SRI por año, la última mejor remuneración, la protección de quien cuida y el 30 de abril

**Estado.** Tomada el 4-nov-2026 en el frente «La nómina confirmada con la
ley» del lote 5, con las reglas del dueño: «todo como diga la ley» (29-oct),
«NO PUEDES INVENTARTE NADA, TIENES QUE VERIFICAR TODO» y «déjame todo
afinado y limpio el código» (4-nov). Migración `20261104100000`; espera la
corrida completa sobre una base nueva (E11). Reversible.

**Contexto.**
- Dos investigaciones independientes (una no vio la otra) leyeron el 4-nov
  las normas en sus fuentes oficiales: el Código del Trabajo (compilación
  del SERCOP, reforma al 9-abr-2026), la LSS (copia del IESS, reforma al
  26-jun-2025), la LRTI y su reglamento (ediciones del SRI y de Ediciones
  Legales, con reformas al 1-abr-2026 y al 15-jun-2026), los acuerdos del
  MDT y el Registro Oficial. El ejecutor volvió a leer en esas copias cada
  frase que se cita abajo.
- La regla del frente: se cambia el cálculo solo donde las dos leen la misma
  regla, con confianza alta o media y fuente oficial, y el sistema no la
  cumple. Donde no coinciden o la confianza es baja, no se programa: queda
  como pregunta al contador, con las dos lecturas (`preguntas.md`, sección
  H).
- Lo que las dos leyeron igual y el sistema no cumplía:
  - **RLRTI art. 104** (sustituido por el D.E. 876, RO 401-4S,
    21-sep-2023): el impuesto proyectado «se dividirá para 11», la retención
    se hace «a partir de los pagos … respecto del mes de febrero» y «En lo
    relativo a los pagos de remuneraciones correspondientes al mes de enero,
    el empleador se abstendrá de practicar la retención». G12 retenía 1/12
    en enero (68,02 con 2 000 al mes) y, con meses previos al sistema,
    presumía retenido también enero (11/12). Reserva de la investigación B
    (confianza alta): «Para quien sale en enero, confirmar con el
    contador»; la A no la tuvo (no retener, también si sale en enero). El
    artículo no trae excepción: el código no retiene y avisa que va en el
    107; la confirmación es la H23 de `preguntas.md`.
  - **RLRTI art. 34:** «Los hijos sin condición de discapacidad podrán
    considerarse como cargas familiares hasta el año en el que cumplan 21
    años de edad» (el boletín SRI NAC-COM-26-006 lo dice igual). El sistema
    contaba al hijo hasta la víspera de sus 22 (F-202 partía de la idea
    contraria). La investigación A le dio confianza alta; la B, media, y
    dejó la misma regla «Con el contador»: va como confirmación en la H23
    de `preguntas.md`.
  - **Precedente de la Corte Nacional** (triple reiteración n.º 2, RO Supl.
    745, 17-feb-2025, en la nota del CT art. 188): «se preferirá siempre la
    última mejor remuneración, la misma que podría corresponder a la del mes
    previo, o la del mismo mes en que se produjo el despido». La salida
    tomaba solo el último mes completo con rol.
  - **La protección de quien mantiene a una persona con discapacidad**, que
    las dos leen con confianza alta, cada una en su norma. La investigación
    B leyó la Ley Orgánica de las Personas con Discapacidad (4.º Supl. RO
    73, 3-jul-2025; copia del SRI), art. 56: el despido injustificado «de
    una persona con discapacidad o de quien tenga a su cargo la manutención
    de la persona con discapacidad» se indemniza con «dieciocho meses de la
    mejor remuneración». La A no pudo leer esa ley en su fuente oficial y
    leyó el CT art. 195.3, inc. 5: «En caso de despido injustificado de una
    persona con discapacidad, o de quien estuviere a su cargo la manutención
    de una persona con discapacidad será indemnizada de conformidad a lo
    estipulado en la Ley Orgánica de Discapacidades»; a la cuantía de 18 le
    dio confianza baja. El sistema solo miraba la discapacidad propia o el
    sustituto (F-204). Los 18 sueldos los confirma el abogado (pregunta 12
    del informe del 25-oct), como ya pide F-204.
  - **LSS art. 107:** el subsidio pide «Seis (6) imposiciones mensuales
    ininterrumpidas» (enfermedad) y «Doce (12) … anteriores al parto»
    (maternidad); sin ellas, el art. 106 pone la prestación a cargo del
    empleador (CT art. 42 num. 19: «el cincuenta por ciento de su
    remuneración … hasta por dos meses en cada año»; art. 153). Las
    novedades no lo decían.
  - **D.E. 354** (dado el 4-abr-2026; RO 3.er Supl. 258, 6-abr-2026):
    «Suspender la jornada de trabajo en todo el territorio nacional, para el
    sector público y privado, el día jueves 30 de abril de 2026» y «no será
    recuperable». D66 cargó solo tres decretos.
  - El 8,33 % de los fondos de reserva (página del IESS; CT arts. 196 y 201)
    y siete citas de parámetros con el mismo valor (los feriados con la
    LOSEP y no con el CT art. 65; los cinco días con el art. 52 y no con el
    50; el 35 % del eventual con la ley de 2015 y no con el RO Supl. 351 de
    2010; los gastos personales con la Ley Orgánica de Simplificación y
    Progresividad Tributaria y no con el art.
    innumerado tras el art. 10 de la LRTI; la tabla de discapacidad sin
    decir que su ley está derogada).

**Decisión.**
- `payroll_calculate_slip` v3: en enero el rol no retiene IR (y avisa si hay
  impuesto); desde febrero se reparte lo que falta en los meses que quedan
  (`v_left` ya daba 11 en febrero). Lo presunto de los meses previos al
  sistema no cuenta enero: con enero a noviembre fuera del sistema,
  diciembre presume 10/11. La proyección usa `payroll_monthly_remuneration`
  (la regla del sueldo más el recargo del eventual, en un solo lugar).
- `employee_dependents_count` v2: para el SRI, el hijo sin discapacidad
  cuenta si el año de la fecha menos el de su nacimiento es 21 o menos.
- `termination_compute` v3: la remuneración de referencia es la mayor entre
  la del último mes completo con rol y la del mes de la salida (sueldo de la
  ficha y recargo del eventual), con una nota cuando es la del mes; el corte
  a mano sigue.
- `employee_protected_status` v2: también es protegida la persona con una
  carga registrada con discapacidad.
- `save_employee_leave` v2: aviso, no bloqueo (los aportes con otros
  empleadores también cuentan y el sistema no los ve), cuando una
  enfermedad que deja días al IESS o una maternidad empiezan antes de
  `iess_sick_waiting_months` (6) o `iess_maternity_waiting_months` (12,
  provisional) desde la afiliación en este trabajo, con lo que hay que
  registrar («Mixto» con `sick_uninsured_employer_pct`, o 100 %).
- Parámetros: la versión 2026 de `work_suspension_days` con el 30-abr
  reemplaza a la del mismo día (como F-199) y sigue provisional (D66);
  `reserve_fund_pct` pasa a no provisional con una versión del mismo día.
  Las dos llevan el aviso a RRHH y contabilidad.
- Las citas que solo corrigen el texto se corrigen **en su lugar**, sin
  versión nueva, y solo si siguen siendo las sembradas; la anterior queda en
  `decision_note`. D65 descartó una versión nueva solo por la cita (otro
  aviso con el mismo valor); el valor, la vigencia y las nóminas no cambian.
- Se cargan por migración y no por la consola (como pedían las dos
  investigaciones para el 30-abr): este frente no escribe en la base, y así
  llegan iguales a una base nueva, a la del dueño y a producción.

**Descartado.**
- Lo que las dos investigaciones mandan al contador aunque lean la misma
  regla: el IR sobre las utilidades y las vacaciones de una salida (F-203:
  las dos dicen que tributan y dejan el método al contador), el tope del
  10 % de los anticipos y los consumos (CT art. 90: las dos dicen que la
  quincena es discutible) y pagar las vacaciones gozadas a 1/24 (F-200: las
  dos lo leen en el CT art. 71, pero «el mayor» y «por adelantado» los
  confirma el contador, y D68 ya lo había dejado para él). Van a la sección
  H de `preguntas.md`.
- Lo que una sola leyó o que tiene confianza baja: el 50 % o el 100 % de los
  tres días, la base del IESS en la maternidad, el empleador que «paga más»,
  los sectoriales, el 50 % de las multas a la asociación, los turnos
  rotativos, la cuota de mayores de 40, el plazo de la liquidación (15 o
  30), el eventual que reemplaza una licencia de cuidado y las suspensiones
  provinciales. También van a la sección H.
- Los campos nuevos de F-201 (cargas con fechas) y F-204 (embarazo y
  dirigente sindical): las dos lecturas coinciden, pero son columnas,
  pantallas y la EIPD; quedan para su propio frente (`docs/41`).
- Escribir en la base por la consola: prohibido en este frente.

**Consecuencia.**
- En enero el rol no retiene IR; en febrero la retención sube (2 000 al mes:
  de 68,02 a 74,21) y el año retiene lo mismo. Con meses previos al sistema,
  la primera nómina retiene un poco más (74,21 en vez de 68,02 en
  diciembre).
- Un hijo que cumple 22 en el año deja de contar desde enero: el tope de la
  rebaja baja (de 9 a 7 canastas con un hijo) y la retención sube un poco
  desde el primer mes, sin un salto en el mes del cumpleaños.
- Una salida con subida de sueldo en el mes usa el sueldo nuevo (despido de
  3 sueldos: de 1 446,00 a 1 800,00 en la prueba).
- Quien cuida a un hijo con discapacidad recibe la pista de la protección y
  puede liquidarse con esa causa.
- En la base del dueño y en producción no hay nóminas ni salidas: nada
  calculado cambia. RRHH y contabilidad ven dos avisos legales más (el
  30-abr y los fondos) antes de aprobar una nómina de 2026.
- Pruebas que cambian, citando esta decisión: `verificar-rrhh.sql` §4b
  (74,21 / 25,12 / 182,87 en vez de 68,02 / 23,02 / 176,68, con el cálculo
  en el comentario), `verificar-nomina-revision.sql` §4 (la lista de 2026
  trae también el 30-abr) y `provisiones-de-nomina.test.ts` (la v2 de D68
  ya no es la vigente). Nuevas: `verificar-nomina-revision.sql` §8 a §13 y
  §12b (sin la migración fallan las siete; también dos mutantes del IR de
  enero y dos del recargo del eventual: en 0 dentro de
  `payroll_monthly_remuneration`, la salida da 482 en vez de 650,70, y el
  rol que proyecta con el sueldo solo retiene 76,04 en vez de 94,21) y
  `nomina-confirmada-con-la-ley.test.ts`.
- **Cómo se revierte:** una migración nueva que vuelva a crear
  `payroll_calculate_slip` v2 (`20261029270000`), `employee_dependents_count`
  v1 (`20261013030000`), `employee_protected_status` v1 (`20261013070000`),
  `termination_compute` v2 (`20261027610000`) y `save_employee_leave` v1
  (`20261013050000`); las versiones de los parámetros se corrigen por la
  consola (la anterior está «superseded» y la cita anterior, en
  `decision_note`). No cambia datos de nómina.

## D115 · El formulario 107 de quien sale vence a los 30 días de la salida

**Estado.** Tomada el 4-nov-2026 en el mismo frente que D114. Migración
`20261104105000`; espera E11. Reversible.

**Contexto.** RLRTI art. 96, inciso 2 (las dos investigaciones; el ejecutor
lo releyó): «Cuando el trabajador deje de prestar servicios en relación de
dependencia en una fecha anterior al cierre del ejercicio económico, el
agente de retención entregará el respectivo comprobante dentro de los
treinta días siguientes a la terminación de la relación laboral». El
calendario de G14a solo tenía el 107 anual de enero (LRTI art. 50, aunque la
cita decía «RLRTI art. 96»), y la salida creaba el aviso al IESS, el pago de
la liquidación y el acta del MDT, pero no el 107.

**Decisión.**
- Parámetro `sri_107_exit_days` = 30 (días calendario, desde el día
  siguiente a la salida, sin traslado) y obligación `sri_107_exit` (SRI, de
  un evento, comprobante opcional, sin declaración) que
  `compliance_employee_sync` crea con cada salida; `compliance_dates` le da
  la fecha. Su nombre va en el panel (`admin.hr.filings.kinds`, los 7
  idiomas) y en el correo (`compliance-reminders/text.ts`).
- La cita de `sri_107_deadline` pasa a la LRTI art. 50, en su lugar (como
  D114).

**Descartado.**
- Crearla también en un traslado a otro RUC del mismo negocio: para la ley
  es otro empleador, pero ninguna de las dos investigaciones lo trató; va a
  la sección H.
- Generar ese 107 sin esperar el anexo RDEP (lo sugirió una sola): hoy el
  107 sale del RDEP aprobado (`my_tax_certificates`); va a la sección H.

**Consecuencia.**
- Cada salida suma una obligación en Declaraciones, que vence 30 días
  después; las salidas anteriores al inicio del calendario no la crean.
- Cambian, citando esta decisión: `declaraciones.test.ts` lee el catálogo
  también de esta migración y `nomina-como-dice-la-ley.test.ts` ya no exige
  que la v2 de `compliance_dates` sea la vigente. Nueva:
  `verificar-nomina-revision.sql` §14 (sin la migración: «Obligación
  desconocida»).
- **Cómo se revierte:** una migración que reponga `compliance_dates` v2
  (`20261029258000`) y `compliance_employee_sync` v1 (`20261013080000`); la
  próxima sincronización retira las `sri_107_exit` pendientes
  (`compliance_retire`), y la clase queda en el catálogo por las hechas.

## D116 · Cada cosa en su sucursal: «Nueva orden» la elige, la base la exige al abrir y al cerrar, y el costo, los feriados y los permisos siguen a la sucursal de la fila

**Estado.** Tomada el 4-nov-2026 en el frente «Las sucursales, bien
separadas» del lote 5, con la autorización que el dueño dio para decidir lo
técnico. Migración `20261104110000`; espera la corrida completa sobre una
base nueva (E11). Reversible. Lo que es del negocio y no técnico (el stock
por sucursal, D-2 de `docs/29`; qué informes se parten por sucursal; los
gastos y las compras por sucursal) queda para el dueño, abajo.

**Contexto.** `module_sucursales` está encendido en la base del dueño desde
el 3-nov y Gerencia → Sucursales ya deja abrir otra. La revisión del frente
armó una segunda sucursal (y una segunda entidad legal) dentro de ensayos
con rollback sobre la base del dueño y encontró lo que todavía se mezclaba:
«Nueva orden» nunca mandaba la sucursal (todo iba a la principal y quien
tenía `orders.create` solo en otra recibía `forbidden`); la web avisaba el
servicio y el tope de la principal aunque se eligiera otra; con Facturación
encendida una sucursal se abría sin establecimiento ni puntos de emisión y
cada venta quedaba «sin comprobante»; cerrarla no miraba lo que quedaba
abierto en ella; moverla de entidad con el código de establecimiento ya
usado allá daba un 23505 crudo; `review_cash_session` y
`review_cash_alert` dejaban marcar revisado lo que la RLS no deja leer; el
costo de ventas del día iba entero a la principal; y las horas de un
feriado local se clasificaban con la sucursal de hoy, no con la de ese día.

**Decisión.**
- **«Nueva orden» elige la sucursal.** `my_order_branches()` (nueva, del
  panel) da las sucursales abiertas donde la sesión registra pedidos (el
  dueño, todas; el personal, las de `orders.create`), con sus mesas, su
  servicio y su tope, y las del historial de Gerencia → Órdenes (`history`:
  las mismas que deja leer la vista `order_history`, el dueño o
  `orders.history`; `orders.view` no abre el historial, y sumarlo ofrecía
  en el filtro una sucursal que la vista no muestra). El panel
  arranca en la principal si puede registrar allí y, si no, en la primera
  de su lista; con dos o más, muestra el selector. El pedido, la reserva y
  la cotización del servicio mandan esa sucursal; `create_order`,
  `create_reservation` y `quote_service_charge` la vuelven a validar como
  antes.
- **La web avisa lo de la sucursal elegida.** `get_guided_config()` v3 da el
  `service_charge_pct` y el `final_consumer_cap` de cada sucursal; «Tu
  pedido» y el tope de consumidor final usan los de la elegida. A domicilio
  la base elige el local más cercano y la web no lo sabe: rige el de la
  principal (ver «Pendiente»).
- **Abrir pide lo que la factura necesita.** Con Facturación encendida,
  `save_branch` v5 no crea una sucursal abierta, ni la abre, ni le da la
  web, ni la cambia de entidad estando abierta sin el RUC y el emisor de su
  entidad, su establecimiento y el punto de emisión (factura, del ambiente
  del emisor) de cada caja «pos» activa y, si recibe la web, de su caja
  «Web» (`branch_invoicing_gap`, lo que busca `prepare_invoice`). Responde
  `invalid_state` con el mensaje de lo que falta.
- **Cerrar pide no dejar nada abierto.** Pasar a «cerrada», «cerrada
  temporalmente» o «por abrir» no se puede con reservas abiertas, pedidos
  sin terminar o sin cobrar (los de una reserva cuentan con su reserva) o
  turnos de caja abiertos en ella: `invalid_state` con las tres cifras.
- **Mover de entidad con un código que choca** responde `duplicate` con su
  mensaje antes de pedir la reautenticación; un choque a la vez con otra
  persona, también (`unique_violation`).
- **Revisar pide el permiso donde está la fila.** `review_cash_session`:
  `finance.view` en la sucursal del turno (como `cash_sessions_select`);
  `review_cash_alert`: `finance.view` en todo el negocio (como
  `cash_alerts_select`). F-158 cerró las lecturas; esto, las escrituras.
- **El costo de ventas sigue al pedido, dentro de la entidad del stock.**
  `acct_inventory_day_target` v4 pone cada salida de un pedido en la
  sucursal del pedido si es de la entidad de la principal, y el inventario
  sale de la principal, donde entran las compras mientras el stock sea uno
  solo. Lo que no tiene pedido (ajustes) y lo de una sucursal de **otra**
  entidad queda en la principal, como antes: asentarlo en la otra entidad
  dejaría su inventario en negativo (nunca compró nada), y eso lo resuelve
  D-2, no esta decisión. Con una sola sucursal el asiento no cambia.
- **Los feriados locales son los del lugar de ese día.**
  `employee_hours_detail` v3 toma el ámbito de feriados con la sucursal de
  la historia de cada día (`employee_branch_on`), la misma regla que el rol
  del mes en `payroll_calculate_slip`; `calculate_payroll` v3 guarda y avisa
  los feriados locales, las regiones del décimo cuarto y Galápagos de todas
  las sucursales donde estuvo su personal en el mes
  (`payroll_month_branches`). Se descartó usar la sucursal de la marcación
  (`time_entries.branch_id`): sería otra lectura de la ley sobre dónde rige
  un feriado local y nadie la verificó; queda como pregunta al contador.
- **El historial dice la sucursal.** La vista `order_history` suma
  `branch_id` y `branch_name` al final; Gerencia → Órdenes la muestra y
  filtra por ella cuando se ven dos o más.
- **El aviso del stock.** Mientras D-2 siga abierta, Gerencia → Sucursales
  avisa al crear una sucursal que todas comparten un inventario y las
  mismas recetas, y la premisa de D-2 en `docs/29` deja de decir «mientras
  `module_sucursales` esté apagado».

**Descartado.**
- Darle a `get_payment_options` un parámetro de sucursal: cambiaría su firma
  (`drop` y `create`) y cualquier migración posterior que la vuelva a crear
  sin parámetro dejaría dos versiones y `public.get_payment_options()`
  ambigua dentro de `create_order`. La regla por sucursal viaja en las
  listas de sucursales, que ya se leen.
- Repartir el costo de ventas de una sucursal de otra entidad en esa
  entidad sin cuentas entre empresas ni stock propio (ver arriba).
- Bloquear las ventas de una sucursal de otra entidad mientras D-2 siga
  abierta: es una decisión de negocio del dueño, no técnica.

**Pendiente del dueño (no se decidió aquí).**
- **D-2:** stock y recetas por sucursal (`inventory_movements.branch_id` o
  una tabla de stock por sucursal) o un stock compartido declarado, antes
  de abrir una segunda sucursal de verdad; con ella, las compras por
  sucursal y el costo de ventas de una sucursal de otra entidad.
- **Los informes por sucursal:** qué partes de Finanzas, Marketing e Inicio
  se parten por sucursal y cómo se reparte lo común (gastos fijos, nómina,
  compras); con eso, los gastos fijos con sucursal.
- **Al contador:** qué pasa con los secuenciales de los puntos de emisión
  al cambiar una sucursal de RUC, y dónde rige un feriado local para quien
  trabaja un día en otra sucursal.

**Pendiente técnico (queda abierto; al integrar el lote 5 recibió su número: F-440 en `docs/41`).**
- **Una caja nueva en una sucursal abierta no pide su punto de emisión.**
  La regla de «Abrir pide lo que la factura necesita» se revisa al abrir,
  al dar la web y al mover; `save_cash_register` sigue creando o activando
  una caja «pos» en una sucursal abierta sin su punto de emisión (ensayo
  con rollback del 4-nov: `{ok:true}`, y `branch_invoicing_gap` de esa
  sucursal lo reporta enseguida), y encender Facturación con sucursales
  abiertas tampoco la revisa. No se exige ahí todavía porque dejaría sin
  salida al panel: Gerencia → Sucursales crea cada caja activa
  (`RegisterChips.tsx`), Configuración → Facturación solo lista las cajas
  activas (`lib/sri.ts`) y el punto de emisión se carga sobre una caja que
  ya existe. Cerrarlo pide las dos pantallas y la regla juntas (crear la
  caja inactiva con Facturación encendida, listar las inactivas en
  Facturación y exigir el punto al activarla). Mientras tanto, la venta de
  esa caja responde en `prepare_invoice` «La caja de este pedido no tiene
  punto de emisión» y queda sin comprobante; el manual de Gerencia pide
  cargar el punto apenas se crea la caja.

**Consecuencia.**
- Cambian tres pruebas existentes, citando esta decisión:
  `verificar-cajas-y-arbol.sql` §5 y `verificar-reautenticacion-ajustes.sql`
  §4 apagan Facturación en su bloque (prueban la caja «pos» y la
  reautenticación, como en una base nueva; con Facturación encendida abrir y
  mover piden además lo de la factura), y `verificar-ordenes-historial.sql`
  §3 admite `branch_id` y `branch_name` en la vista (no son datos de
  contacto). En `tests/unit/nomina-como-dice-la-ley.test.ts`,
  `employee_hours_detail` y `calculate_payroll` de `20261029250000` pasan a
  probarse en su lugar de la cadena (D83); la vigente la cuida
  `tests/unit/sucursales-separadas-sql.test.ts`.
- Al integrar el lote 5 (4-nov) cambia una cuarta, por lo mismo:
  `verificar-pedido-guiado.sql` §6 apaga Facturación en su bloque. Con
  Facturación encendida (la base del dueño), su §6f, que da la web a otra
  sucursal, responde `invalid_state` por el punto de emisión de la caja
  «Web»; el frente no lo vio porque esa suite se detiene antes, en §2a, por
  el stock de la base del dueño (F-365), y en una base nueva Facturación
  está apagada.
- Prueba nueva: `verificar-sucursales-separadas.sql` (ocho bloques; sin la
  migración fallan los ocho) y `sucursales-separadas-sql.test.ts` (cada
  función copiada es la anterior con su cambio); en
  `tests/unit/pedido-guiado.test.ts`, la sucursal de «Nueva orden», las del
  historial y la regla de cada sucursal. El bloque 8 prueba también
  `calculate_payroll` v3 (8c: la nómina de diciembre de quien estuvo en la
  matriz y hoy está en otra sucursal guarda `local_holidays@EC-sierra-quito`
  y no avisa que esa otra no tiene cantón); con la v2 sobre la migración
  falla solo 8c. El bloque 1 prueba que el historial de quien tiene
  `orders.history` en la principal y `orders.view` en otra es solo la
  principal; con una lista que sumara `orders.view`, falla solo el 1.
- La verificación del frente (4-nov) cambió la lista `seen` (que juntaba
  `orders.view` y `orders.history`) por `history`, la de la vista: el bloque
  1 de la suite y el caso de `parseOrderBranches` en `pedido-guiado.test.ts`
  cambian con ella. Se quitó `branchLabel` (`lib/order-branches-pure.ts`) y
  su caso: solo lo usaba la prueba, para la lista de Órdenes de hoy, que
  todavía no muestra la sucursal (F-441 en `docs/41`, desde la integración
  del lote 5).
- **Cómo se revierte:** una migración nueva que vuelva a crear
  `get_guided_config` v2, `save_branch` v4, `review_cash_session` y
  `review_cash_alert` v1, `acct_inventory_day_target` v3,
  `employee_hours_detail` v2, `calculate_payroll` v2 y la vista sin las dos
  columnas (`drop view` y `create view`, con su `revoke`), y borre
  `my_order_branches`, `branch_invoicing_gap` y `payroll_month_branches`; no
  cambia datos.

## D117 · Cada sucursal con su stock: los saldos por sucursal, el traslado al costo dentro de la misma empresa y el costo de ventas donde salió

**Estado.** Tomada el 4-nov-2026 en el frente «Stock por sucursal» del lote 6
(el dueño: «el stock por sucursal por si acaso»), sobre el diseño del
revisor y con la autorización que dio para decidir lo técnico. Migraciones
`20261104120000` (los saldos y lo que los mueve) y `20261104125000` (las
lecturas y los libros); esperan la corrida completa sobre una base nueva
(E11). Reversible. Cierra la parte técnica de D-2 de `docs/29`; lo que es del
negocio queda abajo, en «Pendiente del dueño».

**Contexto.** Hasta aquí había una sola cantidad por insumo
(`inventory_items.quantity`) para todo el negocio. Con `module_sucursales`
encendido y Gerencia → Sucursales dejando abrir otra (D116), una venta en una
sucursal descontaba del stock de todas, «Agotado» se calculaba con el total y
una sucursal de otro RUC vendía lo que había comprado la principal (D116 dejó
su costo de ventas en la principal porque no tenía stock propio). D116 avisaba
al crear una sucursal que todas compartían un inventario.

**Decisión.**
- **Dónde vive la cantidad.** Una tabla de saldos `inventory_stock` (insumo ×
  sucursal: cantidad, costo promedio y un mínimo propio) y la sucursal en cada
  movimiento (`inventory_movements.branch_id`). Los movimientos siguen siendo
  la verdad y la fila, la caché (el diseño de H34 con otra clave);
  `inventory_items.quantity` y `avg_cost` quedan como la caché del total del
  negocio. Se eligió la tabla y no saldos derivados de los movimientos: el
  stock necesita una fila que bloquear, un CHECK de no negativo y un promedio
  vigente por sucursal. Todo el stock y el historial de hoy pasan a la
  principal; una sucursal nueva empieza en 0.
- **Una sola puerta.** `inventory_apply` v4 bloquea primero el insumo (el orden
  global de F-16a no cambia) y después su fila de la sucursal, aplica las
  fórmulas de la v3 sobre esa sucursal y anota la sucursal. Todo llamador de
  producción pasa la sucursal; sin ella (mantenimiento y pruebas), la del
  pedido, la de la compra o la principal.
- **El costo promedio, por sucursal.** La sucursal es una bodega dentro de su
  entidad (RUC): cada compra mueve solo el promedio de su sucursal; la venta,
  la merma, la cortesía y el ajuste salen al de su sucursal; el valor del
  negocio es Σ cantidad × promedio de cada sucursal. Por D69 (lo comparable
  compara lo mismo: el inventario valorado de una sucursal es lo que sus
  libros dicen de ella), D70 (cada salida se asienta donde salió) y las
  entidades de D116 (un promedio del negocio mezclaría el costo de dos
  empresas). `inventory_items.avg_cost` queda como el promedio ponderado del
  negocio, para mostrar y para `finance_dish_margin`.
- **La receta es una para todas.** La carta, los precios y `recipes` no tienen
  sucursal; lo que cambia es de qué stock sale. Una venta sale del stock de la
  sucursal del pedido (`create_order` v30), y lo demás de un pedido (cancelar,
  reactivar, la reserva el día de cocina, aplazarla, borrar, las cortesías, el
  plato rehecho, quitar y anular) sale y vuelve a esa misma sucursal
  (`orders.branch_id` no cambia después de crear el pedido). Al anular o quitar
  algo ya preparado, la devolución previa a la merma va al promedio de la
  sucursal del pedido: con el del negocio, devolución y merma saldrían a
  costos distintos y moverían el promedio de la sucursal.
- **El traslado.** `transfer_stock` mueve stock entre dos sucursales **de la
  misma entidad legal**, al costo (sale del origen a su promedio y entra al
  destino a ese mismo costo, aunque sea 0), con motivo de 3 a 300 caracteres,
  el permiso `inventory.manage` en las dos (o el dueño) y su bitácora. Un tipo
  nuevo, `traslado`, une sus dos patas con `transfer_id`; Finanzas y el costo
  de ventas no lo cuentan (suman por tipos con nombre).
- **Compras, ajustes, mínimos y permisos, por sucursal.** La compra lleva su
  sucursal (por omisión, la principal; la del hogar, la principal), entra a su
  stock, se anula sobre ella y se asienta en su entidad. El ajuste y la merma
  reciben la sucursal y piden el permiso allí; el ajuste a lo contado bloquea
  el insumo antes de leer el saldo (en una sentencia aparte: la que espera el
  bloqueo no ve la venta que se confirmó en otra tabla). «Nueva compra» elige
  la sucursal donde la sesión compra (`my_purchase_branches`): sin eso, una
  sucursal de otro RUC no tendría cómo recibir stock. El mínimo del insumo vale para cada
  sucursal y cada una puede tener una excepción (`set_stock_minimum`). La RLS
  de los saldos y de los movimientos mira la sucursal de la fila (F-158: un
  permiso de una sucursal no abre las otras); el catálogo sigue siendo de todo
  el negocio. Quien lleva el inventario de una sola sucursal ve en Inventario
  el stock de esa (no el total, que no puede leer).
- **Lo que se lee.** «Agotado» y las porciones por sucursal sin cambiar la
  firma de las RPC públicas (`by_branch`, como D116 con `get_payment_options`);
  la web usa lo del local elegido en mesa y retiro, y a domicilio lo de la
  principal (la base elige el local más cercano y la web no lo sabe, la misma
  regla de D116 para el servicio y el tope). La producción posible y la
  compra sugerida, por sucursal o «todas»; la compra sugerida de «todas» es la
  suma de lo que le falta a cada sucursal abierta (el sobrante de una no
  compensa el faltante de otra: eso es un traslado). El objetivo de producción
  vale para cada sucursal abierta.
- **Los libros.** El costo de ventas del día es un origen por día **y por
  entidad** (`YYYY-MM-DD` para la de la principal, el id de siempre, y
  `YYYY-MM-DD:<entidad>` para otra): la regla de D116 generalizada (lo que era
  «la principal» pasa a ser «la sucursal del movimiento»); el inventario sale
  de cada sucursal del movimiento y el traslado suma 0 dentro de la entidad.
  Con el historial, todo en la principal, da los asientos de la v4.
- **Cerrar una sucursal** con stock no se puede (`save_branch` v6): primero se
  traslada o se registra como merma. «Cerrada temporalmente» y «por abrir» sí.
- **Con una sola sucursal todo da lo de antes**: el mismo guion de un día (dos
  compras, una venta, cancelar y reactivar, anular con merma, una cortesía, un
  plato rehecho, una reserva aplazada que pasa a cocina, un ajuste, una merma
  y anular una compra) dio las mismas 34 cifras con y sin las migraciones
  (movimientos, saldo, promedio, valoración, Finanzas, el asiento, agotado,
  porciones, producción posible y cobertura).

**Descartado.**
- Saldos derivados de los movimientos sin tabla: sumar en cada venta sería más
  lento y dos ventas en sucursales distintas no tendrían una fila común que
  las ordene.
- El promedio por entidad (habría que bloquear todas las filas de la entidad
  en cada compra) o del negocio (mezcla dos RUC).
- Recetas por sucursal, mientras el dueño no pida cartas distintas.
- El traslado entre RUC distintos: es una venta entre empresas y la registra
  el contador.
- Cambiar la firma de `menu_portions_compute`, `inventory_coverage_rows` e
  `inventory_production_possible`: las de antes quedan y llaman a la nueva con
  la sucursal en null (la regla vive en una sola), porque las suites que miran
  sus permisos por la firma y quienes las llaman con un argumento siguen
  igual.

**Pendiente del dueño (no se decidió aquí).**
- Que una sola receta, el objetivo de producción y el mínimo valgan para cada
  sucursal; que una sucursal nueva empiece en 0; que a domicilio la web mire el
  stock de la principal. Con dos o más sucursales eso tiene un costo: si el
  local que entrega no tiene el plato, el cliente se entera al confirmar, con
  el mensaje de agotado de siempre («Hace un momento alguien pidió…»), que en
  ese caso no es cierto. La web ya conoce el local de entrega antes de la carta
  (`delivery_zone_for`, que hoy da solo su nombre y ningún id); usar su
  agotado o cambiar el mensaje queda para esta misma decisión.
- Partir Finanzas, Marketing e Inicio por sucursal (D116): con `branch_id` en
  los movimientos el filtro después es directo.
- Al contador: que el promedio ponderado por sucursal es lo que quiere para
  los libros (el repositorio no cita la NIC 2 ni la Sección 13 de la NIIF para
  las PYMES; no se verificó aquí).

**Pendiente técnico** (al integrar recibe su número en `docs/41`):
- Mover una sucursal a otra entidad con stock la cambia de RUC sin una venta
  (y el costo de ventas de días ya pasados se vuelve a calcular con la entidad
  de hoy); `save_branch` debería pedir antes el traslado, como al cerrar.
- Lo que vuelve de un pedido viejo de una sucursal ya «cerrada» (una
  anulación o una devolución) entra al stock de esa sucursal, que Inventario
  ya no muestra.
- Las pantallas que faltan con dos o más sucursales: el mínimo propio de una
  sucursal no tiene pantalla (`set_stock_minimum` ya está), Producción posible
  y Marketing → Compras no tienen selector (las funciones ya reciben la
  sucursal) e Inventario no ofrece «Todas».
- Quien lleva el inventario de una sola sucursal ve su stock, pero no las
  recetas (`recipes` pide el permiso en todo el negocio): los mínimos que salen
  de las recetas no se le calculan, y el selector de insumos de Movimientos
  (que lee `inventory_items`) le sale vacío.

**Consecuencia.**
- Cambian dos suites, citando esta decisión: `verificar-pedido-guiado.sql` §1
  y `verificar-domicilio-cercano.sql` (la sucursal nueva recibe el stock de la
  Limonada que pide su pedido de prueba: una sucursal nueva empieza en 0 y lo
  que prueban es la elección del local). En las unitarias que fijaban la
  vigente (`anular-compra-promedio`, `asientos-sin-sqlerrm`,
  `gastos-inventario-sql`, `registrada-por-error-sql`,
  `reserva-descuenta-en-cocina`, `sucursales-separadas-sql`, `web-agotado-sql`
  y `web-terminos-y-transferencia-sql`), cada versión pasa a su lugar en la
  cadena (D83) y la vigente la cuida `stock-por-sucursal-sql.test.ts` (la de
  `acct_purchase_target`, desde D121, `compra-sin-stock-sql.test.ts`);
  `inventario-movimientos.test.ts` suma la etiqueta del tipo nuevo.
- Con lo que pidió la verificación del frente (4-nov), también citando esta
  decisión: `inventario-sucursales.test.ts` arma el caso «una sola sucursal»
  con `all` (el de quien ve todo el negocio) y suma el de quien lleva una
  sola; `verificar-bloqueo-stock.mjs` siembra los saldos de la principal en su
  carga sin disparadores (`inventory_apply` ya no los inventa).
- Pruebas nuevas: `verificar-stock-por-sucursal.sql` (diez bloques; sin las
  migraciones falla en el primero; con un `create_order` que lee el total o un
  traslado sin la regla de la entidad, en el 2 o el 5), el segundo caso de
  `verificar-bloqueo-stock.mjs` (un ajuste a lo contado mientras se confirma
  una venta deja lo contado) y `stock-por-sucursal-sql.test.ts`.
- **Cómo se revierte:** una migración nueva que vuelva a crear las versiones
  anteriores (las cita cada sección de las dos migraciones), con
  `inventory_apply` de 8 argumentos; `inventory_stock`, `branch_id` y
  `transfer_id` quedan sin uso, porque borrarlos sería destructivo.

## D118 · Lo que el personal no cierra solo: con Envíos encendido, un domicilio sale por el despacho, y una salida mayor que la caja se autoriza

**Estado.** Tomada el 4-nov-2026 en el frente «Flujos de órdenes, cobros y
caja» del lote 6, con la autorización que el dueño dio para decidir lo
técnico («tienes permisos maestros», 4-nov). Migraciones `20261104130000`
y `20261104136000` (§1), `20261104135000` y `20261104137000` (§2); las
segundas de cada sección salen de la verificación del frente. Ensayadas con
rollback sobre la base del dueño y sin aplicar; esperan la corrida completa
sobre una base nueva (E11). Reversibles. Quién más despacha queda para el
dueño («Pendiente»).

**Contexto (§1).** H17 dice que, con Envíos encendido, en un domicilio el
botón de cocina «Enviar con motorizado» se reemplaza por el panel de envío,
y G03, que el despacho es del dueño (`dispatch_order` valida `is_admin()`).
La página de Órdenes solo le daba el contexto del despacho al dueño y la
tarjeta decidía con él si había Envíos: para el personal, sin contexto, el
botón seguía. El ensayo J3 del revisor del lote 6 (un Encargado de caja y un
domicilio por teléfono con 2,00 de envío) lo mostró: el PATCH pasaba
(`UPDATE 1`, 0 viajes en `order_delivery`), y después `dispatch_order`
respondía `invalid_state`, `mark_driver_paid` `not_found` y `delivery_costs`
del día daba 0 envíos y 0 cobrados. El envío no se le pagaba al motorizado
ni aparecía en el reporte.

**Decisión (§1).** Se aplica la regla de H17 y G03 como estaba escrita, para
todos y en la base:
- `orders_action_guard` v12: con `module_envios` encendido, un domicilio no
  pasa de «Preparando» a «En camino» por la API, tampoco el dueño (F-18):
  P0001 con un texto para el personal. Lo da `dispatch_order`, que registra
  el viaje. Con Envíos apagado, el botón de cocina sigue como siempre. Los
  saltos desde otro estado siguen con el texto de D52.
- `orders_birth_guard` v2 (`20261104136000`; la verificación encontró el
  otro camino): el guardián solo mira los UPDATE, y `create_order` acepta
  del dueño y del personal con `orders.create` el estado inicial. Con
  Envíos encendido, el Encargado de caja creaba por la API un domicilio que
  nacía en «motorizado» o «entregado», sin viaje (ensayo del verificador).
  Ahora, con Envíos encendido, un domicilio que registra la sesión que llama
  (`created_by = auth.uid()`, lo que `create_order` pone justo cuando acepta
  el estado) no nace en «motorizado», «retirada» ni «entregado» (P0001):
  «retirada» también, porque de ahí pasa a «entregado» por la API.
  `create_order` lo atrapa con su `when others` y responde
  `internal_error`: no crea el pedido ni descuenta nada. El panel siempre lo
  manda en «Preparando».
- La página lee el interruptor para todos (`loadDispatchState`) y la tarjeta
  saca el botón de `cardKitchenStep`: el dueño ve el panel de envío y el
  personal, un aviso de que lo despacha el administrador. Si el panel del
  dueño no se pudo leer (los motorizados), su tarjeta dice el error de carga
  (`admin.dispatch.load_failed`, `dispatchState` y `dispatchView`), no el
  aviso del personal (C11).
- Pruebas que cambian por esta decisión: `verificar-columnas-protegidas.sql`
  §8 apaga Envíos dentro de su transacción (su tabla es la de Envíos
  apagado, y la base del dueño lo tiene encendido) y
  `orden-de-la-cocina.test.ts` fija el lugar de la v11 en la cadena (D83).
  Nuevas: `verificar-envio-por-el-despacho.sql` (§5, el nacimiento, desde
  la verificación), `envio-por-el-despacho.test.ts` (con `dispatchState` y
  `dispatchView`), `domicilio-no-nace-en-camino.test.ts` y la cuarta prueba
  de `envios.spec.ts` (con una cuenta del Encargado de caja).

**Descartado (§1).**
- Un permiso nuevo para que el personal despache (`orders.dispatch` en
  `dispatch_order` y `mark_driver_paid`, y el panel de envío para quien lo
  tenga): cambia quién maneja a los motorizados (sus teléfonos), los costos
  y sus pagos; lo decide el dueño.
- Que `dispatch_order` complete el viaje de un domicilio que ya salió sin
  él: deja un rato en que el pedido va «En camino» sin motorizado ni costo y
  abre un camino para escribir un viaje sobre un pedido que ya salió, lo que
  D94 cerró.
- Quitar solo el botón: la base seguiría aceptando el PATCH de una pantalla
  vieja (la seguridad vive en Postgres).
- El nacimiento en `create_order` (una versión nueva con
  `{ok:false, error:'invalid_input'}` y su texto, o que lo baje a
  «preparando»): son 1 100 líneas, y el frente de stock por sucursal del
  mismo lote (D117) la redefine en otra migración; una copia aquí, con fecha
  posterior, borraría ese cambio al integrar. El disparador cierra el camino
  sin tocarla, como D51 con la reserva. Bajarlo en silencio, además,
  cambiaría lo que pidió quien llama sin decírselo.
- Mirar solo `auth.uid()` (como D51): las suites que siembran ventas
  históricas como postgres con la sesión del dueño puesta
  (`verificar-finanzas`, `verificar-finanzas-calor`,
  `verificar-contabilidad`) fallaban en una base con Envíos encendido; esas
  filas no tienen autor, y el panel siempre lo pone.

**Consecuencia (§1).** Con Envíos encendido, si el dueño no está, un
domicilio espera en «Preparando» hasta que él lo despache; si prefiere que
el personal lo saque con el botón, apaga Envíos asistidos (y el viaje no se
registra). El manual de Órdenes lo dice. Un domicilio que llega por la API
en «En camino», «Lista para retirar» o «Entregada» con Envíos encendido
sale de `create_order` como `internal_error` (el texto queda en su
WARNING), como la reserva de D51; si alguna vez hace falta decirlo con su
propio código, se hace la próxima vez que se toque `create_order`. Las
semillas sin sesión o sin autor no pasan por aquí.

**Pendiente (para el dueño).** ¿Quién más despacha? Si debe hacerlo el
Encargado de caja, va como un permiso nuevo (la primera salida descartada),
con su migración, sus pruebas y el panel de envío para ese permiso.

**Cómo se revierte (§1).** Una migración nueva que vuelva a la v11 de
`orders_action_guard` (`20261030110000`) y a la v1 de `orders_birth_guard`
(`20261029110000`); no cambia datos.

**Contexto (§2).** `register_cash_movement` v3 (F-137) revisaba que el monto
fuera mayor que 0 y no pasara de 100000, y el umbral de aprobación (50 de
fábrica, sumado con las salidas y los retiros del turno), pero no lo
comparaba con lo que el turno debería tener. En el ensayo I5 del revisor
(un turno con 20 de fondo, el anticipo retenido de 22,00 de una reserva que
no llegó y otro de 11,00 que entró y se devolvió: 42,00 esperados), un
retiro de 45 pasó sin autorización y lo esperado quedó en -3,00. El conteo
es ciego: la caja no ve cuánto hay y la pantalla manda el monto sin tope.

**Decisión (§2).**
- `register_cash_movement` v4: con el turno ya bloqueado, una salida o un
  retiro que no pide autorización por el umbral y que dejaría
  `cash_expected(turno)` bajo 0 la pide (`needs_approval`). Mientras
  espera, lo esperado no lo cuenta, como a toda salida por autorizar; si
  otra persona lo autoriza, cuenta.
- La respuesta no dice cuánto hay (`summed` sigue en false); la bitácora
  anota `over_expected` para quien la revisa. Llevar lo esperado justo a 0
  no pide nada, ni una entrada.
- El aviso de la pantalla del turno lo dice, sin el monto
  (`approval_hint`, en los 7 idiomas).
- `my_cash_context` v4 (`20261104137000`; la verificación notó que quien
  autoriza no sabía por qué se le pedía): cada fila de lo pendiente trae
  `over_expected`, si es una salida o un retiro que, autorizado ahora,
  dejaría lo esperado del turno bajo 0. Se calcula al leer, con lo que entró
  y salió hasta ese momento. Solo lo recibe quien tiene `cash.supervise` en
  esa sucursal y nunca quien lo registró: la caja sigue sin el dato ni lo
  esperado. La lista lo dice con `approval_over_expected` (7 idiomas), sin
  el monto de lo esperado.
- Pruebas: `verificar-caja-retiros.sql` §3 (nueva; sin la migración falla;
  desde la verificación también con un retiro, no solo una salida) y §4
  (quien autoriza; sin la migración falla), `salida-mayor-que-la-caja.test.ts`
  y `quien-autoriza-ve-la-caja.test.ts`; ninguna existente cambia.

**Descartado (§2).**
- Rechazarlo con un mensaje: el cajón puede tener efectivo que no se
  registró (un fondo mal escrito, un cobro sin registrar), y un rechazo
  dejaría a la caja sin salida; quien autoriza decide.
- Restar también las salidas que esperan autorización: lo esperado es lo
  que usa el cierre, y una salida por autorizar todavía no cuenta; al
  autorizarla, quien autoriza decide (puede dejar lo esperado bajo 0), y
  desde `my_cash_context` v4 lo sabe.
- Guardar el motivo al registrar (una columna en `cash_movements` o leer
  `over_expected` de la bitácora): diría lo que pasaba entonces, no lo que
  pasa al autorizar (un cobro en efectivo o una salida autorizada después lo
  cambian), y una columna de `cash_movements` la leería también la caja.

**Cómo se revierte (§2).** Una migración nueva que vuelva a la v3 de
`register_cash_movement` (`20261027230000`) y a la v3 de `my_cash_context`
(`20261027290000`); no cambia datos.

## D119 · Finanzas: cada cifra cuadra con la base y cada pantalla dice de qué sale su cifra

**Estado.** Tomada el 4-nov-2026 en el lote 6, frente r2 («Finanzas: cada
cifra cuadra con la base»), sobre la revisión de Finanzas del mismo día, con
la autorización que el dueño dio para decidir lo técnico y su orden del 4-nov
(«revisa que los flujos estén bien… que todo funcione correctamente, por
ejemplo Finanzas»). Migraciones `20261104140000` y `20261104145000` (Platos);
esperan la corrida completa de E11. Reversible. Lo que es del contador queda abajo, en «Pendiente».

**Contexto.** La revisión armó un escenario de 16 pedidos de octubre y
noviembre de 2026 (con IVA general, cortesía, anulación con merma, devolución
de un pedido de octubre hecha en noviembre, plato quitado, reserva futura,
dos «Arriendo» del mismo nombre, nómina cerrada y presupuesto) en ensayos con
rollback y comparó cada cifra con el cálculo a mano. La mayoría cuadró
(Resultados, el flujo día por día, `daily_points`, la cabecera de Órdenes, la
proyección, el presupuesto, el hogar, Cuándo vendo). Lo que no cuadraba:
- el **saldo proyectado a 30 días** restaba dos veces los gastos (el ritmo ya
  los traía y «Por pagar» los volvía a restar): un gasto de 100 al mes sin
  ventas daba −196,90 cuando sale 99,57;
- en **Resultados**, devolver en noviembre un pedido de octubre lo sacaba de
  las ventas de octubre, pero su costo se quedaba en octubre y la devolución
  del costo bajaba el de noviembre;
- la fila de un gasto en el detalle por rubro mostraba solo el primero de dos
  con el mismo nombre (480,00) y el rubro sumaba los dos (780,00);
- el flujo redondeaba cada día de un gasto prorrateado: 100 al mes daba 99,90
  en noviembre y 100,13 en octubre;
- **Pérdidas** sumaba el 10 % de servicio devuelto (11,00) y el flujo no
  (10,00);
- con el registro de turismo, Finanzas le cobraba al envío la tarifa de
  turismo y la factura la general;
- el **Contraste** comparaba los días que van del mes con el mes anterior
  entero (el 4-nov, cuatro días contra treinta y uno: los gastos «bajaban»
  88 % en verde);
- **Resultados y Hogar** pedían un rango de días y la base devolvía los
  meses enteros;
- el CSV de **Cuándo vendo** bajaba con punto decimal, el único de Finanzas
  fuera de D99;
- el **flujo** pintaba las formas de pago con la clave de la base
  («efectivo», «otro»), también con el panel en inglés;
- textos que no decían lo que hace su cifra: el gráfico del Resumen «suma lo
  cobrado» (dibuja lo vendido), la pista del equilibrio no nombraba la nómina
  ni la depreciación y «Mermas» sumaba las cortesías, «lo que queda después
  del hogar» salía con dos cifras para el mismo mes sin decir de qué salía
  cada una, Resultados del mes en curso resta los gastos del mes entero y
  cuenta las reservas futuras mientras el Resumen va hasta hoy, y `docs/05`
  decía que todas las pantallas de Finanzas avanzadas bajan su CSV.

**Decisión.**
1. **El saldo proyectado no cuenta dos veces los gastos.** El ritmo diario es
   el promedio de (neto + gastos del restaurante) de los últimos 28 días del
   rango o de los que tenga; los gastos, que tienen fecha conocida, van
   enteros en «Por pagar a 30 días», como antes. `finance_cashflow` v8 trae
   `trend_days` y la tarjeta dice «Ritmo diario sin gastos (N días)».
2. **Los gastos del mes en el flujo suman lo de Resultados.** Cada día lleva
   lo acumulado del gasto en su mes (desde el primer día del rango) menos lo
   acumulado hasta el día anterior, con `expense_amount_between`: el mes da
   100,00 y ningún día pierde ni gana centavos frente al total.
3. **En Resultados el costo de ventas sigue a su venta.** Los movimientos
   «venta» y «devolución» de un pedido van al mes de la venta del pedido
   (`order_sale_at`), como la venta; sin pedido, por su fecha. Resultados
   sigue siendo el de gestión «por la fecha del pedido» (`docs/38` §2): un
   pedido devuelto o anulado deja de ser una venta de su mes, y su costo
   también. La devolución sale de ese mes **al costo con que salió la
   venta** (la última «venta» de ese pedido e insumo, la regla de
   `inventory_apply`). Al anular con merma o quitar un plato ya preparado,
   lo usado vuelve al promedio del día y sale a merma a ese promedio
   (`order_void_waste`, `order_remove_item`); si el promedio cambió desde la
   venta, lo que volvió de más o de menos queda en el mes de la devolución,
   con su merma. Así el mes de la venta queda con el costo de lo que sigue
   vendido y el pedido anulado cuesta, en total, lo que salió del
   inventario al venderlo. Lo vio la verificación del frente: con la
   devolución entera en junio, su sonda dejaba junio en 8,57 cuando las 4
   unidades que siguen vendidas costaban 10,00 (ahora, 10,00), y §21f, en
   11,00 cuando lo vendido costó 12,50. La devolución del dinero sigue en el flujo el
   día que salió (D73) y en los libros con su nota de crédito (`docs/36`).
4. **Lo devuelto en Pérdidas va sin el 10 %** (`amount − service_share`), en
   el tipo, el plato, el motivo y los errores por turno, como el flujo (D73):
   el servicio nunca fue ingreso del restaurante.
5. **El IVA del envío es el de la factura** también con turismo: tarifa
   general sin la de turismo (`finance_vat_between` v3, la regla de
   `order_tax_lines`).
6. **El Contraste compara lo mismo (la línea de D69).** «Este mes» y «Este
   año» van contra los mismos días del periodo anterior (hasta el mismo día;
   si ese mes es más corto, hasta su último día). Los textos lo dicen.
7. **Resultados y Hogar van por meses completos.** Un rango que empieza o
   termina dentro de un mes se lleva al mes entero (el formulario lo muestra
   así y la descarga se llama así) y la pantalla lo avisa.
8. **El CSV de Cuándo vendo lleva la coma decimal**: D99 se extiende a él
   (`csvAmount` en ventas, ticket y por semana; `csvNumber` en hora, pedidos
   y veces).
9. **Cada texto dice de qué sale su cifra**, en los siete idiomas: el
   gráfico del Resumen suma lo vendido (cobrado o no, sin el 10 %); el
   equilibrio nombra la nómina y la depreciación y el rubro es «Mermas y
   cortesías»; el Resumen dice «hasta hoy» y Hogar «del mes entero», y la
   pista de Hogar y el manual dicen que son **dos cuentas distintas** que
   no coinciden ni al cerrar el mes (el Resumen resta todo lo comprado;
   Resultados, el costo de lo vendido en vez de las compras de inventario, y
   además las mermas, los ajustes, las cortesías, los motorizados, las
   salidas y utilidades y la depreciación); no se cambió ninguna de las dos
   cuentas. Pérdidas dice que lo devuelto va sin el 10 %, como el Flujo de
   caja. El mes en curso en Resultados avisa
   que resta los gastos del mes entero y cuenta las reservas de los días que
   faltan; la Proyección, que no suma aparte las reservas ya agendadas; las
   formas de pago del flujo con su nombre. `docs/05` dice cuáles pantallas
   bajan CSV.
10. **Platos va sin IVA (D72).** El margen y su % salen del precio sin IVA
    (la tarifa de hoy del local principal, la regla de la producción
    posible, D48) y la contribución del ingreso sin IVA: lo de cada línea
    menos su IVA con la regla de la factura, las ventas netas de
    Resultados. Esa regla vive en una sola función interna nueva,
    `finance_sale_tax_lines`, y `finance_vat_between` pasa a ser su suma
    por día. `price` y `revenue` siguen con IVA en la respuesta. El costo
    sigue siendo el de la receta al costo promedio de hoy (los movimientos
    no dicen de qué plato salen) y la pista lo dice.

**Descartado.**
- (1) Dejar el ritmo como estaba y que «Por pagar» trajera solo los
  motorizados: un gasto con día de cobro fuera de las últimas 4 semanas (el
  arriendo del día 5 visto el 4) no entraría en ningún lado, y la tarjeta
  dejaría de decir lo que vence. Sacar también la nómina del ritmo y estimar
  la del mes que viene: la nómina sale del flujo solo cuando se cierra en
  RRHH (D73) y no hay una cifra de la siguiente sin inventarla.
- (2) Una función nueva sin redondeo (duplicaría la regla de
  `expense_amount_between`) o dejar los centavos que sobran en el último día
  (el último día cambiaría según el rango que se mire).
- (3) Dejar la venta en su mes y restar la devolución en el mes en que se
  hizo, con una línea «Devoluciones» (lo que hacen los libros con la nota de
  crédito): cambiaría la definición de Resultados de gestión, pediría el IVA
  de lo devuelto por mes y repetiría en Finanzas lo que ya hace Contabilidad.
  Queda como pregunta al contador. Llevar toda la devolución al mes de la
  venta, a su costo del día (la primera versión de este frente): con un
  cambio del promedio, el mes de la venta cargaba esa diferencia. Valorar
  la merma del pedido anulado al costo de su venta: cambiaría
  `order_void_waste`, `order_remove_item`, Pérdidas y los libros, que leen
  el movimiento.
- (6) Mantener el mes anterior completo y solo decirlo: con el porcentaje en
  verde o en rojo, la comparación seguiría diciendo que los gastos bajaron.
- (7) Elegir por mes con `MonthNav` (Presupuesto y Proyección): un rango de
  varios meses no cabe en él, y cambiaría la dirección que usan la e2e y los
  enlaces.
- (9) Que el Resumen use el mes entero o que Hogar vaya hasta hoy: son dos
  preguntas distintas (cómo voy y cómo cerró el mes); se nombran.
- (10) La base sin IVA de la factura (`base`) como ingreso del plato: por el
  redondeo de cada línea, base + IVA puede pasar un centavo de lo cobrado
  (10,00 → 8,70 + 1,31), y lo de los platos no cuadraría con las ventas
  netas de Resultados (lo cobrado − el IVA). Costear lo vendido con el
  costo de los movimientos: no dicen de qué plato del pedido salieron.

**Pendiente (no se decidió aquí).**
- **Al contador:** si prefiere que Resultados muestre la devolución en el
  mes en que se hizo, con una línea «Devoluciones», como los libros (3).

**Consecuencia.**
- Finanzas → Flujo de caja: el saldo proyectado deja de restar de más lo que
  ya traía el ritmo (unos 28,89 al día de arriendo y luz en el escenario de
  la revisión) y la tarjeta del ritmo dice los días; cada día dice sus formas
  de pago con su nombre. Resultados: el costo de ventas de un mes ya no
  cambia por una devolución de otro mes; la fila de un gasto suma sus
  homónimos; un rango dentro del mes se lleva al mes entero, con aviso.
  Pérdidas: lo devuelto baja el 10 % y la pista lo dice. El Contraste del mes y del año compara
  los mismos días. Las cinco formas de pago del flujo se tradujeron con IA
  en francés, italiano, alemán, portugués y chino y quedan en
  `messages/pendientes` como `auto_ai`, hasta que una persona las revise
  (`docs/20`). En la base del dueño (sin pedidos, RIMPE, sin turismo)
  ninguna cifra guardada cambia: solo se leen distinto.
- Pruebas que cambian, citando esta decisión: `finanzas-periodos.test.ts` y
  `finanzas-lib.test.ts` (el periodo anterior del calendario va hasta el
  mismo día), `finanzas-calor.test.ts` (el CSV con la coma), y en
  `verificar-sembrador-finanzas.sql` la fórmula del costo de ventas (§1) y la
  de lo devuelto (§4); con Platos, `verificar-finanzas.sql` §2 (espera el
  margen y la contribución sin IVA con la tarifa vigente: en RIMPE, los 7,50
  y 37,50 de siempre; con IVA general, 6,20 y 30,97) y
  `verificar-recetas-variantes.sql` §3 (la contribución sale de
  `revenue_ex_vat`, con `is distinct from` y la clave no nula: con `<>`
  pasaba sin el arreglo). Como pide D83, `estados-claros-sql.test.ts` pasa a
  fijar el lugar de la v9 de `finance_pnl` en la cadena (la vigente la cuida
  `finanzas-cada-cifra-sql.test.ts`), y `migraciones-cambios.ts` suma el
  parámetro `next` para eso.
- Pruebas nuevas: `verificar-finanzas.sql` §21a–§21d y §21f (anulado con
  merma después de un cambio del promedio) y
  `verificar-perdidas-reporte.sql` §4 (sin la migración fallan los seis
  bloques, ensayo con rollback del 4-nov), `finanzas-cada-cifra-sql.test.ts`
  (cada función es la anterior con su cambio, con sus permisos),
  `finanzas-cada-cifra.test.ts` (el detalle por rubro, los meses completos,
  las formas de pago, el ritmo, el Contraste, el mes en curso y los textos)
  y, en `finanzas-calor.test.ts`, la celda vacía sin ticket; con Platos,
  `verificar-finanzas.sql` §21e y `finance_sale_tax_lines` en
  `scripts/funciones-publicas.json` y en la matriz §4b. La e2e
  `finanzas-avanzadas.spec.ts` suma el aviso de los meses completos y la
  tarjeta del ritmo.
- `lib/finance-ranges-pure.ts` (nuevo) junta los rangos de Finanzas
  avanzadas que vivían en `lib/finance-advanced-pure.ts` (este los
  reexporta), para que ese módulo siga en menos de 300 líneas.
- **Cómo se revierte:** una migración nueva con `finance_vat_between` v2
  (`20261016070000:954`), `finance_pnl` v9 (`20261103124000:114`),
  `finance_cashflow` v7 (`20261029290000:263`) y `finance_losses` v1
  (`20261016080000:28`), y para Platos `finance_dish_margin` v4
  (`20261027240000:1298`), `finance_vat_between` v3 (`20261104140000`) y
  `drop function finance_sale_tax_lines`; en el panel, los textos,
  `calendarPeriods`, `heatmapCsv` y la tabla de Platos de antes y sin
  `wholeMonthRange`. No cambia datos.

## D120 · Con el inventario perpetuo, solo la compra que sumó al stock entra al inventario de los libros

**Estado.** Tomada el 4-nov-2026 en el frente «Contabilidad e inventario con
la carta real» del lote 6, con la autorización que el dueño dio para decidir
lo técnico. Migración `20261104150000`; espera la corrida completa sobre una
base nueva (E11). Reversible.

**Contexto.** La revisión del frente (ensayos con rollback sobre la base del
dueño, perpetuo) registró una compra de «Salsa BBQ» ligada a su insumo con
«Sumar automáticamente al inventario» desmarcada: `register_purchase` guarda
el insumo con `stock_applied = false` (D89 lo permite y lo pide en la unidad
del insumo) y `acct_purchase_target` v2 la mandaba a «Inventario de
alimentos y bebidas» (1.1.06) solo por tener insumo. Como no entró nada al
stock, el costo de ventas del día nunca la saca: el monto se queda en el
activo. Finanzas la resta como gasto («Compras no inventariadas»,
`stock_applied` ≠ true, `docs/38` §2), así que los libros y Finanzas
diferían justo en esa compra y ninguna conciliación compara el costo ni el
inventario. `docs/36` §5 decía «Inventario (perpetuo, si es de un insumo)».

**Decisión.**
- `acct_purchase_target` manda una compra a `food_inventory` solo con el
  método perpetuo, un insumo y `stock_applied is true`: lo que el costo de
  ventas del día saca después. Lo demás va a la cuenta elegida o al costo de
  alimentos (`cost_of_sales_food`, 5.1.01), como en la v2. Al integrar el
  lote 6 esta versión pasó a ser la v4, armada sobre la v3 de D117 (la
  compra en su sucursal y en su entidad), por D121.
- Las compras anteriores a H05 (`stock_applied` NULL: no se sabe si
  sumaron) cuentan como no sumadas, igual que en Finanzas.
- Lo ya aprobado no se reescribe: la reclasificación (5.1.01 al debe y
  1.1.06 al haber) nace en borrador en la siguiente generación que cubra el
  día de la compra o el día en que se registró (`acct_generate_core` v10 de
  D117, como la v9, elige las compras por `purchased_at` o `created_at`): al generar ese mes
  desde Contabilidad → Resumen («Generar borradores») o al cerrarlo
  (`acct_before_close`, que solo mira el mes que se cierra). La tarea diaria
  (`acct_generate_scheduled`, 04:15) solo genera desde su última corrida
  menos un día, así que sola no la ve. Va con la fecha de la compra, como
  cualquier reclasificación; si ese mes ya cerró, ese rango se genera a mano
  y va al primer día abierto con su aviso (D102).
- `docs/36` §5 dice «Inventario (perpetuo, si sumó al stock)».

**Descartado.**
- Pasar la compra a Inventario y sacar la diferencia en el costo de ventas
  del día: no hay movimiento de stock que la saque, y el inventario de los
  libros dejaría de ser la suma de los movimientos.
- Quitar el insumo de la compra que no suma: D89 lo usa para exigir la
  unidad del insumo, y la lista de compras lo muestra.
- Una fila de conciliación entre 1.1.06 y `inventory_valuation()`, por
  ahora: el movimiento «apertura» de un insumo que nace con stock no pasa
  por los asientos automáticos (`acct_inventory_day_target` solo lee ventas,
  mermas, ajustes, devoluciones y cortesías), sino por el asiento de
  apertura que arma el contador, así que la fila diferiría hasta entonces.
  Queda como mejora para después de ese asiento.

**Consecuencia.**
- Ninguna prueba existente cambia. Prueba nueva:
  `verificar-contabilidad.sql` §18 (sin la migración falla en 18a) y
  `tests/unit/compra-sin-stock-sql.test.ts` (desde D121, la v4 es la v3 de
  D117 con su cambio y sigue interna).
- En la base local del dueño no cambia nada (0 compras, 4-nov). Donde ya
  hubiera compras así aprobadas, su reclasificación nace en borrador cuando
  se genera el mes de cada una (como dice la Decisión), no con la tarea
  diaria.
- **Antes de aplicarla en producción** (con el permiso del dueño en esa
  conversación), esta consulta de solo lectura da, por mes, las compras
  ligadas a un insumo, sin sumar al stock, sin anular y con saldo aprobado
  en 1.1.06. El mes es el que hay que generar: el de la compra, o el de su
  registro si la compra es anterior al inicio de los libros. Si da filas,
  después de aplicar la migración se genera cada mes en Contabilidad →
  Resumen, se aprueban las reclasificaciones y la consulta vuelve a correrse:
  tiene que quedar vacía. La compra anulada no cuenta: su reversión la
  recoge cualquier generación, cubra o no su fecha (R6b-2).

  ```sql
  select to_char(case when (p.purchased_at at time zone 'America/Guayaquil')::date >= s.start_date
                      then p.purchased_at else p.created_at end at time zone 'America/Guayaquil', 'YYYY-MM') as mes,
         count(*) as compras, sum(x.inv) as en_inventario
    from public.purchases p
    join public.accounting_settings s on s.tenant_id = public.current_tenant_id()
    cross join lateral (
      select sum(coalesce((l->>'debit')::numeric, 0) - coalesce((l->>'credit')::numeric, 0)) as inv
        from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
        cross join jsonb_array_elements(sp.lines) l
       where sp.source_type = 'purchase' and sp.source_id = p.id::text and l->>'key' = 'food_inventory') x
   where p.inventory_item_id is not null and p.stock_applied is not true and p.voided_at is null
     and x.inv > 0
   group by 1 order by 1;
  ```

  Ensayo con rollback sobre la base local del dueño (4-nov): con el método
  perpetuo y marzo de 2025 cerrado, una compra ligada que no sumó (1,20),
  otra que sí (20,00) y otra sin sumar que después se anula (1,00), las tres
  aprobadas con la v2. Con la v3, la consulta da una fila (2025-03, una
  compra, 1,20);
  generar abril no reclasifica la compra (sí revierte la anulada); generar
  marzo deja «5.1.01 D 1,20 · 1.1.06 H 1,20» el 01/04/2025 con el aviso
  «Este origen es del 12/03/2025, pero ese mes ya está cerrado en los
  libros…»; con todo aprobado, la consulta queda vacía y 1.1.06 = 20,00.
- **Cómo se revierte:** una migración nueva con la v3 de
  `acct_purchase_target` de D117 (`20261104125000`); lo reclasificado y aprobado
  vuelve cuando se genera el mes de cada compra, igual que arriba (lo que
  siga en borrador se recalcula en cualquier generación). No cambia datos.

## D121 · Al integrar el lote 6, `acct_purchase_target` v4 se arma sobre la v3 de D117

**Estado.** Tomada el 4-nov-2026 al integrar el lote 6 (rama
`lote6/integracion`), con la autorización que el dueño dio para decidir lo
técnico («tienes permisos maestros», 4-nov). Sigue la regla de D83 y D84.
Cambia la migración `20261104150000`, que todavía no se aplicó en ninguna
base; espera la corrida completa sobre una base nueva (E11). Reversible.

**Contexto.** De las nueve migraciones del lote 6, una sola función la
redefinen dos ramas: `acct_purchase_target`, en `20261104125000` (frente k1,
D117: la compra se asienta en su sucursal y en la entidad legal de esa
sucursal) y en `20261104150000` (frente r3, D120: al inventario de los
libros solo la compra que sumó al stock). Las dos ramas salieron de la misma
base y copiaban la v2 (`20261016110000`). Integradas así, la de D120 queda
última y, aplicada después, deshacía en la base la sucursal de D117 sin que
aplicar las migraciones fallara: una compra de otra sucursal (o de otro RUC)
volvía a asentarse en la principal y en su entidad, mientras su stock
entraba a la otra sucursal. Lo atraparon al juntar las ramas las dos pruebas
de estructura: `stock-por-sucursal-sql.test.ts` (la vigente ya no era la de
D117) y `compra-sin-stock-sql.test.ts` (la anterior ya no era la v2).

**Decisión.**
- `acct_purchase_target` v4, en `20261104150000`, es la v3 de D117 con el
  cambio de D120 (`food_inventory` solo con `stock_applied is true`), y nada
  más. El cuerpo sale de una fusión a tres vías de las dos versiones con la
  v2 como base (`git merge-file`), sin choque; la cabecera y el comentario
  de la función juntan los dos frentes. La migración conserva su número, su
  orden y sus permisos (`revoke … from public, anon, authenticated`, sin
  `grant`).
- Las pruebas siguen D83, citando esta decisión:
  `stock-por-sucursal-sql.test.ts` fija el lugar de la v3 en la cadena (la
  v2, la suya y la v4: campo `next`) y deja de pedir que sea la vigente;
  `compra-sin-stock-sql.test.ts` pide que la vigente sea la v4 y que sea la
  v3 de D117 con el cambio de D120. Los cambios exactos de cada frente no
  cambian.
- Prueba nueva: `verificar-contabilidad.sql` §19. Una compra de una sucursal
  de otra entidad legal: la que sumó va a `food_inventory` de su sucursal y
  de su entidad, y la que no sumó, a `cost_of_sales_food` de su sucursal y
  de su entidad. Falla con la copia de D120 sola (§19a: la compra queda en la
  principal) y sin la v4, con la v3 de D117 sola (§18a y §19b: la que no
  sumó va al inventario) (ensayo con rollback del 4-nov sobre la base del
  dueño, con las nueve migraciones en orden).
- D120 y `docs/02` dicen v4 y `acct_generate_core` v10 (la de D117, que
  elige las compras como la v9), y «Cómo se revierte» de D120 vuelve a la v3
  de D117.
- Al juntar las ramas también se ajustan, sin cambiar lo que comprueban,
  las dos e2e nuevas que no seguían la regla de r4 (`docs/08`: la limpieza
  en `test.afterEach` con `undo.ts`, no en un `finally`, y la tarjeta por su
  `data-testid`): la de D118 en `envios.spec.ts` y la de D117,
  `inventario-sucursales.spec.ts`. Lo vio `e2e-estado-global.test.ts`.

**Descartado.**
- Una migración nueva de integración que vuelva a crear la función al final:
  entre medio la base quedaría con la versión que deshace, y `sql:vigente`
  mostraría una versión de más.
- Renumerar `20261104150000` para que vaya antes: la de D117 la pisaría con
  su v3, sin D120.

**Consecuencia.**
- Aplicadas en orden, la base asienta cada compra en su sucursal y en su
  entidad, y en Inventario solo si sumó al stock. La consulta de D120 para
  producción no cambia: no depende de la sucursal. Lo que reclasifique D120
  va a la sucursal de cada compra.
- `lib/database.types.ts` no cambia: la firma es la misma. Los tipos del
  lote entero salieron del generador de la CLI (pg-meta v0.100.0) con las
  nueve migraciones aplicadas dentro de una transacción que se deshizo, y
  dan byte a byte el archivo fusionado.
- **Cómo se revierte:** una migración nueva con la v3 de D117
  (`20261104125000`) o con la v3 de D120 (`20261104150000` antes de esta
  decisión), según qué regla se quiera quitar. No cambia datos.

## D122 · La producción pasa al proyecto pbfzrteqrbbbzzordvgp (us-east-1), y la política sube a la versión 2026-11-04 porque cambia el país de los servidores

**Estado.** Tomada el 4-nov-2026 por el dueño: «la producción pasa al
proyecto pbfzrteqrbbbzzordvgp, us-east-1, 4-nov-2026; ewsj queda de
respaldo sin datos que conservar: 0 pedidos, 0 facturas». Lo técnico (la
migración, la versión de los textos y las pruebas), con la autorización que
el dueño dio para decidirlo. Migración `20261104160000`; espera la corrida
completa sobre una base nueva (E11) y el orden de publicación del plan B
(`docs/08`, «Publicar en un proyecto nuevo»). La parte legal la revisa el
abogado en E10 (nota en
`docs/dueno/informes/revision-2026-11-03/textos-legales-para-el-abogado.md`).
Reversible mientras el proyecto anterior siga intacto.

**Contexto.**
1. La producción en línea era `ewsjwcqnklixhgfstrix` (`ca-central-1`), de
   otra cuenta de Supabase: el dueño no la administra (Auth, SMTP, pausar,
   desplegar funciones). `pbfz` es de su cuenta, en `us-east-1`. En `ewsj`
   no hay nada que conservar: 0 pedidos, 0 facturas en los dos ambientes,
   0 archivos, sin carta.
2. `app_storage_host()` tenía escrito el proyecto anterior desde
   `20261007100100` (`docs/34` §5: el único lugar del esquema con el
   proyecto). En `pbfz`, `is_receipt_url` rechazaría toda captura de
   transferencia y los CHECK de los comprobantes no dejarían guardar
   ninguna.
3. La política decía «Supabase (base de datos y archivos, servidores en
   Canadá)», en los 7 idiomas. En `us-east-1` los servidores están en
   Estados Unidos: el texto publicado diría algo falso sobre una
   transferencia internacional (LOPDP Art. 12.10; `docs/30` §6.3).
4. D7 (`docs/00`) pide subir la versión al cambiar el texto; D112 corrigió la
   del 2026-10-09 sin subirla porque no agregaba obligaciones y porque
   subirla pedía publicar la versión nueva entera (`docs/48`).

**Decisión.**
1. **`app_storage_host()`** devuelve
   `https://pbfzrteqrbbbzzordvgp.supabase.co` desde la migración
   `20261104160000`, con los atributos de la de `20261007100100` (`sql`,
   `immutable`, sin `security definer`) y los permisos de siempre: repite el
   `revoke execute … from public, anon` de `20261010150000`, sin `grant`.
   Va arriba, fuera de un bloque `do`, para que `sql:vigente` y
   `latestFunctionBody` la lean como la vigente. La pila local no cambia de
   regla: `app-local.mjs host-local` y `respaldar-local.mjs --restaurar` la
   reponen con el host local.
2. **El texto dice la verdad en los 7 idiomas:** «servidores en Estados
   Unidos, región us-east-1». En francés, italiano, alemán, portugués y
   chino solo se cambió el país en la frase que ya estaba traducida, y la
   clave queda en `messages/pendientes` como `auto` hasta que una persona la
   revise (`docs/20`); las páginas ya avisan que prevalece el español.
3. **La versión sube a `2026-11-04`** (`PRIVACY_VERSION` y
   `app_settings.privacy_version` en la misma migración, D81), con
   `legal.changelog.v2026_11_04` en los 7 idiomas: el cambio de país y el del
   costo de envío de D112, que tampoco había leído quien aceptó la versión
   del 2026-10-09 en producción (D112 no se publicó). La base solo avanza la
   versión: no pisa una igual o posterior. A diferencia de D112, aquí sí
   cambia lo que el sistema hace con los datos (el país donde se guardan),
   la política promete «Si cambia, te pediremos aceptar la nueva», y un
   mismo identificador no puede nombrar dos textos distintos: la constancia
   de qué aceptó cada persona (`orders.consent_version`,
   `profiles.consent_version`) tiene que decir si leyó Canadá o Estados
   Unidos. La versión nueva de §7.4 (`docs/48`) sigue esperando al dueño y
   al abogado; la del 2026-11-04 es la v1 con el país nuevo.
4. **Las pruebas** cambian citando esta decisión:
   `legal-textos.test.ts` (la v1 son `2026-10-09` y `2026-11-04`; el tema
   «la base de datos en Canadá» de la versión nueva pasa a «en Estados
   Unidos»), `verificar-esquema-guard.test.ts` (manda la última migración
   que siembra la versión, y `verify:schema` usa la misma), `verify:schema`
   (`CONSENT`), y el host de ejemplo de `modulos-y-comprobantes.test.ts` y
   `respaldar-local.test.ts`. Ninguna cambia lo que comprueba.

**Descartado.**
- Corregir el país sin subir la versión, como D112: quien aceptó «Canadá»
  (en su cuenta o, sin cuenta, en su teléfono, que guarda la versión en el
  mismo dominio) no volvería a leerla, y `2026-10-09` nombraría dos textos.
- Esperar a la versión nueva entera (`docs/48`): la producción cambia de país
  antes; la política no puede quedar diciendo Canadá mientras tanto.
- Cambiar el host en `20261007100100`: esa migración ya está aplicada en el
  proyecto anterior y en la base del dueño, y `docs/00` pide migración nueva.
- Redefinir el host solo si devolvía el proyecto anterior (un bloque `do`):
  `sql:vigente` dejaría de verla y seguiría mostrando el host viejo.

**Consecuencia.**
- En `pbfz` las capturas valen desde el primer día. En la base local, tras
  aplicar la migración o un `db reset`, el host es el de pbfz hasta correr
  `node herramientas-claude/app-local.mjs host-local` (como antes con el
  anterior).
- La base y el código suben la versión en la misma ventana: en el plan B, la
  base de `pbfz` la tiene desde que se migra y el código, desde el Preview
  (B8) y el despliegue de producción (B9). El despliegue de hoy (con `ewsj`)
  no cambia. En la base del dueño, las cuentas que aceptaron `2026-10-09`
  vuelven a aceptar al pedir.
- `lib/database.types.ts` no cambia: la firma es la misma.
- `scripts/plantilla-origen.json` suma el proyecto nuevo como huella del
  original (DR31), y `docs/34` §5 dice que el host vive en la última
  migración que lo define.
- **Cómo se revierte:** una migración nueva con el host anterior; la versión
  no baja (D81: lo aceptado con la nueva dejaría de valer), así que volver a
  Canadá pide otra versión con su texto. En Vercel, el Instant Rollback al
  despliegue de antes devuelve el código y el proyecto anterior, que nadie
  tocó.

## D123 · La web recibe pedidos y reservas solo dentro del horario de Configuración → Negocio; el panel registra siempre

**Estado.** Pedida el 4-nov-2026 por el dueño: «que ya no se puedan hacer
pedidos pasando las horas que están en el sistema». Lo técnico (dónde vive
la regla, quién se frena, la medianoche y los feriados), con la autorización
que el dueño dio para decidirlo. Migración `20261104170000`, hecha y
ensayada en local con rollback; sin aplicar. Reversible.

**Contexto.**
1. `create_order` y `create_reservation` no miraban `business_hours`: el
   horario solo salía en el pie de página y en la ficha de Google.
2. La migración `20261010190000` sembró el horario que ya mostraba la web
   (lunes de 18:00 a 22:00, los demás días de 12:00 a 22:00). El dueño
   todavía no dio el definitivo (`business_profile.hours_confirmed` sigue
   apagado en su base).
3. El personal registra fuera del horario la venta del cierre, el pedido que
   tomó por teléfono o un evento; frenarlo lo obligaría a mentir la hora.
4. La regla tiene que valer también por la API: la clave publicable está en
   el navegador y cualquiera puede llamar a `create_order` sin la pantalla.

**Decisión.**
1. **La regla vive en la base.** `create_order` v31 y `create_reservation`
   v5 llaman a `order_hours_check` (interna) solo para el público (ni el
   dueño ni el personal con `orders.create`), después de las demás
   validaciones y antes de la captura y del stock. Un pedido para ahora se
   juzga a la hora de ahora en la sucursal que lo atiende (a domicilio, la
   que elige `delivery_origin`); una reserva, por la hora reservada. Las
   cuentas de una reserva no lo repiten, y agregar platos (`add_order_items`,
   `append_order_items`) ya es solo del personal.
2. **El horario es el de Configuración → Negocio, en hora de Quito**
   (`branch_hours_state`): un cierre igual o anterior a la apertura es del
   día siguiente (de 18:00 a 02:00; de 00:00 a 00:00, el día entero) y la
   franja es del día en que abre, como ya lo leía `finance_sales_heatmap`.
   **Sin ninguna fila de horario no se frena nada**: un negocio nuevo no
   queda apagado y Configuración → Negocio avisa que falta.
3. **«Cerrar en los feriados»** (`closed_on_holidays`, nace apagado): la
   franja que abre en un feriado nacional o del cantón de la sucursal (el
   calendario de G07 y G11) no cuenta.
4. **La respuesta** es `{ok:false, error: closed_now | reservation_closed,
   message, next_open_at}` con un mensaje para el cliente («Estamos
   cerrados. Abrimos hoy a las 18:00.»); la web lo muestra sin reescribirlo.
5. **La web avisa antes** (`order_hours_status`, pública y de solo lectura):
   la carta y el pedido guiado dicen «Cerrado ahora · abrimos …», se puede
   armar el pedido pero no seguir al pago, y la reserva avisa bajo la hora si
   cae fuera del horario. «Nueva orden» del panel avisa y deja registrar.
6. **Las pruebas que crean pedidos de la web a cualquier hora** no prueban el
   horario: abren el local todo el día dentro de su transacción
   (`pg_temp.open_all_day()` en siete suites SQL), mientras corre
   `verify:schema` (y lo devuelve en la limpieza) y mientras corre la e2e
   (`global-setup.ts`, solo contra el Supabase local). Ninguna cambia lo que
   comprueba.

**Descartado.**
- Frenar solo en la pantalla: la API con la clave publicable lo saltaría.
- Frenar también al personal: no podría registrar la venta del cierre ni el
  pedido por teléfono.
- Activar el bloqueo solo con «horario confirmado» (`hours_confirmed`): esa
  marca es para la ficha de Google, y el dueño pidió el bloqueo con «las
  horas que están en el sistema». Queda como alternativa si prefiere que no
  actúe hasta confirmar el horario.
- Juzgar una reserva por la hora en que se hace: se puede reservar de noche
  para mañana; lo que importa es que a la hora reservada el local atienda.

**Consecuencia.**
- **Con el horario sembrado, el bloqueo actúa apenas se aplique la
  migración.** Antes de publicarla, el dueño revisa y guarda su horario real
  en Configuración → Negocio (y, si quiere, enciende «Cerrar en los
  feriados»). Si deja el sembrado, la web no recibe pedidos antes de las
  12:00 (los lunes, antes de las 18:00) ni después de las 22:00.
- `lib/database.types.ts` suma `order_hours_status`; `create_order-errors`
  y el pedido guiado suman `closed_now` y `reservation_closed`.
- Prueba: `verificar-horario-de-pedidos.sql` (§1–§7), las unitarias
  `horario-de-pedidos.test.ts` y `e2e-estado-global.test.ts`, y la e2e
  `horario-de-pedidos.spec.ts`. Falla registrada: F-486 (`docs/41`).
- **Cómo se revierte:** una migración nueva con `create_order` v30 y
  `create_reservation` v4 (las de `20261104120000` y `20261029345000`); o,
  sin migración, abrir el local de 00:00 a 00:00 los siete días en
  Configuración → Negocio.

## D124 · El Café americano se vende sin receta; los demás platos sin receta quedan ocultos

**Estado.** Decidida el 5-nov-2026 por la dueña del restaurante: «del café no
tiene receta porque se les entrega el café como tal y se lo preparan», y el
café y el azúcar se compran y se registran como gasto. Aplicada en producción
el 5-nov con la carga de la carta (`herramientas-claude/prod-pbfz-2026-11-05/carta/`).
No cambia código ni esquema.

**Contexto.**
1. Por D3, un plato sin receta se vende sin límite: el stock no lo frena.
2. Desde la limpieza del 4-nov, los platos sin receta se ocultan para que la
   web no venda algo que nadie controla (el 4-nov, 38 de 60).

**Decisión.**
- El Café americano queda visible y disponible, sin receta. Es la **única**
  excepción a «sin receta no se muestra».
- El café y el azúcar entran por Gastos, no por Compras; no tienen stock.
- `availability_note` no se usa para anotarlo: la ve el público. La excepción
  vive aquí y en `docs/10`.

**Descartado.**
- Una receta inventada (gramos de café por taza): la dueña no la conoce, y la
  regla del repositorio es no inventar cantidades.
- Ocultar el café: se vende todos los días y siempre hay.

**Consecuencia.**
- El café nunca sale «Agotado», y Compras no sugiere comprarlo.
- Si después se le pone receta, sale de esta excepción sin migración.
- Otro plato sin receta que se quiera mostrar necesita su propia decisión
  aquí.

## D125 · Cada feriado tiene su decisión; «Cerrar en los feriados» queda como lo que pasa en los demás

**Estado.** Pedida el 5-nov-2026 por la dueña: «en algunos feriados abrimos y
en otros no». Lo técnico, con la autorización total del dueño. Migración
`20261105100000`, ensayada con rollback y aplicada en la base local del
dueño (con respaldo antes); sin publicar. Reversible.

**Contexto.**
1. D123 hace cumplir el horario de Configuración → Negocio al público y suma
   un solo interruptor para los feriados (`closed_on_holidays`): todos
   cerrados o todos con el horario de ese día de la semana.
2. Los feriados salen del calendario de G07 y G14a
   (`legal_parameter_versions`, `holidays` y `local_holidays` por cantón;
   `is_holiday` con `holiday_scope`). Ese calendario se corrige cuando el
   Gobierno mueve un feriado.
3. El 6 de diciembre (Fiestas de Quito) del cuestionario de la dueña es, en el
   calendario de 2026, el lunes 7; el 31 de diciembre no es feriado nacional.

**Decisión.**
1. **Una fila por feriado decidido** (`business_hours_exceptions`): cerrado,
   o abierto con su horario (el mismo check que `business_hours`; un cierre
   igual o anterior a la apertura es del día siguiente). Es del negocio, no
   de la sucursal, como `business_hours`.
2. **El orden en `branch_hours_state` v2:** si el día es feriado en la
   sucursal y tiene su fila, manda la fila; si es feriado sin fila, decide
   `closed_on_holidays`, que queda como el valor por omisión; si no es
   feriado, `business_hours`. **Una fila cuenta solo mientras el día siga
   siendo feriado** en el calendario: si el Gobierno mueve el feriado y se
   corrige el calendario, la fila vieja no cierra un día normal (y el día
   nuevo sale en la lista con el valor por omisión).
3. **Solo se marca un feriado** (`save_holiday_hours`): del calendario de
   alguna sucursal abierta, de hoy a 12 meses. «Como los demás» borra la
   fila. Todo queda en la bitácora (`config.holiday_hours_saved`, con el
   antes). Solo el administrador lee y escribe.
4. **Los mensajes no cambian:** `day.holiday` sigue diciendo que el feriado
   cierra ese día, así que `order_hours_check` dice «Hoy es feriado y estamos
   cerrados» o «Ese día es feriado y no abrimos»; un feriado abierto trae su
   horario («ese día atendemos de 10:00 a 15:00»).
5. **La pantalla** (Configuración → Negocio, debajo del interruptor): la
   lista de los próximos 12 meses con «Como los demás feriados», «Abrimos»
   (las dos horas del horario de la semana) o «Cerramos», y qué pasa ese día.
   Si falta cargar el calendario de un año, lo dice.
6. **Las suites que abren el local todo el día** (`pg_temp.open_all_day()`
   de D123) también borran las decisiones dentro de su transacción.

**Descartado.**
- Que la fila mande aunque el día ya no sea feriado: un decreto que mueve
  un feriado dejaría cerrado un día normal sin que nadie lo note.
- Marcar cualquier día (el 31 de diciembre, un evento privado): la dueña
  pidió los feriados; un «día especial» es otra decisión. Mientras tanto, el
  personal registra en el panel y la web sigue el horario de ese día.
- Una decisión por sucursal: hoy hay una; `business_hours` también es del
  negocio. Si llegan sucursales con horarios propios, las dos tablas suman
  `branch_id` juntas.

**Consecuencia.**
- `lib/database.types.ts` suma la tabla y las dos RPC; la lista blanca
  (`scripts/funciones-publicas.json`), la matriz §4b de `verify:schema` y el
  vaciado total («conservar») las conocen.
- Prueba: `verificar-horario-de-pedidos.sql` §8, `feriados-uno-por-uno.test.ts`
  y §4b y §7e de `verify:schema`.
- **Falta de la dueña:** decir cuáles de los próximos feriados abren y con
  qué horario (`dueno/informes/revision-2026-11-05/pendientes.md` §3.1) y si
  el 31 de diciembre cuenta; el calendario de 2027 se carga en Gerencia →
  Parámetros legales.
- **Cómo se revierte:** una migración con `branch_hours_state` v1
  (`20261104170000:42`); la tabla puede quedar (sin la v2 no se lee).

## D126 · Un plato puede venderse solo ciertos días; la web lo frena y el personal registra igual

**Estado.** Pedida el 5-nov-2026 por la dueña: el Yaguarlocro se vende solo
sábados y domingos. Lo técnico, con la autorización total del dueño.
Migración `20261105110000`, ensayada con rollback y aplicada en la base local
del dueño (con respaldo antes); sin publicar. Reversible.

**Contexto.**
1. Hasta aquí un plato estaba en la carta o no (`is_active`); lo único por
   fecha era el horario del local (D123) y el especial para reservas
   (`reservation_only`).
2. La carta pública viene en caché (H33): una página armada ayer no sabe
   qué día es hoy.

**Decisión.**
1. **`menu_items.available_weekdays`** (0 = domingo, como `extract(dow)`);
   null = todos los días. Se marca en el editor del plato.
2. **La regla vive en `create_order`** (v32): el público no pide un plato
   fuera de su día (`item_not_on_day`, con un mensaje que dice los días:
   «Yaguarlocro solo se vende los sábados y domingos.»). El día es el de la
   reserva (la cuenta de una reserva, el de su reserva; una reserva directa,
   la hora reservada) o hoy, en hora de Quito. Vale también por la API.
3. **El dueño y el personal pasan, con un aviso** («Hoy no se vende por la
   web» en la tarjeta de «Nueva orden»), como en el horario (D123): un
   evento o un pedido por teléfono pueden pedirlo.
4. **La web lo anticipa en el navegador** (`useQuitoWeekday`, null en el
   servidor y al hidratar): «No disponible hoy» en la tarjeta y en la
   pantalla del plato, distinto de «Agotado», y «Solo sábado y domingo» en
   `/menu`. En una reserva, «No disponible ese día».

**Descartado.**
- Ocultar el plato los otros días: la dueña quiere que se vea (y que se
  sepa cuándo hay).
- Decidirlo en el navegador: la API con la clave publicable lo saltaría.
- Frenar también al personal: no podría registrar un encargo especial.

**Consecuencia.**
- `lib/database.types.ts` suma la columna y `menu_weekdays_text`; la lista
  blanca y la matriz §4b la conocen.
- Prueba: `verificar-carta-por-dias.sql`, §8u-quater de `verify:schema` y
  `platos-por-dia-y-cambios.test.ts`.
- **Falta de la dueña:** confirmar que el día que cuenta es el del
  calendario (a medianoche cambia: un pedido de las 23:59 del domingo es del
  domingo) y marcar el Yaguarlocro cuando tenga su receta (hoy está oculto).
- **Cómo se revierte:** dejar la columna en null (sin migración) o una
  migración con `create_order` v31.

## D127 · Dentro de un grupo de ingredientes, quitar uno deja agregar otro sin costo

**Estado.** Pedida el 5-nov-2026 por la dueña: «si quitan el tocino, pueden
poner un queso más sin pagar, y al revés». Migración `20261105110000`; sin
publicar. Reversible.

**Contexto.**
1. Desde H28 cada ingrediente agregado o extra suma su `extra_price`, y
   quitar uno no resta nada.
2. Los cambios se guardan por línea en `order_item_modifiers` con su precio
   congelado.

**Decisión.**
1. **`menu_item_components.swap_group`**: el grupo de cambio sin costo
   («tocino_queso»), que se escribe en el editor de ingredientes (se guarda
   en minúsculas, sin tildes y con guion bajo).
2. **En `create_order` v32**, dentro de un grupo, cada «quitar» deja en 0 un
   «agregar» o «extra» del mismo grupo, **el más caro primero** (a favor del
   cliente); los demás se cobran. Lo de otro grupo o sin grupo se cobra
   siempre. El cambio gratis queda con `price_delta` 0, así la cocina, la
   factura y Finanzas ven lo mismo.
3. **La gemela del navegador** (`modifiersPrice`) hace la misma cuenta para
   el precio orientativo; la base manda.

**Descartado.**
- Restar el precio de lo que se quita: la dueña no lo pidió y bajaría el
  precio del plato por debajo del de la carta.
- Que el cambio sea «uno por uno» por ingrediente (el tocino solo por el
  queso): un grupo cubre el caso y sirve para tres o más.

**Consecuencia.**
- Prueba: `verificar-personalizacion.sql` §5 y
  `platos-por-dia-y-cambios.test.ts`.
- **Falta de la dueña:** decir qué ingredientes de cada hamburguesa van en
  el grupo (¿tocino y queso cheddar, también el provolone?, ¿el huevo y la
  piña?) y cargarlos en Menú → el plato → Ingredientes.
- **Cómo se revierte:** dejar los grupos vacíos (sin migración).

## D128 · Un insumo puede comprarse por paquete; la compra congela cuánto trae

**Estado.** Pedida el 5-nov-2026 por la dueña (el queso en lonjas y en
paquetes; el té en cucharadas y en fundas). Migración `20261105120000`,
ensayada con rollback y aplicada en la base local del dueño (con respaldo
antes); sin publicar. Reversible.

**Contexto.**
1. Desde D89 (F-318) una compra ligada a un insumo va en su unidad: «hoy no
   hay conversiones».
2. La receta descuenta en la unidad del insumo (lonja, cucharada, bolsita).

**Decisión.**
1. **La unidad de compra es del insumo** (`purchase_unit`, `purchase_factor`):
   las dos o ninguna, el factor mayor que 0 y otra unidad que la del insumo.
2. **`register_purchase` v8:** en esa unidad, al stock entra la cantidad por
   el factor y al costo el precio entre el factor. El total de la compra y la
   contabilidad no cambian (se compraron 2 paquetes a 6,00).
3. **El factor se congela en la compra** (`purchases.stock_factor`): anular o
   borrar devuelve lo que entró aunque después cambie el del insumo.
4. **«Cucharada»** se suma a la lista de unidades.

**Descartado.**
- Convertir unidades de peso y volumen entre sí (g a kg): no lo pidió nadie y
  cada insumo ya tiene una sola unidad de uso.
- Guardar la compra ya convertida (24 lonjas): la factura del proveedor dice
  2 paquetes, y así se concilia.

**Consecuencia.**
- Prueba: `verificar-gastos-y-compras.sql` §5 y `compras-por-paquete.test.ts`.
- **Falta de la dueña:** cuánto trae cada paquete
  (`dueno/informes/revision-2026-11-05/pendientes.md` §3.6: el cheddar, el
  provolone, el té helado y el té en bolsitas).
- **Cómo se revierte:** quitar la unidad de compra de los insumos (sin
  migración); las compras hechas conservan su factor.

## D129 · La piña y el ajo son alérgenos; la mostaza se queda hasta que la dueña decida

**Estado.** Pedida el 5-nov-2026 por la dueña: agregar la piña y el ajo y
quitar la mostaza. Migración `20261105130000`, ensayada con rollback y
aplicada en la base local del dueño (con respaldo antes); sin publicar.

**Contexto.**
1. El tipo `allergen` tenía 12 valores; `create_order` y `save_my_allergens`
   tenían el tope de 12 alergias escrito a mano, el número de entonces.
2. La salsa honey mustard de la Hamburguesa de Pollo lleva mostaza.

**Decisión.**
1. **`pina` y `ajo`** entran al tipo (`alter type … add value if not
   exists`), sin usarlos en la misma migración (un valor nuevo de un enum no
   se usa en la transacción que lo agrega).
2. **El tope es el del tipo** (`cardinality(enum_range(null::public.allergen))`)
   en `create_order` v33 y `save_my_allergens` v2: un cliente puede marcar los
   14; la próxima vez que se sume uno, no hay que tocarlos.
3. **Los nombres**, a mano en los siete idiomas de la web (`allergens.*`), y
   el glosario de la traducción con IA los toma de ahí (`npm run ai:espejo`).
4. **La mostaza no se quita:** la dueña tiene que confirmarlo
   (`pendientes.md` §3.4); quitarla dejaría a la Hamburguesa de Pollo sin
   avisar de un alérgeno que lleva.

**Consecuencia.**
- Prueba: `verificar-personalizacion.sql` §7 y `alergenos-pina-y-ajo.test.ts`.
- Un valor de un enum no se borra sin rehacer el tipo: si la dueña decide
  quitar uno, se deja de usar en los platos (no se borra del tipo).

## D130 · Fijar o cambiar el número de las facturas pide la reautenticación fuerte

**Estado.** Pedida el 5-nov-2026 por el coordinador del lote (la revisión de
seguridad del flujo de facturación). Migración `20261105140000`, ensayada con
rollback y aplicada en la base local del dueño (con respaldo antes); sin
publicar. Reversible.

**Contexto.**
1. `save_sri_emission_point` solo pedía `is_admin()`. Después de la primera
   factura de un punto su código y su secuencial ya no cambian (F-311, D77);
   antes, una sesión de administrador robada podía fijar cualquier
   secuencial inicial, y un número repetido o fuera de orden es un problema
   con el SRI.
2. El régimen (`save_legal_entity`), la categoría de IVA (`save_menu_item_tax`)
   y lo que sale en cada factura (`save_sri_issuer`) ya piden
   `recent_strong_auth()` y un motivo, con `reauth_required`, y el panel abre
   el cuadro (`StrongAuthDialog`).

**Decisión.**
1. **El mismo patrón**: si cambia el código o un secuencial (también la
   primera vez) y la cuenta tiene una app autenticadora verificada, sin
   motivo o sin la reautenticación de los últimos 5 minutos responde
   `reauth_required` y no cambia nada.
2. **Si no cambia nada, no se pide** (guardar lo mismo no molesta).
3. **Sin app autenticadora, como antes**: no hay segundo factor que pedir, y
   con `admin_mfa_required` encendido esa cuenta ni siquiera es administrador.
4. **Configuración → Facturación** abre el cuadro como para el emisor, y la
   bitácora guarda el motivo.

**Descartado.**
- Pedirlo siempre, también sin app autenticadora: dejaría al dueño sin poder
  configurar la facturación hasta registrar una app (y esperar 24 horas).

**Consecuencia.**
- Prueba: `verificar-sri-s15.sql` §11 y `numero-de-factura-con-reauth.test.ts`.
  Las pruebas que llaman a la función lo hacen con cuentas sin app
  autenticadora (§9 de la misma suite, `verify:schema` y las e2e con el
  admin de pruebas): no cambian.
- Falla registrada: F-489 (`docs/41`).
- **Cómo se revierte:** una migración con la v2 (`20261029320000:53`).
