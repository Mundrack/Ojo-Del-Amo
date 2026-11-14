/**
 * Protección de marcadores antes de traducir (H10, docs/21). Un modelo de
 * traducción no sabe que `{count}`, `<privacy>…</privacy>` o un plural ICU
 * son código: los traduciría o los rompería. Aquí se reemplazan por fichas
 * que el modelo deja tal cual y se restauran después. Módulo puro.
 *
 * Qué se protege:
 *   · argumentos `{nombre}`;
 *   · etiquetas `<x>` y `</x>` (next-intl `t.rich`);
 *   · bloques ICU `{nombre, plural|select, …}` completos: no se traducen
 *     (sus textos internos tendría que revisarlos una persona) y se marcan
 *     para que el panel lo diga.
 */
/**
 * Las fichas son `[0]`, `[1]`… Se probaron seis formatos contra los modelos
 * reales (es→fr, es→en, en→zh): las llaves `{0}` y los símbolos raros
 * (`⦃0⦄`, `#0#`) se rompen o disparan repeticiones; los corchetes con un
 * número salen intactos en todos.
 */
const TOKEN_PREFIX = "[";
const TOKEN_SUFFIX = "]";
const ICU_RE = /\{\s*[a-zA-Z0-9_]+\s*,\s*(plural|select|selectordinal)\s*,/;

export interface Protected {
  /** Texto con fichas en lugar de marcadores; va al modelo. */
  text: string;
  /** Ficha → marcador original, para restaurar. */
  tokens: Map<string, string>;
  /** true si el mensaje tiene plural/select: se devuelve sin traducir. */
  hasIcu: boolean;
}

/** Fichas numéricas: los modelos las conservan mejor que palabras inventadas. */
function token(index: number): string {
  return `${TOKEN_PREFIX}${index}${TOKEN_SUFFIX}`;
}

/** Cambia los marcadores (`{x}`, etiquetas) por fichas antes de traducir; los mensajes ICU no se tocan. */
export function protect(message: string): Protected {
  if (ICU_RE.test(message)) return { text: message, tokens: new Map(), hasIcu: true };
  const tokens = new Map<string, string>();
  let index = 0;
  const text = message.replace(
    /<\/?[a-zA-Z][a-zA-Z0-9_-]*>|\{[a-zA-Z0-9_]+\}/g,
    (marker) => {
      const t = token(index++);
      tokens.set(t, marker);
      return t;
    }
  );
  return { text, tokens, hasIcu: false };
}

/**
 * En ICU, un apóstrofo recto justo antes de `{` o `<` abre un texto literal:
 * «Code d'{name}» se muestra «Code d{name}» y «d'<b>x</b>», sin la etiqueta
 * (revisión adversaria de B7). El tipográfico (’) no tiene ese efecto y es
 * el correcto en francés e italiano.
 */
function icuSafeApostrophes(text: string): string {
  return text.replace(/'(?=[{<])/g, "\u2019");
}

/**
 * Devuelve los marcadores a su sitio. Si el modelo perdió o duplicó una
 * ficha, lanza: ese texto se marca «revisar» en vez de guardarse roto. Un
 * apóstrofo recto pegado a un marcador pasa al tipográfico
 * (`icuSafeApostrophes`).
 */
export function restore(translated: string, tokens: Map<string, string>): string {
  let out = translated;
  for (const [t, marker] of tokens) {
    const count = out.split(t).length - 1;
    if (count !== 1) {
      throw new Error(
        `El marcador ${marker} no sobrevivió a la traducción (${count} veces).`
      );
    }
    out = out.replace(t, marker);
  }
  if (/\[\d+\]/.test(out)) throw new Error("Quedó una ficha sin restaurar.");
  return icuSafeApostrophes(out);
}

/** Marcadores (`{x}` y `<x>`) de un mensaje, para comparar origen y traducción. */
function markersOf(message: string): string[] {
  return (message.match(/<\/?[a-zA-Z][a-zA-Z0-9_-]*>|\{[a-zA-Z0-9_]+\}/g) ?? []).sort();
}

/** true si la traducción conserva exactamente los marcadores del original. */
export function sameMarkers(source: string, translated: string): boolean {
  return JSON.stringify(markersOf(source)) === JSON.stringify(markersOf(translated));
}
