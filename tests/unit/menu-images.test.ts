import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  extensionFor,
  fitWithin,
  MAX_IMAGE_BYTES,
  MAX_IMAGE_WIDTH,
  isOptimizableImage,
  storagePathFromUrl,
  WEBP_QUALITY_STEPS,
} from "@/lib/menu-images";

/** Fotos de platos e ingredientes (H05b): achicado, límite y rutas del bucket. */
describe("fotos de la carta", () => {
  it("achica al ancho máximo sin deformar y nunca agranda", () => {
    expect(fitWithin(4000, 3000)).toEqual({ width: MAX_IMAGE_WIDTH, height: 1200 });
    expect(fitWithin(1200, 900)).toEqual({ width: 1200, height: 900 });
    expect(fitWithin(3200, 1800, 800)).toEqual({ width: 800, height: 450 });
  });

  it("el límite de peso coincide con el del bucket y las calidades van bajando", () => {
    const sql = readFileSync(
      "supabase/migrations/20261009220000_imagenes_de_la_carta.sql",
      "utf8"
    );
    expect(sql).toContain(`'menu-images', 'menu-images', true, ${MAX_IMAGE_BYTES}`);
    const steps = [...WEBP_QUALITY_STEPS];
    expect(steps).toEqual([...steps].sort((a, b) => b - a));
    expect(steps.every((q) => q > 0 && q <= 1)).toBe(true);
  });

  it("solo acepta los tipos que admite el bucket", () => {
    expect(extensionFor("image/webp")).toBe("webp");
    expect(extensionFor("image/jpeg")).toBe("jpg");
    expect(extensionFor("image/png")).toBe("png");
    expect(extensionFor("image/gif")).toBeNull();
  });

  it("solo borra fotos de este bucket, nunca una URL manual ajena", () => {
    const id = "0f8fad5b-d9cb-469f-a165-70867728950e";
    const base = "https://proyecto.supabase.co/storage/v1/object/public/menu-images";
    expect(storagePathFromUrl(`${base}/platos/${id}.webp`)).toBe(`platos/${id}.webp`);
    expect(storagePathFromUrl(`${base}/ingredientes/${id}.png?v=2`)).toBe(
      `ingredientes/${id}.png`
    );
    expect(storagePathFromUrl("https://images.unsplash.com/foto.jpg")).toBeNull();
    expect(storagePathFromUrl(`${base}/../payment-receipts/x.png`)).toBeNull();
    expect(storagePathFromUrl(null)).toBeNull();
  });

  it("F-178: la carta solo pasa al optimizador fotos propias o del Storage configurado", () => {
    const supabase = "https://proyecto.supabase.co";
    const own = `${supabase}/storage/v1/object/public/menu-images/platos/x.webp`;
    expect(isOptimizableImage(own, supabase)).toBe(true);
    expect(isOptimizableImage("/hero-parrilla.webp", supabase)).toBe(true);
    expect(isOptimizableImage("https://images.unsplash.com/foto.jpg", supabase)).toBe(
      false
    );
    expect(isOptimizableImage(`${supabase}/rest/v1/menu_items`, supabase)).toBe(false);
    expect(isOptimizableImage("//otro.example/x.png", supabase)).toBe(false);
    expect(isOptimizableImage(own, undefined)).toBe(false);
    expect(isOptimizableImage(null, supabase)).toBe(false);
  });
});
