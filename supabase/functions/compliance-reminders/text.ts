/**
 * El texto del recordatorio de obligaciones (G14a, D37): el tipo, el RUC,
 * la fecha y cuántas personas; nunca un nombre, una cédula ni un monto.
 * Puro: lo usan la Edge Function (Deno) y las pruebas (Node), que exigen
 * que cada nombre sea el mismo de `admin.hr.filings.kinds` en es.json.
 */

/** Los nombres de cada obligación (iguales a los del panel en español). */
export const KIND_LABELS: Record<string, string> = {
  payroll_payment: "Pago de sueldos",
  iess_contributions: "Planilla de aportes del IESS",
  sri_withholding: "Retenciones en la fuente (formulario 103)",
  iess_entry: "Aviso de entrada al IESS",
  mdt_worker_registration: "Registro del trabajador en el SUT",
  iess_salary_change: "Aviso de cambio de sueldo al IESS",
  iess_exit: "Aviso de salida al IESS",
  mdt_finiquito: "Acta de finiquito en el SUT",
  liquidation_payment: "Pagar o consignar la liquidación",
  // D115 (20261104105000): el 107 de quien sale, a los 30 días (RLRTI art. 96).
  sri_107_exit: "Formulario 107 de quien sale",
  decimos_request: "Pedidos de décimos acumulados o mensuales",
  decimos_request_hire: "Pedido de décimos de quien ingresa",
  sri_107: "Formulario 107 a cada trabajador",
  sri_rdep: "Anexo RDEP",
  sri_gp_collection: "Proyecciones de gastos personales (SRI-GP)",
  d14_payment: "Pago del décimo cuarto",
  mdt_d14_registration: "Registro del décimo cuarto en el Ministerio",
  // D67 (20261029258000): la compensación del salario digno vence el 31-mar.
  dignified_wage_payment: "Pago de la compensación del salario digno",
  profit_sharing_payment: "Pago de utilidades",
  mdt_profit_sharing_registration: "Registro de utilidades en el Ministerio",
  d13_payment: "Pago del décimo tercero",
  mdt_d13_registration: "Registro del décimo tercero en el Ministerio",
};

export interface ReminderItem {
  obligation_id: string;
  kind: string;
  legal_name: string;
  due_on: string;
  days_left: number;
  threshold: number;
  per_person: boolean;
}

const MONTHS = [
  "enero",
  "febrero",
  "marzo",
  "abril",
  "mayo",
  "junio",
  "julio",
  "agosto",
  "septiembre",
  "octubre",
  "noviembre",
  "diciembre",
];

/** «14 de octubre de 2026» de una fecha YYYY-MM-DD. */
export function longDate(iso: string): string {
  const [y, m, d] = iso.split("-").map(Number);
  return `${d} de ${MONTHS[m - 1]} de ${y}`;
}

function inDays(n: number): string {
  if (n === 0) return "vence hoy";
  return n === 1 ? "vence mañana" : `vence en ${n} días`;
}

/** El asunto y el texto del correo, agrupando lo que vence el mismo día. */
export function reminderText(
  business: string,
  items: ReminderItem[]
): { subject: string; text: string } {
  const groups = new Map<string, { item: ReminderItem; count: number }>();
  for (const it of items) {
    const key = `${it.due_on}|${it.kind}|${it.legal_name}`;
    const g = groups.get(key);
    if (g) g.count += 1;
    else groups.set(key, { item: it, count: 1 });
  }
  const lines = [...groups.values()].map(({ item, count }) => {
    const who = item.per_person
      ? ` · ${count} ${count === 1 ? "persona" : "personas"}`
      : "";
    const label = KIND_LABELS[item.kind] ?? item.kind;
    return `• ${label}${who} — ${longDate(item.due_on)} (${inDays(item.days_left)}) · ${item.legal_name}`;
  });
  return {
    subject: `Obligaciones por vencer · ${business}`,
    text: [
      "Hola:",
      "",
      "Estas obligaciones vencen pronto:",
      "",
      ...lines,
      "",
      "Revísalas y márcalas en el panel: RRHH → Declaraciones.",
      "Este aviso no lleva datos personales: los detalles están en el panel.",
    ].join("\n"),
  };
}
