"use client";

import { useEffect, useRef } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { PANEL_LOGIN } from "@/lib/login-pure";
import type { PanelAccess } from "@/lib/panel-sections-pure";
import { routeAfterAccessChange, sameAccess } from "@/lib/panel-route-pure";
import { fetchMyPermissions, watchAccessSignal } from "@/lib/services/panel-access";
import { usePanelAccess, usePanelAccessUpdate } from "./PanelAccessProvider";

/** Espera antes de abrir el canal: si la persona solo pasa de largo, no se abre. */
const SUBSCRIBE_DELAY_MS = 1_500;
/** Si el canal falla, se vuelve a intentar cada tanto. */
const RETRY_MS = 10_000;
/** Mientras no hay canal, se vuelve a preguntar cada tanto. */
const POLL_MS = 30_000;
/** Tope del temporizador de vencimiento (un día; después se vuelve a programar). */
const MAX_TIMER_MS = 24 * 3_600_000;
const MIN_TIMER_MS = 1_000;

/**
 * Acceso en vivo (G03b): escucha la señal de la propia persona
 * (`panel_access_signals`, por Realtime) y, cuando la base avisa que sus
 * permisos cambiaron, vuelve a preguntar `my_permissions`. El menú y las
 * pestañas cambian al instante; si la pantalla actual se cerró, la lleva a
 * la primera que sí abre. También vuelve a preguntar al confirmarse el canal
 * (por si algo cambió mientras se conectaba), cuando un rol o un permiso
 * temporal vence por reloj y al volver a la pestaña; sin canal, sondea.
 * Solo decide qué mostrar: la base sigue validando cada lectura y cada acción.
 */
export default function PanelAccessWatcher({
  userId,
  nextChangeAt,
}: {
  userId: string;
  nextChangeAt: string | null;
}) {
  const router = useRouter();
  const pathname = usePathname();
  const t = useTranslations("admin.access");
  const { access } = usePanelAccess();
  const update = usePanelAccessUpdate();
  // En una ref para que la suscripción no se rehaga en cada render.
  const latest = useRef({ access, pathname, update, t, nextChangeAt });
  useEffect(() => {
    latest.current = { access, pathname, update, t, nextChangeAt };
  });

  useEffect(() => {
    let disposed = false;
    let attempt = 0;
    let stop: (() => void) | null = null;
    let poll: ReturnType<typeof setInterval> | null = null;
    let timer: ReturnType<typeof setTimeout> | null = null;
    let retry: ReturnType<typeof setTimeout> | null = null;

    const apply = (next: PanelAccess) => {
      const now = latest.current;
      if (sameAccess(now.access, next)) return;
      now.update(next);
      const to = routeAfterAccessChange(next, now.pathname);
      if (to && to !== now.pathname) {
        toast.info(now.t("lost"));
        router.replace(to);
      } else {
        toast.info(now.t("changed"));
        router.refresh();
      }
    };

    const schedule = (at: string | null) => {
      if (timer) clearTimeout(timer);
      timer = null;
      if (!at) return;
      const wait = Date.parse(at) - Date.now();
      if (!Number.isFinite(wait)) return;
      timer = setTimeout(
        () => void refetch(),
        Math.min(MAX_TIMER_MS, Math.max(MIN_TIMER_MS, wait))
      );
    };

    async function refetch() {
      if (disposed) return;
      const reply = await fetchMyPermissions();
      if (disposed || reply.kind === "failed") return;
      if (reply.kind === "forbidden") {
        router.replace(PANEL_LOGIN);
        return;
      }
      apply(reply.access);
      schedule(reply.nextChangeAt);
    }

    const stopPoll = () => {
      if (poll) clearInterval(poll);
      poll = null;
    };

    const subscribe = () => {
      if (disposed) return;
      stop?.();
      stop = null;
      attempt += 1;
      void watchAccessSignal(
        userId,
        attempt,
        () => void refetch(),
        (connected) => {
          if (disposed) return;
          // Al confirmarse el canal (o al fallar) se pregunta de nuevo: lo
          // que haya cambiado mientras tanto no se pierde.
          void refetch();
          if (connected) {
            stopPoll();
            return;
          }
          if (!poll) poll = setInterval(() => void refetch(), POLL_MS);
          if (retry) clearTimeout(retry);
          retry = setTimeout(subscribe, RETRY_MS);
        }
      ).then((unsubscribe) => {
        if (disposed) unsubscribe();
        else stop = unsubscribe;
      });
    };

    const onVisible = () => {
      if (document.visibilityState === "visible") void refetch();
    };
    document.addEventListener("visibilitychange", onVisible);
    schedule(latest.current.nextChangeAt);
    retry = setTimeout(subscribe, SUBSCRIBE_DELAY_MS);

    return () => {
      disposed = true;
      document.removeEventListener("visibilitychange", onVisible);
      if (timer) clearTimeout(timer);
      if (retry) clearTimeout(retry);
      stopPoll();
      stop?.();
    };
  }, [userId, router]);

  return null;
}
