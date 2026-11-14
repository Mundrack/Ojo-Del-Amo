import {
  clockLabel,
  CRON_PATTERNS,
  cronToQuito,
  WEEKDAY_KEYS,
  type EditableKind,
} from "@/lib/automations-pure";

/**
 * Las piezas del detalle de la bitácora que tienen su propia forma: la cuenta
 * para transferencias (D56, D97) y las automatizaciones (fila 2.5). Aparte de
 * `lib/audit-pure.ts` por su tamaño (C1, 300 líneas); ese módulo las arma y
 * reexporta los tipos. Puro.
 */

/**
 * Una pieza del detalle de una fila (G02b): una clave relativa a
 * `admin.management` (`audit.on`, `branches.statuses.active`…) con sus
 * valores, o un texto que se pinta tal cual (un nombre guardado en la base).
 */
export type AuditPiece =
  { key: string; values?: Record<string, string> } | { text: string };
/** Una parte del detalle: sus piezas van separadas por un espacio. */
export type AuditDetailPart = AuditPiece[];

/** La flecha de «de → a». */
export const ARROW = "→";

/**
 * D56 (F-335): un lado de la cuenta para transferencias como lo guarda la
 * base (`update_payment_settings` v2 y v3): banco, tipo y titular, y los
 * últimos 4 dígitos; nunca el número entero ni la cédula. Null si no hay nada
 * que decir (la primera cuenta no tiene «antes», D97).
 */
function accountSide(value: unknown): AuditPiece[] | null {
  if (!value || typeof value !== "object") return null;
  const side = value as Record<string, unknown>;
  const words = [side.bank, side.account_type, side.holder_name].filter(
    (w): w is string => typeof w === "string" && w.trim() !== ""
  );
  const pieces: AuditPiece[] = words.length ? [{ text: words.join(", ") }] : [];
  if (typeof side.account_last4 === "string" && side.account_last4) {
    pieces.push({ key: "audit.account_ending", values: { last4: side.account_last4 } });
  }
  return pieces.length ? pieces : null;
}

/**
 * La cuenta de antes y la de ahora, y si cambió la cédula del titular (sin
 * decir cuál), de `config.payment_account_changed`. Desde D97 la primera
 * cuenta también queda en la bitácora: lo dice (`first`) y no tiene «antes».
 * Sin nada que decir, ninguna parte.
 */
export function paymentAccountParts(detail: Record<string, unknown>): AuditDetailPart[] {
  const parts: AuditDetailPart[] = [];
  if (detail.first === true) parts.push([{ key: "audit.first_account" }]);
  const from = accountSide(detail.from);
  const to = accountSide(detail.to);
  if (to) parts.push([...(from ?? []), ...(from ? [{ text: ARROW }] : []), ...to]);
  if (detail.holder_id_changed === true) parts.push([{ key: "audit.holder_id_changed" }]);
  return parts;
}

/** El horario guardado en la bitácora (cron en UTC) escrito en hora de Quito. */
function automationWhen(kind: EditableKind | null, schedule: unknown): AuditPiece | null {
  if (typeof schedule !== "string") return null;
  const q = kind ? cronToQuito(kind, schedule) : null;
  if (!q) return { key: "audit.automation.raw", values: { cron: schedule } };
  const time = clockLabel(q);
  if (q.kind === "daily") return { key: "audit.automation.daily", values: { time } };
  if (q.kind === "weekly") {
    return {
      key: "audit.automation.weekly",
      values: { weekday: WEEKDAY_KEYS[q.weekday ?? 0], time },
    };
  }
  return { key: "audit.automation.monthly", values: { day: String(q.day ?? 1), time } };
}

/**
 * Lo que hizo `set_automation` (fila 2.5): pausada, reanudada o la hora de
 * antes y la de ahora en hora de Quito. La bitácora guarda el cron en UTC y
 * el tipo de horario se deduce de su forma. Una acción desconocida no pinta
 * nada.
 */
export function automationParts(detail: Record<string, unknown>): AuditDetailPart[] {
  const action = detail.action;
  if (action !== "pause" && action !== "resume" && action !== "schedule") return [];
  const parts: AuditDetailPart[] = [[{ key: `audit.automation.${action}` }]];
  if (action !== "schedule") return parts;
  const before = (detail.before ?? {}) as Record<string, unknown>;
  const after = (detail.after ?? {}) as Record<string, unknown>;
  const kind = cronKind(after.schedule) ?? cronKind(before.schedule);
  const from = automationWhen(kind, before.schedule);
  const to = automationWhen(kind, after.schedule);
  if (from && to) parts.push([from, { text: ARROW }, to]);
  return parts;
}

/** El tipo de un horario por su forma (`CRON_PATTERNS`), o null. */
function cronKind(schedule: unknown): EditableKind | null {
  if (typeof schedule !== "string") return null;
  const kinds = Object.keys(CRON_PATTERNS) as EditableKind[];
  return kinds.find((k) => CRON_PATTERNS[k].test(schedule)) ?? null;
}
