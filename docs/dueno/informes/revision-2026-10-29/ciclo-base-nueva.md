# Ciclo de base nueva nº 1 (E2 del plan maestro, 29-oct)

El ciclo que fija `docs/08` para no correr nunca la suite completa sobre la
base sembrada del dueño (F-106): respaldo → base nueva → `ci:local` →
restaurar. Horas de Quito.

## Paso a paso

| Hora | Paso | Resultado |
| --- | --- | --- |
| 01:36 | Rama `integracion/2026-10-29` (`65433ef`), tags y bundle (`ramas.md`) | Hecho |
| 01:37 | Parar la app local (`localhost:3000`) y el `functions serve` del SRI de pruebas; levantar las funciones con `functions-npm-proxy.env` (las que usa `ci:local`) | Puerto 3000 libre; funciones en 200 |
| 01:39 | Respaldo A de la base del dueño | 158 tablas, 58 963 filas, 189 migraciones; `--ensayo` correcto |
| 01:39 | `supabase migration up --local`: aplica la séptima (`20261028021000`, F-247) y la registra | 190 migraciones; `append_order_items` existe |
| 01:39 | Respaldo B | 158 tablas, 58 963 filas, 190 migraciones; `--ensayo` correcto. **Cayó en la carpeta de A** (mismo minuto): falla F-251 |
| 01:40 | Respaldo B' (`2026-10-29-0140`), independiente | Igual que B; `--ensayo` correcto |
| 01:40–01:41 | `supabase db reset` | 38 s; 190 migraciones y la semilla; 0 cuentas |
| 01:42–02:15 | `npm run ci:local -- --guardar --seguir` | **11 de 12 pasos en verde** (32 min 59 s; tabla abajo) |
| 02:15 | Ensayo del arreglo de F-252 sobre la base nueva, en una transacción que se deshizo | Con la migración `20261029100000`, las 5 secciones de `verificar-platos-agotados.sql` en verde; sin ella, la §5 falla como se esperaba |
| 02:16 | Restaurar B' con `--probar` y después de verdad | Las 158 tablas con las mismas filas; host de Storage local; 20 cuentas; módulos como estaban (Facturación y Personalización); 190 migraciones; 20 tareas de pg_cron. Es la primera restauración completa con el script arreglado de F-233 |
| 02:17 | Ventana de funciones con el SRI de pruebas y la app local (`servir-build`, con el build del ciclo) | Funciones en 200 y app en 200 |
| 02:17 | Ensayo de F-252 sobre la base del dueño, que se deshizo | Las 5 secciones en verde; la base quedó igual |
| 02:20 | Respaldo `2026-10-29-0220` (190 migraciones, `--ensayo` correcto) y `supabase migration up --local`: aplica y registra `20261029100000` (F-252) en la base del dueño | 191 migraciones; `menu_portions_available` v2. Para el dueño no cambia nada: tiene Personalización encendida |

## La corrida (`docs/historial/pruebas/2026-10-29-integracion-2026-10-29.md`)

| Paso | Resultado | Tiempo | Detalle |
| --- | --- | --- | --- |
| Edge Functions servidas | ✓ | 0,1 s | Las de `functions-npm-proxy.env` |
| Tipos de la base al día | ✓ | 2,6 s | |
| Admin y cliente de prueba | ✓ | 0,5 s | |
| Límites en cero y pila local | ✓ | 0,4 s | |
| Privilegios contra la lista blanca | ✓ | 0,4 s | |
| Jobs de conservación | ✓ | 0,4 s | |
| Pruebas SQL | ✗ | 47,0 s | 92 de 93: `verificar-platos-agotados.sql` §4 (F-252) |
| Dos sesiones a la vez | ✓ | 1,6 s | |
| Suite del esquema | ✓ | 1 min 35 s | 2 749 de 2 749 |
| Carga | ✓ | 1,6 s | 100 de 100 pedidos a la vez; p95 622 ms; sin errores |
| Build contra el Supabase local | ✓ | 43,4 s | |
| e2e (Playwright) | ✓ | 29 min 47 s | 371 bien, 0 fallidas, 0 inestables, 1 saltada; incluye la nueva de «Agregar platos» (`cobro.spec.ts`) y los topes de JavaScript de `rendimiento.spec.ts` (la prueba solo afirma que caben: no imprime los kB) |

**Lo que se probó por primera vez sobre una base nueva:** las cinco suites
nuevas de la rama (`platos-agotados`, `registro-con-perfil`,
`semilla-r37-fuera`, `datos-por-cedula`, `agregar-platos-ticket`) y la e2e de
«Agregar platos». Cuatro pasaron; la de platos agotados destapó F-252.

## Lo que queda para el ciclo nº 2 (E11, 30-oct de madrugada)

- La suite completa con `20261029100000` (F-252) y todo lo que entre hoy.
- F-250: el UPDATE de la suite con la llave `ojo.stock_move` ya pasó en esta
  corrida (la §4 llegó más allá de ese punto); la suite entera en verde sobre
  base nueva se confirma en E11.
