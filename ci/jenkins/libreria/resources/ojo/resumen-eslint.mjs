// Resumen legible del resultado de ESLint en JSON: archivos revisados, errores
// y advertencias, los errores con su línea y las reglas que más saltan.
// Uso: node resumen-eslint.mjs <eslint.json>
import { existsSync, readFileSync } from "node:fs";

const archivo = process.argv[2];
if (!archivo || !existsSync(archivo)) {
  console.log("ESLint: no dejó resultado (revisa la consola).");
  process.exit(0);
}

const resultados = JSON.parse(readFileSync(archivo, "utf8"));
const raiz = `${process.cwd()}/`;
const reglas = new Map();
const errores = [];
let totalErrores = 0;
let totalAdvertencias = 0;
for (const r of resultados) {
  totalErrores += r.errorCount;
  totalAdvertencias += r.warningCount;
  for (const m of r.messages) {
    const regla = m.ruleId ?? "sin regla";
    reglas.set(regla, (reglas.get(regla) ?? 0) + 1);
    if (m.severity === 2 && errores.length < 20) {
      errores.push(`  ${r.filePath.replace(raiz, "")}:${m.line} ${regla}: ${m.message}`);
    }
  }
}

console.log(
  `ESLint: ${resultados.length} archivos revisados, ${totalErrores} errores, ` +
    `${totalAdvertencias} advertencias (máximo permitido: 5).`
);
if (errores.length) console.log(errores.join("\n"));
const masFrecuentes = [...reglas.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5);
if (masFrecuentes.length) {
  console.log(
    `Reglas que más saltan: ${masFrecuentes.map(([r, n]) => `${r} (${n})`).join(", ")}`
  );
}
