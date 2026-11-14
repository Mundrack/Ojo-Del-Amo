import { env, pipeline, Tensor } from "@huggingface/transformers";
import type { StepRunner } from "./index.ts";
import type { TranslationStep } from "./pairs.ts";

/**
 * Motor real de traducción (H10): transformers.js sobre ONNX Runtime. Es el
 * `runStep` de `translateTexts`. Corre en dos sitios con el mismo código:
 * el Web Worker del panel (modelos en la caché del navegador, runtime WASM
 * servido desde `/ort/`) y los scripts de Node (modelos en
 * `node_modules/.cache`). Los modelos se descargan de Hugging Face la
 * primera vez y después se reutilizan.
 *
 * A los modelos Opus no se les pasa ninguna opción de generación: probado
 * con el modelo real, cualquier opción (`max_new_tokens`,
 * `no_repeat_ngram_size`) hace que ignoren el fin de oración y sigan con
 * basura. Lo que sí se corrige es el remate de puntos, en `index.ts`.
 */
export interface EngineProgress {
  model: string;
  status: string;
  file?: string;
  /** 0–100 mientras descarga. */
  progress?: number;
}

export interface EngineOptions {
  /** Node: carpeta de caché de modelos. En el navegador se ignora. */
  cacheDir?: string;
  /** Navegador: de dónde cargar el runtime ONNX (`/ort/`). */
  wasmPaths?: string;
  device?: "wasm" | "webgpu" | "cpu";
  onProgress?: (info: EngineProgress) => void;
}

/**
 * Un texto por llamada. Probado con los modelos reales: en un lote con
 * relleno (padding) los textos cortos degeneran («au feu lent.,,,,,,,»,
 * «Bebidas» → una frase sobre pesca) y uno a uno salen limpios; en CPU el
 * lote tampoco acelera.
 */
const MODEL_BATCH = 1;
const DTYPE = "q8";

type Translator = Awaited<ReturnType<typeof pipeline<"translation">>>;
interface ProgressEvent {
  status: string;
  file?: string;
  progress?: number;
}

function isTranslationRow(value: unknown): value is { translation_text: string } {
  return (
    typeof value === "object" &&
    value !== null &&
    typeof (value as { translation_text?: unknown }).translation_text === "string"
  );
}

/** La salida del pipeline llega como objeto o lista (anidada); se aplana. */
function texts(output: unknown): string[] {
  if (Array.isArray(output)) return output.flatMap(texts);
  if (isTranslationRow(output)) return [output.translation_text];
  return [];
}

/**
 * Opus multilingüe (en-ROMANCE): el tokenizador de transformers.js parte la
 * ficha `>>pt_BR<<` en trozos y el modelo no entiende a qué idioma ir. Se
 * tokeniza el texto y se antepone el id de la ficha a mano.
 */
async function translateWithLangToken(
  pipe: Translator,
  langToken: string,
  inputs: string[]
): Promise<string[]> {
  const tokenId = pipe.tokenizer.get_vocab().get(langToken);
  if (tokenId === undefined)
    throw new Error(`El modelo no conoce la ficha ${langToken}.`);
  const out: string[] = [];
  for (const text of inputs) {
    const encoded = pipe.tokenizer(text);
    const ids = [tokenId, ...Array.from(encoded.input_ids.data as BigInt64Array, Number)];
    const shape = [1, ids.length];
    const input_ids = new Tensor("int64", BigInt64Array.from(ids, BigInt), shape);
    const attention_mask = new Tensor(
      "int64",
      BigInt64Array.from(ids, () => 1n),
      shape
    );
    const generated = await pipe.model.generate({ input_ids, attention_mask });
    out.push(
      pipe.tokenizer.batch_decode(generated as Tensor, {
        skip_special_tokens: true,
      })[0] ?? ""
    );
  }
  return out;
}

export interface Runner {
  run: StepRunner;
  dispose: () => Promise<void>;
}

/** Motor de traducción local (transformers.js) con su caché y las rutas de WASM. */
export function createRunner(options: EngineOptions = {}): Runner {
  if (options.cacheDir) env.cacheDir = options.cacheDir;
  // Sin esto, en el navegador intenta primero `/models/...` y falla con 404.
  env.allowLocalModels = false;
  if (options.wasmPaths && env.backends.onnx.wasm) {
    env.backends.onnx.wasm.wasmPaths = options.wasmPaths;
  }
  const models = new Map<string, Promise<Translator>>();

  function load(step: TranslationStep): Promise<Translator> {
    let loading = models.get(step.model);
    if (!loading) {
      loading = pipeline("translation", step.model, {
        dtype: DTYPE,
        ...(options.device ? { device: options.device } : {}),
        progress_callback: (p: ProgressEvent) =>
          options.onProgress?.({
            model: step.model,
            status: p.status,
            file: p.file,
            progress: p.progress,
          }),
      });
      models.set(step.model, loading);
    }
    return loading;
  }

  const run: StepRunner = async (inputs, step) => {
    const model = await load(step);
    if (step.langToken) return translateWithLangToken(model, step.langToken, inputs);
    const out: string[] = [];
    for (let i = 0; i < inputs.length; i += MODEL_BATCH) {
      const chunk = inputs.slice(i, i + MODEL_BATCH);
      const rows = texts(await model(chunk));
      if (rows.length !== chunk.length) {
        throw new Error(
          `${step.model} devolvió ${rows.length} textos para ${chunk.length}.`
        );
      }
      out.push(...rows);
    }
    return out;
  };

  return {
    run,
    dispose: async () => {
      for (const loading of models.values()) await (await loading).dispose();
      models.clear();
    },
  };
}
