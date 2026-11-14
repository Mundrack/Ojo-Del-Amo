import type { MetadataRoute } from "next";
import { DEFAULT_LOCALE } from "@/i18n/config";
import { BRAND, BRAND_COLORS, BRAND_ICONS } from "@/lib/brand";

/**
 * 6.9: el manifiesto de la web instalable (`/manifest.webmanifest`). En
 * iPhone los avisos con el teléfono bloqueado solo llegan a una web agregada
 * a la pantalla de inicio que se abre sola («standalone», iOS 16.4 o más);
 * en Android y en la computadora no hace falta instalarla. Solo lleva datos
 * de la marca (nombre, lema e íconos), sin textos de pantalla: así es
 * estático. Los íconos son el emblema oficial en su versión oscura, la del
 * fondo del manifiesto (192 y 512 para Android y Chrome, y el «maskable» con
 * margen para que Android lo recorte a su forma).
 */
const png = (icon: { url: string; size: number }) => ({
  src: icon.url,
  sizes: `${icon.size}x${icon.size}`,
  type: "image/png",
});

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: BRAND.name,
    short_name: BRAND.name,
    description: `${BRAND.name} · ${BRAND.slogan}`,
    lang: DEFAULT_LOCALE,
    start_url: "/",
    scope: "/",
    display: "standalone",
    background_color: BRAND_COLORS.background,
    theme_color: BRAND_COLORS.barDark,
    icons: [
      { ...png(BRAND_ICONS.appSmall), purpose: "any" },
      { ...png(BRAND_ICONS.appLarge), purpose: "any" },
      { ...png(BRAND_ICONS.appMaskable), purpose: "maskable" },
    ],
  };
}
