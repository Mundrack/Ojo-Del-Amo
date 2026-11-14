"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { useTranslations } from "next-intl";
import { ChevronDown } from "lucide-react";
import { cn } from "@/lib/utils";
import { moreMenuPlacement, type MoreMenuPlacement } from "./more-menu-placement";

/** Una acción del menú «Más» de la tarjeta del pedido. */
export interface MoreAction {
  key: string;
  label: string;
  onSelect: () => void;
  /** Rojo: cancelar o revertir (el cuadro pide motivo y autorización). */
  danger?: boolean;
}

/**
 * El botón «Más» de la tarjeta del pedido (P4c; propuesta C de
 * docs/dueno/negocio/flujo-del-pedido-y-botones.md): lo poco común
 * (cancelar, revertir el cobro, deshacer una cancelación) queda a un toque más
 * del paso principal, así en la tableta de la cocina un toque equivocado no
 * abre lo que mueve dinero. Accesible como el botón de idioma: `aria-haspopup`,
 * opciones `menuitem`, flechas, Inicio/Fin, Esc y clic fuera.
 *
 * F-487 (5-nov): la tarjeta ya no recorta el menú (antes `overflow-hidden`
 * tapaba «Cancelar pedido» al sumar platos) y el menú abre hacia arriba si
 * abajo no cabe (`moreMenuPlacement`, medido antes de pintarse).
 */
export default function OrderMoreMenu({ actions }: { actions: MoreAction[] }) {
  const t = useTranslations("admin.orders.more");
  const [open, setOpen] = useState(false);
  const rootRef = useRef<HTMLDivElement>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const itemsRef = useRef<(HTMLButtonElement | null)[]>([]);
  const menuRef = useRef<HTMLDivElement>(null);
  const menuId = useId();
  const [placement, setPlacement] = useState<MoreMenuPlacement>({
    side: "down",
    align: "start",
    maxHeight: null,
  });

  // Antes de pintarse: el espacio sobre y bajo el botón contra el alto del menú.
  useLayoutEffect(() => {
    if (!open) return;
    const place = () => {
      const button = buttonRef.current?.getBoundingClientRect();
      const menu = menuRef.current;
      if (!button || !menu) return;
      setPlacement(
        moreMenuPlacement({
          spaceAbove: button.top,
          spaceBelow: window.innerHeight - button.bottom,
          spaceRight: document.documentElement.clientWidth - button.left,
          menuHeight: menu.scrollHeight,
          menuWidth: menu.offsetWidth,
        })
      );
    };
    place();
    window.addEventListener("resize", place);
    return () => window.removeEventListener("resize", place);
  }, [open]);

  useEffect(() => {
    if (!open) return;
    itemsRef.current[0]?.focus();
    const onPointerDown = (e: PointerEvent) => {
      if (!rootRef.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", onPointerDown);
    return () => document.removeEventListener("pointerdown", onPointerDown);
  }, [open]);

  if (actions.length === 0) return null;

  function onMenuKeyDown(e: React.KeyboardEvent<HTMLDivElement>) {
    const items = itemsRef.current.filter((el): el is HTMLButtonElement => el !== null);
    const index = items.indexOf(document.activeElement as HTMLButtonElement);
    const focusAt = (i: number) => items[(i + items.length) % items.length]?.focus();
    switch (e.key) {
      case "Escape":
        e.preventDefault();
        setOpen(false);
        buttonRef.current?.focus();
        break;
      case "ArrowDown":
        e.preventDefault();
        focusAt(index + 1);
        break;
      case "ArrowUp":
        e.preventDefault();
        focusAt(index - 1);
        break;
      case "Home":
        e.preventDefault();
        focusAt(0);
        break;
      case "End":
        e.preventDefault();
        focusAt(items.length - 1);
        break;
      case "Tab":
        setOpen(false);
        break;
    }
  }

  return (
    <div ref={rootRef} className="relative" data-testid="order-more">
      <button
        ref={buttonRef}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        onClick={() => setOpen((o) => !o)}
        className="inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/80 hover:text-ojo-gold px-4 py-2 text-sm transition-all"
      >
        {t("open")}
        <ChevronDown className="w-4 h-4" aria-hidden />
      </button>
      {open && (
        <div
          ref={menuRef}
          id={menuId}
          role="menu"
          aria-label={t("label")}
          data-side={placement.side}
          data-align={placement.align}
          onKeyDown={onMenuKeyDown}
          style={placement.maxHeight ? { maxHeight: placement.maxHeight } : undefined}
          className={cn(
            "absolute z-[60] min-w-52 overflow-y-auto rounded-2xl border border-ojo-line bg-ojo-charcoal p-1.5 shadow-xl",
            placement.side === "up" ? "bottom-full mb-2" : "top-full mt-2",
            placement.align === "end" ? "right-0" : "left-0"
          )}
        >
          {actions.map((a, i) => (
            <button
              key={a.key}
              ref={(el) => {
                itemsRef.current[i] = el;
              }}
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                a.onSelect();
              }}
              className={`w-full rounded-xl px-3 py-2 text-left text-sm hover:bg-ojo-graphite focus:bg-ojo-graphite focus:outline-none ${
                a.danger ? "text-ojo-ember" : "text-ojo-cream"
              }`}
            >
              {a.label}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
