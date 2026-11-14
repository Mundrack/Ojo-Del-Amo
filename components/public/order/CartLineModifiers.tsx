"use client";

import { useTranslations } from "next-intl";
import type { CartModifier } from "@/lib/customization-pure";

/** Los cambios de ingredientes de una línea del carrito: «sin Lechuga · + Huevo» (H28). */
export default function CartLineModifiers({ modifiers }: { modifiers: CartModifier[] }) {
  const t = useTranslations("order.cart");
  if (modifiers.length === 0) return null;
  return (
    <p className="text-xs text-ojo-gold/80" data-testid="cart-modifiers">
      {modifiers
        .map((m) =>
          m.action === "remove"
            ? t("without", { name: m.name })
            : m.action === "extra"
              ? t("extra_of", { name: m.name })
              : t("plus", { name: m.name })
        )
        .join(" · ")}
    </p>
  );
}
