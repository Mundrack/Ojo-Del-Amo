// Marca el commit en GitHub con el resultado de Jenkins (API de estados de
// commit). Nunca imprime el token; sin token, no hace nada. Nunca falla el build.
const token = process.env.GH_TOKEN ?? "";
const {
  GH_REPO: repo,
  GH_SHA: sha,
  GH_ESTADO: estado,
  GH_URL: url,
  GH_DESC: descripcion,
} = process.env;

async function marcar() {
  if (!token || token === "PENDIENTE") {
    console.log("GitHub: sin token de estados, no se marca el commit.");
    return;
  }
  if (!repo || !sha || !estado) {
    console.log("GitHub: falta el commit o el estado.");
    return;
  }
  const res = await fetch(`https://api.github.com/repos/${repo}/statuses/${sha}`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${token}`,
      accept: "application/vnd.github+json",
      "x-github-api-version": "2022-11-28",
      "user-agent": "jenkins-ojo-del-amo",
    },
    body: JSON.stringify({
      state: estado,
      context: "jenkins/ojo-del-amo",
      description: (descripcion ?? "").slice(0, 140),
      ...(url ? { target_url: url } : {}),
    }),
  });
  console.log(
    res.ok
      ? `GitHub: commit ${sha.slice(0, 7)} marcado «${estado}».`
      : `GitHub respondió ${res.status}.`
  );
}

marcar().catch((e) => console.log(`No se pudo marcar el commit en GitHub: ${e.name}`));
