// PayPhone simulado (3b): SOLO para la pila local y la CI, donde la puerta es
// `kong`. En cualquier otro lugar responde 404 y no hace nada. Imita el botón
// de pago por redirección sin guardar nada: el número de la transacción
// lleva el monto y la decisión (monto en centavos × 10 + 3 aprobada o + 2
// cancelada), así Confirm responde lo mismo en cualquier worker.
//   · POST /api/button/Prepare: valida que las partes sumen el monto y
//     devuelve payWithCard = responseUrl?id=…&clientTransactionId=… (como si
//     el cliente hubiera pagado con una tarjeta aprobada);
//   · POST /api/button/V2/Confirm {id, clientTxId}: la transacción, aprobada
//     (3) o cancelada (2) según el número; id 0 o menos → errorCode 20;
//   · POST /api/Reverse {id}: true.
// Sin «Bearer» responde 401, como PayPhone con un token malo.
const URL = Deno.env.get("SUPABASE_URL") ?? "";
const LOCAL = (() => {
  try {
    return new globalThis.URL(URL).hostname === "kong";
  } catch {
    return false;
  }
})();
const APPROVED = 3;
const CANCELLED = 2;
const DECISION_BASE = 10;
const NOT_FOUND_CODE = 20;
const HTTP_BAD_REQUEST = 400;
const HTTP_UNAUTHORIZED = 401;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (!LOCAL) return new Response("Not found", { status: 404 });
  if (!(req.headers.get("Authorization") ?? "").startsWith("Bearer "))
    return json({ message: "Unauthorized" }, HTTP_UNAUTHORIZED);
  const path = new globalThis.URL(req.url).pathname;
  const body = (await req.json().catch(() => ({}))) as Record<string, unknown>;
  const n = (key: string) => (typeof body[key] === "number" ? (body[key] as number) : 0);

  if (path.endsWith("/api/button/Prepare")) {
    const sum =
      n("amountWithoutTax") + n("amountWithTax") + n("tax") + n("service") + n("tip");
    if (n("amount") <= 0 || sum !== n("amount"))
      return json(
        {
          message:
            "El campo Amount no es igual a la suma de AmountWithTax, AmountWithoutTax, Tax, Service, Tip",
          errorCode: 1,
        },
        HTTP_BAD_REQUEST
      );
    const id = n("amount") * DECISION_BASE + APPROVED;
    const back = new globalThis.URL(String(body.responseUrl));
    back.searchParams.set("id", String(id));
    back.searchParams.set("clientTransactionId", String(body.clientTransactionId));
    return json({
      paymentId: id,
      payWithCard: back.toString(),
      payWithPayPhone: back.toString(),
    });
  }

  if (path.endsWith("/api/button/V2/Confirm")) {
    const id = n("id");
    if (id <= 0)
      return json(
        { message: "La transacción no existe.", errorCode: NOT_FOUND_CODE },
        HTTP_BAD_REQUEST
      );
    const approved = id % DECISION_BASE === APPROVED;
    return json({
      statusCode: approved ? APPROVED : CANCELLED,
      transactionStatus: approved ? "Approved" : "Canceled",
      transactionId: id,
      clientTransactionId: body.clientTxId,
      authorizationCode: `SIM${id}`,
      amount: Math.floor(id / DECISION_BASE),
      currency: "USD",
      cardType: "Credit",
      cardBrand: "Visa",
      lastDigits: "4242",
      message: approved ? null : "Transacción cancelada por el cliente.",
    });
  }

  if (path.endsWith("/api/Reverse")) return json(true);
  return new Response("Not found", { status: 404 });
});
