import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * F-362 (DR4 de docs/21 y docs/20) y la parte de la carta de F-360 (C6 y C7
 * de docs/00): `lib/services` no lleva textos visibles ni devuelve el texto
 * de Postgres. Devuelve el error (el de red tal cual, o el `message` de la
 * RPC como error de negocio, `rpcFailure`) y el componente lo pasa por
 * `friendlyError` con su clave `admin.*`: el mensaje de la base sale tal
 * cual y lo técnico, con un texto propio en el idioma del panel. Con un
 * cliente de Supabase de mentira, como `plato-nuevo-con-alergenos.test.ts`.
 */
const fake = vi.hoisted(() => ({
  rpc: { data: null, error: null } as { data: unknown; error: unknown },
  upload: { error: null } as { error: unknown },
  removed: [] as string[][],
}));

vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => ({
    rpc: async () => fake.rpc,
    storage: {
      from: () => ({
        upload: async () => fake.upload,
        remove: async (paths: string[]) => {
          fake.removed.push(paths);
          return { error: null };
        },
      }),
    },
  }),
}));
vi.mock("@/app/actions/menu", () => ({ refreshPublicMenu: async () => ({ ok: true }) }));

import { friendlyError, rpcFailure } from "@/lib/errors";
import { saveMenuItemComponents } from "@/lib/services/menu";
import { removeMenuItemModel, uploadMenuItemModel } from "@/lib/services/menu-models";

/** El texto propio que pasa la pantalla (en la app, una clave `admin.*`). */
const OWN_TEXT = "Texto propio de la pantalla";
/** Un error técnico de PostgREST que no tiene traducción propia. */
const TECHNICAL = { code: "XX000", message: "tuple concurrently updated" };
/** Uno que sí la tiene (42501 → «sin permiso»). */
const DENIED = { code: "42501", message: "permission denied for table menu_items" };
const SERVER_MESSAGE = "Como mucho 30 ingredientes por plato.";

beforeEach(() => {
  fake.rpc = { data: null, error: null };
  fake.upload = { error: null };
  fake.removed = [];
});

describe("lib/services no lleva textos visibles (F-362)", () => {
  /**
   * Las cadenas del código, sin los comentarios (los de bloque y los de
   * línea, fuera de las cadenas): el texto entre sus comillas; el de una
   * plantilla, con sus `${…}` tal cual.
   */
  function literals(src: string): string[] {
    const found: string[] = [];
    let quote: string | null = null;
    let text = "";
    for (let i = 0; i < src.length; i++) {
      const c = src[i];
      if (quote) {
        if (c === "\\") {
          text += c + (src[++i] ?? "");
        } else if (c === quote) {
          found.push(text);
          quote = null;
          text = "";
        } else {
          text += c;
        }
      } else if (c === "/" && src[i + 1] === "*") {
        const end = src.indexOf("*/", i + 2);
        i = end < 0 ? src.length : end + 1;
      } else if (c === "/" && src[i + 1] === "/") {
        const end = src.indexOf("\n", i);
        i = end < 0 ? src.length : end - 1;
      } else if (c === '"' || c === "'" || c === "`") {
        quote = c;
      }
    }
    return found;
  }

  /**
   * Lo que parece un texto para la persona, en cualquier idioma: una tilde,
   * una eñe o un signo de apertura, o la forma de una frase (una palabra con
   * mayúscula y otra después, tres palabras seguidas, o una mayúscula al
   * empezar y un punto al terminar). No lo parecen las columnas de un select
   * («id, name, unit»), una URL, un tipo MIME, una clave (`admin.menu.x`) ni
   * el nombre de una RPC: es lo que hay hoy en `lib/services`.
   */
  const TEXT_LIKE = [
    /[áéíóúñü¿¡«»]/i,
    /^[A-ZÁÉÍÓÚÑ][a-záéíóúñü]+\s+[A-Za-zÁÉÍÓÚÑáéíóúñü]/,
    /(^|\s)[a-záéíóúñü]+\s+[a-záéíóúñü]+\s+[a-záéíóúñü]+/i,
    /^[A-ZÁÉÍÓÚÑ][^\n]*[.!?]$/,
  ];
  const looksLikeText = (text: string): boolean =>
    TEXT_LIKE.some((pattern) => pattern.test(text));

  it("ningún servicio tiene un texto para la persona entre comillas", () => {
    const dir = "lib/services";
    const found = readdirSync(dir)
      .filter((f) => f.endsWith(".ts"))
      .flatMap((f) =>
        literals(readFileSync(join(dir, f), "utf8"))
          .filter(looksLikeText)
          .map((text) => `${f}: ${text}`)
      );
    expect(found).toEqual([]);
  });

  it("la búsqueda ve una frase con o sin punto, con o sin mayúscula, y no confunde un comentario, una URL ni un select", () => {
    const sample = [
      "// «Comentario largo que termina en punto.»",
      '/* "Otro comentario entre comillas." */',
      'const url = "https://example.test/a"; // "Tampoco esto."',
      'throw new Error("No se pudo subir el modelo.");',
      'return { error: "No se pudo guardar" };',
      "const missing = 'no se encontró el plato';",
      "const plain = `no se pudo guardar`;",
      'const done = "Guardado.";',
      'const ask = "¿Seguro?";',
      'await client.from("menu_items").select("id, name, unit");',
      'const key = "admin.menu.model.upload_failed";',
      'const mime = "model/gltf-binary";',
      "const auth = `Bearer ${token}`;",
      'await client.rpc("set_menu_item_components");',
    ].join("\n");
    expect(literals(sample).filter(looksLikeText)).toEqual([
      "No se pudo subir el modelo.",
      "No se pudo guardar",
      "no se encontró el plato",
      "no se pudo guardar",
      "Guardado.",
      "¿Seguro?",
    ]);
  });
});

describe("las claves de los textos propios (F-362)", () => {
  const KEYS = [
    "admin.menu.form.errors.components_failed",
    "admin.menu.model.upload_failed",
    "admin.menu.model.remove_failed",
  ];
  const COPIES = ["de", "fr", "it", "pt", "zh"];
  const messages = (locale: string): unknown =>
    JSON.parse(readFileSync(`messages/${locale}.json`, "utf8"));
  const at = (tree: unknown, key: string): unknown =>
    key.split(".").reduce<unknown>((node, part) => {
      return node && typeof node === "object"
        ? (node as Record<string, unknown>)[part]
        : undefined;
    }, tree);

  it.each(KEYS)(
    "%s está a mano en español y en inglés, y copiada en los demás",
    (key) => {
      const es = at(messages("es"), key);
      const en = at(messages("en"), key);
      expect(typeof es).toBe("string");
      expect(typeof en).toBe("string");
      expect(es).not.toBe(en);
      for (const locale of COPIES) {
        expect(at(messages(locale), key), locale).toBe(en);
        const pending = JSON.parse(
          readFileSync(`messages/pendientes/${locale}.json`, "utf8")
        ) as Record<string, string>;
        expect(pending[key], locale).toBe("copia_en");
      }
    }
  );
});

describe("rpcFailure: el ok:false de una RPC como error (F-362)", () => {
  it("con message, friendlyError lo muestra tal cual (C7)", () => {
    expect(friendlyError(rpcFailure({ message: SERVER_MESSAGE }), OWN_TEXT)).toBe(
      SERVER_MESSAGE
    );
  });

  it("sin message, friendlyError usa el texto propio de la pantalla", () => {
    expect(friendlyError(rpcFailure(null), OWN_TEXT)).toBe(OWN_TEXT);
    expect(friendlyError(rpcFailure({}), OWN_TEXT)).toBe(OWN_TEXT);
  });
});

describe("los servicios de la carta devuelven el error, no su texto (F-360, C6)", () => {
  it("saveMenuItemComponents: el mensaje de la base sale tal cual", async () => {
    fake.rpc = { data: { ok: false, message: SERVER_MESSAGE }, error: null };
    const { error } = await saveMenuItemComponents("plato", []);
    expect(friendlyError(error, OWN_TEXT)).toBe(SERVER_MESSAGE);
  });

  it("saveMenuItemComponents: un error técnico no llega como texto a la pantalla", async () => {
    fake.rpc = { data: null, error: TECHNICAL };
    const { error } = await saveMenuItemComponents("plato", []);
    expect(typeof error).not.toBe("string");
    expect(friendlyError(error, OWN_TEXT)).toBe(OWN_TEXT);
    fake.rpc = { data: null, error: DENIED };
    const denied = await saveMenuItemComponents("plato", []);
    expect(friendlyError(denied.error, OWN_TEXT)).not.toContain("permission denied");
  });

  it("saveMenuItemComponents: sin message, el texto propio; con ok, sin error", async () => {
    fake.rpc = { data: { ok: false }, error: null };
    expect(
      friendlyError((await saveMenuItemComponents("plato", [])).error, OWN_TEXT)
    ).toBe(OWN_TEXT);
    fake.rpc = { data: { ok: true }, error: null };
    expect((await saveMenuItemComponents("plato", [])).error).toBeNull();
  });

  it("removeMenuItemModel: lo mismo", async () => {
    fake.rpc = {
      data: { ok: false, message: "Ese plato no tiene modelo." },
      error: null,
    };
    expect(friendlyError((await removeMenuItemModel("plato")).error, OWN_TEXT)).toBe(
      "Ese plato no tiene modelo."
    );
    fake.rpc = { data: null, error: TECHNICAL };
    const technical = await removeMenuItemModel("plato");
    expect(typeof technical.error).not.toBe("string");
    expect(friendlyError(technical.error, OWN_TEXT)).toBe(OWN_TEXT);
    fake.rpc = { data: { ok: true }, error: null };
    expect((await removeMenuItemModel("plato")).error).toBeNull();
  });

  const glb = () => new File([new Uint8Array(16)], "plato.glb");

  it("uploadMenuItemModel: el error de Storage va como causa, sin su texto", async () => {
    fake.upload = {
      error: {
        name: "StorageApiError",
        message: "new row violates row-level security policy",
      },
    };
    const r = await uploadMenuItemModel("plato", glb());
    expect(r).toMatchObject({ ok: false, reason: "upload" });
    expect(r).not.toHaveProperty("message");
    expect(friendlyError(!r.ok && r.cause, OWN_TEXT)).toBe(OWN_TEXT);
  });

  it("uploadMenuItemModel: si la base no guarda, borra lo subido y deja su mensaje", async () => {
    const message = "El modelo es un GLB de hasta 1,5 MB subido al bucket de modelos.";
    fake.rpc = { data: { ok: false, message }, error: null };
    const r = await uploadMenuItemModel("plato", glb());
    expect(r).toMatchObject({ ok: false, reason: "save" });
    expect(friendlyError(!r.ok && r.cause, OWN_TEXT)).toBe(message);
    expect(fake.removed).toHaveLength(1);
    fake.rpc = { data: null, error: TECHNICAL };
    const technical = await uploadMenuItemModel("plato", glb());
    expect(friendlyError(!technical.ok && technical.cause, OWN_TEXT)).toBe(OWN_TEXT);
  });
});
