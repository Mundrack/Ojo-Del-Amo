import { loadAppSettings, loadPushStatus } from "@/lib/settings";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import OrderSoundsForm from "@/components/admin/config/OrderSoundsForm";
import PushSettingsCard from "@/components/admin/config/PushSettingsCard";
import { parseOrderSounds } from "@/lib/order-sounds-pure";
import { parsePushStatus } from "@/lib/push-pure";

export const dynamic = "force-dynamic";

/**
 * Configuración → Avisos (6.8): el tono de cada estado del seguimiento del
 * pedido y la voz. Vive en `app_settings` ('order_sounds'); sin nada
 * guardado, los de fábrica. Desde 6.9, los avisos con el teléfono bloqueado
 * (`get_push_status`).
 */
export default async function ConfiguracionAvisosPage() {
  const [{ values, degraded }, push] = await Promise.all([
    loadAppSettings("configuracion.avisos", ["order_sounds"]),
    loadPushStatus(),
  ]);
  return (
    <div className="space-y-6">
      {degraded && <LoadErrorAlert />}
      <OrderSoundsForm initial={parseOrderSounds(values.order_sounds)} />
      <PushSettingsCard status={push.failed ? null : parsePushStatus(push.status)} />
    </div>
  );
}
