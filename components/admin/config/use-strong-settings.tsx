"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import type { Json } from "@/lib/database.types";
import {
  failureMessage,
  saveAppSettings,
  saveAppSettingsStrong,
} from "@/lib/services/settings";
import { needsStrongAuth } from "@/lib/strong-auth-pure";
import StrongAuthDialog from "@/components/admin/StrongAuthDialog";

type Entries = ReadonlyArray<readonly [string, Json]>;

/** Lo que pasó al guardar: todo bien, se abrió el cuadro o el mensaje del error. */
export type StrongSaveOutcome =
  { kind: "saved" } | { kind: "strong" } | { kind: "failed"; message: string };

/**
 * S15 (B9.1): guardar ajustes de Configuración que pueden pedir la
 * reautenticación fuerte (los plazos de conservación, subir un tope de la IA
 * y, desde D56, apagar la exigencia del código). La base decide: si responde `reauth_required`, se abre el cuadro con el
 * motivo, la contraseña y el código, y al confirmar se vuelven a guardar
 * todos con el cliente aislado. `onSaved` avisa y recarga cuando el cuadro
 * termina bien. `summary` cambia la línea que explica qué pide la
 * reautenticación (desde D56, apagar la exigencia del código tiene la suya).
 */
export function useStrongSettings(onSaved: () => void, summary?: string) {
  const t = useTranslations("admin.config.strong_settings");
  const [pending, setPending] = useState<Entries | null>(null);

  async function save(entries: Entries): Promise<StrongSaveOutcome> {
    const res = await saveAppSettings(entries);
    if (needsStrongAuth(res.result)) {
      setPending(entries);
      return { kind: "strong" };
    }
    const message = failureMessage(res);
    return message === null ? { kind: "saved" } : { kind: "failed", message };
  }

  const dialog = pending ? (
    <StrongAuthDialog
      open
      onClose={() => setPending(null)}
      title={t("title")}
      summary={summary ?? t("summary")}
      confirmLabel={t("confirm")}
      run={({ reason, credentials }) =>
        saveAppSettingsStrong(pending, reason, credentials)
      }
      onDone={onSaved}
    />
  ) : null;

  return { save, dialog, waiting: pending !== null };
}
