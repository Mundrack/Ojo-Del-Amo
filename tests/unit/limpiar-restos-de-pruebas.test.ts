import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  applySql,
  authDeleteUrl,
  authUsersToDelete,
  IA_SIMULADA_FLAG,
  iaSimuladaLines,
  listSql,
  MAX_IDS_LISTED,
  parseArgs,
  redact,
  STORAGE_BATCH,
  storageDeleteRequests,
  summaryLines,
  TEST_PATTERNS,
  TEST_PHOTO_MAX_BYTES,
} from "../../scripts/limpiar-restos-de-pruebas-pure.mjs";

// Lote 2b (3-nov-2026; F-331; decisiones 51 y 62 del dueño): la limpieza de
// los restos de pruebas en la base local del dueño. Lo que hace la base con
// el SQL se ensaya con rollback sobre la base del dueño (docs/08); aquí, la
// lógica pura y la forma del SQL.
const SQL = readFileSync("scripts/sql/limpiar-restos-de-pruebas.sql", "utf8");
const SEMBRADOR = readFileSync("scripts/sql/sembrar-operacion.sql", "utf8");
const ACTOR = "11111111-2222-4333-8444-555555555555";
const yes = { hasBackup: () => true };
const no = { hasBackup: () => false };

describe("los patrones de lo que dejan las pruebas", () => {
  const cases: [keyof typeof TEST_PATTERNS, string[], string[]][] = [
    [
      "role",
      ["VERIF ea78a9 gerente 83859f", "VERIF 0c1d2e fichas 9a8b7c"],
      ["VERIF ea78a9 cajero 83859f", "Gerente", "VERIF"],
    ],
    [
      "employeeFirstNames",
      ["VERIF 9c251d Ana", "VERIF 9c251d Marca"],
      ["VERIF 9c251d Ligada", "Ana"],
    ],
    ["employeeLastNames", ["Prueba 9c251d"], ["Prueba", "Pérez Prueba"]],
    ["employeeE2eLastNames", ["E2E 1761000000000"], ["E2E", "E2E 176100000000"]],
    [
      "testEmail",
      ["staff-uno-3f2a1b@ci.test", "e2e-login-1761000000000@ci.test"],
      ["alguien@ejemplo.com", "ci.test@ejemplo.com", "x@ci-test"],
    ],
    ["asset", ["POS e2e 1792815504502"], ["POS e2e", "POS del local"]],
    [
      "journalMemo",
      ["Aporte de prueba e2e 1792815881509"],
      ["Aporte de capital", "Aporte de prueba e2e"],
    ],
    ["proposalVerif", ["VERIF 9c251d propuesta"], ["VERIF", "Verificar el menú"]],
    [
      "proposalE2e",
      ["Carrusel e2e 1761000000000", "Video del rack e2e 1761000000000"],
      ["Carrusel del rack", "Video e2e 1761000000000"],
    ],
    [
      "proposalSimulated",
      ["Idea 1 inspirada en p01", "Variante de Idea 1 inspirada en p01"],
      ["Idea 1 inspirada en el plato", "Idea inspirada en p01"],
    ],
    ["driverVerif", ["VERIF 9c251d moto"], ["Moto azul", "VERIF moto"]],
    [
      "driverE2e",
      ["Moto 1761000000000", "Moto vieja 1761000000000"],
      ["Moto azul", "PRUEBA · Moto Norte"],
    ],
    [
      "dish",
      ["zz e2e plato cancelar 1792947259098 1"],
      ["zz e2e plato", "Seco de chivo"],
    ],
    ["authorityVerif", ["VERIF 9c251d Fiscalía"], ["Fiscalía"]],
    ["authorityReference", ["E2E-1761000000000"], ["OF-2026-001", "E2E-"]],
    ["orderE2e", ["zz e2e cancelar 1761000000000"], ["PRUEBA · Ana", "Ana"]],
    // D113 (revisión visual del 3-nov).
    [
      "budgetVerif",
      ["VERIF bd3863 prueba"],
      ["PRUEBA operación · se borra con npm run demo:operacion -- --borrar", "prueba"],
    ],
    [
      "sourceRunSimulated",
      ["(simulado) · 1 cuentas, 2 publicaciones (2 nuevas, 0 actualizadas)"],
      ["1 cuentas, 2 publicaciones", "simulado · 1 cuentas"],
    ],
    [
      "sourceE2e",
      ["Fuente e2e 1792649278769", "Fuente §8x"],
      ["Fuente e2e", "Canal del Ojo", "Fuente §8xy"],
    ],
    [
      "sriVerifHeadOffice",
      ["VERIF bd3863 matriz"],
      ["Av. Amazonas y Colón", "PRUEBA · Matriz"],
    ],
    [
      "sriVerifEstablishment",
      ["VERIF bd3863 local"],
      ["PRUEBA · Local", "Local principal"],
    ],
    [
      "inventoryReason",
      [
        "verify:schema",
        "verify:schema §8w",
        "VERIF 7a1f56 se dañó",
        "Compra anulada: VERIF 7a1f56 compra",
      ],
      ["verify:schemas", "Compra anulada: proveedor", "Merma del día", "Pedido borrado"],
    ],
  ];

  for (const [name, accepted, rejected] of cases) {
    it(`${name}: acepta lo de las pruebas y no lo casi igual`, () => {
      for (const s of accepted) expect(TEST_PATTERNS[name].test(s), s).toBe(true);
      for (const s of rejected) expect(TEST_PATTERNS[name].test(s), s).toBe(false);
    });
  }

  it("cada patrón está, letra por letra, en el SQL (una sola regla)", () => {
    expect(Object.keys(TEST_PATTERNS)).toHaveLength(cases.length);
    for (const [name, re] of Object.entries(TEST_PATTERNS))
      expect(SQL, name).toContain(`'${re.source}'`);
  });

  it("el gasto de sueldos lleva la nota exacta del sembrador", () => {
    const note = /select '(PRUEBA operación[^']*)'::text;/.exec(SEMBRADOR)?.[1];
    expect(note).toBeTruthy();
    expect(SQL).toContain(`x.notes = '${note}'`);
    expect(SQL).toContain("x.name = 'PRUEBA · Sueldos del personal'");
  });
});

describe("los argumentos", () => {
  it("por omisión solo lista", () => {
    // iaSimulada: false, por D96 (docs/09, «La limpieza de los restos»): lo de
    // la IA simulada entra solo con la opción.
    expect(parseArgs([], no)).toEqual({
      ok: true,
      options: { mode: "listar", respaldo: null, iaSimulada: false },
    });
  });

  it("--confirmar pide el respaldo, y que la carpeta sea uno de respaldar-local.mjs", () => {
    expect(parseArgs(["--confirmar"], yes)).toMatchObject({ ok: false });
    const missing = parseArgs(["--confirmar", "--respaldo=no-existe"], no);
    expect(missing.ok).toBe(false);
    expect(missing.ok ? "" : missing.error).toMatch(/conteos\.json/);
    // iaSimulada: false, por D96 (docs/09, «La limpieza de los restos»).
    expect(parseArgs(["--confirmar", "--respaldo=../r/2026-11-03-1458"], yes)).toEqual({
      ok: true,
      options: { mode: "confirmar", respaldo: "../r/2026-11-03-1458", iaSimulada: false },
    });
  });

  it("lo de la IA simulada entra solo con --incluir-ia-simulada (al listar y al limpiar)", () => {
    expect(IA_SIMULADA_FLAG).toBe("--incluir-ia-simulada");
    expect(parseArgs([IA_SIMULADA_FLAG], no)).toEqual({
      ok: true,
      options: { mode: "listar", respaldo: null, iaSimulada: true },
    });
    expect(
      parseArgs(["--confirmar", "--respaldo=../r/x", IA_SIMULADA_FLAG], yes)
    ).toEqual({
      ok: true,
      options: { mode: "confirmar", respaldo: "../r/x", iaSimulada: true },
    });
    for (const arg of ["--incluir-ia-simulada=si", "--ia-simulada", "--incluir-ia"])
      expect(parseArgs([arg], yes).ok, arg).toBe(false);
  });

  it("rechaza lo que no conoce (también --allow-remote: nunca es remoto)", () => {
    for (const arg of [
      "--produccion",
      "--allow-remote",
      "--respaldo=",
      "--confirmar=si",
    ]) {
      const r = parseArgs([arg], yes);
      expect(r.ok, arg).toBe(false);
    }
  });
});

describe("el SQL que se manda", () => {
  it("listar se deshace siempre; limpiar es una sola transacción que se confirma", () => {
    const list = listSql(SQL, ACTOR);
    expect(list.startsWith("begin;\n")).toBe(true);
    expect(list.endsWith("rollback;")).toBe(true);
    // Lo que va después del archivo (que solo define funciones): listar no limpia.
    const listCalls = list.replace(SQL, "");
    expect(listCalls).not.toMatch(/\bcommit\b/);
    expect(listCalls).not.toContain("restos_ejecutar");
    expect(listCalls).toContain("pg_temp.restos_lote()");
    const apply = applySql(SQL, ACTOR);
    expect(apply.startsWith("begin;\n")).toBe(true);
    expect(apply.endsWith("commit;")).toBe(true);
    expect(apply).toContain(`pg_temp.restos_ejecutar('${ACTOR}'::uuid)`);
    expect(() => applySql(SQL, "'; drop table x; --")).toThrow(/uuid/);
  });

  it("la opción de la IA simulada va explícita, on u off, y solo en la transacción", () => {
    const off = "select set_config('restos.ia_simulada', 'off', true)";
    const on = "select set_config('restos.ia_simulada', 'on', true)";
    for (const build of [listSql, applySql]) {
      expect(build(SQL, ACTOR)).toContain(off);
      expect(build(SQL, ACTOR, { iaSimulada: false })).toContain(off);
      expect(build(SQL, ACTOR, { iaSimulada: true })).toContain(on);
      expect(build(SQL, ACTOR, { iaSimulada: true })).not.toContain(off);
      // Antes del lote y de la limpieza (después de cargar el archivo).
      const text = build(SQL, ACTOR, { iaSimulada: true }).replace(SQL, "");
      const at = text.indexOf(on);
      expect(at).toBeGreaterThan(0);
      expect(at).toBeLessThan(
        Math.max(text.indexOf("restos_lote()"), text.indexOf("restos_ejecutar("))
      );
    }
    expect(listSql(SQL, ACTOR)).toContain("pg_temp.restos_ia_simulada_resumen()");
    expect(SQL).toContain(
      "select coalesce(current_setting('restos.ia_simulada', true), '') = 'on';"
    );
  });

  it("sin la opción, el lote no toma lo de la IA simulada: solo lo lista en «se queda»", () => {
    const simulated = `'${TEST_PATTERNS.proposalSimulated.source}'`;
    // El patrón del simulado vive en una sola función, aparte de las marcas de las pruebas.
    expect(SQL.split(simulated)).toHaveLength(2);
    const simulatedFn = SQL.slice(
      SQL.indexOf("function pg_temp.restos_propuesta_simulada"),
      SQL.indexOf("function pg_temp.restos_propuesta(")
    );
    expect(simulatedFn).toContain(simulated);
    expect(SQL).toContain(
      "or (pg_temp.restos_ia_simulada() and pg_temp.restos_propuesta_simulada(p_title))"
    );
    // Cada rama del lote que nombra lo simulado lleva la guarda: sin negar si
    // borra, negada si se queda.
    const lote = SQL.slice(
      SQL.indexOf("create or replace function pg_temp.restos_lote()"),
      SQL.indexOf("create or replace function pg_temp.restos_mes_abierto()")
    );
    const branches = lote.split(/\n\s*union all\n/);
    const naming = branches.filter((b) =>
      /restos_propuesta_simulada\(|model = 'simulado'/.test(b)
    );
    expect(naming.length).toBeGreaterThanOrEqual(3);
    for (const b of naming) {
      if (b.includes("'se_queda'"))
        expect(b, b).toContain("not pg_temp.restos_ia_simulada()");
      else {
        expect(b, b).toMatch(/(?<!not )pg_temp\.restos_ia_simulada\(\)/);
        expect(b, b).not.toContain("not pg_temp.restos_ia_simulada()");
      }
    }
    expect(lote).toContain("where r.model = 'simulado' and pg_temp.restos_ia_simulada()");
  });

  it("nunca una cuenta de dueño ni la de quien limpia", () => {
    const lote = SQL.slice(
      SQL.indexOf("create or replace function pg_temp.restos_lote()"),
      SQL.indexOf("create or replace function pg_temp.restos_mes_abierto()")
    );
    const branch = (start: string) =>
      lote.slice(lote.indexOf(start)).split("union all")[0];
    expect(branch("select 'cuentas', 'auth.users'")).toContain(
      "and not pg_temp.restos_es_dueno(u.id)"
    );
    expect(branch("select 'personal', 'public.staff_members'")).toContain(
      "and not pg_temp.restos_es_dueno(s.user_id)"
    );
    expect(SQL).toMatch(/function pg_temp\.restos_es_dueno[\s\S]*?p\.role = 'admin'/);
    const pre = SQL.slice(
      SQL.indexOf("function pg_temp.restos_precondiciones"),
      SQL.indexOf("function pg_temp.restos_ejecutar")
    );
    expect(pre).toContain("l.id = p_actor");
    expect(pre).toContain("s.user_id = p_actor");
    expect(SQL).toMatch(/v_err\s+text := pg_temp\.restos_precondiciones\(p_actor\);/);
  });

  it("al cargarse no escribe: solo funciones pg_temp, sin transacción propia", () => {
    const outside = SQL.replace(/\$\$[\s\S]*?\$\$/g, "$$$$").replace(/--[^\n]*/g, "");
    const statements = outside
      .split(";")
      .map((s) => s.trim())
      .filter(Boolean);
    for (const s of statements)
      expect(s, s).toMatch(/^create or replace function pg_temp\./);
  });

  it("lo que la app hace por una RPC va por esa RPC, como el dueño", () => {
    for (const rpc of [
      "public.delete_role(",
      "public.asset_dispose(",
      "public.void_expense(",
      "public.acct_reverse_entry(",
      "public.acct_approve_entries(",
    ])
      expect(SQL, rpc).toContain(rpc);
    expect(SQL).toContain("update public.menu_items set archived_at = now()");
  });

  it("nunca borra asientos, gastos, pedidos, facturas, la bitácora ni deleted_rows", () => {
    expect(SQL).not.toMatch(
      /delete\s+from\s+public\.(journal_entries|journal_lines|journal_source_postings|expenses|orders|order_items|electronic_invoices|audit_log|deleted_rows|authority_requests|data_disclosures|asset_depreciation_lines|asset_disposals)\b/i
    );
    expect(SQL).not.toMatch(
      /update\s+public\.(journal_entries|journal_lines|fixed_assets|expenses|orders)\b/i
    );
  });

  it("solo borra un bien que nunca entró en los libros; uno con historia se da de baja", () => {
    // Sin depreciación, baja, documentos, impuesto diferido, componentes ni asientos de su origen.
    const rule = SQL.slice(
      SQL.indexOf("function pg_temp.restos_bien_sin_historia"),
      SQL.indexOf("function pg_temp.restos_lote")
    );
    for (const table of [
      "asset_depreciation_lines",
      "asset_disposals",
      "asset_documents",
      "deferred_tax_ledger",
      "journal_source_postings",
    ])
      expect(rule, table).toContain(`public.${table}`);
    expect(rule).toContain("c.parent_asset_id = p_id");
    expect(SQL).toContain(
      "case when pg_temp.restos_bien_sin_historia(a.id) then 'borrar' else 'dar_de_baja' end"
    );
    expect(SQL).toMatch(/delete from public\.fixed_assets where id = any\(v_ids\);/);
    expect(SQL).toMatch(/l\.grupo = 'bien' and l\.accion = 'dar_de_baja' loop/);
  });

  it("un bien que estuvo en un conteo físico tampoco se borra: se da de baja", () => {
    // asset_count_items apunta a fixed_assets con ON DELETE CASCADE: borrar
    // el bien se llevaría su línea del conteo sin aviso.
    const rule = SQL.slice(
      SQL.indexOf("function pg_temp.restos_bien_sin_historia"),
      SQL.indexOf("function pg_temp.restos_es_dueno")
    );
    expect(rule).toContain(
      "and not exists (select 1 from public.asset_count_items i where i.asset_id = p_id)"
    );
  });

  it("lo que se queda no se toca: la precondición y la limpieza toman todo de restos_a_limpiar()", () => {
    // En «se queda» hay filas de las mismas tablas que se borran (la cuenta de
    // dueño, la semana y las corridas de la IA simulada): nada de lo que se
    // borra, anula, revierte, archiva o va a las API sale de restos_lote().
    expect(SQL).toMatch(
      /function pg_temp\.restos_a_limpiar\(\)[\s\S]*?from pg_temp\.restos_lote\(\) l where l\.grupo <> 'se_queda';\s*\$\$/
    );
    const pre = SQL.slice(
      SQL.indexOf("function pg_temp.restos_precondiciones"),
      SQL.indexOf("function pg_temp.restos_ejecutar")
    );
    expect(pre).not.toContain("restos_lote()");
    const body = SQL.slice(
      SQL.indexOf("create or replace function pg_temp.restos_ejecutar")
    );
    const statements = body.split(";").filter((s) => s.includes("pg_temp.restos_lote()"));
    // Solo dos: el conteo de todo el lote y la lista de lo que se queda.
    expect(statements).toHaveLength(2);
    expect(statements[0]).toMatch(
      /into v_count[\s\S]*count\(\*\) as n from pg_temp\.restos_lote\(\) l group by 1/
    );
    expect(statements[1]).toMatch(
      /into v_queda[\s\S]*from pg_temp\.restos_lote\(\) l where l\.grupo = 'se_queda'$/
    );
    for (const s of statements) expect(s, s).not.toMatch(/\b(delete|update|perform)\b/i);
    expect(body).toMatch(
      /into v_storage\s+from pg_temp\.restos_a_limpiar\(\) l where l\.tabla = 'storage\.objects'/
    );
    expect(body).toMatch(
      /into v_auth\s+from pg_temp\.restos_a_limpiar\(\) l where l\.tabla = 'auth\.users'/
    );
  });

  it("apaga los disparadores solo en dos borrados: las salidas canceladas de las fichas y el alta del bien", () => {
    const body = SQL.slice(
      SQL.indexOf("create or replace function pg_temp.restos_ejecutar")
    );
    const blocks = body.split("perform pg_temp.restos_replica(true);").slice(1);
    expect(blocks).toHaveLength(2);
    const deletesOn = blocks.map((b) =>
      [
        ...b
          .slice(0, b.indexOf("perform pg_temp.restos_replica(false);"))
          .matchAll(/delete\s+from\s+public\.(\w+)/g),
      ].map((m) => m[1])
    );
    expect(deletesOn).toEqual([
      ["employee_termination_lines", "employee_terminations"],
      ["asset_events"],
    ]);
    expect(body.split("restos_replica(false)").length - 1).toBe(2);
  });
});

describe("las API de Storage y de Auth", () => {
  const api = "http://127.0.0.1:54321";

  it("los archivos se borran por su ruta exacta, por bucket y en tandas", () => {
    const objects = [
      ...Array.from({ length: STORAGE_BATCH + 3 }, (_, i) => ({
        bucket: "employee-documents",
        ruta: `t/e/contrato/${i}.pdf`,
      })),
      { bucket: "marketing-media", ruta: "t/p/m.png" },
    ];
    const reqs = storageDeleteRequests(api, objects);
    expect(reqs.map((r) => [r.bucket, r.body.prefixes.length])).toEqual([
      ["employee-documents", STORAGE_BATCH],
      ["employee-documents", 3],
      ["marketing-media", 1],
    ]);
    expect(reqs[0].url).toBe(`${api}/storage/v1/object/employee-documents`);
    expect(reqs[2].body.prefixes).toEqual(["t/p/m.png"]);
    expect(storageDeleteRequests(api, [])).toEqual([]);
  });

  it("nunca se borra por la API la cuenta de quien limpia (ni ninguna, si viniera)", () => {
    const other = "22222222-3333-4444-8555-666666666666";
    expect(authUsersToDelete([other], ACTOR)).toEqual({ ok: true, ids: [other] });
    expect(authUsersToDelete([], ACTOR)).toEqual({ ok: true, ids: [] });
    expect(authUsersToDelete(undefined, ACTOR)).toEqual({ ok: true, ids: [] });
    const blocked = authUsersToDelete([other, ACTOR], ACTOR);
    expect(blocked.ok).toBe(false);
    expect(blocked.ok ? "" : blocked.error).toMatch(/no se borra ninguna cuenta/);
    // El script la pide antes de llamar a cualquier API.
    const script = readFileSync("scripts/limpiar-restos-de-pruebas.mjs", "utf8");
    const guard = script.indexOf("authUsersToDelete(result.auth_users, actor)");
    expect(guard).toBeGreaterThan(0);
    expect(guard).toBeLessThan(script.indexOf("storageDeleteRequests(apiUrl"));
    expect(script).toContain("for (const id of accounts.ids)");
    expect(script).not.toContain("for (const id of result.auth_users)");
  });

  it("una cuenta se borra solo por su uuid", () => {
    expect(authDeleteUrl(api, ACTOR)).toBe(`${api}/auth/v1/admin/users/${ACTOR}`);
    for (const bad of ["", "admin@local.test", "../users", `${ACTOR}/factors`])
      expect(() => authDeleteUrl(api, bad), bad).toThrow();
  });
});

describe("lo que se imprime", () => {
  it("lo de la IA simulada, siempre, con lo que hay, sus días y si entra", () => {
    const r = {
      semanas: 1,
      propuestas: 8,
      corridas: 3,
      desde: "2026-10-22",
      hasta: "2026-11-03",
    };
    const off = iaSimuladaLines({ ...r, incluida: false }).join("\n");
    expect(off).toContain(
      "1 semanas con 8 propuestas y 3 corridas, del 2026-10-22 al 2026-11-03."
    );
    expect(off).toContain("toda la IA es simulada");
    expect(off).toContain(`Se quedan. Para sumarlas al lote: ${IA_SIMULADA_FLAG}`);
    const on = iaSimuladaLines({ ...r, incluida: true }).join("\n");
    expect(on).toContain(`Entran en el lote (${IA_SIMULADA_FLAG})`);
    expect(on).toContain("solo si el dueño no generó contenido propio de Marketing");
    expect(iaSimuladaLines({ ...r, hasta: "2026-10-22" }).join("\n")).toContain(
      ", del 2026-10-22."
    );
    expect(iaSimuladaLines(null)).toEqual(["IA simulada: no hay nada."]);
    expect(iaSimuladaLines({ semanas: 0, propuestas: 0, corridas: 0 })).toEqual([
      "IA simulada: no hay nada.",
    ]);
  });

  it("el lote por grupo con sus ids y el motivo de lo que se queda, nunca correos ni teléfonos", () => {
    const lines = summaryLines([
      {
        grupo: "roles",
        tabla: "public.roles",
        id: ACTOR,
        accion: "delete_role",
        detalle: { correo: "x@ci.test" },
      },
      {
        grupo: "se_queda",
        tabla: "public.orders",
        id: "22222222-3333-4444-8555-666666666666",
        accion: "ninguna",
        detalle: { motivo: "lo pidió ana@ejemplo.com al 0991234567" },
      },
    ]).join("\n");
    expect(lines).toContain("roles · public.roles · delete_role: 1");
    expect(lines).toContain(ACTOR);
    expect(lines).toContain("porque lo pidió [correo] al [número]");
    expect(lines).not.toContain("@");
    expect(lines).not.toMatch(/0991234567/);
    expect(summaryLines([])).toEqual(["Nada que limpiar."]);
  });

  it("redact quita correos y números largos de un mensaje del servidor", () => {
    expect(redact("psql: la cuenta pepe@ejemplo.com (0991234567) no existe")).toBe(
      "psql: la cuenta [correo] ([número]) no existe"
    );
  });
});

// D113 (4-nov, revisión visual del 3-nov): lo que la limpieza del lote 2b no
// veía. Cada regla se ata a lo que de verdad escriben las pruebas.
describe("D113: los restos que la limpieza no veía", () => {
  const lote = SQL.slice(
    SQL.indexOf("create or replace function pg_temp.restos_lote()"),
    SQL.indexOf("create or replace function pg_temp.restos_mes_abierto()")
  );
  const body = SQL.slice(
    SQL.indexOf("create or replace function pg_temp.restos_ejecutar")
  );
  const read = (p: string) => readFileSync(p, "utf8");

  it("los eventos de un pedido borrado fuera de la app: «eliminado» sin actor y el pedido ya no está", () => {
    const branch = lote
      .slice(lote.indexOf("select 'pedidos_borrados'"))
      .split("union all")[0];
    expect(branch).toContain("e.event = 'eliminado' and e.actor is null");
    expect(branch).toContain(
      "not exists (select 1 from public.orders o where o.id = e.order_id)"
    );
    // El disparador anota quién borra con auth.uid(): sin sesión (service_role
    // o postgres) queda sin actor.
    expect(read("supabase/migrations/20261013010000_g05b_alertas_de_caja.sql")).toContain(
      "values (old.id, auth.uid(), 'eliminado'"
    );
    expect(body).toMatch(
      /delete from public\.order_events\s+where order_id in \(select l\.id from pg_temp\.restos_a_limpiar\(\) l where l\.grupo = 'pedidos_borrados'\)/
    );
  });

  it("los presupuestos: el de verify:schema §8t y los de junio de 2025 de la e2e, con sus cifras exactas", () => {
    expect(read("scripts/verificar-esquema.mjs")).toContain(
      'kind: "sales", amount: 1234.5, notes: `${TAG} prueba`'
    );
    const spec = read("tests/e2e/finanzas-avanzadas.spec.ts");
    expect(spec).toContain('const month = "2025-06";');
    expect(spec).toContain('input[name="sales"]\').fill("1234.5")');
    expect(spec).toContain('input[name="expenses"]\').fill("300")');
    expect(lote).toContain("b.month = date '2025-06-01' and coalesce(b.notes, '') = ''");
    expect(lote).toContain(
      "(b.kind = 'sales' and b.amount = 1234.50) or (b.kind = 'expenses' and b.amount = 300.00)"
    );
  });

  it("las corridas del recolector: simuladas, mientras existía un canal de prueba y sin cuentas de esa red", () => {
    expect(read("tests/e2e/fuentes.spec.ts")).toContain(
      "const NAME = `Fuente e2e ${STAMP}`;"
    );
    expect(read("scripts/verificar-esquema.mjs")).toContain('name: "Fuente §8x"');
    expect(TEST_PATTERNS.sourceE2e.test(`Fuente e2e ${Date.now()}`)).toBe(true);
    const branch = lote
      .slice(lote.indexOf("select 'marketing', 'public.source_runs'"))
      .split("union all")[0];
    expect(branch).toContain("pg_temp.restos_canal_de_prueba(r.platform, r.started_at)");
    expect(branch).toContain("not exists (select 1 from public.competitors c");
    // La fecha de deleted_rows se valida antes de castear.
    expect(SQL).toMatch(
      /case when coalesce\(d\.row_data->>'created_at', ''\) ~ [^\n]+\n\s+then \(d\.row_data->>'created_at'\)::timestamptz/
    );
  });

  it("las fotos de prueba: menos de 1 KB, con la ruta del panel; el plato y el insumo quedan sin foto", () => {
    expect(SQL).toContain(
      `then (p_meta->>'size')::int < ${TEST_PHOTO_MAX_BYTES} else false end`
    );
    // Lo que suben las pruebas cae debajo; la ruta es la de storagePathFromUrl.
    expect(readFileSync("tests/fixtures/plato-ia.png").length).toBeLessThan(
      TEST_PHOTO_MAX_BYTES
    );
    const png = new RegExp('const PNG = Buffer\\.from\\(\\s*"([A-Za-z0-9+/=]+)"').exec(
      read("tests/e2e/imagenes.spec.ts")
    )?.[1];
    expect(png).toBeTruthy();
    expect(Buffer.from(png ?? "", "base64").length).toBeLessThan(TEST_PHOTO_MAX_BYTES);
    // La misma ruta que storagePathFromUrl (lib/menu-images.ts), sin la barra escapada.
    expect(read("lib/menu-images.ts")).toContain(
      String.raw`/^(platos|ingredientes)\/[0-9a-f-]{36}\.(webp|jpg|png)$/`
    );
    expect(SQL).toContain(
      String.raw`'^(platos|ingredientes)/[0-9a-f-]{36}\.(webp|jpg|png)$'`
    );
    for (const table of ["menu_items", "inventory_items"])
      expect(body).toContain(`update public.${table} set image_url = null`);
    expect(lote).toContain("select 'fotos', 'storage.objects', o.id, 'borrar_por_api'");
  });

  it("el correo de privacidad de prueba, el mismo que ponen las pruebas, queda vacío", () => {
    expect(read("scripts/verificar-esquema.mjs")).toContain(
      'privacy_email: "privacidad@ci.test"'
    );
    expect(read("tests/e2e/avisos-push.spec.ts")).toContain(
      'setContact("privacidad@ci.test")'
    );
    expect(lote).toContain("where b.privacy_email = 'privacidad@ci.test'");
    expect(body).toContain("update public.business_profile set privacy_email = null");
  });

  it("la dirección del emisor y el libro de inventario se quedan: se listan, nunca se tocan", () => {
    for (const table of [
      "sri_issuer_settings",
      "sri_establishments",
      "inventory_movements",
    ]) {
      const branches = lote
        .split(/\n\s*union all\n/)
        .filter((b) => b.includes(`'public.${table}'`));
      expect(branches, table).toHaveLength(1);
      expect(branches[0], table).toContain("select 'se_queda'");
      expect(SQL, table).not.toMatch(
        new RegExp(String.raw`(delete\s+from|update)\s+public\.${table}\b`, "i")
      );
    }
    // Los apellidos que escribe verify:schema.
    const verify = read("scripts/verificar-esquema.mjs");
    expect(verify).toContain("head_office_address: `${TAG} matriz`");
    expect(verify).toContain('code: "001", address: `${TAG} local`');
  });

  it("la lista imprime hasta MAX_IDS_LISTED ids por grupo y dice cuántos más", () => {
    const rows = Array.from({ length: MAX_IDS_LISTED + 5 }, (_, i) => ({
      grupo: "pedidos_borrados",
      tabla: "public.order_events",
      id: `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`,
      accion: "borrar",
      detalle: { eventos: 2 },
    }));
    const lines = summaryLines(rows);
    expect(lines[0]).toBe(
      `pedidos_borrados · public.order_events · borrar: ${MAX_IDS_LISTED + 5}`
    );
    expect(lines[1].split(", ")).toHaveLength(MAX_IDS_LISTED);
    expect(lines[1]).toMatch(/ … y 5 más$/);
  });
});
