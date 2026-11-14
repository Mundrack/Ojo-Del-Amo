import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { cn } from "@/lib/utils";
import type { BillingEntity } from "@/lib/sri-pure";

/** La ruta de Configuración → Facturación. */
const BILLING_PATH = "/admin/configuracion/facturacion";

/**
 * Qué entidad legal se configura (2026-10-20): cada una tiene su RUC, su
 * firma y los puntos de emisión de sus sucursales; por ejemplo, la entidad de
 * pruebas del SRI. Solo aparece si el negocio tiene más de una. Es un enlace
 * por entidad (`?entidad=`), sin JavaScript.
 */
export default async function EntityPicker({
  entities,
  current,
}: {
  entities: BillingEntity[];
  current: string | null;
}) {
  if (entities.length < 2) return null;
  const t = await getTranslations("admin.config.invoicing.entities");
  return (
    <nav
      aria-label={t("label")}
      className="card-elevated rounded-3xl p-4 md:p-5 space-y-2"
      data-testid="billing-entities"
    >
      <p className="text-xs text-ojo-cream/65">{t("hint")}</p>
      <div className="flex flex-wrap gap-2">
        {entities.map((e) => {
          const active = e.id === current;
          return (
            <Link
              key={e.id}
              href={e.isDefault ? BILLING_PATH : `${BILLING_PATH}?entidad=${e.id}`}
              aria-current={active ? "page" : undefined}
              data-entity={e.id}
              className={cn(
                "inline-flex items-center min-h-11 rounded-full border px-4 text-xs",
                active
                  ? "border-ojo-gold bg-ojo-gold/10 text-ojo-gold"
                  : "border-ojo-line text-ojo-cream/75 hover:border-ojo-gold hover:text-ojo-gold"
              )}
            >
              {e.isDefault ? t("default", { name: e.name }) : e.name}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}
