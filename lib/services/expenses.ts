import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/database.types";
import type { Expense, ExpenseScope, Purchase, RpcResult } from "@/lib/types";
import { rowsOrDegraded, type RowsResult } from "@/lib/query-result";
import type { RecurringExpense } from "@/lib/finance-modal-pure";
import { logError } from "@/lib/log";
import { parsePurchaseBranches, type PurchaseBranch } from "@/lib/purchases-pure";

/**
 * Gastos y compras (H05, H31b). Reciben el cliente de Supabase de quien llama
 * (el del servidor en las páginas, el del navegador en los formularios), así
 * este módulo no importa `lib/supabase/server` y sirve a los dos lados. Las
 * tablas tienen la policy del dueño y, desde DR34 (`20261027130000`), las de
 * permiso: `finance.view` o `expenses.manage` leen lo del restaurante y
 * `expenses.manage` registra sus gastos; el hogar es solo del dueño.
 */
type Client = SupabaseClient<Database>;

/** Compras del hogar por día (clave `YYYY-MM-DD` de Ecuador → total). */
export async function householdPurchaseTotals(
  supabase: Client,
  fromKey: string,
  toKey: string
): Promise<Map<string, number>> {
  const { data, error } = await supabase.rpc("household_purchase_totals", {
    p_from: fromKey,
    p_to: toKey,
  });
  if (error) throw error;
  const byDay = new Map<string, number>();
  for (const row of data ?? []) byDay.set(String(row.day), Number(row.total ?? 0));
  return byDay;
}

/** Compras del hogar, más recientes primero, para la pantalla Gastos → Hogar. */
export async function listHouseholdPurchases(supabase: Client): Promise<Purchase[]> {
  const { data } = await supabase
    .from("purchases")
    .select("*")
    .eq("scope", "hogar")
    .order("purchased_at", { ascending: false });
  return (data ?? []) as Purchase[];
}

/**
 * Gastos recurrentes del restaurante con las columnas justas, para los
 * modales de Finanzas (H31a). El hogar no entra en el neto del negocio (ETI-07).
 */
export async function listRestaurantExpenses(
  supabase: Client
): Promise<RecurringExpense[]> {
  const { data, error } = await supabase
    .from("expenses")
    .select("id, name, amount, frequency, start_date, end_date, bill_day")
    .eq("scope", "restaurante")
    .is("voided_at", null)
    .order("name");
  if (error) throw error;
  return data ?? [];
}

/**
 * Gastos fijos de un ámbito, del más nuevo al más viejo (Gastos → Restaurante
 * / Hogar), también los anulados (R6b-2: la página los muestra aparte).
 */
export async function listExpenses(
  supabase: Client,
  scope: ExpenseScope
): Promise<RowsResult<Expense>> {
  const res = await supabase
    .from("expenses")
    .select("*")
    .eq("scope", scope)
    .order("created_at", { ascending: false });
  return rowsOrDegraded(`gastos.${scope}`, {
    data: res.data as Expense[] | null,
    error: res.error,
  });
}

/** Tope de compras que lista Gastos → Stock (la tarjeta lo dice). */
export const STOCK_PURCHASES_LIMIT = 200;

/** Compras del restaurante, las más recientes primero (Gastos → Stock). */
export async function listRestaurantPurchases(supabase: Client) {
  const res = await supabase
    .from("purchases")
    .select("*")
    .eq("scope", "restaurante")
    .order("purchased_at", { ascending: false })
    .limit(STOCK_PURCHASES_LIMIT);
  return rowsOrDegraded("compras", res);
}

/**
 * D117: dónde puede entrar una compra del local (`my_purchase_branches`): la
 * principal y las demás donde la sesión compra. [] si la base no respondió:
 * «Nueva compra» no manda sucursal y la base pone la principal, como antes.
 */
export async function listPurchaseBranches(supabase: Client): Promise<PurchaseBranch[]> {
  const { data, error } = await supabase.rpc("my_purchase_branches");
  if (error) logError("compras.sucursales", error);
  return (error ? null : parsePurchaseBranches(data)) ?? [];
}

export type NewExpense = Database["public"]["Tables"]["expenses"]["Insert"];

/** Registra un gasto fijo. */
export async function insertExpense(
  supabase: Client,
  expense: NewExpense
): Promise<{ error: unknown }> {
  const { error } = await supabase.from("expenses").insert(expense);
  return { error };
}

/** Lo que responde una RPC de gastos: el resultado de la base o el error de la red. */
interface ExpenseRpcResult {
  result: RpcResult | null;
  error: unknown;
}

/**
 * R6b-2: «ya no se paga»: fija el último día del gasto (`end_expense`); lo
 * anterior queda en Finanzas. Los gastos no se borran.
 */
export async function endExpense(
  supabase: Client,
  id: string,
  lastDay: string
): Promise<ExpenseRpcResult> {
  const { data, error } = await supabase.rpc("end_expense", {
    p_id: id,
    p_last_day: lastDay,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/**
 * R6b-2: «fue un error»: anula el gasto con su motivo (`void_expense`); sale
 * de Finanzas y queda en «Anulados».
 */
export async function voidExpense(
  supabase: Client,
  id: string,
  reason: string
): Promise<ExpenseRpcResult> {
  const { data, error } = await supabase.rpc("void_expense", {
    p_id: id,
    p_reason: reason,
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** F-214: cambia el rubro de un gasto fijo (`set_expense_category`). */
export async function setExpenseCategory(
  supabase: Client,
  id: string,
  category: string
): Promise<ExpenseRpcResult> {
  const { data, error } = await supabase.rpc("set_expense_category", {
    p: { expense_id: id, category },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}
