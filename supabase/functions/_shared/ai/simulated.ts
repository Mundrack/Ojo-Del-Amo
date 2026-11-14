/**
 * Respuestas simuladas para correr el lote sin red ni costo (H22):
 * `npm run ai:week -- --simulado`, `npm run ai:eval -- --simulado` y las
 * pruebas. Arma un resumen y propuestas que citan publicaciones reales del
 * tablero con sus valores, así el pipeline completo (B1, crítico, guardado)
 * se ejercita igual que con el modelo. Nunca se confunde con una corrida
 * real: la primera línea del resumen empieza con «(simulado)».
 */
import { detectLanguage } from "../translate/detect-pure.ts";
import type { WeeklyPayload } from "./payload.ts";
import { fakeProvider, type AiRequest } from "./provider.ts";
import { BRIEF_TOOL, REWRITE_TOOL } from "./schemas.ts";
import { SCRIPT_TOOL } from "./script-schema.ts";
import { TRANSLATE_TARGETS, type TranslateJob } from "./translate.ts";
import { TEXT_TARGETS, type PreparedText } from "./translate-texts.ts";
import { CRITIC_TOOL } from "./verdict-schema.ts";

const SIMULATED_SCORE = 7;
const SIMULATED_PROPOSALS = 3;

function briefFrom(payload: WeeklyPayload) {
  const ranked = [...payload.posts].sort((a, b) => b.comments - a.comments);
  const top = ranked.slice(0, SIMULATED_PROPOSALS);
  // El esquema pide de 3 a 5 propuestas: con menos publicaciones se repiten.
  const picks = top.length
    ? Array.from({ length: SIMULATED_PROPOSALS }, (_, i) => top[i % top.length])
    : [];
  const dish = payload.top_dishes[0]?.name ?? null;
  const proposals = picks.map((p, i) => ({
    title: `Idea ${i + 1} inspirada en ${p.ref}`,
    format: "video_corto",
    pillar: p.topic ?? "producto",
    hook: "Pregunta en los primeros 2 segundos",
    script_outline: ["Plano del plato", "Proceso", "Pregunta al final"],
    cta: "¿Con o sin ají?",
    best_time: "viernes 19h",
    effort: "bajo",
    menu_item: dish,
    business_reason: dish
      ? `Empuja ${dish}, el plato más vendido`
      : "Sin datos de ventas",
    why: [`${p.ref} tuvo ${p.comments} comentarios`],
    evidence: [{ post_ref: p.ref, metric: "comments", value: p.comments }],
    success_metric: "Más comentarios que el promedio propio",
    // D85: la red y el texto listo para pegar, como los pide el esquema.
    platforms: ["instagram"],
    post_text:
      "(simulado) ¿Con o sin ají? Cuéntanos en comentarios. #quito #comidaecuatoriana",
  }));
  return {
    summary_3_lines: [
      `(simulado) ${payload.data_quality.posts} publicaciones en el tablero, ${payload.data_quality.outliers} destacadas.`,
      top[0]
        ? `La más comentada fue ${top[0].ref} con ${top[0].comments} comentarios.`
        : "Sin publicaciones esta semana.",
      "Esta semana: tres videos cortos que terminan con una pregunta.",
    ],
    patterns: top.length
      ? [
          {
            pattern: "preguntas al final",
            evidence: [top[0].ref],
            why_it_works: "invitan a comentar",
          },
        ]
      : [],
    proposals,
    data_quality_note:
      payload.data_quality.posts < 20 ? "Pocas publicaciones: tomar con cautela." : "",
  };
}

/** Proveedor simulado que responde cada herramienta con datos del payload. */
export function simulatedProvider(payload: WeeklyPayload) {
  // Sin tokens ni costo, y con su propio nombre en `ai_runs`.
  return fakeProvider(simulatedAnswer(payload), NO_USAGE, "simulado");
}

const NO_USAGE = { inputTokens: 0, outputTokens: 0 };

/**
 * Traductor simulado de la cola (B7.2), para la pila local sin clave y las
 * pruebas: cada idioma lleva su código delante («(fr) Seco de chivo») y un
 * texto que no parece español (`detectLanguage`) vuelve con su «(es)», así
 * se ejercita también el paso a español (B7.3). Nunca corre en producción:
 * la Edge Function lo usa solo en la pila local.
 */
export function simulatedTranslator(batch: readonly TranslateJob[]) {
  return fakeProvider(
    () => ({
      items: batch.map((job, i) => {
        const lang = detectLanguage(job.text);
        const spanish = lang === "es" ? job.text : `(es) ${job.text}`;
        return {
          id: String(i + 1),
          source_lang: lang,
          spanish,
          ...Object.fromEntries(TRANSLATE_TARGETS.map((l) => [l, `(${l}) ${spanish}`])),
        };
      }),
    }),
    NO_USAGE,
    "simulado"
  );
}

/**
 * Traductor simulado de los textos de la interfaz (B7.6): «(fr) …» delante
 * del español, con las fichas intactas. Solo en la pila local sin clave: el
 * script se niega a guardarlo en messages/ (`i18n:completar`).
 */
export function simulatedTextTranslator(batch: readonly PreparedText[]) {
  return fakeProvider(
    () => ({
      items: batch.map((t, i) => ({
        id: String(i + 1),
        clave: t.source.key,
        ...Object.fromEntries(TEXT_TARGETS.map((l) => [l, `(${l}) ${t.es}`])),
      })),
    }),
    NO_USAGE,
    "simulado"
  );
}

function simulatedAnswer(payload: WeeklyPayload) {
  return (request: AiRequest) => {
    switch (request.tool.name) {
      case BRIEF_TOOL.name:
        return briefFrom(payload);
      case CRITIC_TOOL.name: {
        const count = (request.prompt.match(/"index":/g) ?? []).length;
        return {
          verdicts: Array.from({ length: count }, (_, index) => ({
            index,
            blockers: { B2: true, B3: true, B4: true, B5: true, B6: true },
            total: SIMULATED_SCORE,
            fixes: [],
            verdict: "mostrar",
          })),
        };
      }
      case REWRITE_TOOL.name:
        // Una variante pedida a mano (H23b) sí vuelve con una propuesta.
        return {
          proposals: request.prompt.includes("variante")
            ? briefFrom(payload)
                .proposals.slice(0, 1)
                .map((p) => ({ ...p, title: `Variante de ${p.title}` }))
            : [],
        };
      case SCRIPT_TOOL.name:
        return {
          scenes: [
            {
              from_s: 0,
              to_s: 2,
              shot: "Primer plano",
              on_screen: "¿Con o sin ají?",
              voice: "",
            },
            {
              from_s: 2,
              to_s: 12,
              shot: "Proceso en la parrilla",
              on_screen: "",
              voice: "Así lo hacemos",
            },
            {
              from_s: 12,
              to_s: 15,
              shot: "Plato servido",
              on_screen: "Cuéntanos",
              voice: "",
            },
          ],
          caption: "(simulado) ¿Con o sin ají?",
          hashtags: ["#quito"],
          duration_s: 15,
          // B8.4: una foto por escena y el video entero en un prompt.
          image_prompts: [0, 1, 2].map((scene_index) => ({
            scene_index,
            prompt: `(simulado) Foto vertical del plato en la escena ${scene_index + 1}, luz natural de ventana.`,
          })),
          video_prompt:
            "(simulado) Video vertical de 15 s: primer plano del plato, la parrilla y el plato servido.",
        };
      default:
        return null;
    }
  };
}
