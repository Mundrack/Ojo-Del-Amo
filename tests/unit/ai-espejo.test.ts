import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  mirrorFiles,
  MIRRORED_LIB_MODULES,
  MIRRORED_MODULES,
  MIRRORED_TRANSLATE_MODULES,
} from "@/lib/ai/mirror";
import { SKILL_FILES } from "@/lib/ai/skills";
import { SKILL_TEXTS } from "../../supabase/functions/_shared/ai/skills-text";

/**
 * H23b: la Edge Function `ai-weekly` corre en Deno con una copia de los
 * módulos puros de lib/ai y los textos de ai/ empaquetados. Si alguien toca
 * lib/ai o ai/ sin correr `npm run ai:espejo`, esto falla.
 */
const root = process.cwd();

describe("el espejo de lib/ai para la Edge Function", () => {
  it("cada módulo copiado es idéntico al de lib/ai", () => {
    for (const file of mirrorFiles(root)) {
      const target = join(root, file.path);
      expect(existsSync(target), `${file.path} no existe: npm run ai:espejo`).toBe(true);
      expect(
        readFileSync(target, "utf8"),
        `${file.path} está viejo: npm run ai:espejo`
      ).toBe(file.content);
    }
  });

  it("los módulos espejados no dependen de Node ni de la app", () => {
    // B7.2: de afuera de lib/ai solo se importan los de lib/translate que
    // también van al espejo (a _shared/translate/: `../translate/…` vale igual).
    const mirroredTranslate = new Set<string>(MIRRORED_TRANSLATE_MODULES);
    const importsOf = (source: string) =>
      [...source.matchAll(/from "([^"]+)"/g)].map((m) => m[1]);
    for (const name of MIRRORED_MODULES) {
      const source = readFileSync(join(root, "lib", "ai", `${name}.ts`), "utf8");
      const foreign = importsOf(source).filter((spec) => {
        const own = /^\.\.\/translate\/([a-z-]+)\.ts$/.exec(spec);
        return own ? !mirroredTranslate.has(own[1]) : /^(node:|@\/|\.\.\/)/.test(spec);
      });
      expect(foreign, `${name}.ts importa algo que Deno no tendrá`).toEqual([]);
    }
    // B8.6: los de lib que van a _shared/ no importan nada.
    for (const name of MIRRORED_LIB_MODULES)
      expect(
        importsOf(readFileSync(join(root, "lib", `${name}.ts`), "utf8")),
        `lib/${name}.ts importa algo que Deno no tendrá`
      ).toEqual([]);
    for (const name of MIRRORED_TRANSLATE_MODULES) {
      const source = readFileSync(join(root, "lib", "translate", `${name}.ts`), "utf8");
      for (const spec of importsOf(source))
        expect(
          mirroredTranslate.has(/^\.\/([a-z-]+)\.ts$/.exec(spec)?.[1] ?? ""),
          `lib/translate/${name}.ts importa ${spec}, que no va al espejo`
        ).toBe(true);
    }
  });

  it("los textos empaquetados son los de ai/", () => {
    for (const [key, parts] of Object.entries(SKILL_FILES)) {
      expect(SKILL_TEXTS[key as keyof typeof SKILL_TEXTS]).toBe(
        readFileSync(join(root, "ai", ...parts), "utf8")
      );
    }
  });
});
