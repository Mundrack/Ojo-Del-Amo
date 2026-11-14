"use client";

import { Loader2 } from "lucide-react";
import { cn } from "@/lib/utils";

/**
 * El botón de seguir (6.1), siempre a la vista: va pegado al borde de abajo
 * mientras se desplaza la página y se detiene sobre el aviso de bienvenida
 * (`--ojo-notice-space`) y sobre la barra de inicio del iPhone. Al final de la
 * página ocupa su propio lugar: nunca tapa el último campo.
 */
export default function GuidedFooter({
  label,
  amount,
  disabled = false,
  busy = false,
  onClick,
  wide = false,
}: {
  label: string;
  amount?: string;
  disabled?: boolean;
  busy?: boolean;
  onClick: () => void;
  wide?: boolean;
}) {
  return (
    <div className="sticky bottom-[var(--ojo-notice-space)] z-30 mt-8 border-t border-ojo-line bg-ojo-black/95 pt-3 pb-[max(var(--ojo-safe-bottom),0.75rem)] backdrop-blur">
      <div
        className={cn("mx-auto w-full px-4 md:px-8", wide ? "max-w-7xl" : "max-w-3xl")}
      >
        <button
          type="button"
          onClick={onClick}
          disabled={disabled || busy}
          aria-busy={busy}
          data-testid="guided-next"
          className="flex min-h-14 w-full items-center justify-between gap-3 rounded-2xl bg-ojo-gold px-5 text-left text-base font-semibold text-ojo-black transition hover:bg-ojo-gold-soft active:scale-[0.99] disabled:opacity-50 sm:text-lg"
        >
          <span className="flex min-w-0 items-center gap-2">
            {busy && <Loader2 className="h-5 w-5 flex-none animate-spin" aria-hidden />}
            <span className="min-w-0 [overflow-wrap:anywhere]">{label}</span>
          </span>
          {amount && <span className="flex-none tabular-nums">{amount}</span>}
        </button>
      </div>
    </div>
  );
}
