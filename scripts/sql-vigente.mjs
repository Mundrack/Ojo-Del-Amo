// `npm run sql:vigente -- <función>`: imprime la versión vigente de una
// función SQL según supabase/migrations (docs/40 §2, mejora 1), con la
// migración y la línea de donde sale y los permisos que la siguen alcanzando.
// `--historial` lista todas sus versiones sin el cuerpo; `--lista`, todas las
// funciones vigentes. Solo lee el repositorio: no se conecta a ninguna base.
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import {
  collectFunctionEvents,
  currentFunctions,
  functionHistory,
  similarNames,
} from "./sql-vigente-pure.mjs";

const DIR = "supabase/migrations";
const OPTIONS = ["--historial", "--lista"];
const where = (event) => `${event.file}:${event.line}`;

const args = process.argv.slice(2);
const flags = new Set(args.filter((a) => a.startsWith("--")));
const [name] = args.filter((a) => !a.startsWith("--"));
if ([...flags].some((f) => !OPTIONS.includes(f)) || (!name && !flags.has("--lista"))) {
  console.error("Uso: npm run sql:vigente -- <función> [--historial]");
  console.error("     npm run sql:vigente -- --lista");
  process.exit(1);
}

const events = collectFunctionEvents(
  readdirSync(DIR)
    .filter((f) => f.endsWith(".sql"))
    .sort()
    .map((f) => ({ file: `${DIR}/${f}`, sql: readFileSync(join(DIR, f), "utf8") }))
);

if (flags.has("--lista")) {
  for (const sig of currentFunctions(events))
    console.log(`${sig.key}  ←  ${where(sig.definition)}`);
  process.exit(0);
}

const history = functionHistory(events, name);
if (history.length === 0) {
  const similar = similarNames(events, name);
  console.error(`Ninguna migración define la función «${name}».`);
  if (similar.length > 0) console.error(`Parecidas: ${similar.join(", ")}`);
  process.exit(1);
}

for (const sig of history) {
  const count = sig.versions.length;
  console.log(`── ${sig.key} · ${count} ${count === 1 ? "versión" : "versiones"}`);
  if (flags.has("--historial")) {
    for (const step of sig.timeline) {
      console.log(`   ${step.kind === "drop" ? "borrada " : "definida"}  ${where(step)}`);
    }
  }
  if (!sig.definition) {
    console.log(`   Borrada en ${where(sig.dropped)}.\n`);
    continue;
  }
  if (flags.has("--historial")) {
    console.log("");
    continue;
  }
  console.log(`-- vigente: ${where(sig.definition)}\n${sig.definition.text}\n`);
  if (sig.extras.length === 0) continue;
  console.log("-- permisos, comentarios y ajustes que la siguen alcanzando:");
  for (const extra of sig.extras) console.log(`-- ${where(extra)}\n${extra.text}`);
  console.log("");
}
