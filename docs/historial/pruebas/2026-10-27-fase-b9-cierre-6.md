# ci:local · 2026-10-27 21:50 (Quito) · fase/b9-cierre

- **Commit:** `ed2f511` (rama `fase/b9-cierre`)
- **Opciones:** `--guardar` `--seguir`
- **Duración:** 35 min 32 s
- **Veredicto:** Falló 1 paso: el detalle está arriba.

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,3 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 2,9 s |  |
| Admin y cliente de prueba | ✓ | 0,6 s |  |
| Límites de intentos en cero y la pila marcada como local | ✓ | 0,4 s |  |
| Privilegios contra la lista blanca | ✓ | 0,5 s |  |
| Jobs de conservación como postgres | ✓ | 0,5 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 48,9 s | 88/88 pruebas SQL |
| Dos sesiones a la vez: el candado de la IA y los bloqueos de reservas y stock | ✓ | 1,6 s |  |
| Suite del esquema (verify:schema) | ✓ | 1 min 6 s | 2731/2731 verificaciones correctas |
| Carga: create_order de a uno y 100 pedidos de la web a la vez | ✓ | 1,4 s | A la vez (50 × 2): 100/100 pedidos en 0.7 s · p50 197 ms · p95 556 ms · p99 635 ms · sin errores |
| Build contra el Supabase local | ✓ | 26,2 s |  |
| Pruebas e2e (Playwright) | ✗ | 33 min 3 s | 362 bien, 5 fallidas, 3 inestables, 1 saltadas |
