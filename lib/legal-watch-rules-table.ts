/**
 * La tabla de reglas del vigilante normativo (G08; vigilancia-normativa.md
 * §2): qué palabras, juntas, dicen que una norma cambia un parámetro legal
 * (G07) y dónde está el valor que sugiere (nunca una IA). El motor que las
 * aplica está en `legal-watch-rules.ts`. Sobre texto ya normalizado
 * (`normalizeText`). Lo usa Node directo: solo importaciones relativas.
 */
import type { Severity } from "./legal-watch-pure.ts";

/** Una regla: su tema, las claves de G07 que toca y cómo se reconoce. */
export interface Rule {
  id: string;
  topic: string;
  kind: "new_norm" | "formula_change";
  severity: Severity;
  keys: string[];
  /** La clave a la que se refiere el valor sugerido (por defecto, la primera). */
  valueKey?: string;
  title: string;
  /** Todas aparecen a menos de NEAR caracteres de la primera (el ancla). */
  all: RegExp[];
  /** El valor sugerido, después del ancla. */
  value?: RegExp;
  /** Si esto aparece entre el ancla y el valor, ese valor es de otra cosa. */
  valueNot?: RegExp;
  /** Sin valor no es una detección (el SBU usado como unidad de una tasa no lo es). */
  requireValue?: boolean;
  /** Si el texto justo antes del ancla dice esto, no es el ancla («2 % del SBU»). */
  anchorNot?: RegExp;
  /** La fecha concreta que rige (un feriado que se traslada), no el 1 de enero. */
  dated?: boolean;
  /** El ámbito de las claves (por defecto, todo el país). */
  scope?: string;
  provisional?: boolean;
}

const VERB = /\b(?:FIJA|FIJAR|FIJASE|ESTABLECE|ESTABLECER|ESTABLECESE|DETERMINA)\b/;
/** Un monto en dólares como lo escribe una norma de Ecuador. */
export const MONEY = /(?:US\$|USD)\s*(\d{1,3}(?:\.\d{3})*,\d{2})/;

/** Las reglas, de docs/investigacion/gerencia/vigilancia-normativa.md §2. */
export const RULES: readonly Rule[] = [
  {
    id: "sbu_fija",
    topic: "sbu",
    kind: "new_norm",
    severity: "high",
    keys: ["sbu"],
    title: "Salario básico unificado",
    all: [
      /\bSALARIO BASICO UNIFICADO\b/,
      /(?:PARA EL ANO|A PARTIR DEL 1 DE ENERO DE) 20\d{2}\b/,
      VERB,
    ],
    value: MONEY,
    // Una tasa, una multa o un arancel «en SBU» no fija el SBU.
    requireValue: true,
    anchorNot: /(?:%|POR CIENTO|EQUIVALENTE|\bVECES\b|\bMULTA\b|\bTASA\b)[^.]{0,40}$/,
  },
  {
    id: "ir_tabla",
    topic: "ir",
    kind: "new_norm",
    severity: "high",
    keys: ["ir_table", "ir_basic_fraction"],
    valueKey: "ir_basic_fraction",
    title: "Tabla del impuesto a la renta de personas naturales",
    all: [/\bFRACCION BASICA\b/, /\bEXCESO HASTA\b/, /IMPUESTO A LA RENTA/],
    // La fracción básica: el primer tramo, de 0 (o «-») hasta este valor.
    value:
      /EXCESO HASTA[\s\S]{0,300}?(?:\b0(?:,00)?|\s-)\s+(\d{1,3}(?:\.\d{3})+(?:,\d{2})?)/,
  },
  {
    id: "iess_tasas",
    topic: "iess",
    kind: "new_norm",
    severity: "high",
    keys: ["iess_personal_pct", "iess_employer_pct"],
    title: "Tasas de aportación al IESS",
    all: [
      /CONSEJO DIRECTIVO DEL INSTITUTO ECUATORIANO DE SEGURIDAD SOCIAL/,
      /\b(?:APORTACION|APORTACIONES|TASA|TASAS|PRIMA)\b/,
    ],
  },
  {
    id: "iece_secap",
    topic: "iece_secap",
    kind: "new_norm",
    severity: "high",
    keys: ["iece_pct", "secap_pct"],
    title: "Aportes al IECE y al SECAP",
    all: [
      /\b(?:SECAP|IECE)\b/,
      /\b(?:APORTE|CONTRIBUCION)\b/,
      /\b(?:REFORMA|DEROGA|FIJA|ESTABLECE)\b/,
    ],
  },
  {
    id: "feriados_decreto",
    topic: "feriados",
    kind: "new_norm",
    severity: "medium",
    keys: ["holidays"],
    title: "Feriados y días de descanso obligatorio",
    all: [/\bDECRETO EJECUTIVO\b/, /DESCANSO OBLIGATORIO|\bFERIADO|\bTRASLAD/],
    dated: true,
  },
  {
    id: "iva_feriado",
    topic: "iva",
    kind: "new_norm",
    severity: "info",
    keys: [],
    title: "Tarifa del IVA en feriados (va en Configuración → Facturación)",
    all: [
      /IMPUESTO AL VALOR AGREGADO|\bIVA\b/,
      /\b8 ?%|OCHO POR CIENTO/,
      /FERIADO|TURISMO/,
    ],
    dated: true,
  },
  {
    id: "decimo_cuarto",
    topic: "decimo_cuarto",
    kind: "new_norm",
    severity: "medium",
    keys: ["d14_period_start_month"],
    title: "Calendario del décimo cuarto",
    all: [
      /DECIMO CUARTO/,
      /\b(?:CALENDARIO|REGION|REGIMEN|PERIODO)\b/,
      /\b(?:ACUERDO|REFORMA|ESTABLECE)\b/,
    ],
  },
  {
    id: "sectoriales",
    topic: "sectoriales",
    kind: "new_norm",
    severity: "high",
    keys: [],
    title: "Salarios mínimos sectoriales (turismo y alimentación)",
    all: [/SALARIOS? MINIMOS? SECTORIALES|SALARIOS SECTORIALES/, /\b20\d{2}\b/, VERB],
  },
  {
    id: "ipceg",
    topic: "ipceg",
    kind: "new_norm",
    severity: "medium",
    keys: ["ipceg_index"],
    scope: "EC-insular",
    title:
      "Índice de precios de Galápagos (IPCEG, tope de gastos personales en la región insular)",
    all: [
      /\bIPCEG\b|INDICE DE PRECIOS AL CONSUMIDOR ESPECIAL DE GALAPAGOS/,
      /GALAPAGOS|\bINDICE\b/,
    ],
  },
  {
    id: "salario_digno",
    topic: "salario_digno",
    kind: "new_norm",
    severity: "medium",
    keys: ["dignified_wage"],
    title: "Salario digno",
    all: [/\bSALARIO DIGNO\b/, VERB],
    value: MONEY,
  },
  {
    id: "canasta_inec",
    topic: "canasta",
    kind: "new_norm",
    severity: "medium",
    keys: ["family_basket"],
    title: "Canasta familiar básica (INEC)",
    all: [/\bCFBC\b|CANASTA FAMILIAR BASICA/, /COSTO DE/],
    value: /COSTO DE\s*(?:US\$|USD)?\s*(\d{1,3}(?:\.\d{3})*,\d{2})/,
    // La canasta de alimentos es otra (la familiar es la que usa el SRI).
    valueNot: /ALIMENTOS/,
    provisional: true,
  },
  {
    id: "jornada",
    topic: "jornada",
    kind: "formula_change",
    severity: "high",
    keys: [
      "supplementary_pct",
      "extraordinary_pct",
      "night_surcharge_pct",
      "daily_hours",
      "weekly_hours",
    ],
    title: "Reforma de la jornada o de las horas extra",
    all: [
      /LEY ORGANICA REFORMATORIA/,
      /CODIGO DEL TRABAJO/,
      /HORAS SUPLEMENTARIAS|HORAS EXTRAORDINARIAS|\bJORNADA\b/,
    ],
  },
  {
    id: "discapacidad",
    topic: "discapacidad",
    kind: "formula_change",
    severity: "medium",
    keys: [],
    title: "Reglamento sobre discapacidades",
    all: [/\bDISCAPACIDAD/, /\bREGLAMENTO\b/],
  },
  {
    id: "datos_personales",
    topic: "proteccion_datos",
    kind: "new_norm",
    severity: "medium",
    keys: [],
    title: "Protección de datos personales",
    all: [/PROTECCION DE DATOS PERSONALES/, /\b(?:REGLAMENTO|REFORMA)\b/],
  },
  {
    id: "ciberseguridad",
    topic: "ciberseguridad",
    kind: "new_norm",
    severity: "info",
    keys: [],
    title: "Ciberseguridad",
    all: [/\bCIBERSEGURIDAD\b/, /\bREGLAMENTO\b/],
  },
];

/** Las palabras del SUMARIO (página 1) que hacen que valga la pena leer el resto. */
export const SUMMARY_WORDS =
  /SALARIO|IMPUESTO A LA RENTA|SEGURIDAD SOCIAL|\bIESS\b|TRABAJO|DECRETO|CANASTA|SECAP|IECE|DATOS PERSONALES|DISCAPACIDAD|FERIADO|RENTAS INTERNAS|CIBERSEGURIDAD|SECTORIAL|GALAPAGOS|IPCEG/;
