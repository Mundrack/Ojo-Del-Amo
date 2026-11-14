/**
 * Las celdas de los CSV del panel, en un solo lugar.
 *
 * Las cifras van con la coma decimal y sin separador de miles, para que el
 * Excel en español las abra como números (D54, D99; F-300): `csvAmount` para
 * los montos y `csvNumber` para lo demás.
 *
 * Los textos, a salvo de las fórmulas (F-288, regla S17 de `docs/00`). Una
 * hoja de cálculo abre como fórmula la celda que empieza con «=», «+», «-» o
 * «@» (o con sus variantes de ancho completo, o con un tabulador, un retorno
 * de carro o un salto de línea: la lista de OWASP), y el nombre de un cliente
 * lo escribe él en su perfil: la fórmula puede venir de afuera.
 *
 * Puro: lo prueban `tests/unit/csv-pure.test.ts` y
 * `tests/unit/csv-coma-decimal.test.ts`.
 */

/** Un monto va con sus centavos. */
const AMOUNT_DECIMALS = 2;

/** Un monto para el CSV: dos decimales y la coma decimal, sin miles («1234,50»). */
export function csvAmount(n: number): string {
  return n.toFixed(AMOUNT_DECIMALS).replace(".", ",");
}

/**
 * Una cantidad, un conteo, un porcentaje o un costo unitario para el CSV, con
 * la coma decimal y los decimales con que lo guarda la base (hasta tres en un
 * stock, hasta cuatro en un costo promedio): redondearlo a dos perdería
 * datos. Solo para cifras que llegan de la base; una suma hecha aquí va con
 * `csvAmount`.
 */
export function csvNumber(n: number): string {
  return String(n).replace(".", ",");
}

/** El comienzo de una celda que se abriría como fórmula. */
const FORMULA_START = /^[=+\-@\t\r\n＝＋－＠]/;
/**
 * Un negativo escrito como texto («-1,50» de `csvAmount`, «-3»): sin letras ni
 * operadores no llama a nada y debe seguir siendo un número para sumarlo.
 */
const NEGATIVE_NUMBER = /^-[\d.,]*$/;
/** Lo que se antepone para que la hoja de cálculo la abra como texto. */
const TEXT_PREFIX = "'";

/**
 * El texto de una celda a salvo de las fórmulas: con «'» delante si empieza
 * como una; un negativo queda igual. Las cifras no pasan por aquí.
 */
export function csvSafeText(text: string): string {
  return FORMULA_START.test(text) && !NEGATIVE_NUMBER.test(text)
    ? TEXT_PREFIX + text
    : text;
}
