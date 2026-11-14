import { createRunner } from "./engine.ts";
import { translateTexts } from "./index.ts";
import type { WorkerMessage, WorkerRequest } from "./worker-protocol.ts";

/**
 * Web Worker de traducción del panel (H10). Vive fuera del hilo principal
 * para que el panel siga respondiendo mientras el modelo trabaja. Carga el
 * runtime ONNX desde `/ort/` (mismo origen) y los modelos desde Hugging
 * Face, que el navegador deja en su caché. Una petición a la vez.
 */
const ORT_PATH = "/ort/";

let currentId = 0;
const send = (message: WorkerMessage) => postMessage(message);

const runner = createRunner({
  wasmPaths: ORT_PATH,
  onProgress: (info) => send({ id: currentId, type: "model", info }),
});

addEventListener("message", async (event: MessageEvent<WorkerRequest>) => {
  const { id, texts, locale } = event.data;
  currentId = id;
  try {
    const results = await translateTexts(texts, locale, {
      runStep: runner.run,
      onProgress: (done, total) => send({ id, type: "progress", done, total }),
    });
    send({ id, type: "result", results });
  } catch (error) {
    send({
      id,
      type: "error",
      message: error instanceof Error ? error.message : String(error),
    });
  }
});
