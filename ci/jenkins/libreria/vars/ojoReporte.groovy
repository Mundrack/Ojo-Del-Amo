// Arma el reporte de la corrida (módulos, caché, calidad y pasos), lo publica
// en Jenkins como «Reporte del pipeline» y deja corto.txt para los avisos.
def call(String resultado) {
  try {
    def script = ojoRecurso('reporte.mjs')
    sh 'mkdir -p test-results/jenkins'
    withEnv(["OJO_RESULTADO=${resultado}", "OJO_RAMA=${params.RAMA}", "OJO_TIPO=${env.TIPO_RAMA ?: '-'}",
             "OJO_COMMIT=${env.COMMIT ?: ''}", "OJO_BUILD=${env.BUILD_NUMBER}", "OJO_SCRIPT=${script}"]) {
      sh 'node "$OJO_SCRIPT" test-results/jenkins'
    }
    publishHTML([allowMissing: true, alwaysLinkToLastBuild: true, keepAll: true,
                 reportDir: 'test-results/jenkins/html', reportFiles: 'index.html',
                 reportName: 'Reporte del pipeline', reportTitles: 'Reporte del pipeline'])
  } catch (err) {
    echo "No se pudo armar el reporte: ${err}"
  }
}
