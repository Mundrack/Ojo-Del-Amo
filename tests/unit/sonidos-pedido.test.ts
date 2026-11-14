import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  DEFAULT_ORDER_SOUNDS,
  DEFAULT_ORDER_TONES,
  parseOrderSounds,
  SILENT_TONE,
  SOUND_EVENTS,
  soundEventFor,
  TONE_IDS,
  TONES,
  toneNotes,
} from "@/lib/order-sounds-pure";

/** Ningún tono de fábrica pasa de un segundo: avisa sin molestar. */
const MAX_TONE_MS = 1000;
const MIGRATION = "supabase/migrations/20261016150000_sonidos_del_pedido.sql";

describe("los tonos del seguimiento (6.7 y 6.8)", () => {
  it("cada estado tiene un tono de fábrica que existe y ningún tono es largo", () => {
    for (const event of SOUND_EVENTS) {
      const tone = DEFAULT_ORDER_TONES[event];
      expect(tone === SILENT_TONE || tone in TONES, event).toBe(true);
    }
    for (const id of TONE_IDS) {
      const total = TONES[id].reduce((ms, note) => ms + note.ms, 0);
      expect(total, id).toBeLessThanOrEqual(MAX_TONE_MS);
    }
  });

  it("lee lo que eligió el dueño y vuelve a los de fábrica con lo que no conoce", () => {
    expect(parseOrderSounds(null)).toEqual(DEFAULT_ORDER_SOUNDS);
    expect(parseOrderSounds({})).toEqual(DEFAULT_ORDER_SOUNDS);
    const read = parseOrderSounds({
      tones: {
        preparing: "fiesta",
        paid: SILENT_TONE,
        delivered: "kriptonita",
        otra: "doble",
      },
      voice: false,
    });
    expect(read.tones.preparing).toBe("fiesta");
    expect(read.tones.paid).toBe(SILENT_TONE);
    expect(read.tones.delivered).toBe(DEFAULT_ORDER_TONES.delivered);
    expect(read.voice).toBe(false);
    expect("otra" in read.tones).toBe(false);
  });

  it("cada estado del seguimiento suena con su evento; los demás no suenan", () => {
    expect(soundEventFor("preparing")).toBe("preparing");
    expect(soundEventFor("completed")).toBe("delivered");
    expect(soundEventFor("received")).toBeNull();
    expect(soundEventFor("unknown")).toBeNull();
    expect(toneNotes(SILENT_TONE)).toEqual([]);
  });

  it("la base valida los mismos estados que suenan en la web", () => {
    const sql = readFileSync(MIGRATION, "utf8");
    const list = /e\.key not in \(([^)]*)\)/.exec(sql)?.[1] ?? "";
    const keys = Array.from(list.matchAll(/'([a-z_]+)'/g), (m) => m[1]);
    expect(keys).toEqual([...SOUND_EVENTS]);
  });
});
