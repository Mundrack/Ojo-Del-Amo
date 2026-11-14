"use client";

import { useTranslations } from "next-intl";
import { useZoneSelection, ZONE_DETAIL_ID } from "./ZoneSelectionProvider";

/**
 * El nombre de un sector en la comparativa: abre su detalle (el mismo que el
 * mapa) y, si ya está abierto, lo cierra. Se anuncia como un botón que
 * despliega el detalle (`aria-expanded`).
 */
export default function ZoneRowButton({
  zoneId,
  name,
}: {
  zoneId: string;
  name: string;
}) {
  const t = useTranslations("admin.marketing.sectors");
  const { selected, select, close } = useZoneSelection();
  const open = selected === zoneId;
  return (
    <button
      type="button"
      onClick={(e) => (open ? close() : select(zoneId, e.currentTarget))}
      aria-expanded={open}
      aria-controls={open ? ZONE_DETAIL_ID : undefined}
      aria-label={t("detail.open", { name })}
      className="text-left text-ojo-cream underline decoration-ojo-gold/50 underline-offset-2 hover:text-ojo-gold"
      data-testid="zone-row"
    >
      {name}
    </button>
  );
}
