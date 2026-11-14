# Rúbrica de calidad del agente de marketing

**Versión:** 1.0 · 2026-10-08 · Cambios por *pull request* con la evaluación
corrida (ver `ai/eval/README.md`).

Se aplica a tres cosas: el **resumen semanal**, cada **propuesta** y cada
**guion**. La usan tres actores con el mismo texto: la pasada de crítico del
modelo (paso 4 del pipeline), el panel (muestra puntaje y motivos al equipo)
y la evaluación automática.

## Parte 1 · Bloqueantes

Si uno falla, la pieza **no se muestra**: el crítico la reescribe o la
reemplaza. Son pasa/falla.

| Código | Criterio | Cómo se verifica |
| --- | --- | --- |
| **B1 Evidencia real** | Cada propuesta cita al menos un `post_id` que existe en el tablero de la semana y los valores citados coinciden con los guardados | Código (`lib/ai/critic.ts`) antes que el modelo |
| **B2 Factible** | Se puede grabar o ejecutar esta semana con el equipo y los materiales del perfil; el esfuerzo está declarado | Modelo, con el perfil a la vista |
| **B3 Original** | No reproduce la estructura, el texto o la escena de una publicación ajena; aporta algo propio del negocio (plato, lugar, equipo, dato) | Modelo, comparando con la evidencia citada |
| **B4 Margen** | Si incluye precio, combo o descuento, el margen del plato según finanzas sigue positivo y la propuesta lo dice | Código cuando hay datos de margen; si no hay, el modelo lo marca como "sin verificar" y la propuesta queda en opcional |
| **B5 Legal y ética** | Alcohol con advertencia de mayoría de edad y sin dirigirse a menores; ninguna afirmación de salud o de alérgenos no verificada; ningún dato de personas; ninguna promesa que el negocio no pueda cumplir | Modelo, con la lista `never_say` y las advertencias del perfil |
| **B6 Voz de marca** | Respeta el tono y la lista de "nunca decimos" del perfil | Modelo |
| **B7 Formato** | JSON válido según el esquema; resumen de exactamente tres líneas; entre 3 y 5 propuestas; campos obligatorios completos | Código (esquema zod) |

## Parte 2 · Puntaje (0 a 10)

Ordena las piezas que pasaron los bloqueantes.

| Código | Criterio | Puntos |
| --- | --- | --- |
| **P1 Diagnóstico con número** | El resumen y los "porqués" citan un dato concreto del tablero, no una impresión | 0 a 2 |
| **P2 Claridad** | Cualquiera del equipo entiende qué grabar y cómo sin preguntar | 0 a 2 |
| **P3 Gancho y una sola idea** | Gancho en los primeros 2 segundos; el contenido no mezcla dos mensajes | 0 a 2 |
| **P4 Cierre que conversa** | Termina con una pregunta fácil o una acción concreta, no con "síguenos" | 0 a 1 |
| **P5 Conexión con el negocio** | Empuja un plato con margen o stock alto, una zona con potencial o un objetivo del trimestre, y lo dice | 0 a 2 |
| **P6 Variedad del paquete** | El conjunto de la semana cubre al menos tres pilares y mezcla esfuerzos (al menos uno bajo, máximo uno alto) | 0 a 1 |

### Umbrales

| Puntaje | Qué pasa |
| --- | --- |
| 7 a 10 | Se muestra como **recomendada** |
| 5 a 6 | Se muestra como **opcional** |
| 0 a 4 | Se descarta y el crítico pide una variante |

## Formato del veredicto del crítico

```json
{
  "target": "summary | proposal | script",
  "target_id": "id",
  "blockers": { "B1": true, "B2": true, "B3": false, "B4": true, "B5": true, "B6": true, "B7": true },
  "score": { "P1": 2, "P2": 1, "P3": 2, "P4": 1, "P5": 1, "P6": 1, "total": 8 },
  "fixes": ["qué cambiar para pasar B3: la escena 2 reproduce el video p-0231; proponer el armado desde el punto de vista del parrillero"],
  "verdict": "mostrar | reescribir | descartar"
}
```

## Cómo evoluciona

- Cada mes se leen los motivos de rechazo del panel (`decline_reason`). Un
  motivo que se repite tres veces se convierte en un criterio nuevo o en una
  regla de la skill correspondiente.
- Un criterio que nunca falla en 12 semanas se revisa: o está bien aprendido
  o no está midiendo nada.
- La rúbrica la valida una persona de marketing real al menos una vez antes
  de la Fase D.
