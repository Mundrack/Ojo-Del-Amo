// Avisos del resultado: Telegram y la marca del commit en GitHub. Nunca cambian
// el resultado del build: si algo falla, solo lo anotan en la consola.
def call(String estado) {
  def ok = estado == 'EXITO'
  def resumen = 'test-results/jenkins/corto.txt'
  def corto = fileExists(resumen) ? readFile(resumen).trim() : ''
  def duracion = currentBuild.durationString.replace(' and counting', '')
  def texto = (ok ? '✅' : '❌') + ' El Ojo del Amo · Jenkins\n' +
    "Resultado: ${ok ? 'ÉXITO' : 'FALLÓ'}\n" +
    "Rama: ${params.RAMA} (${env.TIPO_RAMA ?: '-'}) · commit ${(env.COMMIT ?: '-').take(7)}\n" +
    "Build #${env.BUILD_NUMBER} · ${duracion}\n" +
    (ok ? '' : "Falló en: ${env.ETAPA_FALLIDA ?: 'ver la consola'}\n") +
    (corto ? corto + '\n' : '') +
    (env.BUILD_URL ?: '')
  telegram(texto)
  def descripcion = corto ? corto.readLines()[0] : (ok ? 'Pipeline en verde' : 'Pipeline en rojo')
  ojoGithub(ok ? 'success' : 'failure', descripcion)
}

def telegram(String texto) {
  try {
    def script = ojoRecurso('telegram.mjs')
    withCredentials([string(credentialsId: 'telegram-bot-token', variable: 'TG_TOKEN'),
                     string(credentialsId: 'telegram-chat-id', variable: 'TG_CHAT')]) {
      withEnv(["TG_TEXTO=${texto}", "OJO_SCRIPT=${script}"]) {
        sh '''set +x
node "$OJO_SCRIPT"'''
      }
    }
  } catch (err) {
    echo "No se pudo avisar a Telegram: ${err.getClass().simpleName}"
  }
}
