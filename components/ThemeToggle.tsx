"use client";

import { useState } from "react";
import { Sun, Moon } from "lucide-react";
import { useTranslations } from "next-intl";
import { useHydrated } from "@/lib/use-hydrated";
import { cn } from "@/lib/utils";
import type { Theme } from "@/lib/theme-pure";

/** Lee el tema actual del <html> (fuente de verdad, sincronizada con
 *  el script anti-FOUC en layout.tsx). Si por lo que sea aún no está
 *  aplicado, devuelve 'light' (el default del sitio). */
function currentTheme(): Theme {
  if (typeof document === "undefined") return "light";
  const t = document.documentElement.getAttribute("data-theme");
  return t === "dark" ? "dark" : "light";
}

export default function ThemeToggle({ className }: { className?: string }) {
  const t = useTranslations("common");
  // Hidratación segura: el HTML del servidor y la hidratación pintan el
  // ícono del sol, invisible; ya en el navegador (`useHydrated`), el tema
  // real del <html>, hasta que la persona elige otro con el botón.
  const mounted = useHydrated();
  const [chosen, setChosen] = useState<Theme | null>(null);
  const theme: Theme = chosen ?? (mounted ? currentTheme() : "light");

  function toggle() {
    const next: Theme = theme === "dark" ? "light" : "dark";
    document.documentElement.setAttribute("data-theme", next);
    try {
      localStorage.setItem("theme", next);
    } catch {
      /* ignore */
    }
    setChosen(next);
  }

  const isDark = theme === "dark";
  const label = isDark ? t("theme_light") : t("theme_dark");

  return (
    <button
      type="button"
      onClick={toggle}
      aria-label={label}
      title={label}
      className={cn(
        "w-10 h-10 rounded-full border border-ojo-line grid place-items-center text-ojo-cream/80 hover:text-ojo-gold hover:border-ojo-gold transition-all active:scale-95",
        !mounted && "opacity-0",
        className
      )}
    >
      {isDark ? <Sun className="w-4 h-4" /> : <Moon className="w-4 h-4" />}
    </button>
  );
}
