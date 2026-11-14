"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import { usePathname, useRouter } from "next/navigation";
import { canTranslateHere, readDeviceSignals } from "@/lib/translate/device";
import type {
  QueueOutcome,
  QueueProgress,
  QueueSummary,
} from "@/lib/translate/dish-queue";
import {
  DISH_TRANSLATION_LOCK,
  runExclusive,
  type TabLocks,
} from "@/lib/translate/tab-lock";
import { useTranslator } from "@/lib/translate/use-translator";
import type { TranslationEngine } from "@/lib/translation-queue-pure";
import { logError } from "@/lib/log";
import DishTranslationStatus from "./DishTranslationStatus";

/**
 * El traductor de platos del panel (fila 2.4, docs/20). Vive en el layout del
 * panel para que haya un solo Web Worker por pestaña (cada modelo ocupa
 * cientos de MB) y para que siga trabajando aunque el dueño cambie de
 * pantalla; entre pestañas, un candado (`tab-lock.ts`) deja traducir a una
 * sola. Hace dos cosas:
 *
 *   · Al guardar un plato en una computadora, lo encola y lo traduce
 *     (`afterSave`); en un celular devuelve «deferred» y el plato queda
 *     pendiente en la base.
 *   · Al abrir el panel en una computadora, cuando el navegador queda libre,
 *     traduce los platos que quedaron pendientes, con un aviso discreto.
 *
 * Configuración → Idiomas y «Reintentar» usan `translateNow`, que traduce
 * aunque el equipo no sea una computadora y reintenta lo que el modelo no
 * pudo (lo pide el dueño a propósito). Al terminar refresca solo Menú e
 * Idiomas: un refresco en otra pantalla podía pisar un formulario abierto.
 */
export type DishTranslationState =
  | QueueOutcome
  | ({ phase: "working" } & QueueProgress)
  | { phase: "error"; dish: string; retry: string[] };

export interface DishTranslationActions {
  /**
   * Tras guardar un plato: lo traduce aquí, queda pendiente para la PC o,
   * con la traducción en el servidor encendida (B7.8), lo traduce el servidor.
   */
  afterSave(id: string): "queued" | "deferred" | "server";
  /** Traduce estos platos ya (a pedido; también reintenta lo que el modelo no pudo). */
  translateNow(ids: string[]): void;
}

export interface DishTranslationApi extends DishTranslationActions {
  state: DishTranslationState;
}

// Dos contextos (revisión TR-13): las acciones no cambian y los ~60 editores
// de Menú no se vuelven a dibujar con cada avance del traductor.
const ActionsContext = createContext<DishTranslationActions>({
  afterSave: () => "deferred",
  translateNow: () => undefined,
});
const StateContext = createContext<DishTranslationState>({ phase: "idle" });

/** Las acciones del traductor; fuera del panel, unas que no hacen nada. */
export function useDishTranslationActions(): DishTranslationActions {
  return useContext(ActionsContext);
}

/** Las acciones y el estado del traductor (Configuración → Idiomas). */
export function useDishTranslation(): DishTranslationApi {
  return { ...useContext(ActionsContext), state: useContext(StateContext) };
}

/** Espera a que el navegador quede libre para no competir con la pantalla. */
const IDLE_TIMEOUT_MS = 5000;
/** Cuánto se ve «traducciones guardadas» antes de esconderse. */
const DONE_VISIBLE_MS = 4000;
/** Las pantallas que muestran el estado de traducción de los platos. */
const REFRESH_PATHS = ["/admin/menu", "/admin/configuracion/idiomas"];

/**
 * La cola, los servicios y las reglas se cargan al primer uso: este proveedor
 * está en todas las pantallas del panel y no debe sumar su JavaScript inicial
 * (presupuesto de H33). Casi siempre no hay nada pendiente.
 */
async function loadQueue() {
  const [queue, services, translate] = await Promise.all([
    import("@/lib/translate/dish-queue"),
    import("@/lib/services/menu").then((menu) => ({
      list: menu.listPendingDishTranslations,
      load: menu.loadDishForTranslation,
      save: menu.saveDishTranslations,
    })),
    import("@/lib/translate"),
  ]);
  return { queue, services, locales: translate.translatableLocales() };
}

function deviceCanTranslate(): boolean {
  return (
    typeof navigator !== "undefined" && canTranslateHere(readDeviceSignals(navigator))
  );
}

function tabLocks(): TabLocks | undefined {
  return typeof navigator !== "undefined" ? navigator.locks : undefined;
}

function whenIdle(run: () => void): () => void {
  if (typeof window.requestIdleCallback === "function") {
    const handle = window.requestIdleCallback(run, { timeout: IDLE_TIMEOUT_MS });
    return () => window.cancelIdleCallback(handle);
  }
  const handle = window.setTimeout(run, IDLE_TIMEOUT_MS);
  return () => window.clearTimeout(handle);
}

/** Proveedor del traductor de platos; `enabled` solo para quien edita la carta. */
export default function DishTranslationProvider({
  enabled,
  translationEngine = "browser_free",
  children,
}: {
  enabled: boolean;
  /** B7.8: con «ai» traduce el servidor y aquí no se traduce nada solo. */
  translationEngine?: TranslationEngine;
  children: React.ReactNode;
}) {
  const router = useRouter();
  const pathname = usePathname();
  const { translate, status: engine } = useTranslator();
  const [state, setState] = useState<DishTranslationState>({ phase: "idle" });
  /** El dueño cerró el aviso mientras se traducía: vuelve al terminar. */
  const [hidden, setHidden] = useState(false);
  /** Ids por traducir; `true` = reintentar también lo que el modelo no pudo. */
  const queueRef = useRef(new Map<string, boolean>());
  const runningRef = useRef(false);
  const wantPendingRef = useRef(false);
  const pathnameRef = useRef(pathname);
  useEffect(() => {
    pathnameRef.current = pathname;
  }, [pathname]);

  const enqueue = useCallback((ids: readonly string[], retryFailed: boolean) => {
    for (const id of ids)
      queueRef.current.set(id, retryFailed || !!queueRef.current.get(id));
  }, []);

  const drain = useCallback(async () => {
    if (runningRef.current) return;
    runningRef.current = true;
    let mod: Awaited<ReturnType<typeof loadQueue>> | null = null;
    let total: QueueSummary | null = null;
    const finish = (next: DishTranslationState) => {
      setHidden(false);
      setState(next);
      const here = pathnameRef.current ?? "";
      if ((total?.saved ?? 0) > 0 && REFRESH_PATHS.some((p) => here.startsWith(p)))
        router.refresh();
    };
    try {
      mod = await loadQueue();
      const { queue, services, locales } = mod;
      total = queue.emptySummary();
      // La pasada sola no espera a otra pestaña: si ya traduce, no hace nada.
      const onlyPending = queueRef.current.size === 0;
      await runExclusive(
        tabLocks(),
        DISH_TRANSLATION_LOCK,
        { ifAvailable: onlyPending },
        async () => {
          for (;;) {
            if (wantPendingRef.current) {
              wantPendingRef.current = false;
              enqueue(await services.list(), false);
            }
            if (queueRef.current.size === 0) break;
            const batch = queueRef.current;
            queueRef.current = new Map();
            const summary = await queue.runDishQueue(
              [...batch.keys()],
              locales,
              {
                load: services.load,
                save: services.save,
                translate: async (texts, locale) =>
                  (await translate(texts, locale)).map((r) => r.text),
                onProgress: (progress) => setState({ phase: "working", ...progress }),
              },
              { retryFailed: new Set([...batch].filter(([, r]) => r).map(([id]) => id)) }
            );
            total = queue.addSummaries(total ?? queue.emptySummary(), summary);
          }
        }
      );
      wantPendingRef.current = false;
      finish(queue.queueOutcome(total));
    } catch (error) {
      logError("menu.traduccion", error);
      const failed = mod && error instanceof mod.queue.DishQueueError ? error : null;
      // El mensaje del motor es técnico (C6): queda en el registro, no en pantalla.
      finish({
        phase: "error",
        dish: failed?.dish ?? "",
        retry: [...new Set([...(failed?.remaining ?? []), ...queueRef.current.keys()])],
      });
      queueRef.current = new Map();
      wantPendingRef.current = false;
    } finally {
      runningRef.current = false;
      // Un guardado que llegó mientras la cola cerraba no se queda esperando.
      if (queueRef.current.size > 0) queueMicrotask(() => void drainRef.current());
    }
  }, [enqueue, router, translate]);

  const translateNow = useCallback(
    (ids: string[]) => {
      if (!enabled || ids.length === 0) return;
      enqueue(ids, true);
      void drain();
    },
    [drain, enabled, enqueue]
  );

  const afterSave = useCallback(
    (id: string): "queued" | "deferred" | "server" => {
      if (enabled && translationEngine === "ai") return "server";
      if (!enabled || !deviceCanTranslate()) return "deferred";
      enqueue([id], false);
      void drain();
      return "queued";
    },
    [drain, enabled, enqueue, translationEngine]
  );

  // Al abrir el panel en una computadora: los platos que quedaron pendientes
  // (guardados desde el celular, o una traducción que se cortó). Una sola vez
  // por apertura: el efecto no depende de la identidad de `drain`.
  const drainRef = useRef(drain);
  useEffect(() => {
    drainRef.current = drain;
  }, [drain]);
  useEffect(() => {
    if (!enabled || translationEngine === "ai" || !deviceCanTranslate()) return;
    return whenIdle(() => {
      wantPendingRef.current = true;
      void drainRef.current();
    });
  }, [enabled, translationEngine]);

  useEffect(() => {
    if (state.phase !== "done") return;
    const handle = window.setTimeout(() => setState({ phase: "idle" }), DONE_VISIBLE_MS);
    return () => window.clearTimeout(handle);
  }, [state.phase]);

  const actions = useMemo(() => ({ afterSave, translateNow }), [afterSave, translateNow]);
  const shown: DishTranslationState =
    hidden && state.phase === "working" ? { phase: "idle" } : state;

  return (
    <ActionsContext.Provider value={actions}>
      <StateContext.Provider value={state}>
        {children}
        <DishTranslationStatus
          state={shown}
          engine={engine}
          onRetry={() =>
            (state.phase === "error" || state.phase === "failed") &&
            translateNow(state.retry)
          }
          onDismiss={() =>
            state.phase === "working" ? setHidden(true) : setState({ phase: "idle" })
          }
        />
      </StateContext.Provider>
    </ActionsContext.Provider>
  );
}
