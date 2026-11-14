"use client";

import { useTranslations } from "next-intl";
import { personText, type PersonRef } from "@/lib/cash-pure";

/**
 * Quién, en las pantallas de Caja (turnos, alertas y anulaciones): su nombre
 * o su correo, o «Cuenta eliminada» / «Sin persona registrada» en el idioma
 * de quien mira (revisión visual del 3-nov: la base escribía «—» y el turno
 * dejaba un « · » colgando). La regla vive en `personText`.
 */
export function usePersonText(): (ref: PersonRef) => string {
  const t = useTranslations("admin.management.cash");
  const labels = { deleted: t("deleted_account"), none: t("no_person") };
  return (ref) => personText(ref, labels);
}
