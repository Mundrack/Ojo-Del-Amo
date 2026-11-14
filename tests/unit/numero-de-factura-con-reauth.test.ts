import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D130 (5-nov): fijar o cambiar el código o un secuencial de un punto de
 * emisión pide la reautenticación fuerte y un motivo cuando la cuenta tiene
 * una app autenticadora, como el régimen (save_legal_entity) y la categoría
 * de IVA (save_menu_item_tax). Contra la base lo prueba
 * verificar-sri-s15.sql §11 (sin la migración falla §11a: guardaba sin
 * reautenticar); aquí, que la v3 es la v2 con ese bloque y que el panel abre
 * el cuadro.
 */
const FILE = "20261105140000_numero_de_factura_con_reauth.sql";
const BEFORE = "20261029320000_facturacion_emisor_produccion_y_tarifas.sql";
const NAME = "save_sri_emission_point";

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(text: string): string {
  return text
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** El cuerpo de la función en una migración, hasta su `end $$;`. */
function bodyIn(file: string): string {
  const text = migrationText(file);
  const start = text.lastIndexOf(`create or replace function public.${NAME}(`);
  return text.slice(start, text.indexOf("end $$;", start) + "end $$;".length);
}

describe("D130: el número de las facturas pide la reautenticación", () => {
  const v3 = code(bodyIn(FILE));

  it("la vigente es la de la migración nueva y la anterior, la v2 de D77", () => {
    const chain = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    expect(chain.slice(-2)).toEqual([BEFORE, FILE]);
    expect(code(latestFunctionBody(NAME))).toContain(v3.slice(0, 200));
  });

  it("con una app autenticadora y un cambio, pide recent_strong_auth y el motivo, como el régimen", () => {
    expect(v3).toContain(
      "if v_changed and exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') then"
    );
    expect(v3).toContain(
      "if v_reason = '' or not public.recent_strong_auth() then return public.reauth_required();"
    );
    // La primera vez (los cuatro puntos no existen) también es un cambio.
    expect(v3).toContain("v_changed := v_changed or v_points < 4;");
    // El que ya emitió sigue sin cambiar (D77), antes de pedir nada.
    expect(v3.indexOf("ya emitió comprobantes")).toBeLessThan(
      v3.indexOf("public.recent_strong_auth()")
    );
  });

  it("es la v2 con el bloque de D130 y el motivo en la bitácora, y nada más", () => {
    const v2 = code(bodyIn(BEFORE));
    const without = v3
      .replace(
        code(`  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason   text := btrim(coalesce(p->>'reason', ''));
  v_changed  boolean := false;
  v_points   int := 0;
`),
        ""
      )
      // El bloque nuevo va al final del bucle que revisa los puntos y después de él.
      .replace(
        / v_points := v_points \+ 1; v_changed := .*?end if; end if;/,
        " end loop;"
      )
      .replace(", 'changed', v_changed, 'reason', nullif(v_reason, '')", "");
    expect(without.replace(/\s+/g, " ")).toBe(v2.replace(/\s+/g, " "));
  });

  it("Configuración → Facturación abre el cuadro fuera del formulario", () => {
    const form = readFileSync(
      "components/admin/config/billing/EmissionPointForm.tsx",
      "utf8"
    );
    expect(form).toMatch(/handled: needsStrongAuth/);
    expect(form).toMatch(
      /saveSriEmissionPointStrong\(\{ \.\.\.pending, reason \}, credentials\)/
    );
    expect(form.indexOf("</form>")).toBeLessThan(form.indexOf("<StrongAuthDialog"));
  });
});
