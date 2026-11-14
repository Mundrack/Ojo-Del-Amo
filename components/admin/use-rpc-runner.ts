"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import { failureMessage, type ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * Ejecuta una acción del panel que es una RPC (G05, H25): muestra el
 * mensaje de la base si falla, avisa si salió bien y recarga la pantalla.
 * Devuelve la respuesta para quien necesite más datos (por ejemplo, el
 * resultado del conteo de caja o el número de una factura). Una acción por
 * tandas pasa `refresh: false` y recarga una sola vez al terminar. Una
 * respuesta que atiende quien llama (`handled`, por ejemplo reauth_required,
 * que abre el cuadro de la reautenticación fuerte de 2.5) vuelve tal cual,
 * sin aviso ni recarga.
 */
export function useRpcRunner() {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function run(
    action: Promise<ServiceResult>,
    success?: string,
    opts?: { refresh?: boolean; handled?: (result: RpcResult | null) => boolean }
  ): Promise<RpcResult | null> {
    setBusy(true);
    const response = await action;
    setBusy(false);
    if (opts?.handled?.(response.result)) return response.result;
    const failure = failureMessage(response);
    if (failure) {
      toast.error(failure);
      return null;
    }
    if (success) toast.success(success);
    if (opts?.refresh !== false) router.refresh();
    return response.result;
  }

  return { busy, run, refresh: () => router.refresh() };
}
