// La librería compartida «ojo-ci» (ci/jenkins/libreria, montada en
// /run/ojo-ci/libreria). Jenkins carga las librerías desde git: en cada
// arranque se copia a un repositorio git local, y la configuración global la
// apunta ahí (la imagen permite repositorios locales con
// hudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT). Es de confianza: la define
// el administrador, no un Jenkinsfile.
import jenkins.plugins.git.GitSCMSource
import org.jenkinsci.plugins.workflow.libs.GlobalLibraries
import org.jenkinsci.plugins.workflow.libs.LibraryConfiguration
import org.jenkinsci.plugins.workflow.libs.SCMSourceRetriever

def origen = '/run/ojo-ci/libreria'
def repo = '/var/jenkins_home/libreria-ojo'
if (new File(origen).exists()) {
  def guion = """
    set -e
    rm -rf '${repo}'
    mkdir -p '${repo}'
    cp -r '${origen}/.' '${repo}/'
    cd '${repo}'
    git init -q -b main
    git add -A
    git -c user.name=jenkins -c user.email=jenkins@localhost commit -q -m 'Librería ojo-ci desde ci/jenkins/libreria'
  """
  def proceso = ['sh', '-c', guion].execute()
  def error = new StringBuilder()
  proceso.consumeProcessErrorStream(error)
  proceso.waitFor()
  if (proceso.exitValue() != 0) {
    println "Ojo del Amo: no se pudo preparar la librería ojo-ci: ${error}"
    return
  }
  def libreria = new LibraryConfiguration('ojo-ci', new SCMSourceRetriever(new GitSCMSource("file://${repo}")))
  libreria.defaultVersion = 'main'
  libreria.implicit = false
  libreria.allowVersionOverride = false
  GlobalLibraries.get().libraries = [libreria]
  GlobalLibraries.get().save()
  println 'Ojo del Amo: librería ojo-ci lista (versión main)'
}
