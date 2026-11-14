/**
 * Informes de la CSP «solo informar» (H32), sin Next ni red. El navegador
 * manda un JSON por violación (`report-uri`, `{"csp-report": {...}}`); aquí se
 * reduce a lo que sirve para decidir y nada que identifique a una persona:
 * directiva, origen bloqueado (o `inline`/`eval`), la ruta de la página y el
 * archivo que la causó, sin parámetros de búsqueda.
 */
export interface CspViolation {
  directive: string;
  /** Origen bloqueado (`https://host`) o la palabra clave (`inline`, `eval`). */
  blocked: string;
  /** Ruta de la página, sin `?…`. */
  page: string;
  /** Archivo y línea del script que la causó, si el navegador lo dice. */
  source: string;
}

type Raw = Record<string, unknown>;
const isRaw = (v: unknown): v is Raw => typeof v === "object" && v !== null;
const text = (v: unknown): string => (typeof v === "string" ? v : "");

/** Solo el origen de una URL, o la palabra tal cual (`inline`, `eval`, `data`). */
function originOrKeyword(value: string): string {
  try {
    const url = new URL(value);
    return url.protocol.startsWith("http") ? url.origin : url.protocol.replace(":", "");
  } catch {
    return value.slice(0, 40);
  }
}

/** Ruta sin consulta ni fragmento. */
function pathOf(value: string): string {
  try {
    return new URL(value).pathname;
  } catch {
    return "";
  }
}

/**
 * Lee el cuerpo de un informe; acepta el formato de `report-uri` y el de la
 * API de Reporting (una lista con `type: "csp-violation"`). Lo que no se
 * entiende se descarta.
 */
export function parseCspReports(body: string): CspViolation[] {
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return [];
  }
  const raw: Raw[] = Array.isArray(parsed)
    ? parsed.filter(isRaw).flatMap((r) => (isRaw(r.body) ? [r.body] : []))
    : isRaw(parsed) && isRaw(parsed["csp-report"])
      ? [parsed["csp-report"]]
      : [];
  return raw.map((r) => {
    const sourceFile = pathOf(text(r["source-file"] ?? r.sourceFile));
    const line = r["line-number"] ?? r.lineNumber;
    return {
      directive: text(
        r["effective-directive"] ?? r.effectiveDirective ?? r["violated-directive"]
      ),
      blocked: originOrKeyword(text(r["blocked-uri"] ?? r.blockedURL)),
      page: pathOf(text(r["document-uri"] ?? r.documentURL)),
      source: sourceFile
        ? `${sourceFile}${typeof line === "number" ? `:${line}` : ""}`
        : "",
    };
  });
}
