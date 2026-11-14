import Link from "next/link";
import MenuItemForm from "@/components/admin/MenuItemForm";
import MenuItemRow from "@/components/admin/MenuItemRow";
import MenuCategoryFlags from "@/components/admin/MenuCategoryFlags";
import { CATEGORY_LABELS, CATEGORY_ORDER } from "@/lib/menu-catalog";
import { loadAdminMenu } from "@/lib/menu-loader";
import type { Category, MenuItem } from "@/lib/types";
import { UtensilsCrossed } from "lucide-react";
import { getTranslations } from "next-intl/server";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";

export const dynamic = "force-dynamic";

export default async function MenuAdminPage() {
  // Con los alérgenos embebidos: el editor los muestra y los conserva al guardar.
  const [{ items: all, degraded }, t, tAdmin, tc] = await Promise.all([
    loadAdminMenu(),
    getTranslations("admin.menu"),
    getTranslations("admin"),
    getTranslations("categories"),
  ]);
  // B7.6: el nombre de la categoría es el de la carta revisada; si no está, el de siempre.
  const categoryName = (c: Category) => (tc.has(c) ? tc(c) : CATEGORY_LABELS[c]);
  // R6b: los archivados no cuentan ni se agrupan; se restauran desde abajo.
  const items = all.filter((i) => !i.archived_at);
  const archived = all.filter((i) => !!i.archived_at);
  const activeCount = items.filter((i) => i.is_active).length;
  const hiddenCount = items.length - activeCount;

  // Agrupar por categoría respetando el orden canónico
  const groupedMap = new Map<Category, MenuItem[]>();
  for (const c of CATEGORY_ORDER) groupedMap.set(c, []);
  for (const it of items) {
    if (!groupedMap.has(it.category)) groupedMap.set(it.category, []);
    groupedMap.get(it.category)!.push(it);
  }
  const grouped: [Category, MenuItem[]][] = [];
  for (const [k, v] of groupedMap.entries()) {
    if (v.length > 0) grouped.push([k, v]);
  }

  return (
    <div>
      <div className="flex items-start justify-between gap-4 flex-wrap">
        <div>
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {tAdmin("kicker_module")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("page.title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("page.subtitle")}</p>
        </div>
        <MenuItemForm mode="create" />
      </div>
      {degraded && <LoadErrorAlert />}

      <div className="mt-8 grid gap-4 sm:grid-cols-3">
        <SmallStat label={t("page.total")} value={String(items.length)} />
        <SmallStat label={t("page.visible")} value={String(activeCount)} />
        <SmallStat label={t("page.hidden")} value={String(hiddenCount)} />
      </div>

      {items.length === 0 && !degraded && (
        <div className="mt-10 card-elevated rounded-3xl p-12 text-center">
          <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
            <UtensilsCrossed className="w-6 h-6" />
          </div>
          <p className="mt-4 text-ojo-cream/70">{t("page.empty")}</p>
        </div>
      )}

      <div className="mt-8 space-y-8">
        {grouped.map(([cat, arr]) => (
          <section key={cat}>
            <div className="mb-3">
              <div className="flex items-baseline justify-between gap-3">
                <h2 className="font-display text-2xl text-ojo-cream">
                  {categoryName(cat)}
                </h2>
                <span className="text-[10px] tracking-widest uppercase text-ojo-muted">
                  {t("page.count", { count: arr.length })}
                </span>
              </div>
              {/* 6.1: las marcas llegan con cada plato desde menu_categories */}
              <MenuCategoryFlags
                category={cat}
                initial={{
                  is_addon: arr[0].is_addon === true,
                  reservation_only: arr[0].reservation_only === true,
                }}
              />
            </div>
            <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
              {arr.map((it) => (
                <MenuItemRow key={it.id} item={it} />
              ))}
            </div>
          </section>
        ))}
      </div>

      {archived.length > 0 && (
        <details
          className="mt-10 card-elevated rounded-3xl p-5"
          data-testid="menu-archived"
        >
          <summary className="cursor-pointer font-display text-xl text-ojo-cream">
            {t("archived_title", { count: archived.length })}
          </summary>
          <p className="mt-2 text-xs text-ojo-cream/70">{t("archived_hint")}</p>
          <div className="mt-3 grid grid-cols-1 gap-2 md:grid-cols-2">
            {archived.map((it) => (
              <MenuItemRow key={it.id} item={it} />
            ))}
          </div>
        </details>
      )}

      <div className="mt-16 card-elevated rounded-3xl p-6 text-sm text-ojo-cream/70">
        <p>
          {t.rich("page.tip", {
            b: (chunks) => <b className="text-ojo-cream">{chunks}</b>,
            link: (chunks) => (
              <Link href="/admin/inventario" className="text-ojo-gold hover:underline">
                {chunks}
              </Link>
            ),
          })}
        </p>
      </div>
    </div>
  );
}

function SmallStat({ label, value }: { label: string; value: string }) {
  return (
    <div className="card-elevated rounded-2xl p-5">
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className="mt-2 font-display text-2xl gradient-text-gold">{value}</p>
    </div>
  );
}
