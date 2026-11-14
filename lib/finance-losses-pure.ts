import { csvAmount, csvNumber } from "@/lib/csv-pure";
import { toCsv } from "@/lib/marketing-pure";

/**
 * P5b · Finanzas → Pérdidas: los tipos de pérdida (los ajustes de P5 y P6a,
 * y la merma de los pedidos anulados de P4), en el orden de la pantalla.
 */
export const LOSS_KINDS = ["remake", "courtesy", "removal", "void"] as const;
export type LossKind = (typeof LOSS_KINDS)[number];

export interface LossKindTotal {
  count: number;
  units: number;
  cost: number;
  refunded: number;
}

export interface LossesReport {
  kinds: Partial<Record<LossKind, LossKindTotal>>;
  dishes: {
    menu_item_id: string | null;
    name: string;
    remakes: number;
    courtesies: number;
    removals: number;
    cost: number;
    refunded: number;
  }[];
  reasons: {
    kind: LossKind;
    reason_code: string;
    count: number;
    cost: number;
    refunded: number;
  }[];
  /** Los errores (rehechos y quitados) por turno, para RRHH: solo información. */
  shifts: {
    shift: "morning" | "afternoon" | "night";
    errors: number;
    units: number;
    cost: number;
  }[];
  voids: { reason_code: string | null; orders: number; cost: number }[];
}

/** Lo que devuelve `finance_losses`, con los anulados como un tipo más. */
export function parseLosses(r: Record<string, unknown>): LossesReport {
  const voids = (r.voids as LossesReport["voids"] | undefined) ?? [];
  const kinds: LossesReport["kinds"] = { ...((r.kinds as LossesReport["kinds"]) ?? {}) };
  if (voids.length > 0) {
    kinds.void = {
      count: voids.reduce((sum, v) => sum + Number(v.orders), 0),
      units: 0,
      cost: Math.round(voids.reduce((sum, v) => sum + Number(v.cost), 0) * 100) / 100,
      refunded: 0,
    };
  }
  return {
    kinds,
    dishes: (r.dishes as LossesReport["dishes"] | undefined) ?? [],
    reasons: (r.reasons as LossesReport["reasons"] | undefined) ?? [],
    shifts: (r.shifts as LossesReport["shifts"] | undefined) ?? [],
    voids,
  };
}

/**
 * Las pérdidas por plato como CSV, con la coma decimal (D99): los platos
 * rehechos, regalados y quitados como los cuenta la base, y los montos con
 * dos decimales.
 */
export function lossesCsv(rows: LossesReport["dishes"], header: string[]): string {
  return toCsv(
    header,
    rows.map((d) => [
      d.name,
      csvNumber(d.remakes),
      csvNumber(d.courtesies),
      csvNumber(d.removals),
      csvAmount(d.cost),
      csvAmount(d.refunded),
    ])
  );
}
