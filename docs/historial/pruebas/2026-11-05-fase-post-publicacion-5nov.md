# ci:local · 2026-11-05 14:28 (Quito) · fase/post-publicacion-5nov

- **Commit:** `54e0f8b8` (rama `fase/post-publicacion-5nov`)
- **Opciones:** `--guardar` `--seguir`
- **Duración:** 52 min 28 s
- **Veredicto:** Fallaron 2 pasos: el detalle está arriba.

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas (como la CI) | ✓ | 16,8 s |  |
| Tipos de la base al día (lib/database.types.ts) | ✓ | 5,3 s |  |
| Admin y cliente de prueba | ✓ | 0,9 s |  |
| Límites de intentos en cero, la pila marcada como local y la cuenta de prueba para transferir | ✓ | 0,8 s |  |
| Privilegios contra la lista blanca | ✓ | 1,1 s |  |
| Jobs de conservación como postgres | ✓ | 0,9 s |  |
| Pruebas SQL como postgres (scripts/sql/suite.json) | ✓ | 1 min 48 s | 118/118 pruebas SQL |
| Dos sesiones a la vez: el candado de la IA y los bloqueos de reservas y stock | ✓ | 2,5 s |  |
| Suite del esquema (verify:schema) | ✗ | 2 min 46 s | 2920/2932 verificaciones correctas |
| Carga: create_order de a uno y 100 pedidos de la web a la vez | ✓ | 1,6 s | A la vez (50 × 2): 100/100 pedidos en 0.7 s · p50 229 ms · p95 562 ms · p99 621 ms · sin errores |
| Build contra el Supabase local | ✓ | 32,3 s |  |
| Pruebas e2e (Playwright) | ✗ | 46 min 49 s | 402 bien, 7 fallidas, 1 inestables, 1 saltadas |
