/**
 * Las fotos de «Nuestra historia» en la portada (plantilla: se cambian por
 * restaurante, docs/34). Son platos reales del negocio: las fotos que el
 * dueño mandó el 4-nov-2026, recreadas con IA a partir de fotos de sus
 * platos. Una por cada cosa que nombra el texto de la sección: el cordero, la
 * parrilla, las hamburguesas y la cocina tradicional ecuatoriana. El texto
 * alternativo de cada una está en `home.story.photos.<key>` (7 idiomas).
 */
export const STORY_PHOTOS = [
  { key: "lamb", src: "/fotos/corte-de-brazo-y-pierna.webp" },
  { key: "grill", src: "/fotos/parrillada-de-pollo.webp" },
  { key: "burger", src: "/fotos/big-smash.webp" },
  { key: "tradition", src: "/fotos/seco-de-chivo.webp" },
] as const;

/** Medidas de cada archivo, en píxeles (4:5, como las originales). */
export const STORY_PHOTO_SIZE = { width: 640, height: 800 } as const;
