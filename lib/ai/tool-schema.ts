/**
 * Las herramientas del lote en modo estricto (docs/16 §8, arreglo del
 * 2026-10-15). Claude Opus 5.5 no deja forzar la herramienta (`tool_choice`
 * «tool» o «any» devuelve 400): se pide por su nombre en el prompt y se marca
 * `strict: true` para que los argumentos respeten el esquema. El modo
 * estricto solo admite un subconjunto de JSON Schema: todo objeto lleva
 * `additionalProperties: false` y no hay mínimos, máximos, largos de texto,
 * patrones ni tamaños de lista (salvo `minItems` 0 o 1). Lo que no admite se
 * quita del esquema que viaja, se anuncia en la descripción para que el
 * modelo lo respete y se comprueba aquí contra el esquema original
 * (`schemaProblems`, el B7 de `ai/rubric.md`), después de corregir las
 * mayúsculas de los valores de lista (`normalizeEnums`).
 */
import type { AiTool } from "./provider.ts";

/** Lo que usan de JSON Schema las herramientas del lote. */
export interface JsonSchema {
  type?: string | readonly string[];
  description?: string;
  enum?: readonly unknown[];
  const?: unknown;
  properties?: Readonly<Record<string, JsonSchema>>;
  required?: readonly string[];
  additionalProperties?: boolean | JsonSchema;
  items?: JsonSchema;
  anyOf?: readonly JsonSchema[];
  allOf?: readonly JsonSchema[];
  minItems?: number;
  maxItems?: number;
  uniqueItems?: boolean;
  minimum?: number;
  maximum?: number;
  exclusiveMinimum?: number;
  exclusiveMaximum?: number;
  multipleOf?: number;
  minLength?: number;
  maxLength?: number;
  pattern?: string;
  [keyword: string]: unknown;
}

/** Lo que el modo estricto rechaza (400), con cómo se anuncia en la descripción. */
const UNSUPPORTED: Partial<Record<string, (value: unknown) => string>> = {
  minimum: (v) => `mínimo ${v}`,
  maximum: (v) => `máximo ${v}`,
  exclusiveMinimum: (v) => `mayor que ${v}`,
  exclusiveMaximum: (v) => `menor que ${v}`,
  multipleOf: (v) => `múltiplo de ${v}`,
  minLength: (v) => (v === 1 ? "no vacío" : `al menos ${v} caracteres`),
  maxLength: (v) => `hasta ${v} caracteres`,
  minItems: (v) => `al menos ${v} elementos`,
  maxItems: (v) => `hasta ${v} elementos`,
  uniqueItems: () => "sin repetidos",
  // Los patrones simples se admiten, los complejos dan 400: se validan aquí.
  pattern: (v) => `con el formato ${v}`,
};
/** `minItems` sí se admite con 0 o 1 (documentación de salidas estructuradas). */
const MAX_STRICT_MIN_ITEMS = 1;
/** Margen para comparar decimales en `multipleOf`. */
const FLOAT_TOLERANCE = 1e-9;

const typesOf = (s: JsonSchema): readonly string[] =>
  s.type === undefined ? [] : typeof s.type === "string" ? [s.type] : s.type;

const isObjectSchema = (s: JsonSchema) =>
  typesOf(s).includes("object") || s.properties !== undefined;

/** El esquema que admite el modo estricto: sin lo no admitido y con `additionalProperties: false` en cada objeto. */
export function strictSchema(schema: JsonSchema): JsonSchema {
  const out: JsonSchema = {};
  const notes: string[] = [];
  for (const [key, value] of Object.entries(schema)) {
    const note = UNSUPPORTED[key];
    if (note && !(key === "minItems" && Number(value) <= MAX_STRICT_MIN_ITEMS)) {
      notes.push(note(value));
      continue;
    }
    out[key] = value;
  }
  if (schema.properties) {
    out.properties = Object.fromEntries(
      Object.entries(schema.properties).map(([key, sub]) => [key, strictSchema(sub)])
    );
  }
  if (schema.items) out.items = strictSchema(schema.items);
  if (schema.anyOf) out.anyOf = schema.anyOf.map(strictSchema);
  if (schema.allOf) out.allOf = schema.allOf.map(strictSchema);
  if (isObjectSchema(schema)) out.additionalProperties = false;
  if (notes.length) {
    out.description = [schema.description, `(${notes.join("; ")})`]
      .filter(Boolean)
      .join(" ");
  }
  return out;
}

/** La herramienta tal como viaja a la API: esquema estricto y `strict: true`. */
export function toolDefinition(tool: AiTool) {
  return {
    name: tool.name,
    description: tool.description,
    input_schema: strictSchema(tool.inputSchema),
    strict: true,
  };
}

const TYPE_CHECKS: Partial<Record<string, (v: unknown) => boolean>> = {
  string: (v) => typeof v === "string",
  number: (v) => typeof v === "number" && Number.isFinite(v),
  integer: (v) => Number.isInteger(v),
  boolean: (v) => typeof v === "boolean",
  null: (v) => v === null,
  array: (v) => Array.isArray(v),
  object: (v) => typeof v === "object" && v !== null && !Array.isArray(v),
};

function textProblems(s: JsonSchema, v: string, path: string): string[] {
  const length = [...v].length;
  return [
    s.minLength !== undefined && length < s.minLength
      ? length === 0
        ? `${path} está vacío`
        : `${path} tiene menos de ${s.minLength} caracteres`
      : "",
    s.maxLength !== undefined && length > s.maxLength
      ? `${path} tiene más de ${s.maxLength} caracteres`
      : "",
    s.pattern !== undefined && !new RegExp(s.pattern, "u").test(v)
      ? `${path} no tiene el formato ${s.pattern}`
      : "",
  ].filter(Boolean);
}

function numberProblems(s: JsonSchema, v: number, path: string): string[] {
  const ratio = s.multipleOf ? v / s.multipleOf : 0;
  return [
    s.minimum !== undefined && v < s.minimum ? `${path} es menor que ${s.minimum}` : "",
    s.maximum !== undefined && v > s.maximum ? `${path} es mayor que ${s.maximum}` : "",
    s.exclusiveMinimum !== undefined && v <= s.exclusiveMinimum
      ? `${path} debe ser mayor que ${s.exclusiveMinimum}`
      : "",
    s.exclusiveMaximum !== undefined && v >= s.exclusiveMaximum
      ? `${path} debe ser menor que ${s.exclusiveMaximum}`
      : "",
    Math.abs(ratio - Math.round(ratio)) > FLOAT_TOLERANCE
      ? `${path} no es múltiplo de ${s.multipleOf}`
      : "",
  ].filter(Boolean);
}

function listProblems(s: JsonSchema, v: unknown[], path: string): string[] {
  const own = [
    s.minItems !== undefined && v.length < s.minItems
      ? `${path} tiene ${v.length} elementos y deben ser al menos ${s.minItems}`
      : "",
    s.maxItems !== undefined && v.length > s.maxItems
      ? `${path} tiene ${v.length} elementos y deben ser hasta ${s.maxItems}`
      : "",
    s.uniqueItems && new Set(v.map((x) => JSON.stringify(x))).size !== v.length
      ? `${path} tiene elementos repetidos`
      : "",
  ].filter(Boolean);
  const items = s.items;
  if (!items) return own;
  return [...own, ...v.flatMap((x, i) => schemaProblems(items, x, `${path}[${i}]`))];
}

function objectProblems(
  s: JsonSchema,
  v: Record<string, unknown>,
  path: string
): string[] {
  const props = s.properties ?? {};
  const missing = (s.required ?? [])
    .filter((key) => !Object.hasOwn(v, key))
    .map((key) => `falta ${path}.${key}`);
  const extra =
    s.additionalProperties === false
      ? Object.keys(v)
          .filter((key) => !Object.hasOwn(props, key))
          .map((key) => `${path}.${key} no está en el esquema`)
      : [];
  const nested = Object.entries(props).flatMap(([key, sub]) =>
    Object.hasOwn(v, key) ? schemaProblems(sub, v[key], `${path}.${key}`) : []
  );
  return [...missing, ...extra, ...nested];
}

/** El valor de la lista (`enum`) o fijo (`const`) que coincide con `value` sin mirar mayúsculas. */
function allowedSpelling(s: JsonSchema, value: string): string | undefined {
  const allowed = [...(s.enum ?? []), ...("const" in s ? [s.const] : [])];
  if (allowed.includes(value)) return value;
  const lower = value.toLowerCase();
  return allowed.find(
    (a): a is string => typeof a === "string" && a.toLowerCase() === lower
  );
}

/**
 * Corrige las mayúsculas de los valores de lista (`enum`) y fijos (`const`)
 * según el esquema original, antes de validar: el modo estricto no garantiza
 * las mayúsculas de esos valores (documentación de salidas estructuradas), y
 * un «Mostrar» en vez de «mostrar» costaría un reintento entero o dejaría
 * fuera un veredicto o una propuesta. Devuelve una copia; lo demás no cambia.
 */
export function normalizeEnums(schema: JsonSchema, value: unknown): unknown {
  if (schema.anyOf) {
    for (const option of schema.anyOf) {
      const fixed = normalizeEnums(option, value);
      if (!schemaProblems(option, fixed).length) return fixed;
    }
    return value;
  }
  const merged = (schema.allOf ?? []).reduce(
    (v: unknown, part) => normalizeEnums(part, v),
    value
  );
  if (typeof merged === "string") return allowedSpelling(schema, merged) ?? merged;
  if (Array.isArray(merged)) {
    const items = schema.items;
    return items ? merged.map((x) => normalizeEnums(items, x)) : merged;
  }
  if (merged !== null && typeof merged === "object") {
    const props = schema.properties ?? {};
    return Object.fromEntries(
      Object.entries(merged).map(([key, v]) => [
        key,
        Object.hasOwn(props, key) ? normalizeEnums(props[key], v) : v,
      ])
    );
  }
  return merged;
}

/** Qué incumple `value` del esquema original (vacío si lo cumple). */
export function schemaProblems(
  schema: JsonSchema,
  value: unknown,
  path = "entrada"
): string[] {
  if (schema.anyOf && !schema.anyOf.some((s) => !schemaProblems(s, value, path).length))
    return [`${path} no cumple ninguna de sus opciones`];
  const allOf = (schema.allOf ?? []).flatMap((s) => schemaProblems(s, value, path));
  if (allOf.length) return allOf;
  const types = typesOf(schema);
  if (types.length && !types.some((t) => TYPE_CHECKS[t]?.(value)))
    return [`${path} debe ser ${types.join(" o ")}`];
  if (schema.enum && !schema.enum.includes(value))
    return [`${path} no es un valor permitido`];
  if ("const" in schema && schema.const !== value) return [`${path} no es el valor fijo`];
  if (typeof value === "string") return textProblems(schema, value, path);
  if (typeof value === "number") return numberProblems(schema, value, path);
  if (Array.isArray(value)) return listProblems(schema, value, path);
  if (value !== null && typeof value === "object")
    return objectProblems(schema, value as Record<string, unknown>, path);
  return [];
}
