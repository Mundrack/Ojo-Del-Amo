// La estrategia de ramas del proyecto: main es producción, develop integra y
// feature/* (en este repositorio, fase/*) es una funcionalidad en curso.
def call(String rama) {
  if (rama == 'main') return 'main'
  if (rama == 'develop') return 'develop'
  if (rama ==~ /(feature|fase)\/.+/) return 'feature'
  return 'otra'
}
