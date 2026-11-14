import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { describe, expect, it } from "vitest";
import { confirmOptions } from "@/lib/confirm-pure";

/**
 * Confirmación única del panel (G02b, regla F2 de docs/00): ninguna pantalla
 * del panel vuelve al `confirm` del navegador, y todo componente que borra,
 * descarta, revoca, cierra, cancela, quita o termina algo por un servicio
 * pregunta antes con `useConfirm` (y llama de verdad a `ask(`). Dos escaneos
 * del código, al estilo de `sin-supabase-en-pantalla.test.ts`.
 */
const ROOTS = ["components/admin", "app/admin", "lib"];
/**
 * Un `confirm(` suelto (también `confirm (`), o el del objeto global en
 * cualquier forma: `window.confirm`, `globalThis?.confirm`, `self.confirm` y
 * `window["confirm"]`, llamado o guardado en un alias. `foo.confirm(`,
 * `useConfirm(` y `confirmOptions(` no cuentan.
 */
const BROWSER_CONFIRM =
  /(?<![\w.$])confirm\s*\(|(?<![\w$])(?:window|globalThis|self)\s*(?:\??\.\s*confirm\b|\[\s*["']confirm["']\s*\])/;
/** Una línea que es solo comentario: `//`, `/*` o la continuación ` *`. */
const COMMENT_LINE = /^\s*(\/\/|\/\*|\*)/;
/** El fallback del contexto, fuera del proveedor, y una función local llamada `confirm`. */
const BROWSER_CONFIRM_ALLOWED = ["lib/use-confirm.ts", "lib/order-flow/use-picker.ts"];

const PANEL_COMPONENTS = "components/admin";
/** `import { a, b } from "@/lib/services/x"`, también en varias líneas. */
const SERVICE_IMPORT =
  /import\s+(?:type\s+)?\{([^}]*)\}\s+from\s+"@\/lib\/services\/[^"]+"/g;
const DESTRUCTIVE_NAME = /^(delete|discard|revoke|close|cancel|remove|terminate)/;
/** Importar `useConfirm` no basta: tiene que haber una llamada a `ask(`. */
const USES_CONFIRM = /\buseConfirm\b/;
const ASKS = /\bask\s*\(/;
/**
 * Prefijo destructivo sin acción destructiva:
 * - `deleteMenuImage` borra la foto reemplazada al guardar (el guardado del
 *   editor de platos, `use-menu-item-editor.ts`, e ImageUploadField): no es
 *   una acción de la persona.
 * - `closeYear` (CloseYearPanel) solo arma el BORRADOR del cierre del
 *   ejercicio (`acct_close_year`, G16b), que se aprueba como cualquier asiento
 *   y se puede borrar desde el detalle, que sí pregunta: no se pierde nada.
 * - `cancelOrder` (OrderAdjustDialog, P4): el cuadro ya es la confirmación,
 *   y más fuerte que `useConfirm`: pide el motivo de la lista y la contraseña
 *   de quien autoriza (R35), y se abre desde el botón de la tarjeta.
 * - `cancelReservation` (CancelReservationButton, 6.1 B): igual que cancelar
 *   un pedido, su cuadro pide el motivo y la contraseña de quien autoriza.
 * - `closeNotPickedUp` (KitchenFixDialog, B6.6): el cuadro ya es la
 *   confirmación; se abre desde «Más», explica que el pedido queda entregado
 *   y su venta cuenta, y pide tocar «Cerrar como «No retirado»».
 * - `cancelReservationAccount` (CancelAccountDialog, B6.7): como cancelar la
 *   reserva, su cuadro pide el motivo y la contraseña de quien autoriza.
 * - `removeSigningCertificate` (CertificateCard, F-164): el cuadro de la
 *   reautenticación fuerte ya es la confirmación (pide el motivo, la
 *   contraseña y el código de la app), más fuerte que `useConfirm`.
 * - `closeNoShowReservation` (NoShowButton, B11.5): como cancelar la
 *   reserva, su cuadro pide la contraseña de quien autoriza.
 * - `removeUnpaidItem` (RemoveUnpaidItemDialog; decisión D62 de docs/09):
 *   como cancelar un pedido, el cuadro ya es la confirmación: se abre desde
 *   «Más», pide el plato, cuántos, el motivo de la lista y la contraseña de
 *   quien autoriza (R35).
 */
const DESTRUCTIVE_ALLOWED = [
  "components/admin/use-menu-item-editor.ts",
  "components/admin/ImageUploadField.tsx",
  "components/admin/accounting/CloseYearPanel.tsx",
  "components/admin/order-card/OrderAdjustDialog.tsx",
  "components/admin/reservations/CancelReservationButton.tsx",
  "components/admin/order-card/KitchenFixDialog.tsx",
  "components/admin/reservations/CancelAccountDialog.tsx",
  "components/admin/config/billing/CertificateCard.tsx",
  "components/admin/reservations/NoShowButton.tsx",
  "components/admin/order-card/RemoveUnpaidItemDialog.tsx",
];

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(ts|tsx)$/.test(name) ? [path] : [];
  });
}

/** Ruta relativa con barras normales, igual en Windows y en la CI. */
function posix(file: string): string {
  return relative(".", file).split(sep).join("/");
}

/** Los nombres con prefijo destructivo que el archivo importa de lib/services. */
function destructiveImports(source: string): string[] {
  return [...source.matchAll(SERVICE_IMPORT)].flatMap((m) =>
    m[1]
      .split(",")
      .map((name) => name.trim().split(/\s+/)[0])
      .filter((name) => DESTRUCTIVE_NAME.test(name))
  );
}

describe("cuadro de confirmación del panel", () => {
  it("confirmOptions: una cadena es solo el mensaje y un objeto pasa igual", () => {
    expect(confirmOptions("¿Borrar?")).toEqual({ message: "¿Borrar?" });
    const options = { message: "¿Seguir?", danger: true };
    expect(confirmOptions(options)).toBe(options);
  });

  it("el escaneo distingue el confirm del navegador de los nombres parecidos", () => {
    const browser = [
      "if (!confirm(msg)) return;",
      "if (!confirm (msg)) return;",
      "const ok = window.confirm(msg);",
      "const ok = globalThis.confirm(msg);",
      "const ok = self?.confirm(msg);",
      'const ok = window["confirm"](msg);',
      "const c = window.confirm;",
    ];
    const harmless = [
      "const ask = useConfirm();",
      "confirmOptions(input)",
      "dialog.confirm(x)",
      'const label = t("confirm");',
      "// antes: window.confirm(msg)",
      " * el único window.confirm permitido",
    ];
    expect(
      browser.filter((l) => !COMMENT_LINE.test(l) && BROWSER_CONFIRM.test(l))
    ).toEqual(browser);
    expect(
      harmless.filter((l) => !COMMENT_LINE.test(l) && BROWSER_CONFIRM.test(l))
    ).toEqual([]);
  });

  it("ninguna pantalla del panel ni módulo de lib llama al confirm del navegador", () => {
    const offenders: string[] = [];
    for (const root of ROOTS) {
      for (const file of files(root)) {
        const path = posix(file);
        if (BROWSER_CONFIRM_ALLOWED.includes(path)) continue;
        readFileSync(file, "utf8")
          .split("\n")
          .forEach((line, i) => {
            if (!COMMENT_LINE.test(line) && BROWSER_CONFIRM.test(line))
              offenders.push(`${path}:${i + 1}`);
          });
      }
    }
    expect(offenders).toEqual([]);
  });

  it("todo componente que borra, descarta, revoca, cierra, cancela, quita o termina por un servicio pregunta con useConfirm", () => {
    const offenders: string[] = [];
    for (const file of files(PANEL_COMPONENTS)) {
      const path = posix(file);
      if (DESTRUCTIVE_ALLOWED.includes(path)) continue;
      const source = readFileSync(file, "utf8");
      const names = destructiveImports(source);
      if (names.length > 0 && !(USES_CONFIRM.test(source) && ASKS.test(source)))
        offenders.push(`${path} (${names.join(", ")})`);
    }
    expect(offenders).toEqual([]);
  });
});
