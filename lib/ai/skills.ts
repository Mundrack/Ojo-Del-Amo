/**
 * Las skills de `ai/` leídas del disco (H22, docs/16 §9): versionadas en el
 * repo, editables por marketing sin tocar código. Solo servidor y scripts;
 * la Edge Function usa los mismos textos empaquetados (`skills-pure.ts`).
 */
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { buildSkills, type Skills, type SkillTexts } from "./skills-pure.ts";

export type { Skills } from "./skills-pure.ts";

/** Dónde vive cada texto dentro de `ai/`. */
export const SKILL_FILES: Record<keyof SkillTexts, string[]> = {
  rubric: ["rubric.md"],
  strategist: ["skills", "content-strategist", "SKILL.md"],
  competitor: ["skills", "competitor-analysis", "SKILL.md"],
  examples: ["examples.md"],
  scripts: ["skills", "short-video-scripts", "SKILL.md"],
  businessProfile: ["business-profile.md"],
};

/** Lee los textos de las skills desde `<root>/ai`. */
export function loadSkillTexts(root: string): SkillTexts {
  const read = (parts: string[]) => readFileSync(join(root, "ai", ...parts), "utf8");
  return {
    rubric: read(SKILL_FILES.rubric),
    strategist: read(SKILL_FILES.strategist),
    competitor: read(SKILL_FILES.competitor),
    examples: read(SKILL_FILES.examples),
    scripts: read(SKILL_FILES.scripts),
    businessProfile: read(SKILL_FILES.businessProfile),
  };
}

/** Carga las skills; `profile` es el perfil del negocio en texto o JSON. */
export function loadSkills(root: string, profile: string): Skills {
  return buildSkills(loadSkillTexts(root), profile);
}
