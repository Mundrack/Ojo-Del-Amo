#!/usr/bin/env node
/**
 * Evaluación del agente (H22, ai/eval/README.md): corre el lote semanal sobre
 * cada caso anonimizado de `ai/eval/cases/<id>/input.json` y mide la
 * rúbrica (bloqueantes a la primera, puntaje promedio) y el costo. Escribe el
 * resumen en `ai/eval/results/<fecha>.md`.
 *
 *   npm run ai:eval -- --simulado            sin red ni costo (prueba del harness)
 *   npm run ai:eval                          con ANTHROPIC_API_KEY en el entorno
 *   npm run ai:eval -- --case 2026-w40       un solo caso
 *
 * Nunca toca la base: el tope por caso es `--tope=1` USD (por defecto).
 */
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { createBudget } from "../lib/ai/budget.ts";
import { runWeeklyBrief } from "../lib/ai/brief.ts";
import { refsFromPayload } from "../lib/ai/payload.ts";
import { simulatedProvider } from "../lib/ai/simulated.ts";
import { loadSkills } from "../lib/ai/skills.ts";

/**
 * Lo más que espera cada llamada a la IA: bajo los 300 s con que se rinde el
 * `fetch` de Node, para que el corte sea el nuestro (y se anote su peor caso).
 */
const CALL_TIMEOUT_MS = 240_000;
const args = process.argv.slice(2);
const flag = (name) => args.includes(`--${name}`);
const option = (name) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0
    ? args[i + 1]
    : args.find((a) => a.startsWith(`--${name}=`))?.split("=")[1];
};
const simulated = flag("simulado");
if (!simulated && !process.env.ANTHROPIC_API_KEY) {
  console.error("Falta ANTHROPIC_API_KEY en el entorno (o usa --simulado).");
  process.exit(1);
}
const capPerCase = Number(option("tope") ?? 1);
const casesDir = join("ai", "eval", "cases");
const only = option("case");
const ids = readdirSync(casesDir)
  .filter((id) => !only || id === only)
  .sort();
if (ids.length === 0) {
  console.error(only ? `No existe el caso ${only}.` : "No hay casos en ai/eval/cases/.");
  process.exit(1);
}

const rows = [];
for (const id of ids) {
  const payload = JSON.parse(readFileSync(join(casesDir, id, "input.json"), "utf8"));
  const skills = loadSkills(process.cwd(), JSON.stringify(payload.profile));
  const provider = simulated
    ? simulatedProvider(payload)
    : (await import("../lib/ai/anthropic.ts")).anthropicProvider(
        process.env.ANTHROPIC_API_KEY
      );
  const budget = createBudget(capPerCase, 0);
  const steps = [];
  const result = await runWeeklyBrief({
    provider,
    budget,
    onRun: (run) => {
      steps.push(run);
    },
    skills,
    payload,
    refs: refsFromPayload(payload),
    callTimeoutMs: CALL_TIMEOUT_MS,
  });
  const firstPass = !steps.some((s) => s.step === "reescritura");
  const scores = result.proposals.map((p) => p.rubric_score);
  rows.push({
    id,
    status: result.status,
    shown: result.proposals.length,
    dropped: result.dropped.length,
    firstPass,
    avgScore: scores.length ? scores.reduce((a, b) => a + b, 0) / scores.length : null,
    cost: budget.spent,
    note: result.note,
  });
  console.log(
    `${id}: ${result.status}, ${result.proposals.length} propuestas, ${budget.spent.toFixed(4)} USD`
  );
}

const date = new Date().toISOString().slice(0, 10);
const avg = (xs) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : null);
const fmt = (n, d = 2) => (n == null ? "—" : n.toFixed(d));
const lines = [
  `# Evaluación del agente · ${date}${simulated ? " (simulada)" : ""}`,
  "",
  "| Caso | Estado | Mostradas | Descartadas | Bloqueantes a la primera | Puntaje | Costo (USD) |",
  "| --- | --- | --- | --- | --- | --- | --- |",
  ...rows.map(
    (r) =>
      `| ${r.id} | ${r.status} | ${r.shown} | ${r.dropped} | ${r.firstPass ? "sí" : "no"} | ${fmt(r.avgScore, 1)} | ${fmt(r.cost, 4)} |`
  ),
  "",
  `Promedio de puntaje: ${fmt(avg(rows.map((r) => r.avgScore).filter((x) => x != null)), 1)} · ` +
    `bloqueantes a la primera: ${rows.filter((r) => r.firstPass).length}/${rows.length} · ` +
    `costo total: ${fmt(
      rows.reduce((s, r) => s + r.cost, 0),
      4
    )} USD.`,
  "",
  ...rows.filter((r) => r.note).map((r) => `- ${r.id}: ${r.note}`),
  "",
];
mkdirSync(join("ai", "eval", "results"), { recursive: true });
const out = join("ai", "eval", "results", `${date}${simulated ? "-simulada" : ""}.md`);
writeFileSync(out, lines.join("\n"), "utf8");
console.log(`Resumen en ${out}`);
