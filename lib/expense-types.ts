/**
 * Gastos fijos y compras (H05), aparte de `lib/types` por su tamaño; ese
 * módulo los reexporta. R6b-2: no se borran: un gasto termina o se anula, y
 * una compra se anula, siempre con su motivo.
 */
export type ExpenseScope = "restaurante" | "hogar";
export type ExpenseFrequency = "unico" | "semanal" | "mensual" | "anual";

export interface Expense {
  id: string;
  scope: ExpenseScope;
  name: string;
  amount: number;
  frequency: ExpenseFrequency;
  start_date: string; // YYYY-MM-DD
  end_date: string | null;
  /** Día de pago fijo (1-31) para gastos mensuales/anuales. Si viene,
   *  el gasto se carga 100% ese día. Si es null, se prorratea por los
   *  días reales del mes/semana/año. */
  bill_day: number | null;
  notes: string | null;
  created_at: string;
  updated_at: string;
  /** R6b-2: anulado («fue un error»), con su motivo; los gastos no se borran. */
  voided_at?: string | null;
  void_reason?: string | null;
  /** F-214: el rubro (expense-categories-pure.ts); «otros» si no se eligió. */
  category?: string;
}

export interface Purchase {
  id: string;
  item_name: string;
  quantity: number;
  unit: string;
  unit_price: number;
  total: number;
  purchased_at: string;
  notes: string | null;
  created_at: string;
  /** restaurante u hogar (H05): una compra del hogar nunca toca el inventario. */
  scope: ExpenseScope;
  /** Si sumó al inventario; `null` en compras anteriores a H05. */
  stock_applied: boolean | null;
  /** R6b-2: anulada, con su motivo (devolvió su stock); las compras no se borran. */
  voided_at?: string | null;
  void_reason?: string | null;
}
