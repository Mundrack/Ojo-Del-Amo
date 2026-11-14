"use client";

import { useState } from "react";
import dynamic from "next/dynamic";
import { useTranslations } from "next-intl";
import { Loader2, Plus } from "lucide-react";
import type { MenuItem } from "@/lib/types";

/**
 * Adelanta la descarga del contenido de «Nueva orden» (el mismo trozo que
 * `dynamic`). Si falla no pasa nada: el clic lo vuelve a intentar.
 */
const preloadPanel = () => {
  import("./order/guided/PanelOrderPanel").catch(() => undefined);
};

/** Mientras baja el contenido, la primera vez que se abre. */
function NewOrderLoading() {
  const t = useTranslations("admin.orders");
  return (
    <div
      role="status"
      aria-label={t("new_order_loading")}
      className="fixed inset-0 z-[70] bg-black/70 backdrop-blur-sm grid place-items-center"
    >
      <Loader2 className="w-8 h-8 animate-spin text-ojo-gold" aria-hidden />
    </div>
  );
}

/**
 * El formulario de la orden, sus piezas y sus servicios se descargan al
 * abrirlo y no en la carga inicial de Órdenes, la pantalla que la cocina usa
 * todo el día (presupuesto de JavaScript de H33, `tests/e2e/rendimiento.spec.ts`;
 * como «Facturar» y los modales de Finanzas). La caja de carga es local: sin
 * ella, la espera suspendería la página entera.
 */
const PanelOrderPanel = dynamic(() => import("./order/guided/PanelOrderPanel"), {
  loading: NewOrderLoading,
});

/**
 * «Nueva orden» del panel (H13b): el botón y, desde la primera vez que se
 * toca, el contenido, que queda montado y solo se oculta al cerrar: lo
 * escrito sigue ahí al volver a abrir. Desde 6.1 C es el pedido guiado
 * (`PanelOrderPanel`), con la reserva por teléfono.
 */
export default function NewOrderModal({ items }: { items: MenuItem[] }) {
  const t = useTranslations("admin.orders");
  const [open, setOpen] = useState(false);
  const [mounted, setMounted] = useState(false);

  return (
    <>
      <button
        type="button"
        onClick={() => {
          setMounted(true);
          setOpen(true);
        }}
        // Apuntar o enfocar el botón ya adelanta la descarga.
        onPointerEnter={preloadPanel}
        onFocus={preloadPanel}
        className="inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-5 py-2.5 text-sm font-medium transition-all"
      >
        <Plus className="w-4 h-4" aria-hidden /> {t("new_order")}
      </button>
      {mounted && (
        <PanelOrderPanel items={items} open={open} onClose={() => setOpen(false)} />
      )}
    </>
  );
}
