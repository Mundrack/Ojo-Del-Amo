import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { retentionJobText } from "@/lib/retention-pure";
// El mismo recorrido de claves que usa i18n:check.
import { flatten } from "../../scripts/mensajes-pure.mjs";

/**
 * F-346 y F-347: lo que ve el dueño no lleva códigos internos (fases como
 * H08 o «Fase 4», decisiones como DR20, filas del plan como «9.2»),
 * instrucciones de programador (lib/legal.ts, docs/08, el SQL Editor, «la
 * migración SQL») ni plazos y horarios escritos a mano que la configuración
 * cambia (el día y la hora de la conservación, los 24 meses de clientes
 * frecuentes). Recorre los 7 idiomas: es y en a mano, y los otros cinco
 * llevan el inglés o su traducción.
 */
const LOCALES = ["es", "en", "de", "fr", "it", "pt", "zh"] as const;
const FORBIDDEN =
  /\b(H\d{2}[a-z]?|DR\d{2}|F-\d{2,3})\b|\(9\.2\)|fila 9\.2|item 9\.2|lib\/|docs\/\d{2}|SQL Editor|Editor SQL|migraci[oó]n SQL|SQL migration|\bFase \d\b|\bPhase \d\b|fase de la hoja de ruta|roadmap phase/u;
type Tree = { [key: string]: Tree | string };
const read = (l: string) =>
  JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as Tree;
const flat = Object.fromEntries(
  LOCALES.map((l) => [l, flatten(read(l)) as Map<string, unknown>])
);

describe("los textos sin códigos internos ni plazos escritos a mano (F-346, F-347)", () => {
  it.each(LOCALES.map((l) => [l]))("%s: ningún texto lleva un código interno", (l) => {
    const found = [...flat[l]]
      .filter(([, v]) => typeof v === "string" && FORBIDDEN.test(v))
      .map(([k]) => k);
    expect(found).toEqual([]);
  });

  it("la tarea mensual se lee de pg_cron (UTC) y se dice en hora de Ecuador", () => {
    expect(retentionJobText("0 8 1 * *")).toEqual({
      key: "job_active",
      values: { day: 1, time: "03:00" },
    });
    expect(retentionJobText("0 9 15 * *")).toEqual({
      key: "job_active",
      values: { day: 15, time: "04:00" },
    });
    // 02:30 UTC del día 3 es el día 2 a las 21:30 en Quito.
    expect(retentionJobText("30 2 3 * *")).toEqual({
      key: "job_active",
      values: { day: 2, time: "21:30" },
    });
    expect(retentionJobText("*/5 * * * *")).toEqual({
      key: "job_active_raw",
      values: { cron: "*/5 * * * *" },
    });
    expect(retentionJobText(null)).toEqual({
      key: "job_active_raw",
      values: { cron: "" },
    });
  });

  it("el texto de la tarea y la ayuda de los plazos no traen el día ni la hora fijos", () => {
    for (const l of ["es", "en"] as const) {
      const active = String(flat[l].get("admin.config.data.status.job_active"));
      const hint = String(flat[l].get("admin.config.data.hint"));
      expect(active).toContain("{day}");
      expect(active).toContain("{time}");
      for (const text of [active, hint]) {
        expect(text).not.toMatch(/\b\d{1,2}:\d{2}\b/);
        expect(text).not.toMatch(/día 1\b|\b1st\b/);
      }
      expect(String(flat[l].get("admin.config.data.status.job_active_raw"))).toContain(
        "{cron}"
      );
    }
  });

  it("sin palabras de programador: bucket, Storage, npm run (revisión visual del 3-nov)", () => {
    // Datos personales decía «Borrar de Storage» y «del bucket», Configuración
    // → Idiomas «npm run i18n:add» y Módulos «en el checkout».
    const TECHNICAL = /\b[Bb]ucket\b|\b(de|from) Storage\b|npm run/u;
    for (const l of LOCALES) {
      const found = [...flat[l]]
        .filter(([, v]) => typeof v === "string" && TECHNICAL.test(v))
        .map(([k]) => k);
      expect(found, l).toEqual([]);
    }
    const checkout = [...flat.es]
      .filter(([, v]) => typeof v === "string" && /\bcheckout\b/iu.test(v))
      .map(([k]) => k);
    expect(checkout).toEqual([]);
  });

  it("Configuración → Módulos no muestra la fase de la hoja de ruta (revisión visual del 3-nov)", () => {
    for (const l of LOCALES)
      expect(flat[l].has("admin.config.modules.phase"), l).toBe(false);
    const panel = readFileSync("components/admin/config/ModuleSwitches.tsx", "utf8");
    expect(panel).not.toContain("MODULE_PHASES");
  });

  it("la tarea de clientes frecuentes no escribe su plazo (lo fija loyalty_window_months)", () => {
    for (const l of LOCALES) {
      const text = String(
        flat[l].get("admin.config.automations.jobs.loyalty-unlink-daily.description")
      );
      expect(text, l).not.toMatch(/24/);
    }
  });
});
