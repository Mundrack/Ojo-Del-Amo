import Image from "next/image";
import { themedSources, type ThemedSources } from "@/lib/theme-pure";
import { cn } from "@/lib/utils";

/**
 * Una imagen con una versión por tema (el logo oficial, docs/07). Las dos van
 * en el HTML y la regla «Una imagen por tema» de `app/globals.css` deja ver
 * solo la del tema activo, también antes de hidratar. La carga es la diferida
 * de `next/image` a propósito: así el navegador no descarga la versión oculta.
 * Por eso no acepta `priority` (la guía de `next/image` lo pide igual).
 */
export default function ThemedImage({
  sources,
  alt,
  width,
  height,
  className,
}: {
  sources: ThemedSources;
  /** Vacío si es decorativa (el nombre ya está escrito al lado). */
  alt: string;
  /** Lo que mide en pantalla, en píxeles: Next arma el 1x y el 2x. */
  width: number;
  height: number;
  className?: string;
}) {
  return (
    <>
      {themedSources(sources).map(({ theme, src, className: onlyIn }) => (
        <Image
          key={theme}
          src={src}
          alt={alt}
          width={width}
          height={height}
          className={cn(onlyIn, className)}
        />
      ))}
    </>
  );
}
