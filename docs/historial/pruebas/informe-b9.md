# Informe de la iteración B9 · cierre técnico

**Fecha:** 25-oct-2026 (hora de Quito). **Rama:** `fase/b9-cierre`, en local y
sin publicar. **Commits:** 28 desde `2f056e5` hasta F-121 (`dad2336`), más los
de B9.5. **Migraciones:** 17 (`20261027010000` a `20261027200000`), aplicadas
en la base local. Forma del informe: `docs/43` §7.

## Objetivo

El bloque B9 del plan de cierre (`docs/dueno/planes/plan-cierre-2026-10-23.md`):
la deuda de seguridad (B9.1), la documentación al día (B9.2), la auditoría
final por partes (B9.3: la 1, de RLS; la 2, de dinero; F-126 de la 4 y F-121),
la evidencia que faltaba (B9.4) y los documentos (B9.5).

## Qué se probó

Los casos de prueba numerados de `docs/43` §9 que corren sin una base nueva,
y lo nuevo de la iteración: dos sesiones a la vez sobre las reservas y el
stock (CP-19), el catálogo sin TRUNCATE para la API (CP-24), la carga
(CP-27), la accesibilidad sin excepciones y el foco de las ventanas (CP-28 y
CP-29) y el pedido guiado y el celular también en WebKit (CP-09 y CP-29).

## Resultados por nivel (25-oct)

| Nivel | Resultado |
| --- | --- |
| Unitarias | En verde con `npm run check` (tipos, lint, formato, código muerto, secretos, idiomas y la cobertura sobre su umbral) |
| SQL | Las 56 suites de `scripts/sql/suite.json` en verde (`ci:local --solo sql`) |
| Dos sesiones | Las tres pruebas del paso `candado` en verde (B9.1) |
| Privilegios | La lista blanca es igual al catálogo y ninguna de las 153 tablas y vistas de `public` da TRUNCATE, REFERENCES, TRIGGER ni MAINTAIN a la API (F-121; antes de la migración, 152 diferencias) |
| e2e en Chromium | Por partes, sobre el build contra el Supabase local: accesibilidad (6), humo, CSP, teclado, celular y tableta, pedido guiado, login único, roles e idiomas (131 en una corrida), más inventario, compras, gastos y menú y configuración |
| e2e en WebKit | 107 de 108 con la pantalla de un iPhone 13; la que falta se salta a propósito (la PC con ratón) |
| Carga | Probada en pequeño: 2 pedidos de 52 ms, sin restos; la IP simulada llega al tope por IP |
| Lighthouse en local | Accesibilidad, buenas prácticas y SEO: 100 en la portada, la carta y el pedido; rendimiento 83, 84 y 72 (de la laptop) |

## Lo que no se pudo correr y por qué

- **`verify:schema`, la suite e2e completa y la carga de 100 pedidos:** no
  corren sobre la base sembrada del dueño (F-106: dejarían restos en sus
  datos). Van en la `ci:local` final sobre una base nueva (B3.3), con el
  respaldo antes y la restauración después, que espera que el dueño termine
  sus pruebas del SRI con su firma (Q-B3.3).
- **`personal.spec.ts`:** crea una cuenta de personal que se conserva; va en la
  misma corrida.
- **Lighthouse en producción:** pide el permiso del dueño (no se prueba contra
  producción sin él).

## Fallas de la iteración

23 filas nuevas en `docs/41` (F-125 a F-147): 2 altas, 7 medias y 14 bajas.
17 quedaron cerradas (sin publicar), 5 son decisiones con su lugar en el plan
(F-128, F-133, F-136, F-137 y F-140) y 1 es un riesgo aceptado (F-139). Las
pendientes de todo el registro, con su prioridad, están en «Pendientes, por
prioridad».

## Decisión de publicar

**Todavía no.** Lo de B9 queda en la rama, en local. La publicación espera la
`ci:local` final sobre una base nueva (B3.3), la revisión del dueño en local
y su permiso, como dice el plan («a limpio», en bloque).
