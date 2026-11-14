import { getTranslations } from "next-intl/server";
import { Boxes } from "lucide-react";

/**
 * Contadores, estado vacío y ayuda de la pantalla de Inventario (H31b).
 * Desde H34 también lo que vale el inventario al costo promedio.
 */
export async function InventoryStats({
  total,
  empty,
  critical,
  low,
  value,
}: {
  total: number;
  empty: number;
  critical: number;
  low: number;
  /** H34: el inventario valorado, ya formateado como dinero. */
  value: string;
}) {
  const t = await getTranslations("admin.inventory.stats");
  return (
    <div className="mt-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
      <SmallStat label={t("total")} value={total} />
      <SmallStat label={t("empty")} value={empty} warn={empty > 0} danger />
      <SmallStat label={t("critical")} value={critical} warn={critical > 0} danger />
      <SmallStat label={t("low")} value={low} warn={low > 0} />
      <SmallStat label={t("value")} value={value} />
    </div>
  );
}

export async function InventoryEmpty() {
  const t = await getTranslations("admin.inventory.page");
  return (
    <div className="mt-10 card-elevated rounded-3xl p-12 text-center">
      <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
        <Boxes className="w-6 h-6" />
      </div>
      <p className="mt-4 text-ojo-cream/70">{t("empty")}</p>
    </div>
  );
}

const HELP_STEPS = ["step1", "step2", "step3", "step4", "step5"] as const;

/** Cómo se calcula el mínimo automático. */
export async function InventoryHelp() {
  const t = await getTranslations("admin.inventory.help");
  return (
    <div className="mt-16 card-elevated rounded-3xl p-6">
      <h2 className="font-display text-xl md:text-2xl text-ojo-cream">{t("title")}</h2>
      <ol className="mt-4 space-y-2 text-sm text-ojo-cream/80 list-decimal list-inside">
        {HELP_STEPS.map((step) => (
          <li key={step}>
            {t.rich(step, {
              b: (chunks) => <b>{chunks}</b>,
              i: (chunks) => <i>{chunks}</i>,
            })}
          </li>
        ))}
      </ol>
    </div>
  );
}

function SmallStat({
  label,
  value,
  warn,
  danger,
}: {
  label: string;
  value: number | string;
  warn?: boolean;
  danger?: boolean;
}) {
  const alarm = danger && warn;
  return (
    <div
      className={`card-elevated rounded-2xl p-5 ${
        alarm ? "border-ojo-danger/50" : warn ? "border-ojo-ember/40" : ""
      }`}
    >
      <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p
        className={`mt-2 font-display text-2xl ${
          alarm ? "text-ojo-danger" : warn ? "text-ojo-ember" : "gradient-text-gold"
        }`}
      >
        {value}
      </p>
    </div>
  );
}
