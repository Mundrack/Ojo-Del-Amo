import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  MORE_MENU_EDGE_PX,
  MORE_MENU_GAP_PX,
  MORE_MENU_MIN_PX,
  moreMenuPlacement,
} from "@/components/admin/order-card/more-menu-placement";

/**
 * F-487 (5-nov, la dueña): al agregar platos a un ticket, el menú «Más» suma
 * opciones y «Cancelar pedido» quedaba tapado, en la PC y en el celular. La
 * tarjeta (`OrderCard`) tenía `overflow-hidden` y el menú, `absolute
 * top-full` dentro de ella, se recortaba en su borde. Las guardias sobre las
 * clases leen el componente (Vitest corre en Node, sin navegador); la e2e
 * (`cobro.spec.ts` y `celular-tableta.spec.ts`) lo mide en el navegador.
 */
const read = (path: string) => readFileSync(path, "utf8");
const MENU = { menuHeight: 300, menuWidth: 208 };
const NEED = MENU.menuHeight + MORE_MENU_GAP_PX + MORE_MENU_EDGE_PX;

describe("F-487: hacia dónde abre el menú «Más»", () => {
  it("abajo si cabe entero", () => {
    expect(
      moreMenuPlacement({ ...MENU, spaceAbove: 100, spaceBelow: NEED, spaceRight: 400 })
    ).toEqual({ side: "down", align: "start", maxHeight: null });
  });

  it("arriba si abajo no cabe y arriba sí (el botón al pie de la pantalla)", () => {
    expect(
      moreMenuPlacement({
        ...MENU,
        spaceAbove: NEED,
        spaceBelow: NEED - 1,
        spaceRight: 400,
      })
    ).toEqual({ side: "up", align: "start", maxHeight: null });
  });

  it("sin lugar entero en ningún lado: el lado con más espacio y se desplaza por dentro", () => {
    expect(
      moreMenuPlacement({ ...MENU, spaceAbove: 250, spaceBelow: 120, spaceRight: 400 })
    ).toEqual({
      side: "up",
      align: "start",
      maxHeight: 250 - MORE_MENU_GAP_PX - MORE_MENU_EDGE_PX,
    });
    expect(
      moreMenuPlacement({ ...MENU, spaceAbove: 20, spaceBelow: 40, spaceRight: 400 })
        .maxHeight
    ).toBe(MORE_MENU_MIN_PX);
  });

  it("se alinea por la derecha del botón si a su derecha no cabe el ancho", () => {
    const room = MENU.menuWidth + MORE_MENU_EDGE_PX;
    expect(
      moreMenuPlacement({ ...MENU, spaceAbove: 0, spaceBelow: NEED, spaceRight: room })
        .align
    ).toBe("start");
    expect(
      moreMenuPlacement({
        ...MENU,
        spaceAbove: 0,
        spaceBelow: NEED,
        spaceRight: room - 1,
      }).align
    ).toBe("end");
  });
});

describe("F-487: la tarjeta no recorta el menú", () => {
  it("la tarjeta del pedido no lleva overflow-hidden y parte lo largo (F-404)", () => {
    const card = read("components/admin/OrderCard.tsx");
    const classes = card.match(/"card-elevated rounded-3xl[^"]*"/)?.[0] ?? "";
    expect(classes).not.toBe("");
    expect(classes).not.toMatch(/overflow-(hidden|clip)/);
    expect(classes).toMatch(/\bbreak-words\b/);
    expect(classes).toMatch(/\bmin-w-0\b/);
  });

  it("el menú mide antes de pintarse y abre arriba o abajo", () => {
    const menu = read("components/admin/order-card/OrderMoreMenu.tsx");
    expect(menu).toMatch(/useLayoutEffect/);
    expect(menu).toMatch(/getBoundingClientRect\(\)/);
    expect(menu).toMatch(/moreMenuPlacement\(/);
    expect(menu).toMatch(/"bottom-full mb-2" : "top-full mt-2"/);
  });
});
