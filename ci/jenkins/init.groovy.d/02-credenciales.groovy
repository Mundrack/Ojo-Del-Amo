// Credenciales de Jenkins (nunca en el repositorio ni en el Jenkinsfile):
// - github-deploy-key: la llave privada de solo lectura del repositorio, que
//   llega montada en /run/ojo-secretos desde fuera del proyecto;
// - telegram-bot-token, telegram-chat-id y github-status-token: nacen en
//   PENDIENTE y el dueño pega los valores en Administrar Jenkins → Credentials.
// También deja las llaves públicas de GitHub en known_hosts (las de su API).
import com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey
import com.cloudbees.plugins.credentials.CredentialsScope
import com.cloudbees.plugins.credentials.SystemCredentialsProvider
import com.cloudbees.plugins.credentials.domains.Domain
import groovy.json.JsonSlurper
import hudson.util.Secret
import org.jenkinsci.plugins.plaincredentials.impl.StringCredentialsImpl

def store = SystemCredentialsProvider.getInstance().getStore()
def dominio = Domain.global()
def existentes = store.getCredentials(dominio).collect { it.id }

def llave = new File('/run/ojo-secretos/github_deploy_key')
if (llave.exists() && !existentes.contains('github-deploy-key')) {
  store.addCredentials(dominio, new BasicSSHUserPrivateKey(
    CredentialsScope.GLOBAL, 'github-deploy-key', 'git',
    new BasicSSHUserPrivateKey.DirectEntryPrivateKeySource(llave.text), '',
    'GitHub: deploy key de solo lectura de ojodelamo/Ojo-Del-Amo'))
  println 'Ojo del Amo: credencial github-deploy-key creada'
}

[
  'telegram-bot-token' : 'Telegram: token del bot (lo pega el dueño)',
  'telegram-chat-id'   : 'Telegram: chat al que avisar (PENDIENTE = el último que le escribió al bot)',
  'github-status-token': 'GitHub: token fino solo con «Commit statuses» (PENDIENTE = no marca los commits)',
].each { id, descripcion ->
  if (!existentes.contains(id)) {
    store.addCredentials(dominio, new StringCredentialsImpl(
      CredentialsScope.GLOBAL, id, descripcion, Secret.fromString('PENDIENTE')))
    println "Ojo del Amo: credencial ${id} creada (PENDIENTE)"
  }
}

def conocidos = new File('/var/jenkins_home/.ssh/known_hosts')
if (!conocidos.exists()) {
  try {
    def meta = new JsonSlurper().parse(new URL('https://api.github.com/meta'))
    conocidos.parentFile.mkdirs()
    conocidos.text = meta.ssh_keys.collect { "github.com ${it}" }.join('\n') + '\n'
    println 'Ojo del Amo: llaves de GitHub en known_hosts'
  } catch (err) {
    println "Ojo del Amo: no se pudieron traer las llaves de GitHub: ${err}"
  }
}
