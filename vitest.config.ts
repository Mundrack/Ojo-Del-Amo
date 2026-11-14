import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

// Pruebas unitarias de los módulos puros (lib/*). Las de integración contra la
// base viven en scripts/verificar-esquema.mjs y las de extremo a extremo en
// tests/e2e (Playwright).
export default defineConfig({
  resolve: {
    alias: { "@": fileURLToPath(new URL(".", import.meta.url)) },
  },
  test: {
    include: ["tests/unit/**/*.test.ts"],
    environment: "node",
    clearMocks: true,
    // B4.2 del plan de cierre: la cobertura de lo puro (lib/), con
    // `npm run test:coverage`. La lógica de dinero, stock y permisos vive en
    // SQL y la cubren verify:schema y scripts/sql, no esta cifra. B9.4: el
    // umbral, un punto por debajo de lo medido el 25-oct-2026 (65,9 %
    // sentencias, 67,3 % ramas, 65,2 % funciones, 66,7 % líneas): baja la
    // cobertura y `test:coverage` falla; si sube, se sube el umbral.
    coverage: {
      provider: "v8",
      include: ["lib/**/*.ts"],
      exclude: ["lib/database.types.ts", "lib/**/*.d.ts"],
      reporter: ["text-summary", "json-summary"],
      reportsDirectory: "coverage",
      thresholds: { statements: 65, branches: 66, functions: 64, lines: 65 },
    },
  },
});
