# Cómo se trabaja en este repositorio

El sistema de El Ojo del Amo lo mantiene una sola persona, con ayuda de
herramientas de IA declaradas (`AI-USAGE.md`). Estas reglas valen para
cualquiera que lo toque; el detalle está en `CLAUDE.md` y en `docs/00`.

## Antes de empezar

1. Lee `docs/README.md`, `docs/00-estandares-de-desarrollo.md` y
   `docs/10-estado-y-pendientes.md`. Si tocas precios, stock o estados de
   pedido, `docs/03` completo; si tocas la base, `docs/02` y `supabase/README.md`.
2. El plan vigente es `docs/dueno/planes/plan-maestro-2026-10-29.md` (el de
   cierre del 23-oct, `plan-cierre-2026-10-23.md`, queda como antecedente).
3. Todo se programa y se prueba contra el **Supabase local** (Docker,
   `docs/08`). Producción solo se toca con permiso del dueño, «a limpio» y en
   bloque.

## Ramas y commits

- Una rama por bloque (`fase/<bloque>`); a `main` llega solo la rama de
  integración de cada publicación, después de aplicar sus migraciones.
- En la revisión del 29-oct, cada lote va en ramas `lote<N>/<frente>`, cada una
  en su copia de trabajo (`git worktree`), que se fusionan en
  `lote<N>/integracion` y de ahí en la rama de integración
  (`integracion/2026-10-29`).
- En una copia de trabajo el gancho de Husky no corre (F-416): `core.hooksPath`
  es `.husky/_`, que solo existe en el repo principal. Antes de cada commit en
  una copia se corren a mano Prettier y ESLint de lo que se tocó,
  `npm run scan:secrets` y `npm run typecheck`, y `npm run check` completo
  antes de pedir la fusión.
- Commits en español, con Conventional Commits, un cuerpo que diga el porqué y
  `Co-Authored-By` cuando intervino IA. La documentación afectada va en el mismo
  commit.

## Lo que no se negocia

- La seguridad vive en Postgres: dinero, inventario, estados y permisos se
  deciden en la base, nunca en el navegador.
- Toda tabla nueva nace con RLS; toda función `SECURITY DEFINER` fija
  `search_path`, valida antes de castear y revoca lo que no hace falta.
- Esquema = migración nueva, idempotente y no destructiva.
- Ningún texto visible en los componentes: va a `messages/*.json`.
- Secretos jamás en el repositorio ni en un chat; datos personales reales
  tampoco.

## Antes de pedir que se fusione

- `npm run check` y el build en verde: `npm run build` o, en la laptop del
  dueño (donde `.env.local` apunta a producción),
  `npm run ci:local -- --solo build` (D80).
- Si toca SQL, policies o Edge Functions: `npm run ci:local -- --guardar` en
  verde, con su resumen en `docs/historial/pruebas/`.
- La plantilla del PR (`.github/PULL_REQUEST_TEMPLATE.md`) completa.
- Cada falla encontrada, en `docs/41`; las filas nunca se borran.
