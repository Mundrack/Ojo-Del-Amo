"use client";

import { useState } from "react";
import Link from "next/link";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { Bell, BellRing, Copy } from "lucide-react";
import { INLINE_LINK } from "@/lib/link-styles";
import { pushTexts } from "@/lib/push-pure";
import { subscribeOrder } from "@/lib/push";
import { usePushOffer } from "@/lib/use-push-offer";
import SoundToggle from "./SoundToggle";

/** Permiso de notificaciones del navegador, o «unsupported» si no existen. */
function currentPermission(): string {
  return typeof window !== "undefined" && "Notification" in window
    ? Notification.permission
    : "unsupported";
}

/**
 * Copiar el enlace del pedido y pedir permiso para avisos. Solo se monta con
 * el pedido ya cargado en el navegador, así que leer el permiso al crear el
 * estado no cambia lo que pintó el servidor. Desde 6.9, si el negocio lo
 * encendió, el mismo botón suscribe además el teléfono para avisar con la
 * pantalla bloqueada, con los mismos textos que el aviso con la página abierta.
 */
export default function TrackingActions({
  active,
  orderId,
  orderType,
}: {
  active: boolean;
  orderId: string;
  orderType: string;
}) {
  const t = useTranslations("tracking");
  const [permission, setPermission] = useState(currentPermission);
  const { offer, markSubscribed } = usePushOffer(orderId, active);
  const pushPending =
    offer?.support === "supported" && !!offer.publicKey && !offer.subscribed;

  async function subscribePush(publicKey: string) {
    const texts = pushTexts(orderType, {
      status: (key) => t(`status.${key}`),
      notify: (label) => t("notif_status", { label }),
      paid: t("notif_payment"),
    });
    const r = await subscribeOrder(orderId, publicKey, texts);
    if (r.ok) {
      markSubscribed();
      toast.success(t("push_enabled"));
    } else toast.message(r.message ?? t("push_failed"));
  }

  async function askPermission() {
    try {
      // Con el permiso ya dado no se vuelve a preguntar: solo falta suscribir el teléfono.
      const p: NotificationPermission =
        permission === "granted" ? "granted" : await Notification.requestPermission();
      setPermission(p);
      if (p !== "granted") return;
      if (pushPending && offer?.publicKey) return await subscribePush(offer.publicKey);
      toast.success(t("notif_enabled"));
    } catch {
      /* el navegador no lo permite: no se insiste */
    }
  }

  async function copyLink() {
    try {
      await navigator.clipboard.writeText(window.location.href.split("?")[0]);
      toast.success(t("link_copied"));
    } catch {
      toast.error(t("copy_failed"));
    }
  }

  const showAsk =
    active && (permission === "default" || (permission === "granted" && pushPending));
  const showOn = active && permission === "granted" && !pushPending;
  return (
    <>
      <div className="mt-5 grid gap-3 sm:grid-cols-2">
        <button
          onClick={copyLink}
          className="h-12 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream/85 flex items-center justify-center gap-2 text-sm"
        >
          <Copy className="w-4 h-4" /> {t("copy_link")}
        </button>
        {active && <SoundToggle />}
        {showAsk && (
          <button
            onClick={askPermission}
            className="h-12 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black font-medium flex items-center justify-center gap-2 text-sm"
          >
            <Bell className="w-4 h-4" /> {t("notify_me")}
          </button>
        )}
        {showOn && (
          <div className="h-12 rounded-full border border-ojo-ok/40 bg-ojo-ok/10 text-ojo-ok flex items-center justify-center gap-2 text-sm px-3 text-center">
            <BellRing className="w-4 h-4 flex-none" />{" "}
            {offer?.subscribed ? t("push_on") : t("notifications_on")}
          </div>
        )}
      </div>
      {active && offer?.support === "ios_install" && (
        <p
          className="mt-3 text-center text-xs text-ojo-cream/70"
          data-testid="push-install-ios"
        >
          {t("push_install_ios")}
        </p>
      )}
      <p className="mt-4 text-center text-xs text-ojo-cream/65">
        {t.rich("auto_refresh", {
          link: (chunks) => (
            <Link href="/mis-pedidos" className={INLINE_LINK}>
              {chunks}
            </Link>
          ),
        })}
      </p>
    </>
  );
}
