// ¿El último commit solo tocó documentación? Entonces no hace falta compilar.
def soloDocumentacion() {
  def cambios = sh(script: 'git diff --name-only HEAD~1 HEAD 2>/dev/null || true', returnStdout: true).trim()
  if (!cambios) return false
  for (f in cambios.split('\n')) {
    if (!(f.startsWith('docs/') || f.endsWith('.md'))) return false
  }
  return true
}
