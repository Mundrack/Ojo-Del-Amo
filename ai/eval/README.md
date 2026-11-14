# Conjunto de evaluación del agente

Es a las skills lo que las pruebas automáticas son al código: ningún cambio
entra sin medirlo. Desde la Fase C (H22) hay tres casos **sintéticos**
(`cases/2026-w38` a `2026-w40`) para probar el harness; se reemplazan por
semanas reales anonimizadas cuando el dueño cargue la competencia.
`npm run ai:eval -- --simulado` corre todo sin red ni costo. Se usa en cada *pull
request* que toque `ai/`.

## Qué es un caso

Una semana real del negocio, **anonimizada**, guardada en
`ai/eval/cases/<id>/`:

| Archivo | Contenido |
| --- | --- |
| `input.json` | Perfil del negocio, tablero de la semana (publicaciones con métricas y clasificación), rendimiento propio, historial de decisiones, señales de margen y zonas. Es exactamente lo que recibe el estratega |
| `expected.md` | Notas de la persona que revisó esa semana: qué patrones deberían detectarse, qué propuestas serían obvias, cuáles serían malas y por qué |
| `decisions.json` | Si existe, lo que el equipo decidió en la realidad: aprobadas, descartadas con motivo, resultados de lo publicado |

Anonimización obligatoria: competidores renombrados a `competidor-1`,
`competidor-2`; sin nombres de personas; sin texto de comentarios de
terceros; sin cuentas. El panel tendrá un botón "guardar como caso de
evaluación" que aplica estas reglas (Fase D).

## Métricas

| Métrica | Cómo se calcula | Qué nos dice |
| --- | --- | --- |
| **Rúbrica: bloqueantes** | % de propuestas que pasan todos los bloqueantes a la primera, sin reescritura del crítico | Si las skills producen piezas válidas |
| **Rúbrica: puntaje** | Promedio del puntaje 0 a 10 | Calidad general |
| **Patrones esperados** | % de patrones de `expected.md` que el agente detectó (juez automático) | Si lee bien los datos |
| **Aceptación esperada** | Cuando hay `decisions.json`: coincidencia entre lo que el agente propone y lo que el equipo aprobó o rechazó | Si entiende al negocio |
| **Costo** | USD por caso | Que una mejora no dispare el gasto |

El juez automático es el mismo modelo con la rúbrica y `expected.md` a la
vista. Una muestra del 20 % de los veredictos se revisa a mano cada mes.

## Cómo se corre (desde la Fase C)

```
npm run ai:eval            # todos los casos con las skills actuales
npm run ai:eval -- --case 2026-w41
```

Escribe un resumen en `ai/eval/results/<fecha>.md` con las métricas por caso
y el promedio, y lo compara con el último resultado de `main`. Los resultados
se commitean para que la historia sea visible.

## Reglas

1. Mínimo **5 casos** antes de confiar en la métrica; objetivo **12**
   (un trimestre).
2. Un cambio de skill o de rúbrica entra solo si no baja el puntaje ni la
   aceptación esperada, salvo que el *pull request* explique por qué el
   cambio vale la pena.
3. Los casos no se editan después de creados; si una semana estaba mal
   capturada, se crea otra.
4. Ningún dato personal en esta carpeta. Si aparece uno, se borra el caso.
