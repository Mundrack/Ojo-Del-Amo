"use client";

import { useId, useState } from "react";
import { useTranslations } from "next-intl";
import { Ban, CalendarX, Loader2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import FieldMessage from "@/components/admin/FieldMessage";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { VOID_REASON_MAX, VOID_REASON_MIN } from "@/components/admin/VoidReasonDialog";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { BUTTON, DANGER, PRIMARY } from "@/components/admin/branches/ui";
import { endExpense, voidExpense } from "@/lib/services/expenses";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { cn, toEcuadorDateKey } from "@/lib/utils";
import type { Expense } from "@/lib/types";

type Mode = "end" | "void";

/**
 * Un gasto fijo no se borra (R6, R6b-2). La pregunta es qué pasó con él:
 * - «Ya no se paga»: se cierra su último día y lo anterior queda en
 *   Finanzas (`end_expense`).
 * - «Fue un error»: se anula con su motivo y sale de Finanzas
 *   (`void_expense`); queda en «Anulados».
 * La base valida las fechas y el motivo; su mensaje se muestra tal cual. D91
 * (F-324): si el último día no sirve (antes del inicio, o en un mes que
 * Contabilidad ya cerró), el mensaje va debajo del campo (regla F2).
 */
export default function ExpenseEndDialog({
  expense,
  open,
  onClose,
}: {
  expense: Expense;
  open: boolean;
  onClose: () => void;
}) {
  const t = useTranslations("admin.expenses.end");
  const { busy, run } = useRpcRunner();
  const titleId = useId();
  const fieldId = useId();
  const dayErrorId = useId();
  const today = toEcuadorDateKey(new Date());
  const [mode, setMode] = useState<Mode>("end");
  const [lastDay, setLastDay] = useState(
    today < expense.start_date ? expense.start_date : today
  );
  const [dayError, setDayError] = useState<string | null>(null);
  const [reason, setReason] = useState("");
  const ready = mode === "end" ? !!lastDay : reason.trim().length >= VOID_REASON_MIN;

  async function submit() {
    setDayError(null);
    const supabase = await loadBrowserClient();
    const done = await run(
      mode === "end"
        ? endExpense(supabase, expense.id, lastDay)
        : voidExpense(supabase, expense.id, reason.trim()),
      undefined,
      { handled: (r) => mode === "end" && r?.ok === false && r.error === "invalid_input" }
    );
    if (!done) return;
    if (!done.ok) return setDayError(done.message);
    if (typeof done.message === "string") toast.success(done.message);
    onClose();
  }

  const option = (value: Mode, Icon: typeof Ban) => (
    <label
      className={cn(
        "flex cursor-pointer gap-3 rounded-2xl border p-3 text-sm",
        mode === value ? "border-ojo-gold/60 bg-ojo-gold/5" : "border-ojo-line"
      )}
    >
      <input
        type="radio"
        name="expense-end-mode"
        value={value}
        checked={mode === value}
        onChange={() => setMode(value)}
        className="mt-1 accent-ojo-gold"
        data-testid={`expense-${value}`}
      />
      <span>
        <span className="flex items-center gap-1.5 text-ojo-cream">
          <Icon className="w-3.5 h-3.5" aria-hidden />
          {t(`${value}_title`)}
        </span>
        <span className="mt-0.5 block text-xs text-ojo-cream/70">
          {t(`${value}_hint`)}
        </span>
      </span>
    </label>
  );

  return (
    <Dialog
      open={open}
      onClose={onClose}
      labelledBy={titleId}
      variant="dialog"
      panelClassName="w-full max-w-md bg-ojo-charcoal border border-ojo-line rounded-3xl p-5 md:p-6"
    >
      <h2 id={titleId} className="font-display text-xl text-ojo-cream">
        {t("title", { name: expense.name })}
      </h2>
      <form
        className="mt-4 space-y-4"
        onSubmit={(ev) => {
          ev.preventDefault();
          if (ready) void submit();
        }}
      >
        <div className="space-y-2">
          {option("end", CalendarX)}
          {option("void", Ban)}
        </div>
        {mode === "end" ? (
          <div>
            <label htmlFor={fieldId} className={LABEL}>
              {t("last_day")}
            </label>
            <input
              id={fieldId}
              type="date"
              required
              min={expense.start_date}
              value={lastDay}
              onChange={(ev) => {
                setLastDay(ev.target.value);
                setDayError(null);
              }}
              aria-invalid={dayError ? true : undefined}
              aria-describedby={dayError ? dayErrorId : undefined}
              className={FIELD}
              data-testid="expense-last-day"
            />
            <FieldMessage
              message={dayError ? { id: dayErrorId, text: dayError } : null}
            />
          </div>
        ) : (
          <div>
            <label htmlFor={fieldId} className={LABEL}>
              {t("reason")}
            </label>
            <textarea
              id={fieldId}
              required
              rows={3}
              minLength={VOID_REASON_MIN}
              maxLength={VOID_REASON_MAX}
              value={reason}
              onChange={(ev) => setReason(ev.target.value)}
              placeholder={t("reason_placeholder")}
              className={`${FIELD} h-auto py-2`}
              data-testid="void-reason"
            />
          </div>
        )}
        <div className="flex flex-wrap justify-end gap-2 border-t border-ojo-line/60 pt-4">
          <button type="button" onClick={onClose} className={BUTTON}>
            {t("cancel")}
          </button>
          <button
            type="submit"
            disabled={busy || !ready}
            className={mode === "end" ? PRIMARY : DANGER}
            data-testid="expense-end-confirm"
          >
            {busy && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
            {t(mode === "end" ? "confirm_end" : "confirm_void")}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
