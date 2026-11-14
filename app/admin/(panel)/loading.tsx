import { Loader2 } from "lucide-react";
import { getTranslations } from "next-intl/server";

/**
 * Mientras carga una pantalla del panel (H04). Solo en el panel: en la web
 * pública no se pone un `loading` raíz, para que el contenido llegue en el
 * HTML inicial y Google lo lea sin esperar (H02).
 */
export default async function PanelLoading() {
  const t = await getTranslations("common");
  return (
    <div className="py-24 grid place-items-center" role="status">
      <Loader2 className="w-8 h-8 animate-spin text-ojo-gold" aria-hidden />
      <span className="sr-only">{t("loading")}</span>
    </div>
  );
}
