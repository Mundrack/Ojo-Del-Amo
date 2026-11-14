import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { DEMO_CLIENT_REF_PREFIX } from "../../lib/demo/rng";
import { DEMO_RECIPES, INGREDIENT_PRICES } from "../../lib/demo/recipes";
import { isValidCedula } from "../../lib/validation";
import {
  blockingReason,
  DEFAULT_DAYS,
  daysBefore,
  OPERATION_REF_PREFIX,
  parseArgs,
  parseDay,
  recipesPayload,
  runSql,
  seedParams,
  sqlText,
  stateSql,
  summaryLines,
  taggedJson,
  TEST_IDS,
} from "../../scripts/sembrar-operacion-pure.mjs";

// B5 del plan de cierre: el sembrador de operación (scripts/sembrar-operacion.mjs).
const TODAY = "2026-10-23";
const SQL = readFileSync("scripts/sql/sembrar-operacion.sql", "utf8");

const ok = (argv: string[]) => {
  const r = parseArgs(argv, TODAY);
  if (!r.ok) throw new Error(r.error);
  return r.options;
};
const error = (argv: string[]) => {
  const r = parseArgs(argv, TODAY);
  return r.ok ? null : r.error;
};

describe("los argumentos", () => {
  it("por omisión siembra los últimos 91 días hasta hoy (lo de hoy no), con libros y activos", () => {
    const o = ok([]);
    expect(o).toMatchObject({
      mode: "sembrar",
      desde: "2026-07-24",
      hasta: TODAY,
      escala: 1,
      libros: true,
      activos: true,
    });
    expect(o.semilla).toBe("operacion-2026-07-24");
    expect(daysBefore(TODAY, DEFAULT_DAYS)).toBe("2026-07-24");
  });

  it("acepta el rango, la semilla, la escala, el modo y --local (la forma del plan)", () => {
    const o = ok([
      "--local",
      "--desde=2026-08-01",
      "--hasta=2026-09-30",
      "--semilla=x",
      "--escala=0.5",
      "--plan",
    ]);
    expect(o).toMatchObject({
      mode: "plan",
      desde: "2026-08-01",
      hasta: "2026-09-30",
      semilla: "x",
      escala: 0.5,
    });
    expect(ok(["--sin-libros", "--sin-activos", "--limpiar-libros"])).toMatchObject({
      libros: false,
      activos: false,
      limpiarLibros: true,
    });
    expect(ok(["--rehacer"]).mode).toBe("rehacer");
    expect(ok(["--borrar"]).mode).toBe("borrar");
  });

  it("rechaza fechas que no existen, rangos al revés, el futuro, sin días pasados o de más de 400 días", () => {
    expect(parseDay("2026-02-30")).toBeNull();
    expect(error(["--desde=2026-02-30"])).toMatch(/AAAA-MM-DD/);
    expect(error(["--desde=2026-10-01", "--hasta=2026-09-01"])).toMatch(/antes/);
    expect(error(["--hasta=2026-10-24"])).toMatch(/hoy/);
    expect(error([`--desde=${TODAY}`])).toMatch(/al menos un día/);
    expect(error(["--desde=2025-01-01"])).toMatch(/400/);
  });

  it("rechaza dos modos, una escala fuera de rango y lo que no conoce", () => {
    expect(error(["--plan", "--borrar"])).toMatch(/solo una/);
    expect(error(["--escala=0"])).toMatch(/escala/);
    expect(error(["--escala=abc"])).toMatch(/escala/);
    expect(error(["--produccion"])).toMatch(/No conozco/);
  });
});

describe("el SQL que se manda", () => {
  const params = seedParams(
    ok(["--semilla=o'brien"]),
    "actor-id",
    { Plato: [["Insumo", 1]] },
    { Insumo: 2 }
  );

  it("siembra y confirma; el plan siembra y deshace; borrar no siembra; rehacer borra y siembra", () => {
    const sembrar = runSql(ok([]), params);
    expect(sembrar).toMatch(/^begin;\n.*pg_temp\.sembrar\(.*\ncommit;$/s);
    expect(runSql(ok(["--plan"]), params)).toMatch(/rollback;$/);
    const borrar = runSql(ok(["--borrar"]), params);
    expect(borrar).toContain("pg_temp.sem_borrar()");
    expect(borrar).not.toContain("pg_temp.sembrar(");
    const rehacer = runSql(ok(["--rehacer", "--limpiar-libros"]), params);
    expect(rehacer.indexOf("sem_limpiar_libros")).toBeLessThan(
      rehacer.indexOf("sem_borrar")
    );
    expect(rehacer.indexOf("sem_borrar")).toBeLessThan(
      rehacer.indexOf("pg_temp.sembrar(")
    );
  });

  it("los parámetros van como un literal de SQL bien escapado, con el lote", () => {
    expect(sqlText("o'brien")).toBe("'o''brien'");
    const literal =
      runSql(ok([]), params).match(/pg_temp\.sembrar\('(.*)'::jsonb\)/s)?.[1] ?? "";
    expect(JSON.parse(literal.replace(/''/g, "'"))).toMatchObject({
      semilla: "o'brien",
      actor: "actor-id",
      lote: true,
    });
    expect(stateSql("2026-07-24")).toBe(
      "select 'ESTADO:' || pg_temp.sem_estado('2026-07-24'::date)::text;"
    );
  });

  it("lee cada resultado por su prefijo en la salida de psql", () => {
    const out = 'ruido\nESTADO:{"bloqueos":[]}\nRESUMEN:{"a":1}\n';
    expect(taggedJson(out, "ESTADO")).toEqual({ bloqueos: [] });
    expect(taggedJson(out, "RESUMEN")).toEqual({ a: 1 });
    expect(taggedJson(out, "BORRADO")).toBeNull();
  });
});

describe("lo que impide sembrar", () => {
  const state = (bloqueos: string[], limpiable = true) => ({ bloqueos, limpiable });

  it("con un lote, pide rehacer o borrar; sin lote no hay nada que borrar", () => {
    expect(blockingReason(state(["lote"]), ok([]))).toMatch(/--rehacer/);
    expect(blockingReason(state(["lote"]), ok(["--rehacer"]))).toBeNull();
    expect(blockingReason(state([]), ok(["--borrar"]))).toMatch(/nada sembrado/);
    expect(blockingReason(state(["lote"]), ok(["--borrar"]))).toBeNull();
  });

  it("nunca con el emisor en producción", () => {
    expect(blockingReason(state(["produccion"]), ok(["--limpiar-libros"]))).toMatch(
      /producción/
    );
  });

  it("con libros o activos usados, pide limpiarlos (si son de prueba) o sembrar sin ellos", () => {
    expect(blockingReason(state(["libros"]), ok([]))).toMatch(/--limpiar-libros/);
    expect(blockingReason(state(["libros"]), ok(["--sin-libros"]))).toBeNull();
    expect(blockingReason(state(["activos"]), ok(["--sin-activos"]))).toBeNull();
    expect(
      blockingReason(state(["libros", "activos"]), ok(["--limpiar-libros"]))
    ).toBeNull();
    expect(blockingReason(state(["libros"], false), ok(["--limpiar-libros"]))).toMatch(
      /no son de prueba/
    );
  });
});

describe("las marcas y los datos de prueba (F-20)", () => {
  // F-18 (28-oct): la semilla R37 y su is_demo_order salieron de la base; la marca vieja sigue aparte.
  it("la marca de lo sembrado no es la de la semilla R37 y es la del SQL", () => {
    expect(OPERATION_REF_PREFIX).not.toBe(DEMO_CLIENT_REF_PREFIX);
    expect(OPERATION_REF_PREFIX.slice(0, 19)).toBe(DEMO_CLIENT_REF_PREFIX.slice(0, 19));
    expect(SQL).toContain(`'${OPERATION_REF_PREFIX}'`);
    expect(SQL).not.toContain(DEMO_CLIENT_REF_PREFIX);
  });

  it("el sembrador no escribe ninguna cédula válida ni otro RUC que el de prueba", () => {
    const tenDigits = [...SQL.matchAll(/(?<!\d)\d{10}(?!\d)/g)].map((m) => m[0]);
    expect(tenDigits.length).toBeGreaterThan(0);
    expect(tenDigits.filter((n) => isValidCedula(n))).toEqual([]);
    const thirteen = new Set([...SQL.matchAll(/(?<!\d)\d{13}(?!\d)/g)].map((m) => m[0]));
    expect([...thirteen].filter((n) => !TEST_IDS.includes(n))).toEqual([]);
  });

  it("toda receta de R37 tiene el precio de sus insumos (los costos sembrados son creíbles)", () => {
    const payload = recipesPayload(DEMO_RECIPES);
    const ingredients = new Set(
      Object.values(payload).flatMap((rows) => rows.map(([name]) => name))
    );
    expect([...ingredients].filter((name) => !(name in INGREDIENT_PRICES))).toEqual([]);
  });
});

// D96 (docs/09): los datos de prueba siguen las reglas del negocio. Lo que la
// base hace con eso (sector, privacidad, teléfonos y el mapa con k) lo prueba
// scripts/sql/verificar-sembrador-mapa.sql.
describe("el SQL del sembrador (D96)", () => {
  it("no siembra sueldos: salen solo de la nómina de RRHH (F-285, F-212)", () => {
    expect(SQL).not.toContain("Sueldos del personal");
    expect(SQL).not.toContain("payroll_salaries");
  });

  it("el sector, la privacidad y el mapa salen de las funciones de la app, sin copiarlas", () => {
    expect(SQL).toContain("public.delivery_location_info(");
    expect(SQL).toContain("perform public.clear_old_delivery_coords();");
    expect(SQL).toContain("perform public.refresh_zone_daily_stats();");
    // La regla de la celda (ST_SnapToGrid de 0,005°) vive solo en delivery_location_info.
    expect(SQL.toLowerCase()).not.toContain("st_snaptogrid");
  });

  it("cada cliente de fantasía tiene su teléfono de prueba; ya no el mismo para todos", () => {
    expect(SQL).toContain("pg_temp.sem_phone(o.customer)");
    expect(SQL).toContain("pg_temp.sem_phone(r.holder)");
    expect(SQL).toContain("'0900002' || lpad(");
    expect(SQL).not.toContain("'0900000000'");
  });
});

describe("los dos rellenos de una sola vez (D96)", () => {
  const SECTORS = readFileSync("scripts/sql/rellenar-sectores-de-domicilios.sql", "utf8");
  const PHONES = readFileSync("scripts/sql/rellenar-telefonos-sembrados.sql", "utf8");
  const SEEDED = `client_ref::text like '${OPERATION_REF_PREFIX}%'`;

  it("dicen que ya se aplicaron y que no se corren otra vez ni contra producción", () => {
    for (const sql of [SECTORS, PHONES]) {
      expect(sql).toContain("NO se corre");
      expect(sql).toContain("nunca");
      expect(sql).toContain("contra producción");
    }
  });

  it("solo tocan lo sembrado: cada update va por la marca del sembrador", () => {
    // Los teléfonos: el update y la lista de nombres llevan la marca en su where.
    const phoneUpdate = PHONES.slice(PHONES.indexOf("update public.orders"));
    expect(phoneUpdate.slice(0, phoneUpdate.indexOf(";"))).toContain(SEEDED);
    expect(PHONES.split(SEEDED).length - 1).toBe(3);
    // Los sectores: el update toca solo lo de `rel`, que sale de domicilios sembrados sin sector.
    const rel = SECTORS.slice(SECTORS.indexOf("create temp table rel"));
    expect(rel.slice(0, rel.indexOf(";"))).toMatch(
      new RegExp(
        `where d\\.zone_id is null\\s+and o\\.${SEEDED.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}`
      )
    );
    const update = SECTORS.slice(SECTORS.indexOf("update public.order_delivery"));
    expect(update.slice(0, update.indexOf(";"))).toMatch(
      /where r\.order_id = d\.order_id and d\.zone_id is null/
    );
    for (const sql of [SECTORS, PHONES]) {
      expect(sql).not.toMatch(/\bdelete\s+from\b/i);
      expect(sql).not.toMatch(/\binsert\s+into\s+public\./i);
      expect(sql.match(/\bupdate\s+public\.\w+/gi)).toHaveLength(1);
    }
  });
});

describe("el resumen", () => {
  it("dice cuántos domicilios tienen sector y cuántos teléfonos hay, si el resumen lo trae (D96)", () => {
    const base = {
      rango: { desde: "2026-07-24", hasta: "2026-10-22", semilla: "s", dias_abiertos: 1 },
      tickets: { pedidos: 1, vendido: 1, diferencias_de_caja: 0 },
      sri: {
        facturas: 0,
        por_estado: {},
        notas_de_credito: 0,
        ventas_sin_comprobante: 0,
      },
      finanzas: { compras: 0, monto_de_compras: 0, gastos_fijos: 9, presupuestos: 0 },
    };
    expect(summaryLines(base).join("\n")).not.toContain("Mapa:");
    const withMap = summaryLines({
      ...base,
      tickets: { ...base.tickets, domicilios_con_sector: 12, telefonos_distintos: 5 },
    });
    expect(withMap).toContain(
      "  Mapa: 12 domicilios con sector · 5 teléfonos de prueba distintos"
    );
    expect(withMap.findIndex((l) => l.startsWith("  Mapa:"))).toBe(
      withMap.findIndex((l) => l.startsWith("SRI:")) - 1
    );
  });

  it("muestra cada módulo y cada mes", () => {
    const lines = summaryLines({
      rango: {
        desde: "2026-07-24",
        hasta: "2026-10-22",
        semilla: "s",
        dias_abiertos: 91,
      },
      tickets: {
        pedidos: 10,
        cobrados: 8,
        por_cobrar: 1,
        cancelados: 1,
        devueltos: 0,
        vendido: 200,
        turnos: 3,
        diferencias_de_caja: -1.5,
        turnos_a_revisar: 0,
        reservas: 1,
        reservas_canceladas: 0,
      },
      sri: {
        facturas: 8,
        por_estado: { autorizada: 8 },
        notas_de_credito: 0,
        ventas_sin_comprobante: 1,
      },
      finanzas: { compras: 4, monto_de_compras: 80, gastos_fijos: 10, presupuestos: 12 },
      libros: { asientos: 5, aprobados: 5, meses_cerrados: ["08/2026"] },
      activos: { bienes: 7, meses_cerrados: ["08/2026"], baja: "2026-10-05" },
      por_mes: [{ mes: "2026-08", pedidos: 10, vendido: 200 }],
    }).join("\n");
    for (const text of [
      "Tickets: 10 pedidos",
      "SRI: 8 facturas",
      "Contabilidad: 5/5",
      "baja del POS",
      "2026-08: 10 pedidos",
    ]) {
      expect(lines).toContain(text);
    }
  });
});

// D113 (revisión visual del 3-nov): la nota de lo sembrado sale en Gastos y en
// Activos; decía «se borra con npm run demo:operacion -- --borrar».
describe("la nota de lo sembrado (D113)", () => {
  const note = (fn: string) =>
    new RegExp(
      String.raw`function pg_temp\.${fn}\(\) returns text[^$]*\$\$\s*select '([^']+)'::text;`
    ).exec(SQL)?.[1];

  it("no da un comando: dice qué es", () => {
    expect(note("sem_note")).toBe("PRUEBA · dato de demostración");
    expect(note("sem_note")).not.toMatch(/npm|--/);
  });

  it("lo sembrado con la nota de antes se sigue reconociendo y borrando", () => {
    expect(note("sem_note_vieja")).toBe(
      "PRUEBA operación · se borra con npm run demo:operacion -- --borrar"
    );
    const borrar = SQL.slice(
      SQL.indexOf("create or replace function pg_temp.sem_borrar()"),
      SQL.indexOf("$$;", SQL.indexOf("create or replace function pg_temp.sem_borrar()"))
    );
    expect(borrar).not.toMatch(/notes (like|=) /);
    for (const table of ["fixed_assets", "purchases"])
      expect(borrar).toMatch(
        new RegExp(String.raw`public\.${table} where pg_temp\.sem_con_nota\(notes\)`)
      );
    for (const table of ["expenses", "finance_budgets"])
      expect(borrar).toContain(
        `delete from public.${table} where pg_temp.sem_es_nota(notes);`
      );
    // --estado cuenta los bienes sembrados con cualquiera de las dos.
    expect(SQL).toContain("from public.fixed_assets where pg_temp.sem_con_nota(notes)),");
    expect(SQL).toContain("and not pg_temp.sem_es_nota(notes)) as bienes_propios,");
  });
});
