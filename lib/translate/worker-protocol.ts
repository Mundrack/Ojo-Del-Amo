import type { EngineProgress } from "./engine.ts";
import type { TranslationResult } from "./index.ts";

/**
 * Mensajes entre el panel y el Web Worker de traducción (H10). Solo tipos:
 * los importan el worker y el hook sin arrastrar el motor al hilo principal.
 */
export interface WorkerRequest {
  id: number;
  texts: string[];
  locale: string;
}

export type WorkerMessage =
  | { id: number; type: "model"; info: EngineProgress }
  | { id: number; type: "progress"; done: number; total: number }
  | { id: number; type: "result"; results: TranslationResult[] }
  | { id: number; type: "error"; message: string };
