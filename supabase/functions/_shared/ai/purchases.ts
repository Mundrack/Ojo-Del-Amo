/**
 * El porqué de cada compra sugerida, con una plantilla en código (DR24): tres
 * líneas con los números que ya calculó SQL (H21). La IA no decide
 * cantidades ni las redacta.
 */
const WEEK_DAYS = 7;
const QTY = new Intl.NumberFormat("es-EC", { maximumFractionDigits: 3 });
const DAYS = new Intl.NumberFormat("es-EC", { maximumFractionDigits: 1 });

export interface CoverageForReason {
  name: string;
  unit: string;
  suggested_qty: number;
  coverage_days: number | null;
  lead_time_days: number;
  safety_margin_days: number;
  trend: string;
  forecast_confidence: string;
}

/** Motivo legible de una compra sugerida: cuánto comprar y por qué no alcanza el stock. */
export function purchaseReason(c: CoverageForReason): string {
  const horizon = WEEK_DAYS + Number(c.lead_time_days) + Number(c.safety_margin_days);
  const first = `Comprar ${QTY.format(Number(c.suggested_qty))} ${c.unit} de ${c.name}.`;
  const second =
    c.coverage_days == null
      ? "No hubo consumo en la ventana: la cantidad completa el mínimo del ingrediente."
      : `El stock alcanza para ${DAYS.format(Number(c.coverage_days))} días y hay que cubrir ${horizon} (una semana, ${c.lead_time_days} de reposición y ${c.safety_margin_days} de margen).`;
  let third =
    c.trend === "sube"
      ? "El consumo sube frente a las dos semanas anteriores: si no se compra, puede faltar antes del próximo pedido."
      : c.trend === "baja"
        ? "El consumo baja: si el proveedor lo permite, se puede comprar un poco menos."
        : "El consumo está estable.";
  if (c.forecast_confidence === "baja")
    third += " Hay poco historial: conviene revisarlo a ojo.";
  return [first, second, third].join("\n");
}
