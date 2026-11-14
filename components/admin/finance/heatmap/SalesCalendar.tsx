"use client";

import { useState } from "react";
import TableScroll from "@/components/admin/TableScroll";
import { DayDetailModal } from "@/components/admin/finance/lazy-modals";
import { heatAlpha, heatFill } from "@/lib/heat-grid-pure";
import type { CalendarCell } from "@/lib/sales-calendar-pure";

/** Las primeras letras del día en la cabecera; el nombre completo va para el lector. */
const SHORT_WEEKDAY = 3;
/**
 * El número y el monto llevan su propio fondo: sobre el dorado fuerte el
 * texto no llegaría al contraste de 4,5:1 (E7), como el valor de `HeatGrid`.
 */
const CHIP = "rounded bg-ojo-charcoal px-1 text-[10px] text-ojo-cream";

/**
 * El calendario del mes de Cuándo vendo (D49): una tabla de semanas (lunes
 * primero) con un botón por día, pintado con el dorado según sus ingresos;
 * al tocarlo abre el detalle del día (`DayDetailModal`, el del Diario). Los
 * textos llegan ya traducidos desde la página.
 */
export default function SalesCalendar({
  weeks,
  weekdays,
  caption,
}: {
  weeks: (CalendarCell | null)[][];
  /** Los nombres de los días, lunes primero. */
  weekdays: string[];
  /** El nombre de la tabla (el título del calendario). */
  caption: string;
}) {
  const [open, setOpen] = useState<string | null>(null);
  return (
    <>
      <TableScroll label={caption}>
        <table
          className="w-full min-w-[22rem] table-fixed border-separate border-spacing-1 text-xs"
          data-testid="calendar-grid"
        >
          <caption className="sr-only">{caption}</caption>
          <thead>
            <tr>
              {weekdays.map((w) => (
                <th
                  key={w}
                  scope="col"
                  className="pb-1 text-center font-normal capitalize text-ojo-muted"
                >
                  <span aria-hidden>{w.slice(0, SHORT_WEEKDAY)}</span>
                  <span className="sr-only">{w}</span>
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {weeks.map((week, w) => (
              <tr key={week.find((d) => d !== null)?.date ?? w}>
                {week.map((d, i) =>
                  d ? (
                    <td key={d.date} className="p-0" data-day={d.date}>
                      <button
                        type="button"
                        onClick={() => setOpen(d.date)}
                        aria-label={d.label}
                        className="flex h-16 w-full flex-col items-start justify-between rounded-lg border border-ojo-line/40 p-1.5 text-left text-ojo-cream hover:border-ojo-gold/60 focus:outline-none focus-visible:ring-2 focus-visible:ring-ojo-gold"
                        style={heatFill(heatAlpha(d.intensity))}
                      >
                        <span aria-hidden className={CHIP}>
                          {d.day}
                        </span>
                        {d.text && (
                          <span aria-hidden className={`${CHIP} max-w-full truncate`}>
                            {d.text}
                          </span>
                        )}
                      </button>
                    </td>
                  ) : (
                    <td key={`${w}-${i}`} className="p-0" />
                  )
                )}
              </tr>
            ))}
          </tbody>
        </table>
      </TableScroll>
      {open && <DayDetailModal dateKey={open} onClose={() => setOpen(null)} />}
    </>
  );
}
