import { describe, expect, it } from "vitest";
import { fieldAria, fieldMark, fieldMessage } from "@/lib/field-errors-pure";
import { invalidHourPart } from "@/lib/business-pure";
import {
  COMPONENT_PARTS,
  emptyComponentDraft,
  firstInvalidComponent,
  invalidComponentPart,
} from "@/lib/customization-drafts-pure";

describe("El aviso de un campo del panel (B9.4, regla F2)", () => {
  const error = { field: "name", message: "Falta el nombre" };

  it("marca solo el campo del aviso y lo enlaza con su mensaje", () => {
    expect(fieldAria(error, "f1", "name")).toEqual({
      "data-field": "f1:name",
      "aria-invalid": true,
      "aria-describedby": "f1-name-error",
    });
    expect(fieldAria(error, "f1", "quantity")).toEqual({ "data-field": "f1:quantity" });
    expect(fieldAria(null, "f1", "name")).toEqual({ "data-field": "f1:name" });
  });

  it("el mensaje es del campo del aviso, con el id que nombra aria-describedby", () => {
    expect(fieldMessage(error, "f1", "name")).toEqual({
      id: "f1-name-error",
      text: "Falta el nombre",
    });
    expect(fieldMessage(error, "f1", "quantity")).toBeNull();
    expect(fieldMessage(null, "f1", "name")).toBeNull();
  });

  it("cada formulario tiene sus marcas (dos con el mismo campo no se pisan)", () => {
    expect(fieldMark("f1", "name")).not.toBe(fieldMark("f2", "name"));
  });
});

describe("Qué hora del horario se marca (B9.4)", () => {
  const day = { weekday: 1, closed: false, opens: "09:00", closes: "18:00" };

  it("un día cerrado o completo no marca nada; si no, la hora que falla", () => {
    expect(invalidHourPart(day)).toBeNull();
    expect(
      invalidHourPart({ ...day, closed: true, opens: null, closes: null })
    ).toBeNull();
    expect(invalidHourPart({ ...day, opens: null })).toBe("opens");
    expect(invalidHourPart({ ...day, opens: "9h" })).toBe("opens");
    expect(invalidHourPart({ ...day, closes: null })).toBe("closes");
    expect(invalidHourPart({ ...day, opens: null, closes: null })).toBe("opens");
  });
});

describe("Qué dato del ingrediente se marca (B9.4)", () => {
  const ok = { ...emptyComponentDraft(), name: "Queso" };

  it("marca el primer dato que no sirve, en el orden de la fila", () => {
    expect(invalidComponentPart(ok)).toBeNull();
    expect(invalidComponentPart({ ...ok, name: "Q" })).toBe("name");
    expect(invalidComponentPart({ ...ok, layer_key: "Capa Rara" })).toBe("layer_key");
    expect(invalidComponentPart({ ...ok, extra_price: "-1" })).toBe("extra_price");
    expect(invalidComponentPart({ ...ok, max_extra: "4" })).toBe("max_extra");
    expect(invalidComponentPart({ ...ok, quantity_needed: "abc" })).toBe(
      "quantity_needed"
    );
    expect(invalidComponentPart({ ...ok, name: "", max_extra: "9" })).toBe("name");
  });

  it("cada dato marcado es uno de la fila y la regla es la misma que la del índice", () => {
    const bad = [ok, { ...ok, extra_price: "-1" }];
    expect(firstInvalidComponent(bad)).toBe(1);
    expect(COMPONENT_PARTS).toContain(invalidComponentPart(bad[1]));
  });
});
