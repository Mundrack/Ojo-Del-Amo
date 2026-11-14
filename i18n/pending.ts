/**
 * Los motivos de `messages/pendientes/<idioma>.json` (docs/20): por qué un
 * texto de un idioma todavía no lo revisó una persona. Una sola lista para
 * `npm run i18n:check`, `npm run i18n:completar`, Configuración → Idiomas y
 * la prueba de los idiomas del panel.
 *
 *   · auto      traducción automática en esta computadora (H10, Opus-MT)
 *   · auto_ai   traducción con la IA del servidor (B7.6, `i18n:completar`)
 *   · copia_en  texto del panel que quedó en inglés hasta traducirlo (2026-10-12)
 *   · icu       plural o selección: lo traduce una persona
 *   · markers   la máquina perdió una {variable} o una <etiqueta>
 *   · empty     la máquina no devolvió nada
 *   · garbled   la máquina devolvió basura (repeticiones, demasiado largo)
 */
export const PENDING_REASONS = [
  "auto",
  "auto_ai",
  "copia_en",
  "icu",
  "markers",
  "empty",
  "garbled",
] as const;

/** Lo que tradujo una máquina y falta que una persona lo lea; el resto necesita a una persona. */
export const MACHINE_REASONS: ReadonlySet<string> = new Set(["auto", "auto_ai"]);

/**
 * Q-B7.5 (B7.6 del plan de cierre): un idioma del panel no puede tener
 * textos `admin.*` con estos motivos, que dicen que el texto está mal o sin
 * traducir. La traducción automática ya pasada por la revisión
 * (`auto`/`auto_ai` y `npm run i18n:revisar` sin hallazgos) sí se sirve, con
 * el aviso de «traducción automática».
 *
 * @internal D107.4: es la regla de la puerta de idiomas del panel y solo la
 * hace cumplir `i18n.test.ts`; `knip --production` no la cuenta.
 */
export const PANEL_BLOCKING_REASONS: ReadonlySet<string> = new Set([
  "copia_en",
  "icu",
  "markers",
  "empty",
  "garbled",
]);
