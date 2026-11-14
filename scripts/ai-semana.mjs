#!/usr/bin/env node
/**
 * Lote semanal de IA desde la terminal (H22, docs/16 fase C): la misma
 * semana que prepara la Edge Function `ai-weekly` (H23b), pero con la
 * sesión del admin (RLS) y, si se quiere, sin red. Lee el tablero de la
 * semana anterior (H21), pide el resumen y las propuestas, aplica el crítico,
 * anota el costo de cada llamada en `ai_runs` y guarda la semana con
 * `ai_save_week`. Las cantidades de compra las pone SQL; su porqué, una
 * plantilla.
 *
 *   npm run ai:week -- --local --simulado        sin red ni costo (prueba del pipeline)
 *   npm run ai:week -- --local                   con ANTHROPIC_API_KEY en el entorno
 *   npm run ai:week -- --local --guiones         además, guiones de las aprobadas
 *
 * Opciones: --semana=AAAA-MM-DD (un lunes; por defecto el de esta semana).
 * Con --local toma la URL y la clave de `supabase status` y entra con
 * LOCAL_ADMIN_EMAIL / LOCAL_ADMIN_PASSWORD. Fuera de local exige
 * --allow-remote y, según docs/21 H22, permiso explícito del dueño.
 *
 * El gasto pasa por la base como en la Edge Function (docs/16 §8): los
 * topes y lo gastado en la semana real y en el mes calendario de Quito salen
 * de `ai_budget_status`, cada llamada reserva su peor caso con `ai_reserve`
 * (que mira el semanal y el mensual) y `ai_log_run` la cierra con el costo
 * real y el motivo si se frenó (`lib/ai/ledger.ts`, el mismo de la función;
 * la reserva y su cierre van con la misma sesión, como exige la base). Si
 * algo de eso falla, o se llega a un tope, el lote se detiene. Una semana
 * lista que se rehace y falla no se pisa.
 */
import { execSync } from "node:child_process";
import { createInterface } from "node:readline/promises";
import { stdin, stdout } from "node:process";
import { createClient } from "@supabase/supabase-js";
import { dbLedger } from "../lib/ai/ledger.ts";
import { writeScript } from "../lib/ai/scripts.ts";
import { simulatedProvider } from "../lib/ai/simulated.ts";
import { loadSkillTexts } from "../lib/ai/skills.ts";
import { buildSkills } from "../lib/ai/skills-pure.ts";
import {
  isMonday,
  keepsReadyWeek,
  mondayOf,
  prepareWeek,
  profileOrFallback,
  profileText,
  runWeek,
  shiftDay,
} from "../lib/ai/weekly.ts";

/**
 * Lo más que espera cada llamada a la IA: bajo los 300 s con que se rinde el
 * `fetch` de Node, para que el corte sea el nuestro (y se anote su peor caso).
 */
const CALL_TIMEOUT_MS = 240_000;
const args = process.argv.slice(2);
const flag = (name) => args.includes(`--${name}`);
const option = (name) => args.find((a) => a.startsWith(`--${name}=`))?.split("=")[1];

function localEnv() {
  const out = execSync("npx supabase@2 status -o env", {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "inherit"],
  });
  const env = Object.fromEntries(
    out
      .split("\n")
      .filter((l) => /^[A-Z_]+=/.test(l))
      .map((l) => [
        l.slice(0, l.indexOf("=")),
        l
          .slice(l.indexOf("=") + 1)
          .trim()
          .replace(/^"|"$/g, ""),
      ])
  );
  if (!env.API_URL || !env.ANON_KEY)
    throw new Error("`supabase status` no devolvió API_URL y ANON_KEY.");
  return { url: env.API_URL, anonKey: env.ANON_KEY };
}

const local = flag("local");
const { url, anonKey } = local
  ? localEnv()
  : {
      url: process.env.NEXT_PUBLIC_SUPABASE_URL,
      anonKey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    };
if (!url || !anonKey) {
  console.error(
    "Faltan NEXT_PUBLIC_SUPABASE_URL y NEXT_PUBLIC_SUPABASE_ANON_KEY, o usa --local."
  );
  process.exit(1);
}
if (!(url.includes("127.0.0.1") || url.includes("localhost")) && !flag("allow-remote")) {
  console.error(
    `La base ${new URL(url).host} no es local: H22 no corre contra producción sin --allow-remote y permiso del dueño.`
  );
  process.exit(1);
}
const simulated = flag("simulado");
if (!simulated && !process.env.ANTHROPIC_API_KEY) {
  console.error("Falta ANTHROPIC_API_KEY en el entorno (o usa --simulado).");
  process.exit(1);
}
const weekStart = option("semana") ?? mondayOf(new Date());
if (!isMonday(weekStart)) {
  console.error("--semana debe ser un lunes AAAA-MM-DD.");
  process.exit(1);
}

const rl = createInterface({ input: stdin, output: stdout });
const email =
  (local ? process.env.LOCAL_ADMIN_EMAIL : process.env.ADMIN_EMAIL) ??
  (await rl.question("Correo del admin: "));
const password =
  (local ? process.env.LOCAL_ADMIN_PASSWORD : process.env.ADMIN_PASSWORD) ??
  (await rl.question("Contraseña: "));
rl.close();
const db = createClient(url, anonKey, { auth: { persistSession: false } });
const { error: loginError } = await db.auth.signInWithPassword({ email, password });
if (loginError) throw new Error(loginError.message);

async function rpc(fn, params) {
  const { data, error } = await db.rpc(fn, params);
  if (error) throw new Error(`${fn}: ${error.message}`);
  if (data && data.ok === false) throw new Error(`${fn}: ${data.message}`);
  return data;
}

// 1) El tablero de la semana anterior (H21) y los números de SQL, con la
//    sesión del admin (la Edge Function lo lee de una vez con ai_week_input).
const from = shiftDay(weekStart, -7);
const to = shiftDay(weekStart, -1);
const board = (await rpc("mkt_competitor_board", { p_from: from, p_to: to })).data ?? [];
const ids = board.map((p) => p.id);
const captions = ids.length
  ? ((await db.from("competitor_posts").select("id, caption_public").in("id", ids))
      .data ?? [])
  : [];
const captionOf = new Map(captions.map((c) => [c.id, c.caption_public]));
const sales =
  (await rpc("mkt_sales_by_item", { p_from: from, p_to: to, p_filters: {} })).data ?? [];
const coverage = (await rpc("mkt_inventory_coverage", { p_weeks: 4 })).data ?? [];
const profile = (
  await db
    .from("marketing_profile")
    // Las mismas columnas que manda ai_week_input (D87 sumó nicho, redes y platos insignia).
    .select(
      "voice, audience, niche, pillars, never_say, goals, active_networks, signature_dishes, team"
    )
    .maybeSingle()
).data;
// D87: las fichas de la competencia, como las manda ai_week_input v5 (las 20
// vistas más hace poco, de cuentas activas, de la competencia y sin archivar;
// sin las notas, que no salen de la base).
const competitorProfiles = (
  (
    await db
      .from("competitor_profiles")
      .select(
        "sector, cuisine, price_range, typical_price_usd, signature_dishes, delivery_apps, rating, rating_count, rating_source, positioning, observed_on, competitors!inner(name, platform)"
      )
      .eq("competitors.active", true)
      .eq("competitors.is_own", false)
      .is("competitors.archived_at", null)
      .order("observed_on", { ascending: false })
      .limit(20)
  ).data ?? []
)
  .map(({ competitors, ...card }) => ({ ...card, ...competitors }))
  .sort((a, b) => a.name.localeCompare(b.name) || a.platform.localeCompare(b.platform));
// Los topes y lo gastado en la semana real y en el mes de Quito, como los ve
// la base (si la consulta falla, `rpc` lanza y el lote no corre).
const budgetStatus = await rpc("ai_budget_status", {});
const cap = Number(budgetStatus.cap);
const input = {
  week_start: weekStart,
  posts: board.map((p) => ({ ...p, caption_public: captionOf.get(p.id) ?? null })),
  sales,
  coverage,
  profile,
  competitor_profiles: competitorProfiles,
  cap,
  spent: Number(budgetStatus.spent),
  // Una base sin la migración del mensual no los manda: entonces lo mira solo ai_reserve.
  ...(budgetStatus.month_cap === undefined
    ? {}
    : {
        month_cap: Number(budgetStatus.month_cap),
        month_spent: Number(budgetStatus.month_spent),
      }),
};

// 2) La carga, el presupuesto, el proveedor y las skills.
const texts = loadSkillTexts(process.cwd());
const prepared = prepareWeek(input, texts.businessProfile);
/** Lo gastado en la semana y en el mes, como lo lleva la cuenta (sincronizada con la base). */
const spendLine = () => {
  const b = prepared.budget;
  const month =
    b.monthSpent === null
      ? ""
      : ` · del mes: ${b.monthSpent.toFixed(4)} USD de ${b.monthlyCap} USD`;
  return `Gasto de la semana: ${b.spent.toFixed(4)} USD de ${cap} USD${month}.`;
};
const provider = simulated
  ? simulatedProvider(prepared.payload)
  : (await import("../lib/ai/anthropic.ts")).anthropicProvider(
      process.env.ANTHROPIC_API_KEY
    );
// Reservar y anotar cada llamada en la base, como la Edge Function (si no se puede, el paso se detiene).
const ledger = {
  ...dbLedger((fn, params) => db.rpc(fn, params), weekStart),
  callTimeoutMs: CALL_TIMEOUT_MS,
};
const skills = buildSkills(
  texts,
  profileText(profileOrFallback(profile, texts.businessProfile))
);

// 3) Resumen, propuestas y crítico; luego a la base, salvo que la corrida
//    fallida fuera a pisar una semana que ya estaba lista.
const existing = (
  await db
    .from("weekly_briefs")
    .select("status")
    .eq("week_start", weekStart)
    .maybeSingle()
).data;
const { result, save } = await runWeek(prepared, input, { provider, ...ledger, skills });
if (keepsReadyWeek(result, existing)) {
  console.error(
    `No se pudo rehacer la semana ${weekStart}; se conserva la que estaba lista. ${result.note}`
  );
  console.error(spendLine());
  process.exit(1);
}
const saved = await rpc("ai_save_week", { p: save });

// 4) Guiones de las propuestas aprobadas (las aprueba el equipo en H23). Un
//    tope o un fallo del registro del gasto detienen el lote: el siguiente
//    guion también chocaría (o gastaría sin quedar anotado).
let scripts = 0;
if (flag("guiones") && saved.brief_id) {
  const approved =
    (
      await db
        .from("marketing_proposals")
        .select(
          "id, title, format, hook, script_outline, best_time, effort, why, evidence"
        )
        .eq("brief_id", saved.brief_id)
        .eq("status", "aprobada")
    ).data ?? [];
  for (const row of approved) {
    const written = await writeScript({
      provider,
      budget: prepared.budget,
      ...ledger,
      skills,
      proposal: row,
    });
    if (written.ok) {
      await rpc("ai_save_script", { p: { proposal_id: row.id, ...written.script } });
      scripts += 1;
      continue;
    }
    console.error(
      `  · sin guion para «${row.title}» (${written.reason}): ${written.message}`
    );
    if (written.reason === "tope" || written.reason === "registro") {
      console.error("Lote de guiones detenido.");
      break;
    }
  }
}

console.log(
  `Semana ${weekStart} (${simulated ? "simulada" : "real"}): ${result.status}.`
);
console.log(
  `Propuestas guardadas: ${saved.proposals}; descartadas: ${result.dropped.length} (al historial, con las reescritas: ${saved.rejected ?? 0}); compras: ${saved.purchases}; guiones: ${scripts}.`
);
for (const d of result.dropped) console.log(`  · descartada «${d.title}»: ${d.reason}`);
if (result.note) console.log(`Nota: ${result.note}`);
console.log(spendLine());
