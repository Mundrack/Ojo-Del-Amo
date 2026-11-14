/**
 * Interruptores por módulo (H14, docs/21): la misma lista que
 * `set_module_switch` en la base (la prueba unitaria lo comprueba). Cada
 * fase que trae un módulo lo enciende al cerrar; mientras tanto, apagado.
 */
export const MODULE_KEYS = [
  "module_mapa",
  "module_clientes",
  "module_envios",
  "module_facturacion",
  "module_personalizacion",
  "module_sucursales",
  "module_caja",
  "module_rrhh",
  "module_declaraciones",
  "module_activos",
  "module_contabilidad",
] as const;
export type ModuleKey = (typeof MODULE_KEYS)[number];

export type ModuleSwitches = Record<ModuleKey, boolean>;

/** Lo que devuelve `get_module_switches` convertido a un mapa completo (lo que falte, apagado). */
export function parseModuleSwitches(data: unknown): ModuleSwitches {
  const raw =
    typeof data === "object" && data !== null ? (data as Record<string, unknown>) : {};
  const out = {} as ModuleSwitches;
  for (const key of MODULE_KEYS) out[key] = raw[key] === true;
  return out;
}
