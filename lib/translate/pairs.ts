/**
 * Qué modelo traduce desde el español a cada idioma (H10, DR15). Módulo
 * puro: lo leen el Web Worker del panel y los scripts de Node.
 *
 *   · Opus-MT (Helsinki-NLP, CC-BY-4.0; conversión ONNX de Xenova): un par
 *     por idioma, ~107 MB cuantizado. Corre en el navegador del admin.
 *   · Chino: no hay par es→zh; se pivota es→en→zh con dos Opus. El alemán
 *     también pivota: el par es→de directo degenera.
 *   · Portugués: tampoco hay es→pt; se pivota es→en→pt con el Opus
 *     multilingüe en-ROMANCE, que elige el idioma con una ficha (`>>pt_BR<<`)
 *     que el motor antepone a la entrada (su tokenizador en transformers.js
 *     no la reconoce solo).
 *
 * Probado y descartado (2026-10-10, con los modelos reales): M2M100-418M y
 * mBART-50 (repiten la oración y cambian de idioma en este runtime),
 * opus-mt-en-jap (entrenado con la Biblia) y la conversión de terceros de
 * opus-tatoeba-en-ja (degenera). Por eso el japonés queda fuera hasta que
 * exista un modelo abierto usable (docs/20). NLLB no se usa: su licencia
 * no permite uso comercial.
 */
export interface TranslationStep {
  model: string;
  /** Opus multilingüe: ficha del idioma destino que va al inicio de la entrada. */
  langToken?: string;
}

export interface TranslationRoute {
  /** Idioma destino (código de `LOCALES`). */
  locale: string;
  /** Pasos en orden; más de uno = pivote. */
  steps: TranslationStep[];
}

const OPUS = (model: string, langToken?: string): TranslationStep => ({
  model,
  ...(langToken ? { langToken } : {}),
});
const ES_EN = OPUS("Xenova/opus-mt-es-en");

const ROUTES: Record<string, TranslationStep[]> = {
  en: [ES_EN],
  fr: [OPUS("Xenova/opus-mt-es-fr")],
  it: [OPUS("Xenova/opus-mt-es-it")],
  // es-de directo degenera en la mitad de los textos («der Kommission der
  // Kommission…»); por el inglés sale limpio.
  de: [ES_EN, OPUS("Xenova/opus-mt-en-de")],
  pt: [ES_EN, OPUS("Xenova/opus-mt-en-ROMANCE", ">>pt_BR<<")],
  zh: [ES_EN, OPUS("Xenova/opus-mt-en-zh")],
};

/** Idiomas sin espacio entre oraciones al volver a unirlas. */
const NO_SPACE_LOCALES = new Set(["zh"]);

/** Los pasos de modelos para llegar a un idioma, o `null` si no hay ruta. */
export function routeFor(locale: string): TranslationRoute | null {
  const steps = ROUTES[locale];
  return steps ? { locale, steps } : null;
}

/** Cómo se unen las oraciones traducidas de un mismo mensaje. */
export function sentenceJoiner(locale: string): string {
  return NO_SPACE_LOCALES.has(locale) ? "" : " ";
}

/** Idiomas con ruta de traducción (todos corren en el navegador del admin). */
export function translatableLocales(): string[] {
  return Object.keys(ROUTES);
}
