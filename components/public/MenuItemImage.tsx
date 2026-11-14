import Image from "next/image";
import ThemedImage from "@/components/brand/ThemedImage";
import { BRAND_LOGOS } from "@/lib/brand";
import { isOptimizableImage } from "@/lib/menu-images";
import { cn } from "@/lib/utils";

/** El emblema del plato sin foto, en píxeles (el mayor de sus dos tamaños). */
const PLACEHOLDER_EMBLEM_PX = 80;

/**
 * Muestra la imagen del plato si existe; si no, el emblema de la marca, tenue,
 * sobre un fondo dorado suave. Mantiene el mismo aspect ratio
 * en todos los tamaños para que la grilla nunca "salte". F-178: una URL manual
 * de otro sitio también da el emblema (con ella `next/image` rompía la página).
 */
export default function MenuItemImage({
  url,
  alt,
  className,
  ratio = "4/3",
}: {
  url: string | null | undefined;
  alt: string;
  className?: string;
  ratio?: "4/3" | "1/1" | "16/9";
}) {
  const aspect =
    ratio === "1/1"
      ? "aspect-square"
      : ratio === "16/9"
        ? "aspect-video"
        : "aspect-[4/3]";

  return (
    <div
      className={cn(
        "relative w-full overflow-hidden rounded-2xl bg-ojo-graphite/70",
        aspect,
        className
      )}
    >
      {isOptimizableImage(url, process.env.NEXT_PUBLIC_SUPABASE_URL) ? (
        <Image
          src={url as string}
          alt={alt}
          fill
          sizes="(max-width: 640px) 100vw, (max-width: 1024px) 50vw, 33vw"
          className="object-cover"
        />
      ) : (
        <div className="absolute inset-0 grid place-items-center bg-gradient-to-br from-ojo-gold/15 via-ojo-charcoal to-ojo-black">
          <ThemedImage
            sources={BRAND_LOGOS.emblem}
            alt=""
            width={PLACEHOLDER_EMBLEM_PX}
            height={PLACEHOLDER_EMBLEM_PX}
            className="w-16 h-16 md:w-20 md:h-20 opacity-60"
          />
        </div>
      )}
    </div>
  );
}
