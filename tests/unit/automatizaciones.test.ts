import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import {
  clockLabel,
  CRON_PATTERNS,
  cronToQuito,
  defaultSchedule,
  everyMinutes,
  nextRun,
  parseClock,
  QUITO_OFFSET_HOURS,
  quitoToCron,
  relativeDay,
  type EditableKind,
  type ScheduleKind,
} from "@/lib/automations-pure";
import {
  canPause,
  canReschedule,
  canResume,
  githubPaused,
  groupByCategory,
  parseAutomations,
  runOutcome,
  type Automation,
} from "@/lib/automation-list-pure";
import {
  authFailure,
  cleanTotp,
  FACTOR_MIN_AGE_HOURS,
  reasonOk,
  REASON_MAX,
  totpOk,
} from "@/lib/strong-auth-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * Configuración → Automatizaciones (fila 2.5): la conversión cron (UTC) ↔
 * hora de Quito, la próxima corrida y lo que el dueño puede hacer con cada
 * tarea; y que el catálogo de la base, los cron.schedule de las migraciones
 * y los textos de messages digan lo mismo (así una tarea nueva no queda
 * fuera). El catálogo y las reglas de la base se leen de su ÚLTIMA
 * definición (revisión adversaria): una migración nueva que redefina
 * automation_catalog() con una tarea más, o cambie una regla, se compara con
 * lo que de verdad valida la base.
 */
const CATALOG_SQL = latestFunctionBody("automation_catalog");
const SCHEDULE_OK_SQL = latestFunctionBody("automation_schedule_ok");

/** Las filas de la última automation_catalog() tal cual están en la migración. */
const CATALOG = [
  ...CATALOG_SQL.matchAll(
    /\('([a-z-]+)', '([^']+)',\s*'([^']+)',\s*'(legal|negocio|marketing)', (true|false), '(daily|weekly|monthly|fixed)', (\d+)\)/g
  ),
].map((m) => ({
  jobname: m[1],
  title: m[2],
  description: m[3],
  category: m[4],
  pausable: m[5] === "true",
  kind: m[6] as ScheduleKind,
}));

/** El último horario de cada cron.schedule de las migraciones (lo que tiene producción). */
const SCHEDULED = (() => {
  const latest = new Map<string, string>();
  for (const f of migrationFiles) {
    for (const m of migrationText(f).matchAll(
      /cron\.schedule\('([a-z0-9-]+)',\s*'([^']+)'/g
    )) {
      latest.set(m[1], m[2]);
    }
  }
  return latest;
})();

/** Una constante entera de una función SQL (`c_x constant int := N;`). */
function sqlConstant(body: string, name: string): number | null {
  const m = new RegExp(`${name}\\s+constant int := (\\d+);`).exec(body);
  return m ? Number(m[1]) : null;
}

const jobsText = (messages: typeof es) =>
  (
    messages.admin.config as unknown as {
      automations: { jobs: Record<string, { title: string; description: string }> };
    }
  ).automations.jobs;

describe("catálogo de automatizaciones (2.5)", () => {
  it("cada cron.schedule de las migraciones está en el catálogo y al revés, sin repetidas", () => {
    const names = CATALOG.map((c) => c.jobname);
    expect(names.length).toBeGreaterThan(0);
    expect(new Set(names).size).toBe(names.length);
    expect([...names].sort()).toEqual([...SCHEDULED.keys()].sort());
  });

  it("las legales (y solo ellas) no se pausan; las fijas son sri-dispatch, payphone-reverse, unpaid-expiry, refund-expiry y translation-dispatch", () => {
    for (const c of CATALOG) expect(c.pausable, c.jobname).toBe(c.category !== "legal");
    // 4.2: unpaid-expiry corre cada 15 minutos; se pausa, pero no cambia de
    // hora. B7.1: translation-dispatch, igual, cada 5; B9.1: refund-expiry, cada 15;
    // F-140: payphone-reverse, cada 5, legal y sin pausa.
    expect(CATALOG.filter((c) => c.kind === "fixed").map((c) => c.jobname)).toEqual([
      "sri-dispatch",
      "payphone-reverse",
      "unpaid-expiry",
      "refund-expiry",
      "translation-dispatch",
    ]);
  });

  /** Cada cuántos minutos corren las tareas de horario fijo. */
  const FIXED_EVERY: Record<string, number> = {
    "sri-dispatch": 1,
    "payphone-reverse": 5,
    "unpaid-expiry": 15,
    "refund-expiry": 15,
    "translation-dispatch": 5,
  };

  it("cada horario de hoy tiene la forma de su tipo y vuelve igual desde Quito", () => {
    for (const c of CATALOG) {
      const cron = SCHEDULED.get(c.jobname) ?? "";
      if (c.kind === "fixed") {
        // 3.1: sri-dispatch es el respaldo del envío inmediato, cada minuto;
        // 4.2: unpaid-expiry, cada 15; B7.1: translation-dispatch, cada 5;
        // B9.1: refund-expiry, cada 15.
        expect(everyMinutes(cron), c.jobname).toBe(FIXED_EVERY[c.jobname]);
        continue;
      }
      const quito = cronToQuito(c.kind, cron);
      expect(quito, `${c.jobname} «${cron}»`).not.toBeNull();
      expect(quitoToCron(quito!)).toEqual({ ok: true, cron });
    }
  });

  it("messages trae título y descripción de cada tarea; el español es el de la base", () => {
    const esJobs = jobsText(es);
    const enJobs = jobsText(en);
    expect(Object.keys(esJobs).sort()).toEqual(CATALOG.map((c) => c.jobname).sort());
    expect(Object.keys(enJobs).sort()).toEqual(Object.keys(esJobs).sort());
    for (const c of CATALOG) {
      expect(esJobs[c.jobname], c.jobname).toEqual({
        title: c.title,
        description: c.description,
      });
      expect(enJobs[c.jobname].title, c.jobname).toBeTruthy();
      expect(enJobs[c.jobname].description, c.jobname).toBeTruthy();
    }
  });

  it("las expresiones del panel son las mismas que valida la base", () => {
    for (const kind of ["daily", "weekly", "monthly"] as const) {
      const sql = new RegExp(`c_${kind}\\s+constant text := '([^']+)';`).exec(
        SCHEDULE_OK_SQL
      );
      expect(sql?.[1], kind).toBe(CRON_PATTERNS[kind].source);
    }
  });

  it("la diferencia con Quito y la regla del día 1 son las de la base", () => {
    expect(sqlConstant(SCHEDULE_OK_SQL, "c_quito_offset_hours")).toBe(QUITO_OFFSET_HOURS);
    // La base: un mensual vale si su hora UTC es >= la diferencia o su día >= 2.
    expect(SCHEDULE_OK_SQL).toMatch(
      /split_part\(p_schedule, ' ', 2\)::int >= c_quito_offset_hours\s+or split_part\(p_schedule, ' ', 3\)::int >= 2/
    );
    // El panel: el día 1 antes de esa hora sería el último día del mes anterior en Quito.
    for (let hour = 0; hour < 24; hour++) {
      const day1 = cronToQuito("monthly", `0 ${hour} 1 * *`);
      expect(day1 === null, `día 1 a las ${hour}:00 UTC`).toBe(hour < QUITO_OFFSET_HOURS);
      expect(
        cronToQuito("monthly", `0 ${hour} 2 * *`),
        `día 2 a las ${hour}:00 UTC`
      ).not.toBeNull();
    }
  });

  it("las 24 horas que espera una app nueva son las de recent_strong_auth", () => {
    expect(
      sqlConstant(latestFunctionBody("recent_strong_auth"), "c_factor_min_age_hours")
    ).toBe(FACTOR_MIN_AGE_HOURS);
  });

  it("F-336 (D78): el aviso de jobs_dispatch sin despertador va en la tarea de pg_cron que la llama, para cada función que despierta", () => {
    const body = latestFunctionBody("jobs_dispatch");
    const allowed = [
      ...(/p_function not in \(([^)]*)\)/.exec(body)?.[1] ?? "").matchAll(/'([a-z-]+)'/g),
    ].map((m) => m[1]);
    const mapped = Object.fromEntries(
      [...body.matchAll(/when '([a-z-]+)' then '([a-z0-9-]+)'/g)].map((m) => [m[1], m[2]])
    );
    // Lo que de verdad corre pg_cron: la última versión de cada cron.schedule,
    // directo (jobs_dispatch('x')) o por otra función que la llama.
    const commands = new Map<string, string>();
    for (const f of migrationFiles) {
      for (const m of migrationText(f).matchAll(
        /cron\.schedule\('([a-z0-9-]+)',\s*'[^']+',\s*\$c\$select public\.([a-z_]+)\(([^)]*)\)\$c\$/g
      )) {
        commands.set(m[1], `${m[2]}(${m[3]})`);
      }
    }
    const expected: Record<string, string> = {};
    for (const [job, command] of commands) {
      const direct = /^jobs_dispatch\('([a-z-]+)'\)$/.exec(command)?.[1];
      const fn = command.replace(/\(.*$/, "");
      const inner =
        direct ??
        (fn === "jobs_dispatch"
          ? undefined
          : /jobs_dispatch\('([a-z-]+)'\)/.exec(latestFunctionBody(fn))?.[1]);
      if (inner) expected[inner] = job;
    }
    expect(Object.keys(mapped).sort()).toEqual([...allowed].sort());
    expect(mapped).toEqual(expected);
    const jobs = new Set(CATALOG.map((c) => c.jobname));
    for (const job of Object.values(mapped)) expect(jobs.has(job), job).toBe(true);
  });
});

describe("cron (UTC) ↔ hora de Quito", () => {
  it("los horarios de producción se leen en hora de Quito", () => {
    expect(cronToQuito("daily", "15 9 * * *")).toEqual({
      kind: "daily",
      hour: 4,
      minute: 15,
    });
    expect(cronToQuito("daily", "0 13 * * *")).toEqual({
      kind: "daily",
      hour: 8,
      minute: 0,
    });
    expect(cronToQuito("weekly", "0 11 * * 1")).toEqual({
      kind: "weekly",
      hour: 6,
      minute: 0,
      weekday: 1,
    });
    expect(cronToQuito("monthly", "20 8 1 * *")).toEqual({
      kind: "monthly",
      hour: 3,
      minute: 20,
      day: 1,
    });
  });

  it("antes de las 05:00 UTC todavía es el día anterior en Quito", () => {
    expect(cronToQuito("daily", "30 2 * * *")).toEqual({
      kind: "daily",
      hour: 21,
      minute: 30,
    });
    expect(cronToQuito("weekly", "30 3 * * 2")?.weekday).toBe(1);
    expect(cronToQuito("weekly", "0 2 * * 0")?.weekday).toBe(6);
    expect(cronToQuito("monthly", "0 2 2 * *")).toEqual({
      kind: "monthly",
      hour: 21,
      minute: 0,
      day: 1,
    });
    // El día 1 a las 02:00 UTC sería el último día del mes anterior: la base no lo acepta.
    expect(cronToQuito("monthly", "0 2 1 * *")).toBeNull();
  });

  it("lo que no tiene la forma de su tipo no se convierte", () => {
    expect(cronToQuito("daily", "15 09 * * *")).toBeNull();
    expect(cronToQuito("daily", "0 9 * * 1")).toBeNull();
    expect(cronToQuito("weekly", "0 11 * * 1-5")).toBeNull();
    expect(cronToQuito("monthly", "0 8 29 * *")).toBeNull();
    expect(cronToQuito("fixed", "*/5 * * * *")).toBeNull();
    expect(cronToQuito("daily", null)).toBeNull();
  });

  it("de Quito a UTC, con el cambio de día a partir de las 19:00", () => {
    expect(quitoToCron({ kind: "daily", hour: 4, minute: 15 })).toEqual({
      ok: true,
      cron: "15 9 * * *",
    });
    expect(quitoToCron({ kind: "daily", hour: 21, minute: 30 })).toEqual({
      ok: true,
      cron: "30 2 * * *",
    });
    expect(quitoToCron({ kind: "weekly", hour: 22, minute: 0, weekday: 6 })).toEqual({
      ok: true,
      cron: "0 3 * * 0",
    });
    expect(quitoToCron({ kind: "monthly", hour: 18, minute: 59, day: 28 })).toEqual({
      ok: true,
      cron: "59 23 28 * *",
    });
    expect(quitoToCron({ kind: "monthly", hour: 19, minute: 0, day: 27 })).toEqual({
      ok: true,
      cron: "0 0 28 * *",
    });
  });

  it("el 28 de Quito después de las 19:00 ya es el 29 en UTC: no se acepta", () => {
    expect(quitoToCron({ kind: "monthly", hour: 19, minute: 0, day: 28 })).toEqual({
      ok: false,
      reason: "day_overflow",
    });
  });

  it("fuera de rango no se arma", () => {
    for (const bad of [
      { kind: "daily", hour: 24, minute: 0 },
      { kind: "daily", hour: 3, minute: 60 },
      { kind: "daily", hour: 3.5, minute: 0 },
      { kind: "weekly", hour: 3, minute: 0, weekday: 7 },
      { kind: "weekly", hour: 3, minute: 0 },
      { kind: "monthly", hour: 3, minute: 0, day: 0 },
      { kind: "monthly", hour: 3, minute: 0, day: 29 },
    ] as const) {
      expect(quitoToCron(bad), JSON.stringify(bad)).toEqual({
        ok: false,
        reason: "out_of_range",
      });
    }
  });

  it("toda hora de Quito va y vuelve igual (cada media hora, cada día de la semana y del mes)", () => {
    const kinds: EditableKind[] = ["daily", "weekly", "monthly"];
    for (const kind of kinds) {
      for (let hour = 0; hour < 24; hour++) {
        for (const minute of [0, 30, 59]) {
          const extra =
            kind === "weekly" ? [0, 1, 6] : kind === "monthly" ? [1, 15, 27] : [0];
          for (const n of extra) {
            const s =
              kind === "weekly"
                ? { kind, hour, minute, weekday: n }
                : kind === "monthly"
                  ? { kind, hour, minute, day: n }
                  : { kind, hour, minute };
            const cron = quitoToCron(s);
            expect(cron.ok, JSON.stringify(s)).toBe(true);
            if (cron.ok) {
              expect(CRON_PATTERNS[kind].test(cron.cron)).toBe(true);
              expect(cronToQuito(kind, cron.cron)).toEqual(s);
            }
          }
        }
      }
    }
  });

  it("el editor arranca en la madrugada si el horario no se puede leer", () => {
    expect(defaultSchedule("daily")).toEqual({ kind: "daily", hour: 3, minute: 0 });
    expect(defaultSchedule("weekly").weekday).toBe(1);
    expect(defaultSchedule("monthly").day).toBe(1);
  });

  it("la hora de un <input type=time>", () => {
    expect(parseClock("04:15")).toEqual({ hour: 4, minute: 15 });
    expect(parseClock("4:15")).toBeNull();
    expect(parseClock("24:00")).toBeNull();
    expect(clockLabel({ hour: 4, minute: 5 })).toBe("04:05");
  });
});

describe("próxima corrida", () => {
  const at = (iso: string) => new Date(iso);

  it("diaria: hoy si todavía no pasó, si no mañana", () => {
    expect(
      nextRun("daily", "15 9 * * *", at("2026-10-15T08:00:00Z"))?.toISOString()
    ).toBe("2026-10-15T09:15:00.000Z");
    expect(
      nextRun("daily", "15 9 * * *", at("2026-10-15T09:15:00Z"))?.toISOString()
    ).toBe("2026-10-16T09:15:00.000Z");
  });

  it("semanal: el próximo lunes (o el de la otra semana si ya pasó)", () => {
    // 2026-10-15 es jueves; 2026-10-19, lunes.
    expect(
      nextRun("weekly", "0 11 * * 1", at("2026-10-15T12:00:00Z"))?.toISOString()
    ).toBe("2026-10-19T11:00:00.000Z");
    expect(
      nextRun("weekly", "0 11 * * 1", at("2026-10-19T11:00:00Z"))?.toISOString()
    ).toBe("2026-10-26T11:00:00.000Z");
  });

  it("mensual: este mes o el siguiente, también al cambiar de año", () => {
    expect(
      nextRun("monthly", "0 8 1 * *", at("2026-10-15T12:00:00Z"))?.toISOString()
    ).toBe("2026-11-01T08:00:00.000Z");
    expect(
      nextRun("monthly", "0 8 1 * *", at("2026-12-20T00:00:00Z"))?.toISOString()
    ).toBe("2027-01-01T08:00:00.000Z");
    expect(
      nextRun("monthly", "0 8 28 * *", at("2026-02-01T00:00:00Z"))?.toISOString()
    ).toBe("2026-02-28T08:00:00.000Z");
  });

  it("cada 5 minutos: el próximo múltiplo de 5", () => {
    expect(
      nextRun("fixed", "*/5 * * * *", at("2026-10-15T08:02:30Z"))?.toISOString()
    ).toBe("2026-10-15T08:05:00.000Z");
    expect(
      nextRun("fixed", "*/5 * * * *", at("2026-10-15T08:55:00Z"))?.toISOString()
    ).toBe("2026-10-15T09:00:00.000Z");
    expect(nextRun("fixed", "0 9 * * *", at("2026-10-15T08:00:00Z"))).toBeNull();
    expect(nextRun("daily", "raro", at("2026-10-15T08:00:00Z"))).toBeNull();
  });

  it("cada minuto (sri-dispatch desde 3.1): el minuto siguiente", () => {
    expect(everyMinutes("*/1 * * * *")).toBe(1);
    expect(
      nextRun("fixed", "*/1 * * * *", at("2026-10-15T08:02:30Z"))?.toISOString()
    ).toBe("2026-10-15T08:03:00.000Z");
    expect(
      nextRun("fixed", "*/1 * * * *", at("2026-10-15T08:59:00Z"))?.toISOString()
    ).toBe("2026-10-15T09:00:00.000Z");
  });

  it("hoy, mañana o más adelante en el calendario de Quito", () => {
    // 23:30 de Quito del 15 (04:30 UTC del 16).
    const now = at("2026-10-16T04:30:00Z");
    expect(relativeDay(at("2026-10-16T04:45:00Z"), now)).toBe("today");
    expect(relativeDay(at("2026-10-16T05:15:00Z"), now)).toBe("tomorrow");
    expect(relativeDay(at("2026-10-17T09:00:00Z"), now)).toBe("later");
  });
});

describe("filas de list_automations", () => {
  const row = (over: Partial<Record<string, unknown>> = {}) => ({
    jobname: "zone-stats-daily",
    title: "Ventas por sector",
    description: "Recalcula",
    category: "marketing",
    pausable: true,
    schedule_kind: "daily",
    exists: true,
    schedule: "0 9 * * *",
    active: true,
    last_run: {
      status: "succeeded",
      start_time: "2026-10-15T09:00:00Z",
      end_time: null,
      message: "1 row",
    },
    ...over,
  });

  it("descarta lo que no tiene forma y conserva lo bueno", () => {
    const parsed = parseAutomations([
      row(),
      row({ jobname: 5 }),
      row({ category: "rara" }),
      row({ schedule_kind: "hourly" }),
      null,
      row({ jobname: "x", last_run: { status: 3 } }),
    ]);
    expect(parsed.map((a) => a.jobname)).toEqual(["zone-stats-daily", "x"]);
    expect(parsed[0].lastRun?.message).toBe("1 row");
    expect(parsed[1].lastRun).toBeNull();
    expect(parseAutomations({ ok: true })).toEqual([]);
  });

  it("agrupa en el orden de la pantalla y sin grupos vacíos", () => {
    const rows = parseAutomations([
      row({ jobname: "a", category: "marketing" }),
      row({ jobname: "b", category: "legal", pausable: false }),
      row({ jobname: "c", category: "other", pausable: false, schedule_kind: "fixed" }),
    ]);
    expect(groupByCategory(rows).map((g) => g.category)).toEqual([
      "legal",
      "marketing",
      "other",
    ]);
  });

  it("qué botones tiene cada tarea", () => {
    const [business, legal, paused, fixed, other, missing] = parseAutomations([
      row(),
      row({ category: "legal", pausable: false, schedule_kind: "monthly" }),
      row({ category: "legal", pausable: false, active: false }),
      row({ category: "legal", pausable: false, schedule_kind: "fixed" }),
      row({ category: "other", pausable: false, schedule_kind: "fixed" }),
      row({ exists: false }),
    ]) as Automation[];
    expect([canPause(business), canResume(business), canReschedule(business)]).toEqual([
      true,
      false,
      true,
    ]);
    expect([canPause(legal), canReschedule(legal)]).toEqual([false, true]);
    expect(canResume(paused)).toBe(true);
    expect([canPause(fixed), canReschedule(fixed)]).toEqual([false, false]);
    expect([canPause(other), canResume(other), canReschedule(other)]).toEqual([
      false,
      false,
      false,
    ]);
    expect([canPause(missing), canReschedule(missing)]).toEqual([false, false]);
  });

  it("cómo le fue la última vez", () => {
    expect(runOutcome(null)).toBe("none");
    expect(
      runOutcome({ status: "succeeded", startTime: null, endTime: null, message: null })
    ).toBe("ok");
    expect(
      runOutcome({ status: "failed", startTime: null, endTime: null, message: null })
    ).toBe("failed");
    expect(
      runOutcome({ status: "running", startTime: null, endTime: null, message: null })
    ).toBe("running");
  });

  it("GitHub vuelve a tener minutos el 1 de noviembre (hora de Quito)", () => {
    expect(githubPaused(new Date("2026-10-31T23:59:00-05:00"))).toBe(true);
    expect(githubPaused(new Date("2026-11-01T00:00:00-05:00"))).toBe(false);
  });
});

describe("reautenticación fuerte: lo que revisa el cuadro antes de mandar", () => {
  it("el motivo va de 3 a 300 caracteres sin los espacios de los lados", () => {
    expect(reasonOk("  no ")).toBe(false);
    expect(reasonOk("sí, ")).toBe(true);
    expect(reasonOk("x".repeat(REASON_MAX))).toBe(true);
    expect(reasonOk("x".repeat(REASON_MAX + 1))).toBe(false);
  });

  it("el código son 6 dígitos", () => {
    expect(totpOk("123456")).toBe(true);
    expect(totpOk("12345")).toBe(false);
    expect(totpOk("12345a")).toBe(false);
    expect(cleanTotp("12 34-56 78")).toBe("123456");
  });

  it("los errores de Supabase Auth se leen como red, demasiados intentos o credencial", () => {
    expect(authFailure(null, "password")).toBeNull();
    expect(authFailure({ name: "AuthRetryableFetchError", status: 0 }, "password")).toBe(
      "network"
    );
    expect(authFailure({ status: 429 }, "code")).toBe("rate_limited");
    expect(authFailure({ status: 400 }, "password")).toBe("wrong_password");
    expect(authFailure({ status: 422 }, "code")).toBe("wrong_code");
    // Un 5xx que llegara como error de la API (REAUTH-04) es del servidor, no de quien escribe.
    expect(authFailure({ name: "AuthApiError", status: 500 }, "password")).toBe(
      "network"
    );
    expect(authFailure({ name: "AuthApiError", status: 503 }, "code")).toBe("network");
  });
});
