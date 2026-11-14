// Marca el commit en GitHub (pending, success o failure) con el contexto
// «jenkins/ojo-del-amo». Solo si la credencial github-status-token tiene un
// token fino con el único permiso «Commit statuses»; si no, lo anota y sigue.
def call(String estado, String descripcion) {
  try {
    def script = ojoRecurso('github-estado.mjs')
    withCredentials([string(credentialsId: 'github-status-token', variable: 'GH_TOKEN')]) {
      withEnv(["GH_ESTADO=${estado}", "GH_DESC=${descripcion}", "GH_SHA=${env.COMMIT ?: ''}",
               'GH_REPO=ojodelamo/Ojo-Del-Amo', "GH_URL=${env.BUILD_URL ?: ''}", "OJO_SCRIPT=${script}"]) {
        sh '''set +x
node "$OJO_SCRIPT"'''
      }
    }
  } catch (err) {
    echo "No se pudo marcar el commit en GitHub: ${err.getClass().simpleName}"
  }
}
