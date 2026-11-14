"use client";

import { useId, useState } from "react";
import { Plus, X, Loader2 } from "lucide-react";
import { useTranslations } from "next-intl";
import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { insertExpense } from "@/lib/services/expenses";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import { useRouter } from "next/navigation";
import type { ExpenseFrequency, ExpenseScope } from "@/lib/types";
import {
  EXPENSE_CATEGORIES,
  looksLikeSalary,
  type ExpenseCategory,
} from "@/lib/expense-categories-pure";
import { cn, toEcuadorDateKey } from "@/lib/utils";
import Dialog from "@/components/ui/Dialog";
import { LabeledField } from "@/components/admin/FieldMessage";
import { useFieldErrors } from "@/lib/use-field-errors";

const FREQUENCIES: ExpenseFrequency[] = ["unico", "semanal", "mensual", "anual"];
/** El día de pago va del 1 al 31. */
const BILL_DAY_MAX = 31;

/**
 * Gastos → Nuevo gasto (restaurante u hogar); desde B7.6, con sus textos en
 * messages. Desde B9.4, un dato que falta o no sirve marca su campo, deja el
 * aviso debajo y le da el foco (regla F2).
 */
export default function ExpenseForm({ scope }: { scope: ExpenseScope }) {
  const t = useTranslations("admin.expenses.form");
  const router = useRouter();
  const titleId = useId();
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [name, setName] = useState("");
  const [amount, setAmount] = useState("");
  const [frequency, setFrequency] = useState<ExpenseFrequency>("mensual");
  const [startDate, setStartDate] = useState(toEcuadorDateKey(new Date()));
  const [endDate, setEndDate] = useState("");
  const [notes, setNotes] = useState("");
  const [billDay, setBillDay] = useState<string>("");
  // F-214: el rubro (solo en el restaurante).
  const [category, setCategory] = useState<ExpenseCategory>("otros");
  const restaurant = scope === "restaurante";
  const errors = useFieldErrors();
  // El día de pago solo existe para los gastos mensuales y anuales.
  const usesBillDay = frequency === "mensual" || frequency === "anual";

  function reset() {
    setName("");
    setAmount("");
    setFrequency("mensual");
    setStartDate(toEcuadorDateKey(new Date()));
    setEndDate("");
    setNotes("");
    setBillDay("");
    setCategory("otros");
  }

  function close() {
    setOpen(false);
    errors.clear();
  }

  async function save() {
    errors.clear();
    if (!name.trim()) return errors.show("name", t("missing_name"));
    const value = Number(amount);
    if (!value || value <= 0) return errors.show("amount", t("invalid_amount"));
    // F-330: como expenses_dates_order en la base, pero con el aviso en su campo.
    if (endDate && endDate < startDate)
      return errors.show("ends", t("ends_before_start"));
    // Un día escrito y después oculto (al pasar a «único») ya no se valida ni se guarda.
    const bd = usesBillDay && billDay ? Number(billDay) : null;
    if (bd != null && (!Number.isInteger(bd) || bd < 1 || bd > BILL_DAY_MAX))
      return errors.show("bill_day", t("invalid_bill_day", { max: BILL_DAY_MAX }));
    setSaving(true);
    const supabase = await loadBrowserClient();
    const { error } = await insertExpense(supabase, {
      scope,
      name: name.trim(),
      amount: value,
      frequency,
      start_date: startDate,
      end_date: endDate || null,
      bill_day: bd,
      notes: notes.trim() || null,
      category: restaurant ? category : "otros",
    });
    setSaving(false);
    if (error) return toast.error(friendlyError(error));
    toast.success(t("saved"));
    reset();
    close();
    router.refresh();
  }

  return (
    <>
      <button
        onClick={() => setOpen(true)}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium transition-all"
      >
        <Plus className="w-4 h-4" /> {t("new")}
      </button>

      <Dialog
        open={open}
        onClose={close}
        labelledBy={titleId}
        panelClassName="w-full md:max-w-lg bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden"
      >
        <div className="flex-none flex items-center justify-between px-5 pt-5 pb-4 md:px-6 md:pt-6">
          <div>
            <p className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-gold">
              {restaurant ? t("scope_restaurant") : t("scope_household")}
            </p>
            <p
              id={titleId}
              className="font-display text-xl md:text-2xl text-ojo-cream mt-1"
            >
              {t("new")}
            </p>
          </div>
          <button
            onClick={close}
            aria-label={t("close")}
            className="w-9 h-9 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/70"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* 2.1: el formulario se desplaza y «Guardar gasto» queda en un pie fijo. */}
        <div className="flex-1 min-h-0 overflow-y-auto overscroll-contain px-5 md:px-6 pb-4 space-y-3.5">
          <LabeledField label={t("name")} message={errors.message("name")}>
            <input
              {...errors.field("name")}
              value={name}
              onChange={(e) => setName(e.target.value)}
              className="input"
              placeholder={
                restaurant
                  ? t("name_placeholder_restaurant")
                  : t("name_placeholder_household")
              }
            />
          </LabeledField>
          {/* F-212: los sueldos viven en RRHH; aquí se contarían dos veces. */}
          {restaurant && looksLikeSalary(name) && (
            <p className="text-xs text-ojo-warn" data-testid="expense-salary-warning">
              {t("salary_warning")}
            </p>
          )}
          {restaurant && (
            <LabeledField label={t("category")}>
              <select
                value={category}
                onChange={(e) => setCategory(e.target.value as ExpenseCategory)}
                className="input"
                data-testid="expense-category"
              >
                {EXPENSE_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {t(`categories.${c}`)}
                  </option>
                ))}
              </select>
            </LabeledField>
          )}
          <div className="grid grid-cols-2 gap-3">
            <LabeledField label={t("amount")} message={errors.message("amount")}>
              <input
                {...errors.field("amount")}
                type="number"
                step="0.01"
                min="0"
                value={amount}
                onChange={(e) => setAmount(e.target.value)}
                className="input"
                placeholder="0.00"
              />
            </LabeledField>
            <LabeledField label={t("frequency")}>
              <div className="grid grid-cols-4 gap-1">
                {FREQUENCIES.map((f) => (
                  <button
                    key={f}
                    type="button"
                    onClick={() => setFrequency(f)}
                    aria-pressed={frequency === f}
                    className={cn(
                      "px-1 py-2 rounded-lg text-[11px] border transition-all",
                      frequency === f
                        ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
                        : "border-ojo-line text-ojo-cream/70"
                    )}
                  >
                    {t(`frequencies.${f}`)}
                  </button>
                ))}
              </div>
            </LabeledField>
          </div>
          <div className="grid grid-cols-2 gap-3">
            <LabeledField label={t("starts")}>
              <input
                type="date"
                value={startDate}
                onChange={(e) => setStartDate(e.target.value)}
                className="input"
              />
            </LabeledField>
            <LabeledField label={t("ends")} message={errors.message("ends")}>
              <input
                {...errors.field("ends")}
                type="date"
                min={startDate}
                value={endDate}
                onChange={(e) => setEndDate(e.target.value)}
                className="input"
                placeholder={t("ends_placeholder")}
              />
            </LabeledField>
          </div>

          {usesBillDay && (
            <div className="rounded-2xl border border-ojo-line bg-ojo-graphite/50 p-3">
              <LabeledField
                label={
                  frequency === "anual" ? t("bill_day_yearly") : t("bill_day_monthly")
                }
                message={errors.message("bill_day")}
              >
                <input
                  {...errors.field("bill_day")}
                  type="number"
                  min="1"
                  max={BILL_DAY_MAX}
                  value={billDay}
                  onChange={(e) => setBillDay(e.target.value)}
                  className="input"
                  placeholder={t("bill_day_placeholder")}
                />
              </LabeledField>
              <p className="mt-2 text-[11px] text-ojo-cream/70 leading-relaxed">
                {t.rich("bill_day_hint", {
                  strong: (chunks) => <strong>{chunks}</strong>,
                })}
              </p>
            </div>
          )}

          <LabeledField label={t("notes")}>
            <textarea
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              rows={2}
              className="input h-auto py-3"
              placeholder={t("notes_placeholder")}
            />
          </LabeledField>
        </div>

        <div className="flex-none px-5 md:px-6 pt-4 pb-5 md:pb-6 border-t border-ojo-line">
          <button
            onClick={save}
            disabled={saving}
            className="w-full h-12 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium transition-all disabled:opacity-50 flex items-center justify-center gap-2"
          >
            {saving && <Loader2 className="w-4 h-4 animate-spin" />}
            {t("save")}
          </button>
        </div>
      </Dialog>
      {/* 2.1: sin copia local de `.input` (fijaba 15 px y el iPhone acercaba la
          página al enfocar); vale la de globals.css, de 16 px. */}
    </>
  );
}
