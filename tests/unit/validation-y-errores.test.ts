import { describe, expect, it } from "vitest";
import { friendlyError } from "@/lib/errors";
import es from "@/messages/es.json";
import { safeInternalPath } from "@/lib/safe-redirect";
import { cedulaCheckDigit } from "./oraculos-pedido";
import {
  FINAL_CONSUMER_IDS,
  isValidCedula,
  isValidCedulaOrRuc,
  isValidPhone,
  isValidRuc,
  rucPassesCheckDigit,
} from "@/lib/validation";
import { HOME_CATEGORIES } from "@/lib/home-categories";
import { CATEGORY_ORDER } from "@/lib/menu-catalog";

/**
 * Cédula sintética: nueve dígitos más el verificador calculado. Se usa la
 * provincia 20 (Galápagos) con la secuencia 5 999 999, que no se ha emitido:
 * no corresponde a ninguna persona.
 */
function syntheticCedula(firstNine = "205999999"): string {
  return firstNine + cedulaCheckDigit(firstNine);
}

describe("safeInternalPath (SEC-05 · open redirect)", () => {
  it("acepta solo rutas internas que empiezan por una barra", () => {
    expect(safeInternalPath("/pedido", "/")).toBe("/pedido");
    expect(safeInternalPath("/mis-pedidos?x=1", "/")).toBe("/mis-pedidos?x=1");
  });

  it("rechaza dominios ajenos, dobles barras, esquemas y caracteres de control", () => {
    expect(safeInternalPath("https://otro.sitio", "/")).toBe("/");
    expect(safeInternalPath("//otro.sitio", "/")).toBe("/");
    expect(safeInternalPath("/\\otro.sitio", "/")).toBe("/");
    expect(safeInternalPath("/pedido\nSet-Cookie: x", "/")).toBe("/");
    expect(safeInternalPath("", "/pedido")).toBe("/pedido");
    expect(safeInternalPath(null, "/pedido")).toBe("/pedido");
  });
});

describe("cédula y RUC con el algoritmo oficial (docs/00 D4, misma regla que la base)", () => {
  it("acepta el verificador correcto y rechaza el mismo número con otro último dígito", () => {
    const ok = syntheticCedula();
    expect(isValidCedula(ok)).toBe(true);
    for (let d = 0; d <= 9; d++) {
      const other = ok.slice(0, 9) + d;
      if (other !== ok) expect(isValidCedula(other)).toBe(false);
    }
  });

  it("rechaza provincia inexistente, tercer dígito mayor que 6 y formato incorrecto", () => {
    expect(isValidCedula(syntheticCedula("255999999"))).toBe(false); // provincia 25
    expect(isValidCedula(syntheticCedula("207999999"))).toBe(false); // tercer dígito 7
    expect(isValidCedula(syntheticCedula("505999999"))).toBe(true); // provincia 50 (python-stdnum)
    expect(isValidCedula("12345")).toBe(false);
    expect(isValidCedula("00-00000000")).toBe(false);
  });

  it("RUC: se acepta por formato (13 dígitos, establecimiento distinto de 000), como pide el SRI", () => {
    const ok = syntheticCedula();
    expect(isValidCedulaOrRuc(ok + "001")).toBe(true);
    expect(isValidCedulaOrRuc(ok + "000")).toBe(false);
    expect(isValidCedulaOrRuc(ok)).toBe(true);
    // Sociedad cuyo RUC no pasa el módulo 11: el SRI dice que no hay algoritmo
    // y que nadie puede desconocer su validez (docs/22 §2.4).
    expect(isValidCedulaOrRuc("1790000002001")).toBe(true);
    expect(isValidCedulaOrRuc("1790000002000")).toBe(false);
    expect(isValidCedulaOrRuc("179000000200")).toBe(false); // 12 dígitos
    expect(isValidCedulaOrRuc("17900000020011")).toBe(false); // 14 dígitos
  });

  it("las identificaciones de consumidor final del SRI no valen como cédula ni RUC (revisión de P2 de 3.3)", () => {
    // 13 nueves pasaban como RUC por formato; la factura salía como 04 a
    // consumidor final. Sin validar provincia ni algoritmo del RUC (D23).
    expect(isValidCedulaOrRuc("9999999999999")).toBe(false);
    expect(isValidRuc("9999999999999")).toBe(false);
    expect(isValidCedulaOrRuc("9999999999")).toBe(false);
    expect(FINAL_CONSUMER_IDS).toEqual(["9999999999999", "9999999999"]);
    // Otro RUC de 13 dígitos con provincia 99 sigue pasando: D23.
    expect(isValidCedulaOrRuc("9999999999001")).toBe(true);
  });

  it("verificación habitual del RUC, solo para avisar de un error de tipeo", () => {
    const ok = syntheticCedula();
    expect(rucPassesCheckDigit(ok + "001")).toBe(true); // natural: cédula válida
    // Sociedad privada sintética: 1·4 + 7·3 + 9·2 = 43 → verificador 1.
    expect(rucPassesCheckDigit("1790000001001")).toBe(true);
    expect(rucPassesCheckDigit("1790000002001")).toBe(false);
    // Entidad pública sintética: 1·3 + 7·2 + 6·7 = 59 → verificador 7, establecimiento 0001.
    expect(rucPassesCheckDigit("1760000070001")).toBe(true);
    expect(rucPassesCheckDigit("1760000080001")).toBe(false);
    expect(rucPassesCheckDigit("1770000070001")).toBe(false); // tercer dígito 7
  });

  it("teléfono entre 7 y 15 dígitos, ignorando separadores", () => {
    expect(isValidPhone("+593 99 123 4567")).toBe(true);
    expect(isValidPhone("099")).toBe(false);
    expect(isValidPhone("1234567890123456")).toBe(false);
  });
});

describe("cifras verificables de la portada (docs/00 E2)", () => {
  it("la portada muestra todas las categorías de la carta normal, sin repetir", () => {
    const keys = HOME_CATEGORIES.map((c) => c.key);
    expect(new Set(keys).size).toBe(keys.length);
    // 6.1: los especiales para reservas grandes no salen en la carta normal.
    const regular = CATEGORY_ORDER.filter((c) => c !== "especiales_reserva");
    expect([...keys].sort()).toEqual([...regular].sort());
  });
});

describe("friendlyError (CLN-10 · sin mensajes crudos del servidor)", () => {
  it("traduce errores conocidos y oculta el texto técnico", () => {
    expect(
      friendlyError({ code: "23505", message: 'duplicate key value violates "x"' })
    ).toBe("Ya existe un registro con esos datos.");
    expect(
      friendlyError({ code: "42501", message: "permission denied for table orders" })
    ).toBe("No tienes permiso para hacer esto.");
    expect(friendlyError({ message: "relation public.secret does not exist" })).toBe(
      es.errors.default
    );
  });

  it("deja pasar los mensajes de negocio de los triggers (P0001)", () => {
    expect(
      friendlyError({
        code: "P0001",
        message: "No se puede reactivar el pedido: no alcanza el stock",
      })
    ).toContain("No se puede reactivar");
  });

  it("detecta red y límite de intentos", () => {
    expect(friendlyError({ name: "TypeError", message: "Failed to fetch" })).toContain(
      "conexión"
    );
    expect(friendlyError({ status: 429, message: "x" })).toContain("Demasiados intentos");
  });

  it("habla el idioma de la página, el `lang` de <html> (F-107); sin navegador, español", () => {
    const page = globalThis as { document?: unknown };
    const before = page.document;
    try {
      page.document = { documentElement: { lang: "en-US" } };
      expect(friendlyError({ code: "23505", message: "x" })).toBe(
        "A record with that data already exists."
      );
      expect(friendlyError(null)).toBe(
        "The action could not be completed. Try again in a moment."
      );
      // El mensaje de negocio del servidor y el de reserva del llamador, tal cual.
      expect(friendlyError({ code: "P0001", message: "Sin stock" })).toBe("Sin stock");
      expect(friendlyError(null, "Otra cosa")).toBe("Otra cosa");
      page.document = { documentElement: { lang: "xx-YY" } };
      expect(friendlyError(null)).toBe(es.errors.default);
    } finally {
      page.document = before;
    }
    expect(friendlyError(null)).toBe(es.errors.default);
  });
});
