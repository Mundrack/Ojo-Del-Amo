# 40 · Cómo gastar menos tokens trabajando con Claude Code

Guía escrita el 15-oct-2026, cuando el plan del dueño se quedó sin tokens hasta el martes 20-oct. Dice **en qué se van los tokens en este proyecto**, qué conviene hacer distinto y qué herramientas sirven. Las cifras salen de las sesiones reales del 15-oct.

## 1. En qué se fueron los tokens el 15-oct

- **Los agentes.** La tarde del 15-oct corrieron 13 agentes. Cada uno gastó entre **260.000 y 830.000 tokens**:
  - las revisiones, entre 260.000 y 400.000;
  - las correcciones, entre 340.000 y 440.000;
  - las piezas del SRI, entre 690.000 y 830.000.

  En total fueron unos 6 a 7 millones en una tarde.
- **Cada agente vuelve a leer lo mismo.** Todos leen `CLAUDE.md`, `docs/00`, `docs/03`, partes de `docs/10` y de `docs/02`, y buscan en las migraciones. Si tres agentes trabajan en paralelo, eso se paga tres veces.
- **Archivos gigantes.** Son los que más pesan cuando se abren:

| Archivo | Tamaño | Tokens aproximados si se lee entero |
| --- | --- | --- |
| `scripts/verificar-esquema.mjs` | 453 KB, 11.915 líneas | ~130.000 |
| `docs/21-hoja-de-ruta.md` | 339 KB, 3.169 líneas | ~95.000 |
| `docs/02-base-de-datos.md` | 240 KB, 3.748 líneas | ~65.000 |
| `docs/10-estado-y-pendientes.md` | 217 KB, 3.160 líneas | ~60.000 |
| `supabase/migrations/` (75 archivos) | 3,3 MB | ~900.000 (nadie lo lee entero, pero buscar «el cuerpo vigente» de una función obliga a abrir varias migraciones) |

- **El ciclo de tres agentes por pieza.** Cada pieza pasa por tres agentes: uno la programa, otro hace la revisión adversaria y un tercero la corrige. Encuentra fallas reales (el 15-oct, 59 hallazgos en 4 revisiones, y ninguno resultó falso), pero triplica el costo.

## 2. Qué cambiar (ordenado por ahorro)

### En el repositorio (lo hago yo el martes; ahorran en cada sesión futura)

1. ✅ **Hecho el 20-oct: `npm run sql:vigente -- <función>`.** Imprime solo la definición vigente de cada firma, con la migración y la línea de donde sale, y los permisos y el comentario que la siguen alcanzando (sin las repeticiones de cada versión). `--historial` lista sus versiones y borrados sin el cuerpo; `--lista`, todas las funciones vigentes (622 firmas al 20-oct). Antes, cada agente buscaba en 3,3 MB de migraciones; `create_order` sola tiene 14 versiones. Lee solo el repositorio, sin base, y se prueba en `tests/unit/sql-vigente.test.ts`.
2. **Partir `docs/10` en dos.** **Hecho el 20-oct (noche) para `docs/10`:** 186 líneas de estado actual y el resto en `docs/historial/10-estado-hasta-2026-10-20.md`; `docs/21` sigue pendiente. Quedaría un «estado actual» corto, de menos de 300 líneas, con lo que está en curso y lo que falta. Lo terminado se mudaría a `docs/historial/`. Hoy cada sesión arranca leyendo 60.000 tokens de historia. Lo mismo con `docs/21`: los bloques terminados se archivan. **Se hace después de publicar las cinco ramas en curso** (2.2, 2.1, 2.4, P1 y P2): cada una cambia `docs/10`, y partirlo antes las haría chocar a todas.
3. **Partir `scripts/verificar-esquema.mjs` por secciones**, un archivo por sección (§5, §8o, §8z…). Así un agente abre solo la sección que toca, no 12.000 líneas.
4. **`docs/02` por áreas** (pedidos, facturación, caja, RRHH…), con un índice.

### En la forma de trabajar (lo decides tú)

1. **Menos agentes en paralelo cuando hay pocos tokens.** En paralelo se termina antes, pero cada agente paga su propia lectura del proyecto. Con tokens justos, una pieza detrás de otra cuesta menos.
2. **Revisión adversaria solo donde pesa.** Para lo que toca dinero, permisos o SQL (SRI, cobros, cancelaciones), sí. Para lo visual (pestañas, celular), basta con que el agente que programa se revise a sí mismo y con las pruebas.
3. **Usar modelos más baratos para tareas simples.** Claude Code deja elegir el modelo de cada agente:
   - **Opus** para programar lo difícil;
   - **Sonnet** para revisar, escribir documentación, textos e i18n y pruebas e2e;
   - **Haiku** o el agente «Explore» para buscar en el código.

   En los planes de suscripción, Opus consume el límite mucho más rápido que Sonnet.
4. **Menos esfuerzo de razonamiento en lo rutinario.** El nivel de esfuerzo se puede bajar con `/model` o en la configuración. No uses `/fast` cuando quieras ahorrar.
5. **Pedidos juntos y respuestas cortas.** Un mensaje con todo lo que quieres gasta menos que cinco mensajes sueltos. Si no necesitas el detalle, pide: «responde en 3 líneas».
6. **Limpiar la conversación.** Usa `/compact` al cambiar de bloque y `/clear` antes de un tema que no tiene nada que ver. Una conversación larga se vuelve a leer en cada respuesta.
7. **No pedir informes repetidos.** La bitácora (`docs/dueno/bitacora.md`) ya guarda el estado. Para saber cómo vamos basta con «¿cómo vamos? en corto».

## 3. Herramientas

| Herramienta | Para qué | Cómo | Riesgo |
| --- | --- | --- | --- |
| **Comandos de Claude Code** | `/context` muestra qué llena la conversación. `/usage` (o `/cost`, según la versión) muestra lo gastado y el límite del plan. `/compact` y `/clear` limpian. | Ya vienen incluidos | Ninguno |
| **ccusage** | Lee los registros locales de Claude Code y muestra cuántos tokens se gastan por día, por sesión y por bloque de 5 horas | `npx ccusage@latest daily` o `npx ccusage@latest blocks --live` en una terminal; no hace falta instalarla | Bajo: solo lee archivos de tu PC. Revisa el paquete antes de usarlo, como con toda herramienta de terceros |
| **Graphify** (ya instalado) | Responder «¿qué toca esto?» sin abrir archivos | `graphify query "…" --budget 1500`, `graphify affected "X"` (`docs/35`) | Ya está acotado en `CLAUDE.md`: nunca `install`, `--postgres` ni `extract` sin `--code-only` |
| **Serena** (servidor MCP, opcional) | Navegar el código por símbolos (dónde se define, quién lo usa) sin leer archivos enteros | Se instala con `uv` y `claude mcp add`; probar una semana y quitarla si no ayuda | Medio: corre servidores de lenguaje en tu PC; revisar su configuración antes. No ve la base de datos ni SQL suelto |
| **Línea de estado** | Ver siempre cuánto contexto lleva la conversación | Se configura en Claude Code (`/statusline`) | Ninguno |

**No instalar:** herramientas que suben el repositorio entero a otra IA o a un servicio externo. Tampoco las que «empacan» el repositorio en un solo archivo: hacen lo contrario de ahorrar.

## 4. Al volver (martes 20-oct)

1. Leer `docs/10` § «Pausa del 15-oct».
2. Hacer las mejoras 1 y 2 del repositorio (sección 2) antes de seguir con el bloque 3. Es una sesión corta que ahorra en todas las siguientes. (20-oct: la 1 quedó hecha; la 2 va después de publicar las cinco ramas.)
3. Publicar en orden 2.2 → 2.1 → 2.4 y luego el SRI, con una sola corrida de `ci:local` por rama.
