// Primer arranque: usuario admin (la clave llega por la variable
// JENKINS_ADMIN_PASSWORD, nunca escrita en el repositorio), nada anónimo y la
// dirección local para los enlaces de los avisos.
import hudson.security.FullControlOnceLoggedInAuthorizationStrategy
import hudson.security.HudsonPrivateSecurityRealm
import jenkins.model.Jenkins
import jenkins.model.JenkinsLocationConfiguration

def j = Jenkins.get()
def clave = System.getenv('JENKINS_ADMIN_PASSWORD')
if (!(j.securityRealm instanceof HudsonPrivateSecurityRealm) && clave) {
  def realm = new HudsonPrivateSecurityRealm(false)
  realm.createAccount('admin', clave)
  j.securityRealm = realm
  def permisos = new FullControlOnceLoggedInAuthorizationStrategy()
  permisos.allowAnonymousRead = false
  j.authorizationStrategy = permisos
  j.save()
  println 'Ojo del Amo: usuario admin creado'
} else if (j.securityRealm instanceof HudsonPrivateSecurityRealm && clave) {
  // La clave del archivo del escritorio manda: si el contenedor se recreó con
  // otra, la del usuario admin se pone igual.
  def admin = hudson.model.User.getById('admin', false)
  def detalles = admin?.getProperty(HudsonPrivateSecurityRealm.Details)
  if (admin && !detalles?.isPasswordCorrect(clave)) {
    admin.addProperty(HudsonPrivateSecurityRealm.Details.fromPlainPassword(clave))
    admin.save()
    println 'Ojo del Amo: clave de admin igualada a la del archivo del escritorio'
  }
}

def ubicacion = JenkinsLocationConfiguration.get()
if (!ubicacion.url) {
  ubicacion.url = 'http://localhost:8080/'
  ubicacion.save()
}
