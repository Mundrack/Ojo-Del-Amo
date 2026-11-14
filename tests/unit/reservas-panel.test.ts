import { describe, expect, it } from "vitest";
import { reservationsHref } from "@/lib/admin-orders-pure";
import { ACCOUNT_MERGED_REASON } from "@/lib/reservation-merge-pure";
import { reservationStartsAt } from "@/components/admin/order-card/order-card-meta";
import {
  accountMoney,
  advanceState,
  canAddAccount,
  canCancelAccount,
  canReschedule,
  kitchenStage,
  MAX_RESERVATION_ACCOUNTS,
  mergeTargets,
  movableQuantity,
  moveTargets,
  reservationMoney,
  sortedAccounts,
  type ReservationAccount,
  type ReservationPayment,
  type ReservationRow,
} from "@/lib/admin-reservations-pure";
import { migrationFiles, migrationText } from "./migraciones";
import {
  advanceLeft,
  advancePaidWith,
  canMarkNoShow,
  canSettleAdvance,
  pendingRefund,
  suggestedRefundMethod,
} from "@/lib/reservation-refund-pure";

/**
 * Panel → Órdenes → Reservas (6.1, parte B-3): lo que se suma para mostrar
 * cada cuenta y la reserva. Los montos los fija la base; aquí se prueba que
 * el panel los lee bien (lo pagado es lo que el anticipo dejó en los platos).
 */
const ID = "11111111-1111-4111-8111-111111111111";

function payment(status: ReservationPayment["status"], amount = 10): ReservationPayment {
  return { id: `${status}-${amount}`, amount, method: "transferencia", status };
}

function account(partial: Partial<ReservationAccount> = {}): ReservationAccount {
  return {
    id: "a1",
    name: "Ana",
    position: 1,
    orders: [
      {
        id: "o1",
        total: 20.5,
        status: "nueva",
        payment_status: "pendiente",
        items: [
          {
            id: "l1",
            name: "Rack de Cordero",
            variant_label: null,
            quantity: 1,
            subtotal: 16.5,
            prepaid: 8.25,
            preordered: true,
            line_kind: "normal",
          },
          {
            id: "l2",
            name: "Limonada",
            variant_label: null,
            quantity: 2,
            subtotal: 4,
            prepaid: 0,
            preordered: false,
            line_kind: "normal",
          },
        ],
      },
    ],
    ...partial,
  };
}

function reservation(partial: Partial<ReservationRow> = {}): ReservationRow {
  return {
    id: ID,
    reserved_at: "2026-10-25T18:00:00Z",
    people_count: 6,
    holder_name: "Ana",
    holder_phone: "0991234567",
    advance_plan: "mitad",
    status: "abierta",
    channel: "web",
    seen_at: null,
    created_at: "2026-10-22T07:00:00Z",
    branch: { name: "Matriz" },
    accounts: [account()],
    payments: [],
    ...partial,
  };
}

describe("el anticipo de la reserva", () => {
  it("por verificar manda; después, verificado; después, rechazado; si no, sin pago", () => {
    expect(advanceState([])).toBe("sin_pago");
    expect(advanceState([payment("rechazado")])).toBe("rechazado");
    expect(advanceState([payment("rechazado"), payment("verificado")])).toBe(
      "verificado"
    );
    expect(advanceState([payment("verificado"), payment("por_verificar")])).toBe(
      "por_verificar"
    );
  });
});

describe("el dinero de una cuenta", () => {
  it("lo pagado es lo que el anticipo dejó en sus platos; lo que falta, el resto", () => {
    expect(accountMoney(account())).toMatchObject({
      total: 20.5,
      paid: 8.25,
      due: 12.25,
      charged: false,
      cancelled: false,
    });
  });

  it("una cortesía no cuenta como pagada; sin pedido, todo en cero", () => {
    const withCourtesy = account();
    withCourtesy.orders[0]?.items?.push({
      id: "l3",
      name: "Postre",
      variant_label: null,
      quantity: 1,
      subtotal: 0,
      prepaid: 3,
      preordered: false,
      line_kind: "cortesia",
    });
    expect(accountMoney(withCourtesy).paid).toBe(8.25);
    expect(accountMoney(account({ orders: [] }))).toMatchObject({
      order: null,
      total: 0,
      due: 0,
    });
  });

  it("cobrada o cancelada se nota", () => {
    const paid = account();
    if (paid.orders[0]) paid.orders[0].payment_status = "pagada";
    expect(accountMoney(paid).charged).toBe(true);
    const cancelled = account();
    if (cancelled.orders[0]) cancelled.orders[0].status = "cancelada";
    expect(accountMoney(cancelled).cancelled).toBe(true);
  });
});

describe("el dinero de la reserva", () => {
  it("suma las cuentas vivas, lo verificado y lo que falta verificar", () => {
    const luis = account({ id: "a2", name: "Luis", position: 2 });
    if (luis.orders[0]) luis.orders[0].status = "cancelada";
    const r = reservation({
      accounts: [
        account(),
        luis,
        account({ id: "a3", name: "Vacía", position: 3, orders: [] }),
      ],
      payments: [
        payment("verificado", 9.25),
        payment("por_verificar", 2),
        payment("rechazado", 5),
      ],
    });
    expect(reservationMoney(r)).toEqual({
      total: 20.5,
      verified: 9.25,
      pending: 2,
      accounts: 3,
      charged: 0,
    });
  });

  it("las cuentas van en su orden y la dirección lleva a la reserva", () => {
    const r = reservation({
      accounts: [
        account({ id: "b", name: "Luis", position: 2 }),
        account({ id: "a", name: "Ana", position: 1 }),
      ],
    });
    expect(sortedAccounts(r).map((a) => a.name)).toEqual(["Ana", "Luis"]);
    expect(reservationsHref()).toBe("/admin/ordenes?estado=reservas");
    expect(reservationsHref(ID)).toBe(`/admin/ordenes?estado=reservas&reserva=${ID}`);
  });
});

describe("dividir la cuenta al llegar (22-oct)", () => {
  const luis = (status = "nueva", payment = "pendiente") =>
    account({
      id: "a2",
      name: "Luis",
      position: 2,
      orders: [{ id: "o2", total: 2, status, payment_status: payment, items: [] }],
    });
  const pedro = account({ id: "a3", name: "Pedro", position: 3, orders: [] });

  it("una reserva admite cuentas hasta 20 y nunca si está cancelada", () => {
    const many = Array.from({ length: MAX_RESERVATION_ACCOUNTS }, (_, i) =>
      account({ id: `a${i}`, position: i + 1 })
    );
    expect(canAddAccount(reservation())).toBe(true);
    expect(canAddAccount(reservation({ accounts: many }))).toBe(false);
    expect(canAddAccount(reservation({ status: "cancelada" }))).toBe(false);
  });

  it("cuántas porciones se pasan: la cuenta no se queda sin platos", () => {
    const ana = account();
    const [rack, limonadas] = ana.orders[0].items ?? [];
    expect(movableQuantity(ana, rack)).toBe(1);
    expect(movableQuantity(ana, limonadas)).toBe(2);
    const sola = account({
      orders: [{ ...ana.orders[0], items: [limonadas] }],
    });
    expect(movableQuantity(sola, limonadas)).toBe(1);
    expect(movableQuantity(sola, { ...limonadas, quantity: 1 })).toBe(0);
    expect(movableQuantity(ana, { ...rack, line_kind: "cortesia" })).toBe(0);
    const cobrada = account({
      orders: [{ ...ana.orders[0], payment_status: "pagada" }],
    });
    expect(movableQuantity(cobrada, rack)).toBe(0);
  });

  it("recibe la cuenta sin cobrar en la misma etapa de cocina, o sin pedido", () => {
    const ana = account();
    expect(kitchenStage(ana)).toBe("waiting");
    expect(kitchenStage(pedro)).toBe("none");
    expect(kitchenStage(luis("preparando"))).toBe("started");
    const names = (list: ReservationAccount[]) => list.map((a) => a.name);
    expect(names(moveTargets([ana, luis(), pedro], ana))).toEqual(["Luis", "Pedro"]);
    expect(names(moveTargets([ana, luis("preparando"), pedro], ana))).toEqual(["Pedro"]);
    expect(names(moveTargets([ana, luis("nueva", "pagada"), pedro], ana))).toEqual([
      "Pedro",
    ]);
  });
});

describe("cambiar la fecha, cancelar una cuenta y juntar cuentas (B6.7)", () => {
  const luis = (status = "nueva", payment = "pendiente", code: string | null = null) =>
    account({
      id: "a2",
      name: "Luis",
      position: 2,
      orders: [
        {
          id: "o2",
          total: 2,
          status,
          payment_status: payment,
          cancel_reason_code: code,
          items: [],
        },
      ],
    });
  const pedro = account({ id: "a3", name: "Pedro", position: 3, orders: [] });
  const names = (list: ReservationAccount[]) => list.map((a) => a.name);

  it("la fecha cambia con la reserva abierta y la cocina sin empezar (lo cancelado no cuenta)", () => {
    expect(canReschedule(reservation({ accounts: [account(), luis(), pedro] }))).toBe(
      true
    );
    expect(
      canReschedule(reservation({ accounts: [account(), luis("preparando")] }))
    ).toBe(false);
    expect(canReschedule(reservation({ accounts: [account(), luis("cancelada")] }))).toBe(
      true
    );
    expect(canReschedule(reservation({ status: "cerrada" }))).toBe(false);
  });

  it("una cuenta se cancela sola sin cobrar, sin empezar y si queda otra con pedido", () => {
    const r = reservation({ accounts: [account(), luis(), pedro] });
    expect(canCancelAccount(r, luis())).toBe(true);
    expect(canCancelAccount(r, pedro)).toBe(false);
    expect(
      canCancelAccount(reservation({ accounts: [account(), pedro] }), account())
    ).toBe(false);
    expect(canCancelAccount(r, luis("preparando"))).toBe(false);
    expect(canCancelAccount(r, luis("nueva", "pagada"))).toBe(false);
    expect(canCancelAccount(reservation({ status: "cancelada" }), luis())).toBe(false);
  });

  it("se junta con cuentas con pedido, sin cobrar y en la misma etapa; la juntada se nota", () => {
    expect(names(mergeTargets([account(), luis(), pedro], luis()))).toEqual(["Ana"]);
    expect(
      names(mergeTargets([account(), luis("preparando"), pedro], account()))
    ).toEqual([]);
    expect(mergeTargets([account(), luis(), pedro], pedro)).toEqual([]);
    const conCortesia = account();
    conCortesia.orders[0]?.items?.push({
      id: "l3",
      name: "Postre",
      variant_label: null,
      quantity: 1,
      subtotal: 0,
      prepaid: 0,
      preordered: false,
      line_kind: "cortesia",
    });
    expect(mergeTargets([conCortesia, luis()], conCortesia)).toEqual([]);
    expect(
      accountMoney(luis("cancelada", "pendiente", ACCOUNT_MERGED_REASON)).merged
    ).toBe(true);
    expect(accountMoney(luis("cancelada", "pendiente", "customer_request")).merged).toBe(
      false
    );
  });

  it("el motivo de la cuenta juntada es el que pone la base", () => {
    const sql = migrationText(
      migrationFiles.find((f) => f.includes("reservas_restos")) ?? ""
    );
    expect(sql).toContain(`c_reason constant text := '${ACCOUNT_MERGED_REASON}'`);
  });
});

describe("la tarjeta de una reserva en Órdenes (22-oct)", () => {
  it("titila desde la hora de la reserva: la hora solo cuenta en una reserva", () => {
    const at = "2026-10-24T00:00:00.000Z";
    expect(reservationStartsAt({ order_type: "reserva", reservation_at: at })).toBe(
      Date.parse(at)
    );
    expect(
      reservationStartsAt({ order_type: "reserva", reservation_at: null })
    ).toBeNull();
    expect(
      reservationStartsAt({ order_type: "reserva", reservation_at: "mañana" })
    ).toBeNull();
    expect(
      reservationStartsAt({ order_type: "restaurante", reservation_at: at })
    ).toBeNull();
  });
});

/**
 * B11.5: la devolución del anticipo que espera que la autoricen y cuándo se
 * ofrece «No llegó» (la base vuelve a mirar todo).
 */
describe("devolver el anticipo y «No llegó» (B11.5)", () => {
  const refund = (status: "pendiente" | "autorizada" | "rechazada" | "vencida") => ({
    id: `q-${status}`,
    amount: 10,
    method: "transferencia" as const,
    status,
    reason_code: "customer_request",
    requested_at: "2026-10-24T12:00:00Z",
  });

  it("la pendiente es la que espera; las decididas no", () => {
    expect(pendingRefund(reservation())).toBeNull();
    expect(
      pendingRefund(reservation({ refunds: [refund("rechazada"), refund("vencida")] }))
    ).toBeNull();
    expect(
      pendingRefund(reservation({ refunds: [refund("rechazada"), refund("pendiente")] }))
        ?.id
    ).toBe("q-pendiente");
  });

  it("«No llegó» pasada la hora, con las cobradas que se quedan (F-189)", () => {
    const after = new Date("2026-10-25T20:00:00Z");
    const before = new Date("2026-10-25T17:00:00Z");
    expect(canMarkNoShow(reservation(), 0, after)).toBe(true);
    expect(canMarkNoShow(reservation(), 0, before)).toBe(false);
    // Cerrada: solo si le quedó anticipo sin usar.
    expect(canMarkNoShow(reservation({ status: "cerrada" }), 0, after)).toBe(false);
    expect(
      canMarkNoShow(reservation({ status: "cerrada", advance_unused: 2 }), 0, after)
    ).toBe(true);
    expect(canMarkNoShow(reservation({ status: "cancelada" }), 20, after)).toBe(false);
    const paid = account({
      orders: [
        { id: "o2", total: 5, status: "nueva", payment_status: "pagada", items: [] },
      ],
    });
    expect(canMarkNoShow(reservation({ accounts: [paid] }), 0, after)).toBe(true);
    const started = account({
      orders: [
        {
          id: "o3",
          total: 5,
          status: "preparando",
          payment_status: "pendiente",
          items: [],
        },
      ],
    });
    expect(canMarkNoShow(reservation({ accounts: [started] }), 0, after)).toBe(false);
    const cancelled = account({
      orders: [
        {
          id: "o4",
          total: 5,
          status: "cancelada",
          payment_status: "pendiente",
          items: [],
        },
      ],
    });
    expect(canMarkNoShow(reservation({ accounts: [cancelled] }), 0, after)).toBe(true);
  });

  it("lo que queda del anticipo lo da la base; sin el dato, lo verificado (F-189)", () => {
    expect(advanceLeft(reservation({ advance_unused: 2 }), 22.5)).toBe(2);
    expect(advanceLeft(reservation({ advance_unused: null }), 22.5)).toBe(22.5);
    expect(canSettleAdvance(reservation(), 0)).toBe(true);
    expect(
      canSettleAdvance(reservation({ status: "cerrada", advance_unused: 0 }), 20)
    ).toBe(false);
    expect(
      canSettleAdvance(reservation({ status: "cerrada", advance_unused: 2 }), 0)
    ).toBe(true);
    expect(canSettleAdvance(reservation({ status: "cancelada" }), 20)).toBe(false);
  });

  it("cómo se pagó el anticipo y qué forma de devolver se propone (F-192)", () => {
    const pay = (
      method: string,
      status: "verificado" | "por_verificar",
      amount: number
    ) => ({
      id: `${method}-${status}-${amount}`,
      amount,
      method,
      status,
    });
    const both = reservation({
      payments: [
        pay("transferencia", "verificado", 10),
        pay("efectivo", "verificado", 2.5),
        pay("efectivo", "por_verificar", 9),
        pay("transferencia", "verificado", 1),
      ],
    });
    expect(advancePaidWith(both)).toEqual([
      { method: "transferencia", amount: 11 },
      { method: "efectivo", amount: 2.5 },
    ]);
    expect(suggestedRefundMethod(both)).toBe("transferencia");
    expect(
      suggestedRefundMethod(reservation({ payments: [pay("efectivo", "verificado", 5)] }))
    ).toBe("efectivo");
    expect(suggestedRefundMethod(reservation())).toBe("transferencia");
  });
});
