import { getTranslations } from "next-intl/server";
import { AlertTriangle } from "lucide-react";

/**
 * Aviso del panel cuando una consulta falló (regla C11: fallo ≠ vacío). Las
 * páginas lo pintan cuando `rowsOrDegraded` devuelve `degraded`, en vez de
 * mostrar «No hay órdenes» o cifras en cero como si fueran reales.
 */
export default async function LoadErrorAlert() {
  const t = await getTranslations("admin.errors");
  return (
    <p
      role="alert"
      className="mt-6 rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember flex items-start gap-2"
    >
      <AlertTriangle className="w-4 h-4 flex-none mt-0.5" aria-hidden />
      <span>{t("load_failed")}</span>
    </p>
  );
}
