"use client";

import { m, useScroll, useTransform } from "framer-motion";
import { useRef } from "react";
import Link from "next/link";
import Image from "next/image";
import { ArrowRight, Flame } from "lucide-react";
import { useTranslations } from "next-intl";
import ThemedImage from "@/components/brand/ThemedImage";
import { BRAND_LOGOS } from "@/lib/brand";
import { HOME_CATEGORIES } from "@/lib/home-categories";
import { ORDER_TYPES } from "@/lib/types";

/** El emblema en el centro del «ojo» (desde md) y el de fondo del teléfono, en píxeles. */
const IRIS_EMBLEM_PX = 256;
const PHONE_EMBLEM_PX = 224;

export default function Hero({ foundedYear }: { foundedYear: number | null }) {
  const t = useTranslations("home.hero");
  // Cifras verificables (docs/00 E2): se calculan desde los datos o no se muestran.
  const stats = [
    ...(foundedYear
      ? [{ k: `${new Date().getFullYear() - foundedYear}+`, v: t("stat_years") }]
      : []),
    { k: String(HOME_CATEGORIES.length), v: t("stat_categories") },
    { k: String(ORDER_TYPES.length), v: t("stat_order_types") },
  ];
  const ref = useRef<HTMLElement>(null);
  const { scrollYProgress } = useScroll({
    target: ref,
    offset: ["start start", "end start"],
  });
  const y = useTransform(scrollYProgress, [0, 1], [0, 220]);
  const opacity = useTransform(scrollYProgress, [0, 0.9], [1, 0]);
  const scale = useTransform(scrollYProgress, [0, 1], [1, 1.15]);

  return (
    <section
      ref={ref}
      className="relative min-h-[100svh] w-full overflow-hidden flex items-center"
    >
      {/* Fondo: la parrilla con brasas + capas que la adaptan al tema.
          Los velos usan bg-ojo-black, que es crema en tema claro y negro en
          oscuro, así que la foto se aclara u oscurece sola según el tema. */}
      <m.div style={{ scale }} className="absolute inset-0">
        <Image
          src="/hero-parrilla.webp"
          alt={t("image_alt")}
          fill
          priority
          sizes="100vw"
          className="object-cover"
        />
        {/* Velo base: tapa más en el claro (--ojo-hero-veil, F-485) */}
        <div className="absolute inset-0 hero-veil" />
        {/* Refuerzo a la izquierda, donde va el titular */}
        <div className="absolute inset-0 bg-gradient-to-r from-ojo-black/75 via-ojo-black/30 to-transparent" />
        {/* Tinte dorado de la marca */}
        <div className="absolute inset-0 gradient-radial-gold opacity-40" />
      </m.div>

      {/* Viñeta — sigue el color de fondo del tema activo */}
      <div className="pointer-events-none absolute inset-0 bg-[radial-gradient(ellipse_at_center,transparent_20%,var(--ojo-black)_88%)]" />

      {/* Círculo iris animado (el "ojo"): el emblema oficial es la pupila */}
      <m.div
        initial={{ scale: 0.4, opacity: 0 }}
        animate={{ scale: 1, opacity: 1 }}
        transition={{ duration: 2.2, ease: [0.16, 1, 0.3, 1] }}
        className="pointer-events-none absolute -right-40 top-1/2 -translate-y-1/2 w-[900px] h-[900px] hidden md:block"
      >
        {/* Anillos y disco con el dorado de brillo: --ojo-gold es café en el claro (F-485). */}
        <div className="absolute inset-0 rounded-full border border-ojo-glow/20" />
        <div className="absolute inset-8 rounded-full border border-ojo-glow/15" />
        <div className="absolute inset-16 rounded-full border border-ojo-glow/10" />
        <div className="absolute inset-32 rounded-full border border-ojo-glow/25 bg-gradient-to-br from-ojo-glow/20 to-transparent" />
        <div className="absolute inset-56 rounded-full bg-ojo-black border-4 border-ojo-glow/40 grid place-items-center overflow-hidden">
          <div className="absolute inset-0 rounded-full bg-[radial-gradient(circle_at_50%_30%,rgba(217,183,106,0.35),transparent_65%)]" />
          <m.div
            initial={{ opacity: 0, y: 12 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ delay: 1.2, duration: 1.2, ease: [0.16, 1, 0.3, 1] }}
            className="relative"
          >
            <ThemedImage
              sources={BRAND_LOGOS.emblem}
              alt=""
              width={IRIS_EMBLEM_PX}
              height={IRIS_EMBLEM_PX}
              className="drop-shadow-[0_0_18px_rgba(201,162,75,0.35)]"
            />
          </m.div>
        </div>
      </m.div>

      {/* Emblema decorativo del teléfono — sutil detrás del texto */}
      <m.div
        initial={{ opacity: 0, scale: 0.8 }}
        animate={{ opacity: 0.12, scale: 1 }}
        transition={{ duration: 2, ease: "easeOut", delay: 0.6 }}
        className="pointer-events-none absolute md:hidden top-24 right-6"
      >
        <ThemedImage
          sources={BRAND_LOGOS.emblem}
          alt=""
          width={PHONE_EMBLEM_PX}
          height={PHONE_EMBLEM_PX}
        />
      </m.div>

      <m.div
        style={{ y, opacity }}
        className="relative z-10 mx-auto max-w-7xl w-full px-5 md:px-8 pt-32 md:pt-24 pb-16"
      >
        <m.div
          initial={{ opacity: 0, y: 30 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ delay: 0.4, duration: 0.9 }}
          className="inline-flex items-center gap-2 rounded-full border border-ojo-gold/40 bg-ojo-gold/10 px-4 py-1.5 text-xs tracking-[0.2em] uppercase text-ojo-gold-soft"
        >
          <Flame className="w-3.5 h-3.5" />
          {t("badge")}
        </m.div>

        {/* DR30 (B9.4): el título, el subtítulo y los botones nacen visibles,
            con o sin JavaScript; la entrada animada queda en los adornos. */}
        <h1 className="mt-8 font-display text-5xl sm:text-6xl md:text-7xl lg:text-8xl leading-[0.95]">
          <span className="block text-ojo-cream">{t("title_1")}</span>
          <span className="block gradient-text-gold">{t("title_2")}</span>
        </h1>

        <p className="mt-8 max-w-xl text-lg md:text-xl text-ojo-cream/70 leading-relaxed">
          {t("subtitle")}
        </p>

        <div className="mt-10 flex flex-wrap items-center gap-4">
          <Link
            href="/pedido"
            className="group inline-flex items-center gap-3 rounded-full bg-ojo-gold text-ojo-black px-7 py-4 text-base font-medium hover:bg-ojo-gold-soft transition-all hover:scale-[1.03] active:scale-95"
          >
            {t("cta_order")}
            <ArrowRight className="w-4 h-4 transition-transform group-hover:translate-x-1" />
          </Link>
          <Link
            href="/menu"
            className="group inline-flex items-center gap-3 rounded-full border border-ojo-line hover:border-ojo-gold text-ojo-cream px-7 py-4 text-base transition-all hover:bg-ojo-gold/5"
          >
            {t("cta_menu")}
          </Link>
        </div>

        <m.div
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          transition={{ delay: 1.4, duration: 1 }}
          className="mt-16 flex gap-8 flex-wrap"
        >
          {stats.map((s) => (
            <div key={s.v} className="flex flex-col">
              <p className="font-display text-2xl md:text-3xl gradient-text-gold">
                {s.k}
              </p>
              <p className="text-xs tracking-widest uppercase text-ojo-muted mt-1">
                {s.v}
              </p>
            </div>
          ))}
        </m.div>
      </m.div>

      {/* Indicador scroll. Solo desde md: en el celular la fila de cifras llega
          hasta abajo y «Descubre» se le encimaba (20-oct). */}
      <m.div
        initial={{ opacity: 0 }}
        animate={{ opacity: 1 }}
        transition={{ delay: 1.6, duration: 1 }}
        className="absolute bottom-8 left-1/2 -translate-x-1/2 z-10 hidden md:flex flex-col items-center gap-2 text-ojo-muted"
      >
        <span className="text-[10px] tracking-[0.4em] uppercase">{t("discover")}</span>
        <m.div
          animate={{ y: [0, 8, 0] }}
          transition={{ duration: 2, repeat: Infinity, ease: "easeInOut" }}
          className="w-px h-10 bg-gradient-to-b from-ojo-gold to-transparent"
        />
      </m.div>
    </section>
  );
}
