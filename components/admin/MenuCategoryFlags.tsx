"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { saveCategoryFlags, type CategoryFlags } from "@/lib/services/menu";
import { friendlyError } from "@/lib/errors";
import type { Category } from "@/lib/types";

/**
 * Las marcas de una categoría de la carta (6.1, docs/42): «Sale en
 * Agrégale» y «Solo para reservas grandes». Se guardan al tocarlas; la regla
 * de verdad la aplica `create_order`.
 */
export default function MenuCategoryFlags({
  category,
  initial,
}: {
  category: Category;
  initial: CategoryFlags;
}) {
  const t = useTranslations("admin.menu.category_flags");
  const router = useRouter();
  const [flags, setFlags] = useState(initial);
  const [busy, setBusy] = useState(false);

  async function toggle(key: keyof CategoryFlags, value: boolean) {
    const next = { ...flags, [key]: value };
    setBusy(true);
    const { error } = await saveCategoryFlags(category, next);
    setBusy(false);
    if (error) return void toast.error(friendlyError(error));
    setFlags(next);
    toast.success(t("saved"));
    router.refresh();
  }

  return (
    <div className="mt-1 flex flex-wrap gap-x-5 gap-y-1 text-xs text-ojo-cream/70">
      {(["is_addon", "reservation_only"] as const).map((key) => (
        <label
          key={key}
          className="inline-flex items-center gap-2 cursor-pointer"
          title={t(key === "is_addon" ? "addon_hint" : "reservation_only_hint")}
        >
          <input
            type="checkbox"
            checked={flags[key]}
            disabled={busy}
            onChange={(e) => void toggle(key, e.target.checked)}
            className="accent-ojo-gold w-4 h-4 flex-none"
            data-testid={`menu-category-${key}`}
          />
          <span>{t(key === "is_addon" ? "addon" : "reservation_only")}</span>
        </label>
      ))}
    </div>
  );
}
