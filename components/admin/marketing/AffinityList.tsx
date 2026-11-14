import { getTranslations } from "next-intl/server";
import type { AffinityPair } from "@/lib/marketing-pure";

/** Platos que salen juntos en el mismo pedido (H11). */
export default async function AffinityList({ pairs }: { pairs: AffinityPair[] }) {
  const t = await getTranslations("admin.marketing");
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="affinity">
      <h2 className="font-display text-xl text-ojo-cream">{t("items.affinity_title")}</h2>
      <p className="mt-1 text-xs text-ojo-muted">{t("items.affinity_hint")}</p>
      {pairs.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("items.affinity_empty")}</p>
      ) : (
        <ul className="mt-4 divide-y divide-ojo-line/60 text-sm">
          {pairs.map((p) => (
            <li
              key={`${p.a_id}-${p.b_id}`}
              className="flex items-center justify-between gap-3 py-2"
            >
              <span className="text-ojo-cream">
                {p.a_name} + {p.b_name}
              </span>
              <span className="text-ojo-cream/70">
                {t("items.affinity_times", { count: p.orders })}
              </span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
