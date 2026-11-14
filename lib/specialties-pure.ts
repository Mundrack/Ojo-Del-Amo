import { isOptimizableImage } from "@/lib/menu-images";
import type { MenuItem } from "@/lib/types";

/**
 * Especialidades de la portada (plantilla: se cambian por restaurante). El
 * nombre es la llave para buscar el plato en la carta real, así que debe ser
 * EXACTO (lo exige tests/unit/menu-respaldo.test.ts contra la carta de
 * respaldo, que es la misma del seed). El precio y la foto salen de la carta.
 */
export const HOME_SPECIALTIES = [
  {
    key: "rack",
    name: "Rack de Cordero",
    accent: "from-ojo-glow-ember/40 to-transparent",
  },
  { key: "oveja", name: "Oveja Negra", accent: "from-ojo-glow/40 to-transparent" },
  { key: "yaguarlocro", name: "Yaguarlocro", accent: "from-ojo-red/40 to-transparent" },
  {
    key: "parrillada",
    name: "Super Parrillada Personal",
    accent: "from-ojo-glow/30 to-transparent",
  },
] as const;

/** El plato de la carta real de una especialidad (por su nombre exacto), o `null`. */
export function specialtyItem(items: MenuItem[], name: string): MenuItem | null {
  const wanted = name.trim().toLowerCase();
  return items.find((i) => i.name.trim().toLowerCase() === wanted) ?? null;
}

/**
 * Precio que muestra la portada para una especialidad (H06d, clean-code-1):
 * se busca el plato por nombre en la carta real; si tiene variantes, la más
 * barata con «desde». Devuelve `null` si el plato no está en la carta, y la
 * tarjeta se queda sin precio en vez de inventar uno.
 */
export function specialtyPrice(
  items: MenuItem[],
  name: string
): { value: number; from: boolean } | null {
  const item = specialtyItem(items, name);
  if (!item) return null;
  const variants = (item.variants ?? [])
    .map((v) => Number(v.price))
    .filter((p) => Number.isFinite(p) && p > 0);
  if (variants.length > 0) {
    return { value: Math.min(...variants), from: variants.length > 1 };
  }
  const price = Number(item.price);
  return Number.isFinite(price) && price > 0 ? { value: price, from: false } : null;
}

/**
 * La foto de una especialidad (4-nov-2026): la del mismo plato en la carta,
 * la que el dueño sube en Menú, así no hay una segunda copia que se quede
 * vieja. Solo si `next/image` la puede mostrar (F-178, `isOptimizableImage`);
 * si no, `null` y la tarjeta queda con su brillo, sin foto inventada.
 */
export function specialtyPhoto(
  items: MenuItem[],
  name: string,
  supabaseUrl: string | undefined
): { src: string; dish: string } | null {
  const item = specialtyItem(items, name);
  const src = item?.image_url;
  return item && src && isOptimizableImage(src, supabaseUrl)
    ? { src, dish: item.name }
    : null;
}
