import { describe, expect, it } from "vitest";
import { ecuadorDate, pickSources, redactExcerpt } from "@/lib/legal-watch-pure";
import {
  detectInDocument,
  detectOnPage,
  extractIpcAnnual,
} from "@/lib/legal-watch-rules";
import {
  escapeIssueText,
  renderDigest,
  renderIssue,
  type AlertDetection,
} from "@/lib/legal-watch-issue-pure";
import {
  draftPrefill,
  isAmbiguousNumber,
  keysWithoutDraft,
  parseLegalValue,
  sourceState,
  type LegalDetection,
  type LegalSourceHealth,
} from "@/lib/legal-params-pure";

/** Lo que encontró la revisión adversarial de G08 (y su crítico), con textos sintéticos. */
describe("Vigilante (revisión de G08): las reglas con normas de verdad", () => {
  it("el número sale del encabezado, no de la norma que cita, y el valor del artículo de la página siguiente", () => {
    const [c] = detectInDocument([
      "ACUERDO MINISTERIAL Nro. MDT-2099-005 EL MINISTRO DEL TRABAJO CONSIDERANDO: Que mediante Acuerdo " +
        "Ministerial Nro. MDT-2098-100 se fijó el Salario Básico Unificado para el año 2098 en US$ 482,00;",
      "ACUERDA: Art. 1.- Fijar a partir del 1 de enero de 2099 el Salario Básico Unificado del trabajador " +
        "en general en US$ 999,00 mensuales.",
    ]);
    expect(c).toMatchObject({
      rule_id: "sbu_fija",
      norm_number: "MDT-2099-005",
      suggested_value: 999,
      target_year: 2099,
      evidence_page: 2,
    });
  });

  it("«pasa de US$ 482,00 a US$ 495,00»: el sugerido es el nuevo", () => {
    const [c] = detectOnPage(
      "Art. 1.- Fijar a partir del 1 de enero de 2099 el Salario Básico Unificado, que pasa de US$ 482,00 a US$ 495,00.",
      1
    );
    expect(c.suggested_value).toBe(495);
  });

  it("una tasa cobrada en SBU no es un SBU nuevo", () => {
    expect(
      detectOnPage(
        "Se establece para el año 2027 la tasa mensual equivalente al 2% del salario básico unificado vigente.",
        1
      ).filter((c) => c.rule_id === "sbu_fija")
    ).toEqual([]);
  });

  it("la tabla del IR: «-» como 0, el año del periodo fiscal y la clave de la fracción básica", () => {
    const [c] = detectOnPage(
      "RESOLUCIÓN Nro. NAC-DGERCGC26-00000099 tabla del impuesto a la renta de personas naturales para el " +
        "PERÍODO FISCAL 2027: Fracción básica Exceso hasta Impuesto - 12.336 0 0%",
      1
    );
    expect(c).toMatchObject({
      suggested_value: 12336,
      target_year: 2027,
      suggested_key: "ir_basic_fraction",
    });
  });

  it("un decreto que traslada un feriado rige ese día, no el 1 de enero", () => {
    const [c] = detectOnPage(
      "DECRETO EJECUTIVO No. 600 Trasládase el día de descanso obligatorio del lunes 2 de noviembre de 2026 " +
        "al viernes 30 de octubre de 2026.",
      1
    );
    expect(c).toMatchObject({
      rule_id: "feriados_decreto",
      suggested_applies_from: "2026-10-30",
      target_year: 2026,
    });
  });

  it("el IPCEG va con su ámbito (la región insular) y los sectoriales tienen su regla", () => {
    const [ipceg] = detectOnPage(
      "El INEC publica el IPCEG, índice de precios al consumidor especial de Galápagos.",
      1
    );
    expect(ipceg).toMatchObject({ keys: ["ipceg_index"], scope: "EC-insular" });
    expect(
      detectOnPage(
        "Fíjase para el año 2099 los salarios mínimos sectoriales de la rama de turismo y alimentación.",
        1
      )[0]
    ).toMatchObject({ rule_id: "sectoriales", target_year: 2099 });
  });

  it("el boletín real del INEC: «variación anual» y «En enero 2099,» sin «de»", () => {
    expect(
      extractIpcAnnual("La variación anual de precios de agosto 2026 alcanzó 1,12%.")
    ).toBe(1.12);
    const [c] = detectOnPage(
      "En enero 2099, la CFBC nacional alcanzó un costo de USD 828,06.",
      1
    );
    expect(c).toMatchObject({ suggested_value: 828.06, target_year: 2099 });
  });
});

describe("Vigilante (revisión de G08): fechas, cédulas y fuentes", () => {
  it("la cédula con guion y el RUC con guion no salen en un extracto (los números de norma sí)", () => {
    const out = redactExcerpt(
      "cédula 991234567-0, otra 99-1234567-0, RUC 9912345678-001, NAC-DGERCGC25-00000045"
    );
    expect(out).not.toMatch(/\d{9}-\d/);
    expect(out).not.toMatch(/\d{2}-\d{7}-\d/);
    expect(out).toContain("NAC-DGERCGC25-00000045");
  });

  it("la fecha de publicación es la de Ecuador (el RSS viene en UTC)", () => {
    expect(ecuadorDate("Fri, 09 Oct 2026 02:10:19 +0000")).toBe("2026-10-08");
    expect(ecuadorDate("no es una fecha")).toBeNull();
  });

  it("la semanal revisa todo aunque la diaria acabe de correr; la diaria salta lo recién revisado", () => {
    const now = "2026-10-19T12:31:00Z";
    const sources = [
      { id: "ro_rss", cadence: "daily", last_run_at: "2026-10-19T12:08:00Z" },
      { id: "inec_ipc", cadence: "daily", last_run_at: "2026-10-18T12:08:00Z" },
      { id: "iess_tasas", cadence: "weekly", last_run_at: null },
    ];
    expect(
      pickSources(sources, { mode: "semanal", today: "2026-10-19", nowIso: now })
    ).toHaveLength(3);
    expect(
      pickSources(sources, { mode: "diario", today: "2026-10-19", nowIso: now }).map(
        (s) => s.id
      )
    ).toEqual(["inec_ipc"]);
    expect(
      pickSources(sources, {
        mode: "diario",
        today: "2026-12-07",
        nowIso: now,
        force: true,
      })
    ).toHaveLength(3);
  });

  it("la salud: apagada, atrasada para su cadencia, sin elementos aunque se descartara la alerta", () => {
    const base: LegalSourceHealth = {
      id: "ro_rss",
      label: "RO",
      url: "https://www.registroficial.gob.ec/feed/",
      kind: "rss",
      cadence: "daily",
      enabled: true,
      failing_since: null,
      shape_since: null,
      last_run_at: "2026-10-19T12:00:00Z",
      last_ok_at: "2026-10-19T12:00:00Z",
      consecutive_failures: 0,
      last_item_count: 10,
      last_error: null,
      shape_alert: false,
    };
    const now = Date.parse("2026-10-20T12:00:00Z");
    expect(sourceState(base, now)).toBe("ok");
    expect(sourceState({ ...base, enabled: false }, now)).toBe("off");
    expect(sourceState({ ...base, last_item_count: 0 }, now)).toBe("shape");
    expect(sourceState({ ...base, last_ok_at: "2026-10-10T12:00:00Z" }, now)).toBe(
      "late"
    );
  });
});

/** Una detección de la consola (datos sintéticos). */
function detection(over: Partial<LegalDetection> = {}): LegalDetection {
  return {
    id: "d1",
    kind: "new_norm",
    severity: "high",
    topic: "iess",
    title: "Tasas del IESS",
    norm_number: "CD-9999",
    published_on: "2099-01-02",
    target_year: 2099,
    sources: ["ro_rss"],
    suspected_keys: ["iess_personal_pct", "iess_employer_pct"],
    scope: "EC",
    current_value: 9.45,
    suggested_value: null,
    suggested_key: "iess_personal_pct",
    suggested_applies_from: "2099-01-01",
    rule_id: "iess_tasas",
    evidence_url: null,
    evidence_excerpt: null,
    evidence_page: null,
    evidence_sha256: null,
    has_copy: false,
    validation: null,
    status: "triaged",
    decision_note: null,
    version_id: null,
    issue_url: null,
    alerted_at: null,
    first_seen_at: "2099-01-02T05:00:00Z",
    last_seen_at: "2099-01-02T05:00:00Z",
    seen_count: 1,
    versions: [],
    provisional: false,
    ...over,
  };
}

describe("Vigilante (revisión de G08): la consola", () => {
  it("un monto se lee como en la norma; un número ambiguo no se adivina", () => {
    expect(parseLegalValue("money", "12.336")).toBe(12336);
    expect(parseLegalValue("money", "1.035,47")).toBe(1035.47);
    expect(parseLegalValue("number", "1.803")).toBeNull();
    expect(isAmbiguousNumber("number", "1.803")).toBe(true);
    expect(parseLegalValue("percent", "9,45")).toBe(9.45);
    expect(parseLegalValue("number", "1,803")).toBe(1.803);
  });

  it("de una detección de dos claves se ofrece la que falta; la base legal es la norma", () => {
    const d = detection({
      versions: [{ id: "v1", key: "iess_personal_pct", scope: "EC", status: "draft" }],
    });
    expect(keysWithoutDraft(d)).toEqual(["iess_employer_pct"]);
    const p = draftPrefill(d);
    expect(p.keys).toEqual(["iess_employer_pct"]);
    expect(p.legal_basis).toBe("CD-9999 (2099-01-02)");
    expect(draftPrefill(detection({ norm_number: null })).legal_basis).toBe("");
    expect(draftPrefill(detection({ provisional: true })).provisional).toBe(true);
  });
});

/** Una detección del aviso (datos sintéticos). */
function alert(over: Partial<AlertDetection> = {}): AlertDetection {
  return {
    dedupe_key: "expected:sbu_next_year:2027",
    kind: "expected_missing",
    severity: "critical",
    topic: "sbu",
    title: "SBU del año siguiente 2027: no se detectó",
    norm_number: null,
    published_on: null,
    sources: [],
    keys: [{ key: "sbu", label: "Salario básico unificado", unit: "USD" }],
    scope: "EC",
    current_value: 482,
    suggested_value: null,
    suggested_applies_from: null,
    rule_id: null,
    evidence_url: null,
    evidence_excerpt: "Juana Pérez, cédula 9912345678",
    evidence_page: null,
    evidence_sha256: null,
    has_copy: false,
    validation: null,
    impact: null,
    ...over,
  };
}

describe("Vigilante (revisión de G08): el aviso", () => {
  it("lo que falta se titula como falta, sin el extracto (puede traer nombres)", () => {
    const issue = renderIssue(alert());
    expect(issue.title).toBe("[CRÍTICO] SBU del año siguiente 2027: no se detectó");
    expect(issue.body).not.toContain("Juana");
    expect(issue.body).toContain("CUÁNDO: falta desde");
    expect(issue.marker).toBe("<!-- vigilante:expected:sbu_next_year:2027 -->");
  });

  it("el texto de afuera no mete Markdown, menciones ni la marca de otro aviso", () => {
    const evil = escapeIssueText("<!-- vigilante:digest:x --> [clic](https://x) @dev");
    expect(evil).not.toContain("<!--");
    expect(evil).not.toMatch(/(?<!\\)\]\(/);
    expect(evil).not.toMatch(/@dev/);
    const issue = renderIssue(
      alert({ kind: "new_norm", title: "<!-- vigilante:otro -->" })
    );
    expect(issue.body.match(/<!-- vigilante:/g)).toHaveLength(1);
  });

  it("el resumen cambia de marca si cambian las detecciones que lista", () => {
    const a = renderDigest([alert({ severity: "medium" })], "2099-01-05");
    const b = renderDigest(
      [alert({ severity: "medium" }), alert({ severity: "info", dedupe_key: "otra" })],
      "2099-01-05"
    );
    expect(a.marker).not.toBe(b.marker);
  });
});

describe("Vigilante (revisión de G08): los issues de GitHub", () => {
  /** Un GitHub falso que guarda lo que le piden. */
  function fakeGithub(issues: object[], { rejectAssignee = false } = {}) {
    const calls: { method: string; path: string; body: unknown }[] = [];
    const fetchImpl = async (url: string, init: { method: string; body?: string }) => {
      const path = url.replace("https://api.github.com/repos/o/r", "");
      const body = init.body ? JSON.parse(init.body) : null;
      calls.push({ method: init.method, path, body });
      const json = (data: unknown, status = 200) =>
        new Response(JSON.stringify(data), { status });
      if (init.method === "GET" && path.startsWith("/issues?")) return json(issues);
      if (init.method === "POST" && path === "/issues") {
        if (rejectAssignee && body?.assignees)
          return json({ message: "Validation" }, 422);
        return json({ number: 9, html_url: "https://github.com/o/r/issues/9" }, 201);
      }
      return json({}, 201);
    };
    return { calls, fetchImpl: fetchImpl as unknown as typeof fetch };
  }

  it("si el aviso sube de severidad o estaba cerrado: comenta, cambia la etiqueta y lo reabre", async () => {
    const { makeGithub } = await import("../../scripts/vigilante/github.mjs");
    const issue = renderIssue(alert({ kind: "new_norm", severity: "critical" }));
    const { calls, fetchImpl } = fakeGithub([
      {
        number: 7,
        state: "closed",
        html_url: "https://github.com/o/r/issues/7",
        body: `viejo\n\n${issue.marker}`,
        labels: [{ name: "vigilante" }, { name: "alto" }],
      },
    ]);
    const gh = makeGithub({ token: "t", repo: "o/r", fetchImpl });
    expect(await gh.ensureIssue(issue)).toBe("https://github.com/o/r/issues/7");
    expect(
      calls.some((c) => c.method === "POST" && c.path === "/issues/7/comments")
    ).toBe(true);
    const patch = calls.find((c) => c.method === "PATCH");
    expect(patch?.body).toMatchObject({ state: "open" });
    expect((patch?.body as { labels: string[] }).labels).toContain("critico");
    expect((patch?.body as { labels: string[] }).labels).not.toContain("alto");
  });

  it("si GitHub no acepta al asignado, el aviso sale igual (sin asignar) y lo dice", async () => {
    const { makeGithub } = await import("../../scripts/vigilante/github.mjs");
    const warnings: string[] = [];
    const { calls, fetchImpl } = fakeGithub([], { rejectAssignee: true });
    const gh = makeGithub({
      token: "t",
      repo: "o/r",
      assignee: "nadie",
      fetchImpl,
      warn: (m: string) => warnings.push(m),
    });
    expect(await gh.ensureIssue(renderIssue(alert()))).toBe(
      "https://github.com/o/r/issues/9"
    );
    expect(calls.filter((c) => c.method === "POST" && c.path === "/issues")).toHaveLength(
      2
    );
    expect(warnings[0]).toMatch(/colaborador/);
  });
});
