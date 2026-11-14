"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import type { TranslationResult } from "./index.ts";
import type { WorkerMessage, WorkerRequest } from "./worker-protocol.ts";

/**
 * Hook del panel para traducir en el navegador (H10): levanta el Web Worker
 * la primera vez que se usa, encola una petición y expone el estado (qué
 * modelo se descarga, cuánto va). Lo usa el traductor de platos del panel
 * (`DishTranslationProvider`, fila 2.4).
 *
 * Si el worker muere (no cargó su script, se cortó la red en la descarga) o
 * se queda callado más de `TRANSLATOR_STALL_MS`, lo pendiente se rechaza, el
 * worker se termina y el próximo pedido levanta uno nuevo: «Reintentar»
 * funciona sin recargar la página (revisión TR-04).
 */
export interface TranslatorStatus {
  phase: "idle" | "loading" | "translating";
  /** Modelo que se está descargando, si aplica. */
  model?: string;
  /** Porcentaje de descarga del archivo en curso (0–100). */
  percent?: number;
  done?: number;
  total?: number;
}

interface Pending {
  resolve: (results: TranslationResult[]) => void;
  reject: (error: Error) => void;
}

const PERCENT_DECIMALS = 0;
/**
 * Silencio máximo del worker con un pedido en curso. Durante la descarga
 * avisa el avance varias veces por segundo y al traducir avisa por texto;
 * dos minutos sin nada es un worker colgado.
 */
const TRANSLATOR_STALL_MS = 120_000;

/** Traductor del panel en un Web Worker, con su estado de carga. */
export function useTranslator() {
  const workerRef = useRef<Worker | null>(null);
  const pendingRef = useRef(new Map<number, Pending>());
  const nextIdRef = useRef(1);
  const watchdogRef = useRef<number | null>(null);
  const [status, setStatus] = useState<TranslatorStatus>({ phase: "idle" });

  const stopWatchdog = useCallback(() => {
    if (watchdogRef.current !== null) window.clearTimeout(watchdogRef.current);
    watchdogRef.current = null;
  }, []);

  /** Rechaza todo lo pendiente y tira el worker: el próximo pedido levanta otro. */
  const fail = useCallback(
    (error: Error) => {
      stopWatchdog();
      workerRef.current?.terminate();
      workerRef.current = null;
      for (const pending of pendingRef.current.values()) pending.reject(error);
      pendingRef.current.clear();
      setStatus({ phase: "idle" });
    },
    [stopWatchdog]
  );

  /** Vuelve a contar el silencio del worker mientras haya pedidos. */
  const armWatchdog = useCallback(() => {
    stopWatchdog();
    if (pendingRef.current.size === 0) return;
    watchdogRef.current = window.setTimeout(
      () => fail(new Error("translator-timeout")),
      TRANSLATOR_STALL_MS
    );
  }, [fail, stopWatchdog]);

  const onMessage = useCallback(
    (event: MessageEvent<WorkerMessage>) => {
      const message = event.data;
      switch (message.type) {
        case "model":
          if (message.info.status === "progress" || message.info.status === "initiate") {
            setStatus({
              phase: "loading",
              model: message.info.model,
              percent: Number((message.info.progress ?? 0).toFixed(PERCENT_DECIMALS)),
            });
          }
          armWatchdog();
          return;
        case "progress":
          setStatus({ phase: "translating", done: message.done, total: message.total });
          armWatchdog();
          return;
        case "result":
          pendingRef.current.get(message.id)?.resolve(message.results);
          break;
        case "error":
          pendingRef.current.get(message.id)?.reject(new Error(message.message));
          break;
      }
      pendingRef.current.delete(message.id);
      armWatchdog();
      if (pendingRef.current.size === 0) setStatus({ phase: "idle" });
    },
    [armWatchdog]
  );

  const getWorker = useCallback(() => {
    if (!workerRef.current) {
      // Worker clásico, no `type: "module"`: el arranque que genera Turbopack
      // carga sus trozos con importScripts, que no existe en un worker módulo
      // (en producción el worker moría al instante y el botón no hacía nada).
      const worker = new Worker(new URL("./worker.ts", import.meta.url));
      worker.onmessage = onMessage;
      worker.onerror = (event) => fail(new Error(event.message || "worker"));
      workerRef.current = worker;
    }
    return workerRef.current;
  }, [fail, onMessage]);

  const translate = useCallback(
    (texts: string[], locale: string) =>
      new Promise<TranslationResult[]>((resolve, reject) => {
        const id = nextIdRef.current++;
        pendingRef.current.set(id, { resolve, reject });
        setStatus({ phase: "translating", done: 0, total: texts.length });
        try {
          const request: WorkerRequest = { id, texts, locale };
          getWorker().postMessage(request);
          armWatchdog();
        } catch (error) {
          // Sin worker (CSP, navegador viejo): se rechaza ya, no queda colgado.
          pendingRef.current.delete(id);
          if (pendingRef.current.size === 0) setStatus({ phase: "idle" });
          reject(error instanceof Error ? error : new Error(String(error)));
        }
      }),
    [armWatchdog, getWorker]
  );

  useEffect(
    () => () => {
      stopWatchdog();
      workerRef.current?.terminate();
    },
    [stopWatchdog]
  );

  return { translate, status, busy: status.phase !== "idle" };
}
