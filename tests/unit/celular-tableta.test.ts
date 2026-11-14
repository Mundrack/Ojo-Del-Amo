import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { createScrollLock, type StyleLike } from "@/lib/scroll-lock-pure";
import { isEditingField } from "@/lib/editing-field-pure";
import {
  BREAKPOINT_REM,
  hiddenFromQuery,
  mustCloseOnResize,
  shownWhileOpen,
  type Breakpoint,
} from "@/lib/breakpoints-pure";
import { overflowsSideways, SIDE_SCROLL_ROUNDING_PX } from "@/lib/table-scroll-pure";

/**
 * Fila 2.1 del plan de la fase 2 (celular y tableta, docs/07): el bloqueo del
 * fondo de las ventanas, los cortes de ancho que cierran una ventana
 * escondida, cuándo la caja de una tabla se desliza, qué campo aparta la
 * barra «Abrir pedido» y guardias sobre el código (toda ventana bloquea el
 * fondo y lo libera si el ancho la esconde, todo enlace del cajón lo cierra,
 * toda tabla del panel se desliza de lado y las medidas de toque existen en
 * globals.css).
 */

/**
 * D107.2: lo que `globals.css` resta al corte para decir «por debajo» con
 * `max-width` (47.98rem, 63.98rem), como hace Tailwind con `max-md:`. La app
 * no lo usa: es el valor con que esta prueba compara los cortes de la hoja.
 */
const BELOW_GAP_REM = 0.02;

/** La media query de «por debajo del corte», escrita como en `globals.css`. */
function belowQuery(breakpoint: Breakpoint): string {
  return `(max-width: ${BREAKPOINT_REM[breakpoint] - BELOW_GAP_REM}rem)`;
}

/** Doble de `CSSStyleDeclaration`: un estilo en línea vacío que se puede leer. */
function fakeStyle(initial: Record<string, string> = {}): StyleLike & {
  values: Map<string, string>;
} {
  const values = new Map(Object.entries(initial));
  return {
    values,
    getPropertyValue: (name) => values.get(name) ?? "",
    setProperty: (name, value) => {
      if (value === "") values.delete(name);
      else values.set(name, value);
    },
  };
}

function fakeDocument({
  y = 0,
  scrollbar = false,
  body = {} as Record<string, string>,
  route = "/pedido",
}) {
  const root = { style: fakeStyle() };
  const page = { style: fakeStyle(body) };
  const scrolls: number[] = [];
  let current = y;
  let path = route;
  const lock = createScrollLock({
    root,
    body: page,
    scrollY: () => current,
    scrollTo: (to) => {
      scrolls.push(to);
      current = to;
    },
    hasScrollbar: () => scrollbar,
    route: () => path,
  });
  const navigate = (to: string) => {
    path = to;
  };
  return { lock, root: root.style.values, body: page.style.values, scrolls, navigate };
}

describe("bloqueo del fondo de las ventanas (useScrollLock)", () => {
  it("fija el body donde estaba la página y lo devuelve al cerrar", () => {
    const d = fakeDocument({ y: 640 });
    const release = d.lock.lock();
    expect(d.root.get("overflow")).toBe("hidden");
    expect(d.body.get("position")).toBe("fixed");
    expect(d.body.get("top")).toBe("-640px");
    expect(d.body.get("width")).toBe("100%");
    expect(d.lock.count()).toBe(1);
    release();
    expect(d.lock.count()).toBe(0);
    expect([...d.root.keys()]).toEqual([]);
    expect([...d.body.keys()]).toEqual([]);
    // Vuelve a la misma altura, sin animación (la hace el entorno real).
    expect(d.scrolls).toEqual([640]);
  });

  it("en la cima no deja un top raro", () => {
    const d = fakeDocument({ y: 0 });
    d.lock.lock();
    expect(d.body.get("top")).toBe("0px");
  });

  it("con ventanas anidadas, el fondo se libera al cerrar la última", () => {
    const d = fakeDocument({ y: 300 });
    const outer = d.lock.lock();
    const inner = d.lock.lock();
    expect(d.lock.count()).toBe(2);
    inner();
    expect(d.body.get("position")).toBe("fixed");
    expect(d.scrolls).toEqual([]);
    outer();
    expect(d.body.get("position")).toBeUndefined();
    expect(d.scrolls).toEqual([300]);
  });

  it("liberar dos veces no descuenta otra ventana", () => {
    const d = fakeDocument({ y: 120 });
    const first = d.lock.lock();
    const second = d.lock.lock();
    first();
    first();
    expect(d.lock.count()).toBe(1);
    expect(d.body.get("position")).toBe("fixed");
    second();
    expect(d.lock.count()).toBe(0);
  });

  it("guarda el lugar de la barra de desplazamiento solo si la había (sin salto en la PC)", () => {
    const withBar = fakeDocument({ scrollbar: true });
    withBar.lock.lock();
    expect(withBar.root.get("scrollbar-gutter")).toBe("stable");
    const without = fakeDocument({ scrollbar: false });
    without.lock.lock();
    expect(without.root.get("scrollbar-gutter")).toBeUndefined();
  });

  it("devuelve los estilos en línea que el body ya tenía", () => {
    const d = fakeDocument({ y: 50, body: { top: "4px", width: "50%" } });
    const release = d.lock.lock();
    expect(d.body.get("top")).toBe("-50px");
    release();
    expect(d.body.get("top")).toBe("4px");
    expect(d.body.get("width")).toBe("50%");
    expect(d.body.get("position")).toBeUndefined();
  });

  it("no toca el overflow del body: lo pegado (el carrito de escritorio) sigue pegado", () => {
    // Con overflow en el html y en el body, el body pasa a ser la caja de
    // desplazamiento de lo `sticky` y el carrito salta fuera de la pantalla.
    const d = fakeDocument({ y: 1500, body: { overflow: "auto" } });
    const release = d.lock.lock();
    expect(d.root.get("overflow")).toBe("hidden");
    expect(d.body.get("overflow")).toBe("auto");
    release();
    expect(d.body.get("overflow")).toBe("auto");
    const clean = fakeDocument({ y: 1500 });
    clean.lock.lock();
    expect(clean.body.has("overflow")).toBe(false);
  });

  it("si un enlace de la ventana cambió de página, no vuelve a la altura de la anterior", () => {
    const d = fakeDocument({ y: 600, route: "/admin/ordenes" });
    const release = d.lock.lock();
    d.navigate("/admin/mi-ficha");
    release();
    expect(d.body.get("position")).toBeUndefined();
    expect(d.scrolls).toEqual([]);
  });

  it("un enlace que cierra la ventana antes de cambiar de página la deja arriba (forget)", () => {
    const d = fakeDocument({ y: 400, route: "/admin/ordenes" });
    const release = d.lock.lock();
    d.lock.forget();
    release();
    expect(d.body.get("position")).toBeUndefined();
    expect(d.scrolls).toEqual([]);
    // Lo olvidado no se arrastra: la ventana siguiente vuelve a guardar su altura.
    const again = d.lock.lock();
    again();
    expect(d.scrolls).toEqual([400]);
  });

  it("con la misma página (o de vuelta a ella), sí vuelve a donde estaba", () => {
    const d = fakeDocument({ y: 600, route: "/" });
    const release = d.lock.lock();
    d.navigate("/menu");
    d.navigate("/");
    release();
    expect(d.scrolls).toEqual([600]);
  });

  it("se puede volver a bloquear después de liberar", () => {
    const d = fakeDocument({ y: 10 });
    d.lock.lock()();
    const again = d.lock.lock();
    expect(d.body.get("position")).toBe("fixed");
    again();
    expect(d.scrolls).toEqual([10, 10]);
  });
});

describe("ventanas que el ancho esconde (md:hidden, lg:hidden)", () => {
  it("las media queries son las de Tailwind: se cumplen justo donde la clase esconde", () => {
    expect(hiddenFromQuery("md")).toBe("(min-width: 48rem)");
    expect(hiddenFromQuery("lg")).toBe("(min-width: 64rem)");
    expect(BREAKPOINT_REM).toEqual({ md: 48, lg: 64 });
  });

  it("globals.css usa los mismos cortes para «por debajo» (el toque)", () => {
    const css = readFileSync("app/globals.css", "utf8");
    expect(belowQuery("md")).toBe("(max-width: 47.98rem)");
    expect(belowQuery("lg")).toBe("(max-width: 63.98rem)");
    // 6.1: la barra «Abrir pedido» (el corte lg en CSS) se fue con el flujo viejo.
    expect(css).toContain(`screen and ${belowQuery("md")}`);
  });

  it.each([
    [false, false, false, false],
    [true, false, true, false],
    [true, true, false, true],
    [false, true, false, false],
  ])(
    "abierta=%s, escondida=%s → bloquea=%s, se cierra=%s",
    (open, hidden, locks, closes) => {
      expect(shownWhileOpen(open, hidden)).toBe(locks);
      expect(mustCloseOnResize(open, hidden)).toBe(closes);
    }
  );
});

describe("caja de una tabla del panel (TableScroll)", () => {
  it("solo se desliza (y se enfoca) si la tabla no cabe", () => {
    expect(overflowsSideways(800, 400)).toBe(true);
    expect(overflowsSideways(400, 400)).toBe(false);
    expect(overflowsSideways(400 + SIDE_SCROLL_ROUNDING_PX, 400)).toBe(false);
    expect(overflowsSideways(400 + SIDE_SCROLL_ROUNDING_PX + 1, 400)).toBe(true);
  });
});

describe("campos que abren el teclado o la rueda del celular", () => {
  it.each([
    ["INPUT", null, true],
    ["INPUT", "text", true],
    ["input", "tel", true],
    ["INPUT", "email", true],
    ["INPUT", "date", true],
    ["INPUT", "NUMBER", true],
    ["TEXTAREA", null, true],
    ["SELECT", null, true],
    ["INPUT", "checkbox", false],
    ["INPUT", "radio", false],
    ["INPUT", "file", false],
    ["INPUT", "submit", false],
    ["BUTTON", null, false],
    ["A", null, false],
    ["DIV", null, false],
  ])("%s type=%s → %s", (tag, type, expected) => {
    expect(isEditingField(tag, type)).toBe(expected);
  });
});

function walk(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walk(p, out);
    else if (p.endsWith(".tsx")) out.push(p);
  }
  return out;
}
const SOURCES = [...walk("app"), ...walk("components")];
const normal = (p: string) => p.replaceAll("\\", "/");

describe("guardias de la fila 2.1 sobre el código", () => {
  it("toda ventana a pantalla completa bloquea el fondo (Dialog o useScrollLock)", () => {
    // Pendientes con motivo: MenuItemForm lo trabaja otra rama (H28, traducir
    // al guardar) y la caja de carga de «Nueva orden» dura un instante.
    const PENDING = new Set([
      "components/admin/MenuItemForm.tsx",
      "components/admin/NewOrderModal.tsx",
    ]);
    const offenders = SOURCES.map(normal).filter((file) => {
      if (PENDING.has(file) || file === "components/ui/Dialog.tsx") return false;
      const text = readFileSync(file, "utf8");
      if (!/fixed inset-0/.test(text)) return false;
      return !/useScrollLock\(|from "@\/components\/ui\/Dialog"/.test(text);
    });
    expect(offenders).toEqual([]);
  });

  it("una ventana que el ancho esconde bloquea solo mientras se ve (useOpenWhileShown)", () => {
    const HIDES = /fixed inset-0[^"]*\b(md|lg):hidden|\b(md|lg):hidden[^"]*fixed inset-0/;
    const offenders = SOURCES.map(normal).filter((file) => {
      const text = readFileSync(file, "utf8");
      return HIDES.test(text) && !text.includes("useOpenWhileShown(");
    });
    expect(offenders).toEqual([]);
    // El cajón del panel ya no es un div fijo propio, pero el ancho también lo esconde.
    expect(readFileSync("components/admin/Sidebar.tsx", "utf8")).toMatch(
      /useOpenWhileShown\([^)]*"lg"/
    );
  });

  it("todo enlace del cajón del panel lo cierra al tocarlo", () => {
    const sidebar = readFileSync("components/admin/Sidebar.tsx", "utf8");
    const content = sidebar.slice(sidebar.indexOf("function Content("));
    const links = content.match(/<Link\b/g) ?? [];
    const closing = content.match(/onClick=\{onNavigate\}/g) ?? [];
    expect(links.length).toBeGreaterThan(0);
    expect(closing.length).toBe(links.length);
  });

  it("nadie bloquea el fondo a mano (un solo mecanismo, con contador)", () => {
    const offenders = SOURCES.map(normal).filter((file) =>
      /document\.body\.style\.(overflow|position)\s*=/.test(readFileSync(file, "utf8"))
    );
    expect(offenders).toEqual([]);
  });

  it("toda tabla del panel se desliza de lado dentro de su caja", () => {
    // Tablas que no se envuelven: una tablita dentro de un <details> en línea
    // (LegalValue) y las hojas para imprimir, que miden lo que mide el papel.
    const EXEMPT = new Set([
      "components/admin/rrhh/LegalValue.tsx",
      "components/admin/rrhh/PayslipSheet.tsx",
      "components/admin/rrhh/filings/TaxCertificateSheet.tsx",
    ]);
    const PANEL = /^(components\/admin|components\/platform|app\/admin)\//;
    const offenders: string[] = [];
    for (const file of SOURCES.map(normal)) {
      if (!PANEL.test(file) || EXEMPT.has(file)) continue;
      const lines = readFileSync(file, "utf8").split("\n");
      lines.forEach((line, i) => {
        if (!line.includes("<table")) return;
        const before = lines.slice(Math.max(0, i - 6), i).join("\n");
        if (!/overflow-x-auto|overflow-auto|<TableScroll/.test(before))
          offenders.push(`${file}:${i + 1}`);
      });
    }
    expect(offenders).toEqual([]);
  });

  it("globals.css define las medidas de toque y de zona segura, solo para pantallas táctiles o de celular", () => {
    const css = readFileSync("app/globals.css", "utf8");
    for (const token of [
      "--ojo-safe-bottom",
      "--ojo-tap-min",
      "--ojo-field-font-min",
      "--ojo-dialog-max-h",
      "--ojo-notice-space",
      "--ojo-bottom-stack",
    ])
      expect(css, token).toContain(`${token}:`);
    const touch = "@media screen and (pointer: coarse), screen and (max-width: 47.98rem)";
    // Una vez para los 44 px (capa base) y otra para los 16 px (sin capa).
    expect(css.split(touch).length - 1).toBe(2);
    expect(css).toMatch(/min-height: var\(--ojo-tap-min\)/);
    expect(css).toMatch(/font-size: var\(--ojo-field-font-min\)/);
    expect(css).toMatch(/scroll-padding-bottom: var\(--ojo-bottom-stack\)/);
  });

  it("la regla de 44 px no pesa nada: el :not() del mapa también va dentro de :where()", () => {
    const css = readFileSync("app/globals.css", "utf8");
    expect(css.split(":where(:not(.maplibregl-map *))").length - 1).toBe(2);
    expect(css).not.toContain("):not(.maplibregl-map *)");
  });

  it("el pie del pedido guiado se detiene sobre el aviso de bienvenida (6.1)", () => {
    expect(readFileSync("components/public/guided/GuidedFooter.tsx", "utf8")).toContain(
      "sticky bottom-[var(--ojo-notice-space)]"
    );
    // La página reserva el alto del aviso al final: el pie nunca tapa el último campo.
    expect(readFileSync("app/globals.css", "utf8")).toContain(
      "--ojo-bottom-stack: var(--ojo-notice-space);"
    );
  });

  it("la página llega a los bordes del iPhone (viewport-fit=cover)", () => {
    expect(readFileSync("app/layout.tsx", "utf8")).toMatch(/viewportFit:\s*"cover"/);
  });
});
