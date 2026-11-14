import { readFileSync } from "node:fs";
import nextCoreWebVitals from "eslint-config-next/core-web-vitals";
import nextTypescript from "eslint-config-next/typescript";

// Configuración plana de ESLint 9 con las reglas oficiales de Next.js
// (core-web-vitals + TypeScript). Desde Next 16 (H06) `eslint-config-next`
// ya es una configuración plana y se importa directo, sin FlatCompat.
// Se ejecuta con `npm run lint`.

// Componentes y módulos de 300 líneas como máximo (CLAUDE.md, H04). Los que
// hoy pasan el límite están en una lista que solo puede achicarse.
const MAX_LINES = 300;
const maxLinesExceptions = JSON.parse(
  readFileSync(new URL("./scripts/excepciones-max-lines.json", import.meta.url), "utf8")
).files;

const eslintConfig = [
  {
    ignores: [
      ".next/**",
      "node_modules/**",
      "out/**",
      "coverage/**",
      "playwright-report/**",
      "test-results/**",
      "next-env.d.ts",
      "lib/database.types.ts",
      // Edge Functions (Deno): las revisa `deno check` al publicarlas.
      "supabase/functions/**",
      // Runtime de ONNX copiado por scripts/copiar-ort.mjs (H10): código ajeno y minificado.
      "public/ort/**",
      // Decodificador Draco copiado por scripts/copiar-draco.mjs (H29): ídem.
      "public/draco/**",
      // Worker de MapLibre copiado por scripts/copiar-maplibre.mjs (fase 2, fila 1.6): ídem.
      "public/maplibre/**",
      // Copias de trabajo aisladas de los agentes de Claude Code (git worktree).
      ".claude/**",
    ],
  },
  ...nextCoreWebVitals,
  ...nextTypescript,
  {
    rules: {
      // Reglas del estándar del proyecto (docs/00): sin `any`, sin variables
      // muertas salvo las que empiezan por "_".
      "@typescript-eslint/no-explicit-any": "error",
      "@typescript-eslint/no-unused-vars": [
        "error",
        { argsIgnorePattern: "^_", varsIgnorePattern: "^_", caughtErrors: "none" },
      ],
      // Reglas nuevas de react-hooks 7 que trae Next 16 (H06). El código que ya
      // existía tenía 17 casos (casi todos leen window/localStorage al montar);
      // quedan como aviso y `npm run lint` no acepta más de los que quedan
      // (--max-warnings, 2 desde el 29-oct-2026). Cada archivo se corrige al
      // partirlo (regla del boy scout de docs/21) y el tope se baja.
      "react-hooks/set-state-in-effect": "warn",
      "react-hooks/refs": "warn",
      "react-hooks/purity": "warn",
    },
  },
  {
    // Los errores pasan por lib/log.ts (sin datos personales, listo para
    // Sentry); nada escribe en la consola por su cuenta (H06d, rutas-errores-15).
    files: ["app/**/*.{ts,tsx}", "components/**/*.{ts,tsx}", "lib/**/*.{ts,tsx}"],
    rules: { "no-console": "error" },
  },
  {
    files: ["lib/log.ts", "lib/site.ts"],
    rules: { "no-console": "off" },
  },
  {
    files: ["app/**/*.{ts,tsx}", "components/**/*.{ts,tsx}", "lib/**/*.{ts,tsx}"],
    rules: { "max-lines": ["error", { max: MAX_LINES }] },
  },
  // Sin excepciones la lista queda vacía y ESLint no admite `files: []`.
  ...(maxLinesExceptions.length > 0
    ? [{ files: maxLinesExceptions, rules: { "max-lines": "off" } }]
    : []),
];

export default eslintConfig;
