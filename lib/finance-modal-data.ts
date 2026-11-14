"use client";

import { useEffect, useState } from "react";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { friendlyError } from "@/lib/errors";
import { listRestaurantExpenses } from "@/lib/services/expenses";
import { fetchDayDetail, fetchRangeBreakdown } from "@/lib/services/finance";
import {
  recurringBetween,
  type DayDetail,
  type RangeBreakdown,
  type RecurringTotals,
} from "@/lib/finance-modal-pure";

/**
 * Datos de los modales de Finanzas (H31a) en el navegador del admin: piden
 * las RPC y los gastos del restaurante en paralelo y reparten los gastos con
 * `recurringBetween`. El estado guarda para qué fechas se pidió, así nunca se
 * muestra la respuesta de un rango anterior.
 */
export type LoadState<T> =
  | { status: "loading" }
  | { status: "error"; message: string }
  | { status: "ready"; data: T };

export interface RangeData {
  breakdown: RangeBreakdown;
  recurring: RecurringTotals;
}

export interface DayData {
  detail: DayDetail;
  recurring: RecurringTotals;
}

const LOADING = { status: "loading" } as const;

interface Tagged<T> {
  key: string;
  value: LoadState<T>;
}

async function loadRange(fromKey: string, toKey: string): Promise<LoadState<RangeData>> {
  try {
    const supabase = await loadBrowserClient();
    const [read, expenses] = await Promise.all([
      fetchRangeBreakdown(supabase, fromKey, toKey),
      listRestaurantExpenses(supabase),
    ]);
    if (!read.ok) return { status: "error", message: read.message };
    const recurring = recurringBetween(expenses, fromKey, toKey);
    return { status: "ready", data: { breakdown: read.data, recurring } };
  } catch (err) {
    return { status: "error", message: friendlyError(err) };
  }
}

async function loadDay(dayKey: string): Promise<LoadState<DayData>> {
  try {
    const supabase = await loadBrowserClient();
    const [read, expenses] = await Promise.all([
      fetchDayDetail(supabase, dayKey),
      listRestaurantExpenses(supabase),
    ]);
    if (!read.ok) return { status: "error", message: read.message };
    const recurring = recurringBetween(expenses, dayKey, dayKey);
    return { status: "ready", data: { detail: read.data, recurring } };
  } catch (err) {
    return { status: "error", message: friendlyError(err) };
  }
}

/** Desglose de un rango para `RangeBreakdownModal`. */
export function useRangeBreakdown(fromKey: string, toKey: string): LoadState<RangeData> {
  const key = `${fromKey}|${toKey}`;
  const [state, setState] = useState<Tagged<RangeData> | null>(null);
  useEffect(() => {
    let alive = true;
    loadRange(fromKey, toKey).then((value) => {
      if (alive) setState({ key, value });
    });
    return () => {
      alive = false;
    };
  }, [key, fromKey, toKey]);
  return state?.key === key ? state.value : LOADING;
}

/** Pedidos, compras y gastos de un día para `DayDetailModal`. */
export function useDayDetail(dayKey: string): LoadState<DayData> {
  const [state, setState] = useState<Tagged<DayData> | null>(null);
  useEffect(() => {
    let alive = true;
    loadDay(dayKey).then((value) => {
      if (alive) setState({ key: dayKey, value });
    });
    return () => {
      alive = false;
    };
  }, [dayKey]);
  return state?.key === dayKey ? state.value : LOADING;
}
