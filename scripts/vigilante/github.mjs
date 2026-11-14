// Los avisos del vigilante como issues de GitHub (G08, R32): GitHub los
// manda por correo a quien vigila el repositorio, así que el sistema no
// guarda ningún correo. Con la marca escondida de cada detección no se abre
// dos veces el mismo aviso; si la detección sube de severidad (o su issue
// estaba cerrado), se comenta, se cambia la etiqueta y se reabre: un
// comentario sí le llega a quien vigila. Usa el GITHUB_TOKEN del trabajo
// (issues: write).

/** Los colores de las etiquetas que crea el vigilante. */
const LABEL_COLORS = {
  vigilante: "5319e7",
  critico: "b60205",
  alto: "d93f0b",
  medio: "fbca04",
  info: "c5def5",
  resumen: "bfdadc",
  "vigilante-prueba": "ededed",
};
const DEFAULT_COLOR = "0e8a16";
/** Cuántos issues recientes del vigilante se revisan buscando la marca. */
const RECENT_ISSUES = 100;
/** Las etiquetas de severidad (solo una a la vez en un issue). */
const SEVERITY_LABELS = ["critico", "alto", "medio", "info"];

/**
 * El cliente de issues de un repositorio.
 * @param {{ token: string, repo: string, assignee?: string, fetchImpl?: typeof fetch, warn?: (message: string) => void }} opts
 */
export function makeGithub({
  token,
  repo,
  assignee = "",
  fetchImpl = fetch,
  warn = () => {},
}) {
  const base = `https://api.github.com/repos/${repo}`;
  const issuePrefix = `https://github.com/${repo}/issues/`;

  async function request(method, path, body) {
    return fetchImpl(`${base}${path}`, {
      method,
      headers: {
        Accept: "application/vnd.github+json",
        Authorization: `Bearer ${token}`,
        "X-GitHub-Api-Version": "2022-11-28",
        ...(body ? { "Content-Type": "application/json" } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
  }

  async function gh(method, path, body) {
    const res = await request(method, path, body);
    if (res.status === 422 && path === "/labels") return null;
    if (!res.ok) throw new Error(`GitHub ${method} ${path}: HTTP ${res.status}`);
    return res.status === 204 ? null : res.json();
  }

  async function ensureLabels(labels) {
    for (const name of labels) {
      await gh("POST", "/labels", { name, color: LABEL_COLORS[name] ?? DEFAULT_COLOR });
    }
  }

  /** El issue que ya tiene esa marca (abierto o cerrado), si existe. */
  async function findByMarker(marker) {
    const list = await gh(
      "GET",
      `/issues?state=all&labels=vigilante&per_page=${RECENT_ISSUES}`
    );
    return (
      (list ?? []).find((i) => typeof i.body === "string" && i.body.includes(marker)) ??
      null
    );
  }

  /** Abre el issue; si GitHub no acepta al asignado (no es colaborador), sin él. */
  async function create({ title, body, labels }) {
    if (assignee) {
      const res = await request("POST", "/issues", {
        title,
        body,
        labels,
        assignees: [assignee],
      });
      if (res.ok) return res.json();
      if (res.status !== 422) throw new Error(`GitHub POST /issues: HTTP ${res.status}`);
      warn(
        `GitHub no aceptó a ${assignee} como asignado (¿es colaborador del repositorio?): el aviso sale sin asignar.`
      );
    }
    return gh("POST", "/issues", { title, body, labels });
  }

  /**
   * Abre el issue si no existe uno con la misma marca y devuelve su
   * dirección. Si existe pero está cerrado o con otra severidad, comenta lo
   * nuevo, cambia la etiqueta y lo reabre.
   */
  async function ensureIssue(issue) {
    const found = await findByMarker(issue.marker);
    await ensureLabels(issue.labels);
    if (!found) return (await create(issue)).html_url;
    const names = (found.labels ?? []).map((l) => (typeof l === "string" ? l : l.name));
    const severityChanged = issue.severityLabel && !names.includes(issue.severityLabel);
    if (found.state === "closed" || severityChanged) {
      await gh("POST", `/issues/${found.number}/comments`, {
        body: `Vuelve a avisar: ${issue.title}\n\n${issue.body}`,
      });
      const keep = names.filter((n) => !SEVERITY_LABELS.includes(n));
      await gh("PATCH", `/issues/${found.number}`, {
        state: "open",
        labels: [...new Set([...keep, ...issue.labels])],
      });
    }
    return found.html_url;
  }

  /** ¿Esa dirección es un issue de este repositorio con esa marca? */
  async function hasIssue(url, marker) {
    if (typeof url !== "string" || !url.startsWith(issuePrefix)) return false;
    const number = Number(url.slice(issuePrefix.length));
    if (!Number.isInteger(number) || number <= 0) return false;
    const res = await request("GET", `/issues/${number}`);
    if (res.status === 404) return false;
    if (!res.ok) throw new Error(`GitHub GET /issues/${number}: HTTP ${res.status}`);
    const issue = await res.json();
    return typeof issue.body === "string" && issue.body.includes(marker);
  }

  return { ensureIssue, hasIssue };
}
