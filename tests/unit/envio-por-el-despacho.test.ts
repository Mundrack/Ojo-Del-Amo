import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  cardKitchenStep,
  KITCHEN_META,
} from "@/components/admin/order-card/order-card-meta";
import { dispatchState, dispatchView, type DispatchContext } from "@/lib/dispatch-pure";
import { ORDER_TYPES, type OrderStatus } from "@/lib/types";
import es from "@/messages/es.json";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D118 §1 (lote 6, 4-nov; revisión del frente de órdenes): con Envíos
 * encendido, un domicilio sale a «En camino» solo con el despacho. La
 * tarjeta del personal ofrecía «Enviar con motorizado» (el PATCH de
 * preparando a motorizado) porque solo el dueño recibía el contexto del
 * despacho, y el domicilio salía sin viaje: nadie podía registrar después
 * el motorizado, el costo ni su pago, y delivery_costs no lo contaba.
 *
 * - La tarjeta: el botón de cocina sale de `cardKitchenStep`, con el
 *   interruptor para todos (`loadDispatchState`), no solo para el dueño.
 * - La base: `orders_action_guard` v12 (migración 20261104130000) es la v11
 *   con un bloque, y nada más. Lo que hace lo prueba
 *   `scripts/sql/verificar-envio-por-el-despacho.sql`.
 */
const NEW = "20261104130000_domicilio_con_envios_sale_por_el_despacho.sql";
/** La v11 del guardián (D52). */
const BEFORE = "20261030110000_orden_de_la_cocina_en_la_base.sql";

/** El bloque de D118, tal cual está en la v12 (sin sus comentarios). */
const D118_BLOCK = `if new.status = 'motorizado' and old.status = 'preparando' and old.order_type = 'domicilio' then
    if (public.get_module_switches() -> 'data' -> 'module_envios') = 'true'::jsonb then
      raise exception 'Con Envíos asistidos encendido, un domicilio sale a «En camino» con el panel de envío del administrador, que registra el motorizado y el costo.'
        using errcode = 'P0001';
    end if;
  end if;`;

/** El comienzo del bloque de D52, antes del cual va el de D118. */
const D52_START =
  "if new.status is distinct from old.status and old.status <> 'cancelada' then";

/** Los seis estados de cocina (las claves de la tarjeta). */
const STATUSES = Object.keys(KITCHEN_META) as OrderStatus[];

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end < 0 ? undefined : end);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

describe("la tarjeta: con Envíos encendido, el botón de cocina no da «En camino» (D118)", () => {
  const off = { reservationOnly: false, enviosOn: false };
  const on = { reservationOnly: false, enviosOn: true };

  it("un domicilio en «Preparando»: con Envíos, ninguno; sin Envíos, «En camino»", () => {
    expect(cardKitchenStep("preparando", "domicilio", on)).toBeNull();
    expect(cardKitchenStep("preparando", "domicilio", off)).toBe("motorizado");
  });

  it("lo demás es el paso de nextKitchen, con o sin Envíos", () => {
    for (const status of STATUSES)
      for (const type of ORDER_TYPES) {
        if (status === "preparando" && type === "domicilio") continue;
        expect(cardKitchenStep(status, type, on), `${status} · ${type}`).toBe(
          cardKitchenStep(status, type, off)
        );
      }
    // Un domicilio en camino se sigue entregando con el botón.
    expect(cardKitchenStep("motorizado", "domicilio", on)).toBe("entregado");
    expect(cardKitchenStep("nueva", "domicilio", on)).toBe("preparando");
  });

  it("una reserva sin platos no tiene paso de cocina", () => {
    expect(
      cardKitchenStep("nueva", "reserva", { reservationOnly: true, enviosOn: false })
    ).toBeNull();
  });

  it("la tarjeta usa el interruptor para todos y el panel de envío solo con su contexto", () => {
    const card = readFileSync("components/admin/OrderCard.tsx", "utf8");
    expect(card).toContain("const enviosOn = dispatch?.enabled === true;");
    expect(card).toContain(
      "const next = cardKitchenStep(s, order.order_type, { reservationOnly, enviosOn });"
    );
    expect(card).toContain('data-testid="dispatch-owner-only"');
    expect(card).not.toContain("nextKitchen(");
  });

  it("la lista y el pedido solo leen el despacho para todos, no solo para el dueño", () => {
    for (const file of [
      "app/admin/(panel)/ordenes/page.tsx",
      "components/admin/order-card/SingleOrderView.tsx",
    ]) {
      const source = readFileSync(file, "utf8");
      expect(source, file).toContain("loadDispatchState(access.admin)");
      expect(source, file).not.toMatch(/access\.admin \? loadDispatch/);
    }
    // D118 §1 (verificación): el panel del dueño que no se pudo leer queda
    // `degraded` (dispatchState), no como el del personal.
    const loader = readFileSync("lib/dispatch.ts", "utf8");
    expect(loader).toContain(
      "return dispatchState(true, admin, admin ? await loadDispatchContext(supabase) : null);"
    );
    expect(loader).toContain("if (!enabled) return dispatchState(false, admin, null);");
  });
});

describe("el dueño cuyo panel de envío no se pudo leer ve el error, no el aviso del personal (D118)", () => {
  const context: DispatchContext = { drivers: [], template: "Pedido {codigo}" };
  const preparing = { order_type: "domicilio", status: "preparando" };

  it("dispatchState: el panel solo para el dueño y degraded solo si su lectura falló", () => {
    expect(dispatchState(false, true, null)).toEqual({
      enabled: false,
      context: null,
      degraded: false,
    });
    expect(dispatchState(true, true, context)).toEqual({
      enabled: true,
      context,
      degraded: false,
    });
    expect(dispatchState(true, true, null)).toEqual({
      enabled: true,
      context: null,
      degraded: true,
    });
    // El personal nunca recibe el panel ni queda degraded (no es suyo).
    expect(dispatchState(true, false, context)).toEqual({
      enabled: true,
      context: null,
      degraded: false,
    });
    expect(dispatchState(true, false, null).degraded).toBe(false);
  });

  it("dispatchView: panel, aviso del personal o error de carga, solo en un domicilio con Envíos", () => {
    expect(dispatchView(dispatchState(true, true, context), preparing)).toBe("panel");
    expect(dispatchView(dispatchState(true, false, null), preparing)).toBe("owner_only");
    expect(dispatchView(dispatchState(true, true, null), preparing)).toBe("load_failed");
    // Sin Envíos, otro tipo o sin estado de despacho: nada.
    expect(dispatchView(dispatchState(false, true, null), preparing)).toBeNull();
    expect(dispatchView(null, preparing)).toBeNull();
    expect(
      dispatchView(dispatchState(true, true, null), {
        order_type: "para_llevar",
        status: "preparando",
      })
    ).toBeNull();
    // Un domicilio que ya salió no tiene aviso ni error (el dueño sí ve su panel).
    const onTheWay = { order_type: "domicilio", status: "motorizado" };
    expect(dispatchView(dispatchState(true, true, null), onTheWay)).toBeNull();
    expect(dispatchView(dispatchState(true, false, null), onTheWay)).toBeNull();
    expect(dispatchView(dispatchState(true, true, context), onTheWay)).toBe("panel");
  });

  it("la tarjeta pinta cada caso con su testid y el error con su clave", () => {
    const card = readFileSync("components/admin/OrderCard.tsx", "utf8");
    expect(card).toContain("const view = dispatchView(dispatch, order);");
    expect(card).toContain('data-testid="dispatch-load-failed"');
    expect(card).toContain('t("load_failed")');
    expect(es.admin.dispatch.load_failed).toContain("Recarga la página");
  });
});

describe("orders_action_guard v12 (D118): con Envíos, un domicilio no sale por la API", () => {
  it("la vigente es la de la migración nueva y la anterior es la v11 de D52", () => {
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes("create or replace function public.orders_action_guard(")
    );
    expect(files.slice(-2)).toEqual([BEFORE, NEW]);
    const [guard, ...others] = functionHistory(events, "orders_action_guard");
    expect(others).toHaveLength(0);
    expect(guard.definition?.file).toBe(NEW);
    expect(code(latestFunctionBody("orders_action_guard"))).toBe(
      code(bodyIn(NEW, "orders_action_guard"))
    );
  });

  it("es la v11 con el bloque de D118 antes del de D52, y nada más", () => {
    const before = code(bodyIn(BEFORE, "orders_action_guard"));
    expect(before.split(code(D52_START)).length - 1).toBe(1);
    expect(code(bodyIn(NEW, "orders_action_guard"))).toBe(
      before.replace(code(D52_START), () => `${code(D118_BLOCK)} ${code(D52_START)}`)
    );
  });

  it("lee el interruptor con get_module_switches (authenticated la ejecuta; is_module_enabled es interna)", () => {
    const body = latestFunctionBody("orders_action_guard");
    expect(body).toContain("security invoker");
    expect(code(body)).not.toContain("is_module_enabled");
    const grants = migrationFiles
      .map(migrationText)
      .join("\n")
      .split("\n")
      .filter((l) =>
        /^(revoke|grant) .*function public\.get_module_switches\(\)/.test(l)
      );
    expect(grants).toEqual([
      "revoke all on function public.get_module_switches() from public;",
      "grant execute on function public.get_module_switches() to anon, authenticated;",
    ]);
  });

  it("los mismos permisos, el mismo disparador y el comentario con D52 y D118", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.orders_action_guard() from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/create\s+trigger/i);
    const [guard] = functionHistory(events, "orders_action_guard");
    const comment = guard.extras.findLast((e) => e.kind === "comment");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain("D52 (F-263, 30-oct)");
    expect(comment?.text).toContain("D118 (lote 6, 4-nov)");
  });
});
