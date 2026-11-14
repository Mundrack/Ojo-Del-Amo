import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  HISTORY_WEEKS,
  lastRunNote,
  parseBudgetStatus,
  parseEvidence,
  summarizeWeeks,
  type AiBudget,
  type ContentProposal,
  type ContentPurchase,
  type ContentScript,
  type ProposalStatus,
  type RunNote,
  type WeekSummary,
} from "@/lib/content-pure";
import { groupProposals, latestVersions } from "@/lib/content-history-pure";
import { parsePatterns, type WeekPattern } from "@/lib/content-io-pure";
import type { ProposalMediaItem } from "@/lib/content-media-pure";
import { loadProposalMedia } from "@/lib/content-media";

/**
 * Lectura del panel de contenido (H23a, solo servidor). Todo sale de SQL con
 * la sesión del admin (RLS). Nunca lanza: ante un error devuelve
 * `degraded: true` y la página lo avisa en vez de mostrar una semana vacía.
 * El gasto de la semana es aparte: si `ai_budget_status` falla (la web
 * publicada antes que su migración, o un error pasajero), solo falta esa
 * línea y el resto de la página carga (docs/28 §3.20: el código nuevo
 * funciona con el esquema viejo). Lo mismo la nota del freno
 * (`ai_runs.note`, fila 1.8): si no se puede leer, solo falta esa línea.
 */
export interface ContentWeek {
  /** D85: con los patrones que vio la IA y su nota sobre la calidad de los datos. */
  week: {
    id: string;
    week_start: string;
    summary: string[];
    status: string;
    patterns: WeekPattern[];
    data_quality_note: string | null;
  } | null;
  /** Lo vigente de la semana; desde B8.3, aparte, lo que rechazó la rúbrica y lo reemplazado al rehacer. */
  proposals: ContentProposal[];
  rejected: ContentProposal[];
  superseded: ContentProposal[];
  /** Los platos de la carta sin archivar, para enlazar una propuesta desde el editor (B8.3). */
  dishes: { id: string; name: string }[];
  scripts: ContentScript[];
  /** B8.6: las imágenes con IA de cada propuesta vigente, con su miniatura firmada. */
  media: Record<string, ProposalMediaItem[]>;
  posts: Record<string, { url: string; account: string }>;
  purchases: ContentPurchase[];
  history: WeekSummary[];
  /** Lo anotado a la semana que se muestra (`ai_runs.week_start`): el informe por semana. */
  cost: number;
  /**
   * Lo gastado en la semana real y en el mes de Quito y los topes ya
   * recortados, como los mira la base al frenar (`ai_budget_status`); `null`
   * si no se pudo leer.
   */
  budget: AiBudget | null;
  /** Por qué se detuvo (o que se cortó) la última corrida de la semana que se muestra; `null` si no se detuvo. */
  runNote: RunNote | null;
  degraded: boolean;
}

type Client = Awaited<ReturnType<typeof createClient>>;

/**
 * La nota de la última corrida de Claude anotada a la semana (con su estado:
 * una reserva huérfana dice que la corrida se cortó); si la lectura falla, se
 * registra y no hay nota. Desde B8.6, una imagen que falla dice su motivo en
 * su miniatura, no aquí.
 */
async function loadRunNote(supabase: Client, weekStart: string): Promise<RunNote | null> {
  const res = await supabase
    .from("ai_runs")
    .select("note, status, created_at")
    .eq("week_start", weekStart)
    .eq("provider", "anthropic")
    .order("created_at", { ascending: false })
    .limit(1);
  if (res.error) {
    logError("marketing.contenido.nota", res.error);
    return null;
  }
  return lastRunNote(res.data ?? [], Date.now());
}

/** La semana del panel de contenido (la pedida o la última) con propuestas, guiones, compras, historial, costo, gasto y la nota del freno; nunca lanza. */
export async function loadContentWeek(weekStart: string | null): Promise<ContentWeek> {
  const empty: ContentWeek = {
    week: null,
    proposals: [],
    rejected: [],
    superseded: [],
    dishes: [],
    scripts: [],
    media: {},
    posts: {},
    purchases: [],
    history: [],
    cost: 0,
    budget: null,
    runNote: null,
    degraded: false,
  };
  try {
    const supabase = await createClient();
    const briefsRes = await supabase
      .from("weekly_briefs")
      .select("id, week_start, summary_3_lines, status, evidence, data_quality_note")
      .order("week_start", { ascending: false })
      .limit(HISTORY_WEEKS);
    if (briefsRes.error) throw briefsRes.error;
    const briefs = briefsRes.data ?? [];
    let current = weekStart ? briefs.find((b) => b.week_start === weekStart) : briefs[0];
    if (weekStart && !current) {
      const one = await supabase
        .from("weekly_briefs")
        .select("id, week_start, summary_3_lines, status, evidence, data_quality_note")
        .eq("week_start", weekStart)
        .maybeSingle();
      current = one.data ?? undefined;
    }
    // B8.2: lo reemplazado al rehacer la semana y lo que rechazó la rúbrica
    // son historial; el panel cuenta y muestra solo lo vigente.
    const [allProposals, runs, status] = await Promise.all([
      supabase
        .from("marketing_proposals")
        .select("brief_id, status")
        .in(
          "brief_id",
          briefs.map((b) => b.id)
        )
        .is("superseded_at", null)
        .is("ai_rejected_reason", null),
      supabase
        .from("ai_runs")
        .select("week_start, cost_usd")
        .in(
          "week_start",
          briefs.map((b) => b.week_start)
        ),
      // El gasto y el tope de la semana real, los mismos con que frena la base.
      supabase.rpc("ai_budget_status"),
    ]);
    if (status.error) logError("marketing.contenido.gasto", status.error);
    const budget = status.error ? null : parseBudgetStatus(status.data);
    const history = summarizeWeeks(
      briefs,
      (allProposals.data ?? []) as { brief_id: string; status: ProposalStatus }[],
      runs.data ?? []
    );
    if (!current) return { ...empty, history, budget };

    const [proposalsRes, purchasesRes, weekRuns, runNote, dishesRes] = await Promise.all([
      supabase
        .from("marketing_proposals")
        .select(
          "id, title, format, hook, script_outline, best_time, effort, why, evidence, rubric_score, status, decline_reason, variant_of, menu_item_id, origin, edited_at, ai_rejected_reason, superseded_at, ai_label_confirmed, pillar, cta, business_reason, success_metric, platforms, post_text, menu_items(name), proposal_versions(kind, version)"
        )
        .eq("brief_id", current.id)
        .order("rubric_score", { ascending: false, nullsFirst: false }),
      supabase
        .from("purchase_recommendations")
        .select(
          "id, suggested_qty, reason, status, created_at, inventory_items(name, unit)"
        )
        .eq("week_start", current.week_start)
        .order("suggested_qty", { ascending: false }),
      supabase.from("ai_runs").select("cost_usd").eq("week_start", current.week_start),
      loadRunNote(supabase, current.week_start),
      supabase
        .from("menu_items")
        .select("id, name")
        .is("archived_at", null)
        .order("name"),
    ]);
    if (proposalsRes.error) throw proposalsRes.error;
    const versions = new Map<string, { proposal: number; script: number }>();
    const all: ContentProposal[] = (proposalsRes.data ?? []).map(
      ({ menu_items, proposal_versions, edited_at, ...p }) => {
        const latest = latestVersions(proposal_versions);
        versions.set(p.id, latest);
        return {
          ...p,
          status: p.status as ProposalStatus,
          origin: p.origin as ContentProposal["origin"],
          evidence: parseEvidence(p.evidence),
          dish: (menu_items as { name: string } | null)?.name ?? null,
          edited: edited_at !== null,
          version: latest.proposal,
        };
      }
    );
    // Lo vigente va al panel; lo que rechazó la rúbrica y lo reemplazado, a sus secciones.
    const { current: proposals, rejected, superseded } = groupProposals(all);
    const postIds = [
      ...new Set(
        proposals.flatMap((p) =>
          p.evidence.flatMap((e) => (e.post_id ? [e.post_id] : []))
        )
      ),
    ];
    const [scriptsRes, postsRes, media] = await Promise.all([
      supabase
        .from("proposal_scripts")
        .select(
          "proposal_id, scenes, caption, hashtags, duration_s, image_prompts, video_prompt, edited_at"
        )
        .in(
          "proposal_id",
          proposals.map((p) => p.id)
        ),
      postIds.length
        ? supabase
            .from("competitor_posts")
            .select("id, url, competitors(name)")
            .in("id", postIds)
        : Promise.resolve({ data: [], error: null }),
      loadProposalMedia(
        supabase,
        proposals.map((p) => p.id)
      ),
    ]);
    const posts = Object.fromEntries(
      (postsRes.data ?? []).map((p) => [
        p.id,
        { url: p.url, account: (p.competitors as { name: string } | null)?.name ?? "" },
      ])
    );
    return {
      week: {
        id: current.id,
        week_start: current.week_start,
        summary: (current.summary_3_lines ?? "").split("\n").filter(Boolean),
        status: current.status,
        patterns: parsePatterns(current.evidence),
        data_quality_note: current.data_quality_note,
      },
      proposals,
      rejected,
      superseded,
      dishes: dishesRes.data ?? [],
      scripts: (scriptsRes.data ?? []).map(({ edited_at, ...s }) => ({
        ...(s as Omit<ContentScript, "edited" | "version">),
        edited: edited_at !== null,
        version: versions.get(s.proposal_id)?.script ?? 1,
      })),
      media,
      posts,
      purchases: (purchasesRes.data ?? []).map((r) => ({
        id: r.id,
        name: (r.inventory_items as { name: string; unit: string } | null)?.name ?? "",
        unit: (r.inventory_items as { name: string; unit: string } | null)?.unit ?? "",
        suggested_qty: Number(r.suggested_qty),
        reason: r.reason,
        status: r.status as ContentPurchase["status"],
        created_at: r.created_at,
      })),
      history,
      cost: (weekRuns.data ?? []).reduce((s, r) => s + Number(r.cost_usd), 0),
      budget,
      runNote,
      degraded: false,
    };
  } catch (err) {
    logError("marketing.contenido", err);
    return { ...empty, degraded: true };
  }
}
