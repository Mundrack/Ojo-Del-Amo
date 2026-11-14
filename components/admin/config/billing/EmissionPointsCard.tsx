"use client";

import { useTranslations } from "next-intl";
import { saveSriEstablishment } from "@/lib/services/sri";
import type { BillingBranch } from "@/lib/sri-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import EmissionPointForm from "@/components/admin/config/billing/EmissionPointForm";

const FIELD =
  "w-full h-9 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";
const SAVE =
  "h-9 px-4 rounded-full border border-ojo-gold/50 text-xs text-ojo-gold hover:bg-ojo-gold/10 disabled:opacity-50";

/**
 * Establecimientos y puntos de emisión (H25, docs/22 §2.10): una sucursal =
 * un establecimiento (3 dígitos, como en el RUC) y una caja = un punto de
 * emisión. La web tiene el suyo, exclusivo. Cada caja muestra los
 * secuenciales del ambiente del emisor (`environment`) y, en pruebas, también
 * los primeros de producción (D77, F-311); el código y el secuencial de un
 * punto que ya emitió quedan fijos.
 */
export default function EmissionPointsCard({
  branches,
  environment,
}: {
  branches: BillingBranch[];
  environment: number;
}) {
  const t = useTranslations("admin.config.invoicing");
  const { busy, run } = useRpcRunner();
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-5"
      data-testid="sri-points"
    >
      <div>
        <h2 className="font-display text-xl text-ojo-cream">{t("points_title")}</h2>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("points_hint")}</p>
        <p className="mt-1 text-xs text-ojo-cream/70">{t("points_sequences_hint")}</p>
      </div>
      {branches.map((b) => (
        <div
          key={b.id}
          className="space-y-3 border-t border-ojo-line/60 pt-4"
          data-branch={b.name}
        >
          <form
            className="grid gap-2 sm:grid-cols-[1fr_6rem_2fr_auto] items-end"
            onSubmit={(ev) => {
              ev.preventDefault();
              const d = new FormData(ev.currentTarget);
              void run(
                saveSriEstablishment({
                  branch_id: b.id,
                  code: String(d.get("code") ?? ""),
                  address: String(d.get("address") ?? ""),
                }),
                t("saved")
              );
            }}
          >
            <p className="text-sm text-ojo-cream">{b.name}</p>
            <input
              name="code"
              required
              pattern="[0-9]{3}"
              maxLength={3}
              placeholder="001"
              defaultValue={b.establishment?.code ?? ""}
              aria-label={t("establishment_code")}
              className={FIELD}
            />
            <input
              name="address"
              required
              maxLength={300}
              placeholder={t("establishment_address")}
              defaultValue={b.establishment?.address ?? ""}
              aria-label={t("establishment_address")}
              className={FIELD}
            />
            <button type="submit" disabled={busy} className={SAVE}>
              {t("save")}
            </button>
          </form>
          {b.establishment &&
            b.registers.map((r) => (
              <EmissionPointForm key={r.id} register={r} environment={environment} />
            ))}
        </div>
      ))}
    </section>
  );
}
