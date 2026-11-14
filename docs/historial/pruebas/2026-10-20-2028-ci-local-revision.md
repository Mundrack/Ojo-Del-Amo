# ci:local · 2026-10-20 20:28 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 18 min 44 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-revision.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 8,5 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 2,3 s |  |
| Admin y cliente de prueba | ✓ | 0,4 s |  |
| Límites de intentos en cero (rate_limits) | ✓ | 0,3 s |  |
| Privilegios contra la lista blanca | ✓ | 0,3 s |  |
| Jobs de conservación como postgres | ✓ | 0,5 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 1 min 23 s | 21/21 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,3 s |  |
| Suite del esquema (verify:schema) | ✗ | 40,0 s | 2201/2202 verificaciones correctas |
| Build contra el Supabase local | ✓ | 21,4 s |  |
| Pruebas e2e (Playwright) | ✓ | 16 min 7 s | 208 bien, 0 fallidas, 0 inestables, 0 saltadas |
