import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  rpcAs,
  session,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Stock por sucursal (D117): con una segunda sucursal de la misma empresa,
 * Inventario muestra el selector de sucursal; el admin traslada stock de un
 * insumo desde la principal con su motivo, la otra sucursal lo ve y el libro
 * tiene las dos patas «traslado». Al final el insumo se borra (con sus
 * movimientos y sus saldos) y la sucursal de prueba queda cerrada, que no
 * aparece en el selector. Solo en la CI (Supabase local). La limpieza va en
 * `test.afterEach` (undo.ts, lote 6): un `finally` no corre con el
 * `request` abierto si la prueba se pasa de tiempo.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const START = 10;
const MOVED = 4;

async function rest<T>(
  request: APIRequestContext,
  token: string,
  method: "GET" | "POST" | "DELETE",
  path: string,
  data?: object
): Promise<T> {
  const r = await request.fetch(`${URL}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    data,
  });
  const text = await r.text();
  return (text ? JSON.parse(text) : null) as T;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("Inventario con dos sucursales: elegir la sucursal y trasladar stock al costo (D117)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const admin = rpcAs(request, token);
  const switches = (await admin("get_module_switches", {}))?.data ?? {};
  const stamp = Date.now();
  const branchName = `E2E sucursal D117 ${stamp}`;
  const itemName = `E2E insumo D117 ${stamp}`;
  await admin("set_module_switch", { p_key: "module_sucursales", p_enabled: true });
  undo.push(() =>
    admin("set_module_switch", {
      p_key: "module_sucursales",
      p_enabled: switches.module_sucursales === true,
    })
  );
  // «Por abrir» basta: recibe traslados y no pide lo de la factura.
  const created = await admin("save_branch", {
    p: { name: branchName, status: "planned" },
  });
  expect(created.ok, JSON.stringify(created)).toBe(true);
  const branchId = created.id as string;
  // Sin stock, la sucursal de prueba se cierra (no se borra: su historia queda).
  undo.push(() =>
    admin("save_branch", { p: { id: branchId, name: branchName, status: "closed" } })
  );
  const [item] = await rest<{ id: string }[]>(request, token, "POST", "inventory_items", {
    name: itemName,
    unit: "kg",
    quantity: START,
    category: "e2e",
  });
  // El insumo se va con sus movimientos y sus saldos (antes de cerrar la sucursal).
  undo.push(() => rest(request, token, "DELETE", `inventory_items?id=eq.${item.id}`));
  await loginAdmin(page);
  await page.goto("/admin/inventario");
  const picker = page.getByTestId("inventory-branches");
  await expect(picker).toBeVisible();
  await expect(picker.getByRole("link", { name: branchName })).toBeVisible();

  // La tarjeta del insumo, como en inventario.spec (con «Archivar» y la
  // alerta manual, que siguen ahí al abrir el traslado).
  const card = page
    .locator("div")
    .filter({ has: page.getByText(itemName, { exact: true }) })
    .filter({ has: page.getByRole("button", { name: "Archivar", exact: true }) })
    .filter({ has: page.getByText("Alerta manual desde:") })
    .last();
  await card.getByTestId("transfer-open").click();
  const form = card.getByTestId("transfer-form");
  await form.getByLabel("Sucursal de destino").selectOption(branchId);
  await form.getByLabel("Cantidad a trasladar").fill(String(MOVED));
  await form.getByLabel("Motivo del traslado").fill("E2E traslado D117");
  await form.getByRole("button", { name: "Trasladar", exact: true }).click();
  await expect(page.getByText("Stock trasladado.")).toBeVisible();

  // La otra sucursal lo ve; el total del negocio no cambió.
  await page.goto(`/admin/inventario?sucursal=${branchId}`);
  await expect(
    page.getByTestId("inventory-branches").getByRole("link", { name: branchName })
  ).toHaveAttribute("aria-current", "page");
  const there = await admin("inventory_branch_stock", { p: { branch: branchId } });
  const row = (there.items as { id: string; quantity: number }[]).find(
    (i) => i.id === item.id
  );
  expect(Number(row?.quantity)).toBe(MOVED);
  const [total] = await rest<{ quantity: number }[]>(
    request,
    token,
    "GET",
    `inventory_items?id=eq.${item.id}&select=quantity`
  );
  expect(Number(total.quantity)).toBe(START);
  const moves = await admin("inventory_movements_list", {
    p: { item: item.id, kind: "traslado" },
  });
  const legs = moves.data as {
    transfer_id: string;
    quantity: number;
    branch_id: string;
  }[];
  expect(legs).toHaveLength(2);
  expect(new Set(legs.map((l) => l.transfer_id)).size).toBe(1);
  expect(legs.map((l) => Number(l.quantity)).sort((a, b) => a - b)).toEqual([
    -MOVED,
    MOVED,
  ]);
});
