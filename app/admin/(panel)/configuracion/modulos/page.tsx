import { loadModuleSwitches } from "@/lib/settings";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import ModuleSwitchesPanel from "@/components/admin/config/ModuleSwitches";

export const dynamic = "force-dynamic";

/**
 * Configuración → Módulos (H14): los interruptores por módulo
 * (`module_switches`), leídos con `get_module_switches` y cambiados con
 * `set_module_switch`. Cada módulo se enciende al cerrar su fase.
 */
export default async function ConfiguracionModulosPage() {
  const { switches, degraded } = await loadModuleSwitches("configuracion.modulos");
  return (
    <div>
      {degraded && <LoadErrorAlert />}
      <ModuleSwitchesPanel initial={switches} />
    </div>
  );
}
