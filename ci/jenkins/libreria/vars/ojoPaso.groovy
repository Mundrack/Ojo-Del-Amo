// Un paso con nombre y tiempo: si falla, el aviso dice cuál fue, y su
// duración queda en test-results/jenkins/pasos.jsonl para el reporte.
def call(String nombre, String comando) {
  def inicio = System.currentTimeMillis()
  def ok = false
  try {
    sh comando
    ok = true
  } catch (err) {
    env.ETAPA_FALLIDA = nombre
    throw err
  } finally {
    def linea = groovy.json.JsonOutput.toJson([paso: nombre, ok: ok, ms: System.currentTimeMillis() - inicio])
    sh "mkdir -p test-results/jenkins && echo '${linea}' >> test-results/jenkins/pasos.jsonl"
  }
}
