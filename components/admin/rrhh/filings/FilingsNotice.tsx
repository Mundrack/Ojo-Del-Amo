import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";

/**
 * El error de la base en Declaraciones: el del módulo apagado dice cuál
 * (RRHH o declaraciones), así que se muestra el mensaje del servidor; lo
 * demás, como en el resto de RRHH (ui-10).
 */
export default function FilingsNotice({
  error,
  message,
}: {
  error: string | null;
  message: string | null;
}) {
  if (!error) return <LoadErrorAlert />;
  if (error === "module_disabled" && message)
    return (
      <p className="rounded-2xl border border-ojo-line/70 p-4 text-sm text-ojo-cream/70">
        {message}
      </p>
    );
  return <RrhhNotice error={error} message={message} />;
}
