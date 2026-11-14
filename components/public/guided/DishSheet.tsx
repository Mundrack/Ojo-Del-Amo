"use client";

import { useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useLocale, useTranslations } from "next-intl";
import { X } from "lucide-react";
import { toast } from "sonner";
import { addonsPrice, addToCart, type CartAddon, type CartLine } from "@/lib/cart-store";
import {
  effectiveAllergens,
  sortedModifiers,
  type CartModifier,
} from "@/lib/customization-pure";
import { burgerLayers, hasLayers } from "@/lib/guided-menu-pure";
import { useMoney } from "@/lib/i18n/use-format";
import { hiddenFromQuery } from "@/lib/breakpoints-pure";
import { useMediaQuery } from "@/lib/use-open-while-shown";
import { pickerCartLine, pickerUnitPrice } from "@/lib/order-flow-pure";
import { useModuleEnabled } from "@/lib/order-flow/use-module-enabled";
import { useAdultConfirmation } from "@/lib/order-flow/use-picker";
import { useModalFocus } from "@/lib/use-modal-focus";
import { useScrollLock } from "@/lib/use-scroll-lock";
import { sortedWeekdays } from "@/lib/menu-days-pure";
import { formatWeekdayList } from "@/lib/utils";
import type { Allergen, MenuItem, MenuVariant } from "@/lib/types";
import DishAddons from "./DishAddons";
import DishAllergies from "./DishAllergies";
import DishFooter from "./DishFooter";
import DishIngredients from "./DishIngredients";
import DishOptions from "./DishOptions";
import DishVisual from "./DishVisual";

/** Tope de la base para la nota de una línea y de unidades por línea. */
const MAX_NOTE = 300;
const MAX_QTY = 99;

/**
 * La pantalla del plato (6.2, docs/42): en el teléfono, el plato arriba y los
 * controles debajo; en PC y tableta, el plato a la izquierda y los controles a
 * la derecha. Tamaño, ingredientes por niveles, «Agrégale», las alergias de
 * este plato, una nota, la cantidad y «Agregar al pedido» con el precio que
 * cambia al momento (orientativo: `create_order` lo recalcula). Va en un
 * portal sobre el <body>: dentro de <main> (que hace su propia capa, z-2)
 * quedaba debajo de la barra de arriba y del aviso de bienvenida, que tapaba
 * «Agregar al pedido» en tableta y PC. Solo se abre en el navegador.
 */
export default function DishSheet({
  item,
  addonOptions,
  consent,
  onConsent,
  onClose,
  account = 0,
  onAdd = addToCart,
  savedAllergens = [],
  unitsLeft,
  soldOut = false,
  notOnDay,
  retentionDays,
}: {
  item: MenuItem;
  addonOptions: MenuItem[];
  consent: boolean;
  onConsent: (v: boolean) => void;
  onClose: () => void;
  /** 6.1 B: la cuenta de la reserva a la que va («Pidiendo para»). */
  account?: number;
  /**
   * 6.5 (B6.3): las alergias guardadas en la cuenta de quien pide, que el
   * plato abre ya marcadas. Solo la web las pasa: en «Nueva orden» del panel
   * no van las de quien atiende.
   */
  savedAllergens?: Allergen[];
  /**
   * 6.1 C: a dónde va el plato. En la web, al carrito del teléfono; en
   * «Nueva orden» del panel, a las líneas de esa orden (nunca al carrito del
   * cliente). false si ya no cabe.
   */
  onAdd?: (line: Omit<CartLine, "id" | "quantity"> & { quantity?: number }) => boolean;
  /**
   * 28-oct (platos agotados al elegir): cuántas unidades más alcanzan de una
   * opción, ya restado lo que va en la orden; null = sin tope. Lo pasan
   * «Nueva orden» del panel (con las porciones) y, desde F-244, la web (0 en
   * todo si el plato está agotado), fuera de una reserva; `create_order` decide.
   */
  unitsLeft?: (variantKey: string | null, combo: boolean) => number | null;
  /** F-244: el plato entero está agotado (la web lo abre por un enlace): «Agotado» junto al nombre. */
  soldOut?: boolean;
  /** D126: el plato no se vende hoy (o el día de la reserva): no se agrega. */
  notOnDay?: "today" | "that_day";
  /** F-338: los días que dice el permiso de salud (`contact_retention_days`). */
  retentionDays: number;
}) {
  const t = useTranslations("guided.dish");
  const tp = useTranslations("picker");
  const money = useMoney();
  const locale = useLocale();
  const wide = useMediaQuery(hiddenFromQuery("md"));
  // La primera opción que no está agotada (sin `unitsLeft`, la primera).
  const [variant, setVariant] = useState<MenuVariant | null>(
    item.variants?.find((v) => unitsLeft?.(v.key, false) !== 0) ??
      item.variants?.[0] ??
      null
  );
  const [combo, setCombo] = useState(false);
  const [qty, setQty] = useState(1);
  const [notes, setNotes] = useState("");
  const [modifiers, setModifiers] = useState<CartModifier[]>([]);
  const [addons, setAddons] = useState<CartAddon[]>([]);
  const [marked, setMarked] = useState<Allergen[]>(savedAllergens);
  const [allergyOpen, setAllergyOpen] = useState(savedAllergens.length > 0);
  const adult = useAdultConfirmation();
  const customizable = useModuleEnabled("module_personalizacion");
  useScrollLock(true);
  // B6.8: el foco entra a la hoja, Tab no sale de ella, Esc la cierra y el
  // foco vuelve al plato que la abrió (como `Dialog`).
  const sheetRef = useRef<HTMLDivElement>(null);
  useModalFocus(sheetRef, true, onClose);

  const components = customizable ? (item.components ?? []) : [];
  const layers = hasLayers(components)
    ? burgerLayers(
        components,
        modifiers,
        variant,
        addons.map((a) => ({ name: a.name, label: a.name }))
      )
    : [];
  const unit = pickerUnitPrice(item, variant, combo, modifiers) + addonsPrice(addons);
  const contains =
    components.length > 0
      ? effectiveAllergens({ allergens: item.allergens, components }, modifiers)
      : (item.allergens ?? []);
  const options = addonOptions.filter((o) => o.id !== item.id);
  const left = unitsLeft?.(variant?.key ?? null, combo) ?? null;
  // D126: fuera de su día no se agrega (create_order lo rechaza al público).
  const dayNote = notOnDay
    ? `${t(notOnDay === "today" ? "not_today" : "not_that_day")} · ${t("only_days", { days: formatWeekdayList(sortedWeekdays(item), locale) })}`
    : undefined;

  function toggleAddon(option: MenuItem) {
    setAddons((list) =>
      list.some((a) => a.menu_item_id === option.id)
        ? list.filter((a) => a.menu_item_id !== option.id)
        : [
            ...list,
            {
              menu_item_id: option.id,
              name: option.name,
              unit_price: option.price ?? 0,
              quantity: 1,
            },
          ]
    );
  }

  function toggleAllergen(a: Allergen) {
    setMarked((list) => (list.includes(a) ? list.filter((x) => x !== a) : [...list, a]));
  }

  function add() {
    if (dayNote || (left !== null && qty > left)) return;
    if (item.is_alcohol && !adult.confirmed)
      return void toast.error(tp("adult_required_toast"));
    if (marked.length > 0 && !consent)
      return void toast.error(t("allergy_consent_needed"));
    const base = pickerCartLine(
      item,
      variant,
      combo,
      qty,
      notes,
      sortedModifiers(modifiers, components)
    );
    if (!onAdd({ ...base, addons, allergens: marked, account }))
      return void toast.error(tp("cart_full"));
    toast.success(tp("added", { name: item.name }));
    onClose();
  }

  return createPortal(
    <div
      className="fixed inset-0 z-[90] flex items-end justify-center bg-black/70 backdrop-blur-sm md:items-center"
      onClick={onClose}
    >
      <div
        ref={sheetRef}
        role="dialog"
        aria-modal="true"
        aria-label={item.name}
        onClick={(e) => e.stopPropagation()}
        data-testid="guided-dish"
        className="relative flex h-[var(--ojo-dialog-max-h)] w-full flex-col overflow-hidden rounded-t-3xl border-t border-ojo-line bg-ojo-black md:h-[86vh] md:w-[92vw] md:max-w-5xl md:rounded-3xl md:border"
      >
        <button
          type="button"
          onClick={onClose}
          aria-label={t("close")}
          className="absolute right-3 top-3 z-10 grid h-11 w-11 place-items-center rounded-full border border-ojo-line bg-ojo-black/80 text-ojo-cream md:left-3 md:right-auto"
        >
          <X className="h-5 w-5" aria-hidden />
        </button>

        {/* En el teléfono todo se desplaza junto (el plato no se come la pantalla);
            desde md, el plato queda fijo a la izquierda y los controles se desplazan. */}
        <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain md:flex md:overflow-hidden">
          <div className="p-3 md:flex md:w-1/2 md:items-center md:p-6">
            <div className="w-full">
              <DishVisual
                item={item}
                layers={layers}
                components={components}
                modifiers={modifiers}
                wide={wide}
                variantKey={variant?.key ?? null}
                addonNames={addons.map((a) => a.name)}
              />
            </div>
          </div>

          <div className="px-5 pb-6 pt-2 md:min-h-0 md:w-1/2 md:overflow-y-auto md:overscroll-contain md:border-l md:border-ojo-line md:px-7 md:pt-8">
            <h2 className="pr-12 font-display text-2xl leading-tight text-ojo-cream [overflow-wrap:anywhere] md:text-3xl">
              {item.name}
            </h2>
            {(soldOut || dayNote) && (
              <p
                className="mt-2 inline-block rounded-full border border-ojo-ember/60 px-2.5 py-1 text-xs font-semibold uppercase tracking-[0.12em] text-ojo-ember"
                data-testid={
                  dayNote ? "guided-dish-sheet-not-today" : "guided-dish-sheet-sold-out"
                }
              >
                {dayNote ?? t("sold_out")}
              </p>
            )}
            {item.description && (
              <p className="mt-2 text-base text-ojo-cream/75 [overflow-wrap:anywhere]">
                {item.description}
              </p>
            )}
            <DishOptions
              item={item}
              contains={contains}
              variant={variant}
              onVariant={setVariant}
              combo={combo}
              onCombo={setCombo}
              variantSoldOut={unitsLeft && ((key) => unitsLeft(key, false) === 0)}
              adultConfirmed={adult.confirmed}
              onAdult={adult.confirm}
            />
            <DishIngredients
              components={components}
              modifiers={modifiers}
              onChange={setModifiers}
              marked={marked}
            />
            <DishAddons options={options} chosen={addons} onToggle={toggleAddon} />
            <DishAllergies
              open={allergyOpen}
              onOpen={setAllergyOpen}
              marked={marked}
              onToggle={toggleAllergen}
              consent={consent}
              onConsent={onConsent}
              fromAccount={savedAllergens.length > 0}
              retentionDays={retentionDays}
            />
            <label className="mt-6 block">
              <span className="text-xs font-semibold uppercase tracking-[0.18em] text-ojo-muted">
                {t("notes")}
              </span>
              <textarea
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                maxLength={MAX_NOTE}
                rows={2}
                placeholder={t("notes_placeholder")}
                className="mt-2 w-full rounded-2xl border border-ojo-line bg-transparent p-3 text-base text-ojo-cream placeholder:text-ojo-muted focus:border-ojo-gold focus:outline-none"
              />
            </label>
          </div>
        </div>

        <DishFooter
          qty={qty}
          setQty={setQty}
          maxQty={MAX_QTY}
          left={left}
          price={money(unit * qty)}
          onAdd={add}
          unavailable={dayNote}
        />
      </div>
    </div>,
    document.body
  );
}
