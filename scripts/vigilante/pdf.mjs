// El texto de un documento oficial (G08): pdftotext por página (separadas
// por salto de página) y, para las páginas escaneadas (sin texto), OCR con
// pdftoppm + tesseract, hasta 10 páginas. Los binarios se llaman con
// execFile y tiempo máximo, nunca por una consola, y con un entorno mínimo
// (sin los tokens del trabajo: un documento de afuera no los ve); nada del
// documento se ejecuta. Del xlsx del SRI se lee solo xl/sharedStrings.xml.
import { execFile } from "node:child_process";
import { mkdtemp, readdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { promisify } from "node:util";

const run = promisify(execFile);
const TOOL_TIMEOUT_MS = 90_000;
const MAX_TEXT_BYTES = 64 * 1024 * 1024;
/** Una página con menos texto que esto se lee con OCR (es un escaneo). */
const MIN_PAGE_CHARS = 30;
const MAX_OCR_PAGES = 10;
const OCR_DPI = "300";

/** El entorno de los binarios: solo lo que necesitan para correr. */
const TOOL_ENV = {
  PATH: process.env.PATH ?? "/usr/bin:/bin",
  LANG: "C.UTF-8",
  ...(process.env.TMPDIR ? { TMPDIR: process.env.TMPDIR } : {}),
  ...(process.env.SystemRoot ? { SystemRoot: process.env.SystemRoot } : {}),
};

/** Corre un binario con sus argumentos (sin consola) y devuelve su salida. */
async function tool(cmd, args) {
  const { stdout } = await run(cmd, args, {
    timeout: TOOL_TIMEOUT_MS,
    maxBuffer: MAX_TEXT_BYTES,
    env: TOOL_ENV,
  });
  return stdout;
}

/** ¿Los bytes son un PDF? (una página de error del sitio responde 200 con HTML). */
export function isPdf(bytes) {
  return new TextDecoder("latin1").decode(bytes.slice(0, 5)) === "%PDF-";
}

/** Hace algo con el archivo en una carpeta temporal que siempre se borra. */
async function withTempFile(bytes, name, fn) {
  const dir = await mkdtemp(path.join(tmpdir(), "vigilante-"));
  const file = path.join(dir, name);
  try {
    await writeFile(file, bytes);
    return await fn(file, dir);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
}

/** OCR de una página (si las herramientas están; si no, texto vacío). */
async function ocrPage(file, dir, page) {
  try {
    const prefix = path.join(dir, `p${page}`);
    await tool("pdftoppm", [
      "-r",
      OCR_DPI,
      "-f",
      String(page),
      "-l",
      String(page),
      "-png",
      file,
      prefix,
    ]);
    const image = (await readdir(dir)).find(
      (f) => f.startsWith(`p${page}`) && f.endsWith(".png")
    );
    if (!image) return "";
    return await tool("tesseract", [path.join(dir, image), "stdout", "-l", "spa"]);
  } catch {
    return "";
  }
}

/**
 * Las páginas de texto de un PDF (con OCR para las escaneadas). Con
 * `firstPageOnly`, solo la primera (el sumario, para decidir si vale la pena
 * leer el resto antes del OCR). `layout: false` lee en orden de lectura (un
 * boletín a dos columnas no parte sus oraciones).
 */
export async function pdfPages(
  bytes,
  { ocr = true, firstPageOnly = false, layout = true } = {}
) {
  if (!isPdf(bytes)) throw new Error("no es un PDF (¿una página de error del sitio?)");
  return withTempFile(bytes, "doc.pdf", async (file, dir) => {
    const text = await tool("pdftotext", [
      ...(layout ? ["-layout"] : []),
      ...(firstPageOnly ? ["-f", "1", "-l", "1"] : []),
      "-enc",
      "UTF-8",
      file,
      "-",
    ]);
    const pages = text.split("\f");
    if (pages.length > 1 && pages.at(-1).trim() === "") pages.pop();
    if (!ocr) return pages;
    let done = 0;
    for (let i = 0; i < pages.length && done < MAX_OCR_PAGES; i++) {
      if (pages[i].trim().length >= MIN_PAGE_CHARS) continue;
      pages[i] = await ocrPage(file, dir, i + 1);
      done++;
    }
    return pages;
  });
}

/** El xl/sharedStrings.xml de un xlsx (el catastro de resoluciones del SRI). */
export async function xlsxSharedStrings(bytes) {
  return withTempFile(bytes, "libro.xlsx", (file) =>
    tool("unzip", ["-p", file, "xl/sharedStrings.xml"])
  );
}
