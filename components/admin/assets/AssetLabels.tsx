"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { useTranslations } from "next-intl";
import QRCode from "qrcode";
import { BUTTON } from "@/components/admin/accounting/ui";

const QR_SIZE = 160;

/**
 * Las etiquetas de los bienes (G15b): el código, el nombre y un QR que abre
 * la toma física con ese código (`/admin/activos/toma-fisica?codigo=…`), para
 * imprimir y pegar. El QR se dibuja en el navegador; no sale nada afuera.
 */
export default function AssetLabels({
  assets,
}: {
  assets: { id: string; code: string; name: string; branch: string }[];
}) {
  const t = useTranslations("admin.assets.labels");
  const [qr, setQr] = useState<Record<string, string>>({});

  useEffect(() => {
    let alive = true;
    const origin = window.location.origin;
    Promise.all(
      assets.map(async (a) => {
        const url = `${origin}/admin/activos/toma-fisica?codigo=${encodeURIComponent(a.code)}`;
        return [
          a.id,
          await QRCode.toDataURL(url, { margin: 1, width: QR_SIZE }),
        ] as const;
      })
    ).then((pairs) => {
      if (alive) setQr(Object.fromEntries(pairs));
    });
    return () => {
      alive = false;
    };
  }, [assets]);

  return (
    <div className="space-y-4" data-testid="assets-labels">
      <div className="flex flex-wrap items-center gap-3 print:hidden">
        <button type="button" onClick={() => window.print()} className={BUTTON}>
          {t("print")}
        </button>
        <Link
          href="/admin/activos/toma-fisica"
          className={`${BUTTON} inline-flex items-center`}
        >
          {t("back")}
        </Link>
        <p className="text-xs text-ojo-cream/70">{t("hint", { n: assets.length })}</p>
      </div>
      {assets.length === 0 ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4 print:grid-cols-3 print:gap-2">
          {assets.map((a) => (
            <figure
              key={a.id}
              className="rounded-2xl border border-ojo-line/60 bg-white p-3 text-center text-black print:break-inside-avoid"
            >
              {qr[a.id] ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img
                  src={qr[a.id]}
                  alt=""
                  width={QR_SIZE}
                  height={QR_SIZE}
                  className="mx-auto"
                />
              ) : (
                <div
                  className="mx-auto aspect-square w-full max-w-40 animate-pulse bg-black/10"
                  aria-hidden
                />
              )}
              <figcaption className="mt-1 text-sm">
                <strong className="block text-base tracking-wider">{a.code}</strong>
                {/* Hasta dos líneas: el nombre impreso no se corta con puntos suspensivos.
                    Sin «block»: line-clamp-2 ya es una caja de bloque y «block» lo anularía. */}
                <span className="leading-snug line-clamp-2 break-words">{a.name}</span>
                <span className="block text-xs text-black/60">{a.branch}</span>
              </figcaption>
            </figure>
          ))}
        </div>
      )}
    </div>
  );
}
