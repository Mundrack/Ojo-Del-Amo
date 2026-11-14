# ci:local · 2026-10-15 19:19 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 21 min 25 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-pestanas-4.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,1 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 5,1 s |  |
| Admin y cliente de prueba | ✓ | 0,8 s |  |
| Límites de intentos en cero (rate_limits) | ✓ | 0,2 s |  |
| Privilegios contra la lista blanca | ✓ | 0,3 s |  |
| Jobs de conservación como postgres | ✓ | 0,8 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 1 min 38 s | 17/17 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,6 s |  |
| Suite del esquema (verify:schema) | ✗ | 55,2 s | 2078/2079 verificaciones correctas |
| Build contra el Supabase local | ✓ | 59,3 s |  |
| Pruebas e2e (Playwright) | ✓ | 17 min 44 s | 129 bien, 0 fallidas, 0 inestables, 0 saltadas |
