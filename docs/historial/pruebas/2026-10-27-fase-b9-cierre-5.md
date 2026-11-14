# ci:local · 2026-10-27 20:17 (Quito) · fase/b9-cierre

- **Commit:** `ed2f511` (rama `fase/b9-cierre`)
- **Opciones:** `--guardar` `--seguir`
- **Duración:** 1 min 46 s
- **Veredicto:** Fallaron 2 pasos: el detalle está arriba.

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 0,2 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 2,4 s |  |
| Admin y cliente de prueba | ✓ | 0,5 s |  |
| Límites de intentos en cero y la pila marcada como local | ✓ | 0,3 s |  |
| Privilegios contra la lista blanca | ✓ | 0,4 s |  |
| Jobs de conservación como postgres | ✓ | 0,5 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 40,6 s | 88/88 pruebas SQL |
| Dos sesiones a la vez: el candado de la IA y los bloqueos de reservas y stock | ✓ | 1,3 s |  |
| Suite del esquema (verify:schema) | ✓ | 58,5 s | 2731/2731 verificaciones correctas |
| Carga: create_order de a uno y 100 pedidos de la web a la vez | ✓ | 1,4 s | A la vez (50 × 2): 100/100 pedidos en 0.7 s · p50 188 ms · p95 545 ms · p99 603 ms · sin errores |
| Build contra el Supabase local | ✗ | 0,0 s |  |
| Pruebas e2e (Playwright) | ✗ | 0,0 s |  |
