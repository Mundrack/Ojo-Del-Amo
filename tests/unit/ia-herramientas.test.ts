import { describe, expect, it } from "vitest";
import { BRIEF_TOOL, REWRITE_TOOL } from "@/lib/ai/schemas";
import { SCRIPT_TOOL } from "@/lib/ai/script-schema";
import {
  normalizeEnums,
  schemaProblems,
  strictSchema,
  toolDefinition,
  type JsonSchema,
} from "@/lib/ai/tool-schema";
import { CRITIC_TOOL } from "@/lib/ai/verdict-schema";

/**
 * Las herramientas en modo estricto (docs/16 §8, arreglo del 2026-10-15):
 * al esquema que viaja a la API se le quita lo que el modo estricto no
 * admite y cada objeto lleva `additionalProperties: false`; la respuesta se
 * comprueba contra el esquema original.
 */
const NOT_STRICT = [
  "minimum",
  "maximum",
  "exclusiveMinimum",
  "exclusiveMaximum",
  "multipleOf",
  "minLength",
  "maxLength",
  "maxItems",
  "uniqueItems",
  "pattern",
];
const TOOLS = [BRIEF_TOOL, REWRITE_TOOL, CRITIC_TOOL, SCRIPT_TOOL];

/** Recorre un esquema y devuelve cada nodo con su ruta. */
function nodes(schema: JsonSchema, path = "raíz"): [string, JsonSchema][] {
  const children = [
    ...Object.entries(schema.properties ?? {}).map(([k, s]) => nodes(s, `${path}.${k}`)),
    ...(schema.items ? [nodes(schema.items, `${path}[]`)] : []),
    ...(schema.anyOf ?? []).map((s, i) => nodes(s, `${path}|${i}`)),
  ];
  return [[path, schema], ...children.flat()];
}

const OK_BLOCKERS = { B2: true, B3: true, B4: true, B5: true, B6: true };
const verdict = (extra: Record<string, unknown> = {}) => ({
  index: 0,
  blockers: OK_BLOCKERS,
  total: 8,
  fixes: [],
  verdict: "mostrar",
  ...extra,
});

describe("el esquema estricto que viaja a la API", () => {
  it("ningún esquema lleva lo que el modo estricto rechaza y todo objeto cierra sus propiedades", () => {
    for (const tool of TOOLS) {
      for (const [path, node] of nodes(strictSchema(tool.inputSchema))) {
        const where = `${tool.name} ${path}`;
        for (const key of NOT_STRICT)
          expect(node[key], `${where}.${key}`).toBeUndefined();
        expect(node.minItems ?? 0, where).toBeLessThanOrEqual(1);
        if (node.type === "object") expect(node.additionalProperties, where).toBe(false);
      }
    }
  });

  it("lo quitado se anuncia en la descripción y el esquema original no cambia", () => {
    const strict = strictSchema(CRITIC_TOOL.inputSchema);
    const item = strict.properties!.verdicts.items!;
    expect(item.properties!.total).toEqual({
      type: "integer",
      description: "(mínimo 0; máximo 10)",
    });
    expect(item.properties!.blockers.additionalProperties).toBe(false);
    expect(
      CRITIC_TOOL.inputSchema.properties!.verdicts.items!.properties!.total.maximum
    ).toBe(10);
    const brief = strictSchema(BRIEF_TOOL.inputSchema).properties!;
    expect(brief.summary_3_lines).toEqual({
      type: "array",
      items: { type: "string", description: "(hasta 180 caracteres)" },
      description: "(al menos 3 elementos; hasta 3 elementos)",
    });
    expect(brief.proposals.description).toBe("(al menos 3 elementos; hasta 5 elementos)");
    // Los largos de la base se anuncian en la descripción de cada texto.
    const proposal = brief.proposals.items!.properties!;
    expect(proposal.best_time.description).toBe(
      "Día y franja, en pocas palabras. (hasta 60 caracteres)"
    );
    expect(proposal.title.description).toBe("No vacío. (hasta 200 caracteres)");
    expect(proposal.hook.description).toBe("(hasta 300 caracteres)");
    expect(strictSchema(SCRIPT_TOOL.inputSchema).properties!.caption.description).toBe(
      "(hasta 2200 caracteres)"
    );
  });

  it("se queda lo que sí admite: minItems 0 o 1, enum y la unión con null", () => {
    const proposal = strictSchema(BRIEF_TOOL.inputSchema).properties!.proposals.items!;
    expect(proposal.properties!.evidence.minItems).toBe(1);
    expect(proposal.properties!.evidence.items!.properties!.metric.enum).toEqual([
      "comments",
      "likes",
      "views",
      "engagement",
    ]);
    expect(proposal.properties!.menu_item.type).toEqual(["string", "null"]);
    expect(strictSchema(SCRIPT_TOOL.inputSchema).properties!.scenes.minItems).toBe(1);
  });

  it("también en ramas anyOf, patrones y listas sin repetidos", () => {
    const strict = strictSchema({
      anyOf: [{ type: "object", properties: { a: { type: "string", pattern: "^x+$" } } }],
      uniqueItems: true,
      description: "Lista",
    });
    expect(strict.description).toBe("Lista (sin repetidos)");
    expect(strict.anyOf![0].additionalProperties).toBe(false);
    expect(strict.anyOf![0].properties!.a).toEqual({
      type: "string",
      description: "(con el formato ^x+$)",
    });
  });

  it("la herramienta viaja con strict: true", () => {
    expect(toolDefinition(CRITIC_TOOL)).toMatchObject({
      name: CRITIC_TOOL.name,
      description: CRITIC_TOOL.description,
      strict: true,
    });
  });
});

describe("la respuesta se comprueba contra el esquema original", () => {
  it("una respuesta válida no tiene problemas", () => {
    expect(schemaProblems(CRITIC_TOOL.inputSchema, { verdicts: [verdict()] })).toEqual(
      []
    );
  });

  it("encuentra lo que el modo estricto no garantiza: rangos, tamaños y largos", () => {
    expect(
      schemaProblems(CRITIC_TOOL.inputSchema, { verdicts: [verdict({ total: 11 })] })
    ).toEqual(["entrada.verdicts[0].total es mayor que 10"]);
    // Los largos de texto del lote se anuncian pero no rechazan la respuesta
    // (se recortan al guardar): una línea de 181 caracteres no es un problema.
    expect(
      schemaProblems(BRIEF_TOOL.inputSchema, {
        summary_3_lines: ["a", "b", "x".repeat(181)],
        patterns: [],
        proposals: [],
        data_quality_note: "",
      })
    ).toEqual(["entrada.proposals tiene 0 elementos y deben ser al menos 3"]);
    expect(schemaProblems({ type: "string", maxLength: 3 }, "abcd")).toEqual([
      "entrada tiene más de 3 caracteres",
    ]);
    expect(
      schemaProblems(SCRIPT_TOOL.inputSchema, {
        scenes: [],
        caption: "",
        hashtags: [],
        duration_s: 900,
        // B8.4: dos prompts de imagen, no tres.
        image_prompts: [
          { scene_index: 0, prompt: "a" },
          { scene_index: 0, prompt: "b" },
        ],
        video_prompt: "v",
      })
    ).toEqual([
      "entrada.scenes tiene 0 elementos y deben ser al menos 1",
      "entrada.duration_s es mayor que 600",
      "entrada.image_prompts tiene 2 elementos y deben ser al menos 3",
    ]);
  });

  it("y también tipos, campos que faltan y valores fuera de la lista", () => {
    expect(schemaProblems(CRITIC_TOOL.inputSchema, null)).toEqual([
      "entrada debe ser object",
    ]);
    const { verdict: _missing, ...partial } = verdict();
    expect(
      schemaProblems(CRITIC_TOOL.inputSchema, {
        verdicts: [partial, verdict({ verdict: "quizás", total: 7.5 })],
      })
    ).toEqual([
      "falta entrada.verdicts[0].verdict",
      "entrada.verdicts[1].total debe ser integer",
      "entrada.verdicts[1].verdict no es un valor permitido",
    ]);
  });

  it("valida las palabras que se quitan aunque hoy no se usen", () => {
    const schema: JsonSchema = {
      type: "array",
      uniqueItems: true,
      items: {
        anyOf: [
          { type: "string", pattern: "^p\\d+$", minLength: 3 },
          { type: "number", exclusiveMinimum: 0, multipleOf: 0.5 },
        ],
      },
    };
    expect(schemaProblems(schema, ["p01", 1.5])).toEqual([]);
    expect(schemaProblems(schema, ["p01", "p01"])).toEqual([
      "entrada tiene elementos repetidos",
    ]);
    expect(schemaProblems(schema, ["p1", 0.3])).toEqual([
      "entrada[0] no cumple ninguna de sus opciones",
      "entrada[1] no cumple ninguna de sus opciones",
    ]);
    expect(schemaProblems({ const: "fijo" }, "otro")).toEqual([
      "entrada no es el valor fijo",
    ]);
  });
});

describe("las mayúsculas de los valores de lista se corrigen antes de validar", () => {
  it("un «Mostrar» o un «Comments» vuelven a la forma del esquema y la respuesta vale", () => {
    const shouted = {
      verdicts: [
        verdict({ verdict: "Mostrar" }),
        verdict({ index: 1, verdict: "REESCRIBIR" }),
      ],
    };
    const fixed = normalizeEnums(CRITIC_TOOL.inputSchema, shouted) as {
      verdicts: { verdict: string }[];
    };
    expect(fixed.verdicts.map((v) => v.verdict)).toEqual(["mostrar", "reescribir"]);
    expect(schemaProblems(CRITIC_TOOL.inputSchema, fixed)).toEqual([]);
    // El original no cambia.
    expect(shouted.verdicts[0].verdict).toBe("Mostrar");
    const evidence = { post_ref: "p01", metric: "Comments", value: 3 };
    const schema =
      BRIEF_TOOL.inputSchema.properties!.proposals.items!.properties!.evidence;
    expect(normalizeEnums(schema, [evidence])).toEqual([
      { ...evidence, metric: "comments" },
    ]);
  });

  it("lo que no es de una lista, o no coincide con ninguno, queda igual", () => {
    expect(normalizeEnums({ type: "string" }, "Hola")).toBe("Hola");
    const quizas = { verdicts: [verdict({ verdict: "Quizás" })] };
    expect(normalizeEnums(CRITIC_TOOL.inputSchema, quizas)).toEqual(quizas);
    expect(normalizeEnums({ const: "fijo" }, "FIJO")).toBe("fijo");
    expect(normalizeEnums(CRITIC_TOOL.inputSchema, null)).toBeNull();
    const either: JsonSchema = {
      anyOf: [{ type: "number" }, { type: "string", enum: ["bajo", "alto"] }],
    };
    expect(normalizeEnums(either, "Alto")).toBe("alto");
    expect(normalizeEnums(either, 3)).toBe(3);
  });
});
