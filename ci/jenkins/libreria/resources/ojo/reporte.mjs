// Reporte de una corrida de Jenkins: pruebas por módulo, caché, calidad y
// tiempos de los pasos en paralelo. Lee test-results/jenkins y escribe
// resumen.md, corto.txt (para los avisos) y html/ (index.html con estilo.css
// aparte: Jenkins sirve los reportes con una CSP que no admite estilos en línea).
// Uso: node reporte.mjs <carpeta>
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const dir = process.argv[2] ?? "test-results/jenkins";
const ruta = (f) => join(dir, f);
const leer = (f) => (existsSync(ruta(f)) ? readFileSync(ruta(f), "utf8") : "");
const json = (f) => {
  try {
    return JSON.parse(leer(f));
  } catch {
    return null;
  }
};
const miles = (n) => String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
const segundos = (ms) => `${(ms / 1000).toFixed(1).replace(".", ",")} s`;
const ESCAPES = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" };
const esc = (t) => String(t).replace(/[&<>"]/g, (c) => ESCAPES[c]);

// Pruebas por módulo, de los reportes JUnit (uno por módulo).
const archivosPorModulo = Object.fromEntries(
  leer("modulos.txt")
    .split("\n")
    .filter(Boolean)
    .map((l) => l.split(": "))
    .map(([m, n]) => [m, Number(n)])
);
const atributo = (xml, nombre) =>
  Number((xml.match(new RegExp(`<testsuites[^>]*\\s${nombre}="([^"]*)"`)) ?? [])[1] ?? 0);
const reportes = existsSync(dir)
  ? readdirSync(dir).filter((f) => /^junit-.+\.xml$/.test(f))
  : [];
const modulos = reportes.sort().map((f) => {
  const xml = readFileSync(ruta(f), "utf8");
  const nombre = f.slice("junit-".length, -".xml".length);
  return {
    nombre,
    archivos: archivosPorModulo[nombre] ?? 0,
    pruebas: atributo(xml, "tests"),
    fallidas: atributo(xml, "failures") + atributo(xml, "errors"),
    ms: atributo(xml, "time") * 1000,
  };
});
const totalPruebas = modulos.reduce((a, m) => a + m.pruebas, 0);
const conFallas = modulos.filter((m) => m.fallidas > 0);

// Caché de npm y de Next.js.
const npm = json("cache-npm.json");
const next = json("cache-next.json");
const desdeCache = npm ? Math.max(npm.paquetes - npm.descargas, 0) : 0;
const porcentaje =
  npm && npm.paquetes ? Math.round((desdeCache / npm.paquetes) * 100) : 0;

// Calidad (ESLint).
const eslint = json("eslint.json");
const calidad = eslint && {
  archivos: eslint.length,
  errores: eslint.reduce((a, r) => a + r.errorCount, 0),
  advertencias: eslint.reduce((a, r) => a + r.warningCount, 0),
};

// Paralelismo: lo que sumarían los pasos en serie frente al más lento.
const pasos = leer("pasos.jsonl")
  .split("\n")
  .filter(Boolean)
  .flatMap((l) => {
    try {
      return [JSON.parse(l)];
    } catch {
      return [];
    }
  });
const bloque = (nombre, filtro) => {
  const p = pasos.filter(filtro);
  if (!p.length) return null;
  return {
    nombre,
    pasos: p.length,
    suma: p.reduce((a, x) => a + x.ms, 0),
    maximo: Math.max(...p.map((x) => x.ms)),
  };
};
const CALIDAD = new Set(["Tipos", "ESLint", "Formato", "Escaneo de secretos"]);
const paralelos = [
  bloque("Calidad", (p) => CALIDAD.has(p.paso)),
  bloque("Pruebas por módulo", (p) => p.paso.startsWith("Pruebas: ")),
].filter(Boolean);

// Las líneas cortas (avisos de Telegram y GitHub).
const fallaron = conFallas.map((m) => m.nombre).join(", ");
const lineaPruebas = modulos.length
  ? `Pruebas: ${miles(totalPruebas)} en ${modulos.length} módulos en paralelo · ${conFallas.length ? `fallaron en ${fallaron}` : "0 fallidas"}`
  : "Pruebas: no llegaron a correr";
const lineaCache =
  npm &&
  `Caché npm: ${miles(desdeCache)} de ${miles(npm.paquetes)} paquetes (${porcentaje} %) · ` +
    `${npm.descargas} descargas · npm ci ${npm.segundos} s${npm.frio ? " (en frío)" : ""}`;
const lineaBuild =
  next &&
  `Build: ${next.segundos} s ${next.frio ? "sin caché" : "con caché"} (.next/cache ${next.despuesMB} MB)`;
const corto = [lineaPruebas, lineaCache, lineaBuild].filter(Boolean).join("\n");
writeFileSync(ruta("corto.txt"), `${corto}\n`);

// Resumen en markdown (también va a la consola).
const encabezado = `Build #${process.env.OJO_BUILD ?? "?"} · ${process.env.OJO_RESULTADO ?? "?"} · rama ${process.env.OJO_RAMA ?? "?"} (${process.env.OJO_TIPO ?? "-"}) · commit ${(process.env.OJO_COMMIT ?? "").slice(0, 7)}`;
const md = [`# Reporte del pipeline`, "", encabezado, ""];
if (modulos.length) {
  md.push(
    "## Pruebas por módulo",
    "",
    "| Módulo | Archivos | Pruebas | Fallidas | Tiempo |",
    "| --- | --: | --: | --: | --: |"
  );
  for (const m of modulos)
    md.push(
      `| ${m.nombre} | ${m.archivos} | ${miles(m.pruebas)} | ${m.fallidas} | ${segundos(m.ms)} |`
    );
  md.push(
    `| **Total** | ${modulos.reduce((a, m) => a + m.archivos, 0)} | ${miles(totalPruebas)} | ${conFallas.reduce((a, m) => a + m.fallidas, 0)} | |`,
    ""
  );
}
if (npm || next) {
  md.push("## Caché", "");
  if (npm) {
    md.push(
      `- npm: ${miles(desdeCache)} de ${miles(npm.paquetes)} paquetes desde la caché (${porcentaje} %), ${npm.descargas} descargas de internet, npm ci en ${npm.segundos} s; caché ${npm.antesMB} MB → ${npm.despuesMB} MB${npm.frio ? " (corrida en frío)" : ""}.`
    );
  }
  if (next) {
    md.push(
      `- Next.js: build en ${next.segundos} s (compilación ${next.compilacion || "?"}); .next/cache ${next.antesMB} MB → ${next.despuesMB} MB${next.frio ? " (sin caché)" : ""}.`
    );
  }
  md.push("");
}
if (calidad) {
  md.push(
    "## Calidad",
    "",
    `- ESLint: ${calidad.archivos} archivos, ${calidad.errores} errores, ${calidad.advertencias} advertencias (máximo 5).`,
    ""
  );
}
if (paralelos.length) {
  md.push("## Paralelismo", "");
  for (const b of paralelos)
    md.push(
      `- ${b.nombre}: ${b.pasos} pasos que en serie sumarían ${segundos(b.suma)}; en paralelo, el más lento tarda ${segundos(b.maximo)}.`
    );
  md.push("");
}
const resumen = md.join("\n");
writeFileSync(ruta("resumen.md"), resumen);
console.log(resumen);

// HTML para el «Reporte del pipeline» de Jenkins.
const fila = (celdas, etiqueta = "td") =>
  `<tr>${celdas.map((c) => `<${etiqueta}>${esc(c)}</${etiqueta}>`).join("")}</tr>`;
const tabla = (cabecera, filas) =>
  `<table>${fila(cabecera, "th")}${filas.map((f) => fila(f)).join("")}</table>`;
const secciones = [`<h1>Reporte del pipeline</h1><p class="sub">${esc(encabezado)}</p>`];
if (modulos.length) {
  secciones.push(
    "<h2>Pruebas por módulo (en paralelo)</h2>",
    tabla(
      ["Módulo", "Archivos", "Pruebas", "Fallidas", "Tiempo"],
      modulos.map((m) => [
        m.nombre,
        m.archivos,
        miles(m.pruebas),
        m.fallidas,
        segundos(m.ms),
      ])
    )
  );
}
if (npm || next) {
  const filas = [];
  if (npm)
    filas.push([
      "npm",
      `${miles(desdeCache)} de ${miles(npm.paquetes)} paquetes (${porcentaje} %)`,
      `${npm.descargas}`,
      `${npm.segundos} s`,
      `${npm.antesMB} → ${npm.despuesMB} MB`,
    ]);
  if (next)
    filas.push([
      "Next.js (.next/cache)",
      next.frio ? "sin caché" : "con caché",
      "-",
      `${next.segundos} s`,
      `${next.antesMB} → ${next.despuesMB} MB`,
    ]);
  secciones.push(
    "<h2>Caché</h2>",
    tabla(["Caché", "Uso", "Descargas", "Tiempo", "Tamaño"], filas)
  );
}
if (calidad) {
  secciones.push(
    "<h2>Calidad (ESLint)</h2>",
    tabla(
      ["Archivos", "Errores", "Advertencias", "Máximo"],
      [[calidad.archivos, calidad.errores, calidad.advertencias, 5]]
    )
  );
}
if (paralelos.length) {
  secciones.push(
    "<h2>Paralelismo</h2>",
    tabla(
      ["Bloque", "Pasos", "En serie sumarían", "En paralelo (el más lento)"],
      paralelos.map((b) => [b.nombre, b.pasos, segundos(b.suma), segundos(b.maximo)])
    )
  );
}
mkdirSync(ruta("html"), { recursive: true });
writeFileSync(
  ruta("html/index.html"),
  `<!doctype html><html lang="es"><head><meta charset="utf-8"><title>Reporte del pipeline</title><link rel="stylesheet" href="estilo.css"></head><body><main>${secciones.join("")}</main></body></html>\n`
);
writeFileSync(
  ruta("html/estilo.css"),
  [
    "body{margin:0;font:15px/1.5 Calibri,'Segoe UI',Arial,sans-serif;color:#2B2225;background:#fff}",
    "main{max-width:900px;margin:0 auto;padding:24px}",
    "h1{color:#991B2F;font:700 26px Arial,sans-serif;margin:0 0 4px}",
    "h2{color:#991B2F;font:700 19px Arial,sans-serif;margin:24px 0 8px;border-top:2px solid #EAD3D9;padding-top:8px}",
    ".sub{color:#6B5A5F;margin:0 0 12px}",
    "table{border-collapse:collapse;width:100%;font-size:14px}",
    "th{background:#991B2F;color:#fff;text-align:left;padding:6px 8px}",
    "td{border-bottom:1px solid #EAD3D9;padding:6px 8px}",
    "tr:nth-child(even) td{background:#FCF5F7}",
  ].join("\n") + "\n"
);
