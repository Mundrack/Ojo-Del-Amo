# ci:local · 2026-10-22 02:46 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 19 min 23 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-reservas.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,6 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 3,1 s |  |
| Admin y cliente de prueba | ✓ | 0,4 s |  |
| Límites de intentos en cero y la pila marcada como local | ✓ | 0,4 s |  |
| Privilegios contra la lista blanca | ✓ | 0,2 s |  |
| Jobs de conservación como postgres | ✓ | 0,4 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 24,2 s | 36/36 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,4 s |  |
| Suite del esquema (verify:schema) | ✓ | 38,2 s | 2369/2369 verificaciones correctas |
| Build contra el Supabase local | ✓ | 38,9 s |  |
| Pruebas e2e (Playwright) | ✗ | 17 min 36 s | 227 bien, 2 fallidas, 0 inestables, 0 saltadas |
