"use client";

import { useState } from "react";
import { useTranslations } from "next-intl";
import { Loader2 } from "lucide-react";
import { friendlyError } from "@/lib/errors";
import type { IoCopy } from "@/lib/content-io-pure";
import { loadRunIoCopy } from "@/lib/services/content";

const PRE =
  "mt-1 max-h-80 overflow-auto whitespace-pre-wrap break-words rounded-xl border border-ojo-line/60 p-2 text-[11px] text-ojo-cream/80";
const BUTTON =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1 text-xs text-ojo-cream/85 disabled:opacity-50";

type Load =
  | { state: "closed" }
  | { state: "loading" }
  | { state: "failed"; message: string }
  | { state: "gone" }
  | { state: "ready"; copy: IoCopy };

/**
 * Lo que se mandó a la IA y lo que volvió en una corrida (D85; F-343): se
 * lee al abrir (puede pasar de 100 KB) y se muestra tal cual, el prompt como
 * texto y la respuesta como JSON. Lo que volvió ya viene sin datos
 * personales (`run-io.ts`).
 */
export default function RunIoCopy({ runId }: { runId: string }) {
  const t = useTranslations("admin.content.io");
  const [load, setLoad] = useState<Load>({ state: "closed" });

  async function toggle() {
    if (load.state !== "closed") return setLoad({ state: "closed" });
    setLoad({ state: "loading" });
    const { copy, error } = await loadRunIoCopy(runId);
    if (error) return setLoad({ state: "failed", message: friendlyError(error) });
    setLoad(copy ? { state: "ready", copy } : { state: "gone" });
  }

  return (
    <div className="space-y-1">
      <button
        type="button"
        onClick={() => void toggle()}
        disabled={load.state === "loading"}
        className={BUTTON}
        aria-expanded={load.state === "ready"}
        data-testid="io-open"
      >
        {load.state === "loading" && (
          <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden />
        )}
        {t(load.state === "closed" || load.state === "loading" ? "open" : "close")}
      </button>
      {load.state === "failed" && <p className="text-ojo-ember">{load.message}</p>}
      {load.state === "gone" && <p className="text-ojo-muted">{t("gone")}</p>}
      {load.state === "ready" && (
        <div className="space-y-2" data-testid="io-copy">
          <p className="text-ojo-muted">
            {t("settings", {
              settings: Object.entries(load.copy.settings)
                .map(([key, value]) => `${key}: ${String(value)}`)
                .join(" · "),
            })}
          </p>
          <p className="text-ojo-cream">{t("sent")}</p>
          <pre className={PRE} data-testid="io-sent">
            {load.copy.sent}
          </pre>
          <p className="text-ojo-cream">{t("received")}</p>
          <pre className={PRE} data-testid="io-received">
            {JSON.stringify(load.copy.received, null, 2)}
          </pre>
        </div>
      )}
    </div>
  );
}
