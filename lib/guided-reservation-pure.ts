import type { CartLine } from "@/lib/cart-store";

/**
 * La reserva por cuentas del pedido guiado (6.1, parte B, docs/42): una cuenta
 * o varias, con su nombre; lo que se pide va a la cuenta activa («Pidiendo
 * para»); y el anticipo, todo o la mitad de lo pedido. Sin React ni Supabase:
 * los montos de verdad los fija `create_reservation`.
 */
export type AdvancePlan = "total" | "mitad";

export interface ReservationPlan {
  /** Cuentas separadas (cada una paga lo suyo en el local) o una sola. */
  split: boolean;
  /** Los nombres de las cuentas, en orden (la primera es la del titular). */
  accounts: string[];
  /** A qué cuenta va lo que se agrega en la carta. */
  active: number;
  /** Lo que se paga ahora: todo o la mitad. */
  advance: AdvancePlan;
}

/** Hasta cuántas cuentas separadas lleva una reserva (la base pone el mismo tope). */
export const MAX_ACCOUNTS = 8;
/** Tope del nombre de una cuenta: el mismo de la base (`reservation_accounts.name`). */
export const MAX_ACCOUNT_NAME = 40;
/** Con cuentas separadas, desde 2 (con una sola no hay que separar). */
export const MIN_SPLIT_ACCOUNTS = 2;
const CENTS = 100;

export const DEFAULT_PLAN: ReservationPlan = {
  split: false,
  accounts: [""],
  active: 0,
  advance: "total",
};

/** Por qué todavía no se puede dejar el paso de las cuentas: clave de `guided.errors`. */
export type AccountsError = "account_name_required" | "account_name_repeated";

/** Los nombres que viajan: sin cuentas separadas, una sola a nombre del titular. */
export function accountNames(plan: ReservationPlan, holder: string): string[] {
  if (!plan.split) return [holder.trim().slice(0, MAX_ACCOUNT_NAME)];
  return plan.accounts.map((n) => n.trim().slice(0, MAX_ACCOUNT_NAME));
}

/** El primer motivo por el que las cuentas no sirven, o null. */
export function accountsError(plan: ReservationPlan): AccountsError | null {
  if (!plan.split) return null;
  const names = plan.accounts.map((n) => n.trim().toLocaleLowerCase("es"));
  if (names.some((n) => !n)) return "account_name_required";
  return new Set(names).size === names.length ? null : "account_name_repeated";
}

/** Cambia cuántas cuentas hay (de 2 a 8), conservando los nombres que ya estaban. */
export function resizeAccounts(plan: ReservationPlan, count: number): ReservationPlan {
  const n = Math.max(MIN_SPLIT_ACCOUNTS, Math.min(MAX_ACCOUNTS, Math.floor(count)));
  const accounts = Array.from({ length: n }, (_, i) => plan.accounts[i] ?? "");
  return { ...plan, accounts, active: Math.min(plan.active, n - 1) };
}

/**
 * Lee el plan guardado en el borrador (entrada NO confiable, regla S11): solo
 * con la forma esperada y dentro de los topes; si no, el de por omisión.
 */
export function parsePlan(raw: unknown): ReservationPlan {
  if (!raw || typeof raw !== "object") return DEFAULT_PLAN;
  const x = raw as Record<string, unknown>;
  const names = Array.isArray(x.accounts)
    ? x.accounts
        .slice(0, MAX_ACCOUNTS)
        .map((n) => (typeof n === "string" ? n.slice(0, MAX_ACCOUNT_NAME) : ""))
    : [];
  const split = x.split === true && names.length >= MIN_SPLIT_ACCOUNTS;
  const accounts = split ? names : [names[0] ?? ""];
  const active = Number(x.active);
  return {
    split,
    accounts,
    active:
      Number.isInteger(active) && active >= 0 && active < accounts.length ? active : 0,
    advance: x.advance === "mitad" ? "mitad" : "total",
  };
}

/**
 * Lo que se paga ahora, orientativo: todo o la mitad, en centavos y con el
 * medio centavo hacia arriba, como `round(total / 2, 2)` en la base.
 */
export function advanceAmount(total: number, advance: AdvancePlan): number {
  const cents = Math.round(total * CENTS);
  return (advance === "mitad" ? Math.round(cents / 2) : cents) / CENTS;
}

/** Las líneas del carrito de cada cuenta, en el orden de las cuentas. */
export function linesByAccount(cart: CartLine[], count: number): CartLine[][] {
  return Array.from({ length: Math.max(1, count) }, (_, i) =>
    cart.filter((l) => Math.min(l.account ?? 0, count - 1) === i)
  );
}
