import ThemedImage from "./ThemedImage";
import { cn } from "@/lib/utils";
import { BRAND, BRAND_LOGOS } from "@/lib/brand";

/**
 * Logo de la marca: el oficial del 4-nov-2026 (`BRAND_LOGOS` en
 * lib/brand.ts), en su versión clara o oscura según el tema (`ThemedImage`).
 *
 * - `mark`: solo el emblema (el cordero en su círculo).
 * - `full`: el emblema con el nombre y el lema escritos al lado, para las
 *   barras de arriba, donde el logo completo no cabe a lo alto.
 * - `stacked`: el logo completo tal como lo diseñó el dueño (emblema, nombre
 *   y lema), para el pie de la web y las pantallas del panel.
 */
type Variant = "mark" | "full" | "stacked";
type Size = "sm" | "md" | "lg" | "xl";

/** En píxeles: el lado del emblema y el ancho del logo completo. */
const sizeMap: Record<
  Size,
  { mark: number; stacked: number; title: string; subtitle: string }
> = {
  sm: { mark: 32, stacked: 120, title: "text-base", subtitle: "text-[9px]" },
  md: { mark: 40, stacked: 160, title: "text-lg", subtitle: "text-[10px]" },
  lg: { mark: 56, stacked: 200, title: "text-2xl", subtitle: "text-xs" },
  xl: { mark: 96, stacked: 260, title: "text-4xl", subtitle: "text-sm" },
};

export default function Logo({
  variant = "full",
  size = "md",
  className,
}: {
  variant?: Variant;
  size?: Size;
  className?: string;
}) {
  const s = sizeMap[size];
  // El texto de la imagen es el nombre y el lema, que no se traducen (lib/brand.ts).
  const fullName = `${BRAND.name} · ${BRAND.slogan}`;

  if (variant === "stacked") {
    const { width, height } = BRAND_LOGOS.full;
    return (
      <span className={cn("inline-flex", className)}>
        <ThemedImage
          sources={BRAND_LOGOS.full}
          alt={fullName}
          width={s.stacked}
          height={Math.round((s.stacked * height) / width)}
        />
      </span>
    );
  }

  const mark = (alt: string) => (
    <ThemedImage
      sources={BRAND_LOGOS.emblem}
      alt={alt}
      width={s.mark}
      height={s.mark}
      className="flex-none"
    />
  );

  if (variant === "mark") {
    return <span className={cn("inline-flex", className)}>{mark(BRAND.name)}</span>;
  }

  // Full (horizontal): el emblema es decorativo, el nombre ya va escrito.
  return (
    <div className={cn("inline-flex items-center gap-3", className)}>
      {mark("")}
      <div className="leading-tight">
        <p className={cn("font-display gradient-text-gold tracking-wide", s.title)}>
          {BRAND.name}
        </p>
        <p className={cn("tracking-[0.3em] uppercase text-ojo-muted mt-0.5", s.subtitle)}>
          {BRAND.slogan}
        </p>
      </div>
    </div>
  );
}
