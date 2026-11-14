# 07 · Frontend: componentes, tema y convenciones

## Tema claro y oscuro

**El tema por defecto es CLARO.** Esto sorprende porque el diseño se ve
oscuro y dorado en las capturas — pero `:root` sin atributo define la paleta
crema, y `:root[data-theme="dark"]` la oscura.

El truco está en `app/globals.css`: los **mismos nombres de variable** tienen
valores invertidos.

```css
:root                    { --ojo-black: #fcf9f4;  --ojo-cream: #1a1817; }  /* CLARO */
:root[data-theme="dark"] { --ojo-black: #0a0a0a;  --ojo-cream: #f5f0e6; }  /* OSCURO */
```

> **`--ojo-black` NO significa "negro".** Significa "el color de fondo".
> En tema claro es crema. Igual `--ojo-cream` es "el color del texto", que en
> tema claro es casi negro. Los nombres vienen del diseño original oscuro.
>
> **Consecuencia práctica:** `bg-ojo-black/60` sobre una foto la oscurece en
> tema oscuro y la **aclara** en tema claro, automáticamente. Así funciona el
> velo del Hero. Si en cambio escribes `#0a0a0a` fijo, pintas un marco negro
> sobre una página crema.

Esos valores se exponen como clases de Tailwind v4 mediante `@theme`:
`--color-ojo-black: var(--ojo-black)`. Por eso `bg-ojo-black` cambia de color
al cambiar de tema, sin tocar el HTML.

### El claro, claro de verdad (F-485, 4-nov-2026)

El dueño veía el tema claro «medio café». Medido en el CSS, había dos
causas. El fondo era un beige (`#f7f2e8`, luminancia 0,89). Y los brillos y
velos de la portada y del llamado final usaban `--ojo-gold`, que en el
claro es un café pensado para texto (`#80591a`, DR30): el degradado
`gradient-radial-gold`, los anillos y el disco del «ojo» (`from-ojo-gold/20`
era un disco café) y el velo de la foto, que con 55 % de crema sobre una
parrilla oscura daba un gris café. Además el dorado suave (`#c9a24b`) se
usaba como texto (la etiqueta de la portada, las de Especialidades, los
precios de las opciones del plato y del combo) con 2,4:1 sobre blanco, y como
fondo del botón principal al pasar el ratón, con 2,2:1.

| Token (tema claro) | Antes | Después | Para qué |
| --- | --- | --- | --- |
| `--ojo-black` (fondo) | `#f7f2e8` (luminancia 0,89) | `#fcf9f4` (0,95) | Casi blanco, cálido |
| `--ojo-graphite` | `#f0e8d6` | `#f5efe4` | Superficies elevadas |
| `--ojo-gold-soft` | `#c9a24b`: 2,15 sobre el fondo, 2,40 sobre blanco | `#8a6522`: 5,04 y 5,30 (el botón al pasar el ratón: 5,04) | Texto de apoyo y «hover» |
| `--ojo-red` | `#7a1f14` | `#b5483c` | Solo el brillo de la tarjeta del Yaguarlocro |
| `--card-gradient-b`, `--scroll-track` | `#f9f3e6`, `#f0e8d6` | `#fbf7ef`, `#f5efe4` | Siguen al fondo |
| `--ojo-glow`, `--ojo-glow-ember` (nuevos) | — | `#c9a24b`, `#e06b4c` | Brillos, anillos y marcas de agua, nunca texto legible |
| `--ojo-hero-veil` (nuevo) | 55 % | 74 % | Cuánto tapa el velo (`.hero-veil`) la foto de la portada |

El texto principal ya pasaba y con el fondo nuevo sube un poco: `--ojo-cream`
16,85:1 (antes 15,86), `--ojo-bone` 11,42 (10,75), `--ojo-gold` 5,95 (5,60)
y `--ojo-muted` 5,57 (5,24) sobre el fondo; los de estado siguen sobre 5:1.
El grano decorativo ya no va en el claro. **El oscuro no cambia:** ahí
`--ojo-glow` es `--ojo-gold`, `--ojo-glow-ember` es `--ojo-ember` y el
velo sigue en 55 %, los mismos colores de antes. Lo vigila
`tests/unit/theme-contrast.test.ts` («el tema claro es claro y su texto se
lee»): la luminancia del fondo y de las superficies del claro, el contraste
del texto principal, del dorado y del dorado suave en los dos temas, el del
botón, que `themeColor` siga al fondo y que nadie use `--ojo-glow` como
texto legible. Se comparó con una maqueta estática de la portada con los
tokens de antes y de después (la app local corría sin el cambio).

### El script anti-FOUC y la hidratación

`app/layout.tsx` inyecta un `<script>` en `<head>` que lee `localStorage` y
aplica `data-theme` **antes** de que React hidrate, para que no se vea el
parpadeo de tema equivocado.

Eso provoca un desajuste de hidratación: React renderizó un `<html>` y el
script ya lo modificó. Por eso el `<html>` lleva:

```tsx
<html lang="es" data-theme="light" suppressHydrationWarning ...>
```

> **No quites `suppressHydrationWarning`.** Vuelve el error
> *"A tree hydrated but some attributes… didn't match"*. Es el patrón estándar
> para toggles de tema.

`ThemeToggle.tsx` lee el tema del `<html>` (fuente de verdad) en un `useEffect`
y se mantiene invisible (`opacity-0`) hasta montar, para no parpadear.

### El logo oficial (4-nov-2026)

El dueño mandó dos logos de 1254 × 1254 px sin transparencia: «claro» (café
sobre crema) para el tema claro y «oscuro» (dorado sobre negro) para el
oscuro. **El dibujo del cordero no es el mismo en los dos** (cambian la
cabeza, el cuello y la hoja): se usan tal como llegaron, sin igualarlos; lo
decide el dueño. Reemplazan al dibujo provisional (`LambHead`, ya borrado)
y a los íconos que se generaban con `ImageResponse` (`app/icon.tsx`,
`app/apple-icon.tsx` y `components/seo/BrandIcon.tsx`, borrados).

**Cómo se hicieron los archivos de `public/marca/`.** El fondo de cada
original es liso (desvío de 0,5 a 1,8 niveles de 255), así que se quitó por
mezcla: cada píxel se toma como «t · tinta + (1 − t) · fondo» y se despeja
`t` como transparencia, con un umbral de 4 a 6 niveles para que el ruido del
fondo no quede como velo. Sobre magenta no queda halo. El café del claro es
un solo color y se aplanó; el dorado del oscuro conserva su degradado. El
emblema se recortó por la caja de su círculo (+3 %). Nada se agranda: el
emblema queda en 512 px (la fuente mide 524 a 591) y el logo completo en
600 × 640 (las dos versiones, en el mismo lienzo, para que el cambio de tema
no mueva nada). Lo hizo un script de Pillow fuera del repositorio; con otros
originales se rehace igual.

| Archivo | Qué es | Dónde se usa |
| --- | --- | --- |
| `emblema-claro.webp`, `emblema-oscuro.webp` | El emblema con transparencia, 512 px | `Logo` (`mark` y `full`): la cabecera de la web, la barra y el menú lateral del panel, el login; la pupila del «ojo» de la portada y el emblema de fondo del teléfono (`Hero`); el plato sin foto (`MenuItemImage`) |
| `logo-claro.webp`, `logo-oscuro.webp` | El logo completo (emblema, nombre y lema) con transparencia, 600 × 640 | `Logo` (`stacked`): el pie de la web, el primer ingreso y el segundo factor del panel |
| `favicon.svg` | Las dos versiones del emblema en su disco (96 px, dentro del SVG) y la regla `prefers-color-scheme` | La pestaña en Chrome, Edge y Firefox: sigue el tema del sistema |
| `../favicon.ico` | El disco claro en 16 y 32 px | El respaldo (Safari y lo viejo); se declara con `sizes="32x32"` para que Chrome prefiera el SVG |
| `apple-touch-icon.png` | 180 px, el emblema oscuro sobre su fondo, sin transparencia | La pantalla de inicio del iPhone |
| `app-192.png`, `app-512.png`, `app-maskable-512.png` | El emblema oscuro sobre su fondo; el «maskable» con margen (66 %) para que Android lo recorte | `app/manifest.ts` (la web instalada) y el ícono de los avisos (`public/sw.js`) |
| `insignia-aviso.png` | La silueta blanca del emblema, 96 px | La barra de avisos de Android (`badge` en `public/sw.js`) |
| `../og-default.jpg` | El logo oscuro completo en 1200 × 630 | La imagen al compartir (`OG_IMAGE`, `lib/seo.ts`) |

Los íconos de la app y la imagen al compartir no pueden seguir el tema: van
con la versión oscura, como el fondo del manifiesto.

**Un tema, una imagen.** Las rutas y medidas están en `lib/brand.ts`
(`BRAND_LOGOS` y `BRAND_ICONS`). `components/brand/ThemedImage.tsx` pone las
dos versiones con `next/image` y la regla «Una imagen por tema» de
`app/globals.css` esconde la del otro tema con las clases de
`lib/theme-pure.ts` (`THEME_ONLY_CLASS`). Va por CSS y no por React a
propósito: el tema lo pone el script anti-FOUC antes de pintar, así que el
logo correcto sale desde el primer cuadro, sin parpadeo ni desajuste de
hidratación. La carga diferida de `next/image` hace que la versión oculta no
se descargue; por eso `ThemedImage` no acepta `priority`. Lo vigila
`tests/unit/logo-oficial.test.ts` (que cada tema elija su versión, la regla
del CSS fuera de las capas, las medidas de cada archivo, el manifiesto y el
service worker).

### Las fotos de la portada (4-nov-2026)

Solo fotos reales del negocio: las siete que mandó el dueño el 4-nov,
recreadas con IA a partir de fotos de sus platos, y el logo. Ninguna de
internet ni inventada.

| Sección | Imagen | Por qué |
| --- | --- | --- |
| Portada (`Hero`) | La parrilla de siempre (Wikimedia, con su crédito) y el emblema oficial de pupila del «ojo» | Las fotos del dueño son verticales (4:5) y de 1122 px: no llenan una portada apaisada de 2400 px |
| Filosofía | Ninguna | Es la frase del dueño; no hay foto del dueño ni del local |
| Especialidades | La foto **del mismo plato en la carta** (`specialtyPhoto`, `lib/specialties-pure.ts`), de fondo, con un velo del color del tema para leer el texto | Así no hay una segunda copia que se quede vieja: la que el dueño sube en Menú sale aquí. Hoy solo la Oveja Negra tiene foto; el Rack de Cordero, el Yaguarlocro y la Super Parrillada quedan con su brillo hasta que tengan la suya |
| Categorías | Ninguna (siguen los emojis) | La cinta gira sin parar y lleva la lista dos veces: con fotos serían el doble de descargas |
| Nuestra historia | Cuatro fotos (`STORY_PHOTOS`, `lib/home-photos-pure.ts`, en `public/fotos/`): el corte de brazo y pierna, la parrillada de pollo, la Big Smash y el seco de chivo | Son lo que nombra el texto: el cordero, la parrilla, las hamburguesas y la cocina ecuatoriana. 640 × 800, sin entrada animada |
| Llamado final | Ninguna | Es el botón de pedir |

Cada foto va con `next/image`, carga diferida (la de Next), `sizes` según
su columna y el texto alternativo traducido (`home.specialties.photo_alt` con
el nombre del plato y `home.story.photo_*`; en de, fr, it, pt y zh quedan
en `pendientes` como `auto_ai`). Lo vigila
`tests/unit/fotos-del-inicio.test.ts`.

> **Las capturas de página completa salen con franjas vacías.** Lo que
> entra animado al llegar a la vista (`whileInView` de Framer Motion: las
> secciones de la portada y de la carta) nace con opacidad 0 y solo aparece
> al desplazarse. Una captura de página completa sin bajar antes (como las
> del recorrido del 3-nov) lo deja invisible. Para revisar la portada en una
> captura, primero hay que bajar por toda la página.

## Server vs Client Components

Por defecto **todo es Server Component**. Llevan `"use client"` solo los que
necesitan estado, efectos o eventos.

| Server (consultan Supabase directo) | Client (`"use client"`) |
| --- | --- |
| Páginas de `/admin/*` | El pedido guiado (`GuidedOrder`, `DishSheet` y sus pasos) |
| `app/(public)/menu`, `mis-pedidos` | `NewOrderModal`, `OrderCard`, formularios |
| `lib/menu-loader.ts` | `ThemeToggle`, `RealtimeOrders`, gráficos |

Patrón habitual: la página (servidor) trae los datos y los pasa como props a
un componente de cliente que maneja la interacción.

## Componentes principales

### Públicos (`components/public/`)

| Componente | Qué hace |
| --- | --- |
| `Hero.tsx` | Portada con foto de fondo (`/hero-parrilla.webp`), parallax y el círculo "ojo", con el emblema oficial de pupila |
| `MenuBrowser.tsx` | Grid de la carta con filtros por categoría y buscador |
| `guided/GuidedOrder.tsx` | El pedido guiado en pasos (6.1, `docs/42`): una decisión por pantalla; el estado y las reglas viven en `useGuidedOrder` y `lib/guided-order-pure.ts`, y cada paso es su componente (`guided/Step*.tsx`) |
| `guided/DishSheet.tsx` | La pantalla del plato (6.2): tamaño, ingredientes, «Agrégale», las alergias de ese plato, una nota, la cantidad y «Agregar al pedido» |
| `guided/StepPayment.tsx`, `StepBilling.tsx`, `StepConfirm.tsx` | La forma de pago, el comprobante (consumidor final o factura con datos) y confirmar; la llamada a `create_order` la hace `useOrderSubmit` (`lib/order-flow/use-order-submit.ts`) |
| `PayphoneReturn.tsx` | 3b: `/pago/payphone`, la vuelta desde PayPhone: confirma el pago con la Edge Function `payphone` y lleva al seguimiento; si no se completó, dice por qué |
| `OrderTracker.tsx` | Seguimiento en vivo de un pedido: la consulta y los avisos en `lib/use-tracked-order.ts`, los pasos en `lib/tracking-steps-pure.ts` y los bloques en `tracking/` (H31b). Desde 6.7, «Activar sonido» (`tracking/SoundToggle.tsx`): el tono de cada estado (`lib/order-sounds-pure.ts`, sintetizado en `lib/order-sounds.ts`), la voz y la vibración. Desde 6.9, si el negocio lo encendió, «Avisarme cuando avance» (`tracking/TrackingActions.tsx`) suscribe además el teléfono para avisar con la pantalla bloqueada (`lib/use-push-offer.ts`, `lib/push.ts`, `lib/push-pure.ts`, el service worker `public/sw.js` y `app/manifest.ts` para instalar la web en iPhone), con los mismos textos que el aviso con la página abierta |
| `admin/config/PushSettingsCard.tsx` | Configuración → Avisos (6.9): qué falta para los avisos con el teléfono bloqueado (las claves y el correo de privacidad), «Preparar los avisos» (Edge Function `push-order`) y el interruptor (`set_app_setting('push_notifications')`) |
| `OrderNotifications.tsx` | Avisos cuando cambia el estado |
| `GuestOrdersView.tsx` | Historial para quien no tiene cuenta |
| `MenuItemImage.tsx` | La foto del plato; si falta, el emblema oficial tenue |
| `LegalDocument.tsx` | Política de privacidad (`/privacidad`) y términos (`/terminos`): texto en `messages/*.json`, datos del responsable en `lib/legal.ts` |
| `guided/DishAllergies.tsx` y `guided/ConsentBlock.tsx` | Las alergias de cada plato como dato de salud, con la casilla de autorización expresa (una por pedido) y el plazo real de Configuración → Datos (6.5, F-338), y el consentimiento al confirmar; la nota va en cada plato (`DishSheet`). OrderNotes.tsx se retiró con el pedido guiado (`f3ef6e79`, 22-oct) |
| `AccountPanel.tsx` | Mi cuenta: rectificar datos, consentimiento, descargar mis datos, eliminar cuenta (escribe por `lib/services/account.ts`) |
| `LanguageMenu.tsx` (en `components/`) | Bolita de idioma (H03, docs/20): globo sin texto que abre la lista de idiomas; guarda la cookie con una acción de servidor y refresca sin perder el carrito. También en el panel |
| `ui/Dialog.tsx` (en `components/`) | Modal base accesible (H04): `role="dialog"`, foco atrapado, Esc, clic en el fondo y retorno del foco; variante `sheet` (sube desde abajo en el celular). Desde la fila 2.1 bloquea el fondo (`useScrollLock`), no pasa del alto visible (`--ojo-dialog-max-h`, con dvh), la hoja deja libre la barra de inicio del iPhone y tiene la variante `drawer` (entra desde la izquierda a todo el alto: el menú del panel bajo `lg`). Todo modal nuevo la usa; los viejos pasan a ella al partirse (regla F2). La usan 12 componentes (ver «Celular y tableta») |
| `app/error.tsx`, `app/global-error.tsx`, `app/admin/(panel)/loading.tsx` | Error inesperado en el idioma del visitante (con reintento), último recurso si falla el layout raíz y carga del panel (H04). No hay `loading` raíz en la web pública para que el contenido llegue en el HTML inicial (SEO) |
| `admin/ImageUploadField.tsx` | «Cargar imagen» de platos e ingredientes (H05b): achica a WebP en el navegador (`lib/services/images.ts`, reglas en `lib/menu-images.ts`), sube a `menu-images` y deja la URL manual como opción avanzada. La foto anterior la borra el formulario después de guardar |
| `WelcomeNotice.tsx` | Aviso de términos y privacidad al entrar (vuelve a salir si cambia `PRIVACY_VERSION`) y sugerencia del idioma del navegador; solo en el cliente, con `data-nosnippet`. Desde la fila 2.1 va abajo en todos los tamaños, encima de la barra «Abrir pedido», y publica su alto en `--ojo-notice-space` para que la página (y el alto máximo del carrito pegado) lo reserve: no tapa las tarjetas del tipo de pedido, el final de la página ni «Continuar al pago»; mientras se escribe en un campo se aparta, como la barra |

### Admin (`components/admin/`)

| Componente | Qué hace |
| --- | --- |
| `OrderCard.tsx` | Card con doble badge (cocina + pago) y botones de avance; muestra notas por ítem y la alergia resaltada |
| `order-card/RefundDialog.tsx` | Devolver o revertir un cobro en dos pasos (R3): se pide con motivo y otra persona lo autoriza con su contraseña (`withAuthorizer`). Desde 3b.3, si el pedido se pagó con tarjeta en línea, `decideRefund` lo anula en PayPhone con esa misma sesión (el total y el mismo día) y el aviso dice cómo terminó, o que se devuelva por transferencia |
| `DataRetentionPanel.tsx` | Panel → Datos personales: borra los comprobantes en cola y aplica la política de conservación (`lib/services/retention.ts`; la página lee por `lib/personal-data.ts`) |
| `NewOrderModal.tsx` | Crear orden desde el panel. Desde 6.1 C es el pedido guiado (`order/guided/PanelOrderPanel`, estado en `usePanelOrder`): tipo, datos, cuentas (reserva), carta con buscador y la pantalla del plato, el pedido y el cobro (guardar sin cobrar, «Cobrar y guardar» o la reserva por teléfono con lo pagado), sobre `ui/Dialog` con el pie siempre a la vista. Guarda por `create_order` o `create_reservation` |
| `inventory/ProductionPanel.tsx` | Editor de recetas y objetivos (sobre `ui/Dialog`) |
| `inventory/InventoryRow.tsx` | Tarjeta de stock con 5 niveles de color (`stockLevel` de `lib/inventory-pure.ts`) |
| `PurchaseForm.tsx` | Compra con autocompletado del inventario |
| `charts/` | Recharts: área, barras, línea de proyección, donut. Los colores de ejes, cuadrícula, cuadro flotante y leyenda salen de `charts/chart-theme.ts` (variables del tema, se leen en claro y en oscuro), también en `marketing/ExplorerPlot.tsx`; `diseno-y-celular.test.ts` exige que todo gráfico los use |
| `SectionTabs.tsx` | Pestañas que no se esconden (fila 2.2): filas en la PC y la tableta, selector en el celular. Detalle abajo |

## Pestañas del panel (fila 2.2, 2026-10-15)

**Problema:** las barras de pestañas eran una sola fila con desplazamiento
lateral oculto (`overflow-x-auto no-scrollbar`). En Configuración (12
pestañas) se escondían 2 en 1280 px, 5 en 1024 px y en el celular solo se
veían 3, sin ninguna señal de que había más; Contabilidad, Finanzas,
Marketing y los filtros de Órdenes tenían el mismo problema. Se descartó la
barra con flechas: sigue escondiendo opciones.

**Una sola pieza, `components/admin/SectionTabs.tsx`:**

- **PC y tableta (≥ `md`):** las pestañas bajan a otra fila (`flex-wrap`,
  sin overflow oculto). Medido por la e2e: como mucho 2 filas en 1280 px y 3
  en 1024 px en las ocho secciones y en los filtros de Órdenes.
- **Celular (< `md`):** un `<select>` con la etiqueta visible (el nombre de la
  barra, p. ej. «Pestañas de Configuración») y la lista completa; con grupos,
  cada grupo es un `<optgroup>`. Al elegir, navega con `router.push` dentro
  de `useTransition`: mientras llega la pantalla (Anual → Vacaciones tarda
  unos 4 s en la base local con los datos de las pruebas) el selector lleva
  `aria-busy` y late (sin animación con «reducir movimiento»). Nace
  deshabilitado hasta hidratar (`useHydrated`), porque antes elegir no haría
  nada.
- **Con grupos (Configuración), por el ancho de la barra, no de la
  pantalla:** las filas solo si la barra mide 36rem o más (consulta de
  contenedor `@xl`); si no, el selector. Con el menú lateral, a la barra de
  una tableta en vertical (768 a 820 px) le quedaban ~27rem y los grupos
  ocupaban 4 o 5 filas (medido), más que el tope de 3. Desde la fila 2.1 el
  menú es un cajón bajo `lg`: la tableta en vertical deja a la barra todo el
  ancho y Configuración vuelve a filas (3 o menos, medido por
  `pestanas.spec`); el selector queda para el celular. Las barras sin grupos
  no pasan de 3 filas en 768 px y siguen con `md`.
- La activa es un enlace con `aria-current="page"` (y la opción elegida del
  selector). La barra es un `<nav>` con nombre; un grupo, `role="group"` con
  su título.
- Tres aspectos, los de siempre: `tabs` (subrayado, las secciones), `pills`
  (subpestañas de RRHH) y `chips` (Gastos, filtros de Órdenes y periodos del
  Contraste, la activa rellena). Las clases de la fila no llevan `flex`:
  `tailwind-merge` borraría el `hidden` de `hidden md:flex`.
- Lo puro vive en `lib/section-tabs-pure.ts`: `buildSectionTabs` (enlace,
  activa —la portada solo con la ruta exacta— y, con `opens`, solo las que
  abren los permisos, como antes), `groupTabs` (un grupo vacío no se dibuja;
  una pestaña sin grupo es un error del programa) y `activeTab`. Los filtros
  de Órdenes pasan de botones a enlaces con `ordersFilterHref`
  (`lib/admin-orders-pure.ts`): conservan la consulta, quitan `antes` y
  «Activas» quita `estado`.

**Dónde se usa:** `AssetsNav`, `ConfigNav`, `AccountingNav`, `FinanzasNav`,
`GastosNav`, `GerenciaNav`, `MarketingNav` (conserva los filtros de la
dirección), `RrhhNav`; las subpestañas `AnnualSubNav` y `FilingsSubNav`
(el calendario lleva su número de declaraciones por vencer, también en el
selector) y los periodos de Finanzas → Contraste («Finanzas avanzadas» no
tiene otras subpestañas: sus pantallas son pestañas de `FinanzasNav`); y
`OrdersFilter`. Textos en `admin.tabs.*`, `admin.config.groups.*`,
`admin.expenses.nav.*` y `admin.finance.compare_modes.*`.

**Configuración en cuatro grupos** (`CONFIG_GROUPS` y el campo `group` de
`lib/config-sections.ts`, en el orden en que se ven):

| Grupo | Pestañas | Por qué ahí |
| --- | --- | --- |
| El negocio | Negocio, Operación, Envíos | Lo que es el local y cómo trabaja: datos y horario, la sugerencia de preparación, los motorizados y la tarifa de envío |
| Cobros y facturas | Pagos, Facturación | Cómo cobra (la cuenta para transferencias) y cómo factura (SRI) |
| Clientes | Marketing, Datos y retención, Avisos | El programa de clientes frecuentes y sus umbrales, los plazos de conservación de los datos de los clientes y, desde 6.8, los tonos y la voz que oye el cliente en el seguimiento de su pedido |
| Sistema | Módulos, Seguridad, Idiomas, Integraciones, IA, Automatizaciones | Lo técnico: qué está encendido, el acceso, los idiomas, las claves, la IA (sus claves, sus topes y su gasto, desde B8.5) y las tareas que corren solas |

Envíos podría ir en Cobros (tiene la tarifa), pero lo principal de la
pantalla son los motorizados. Los topes de la IA estuvieron en Marketing
hasta B8.5: ahora van en su propia pestaña de Sistema, con las claves de
Anthropic y de Google y el gasto. Una pestaña nueva de
Configuración tiene que declarar su grupo (el tipo lo exige; y si el grupo
no existe, `groupTabs` lanza y `tests/unit/pestanas.test.ts` falla).

**Pruebas:** `tests/unit/pestanas.test.ts` (activa, permisos de RRHH y
Gerencia, consulta de Marketing, reparto y orden de los grupos, nada se
pierde al agrupar, enlaces de los filtros de Órdenes) y
`tests/e2e/pestanas.spec.ts` (390×844: las 12 pestañas de Configuración por
el selector con sus 4 grupos, el selector en las ocho secciones, en las
subpestañas y en los filtros de Órdenes; 1024×768: las 12 a la vista en sus
grupos, sin desplazamiento lateral, y `aria-current` que se mueve; 1280×800
y 1024×768: las ocho barras y los filtros sin nada escondido, con su tope de
filas; 820×1180: Configuración con el selector y las demás en 3 filas o
menos). Axe (`accesibilidad.spec.ts`) sigue en verde en los dos temas.

## Carrito

`lib/cart-store.ts` — store mínimo sobre `useSyncExternalStore`, persistido en
`localStorage` bajo `ojo-del-amo-cart`.

```ts
interface CartLine {
  id: string;                    // uid local
  menu_item_id: string | null;
  name: string;
  variant_label: string | null;  // ojo: LABEL, no key
  unit_price: number;            // referencia visual — el precio real lo fija el servidor
  combo_extra_price: number;     // recargo del combo tomado de la base (antes era un 2 fijo)
  quantity: number;
  combo: boolean;
  notes?: string | null;
}
```

> **`unit_price` en el carrito es solo para mostrar.** El precio que se cobra
> lo recalcula `create_order`. Si difieren, manda la base de datos.

Reglas del store (Fase 2 del plan, 2026-10-08):

- **Inmutable**: cada cambio reemplaza el arreglo completo (`commit(next)`),
  porque `useSyncExternalStore` compara por identidad y una mutación en sitio
  no re-renderiza.
- **`localStorage` es entrada no confiable**: `sanitize()` descarta las líneas
  sin la forma esperada y aplica los mismos topes que `create_order` (50
  líneas, 1–99 por línea, 300 caracteres de nota).
- `getServerSnapshot()` devuelve un array vacío constante — necesario para que
  SSR no intente leer `localStorage`.

## Alcohol y alérgenos en la carta

`loadMenu()` trae cada plato con sus alérgenos (`menu_item_allergens`
embebido) y `is_alcohol`. `MenuBrowser` muestra chips con los alérgenos y una
insignia **+18**; la pantalla del plato del pedido guiado (`guided/DishSheet`)
muestra lo que contiene y, para bebidas alcohólicas, exige marcar "tengo 18
años o más" antes de agregarla (`useAdultConfirmation`, se recuerda por visita
en `sessionStorage`). El admin edita ambos desde
`MenuItemForm`. Etiquetas en `lib/allergens.ts`. Desde D59 (F-319) un plato
nuevo nace oculto y `saveMenuItem` lo muestra recién con sus alérgenos
guardados; si esa segunda llamada falla, queda oculto y el editor
(`use-menu-item-editor.ts`) sigue sobre el plato que ya se creó, así que
volver a guardar lo termina en vez de crear otro.

## La carta y su respaldo

`lib/menu-loader.ts` consulta `menu_items`. Si falla **o viene vacía**, cae a
`FALLBACK_MENU` de `lib/menu-fallback.ts` (datos en `menu-fallback.json`, los
mismos platos del seed; lo comprueba `tests/unit/menu-respaldo.test.ts`) para
que la web nunca se vea rota.

> ⚠️ Los ids del respaldo son `local-<nombre>`, **no uuids**. Si alguien pide
> con la carta de respaldo activa, `create_order` responde `invalid_items`.
> Es decir: **el respaldo sirve para mirar, no para pedir.** Aceptable, porque
> solo se activa si Supabase está caído.

## Idiomas (docs/20)

- La web pública se sirve en español o inglés según la cookie `NEXT_LOCALE`;
  sin cookie, en español (desde H02 el servidor no mira `Accept-Language`,
  D22). Lo configura
  `i18n/request.ts`; el `RootLayout` envuelve todo con
  `NextIntlClientProvider` y pone `<html lang>`.
- **Mensajes por página (H33, 8.2):** el `RootLayout` manda al navegador
  los textos sin los del panel (`withoutPanelMessages`; `admin.*` son dos
  tercios de `messages/*.json`). `app/admin/layout.tsx` abre otro
  `NextIntlClientProvider` con todos: el de adentro reemplaza al de
  afuera, también al entrar al panel desde la web. Un componente de la web
  pública nunca usa claves `admin.*` (lo vigila
  `tests/e2e/rendimiento.spec.ts`).
- **Ningún texto visible se escribe en un componente de la web pública:** va a
  `messages/es.json` (fuente) y `messages/en.json`, por pantalla (`nav`,
  `home`, `menu`, `picker`, `order`, `checkout`, `tracking`, `my_orders`,
  `auth`, `errors`…). Componentes de cliente: `useTranslations("ns")`;
  de servidor: `getTranslations("ns")`. Texto con énfasis o enlaces:
  `t.rich("clave", { strong: (c) => <strong>{c}</strong> })`.
- Dinero, cantidades y fechas: `useMoney()`, `useQuantity()` y `useDate()` de
  `lib/i18n/use-format.ts` (`:7`, `:13` y `:20`). En el servidor,
  `formatNumber`, `formatQuantity`, `formatPercent`, `formatMoney` y
  `formatMoneyShort` (`lib/format.ts:62-164`) y las fechas de
  `lib/format-dates.ts`, todos con el idioma como argumento (D109). La moneda
  es siempre USD y la zona `America/Guayaquil`; cambia el formato. La guarda
  es `tests/unit/formatos-a-mano.test.ts`: falla si una pantalla formatea a
  mano (`toFixed`, `toLocaleString` o un `Intl` propio).
- Errores: `useFriendlyError()` (`lib/i18n/use-errors.ts`) traduce la
  clasificación de `errorKey`; los mensajes de negocio del servidor (P0001)
  se muestran tal cual.
- La carta llega ya traducida desde `loadMenu(locale)`; el panel edita las
  traducciones en el formulario del plato (`MenuItemTranslationsFields`).
- `npm run i18n:check` falla si una clave falta en un idioma, si los
  marcadores difieren o si un componente público tiene texto fijo.
- El panel administrativo sigue en español hasta la fase multi-tenant.

## SEO (H02, docs/24)

- Toda página pública exporta `generateMetadata` con `pageMetadata()` de
  `lib/seo.ts` (título, descripción, canonical sin parámetros, Open Graph e
  imagen) y, si debe aparecer en Google, se agrega a `SITEMAP_ROUTES`.
- Las páginas con datos de una persona (cuenta, autenticación, seguimiento)
  usan `privateMetadata()` (`noindex`). Si la página es `"use client"`, la
  metadata va en un `layout.tsx` de servidor en su carpeta.
- La ficha `Restaurant` (JSON-LD) la arma `components/seo/RestaurantJsonLd.tsx`
  con los datos de la base (`getBusiness()`, Configuración → Negocio) y los
  mensajes. Si la base no responde, el respaldo mínimo de `lib/legal.ts`
  (DR43: nombre y WhatsApp) y la ficha sale sin dirección, teléfono, redes ni
  horario.
- `next.config.ts` fija `htmlLimitedBots: /.*/` para que el título y la
  descripción vayan siempre en el `<head>`: no quitarlo sin medir con el
  user-agent de Googlebot.

## Convenciones de estilo

- **`cn()`** de `lib/utils.ts` (clsx + tailwind-merge) para clases condicionales.
- **Tipografías:** Playfair Display (`font-display`) para títulos, Inter
  (`font-sans`) para el resto. Cargadas con `next/font/google`.
- **Colores:** siempre tokens `ojo-*`, nunca hex fijo — si no, rompes el tema.
- **Avisos:** `toast` de Sonner. Errores con `toast.error`, y si el mensaje
  viene del servidor se muestra **tal cual**, sin reescribir.
- **Imágenes:** en `public/`, servidas con `next/image`. Convertir a WebP
  antes de subir (el fondo del hero pasó de 2.29 MB a 199 KB).

## Celular y tableta (fila 2.1 del plan de la fase 2, 2026-10-15)

El dueño usa un iPhone. La base para celular y tableta tiene siete piezas,
con medidas con nombre en `app/globals.css` (bloque «CELULAR Y TABLETA»):
`--ojo-safe-*` (zona segura), `--ojo-tap-min` (44 px),
`--ojo-field-font-min` (16 px), `--ojo-dialog-max-h` (92 % del alto visible,
con `dvh`), `--ojo-panel-bar-h`, `--ojo-order-bar-*`, `--ojo-cart-*` y
`--ojo-bottom-stack`. Los cortes de ancho que usa JavaScript (`md` = 48rem,
`lg` = 64rem) están en `lib/breakpoints-pure.ts`, y una prueba unitaria los
compara con los de `globals.css`.

1. **Ninguna ventana mueve el fondo.** Un solo mecanismo: `useScrollLock(open)`
   (`lib/use-scroll-lock.ts`; la lógica pura, en `lib/scroll-lock-pure.ts`).
   Fija el `body` donde estaba (`position: fixed` con `top` negativo, lo único
   que respeta el iPhone), guarda el lugar de la barra de desplazamiento en la
   PC (`scrollbar-gutter: stable`, sin salto), cuenta las ventanas anidadas
   (un cuadro de confirmación sobre otra ventana) y, al cerrar la última,
   vuelve a la misma altura sin animación; si un enlace de la ventana cambió
   de página (`location.pathname`), no vuelve: la página nueva queda arriba.
   El `overflow: hidden` va solo en el `<html>`: puesto también en el `body`,
   este pasaba a ser la caja de desplazamiento de lo pegado (`sticky`) y el
   carrito de escritorio saltaba fuera de la pantalla mientras había una
   ventana abierta. El contenido de la ventana se desplaza solo
   (`overflow-y-auto` y `overscroll-contain`) y nunca pasa de
   `--ojo-dialog-max-h`. `ui/Dialog` ya lo trae; una ventana propia lo llama.
   Una ventana que el CSS esconde desde un ancho (el menú del celular con
   `md:hidden`; la hoja del carrito y el cajón del panel con `lg:hidden`)
   bloquea con `useOpenWhileShown(open, corte, cerrar)`
   (`lib/use-open-while-shown.ts`): solo mientras se ve, y se cierra al cruzar
   el corte (el iPhone girado, la ventana de la PC agrandada). Antes la
   ventana desaparecía y la página quedaba congelada sin botón para cerrarla.
2. **El botón de seguir, siempre a la vista.** Las ventanas con formulario
   tienen cabecera, un cuerpo que se desplaza y un pie fijo con el botón
   principal (y el total cuando hay dinero): el pedido guiado (`GuidedFooter`, el
   botón de cada paso, pegado abajo sobre el aviso de bienvenida con
   `--ojo-notice-space`), la pantalla del plato (`DishFooter`, con la
   cantidad y el botón para agregarlo), «Nueva
   orden» del panel (en el celular,
   una sola columna con el pie `sticky`; desde `md`, dos columnas que se
   desplazan solas), «Nuevo gasto», «Nuevo insumo» de Inventario y «Nueva
   compra».
3. **Zona segura del iPhone.** `viewportFit: "cover"` en la exportación
   `viewport` de `app/layout.tsx`. Las barras fijas dejan libre lo suyo: la de
   arriba de la web y la del panel (`--ojo-safe-top`, y a los lados con el
   celular de lado), la barra «Abrir pedido», los pies fijos, las hojas de
   `Dialog`, la hoja del carrito (también a los lados: bajo `lg` va a todo el
   ancho con el teléfono de lado), los cajones y el `body` (a los lados y al
   final).
4. **Toque de 44 px y campos de 16 px** en pantallas táctiles o de celular
   (`@media screen and (pointer: coarse), screen and (max-width: 47.98rem)`):
   botones, listas, campos, `summary` y enlaces dibujados como botón (con
   `flex` o `grid`) miden al menos 44 px de alto, y 44 × 44 si son solo un
   icono (llevan `aria-label`, regla F2). Va en la capa `base`: un `min-h-*`
   puesto a propósito en el componente (capa `utilities`) gana por capa, no por
   especificidad; además todo el selector, también el `:not()` que deja fuera
   los controles del mapa, va dentro de `:where()` y pesa 0. Los campos usan
   16 px (con menos, el iPhone acerca la página al enfocarlos); esa regla va
   fuera de las capas para ganarle a `text-sm` y a los `.input` locales. En la
   PC con ratón y ventana ancha no cambia nada; los controles de MapLibre
   quedan como los dibuja la librería. En las e2e, `hasTouch: true` de
   Playwright hace que Chromium cumpla `(pointer: coarse)` (comprobado con
   Playwright 1.64); `Emulation.setEmulatedMedia` con `pointer` no tiene
   efecto. Las tabletas de la prueba son táctiles y una PC con ratón prueba
   el caso inverso.
5. **Tablas que se deslizan de lado.** Toda tabla del panel va en una caja con
   `overflow-x-auto`; las que no la tenían usan
   `components/admin/TableScroll.tsx`: solo cuando la tabla no cabe (lo mide
   un `ResizeObserver`; la regla, en `lib/table-scroll-pure.ts`) la caja es
   una región con el nombre de esa tabla (`label`, obligatorio: su título, y
   en un bucle el del asiento o del grupo) que se enfoca con Tab y se mueve
   con las flechas; si cabe, no es región ni parada de teclado. Sin bordes
   redondeados (recortaban el fondo de las filas) y sin cortar nada al
   imprimir. La página entera nunca se desliza de lado.
6. **La barra «Abrir pedido» y el aviso de bienvenida no tapan nada.** La
   barra lleva `data-order-bar`; bajo `lg`, `:root:has([data-order-bar])`
   enciende `--ojo-order-bar-space` desde el primer pintado (sin `:has()`,
   iOS < 15.4 y Firefox < 121, lo enciende la marca `data-order-bar-page` que
   la barra pone en el `<html>` al montarse); el aviso se pone encima de la barra y
   publica su alto en `--ojo-notice-space`; el `body` reserva la suma al final
   (`--ojo-bottom-stack`) y `scroll-padding-bottom` hace que lo que se enfoca
   o se abre por enlace quede por encima. Mientras la persona escribe en un
   campo (`useEditingField`, `lib/editing-field-pure.ts`), la barra y el
   aviso se apartan: en el iPhone quedaban encima del campo o del teclado (así
   la barra tapaba el pie del mapa de entrega). El aviso solo se esconde y
   conserva su alto, así la reserva no salta mientras se escribe.
7. **Menú del panel como cajón bajo `lg`.** En la tableta vertical (y en el
   celular) el menú lateral es un cajón con la barra de arriba; desde
   1024 px queda fijo a la izquierda, como antes. El cajón es un `ui/Dialog`
   (variante `drawer`): `role="dialog"` con nombre, el foco entra al abrir,
   Tab no sale, Esc cierra y el foco vuelve a «Abrir menú». Todo enlace del
   cajón lo cierra al tocarlo, y además se cierra con cualquier cambio de
   ruta y al pasar a 1024 px. Como el enlace lo cierra antes de que cambie
   la ruta, llama a `forgetScrollPosition()` (`lib/use-scroll-lock.ts`): la
   página vieja no vuelve a su altura y la nueva abre arriba. Sin eso,
   Next.js bajaba la página nueva hasta dejar el título bajo la barra fija
   (lo encontró la e2e del cajón, 20-oct). En 320 px la barra de arriba
   muestra solo el emblema, con el nombre de la marca en el enlace: el
   nombre no cabe junto a los cuatro botones.

**Grillas de tarjetas (20-oct).** Una grilla cuyas tarjetas llevan texto que
no se corta (`truncate`) declara `grid-cols-1` en el celular: sin columnas,
su única columna se estira hasta la tarjeta más larga (Inventario y Menú
medían 374 px en un teléfono de 320). `grid-cols-1` es `minmax(0, 1fr)`: la
columna mide lo que la pantalla y el nombre largo se corta con «…».

**Aviso en pantallas bajas (20-oct).** Con 40rem de alto o menos (un
teléfono de 320 × 568), el aviso de bienvenida encima de la barra «Abrir
pedido» tapaba la segunda fila del tipo de pedido. Mientras el aviso se ve,
la barra se aparta (en una primera visita marca «0 items») y el aviso baja a
su lugar; al aceptarlo, la barra vuelve (`globals.css`, con
`:has([data-welcome-notice])`; sin `:has()` queda como antes).

**Inventario de ventanas (2026-10-15).** 18 ventanas bloquean el fondo. Desde
entonces cambiaron cuatro filas (revisado el 29-oct): el selector de plato (15)
es la pantalla del plato del pedido guiado (`guided/DishSheet`, con
`useScrollLock`); el checkout (17) y el carrito del celular (16) de antes ya
no existen, porque el pedido guiado (6.1) los reemplazó; y «Facturar» (12)
tampoco, desde que la facturación pasó a Gerencia → Facturación (3.2). La
tabla dice cómo está cada una al 4-nov (los componentes retirados, sin
comillas: `f3ef6e79` y `19e62d91`).

| # | Ventana | Dónde | Cómo |
| --- | --- | --- | --- |
| 1 | Confirmación (`useConfirm`, `ConfirmProvider`) | Panel | `ui/Dialog` |
| 2 | Nuevo gasto (`ExpenseForm`) | Panel | `ui/Dialog`, pie fijo |
| 3 | Nueva compra (`PurchaseForm`) | Panel | `ui/Dialog`, pie fijo |
| 4 | Nuevo insumo de inventario (`InventoryForm`) | Panel | `ui/Dialog`, pie fijo |
| 5 | Recetas y objetivos (`ProductionPanel`) | Panel | `ui/Dialog` |
| 6 | Detalle de un día y desglose de un rango de Finanzas (`FinanceModalShell`, dos ventanas) | Panel | `ui/Dialog` |
| 7 | Reautenticación fuerte (`StrongAuthDialog`, también la de Automatizaciones) | Panel | `ui/Dialog` |
| 8 | Nueva sucursal (`BranchCreateDialog`) | Panel | `ui/Dialog` |
| 9 | Unidad del árbol (`OrgUnitDialog`) | Panel | `ui/Dialog` |
| 10 | Caja de una sucursal (`RegisterDialog`) | Panel | `ui/Dialog` |
| 11 | Nueva orden (`order/guided/PanelOrderPanel`, 6.1 C) | Panel | `ui/Dialog` desde 2.1, pie fijo |
| 12 | Facturar: ya no existe (OrderInvoiceForm se retiró en `19e62d91`, 3.2) | — | — |
| 13 | Contraseña temporal (`staff/TemporaryPasswordDialog`) | Panel | `useScrollLock` y `useModalFocus` (`TemporaryPasswordDialog.tsx:31-32`) |
| 14 | Menú lateral como cajón (`Sidebar`) | Panel | `ui/Dialog` (variante `drawer`) desde la revisión de 2.1, con `useOpenWhileShown` |
| 15 | La pantalla del plato (`guided/DishSheet`; antes ItemPicker) | Web | `useScrollLock` y `useModalFocus` (`DishSheet.tsx:108` y `:112`), pie fijo (`DishFooter`) |
| 16 | Carrito del celular: ya no existe (MobileOrderBar se retiró en `f3ef6e79`, 6.1) | — | — |
| 17 | Checkout: ya no existe (CheckoutSheet se retiró en `f3ef6e79`, 6.1) | — | — |
| 18 | Menú del celular (`Navbar`) | Web | `useScrollLock` con `useOpenWhileShown` y `useModalFocus` (`Navbar.tsx:73` y `:77`) |

Quedaba fuera el editor del plato (`MenuItemForm`), que desde B9.4 se monta
sobre `Dialog` y bloquea el fondo como las demás; la caja de carga de «Nueva
orden» dura un instante. No son ventanas: el aviso de bienvenida, la barra
«Abrir pedido», las barras de arriba y la lista de idiomas (un menú
desplegable). Las ventanas propias que no pasan por `Dialog` (el menú del
celular, la pantalla del plato y la contraseña temporal) usan `useModalFocus`
(B6.8): atrapan el foco y lo devuelven a lo que las abrió (`docs/00` F2); Esc
las cierra, salvo la contraseña temporal, que se cierra con «Ya la entregué» porque se
ve una sola vez. `tests/unit/celular-tableta.test.ts` falla si aparece una
ventana a pantalla completa sin `Dialog` ni `useScrollLock`, si una que el
ancho esconde no usa `useOpenWhileShown`, si un enlace del cajón no lo
cierra o si alguien vuelve a bloquear el `body` a mano.

**Inventario de tablas (2026-10-15).** El panel tiene **53 tablas** en 48
archivos (el plan decía 14: contaba las de las pantallas que el dueño más
usa). 34 ya tenían su caja con `overflow-x-auto`; 16 pasaron a `TableScroll`
(Contabilidad: generar asientos, las dos de la conciliación y los estados;
Activos: categorías, conteo, historial de un bien, las dos del resumen,
depreciación cerrada y las dos de reportes; Finanzas → proyección;
Marketing → preparación sugerida y quienes más compran; RRHH → líneas de la
liquidación). Tres quedan sin caja a propósito: la tablita dentro de un
`<details>` en línea (`LegalValue`) y las dos hojas para imprimir (rol de
pagos y certificado de retenciones), que miden lo que mide el papel. La misma
prueba unitaria falla si aparece una tabla del panel sin caja que se desliza.

**Pruebas.** `tests/unit/celular-tableta.test.ts` (el bloqueo con un doble
del documento: posición, anidadas, liberar dos veces, la barra de
desplazamiento, el `overflow` del `body` sin tocar y la ruta que cambió; los
cortes de ancho y cuándo cerrar; cuándo la caja de una tabla se desliza; qué
campo aparta la barra; y las guardias de arriba y de `globals.css`) y
`tests/e2e/celular-tableta.spec.ts` (390 × 844, 820 × 1180 y 1180 × 820
táctiles, y 1366 × 768 con ratón; sin esperas fijas; el detalle, en
`docs/10`, fila 2.1).

## Navegadores (T3 de B9.4, 2026-10-25)

**La política.** Las e2e corren en dos motores (`playwright.config.ts`):

- **Chromium** (Chrome, Edge y casi todo Android): todas las pruebas.
- **WebKit** (Safari; en el iPhone, todo navegador usa WebKit por regla de
  Apple): `smoke`, `pedido-guiado` y `celular-tableta`, con la pantalla y el
  tacto de un iPhone 13 (`devices["iPhone 13"]`). Son los recorridos que más
  dependen del navegador, y el dueño y buena parte de los clientes usan
  iPhone.

Firefox no está en la matriz: es una decisión de alcance, no una garantía
de que funcione. La app usa lo estándar (sin APIs exclusivas de un motor),
así que la falla esperable sería de presentación. `ci:local` y la CI instalan
los dos navegadores (`npx playwright install chromium webkit`).

**Lo que WebKit encontró al encenderlo** (`docs/41`, F-141 a F-146):

1. **La CSP mandaba a https lo que en la laptop va por http.** Con
   `upgrade-insecure-requests`, WebKit pedía los scripts y estilos de
   `http://127.0.0.1:3000` por https, que en la laptop no existe: la página
   quedaba sin JavaScript ni estilos (Chromium no sube las peticiones a la
   propia máquina). Desde T3, la página servida por http a la propia máquina
   va sin esa directiva (`isLocalHttp` en `lib/local-http.ts`, lo decide el
   proxy con la URL de cada petición). Por lo mismo, la cookie del idioma no
   se marca `secure` por http en la propia máquina: WebKit no la guardaba y
   el idioma no cambiaba (lo decide el `Origin` de la acción). En producción
   todo va por https y las dos cosas siguen igual.
2. **Las barras de desplazamiento propias ocupaban lugar.** Con
   `::-webkit-scrollbar` de 8 px, WebKit les reservaba espacio y descuadraba
   lo fijo abajo: el aviso de bienvenida tapaba 8 px del pie al final de
   `/pedido`. Desde T3 esas barras valen solo con ratón
   (`@media (pointer: fine)` en `globals.css`); en una pantalla táctil quedan
   las del sistema, que flotan sobre la página.
3. **Al cerrar una ventana, el foco no volvía al botón que la abrió.** Safari
   no enfoca un botón al tocarlo ni al hacer clic: al abrir, el foco estaba
   en `<body>` y al cerrar no había a dónde volver (con VoiceOver, el cursor
   saltaba al principio de la página). Desde T3, `useModalFocus` recuerda el
   último control tocado y vuelve a él cuando el foco no estaba en ningún
   control; con el teclado, sigue volviendo a lo enfocado.
4. **Cosas de las pruebas, no de la app.** El inicio de sesión de las e2e
   espera a que «Ingresar» se active (se activa al hidratar; en WebKit la
   página tarda más y lo escrito antes se perdía), y `settle(page)` espera
   también la marca `<html data-hydrated>` que pone `HydrationMark` al
   hidratar (un toque anterior se perdía). La rueda del ratón, que Playwright
   no tiene en WebKit con pantalla de celular, se reemplaza por bajar la caja
   con un script (`canWheel`); el bloqueo del fondo se sigue comprobando por
   su estilo. La «PC con ratón» se prueba solo en Chromium.

**Lo que esto no prueba.** WebKit de Playwright no es Safari en un iPhone:
es el mismo motor en otra máquina, sin la barra de Safari, el teclado en
pantalla, el gesto de volver ni el zoom al enfocar. Para eso sigue valiendo
la revisión en el iPhone del dueño.

## Invariantes

1. **Nada de colores fijos en hex** si el elemento debe seguir el tema. Para
   un brillo, un anillo o un tinte de adorno, `ojo-glow`; `ojo-gold` es para
   texto y botones (en el claro es café, F-485).
2. **`suppressHydrationWarning` se queda** en el `<html>`.
3. **`"use client"` solo cuando hace falta**, y nunca en algo que importe
   `lib/supabase/server.ts`.
4. **El precio del carrito es decorativo.** La verdad está en la base.
5. **Los mensajes de error del servidor no se reescriben** en el frontend
   (en otros idiomas se traducen por código de error; el texto del servidor
   es el respaldo).
6. **Texto visible = clave de `messages/*.json`.** `npm run i18n:check`
   lo verifica en la web pública.
7. **Toda ventana bloquea el fondo con `useScrollLock`** (o va sobre
   `ui/Dialog`, que lo trae) y desplaza su propio contenido; nadie toca
   `document.body.style` a mano.
8. **Las medidas de celular viven en `globals.css`** (`--ojo-tap-min`,
   `--ojo-field-font-min`, `--ojo-safe-*`, `--ojo-dialog-max-h`…): ningún
   componente escribe 44 px, 16 px ni `env(safe-area-inset-*)` sueltos.
9. **Toda tabla del panel se desliza de lado dentro de su caja**
   (`TableScroll` o `overflow-x-auto`); la página entera, nunca.
