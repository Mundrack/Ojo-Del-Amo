"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Loader2, Minus, Plus, Trash2 } from "lucide-react";
import { toast } from "sonner";
import Dialog from "@/components/ui/Dialog";
import { BUTTON, PRIMARY } from "@/components/admin/branches/ui";
import { FIELD } from "@/components/admin/accounting/ui";
import AdminMenuList from "@/components/admin/order/AdminMenuList";
import type { ReservationAccount } from "@/lib/admin-reservations-pure";
import { cartTotals, lineUnitPrice, type CartLine } from "@/lib/cart-store";
import { pickerCartLine } from "@/lib/order-flow-pure";
import { cartToItems } from "@/lib/order-payload-pure";
import { addOrderItems } from "@/lib/services/reservation-panel";
import { failureMessage } from "@/lib/services/settings";
import type { MenuItem } from "@/lib/types";
import { formatMoney } from "@/lib/utils";

/** Tope de unidades por línea (el de la base). */
const MAX_QTY = 99;

let lineSeq = 0;

/**
 * «Agregar platos» a una cuenta de la reserva (6.1, parte B-3): la carta del
 * panel y las líneas a agregar. La base las suma al pedido de la cuenta con
 * los precios de la carta y el stock de siempre (`add_order_items`, que pasa
 * por `create_order`); si ya se había servido, vuelve a la cocina. Lo pedido
 * aquí no tiene anticipo: se cobra en la cuenta.
 */
export default function AddItemsDialog({
  account,
  menu,
  onClose,
}: {
  account: Pick<ReservationAccount, "id" | "name">;
  menu: MenuItem[];
  onClose: () => void;
}) {
  const t = useTranslations("admin.orders.reservations");
  const locale = useLocale();
  const router = useRouter();
  const titleId = useId();
  const [lines, setLines] = useState<CartLine[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const count = lines.reduce((s, l) => s + l.quantity, 0);

  function add(item: MenuItem) {
    lineSeq += 1;
    const variant = item.variants?.[0] ?? null;
    setLines((l) => [
      ...l,
      { ...pickerCartLine(item, variant, false, 1, ""), id: `r${lineSeq}` },
    ]);
  }
  /** Cambia la opción del plato (tamaño, papas…): el precio sale de la carta. */
  function setVariant(line: CartLine, key: string) {
    const item = menu.find((m) => m.id === line.menu_item_id);
    const variant = item?.variants?.find((v) => v.key === key);
    if (!item || !variant) return;
    const next = pickerCartLine(item, variant, false, line.quantity, "");
    setLines((l) => l.map((x) => (x.id === line.id ? { ...next, id: line.id } : x)));
  }
  function setQty(id: string, quantity: number) {
    setLines((l) =>
      quantity <= 0
        ? l.filter((x) => x.id !== id)
        : l.map((x) =>
            x.id === id ? { ...x, quantity: Math.min(MAX_QTY, quantity) } : x
          )
    );
  }

  async function submit() {
    if (lines.length === 0) return setError(t("add.empty"));
    setError(null);
    setBusy(true);
    const response = await addOrderItems(account.id, cartToItems(lines), false);
    setBusy(false);
    const failure = failureMessage(response);
    if (failure) return setError(failure);
    toast.success(t("add.done", { name: account.name }));
    router.refresh();
    onClose();
  }

  const round =
    "grid h-11 w-11 place-items-center rounded-xl border border-ojo-line text-ojo-cream active:scale-95";
  return (
    <Dialog
      open
      onClose={onClose}
      labelledBy={titleId}
      panelClassName="w-full md:max-w-3xl bg-ojo-charcoal border-t md:border border-ojo-line rounded-t-3xl md:rounded-3xl flex flex-col overflow-hidden max-h-[92vh]"
    >
      <div className="flex-none border-b border-ojo-line p-5 md:p-6">
        <h2
          id={titleId}
          className="font-display text-xl text-ojo-cream [overflow-wrap:anywhere]"
        >
          {t("add.title", { name: account.name })}
        </h2>
        <p className="mt-1 text-sm text-ojo-cream/70">{t("add.summary")}</p>
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain md:grid md:grid-cols-[1fr_300px]">
        <div className="border-b border-ojo-line p-5 md:border-b-0 md:border-r">
          <AdminMenuList items={menu} onAdd={add} />
        </div>
        <div className="p-5" data-testid="reservation-add-lines">
          {lines.length === 0 ? (
            <p className="py-6 text-center text-sm text-ojo-cream/65">{t("add.empty")}</p>
          ) : (
            <ul className="space-y-2">
              {lines.map((l) => (
                <li key={l.id} className="rounded-xl border border-ojo-line p-3">
                  <div className="flex justify-between gap-2">
                    <p className="min-w-0 text-sm text-ojo-cream [overflow-wrap:anywhere]">
                      {l.name}
                      {l.variant_label ? ` · ${l.variant_label}` : ""}
                    </p>
                    <p className="flex-none text-sm tabular-nums text-ojo-cream/80">
                      {formatMoney(lineUnitPrice(l) * l.quantity, locale)}
                    </p>
                  </div>
                  <VariantSelect
                    line={l}
                    menu={menu}
                    onChange={(key) => setVariant(l, key)}
                  />
                  <div className="mt-2 flex items-center gap-2">
                    <button
                      type="button"
                      onClick={() => setQty(l.id, l.quantity - 1)}
                      aria-label={t("add.fewer", { name: l.name })}
                      className={round}
                    >
                      {l.quantity === 1 ? (
                        <Trash2 className="h-4 w-4" aria-hidden />
                      ) : (
                        <Minus className="h-4 w-4" aria-hidden />
                      )}
                    </button>
                    <span className="w-7 text-center tabular-nums text-ojo-cream">
                      {l.quantity}
                    </span>
                    <button
                      type="button"
                      onClick={() => setQty(l.id, l.quantity + 1)}
                      aria-label={t("add.more", { name: l.name })}
                      className={round}
                    >
                      <Plus className="h-4 w-4" aria-hidden />
                    </button>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>
      <div className="flex-none space-y-3 border-t border-ojo-line p-5">
        {error && (
          <p
            role="alert"
            className="text-sm text-ojo-danger"
            data-testid="reservation-add-error"
          >
            {error}
          </p>
        )}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p className="font-display text-lg tabular-nums text-ojo-cream">
            {formatMoney(cartTotals(lines).total, locale)}
          </p>
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={onClose} className={BUTTON}>
              {t("add.close")}
            </button>
            <button
              type="button"
              onClick={() => void submit()}
              disabled={busy || count === 0}
              className={PRIMARY}
              data-testid="reservation-add-submit"
            >
              {busy && <Loader2 className="h-4 w-4 animate-spin" aria-hidden />}
              {t("add.submit", { count })}
            </button>
          </div>
        </div>
      </div>
    </Dialog>
  );
}

/** La opción del plato, si tiene más de una (sin ella, la primera de la carta). */
function VariantSelect({
  line,
  menu,
  onChange,
}: {
  line: CartLine;
  menu: MenuItem[];
  onChange: (key: string) => void;
}) {
  const t = useTranslations("admin.orders.reservations");
  const variants = menu.find((m) => m.id === line.menu_item_id)?.variants ?? [];
  if (variants.length < 2) return null;
  const current = variants.find((v) => v.label === line.variant_label)?.key ?? "";
  return (
    <select
      value={current}
      onChange={(e) => onChange(e.target.value)}
      aria-label={t("add.variant", { name: line.name })}
      className={`${FIELD} mt-2`}
    >
      {variants.map((v) => (
        <option key={v.key} value={v.key}>
          {v.label}
        </option>
      ))}
    </select>
  );
}
