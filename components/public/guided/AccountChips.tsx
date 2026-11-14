"use client";

import { useTranslations } from "next-intl";
import { cn } from "@/lib/utils";

/**
 * «Pidiendo para» (6.1, parte B): en una reserva con cuentas separadas, a qué
 * cuenta va lo que se agrega. Se cambia de cuenta sin salir de la carta; la
 * fila se desliza de lado si no cabe.
 */
export default function AccountChips({
  names,
  active,
  onPick,
}: {
  names: string[];
  active: number;
  onPick: (i: number) => void;
}) {
  const t = useTranslations("guided.accounts");
  return (
    <div
      className="mb-4 flex min-w-0 items-center gap-2"
      data-testid="guided-ordering-for"
    >
      <span className="flex-none text-sm text-ojo-cream/70">{t("ordering_for")}</span>
      <div className="flex min-w-0 gap-2 overflow-x-auto pb-1 [scrollbar-width:none]">
        {names.map((name, i) => (
          <button
            key={i}
            type="button"
            onClick={() => onPick(i)}
            aria-pressed={active === i}
            className={cn(
              "min-h-11 max-w-[12rem] flex-none truncate rounded-full border px-4 text-sm transition active:scale-95",
              active === i
                ? "border-ojo-gold bg-ojo-gold text-ojo-black"
                : "border-ojo-line text-ojo-cream hover:border-ojo-gold/60"
            )}
          >
            {name.trim() || t("account_n", { n: i + 1 })}
          </button>
        ))}
      </div>
    </div>
  );
}
