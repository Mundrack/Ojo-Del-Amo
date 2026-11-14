# ci:local · 2026-10-20 14:39 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 27 min 18 s
- **Veredicto:** Todo en verde (11 pasos).
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-traducir.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 13,4 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 4,1 s |  |
| Admin y cliente de prueba | ✓ | 0,6 s |  |
| Límites de intentos en cero (rate_limits) | ✓ | 0,2 s |  |
| Privilegios contra la lista blanca | ✓ | 0,3 s |  |
| Jobs de conservación como postgres | ✓ | 0,5 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 1 min 58 s | 18/18 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,5 s |  |
| Suite del esquema (verify:schema) | ✓ | 1 min 15 s | 2085/2085 verificaciones correctas |
| Build contra el Supabase local | ✓ | 1 min 43 s |  |
| Pruebas e2e (Playwright) | ✓ | 22 min 0 s | 199 bien, 0 fallidas, 3 inestables, 0 saltadas |
