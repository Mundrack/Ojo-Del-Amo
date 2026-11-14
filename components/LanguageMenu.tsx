"use client";

import { useEffect, useId, useRef, useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import { useLocale } from "next-intl";
import { Check, Globe } from "lucide-react";
import { LOCALES, LOCALE_NAMES, LOCALE_TAGS, type Locale } from "@/i18n/config";
import { setLocale } from "@/app/actions/locale";
import { cn } from "@/lib/utils";

/**
 * Botón de idioma (H03, docs/20): una bolita con el globo, sin texto; al
 * tocarla se abre la lista con el nombre nativo de cada idioma, así cualquiera
 * lo reconoce aunque no entienda el idioma actual. La lista sale de `LOCALES`,
 * de modo que crece sola cuando se agrega un idioma; el panel pasa
 * `PANEL_LOCALES`, sus idiomas completos (F-23 de docs/41).
 *
 * Accesible: nombre fijo «Idioma / Language», `aria-haspopup="menu"`,
 * opciones `menuitemradio`, flechas, Inicio/Fin, Esc y clic fuera.
 * Guarda la cookie y refresca sin perder el carrito ni el paso del checkout.
 */
const LANGUAGE_LABEL = "Idioma / Language";

export default function LanguageMenu({
  className,
  align = "right",
  direction = "down",
  locales = LOCALES,
}: {
  className?: string;
  /** Los idiomas que se ofrecen (todos, salvo en el panel). */
  locales?: readonly Locale[];
  /** Lado hacia el que se abre la lista respecto de la bolita. */
  align?: "left" | "right";
  /** `up` para el pie de página, donde no hay espacio hacia abajo. */
  direction?: "up" | "down";
}) {
  const locale = useLocale();
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [pending, startTransition] = useTransition();
  const rootRef = useRef<HTMLDivElement>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const itemsRef = useRef<(HTMLButtonElement | null)[]>([]);
  const menuId = useId();

  useEffect(() => {
    if (!open) return;
    const current = Math.max(0, locales.indexOf(locale as Locale));
    itemsRef.current[current]?.focus();
    const onPointerDown = (e: PointerEvent) => {
      if (!rootRef.current?.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", onPointerDown);
    return () => document.removeEventListener("pointerdown", onPointerDown);
  }, [open, locale, locales]);

  function choose(next: Locale) {
    setOpen(false);
    buttonRef.current?.focus();
    if (next === locale) return;
    startTransition(async () => {
      await setLocale(next);
      router.refresh();
    });
  }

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
    <div ref={rootRef} className={cn("relative", className)} data-testid="language-menu">
      <button
        ref={buttonRef}
        type="button"
        aria-label={LANGUAGE_LABEL}
        title={LANGUAGE_LABEL}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        disabled={pending}
        onClick={() => setOpen((o) => !o)}
        className="w-10 h-10 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/80 hover:text-ojo-gold hover:border-ojo-gold transition-all active:scale-95 disabled:opacity-60"
      >
        <Globe className="w-4 h-4" aria-hidden />
      </button>
      {open && (
        <div
          id={menuId}
          role="menu"
          aria-label={LANGUAGE_LABEL}
          onKeyDown={onMenuKeyDown}
          className={cn(
            "absolute z-[70] min-w-40 rounded-2xl border border-ojo-line bg-ojo-charcoal p-1.5 shadow-xl",
            align === "right" ? "right-0" : "left-0",
            direction === "down" ? "top-full mt-2" : "bottom-full mb-2"
          )}
        >
          {locales.map((l, i) => (
            <button
              key={l}
              ref={(el) => {
                itemsRef.current[i] = el;
              }}
              type="button"
              role="menuitemradio"
              aria-checked={l === locale}
              lang={LOCALE_TAGS[l]}
              onClick={() => choose(l)}
              className="w-full flex items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm text-ojo-cream hover:bg-ojo-graphite focus:bg-ojo-graphite focus:outline-none"
            >
              {LOCALE_NAMES[l]}
              {l === locale && <Check className="w-4 h-4 text-ojo-gold" aria-hidden />}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
