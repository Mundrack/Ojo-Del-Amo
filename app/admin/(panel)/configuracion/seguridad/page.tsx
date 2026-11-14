import { loadAppSettings } from "@/lib/settings";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import MfaEnrollCard from "@/components/admin/config/MfaEnrollCard";

export const dynamic = "force-dynamic";

/**
 * Configuración → Seguridad (H09): la app autenticadora del admin y el
 * interruptor `admin_mfa_required`, que vive en `app_settings`.
 */
export default async function ConfiguracionSeguridadPage() {
  const { values, degraded } = await loadAppSettings("configuracion.seguridad", [
    "admin_mfa_required",
  ]);
  return (
    <div>
      {degraded && <LoadErrorAlert />}
      <MfaEnrollCard required={values.admin_mfa_required === true} />
    </div>
  );
}
