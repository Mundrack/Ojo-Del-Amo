import { expect, test } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, settle } from "./helpers";

/**
 * Red de seguridad (2026-10-10): toda página del panel se abre sin caer en
 * «Fue un error de nuestro lado». El error de Configuración → Datos y
 * retención (constante importada de un módulo "use client") pasó la CI
 * porque ninguna prueba abría esa página; esta lista crece con cada ruta
 * nueva (regla: toda pantalla nueva del panel se agrega aquí).
 */
const PANEL_ROUTES = [
  "/admin",
  "/admin/ordenes",
  // Revisión de 2.3: un pedido por su id (uno que no existe: «No encontramos ese pedido»).
  "/admin/ordenes?pedido=00000000-0000-0000-0000-000000000000",
  "/admin/menu",
  "/admin/inventario",
  "/admin/inventario/movimientos",
  "/admin/inventario/movimientos?tipo=merma",
  "/admin/inventario/produccion",
  // La ruta vieja de Compras lleva a Gastos → Stock.
  "/admin/compras",
  "/admin/gastos",
  "/admin/gastos/restaurante",
  "/admin/gastos/hogar",
  "/admin/gastos/stock",
  "/admin/finanzas",
  "/admin/finanzas/comparativo",
  "/admin/finanzas/diario",
  "/admin/finanzas/periodos",
  "/admin/finanzas/resultados",
  "/admin/finanzas/resultados?desde=2025-01-01&hasta=2025-03-31",
  "/admin/finanzas/platos",
  "/admin/finanzas/flujo",
  "/admin/finanzas/presupuesto",
  "/admin/finanzas/presupuesto?mes=2025-06",
  "/admin/finanzas/proyeccion",
  // D49: Cuándo vendo, sin y con filtros (lo raro se ignora, S11).
  "/admin/finanzas/cuando-vendo",
  "/admin/finanzas/cuando-vendo?desde=2025-01-01&hasta=2025-03-31&tipo=domicilio&canal=web&metrica=orders",
  "/admin/finanzas/cuando-vendo?sucursal=raro&tipo=raro&canal=raro&metrica=raro&desde=2025-13-01",
  // D49: el calendario del mes, con un mes y con uno raro (es el de hoy, S11).
  "/admin/finanzas/cuando-vendo/calendario",
  "/admin/finanzas/cuando-vendo/calendario?mes=2025-06",
  "/admin/finanzas/cuando-vendo/calendario?mes=2025-13",
  "/admin/finanzas/hogar",
  // P5b: lo que se perdió, por plato y por motivo.
  "/admin/finanzas/perdidas",
  "/admin/marketing",
  "/admin/marketing/platos",
  "/admin/marketing/dias-horas",
  "/admin/marketing/explorador",
  "/admin/marketing/sectores",
  "/admin/marketing/sectores?metric=orders",
  // Mapa por sectores: todos los chips (plato, sector y persona que no existen).
  "/admin/marketing/sectores?from=2025-04-01&to=2025-04-30&weekday=5&hour_from=18&hour_to=22&type=domicilio&channel=web&category=parrilla&item=00000000-0000-0000-0000-000000000000&zone=00000000-0000-0000-0000-000000000000&person=p:00000000-0000-0000-0000-000000000000&metric=avg_ticket",
  "/admin/marketing/clientes",
  "/admin/marketing/competencia",
  "/admin/marketing/compras",
  "/admin/marketing/contenido",
  "/admin/datos",
  "/admin/configuracion",
  "/admin/configuracion/pagos",
  "/admin/configuracion/datos",
  "/admin/configuracion/operacion",
  "/admin/configuracion/seguridad",
  "/admin/configuracion/idiomas",
  "/admin/configuracion/modulos",
  "/admin/configuracion/marketing",
  "/admin/configuracion/envios",
  "/admin/configuracion/facturacion",
  // 2026-10-20: la entidad legal va en la URL; una que no existe o rara no rompe la página.
  "/admin/configuracion/facturacion?entidad=00000000-0000-0000-0000-000000000000",
  "/admin/configuracion/facturacion?entidad=raro",
  "/admin/configuracion/integraciones",
  "/admin/configuracion/ia",
  "/admin/configuracion/automatizaciones",
  "/admin/configuracion/avisos",
  "/admin/gerencia",
  "/admin/gerencia/sucursales",
  "/admin/gerencia/roles",
  "/admin/gerencia/personal",
  "/admin/gerencia/caja",
  "/admin/gerencia/clientes",
  // 2.3: el historial de órdenes, sin y con filtros.
  "/admin/gerencia/ordenes",
  "/admin/gerencia/ordenes?desde=2024-03-01&hasta=2024-03-31&estado=pagadas&tipo=reserva&cliente=x",
  // 3.2: Gerencia → Facturación, sin y con filtros (un cursor raro se ignora).
  "/admin/gerencia/facturacion",
  "/admin/gerencia/facturacion?grupo=sin_comprobante&desde=2024-03-01&hasta=2024-03-31&buscar=x&ambiente=1&despues=raro",
  "/admin/gerencia/facturacion?grupo=notas",
  "/admin/rrhh",
  "/admin/rrhh/documentos",
  "/admin/rrhh/horarios",
  "/admin/rrhh/nomina",
  // Con parámetros: sin ellos estas páginas redirigen y no se dibujan.
  "/admin/rrhh/nomina/imprimir?nomina=00000000-0000-0000-0000-000000000000",
  "/admin/rrhh/nomina/imprimir?rol=00000000-0000-0000-0000-000000000000",
  "/admin/rrhh/anual",
  "/admin/rrhh/anual?vista=vacaciones",
  "/admin/rrhh/anual?vista=utilidades",
  "/admin/rrhh/anual/finiquito?salida=00000000-0000-0000-0000-000000000000",
  "/admin/rrhh/declaraciones",
  "/admin/rrhh/declaraciones?vista=retenciones",
  "/admin/rrhh/declaraciones?vista=iess",
  "/admin/rrhh/declaraciones?vista=ajustes",
  "/admin/rrhh/declaraciones?vista=rdep",
  "/admin/rrhh/declaraciones?vista=salarios&registro=d14",
  "/admin/rrhh/declaraciones/107?empleado=00000000-0000-0000-0000-000000000000&anio=2025",
  "/admin/mi-ficha/107?anio=2025",
  "/admin/rrhh/declaraciones/hoja?obligacion=00000000-0000-0000-0000-000000000000",
  "/admin/activos",
  "/admin/activos/bienes",
  "/admin/activos/bienes?nuevo=1",
  "/admin/activos/bienes/00000000-0000-0000-0000-000000000000",
  "/admin/activos/depreciacion",
  "/admin/activos/depreciacion?mes=2026-01",
  "/admin/activos/reportes",
  "/admin/activos/toma-fisica",
  "/admin/activos/toma-fisica?etiquetas=all",
  "/admin/activos/ajustes",
  "/admin/contabilidad",
  "/admin/contabilidad/asientos",
  "/admin/contabilidad/asientos?nuevo=manual",
  "/admin/contabilidad/libro-diario",
  "/admin/contabilidad/mayor",
  "/admin/contabilidad/balance",
  "/admin/contabilidad/estados",
  "/admin/contabilidad/conciliaciones",
  "/admin/contabilidad/plan-de-cuentas",
  "/admin/contabilidad/periodos",
  "/admin/mi-ficha",
  "/admin/mi-ficha/rol?id=00000000-0000-0000-0000-000000000000",
];

const PUBLIC_ROUTES = [
  "/",
  "/menu",
  "/pedido",
  "/mis-pedidos",
  "/login",
  "/registro",
  "/privacidad",
  "/terminos",
];

/** Tiempo por ruta: abrirla, esperar a que React la tome y mirarla. */
const ROUTE_BUDGET_MS = 3_000;

/**
 * Lote 6 (r4): cada ruta se mira después de `settle` (F-122), cuando React ya
 * reveló lo que llegó por streaming y un límite de error ya se dibujó; antes
 * se miraba al instante del `goto`, cuando el error todavía podía no estar.
 * Un error de JavaScript sin atrapar en cualquier ruta también la hace fallar.
 */
test("todas las páginas del panel cargan sin el error del panel ni 404", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  // Una página tras otra: el tope crece con la lista.
  test.setTimeout(PANEL_ROUTES.length * ROUTE_BUDGET_MS);
  const pageErrors: string[] = [];
  page.on("pageerror", (error) => pageErrors.push(`${page.url()}: ${error.message}`));
  await loginAdmin(page);
  for (const route of PANEL_ROUTES) {
    await page.goto(route);
    await settle(page);
    await expect(page.getByText(/error de nuestro lado/i), route).toHaveCount(0);
    await expect(page.getByText(/no existe en el panel/i), route).toHaveCount(0);
    // El título de la pantalla: el de su sección o el de la página.
    await expect(page.getByRole("heading", { level: 1 }).first(), route).toBeVisible();
    await expect(
      page.getByRole("link", { name: "Órdenes", exact: true }).first(),
      route
    ).toBeVisible();
  }
  expect(pageErrors, "errores de JavaScript sin atrapar").toEqual([]);
});

test("todas las páginas públicas cargan sin error", async ({ page }) => {
  for (const route of PUBLIC_ROUTES) {
    const response = await page.goto(route);
    expect(response?.status(), route).toBeLessThan(400);
    await expect(page.getByText(/error de nuestro lado/i), route).toHaveCount(0);
    await expect(page.getByRole("heading", { level: 1 }).first(), route).toBeVisible();
  }
});
