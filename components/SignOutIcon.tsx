"use client";

import { LogOut } from "lucide-react";
import { cn } from "@/lib/utils";

/**
 * «Salir» como botón redondo, del mismo tamaño y estilo que el tema y el
 * idioma, para que esté siempre a la vista junto a ellos (fase 2, pedido del
 * dueño: el administrador no encontraba cómo cerrar sesión). Quien lo usa
 * decide qué pasa después de salir.
 */
export default function SignOutIcon({
  label,
  onClick,
  className,
}: {
  label: string;
  onClick: () => void;
  className?: string;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      title={label}
      className={cn(
        "w-10 h-10 shrink-0 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/80 hover:text-ojo-ember hover:border-ojo-ember transition-all active:scale-95",
        className
      )}
    >
      <LogOut className="w-4 h-4" aria-hidden />
    </button>
  );
}
