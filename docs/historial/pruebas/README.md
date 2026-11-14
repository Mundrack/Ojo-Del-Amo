# Registro de las corridas de `ci:local`

Cada archivo es el resumen de una corrida de `npm run ci:local` (la revisión
pesada contra el Supabase local, `docs/08`): la rama, el commit, las opciones,
cuánto tardó, el veredicto y, por paso, si pasó y su detalle (pruebas SQL,
verificaciones de `verify:schema`, e2e bien, fallidas, inestables y
saltadas). Es el registro de ejecución de cada iteración (ISO/IEC/IEEE
29119-3; la estrategia de pruebas está en `docs/43`).

- **Desde el 23-oct-2026** lo escribe la corrida misma:
  `npm run ci:local -- --guardar` deja `AAAA-MM-DD-<rama>.md` (con `-2`, `-3`…
  si ese día hubo otra), con la hora de Quito.
- **Las corridas del 15, 20 y 22-oct** se reconstruyeron el 23-oct de sus
  registros en `herramientas-claude/` (fuera del repositorio). Esos registros
  no guardaban la rama, el commit ni las opciones: dicen «no registrada».
- Las corridas que fallaron también quedan: muestran qué se encontró y cómo se
  arregló en la corrida siguiente (las fallas, en `docs/41`).
- Una falla que pasa al reintento no es «inestable» sin leer su contexto
  (F-28, `docs/41`).
