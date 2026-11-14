# El Ojo del Amo · Estado y plan completo

**25 de octubre de 2026, 18:30 (hora de Quito).** Para retomar el martes
27-oct. El plan que manda sigue siendo
`docs/dueno/planes/plan-cierre-2026-10-23.md`; este documento dice dónde
estamos en él, qué falta, quién hace cada cosa y qué depende de qué.

## 0. En una mirada

- **Avance: ≈58 % de todo** (estimación: el código del plan está casi
  completo; lo que más pesa de lo que falta es la tesis y lo que espera a
  otras personas).
- **Tiempo:** desde el 23-oct a las 09:40 hasta el 25-oct a las 18:30, unas
  57 horas de reloj.
- **Dónde está el código:** rama `fase/b9-cierre`, commits locales. **Nada
  subido a GitHub ni publicado.** La base local tiene las migraciones hasta
  `20261027580000`.
- **Lo único a medias:** el arreglo de la revisión de B11.5 (F-187 a F-198).
  Está escrito y sin probar, en `supabase/borradores/`, fuera de las
  migraciones para que nadie lo aplique por error.

| Parte | Estado | % |
| --- | --- | ---: |
| B1–B5 · árbol limpio, pruebas, evidencia, datos de prueba | Hecho (publicar espera tu permiso) | 100 |
| B6 · pulido para que aprendas la app | Hecho | 100 |
| B7 · traducción automática | Hecho; falta la corrida real (tu clave y tu permiso) | 95 |
| B8 · IA de marketing | Hecho; B8.7 va después del piloto | 95 |
| B9 · cierre técnico y auditoría final (8 partes) | Hecho | 100 |
| B10 · manual, recetas, limpieza final | Código hecho; faltan tu semana con el manual, el SUS y la limpieza en producción | 80 |
| B11.5 · devolver el anticipo y «No llegó» | Hecho; 12 fallas de su revisión con el arreglo en borrador | 85 |
| B11 · textos legales, PayPhone, SRI real, tus paneles | Preparado; esperan al abogado, tus llaves y tus pruebas del SRI | 20 |
| Revisión a detalle · nómina | Revisada tipo por tipo, con números | 70 |
| Revisión a detalle · finanzas y contabilidad | Primera pasada por el código | 40 |
| B12 · tesis (capítulos 6–11) | Por empezar (documentos base hechos en B9.5) | 5 |
| Publicar en producción | Espera tu permiso | 0 |

## 1. Los bloques del plan: qué se hizo y qué falta

| Bloque | Qué es | Qué se hizo | Qué falta | Quién | Depende de |
| --- | --- | --- | --- | --- | --- |
| B1 | El visor 3D y el árbol limpio | Hecho el 23-oct | — | — | — |
| B2 | Las pruebas e2e con la cuenta de pruebas y `ci:local` entera | Hecho el 23-oct | — | — | — |
| B3 | Publicación 1 «a limpio» (pedido guiado, RRHH anonimiza, F-03, push apagado, visor) | B3.2 hecho; todo listo en local | El `ci:local` final sobre una base nueva, el PR y publicar | Claude, con tu OK | Tus pruebas del SRI (Q-B3.3) y tu permiso |
| B4 | La evidencia (registros de `ci:local`, salud, matriz al día) | Hecho el 23-oct | Probar `/api/health` en producción | Claude | Publicación 2 |
| B5 | El sembrador de datos de prueba por módulo | Hecho el 23-oct | — | — | — |
| B6 | El pulido para que aprendas la app | Hecho el 24-oct | Publicarlo | Claude | Tu permiso (Publicación 2) |
| B7 | La traducción automática | Hecho el 24-oct, con dos revisiones | B7.7: la corrida real del panel | Claude | Tu clave de IA y tu permiso |
| B8 | La IA de marketing | Hecho el 24 y 25-oct | B8.7 después del piloto; video e imagen con la clave de Google | Claude y tú | El piloto y la clave |
| B9 | Cierre técnico y auditoría final | Hecho el 25-oct: la deuda, la auditoría de 8 partes (F-136 a F-186), la cobertura y los documentos de la tesis | DR40 (cifrar la cédula), F-85 y F-172 | Claude | Tus pruebas del SRI |
| B10 | Manual, recetas y limpieza final | El manual (16 páginas), el importador de recetas y la herramienta de limpieza | Tu semana con el manual y el SUS; tus recetas reales; la limpieza en producción. B10.4 queda como trabajo futuro | Tú y Claude | Las pruebas del SRI real (S13) y tu palabra LIMPIAR |
| B11 | Legal y producción | B11.5 hecho; la prueba de los textos legales; la lista de tus paneles; el borrador de la EIPD | Los textos del abogado; PayPhone; el SRI real; revisar tus paneles | Tú, el abogado y el contador; Claude acompaña | Terceros |
| B12 | La tesis, capítulos 6–11 | Los documentos base (B9.5) | Las figuras y todo el texto | Claude y tú | DR1, Q-B4.3 y Q-B12.2; planificar con Fable antes |
| — | La revisión a detalle que pediste | Nómina revisada; finanzas y contabilidad en primera pasada (F-199 a F-216) | Confirmar con números, arreglar y decidir lo tuyo | Claude y tú | Tus decisiones y el contador |

## 2. Lo que hago yo (Claude), en orden

| # | Tarea | Depende de | Tamaño |
| ---: | --- | --- | --- |
| 1 | **Cerrar la revisión de B11.5** (F-187 a F-198). (1) La prueba, que falla antes y pasa después. (2) Revisar las versiones vigentes y aplicar el borrador como migración. (3) La pantalla: saldo del anticipo, botones en una reserva cerrada, cómo se pagó y «Rechazar» para retirar. (4) Los textos «devuelto» y «retenido» en 7 idiomas. (5) La columna «Devoluciones» del flujo de caja. (6) Los documentos y una revisión rápida | Nada | ½ a 1 día |
| 2 | Confirmar con números y arreglar Finanzas sin decisiones: F-208, F-209, F-210, F-211 y F-213 | 1 | 1 día |
| 3 | La tabla del IR con su fuente (F-199), los avisos de F-206 y el manual de Contabilidad (F-216) | Nada | ½ día |
| 4 | Lo de Finanzas con tu decisión: F-207 (la meta), F-212 (los sueldos) y F-214 (las categorías) | Tus respuestas (§4) | 1 día |
| 5 | Lo de la nómina y la contabilidad con el contador y el abogado: F-200 a F-205 y F-215 | Sus respuestas (§5) | 2 días |
| 6 | El `ci:local` final sobre una base nueva (respaldo → base nueva → `ci:local` → restaurar), DR40, F-85 y F-172 | Tus pruebas del SRI (Q-B3.3) | 1 día |
| 7 | Las publicaciones 1 a 5, cada una con su humo | Tu permiso, una por una | ½ día cada una |
| 8 | Lo de B11: revisar tus textos legales contra el código y publicarlos; PayPhone en el sandbox y encenderlo; acompañar el SRI real (S1 a S13); la limpieza (ensayo y corrida) | Tus textos, tus llaves, el SRI real, tu palabra | 4 días repartidos |
| 9 | La traducción real del panel (B7.7) | Tu clave de IA y tu permiso | ½ día |
| 10 | **La tesis (B12):** planificar con Fable y después los capítulos 6 a 11, con las cifras medidas el día de la entrega | DR1, Q-B4.3, Q-B12.2 | 5 días |

## 3. Lo que haces tú (Mateo)

| # | Tarea | Qué destraba | Dónde está la guía |
| ---: | --- | --- | --- |
| 1 | Terminar tus pruebas del SRI de pruebas (las facturas de las reservas) | El `ci:local` final, la Publicación 1, DR40, F-85 y F-172 | `docs/22` y tu carpeta del SRI |
| 2 | Revisar en local lo hecho: el pedido guiado, las reservas, Gerencia y el resto | Que publique sin sorpresas | `docs/dueno/manual/` |
| 3 | Usar la app una semana solo con el manual y anotar lo que no se entienda; después el SUS (10 preguntas) contigo y con 2 o 3 personas del personal | B10.1 y el capítulo 7.4 de la tesis | `docs/dueno/manual/` |
| 4 | Cargar las recetas reales y hacer el conteo físico inicial | Que el control de stock y el costo por plato funcionen | `docs/dueno/guias/recetas.md` |
| 5 | Redactar con GPT la política y los términos y llevarlos al abogado | B11.1 y B11.2 | `docs/32`, `docs/33` |
| 6 | PayPhone: las claves, el dominio definitivo y la notificación externa | Cobrar con tarjeta en línea | B11.3 del plan |
| 7 | El SRI real: la reunión con el contador, la firma del restaurante, las autorizaciones y el correo de salida | Facturar de verdad (S1 a S13) y después la limpieza | B11.4 del plan |
| 8 | Revisar los paneles de tus cuentas con la lista | B11.6 | `docs/dueno/guias/revisar-paneles-de-cuentas.md` |
| 9 | **Revocar el token del bot de Telegram y Jenkins** que quedó expuesto | Seguridad | En Telegram, con BotFather |
| 10 | Dar el permiso para cada publicación | Producción | — |
| 11 | Escribir «LIMPIAR» cuando toque la limpieza final, y la llave del respaldo para el ensayo | B10.3 | `docs/08`, «Limpieza final» |

## 4. Lo que necesito de ti: decisiones, llaves y permisos

| Qué | Para qué | Estado |
| --- | --- | --- |
| Q-B3.3: ¿terminaste tus pruebas del SRI? | El `ci:local` final y la Publicación 1 | «Todavía no» (25-oct) |
| El permiso para publicar, una por una | Las publicaciones 1 a 5 | Pendiente |
| La clave de IA y el permiso para B7.7 | Traducir el panel a los 7 idiomas | Pendiente |
| La meta del mes (F-207): ¿cambiamos el texto («30 % sobre el costo») o la fórmula (30 % de lo vendido)? | Que la meta diga la verdad | **Nueva** |
| Los sueldos (F-212): ¿viven solo en RRHH (recomendado) o en Gastos? | Que Finanzas vea el costo del personal sin contarlo dos veces | **Nueva** |
| Las categorías de los gastos (F-214): ¿las quieres? ¿Cuáles? (arriendo, servicios, sueldos, publicidad…) | Ver los gastos ordenados por rubro y con su próximo pago | **Nueva** |
| DR1, Q-B4.3 y Q-B12.2: la fecha y el alcance de la tesis, la numeración RF/RNF y el enfoque de 7.4 | Escribir la tesis | Pendiente |
| La palabra LIMPIAR y la llave del respaldo | La limpieza final | Después de S13 |

## 5. Lo que necesitamos de terceros

| Quién | Qué | Dónde están las preguntas |
| --- | --- | --- |
| Contador | Las preguntas 46 a 50 y 55 de `docs/25` §8, más las 11 nuevas de la revisión (vacaciones, IR de utilidades, cargas, IESS en subsidios, sueldo de referencia, IVA de compras, pagos por banco…) | `docs/25` §8 y el informe del 25-oct, §6 |
| Abogado | La política y los términos; la pregunta 56 (anticipos); la política provisional de 48 horas; las 2 nuevas (cuidador de una persona con discapacidad y embarazo) | `docs/25` §8 y el informe, §6 |
| Experta en LOPDP | Revisar la EIPD de los datos del personal antes de cargar datos reales | `docs/47` |

## 6. Qué depende de qué

- **Tus pruebas del SRI** → el `ci:local` final → **Publicación 1** → las
  publicaciones 2 a 5 (cada una con tu permiso).
- **El SRI real (S1 a S13)** → la limpieza final en producción → operar.
- **Los textos del abogado** → publicar la política y los términos →
  encender lo que espera (clientes frecuentes, alergias en la cuenta,
  avisos push, promociones).
- **Tus llaves de PayPhone y el dominio** → la tarjeta en línea.
- **Tus decisiones de Finanzas** → F-207, F-212 y F-214.
- **Las respuestas del contador** → F-200 a F-205 y F-215.
- **El arreglo de B11.5** → no depende de nadie: es lo primero del martes.
- **La tesis** → DR1 y la numeración RF/RNF, y la planificación con Fable.
  Las cifras se miden el día de la entrega.

## 7. Las revisiones: cuáles hacemos y cómo van

| Revisión | Cuándo | Quién | Cómo va |
| --- | --- | --- | --- |
| Pre-commit: lint, formato y secretos | En cada commit | Automática (Husky) | Siempre |
| `npm run check`: tipos, ESLint, Prettier, pruebas unitarias y secretos | Antes de dar algo por terminado | Claude | En cada bloque; la última con B11.5 (25-oct) |
| `npm run build` | Antes de dar algo por terminado | Claude | Ídem |
| La prueba SQL de cada cambio, que falla antes y pasa después, con los privilegios y la matriz por rol | En cada migración | Claude | Al día, salvo el borrador de B11.5 |
| `ci:local`: todas las pruebas de la base y las e2e, sobre una base nueva | Antes de cada publicación | Claude, con tu OK | La final espera tus pruebas del SRI |
| La CI pesada de GitHub (`ci-completa`) | Al publicar; la captura del 1-nov | GitHub | Sin minutos hasta el 1-nov |
| Jenkins local (la materia de DevOps) | Cuando haga falta evidencia | Claude | Builds #1 a #5 (24-oct) |
| Revisión adversaria, por un revisor independiente | Al terminar cada bloque | Otra sesión aparte | Hechas: B7, B9.3 y B11.5. Falta la del arreglo de B11.5 |
| Auditoría final por partes (B9.3) | Una vez, antes de la entrega | Claude y revisores | Hecha: 8 partes, F-136 a F-186 |
| Revisión a detalle: nómina, finanzas y contabilidad | La que pediste el 25-oct | Claude y un revisor | Nómina hecha; finanzas y contabilidad en primera pasada |
| Tu revisión en local | Antes de publicar | Tú | Pendiente |
| La semana con el manual y el SUS | B10.1 | Tú y 2 o 3 del personal | Pendiente |
| El humo de producción | Después de cada publicación | Claude | Con cada publicación |
| Contador, abogado y experta en LOPDP | B11 | Terceros | Preguntas listas |
| Medir de nuevo las cifras de la tesis | El día de la entrega | Claude | B12.9 |

## 8. Las publicaciones previstas

| Publicación | Qué lleva | Espera |
| --- | --- | --- |
| 1 | El pedido guiado, RRHH anonimiza, F-03, push apagado, el visor | Tus pruebas del SRI, el `ci:local` final y tu permiso |
| 2 | La evidencia (B4), los scripts de datos de prueba (B5) y el pulido (B6) | La 1 y tu permiso |
| 2b | La traducción automática (B7, con el motor gratuito) | La 2 y tu permiso |
| 3 | La IA de marketing (B8) | La 2b y tu permiso |
| 4 | La auditoría final y la deuda (B9), el manual y el importador (B10), los anticipos (B11.5) y la revisión a detalle | La 3 y tu permiso |
| 5 | Los textos legales nuevos y lo que se enciende con ellos (B11) | El abogado y tu permiso |

## 9. Las fallas abiertas (resumen de `docs/41`)

| Prioridad | Cuáles | Qué son |
| --- | --- | --- |
| P1 (antes de publicar) | F-78 | La versión de Next.js en producción (se va con la Publicación 1) |
| P1 | F-187, F-188, F-189, F-198 | Los anticipos en los libros y en el flujo de caja (el borrador) |
| P2 (antes de la entrega) | F-190 a F-197 | El resto de la revisión de B11.5 (el borrador) |
| P2 | F-199 a F-206 | La nómina |
| P2 | F-207 a F-214 | Finanzas |
| P2 | F-215, F-216 | Contabilidad |
| P2 | F-18, F-20, F-22 | La limpieza final de producción |
| P2 | F-80, F-85, F-122, F-172 | El `ci:local` final y tus pruebas del SRI |
| P3 | F-23, F-36, F-38, F-95, F-99, F-106, F-128, F-139 | Riesgos aceptados o que esperan algo que hoy no ocurre |

## 10. Dónde está cada cosa

| Documento | Para qué |
| --- | --- |
| `docs/dueno/planes/plan-cierre-2026-10-23.md` | El plan que manda (B1 a B12, con sus decisiones en §10) |
| `docs/dueno/planes/estado-y-plan-2026-10-25.md` | Este documento |
| `docs/dueno/informes/revision-2026-10-25/` | La revisión a detalle (informe y evidencia) |
| `docs/41-registro-de-fallas.md` | Todas las fallas, con su prueba y su estado |
| `docs/10-estado-y-pendientes.md` | El estado técnico |
| `docs/dueno/bitacora.md` | Lo que pasó cada día |
| `docs/dueno/manual/` | El manual del dueño, una página por pantalla |
| `docs/dueno/guias/` | Las guías: recetas, paneles de cuentas, RRHH y contabilidad… |
| `docs/25` §8 | Las preguntas para el contador y el abogado |
| `docs/47` | La evaluación de impacto de los datos del personal |
| `docs/historial/auditoria-final-*.md` | Los informes de la auditoría final |
| `supabase/borradores/` | El arreglo de B11.5, sin probar |
