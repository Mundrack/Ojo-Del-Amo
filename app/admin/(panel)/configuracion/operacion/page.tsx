import { loadAppSettings } from "@/lib/settings";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import OperationSettingsForm from "@/components/admin/config/OperationSettingsForm";
import {
  OPERATION_DEFAULTS,
  OPERATION_KEYS,
  PURCHASE_KEYS,
  RESERVATION_KEYS,
  type OperationValues,
} from "@/lib/operation-pure";

export const dynamic = "force-dynamic";

/**
 * Configuración → Operación (H11): la ventana y el percentil de la
 * sugerencia de preparación, desde 6.1 desde cuántas personas una reserva ve
 * los especiales y desde D98 (F-340) los días de la compra sugerida de
 * Marketing → Compras viven en `app_settings`, no en el código.
 */
export default async function ConfiguracionOperacionPage() {
  const keys = [...OPERATION_KEYS, ...RESERVATION_KEYS, ...PURCHASE_KEYS];
  const { values, degraded } = await loadAppSettings("configuracion.operacion", keys);
  const initial = Object.fromEntries(
    keys.map((key) => [key, String(values[key] ?? OPERATION_DEFAULTS[key])])
  ) as OperationValues;
  return (
    <div className="space-y-6">
      {degraded && <LoadErrorAlert />}
      <OperationSettingsForm initial={initial} />
      <OperationSettingsForm initial={initial} section="reservations" />
      <OperationSettingsForm initial={initial} section="purchases" />
    </div>
  );
}
