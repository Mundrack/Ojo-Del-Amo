import { getTranslations } from "next-intl/server";

/**
 * Lo que Activos fijos muestra cuando no puede dar los datos: el módulo
 * apagado o sin permiso. Otro error muestra el mensaje del servidor tal cual.
 */
export default async function AssetsNotice({
  error,
  message,
}: {
  error: string;
  message?: string | null;
}) {
  const t = await getTranslations("admin.assets.errors");
  const known =
    error === "module_disabled" || error === "forbidden" || error === "not_found";
  return (
    <p
      className="rounded-2xl border border-ojo-line/70 p-4 text-sm text-ojo-cream/70"
      data-testid="assets-notice"
    >
      {known ? t(error) : (message ?? t("other"))}
    </p>
  );
}
