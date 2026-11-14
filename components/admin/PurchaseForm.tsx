"use client";

import { useEffect, useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Plus, X } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import PurchaseAmountFields from "@/components/admin/PurchaseAmountFields";
import PurchaseBranchField from "@/components/admin/PurchaseBranchField";
import PurchaseDateNotesFields from "@/components/admin/PurchaseDateNotesFields";
import PurchaseInventoryPicker from "@/components/admin/PurchaseInventoryPicker";
import { friendlyError } from "@/lib/errors";
import { defaultPurchaseBranch, type PurchaseBranch } from "@/lib/purchases-pure";
import {
  purchaseDateWindow,
  purchaseDayAllowed,
  purchaseErrorField,
  purchaseUnitFor,
} from "@/lib/purchase-rules-pure";
import { listInventoryForPurchase, registerPurchase } from "@/lib/services/purchases";
import { useFieldErrors } from "@/lib/use-field-errors";
import {
  ecuadorInputValue,
  ecuadorLocalToUTC,
  formatDateKey,
  toEcuadorDateKey,
} from "@/lib/utils";
import type { ExpenseScope, InventoryItem } from "@/lib/types";

const DEFAULT_UNIT = "kg";
/** `YYYY-MM-DD` del valor de un `datetime-local`. */
const DAY_KEY_LENGTH = 10;

/**
 * «Nueva compra» del panel (H05). La casilla «Esto es del hogar» manda la
 * compra a la meta personal: no suma al inventario ni cuenta en los gastos
 * del restaurante (lo garantiza `register_purchase` en el servidor). La fecha
 * se pide y se muestra en hora de Ecuador. Desde B9.4, un dato que falta o no
 * sirve marca su campo, deja el aviso debajo y le da el foco (regla F2).
 * D89 (F-317, F-318): la fecha va del mes en curso o de 7 días atrás a hoy, y
 * la unidad de un insumo elegido es la suya; la base lo vuelve a validar y su
 * mensaje queda debajo del campo.
 * D117: con dos o más sucursales donde la sesión compra (`branches`, de
 * `my_purchase_branches`), se elige a cuál entra la compra; con una, va a esa.
 */
export default function PurchaseForm({
  defaultScope = "restaurante",
  branches = [],
}: {
  defaultScope?: ExpenseScope;
  branches?: PurchaseBranch[];
}) {
  const t = useTranslations("admin.purchases");
  const locale = useLocale();
  const router = useRouter();
  const titleId = useId();
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [inventory, setInventory] = useState<InventoryItem[]>([]);
  const [loadingInv, setLoadingInv] = useState(false);

  const [query, setQuery] = useState("");
  const [selectedInvId, setSelectedInvId] = useState<string | null>(null);
  const [quantity, setQuantity] = useState("1");
  const [unit, setUnit] = useState(DEFAULT_UNIT);
  const [unitPrice, setUnitPrice] = useState("");
  const [purchasedAt, setPurchasedAt] = useState(() => ecuadorInputValue());
  const [notes, setNotes] = useState("");
  const [household, setHousehold] = useState(defaultScope === "hogar");
  const [updateInventory, setUpdateInventory] = useState(true);
  const [branchId, setBranchId] = useState(() => defaultPurchaseBranch(branches));
  const errors = useFieldErrors();

  useEffect(() => {
    if (!open || household) return;
    let cancelled = false;
    setLoadingInv(true);
    listInventoryForPurchase().then((items) => {
      if (cancelled) return;
      setInventory(items);
      setLoadingInv(false);
    });
    return () => {
      cancelled = true;
    };
  }, [open, household]);

  const total = (Number(quantity) || 0) * (Number(unitPrice) || 0);
  const todayKey = toEcuadorDateKey(new Date());
  const { minDay, maxDay } = purchaseDateWindow(todayKey);
  const selectedItem = household
    ? null
    : (inventory.find((i) => i.id === selectedInvId) ?? null);

  function pickItem(item: InventoryItem) {
    setQuery(item.name);
    // D128: si se compra por paquete, el paquete primero.
    setUnit(item.purchase_unit || item.unit || DEFAULT_UNIT);
    setSelectedInvId(item.id);
  }

  function reset() {
    setQuery("");
    setSelectedInvId(null);
    setQuantity("1");
    setUnit(DEFAULT_UNIT);
    setUnitPrice("");
    setPurchasedAt(ecuadorInputValue());
    setNotes("");
    setHousehold(defaultScope === "hogar");
    setBranchId(defaultPurchaseBranch(branches));
  }

  function close() {
    setOpen(false);
    errors.clear();
  }

  async function save() {
    errors.clear();
    const name = query.trim();
    if (!name) return errors.show("product", t("missing_product"));
    if (!quantity || Number(quantity) <= 0)
      return errors.show("quantity", t("invalid_quantity"));
    if (!unitPrice || Number(unitPrice) < 0)
      return errors.show("unit_price", t("invalid_price"));
    // Vacía, la base pone la hora de ahora.
    if (
      purchasedAt &&
      !purchaseDayAllowed(purchasedAt.slice(0, DAY_KEY_LENGTH), todayKey)
    )
      return errors.show(
        "date",
        t("invalid_date", { from: formatDateKey(minDay, locale) })
      );

    setSaving(true);
    const { result, error } = await registerPurchase({
      itemName: name,
      inventoryItemId: household ? null : selectedInvId,
      quantity: Number(quantity),
      unit: purchaseUnitFor(selectedItem, unit),
      unitPrice: Number(unitPrice),
      purchasedAt: ecuadorLocalToUTC(purchasedAt),
      notes: notes.trim() || null,
      scope: household ? "hogar" : "restaurante",
      applyStock: !household && updateInventory,
      branchId: household ? null : branchId,
    });
    setSaving(false);
    if (error || !result?.ok) {
      const failure = result && !result.ok ? result : null;
      // La fecha o la unidad que la base no acepta: su mensaje, debajo del campo.
      const field = failure ? purchaseErrorField(failure.error) : null;
      if (failure && field) return errors.show(field, failure.message);
      toast.error(failure ? failure.message : friendlyError(error));
      return;
    }
    toast.success(household ? t("saved_household") : t("saved"));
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
        <Plus className="w-4 h-4" aria-hidden /> {t("new")}
      </button>

      <Dialog
        open={open}
        onClose={close}
        labelledBy={titleId}
        panelClassName="w-full md:max-w-2xl bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl max-h-[92svh] flex flex-col"
      >
        <div className="flex items-center justify-between p-5 md:p-6 border-b border-ojo-line">
          <div>
            <p className="text-[10px] md:text-xs tracking-[0.3em] uppercase text-ojo-gold">
              {household ? t("kicker_household") : t("kicker")}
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

        <div className="overflow-y-auto p-5 md:p-6 space-y-4">
          <label className="flex items-start gap-3 rounded-2xl border border-ojo-line p-3 text-sm text-ojo-cream/85 cursor-pointer">
            <input
              type="checkbox"
              checked={household}
              onChange={(e) => {
                setHousehold(e.target.checked);
                setSelectedInvId(null);
              }}
              className="accent-ojo-gold w-4 h-4 mt-0.5"
              data-testid="purchase-household"
            />
            <span>
              {t("household")}
              <span className="block text-xs text-ojo-cream/65 mt-0.5">
                {t("household_hint")}
              </span>
            </span>
          </label>

          {!household && (
            <PurchaseBranchField
              branches={branches}
              value={branchId}
              onChange={setBranchId}
            />
          )}

          <PurchaseInventoryPicker
            query={query}
            onQueryChange={(value) => {
              setQuery(value);
              setSelectedInvId(null);
            }}
            inventory={inventory}
            loading={loadingInv}
            selectedId={selectedInvId}
            onPick={pickItem}
            disabled={household}
            field={errors.field("product")}
            message={errors.message("product")}
          />

          <PurchaseAmountFields
            quantity={quantity}
            onQuantity={setQuantity}
            unit={unit}
            onUnit={setUnit}
            item={selectedItem}
            unitPrice={unitPrice}
            onUnitPrice={setUnitPrice}
            errors={errors}
          />

          <PurchaseDateNotesFields
            purchasedAt={purchasedAt}
            onPurchasedAt={setPurchasedAt}
            minDay={minDay}
            maxDay={maxDay}
            total={total}
            notes={notes}
            onNotes={setNotes}
            errors={errors}
          />

          {!household && (
            <label className="flex items-center gap-3 text-sm text-ojo-cream/80 cursor-pointer">
              <input
                type="checkbox"
                checked={updateInventory}
                onChange={(e) => setUpdateInventory(e.target.checked)}
                className="accent-ojo-gold w-4 h-4"
              />
              {t("apply_stock")}
            </label>
          )}
        </div>

        <div className="p-5 md:p-6 border-t border-ojo-line">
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
    </>
  );
}
