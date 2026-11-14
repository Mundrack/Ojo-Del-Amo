import type { StockLevel } from "@/lib/inventory-pure";

/**
 * Colores de cada nivel de alerta del inventario (H31b). Los niveles los
 * decide `stockLevel` en `lib/inventory-pure.ts`; aquí solo se pintan.
 * «empty» titila (`.animate-inventory-alert` en `app/globals.css`).
 */
interface LevelStyle {
  border: string;
  ring: string;
  text: string;
  badge?: string;
  pulse?: boolean;
}

export const LEVEL_STYLE: Record<StockLevel, LevelStyle> = {
  empty: {
    border: "border-ojo-danger/60 bg-ojo-danger/5",
    ring: "text-ojo-danger",
    text: "text-ojo-danger",
    badge: "border-ojo-danger/60 text-ojo-danger bg-ojo-danger/10",
    pulse: true,
  },
  critical: {
    border: "border-ojo-danger/50 bg-ojo-danger/5",
    ring: "text-ojo-danger",
    text: "text-ojo-danger",
    badge: "border-ojo-danger/50 text-ojo-danger bg-ojo-danger/10",
  },
  low: {
    border: "border-ojo-ember/60 bg-ojo-ember/10",
    ring: "text-ojo-warn",
    text: "text-ojo-warn",
    badge: "border-ojo-ember/60 text-ojo-warn bg-ojo-ember/15",
  },
  warning: {
    border: "border-ojo-warn/50 bg-ojo-warn/5",
    ring: "text-ojo-warn",
    text: "text-ojo-warn",
    badge: "border-ojo-warn/50 text-ojo-warn bg-ojo-warn/10",
  },
  ok: {
    border: "border-ojo-line hover:border-ojo-gold/30",
    ring: "gradient-text-gold",
    text: "text-ojo-cream",
  },
};
