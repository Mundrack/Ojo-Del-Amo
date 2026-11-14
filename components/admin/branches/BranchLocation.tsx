"use client";

import { useState } from "react";
import dynamic from "next/dynamic";
import { useTranslations } from "next-intl";
import { Loader2, MapPin } from "lucide-react";
import { setBranchLocation } from "@/lib/services/branches";
import type { Branch } from "@/lib/branches-pure";
import { useRpcRunner } from "@/components/admin/use-rpc-runner";
import { BUTTON, GOLD } from "@/components/admin/branches/ui";

/** El mapa (MapLibre) baja recién al abrirlo, como en Configuración → Negocio. */
const StorePinMap = dynamic(() => import("@/components/admin/config/StorePinMap"), {
  ssr: false,
});

/**
 * El punto de un local en el mapa (6.1, pedido del dueño del 22-oct): de ahí
 * sale el local más cercano a cada domicilio y su tarifa (`delivery_origin`).
 * El principal sin punto propio usa el del negocio. Solo el dueño lo cambia
 * (`set_branch_location`).
 */
export default function BranchLocation({ branch }: { branch: Branch }) {
  const t = useTranslations("admin.management.branches.location");
  const { busy, run } = useRpcRunner();
  const [editing, setEditing] = useState(false);
  const [lat, setLat] = useState(branch.lat === null ? "" : String(branch.lat));
  const [lng, setLng] = useState(branch.lng === null ? "" : String(branch.lng));
  const marked = branch.lat !== null && branch.lng !== null;

  async function save(nextLat: string, nextLng: string) {
    const ok = await run(setBranchLocation(branch.id, nextLat, nextLng), t("saved"));
    if (ok) setEditing(false);
  }

  return (
    <div
      className="space-y-2 rounded-xl border border-ojo-line/60 p-3"
      data-testid="branch-location"
    >
      <p className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-sm text-ojo-cream">
        <MapPin className="h-4 w-4 flex-none text-ojo-gold" aria-hidden />
        <span className="font-medium">{t("title")}</span>
        <span
          className="min-w-0 text-[11px] text-ojo-cream/70 [overflow-wrap:anywhere]"
          data-testid="branch-location-state"
        >
          · {marked ? t("set") : branch.is_default ? t("default_hint") : t("none")}
        </span>
      </p>
      <p className="text-xs text-ojo-cream/70">{t("hint")}</p>
      {!editing ? (
        <button type="button" onClick={() => setEditing(true)} className={BUTTON}>
          {t("edit")}
        </button>
      ) : (
        <div className="space-y-2">
          <StorePinMap
            lat={lat}
            lng={lng}
            onChange={(nextLat, nextLng) => {
              setLat(nextLat);
              setLng(nextLng);
            }}
          />
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => void save(lat, lng)}
              disabled={busy || lat === "" || lng === ""}
              className={GOLD}
              data-testid="branch-location-save"
            >
              {busy && <Loader2 className="h-3.5 w-3.5 animate-spin" aria-hidden />}
              {t("save")}
            </button>
            {marked && (
              <button
                type="button"
                onClick={() => void save("", "")}
                disabled={busy}
                className={BUTTON}
              >
                {t("clear")}
              </button>
            )}
            <button type="button" onClick={() => setEditing(false)} className={BUTTON}>
              {t("cancel")}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
