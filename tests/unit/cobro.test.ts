import { describe, expect, it } from "vitest";
import {
  buyerRequired,
  chargeBillingError,
  expectedDueOf,
  formatCap,
  initialChargeBilling,
  overCapByInvoiceOnly,
  parseBillingRule,
  parseChargeRule,
  parseServiceQuote,
  serviceChargeNotice,
} from "@/lib/billing-rule-pure";
import { moneyText, roundMoney } from "@/lib/money-pure";
import { initialDetails } from "@/lib/order-flow-pure";
import { buildAdminOrderPayload } from "@/lib/order-payload-pure";
import { linesForQuote } from "@/lib/panel-order-pure";
import { latestFunctionBody, migrationText } from "./migraciones";

/**
 * Cobrar con comprobante (fila 3.3): el espejo del tope de consumidor final
 * que usan la web y el panel, los datos del cuadro «Cobrar» y lo que viaja a
 * la base. La regla manda en SQL (`sri_buyer_required`, `confirm_payment`,
 * `create_order` 3b): aquí se vigila que el espejo diga lo mismo.
 */
const RULE = { invoicingOn: true, finalConsumerCap: 50, serviceChargePct: 0 };
const NO_BILLING = {
  type: "factura" as const,
  id: "",
  name: "",
  email: "",
  address: "",
};

describe("el tope de consumidor final", () => {
  it("50,00 exactos todavía van a consumidor final; un centavo más, no; con Facturación apagada, nunca", () => {
    expect(buyerRequired(RULE, 50)).toBe(false);
    expect(buyerRequired(RULE, 50.01)).toBe(true);
    expect(buyerRequired({ ...RULE, invoicingOn: false }, 500)).toBe(false);
    expect(buyerRequired(null, 500)).toBe(false);
  });

  it("lee invoicing_on y final_consumer_cap de get_payment_options; lo raro da null", () => {
    expect(
      parseBillingRule({
        card_on_site: true,
        invoicing_on: true,
        final_consumer_cap: "50.00",
      })
    ).toEqual(RULE);
    expect(parseBillingRule({ invoicing_on: "sí", final_consumer_cap: 50 })).toBeNull();
    expect(parseBillingRule({ invoicing_on: true, final_consumer_cap: 0 })).toBeNull();
    expect(parseBillingRule({ invoicing_on: true })).toBeNull();
    expect(parseBillingRule(null)).toBeNull();
  });

  it("F-136: el servicio se avisa solo en el local (restaurante y reserva), como en la base", () => {
    const rule = parseBillingRule({
      invoicing_on: false,
      final_consumer_cap: 50,
      service_charge_pct: "10.00",
    });
    expect(rule?.serviceChargePct).toBe(10);
    expect(serviceChargeNotice(rule, "restaurante")).toBe(10);
    expect(serviceChargeNotice(rule, "reserva")).toBe(10);
    expect(serviceChargeNotice(rule, "para_llevar")).toBeNull();
    expect(serviceChargeNotice(rule, "domicilio")).toBeNull();
    expect(serviceChargeNotice(rule, null)).toBeNull();
    expect(serviceChargeNotice(RULE, "restaurante")).toBeNull();
    expect(serviceChargeNotice(null, "restaurante")).toBeNull();
    expect(latestFunctionBody("order_lines_service")).toContain(
      "p_order_type in ('restaurante', 'reserva')"
    );
    expect(latestFunctionBody("get_payment_options")).toContain("'service_charge_pct'");
  });

  it("el tope se escribe como en el mensaje de la base: 50 o 50,50", () => {
    expect(formatCap(50, "es")).toBe("50");
    expect(formatCap(50.5, "es")).toBe("50,50");
    expect(formatCap(16.99, "en")).toBe("16.99");
  });

  it("la base compara con «>» y el tope por defecto es el de la columna de H25", () => {
    expect(latestFunctionBody("sri_buyer_required")).toContain(
      "coalesce(p_amount, 0) > public.sri_final_consumer_cap(p_branch)"
    );
    const h25 = migrationText("20261012190000_h25_sri_emisor_y_numeracion.sql");
    const fallback = latestFunctionBody("sri_final_consumer_cap").match(
      /c_default_cap constant numeric := (\d+)/
    )?.[1];
    expect(h25).toContain(
      `final_consumer_cap  numeric(10,2) not null default ${fallback}`
    );
  });

  it("create_order pide los datos después de calcular el total y antes de reservar stock", () => {
    const body = latestFunctionBody("create_order");
    const total = body.indexOf("'invalid_total'");
    // F-136: el importe de la factura más el servicio en el local.
    const cap = body.indexOf(
      "public.sri_buyer_required(v_branch, public.sri_invoice_amount(v_branch, v_lines, v_fee) + v_service)"
    );
    const stock = body.indexOf("================= 4) Reserva de stock");
    expect(total).toBeGreaterThan(0);
    expect(cap).toBeGreaterThan(total);
    expect(stock).toBeGreaterThan(cap);
  });

  it("una sola regla del tope (revisión de P2): el importe de la factura, con el recargo de servicio", () => {
    // confirm_payment mide la factura del pedido, no orders.total.
    const confirm = latestFunctionBody("confirm_payment");
    expect(confirm).toContain(
      "public.sri_buyer_required(v_order.branch_id, public.sri_order_invoice_amount(v_id))"
    );
    expect(confirm).not.toContain("v_order.total)");
    // La cuenta es la de prepare_invoice: la base a 6 y 2 decimales y el IVA
    // a 2 (sri_lines_totals). F-136: el servicio sale del pedido (se calcula
    // al crearlo sobre la suma de las bases) y la factura lo lleva tal cual.
    const totals = latestFunctionBody("sri_lines_totals");
    expect(latestFunctionBody("sri_invoice_amount")).toContain("t.bases + t.taxes");
    expect(latestFunctionBody("sri_order_invoice_amount")).toContain(
      "+ o.service_charge"
    );
    expect(latestFunctionBody("order_lines_service")).toContain(
      "* public.service_charge_pct(p_branch) / 100, 2)"
    );
    expect(latestFunctionBody("prepare_invoice")).toContain(
      "v_tip := v_order.service_charge;"
    );
    expect(latestFunctionBody("order_tax_lines")).toContain(
      "round(v_item.subtotal / quantity / (1 + v_tax.rate / 100), 6)"
    );
    expect(totals).toMatch(
      /round\(v_line\.subtotal \/ v_line\.qty \/ \(1 \+ v_rate \/ 100\), c_unit_scale\)/
    );
    expect(totals).toContain("c_unit_scale  constant int := 6");
    // El cuadro de la tarjeta usa el tope de la sucursal del pedido.
    const rule = latestFunctionBody("get_charge_rule");
    expect(rule).toContain("public.sri_final_consumer_cap(v_branch)");
    expect(rule).toContain("public.sri_buyer_required(v_branch, v_amount)");
  });

  // F-18 (docs/41): «quitar de la base la exención de la semilla R37 y retirar
  // su sembrador; B5 (demo:operacion) la reemplaza». Antes solo la semilla del
  // dueño quedaba fuera de 3b; ahora nadie.
  it("nadie queda fuera de 3b, tampoco la semilla del dueño (F-18)", () => {
    const body = latestFunctionBody("create_order");
    expect(body).not.toContain("is_demo_order");
    expect(body).toMatch(
      /if v_billing_type = 'consumidor_final' and v_res_account is null\s+and \(not v_is_admin or v_pay_status = 'pagada'\)\s+and public\.is_module_enabled\('module_facturacion'\) then/
    );
    expect(body).not.toContain("v_pay_status <> 'pagada'))");
  });

  it("prepare_invoice bloquea el pedido antes de mirarlo (revisión de P2)", () => {
    expect(latestFunctionBody("prepare_invoice")).toMatch(
      /select \* into v_order from public\.orders where id = p_order for update;/
    );
  });

  // F-18 (docs/41): sin la exención de la semilla R37, el guardián ya no mira
  // la marca ni la fecha (created_at) de nadie; sigue rechazando todo cambio
  // de client_ref y la forma de pago de un pedido facturado.
  it("el guardián rechaza todo cambio de client_ref y no exime ninguna semilla (F-18)", () => {
    const guard = latestFunctionBody("orders_action_guard");
    const ref = guard.indexOf("new.client_ref is distinct from old.client_ref");
    expect(ref).toBeGreaterThan(0);
    expect(guard).not.toContain("is_demo_order");
    expect(guard).not.toContain("created_at");
    expect(guard).toContain(
      "if new.payment_method is distinct from old.payment_method and public.order_has_invoice(old.id) then"
    );
    const migration = migrationText("20261016020000_cobro_con_comprobante_y_r35.sql");
    expect(migration).toContain(
      "before update of status, payment_status, payment_method, client_ref on public.orders"
    );
    // Nadie inserta pedidos por la API (create_order es SECURITY DEFINER).
    expect(migration).toContain(
      'drop policy if exists "orders_insert_admin" on public.orders;'
    );
    expect(migration).toContain(
      "revoke insert on public.orders, public.order_items from anon, authenticated;"
    );
  });
});

describe("el tope de un pedido guardado (get_charge_rule, revisión de P2)", () => {
  const RAW = {
    ok: true,
    invoicing_on: true,
    final_consumer_cap: 100,
    invoice_amount: "52.17",
    buyer_required: false,
  };

  it("lee el tope de la sucursal, el importe de la factura y la respuesta de la base", () => {
    expect(parseChargeRule(RAW)).toEqual({
      invoicingOn: true,
      finalConsumerCap: 100,
      // F-136: get_charge_rule no trae el porcentaje (el pedido ya lo sumó).
      serviceChargePct: 0,
      invoiceAmount: 52.17,
      buyerRequired: false,
      advanceApplied: 0,
      amountDue: null,
      advancePending: false,
    });
    // 6.1 B: la cuenta de una reserva trae lo que pagó el anticipo y lo que falta.
    expect(
      parseChargeRule({
        ...RAW,
        advance_applied: "8.25",
        amount_due: 12.25,
        advance_pending: true,
      })
    ).toMatchObject({ advanceApplied: 8.25, amountDue: 12.25, advancePending: true });
    expect(parseChargeRule({ ...RAW, advance_applied: "x" })?.advanceApplied).toBe(0);
    expect(parseChargeRule({ ...RAW, ok: false })).toBeNull();
    expect(parseChargeRule({ ...RAW, buyer_required: "no" })).toBeNull();
    expect(parseChargeRule({ ...RAW, invoice_amount: 48 })?.invoiceAmount).toBe(48);
    expect(parseChargeRule({ ...RAW, invoice_amount: null })).toBeNull();
    expect(parseChargeRule({ ...RAW, invoice_amount: "" })).toBeNull();
    expect(parseChargeRule({ ...RAW, invoice_amount: "x" })).toBeNull();
    expect(parseChargeRule({ error: "forbidden" })).toBeNull();
  });

  it("explica la nota solo cuando la factura pasa del tope y el total no", () => {
    const rule = parseChargeRule({
      ...RAW,
      final_consumer_cap: 50,
      buyer_required: true,
    });
    expect(overCapByInvoiceOnly(rule, 48)).toBe(true);
    expect(overCapByInvoiceOnly(rule, 60)).toBe(false);
    expect(overCapByInvoiceOnly(parseChargeRule(RAW), 48)).toBe(false);
    expect(overCapByInvoiceOnly(null, 48)).toBe(false);
  });
});

describe("el cuadro «Cobrar»", () => {
  it("arranca con los datos de factura del pedido o con el nombre del cliente", () => {
    const order = {
      customer_name: "Ana",
      billing_type: null,
      billing_id: null,
      billing_name: null,
      billing_email: null,
      billing_address: null,
    };
    expect(initialChargeBilling(order)).toEqual({
      type: "consumidor_final",
      id: "",
      name: "Ana",
      email: "",
      address: "",
    });
    expect(
      initialChargeBilling({
        ...order,
        billing_type: "factura",
        billing_id: "1790000000001",
        billing_name: "Empresa",
      }).type
    ).toBe("factura");
  });

  it("con factura revisa la cédula o el RUC, el nombre y el correo; a consumidor final nada", () => {
    expect(chargeBillingError({ ...NO_BILLING, type: "consumidor_final" })).toBeNull();
    expect(chargeBillingError(NO_BILLING)).toBe("id_invalid");
    expect(chargeBillingError({ ...NO_BILLING, id: "1790000000001" })).toBe(
      "name_required"
    );
    expect(
      chargeBillingError({ ...NO_BILLING, id: "1790000000001", name: "E", email: "x@" })
    ).toBe("email_invalid");
    expect(
      chargeBillingError({ ...NO_BILLING, id: "1790000000001", name: "E", email: "" })
    ).toBeNull();
  });

  it("las identificaciones de consumidor final no valen como cédula ni RUC de una factura (revisión de P2)", () => {
    for (const id of ["9999999999999", "9999999999", "99-9999-9999-999"])
      expect(chargeBillingError({ ...NO_BILLING, id, name: "Consumidor final" })).toBe(
        "id_invalid"
      );
    // La base dice lo mismo (is_valid_billing_id, en la migración de 3.3).
    expect(latestFunctionBody("is_valid_billing_id")).toContain(
      "p in ('9999999999999', '9999999999')"
    );
  });

  it("«Nueva orden» al cobrar en caja manda el comprobante y la forma de pago del cuadro", () => {
    const details = { ...initialDetails("restaurante", "", "efectivo"), tableNumber: 2 };
    // D74 (F-257): el cobro lleva también el total que mostró el cuadro.
    const paid = buildAdminOrderPayload(details, { name: "Ana", phone: "" }, "ref", {
      method: "tarjeta",
      billing: { ...NO_BILLING, id: "17-9000-0000-001", name: " Empresa " },
      expectedTotal: 25.3,
    });
    expect(paid).toMatchObject({
      payment_status: "pagada",
      payment_method: "tarjeta",
      billing_type: "factura",
      billing_id: "1790000000001",
      billing_name: "Empresa",
      billing_email: null,
    });
    const pending = buildAdminOrderPayload(
      details,
      { name: "Ana", phone: "" },
      "ref",
      null
    );
    expect(pending).toMatchObject({
      payment_status: "pendiente",
      payment_method: "efectivo",
      billing_type: "consumidor_final",
    });
    expect(pending.billing_id).toBeUndefined();
  });

  // F-246 (decisión del dueño del 28-oct): una orden cobrada al crearla va a
  // la cocina como la que se guarda sin cobrar; «Entregado» lo marca quien la sirve.
  it("«Nueva orden» cobrada o sin cobrar empieza «preparando», nunca «entregado»", () => {
    const details = { ...initialDetails("restaurante", "", "efectivo"), tableNumber: 2 };
    const customer = { name: "Ana", phone: "" };
    // D74 (F-257): el cobro lleva también el total que mostró el cuadro.
    const paid = buildAdminOrderPayload(details, customer, "ref", {
      method: "efectivo",
      billing: NO_BILLING,
      expectedTotal: 23,
    });
    const pending = buildAdminOrderPayload(details, customer, "ref", null);
    expect(paid.status).toBe("preparando");
    expect(pending.status).toBe("preparando");
  });
});

/**
 * D74 y D75 (F-257, F-262, F-266): «Cobrar» manda lo que mostró. En «Nueva
 * orden», el total con el servicio que calculó la base; en la tarjeta, el
 * total fijado al abrir el cuadro y, con el anticipo de una reserva, lo que
 * faltaba cobrar. La base compara (cobro-total-que-vio-la-caja-sql.test.ts).
 */
describe("«Cobrar» manda el total que vio la caja (D74, D75)", () => {
  const CHARGE_RULE = {
    ...RULE,
    invoiceAmount: 20.5,
    buyerRequired: false,
    advanceApplied: 8.25,
    amountDue: 12.25,
    advancePending: false,
  };

  it("los montos viajan en texto con dos decimales, sin el ruido de los binarios", () => {
    expect(moneyText(23)).toBe("23.00");
    expect(moneyText(0.1 + 0.2)).toBe("0.30");
    expect(moneyText(25.3)).toBe("25.30");
    expect(roundMoney(0.1 + 0.2)).toBe(0.3);
    expect(roundMoney(12.255 * 2)).toBe(24.51);
  });

  it("«Nueva orden» cobrada manda expected_total; sin cobrar, no", () => {
    const details = { ...initialDetails("restaurante", "", "efectivo"), tableNumber: 2 };
    const customer = { name: "Ana", phone: "" };
    const paid = buildAdminOrderPayload(details, customer, "ref", {
      method: "efectivo",
      billing: NO_BILLING,
      expectedTotal: 25.3,
    });
    expect(paid.expected_total).toBe("25.30");
    const pending = buildAdminOrderPayload(details, customer, "ref", null);
    expect("expected_total" in pending).toBe(false);
  });

  it("lo que falta cobrar es el total que muestra el cuadro menos lo que pagó el anticipo", () => {
    expect(expectedDueOf(null, 20.5)).toBeNull();
    expect(expectedDueOf(CHARGE_RULE, 20.5)).toBe(12.25);
    // Con el total nuevo («Usar el total nuevo»), lo que falta sigue a ese total.
    expect(expectedDueOf(CHARGE_RULE, 26.75)).toBe(18.5);
    expect(expectedDueOf({ ...CHARGE_RULE, advanceApplied: 0 }, 9.1)).toBe(9.1);
    // La base compara lo mismo: total − order_advance_applied.
    expect(latestFunctionBody("confirm_payment")).toContain(
      "v_due_now := v_order.total - public.order_advance_applied(v_id);"
    );
  });

  it("la cotización del servicio se lee de la base; lo raro no cobra", () => {
    expect(
      parseServiceQuote({ ok: true, service_charge: 2, service_charge_pct: 10 })
    ).toEqual({ serviceCharge: 2, serviceChargePct: 10 });
    expect(
      parseServiceQuote({ ok: true, service_charge: "1.09", service_charge_pct: "10.00" })
    ).toEqual({ serviceCharge: 1.09, serviceChargePct: 10 });
    expect(
      parseServiceQuote({ ok: true, service_charge: 0, service_charge_pct: 0 })
    ).toEqual({ serviceCharge: 0, serviceChargePct: 0 });
    expect(
      parseServiceQuote({ ok: false, error: "forbidden", message: "No." })
    ).toBeNull();
    expect(
      parseServiceQuote({ ok: true, service_charge: -1, service_charge_pct: 10 })
    ).toBeNull();
    expect(parseServiceQuote({ ok: true, service_charge_pct: 10 })).toBeNull();
    expect(
      parseServiceQuote({ ok: true, service_charge: "x", service_charge_pct: 10 })
    ).toBeNull();
    expect(parseServiceQuote(null)).toBeNull();
  });

  it("las líneas que se cotizan son las de create_order: el plato con sus cambios y cada porción aparte", () => {
    const base = {
      variant_label: null,
      combo_extra_price: 0,
      combo: false,
      modifiers: [],
      addons: [],
    };
    const lines = linesForQuote([
      {
        ...base,
        id: "l1",
        menu_item_id: "dish",
        name: "Lomo",
        unit_price: 11.5,
        quantity: 2,
        combo: true,
        combo_extra_price: 3.1,
        modifiers: [
          { component_id: "c1", action: "extra", name: "Queso", price_delta: 0.7 },
          { component_id: "c2", action: "remove", name: "Cebolla", price_delta: 0.4 },
        ],
        addons: [
          { menu_item_id: "avocado", name: "Aguacate", unit_price: 1.25, quantity: 3 },
        ],
      },
      {
        ...base,
        id: "l2",
        menu_item_id: null,
        name: "Sin plato",
        unit_price: 5,
        quantity: 1,
      },
      {
        ...base,
        id: "l3",
        menu_item_id: "soda",
        name: "Limonada",
        unit_price: 2,
        quantity: 1,
      },
    ]);
    expect(lines).toEqual([
      // (11,50 + 3,10 del combo + 0,70 del extra; quitar no cuesta) × 2
      { menu_item_id: "dish", quantity: 2, subtotal: 30.6 },
      // 3 aguacates por plato × 2 platos, a 1,25
      { menu_item_id: "avocado", quantity: 6, subtotal: 7.5 },
      { menu_item_id: "soda", quantity: 1, subtotal: 2 },
    ]);
  });
});
