import { describe, expect, it } from "vitest";
import { stepErrorField } from "@/lib/guided-order-pure";

/**
 * B6.8 (i18n-a11y-perf-15 de docs/26): el aviso de un error del pedido
 * guiado va a su campo (que queda marcado y recibe el foco); los errores que
 * no son de un campo se avisan como antes.
 */
describe("el aviso de cada campo del pedido guiado (B6.8)", () => {
  it("los errores de un campo van a ese campo", () => {
    expect(stepErrorField("name_required")).toBe("name");
    expect(stepErrorField("phone_required")).toBe("phone");
    expect(stepErrorField("phone_invalid")).toBe("phone");
    expect(stepErrorField("address_required")).toBe("address");
    expect(stepErrorField("out_of_delivery_range")).toBe("address");
    expect(stepErrorField("reservation_datetime_required")).toBe("reservation_at");
    expect(stepErrorField("reservation_datetime_invalid")).toBe("reservation_at");
    expect(stepErrorField("billing_id_required")).toBe("billing_id");
    expect(stepErrorField("invoice_email_required")).toBe("billing_email");
    expect(stepErrorField("invoice_address_required")).toBe("billing_address");
    expect(stepErrorField("consent_required")).toBe("consent");
  });

  it("los que no son de un campo no marcan ninguno", () => {
    expect(stepErrorField("type_required")).toBeNull();
    expect(stepErrorField("empty_cart")).toBeNull();
    expect(stepErrorField("degraded_notice")).toBeNull();
    expect(stepErrorField("account_name_repeated")).toBeNull();
  });
});
