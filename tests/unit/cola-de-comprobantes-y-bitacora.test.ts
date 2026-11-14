import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * F-373 y F-346 b (migración 20261030135000; D97): la cola de comprobantes la
 * marca solo `mark_receipts_removed` (con bitácora) y nadie la escribe por la
 * API; `config.setting_changed` guarda el antes y el después; la conservación
 * cuenta las reservas; y la tarea de clientes frecuentes no escribe su plazo a
 * mano. Lo que hacen lo prueba `scripts/sql/verificar-cola-y-ajustes-con-bitacora.sql`
 * §2 a §4; esto cuida la forma de la migración y que cada función redefinida
 * sea la anterior con su cambio, y nada más.
 */
const FILE = "20261030135000_cola_de_comprobantes_por_rpc_y_bitacora_con_valores.sql";
const SQL = migrationText(FILE);
const RETENTION_V15 = "20261029240000_conservacion_diaria_del_contacto.sql";
const CATALOG_V12 = RETENTION_V15;
const SERVICE = readFileSync("lib/services/retention.ts", "utf8");
const LOCALES = ["es", "en", "de", "fr", "it", "pt", "zh"] as const;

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

/** Cuántas veces aparece un texto en otro. */
function count(text: string, part: string): number {
  return text.split(part).length - 1;
}

/** La migración que definía la función justo antes de esta. */
function previousDefinition(name: string): string | undefined {
  return migrationFiles
    .filter((f) => f < FILE)
    .filter((f) =>
      migrationText(f).includes(`create or replace function public.${name}(`)
    )
    .at(-1);
}

describe("la cola de comprobantes solo por la base (F-373)", () => {
  it("nadie la escribe por la API y el dueño solo la lee", () => {
    expect(SQL).toContain(
      "revoke insert, update, delete on table public.receipt_cleanup_queue from public, anon, authenticated;"
    );
    expect(SQL).toContain(
      'drop policy if exists "receipt_cleanup_admin_all" on public.receipt_cleanup_queue;'
    );
    expect(code(SQL)).toContain(
      "create policy receipt_cleanup_admin_select on public.receipt_cleanup_queue for select to authenticated using ((select public.is_admin()));"
    );
  });

  it("mark_receipts_removed: solo el dueño, valida antes de tocar, deja la bitácora y la ejecuta authenticated", () => {
    const fn = code(latestFunctionBody("mark_receipts_removed"));
    expect(fn).toContain("security definer set search_path = public");
    const admin = fn.indexOf("if not public.is_admin() then");
    const validate = fn.indexOf(
      "if p_ids is null or cardinality(p_ids) not between 1 and c_max or array_position(p_ids, null) is not null then"
    );
    const update = fn.indexOf(
      "update public.receipt_cleanup_queue set processed_at = now()"
    );
    const audit = fn.indexOf("perform public.log_audit('data.receipts_removed'");
    expect(admin).toBeGreaterThan(0);
    expect(validate).toBeGreaterThan(admin);
    expect(update).toBeGreaterThan(validate);
    expect(audit).toBeGreaterThan(update);
    expect(fn).toContain("c_max constant int := 200;");
    expect(SQL).toContain(
      "revoke all on function public.mark_receipts_removed(bigint[]) from public, anon, authenticated;"
    );
    expect(SQL).toContain(
      "grant execute on function public.mark_receipts_removed(bigint[]) to authenticated;"
    );
  });

  it("el panel la marca por la RPC, revisa error y ok, y no escribe la tabla", () => {
    expect(SERVICE).not.toContain('.from("receipt_cleanup_queue")');
    expect(SERVICE).toContain('supabase.rpc("mark_receipts_removed"');
    expect(SERVICE).toContain("if (markError) return");
    expect(SERVICE).toContain("if (!marked?.ok) return");
  });

  it("la acción está en la bitácora con su texto en los 7 idiomas", () => {
    expect(AUDIT_ACTIONS).toContain("data.receipts_removed");
    for (const l of LOCALES) {
      const messages = JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as {
        admin: { management: { audit: { actions: { data: Record<string, string> } } } };
      };
      expect(
        messages.admin.management.audit.actions.data.receipts_removed,
        l
      ).toBeTruthy();
    }
  });
});

describe("config.setting_changed con el antes y el después (F-373)", () => {
  it("audit_app_setting v2 guarda from y to, enmascara el correo de avisos y corta lo largo", () => {
    expect(previousDefinition("audit_app_setting")).toBe(
      "20261012120000_g01_bitacora.sql"
    );
    const v1 = code(bodyIn("20261012120000_g01_bitacora.sql", "audit_app_setting"));
    const v2 = code(latestFunctionBody("audit_app_setting"));
    expect(v1).toContain("'app_setting', new.key, '{}'::jsonb");
    expect(v2).not.toContain("'{}'::jsonb");
    expect(v2).toContain(
      "perform public.log_audit('config.setting_changed', 'app_setting', new.key, jsonb_build_object('from', v_from, 'to', v_to));"
    );
    expect(v2).toContain("c_masked_keys constant text[] := array['ai_notify_email'];");
    expect(v2).toContain("c_max_chars constant int := 600;");
    // La regla de cuándo se anota no cambia.
    expect(v2).toContain(
      "if tg_op = 'INSERT' or new.value is distinct from old.value then"
    );
  });
});

describe("run_scheduled_retention v16 y automation_catalog v13 (F-373, F-346 b)", () => {
  it("la columna nueva nace nula, con su CHECK", () => {
    expect(code(SQL)).toContain(
      "alter table public.retention_runs add column if not exists reservations_anonymized integer constraint retention_runs_reservations_anonymized_check check (reservations_anonymized >= 0);"
    );
  });

  it("run_scheduled_retention es la v15 con la cuenta de las reservas en la fila y en el JSON, y nada más", () => {
    expect(previousDefinition("run_scheduled_retention")).toBe(RETENTION_V15);
    const v15 = code(bodyIn(RETENTION_V15, "run_scheduled_retention"));
    const n = "coalesce(array_length(v_res_ids, 1), 0)";
    const changes = [
      [
        "allergen_profiles_deleted = v_allergens where id = v_run_id;",
        `allergen_profiles_deleted = v_allergens, reservations_anonymized = ${n} where id = v_run_id;`,
      ],
      [
        "'allergen_profiles_deleted', v_allergens);",
        `'allergen_profiles_deleted', v_allergens, 'reservations_anonymized', ${n});`,
      ],
    ] as const;
    let expected = v15;
    for (const [from, to] of changes) {
      expect(count(v15, from), from).toBe(1);
      expected = expected.replace(from, () => to);
    }
    expect(code(latestFunctionBody("run_scheduled_retention"))).toBe(expected);
  });

  it("automation_catalog es la v12 con solo la descripción de loyalty-unlink-daily, sin el plazo escrito", () => {
    expect(previousDefinition("automation_catalog")).toBe(CATALOG_V12);
    const v12 = code(bodyIn(CATALOG_V12, "automation_catalog"));
    const before =
      "'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses y borra el nombre y la cédula de quien no pidió en ese tiempo.'";
    const after =
      "'Desvincula del programa de clientes frecuentes los pedidos que pasaron el plazo del programa (Configuración → Marketing) y borra el nombre y la cédula de quien no pidió en ese tiempo.'";
    expect(count(v12, before)).toBe(1);
    expect(code(latestFunctionBody("automation_catalog"))).toBe(
      v12.replace(before, () => after)
    );
  });

  it("las tres funciones redefinidas siguen internas", () => {
    for (const sig of [
      "run_scheduled_retention(text, int, int)",
      "automation_catalog()",
      "audit_app_setting()",
    ]) {
      expect(SQL).toContain(
        `revoke all on function public.${sig} from public, anon, authenticated;`
      );
    }
  });
});
