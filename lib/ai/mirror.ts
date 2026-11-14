/**
 * El espejo de `lib/ai` para las Edge Functions `ai-weekly`, `translate` y
 * `ai-media` (H23b, B7.2, B8.6; docs/16 §8): corren en Deno sin ver el resto
 * del repo, así que los módulos puros se copian a
 * `supabase/functions/_shared/ai/` (y los de `lib/translate` que usan, a
 * `_shared/translate/`, para que las importaciones `../translate/…` valgan
 * igual; los de `lib` que usa una función, a `_shared/`), los textos de `ai/` se
 * empaquetan en `skills-text.ts` y los glosarios de messages, en
 * `translate-glossary.ts`: los alérgenos de la carta (B7.2) y, para los
 * textos de la interfaz (B7.6), los términos fijos de la 8.5 con los
 * alérgenos. `scripts/espejar-ai.mjs` escribe el espejo y
 * `tests/unit/ai-espejo.test.ts` falla si quedó viejo.
 */
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { termGlossary } from "../translate/glossary-pure.ts";
import { allergenGlossary } from "../translate/review-pure.ts";
import { SKILL_FILES } from "./skills.ts";
import { TRANSLATE_TARGETS, translationGlossary } from "./translate.ts";
import { TEXT_TARGETS, type TextsGlossary } from "./translate-texts.ts";

const SHARED_DIR = join("supabase", "functions", "_shared");
const MIRROR_DIR = join(SHARED_DIR, "ai");

/** Los módulos de `lib/ai` sin `node:` ni Supabase: corren igual en Deno. */
export const MIRRORED_MODULES = [
  "anthropic",
  "brief",
  "budget",
  "competitors",
  "critic",
  "gemini",
  "ledger",
  "media-rules",
  "models",
  "notice",
  "payload",
  "privacy",
  "proposal-rows",
  "provider",
  "purchases",
  "run-io",
  "run-step",
  "schemas",
  "script-schema",
  "scripts",
  "simulated",
  "skills-pure",
  "step-reply",
  "step-types",
  "text-limits",
  "tool-schema",
  "translate",
  "translate-reply",
  "translate-texts",
  "translate-texts-reply",
  "variant",
  "verdict-schema",
  "week-result",
  "weekly",
] as const;

/**
 * Los módulos de `lib` que usan las Edge Functions (B8.6: la ruta de la foto
 * del plato en el bucket de la carta, para `ai-media`): puros y sin
 * importaciones; van a `_shared/`.
 */
export const MIRRORED_LIB_MODULES = ["menu-images"] as const;

/** Los módulos de `lib/translate` que usan los espejados (B7.2): puros y sin dependencias de afuera. */
export const MIRRORED_TRANSLATE_MODULES = [
  "detect-pure",
  "garbled",
  "protect",
  "review-pure",
] as const;

const HEADER =
  "/** Generado por scripts/espejar-ai.mjs desde ai/ (H23b): no editar a mano. */";
const GLOSSARY_HEADER =
  "/** Generado por scripts/espejar-ai.mjs desde messages/*.json (B7.2): no editar a mano. */";

/** Las claves `allergens.*` de messages en español y en los idiomas a los que se traduce. */
function allergensByLocale(root: string): Record<string, Record<string, string>> {
  return Object.fromEntries(
    ["es", ...TRANSLATE_TARGETS].map((l) => {
      const tree = JSON.parse(
        readFileSync(join(root, "messages", `${l}.json`), "utf8")
      ) as {
        allergens?: Record<string, string>;
      };
      return [l, tree.allergens ?? {}];
    })
  );
}

type MessageTree = { [key: string]: string | MessageTree };

function readTree(root: string, locale: string): MessageTree {
  return JSON.parse(readFileSync(join(root, "messages", `${locale}.json`), "utf8"));
}

/** Un árbol de messages aplanado: «a.b» → texto. */
function flatTree(tree: MessageTree, prefix = "", out = new Map<string, string>()) {
  for (const [key, child] of Object.entries(tree)) {
    const path = prefix ? `${prefix}.${key}` : key;
    if (typeof child === "string") out.set(path, child);
    else flatTree(child, path, out);
  }
  return out;
}

/** El glosario de los textos (B7.6): por idioma, los términos ya revisados y los alérgenos. */
function textsGlossary(root: string): TextsGlossary {
  const esTree = readTree(root, "es");
  const es = flatTree(esTree);
  const esAllergens = (esTree.allergens ?? {}) as Record<string, string>;
  return Object.fromEntries(
    TEXT_TARGETS.map((l) => {
      const tree = readTree(root, l);
      const pendingFile = join(root, "messages", "pendientes", `${l}.json`);
      const pending = existsSync(pendingFile)
        ? (JSON.parse(readFileSync(pendingFile, "utf8")) as Record<string, string>)
        : {};
      const allergens = (tree.allergens ?? {}) as Record<string, string>;
      return [
        l,
        [
          ...termGlossary(es, flatTree(tree), pending, l),
          ...allergenGlossary(esAllergens, allergens),
        ],
      ];
    })
  ) as unknown as TextsGlossary;
}

/** Lo que debe haber en el espejo: ruta relativa al repo y contenido exacto. */
export function mirrorFiles(root: string): { path: string; content: string }[] {
  const files = [
    ...MIRRORED_MODULES.map((name) => ({
      path: join(MIRROR_DIR, `${name}.ts`),
      content: readFileSync(join(root, "lib", "ai", `${name}.ts`), "utf8"),
    })),
    ...MIRRORED_TRANSLATE_MODULES.map((name) => ({
      path: join(SHARED_DIR, "translate", `${name}.ts`),
      content: readFileSync(join(root, "lib", "translate", `${name}.ts`), "utf8"),
    })),
    ...MIRRORED_LIB_MODULES.map((name) => ({
      path: join(SHARED_DIR, `${name}.ts`),
      content: readFileSync(join(root, "lib", `${name}.ts`), "utf8"),
    })),
  ];
  const texts = Object.entries(SKILL_FILES).map(
    ([key, parts]) =>
      `  ${key}: ${JSON.stringify(readFileSync(join(root, "ai", ...parts), "utf8"))},`
  );
  files.push({
    path: join(MIRROR_DIR, "skills-text.ts"),
    content: [
      HEADER,
      'import type { SkillTexts } from "./skills-pure.ts";',
      "",
      "export const SKILL_TEXTS: SkillTexts = {",
      ...texts,
      "};",
      "",
    ].join("\n"),
  });
  files.push({
    path: join(MIRROR_DIR, "translate-glossary.ts"),
    content: [
      GLOSSARY_HEADER,
      'import type { TranslateGlossary } from "./translate.ts";',
      'import type { TextsGlossary } from "./translate-texts.ts";',
      "",
      `export const TRANSLATE_GLOSSARY: TranslateGlossary = ${JSON.stringify(
        translationGlossary(allergensByLocale(root))
      )};`,
      "",
      `export const TEXTS_GLOSSARY: TextsGlossary = ${JSON.stringify(textsGlossary(root))};`,
      "",
    ].join("\n"),
  });
  return files;
}
