# CLAUDE.md · reglas para trabajar en este repositorio

Este proyecto es el **capstone / tesis de grado** de su autor: un sistema real
(web pública + panel administrativo) para el restaurante El Ojo del Amo, en
Quito. Todo lo que se haga aquí debe poder defenderse ante un jurado.

## Antes de tocar nada

1. Lee `docs/README.md` (índice) y `docs/00-estandares-de-desarrollo.md`
   (las reglas, con su estado real).
2. Lee `docs/10-estado-y-pendientes.md` para saber qué está hecho y qué falta.
3. Si vas a tocar precios, stock o estados de pedido, lee **completo**
   `docs/03-pedidos.md`. Si vas a tocar la base, `docs/02-base-de-datos.md`
   y `supabase/README.md`.
4. Para leer una función SQL tal como está hoy, usa
   `npm run sql:vigente -- <nombre>` (`--historial` para sus versiones,
   `--lista` para todas). No busques en `supabase/migrations/` entero.

## Reglas no negociables

- **La seguridad vive en Postgres**, no en React. Nada que afecte dinero,
  inventario, estados o permisos se decide en el navegador.
- **Toda tabla nueva nace con RLS** y policies explícitas; toda función
  `SECURITY DEFINER` fija `search_path`, valida antes de castear y hace
  `revoke … from public`. **En Supabase eso no basta**: anon y authenticated
  reciben EXECUTE por defecto, así que una función interna se revoca también
  `from anon, authenticated` y se otorga solo a quien la usa por la API.
  Igual con las vistas: nacen con escritura para los dos, así que toda vista
  nueva se revoca `from public, anon, authenticated` y recibe solo `select`.
- **Cambios de esquema = migración nueva** en `supabase/migrations/` con
  nombre `YYYYMMDDHHMMSS_que_cambia.sql`, idempotente y no destructiva. Nunca
  a mano en el dashboard. Actualiza `docs/02` en el mismo commit.
- **Secretos jamás en el repo ni en el chat.** Solo existe `.env.local`
  (ignorado por git). Si una credencial se expone, se rota.
- **No probar contra producción** sin pedir permiso explícito en esa misma
  conversación. Los datos de prueba que se creen se borran al terminar.
- **No reproducir datos personales reales** (cédulas, cuentas bancarias,
  nombres de terceros) en respuestas, documentos ni commits; redactar.
- `lib/supabase/server.ts` **nunca** se importa desde un `"use client"`
  (rompe el build). Lo compartido va en módulos `-pure.ts`.
- Antes de dar algo por terminado: `npm run check` (tipos, ESLint, Prettier,
  pruebas unitarias y escaneo de secretos) y `npm run build`. La suite contra
  la base (`npm run verify:schema`) y las pruebas e2e corren en la revisión
  pesada de la CI (a pedido: etiqueta `ci-completa` o «Run workflow») o en la
  laptop con `npm run ci:local`, siempre contra un Supabase local; en local
  solo con permiso explícito. Un PR con migración o cambios de SQL, policies
  o Edge Functions pasa una de las dos en verde antes de fusionarse (B10 de
  `docs/00`). El pre-commit (Husky) ya corre lint, formato y el escaneo sobre
  los archivos tocados.

## Convenciones

- Código e identificadores de base en **inglés**; comentarios, commits y
  documentación en **español**.
- **Ningún texto visible en los componentes de la web pública:** va a
  `messages/es.json` (fuente) y `messages/en.json` y se usa por clave
  (`docs/20`). `npm run i18n:check` lo verifica. El panel se traduce por
  partes (DR4 de `docs/21`): menú lateral y login ya usan `admin.*`; toda
  pantalla nueva del panel nace con claves `admin.*`.
- Componentes `PascalCase.tsx`; módulos `kebab-case.ts`; rutas `kebab-case`.
- Componentes de máximo 300 líneas; sin `any`; sin números mágicos; sin
  duplicar reglas de negocio.
- Las RPC devuelven `{ok:false, error, message}`; el cliente revisa `error`
  **y** `result.ok`, y muestra el `message` del servidor sin reescribirlo.
- Commits: Conventional Commits en español, cuerpo con el porqué, trailer
  `Co-Authored-By` cuando intervino IA. Documentación afectada en el mismo
  commit.

## Graphify (consulta de arquitectura)

- Hay un grafo local del código en `graphify-out/`; no se sube. La guía está
  en `docs/35-graphify.md`.
- Úsalo para orientarte antes de cambios que cruzan módulos:
  `graphify explain "X"`, `graphify affected "X"`, `graphify path "A" "B"` y
  `graphify query "…" --budget 1500`. No cargues `graph.json` entero.
- **El código fuente manda:** el grafo puede estar viejo y no une las
  `.rpc("x")` de TypeScript con la función SQL `x`.
- Rehazlo solo tras cambios de estructura, con
  `graphify extract . --code-only --max-workers 2` y
  `graphify cluster-only . --no-label` (local, sin IA).
- **Nunca** `graphify install`, `claude install`, `hook install`,
  `--postgres` ni `extract` sin `--code-only`: meten hooks, escriben fuera
  del repo, tocan la base o mandan archivos a una IA.

## Flujo de trabajo esperado

1. Entender → proponer → **esperar aprobación** para cambios grandes o que
   toquen producción.
2. Implementar con la migración/documentación/prueba correspondiente.
3. Verificar (`tsc`, pruebas, y contra un entorno de pruebas cuando aplique).
4. Actualizar `docs/10` y, si cambió una regla, `docs/00`.
5. Commit y push solo cuando el autor lo pida o ya lo haya autorizado para
   ese trabajo.
