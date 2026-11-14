import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { CALENDAR_PATH, HEATMAP_PATH } from "@/lib/finance-heatmap-pure";
import { cn } from "@/lib/utils";

const VIEWS = [
  { key: "hours", href: HEATMAP_PATH },
  { key: "calendar", href: CALENDAR_PATH },
] as const;

/**
 * Las dos vistas de Cuándo vendo (D49): el mapa día × hora y el calendario
 * del mes. Enlaces; la activa lleva `aria-current`.
 */
export default async function HeatmapViews({
  active,
}: {
  active: (typeof VIEWS)[number]["key"];
}) {
  const t = await getTranslations("admin.finance.heatmap.views");
  return (
    <nav
      aria-label={t("label")}
      className="flex flex-wrap gap-2"
      data-testid="heatmap-views"
    >
      {VIEWS.map((view) => {
        const current = view.key === active;
        return (
          <Link
            key={view.key}
            href={view.href}
            aria-current={current ? "page" : undefined}
            className={cn(
              "rounded-full border px-3 py-1 text-xs",
              current
                ? "border-ojo-gold text-ojo-gold"
                : "border-ojo-line text-ojo-cream/80"
            )}
          >
            {t(view.key)}
          </Link>
        );
      })}
    </nav>
  );
}
