// Edge Function `translate` (B7.2 del plan de cierre; docs/20, «La cola de
// traducción en el servidor»): traduce con la IA lo que la base dejó en la
// cola (`translation_jobs`). La despierta pg_cron cada 5 minutos
// (`jobs_dispatch('translate')`, con el token de Vault) solo si el motor es
// «ai», hay trabajos y los topes tienen lugar; también el dueño con su
// sesión. La clave sale de Integraciones (Vault, regla S14): sin clave, en
// la pila local traduce el simulado y en producción no toma nada (la cola
// espera). Cada llamada pasa por los topes de siempre (`runStep`: el de la
// traducción, el semanal y el mensual, en `ai_reserve`) y queda en
// `ai_runs`. Un trabajo que no se pudo traducir vuelve a la cola: un tope,
// el tiempo o el registro del gasto no le gastan un intento; un fallo de la
// IA sí (al tercero queda «fallido» para el panel).
//
// B7.6: la acción `texts` traduce los mensajes de la interfaz que le manda
// `npm run i18n:completar -- --engine ai`, solo con la sesión del dueño (el
// despertador no la usa), con los mismos topes y su paso en `ai_runs`
// (`translate_texts`, que cuenta en el tope de la traducción).
import { preflight } from "../_shared/cors.ts";
import {
  admin,
  anthropicKey,
  authorize,
  fail,
  LOCAL,
  NO_KEY_NOTE,
  reply,
  rpcJson,
} from "../_shared/edge-admin.ts";
import { anthropicProvider } from "../_shared/ai/anthropic.ts";
import { createBudget } from "../_shared/ai/budget.ts";
import { dbLedger } from "../_shared/ai/ledger.ts";
import { STEP_SETTINGS } from "../_shared/ai/models.ts";
import { runStep, StopRun } from "../_shared/ai/run-step.ts";
import { simulatedTextTranslator, simulatedTranslator } from "../_shared/ai/simulated.ts";
import {
  planBatches,
  translateCall,
  type TranslateJob,
} from "../_shared/ai/translate.ts";
import { parseTranslations, type ApplyItem } from "../_shared/ai/translate-reply.ts";
import {
  parseTextsRequest,
  planTextBatches,
  prepareText,
  textsCall,
  type PreparedText,
} from "../_shared/ai/translate-texts.ts";
import {
  parseTextReplies,
  untranslated,
  type TextResult,
} from "../_shared/ai/translate-texts-reply.ts";
import { TEXTS_GLOSSARY, TRANSLATE_GLOSSARY } from "../_shared/ai/translate-glossary.ts";
import { edgeDeadline, mondayOf } from "../_shared/ai/weekly.ts";

/** Cuántos trabajos se toman por invocación: unas pocas llamadas, dentro de los 150 s del worker. */
const CLAIM_LIMIT = 40;
/** Cuándo arrancó este worker: el corte de 150 s es por worker. */
const WORKER_BOOT_MS = Date.now();
const MISSING_NOTE = "La IA no devolvió este texto.";
const NO_TIME_NOTE = "No quedó tiempo en esta tanda: vuelve en la próxima.";

interface BudgetStatus {
  ok: true;
  cap: number;
  spent: number;
  month_cap: number;
  month_spent: number;
}

interface Applied {
  ok: true;
  done: number;
  skipped: number;
  failed: number;
}

interface Tally {
  done: number;
  skipped: number;
  failed: number;
  calls: number;
}

/** Devuelve trabajos a la cola (con su motivo); con `countAttempt` false, sin gastar un intento. */
async function release(ids: string[], error: string, countAttempt: boolean) {
  if (ids.length === 0) return;
  const { error: rpcError } = await admin.rpc("translation_job_fail", {
    p: { job_ids: ids, error, count_attempt: countAttempt },
  });
  // Si ni esto responde, los trabajos vuelven solos a los 15 minutos (translation_jobs_claim).
  if (rpcError)
    console.error(JSON.stringify({ translate: "release", error: rpcError.message }));
}

/** Aplica lo que sirve de un lote; lo que la IA no devolvió vuelve a la cola. */
async function applyBatch(items: ApplyItem[], missing: string[], tally: Tally) {
  if (items.length > 0) {
    const applied = await rpcJson<Applied>("translation_apply", { p: { items } });
    if (applied.ok) {
      tally.done += applied.done;
      tally.skipped += applied.skipped;
      tally.failed += applied.failed;
    } else {
      await release(
        items.map((i) => i.job_id),
        applied.message,
        false
      );
      tally.failed += items.length;
    }
  }
  await release(missing, MISSING_NOTE, true);
  tally.failed += missing.length;
}

/** Un lote que falló: el tope, el tiempo o el registro no gastan un intento; un fallo de la IA, sí. */
async function failBatch(err: unknown, batch: TranslateJob[], rest: TranslateJob[]) {
  const stop = err instanceof StopRun ? err : null;
  const message = (err as Error).message;
  const ids = (jobs: TranslateJob[]) => jobs.map((j) => j.id);
  await release(ids(batch), message, stop?.kind === "fallo" || stop === null);
  await release(ids(rest), message, false);
  return stop?.kind === "tope" ? "tope" : "ai";
}

/** La cola: toma los trabajos, los traduce por lotes y aplica lo que sirve. */
async function queueAction(): Promise<Response> {
  const deadline = edgeDeadline(WORKER_BOOT_MS, Date.now(), LOCAL);
  const engine = await admin.rpc("translation_engine");
  if (engine.data !== "ai")
    return reply({
      ok: true,
      off: true,
      message: "La traducción con IA está apagada.",
    });
  const key = await anthropicKey();
  // Sin clave en producción no se toma nada: la cola espera y el panel lo dice.
  if (!key && !LOCAL) return fail("no_key", NO_KEY_NOTE);
  const status = await rpcJson<BudgetStatus>("ai_budget_status", {});
  if (!status.ok) return reply(status);
  const claimed = await rpcJson<{ ok: true; jobs: TranslateJob[] }>(
    "translation_jobs_claim",
    { p_limit: CLAIM_LIMIT }
  );
  if (!claimed.ok) return reply(claimed);
  const budget = createBudget(status.cap, status.spent, undefined, {
    capUsd: status.month_cap,
    spentUsd: status.month_spent,
  });
  const ledger = dbLedger((fn, params) => admin.rpc(fn, params), mondayOf(new Date()));
  const tally: Tally = { done: 0, skipped: 0, failed: 0, calls: 0 };
  const batches = planBatches(claimed.jobs);
  for (let i = 0; i < batches.length; i++) {
    const batch = batches[i];
    const rest = batches.slice(i + 1).flat();
    // Lo que no alcanza a empezar vuelve a la cola sin gastar un intento.
    if (deadline - Date.now() < STEP_SETTINGS.translate.minStartMs) {
      await release(
        [...batch, ...rest].map((j) => j.id),
        NO_TIME_NOTE,
        false
      );
      break;
    }
    const provider = key ? anthropicProvider(key) : simulatedTranslator(batch);
    let input: unknown;
    try {
      input = await runStep(
        { provider, budget, ...ledger, deadline },
        "translate",
        translateCall(batch, TRANSLATE_GLOSSARY)
      );
    } catch (err) {
      const error = await failBatch(err, batch, rest);
      return reply({ ok: false, error, message: (err as Error).message, ...tally });
    }
    tally.calls += 1;
    const parsed = parseTranslations(input, batch);
    await applyBatch(parsed.items, parsed.missing, tally);
  }
  return reply({ ok: true, mode: key ? "real" : "simulado", ...tally });
}

/**
 * Los textos de la interfaz (B7.6): hasta 40 mensajes por petición. Cada uno
 * vuelve con lo que pasó la revisión y el motivo de lo que no; lo que no se
 * alcanzó a llamar (un tope, el tiempo, un fallo de la IA) vuelve como
 * `not_run`, con `stopped` diciendo por qué, y el script lo retoma.
 */
async function textsAction(body: unknown): Promise<Response> {
  const parsed = parseTextsRequest(body);
  if (!parsed.ok) return reply(parsed, 400);
  const deadline = edgeDeadline(WORKER_BOOT_MS, Date.now(), LOCAL);
  const key = await anthropicKey();
  if (!key && !LOCAL) return fail("no_key", NO_KEY_NOTE);
  const status = await rpcJson<BudgetStatus>("ai_budget_status", {});
  if (!status.ok) return reply(status);
  const budget = createBudget(status.cap, status.spent, undefined, {
    capUsd: status.month_cap,
    spentUsd: status.month_spent,
  });
  const ledger = dbLedger((fn, params) => admin.rpc(fn, params), mondayOf(new Date()));
  let spentUsd = 0;
  const onRun: typeof ledger.onRun = (run) => {
    spentUsd += run.cost_usd;
    return ledger.onRun(run);
  };
  const results: TextResult[] = [];
  const prepared: PreparedText[] = [];
  for (const item of parsed.items) {
    const text = prepareText(item);
    if (text) prepared.push(text);
    else results.push(untranslated(item.key, "icu"));
  }
  let stopped: { error: string; message: string } | null = null;
  let calls = 0;
  for (const batch of planTextBatches(prepared)) {
    if (!stopped && deadline - Date.now() < STEP_SETTINGS.translate_texts.minStartMs)
      stopped = { error: "time", message: NO_TIME_NOTE };
    if (stopped) {
      results.push(...batch.map((t) => untranslated(t.source.key, "not_run")));
      continue;
    }
    const provider = key ? anthropicProvider(key) : simulatedTextTranslator(batch);
    try {
      const input = await runStep(
        { provider, budget, reserve: ledger.reserve, onRun, deadline },
        "translate_texts",
        textsCall(batch, TEXTS_GLOSSARY)
      );
      calls += 1;
      results.push(...parseTextReplies(input, batch));
    } catch (err) {
      const tope = err instanceof StopRun && err.kind === "tope";
      stopped = { error: tope ? "tope" : "ai", message: (err as Error).message };
      results.push(...batch.map((t) => untranslated(t.source.key, "not_run")));
    }
  }
  return reply({
    ok: true,
    mode: key ? "real" : "simulado",
    results,
    calls,
    spent_usd: spentUsd,
    ...(stopped ? { stopped } : {}),
  });
}

Deno.serve(async (req) => {
  // El dueño la puede llamar desde el navegador: primero el preflight de CORS.
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const denied = await authorize(req);
  if (denied) return denied;
  let body: { action?: unknown } | null;
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  // Un cuerpo «null» o que no es un objeto no llega a `body.action` (revisión adversaria de B7).
  if (!body || typeof body !== "object")
    return fail("invalid_input", "La petición no es válida.", 400);
  if (body.action === "process_queue") return queueAction();
  if (body.action === "texts") {
    // Solo el dueño con su sesión: el token del despertador es para la cola.
    if (req.headers.get("x-dispatch-token"))
      return fail("forbidden", "Los textos se traducen con la sesión del dueño.", 403);
    return textsAction(body);
  }
  return fail("invalid_input", "Acción no válida.", 400);
});
