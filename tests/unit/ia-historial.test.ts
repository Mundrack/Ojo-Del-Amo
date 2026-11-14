import { describe, expect, it } from "vitest";
import { runWeeklyBrief } from "@/lib/ai/brief";
import { createBudget } from "@/lib/ai/budget";
import { STEP_SETTINGS } from "@/lib/ai/models";
import type { BoardPost } from "@/lib/ai/payload";
import {
  fakeProvider,
  type AiProvider,
  type AiRequest,
  type AiTool,
} from "@/lib/ai/provider";
import { runStepTracked, type StepDeps } from "@/lib/ai/run-step";
import {
  BRIEF_TOOL,
  DB_TEXT_LENGTHS,
  REWRITE_TOOL,
  type Proposal,
} from "@/lib/ai/schemas";
import { CRITIC_TOOL } from "@/lib/ai/verdict-schema";
import { prepareWeek, rejectedRow, runWeek, type WeekInput } from "@/lib/ai/weekly";

/**
 * El historial de las propuestas (B8.2, docs/16 §10): cada propuesta lleva el
 * paso que la escribió y su llamada en `ai_runs`; lo que no entra al panel y
 * las originales que se reescribieron van a `ai_save_week` (`rejected`) con
 * lo que mandó la IA, aunque no cumpla el formato. Proveedores simulados:
 * sin red ni costo. Lo que hace la base con eso, en
 * `scripts/sql/verificar-ia-historial.sql`.
 */
const ID_A = "11111111-1111-4111-8111-111111111111";
const ID_B = "22222222-2222-4222-8222-222222222222";
const DISH = "33333333-3333-4333-8333-333333333333";
const post = (id: string, comments: number): BoardPost => ({
  id,
  competitor: "Marca",
  platform: "instagram",
  is_own: false,
  post_type: "video_corto",
  published_at: "2026-10-07T18:00:00+00:00",
  views: 1000,
  likes: 50,
  comments,
  shares: null,
  saves: null,
  topic: "producto",
  hook_type: "pregunta",
  tone: "cercano",
  engagement: 100 + comments,
  is_outlier: false,
  caption_public: "Una publicación pública",
});
const WEEK: WeekInput = {
  week_start: "2026-10-12",
  posts: [post(ID_A, 12), post(ID_B, 3)],
  sales: [{ menu_item_id: DISH, name: "Oveja Negra", units: 9, revenue: 81 }],
  coverage: [],
  profile: null,
  cap: 1,
  spent: 0,
};
const prepared = prepareWeek(WEEK, "perfil de prueba");
const refOf = (id: string) => [...prepared.refs].find(([, p]) => p.id === id)?.[0] ?? "";
const REF_A = refOf(ID_A);
const REF_B = refOf(ID_B);
const SKILLS = { strategist: "estratega", critic: "crítico", scripts: "guiones" };
const OK = { B2: true, B3: true, B4: true, B5: true, B6: true };

const proposal = (ref: string, value: number, title: string): Proposal => ({
  title,
  format: "video_corto",
  pillar: "proceso",
  hook: "Pregunta",
  script_outline: ["a", "b"],
  cta: "¿Con o sin ají?",
  best_time: "viernes 19h",
  effort: "bajo",
  menu_item: "Oveja Negra",
  business_reason: "Plato con margen",
  why: ["porque sí"],
  evidence: [{ post_ref: ref, metric: "comments", value }],
  success_metric: "comentarios",
  // D85 (docs/09): el esquema estricto exige la red y el texto listo para pegar.
  platforms: ["instagram"],
  post_text: "¿Con o sin ají? Cuéntanos en comentarios. #quito",
});
const show = (index: number, total: number) => ({
  index,
  blockers: OK,
  total,
  fixes: [],
  verdict: "mostrar",
});
const rewrite = (index: number, fix: string) => ({
  index,
  blockers: OK,
  total: 4,
  fixes: [fix],
  verdict: "reescribir",
});

/** La reserva de la base, simulada: cada paso recibe su corrida con el nombre del paso. */
function ledger() {
  const held: string[] = [];
  return {
    held,
    reserve: async (hold: { step: string }) => {
      held.push(hold.step);
      return { id: `corrida-${hold.step}` };
    },
  };
}

/** El lote con resumen, crítico, reescritura y su crítico, según el paso. */
function batch(answers: {
  brief: Proposal[];
  critics: unknown[][];
  rewrite?: Proposal[];
}) {
  let critics = 0;
  return fakeProvider((request: AiRequest) => {
    if (request.tool.name === BRIEF_TOOL.name)
      return {
        summary_3_lines: ["a", "b", "c"],
        patterns: [],
        proposals: answers.brief,
        data_quality_note: "",
      };
    if (request.tool.name === REWRITE_TOOL.name)
      return { proposals: answers.rewrite ?? [] };
    if (request.tool.name === CRITIC_TOOL.name)
      return { verdicts: answers.critics[critics++] ?? [] };
    return null;
  });
}

describe("la corrida de cada paso (runStepTracked)", () => {
  it("devuelve la corrida del intento que se aceptó, también en el reintento", async () => {
    const tool: AiTool = {
      name: "entregar_x",
      description: "x",
      inputSchema: {
        type: "object",
        properties: { x: { type: "string" } },
        required: ["x"],
      },
    };
    let calls = 0;
    const provider = fakeProvider(() => (++calls === 1 ? {} : { x: "listo" }));
    const { held, reserve } = ledger();
    const deps: StepDeps = { provider, budget: createBudget(1, 0), reserve };
    const step = await runStepTracked(deps, "resumen", {
      system: "s",
      prompt: "p",
      tool,
      ...STEP_SETTINGS.critic,
    });
    expect(step).toEqual({ output: { x: "listo" }, runId: "corrida-resumen_reintento" });
    expect(held).toEqual(["resumen", "resumen_reintento"]);
    // Sin reserva (la evaluación, las pruebas) no hay corrida.
    calls = 1;
    const free = await runStepTracked(
      { provider, budget: createBudget(1, 0) },
      "resumen",
      {
        system: "s",
        prompt: "p",
        tool,
        ...STEP_SETTINGS.critic,
      }
    );
    expect(free).toEqual({ output: { x: "listo" } });
  });
});

describe("lo que va a ai_save_week (B8.2)", () => {
  it("cada propuesta con su paso y su corrida; las rechazadas y la original reescrita, al historial", async () => {
    const provider = batch({
      brief: [
        proposal(REF_A, 12, "Buena"),
        proposal(REF_B, 3, "Floja"),
        proposal("p99", 1, "Inventada"),
      ],
      critics: [[show(0, 8), rewrite(1, "más gancho")], [show(0, 6)]],
      rewrite: [proposal(REF_B, 3, "Floja v2")],
    });
    const { reserve } = ledger();
    const { result, save } = await runWeek(prepared, WEEK, {
      provider,
      reserve,
      skills: SKILLS,
    });
    expect(result.status).toBe("listo");
    expect(save.proposals).toEqual([
      expect.objectContaining({
        title: "Buena",
        rubric_score: 80,
        origin: "resumen",
        run_id: "corrida-resumen",
      }),
      expect.objectContaining({
        title: "Floja v2",
        rubric_score: 60,
        origin: "reescritura",
        run_id: "corrida-reescritura",
      }),
    ]);
    // Primero las originales reescritas, después las que no entraron.
    expect(save.rejected).toEqual([
      expect.objectContaining({
        title: "Floja",
        rejected_reason: "se reescribió: más gancho",
        origin: "resumen",
        run_id: "corrida-resumen",
      }),
      expect.objectContaining({
        title: "Inventada",
        rejected_reason: "B1: p99 no está en el tablero",
        origin: "resumen",
        run_id: "corrida-resumen",
        menu_item_id: DISH,
        evidence: [{ post_ref: "p99", metric: "comments", value: 1, post_id: null }],
      }),
    ]);
    expect(save.rejected.every((r) => !("rubric_score" in r))).toBe(true);
  });

  it("solo las 5 mejores van al panel; la sexta, al historial con su puntaje", async () => {
    const five = [9, 8, 7, 6].map((n) => proposal(REF_A, 12, `Idea ${n}`));
    const provider = batch({
      brief: [...five, proposal(REF_B, 3, "Para reescribir")],
      critics: [
        [show(0, 9), show(1, 8), show(2, 7), show(3, 6), rewrite(4, "otra toma")],
        [show(0, 7), show(1, 5)],
      ],
      // La reescritura trajo dos: entre las dos, una de más.
      rewrite: [proposal(REF_B, 3, "Reescrita 7"), proposal(REF_B, 3, "Reescrita 5")],
    });
    const { result, save } = await runWeek(prepared, WEEK, { provider, skills: SKILLS });
    expect(result.proposals.map((p) => [p.title, p.rubric_score])).toEqual([
      ["Idea 9", 9],
      ["Idea 8", 8],
      ["Idea 7", 7],
      ["Reescrita 7", 7],
      ["Idea 6", 6],
    ]);
    expect(result.dropped).toEqual([
      expect.objectContaining({
        title: "Reescrita 5",
        reason: "quedó fuera de las 5 mejores (5/10)",
        score: 5,
        origin: "reescritura",
      }),
    ]);
    expect(save.rejected.find((r) => r.title === "Reescrita 5")).toMatchObject({
      rubric_score: 50,
      rejected_reason: "quedó fuera de las 5 mejores (5/10)",
    });
  });

  it("si el crítico no responde, la semana falla pero lo que escribió la IA queda", async () => {
    const answer = batch({
      brief: [
        proposal(REF_A, 12, "Sin revisar 1"),
        proposal(REF_B, 3, "Sin revisar 2"),
        proposal(REF_A, 12, "Sin revisar 3"),
      ],
      critics: [],
    });
    // El crítico se niega (y su respaldo también).
    const provider: AiProvider = {
      async complete(request) {
        if (request.tool.name !== CRITIC_TOOL.name) return answer.complete(request);
        return {
          outcome: { kind: "refusal", category: "cyber" },
          model: request.model,
          attempts: [
            { model: request.model, usage: { inputTokens: 10, outputTokens: 0 } },
          ],
        };
      },
    };
    const result = await runWeeklyBrief({
      provider,
      budget: createBudget(1, 0),
      skills: SKILLS,
      payload: prepared.payload,
      refs: prepared.refs,
    });
    expect(result.status).toBe("fallido");
    expect(result.dropped.map((d) => d.title)).toEqual([
      "Sin revisar 1",
      "Sin revisar 2",
      "Sin revisar 3",
    ]);
    expect(result.dropped[0].reason).toMatch(
      /^el crítico no llegó a revisarla: La IA no quiso responder/
    );
  });
});

describe("la fila de una rechazada (rejectedRow)", () => {
  it("guarda lo que se pudo leer, recortado al largo de la base, con su motivo", () => {
    const row = rejectedRow(
      {
        title: "(sin título)",
        reason: `formato: ${"x".repeat(600)}`,
        proposal: {
          title: "   ",
          hook: "h".repeat(400),
          format: "f".repeat(80),
          script_outline: ["uno", 2, "dos"],
          why: "un porqué",
          effort: "mucho",
          menu_item: " OVEJA NEGRA ",
          evidence: [
            { post_ref: REF_A, metric: "comments", value: 12 },
            { post_ref: 5 },
            "x",
          ],
        },
      },
      prepared.refs,
      WEEK.sales
    );
    expect(row).toMatchObject({
      title: "(sin título)",
      script_outline: "uno\ndos",
      why: "un porqué",
      best_time: null,
      // El esfuerzo lo filtra la base (bajo, medio o alto); aquí va tal cual.
      effort: "mucho",
      menu_item_id: DISH,
      origin: "resumen",
      evidence: [{ post_ref: REF_A, metric: "comments", value: 12, post_id: ID_A }],
    });
    expect([...(row.hook as string)]).toHaveLength(DB_TEXT_LENGTHS.hook);
    expect([...(row.format as string)]).toHaveLength(DB_TEXT_LENGTHS.format);
    expect([...(row.rejected_reason as string)]).toHaveLength(
      DB_TEXT_LENGTHS.rejected_reason
    );
    expect(row).not.toHaveProperty("run_id");
  });

  it("una respuesta que ni siquiera es un objeto queda con el título del lote", () => {
    expect(
      rejectedRow(
        { title: "(sin título)", reason: "formato: no es un objeto", proposal: "texto" },
        prepared.refs,
        WEEK.sales
      )
    ).toMatchObject({
      title: "(sin título)",
      hook: null,
      script_outline: null,
      menu_item_id: null,
      evidence: [],
      rejected_reason: "formato: no es un objeto",
    });
  });
});
