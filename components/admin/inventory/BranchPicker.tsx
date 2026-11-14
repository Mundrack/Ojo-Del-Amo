import Link from "next/link";
import { getTranslations } from "next-intl/server";
import {
  stockBranches,
  type InventoryBranch,
  type InventoryBranches,
} from "@/lib/inventory-branches-pure";
import { cn } from "@/lib/utils";

/**
 * D117: qué sucursal muestra Inventario. Aparece cuando la pantalla muestra
 * una (`pickInventoryBranch`: dos o más a la vista, o quien no ve todo el
 * negocio; el dueño con una sola ve la pantalla de siempre): cada sucursal es
 * un enlace con `?sucursal=<id>`, y la cantidad, los ajustes y los traslados
 * de la pantalla son de la elegida.
 */
export default async function BranchPicker({
  list,
  current,
}: {
  list: InventoryBranches | null;
  current: InventoryBranch | null;
}) {
  const open = stockBranches(list);
  if (!current) return null;
  const t = await getTranslations("admin.inventory.branches");
  return (
    <nav
      aria-label={t("label")}
      className="mt-6 flex flex-wrap items-center gap-2"
      data-testid="inventory-branches"
    >
      <span className="text-xs tracking-widest uppercase text-ojo-muted">
        {t("label")}
      </span>
      {open.map((b) => (
        <Link
          key={b.id}
          href={`/admin/inventario?sucursal=${b.id}`}
          aria-current={b.id === current.id ? "page" : undefined}
          className={cn(
            "rounded-full border px-3 py-1 text-xs",
            b.id === current.id
              ? "border-ojo-gold text-ojo-gold"
              : "border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
          )}
        >
          {b.name}
        </Link>
      ))}
      <p className="basis-full text-xs text-ojo-cream/65">
        {t("hint", { name: current.name })}
      </p>
    </nav>
  );
}
