import { describe, expect, it } from "vitest";
import { LOCALES } from "@/i18n/config";
import { STORY_PHOTO_SIZE, STORY_PHOTOS } from "@/lib/home-photos-pure";
import { specialtyPhoto } from "@/lib/specialties-pure";
import type { MenuItem } from "@/lib/types";
import { imageSize } from "./medidas-de-imagen";

/**
 * Las fotos de la portada (4-nov-2026). Solo fotos reales del negocio: en
 * Especialidades, la del mismo plato en la carta (sin una segunda copia); en
 * «Nuestra historia», cuatro platos reales con su texto alternativo en los
 * siete idiomas. Una especialidad sin foto queda sin foto: no se inventa.
 */
const SUPABASE = "https://proyecto.supabase.co";
const STORAGE = `${SUPABASE}/storage/v1/object/public/menu-images/platos/x.webp`;

function dish(name: string, image_url: string | null): MenuItem {
  return { name, image_url } as MenuItem;
}

describe("Especialidades: la foto sale de la carta", () => {
  it("la del mismo plato, por su nombre exacto, con el nombre que se ve", () => {
    const items = [dish("Otro", STORAGE), dish("Oveja Negra", STORAGE)];
    expect(specialtyPhoto(items, "oveja negra", SUPABASE)).toEqual({
      src: STORAGE,
      dish: "Oveja Negra",
    });
  });

  it("sin foto en la carta, o sin el plato, no hay foto", () => {
    expect(
      specialtyPhoto([dish("Yaguarlocro", null)], "Yaguarlocro", SUPABASE)
    ).toBeNull();
    expect(specialtyPhoto([dish("Otro", STORAGE)], "Yaguarlocro", SUPABASE)).toBeNull();
  });

  it("una foto de otro sitio no se muestra (next/image rompería la página, F-178)", () => {
    const outside = dish("Rack de Cordero", "https://otro.sitio/foto.jpg");
    expect(specialtyPhoto([outside], "Rack de Cordero", SUPABASE)).toBeNull();
  });

  it("el texto alternativo lleva el nombre del plato en los siete idiomas", async () => {
    for (const locale of LOCALES) {
      const messages = (await import(`@/messages/${locale}.json`)).default;
      const alt = messages.home.specialties.photo_alt as string;
      expect(alt, locale).toContain("{name}");
    }
  });
});

describe("Nuestra historia: cuatro fotos de platos reales", () => {
  it("cada archivo existe y mide lo que declara lib/home-photos-pure.ts", () => {
    for (const photo of STORY_PHOTOS) {
      expect(imageSize(photo.src), photo.src).toEqual(STORY_PHOTO_SIZE);
    }
  });

  it("ninguna foto ni clave se repite", () => {
    expect(new Set(STORY_PHOTOS.map((p) => p.src)).size).toBe(STORY_PHOTOS.length);
    expect(new Set(STORY_PHOTOS.map((p) => p.key)).size).toBe(STORY_PHOTOS.length);
  });

  it("cada foto tiene su texto alternativo en los siete idiomas", async () => {
    for (const locale of LOCALES) {
      const story = (await import(`@/messages/${locale}.json`)).default.home.story;
      for (const photo of STORY_PHOTOS) {
        const alt = story[`photo_${photo.key}`];
        expect(
          typeof alt === "string" && alt.trim().length > 0,
          `${locale}: ${photo.key}`
        ).toBe(true);
      }
    }
  });
});
