"use client";

import { useEffect } from "react";
import messages from "@/lib/i18n/client-messages.json";
import { logError } from "@/lib/log";
import { BRAND_COLORS } from "@/lib/brand";

/**
 * Último recurso (H04): si falla el propio layout raíz, Next muestra esta
 * página en lugar de todo el documento. Aquí no hay proveedor de idiomas ni
 * hoja de estilos, así que el texto sale de los mensajes en los dos idiomas y
 * los estilos van en línea. Los lee de la copia pequeña (H33): este archivo va
 * en el JavaScript de todas las páginas.
 */
const { es, en } = messages;
const BG = BRAND_COLORS.background;
const FG = BRAND_COLORS.text;
const GOLD = BRAND_COLORS.gold;

export default function GlobalError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  useEffect(() => {
    logError("global", error);
  }, [error]);

  return (
    <html lang="es">
      <body
        style={{
          margin: 0,
          minHeight: "100vh",
          display: "grid",
          placeItems: "center",
          background: BG,
          color: FG,
          fontFamily: "system-ui, sans-serif",
          textAlign: "center",
          padding: "24px",
        }}
      >
        <main>
          <h1 style={{ fontSize: "2rem", margin: 0 }}>{es.error_page.title}</h1>
          <p style={{ opacity: 0.7 }}>{es.error_page.text}</p>
          <p lang="en" style={{ opacity: 0.6, marginTop: "1.5rem" }}>
            {en.error_page.title} {en.error_page.text}
          </p>
          <button
            type="button"
            onClick={reset}
            style={{
              marginTop: "1.5rem",
              background: GOLD,
              color: BG,
              border: 0,
              borderRadius: "999px",
              padding: "0.9rem 2rem",
              fontSize: "1rem",
              cursor: "pointer",
            }}
          >
            {es.error_page.retry} / {en.error_page.retry}
          </button>
        </main>
      </body>
    </html>
  );
}
