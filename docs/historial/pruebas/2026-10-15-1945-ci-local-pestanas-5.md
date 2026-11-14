# ci:local · 2026-10-15 19:45 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 20 min 29 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-pestanas-5.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,1 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 3,8 s |  |
| Admin y cliente de prueba | ✓ | 0,5 s |  |
| Límites de intentos en cero (rate_limits) | ✓ | 0,1 s |  |
| Privilegios contra la lista blanca | ✓ | 0,3 s |  |
| Jobs de conservación como postgres | ✓ | 0,7 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 1 min 28 s | 17/17 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,5 s |  |
| Suite del esquema (verify:schema) | ✓ | 1 min 1 s | 2079/2079 verificaciones correctas |
| Build contra el Supabase local | ✓ | 59,6 s |  |
| Pruebas e2e (Playwright) | ✗ | 16 min 55 s | 127 bien, 1 fallidas, 1 inestables, 0 saltadas |
