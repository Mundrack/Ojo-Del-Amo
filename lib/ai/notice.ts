/**
 * El aviso por correo de la semana del lote (DR25, docs/16 §8): sin datos
 * personales, con el gasto de la semana y del mes. Lo usan la Edge Function
 * `ai-weekly` (Deno) y las pruebas; sin `node:` ni Supabase.
 */
import type { WeekResult } from "./week-result.ts";
import type { Budget } from "./budget.ts";

/** Lo que el aviso dice del gasto: el de la semana y, si se conoce, el del mes. */
type NoticeBudget = Pick<Budget, "spent" | "weeklyCap" | "monthSpent" | "monthlyCap">;

/**
 * El asunto y la primera línea del aviso según cómo terminó la semana (F-03:
 * sin publicaciones no es un fallo, y su nota repetiría la primera línea).
 */
const NOTICE_HEAD: Record<
  WeekResult["status"],
  (business: string, week: string) => [string, string]
> = {
  listo: (business, week) => [
    `${business} · propuestas de la semana del ${week}`,
    `Ya está el resumen de la semana del ${week} en Marketing → Contenido.`,
  ],
  sin_datos: (business, week) => [
    `${business} · la semana del ${week} no tuvo publicaciones`,
    `La semana del ${week} no tiene publicaciones registradas: no se usó la IA ni se gastó en ella.`,
  ],
  fallido: (business, week) => [
    `${business} · la semana del ${week} no se pudo preparar`,
    `El lote de la semana del ${week} quedó como fallido.`,
  ],
};

/** El aviso por correo cuando la semana queda preparada (DR25): sin datos personales. */
export function weekNoticeText(
  business: string,
  weekStart: string,
  result: WeekResult,
  saved: { proposals: number; purchases: number },
  budget: NoticeBudget
): { subject: string; text: string } {
  const [subject, head] = NOTICE_HEAD[result.status](business, weekStart);
  const lines = [
    head,
    "",
    ...result.summary,
    "",
    `Propuestas para revisar: ${saved.proposals}. Compras sugeridas: ${saved.purchases}.`,
    `Gasto de la semana: ${budget.spent.toFixed(2)} USD de ${budget.weeklyCap.toFixed(2)} USD.`,
    ...(budget.monthSpent !== null && budget.monthlyCap !== null
      ? [
          `Gasto del mes: ${budget.monthSpent.toFixed(2)} USD de ${budget.monthlyCap.toFixed(2)} USD.`,
        ]
      : []),
  ];
  if (result.note && result.status !== "sin_datos")
    lines.push("", `Nota: ${result.note}`);
  lines.push("", "Entra al panel para aprobar o descartar cada propuesta.");
  return { subject, text: lines.join("\n") };
}
