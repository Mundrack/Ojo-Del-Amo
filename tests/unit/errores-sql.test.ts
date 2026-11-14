import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Regla T7 (docs/00, H04): el contrato de errores entre SQL y la interfaz se
 * prueba. Cada código que devuelve una RPC (`'error', 'codigo'`) tiene que
 * tener su mensaje en los dos idiomas, o estar en la lista de códigos que
 * solo ve el panel (que muestra el `message` del servidor tal cual).
 */
/** Códigos que solo devuelven RPC del panel; el panel muestra el `message` del servidor. */
// invalid_state (H17): despachar un pedido que cambió en otra pantalla; el panel muestra el mensaje del servidor.
const PANEL_ONLY_CODES = new Set([
  // B11.5: devolver el anticipo fuera del plazo de la política; lo pide la
  // caja en el panel, que muestra el mensaje del servidor.
  "policy",
  "in_use",
  "too_many",
  "duplicate_name",
  "invalid_state",
  // H23b: cupo semanal de guiones o variantes; lo ve solo el dueño.
  "quota",
  // Arreglo de la IA (2026-10-15): ai_reserve frena por el tope semanal; la
  // Edge Function ai-weekly lo convierte en su mensaje y el panel lo muestra.
  "tope",
  // H25: Configuración → Facturación incompleta; lo ve solo el dueño.
  "not_configured",
  // G07: la consola de la plataforma (solo el desarrollador) muestra el mensaje del servidor.
  "evidence_required",
  "needs_confirmation",
  "overlap",
  // Tercera revisión: aprobar una versión que dejaría un hueco en la vigencia.
  "gap",
  // G09: RRHH pide el acuerdo de confidencialidad; el panel muestra el acuerdo (RrhhNotice).
  "confidentiality_required",
  // G14a: dos personas calculan la misma declaración a la vez; el panel pide recargar.
  "conflict",
  // G06: decidir, exportar o entregar a una autoridad sin el segundo factor;
  // el panel muestra el mensaje del servidor.
  "mfa_required",
  // 2.5: cambiar una automatización o un valor legal sin la reautenticación
  // fuerte de los últimos 5 minutos; el cuadro del panel la hace antes y, si
  // aun así llega, muestra el mensaje del servidor.
  "reauth_required",
  // 3.4: revertir un cobro sin la contraseña de quien autoriza de los últimos
  // 5 minutos, o de un pedido que ya tiene factura; el cuadro del panel muestra
  // el mensaje del servidor. (billing_required también lo devuelve
  // create_order: tiene su texto en errors.create_order.)
  "password_required",
  "has_invoice",
  // P4b: un pedido cobrado no se cancela ni se anula de un paso; la tarjeta
  // abre el cuadro de la devolución en dos pasos y, si aun así llega, el
  // panel muestra el mensaje del servidor.
  "refund_request_required",
  // P4c (F-30): revert_payment ya no revierte de un paso; la tarjeta abre el
  // cuadro de dos pasos y, si un cliente viejo lo llama, ve el mensaje.
  "revert_request_required",
  // 3b.3: anular un cobro en línea que PayPhone no anula (parte del total o
  // de otro día) o de un pedido que no se pagó en línea; el cuadro de la
  // devolución muestra el mensaje del servidor.
  "manual_refund",
  "not_online",
  // 6.1 B: una cuenta con anticipo se resuelve desde la reserva, y no se cobra
  // con una transferencia de su reserva por verificar; los dicen la tarjeta y
  // el cuadro «Cobrar» del panel con el mensaje del servidor.
  "reservation_advance",
  "reservation_payment_pending",
  // D89 (F-317, F-318): la fecha de una compra fuera de su ventana y la
  // unidad distinta de la del insumo; las devuelve register_purchase, que
  // solo llama «Nueva compra» del panel, y el formulario pone el mensaje
  // del servidor bajo su campo.
  "invalid_date",
  "invalid_unit",
  // 6.4 (F-40): cancelar sin cobrar un pedido con su captura sin verificar
  // pide el motivo «No llegó el pago»; el cuadro del panel muestra el mensaje.
  "receipt_unverified",
]);

function codesIn(sql: string): Set<string> {
  return new Set([...sql.matchAll(/'error',\s*'([a-z_]+)'/g)].map((m) => m[1]));
}

describe("contrato de errores SQL ↔ mensajes (T7)", () => {
  it("cada código de create_order tiene su mensaje en español y en inglés", () => {
    const codes = codesIn(latestFunctionBody("create_order"));
    expect(codes.size).toBeGreaterThan(10);
    for (const code of codes) {
      expect(es.errors.create_order, `es: errors.create_order.${code}`).toHaveProperty(
        code
      );
      expect(en.errors.create_order, `en: errors.create_order.${code}`).toHaveProperty(
        code
      );
    }
  });

  it("todo código de error de las migraciones está traducido o es solo del panel", () => {
    const known = new Set([
      ...Object.keys(es.errors.create_order),
      ...Object.keys(es.errors).filter((k) => k !== "create_order"),
      ...PANEL_ONLY_CODES,
    ]);
    const all = new Set(migrationFiles.flatMap((f) => [...codesIn(migrationText(f))]));
    const missing = [...all].filter((code) => !known.has(code));
    expect(
      missing,
      "códigos sin mensaje: tradúcelos o decide que son solo del panel"
    ).toEqual([]);
  });
});
