/**
 * Los dos temas de la web y del panel (docs/07): el `data-theme` del
 * `<html>`, que pone el script anti-FOUC de `app/layout.tsx` antes de pintar
 * y cambia el botón sol/luna (`components/ThemeToggle.tsx`).
 */
export const THEMES = ["light", "dark"] as const;
export type Theme = (typeof THEMES)[number];

/**
 * Clase que deja ver un elemento solo en un tema (la regla está en
 * `app/globals.css`, «Una imagen por tema»). Sirve para lo que tiene una
 * versión por tema, como el logo oficial: van las dos y el CSS muestra la del
 * tema activo desde el primer pintado, sin esperar a React.
 */
export const THEME_ONLY_CLASS: Record<Theme, string> = {
  light: "ojo-solo-claro",
  dark: "ojo-solo-oscuro",
};

/** Una imagen con su versión clara y su versión oscura. */
export type ThemedSources = Record<Theme, string>;

/** Las dos versiones de una imagen, cada una con la clase de su tema. */
export function themedSources(
  sources: ThemedSources
): { theme: Theme; src: string; className: string }[] {
  return THEMES.map((theme) => ({
    theme,
    src: sources[theme],
    className: THEME_ONLY_CLASS[theme],
  }));
}
