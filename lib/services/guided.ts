import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { parseGuidedConfig, type GuidedConfig } from "@/lib/guided-config-pure";
import {
  parseBranchPortions,
  parseBranchSoldOut,
  type ByBranch,
  type MenuPortions,
} from "@/lib/menu-portions-pure";

/**
 * La configuración pública del pedido guiado (6.1, `get_guided_config`):
 * null si la base no respondió (quien llama usa la de fábrica).
 */
export async function fetchGuidedConfig(): Promise<GuidedConfig | null> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("get_guided_config");
  return error ? null : parseGuidedConfig(data);
}

/**
 * Platos agotados al elegir (28-oct, `menu_portions_available`): las
 * porciones que alcanzan ahora, solo para el personal. null si la base no
 * respondió o negó (el panel sigue como antes y `create_order` decide).
 * Desde D117, las de la principal y las de cada sucursal.
 */
export async function fetchMenuPortions(): Promise<ByBranch<MenuPortions> | null> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("menu_portions_available");
  return error ? null : parseBranchPortions(data);
}

/**
 * F-244 (web): qué platos de la carta pública están agotados ahora
 * (`menu_sold_out`, sin cantidades). null si la base no respondió o no dio
 * `ok` (un tope de intentos, por ejemplo): la carta sigue como antes y
 * `create_order` decide al confirmar. Desde D117, lo de la principal y lo de
 * cada sucursal que recibe pedidos de la web.
 */
export async function fetchMenuSoldOut(): Promise<ByBranch<Set<string>> | null> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("menu_sold_out");
  return error ? null : parseBranchSoldOut(data);
}
