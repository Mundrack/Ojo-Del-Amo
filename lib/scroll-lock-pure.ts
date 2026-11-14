/**
 * Bloqueo del desplazamiento del fondo mientras hay una ventana abierta
 * (fila 2.1 del plan de la fase 2, docs/07). Sin DOM ni React: lo usa
 * `useScrollLock` (`lib/use-scroll-lock.ts`) con el documento real y las
 * pruebas con un doble.
 *
 * - Funciona en el iPhone: Safari no siempre respeta `overflow: hidden` en el
 *   `body`, así que el `body` queda fijo (`position: fixed`) corrido hacia
 *   arriba lo que estaba desplazado, y al liberar se vuelve a esa posición.
 * - No rompe lo pegado (`position: sticky`, como el carrito de escritorio): el
 *   `overflow: hidden` va solo en el `<html>`. Si fuera también en el `body`,
 *   el `body` pasaría a ser la caja de desplazamiento de lo pegado y eso
 *   saltaría fuera de la pantalla mientras la ventana está abierta.
 * - Sin salto en la PC: si la página mostraba una barra de desplazamiento,
 *   su lugar queda reservado (`scrollbar-gutter: stable`).
 * - Ventanas anidadas (un cuadro de confirmación sobre otra ventana): un
 *   contador; el fondo se libera cuando se cierra la última.
 * - Si la ruta cambió mientras estaba bloqueado (un enlace dentro de la
 *   ventana), no vuelve a la altura vieja: la página nueva se queda arriba.
 */

/** Lo que el bloqueo usa de un `CSSStyleDeclaration` (las pruebas pasan un doble). */
export interface StyleLike {
  getPropertyValue(name: string): string;
  setProperty(name: string, value: string): void;
}

/** El documento visto por el bloqueo: `<html>`, `<body>` y el desplazamiento. */
export interface ScrollLockEnv {
  root: { style: StyleLike };
  body: { style: StyleLike };
  /** Cuánto está desplazada la página hacia abajo, en px. */
  scrollY(): number;
  /** Vuelve a `y` px sin animación (el `<html>` tiene `scroll-behavior: smooth`). */
  scrollTo(y: number): void;
  /** true si la página muestra una barra de desplazamiento que ocupa lugar. */
  hasScrollbar(): boolean;
  /** La ruta que se ve (`location.pathname`): si cambia, la altura guardada ya no sirve. */
  route(): string;
}

/** Bloqueo compartido por todas las ventanas de un documento. */
export interface ScrollLock {
  /** Bloquea el fondo y devuelve la función que lo libera (repetirla no hace nada). */
  lock(): () => void;
  /** Cuántas ventanas lo tienen bloqueado ahora. */
  count(): number;
  /**
   * La próxima liberación no vuelve a la altura guardada: la página queda
   * arriba. Lo llama un enlace que abre otra página y cierra la ventana al
   * tocarlo, antes de que la ruta cambie (el cajón del panel).
   */
  forget(): void;
}

const ROOT_PROPS = ["overflow", "scrollbar-gutter"] as const;
const BODY_PROPS = ["position", "top", "left", "right", "width"] as const;

type Snapshot = Record<string, string>;

function snapshot(style: StyleLike, props: readonly string[]): Snapshot {
  return Object.fromEntries(props.map((p) => [p, style.getPropertyValue(p)]));
}

/** Devuelve cada propiedad a lo que tenía; un valor vacío la quita del estilo en línea. */
function restore(style: StyleLike, saved: Snapshot) {
  for (const [prop, value] of Object.entries(saved)) style.setProperty(prop, value);
}

/**
 * Crea el bloqueo de un documento. La primera ventana que llama a `lock()`
 * guarda los estilos en línea de `<html>` y `<body>`, la posición y la ruta;
 * la última que libera devuelve los estilos tal cual y, si la ruta es la
 * misma, vuelve a esa posición.
 */
export function createScrollLock(env: ScrollLockEnv): ScrollLock {
  let holders = 0;
  let saved: { y: number; route: string | null; root: Snapshot; body: Snapshot } | null =
    null;

  function apply() {
    const y = env.scrollY();
    saved = {
      y,
      route: env.route(),
      root: snapshot(env.root.style, ROOT_PROPS),
      body: snapshot(env.body.style, BODY_PROPS),
    };
    if (env.hasScrollbar()) env.root.style.setProperty("scrollbar-gutter", "stable");
    env.root.style.setProperty("overflow", "hidden");
    const body = env.body.style;
    body.setProperty("position", "fixed");
    body.setProperty("top", `${-y}px`);
    body.setProperty("left", "0px");
    body.setProperty("right", "0px");
    body.setProperty("width", "100%");
  }

  function release() {
    if (!saved) return;
    const { y, route, root, body } = saved;
    saved = null;
    restore(env.root.style, root);
    restore(env.body.style, body);
    // Con el body fijo la página no tenía nada que desplazar: ya está arriba,
    // que es donde debe abrir una página nueva (o una olvidada con `forget`).
    if (route !== null && env.route() === route) env.scrollTo(y);
  }

  return {
    lock() {
      holders += 1;
      if (holders === 1) apply();
      let released = false;
      return () => {
        if (released) return;
        released = true;
        holders -= 1;
        if (holders === 0) release();
      };
    },
    count: () => holders,
    forget() {
      if (saved) saved.route = null;
    },
  };
}
