"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { buyerIdDigits, shouldLookup, type BuyerData } from "@/lib/billing-lookup-pure";
import { lookupBillingBuyer } from "@/lib/services/billing-lookup";

/** Espera desde la última tecla antes de preguntar: escribir un RUC no consulta la cédula a medias. */
const LOOKUP_DEBOUNCE_MS = 400;

/** Qué se muestra bajo los campos: que se llenaron (revisarlos) o el mensaje de la base. */
export type BuyerLookupNotice =
  { kind: "filled" } | { kind: "failed"; message: string } | null;

/**
 * La consulta del comprador por su cédula en «Cobrar» (pedido del dueño del
 * 28-oct). `request` se llama cuando la caja cambia la cédula o el RUC: con
 * una identificación completa y válida pregunta una vez (tras la pausa), y
 * una respuesta vieja (la cédula cambió mientras tanto o se cerró el cuadro)
 * se descarta. `onFound` junta los datos y dice si llenó algo; solo entonces
 * se avisa. Sin coincidencia no cambia nada; si falló, el `message` de la
 * base tal cual.
 */
export function useBuyerLookup(onFound: (buyer: BuyerData) => boolean) {
  const [notice, setNotice] = useState<BuyerLookupNotice>(null);
  const ticket = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const foundRef = useRef(onFound);

  useEffect(() => {
    foundRef.current = onFound;
  });

  useEffect(
    () => () => {
      if (timer.current) clearTimeout(timer.current);
      ticket.current += 1;
    },
    []
  );

  const request = useCallback((raw: string) => {
    if (timer.current) clearTimeout(timer.current);
    ticket.current += 1;
    const mine = ticket.current;
    setNotice(null);
    if (!shouldLookup(raw)) return;
    const id = buyerIdDigits(raw);
    timer.current = setTimeout(() => {
      void lookupBillingBuyer(id).then((outcome) => {
        if (mine !== ticket.current) return;
        if (outcome.kind === "failed")
          setNotice({ kind: "failed", message: outcome.message });
        else if (outcome.kind === "found" && foundRef.current(outcome.buyer)) {
          setNotice({ kind: "filled" });
        }
      });
    }, LOOKUP_DEBOUNCE_MS);
  }, []);

  return { notice, request };
}
