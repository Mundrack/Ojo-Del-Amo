# El Ojo del Amo · Estado y plan completo

**27 de octubre de 2026, 12:15 (hora de Quito).** Reemplaza al del 25-oct. El
plan que manda sigue siendo `docs/dueno/planes/plan-cierre-2026-10-23.md`;
este documento dice dónde estamos, qué falta, quién hace cada cosa y qué
depende de qué.

**Ojo:** esta foto es de las 12:15 del 27-oct. Lo que cambió después (la
publicación y el vaciado de producción de esa noche, y las fallas del 28-oct,
como F-18, que pasó a P1 y ya no espera la limpieza final) está en `docs/10`
y `docs/41`.

## 0. En una mirada

- **Avance: ≈63 % de todo** (estimación). El código del plan está terminado y
  revisado. Lo que más pesa de lo que falta es la tesis y lo que espera a
  otras personas.
- **Tiempo:** unas 59 horas de reloj de trabajo. Del 23-oct a las 09:40 al
  25-oct a las 18:30, y hoy desde las 10:15.
- **Producción:** hoy se publicó **solo el arreglo de seguridad** (PR #128):
  Next.js 16.4.3, node-forge 1.4.2 y zod 4.6.7. Fue con tu permiso y la web
  pública respondió bien en la prueba de humo. Todo lo demás sigue en local.
- **Dónde está el código:** rama `fase/b9-cierre`, commits locales. La base
  local tiene las migraciones hasta `20261027630000`.
- **Falla grave abierta:** ninguna. No queda ninguna P1 en el registro de
  fallas.

| Parte | Estado | % |
| --- | --- | ---: |
| B1–B5 · árbol limpio, pruebas, evidencia, datos de prueba | Hecho (publicar espera tu permiso) | 100 |
| B6 · pulido para que aprendas la app | Hecho | 100 |
| B7 · traducción automática | Hecho; falta la corrida real (tu clave y tu permiso) | 95 |
| B8 · IA de marketing | Hecho; B8.7 va después del piloto | 95 |
| B9 · cierre técnico y auditoría final (8 partes) | Hecho | 100 |
| B10 · manual, recetas, limpieza final | Código hecho; faltan tu semana con el manual, el SUS y la limpieza en producción | 80 |
| B11.5 · el anticipo de las reservas | Hecho, con dos revisiones independientes (F-187 a F-198 y F-219 a F-223 cerradas) | 100 |
| B11 · textos legales, PayPhone, SRI real, tus paneles | Preparado; esperan al abogado, tus llaves y tus pruebas del SRI | 20 |
| Avisos de seguridad de octubre | Producción y tu PC parchadas; Jenkins y Python, parcial (F-218) | 95 |
| Revisión a detalle · nómina | Hecho lo que no espera al contador; F-200 a F-205 esperan sus respuestas | 85 |
| Revisión a detalle · finanzas y contabilidad | Hecho, con tus tres decisiones; F-215 espera al contador | 95 |
| B12 · tesis (capítulos 6–11) | Plan listo (`plan-tesis-2026-10-27.md`); en curso E1 (cifras y documentos) | 10 |
| Publicar todo en producción | Solo la seguridad; el resto espera tu permiso | 10 |

## 1. Lo que se hizo hoy (27-oct)

| Qué | Commit | Prueba |
| --- | --- | --- |
| Avisos de seguridad: Next.js, node-forge y zod en producción; Node y Python en tu PC; Jenkins | PR #128 (main `5f45639`), `0c829e2`, `6ca0fa4` | `npm audit` sin avisos; humo de la web pública |
| B11.5: los anticipos en la contabilidad, la reserva usada a medias y lo demás (F-187 a F-198) | `6ca0fa4` | `verificar-anticipo-revision.sql` (falla sin el arreglo), e2e de reservas 9/9 |
| Finanzas: la meta, el equilibrio con IVA y pérdidas, la proyección y el día de la reserva (F-208 a F-211, F-213) | `92e0b50` | `verificar-finanzas.sql` §4 y §8 a §10 |
| Nómina: la tabla oficial del IR 2026, la jornada parcial y el manual de los pagos (F-199, F-206, F-216) | `f28e87c` | `verificar-nomina-revision.sql`, RRHH 28/28 |
| La segunda revisión de los anticipos (F-219 a F-223) | `2f725b8` | bloques 11 a 15, e2e de reservas 9/9 |
| Tus decisiones: la meta con su texto, los sueldos solo en RRHH y los rubros de los gastos (F-207, F-212, F-214) | `cc3f2ae` | `verificar-finanzas.sql` §11 y §12, e2e de Gastos y Finanzas |

## 2. Lo que hago yo (Claude), en orden

| # | Tarea | Depende de | Tamaño |
| ---: | --- | --- | --- |
| 1 | **La tesis (B12):** terminar el plan con Fable, que me respondas sus preguntas y escribir los capítulos con la evidencia | Tus respuestas al plan | 5 días |
| 2 | Lo de la nómina y la contabilidad que espera al contador y al abogado: F-200 a F-205 y F-215 | Sus respuestas (informe del 25-oct, §6) | 2 días |
| 3 | El `ci:local` final sobre una base nueva, DR40, F-85 y F-172 | Tus pruebas del SRI (Q-B3.3) | 1 día |
| 4 | Las publicaciones 1 a 5, cada una con su humo | Tu permiso, una por una | ½ día cada una |
| 5 | Lo de B11: tus textos legales contra el código, PayPhone, el SRI real (S1 a S13) y la limpieza final | Tus textos, tus llaves, el SRI real, tu palabra | 4 días repartidos |
| 6 | La traducción real del panel (B7.7) | Tu clave de IA y tu permiso | ½ día |
| 7 | Rearmar Jenkins cuando su imagen traiga el Java de octubre (F-218) | Que la publiquen | 15 minutos |

## 3. Lo que haces tú (Mateo)

| # | Tarea | Qué destraba |
| ---: | --- | --- |
| 1 | Responder las preguntas del plan de la tesis (las trae Fable) | Escribir la tesis |
| 2 | Terminar tus pruebas del SRI de pruebas | El `ci:local` final y la Publicación 1 |
| 3 | Llevar al contador y al abogado las preguntas (informe del 25-oct, §6) | F-200 a F-205 y F-215 |
| 4 | Revocar el token del bot de Telegram y Jenkins que quedó expuesto | Seguridad |
| 5 | Revisar en local lo hecho; usar la app una semana con el manual y hacer el SUS | Publicar sin sorpresas; el capítulo de resultados |
| 6 | Cargar las recetas reales; los textos legales con el abogado; PayPhone; el SRI real | La operación real |
| 7 | Reinstalar Python desde python.org con la PC recién encendida (F-218) | Que entre su arreglo completo |

## 4. Las revisiones: cuáles hacemos y cómo van

| Revisión | Cómo va |
| --- | --- |
| Pre-commit, `npm run check` y `npm run build` | En cada commit de hoy, en verde |
| La prueba SQL de cada cambio (falla antes, pasa después) | Al día |
| Revisión independiente | Hechas: B7, B9.3 y B11.5 (dos veces) |
| Revisión a detalle (nómina, finanzas, contabilidad) | Hecha; solo esperan las respuestas del contador y del abogado |
| `ci:local` final sobre base nueva | Espera tus pruebas del SRI |
| Humo de producción | Hecho para la publicación de seguridad del 27-oct |
| Tu revisión, la semana con el manual y el SUS | Pendientes |

## 5. Las fallas abiertas (resumen de `docs/41`)

| Prioridad | Cuáles | Qué son |
| --- | --- | --- |
| P1 | — | Ninguna |
| P2 | F-200 a F-205, F-215 | Esperan al contador o al abogado |
| P2 | F-80, F-85, F-122, F-172 | El `ci:local` final y tus pruebas del SRI |
| P2 | F-18, F-20, F-22 | La limpieza final de producción (después de S13) |
| P3 | F-218, F-23, F-36, F-38, F-95, F-99, F-106, F-128, F-139 | Esperan algo de afuera, o son riesgos aceptados |

## 6. Dónde está cada cosa

| Documento | Para qué |
| --- | --- |
| `docs/dueno/planes/plan-cierre-2026-10-23.md` | El plan que manda |
| `docs/dueno/planes/estado-y-plan-2026-10-27.md` | Este documento |
| `docs/dueno/planes/plan-tesis-2026-10-27.md` | El plan de la tesis (de Fable): capítulos, evidencia, voz, preguntas y pasos E0 a E12 |
| `docs/dueno/informes/revision-2026-10-25/` | La revisión a detalle, con la actualización del 27-oct |
| `docs/41-registro-de-fallas.md` | Todas las fallas, con su prueba y su estado |
| `docs/dueno/bitacora.md` | Lo que pasó cada día |
| `docs/dueno/manual/` | El manual del dueño |
