"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { saveMenuItemTax, saveMenuItemTaxStrong } from "@/lib/services/sri";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import { TAX_CATEGORIES, type TaxCategory } from "@/lib/sri-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

const FIELD =
  "w-full h-9 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/** Lo que se guarda de un plato: su código SRI y su categoría de IVA. */
type DishTax = {
  id: string;
  sri_code: string;
  tax_category: string;
};

/**
 * La carta para la factura (H25, docs/22 §4.2): el código SRI de cada plato
 * (hasta 25 caracteres) y su categoría de IVA. El plato no guarda «15 %»: el
 * porcentaje sale de la tarifa vigente el día de la factura. Cambiar la
 * categoría cambia el IVA (2.5, SA-2): la base responde reauth_required y
 * aquí se abre el cuadro de la reautenticación fuerte con el motivo; guardar
 * solo el código sigue como siempre.
 */
export default function DishesTaxCard({
  dishes,
}: {
  dishes: {
    id: string;
    name: string;
    sri_code: string | null;
    tax_category: TaxCategory;
  }[];
}) {
  const t = useTranslations("admin.config.invoicing");
  const router = useRouter();
  const { busy, run } = useRpcRunner();
  const [pending, setPending] = useState<{ name: string; payload: DishTax } | null>(null);

  async function save(name: string, payload: DishTax) {
    const result = await run(saveMenuItemTax({ ...payload }), t("saved"), {
      handled: needsStrongAuth,
    });
    if (needsStrongAuth(result)) setPending({ name, payload });
  }

  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="sri-dishes"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("dishes_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("dishes_hint")}</p>
      </div>
      <ul className="divide-y divide-ojo-line/60">
        {dishes.map((dish) => (
          <li key={dish.id} className="py-2">
            <form
              className="grid gap-2 sm:grid-cols-[2fr_1fr_1fr_auto] items-center"
              onSubmit={(ev) => {
                ev.preventDefault();
                const d = new FormData(ev.currentTarget);
                void save(dish.name, {
                  id: dish.id,
                  sri_code: String(d.get("sri_code") ?? ""),
                  tax_category: String(d.get("tax_category") ?? "general"),
                });
              }}
            >
              <span className="text-sm text-ojo-cream/85">{dish.name}</span>
              <input
                name="sri_code"
                maxLength={25}
                pattern="[A-Za-z0-9._\-]{1,25}"
                defaultValue={dish.sri_code ?? ""}
                placeholder={t("sri_code_placeholder")}
                aria-label={t("dish_code", { name: dish.name })}
                className={FIELD}
              />
              <select
                name="tax_category"
                defaultValue={dish.tax_category}
                aria-label={t("dish_category", { name: dish.name })}
                className={FIELD}
              >
                {TAX_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {t(`categories.${c}`)}
                  </option>
                ))}
              </select>
              <button
                type="submit"
                disabled={busy || pending !== null}
                className="h-9 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50"
              >
                {t("save")}
              </button>
            </form>
          </li>
        ))}
      </ul>
      {pending && (
        <StrongAuthDialog
          open
          onClose={() => setPending(null)}
          title={t("strong_dish_title", { name: pending.name })}
          summary={t("strong_dish_summary", {
            category: t(`categories.${pending.payload.tax_category}`),
          })}
          confirmLabel={t("strong_dish_confirm")}
          run={({ reason, credentials }) =>
            saveMenuItemTaxStrong({ ...pending.payload, reason }, credentials)
          }
          onDone={() => {
            toast.success(t("saved"));
            router.refresh();
          }}
        />
      )}
    </section>
  );
}
