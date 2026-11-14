import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  holidayDraftError,
  holidayOutcome,
  holidayPayload,
  parseHolidayHours,
  type HolidayHours,
} from "@/lib/holiday-hours-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * D125 (5-nov, la dueña): «en algunos feriados abrimos y en otros no». Cada
 * feriado tiene su decisión (business_hours_exceptions) y «Cerrar en los
 * feriados» queda como lo que pasa en los que no la tienen. La regla la
 * prueba verificar-horario-de-pedidos.sql §8 contra la base; aquí, la lectura
 * de la pantalla y que la base lee la decisión.
 */
const RAW_HOLIDAY = {
  day: "2026-12-25",
  weekday: 5,
  national: true,
  mode: "default",
  opens: null,
  closes: null,
  note: null,
  updated_at: null,
  closed: false,
  regular: { opens: "12:00", closes: "22:00", closed: false },
};

function holiday(patch: Partial<HolidayHours> = {}): HolidayHours {
  const [first] =
    parseHolidayHours({ ok: true, holidays: [RAW_HOLIDAY] })?.holidays ?? [];
  if (!first) throw new Error("el feriado de ejemplo no se leyó");
  return { ...first, ...patch };
}

describe("D125: lo que da holiday_hours_list, leído con cuidado", () => {
  it("un feriado por omisión, con el horario de ese día de la semana", () => {
    const list = parseHolidayHours({
      ok: true,
      default_closed: true,
      calendar_missing_from: "2027-01-01",
      holidays: [RAW_HOLIDAY],
    });
    expect(list).toEqual({
      defaultClosed: true,
      calendarMissingFrom: "2027-01-01",
      holidays: [
        {
          day: "2026-12-25",
          weekday: 5,
          national: true,
          mode: "default",
          opens: "",
          closes: "",
          note: "",
          closed: false,
          regular: { opens: "12:00", closes: "22:00", closed: false },
        },
      ],
    });
  });

  it("sin ok o sin lista es null (la página avisa; no es «sin feriados»)", () => {
    expect(parseHolidayHours({ ok: false, error: "forbidden" })).toBeNull();
    expect(parseHolidayHours({ ok: true })).toBeNull();
    expect(parseHolidayHours(null)).toBeNull();
  });

  it("un feriado sin forma se descarta y una hora mal escrita no se inventa", () => {
    const list = parseHolidayHours({
      ok: true,
      holidays: [
        { ...RAW_HOLIDAY, day: "25/12/2026" },
        { ...RAW_HOLIDAY, mode: "abierto" },
        { ...RAW_HOLIDAY, weekday: 9 },
        { ...RAW_HOLIDAY, mode: "open", opens: "9am", closes: "15:00" },
      ],
    });
    expect(list?.holidays).toHaveLength(1);
    expect(list?.holidays[0]).toMatchObject({ mode: "open", opens: "", closes: "15:00" });
  });
});

describe("D125: lo que se guarda y lo que pasa ese día", () => {
  it("abrimos pide las dos horas (el espejo de save_holiday_hours)", () => {
    expect(holidayDraftError({ mode: "open", opens: "", closes: "15:00" })).toBe("opens");
    expect(holidayDraftError({ mode: "open", opens: "10:00", closes: "3pm" })).toBe(
      "closes"
    );
    expect(
      holidayDraftError({ mode: "open", opens: "18:00", closes: "02:00" })
    ).toBeNull();
    expect(holidayDraftError({ mode: "closed", opens: "", closes: "" })).toBeNull();
  });

  it("las horas viajan solo si se abre", () => {
    expect(
      holidayPayload("2026-12-25", { mode: "open", opens: "10:00", closes: "15:00" })
    ).toEqual({ day: "2026-12-25", mode: "open", opens: "10:00", closes: "15:00" });
    expect(
      holidayPayload("2026-12-25", { mode: "closed", opens: "10:00", closes: "15:00" })
    ).toEqual({ day: "2026-12-25", mode: "closed" });
    expect(
      holidayPayload("2026-12-25", { mode: "default", opens: "", closes: "" })
    ).toEqual({ day: "2026-12-25", mode: "default" });
  });

  it("como los demás: cerrado con «Cerrar en los feriados», si no el horario del día", () => {
    const h = holiday();
    const draft = { mode: "default", opens: "", closes: "" } as const;
    expect(holidayOutcome(h, draft, true)).toEqual({ closed: true });
    expect(holidayOutcome(h, draft, false)).toEqual({
      closed: false,
      opens: "12:00",
      closes: "22:00",
    });
    const closedDay = holiday({ regular: { opens: null, closes: null, closed: true } });
    expect(holidayOutcome(closedDay, draft, false)).toEqual({ closed: true });
  });

  it("abrimos o cerramos mandan sobre el valor por omisión", () => {
    const h = holiday();
    expect(
      holidayOutcome(h, { mode: "open", opens: "10:00", closes: "15:00" }, true)
    ).toEqual({ closed: false, opens: "10:00", closes: "15:00" });
    expect(holidayOutcome(h, { mode: "closed", opens: "", closes: "" }, false)).toEqual({
      closed: true,
    });
  });
});

describe("D125: la base lee la decisión de cada feriado", () => {
  const state = latestFunctionBody("branch_hours_state");

  it("branch_hours_state v2 toma el horario de la fila del feriado y, sin ella, de closed_on_holidays", () => {
    expect(state).toMatch(/business_hours_exceptions/);
    expect(state).toMatch(/when e\.id is not null then e\.closed/);
    expect(state).toMatch(/when f\.holiday and v_holidays then true/);
    // La fila cuenta solo si el día es feriado en la sucursal (el calendario manda).
    expect(state).toMatch(/e\.day = d\.day and f\.holiday/);
  });

  it("las dos RPC son del administrador y validan antes de castear", () => {
    const list = latestFunctionBody("holiday_hours_list");
    const save = latestFunctionBody("save_holiday_hours");
    for (const body of [list, save]) {
      expect(body).toMatch(/security definer/);
      expect(body).toMatch(/set search_path = public/);
      expect(body).toMatch(/if not public\.is_admin\(\) then/);
    }
    expect(save.indexOf("!~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'")).toBeLessThan(
      save.indexOf("public.try_date(p->>'day')")
    );
    expect(save.indexOf("!~ c_hhmm")).toBeLessThan(save.indexOf("(p->>'opens')::time"));
    expect(save).toMatch(/log_audit\('config\.holiday_hours_saved'/);
  });

  it("la pantalla reutiliza las horas del horario de la semana", () => {
    const row = readFileSync("components/admin/config/HolidayHoursRow.tsx", "utf8");
    const week = readFileSync("components/admin/config/BusinessHoursFields.tsx", "utf8");
    expect(row).toMatch(/<HoursRangeInputs/);
    expect(week).toMatch(/<HoursRangeInputs/);
  });
});
