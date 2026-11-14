import { describe, expect, it } from "vitest";
import {
  MAX_EVIDENCE_BYTES,
  evidenceKind,
  evidencePath,
  matchesExtension,
} from "@/supabase/functions/legal-watch/evidence";

const bytes = (s: string) => new TextEncoder().encode(s);

describe("Vigilante normativo (G08): la copia privada de la evidencia", () => {
  it("reconoce el tipo por los primeros bytes, no por el nombre", () => {
    expect(evidenceKind(bytes("%PDF-1.7 ..."))).toBe("pdf");
    expect(evidenceKind(new Uint8Array([0x50, 0x4b, 0x03, 0x04, 0, 0]))).toBe("zip");
    expect(evidenceKind(new Uint8Array([0xd0, 0xcf, 0x11, 0xe0, 0, 0]))).toBe("ole");
    expect(evidenceKind(bytes('<?xml version="1.0"?><x/>'))).toBe("xml");
    expect(evidenceKind(bytes("<html>no</html>"))).toBeNull();
  });

  it("la extensión tiene que coincidir con los bytes", () => {
    expect(matchesExtension(bytes("%PDF-1.4"), "pdf")).toBe(true);
    expect(matchesExtension(bytes("%PDF-1.4"), "xlsx")).toBe(false);
    expect(matchesExtension(bytes("<?xml version='1.0'?>"), "xsd")).toBe(true);
  });

  it("la ruta es <fuente>/<sha256>.<ext> y no acepta otra cosa", () => {
    const sha = "a".repeat(64);
    expect(evidencePath("ro_rss", sha, "pdf")).toBe(`ro_rss/${sha}.pdf`);
    expect(evidencePath("../x", sha, "pdf")).toBeNull();
    expect(evidencePath("ro_rss", "no-es-sha", "pdf")).toBeNull();
    expect(evidencePath("ro_rss", sha, "exe")).toBeNull();
    expect(MAX_EVIDENCE_BYTES).toBe(25 * 1024 * 1024);
  });
});
