# ci:local · 2026-10-15 18:22 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 17 min 30 s
- **Veredicto:** Fallaron 2 pasos: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-pestanas-2.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,0 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 2,8 s |  |
| Admin y cliente de prueba | ✓ | 0,3 s |  |
| Límites de intentos en cero (rate_limits) | ✓ | 0,1 s |  |
| Privilegios contra la lista blanca | ✓ | 0,2 s |  |
| Jobs de conservación como postgres | ✓ | 0,4 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✗ | 1 min 5 s | 16/17 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,4 s |  |
| Suite del esquema (verify:schema) | ✗ | 52,4 s | 2076/2079 verificaciones correctas |
| Build contra el Supabase local | ✓ | 26,7 s |  |
| Pruebas e2e (Playwright) | ✓ | 15 min 1 s | 129 bien, 0 fallidas, 0 inestables, 0 saltadas |
