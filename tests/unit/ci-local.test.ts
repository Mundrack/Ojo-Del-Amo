import { readdirSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  BLOCKED_ENV_KEYS,
  canClearFactors,
  checkStatus,
  dbContainer,
  edgeRuntimeContainer,
  expandSqlIncludes,
  firstDifference,
  formatDuration,
  historyFileName,
  HISTORY_DIR,
  isLocalBuildMarker,
  isLocalUrl,
  isShellSafeArg,
  LOCAL_ADMIN_EMAIL,
  mfaGuardMessage,
  normalizeTypes,
  OWNER_LOCAL_ADMIN_EMAIL,
  parseArgs,
  parseJobActive,
  parsePlaywrightSummary,
  parseSchemaSummary,
  parseStatusEnv,
  planSteps,
  playwrightDetail,
  projectIdFromConfig,
  quitoTime,
  resumenMarkdown,
  sqlLiteral,
  sqlSuiteFiles,
  stepEnv,
  STEP_IDS,
  STEPS,
  summaryLines,
  SUPABASE_CLI_PINNED,
  TEST_ACCOUNT_DELETE_SQL,
  TEST_ACCOUNT_INSERT_SQL,
  TEST_BANK_ACCOUNT,
  testClientEmail,
  UNPAID_EXPIRY_JOB,
  UNPAID_EXPIRY_PAUSE_SQL,
  UNPAID_EXPIRY_STATE_SQL,
  unpaidExpiryLine,
  unpaidExpiryRestoreSql,
  usage,
  verdict,
} from "../../scripts/ci-local-pure.mjs";

/**
 * Fila 1.9 del plan de la fase 2 (docs/08, «Calidad y CI»): la revisión
 * pesada corre a pedido en GitHub y, en la laptop, con `npm run ci:local`.
 * Aquí se prueba lo que no necesita Docker: las opciones y el plan de pasos,
 * la guardia de «solo el Supabase de esta máquina», que la CI y ci-local
 * lean la misma lista de pruebas SQL y usen la misma CLI, y los filtros que
 * hacen barata la CI.
 */
const read = (path: string) => readFileSync(path, "utf8").replace(/\r\n/g, "\n");
const CI_YML = read(".github/workflows/ci.yml");
const SUITE = JSON.parse(read("scripts/sql/suite.json")) as {
  archivos: string[];
  aparte: Record<string, string>;
};
const DEFAULTS = {
  keepGoing: false,
  skipE2e: false,
  skipBuild: false,
  withWatcher: false,
  clearTestFactors: false,
  save: false,
  only: null,
  help: false,
};
const LOCAL_API = "http://127.0.0.1:54321";
const LOCAL_DB = "postgresql://postgres@127.0.0.1:54322/postgres";

/** Las rutas de cada filtro `paths:` de ci.yml, sin los comentarios. */
function pathFilters(yml: string): string[][] {
  return [...yml.matchAll(/^ {4}paths:\n((?: {6}(?:- .*|#.*)\n)+)/gm)].map((m) =>
    m[1]
      .split("\n")
      .map((line) => line.trim())
      .filter((line) => line.startsWith("- "))
      .map((line) => line.slice(2).replace(/^"|"$/g, ""))
  );
}

describe("ci-local: opciones", () => {
  it("sin opciones corre todo y para en el primer fallo", () => {
    expect(parseArgs([])).toEqual({ ok: true, options: DEFAULTS });
  });

  it("entiende cada opción, y --solo con el paso aparte o con =", () => {
    expect(
      parseArgs(["--seguir", "--sin-e2e", "--sin-build", "--con-vigilante"])
    ).toEqual({
      ok: true,
      options: {
        ...DEFAULTS,
        keepGoing: true,
        skipE2e: true,
        skipBuild: true,
        withWatcher: true,
      },
    });
    expect(parseArgs(["--solo", "esquema"])).toMatchObject({
      ok: true,
      options: { only: "esquema" },
    });
    expect(parseArgs(["--solo=e2e", "--seguir"])).toMatchObject({
      ok: true,
      options: { only: "e2e", keepGoing: true },
    });
    expect(parseArgs(["--limpiar-factores-pruebas"])).toEqual({
      ok: true,
      options: { ...DEFAULTS, clearTestFactors: true },
    });
    expect(parseArgs(["--ayuda"])).toMatchObject({ ok: true, options: { help: true } });
    expect(parseArgs(["-h"])).toMatchObject({ ok: true, options: { help: true } });
  });

  it("rechaza lo que no conoce, con un mensaje que lo nombra", () => {
    expect(parseArgs(["--rapido"])).toEqual({
      ok: false,
      error: expect.stringContaining("--rapido"),
    });
    expect(parseArgs(["--solo", "todo"])).toEqual({
      ok: false,
      error: expect.stringContaining("todo"),
    });
    expect(parseArgs(["--solo"])).toMatchObject({ ok: false });
    expect(parseArgs(["--solo", "--seguir"])).toMatchObject({ ok: false });
    expect(parseArgs(["constructor"])).toMatchObject({ ok: false });
  });

  it("--solo no se combina con las opciones que quitan o suman pasos", () => {
    for (const flag of ["--sin-e2e", "--sin-build", "--con-vigilante"]) {
      expect(parseArgs(["--solo", "esquema", flag])).toMatchObject({ ok: false });
    }
  });

  it("la ayuda nombra cada paso y cada opción", () => {
    const text = usage();
    for (const id of STEP_IDS) expect(text).toContain(id);
    for (const flag of [
      "--seguir",
      "--sin-e2e",
      "--sin-build",
      "--con-vigilante",
      "--limpiar-factores-pruebas",
      "--guardar",
      "--solo",
    ]) {
      expect(text).toContain(flag);
    }
  });
});

describe("ci-local: plan de pasos", () => {
  it("todo, en el orden de la CI; el vigilante solo si se pide, y antes de la suite", () => {
    expect(planSteps(DEFAULTS)).toEqual([
      "funciones",
      "tipos",
      "usuarios",
      "limites",
      "privilegios",
      "conservacion",
      "sql",
      "candado",
      "esquema",
      "carga",
      "build",
      "e2e",
    ]);
    const withWatcher = planSteps({ ...DEFAULTS, withWatcher: true });
    expect(withWatcher.indexOf("vigilante")).toBeGreaterThan(withWatcher.indexOf("sql"));
    expect(withWatcher.indexOf("vigilante")).toBeLessThan(withWatcher.indexOf("esquema"));
  });

  it("--sin-e2e y --sin-build los dejan fuera", () => {
    expect(planSteps({ ...DEFAULTS, skipE2e: true })).not.toContain("e2e");
    expect(planSteps({ ...DEFAULTS, skipBuild: true })).not.toContain("build");
    expect(planSteps({ ...DEFAULTS, skipBuild: true })).toContain("e2e");
  });

  it("--solo suma lo que el paso necesita antes, en el orden de la CI", () => {
    expect(planSteps({ ...DEFAULTS, only: "esquema" })).toEqual([
      "funciones",
      "usuarios",
      "limites",
      "conservacion",
      "esquema",
    ]);
    expect(planSteps({ ...DEFAULTS, only: "e2e" })).toEqual([
      "funciones",
      "usuarios",
      "limites",
      "e2e",
    ]);
    expect(planSteps({ ...DEFAULTS, only: "tipos" })).toEqual(["tipos"]);
  });

  it("lo que un paso necesita existe y va antes que él", () => {
    for (const step of STEPS) {
      for (const need of step.needs) {
        expect(
          STEP_IDS.indexOf(need),
          `${step.id} necesita ${need}`
        ).toBeGreaterThanOrEqual(0);
        expect(STEP_IDS.indexOf(need)).toBeLessThan(STEP_IDS.indexOf(step.id));
      }
    }
  });
});

describe("ci-local: solo el Supabase de esta máquina", () => {
  it("isLocalUrl acepta 127.0.0.1, localhost y ::1, y nada más", () => {
    for (const url of [
      LOCAL_API,
      "http://localhost:54321",
      "http://[::1]:54321",
      LOCAL_DB,
    ]) {
      expect(isLocalUrl(url), url).toBe(true);
    }
    for (const url of [
      "https://abcdefghij.supabase.co",
      "http://localhost.ejemplo.com",
      "http://127.0.0.1.nip.io",
      "https://ejemplo.com/?127.0.0.1",
      "no es una URL",
      "",
      undefined,
      null,
      54321,
    ]) {
      expect(isLocalUrl(url), String(url)).toBe(false);
    }
  });

  it('lee CLAVE="valor" de `supabase status -o env` e ignora lo demás', () => {
    const text = [
      "Stopped services: [supabase_studio supabase_imgproxy]",
      `API_URL="${LOCAL_API}"`,
      'ANON_KEY="clave-anonima"',
      "",
      `DB_URL=${LOCAL_DB}\r`,
      '  JWT_SECRET="secreto"  ',
      "A new version of Supabase CLI is available",
    ].join("\n");
    expect(parseStatusEnv(text)).toEqual({
      API_URL: LOCAL_API,
      ANON_KEY: "clave-anonima",
      DB_URL: LOCAL_DB,
      JWT_SECRET: "secreto",
    });
  });

  it("exige las cinco claves, y que la API y la base sean de esta máquina", () => {
    const local = {
      API_URL: LOCAL_API,
      ANON_KEY: "a",
      SERVICE_ROLE_KEY: "s",
      JWT_SECRET: "j",
      DB_URL: LOCAL_DB,
    };
    expect(checkStatus(local)).toEqual({ ok: true });
    expect(checkStatus({ ...local, JWT_SECRET: "" })).toEqual({
      ok: false,
      error: expect.stringContaining("JWT_SECRET"),
    });
    expect(checkStatus({ ...local, API_URL: "https://abcdefghij.supabase.co" })).toEqual({
      ok: false,
      error: expect.stringContaining("abcdefghij.supabase.co"),
    });
    const remoteDb = "postgresql://postgres@db.abcdefghij.supabase.co:5432/postgres";
    expect(checkStatus({ ...local, DB_URL: remoteDb })).toMatchObject({ ok: false });
  });

  it("sus mensajes nunca muestran una clave ni una contraseña", () => {
    const secret = "valor-que-no-debe-salir";
    const remoteDb =
      ["postgresql://postgres", secret].join(":") + "@db.abcdefghij.supabase.co/x";
    const results = [
      checkStatus({
        API_URL: `https://usuario:${secret}@abcdefghij.supabase.co`,
        ANON_KEY: secret,
        SERVICE_ROLE_KEY: secret,
        JWT_SECRET: secret,
        DB_URL: LOCAL_DB,
      }),
      checkStatus({
        API_URL: LOCAL_API,
        ANON_KEY: secret,
        SERVICE_ROLE_KEY: secret,
        JWT_SECRET: secret,
        DB_URL: remoteDb,
      }),
      checkStatus({ API_URL: LOCAL_API, ANON_KEY: secret }),
    ];
    for (const result of results) {
      expect(result.ok).toBe(false);
      expect(JSON.stringify(result)).not.toContain(secret);
    }
  });

  it("los pasos no heredan de la terminal lo que apuntaría a otra base", () => {
    const terminal = {
      PATH: "/usr/bin",
      NEXT_PUBLIC_SUPABASE_URL: "https://abcdefghij.supabase.co",
      DATABASE_URL: "lo-de-.env.local",
      VIGILANTE_TOKEN_FILE: "/tmp/token",
      PLAYWRIGHT_BASE_URL: "https://ejemplo.vercel.app",
    };
    expect(stepEnv(terminal, { CI: "1" })).toEqual({ PATH: "/usr/bin", CI: "1" });
    expect(BLOCKED_ENV_KEYS).toEqual(
      expect.arrayContaining([
        "NEXT_PUBLIC_SUPABASE_URL",
        "DATABASE_URL",
        "PLAYWRIGHT_BASE_URL",
      ])
    );
  });

  it("las e2e solo usan un build de ci:local contra este Supabase que nadie rehízo", () => {
    const builtAt = "2026-10-15T10:00:00.000Z";
    const before = Date.parse(builtAt) - 1_000;
    const after = Date.parse(builtAt) + 1_000;
    const marker = { apiUrl: LOCAL_API, builtAt };
    expect(isLocalBuildMarker(marker, LOCAL_API, before)).toBe(true);
    expect(isLocalBuildMarker(marker, LOCAL_API, after)).toBe(false);
    expect(isLocalBuildMarker(marker, LOCAL_API, null)).toBe(false);
    expect(isLocalBuildMarker(marker, "http://127.0.0.1:64321", before)).toBe(false);
    const remote = "https://abcdefghij.supabase.co";
    expect(isLocalBuildMarker({ apiUrl: remote, builtAt }, remote, before)).toBe(false);
    expect(isLocalBuildMarker({ apiUrl: LOCAL_API }, LOCAL_API, before)).toBe(false);
    expect(isLocalBuildMarker(null, LOCAL_API, before)).toBe(false);
  });
});

describe("ci-local: contenedores de la base local", () => {
  it("salen del project_id de supabase/config.toml, no del comentado", () => {
    // Sin fijar el nombre: cada copia de la plantilla (docs/34) tiene el suyo.
    const toml = read("supabase/config.toml");
    const id = projectIdFromConfig(toml) ?? "";
    expect(id).toMatch(/^[a-zA-Z0-9][a-zA-Z0-9_.-]*$/);
    const escaped = id.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    expect(toml).toMatch(new RegExp(`^project_id = "${escaped}"$`, "m"));
    expect(dbContainer("mi-proyecto")).toBe("supabase_db_mi-proyecto");
    expect(edgeRuntimeContainer("mi-proyecto")).toBe("supabase_edge_runtime_mi-proyecto");
  });

  it("sanea el project_id y no lee líneas comentadas", () => {
    expect(projectIdFromConfig('project_id = "mi proyecto/2"')).toBe("mi_proyecto_2");
    expect(projectIdFromConfig('project_id = "-.raro"')).toBe("raro");
    expect(projectIdFromConfig('# project_id = "otro"\n')).toBeNull();
    expect(projectIdFromConfig("")).toBeNull();
  });
});

describe("la lista de pruebas SQL vive en un solo lugar (scripts/sql/suite.json)", () => {
  const listed = sqlSuiteFiles(SUITE);

  it("nombra pruebas que existen, sin repetir", () => {
    const present = new Set(readdirSync("scripts/sql"));
    for (const file of listed) expect(present.has(file), file).toBe(true);
    expect(new Set(listed).size).toBe(listed.length);
  });

  it("toda prueba verificar-*.sql está en la lista o explicada en «aparte»", () => {
    const tests = readdirSync("scripts/sql").filter((f) => /^verificar-.*\.sql$/.test(f));
    const covered = new Set([...listed, ...Object.keys(SUITE.aparte)]);
    expect(tests.filter((f) => !covered.has(f))).toEqual([]);
    for (const file of Object.keys(SUITE.aparte)) expect(listed).not.toContain(file);
  });

  it("ci.yml la lee de suite.json y no repite pruebas a mano", () => {
    expect(CI_YML).toContain("require('./scripts/sql/suite.json').archivos");
    const byHand = [
      ...CI_YML.matchAll(/-f\s+"?scripts\/sql\/(verificar-[\w-]+\.sql)/g),
    ].map((m) => m[1]);
    expect(byHand).toEqual(Object.keys(SUITE.aparte));
  });

  it("ci.yml falla si la lista no se puede leer o viene vacía (no da verde sin pruebas)", () => {
    // Con `bash -e`, un fallo dentro de la lista de un `for` no corta el paso.
    expect(CI_YML).not.toMatch(/for \w+ in \$\(node/);
    expect(CI_YML).toMatch(
      /files="\$\(node -p "require\('\.\/scripts\/sql\/suite\.json'\)/
    );
    expect(CI_YML).toContain('[ -n "$files" ] ||');
  });

  it("el candado de la IA (dos sesiones, no es un .sql) corre en la CI y en ci-local", () => {
    // Paso propio del job schema, después de las pruebas SQL; ci-local lo
    // corre con el psql del contenedor (PSQL_DOCKER), que no hereda de la terminal.
    const lock = "node scripts/verificar-candado-ia.mjs";
    expect(CI_YML).toContain(lock);
    expect(CI_YML.indexOf(lock)).toBeGreaterThan(
      CI_YML.indexOf("require('./scripts/sql/suite.json')")
    );
    // F-69 y F-16a (B9.1): los bloqueos de la reserva y del stock van
    // después, en el mismo job.
    const reservations = CI_YML.indexOf("node scripts/verificar-bloqueo-reservas.mjs");
    expect(reservations).toBeGreaterThan(CI_YML.indexOf(lock));
    expect(CI_YML.indexOf("node scripts/verificar-bloqueo-stock.mjs")).toBeGreaterThan(
      reservations
    );
    expect(STEP_IDS.indexOf("candado")).toBe(STEP_IDS.indexOf("sql") + 1);
    expect(BLOCKED_ENV_KEYS).toContain("PSQL_DOCKER");
  });

  it("rechaza una lista vacía o que nombra algo que no es una prueba", () => {
    expect(() => sqlSuiteFiles({})).toThrow();
    expect(() => sqlSuiteFiles({ archivos: [] })).toThrow();
    expect(() => sqlSuiteFiles({ archivos: ["../borrar.sql"] })).toThrow();
    expect(() => sqlSuiteFiles({ archivos: ["respaldo-extras.sql"] })).toThrow();
  });
});

describe("las pruebas SQL que incluyen otro archivo (\\ir, B5)", () => {
  const files: Record<string, string> = {
    "comun.sql":
      "create function pg_temp.a() returns int language sql as $$ select 1 $$;\n",
    "anida.sql": "\\ir comun.sql\n",
  };
  const read = (name: string) => {
    if (!(name in files)) throw new Error(`no existe ${name}`);
    return files[name];
  };

  it("cambia cada línea \\ir por el archivo de scripts/sql y deja lo demás igual", () => {
    const sql = ["\\set ON_ERROR_STOP on", "\\ir comun.sql", "select pg_temp.a();"].join(
      "\n"
    );
    expect(expandSqlIncludes(sql, read)).toBe(
      ["\\set ON_ERROR_STOP on", files["comun.sql"], "select pg_temp.a();"].join("\n")
    );
    expect(expandSqlIncludes("\\ir comun.sql\r\nselect 1;", read)).toContain(
      "pg_temp.a()"
    );
    expect(expandSqlIncludes("select '\\ir comun.sql';", read)).toBe(
      "select '\\ir comun.sql';"
    );
  });

  it("no sale de scripts/sql ni anida inclusiones", () => {
    expect(() => expandSqlIncludes("\\ir ../secreto.sql", read)).toThrow(/sin carpetas/);
    expect(() => expandSqlIncludes("\\ir /etc/passwd", read)).toThrow(/sin carpetas/);
    expect(() => expandSqlIncludes("\\ir anida.sql", read)).toThrow(/no se anidan/);
  });

  it("las pruebas de la lista solo incluyen archivos que existen y no se incluyen entre sí", () => {
    const readReal = (name: string) => readFileSync(`scripts/sql/${name}`, "utf8");
    for (const file of sqlSuiteFiles(SUITE)) {
      expect(() => expandSqlIncludes(readReal(file), readReal), file).not.toThrow();
    }
  });
});

/** El texto de un job de ci.yml, de su clave hasta el siguiente job. */
function jobBlock(yml: string, id: string): string {
  const start = yml.indexOf(`\n  ${id}:\n`);
  const next = yml.slice(start + 1).search(/\n {2}[\w-]+:\n/);
  return next < 0 ? yml.slice(start) : yml.slice(start, start + 1 + next);
}

/** Un valor `>-` de varias líneas de un job (`name`, `if`), en una sola línea. */
function foldedValue(block: string, key: string): string {
  const match = block.match(new RegExp(`\n {4}${key}: >-\n((?: {6}.*\n)+)`));
  return (match?.[1] ?? "").replace(/\s+/g, " ").trim();
}

describe("la CI barata (.github/workflows/ci.yml)", () => {
  it("solo un PR o «Run workflow» la despiertan: un push a main no corre nada", () => {
    // main solo recibe PR que ya pasaron la rápida; repetirla al fusionar
    // gastaba la mitad de los minutos (docs/08).
    const triggers = CI_YML.slice(
      CI_YML.indexOf("\non:\n"),
      CI_YML.indexOf("\npermissions:")
    );
    expect(triggers).toMatch(/^ {2}pull_request:$/m);
    expect(triggers).toMatch(/^ {2}workflow_dispatch:$/m);
    expect(triggers).not.toMatch(/^ {2}push:/m);
  });

  it("un job saltado no lleva el nombre real: no tapa un check en rojo", () => {
    for (const [id, real] of [
      ["check", "Tipos, lint, formato, unitarias, build"],
      ["schema", "Esquema y e2e contra Supabase local"],
    ]) {
      const block = jobBlock(CI_YML, id);
      const condition = foldedValue(block, "if");
      const name = foldedValue(block, "name");
      expect(condition, id).not.toBe("");
      // El nombre real solo sale con la misma condición del `if`.
      expect(name, id).toContain(condition);
      expect(name, id).toContain(`&& '${real}' ||`);
      expect(name.split(real)).toHaveLength(2);
    }
  });

  it("el PR filtra rutas: fuera la documentación, dentro ai/, CLAUDE.md y AGENTS.md", () => {
    const filters = pathFilters(CI_YML);
    expect(filters).toHaveLength(1);
    expect(filters[0]).toEqual(
      expect.arrayContaining([
        "**",
        "!docs/**",
        "!**/*.md",
        "ai/**",
        "AGENTS.md",
        "CLAUDE.md",
      ])
    );
    // Gana la última regla que coincide: lo que vuelve a entrar va después.
    expect(filters[0].indexOf("ai/**")).toBeGreaterThan(filters[0].indexOf("!**/*.md"));
    expect(filters[0][0]).toBe("**");
  });

  it("la pesada corre solo a pedido: «Run workflow» o la etiqueta ci-completa", () => {
    const schema = CI_YML.slice(CI_YML.indexOf("\n  schema:"));
    const condition = schema.slice(schema.indexOf("if:"), schema.indexOf("runs-on:"));
    expect(condition).toContain("github.event_name == 'workflow_dispatch'");
    expect(condition).toContain(
      "contains(github.event.pull_request.labels.*.name, 'ci-completa')"
    );
    expect(CI_YML).toContain("types: [opened, synchronize, reopened, labeled]");
  });

  it("la CI, generar-tipos y ci-local usan la misma CLI de Supabase", () => {
    const pinned = SUPABASE_CLI_PINNED.split("@")[1];
    for (const file of ["ci.yml", "respaldo.yml", "vigilante.yml"]) {
      const yml = read(`.github/workflows/${file}`);
      const versions = [...yml.matchAll(/^\s+version:\s*([\d.]+)\s*$/gm)].map(
        (m) => m[1]
      );
      expect(versions.length, file).toBeGreaterThan(0);
      for (const version of versions) expect(version, file).toBe(pinned);
    }
    expect(read("scripts/generar-tipos.mjs")).toContain(`CLI_VERSION = "${pinned}"`);
  });

  it("npm run ci:local existe y corre scripts/ci-local.mjs", () => {
    const pkg = JSON.parse(read("package.json")) as { scripts: Record<string, string> };
    expect(pkg.scripts["ci:local"]).toContain("scripts/ci-local.mjs");
  });
});

describe("ci-local: utilidades", () => {
  it("formatDuration da segundos con coma, o minutos y segundos", () => {
    expect(formatDuration(0)).toBe("0,0 s");
    expect(formatDuration(4_200)).toBe("4,2 s");
    expect(formatDuration(65_000)).toBe("1 min 5 s");
    expect(formatDuration(119_600)).toBe("2 min 0 s");
  });

  it("el resumen alinea los pasos y marca los que no corrieron", () => {
    const results = [
      { title: "Tipos", status: "ok" as const, ms: 2_000 },
      { title: "Suite del esquema", status: "fail" as const, ms: 61_000 },
      { title: "Build", status: "pending" as const, ms: 0 },
    ];
    expect(summaryLines(results)).toEqual([
      "  ✓ Tipos              2,0 s",
      "  ✗ Suite del esquema  1 min 1 s",
      "  – Build              sin correr",
    ]);
    expect(verdict(results)).toBe("Falló 1 paso: el detalle está arriba.");
    expect(verdict(results.slice(0, 1))).toBe("Todo en verde (1 paso).");
    expect(verdict([results[0], results[0]])).toBe("Todo en verde (2 pasos).");
  });

  it("firstDifference da la primera línea distinta, o null", () => {
    expect(firstDifference("a\nb\n", "a\nb\n")).toBeNull();
    expect(firstDifference("a\nb\n", "a\nc\n")).toEqual({
      line: 2,
      current: "b",
      expected: "c",
    });
    expect(firstDifference("a", "a\nb")).toEqual({
      line: 2,
      current: "(fin del archivo)",
      expected: "b",
    });
  });

  it("normalizeTypes quita el BOM y los CRLF, como generar-tipos", () => {
    expect(normalizeTypes("﻿type A = 1;\r\ntype B = 2;\r\n")).toBe(
      "type A = 1;\ntype B = 2;\n"
    );
  });

  it("sqlLiteral duplica las comillas simples", () => {
    expect(sqlLiteral("admin@local.test")).toBe("'admin@local.test'");
    expect(sqlLiteral("o'brien")).toBe("'o''brien'");
  });

  it("a la consola solo van argumentos que no necesitan comillas", () => {
    for (const arg of ["--yes", "supabase@2.120.0", "--workers=1", "run", "typescript"]) {
      expect(isShellSafeArg(arg), arg).toBe(true);
    }
    for (const arg of ["a b", "x&y", "$(rm)", "a;b", '"x"', "a|b", "%PATH%", ""]) {
      expect(isShellSafeArg(arg), arg).toBe(false);
    }
  });

  it("cada corrida usa un cliente de prueba propio", () => {
    expect(testClientEmail(1_760_000_000_000)).toBe("cliente-1760000000000@local.test");
  });
});

describe("ci-local: unpaid-expiry vuelve a como estaba (F-269)", () => {
  const JOB = "jobname = 'unpaid-expiry'";

  it("lee el estado y pausa solo esa tarea", () => {
    expect(UNPAID_EXPIRY_JOB).toBe("unpaid-expiry");
    expect(UNPAID_EXPIRY_STATE_SQL).toBe(`select active from cron.job where ${JOB};`);
    expect(UNPAID_EXPIRY_PAUSE_SQL).toContain("cron.alter_job(jobid, active := false)");
    expect(UNPAID_EXPIRY_PAUSE_SQL).toContain(JOB);
  });

  it("la devuelve con el valor guardado, y solo con un booleano", () => {
    expect(unpaidExpiryRestoreSql(true)).toBe(
      `select count(cron.alter_job(jobid, active := true)) from cron.job where ${JOB};`
    );
    expect(unpaidExpiryRestoreSql(false)).toContain("active := false");
    expect(unpaidExpiryRestoreSql(false)).toContain(JOB);
    for (const bad of ["true", 1, null, undefined]) {
      expect(() => unpaidExpiryRestoreSql(bad as unknown as boolean)).toThrow(TypeError);
    }
  });

  it("entiende la salida de psql y no adivina lo que no entiende", () => {
    expect(parseJobActive("t\n")).toBe(true);
    expect(parseJobActive("f")).toBe(false);
    expect(parseJobActive("")).toBeNull();
    expect(() => parseJobActive("t\nf")).toThrow(/unpaid-expiry/);
  });

  it("el resumen dice cómo estaba y qué se hizo", () => {
    expect(unpaidExpiryLine({ before: true })).toBe(
      "unpaid-expiry: estaba activa; devuelta."
    );
    expect(unpaidExpiryLine({ before: false })).toBe(
      "unpaid-expiry: ya estaba pausada antes de la corrida; sigue pausada."
    );
    expect(unpaidExpiryLine({ before: null })).toBe(
      "unpaid-expiry: no existe en esta base."
    );
    expect(unpaidExpiryLine({ before: true, error: "sin conexión" })).toBe(
      "unpaid-expiry: estaba activa y no se pudo devolver: sin conexión"
    );
  });

  it("ci-local la pausa con estas sentencias y la devuelve al terminar y con Ctrl+C", () => {
    const script = read("scripts/ci-local.mjs");
    expect(script).not.toContain("alter_job(");
    expect(script).toMatch(/parseJobActive\(query\(ctx, UNPAID_EXPIRY_STATE_SQL\)\)/);
    expect(script).toMatch(/query\(ctx, unpaidExpiryRestoreSql\(state\.before\)\)/);
    expect(script).toMatch(/\} finally \{[^}]*restoreUnpaidExpiry\(ctx\);/);
    expect(script).toMatch(
      /process\.once\("SIGINT", \(\) => \{[^}]*restoreUnpaidExpiry\(ctx\)/
    );
  });
});

describe("ci-local y la CI: la cuenta de prueba para transferir (D82)", () => {
  // D82 (docs/09): sin cuenta guardada la web no ofrece transferencia, y las
  // pruebas crean transferencias del público.
  it("solo se crea si no hay ninguna y solo se borra la de prueba, con todos sus datos", () => {
    expect(TEST_BANK_ACCOUNT.accountNumber).toMatch(/^[0-9]{6,20}$/);
    expect(TEST_ACCOUNT_INSERT_SQL).toMatch(
      /^insert into public\.payment_settings \(id, bank, account_type, account_number, holder_name\) values \(1, /
    );
    expect(TEST_ACCOUNT_INSERT_SQL).toMatch(
      /on conflict \(id\) do nothing returning id;$/
    );
    expect(TEST_ACCOUNT_DELETE_SQL).toMatch(
      /^delete from public\.payment_settings where id = 1 and /
    );
    for (const value of Object.values(TEST_BANK_ACCOUNT)) {
      expect(TEST_ACCOUNT_INSERT_SQL).toContain(sqlLiteral(value));
      expect(TEST_ACCOUNT_DELETE_SQL).toContain(`= ${sqlLiteral(value)}`);
    }
  });

  it("el paso limites la crea, y ci-local la borra al terminar y con Ctrl+C", () => {
    const script = read("scripts/ci-local.mjs");
    expect(script).toContain(
      "if (query(ctx, TEST_ACCOUNT_INSERT_SQL) && !ctx.testAccount) {"
    );
    expect(script).toContain("query(ctx, TEST_ACCOUNT_DELETE_SQL);");
    expect(script).toMatch(/\} finally \{[^}]*account = removeTestAccount\(ctx\);/);
    expect(script).toMatch(
      /process\.once\("SIGINT", \(\) => \{[\s\S]*?removeTestAccount\(ctx\)[\s\S]*?process\.exit/
    );
    // Las pruebas SQL crean transferencias del público: van después de limites.
    expect(STEPS.find((s) => s.id === "sql")?.needs).toContain("limites");
    expect(planSteps({ ...DEFAULTS, only: "sql" })).toEqual(["limites", "sql"]);
  });

  it("la CI la crea antes de las pruebas SQL, y la semilla no la trae (también va a un proyecto nuevo)", () => {
    const insert = CI_YML.indexOf("insert into public.payment_settings");
    expect(insert).toBeGreaterThan(0);
    expect(insert).toBeLessThan(CI_YML.indexOf("name: Pruebas SQL como postgres"));
    expect(CI_YML.slice(insert, CI_YML.indexOf("\n", insert))).toContain(
      "on conflict (id) do nothing;"
    );
    expect(read("supabase/seed.sql")).not.toContain("payment_settings");
  });
});

describe("ci-local: el admin de las e2e no es el del dueño (B2 del plan de cierre)", () => {
  it("las e2e entran con pruebas@local.test, no con la cuenta del dueño", () => {
    expect(LOCAL_ADMIN_EMAIL).toBe("pruebas@local.test");
    expect(OWNER_LOCAL_ADMIN_EMAIL).toBe("admin@local.test");
    expect(LOCAL_ADMIN_EMAIL).not.toBe(OWNER_LOCAL_ADMIN_EMAIL);
  });

  it("sin apps verificadas no hay aviso", () => {
    expect(mfaGuardMessage(LOCAL_ADMIN_EMAIL, 0)).toBeNull();
    expect(mfaGuardMessage(LOCAL_ADMIN_EMAIL, Number.NaN)).toBeNull();
  });

  it("con una app avisa por qué se detiene y cómo seguir", () => {
    const lines = mfaGuardMessage(LOCAL_ADMIN_EMAIL, 1) ?? [];
    expect(lines[0]).toContain("una app autenticadora");
    expect(lines[0]).toContain(LOCAL_ADMIN_EMAIL);
    expect(lines[1]).toContain("--limpiar-factores-pruebas");
    expect(mfaGuardMessage(LOCAL_ADMIN_EMAIL, 2)?.[0]).toContain("2 apps autenticadoras");
  });

  it("para la cuenta del dueño no ofrece limpiar: nombra la de pruebas", () => {
    const lines = mfaGuardMessage(OWNER_LOCAL_ADMIN_EMAIL, 1) ?? [];
    expect(lines.join(" ")).not.toContain("--limpiar-factores-pruebas");
    expect(lines[1]).toContain(LOCAL_ADMIN_EMAIL);
  });

  it("solo se quitan las apps de la cuenta de pruebas, nunca las del dueño", () => {
    expect(canClearFactors(LOCAL_ADMIN_EMAIL)).toBe(true);
    expect(canClearFactors(OWNER_LOCAL_ADMIN_EMAIL)).toBe(false);
    expect(canClearFactors("cliente-1@local.test")).toBe(false);
    expect(canClearFactors("")).toBe(false);
  });
});

describe("ci-local: el registro de cada corrida (--guardar, B4.1)", () => {
  it("--guardar se entiende y se combina con --solo", () => {
    expect(parseArgs(["--guardar"])).toEqual({
      ok: true,
      options: { ...DEFAULTS, save: true },
    });
    expect(parseArgs(["--solo", "sql", "--guardar"])).toMatchObject({
      ok: true,
      options: { only: "sql", save: true },
    });
    expect(HISTORY_DIR).toBe("docs/historial/pruebas");
  });

  it("lee el final de la suite del esquema y el de Playwright", () => {
    const schemaOutput = [
      "…",
      "2300/2372 verificaciones correctas",
      "…",
      "2372/2372 verificaciones correctas",
    ].join("\n");
    expect(parseSchemaSummary(schemaOutput)).toEqual({ ok: 2372, total: 2372 });
    expect(parseSchemaSummary("se cortó antes")).toBeNull();
    const pw = parsePlaywrightSummary(
      [
        "  1 failed",
        "    [chromium] › x.spec.ts",
        "  1 flaky",
        "  3 skipped",
        "  230 passed (16.8m)",
      ].join("\n")
    );
    expect(pw).toEqual({ passed: 230, failed: 1, flaky: 1, skipped: 3 });
    expect(playwrightDetail(pw!)).toBe("230 bien, 1 fallidas, 1 inestables, 3 saltadas");
    expect(parsePlaywrightSummary("Error: no hay build")).toBeNull();
  });

  it("el archivo lleva la fecha de Quito y la rama, y no pisa otra corrida del día", () => {
    const at = new Date("2026-10-24T02:30:00Z"); // 23-oct, 21:30 en Quito
    expect(quitoTime(at)).toBe("2026-10-23 21:30");
    expect(historyFileName(at, "fase/pedido-guiado")).toBe(
      "2026-10-23-fase-pedido-guiado.md"
    );
    const taken = new Set(["2026-10-23-main.md", "2026-10-23-main-2.md"]);
    expect(historyFileName(at, "main", (f) => taken.has(f))).toBe("2026-10-23-main-3.md");
    expect(historyFileName(at, "")).toBe("2026-10-23-sin-rama.md");
  });

  it("el resumen dice rama, commit, opciones, veredicto y el detalle de cada paso", () => {
    const md = resumenMarkdown({
      startedAt: new Date("2026-10-23T19:05:00Z"),
      ms: 65_000,
      branch: "fase/pedido-guiado",
      commit: "abc1234",
      flags: ["--guardar"],
      results: [
        { title: "Pruebas SQL", status: "ok", ms: 20_000, detail: "37/37 pruebas SQL" },
        {
          title: "Pruebas e2e",
          status: "fail",
          ms: 45_000,
          detail: "230 bien, 1 fallidas, 0 inestables, 0 saltadas",
        },
        { title: "Build", status: "pending", ms: 0 },
      ],
    });
    expect(md).toContain("# ci:local · 2026-10-23 14:05 (Quito) · fase/pedido-guiado");
    expect(md).toContain("- **Commit:** `abc1234`");
    expect(md).toContain("- **Opciones:** `--guardar`");
    expect(md).toContain("- **Veredicto:** Falló 1 paso: el detalle está arriba.");
    expect(md).toContain("| Pruebas SQL | ✓ | 20,0 s | 37/37 pruebas SQL |");
    expect(md).toContain("| Build | – | sin correr |  |");
    expect(md).not.toContain("Fuente");
  });
});
