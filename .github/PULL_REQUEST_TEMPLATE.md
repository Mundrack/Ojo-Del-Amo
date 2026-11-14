## Qué cambia y por qué

<!-- Problema que resuelve, en dos líneas. Fila del plan (B…, H…, G…) y fallas que cierra (F-… de docs/41). -->

## Lista de verificación

### Siempre

- [ ] `npm run check` y `npm run build` pasan en local; la CI rápida (job `check`) está en verde. Si trae una migración o cambia SQL, policies o Edge Functions, también la pesada: la etiqueta `ci-completa` en verde o `npm run ci:local -- --guardar` en verde, con el enlace a su resumen en `docs/historial/pruebas/` (`docs/08`, regla B10).
- [ ] Las e2e corrieron con `pruebas@local.test`, nunca con la cuenta del dueño.
- [ ] Sin `any`, sin secretos, sin datos personales reales, sin mensajes técnicos al usuario (docs/00 §12).
- [ ] Textos nuevos en `messages/es.json` y `en.json`, nunca en el componente (`npm run i18n:check`); los traducidos por máquina pasan `npm run i18n:revisar`.
- [ ] Ningún archivo de `app/`, `components/` o `lib/` pasa de 300 líneas.
- [ ] Toda llamada nueva a Supabase vive en `lib/services/*`; entradas externas por `lib/validation.ts` (S11).
- [ ] Overlays sobre `components/ui/Dialog`; colores por token `--ojo-*` (F1, F2).

### Si toca la base

- [ ] Migración nueva, idempotente y no destructiva; `docs/02` y `supabase/README.md` en este commit; tipos regenerados (`npm run types:gen`).
- [ ] Toda función tocada parte de `npm run sql:vigente -- <nombre>`.
- [ ] Toda tabla nueva con RLS y una policy por comando.
- [ ] Toda función `SECURITY DEFINER` con la plantilla de docs/27 §2.12 (search_path, validar antes de castear, `revoke … from public, anon, authenticated`, grant explícito) y en `scripts/funciones-publicas.json`.
- [ ] Una prueba por invariante en `verify:schema` o en `scripts/sql/` (en `suite.json`), también con personal de permisos acotados (`pg_temp.mk_staff`).
- [ ] Orden seguro: `ci:local` en verde → revisión del dueño en local → permiso → respaldo → migraciones una por una → funciones → fusionar → humo de solo lectura.

### Si toca datos personales

- [ ] Fila en la tabla de conservación de `docs/02` (finalidad, base legal, plazo, función que limpia) y prueba por columna (D10).
- [ ] `PRIVACY_VERSION` subida y revisión LOPDP si cambia el texto o la finalidad.

### Seguridad (docs/27 §4)

- [ ] Repasados los 30 puntos; los «n/a» tienen su porqué aquí: <!-- … -->

### Documentación

- [ ] `docs/10` refleja el nuevo estado; `docs/09` si hubo decisión; `docs/00` si cambió una regla; `CHANGELOG.md`.
- [ ] Fila de `docs/23` con la prueba citada; las fallas encontradas, en `docs/41`.
- [ ] Commit en español (Conventional Commits) con el porqué y `Co-Authored-By` si intervino IA.
