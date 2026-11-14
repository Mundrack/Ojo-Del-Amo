import { getTranslations } from "next-intl/server";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";

/**
 * Lo que Contabilidad muestra cuando no puede dar los datos: el módulo
 * apagado o sin permiso; el acuerdo de confidencialidad sin aceptar se
 * acepta aquí mismo (el mismo de RRHH, LOPDP art. 47.10). Otro error
 * muestra el mensaje del servidor tal cual.
 */
export default async function AccountingNotice({
  error,
  message,
}: {
  error: string;
  message?: string | null;
}) {
  if (error === "confidentiality_required") return <RrhhNotice error={error} />;
  const t = await getTranslations("admin.accounting.errors");
  const known = error === "module_disabled" || error === "forbidden";
  return (
    <p
      className="rounded-2xl border border-ojo-line/70 p-4 text-sm text-ojo-cream/70"
      data-testid="accounting-notice"
    >
      {known ? t(error) : (message ?? t("other"))}
    </p>
  );
}
