# Las ramas en una sola (E1 del plan maestro, 29-oct 01:35–01:45)

Pedido: «subir todas las ramas en una sola primeramente en local». Nada de push
ni de producción.

## Qué había

- `origin/main` = `f78f0cd` (PR #130). `main` local estaba en `4f1f2ca`, 173
  commits atrás y **ancestro** de `origin/main` (`git merge-base --is-ancestor`).
- Ramas locales con commits que no están en `origin/main`
  (`git branch --no-merged origin/main`): `fase/cierre-post-sri` (10 commits,
  el trabajo nuevo) y cinco del 15-oct.
- Las otras ~120 ramas locales ya están dentro de `origin/main`.

## Las cinco del 15-oct no se fusionan

Cada commit suyo tiene su gemelo publicado, con el mismo asunto, en
`origin/main`. Son las versiones de antes del rebase: `git cherry` las marca
distintas porque cambió el contexto, por ejemplo el número de la migración
(`20261015070000_automatizaciones.sql` frente a la publicada
`20261015100000_automatizaciones.sql`). Fusionarlas duplicaría migraciones.

| Rama vieja | Commit | Publicado como |
| --- | --- | --- |
| `fase/automatizaciones` | `79db831` | `c3e4538` |
|  | `bd1e574` | `8721b47` |
|  | `b99d3fe` | `60b3aec` |
| `fase/ci-barata` | `b075f1c` | `b66f7ab` |
| `fase/ci-barata-2` | `f80a82c`, `cbe1e6f` | `b66f7ab`, `077b6da` |
| `fase/pagos-y-reservas` | `95777a7` | `12e11a9` |
| `fase/pagos-y-reservas-2` | `4a9bf02`, `c3eef9c`, `b87401b`, `87e8ea6` (+ los dos de CI) | `12e11a9`, `65acc45`, `01f5044`, `d481f18` |

Las cuatro `worktree-agent-*` apuntan a `eb2490a` (PR #90), que ya está en
`origin/main`.

## Qué se hizo

1. **Respaldo de referencias:** 11 tags locales `respaldo/2026-10-29/<rama>`
   (las cinco viejas, las cuatro `worktree-agent-*`, `fase/cierre-post-sri` y
   `main-local` = `4f1f2ca`).
2. **Copia del repositorio fuera de él:**
   `herramientas-claude/respaldos-git/2026-10-29.bundle` (`git bundle --all`,
   20,9 MB, `git bundle verify` correcto).
3. **`main` al día:** `git branch -f main origin/main` (avance rápido; sin push).
   Se deshace con `git branch -f main respaldo/2026-10-29/main-local`.
4. **La rama única:** `integracion/2026-10-29`, creada desde
   `fase/cierre-post-sri` (`542d7e1`): `origin/main` + 10 commits, sin
   conflictos porque su base es `origin/main`. Todo lo de este encargo entra
   aquí.

## Lo que espera a Mateo

- Borrar las cinco ramas viejas y las cuatro `worktree-agent-*` locales (los
  tags las conservan). Las remotas no se tocan: borrarlas es un push.
