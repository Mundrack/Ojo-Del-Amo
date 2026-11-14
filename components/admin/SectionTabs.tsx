"use client";

import { useId, useTransition } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import type { LucideIcon } from "lucide-react";
import { cn } from "@/lib/utils";
import { useHydrated } from "@/lib/use-hydrated";
import { activeTab, type TabGroup, type TabLink } from "@/lib/section-tabs-pure";

/**
 * El aspecto de siempre de cada barra: `tabs`, subrayado (las secciones);
 * `pills`, redondos con borde (subpestañas de RRHH); `chips`, redondos con la
 * activa rellena (Gastos, filtros de Órdenes y periodos del Contraste).
 */
type Variant = "tabs" | "pills" | "chips";

interface SectionTabsProps {
  /** Nombre de la barra para el lector de pantalla y título del selector del celular. */
  label: string;
  /** Las pestañas en grupos; un grupo sin `label` va sin título. */
  groups: readonly TabGroup[];
  variant?: Variant;
  /** Icono de cada pestaña por su clave (Gastos). */
  icons?: Readonly<Record<string, LucideIcon>>;
  className?: string;
  testId?: string;
}

const LINK: Record<Variant, { base: string; on: string; off: string }> = {
  tabs: {
    base: "inline-flex items-center gap-2 px-3 py-3 text-sm border-b-2 -mb-px whitespace-nowrap transition-colors",
    on: "border-ojo-gold text-ojo-gold",
    off: "border-transparent text-ojo-cream/70 hover:text-ojo-cream",
  },
  pills: {
    base: "inline-flex items-center gap-2 rounded-full border px-4 py-1.5 text-sm whitespace-nowrap transition-colors",
    on: "border-ojo-gold bg-ojo-gold/15 text-ojo-gold",
    off: "border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold",
  },
  chips: {
    base: "inline-flex items-center gap-2 rounded-full border px-4 py-2 text-xs md:text-sm whitespace-nowrap transition-colors",
    on: "bg-ojo-gold text-ojo-black border-ojo-gold",
    off: "border-ojo-line text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold",
  },
};

// Sin `flex`: la fila de la PC lleva `hidden md:flex` y tailwind-merge
// borraría el `hidden` al juntarlo con un `flex` (se vería en el celular).
const ROW: Record<Variant, string> = {
  tabs: "flex-wrap gap-x-1",
  pills: "flex-wrap gap-2",
  chips: "flex-wrap gap-2",
};

/**
 * Pestañas que no se esconden (fila 2.2 del plan de la fase 2). En PC y
 * tableta bajan a otra fila, sin barra deslizable (ninguna opción queda
 * fuera de la vista); en el celular (y, con grupos, donde no caben en 3
 * filas), un selector con la lista completa, con sus grupos como `optgroup`. Una sola pieza para las ocho secciones, las
 * subpestañas de RRHH y de Finanzas y los filtros de Órdenes. Solo dibuja
 * lo que recibe: qué pestañas abre cada persona lo decide quien la llama
 * (`buildSectionTabs`) y, al leer, la base.
 */
export default function SectionTabs({
  label,
  groups,
  variant = "tabs",
  icons,
  className,
  testId,
}: SectionTabsProps) {
  const t = useTranslations("admin.tabs");
  const router = useRouter();
  // Antes de hidratar, elegir en el selector no haría nada: nace deshabilitado.
  const hydrated = useHydrated();
  // Mientras llega la pantalla elegida (algunas tardan segundos en el
  // servidor), el selector lo anuncia en vez de parecer que no hizo nada.
  const [navigating, startNavigation] = useTransition();
  const id = useId();
  const visible = groups.filter((g) => g.tabs.length > 0);
  if (visible.length === 0) return null;
  const current = activeTab(visible);
  const grouped = visible.some((g) => g.label);
  // En el celular las pestañas son un selector: titila él (6.1 B).
  const alerting = visible.some((g) => g.tabs.some((tab) => tab.alert && !tab.active));
  // Con grupos (Configuración), las filas solo si la barra mide 36rem o más
  // (`@xl` del contenedor): en una tableta en vertical, con el menú lateral,
  // quedan ~27rem y los grupos ocupaban 4 o 5 filas (el tope es 3). Ahí va
  // el selector, igual que en el celular. Sin grupos alcanza con `md`.
  const pick = grouped ? "@xl:hidden" : "md:hidden";
  const optionText = (tab: TabLink) =>
    tab.count ? t("with_count", { label: tab.label, count: tab.count }) : tab.label;
  const options = (tabs: readonly TabLink[]) =>
    tabs.map((tab) => (
      <option key={tab.key} value={tab.href}>
        {optionText(tab)}
      </option>
    ));
  const links = (tabs: readonly TabLink[]) =>
    tabs.map((tab) => (
      <TabAnchor key={tab.key} tab={tab} variant={variant} icon={icons?.[tab.key]} />
    ));

  return (
    <nav
      aria-label={label}
      className={cn("@container print:hidden", className)}
      data-testid={testId}
    >
      <div className={pick}>
        <label
          htmlFor={`${id}-select`}
          className="mb-1 block text-[10px] tracking-[0.2em] uppercase text-ojo-muted"
        >
          {label}
        </label>
        <select
          // Al cambiar de pantalla, el selector vuelve a nacer con la nueva activa.
          key={current?.href ?? ""}
          id={`${id}-select`}
          defaultValue={current?.href ?? ""}
          disabled={!hydrated}
          onChange={(e) => {
            const href = e.target.value;
            if (href) startNavigation(() => router.push(href));
          }}
          aria-busy={navigating || undefined}
          className={cn(
            "h-11 w-full rounded-xl border border-ojo-line px-3 text-sm text-ojo-cream focus:border-ojo-gold focus:outline-none disabled:opacity-60",
            (navigating || alerting) && "animate-pulse",
            alerting && "border-ojo-gold"
          )}
          data-testid={testId ? `${testId}-select` : undefined}
        >
          {!current && (
            <option value="" disabled>
              {t("choose")}
            </option>
          )}
          {visible.map((g) =>
            g.label ? (
              <optgroup key={g.key} label={g.label}>
                {options(g.tabs)}
              </optgroup>
            ) : (
              options(g.tabs)
            )
          )}
        </select>
      </div>

      {grouped ? (
        <div className="hidden @xl:flex flex-wrap gap-x-8 gap-y-4 border-b border-ojo-line">
          {visible.map((g) => (
            <div key={g.key} role="group" aria-labelledby={`${id}-${g.key}`}>
              <p
                id={`${id}-${g.key}`}
                className="px-3 text-[10px] tracking-[0.2em] uppercase text-ojo-muted"
              >
                {g.label}
              </p>
              <div className={cn("flex", ROW[variant])}>{links(g.tabs)}</div>
            </div>
          ))}
        </div>
      ) : (
        <div
          className={cn(
            "hidden md:flex",
            ROW[variant],
            variant === "tabs" && "border-b border-ojo-line"
          )}
        >
          {visible.map((g) => links(g.tabs))}
        </div>
      )}
    </nav>
  );
}

/** Un enlace de pestaña; la activa lleva `aria-current="page"`. */
function TabAnchor({
  tab,
  variant,
  icon: Icon,
}: {
  tab: TabLink;
  variant: Variant;
  icon?: LucideIcon;
}) {
  const style = LINK[variant];
  return (
    <Link
      href={tab.href}
      aria-current={tab.active ? "page" : undefined}
      className={cn(
        style.base,
        tab.active ? style.on : style.off,
        tab.pending && "opacity-70",
        tab.alert &&
          !tab.active &&
          "border-ojo-gold text-ojo-gold motion-safe:animate-pulse",
        "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ojo-gold"
      )}
      data-alert={tab.alert || undefined}
    >
      {Icon && <Icon className="h-4 w-4" aria-hidden />}
      {tab.label}
      {tab.count ? (
        <span className="rounded-full bg-ojo-ember/20 px-2 text-xs text-ojo-ember">
          {tab.count}
        </span>
      ) : null}
    </Link>
  );
}
