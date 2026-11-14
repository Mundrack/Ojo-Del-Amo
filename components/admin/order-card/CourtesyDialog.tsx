"use client";

import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import { FIELD, LABEL } from "@/components/admin/accounting/ui";
import { useAuthorizer } from "@/lib/order-flow/use-authorizer";
import {
  REASON_NOTE_MAX,
  REASON_NOTE_MIN,
  reasonChoiceOk,
} from "@/lib/order-reasons-pure";
import {
  addCourtesyItem,
  COURTESY_MAX_QUANTITY,
  loadCourtesyMenu,
  type CourtesyDish,
} from "@/lib/services/order-adjust";
import { failureMessage } from "@/lib/services/settings";
import type { Order } from "@/lib/types";
import AuthorizedDialog from "./AuthorizedDialog";
import ReasonFields from "./ReasonFields";

/**
 * «Dar cortesía» (fila 3.5 e, P5; respuesta 4 del dueño del 15-oct: «es como
 * cortesía y punto: ya es un gasto que se acepta si se da»). Un plato de la
 * carta, regalado: va a 0 en la cuenta, no se factura y sus insumos van a
 * «Cortesías y pérdidas de servicio» (R5). Motivo de la lista y la contraseña
 * de quien autoriza (R35); la base lo vuelve a exigir todo
 * (`add_courtesy_item`) y su `message` se muestra tal cual.
 */
export default function CourtesyDialog({
  order,
  onClose,
  onDone,
}: {
  order: Pick<Order, "id" | "customer_name">;
  onClose: () => void;
  onDone: (message: string) => void;
}) {
  const t = useTranslations("admin.orders");
  const auth = useAuthorizer(true);
  const [menu, setMenu] = useState<CourtesyDish[] | null>(null);
  const [dishId, setDishId] = useState("");
  const [variant, setVariant] = useState("");
  const [quantity, setQuantity] = useState(1);
  const [code, setCode] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const dish = menu?.find((d) => d.id === dishId);

  useEffect(() => {
    let alive = true;
    void loadCourtesyMenu().then((dishes) => {
      if (alive) setMenu(dishes);
    });
    return () => {
      alive = false;
    };
  }, []);

  async function submit() {
    if (!dish) return setError(t("courtesy.dish_missing"));
    if (dish.variants.length > 0 && !variant)
      return setError(t("courtesy.variant_missing"));
    if (quantity < 1 || quantity > COURTESY_MAX_QUANTITY)
      return setError(t("courtesy.quantity_invalid", { max: COURTESY_MAX_QUANTITY }));
    if (!reasonChoiceOk("courtesy", code, note))
      return setError(
        t("adjust.reason_invalid", { min: REASON_NOTE_MIN, max: REASON_NOTE_MAX })
      );
    if (!auth.ready) return setError(t("authorize.missing"));
    setError(null);
    setBusy(true);
    const outcome = await auth.authorize((client) =>
      addCourtesyItem(client, {
        orderId: order.id,
        menuItemId: dish.id,
        variant: variant || null,
        quantity,
        reasonCode: code,
        note,
      })
    );
    setBusy(false);
    if ("failure" in outcome) return setError(auth.failureText(outcome.failure));
    const failure = failureMessage(outcome.response);
    if (failure) return setError(failure);
    onDone(t("courtesy.done", { quantity, name: dish.name }));
    onClose();
  }

  return (
    <AuthorizedDialog
      testId="order-courtesy"
      title={t("courtesy.title")}
      summary={t("courtesy.summary", { name: order.customer_name })}
      submitLabel={t("courtesy.submit")}
      busy={busy}
      error={error}
      auth={auth}
      onClose={onClose}
      onSubmit={() => void submit()}
    >
      <label className={LABEL}>
        {t("courtesy.dish")}
        <select
          value={dishId}
          onChange={(e) => {
            setDishId(e.target.value);
            setVariant("");
          }}
          required
          disabled={!menu}
          className={FIELD}
        >
          <option value="">
            {menu ? t("courtesy.dish_placeholder") : t("courtesy.loading")}
          </option>
          {(menu ?? []).map((d) => (
            <option key={d.id} value={d.id}>
              {d.name}
            </option>
          ))}
        </select>
      </label>
      {dish && dish.variants.length > 0 && (
        <label className={LABEL}>
          {t("courtesy.variant")}
          <select
            value={variant}
            onChange={(e) => setVariant(e.target.value)}
            required
            className={FIELD}
          >
            <option value="">{t("courtesy.variant_placeholder")}</option>
            {dish.variants.map((v) => (
              <option key={v.key} value={v.key}>
                {v.label}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={LABEL}>
        {t("courtesy.quantity")}
        <input
          type="number"
          inputMode="numeric"
          min={1}
          max={COURTESY_MAX_QUANTITY}
          value={quantity}
          onChange={(e) => setQuantity(Math.trunc(Number(e.target.value)) || 1)}
          className={FIELD}
        />
      </label>
      <ReasonFields
        action="courtesy"
        code={code}
        note={note}
        onCode={setCode}
        onNote={setNote}
      />
      <p className="text-xs text-ojo-cream/65">{t("courtesy.notice")}</p>
    </AuthorizedDialog>
  );
}
