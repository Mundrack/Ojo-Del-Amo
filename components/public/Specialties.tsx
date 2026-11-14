"use client";

import { m } from "framer-motion";
import Image from "next/image";
import Link from "next/link";
import { ArrowUpRight } from "lucide-react";
import { useTranslations } from "next-intl";
import { useMoney } from "@/lib/i18n/use-format";
import { HOME_SPECIALTIES, specialtyPhoto, specialtyPrice } from "@/lib/specialties-pure";
import type { MenuItem } from "@/lib/types";
import { cn } from "@/lib/utils";

// Las especialidades de la portada (nombre del plato y acento) están en
// lib/specialties-pure.ts; etiqueta y descripción viven en messages/*.json.
// La foto es la del mismo plato en la carta, si la tiene (4-nov).
const SPECIALS = HOME_SPECIALTIES;
/** Lo que mide cada tarjeta: cuatro en fila desde lg, dos desde sm. */
const CARD_SIZES =
  "(min-width: 1280px) 290px, (min-width: 1024px) 25vw, (min-width: 640px) 50vw, 100vw";

export default function Specialties({ items }: { items: MenuItem[] }) {
  const t = useTranslations("home.specialties");
  const money = useMoney();
  const specials = SPECIALS.map((s) => {
    const price = specialtyPrice(items, s.name);
    const photo = specialtyPhoto(items, s.name, process.env.NEXT_PUBLIC_SUPABASE_URL);
    return {
      ...s,
      photo,
      tag: t(`items.${s.key}.tag`),
      desc: t(`items.${s.key}.desc`),
      priceLabel: price
        ? price.from
          ? t("from_price", { price: money(price.value) })
          : money(price.value)
        : null,
    };
  });
  return (
    <section className="relative py-32 md:py-40">
      <div className="mx-auto max-w-7xl px-5 md:px-8">
        <div className="flex flex-col md:flex-row md:items-end md:justify-between gap-6 mb-16">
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
              className="mt-4 font-display text-4xl md:text-6xl text-ojo-cream max-w-2xl"
            >
              {t("title_1")} <span className="gradient-text-gold">{t("title_2")}</span>
            </m.h2>
          </div>
          <Link
            href="/menu"
            className="group inline-flex items-center gap-2 text-ojo-cream hover:text-ojo-gold transition-colors self-start"
          >
            {t("see_full_menu")}
            <ArrowUpRight className="w-4 h-4 transition-transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
          </Link>
        </div>

        <div className="grid gap-6 sm:grid-cols-2 lg:grid-cols-4">
          {specials.map((s, i) => (
            <m.article
              key={s.name}
              initial={{ opacity: 0, y: 40 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, margin: "-80px" }}
              transition={{ duration: 0.7, delay: i * 0.08 }}
              className="group relative overflow-hidden rounded-3xl card-elevated aspect-[4/5] flex flex-col justify-between p-6"
            >
              {s.photo ? (
                <>
                  <Image
                    src={s.photo.src}
                    alt={t("photo_alt", { name: s.photo.dish })}
                    fill
                    sizes={CARD_SIZES}
                    className="object-cover transition-transform duration-700 group-hover:scale-105"
                  />
                  {/* Velo del color del fondo: el texto de abajo se lee en los dos temas. */}
                  <div className="absolute inset-0 bg-gradient-to-t from-ojo-black from-35% via-ojo-black/85 via-55% to-transparent to-90%" />
                </>
              ) : (
                <div
                  className={`absolute -top-24 -right-24 w-64 h-64 rounded-full bg-gradient-to-br ${s.accent} blur-3xl opacity-70 group-hover:opacity-100 transition-opacity duration-700`}
                />
              )}
              <div className="relative">
                <span
                  className={cn(
                    "text-[10px] tracking-[0.3em] uppercase text-ojo-gold-soft",
                    s.photo && "rounded-full bg-ojo-black/85 px-2.5 py-1"
                  )}
                >
                  {s.tag}
                </span>
              </div>
              <div className="relative">
                <h3 className="font-display text-2xl md:text-3xl text-ojo-cream leading-tight">
                  {s.name}
                </h3>
                <p className="mt-3 text-sm text-ojo-cream/70 leading-relaxed line-clamp-4">
                  {s.desc}
                </p>
                <div className="mt-6 flex items-center justify-between">
                  <span className="font-display text-xl gradient-text-gold">
                    {s.priceLabel ?? ""}
                  </span>
                  <Link
                    href="/pedido"
                    className="w-9 h-9 rounded-full border border-ojo-line group-hover:border-ojo-gold grid place-items-center text-ojo-cream/70 group-hover:text-ojo-gold transition-all"
                    aria-label={t("order_item", { name: s.name })}
                  >
                    <ArrowUpRight className="w-4 h-4" />
                  </Link>
                </div>
              </div>
            </m.article>
          ))}
        </div>
      </div>
    </section>
  );
}
