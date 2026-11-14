/**
 * Pestañas del panel que no se esconden (fila 2.2 del plan de la fase 2): lo
 * que comparten las ocho secciones con pestañas, las subpestañas y los
 * filtros de Órdenes. Módulo puro: arma los enlaces, decide cuál está activa,
 * deja solo las que los permisos abren y las agrupa; la pantalla
 * (`components/admin/SectionTabs.tsx`) solo las dibuja. La base vuelve a
 * decidir cada lectura: esconder una pestaña es comodidad, no seguridad.
 */

/** Una pestaña lista para dibujar. */
export interface TabLink {
  /** Identificador estable (la clave del texto o el valor del filtro). */
  key: string;
  /** A dónde lleva, con su `?consulta` si la tiene. */
  href: string;
  /** Texto visible, ya traducido. */
  label: string;
  /** true si es la pestaña de la pantalla actual (`aria-current="page"`). */
  active: boolean;
  /** Pestaña de una fase que todavía no llega («Se activa en …»): más tenue. */
  pending?: boolean;
  /** Número a la vista junto al nombre (p. ej. declaraciones por vencer). */
  count?: number;
  /** 6.1 B: hay algo nuevo que nadie abrió (la pestaña titila, p. ej. Reservas). */
  alert?: boolean;
}

/** Un grupo de pestañas; sin `label` se dibuja como lista sin título. */
export interface TabGroup {
  key: string;
  label?: string;
  tabs: TabLink[];
}

/** Lo mínimo de una pestaña declarada en `lib/*-sections.ts`. */
export interface SectionLike {
  key: string;
  /** Segmento de la URL; vacío = la portada de la sección. */
  slug: string;
  phase?: string;
}

/** Dirección de una pestaña: el segmento vacío es la portada de la sección. */
export function sectionHref(base: string, slug: string): string {
  return slug ? `${base}/${slug}` : base;
}

/**
 * true si la ruta actual está en la pestaña: la portada solo con la ruta
 * exacta (si no, estaría activa en todas); las demás también en sus
 * subrutas (`/admin/rrhh/nomina/…`).
 */
export function tabIsActive(path: string, href: string, exact: boolean): boolean {
  return exact ? path === href : path === href || path.startsWith(`${href}/`);
}

/** Opciones de `buildSectionTabs`. */
export interface SectionTabsOptions<S extends SectionLike> {
  /** Ruta de la sección (`/admin/configuracion`). */
  base: string;
  /** Ruta actual (`usePathname()`). */
  path: string;
  /** Texto de cada pestaña por su clave. */
  label: (key: string) => string;
  /** Deja solo las que abren los permisos de la persona; sin él, todas. */
  opens?: (section: S) => boolean;
  /** Consulta que viaja a las pestañas que ya existen (Marketing conserva sus filtros). */
  query?: string;
}

/**
 * Las pestañas de una sección en el orden de su lista, con su enlace y su
 * estado. Una pestaña futura no recibe la consulta: su pantalla no filtra.
 */
export function buildSectionTabs<S extends SectionLike>(
  sections: readonly S[],
  { base, path, label, opens, query }: SectionTabsOptions<S>
): TabLink[] {
  return sections
    .filter((s) => (opens ? opens(s) : true))
    .map((s) => {
      const href = sectionHref(base, s.slug);
      return {
        key: s.key,
        href: query && !s.phase ? `${href}?${query}` : href,
        label: label(s.key),
        active: tabIsActive(path, href, s.slug === ""),
        pending: Boolean(s.phase),
      };
    });
}

/**
 * Reparte las pestañas en grupos, en el orden de `groups`; dentro de cada
 * grupo quedan en el orden en que llegan. Un grupo que se queda sin
 * pestañas (por permisos) no se dibuja. Una pestaña sin grupo conocido
 * lanza un error: es un descuido al declarar la pestaña, y así lo atrapa
 * la prueba unitaria antes de que se pierda de la pantalla.
 */
export function groupTabs(
  tabs: readonly TabLink[],
  groups: readonly { key: string; label: string }[],
  groupOf: (tabKey: string) => string | undefined
): TabGroup[] {
  const known = new Set(groups.map((g) => g.key));
  for (const tab of tabs) {
    const group = groupOf(tab.key);
    if (!group || !known.has(group)) {
      throw new Error(`La pestaña «${tab.key}» no tiene un grupo conocido`);
    }
  }
  return groups
    .map((g) => ({ ...g, tabs: tabs.filter((tab) => groupOf(tab.key) === g.key) }))
    .filter((g) => g.tabs.length > 0);
}

/** La pestaña activa entre todos los grupos, o `null` si ninguna lo está. */
export function activeTab(groups: readonly TabGroup[]): TabLink | null {
  for (const group of groups) {
    const found = group.tabs.find((tab) => tab.active);
    if (found) return found;
  }
  return null;
}
