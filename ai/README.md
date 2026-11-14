# `ai/` · Conocimiento del agente de marketing y compras

Esta carpeta es el "manual del experto" que convierte a un modelo de lenguaje
genérico en el estratega de contenido y asesor de compras de cada negocio.
No contiene código ejecutable: contiene **instrucciones, criterios y
ejemplos** versionados. El código que los usa vive en `lib/ai/` (Fase C del
módulo, ver `docs/16`).

## Qué hay aquí

| Ruta | Qué es | Quién lo usa |
| --- | --- | --- |
| `skills/content-strategist/SKILL.md` | El estratega: lee el tablero semanal y propone contenidos con evidencia | Paso 4 del pipeline (Opus 5.5) |
| `skills/competitor-analysis/SKILL.md` | Cómo clasificar publicaciones y leer patrones de la competencia | Paso 3 (Haiku 5.5) y paso 4 |
| `skills/short-video-scripts/SKILL.md` | Guiones de video corto: gancho, retención, cierre, por plataforma | Paso 6 (Opus 5.5) |
| `skills/purchase-advisor/SKILL.md` | Cómo redactar el porqué de una compra sin tocar los números | Paso 5 (Haiku 5.5) |
| `rubric.md` | Rúbrica de calidad: bloqueantes y puntaje | El crítico (paso 4), el panel y la evaluación |
| `business-profile.md` | La nota «perfil de marca vacío»: lo que recibe el modelo mientras el dueño no llene el perfil en Configuración → Marketing (F-344) | Todos los pasos, solo con el perfil vacío |
| `examples.md` | Propuestas y resúmenes buenos y malos, con el porqué | Se incluyen en el prompt del estratega |
| `eval/README.md` | Formato del conjunto de evaluación y cómo se mide un cambio | Fase C en adelante |

## Cómo se usan en el sistema

1. `lib/ai/skills.ts` lee cada `SKILL.md`, quita el frontmatter y lo coloca en
   la **parte fija** del prompt del sistema, junto con `rubric.md` y
   `examples.md`. Esa parte fija se cachea en la API para pagar menos.
2. Después va la **parte variable**: el perfil de marca (la tabla
   `marketing_profile`, que el dueño llena en Configuración → Marketing; si
   está vacía, la nota de `business-profile.md`) y los datos de la semana.
3. El modelo responde en JSON con el esquema definido en `lib/ai/schemas.ts`.
   Lo que no cumple el esquema o la rúbrica no llega al panel.

## Cómo se cambia una skill

1. Editar el `SKILL.md` en una rama.
2. Correr la evaluación (`npm run ai:eval`, disponible desde la Fase C) contra
   las semanas guardadas en `eval/`.
3. Abrir un *pull request* con el resultado: si el puntaje de rúbrica o la
   aceptación esperada bajan, no entra.
4. Una vez al mes, el equipo revisa los motivos de rechazo del panel y
   convierte los repetidos en reglas nuevas de la skill.

## Reglas

- Las skills se escriben en **español** porque las lee el equipo de
  marketing; los identificadores (`name`, carpetas, campos JSON) van en
  **inglés**.
- Formato de cada skill: carpeta con `SKILL.md`, frontmatter YAML con `name`
  y `description`, luego las instrucciones (especificación de Agent Skills de
  Anthropic).
- Ningún dato personal de terceros en esta carpeta ni en `eval/`.
- Nada aquí decide cantidades, precios ni publica: la IA propone, el sistema
  ejecuta, el equipo decide.

## Inspiración y atribución

El formato sigue `anthropics/skills` (Apache 2.0). El conocimiento de
marketing se redactó para este proyecto tomando ideas de repositorios MIT
revisados el 2026-10-08: `bradautomates/head-of-content` (fórmulas de
engagement y detección de outliers), `vyralcontent/content-skills`
(estructura de ganchos y retención en video corto),
`manojbajaj95/claude-gtm-plugin` (perfil de marca como contexto) y
`kostja94/marketing-skills`. No se copió texto de ellos; se reescribió
para restaurantes y para el contexto de Quito.
