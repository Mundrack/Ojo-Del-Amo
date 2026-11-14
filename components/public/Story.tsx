"use client";

import { m } from "framer-motion";
import Image from "next/image";
import { Flame, Award, Utensils, MapPin } from "lucide-react";
import { useTranslations } from "next-intl";
import { STORY_PHOTO_SIZE, STORY_PHOTOS } from "@/lib/home-photos-pure";

const POINTS = [
  { key: "fire", icon: Flame },
  { key: "cuts", icon: Award },
  { key: "tradition", icon: Utensils },
  { key: "place", icon: MapPin },
] as const;

/** Lo que mide cada foto en pantalla: cuatro en fila desde md, dos en el teléfono. */
const PHOTO_SIZES = "(min-width: 1280px) 296px, (min-width: 768px) 25vw, 50vw";

export default function Story() {
  const t = useTranslations("home.story");
  const points = POINTS.map((p) => ({
    ...p,
    title: t(`points.${p.key}.title`),
    text: t(`points.${p.key}.text`),
  }));
  return (
    <section className="relative py-32 md:py-40">
      <div className="mx-auto max-w-7xl px-5 md:px-8 grid md:grid-cols-2 gap-16 items-center">
        <div>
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
            initial={{ opacity: 0, y: 30 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true }}
            transition={{ duration: 0.9, delay: 0.1 }}
            className="mt-4 font-display text-4xl md:text-5xl text-ojo-cream leading-[1.05]"
          >
            {t("title_1")} <span className="gradient-text-gold">{t("title_2")}</span>
          </m.h2>
          <m.p
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true }}
            transition={{ duration: 0.9, delay: 0.2 }}
            className="mt-8 text-lg text-ojo-cream/70 leading-relaxed"
          >
            {t("p1")}
          </m.p>
          <m.p
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true }}
            transition={{ duration: 0.9, delay: 0.3 }}
            className="mt-4 text-lg text-ojo-cream/70 leading-relaxed"
          >
            {t("p2")}
          </m.p>
        </div>

        <div className="grid grid-cols-2 gap-4">
          {points.map((p, i) => (
            <m.div
              key={p.key}
              initial={{ opacity: 0, y: 40 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ duration: 0.7, delay: i * 0.1 }}
              className="card-elevated rounded-3xl p-6 md:p-7"
            >
              <div className="w-11 h-11 rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
                <p.icon className="w-5 h-5" />
              </div>
              <h3 className="mt-4 font-display text-xl text-ojo-cream">{p.title}</h3>
              <p className="mt-2 text-sm text-ojo-cream/70 leading-relaxed">{p.text}</p>
            </m.div>
          ))}
        </div>
      </div>

      {/* Las cuatro cosas que nombra el texto, en fotos de sus platos (4-nov).
          Sin entrada animada: se ven aunque no se baje ni haya JavaScript. */}
      <div className="mx-auto max-w-7xl px-5 md:px-8 mt-16 grid grid-cols-2 md:grid-cols-4 gap-4">
        {STORY_PHOTOS.map((photo) => (
          <Image
            key={photo.key}
            src={photo.src}
            alt={t(`photo_${photo.key}`)}
            width={STORY_PHOTO_SIZE.width}
            height={STORY_PHOTO_SIZE.height}
            sizes={PHOTO_SIZES}
            className="h-auto w-full rounded-3xl border border-ojo-line object-cover"
          />
        ))}
      </div>
    </section>
  );
}
