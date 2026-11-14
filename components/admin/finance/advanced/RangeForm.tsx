import { getTranslations } from "next-intl/server";

const FIELD =
  "mt-1 h-10 px-3 bg-transparent border border-ojo-line rounded-xl text-ojo-cream text-sm focus:outline-none focus:border-ojo-gold";

/**
 * El rango de fechas de una pantalla de Finanzas avanzadas (H36): un
 * formulario GET (`?desde=&hasta=`); la página valida lo que llega (regla
 * S11) y la base vuelve a validar.
 */
export default async function RangeForm({
  from,
  to,
  children,
}: {
  from: string;
  to: string;
  /** Lo que va a la derecha (por ejemplo, el botón del CSV). */
  children?: React.ReactNode;
}) {
  const t = await getTranslations("admin.finance.advanced");
  return (
    <form
      method="get"
      className="flex flex-wrap items-end gap-3"
      data-testid="range-form"
    >
      <label className="text-xs text-ojo-cream/70">
        {t("from")}
        <input
          name="desde"
          type="date"
          defaultValue={from}
          required
          className={`${FIELD} block`}
        />
      </label>
      <label className="text-xs text-ojo-cream/70">
        {t("to")}
        <input
          name="hasta"
          type="date"
          defaultValue={to}
          required
          className={`${FIELD} block`}
        />
      </label>
      <button
        type="submit"
        className="h-10 rounded-full border border-ojo-gold/50 px-4 text-sm text-ojo-gold"
      >
        {t("apply")}
      </button>
      <div className="ml-auto flex items-end gap-2">{children}</div>
    </form>
  );
}
