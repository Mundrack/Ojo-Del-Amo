import type { APIRequestContext } from "@playwright/test";

/** Un paso que devuelve algo que cambió la prueba, con el `request` del afterEach. */
export type UndoStep = (request: APIRequestContext) => Promise<unknown>;

/** La lista de pasos de una prueba: se anotan al cambiar algo y se corren al final. */
export interface UndoList {
  /** Anota un paso; corre antes que los anotados antes que él. */
  push: (step: UndoStep) => void;
  /** Corre todos los pasos, del último al primero, y deja la lista vacía. */
  run: (request: APIRequestContext) => Promise<void>;
}

/**
 * Lote 6 (r4): lo que una prueba cambió del estado global de la base (un
 * módulo, una forma de pago, la ficha del negocio, la facturación de prueba)
 * o sembró, y cómo devolverlo. La prueba anota cada paso apenas cambia algo y
 * el spec los corre en `test.afterEach`, que Playwright corre también cuando
 * la prueba se pasa de tiempo, con su propio tope y antes de cerrar el
 * `request`. Un `finally` del cuerpo ya no alcanza entonces: corre cuando el
 * `request` ya está cerrado (corrida 1 del 4-nov, competencia-perfil). Los
 * pasos corren todos aunque uno falle y al final se falla con los errores
 * juntos, para que la limpieza que no pasó se vea.
 */
export function undoList(): UndoList {
  const steps: UndoStep[] = [];
  return {
    push(step) {
      steps.push(step);
    },
    async run(request) {
      const errors: string[] = [];
      for (let step = steps.pop(); step; step = steps.pop()) {
        try {
          await step(request);
        } catch (error) {
          errors.push(error instanceof Error ? error.message : String(error));
        }
      }
      if (errors.length)
        throw new Error(
          `No se devolvió todo lo que cambió la prueba:\n${errors.join("\n")}`
        );
    },
  };
}
