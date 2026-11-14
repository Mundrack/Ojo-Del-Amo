import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * D109 (revisión visual del 3-nov): nadie formatea cifras ni fechas a mano en
 * `app/`, `components/` ni `lib/`; todos usan los formateadores de
 * `lib/format.ts`. Con el código de antes falla: once pantallas con `toFixed`
 * y quince líneas con un «%» pegado a la cifra, además de `toLocale*`, los
 * `Intl.NumberFormat` propios y «350g»; desde la verificación del frente,
 * también los meses de la nómina (`formatPeriod`, con mayúscula), los de los
 * gastos (`monthName`), los valores legales (`formatLegalValue`, con «es-EC»
 * fijo) y los días de la semana y las reservas de cuatro componentes.
 */
/** Los archivos que pintan cifras, o que arman lo que se pinta. */
function sources(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) sources(path, out);
    else if (/\.tsx?$/.test(name)) out.push(path);
  }
  return out;
}

/**
 * Donde viven los formateadores: lo único que arma un `Intl` que se muestra.
 * Las fechas se escriben en `lib/format-dates.ts`, pero su `Intl` lo arma
 * `dateFormat` de este archivo.
 */
const FORMATTERS = join("lib", "format.ts");

/**
 * Los `toFixed` que no se muestran en una pantalla: la diferencia de la
 * conciliación (se redondea para comparar), una escala de CSS, la coma fija
 * de los CSV (D99), el monto en texto que se manda a la base, las
 * coordenadas de un local (la base guarda seis decimales), el avance de la
 * descarga del traductor (se redondea a entero antes de la frase) y los
 * textos de la IA que son espejo de la Edge Function (pendiente, hallazgo
 * nuevo del frente: el correo dice «1.20 USD»).
 */
const TO_FIXED_OK = [
  join("components", "admin", "accounting", "ReconciliationPanel.tsx"),
  join("components", "public", "guided", "BurgerLayers.tsx"),
  join("lib", "csv-pure.ts"),
  join("lib", "money-pure.ts"),
  join("lib", "services", "branches.ts"),
  join("lib", "translate", "use-translator.ts"),
  join("lib", "ai", "budget.ts"),
  join("lib", "ai", "notice.ts"),
];

/** El cuerpo del issue de GitHub del vigilante: texto en español para el desarrollador. */
const TO_LOCALE_OK = [join("lib", "legal-watch-issue-pure.ts")];

/**
 * Los «%» de CSS que no se muestran: el desplazamiento del carrusel de la
 * portada, en % del ancho de su pista (D112, hallazgo 99). Lo sumó la
 * integración del lote 4 (D109).
 */
const CSS_PERCENT_OK = [join("lib", "home-categories.ts")];

/**
 * Los `Intl.NumberFormat` fuera de `lib/format.ts`: la frase de compras de la
 * IA (en español, espejo de la Edge Function) y el tope de factura, que
 * espeja el mensaje SQL de `billing_required_response` (pendiente, hallazgo
 * nuevo del frente).
 */
const NUMBER_FORMAT_OK = [
  FORMATTERS,
  join("lib", "ai", "purchases.ts"),
  join("lib", "billing-rule-pure.ts"),
];

describe("Nadie formatea cifras ni fechas a mano (D109)", () => {
  const files = [...sources("app"), ...sources("components"), ...sources("lib")];
  const offenders = (re: RegExp, allowed: string[] = []) =>
    files.filter((f) => !allowed.includes(f) && re.test(readFileSync(f, "utf8")));

  it("ni toFixed, ni toLocale*, ni un Intl.NumberFormat propio", () => {
    expect(offenders(/\.toFixed\(/, TO_FIXED_OK)).toEqual([]);
    expect(offenders(/\.toLocale(String|DateString|TimeString)\(/, TO_LOCALE_OK)).toEqual(
      []
    );
    expect(offenders(/new Intl\.NumberFormat\(/, NUMBER_FORMAT_OK)).toEqual([]);
  });

  it("ni un Intl.DateTimeFormat propio, salvo las claves ISO (en-CA) que no se muestran", () => {
    expect(offenders(/new Intl\.DateTimeFormat\((?!"en-CA")/, [FORMATTERS])).toEqual([]);
  });

  it("ni un «%» pegado a una cifra interpolada, ni «350g»", () => {
    // `formatPercent` es quien pone el signo: su línea no cuenta.
    const lines = (re: RegExp, allowed: string[] = []) =>
      files
        .filter((f) => f !== FORMATTERS && !allowed.includes(f))
        .flatMap((f) =>
          readFileSync(f, "utf8")
            .split("\n")
            .filter(
              (l) =>
                re.test(l) &&
                // Lo que no es texto: un tamaño o un color de CSS y un patrón de `ilike`.
                !/(width|left|height|top|translate[XY]?)\s*[:(]|color-mix\(|\.ilike\(/.test(
                  l
                )
            )
            .map((l) => `${f}: ${l.trim()}`)
        );
    expect(lines(/\}\s?%(?![\]\w])/, CSS_PERCENT_OK)).toEqual([]);
    expect(lines(/\}(g|kg|km|ml)\b/)).toEqual([]);
  });

  it("en español, el «%» de una frase va tras el mismo espacio que no se corta de formatPercent", () => {
    // «94,0 %» y «{pct} % de la meta» con U+00A0: la cifra no queda al final
    // de una línea y su signo en la siguiente.
    // Falla con un espacio normal («{pct} %») y con el signo pegado («100%»).
    const es = readFileSync(join("messages", "es.json"), "utf8");
    const loose = es
      .split("\n")
      .filter((l) => /[\d}] ?%/.test(l))
      .map((l) => l.trim());
    expect(loose).toEqual([]);
  });
});
