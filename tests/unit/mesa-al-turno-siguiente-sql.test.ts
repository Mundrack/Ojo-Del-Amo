import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  collectFunctionEvents,
  functionHistory,
} from "../../scripts/sql-vigente-pure.mjs";
import { auditDetailParts } from "@/lib/audit-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D93 (3-nov; F-259, respuesta 4 del dueño del 30-oct): la mesa sin cobrar
 * pasa al turno siguiente y la cobra quien la cobre. La migración
 * 20261030100000 suma la interna `cash_open_tab_ids` (la regla de
 * `cash_open_tabs` v2, con los ids), deja `cash_open_tabs` como su cuenta, y
 * copia `submit_cash_count` sin el bloqueo por pedidos sin cobrar y
 * `cash_close` con el aviso y la bitácora, y nada más. Esta prueba no
 * necesita base: lee las migraciones, los textos y las dos pantallas. Lo que
 * hacen en la base lo prueba `scripts/sql/verificar-mesa-al-turno-siguiente.sql`.
 */
const NEW = "20261030100000_mesa_al_turno_siguiente.sql";
const COUNT_BEFORE = "20261013010000_g05b_alertas_de_caja.sql";
const CLOSE_BEFORE = "20261027230000_retiros_del_turno_y_fondo.sql";
const TABS_BEFORE = "20261027170000_forma_de_pago_y_turno.sql";

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end < 0 ? undefined : end);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** La versión anterior con los reemplazos (cada uno una vez), en código normalizado. */
function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(out.split(code(from)).length - 1, from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

/** Los permisos de una función en una migración: sus `revoke` y `grant`, en orden. */
function grantsIn(file: string, name: string, signature: string): string[] {
  const head = `function public.${name}(${signature})`;
  return migrationText(file)
    .split("\n")
    .filter((l) => /^(revoke|grant) /.test(l) && l.includes(head));
}

/** Las migraciones que definen la función, en orden. */
function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

const events = collectFunctionEvents(
  migrationFiles.map((file) => ({ file, sql: migrationText(file) }))
);

/** El comentario vigente de la función. */
function commentOf(name: string): { file: string; text: string } | undefined {
  const [fn] = functionHistory(events, name);
  return fn.extras.findLast((e) => e.kind === "comment");
}

describe("submit_cash_count v3: cierra con pedidos sin cobrar (D93)", () => {
  it("la vigente es la de la migración nueva, y la anterior la de G05b", () => {
    expect(definitions("submit_cash_count").slice(-2)).toEqual([COUNT_BEFORE, NEW]);
    expect(code(latestFunctionBody("submit_cash_count"))).toBe(
      code(bodyIn(NEW, "submit_cash_count"))
    );
  });

  it("es la anterior sin el bloqueo por pedidos sin cobrar, y nada más", () => {
    expect(code(bodyIn(NEW, "submit_cash_count"))).toBe(
      apply(bodyIn(COUNT_BEFORE, "submit_cash_count"), [
        [
          `if public.cash_open_tabs(v_session.id) > 0 then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Tienes pedidos sin cobrar ni cancelar: ciérralos antes de contar la caja.');
  end if; if exists`,
          "if exists",
        ],
      ])
    );
    // El movimiento esperando autorización sigue frenando el conteo.
    expect(code(bodyIn(NEW, "submit_cash_count"))).toContain(
      "'message', 'Hay un movimiento esperando autorización.'"
    );
  });

  it("los permisos siguen iguales y el comentario dice D93", () => {
    expect(grantsIn(NEW, "submit_cash_count", "jsonb")).toEqual(
      grantsIn(COUNT_BEFORE, "submit_cash_count", "jsonb")
    );
    const comment = commentOf("submit_cash_count");
    expect(comment?.file).toBe(NEW);
    expect(comment?.text).toContain("Desde D93 (F-259)");
  });
});

describe("cash_close v4: dice y anota los pedidos que pasan (D93)", () => {
  it("la vigente es la de la migración nueva, y la anterior la de F-137", () => {
    expect(definitions("cash_close").slice(-2)).toEqual([CLOSE_BEFORE, NEW]);
  });

  it("es la anterior con la lista, la bitácora y la respuesta, y nada más", () => {
    expect(code(bodyIn(NEW, "cash_close"))).toBe(
      apply(bodyIn(CLOSE_BEFORE, "cash_close"), [
        ["declare v_status", "declare c_tab_ids_max constant int := 20; v_status"],
        ["v_review boolean; begin", "v_review boolean; v_tabs uuid[]; begin"],
        [
          "end if; v_expected := round(public.cash_expected(p_session), 2);",
          "end if; v_tabs := public.cash_open_tab_ids(p_session); v_expected := round(public.cash_expected(p_session), 2);",
        ],
        [
          "'float_gap', v_gap));",
          "'float_gap', v_gap, 'open_tabs', cardinality(v_tabs), 'open_tab_ids', to_jsonb(v_tabs[1:c_tab_ids_max])));",
        ],
        [
          "'closed', true, 'difference', v_diff, 'needs_review', v_review);",
          "'closed', true, 'difference', v_diff, 'needs_review', v_review, 'open_tabs', cardinality(v_tabs));",
        ],
      ])
    );
  });

  it("la lista va a la bitácora con un tope que cabe en audit_log (2000 bytes)", () => {
    // 20 ids ocupan 936 bytes en la base local (pg_column_size); 47 ya no caben.
    expect(code(bodyIn(NEW, "cash_close"))).toContain(
      "c_tab_ids_max constant int := 20;"
    );
  });

  it("los permisos siguen iguales (interna) y el comentario dice D93", () => {
    expect(grantsIn(NEW, "cash_close", "uuid, numeric, boolean")).toEqual(
      grantsIn(CLOSE_BEFORE, "cash_close", "uuid, numeric, boolean")
    );
    expect(grantsIn(NEW, "cash_close", "uuid, numeric, boolean")).toEqual([
      "revoke all on function public.cash_close(uuid, numeric, boolean) from public, anon, authenticated;",
    ]);
    expect(commentOf("cash_close")?.text).toContain("Desde D93 (F-259)");
  });
});

describe("la regla de los pedidos que pasan vive en un solo lugar (D93)", () => {
  it("cash_open_tab_ids es la regla de cash_open_tabs v2, con los ids", () => {
    expect(code(bodyIn(NEW, "cash_open_tab_ids"))).toBe(
      apply(bodyIn(TABS_BEFORE, "cash_open_tabs"), [
        [
          "function public.cash_open_tabs(p_session uuid) returns int",
          "function public.cash_open_tab_ids(p_session uuid) returns uuid[]",
        ],
        [
          "select count(*)::int from",
          "select coalesce(array_agg(o.id order by o.created_at, o.id), '{}'::uuid[]) from",
        ],
      ])
    );
  });

  it("cash_open_tab_ids es interna, con security definer y search_path fijo", () => {
    expect(bodyIn(NEW, "cash_open_tab_ids")).toMatch(
      /\bstable security definer\s+set search_path = public\s+as \$\$/
    );
    expect(grantsIn(NEW, "cash_open_tab_ids", "uuid")).toEqual([
      "revoke all on function public.cash_open_tab_ids(uuid) from public, anon, authenticated;",
    ]);
    const list = JSON.parse(readFileSync("scripts/funciones-publicas.json", "utf8")) as {
      funciones: Record<string, { roles: string[] }>;
    };
    expect(list.funciones["cash_open_tab_ids(p_session uuid)"]?.roles).toEqual([]);
  });

  it("cash_open_tabs v3 es la cuenta de esa lista, con los permisos de antes", () => {
    expect(code(latestFunctionBody("cash_open_tabs"))).toBe(
      code(`create or replace function public.cash_open_tabs(p_session uuid)
returns int
language sql stable security definer
set search_path = public
as $$
  select cardinality(public.cash_open_tab_ids(p_session));
$$;`)
    );
    expect(grantsIn(NEW, "cash_open_tabs", "uuid")).toEqual(
      grantsIn(TABS_BEFORE, "cash_open_tabs", "uuid")
    );
  });
});

type Tree = { [key: string]: string | Tree };
const read = (locale: string): Tree =>
  JSON.parse(readFileSync(`messages/${locale}.json`, "utf8")) as Tree;
const cashText = (tree: Tree, key: string): string => {
  const cash = ((tree.admin as Tree).management as Tree).cash as Tree;
  return cash[key] as string;
};
const KEYS = ["open_tabs", "closed_blind_tabs", "force_closed_tabs"];

describe("los textos de la caja (D93)", () => {
  const es = read("es");
  const en = read("en");

  it("el aviso ya no manda a cerrar los pedidos: dice que pasan al turno siguiente", () => {
    expect(cashText(es, "open_tabs")).not.toContain("Ciérralos");
    expect(cashText(es, "open_tabs")).toContain("pasan al turno siguiente");
    expect(cashText(en, "open_tabs")).not.toContain("Close them");
    for (const key of KEYS) {
      expect(cashText(es, key), key).toContain("{count}");
      expect(cashText(en, key), key).toContain("{count}");
    }
    // Sin pedidos que pasan, el aviso del cierre es el de antes (caja.spec.ts).
    expect(cashText(es, "closed_blind")).toBe(
      "Turno cerrado. El dueño o contabilidad revisan el cuadre."
    );
  });

  it("los otros cinco idiomas llevan el inglés, anotado como copia_en", () => {
    for (const locale of ["de", "fr", "it", "pt", "zh"]) {
      const pending = JSON.parse(
        readFileSync(`messages/pendientes/${locale}.json`, "utf8")
      ) as Record<string, string>;
      for (const key of KEYS) {
        expect(cashText(read(locale), key), `${locale} ${key}`).toBe(cashText(en, key));
        expect(pending[`admin.management.cash.${key}`], `${locale} ${key}`).toBe(
          "copia_en"
        );
      }
    }
  });

  it("la bitácora del cierre dice cuántos pedidos pasaron (propio o forzado)", () => {
    const part = [{ key: "audit.tabs_carried_over", values: { count: "2" } }];
    const closed = { difference: 0, needs_review: false, float_gap: null, open_tabs: 2 };
    expect(auditDetailParts("cash.session_closed", closed)).toContainEqual(part);
    expect(auditDetailParts("cash.session_forced", closed)).toContainEqual(part);
    // Sin pedidos que pasen, o en otra acción, no se dice nada.
    expect(
      auditDetailParts("cash.session_closed", { ...closed, open_tabs: 0 })
    ).not.toContainEqual([{ key: "audit.tabs_carried_over", values: { count: "0" } }]);
    expect(auditDetailParts("cash.session_opened", closed)).toEqual([]);
    const audit = ((es.admin as Tree).management as Tree).audit as Tree;
    expect(audit.tabs_carried_over).toContain("{count}");
    for (const locale of ["de", "fr", "it", "pt", "zh"]) {
      const pending = JSON.parse(
        readFileSync(`messages/pendientes/${locale}.json`, "utf8")
      ) as Record<string, string>;
      expect(pending["admin.management.audit.tabs_carried_over"], locale).toBe(
        "copia_en"
      );
    }
  });

  it("las pantallas usan lo que responde la base (open_tabs)", () => {
    const shift = readFileSync("components/admin/cash/ShiftView.tsx", "utf8");
    expect(shift).toContain('t("closed_blind_tabs", { count: r.open_tabs })');
    expect(shift).toContain('t("open_tabs", { count: shift.open_tabs })');
    const sessions = readFileSync("components/admin/cash/SessionsPanel.tsx", "utf8");
    expect(sessions).toContain('t("force_closed_tabs", { count: tabs })');
  });
});
