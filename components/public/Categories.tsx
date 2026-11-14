"use client";

import { m } from "framer-motion";
import Link from "next/link";
import { useTranslations } from "next-intl";
import {
  CAROUSEL_SHIFT,
  HOME_CATEGORIES,
  carouselLapSeconds,
  carouselTrack,
} from "@/lib/home-categories";

export default function Categories() {
  const t = useTranslations("home.categories");
  const tc = useTranslations("categories");
  const categories = HOME_CATEGORIES.map((c) => ({ ...c, label: tc(c.key) }));
  return (
    <section className="relative py-24 md:py-32 border-y border-ojo-line/60 bg-ojo-charcoal/40">
      <div className="mx-auto max-w-7xl px-5 md:px-8 mb-10">
        <m.p
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          transition={{ duration: 0.7 }}
          className="text-xs tracking-[0.4em] uppercase text-ojo-gold"
        >
          {t("kicker")}
        </m.p>
        <m.h2
          initial={{ opacity: 0, y: 20 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true }}
          transition={{ duration: 0.9, delay: 0.1 }}
          className="mt-3 font-display text-3xl md:text-5xl text-ojo-cream max-w-3xl"
        >
          {t("title_1", { count: HOME_CATEGORIES.length })}{" "}
          <span className="gradient-text-gold">{t("title_2")}</span>
        </m.h2>
      </div>

      {/* Hallazgo 99: la pista es la lista dos veces, sin relleno ni hueco al
          final (cada tarjeta lleva su margen), y una vuelta mueve justo una
          copia: el regreso al inicio no se nota. El relleno va afuera. */}
      <div className="relative overflow-hidden pl-5 md:pl-8">
        <m.div
          animate={{ x: ["0%", CAROUSEL_SHIFT] }}
          transition={{
            duration: carouselLapSeconds(HOME_CATEGORIES.length),
            repeat: Infinity,
            ease: "linear",
          }}
          className="flex w-max"
        >
          {carouselTrack(categories).map((c, i) => (
            <Link
              key={`${c.key}-${i}`}
              href="/menu"
              className="group flex-none w-56 h-40 mr-4 rounded-3xl card-elevated flex flex-col items-center justify-center gap-3 hover:border-ojo-gold transition-all"
            >
              <span className="text-4xl group-hover:scale-110 transition-transform">
                {c.icon}
              </span>
              <span className="text-sm text-ojo-cream/80 group-hover:text-ojo-gold transition-colors">
                {c.label}
              </span>
            </Link>
          ))}
        </m.div>
      </div>
    </section>
  );
}
