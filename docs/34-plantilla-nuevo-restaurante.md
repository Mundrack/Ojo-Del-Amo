# 34 · Plantilla: el sistema para otro restaurante

> **Decidido por el dueño el 2026-10-12 (DR31 aclarada).** Para otro
> restaurante no se comparte una sola base entre todos (multi-tenant). Cada
> uno recibe **su propia copia**:
> - su repositorio;
> - su proyecto de Supabase con sus datos;
> - su sitio en Vercel.
>
> En la copia se cambia lo visual y el contenido, y nada más. El panel
> central para encender o apagar módulos por cliente y la tienda de módulos
> son un mini-proyecto aparte, para después (R41 de `docs/21`).

## Por qué así

| | Plantilla (copia por restaurante) | Multi-tenant (una base para todos) |
| --- | --- | --- |
| Datos de cada cliente | Separados por proyecto: un error no mezcla clientes (mejor para la LOPDP) | Separados por una columna `tenant_id` y RLS |
| Empezar uno nuevo | Copiar, cambiar marca y textos, crear la base | Alta en el panel, sin código |
| Cambio de diseño por cliente | Libre: es su propio código | Limitado a temas y opciones |
| Llevar un arreglo a todos | Un `git merge` por copia | Un solo deploy |
| Costo | Cada copia con su Supabase y su Vercel (gratis mientras sean chicos) | Una sola cuenta que crece |

El código ya trae `tenant_id` en las tablas nuevas (regla 13 de `docs/21`).
Si algún día conviene el multi-tenant, el camino sigue abierto.

## 1. Copiar el repositorio

1. En GitHub, crea un repositorio **privado** nuevo para el restaurante y sube
   ahí una copia de este (`git clone` y `git remote set-url origin <nuevo>`).
2. Deja este como remoto `plantilla`, para traer arreglos más adelante:
   `git remote add plantilla https://github.com/ojodelamo/Ojo-Del-Amo.git`.
3. Corre `npm ci` y `npm run plantilla:revisar`. Te lista cada lugar con
   huellas del restaurante original. Esa es tu lista de trabajo.

## 2. La marca: un archivo, una paleta y las imágenes

| Qué | Dónde | Nota |
| --- | --- | --- |
| Nombre, lema, dominio del correo del admin, dominio publicado, token de Google Search Console, prefijo de `localStorage`, nombre del factor MFA | `lib/brand.ts` (`BRAND`) | Una prueba impide escribirlos sueltos en el código (`tests/unit/marca-en-un-lugar.test.ts`) |
| Paleta (temas claro y oscuro) | `app/globals.css`: `:root` y `:root[data-theme="dark"]` | `tests/unit/theme-contrast.test.ts` exige contraste 4,5:1 en los textos |
| Colores que no leen CSS (ícono, barra del navegador, error global, gráficos, pins del mapa) | `lib/brand.ts` (`BRAND_COLORS`) | Que coincidan con la paleta |
| Tipografías | `app/layout.tsx` (`next/font/google`) y `app/globals.css` (`--font-sans`, `--font-display`) | |
| Logo | `public/marca/` (emblema y logo completo, una versión por tema) y sus rutas y medidas en `lib/brand.ts` (`BRAND_LOGOS`) | Cómo se hicieron y qué tamaño lleva cada uno: «El logo oficial» de `docs/07`. Las dos versiones de cada pieza miden lo mismo |
| Favicon, ícono de Apple, íconos de la web instalada e insignia de los avisos | `public/favicon.ico` y `public/marca/` (`favicon.svg`, `apple-touch-icon.png`, `app-*.png`, `insignia-aviso.png`), declarados en `lib/brand.ts` (`BRAND_ICONS`) | `public/sw.js` repite dos rutas (no puede importar); `tests/unit/logo-oficial.test.ts` lo vigila |
| Foto de la portada | `public/hero-parrilla.webp`, usada en `components/public/Hero.tsx` | Renombrar también la referencia |
| Imagen al compartir en redes | `public/og-default.jpg` (1200 × 630; hoy, el logo oficial) | Y `SHARE_IMAGE_APPROVED` en `lib/seo.ts` |
| Fotos de «Nuestra historia» en la portada | `public/fotos/` y su lista en `lib/home-photos-pure.ts` (`STORY_PHOTOS`); el texto alternativo en `home.story.photo_*` | Las de Especialidades no se copian: salen de la foto de cada plato en la carta |

## 3. Los textos

- **`messages/es.json` es la fuente.** Hay que reescribir lo propio del
  restaurante:
  - `common.brand` y `nav.logo_home`;
  - `home.*`: portada, filosofía, especialidades, historia y llamado;
  - `footer.*`, `categories.*`;
  - `menu.meta_*` e `intro`;
  - los `meta_title` de cada página;
  - `seo.*`.
- **Otros idiomas:** `npm run i18n:sync` traduce los cambios a los otros seis.
  Lo traducido queda en `messages/pendientes/` hasta revisarlo a mano.
  **El nombre del restaurante no se traduce:** revisa que siga igual en todos
  los idiomas.
- **Textos legales:** usan `{business}` y los datos de la base, así que no
  llevan el nombre. Pero la política debe revisarla un abogado para cada
  negocio (`docs/31`, `docs/32` y `docs/33` son el modelo).

## 4. La carta y los datos de ejemplo

- **Las categorías están en cinco lugares** que cambian juntos:
  1. `lib/types.ts` (`Category`);
  2. `lib/menu-catalog.ts`;
  3. `lib/home-categories.ts` (íconos);
  4. `messages/*.json` (`categories.*`);
  5. `supabase/seed.sql`.
- **Platos:**
  - la carta inicial se escribe en `supabase/seed.sql`;
  - la carta de respaldo, en `lib/menu-fallback.json`, que debe ser **la
    misma** (lo exige `tests/unit/menu-respaldo.test.ts`);
  - después, los platos se cargan y editan desde el panel.
- **Especialidades de la portada:** `HOME_SPECIALTIES` en
  `lib/specialties-pure.ts`. El nombre debe ser exacto, porque el precio sale
  de la carta; la misma prueba lo revisa.
- **Datos de prueba:** `npm run demo:operacion` (B5, `docs/08`) siembra
  meses de operación solo en la base **local**, con las recetas e insumos de
  `lib/demo/recipes.ts` (por nombre de plato). Son opcionales. En `lib/demo/` quedan
  además los barrios de demostración (`locations.ts`, que usa
  `verify:schema`) y su generador (`rng.ts`); el generador de la primera
  semilla (R37) se borró el 4-nov (D107.1) y su sembrador, el 28-oct (F-18).
- **Perfil para la IA de marketing:** `ai/business-profile.md`.

## 5. La base de datos nueva

1. **Crea el proyecto en Supabase,** en la región más cercana a sus clientes.
2. **Antes de aplicar nada,** cambia el proyecto en `app_storage_host()` de
   la **última** migración que la define: hoy
   `supabase/migrations/20261104160000_produccion_en_pbfz.sql` (D122;
   `npm run sql:vigente -- app_storage_host` dice cuál). La de
   `20261007100100_tablas.sql` la pisa esa al aplicar todo. Valida las URL de
   los comprobantes; es el único lugar del esquema con el proyecto escrito.
   Si la región no es `us-east-1`, cambia también el país de los servidores
   en la política (`legal.privacy` de `messages/*.json`) y sube la versión
   (D7 de `docs/00`).
3. **En la migración de H07** (`20261010190000_…`), cambia el nombre del
   negocio en `tenants` y la ficha inicial de `business_profile`. También se
   puede corregir después desde Configuración → Negocio.
4. **Aplica todo:**
   `npx supabase@2.120.0 db push --db-url "<URL del pooler, puerto 5432>" --include-seed`.
5. **Crea el admin:**
   - regístrate en `/registro`;
   - en el SQL Editor corre
     `update public.profiles set role = 'admin' where email = '<correo>';`.
6. **Configura el panel:**
   - Configuración → Negocio: datos, horario y **pin del local en el mapa**;
   - Configuración → Pagos;
   - Configuración → Envíos: tramos de la tarifa;
   - Configuración → Módulos: lo que ese cliente compró.
7. **Ajustes de Supabase que no son SQL:** los de «Configuración pendiente en
   Supabase» de `docs/08` (contraseña mínima, confirmación de correo, SMTP,
   TOTP).

## 6. Vercel, GitHub y el respaldo

1. **Vercel:** proyecto nuevo con el repositorio. Variables:
   `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` y, si tiene
   dominio propio, `NEXT_PUBLIC_SITE_URL`. Pon el dominio en `BRAND.publishedUrl`.
2. **Google Search Console:** verifica el dominio con la etiqueta HTML y pon
   el token en `BRAND.googleSiteVerification`.
3. **Respaldo nocturno** (`docs/08`):
   - crea las llaves con `npm run respaldo:llave -- <archivo fuera del repo>`;
   - carga la pública en la variable `RESPALDO_DESTINATARIO`;
   - carga la URL de la base en el secreto `SUPABASE_DB_URL`;
   - la llave privada la guarda el dueño de ese restaurante.
4. **La CI** funciona sin cambios: usa un Supabase local.
5. **El vigilante normativo (G08)** en la copia solo avisa: no pongas
   `VIGILANTE_ACTIVO` (las fuentes se bajan solo en la plantilla); pon
   `VIGILANTE_SOLO_AVISOS = true`, `VIGILANTE_URL` y el secreto
   `VIGILANTE_TOKEN` de la base de la copia (el mismo token en su Vault y
   `legal-watch` publicada, `docs/08`). Así, si en esa copia falta un valor
   legal (el SBU del año siguiente), su base lo detecta cada día y el aviso
   sale en el repositorio de la copia; además RRHH → Nómina lo muestra al
   negocio. Cuando el desarrollador aprueba un valor legal nuevo en la
   plantilla, lo repite en la consola de cada copia (`/admin/plataforma`).

## 7. Revisión final

1. `npm run plantilla:revisar -- --estricto` debe salir sin pendientes fuera
   de la documentación.
2. Corre `npm run check` y `npm run build`. Las pruebas que nombran la marca o
   platos del original (`seo.test.ts`, `csp-nonce.test.ts`, `smoke.spec.ts`,
   `pedidos.spec.ts`…) se ajustan a los del nuevo.
3. Haz un pedido de prueba de punta a punta y bórralo.

## 8. Traer arreglos de la plantilla

```
git fetch plantilla
git merge plantilla/main
```

Los conflictos solo aparecen en lo que la copia cambió: marca, textos, carta
y pruebas con nombres. Las migraciones nuevas se aplican igual que en el
original, con respaldo antes.

## 9. Si el restaurante no está en Quito o en Ecuador

La plantilla supone Ecuador. Para otro país hay que revisar:
- la zona horaria `America/Guayaquil`;
- el formato `es-EC` y el dólar;
- el prefijo de WhatsApp `593`;
- la cédula y el RUC;
- el SRI;
- la LOPDP;
- las parroquias de Quito como zonas de entrega
  (`supabase/data/parroquias-quito.geojson`).

Es un trabajo aparte, no un cambio de plantilla.

## Invariantes

1. La marca vive en `lib/brand.ts`, `app/globals.css`, `public/` y
   `messages/`. El código no la escribe suelta (prueba
   `marca-en-un-lugar.test.ts`, regla C13 de `docs/00`).
2. Cada restaurante tiene su base. Ninguna copia apunta al Supabase de otra.
3. La llave del respaldo de cada copia la guarda su dueño. Nunca se comparte
   entre restaurantes.
