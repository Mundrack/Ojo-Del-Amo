"use client";

import SettingSwitch from "./SettingSwitch";

/**
 * 6.5 (B6.3): «Recordar las alergias en la cuenta del cliente». Nace apagado:
 * es un dato de salud y se enciende cuando la política de privacidad nueva lo
 * cuente (9.2). La base valida la clave (`validate_app_setting`) y, apagado,
 * las RPC de la cuenta responden `feature_off`; revocar siempre funciona.
 */
export default function AllergensInAccountSwitch({ initial }: { initial: boolean }) {
  return (
    <SettingSwitch
      settingKey="allergens_in_account_enabled"
      namespace="admin.config.data.allergens"
      initial={initial}
      testId="allergens-in-account-switch"
    />
  );
}
