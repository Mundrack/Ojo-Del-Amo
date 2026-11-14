// El trabajo «ojo-del-amo» con el pipeline de ci/jenkins/Jenkinsfile (montado
// en /run/ojo-ci). En cada arranque se actualiza desde el archivo, así el
// pipeline vive en el repositorio y no a mano en la pantalla de Jenkins.
import jenkins.model.Jenkins
import org.jenkinsci.plugins.workflow.cps.CpsFlowDefinition
import org.jenkinsci.plugins.workflow.job.WorkflowJob

def archivo = new File('/run/ojo-ci/Jenkinsfile')
if (archivo.exists()) {
  def j = Jenkins.get()
  def trabajo = j.getItem('ojo-del-amo') ?: j.createProject(WorkflowJob, 'ojo-del-amo')
  trabajo.description = 'CI de El Ojo del Amo: repositorio privado → calidad y pruebas → build → aviso por Telegram. Sin despliegue y sin tocar Supabase.'
  trabajo.definition = new CpsFlowDefinition(archivo.getText('UTF-8'), true)
  trabajo.save()
  println 'Ojo del Amo: trabajo ojo-del-amo actualizado desde ci/jenkins/Jenkinsfile'
}
