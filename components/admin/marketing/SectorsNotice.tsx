import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { Info, MapPinOff } from "lucide-react";
import type { SectorsNotice as Notice } from "@/lib/sectors-pure";

/** Dónde se enciende el mapa de entregas (`module_mapa`). */
const MODULES_PATH = "/admin/configuracion/modulos";
/** Avisos que se resuelven quitando filtros. */
const FILTER_KINDS: Notice["kind"][] = ["type_excluded", "filtered_empty", "all_hidden"];

/**
 * Por qué el mapa de Sectores no tiene cifras y cómo se llena, en palabras
 * simples (mapa por sectores), en lugar de un mapa mudo. Con el mapa de
 * entregas apagado lo dice y enlaza a Configuración → Módulos; si igual hay
 * sectores con cifras (pedidos de antes), es solo una nota sobre el mapa.
 */
export default async function SectorsNotice({
  notice,
  k,
  clearHref,
}: {
  notice: Notice;
  k: number;
  /** La misma página sin filtros (rango y métrica iguales); null si no hay filtros. */
  clearHref: string | null;
}) {
  const t = await getTranslations("admin.marketing.sectors.notice");
  const values = { deliveries: notice.deliveries, k };
  const Icon = notice.kind === "module_off" ? MapPinOff : Info;
  return (
    <div
      role="status"
      className="flex items-start gap-3 rounded-2xl border border-ojo-info/40 bg-ojo-info/10 px-4 py-3 text-sm text-ojo-cream"
      data-testid="sectors-notice"
      data-kind={notice.kind}
    >
      <Icon className="mt-0.5 h-4 w-4 flex-none text-ojo-info" aria-hidden />
      <div className="space-y-1">
        {notice.showMap ? (
          <p>{t(`${notice.kind}.soft`, values)}</p>
        ) : (
          <>
            <p className="font-medium">{t(`${notice.kind}.title`, values)}</p>
            <p>{t(`${notice.kind}.body`, values)}</p>
            {notice.kind === "module_off" && notice.deliveries > 0 && (
              <p>{t("module_off.deliveries", values)}</p>
            )}
            <p className="text-ojo-cream/70">{t("how", values)}</p>
          </>
        )}
        {notice.kind === "module_off" && (
          <Link
            href={MODULES_PATH}
            className="inline-block text-ojo-gold underline underline-offset-2"
            data-testid="notice-modules"
          >
            {t("open_modules")}
          </Link>
        )}
        {clearHref && FILTER_KINDS.includes(notice.kind) && (
          <Link
            href={clearHref}
            className="inline-block text-ojo-gold underline underline-offset-2"
            data-testid="notice-clear"
          >
            {t("clear_filters")}
          </Link>
        )}
      </div>
    </div>
  );
}
