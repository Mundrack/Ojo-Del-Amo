# ci:local · 2026-10-22 03:33 (Quito) · (no registrada)

- **Commit:** `no registrado` (rama `(no registrada)`)
- **Opciones:** ninguna
- **Duración:** 18 min 38 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.
- **Fuente:** reconstruido el 2026-10-23 de `herramientas-claude/ci-local-reservas-2.log` (fuera del repositorio); los registros de antes de `--guardar` no guardaban la rama, el commit ni las opciones

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,4 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 2,3 s |  |
| Admin y cliente de prueba | ✓ | 0,3 s |  |
| Límites de intentos en cero y la pila marcada como local | ✓ | 0,3 s |  |
| Privilegios contra la lista blanca | ✓ | 0,2 s |  |
| Jobs de conservación como postgres | ✓ | 0,3 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 19,9 s | 36/36 pruebas SQL corridas bien |
| Candado del tope de la IA con dos sesiones | ✓ | 0,3 s |  |
| Suite del esquema (verify:schema) | ✓ | 47,2 s | 2372/2372 verificaciones correctas |
| Build contra el Supabase local | ✓ | 35,4 s |  |
| Pruebas e2e (Playwright) | ✗ | 16 min 51 s | 230 bien, 1 fallidas, 0 inestables, 0 saltadas |
