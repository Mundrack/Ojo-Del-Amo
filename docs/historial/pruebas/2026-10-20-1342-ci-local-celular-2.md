# ci:local · 2026-10-20 13:42 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 19 min 3 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-celular-2.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 10,3 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 3,2 s |  |
| Admin y cliente de prueba | ✓ | 0,4 s |  |
| Límites de intentos en cero (rate_limits) | ✓ | 0,1 s |  |
| Privilegios contra la lista blanca | ✓ | 0,2 s |  |
| Jobs de conservación como postgres | ✓ | 0,4 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 1 min 19 s | 17/17 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,4 s |  |
| Suite del esquema (verify:schema) | ✓ | 45,5 s | 2080/2080 verificaciones correctas |
| Build contra el Supabase local | ✓ | 45,0 s |  |
| Pruebas e2e (Playwright) | ✗ | 15 min 57 s | 199 bien, 2 fallidas, 0 inestables, 0 saltadas |
