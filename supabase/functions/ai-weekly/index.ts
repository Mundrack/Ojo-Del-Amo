// Edge Function `ai-weekly` (H23b, docs/16 §8): el lote semanal de la IA en
// el servidor. La despierta pg_cron los lunes a las 06:00 de Quito
// (jobs_dispatch, con el token de Vault) o el dueño con su sesión desde
// Marketing → Contenido; también escribe el guion de una propuesta aprobada
// y pide una variante, con cupo semanal. La clave de la IA sale de
// Integraciones (Vault, regla S14): sin clave, en la pila local corre el
// proveedor simulado y en producción la semana queda «fallido» con el motivo.
// Acciones: run {week_start?, force?} (process_queue = run), script
// {proposal_id} y variant {proposal_id}. La clave nunca se devuelve ni se
// registra. Cada llamada reserva su peor caso en la base y la anota después
// (`ledger.ts`): los topes semanal y mensual se miran ahí, con lo de todas
// las invocaciones, y cada corrida que se frena deja su motivo en
// `ai_runs.note` (fila 1.8). La hora límite se cuenta desde que arrancó el
// worker (el corte de 150 s es por worker), y rehacer una semana lista que
// falla no la pisa.
import { preflight } from "../_shared/cors.ts";
import { sendTextMail } from "../_shared/text-mail.ts";
import { writeScript } from "../_shared/ai/scripts.ts";
import { buildSkills } from "../_shared/ai/skills-pure.ts";
import { SKILL_TEXTS } from "../_shared/ai/skills-text.ts";
import { requestVariant } from "../_shared/ai/variant.ts";
import {
  edgeDeadline,
  isMonday,
  keepsReadyWeek,
  mondayOf,
  prepareWeek,
  profileOrFallback,
  profileText,
  proposalRow,
  runWeek,
} from "../_shared/ai/weekly.ts";
import { weekNoticeText } from "../_shared/ai/notice.ts";
import {
  admin,
  authorize,
  fail,
  LOCAL,
  NO_KEY_NOTE,
  providerFor,
  reply,
  rpcJson,
} from "./infra.ts";
import { ledgerFor } from "./ledger.ts";
import type { ProposalContext, RequestBody, WeekContext } from "./types.ts";

const SCRIPT_STATUSES = ["aprobada"];
/** Cuándo arrancó este worker: el corte de 150 s del plan gratuito es por worker. */
const WORKER_BOOT_MS = Date.now();
/** La hora límite de la petición que empieza ahora (en la pila local, por petición). */
const deadlineNow = () => edgeDeadline(WORKER_BOOT_MS, Date.now(), LOCAL);

function skillsFor(ctx: WeekContext) {
  return buildSkills(
    SKILL_TEXTS,
    profileText(profileOrFallback(ctx.profile, SKILL_TEXTS.businessProfile))
  );
}

/** Sin clave: se anota (con el motivo, para el panel) y la semana queda «fallido», salvo que ya estuviera lista. */
async function noKey(week: string, ctx: WeekContext): Promise<Response> {
  await admin.rpc("ai_log_run", {
    p: {
      week_start: week,
      step: "sin_clave",
      input_tokens: 0,
      output_tokens: 0,
      cost_usd: 0,
      status: "fallido",
      note: NO_KEY_NOTE,
    },
  });
  if (ctx.existing?.status !== "listo")
    await admin.rpc("ai_save_week", {
      p: {
        week_start: week,
        status: "fallido",
        summary_3_lines: NO_KEY_NOTE,
        evidence: [],
        proposals: [],
        purchases: [],
      },
    });
  return fail("no_key", NO_KEY_NOTE);
}

/** La semana entera: tablero → resumen y propuestas → guardado → aviso. */
async function runWeekAction(week: string, force: boolean): Promise<Response> {
  // El worker se corta a los 150 s: la IA usa hasta aquí y queda tiempo para guardar.
  const deadline = deadlineNow();
  if (!isMonday(week))
    return fail("invalid_input", "La semana empieza un lunes (AAAA-MM-DD).");
  const ctx = await rpcJson<WeekContext>("ai_week_input", { p_week_start: week });
  if (!ctx.ok) return reply(ctx);
  if (ctx.existing?.status === "listo" && !force)
    return reply({
      ok: true,
      skipped: true,
      week_start: week,
      message: "La semana ya está lista.",
    });
  const prepared = prepareWeek(ctx, SKILL_TEXTS.businessProfile);
  const chosen = await providerFor(prepared.payload);
  if (!chosen) return noKey(week, ctx);
  const { result, save } = await runWeek(prepared, ctx, {
    provider: chosen.provider,
    ...ledgerFor(admin, week),
    skills: skillsFor(ctx),
    deadline,
  });
  // Rehacer una semana lista que falla no la pisa (la base tampoco lo deja):
  // queda la anterior, con su resumen y sus propuestas sin decidir.
  if (keepsReadyWeek(result, ctx.existing))
    return fail(
      result.stopKind === "tope" ? "tope" : "ai",
      `No se pudo rehacer la semana; se conserva la que estaba lista. ${result.note}`
    );
  const saved = await rpcJson<{
    ok: true;
    brief_id: string;
    proposals: number;
    rejected?: number;
    purchases: number;
  }>("ai_save_week", { p: save });
  if (!saved.ok) return reply(saved);
  let mail: { sent: number; reason: string | null } | null = null;
  if (ctx.notify_email) {
    const notice = weekNoticeText(ctx.business, week, result, saved, prepared.budget);
    const out = await sendTextMail(
      admin,
      {
        to: [ctx.notify_email],
        subject: notice.subject,
        text: notice.text,
        fromName: ctx.business,
      },
      LOCAL
    );
    mail = { sent: out.sent, reason: out.reason ?? null };
  }
  return reply({
    ok: true,
    week_start: week,
    status: result.status,
    mode: chosen.mode,
    proposals: saved.proposals,
    purchases: saved.purchases,
    dropped: result.dropped.length,
    // B8.2: lo que no entró y las originales reescritas, guardadas en el historial.
    rejected: saved.rejected ?? 0,
    note: result.note,
    spent: prepared.budget.spent,
    cap: ctx.cap,
    month_spent: prepared.budget.monthSpent,
    month_cap: prepared.budget.monthlyCap,
    mail,
  });
}

/** La propuesta, su semana y el proveedor, para el guion y la variante. */
async function proposalSetup(proposalId: string) {
  const deadline = deadlineNow();
  const ctx = await rpcJson<ProposalContext>("ai_proposal_context", {
    p_proposal_id: proposalId,
  });
  if (!ctx.ok) return { failure: reply(ctx) };
  const week = await rpcJson<WeekContext>("ai_week_input", {
    p_week_start: ctx.week_start,
  });
  if (!week.ok) return { failure: reply(week) };
  const prepared = prepareWeek(week, SKILL_TEXTS.businessProfile);
  const chosen = await providerFor(prepared.payload);
  if (!chosen) return { failure: fail("no_key", NO_KEY_NOTE) };
  return {
    ctx,
    week,
    prepared,
    chosen,
    deps: {
      provider: chosen.provider,
      budget: prepared.budget,
      ...ledgerFor(admin, ctx.week_start),
      skills: skillsFor(week),
      deadline,
    },
  };
}

async function scriptAction(proposalId: string): Promise<Response> {
  const setup = await proposalSetup(proposalId);
  if (setup.failure) return setup.failure;
  const { ctx, week, deps } = setup;
  if (!SCRIPT_STATUSES.includes(ctx.proposal.status))
    return fail("invalid_state", "Solo se escriben guiones de propuestas aprobadas.");
  if (!ctx.has_script && week.scripts_used >= week.quotas.scripts_per_week)
    return fail("quota", "Ya se escribieron los guiones de esta semana.");
  const script = await writeScript({ ...deps, proposal: ctx.proposal as never });
  // El motivo real (el tope, el tiempo, el formato o el registro del gasto).
  if (!script.ok) return fail(script.reason === "tope" ? "tope" : "ai", script.message);
  const saved = await rpcJson<{ ok: true }>("ai_save_script", {
    p: { proposal_id: proposalId, ...script.script },
  });
  return reply(saved.ok ? { ok: true, proposal_id: proposalId } : saved);
}

async function variantAction(proposalId: string): Promise<Response> {
  const setup = await proposalSetup(proposalId);
  if (setup.failure) return setup.failure;
  const { ctx, week, prepared, deps } = setup;
  if (week.variants_used >= week.quotas.variants_per_week)
    return fail("quota", "Ya se pidieron las variantes de esta semana.");
  const variant = await requestVariant({
    ...deps,
    payload: prepared.payload,
    refs: prepared.refs,
    proposal: ctx.proposal,
  });
  // El motivo real: un tope no es lo mismo que una variante floja.
  if (!variant.ok)
    return fail(variant.reason === "tope" ? "tope" : "ai", variant.message);
  const saved = await rpcJson<{ ok: true; id: string }>("ai_add_proposal", {
    p: {
      brief_id: ctx.brief_id,
      variant_of: proposalId,
      proposal: proposalRow(variant.proposal, prepared.refs, week.sales),
    },
  });
  return reply(saved.ok ? { ok: true, id: saved.id, variant_of: proposalId } : saved);
}

Deno.serve(async (req) => {
  // El panel la llama desde el navegador: primero el preflight de CORS.
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("invalid_input", "Usa POST.", 405);
  const denied = await authorize(req);
  if (denied) return denied;
  let body: RequestBody;
  try {
    body = await req.json();
  } catch {
    return fail("invalid_input", "La petición no es válida.", 400);
  }
  const action = body.action === "process_queue" ? "run" : body.action;
  if (action === "run") {
    const week =
      typeof body.week_start === "string" ? body.week_start : mondayOf(new Date());
    return runWeekAction(week, body.force === true);
  }
  const proposalId = typeof body.proposal_id === "string" ? body.proposal_id : "";
  if (!/^[0-9a-f-]{36}$/.test(proposalId))
    return fail("invalid_input", "Falta la propuesta.", 400);
  if (action === "script") return scriptAction(proposalId);
  if (action === "variant") return variantAction(proposalId);
  return fail("invalid_input", "Acción no válida.", 400);
});
