# Uso de inteligencia artificial en este proyecto

Este proyecto es el trabajo de titulación de su autor. Se desarrolló con
asistencia de inteligencia artificial y aquí se declara cómo, para que un
jurado pueda juzgar qué parte es criterio del autor y qué parte es ejecución
asistida (docs/00, regla E6). Revisado el 25-oct-2026 (B9.5 del plan de
cierre); cifras al 27-oct-2026.

## Herramientas

### Para construir el sistema

| Herramienta                         | Modelo                                                      | Uso                                                                                                                                        |
| ----------------------------------- | ----------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Claude Code (Anthropic)             | Claude Fable 5.1 y Claude Opus 5.5 (antes, Claude Opus 4.7) | Auditorías del código, planificación por bloques, implementación, pruebas, documentación, borradores de textos legales y apoyo en la tesis |
| Agentes revisores de Claude Code    | Claude Sonnet                                               | Revisiones adversarias independientes de lo que mueve dinero y de la seguridad de la base (`docs/41`, «Cómo se encontró»)                  |
| Supabase CLI                        | —                                                           | Generación de tipos TypeScript desde el esquema real                                                                                       |
| GitHub Actions y `npm run ci:local` | —                                                           | Verificación automática de cada cambio (sin minutos de GitHub desde el 13-oct: desde entonces, `ci:local` en la laptop)                    |

### Dentro de la app (apagables y con tope de gasto)

| Herramienta                                                   | Modelo                                                                                                             | Uso                                                                                                                                       |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------- |
| API de Anthropic                                              | Claude Opus 5.5 (`AI_MODEL`; de respaldo, Opus 5 y Opus 4.8)                                                       | Las propuestas de contenido de marketing y sus guiones (H22, B8): el dueño las aprueba, las edita o las descarta                          |
| API de Anthropic                                              | Claude Haiku 5.5 (`TRANSLATE_MODEL`)                                                                               | La traducción en el servidor de la carta y de los textos de la interfaz a los otros idiomas (B7, Edge Function `translate`)               |
| API de Google                                                 | Gemini `gemini-nano-banana-2.1` (`GEMINI_IMAGE_MODEL`)                                                             | Imágenes para redes a partir de la foto real del plato (B8.6), con la casilla «El plato se ve igual al real» y la etiqueta «Hecho con IA» |
| transformers.js (Hugging Face, Apache-2.0) sobre ONNX Runtime | Opus-MT de Helsinki-NLP (`Xenova/opus-mt-es-en`, `-es-fr`, `-es-it`, `-es-de`, `-en-zh`, `-en-ROMANCE`; CC-BY-4.0) | El traductor del navegador del dueño, el de fábrica (H10); nunca en el visitante                                                          |

Los modelos y sus precios están en `lib/ai/models.ts` y en
`supabase/functions/_shared/ai/models.ts`; los topes de gasto (por llamada,
por semana y por mes) los hace cumplir la base (`docs/16`).

## Los commits

De los 580 commits de la rama, 496 llevan el trailer `Co-Authored-By` de un
modelo de Claude (medido el 27-oct con `node scripts/medir-calidad.mjs`). Hasta el
15-oct-2026 (commit `478c2d3`) llevaban además un enlace `Claude-Session` a la
sesión en la que se hizo el trabajo (244 commits); desde entonces, solo el
trailer.

## Qué decidió el autor

- Los requisitos del sistema y su alcance: web pública, panel, pedidos,
  inventario, finanzas, internacionalización y los módulos futuros
  (`docs/13`–`docs/19`); en la tesis, los RF y RNF del anteproyecto
  (`docs/45`).
- Las reglas no negociables (`CLAUDE.md`, `docs/00`): seguridad en Postgres,
  migraciones versionadas, sin secretos en el repositorio, sin datos
  personales reales en el código.
- Cada plan (`docs/12`, el plan de la fase 2 y el plan de cierre de
  `docs/dueno/planes/`) se ejecutó con su aprobación, y las decisiones que le
  tocaban quedaron escritas con su respuesta (las preguntas Q de cada plan y
  `docs/09`). Cada cambio en producción se aplicó con su autorización en la
  misma conversación.
- Los datos del negocio (precios, carta, horarios, datos bancarios, textos
  del restaurante) los aporta y revisa él; la IA no inventa datos que no
  tiene y deja marcados los que faltan (`lib/legal.ts`).

## Qué hizo la IA

- Auditorías de solo lectura del repositorio (`docs/11`, `docs/26` y la
  auditoría final por partes de B9.3) con hallazgos verificables por archivo
  y línea, de las que salieron los planes de remediación.
- Código, migraciones SQL, pruebas unitarias, de integración y de extremo a
  extremo, documentación técnica y textos de interfaz en español e inglés,
  siempre a partir de lo que el autor pidió y revisó.
- La documentación que sostiene la tesis (los documentos 43 a 45 de
  `docs/`), los scripts que miden la calidad y apoyo en la redacción de la
  tesis y en los scripts de sus diagramas: el contenido, las decisiones y la
  revisión final son del autor.
- Borradores de la política de privacidad y los términos. **No son asesoría
  legal**: el autor los revisa y, antes de operar con clientes reales, debe
  validarlos con una persona experta en la Ley Orgánica de Protección de Datos
  Personales del Ecuador.

## Cómo se revisó

- Cada cambio pasa `npm run check` (tipos, lint, formato, pruebas unitarias
  con su umbral de cobertura, código muerto, escaneo de secretos y
  verificación de i18n) y `npm run build`.
- Lo que toca la base pasa `npm run ci:local` sobre un Supabase local: aplica
  todas las migraciones y corre las suites SQL, la suite del esquema
  (`scripts/verificar-esquema.mjs`), los privilegios, la carga y las pruebas
  en el navegador, en Chromium y en WebKit.
- Lo que mueve dinero pasa además una revisión adversaria con un agente
  independiente, y cada falla encontrada queda en `docs/41` con su prueba.
- Las pruebas de seguridad que sostienen la tesis (precios manipulados,
  escalada de privilegios, concurrencia de stock) son reproducibles con un
  comando y están numeradas en `docs/43` (§9).
- Desde el 21-oct, cada bloque lo revisa primero el autor en local, con la
  base sembrada de meses de operación, y se publica en bloque, con su
  permiso.

## Límites conocidos

- La IA puede equivocarse con la misma seguridad con la que acierta; por eso
  todo lo que afecta dinero, inventario o permisos vive en funciones de
  Postgres con pruebas, no en el navegador.
- Las traducciones al inglés de la carta las carga el restaurante desde el
  panel o las hace la traducción en el servidor; los textos de interfaz en
  inglés los redactó la IA y los revisa el autor.
- Los textos en francés, italiano, alemán, portugués y chino son traducción
  automática: cada clave queda anotada en `messages/pendientes/` hasta que una
  persona la revise (`npm run i18n:revisar`), y las páginas legales lo avisan.
  Las traducciones de los platos las genera el dueño desde el panel y las
  revisa antes de guardar.
- Lo que genera la IA de marketing (textos, guiones e imágenes) no se
  publica solo: el dueño lo aprueba, y una imagen con IA lleva su etiqueta.
