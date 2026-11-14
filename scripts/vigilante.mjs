// El vigilante normativo (G08, docs/21; corre en GitHub Actions,
// .github/workflows/vigilante.yml, DR36). Revisa las fuentes oficiales
// (docs/25 §5.6), guarda lo que encuentra por la Edge Function `legal-watch`
// y avisa al desarrollador con un issue de GitHub (QUÉ, POR QUÉ, CUÁNDO, A
// QUIÉN, EVIDENCIA y ACCIÓN). Nunca fija un valor: el desarrollador lo
// teclea en la consola y lo aprueba (G07).
//
// Uso: node scripts/vigilante.mjs [--modo diario|semanal|prueba]
//        [--fixture tests/fixtures/vigilante] [--sin-issues] [--hoy AAAA-MM-DD]
//        [--forzar] [--solo <fuente>] [--remoto] [--solo-avisos]
// --solo-avisos (cada copia de la plantilla, docs/34): no baja fuentes; solo
// corre los chequeos de la base y abre sus avisos.
// Entorno: VIGILANTE_URL (…/functions/v1/legal-watch); el token en
// VIGILANTE_TOKEN_FILE (un archivo que se lee y se borra: así los programas
// que leen los PDF no lo ven en el entorno) o VIGILANTE_TOKEN; para los
// avisos, GITHUB_TOKEN_FILE o GITHUB_TOKEN, GITHUB_REPOSITORY y
// VIGILANTE_ASIGNADO (el login, colaborador del repositorio).
// Sin GitHub (--sin-issues o sin token) solo lista los avisos: no los marca.
// Sale con error solo si legal-watch no responde (GitHub avisa del fallo);
// una fuente caída es una detección, no un error.
import { appendFile, readFile, rm } from "node:fs/promises";
import { parseArgs } from "node:util";
import { pickSources } from "../lib/legal-watch-pure.ts";
import { renderDigest, renderIssue } from "../lib/legal-watch-issue-pure.ts";
import { compareValue, expectedBasicFraction } from "../lib/legal-watch-validate-pure.ts";
import { makeApi } from "./vigilante/api.mjs";
import { makeFetcher } from "./vigilante/fetch.mjs";
import { makeGithub } from "./vigilante/github.mjs";
import { checkSource, sha256 } from "./vigilante/sources.mjs";

/** Tolerancia de la fracción básica frente a la que sale del IPC (USD). */
const FB_TOLERANCE = 1;
/** Tandas de detecciones por llamada (el tope de legal_watch_record). */
const RECORD_BATCH = 50;
/** Hasta cuándo se revisan fuentes (el trabajo muere a los 25 minutos). */
const RUN_BUDGET_MS = 18 * 60_000;
const MIME = {
  pdf: "application/pdf",
  xlsx: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
};

const { values: args } = parseArgs({
  options: {
    modo: { type: "string" },
    fixture: { type: "string" },
    "sin-issues": { type: "boolean", default: false },
    hoy: { type: "string" },
    forzar: { type: "boolean", default: false },
    solo: { type: "string" },
    remoto: { type: "boolean", default: false },
    "solo-avisos": { type: "boolean", default: false },
  },
});

const started = Date.now();
const out = (line) => process.stdout.write(`${line}\n`);
const today = args.hoy ?? new Date(started - 5 * 3_600_000).toISOString().slice(0, 10);
// El modo sale del cron que despertó al trabajo (lunes 12:30 UTC = semanal).
const mode =
  args.modo ?? (process.env.VIGILANTE_CRON === "30 12 * * 1" ? "semanal" : "diario");

/** Un secreto de un archivo (que se borra al leerlo) o del entorno. */
async function secret(fileVar, envVar) {
  const file = process.env[fileVar];
  if (file) {
    const value = (await readFile(file, "utf8")).trim();
    await rm(file, { force: true });
    return value;
  }
  return process.env[envVar] ?? "";
}

/** El aviso de prueba: muestra la plantilla con una detección sintética y no toca la base. */
function testDetection() {
  return {
    dedupe_key: `prueba:${today}`,
    kind: "new_norm",
    severity: "high",
    topic: "sbu",
    title: "Salario básico unificado (aviso de prueba)",
    norm_number: "MTDH-2099-001",
    published_on: today,
    sources: ["ro_rss"],
    keys: [{ key: "sbu", label: "Salario básico unificado", unit: "USD" }],
    scope: "EC",
    current_value: 482,
    suggested_value: 999,
    suggested_applies_from: "2099-01-01",
    rule_id: "sbu_fija",
    evidence_url: "https://www.registroficial.gob.ec/",
    evidence_excerpt: null,
    evidence_page: 2,
    evidence_sha256: sha256("prueba"),
    has_copy: false,
    validation: null,
    impact: {
      affects: ["nomina"],
      rrhh_tenants: 0,
      active_employees: 0,
      open_payroll_runs: 0,
    },
  };
}

/**
 * La validación de la fracción básica: la de la tabla nueva frente a la del
 * año anterior más la inflación de noviembre. Sin uno de los dos datos, no se
 * valida (nunca contra 0).
 */
function validateIr(items, context) {
  const extra = [];
  for (const it of items) {
    if (it.rule_id !== "ir_tabla" || it.suggested_value === null || !it.target_year)
      continue;
    const fb = context?.ir_basic_fractions?.[String(it.target_year - 1)];
    const ipc = context?.ipc?.[`${it.target_year - 1}-11`];
    if (typeof fb !== "number" || typeof ipc !== "number") continue;
    it.validation = compareValue(
      "fb_ipc",
      expectedBasicFraction(fb, ipc),
      it.suggested_value,
      FB_TOLERANCE
    );
    if (!it.validation.ok) {
      extra.push({
        ...it,
        kind: "value_mismatch",
        severity: "high",
        title: "La fracción básica publicada no cuadra con la inflación de noviembre",
        suspected_keys: ["ir_basic_fraction"],
        suggested_key: "ir_basic_fraction",
      });
    }
  }
  return items.concat(extra);
}

/** Sube la copia privada de un documento que dio detecciones. */
async function storeEvidence(api, doc) {
  const sha = sha256(doc.bytes);
  const prep = await api.evidencePrepare({
    source_id: doc.source_id,
    sha256: sha,
    ext: doc.ext,
    size: doc.bytes.length,
  });
  // Si ya estaba (de otra corrida), igual se comprueba y se liga a sus detecciones.
  if (!prep.exists) {
    await api.upload(
      prep.path,
      prep.token,
      doc.bytes,
      MIME[doc.ext] ?? "application/octet-stream"
    );
  }
  await api.evidenceFinalize(prep.path);
}

/**
 * Abre los avisos pendientes (inmediatos o el resumen semanal) y los marca.
 * Sin GitHub solo los lista: un aviso sin issue sigue pendiente.
 */
async function sendAlerts(api, github, summary) {
  const urgent = (await api.pendingAlerts(["critical", "high"], 50)).items ?? [];
  for (const d of urgent) {
    if (!github) {
      summary.push(`pendiente (sin GitHub, no se marca) ${d.severity}: ${d.title}`);
      continue;
    }
    const url = await github.ensureIssue(renderIssue(d));
    await api.markAlerted([d.id], url);
    summary.push(`aviso ${d.severity}: ${d.title} (${url})`);
  }
  if (mode !== "semanal") return;
  const minor = (await api.pendingAlerts(["medium", "info"], 50)).items ?? [];
  if (minor.length === 0) return;
  if (!github) {
    summary.push(`resumen semanal pendiente (sin GitHub): ${minor.length} detecciones`);
    return;
  }
  const url = await github.ensureIssue(renderDigest(minor, today));
  await api.markAlerted(
    minor.map((d) => d.id),
    url
  );
  summary.push(`resumen semanal: ${minor.length} detecciones (${url})`);
}

/**
 * Lo crítico y lo alto ya avisado: si su issue no está en este repositorio
 * (con su marca), se vuelve a avisar. El token solo no puede callar un aviso.
 */
async function reconcileAlerts(api, github, summary) {
  if (!github) return;
  const alerted =
    (await api.pendingAlerts(["critical", "high"], 50, { alerted: true })).items ?? [];
  for (const d of alerted) {
    const issue = renderIssue(d);
    if (await github.hasIssue(d.issue_url, issue.marker)) continue;
    const url = await github.ensureIssue(issue);
    await api.markAlerted([d.id], url, { realert: true });
    summary.push(`vuelto a avisar (su issue no estaba): ${d.title} (${url})`);
  }
}

/** Revisa una fuente y guarda lo que encontró: primero las detecciones y su copia, al final la foto. */
async function checkOne(api, ctx, src, context, runId, rows, summary) {
  const checked = await checkSource(ctx, src);
  const items = validateIr(checked.items, context);
  for (let i = 0; i < items.length; i += RECORD_BATCH) {
    const rec = await api.record(runId, items.slice(i, i + RECORD_BATCH));
    for (const r of rec.results ?? [])
      if (r.outcome !== "duplicate")
        summary.push(`${r.outcome}: ${r.dedupe_key ?? r.message}`);
  }
  for (const doc of checked.docs) {
    // Una copia que no se pudo guardar no tumba la corrida (la detección ya quedó).
    try {
      await storeEvidence(api, doc);
    } catch (e) {
      summary.push(`advertencia: no se guardó una copia de ${src.id}: ${e.message ?? e}`);
    }
  }
  for (const r of checked.results ?? (checked.result ? [checked.result] : [])) {
    await api.sourceResult({ ...r, run_id: runId });
  }
  rows.push(`| ${src.id} | ok | ${items.length} detecciones |`);
}

async function main() {
  const base = process.env.VIGILANTE_URL ?? "";
  const local = /^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?\//.test(base);
  if (!local && (args.fixture || args.hoy)) {
    throw new Error(
      "--fixture y --hoy son solo para la base local (escribirían datos de prueba)."
    );
  }
  const ghToken = args["sin-issues"]
    ? ""
    : await secret("GITHUB_TOKEN_FILE", "GITHUB_TOKEN");
  const summary = [];
  const github =
    ghToken && process.env.GITHUB_REPOSITORY
      ? makeGithub({
          token: ghToken,
          repo: process.env.GITHUB_REPOSITORY,
          assignee: process.env.VIGILANTE_ASIGNADO ?? "",
          warn: (m) => summary.push(`advertencia: ${m}`),
        })
      : null;

  if (mode === "prueba") {
    const issue = renderIssue(testDetection(), { test: true });
    const url = github ? await github.ensureIssue(issue) : null;
    out(
      `${issue.title}\n\n${issue.body}\n\n${url ? `Issue: ${url}` : "(sin issue: --sin-issues o sin GITHUB_TOKEN)"}`
    );
    return;
  }

  const token = await secret("VIGILANTE_TOKEN_FILE", "VIGILANTE_TOKEN");
  if (!base || !token) throw new Error("Faltan VIGILANTE_URL y el token del vigilante.");
  if (!local && process.env.GITHUB_ACTIONS !== "true" && !args.remoto) {
    throw new Error("VIGILANTE_URL no es local: para usar otra base, agrega --remoto.");
  }
  const api = makeApi({ url: base, token });
  const deadline = started + RUN_BUDGET_MS;
  const get = await makeFetcher({ fixtureDir: args.fixture ?? null, deadline });
  const rows = [];
  try {
    // Lo que quedó pendiente de otra corrida sale primero (por si esta se corta).
    await sendAlerts(api, github, summary);
    await reconcileAlerts(api, github, summary);
    const { sources, context } = await api.sources();
    const runId = process.env.GITHUB_RUN_ID ?? String(started);
    const ctx = { get, today, forzar: args.forzar, fixture: Boolean(args.fixture) };
    const chosen = args["solo-avisos"]
      ? []
      : pickSources(sources, {
          mode,
          today,
          nowIso: new Date().toISOString(),
          only: args.solo,
          force: args.forzar || Boolean(args.fixture),
        });
    for (const src of chosen) {
      if (Date.now() > deadline) {
        rows.push(`| ${src.id} | sin revisar | se acabó el tiempo de la corrida |`);
        continue;
      }
      try {
        await checkOne(api, ctx, src, context, runId, rows, summary);
      } catch (e) {
        const message = String(e.message ?? e).slice(0, 300);
        await api.sourceResult({ source_id: src.id, ok: false, error: message });
        rows.push(`| ${src.id} | falló | ${message.slice(0, 80)} |`);
      }
    }
    await api.checks(today);
  } finally {
    await sendAlerts(api, github, summary);
    const report = [
      `## Vigilante normativo · ${today} · ${mode}`,
      "| Fuente | Estado | Detalle |",
      "| --- | --- | --- |",
      ...rows,
      "",
      // Lo pendiente se lista al empezar y al terminar: una vez basta.
      ...[...new Set(summary)].map((s) => `- ${s}`),
    ].join("\n");
    out(report);
    if (process.env.GITHUB_STEP_SUMMARY)
      await appendFile(process.env.GITHUB_STEP_SUMMARY, `${report}\n`);
  }
}

main().catch((e) => {
  process.stderr.write(`Vigilante: ${e.message ?? e}\n`);
  process.exit(1);
});
