import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  OFFLINE_FLAG,
  offlineAllowed,
  offlineFailure,
} from "../../scripts/auditar-dependencias-pure.mjs";

/**
 * F-361 (D107.8): `npm run check` corre la auditoría de dependencias con
 * `--sin-red-avisa`. Sin red avisa y sale 0; cualquier otro fallo de npm
 * sigue fallando cerrado, y la CI la corre sin la bandera.
 */

/** Lo que escribió `npm audit --json` sin red el 4-nov (registro inalcanzable). */
const ECONNREFUSED = {
  message:
    "request to http://127.0.0.1:9/-/npm/v1/security/audits/quick failed, reason: connect ECONNREFUSED 127.0.0.1:9",
  error: { summary: "", detail: "" },
};
const BULK = "https://registry.npmjs.org/-/npm/v1/security/advisories/bulk";
const failed = (reason: string) => ({
  message: `request to ${BULK} failed, reason: ${reason}`,
  error: { summary: "", detail: "" },
});

describe("cuándo la auditoría falla solo por la red", () => {
  it("el fallo real de npm sin red, y los demás errores de conexión", () => {
    expect(offlineFailure(ECONNREFUSED)).toBe(true);
    expect(offlineFailure(failed("getaddrinfo ENOTFOUND registry.npmjs.org"))).toBe(true);
    expect(offlineFailure(failed("getaddrinfo EAI_AGAIN registry.npmjs.org"))).toBe(true);
    expect(offlineFailure(failed("connect ETIMEDOUT 104.16.0.35:443"))).toBe(true);
    expect(offlineFailure(failed("read ECONNRESET"))).toBe(true);
    expect(offlineFailure(failed("connect ENETUNREACH 104.16.0.35:443"))).toBe(true);
    expect(
      offlineFailure({ message: `network timeout at: ${BULK}`, error: { summary: "" } })
    ).toBe(true);
  });

  it("un reporte válido, nada, un error del registro u otro error no son falta de red", () => {
    expect(
      offlineFailure({
        auditReportVersion: 2,
        vulnerabilities: {},
        metadata: { vulnerabilities: { high: 0, critical: 0 } },
      })
    ).toBe(false);
    expect(offlineFailure(null)).toBe(false);
    expect(offlineFailure(undefined)).toBe(false);
    expect(
      offlineFailure({
        message: `503 Service Unavailable - POST ${BULK}`,
        statusCode: 503,
        error: { summary: "" },
      })
    ).toBe(false);
    expect(offlineFailure(failed("certificate has expired"))).toBe(false);
    expect(offlineFailure({ message: "ECONNREFUSED", error: {} })).toBe(false);
  });
});

describe("la bandera de npm run check", () => {
  it("se lee de los argumentos", () => {
    expect(OFFLINE_FLAG).toBe("--sin-red-avisa");
    expect(offlineAllowed(["--sin-red-avisa"])).toBe(true);
    expect(offlineAllowed([])).toBe(false);
  });

  it("check la usa y la CI no", () => {
    const pkg = JSON.parse(readFileSync("package.json", "utf8")) as {
      scripts: Record<string, string>;
    };
    expect(pkg.scripts["audit:deps:check"]).toBe(
      `node scripts/auditar-dependencias.mjs ${OFFLINE_FLAG}`
    );
    expect(pkg.scripts.check).toContain("npm run audit:deps:check");
    expect(pkg.scripts["audit:deps"]).not.toContain(OFFLINE_FLAG);
    const ci = readFileSync(".github/workflows/ci.yml", "utf8");
    expect(ci).toMatch(/run: node scripts\/auditar-dependencias\.mjs\r?$/m);
  });
});
