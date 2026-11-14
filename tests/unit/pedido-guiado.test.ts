import { beforeEach, describe, expect, it } from "vitest";
import {
  addonsPrice,
  addToCart,
  cartTotals,
  clearCart,
  getCart,
  lineUnitPrice,
  type CartLine,
} from "@/lib/cart-store";
import type { MenuComponent } from "@/lib/customization-pure";
import { DRAFT_TTL_MS, makeDraft, parseDraft } from "@/lib/guided-draft-pure";
import { DEFAULT_PLAN } from "@/lib/guided-reservation-pure";
import {
  addonItems,
  burgerLayers,
  fromPrice,
  hasLayers,
  hasPriceRange,
  menuSections,
  riskyAllergens,
} from "@/lib/guided-menu-pure";
import {
  asksContactOn,
  GUIDED_STEPS,
  stepError,
  stepsFor,
  type StepContext,
} from "@/lib/guided-order-pure";
import { branchFor, parseGuidedConfig, tablesFor } from "@/lib/guided-config-pure";
import {
  buyerRequired,
  ruleForBranch,
  serviceChargeNotice,
} from "@/lib/billing-rule-pure";
import { parseOrderBranches, pickOrderBranch } from "@/lib/order-branches-pure";
import { CONTACT_RETENTION_DAYS } from "@/lib/legal";
import { regularMenu } from "@/lib/menu-catalog";
import { initialDetails } from "@/lib/order-flow-pure";
import {
  buildAdminOrderPayload,
  buildOrderPayload,
  cartToItems,
  EMPTY_CHECKOUT_FORM,
} from "@/lib/order-payload-pure";
import { DEFAULT_PAYMENT_OPTIONS } from "@/lib/payment-options-pure";
import { draftToPayload, emptyMenuItemDraft } from "@/lib/menu-item-draft-pure";
import { groupOrderLines } from "@/lib/order-lines-pure";
import type { MenuItem, OrderItem } from "@/lib/types";
import { cedulaCheckDigit } from "./oraculos-pedido";

/**
 * El pedido guiado (6.1, docs/42): los pasos de cada tipo, cuándo se puede
 * seguir, el borrador que no se pierde (6.3), lo que viaja a `create_order`,
 * los locales y sus mesas, los especiales para reservas, las capas en 2D (5.3)
 * y el carrito con «Agrégale» y alergias por plato.
 */
const UUID = "11111111-1111-4111-8111-111111111111";
const UUID_2 = "22222222-2222-4222-8222-222222222222";
/** «Ahora» fijo y una reserva 31 horas después, dentro de la ventana de la web. */
const NOW = new Date("2026-10-10T12:00:00-05:00");
const RESERVATION = "2026-10-11T19:00";
/** Número de prueba con dígito verificador calculado (no es de nadie). */
const CEDULA = "171003406" + cedulaCheckDigit("171003406");

function cartLine(partial: Partial<CartLine> = {}): CartLine {
  return {
    id: "l1",
    menu_item_id: UUID,
    name: "Oveja Negra",
    variant_label: "Normal",
    unit_price: 5.5,
    combo_extra_price: 2,
    quantity: 1,
    combo: false,
    notes: null,
    modifiers: [],
    addons: [],
    allergens: [],
    ...partial,
  };
}

function ctx(partial: Partial<StepContext> = {}): StepContext {
  return {
    orderType: "restaurante",
    details: initialDetails("restaurante", RESERVATION),
    form: {
      ...EMPTY_CHECKOUT_FORM,
      name: "Ana",
      phone: "0991234567",
      consentChecked: true,
    },
    cart: [cartLine()],
    degraded: false,
    overCap: false,
    needsConsent: false,
    now: NOW,
    ...partial,
  };
}

function component(partial: Partial<MenuComponent>): MenuComponent {
  return {
    id: "c",
    name: "x",
    layer_key: null,
    default_included: true,
    removable: true,
    addable: false,
    extra_price: 0,
    max_extra: 0,
    inventory_item_id: null,
    quantity_needed: 0,
    sort_order: 0,
    allergens: [],
    is_active: true,
    ...partial,
  };
}

describe("los pasos de cada tipo", () => {
  it("cada tipo empieza eligiendo el tipo y termina confirmando", () => {
    for (const steps of Object.values(GUIDED_STEPS)) {
      expect(steps[0]).toBe("tipo");
      expect(steps.at(-1)).toBe("confirmar");
      expect(steps).toContain("carta");
    }
  });

  it("sin tipo elegido solo se ve el primer paso", () => {
    expect(stepsFor(null)).toEqual(["tipo"]);
    expect(stepsFor("reserva")).toContain("titular");
  });

  it("el nombre y el teléfono se piden en el paso de cada tipo; en la mesa, al confirmar", () => {
    expect(asksContactOn("restaurante")).toBe("confirmar");
    expect(asksContactOn("para_llevar")).toBe("retiro");
    expect(asksContactOn("domicilio")).toBe("direccion");
    expect(asksContactOn("reserva")).toBe("titular");
  });
});

describe("cuándo se puede seguir (stepError)", () => {
  it("sin tipo, sin mesa o sin platos no se sigue", () => {
    expect(stepError("tipo", ctx({ orderType: null }))).toBe("type_required");
    expect(stepError("mesa", ctx())).toBe("table_required");
    expect(stepError("carta", ctx({ cart: [] }))).toBe("empty_cart");
  });

  it("el teléfono se revisa como en la base (7 a 15 dígitos)", () => {
    const form = { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "123" };
    expect(stepError("retiro", ctx({ form }))).toBe("phone_invalid");
    expect(stepError("titular", ctx({ form: { ...form, name: " " } }))).toBe(
      "name_required"
    );
  });

  it("la reserva necesita una fecha dentro de la ventana de la web", () => {
    const empty = ctx({ orderType: "reserva", details: initialDetails("reserva", "") });
    expect(stepError("reserva", empty)).toBe("reservation_datetime_required");
    const ok = ctx({
      orderType: "reserva",
      details: initialDetails("reserva", RESERVATION),
    });
    expect(stepError("reserva", ok)).toBeNull();
  });

  it("un plato con alergia marcada pide la autorización de salud", () => {
    const flagged = ctx({ cart: [cartLine({ allergens: ["huevo"] })] });
    expect(stepError("pedido", flagged)).toBe("allergy_consent_required");
    const consented = ctx({
      cart: [cartLine({ allergens: ["huevo"] })],
      details: { ...initialDetails("restaurante", RESERVATION), healthConsent: true },
    });
    expect(stepError("pedido", consented)).toBeNull();
  });

  it("por encima del tope, el comprobante va con datos válidos", () => {
    expect(stepError("comprobante", ctx({ overCap: true }))).toBe("billing_required");
    const form = {
      ...EMPTY_CHECKOUT_FORM,
      name: "Ana",
      phone: "0991234567",
      billingType: "factura" as const,
    };
    expect(stepError("comprobante", ctx({ overCap: true, form }))).toBe(
      "billing_id_required"
    );
    const full = {
      ...form,
      billingId: CEDULA,
      email: "ana@correo.ec",
      billingAddr: "Quito",
    };
    expect(stepError("comprobante", ctx({ overCap: true, form: full }))).toBeNull();
  });

  it("al confirmar, la transferencia ya no pide la captura (6.4) y la política sí su casilla", () => {
    const transfer = { ...initialDetails("restaurante", RESERVATION), tableNumber: 4 };
    expect(stepError("confirmar", ctx({ details: transfer }))).toBeNull();
    const noConsent = { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "0991234567" };
    expect(stepError("confirmar", ctx({ needsConsent: true, form: noConsent }))).toBe(
      "consent_required"
    );
    expect(stepError("confirmar", ctx({ degraded: true }))).toBe("degraded_notice");
  });

  it("sin ninguna forma de pago para el tipo (sin cuenta para transferir), ningún paso deja seguir (D82)", () => {
    const noAccount = { ...DEFAULT_PAYMENT_OPTIONS, transfer: false };
    const delivery = {
      ...initialDetails("domicilio", RESERVATION),
      address: "Av. de los Shyris N35-1",
    };
    const home = ctx({
      orderType: "domicilio",
      details: delivery,
      paymentOptions: noAccount,
    });
    for (const step of GUIDED_STEPS.domicilio.filter((s) => s !== "tipo")) {
      expect(stepError(step, home), step).toBe("payment_unavailable");
    }
    // Elegir el tipo sigue: «¿Cómo quieres tu pedido?» ya lo muestra apagado.
    expect(stepError("tipo", home)).toBeNull();
    const reservation = ctx({
      orderType: "reserva",
      details: initialDetails("reserva", RESERVATION),
      paymentOptions: noAccount,
    });
    expect(stepError("anticipo", reservation)).toBe("payment_unavailable");
    // En la mesa siempre hay efectivo; con contra entrega, el domicilio también se cobra.
    const table = { ...initialDetails("restaurante", RESERVATION), tableNumber: 4 };
    expect(
      stepError("mesa", ctx({ details: table, paymentOptions: noAccount }))
    ).toBeNull();
    expect(
      stepError(
        "direccion",
        ctx({
          orderType: "domicilio",
          details: delivery,
          paymentOptions: { ...noAccount, cash_on_delivery: true },
        })
      )
    ).toBeNull();
    // Con la cuenta, o sin saber todavía (lo de fábrica), como siempre.
    expect(
      stepError("direccion", ctx({ orderType: "domicilio", details: delivery }))
    ).toBeNull();
    expect(
      stepError(
        "direccion",
        ctx({
          orderType: "domicilio",
          details: delivery,
          paymentOptions: DEFAULT_PAYMENT_OPTIONS,
        })
      )
    ).toBeNull();
  });
});

describe("el borrador del teléfono (6.3)", () => {
  const details = {
    ...initialDetails("domicilio", ""),
    address: "Av. Siempre Viva",
    tableNumber: 4,
    branchId: UUID_2,
  };

  it("vuelve igual si es reciente y bien formado", () => {
    const draft = makeDraft(
      "domicilio",
      "carta",
      details,
      { name: "Ana", phone: "0991234567" },
      DEFAULT_PLAN,
      NOW.getTime()
    );
    const back = parseDraft(JSON.parse(JSON.stringify(draft)), NOW.getTime() + 1000);
    expect(back?.step).toBe("carta");
    expect(back?.details.address).toBe("Av. Siempre Viva");
    expect(back?.details.branchId).toBe(UUID_2);
    expect(back?.name).toBe("Ana");
  });

  it("se descarta si es viejo, del futuro, de otra versión o con un paso que no es del tipo", () => {
    const draft = makeDraft(
      "domicilio",
      "carta",
      details,
      { name: "", phone: "" },
      DEFAULT_PLAN,
      NOW.getTime()
    );
    expect(parseDraft(draft, NOW.getTime() + DRAFT_TTL_MS + 1)).toBeNull();
    expect(parseDraft(draft, NOW.getTime() - 1)).toBeNull();
    expect(parseDraft({ ...draft, v: 2 }, NOW.getTime())).toBeNull();
    expect(parseDraft({ ...draft, step: "mesa" }, NOW.getTime())).toBeNull();
    expect(parseDraft("basura", NOW.getTime())).toBeNull();
  });

  it("lo raro dentro se corrige en vez de confiar (regla S11)", () => {
    const draft = makeDraft(
      "restaurante",
      "mesa",
      details,
      { name: "Ana", phone: "1" },
      DEFAULT_PLAN,
      NOW.getTime()
    );
    const tampered = {
      ...draft,
      details: {
        ...draft.details,
        tableNumber: 999,
        payment: "regalo",
        peopleCount: -3,
        branchId: "otro-local",
      },
    };
    const back = parseDraft(tampered, NOW.getTime());
    expect(back?.details.tableNumber).toBeNull();
    expect(back?.details.payment).toBe("transferencia");
    expect(back?.details.peopleCount).toBe(1);
    expect(back?.details.branchId).toBeNull();
  });
});

describe("lo que viaja a create_order", () => {
  it("lo de «Agrégale» y las alergias van dentro de su línea, sin precios", () => {
    const [line] = cartToItems([
      cartLine({
        quantity: 2,
        addons: [{ menu_item_id: UUID_2, name: "Aguacate", unit_price: 1, quantity: 1 }],
        allergens: ["huevo", "lacteos"],
      }),
    ]);
    expect(line).toMatchObject({
      menu_item_id: UUID,
      quantity: 2,
      addons: [{ menu_item_id: UUID_2, quantity: 1 }],
      allergens: ["huevo", "lacteos"],
    });
    expect(JSON.stringify(line)).not.toContain("unit_price");
  });

  it("el local elegido viaja como branch_id; sin elegir, null (el principal)", () => {
    const form = { ...EMPTY_CHECKOUT_FORM, name: "Ana", phone: "0991234567" };
    const base = initialDetails("restaurante", "");
    expect(buildOrderPayload(base, form, "ref", null, "v1").branch_id).toBeNull();
    const chosen = { ...base, branchId: UUID_2 };
    expect(buildOrderPayload(chosen, form, "ref", null, "v1").branch_id).toBe(UUID_2);
    // A domicilio no viaja: la base toma el local más cercano al punto (22-oct).
    const delivery = { ...initialDetails("domicilio", ""), branchId: UUID_2 };
    expect(buildOrderPayload(delivery, form, "ref", null, "v1").branch_id).toBeNull();
  });
});

describe("los locales y sus mesas", () => {
  const raw = {
    ok: true,
    branches: [
      { id: UUID, name: "Matriz", address: "Quito", table_count: 9, is_default: true },
      { id: UUID_2, name: "Norte", address: null, table_count: 14, is_default: false },
      { id: "no-uuid", name: "Mala", table_count: 3 },
      { id: UUID_2, name: "   ", table_count: 3 },
    ],
    specials_min_people: 25,
  };

  it("lee lo que manda la base y descarta lo que no tiene forma", () => {
    const config = parseGuidedConfig(raw);
    expect(config.branches.map((b) => b.name)).toEqual(["Matriz", "Norte"]);
    expect(config.specialsMinPeople).toBe(25);
  });

  it("sin respuesta o con números fuera de rango vale lo de fábrica", () => {
    expect(parseGuidedConfig(null).specialsMinPeople).toBe(20);
    expect(parseGuidedConfig({ ...raw, ok: false }).branches).toEqual([]);
    const odd = parseGuidedConfig({
      ok: true,
      specials_min_people: 500,
      branches: [{ id: UUID, name: "Matriz", table_count: 0 }],
    });
    expect(odd.specialsMinPeople).toBe(20);
    expect(odd.branches[0].tableCount).toBe(9);
  });

  it("las mesas son las del local elegido; sin elegir, las del principal", () => {
    const config = parseGuidedConfig(raw);
    expect(branchFor(config, null)?.name).toBe("Matriz");
    expect(tablesFor(config, UUID_2)).toBe(14);
    expect(tablesFor(config, null)).toBe(9);
    expect(tablesFor(parseGuidedConfig(null), null)).toBe(9);
  });

  it("una mesa que el local no tiene no deja seguir", () => {
    const details = { ...initialDetails("restaurante", ""), tableNumber: 12 };
    expect(stepError("mesa", ctx({ details, tables: 9 }))).toBe("table_required");
    expect(stepError("mesa", ctx({ details, tables: 14 }))).toBeNull();
  });

  it("el plazo del permiso de salud viene de la base; fuera de 30–3650 o sin él, el respaldo (F-338)", () => {
    expect(
      parseGuidedConfig({ ...raw, contact_retention_days: 120 }).contactRetentionDays
    ).toBe(120);
    expect(
      parseGuidedConfig({ ...raw, contact_retention_days: 30 }).contactRetentionDays
    ).toBe(30);
    expect(
      parseGuidedConfig({ ...raw, contact_retention_days: 3650 }).contactRetentionDays
    ).toBe(3650);
    // Lo que la base no aceptaría, o una base anterior sin la clave: el respaldo.
    for (const odd of [29, 3651, 90.5, "muchos", null]) {
      expect(
        parseGuidedConfig({ ...raw, contact_retention_days: odd }).contactRetentionDays,
        String(odd)
      ).toBe(CONTACT_RETENTION_DAYS);
    }
    expect(parseGuidedConfig(raw).contactRetentionDays).toBe(CONTACT_RETENTION_DAYS);
    expect(parseGuidedConfig(null).contactRetentionDays).toBe(CONTACT_RETENTION_DAYS);
  });
});

describe("la carta y las capas (5.3)", () => {
  const item = (partial: Partial<MenuItem>): MenuItem =>
    ({
      id: "i",
      name: "Plato",
      category: "porciones",
      price: 1,
      variants: null,
      is_active: true,
      is_alcohol: false,
      ...partial,
    }) as MenuItem;

  it("Extras no sale como categoría; las secciones vacías tampoco", () => {
    const sections = menuSections([
      item({ category: "extras" }),
      item({ category: "porciones" }),
    ]);
    expect(sections.map((s) => s.category)).toEqual(["porciones"]);
  });

  it("los especiales solo salen en una reserva grande, y entonces primero", () => {
    const items = [
      item({ id: "p", category: "porciones" }),
      item({ id: "s", category: "especiales_reserva", reservation_only: true }),
      item({
        id: "r",
        category: "especiales_reserva",
        reservation_only: true,
        also_regular: true,
      }),
    ];
    const normal = menuSections(items);
    expect(normal.map((s) => s.category)).toEqual(["especiales_reserva", "porciones"]);
    expect(normal[0].items.map((i) => i.id)).toEqual(["r"]);
    const big = menuSections(items, true);
    expect(big[0].items.map((i) => i.id)).toEqual(["s", "r"]);
    expect(regularMenu(items).map((i) => i.id)).toEqual(["p", "r"]);
  });

  it("«Agrégale» trae productos simples de las categorías que marca la base", () => {
    const options = addonItems([
      item({ id: "a", category: "extras", is_addon: true }),
      item({
        id: "b",
        category: "porciones",
        is_addon: true,
        variants: [{ key: "x", label: "X", price: 1 }],
      }),
      item({ id: "c", category: "bebidas" }),
      item({ id: "d", category: "porciones", is_addon: true, price: 0 }),
      item({ id: "e", category: "porciones" }),
    ]);
    expect(options.map((o) => o.id)).toEqual(["a"]);
  });

  it("el precio «desde» es el de la variante más barata", () => {
    expect(
      fromPrice({
        price: null,
        variants: [
          { key: "n", label: "N", price: 6 },
          { key: "t", label: "T", price: 9 },
        ],
      })
    ).toBe(6);
    expect(fromPrice({ price: 4.5, variants: null })).toBe(4.5);
  });

  it("dice «desde» solo si las opciones cuestan distinto", () => {
    const same = [
      { key: "c", label: "Papas cocinadas", price: 4.5 },
      { key: "f", label: "Papas fritas", price: 4.5 },
    ];
    expect(hasPriceRange({ variants: same })).toBe(false);
    expect(
      hasPriceRange({ variants: [...same, { key: "x", label: "X", price: 5 }] })
    ).toBe(true);
    expect(hasPriceRange({ variants: null })).toBe(false);
  });

  const burger = [
    component({
      id: "b1",
      name: "Pan (base)",
      layer_key: "pan_abajo",
      sort_order: 1,
      removable: false,
    }),
    component({
      id: "b2",
      name: "Carne",
      layer_key: "carne_cordero",
      sort_order: 2,
      removable: false,
    }),
    component({
      id: "b3",
      name: "Queso",
      layer_key: "queso_cheddar",
      sort_order: 3,
      max_extra: 3,
      allergens: ["lacteos"],
    }),
    component({ id: "b4", name: "Lechuga", layer_key: "lechuga", sort_order: 4 }),
    component({
      id: "b5",
      name: "Pan (tapa)",
      layer_key: "pan_arriba",
      sort_order: 5,
      removable: false,
    }),
  ];

  it("se dibuja por capas solo con tapa de pan", () => {
    expect(hasLayers(burger)).toBe(true);
    expect(hasLayers(burger.slice(0, 2))).toBe(false);
  });

  it("doble repite la carne, el extra repite la capa, lo quitado no está y lo agregado va bajo la tapa", () => {
    const layers = burgerLayers(
      burger,
      [
        { component_id: "b3", action: "extra", name: "Queso", price_delta: 0.8 },
        { component_id: "b4", action: "remove", name: "Lechuga", price_delta: 0 },
      ],
      { key: "doble", label: "Doble", price: 7 },
      [
        { name: "Huevo", label: "Huevo" },
        { name: "Papas fritas", label: "Papas fritas" },
      ]
    );
    expect(layers.map((l) => l.kind)).toEqual([
      "bun_bottom",
      "patty_lamb",
      "patty_lamb",
      "cheddar",
      "cheddar",
      "egg",
      "bun_top",
    ]);
  });

  it("resalta solo los alérgenos marcados que tiene el ingrediente", () => {
    expect(riskyAllergens(burger[2], ["lacteos", "huevo"])).toEqual(["lacteos"]);
    expect(riskyAllergens(burger[3], ["lacteos"])).toEqual([]);
  });
});

describe("el carrito con «Agrégale» y alergias", () => {
  beforeEach(() => clearCart());

  it("las porciones suman al precio de cada unidad", () => {
    const addons = [
      { menu_item_id: UUID_2, name: "Aguacate", unit_price: 1, quantity: 2 },
    ];
    expect(addonsPrice(addons)).toBe(2);
    expect(lineUnitPrice(cartLine({ addons }))).toBe(7.5);
    expect(cartTotals([cartLine({ addons, quantity: 2 })]).total).toBe(15);
  });

  it("dos platos iguales con distintas alergias o porciones no se juntan", () => {
    const { id: _id, quantity: _q, ...base } = cartLine();
    void _id;
    void _q;
    addToCart(base);
    addToCart({ ...base, allergens: ["huevo"] });
    addToCart({
      ...base,
      addons: [{ menu_item_id: UUID_2, name: "Aguacate", unit_price: 1, quantity: 1 }],
    });
    addToCart(base);
    expect(getCart().map((l) => l.quantity)).toEqual([2, 1, 1]);
  });
});

describe("el panel (A-3)", () => {
  const line = (id: string, name: string, parent: string | null = null): OrderItem => ({
    id,
    menu_item_id: null,
    name,
    variant_label: null,
    quantity: 1,
    unit_price: 1,
    subtotal: 1,
    combo: false,
    notes: null,
    parent_item_id: parent,
  });

  it("la cocina ve lo de «Agrégale» debajo de su plato, y una hija sin plato sale sola", () => {
    const groups = groupOrderLines([
      line("a", "Oveja Negra"),
      line("b", "Aguacate", "a"),
      line("c", "Seco de Chivo"),
      line("d", "Huevo", "zz"),
    ]);
    expect(groups.map((g) => [g.line.name, g.addons.map((x) => x.name)])).toEqual([
      ["Oveja Negra", ["Aguacate"]],
      ["Seco de Chivo", []],
      ["Huevo", []],
    ]);
  });

  it("el editor guarda el título de las opciones solo con opciones, y la carta normal", () => {
    const draft = {
      ...emptyMenuItemDraft(),
      name: "Parrillada de pollo",
      hasVariants: true,
      variants: [{ key: "c", label: "Papas cocinadas", price: 4.5 }],
      variant_title: "  Papas ",
      also_regular: true,
    };
    expect(draftToPayload(draft)).toMatchObject({
      variant_title: "Papas",
      also_regular: true,
    });
    expect(
      draftToPayload({ ...draft, hasVariants: false, price: "4.5" }).variant_title
    ).toBeNull();
    expect(draftToPayload({ ...draft, variant_title: "   " }).variant_title).toBeNull();
  });
});

describe("D116 · la sucursal de «Nueva orden» y la regla de cada sucursal", () => {
  const raw = {
    ok: true,
    branches: [
      {
        id: UUID,
        name: "Matriz",
        address: "Quito",
        table_count: 9,
        is_default: true,
        service_charge_pct: "0.00",
        final_consumer_cap: 50,
      },
      {
        id: UUID_2,
        name: "Norte",
        address: null,
        table_count: 14,
        is_default: false,
        service_charge_pct: 10,
        final_consumer_cap: "80.00",
      },
    ],
    history: [
      { id: UUID, name: "Matriz" },
      { id: UUID_2, name: "Norte" },
      { id: "no-uuid", name: "Mala" },
      { id: UUID_2, name: "  " },
    ],
  };
  const rule = { invoicingOn: true, finalConsumerCap: 50, serviceChargePct: 0 };

  it("lee las sucursales donde registra, con su servicio y su tope, y las de su historial", () => {
    const parsed = parseOrderBranches(raw);
    expect(
      parsed?.branches.map((b) => [b.name, b.tableCount, b.serviceChargePct])
    ).toEqual([
      ["Matriz", 9, 0],
      ["Norte", 14, 10],
    ]);
    expect(parsed?.branches[1].finalConsumerCap).toBe(80);
    // En el orden de la base (la principal primero), sin ids malos ni nombres vacíos.
    expect(parsed?.history).toEqual([
      { id: UUID, name: "Matriz" },
      { id: UUID_2, name: "Norte" },
    ]);
    // Una respuesta sin la lista (o con la «seen» de antes) deja el historial sin sucursales.
    expect(parseOrderBranches({ ok: true, branches: [] })?.history).toEqual([]);
    expect(parseOrderBranches({ ok: true, seen: raw.history })?.history).toEqual([]);
    expect(parseOrderBranches({ ...raw, ok: false })).toBeNull();
    expect(parseOrderBranches(null)).toBeNull();
  });

  it("arranca con la elegida si sigue en la lista; si no, la primera; sin lista, null (la principal)", () => {
    const list = parseOrderBranches(raw)?.branches ?? [];
    expect(pickOrderBranch(list, UUID_2)).toBe(UUID_2);
    expect(pickOrderBranch(list, "33333333-3333-4333-8333-333333333333")).toBe(UUID);
    expect(pickOrderBranch(list, null)).toBe(UUID);
    // Quien registra solo en Norte arranca en Norte, no en la principal.
    expect(pickOrderBranch(list.slice(1), null)).toBe(UUID_2);
    expect(pickOrderBranch([], UUID_2)).toBeNull();
  });

  it("el pedido del panel manda la sucursal elegida", () => {
    const details = {
      ...initialDetails("restaurante", "", "efectivo"),
      branchId: UUID_2,
    };
    expect(
      buildAdminOrderPayload(details, { name: "Ana", phone: "" }, "ref", null).branch_id
    ).toBe(UUID_2);
    const main = initialDetails("domicilio", "", "efectivo");
    expect(
      buildAdminOrderPayload(main, { name: "Ana", phone: "" }, "ref", null).branch_id
    ).toBeNull();
  });

  it("el servicio y el tope que se avisan son los de la sucursal elegida", () => {
    const norte = parseOrderBranches(raw)?.branches[1] ?? null;
    const branchRule = ruleForBranch(rule, norte);
    expect(serviceChargeNotice(branchRule, "restaurante")).toBe(10);
    expect(serviceChargeNotice(rule, "restaurante")).toBeNull();
    expect(buyerRequired(branchRule, 70)).toBe(false);
    expect(buyerRequired(rule, 70)).toBe(true);
    // Sin sucursal, o sin sus datos, la regla de la principal.
    expect(ruleForBranch(rule, null)).toBe(rule);
    expect(ruleForBranch(null, norte)).toBeNull();
    expect(ruleForBranch(rule, { serviceChargePct: null, finalConsumerCap: 0 })).toEqual(
      rule
    );
  });

  it("la web lee el servicio y el tope de cada local de get_guided_config", () => {
    const config = parseGuidedConfig(raw);
    expect(branchFor(config, UUID_2)?.serviceChargePct).toBe(10);
    expect(branchFor(config, UUID_2)?.finalConsumerCap).toBe(80);
    // Una base sin la v3 no los manda: rige la regla de la principal.
    const old = parseGuidedConfig({
      ok: true,
      branches: [{ id: UUID, name: "Matriz", table_count: 9, is_default: true }],
    });
    expect(old.branches[0].serviceChargePct).toBeNull();
    expect(ruleForBranch(rule, old.branches[0])).toEqual(rule);
  });
});
