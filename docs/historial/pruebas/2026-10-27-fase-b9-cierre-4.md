# ci:local · 2026-10-27 18:27 (Quito) · fase/b9-cierre

- **Commit:** `ec5f8e8` (rama `fase/b9-cierre`)
- **Opciones:** `--guardar` `--seguir`
- **Duración:** 40 min 40 s
- **Veredicto:** Fallaron 3 pasos: el detalle está arriba.

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 11,5 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 2,4 s |  |
| Admin y cliente de prueba | ✓ | 0,5 s |  |
| Límites de intentos en cero y la pila marcada como local | ✓ | 0,3 s |  |
| Privilegios contra la lista blanca | ✓ | 0,4 s |  |
| Jobs de conservación como postgres | ✓ | 0,4 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✗ | 48,0 s | 81/88 pruebas SQL |
| Dos sesiones a la vez: el candado de la IA y los bloqueos de reservas y stock | ✓ | 1,6 s |  |
| Suite del esquema (verify:schema) | ✗ | 1 min 44 s | 2695/2731 verificaciones correctas |
| Carga: create_order de a uno y 100 pedidos de la web a la vez | ✓ | 1,2 s | A la vez (50 × 2): 100/100 pedidos en 0.6 s · p50 190 ms · p95 433 ms · p99 461 ms · sin errores |
| Build contra el Supabase local | ✓ | 20,7 s |  |
| Pruebas e2e (Playwright) | ✗ | 37 min 28 s | 357 bien, 8 fallidas, 2 inestables, 1 saltadas |
