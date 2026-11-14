import Link from "next/link";
import { redirect } from "next/navigation";
import { getLocale, getTranslations } from "next-intl/server";
import { loadContentWeek } from "@/lib/content";
import { parseWeekParam } from "@/lib/content-pure";
import type { SearchParams } from "@/lib/marketing-pure";
import { formatDateKey } from "@/lib/utils";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import PrintButton from "@/components/admin/PrintButton";
import ContentPrintSheet from "@/components/admin/marketing/content/ContentPrintSheet";

export const dynamic = "force-dynamic";

/**
 * Marketing → Contenido para imprimir o guardar como PDF (D85; pedido del
 * dueño del 28-oct): la semana de `semana` (un lunes) con su resumen, los
 * patrones y cada propuesta con su red, el texto listo y sus imágenes. Lo
 * que no es el informe se esconde al imprimir (la barra, la cabecera y las
 * pestañas de Marketing). Sin semana, vuelve a Contenido.
 */
export default async function ImprimirContenidoPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const week = parseWeekParam((await searchParams).semana);
  if (!week) redirect("/admin/marketing/contenido");
  const [t, data, locale] = await Promise.all([
    getTranslations("admin.content"),
    loadContentWeek(week),
    getLocale(),
  ]);
  const back = `/admin/marketing/contenido?semana=${week}`;
  return (
    <div className="space-y-6">
      {data.degraded && <MarketingDegraded />}
      <div className="flex flex-wrap items-center gap-3 print:hidden">
        <PrintButton label={t("print.button")} />
        <Link href={back} className="text-sm text-ojo-gold hover:underline">
          {t("print.back")}
        </Link>
      </div>
      {data.week ? (
        <ContentPrintSheet data={data} />
      ) : (
        <p className="text-sm text-ojo-cream/70" data-testid="content-print-empty">
          {t("print.empty", { week: formatDateKey(week, locale) })}
        </p>
      )}
    </div>
  );
}
