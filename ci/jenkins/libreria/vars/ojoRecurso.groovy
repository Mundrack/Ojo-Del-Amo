// Copia un script de resources/ojo/ de la librería a la carpeta temporal del
// trabajo (fuera del código que revisan ESLint y Prettier) y devuelve su ruta.
def call(String nombre) {
  def carpeta = "${env.WORKSPACE}@tmp/ojo"
  dir(carpeta) {
    writeFile file: nombre, text: libraryResource("ojo/${nombre}")
  }
  return "${carpeta}/${nombre}"
}
