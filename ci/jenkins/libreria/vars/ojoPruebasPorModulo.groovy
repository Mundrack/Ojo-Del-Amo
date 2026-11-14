// Las pruebas unitarias por módulo del sistema, en paralelo. Cada módulo deja su
// reporte JUnit (test-results/jenkins/junit-<módulo>.xml) y Jenkins los agrupa
// por módulo. Gana el primer patrón que calce con el nombre del archivo; lo que
// no calce con ninguno va al último módulo, así ninguna prueba queda fuera.

def modulos() {
  return [
    [nombre: 'pedidos',
     patron: '^(pedidos|admin-orders|cart|clientes|customers|envios|mapa|menu|motivos|order|ordenes|personalizacion|sectores|seguimiento|sonidos|tarifa|ubicacion|visor|zones)'],
    [nombre: 'caja-y-facturacion',
     patron: '^(cobro|facturacion|formas-de-pago|modulos-y-comprobantes|payphone|sri|tarjeta|turnos-de-caja)'],
    [nombre: 'inventario-y-finanzas',
     patron: '^(activos|archivo-declaracion|contabilidad|declaraciones|documentos-empleado|finance|finanzas|gastos|inventario|mdt|rdep)'],
    [nombre: 'ia-y-marketing',
     patron: '^(ai-|contenido|explorer|fuentes|ia-|marketing)'],
    [nombre: 'idiomas-y-pantallas',
     patron: '^(celular|confirmaciones|i18n|marca|mensajes|pestanas|seo|theme|traducir|translate)'],
    [nombre: 'plataforma-y-seguridad', patron: null],
  ]
}

def call(boolean simularFallo) {
  if (simularFallo) {
    // Solo existe en el espacio de trabajo de Jenkins; post { cleanup } la borra.
    writeFile file: 'tests/unit/pedidos-fallo-controlado.test.ts', text: '''import { describe, expect, it } from "vitest";

describe("fallo controlado (solo existe en Jenkins)", () => {
  it("demuestra que el pipeline detecta una prueba rota", () => {
    expect(1 + 1).toBe(3);
  });
});
'''
  }
  sh 'mkdir -p test-results/jenkins'
  def junitModulo = ojoRecurso('junit-modulo.mjs')
  def lista = sh(script: "ls tests/unit | grep -E '[.]test[.]tsx?\$' | sort", returnStdout: true).trim().split('\n')
  def defs = modulos()
  def grupos = [:]
  for (int i = 0; i < defs.size(); i++) {
    grupos[defs[i].nombre] = []
  }
  for (int j = 0; j < lista.size(); j++) {
    def archivo = lista[j]
    def destino = defs[defs.size() - 1].nombre
    for (int i = 0; i < defs.size(); i++) {
      if (defs[i].patron && archivo ==~ (defs[i].patron + '.*')) {
        destino = defs[i].nombre
        break
      }
    }
    grupos[destino] << "tests/unit/${archivo}"
  }

  def tabla = []
  def ramas = [:]
  for (int i = 0; i < defs.size(); i++) {
    def modulo = defs[i].nombre
    def archivos = grupos[modulo]
    tabla << "${modulo}: ${archivos.size()}"
    if (archivos.isEmpty()) continue
    def reporte = "test-results/jenkins/junit-${modulo}.xml"
    def comando = '#!/bin/bash\nset -uo pipefail\n' +
      "npx vitest run --maxWorkers=1 --reporter=default --reporter=junit --outputFile.junit=${reporte} ${archivos.join(' ')}\n" +
      'rc=$?\n' +
      "node '${junitModulo}' ${reporte} ${modulo}\n" +
      'exit $rc\n'
    ramas["Pruebas: ${modulo}"] = {
      stage("Pruebas: ${modulo}") {
        ojoPaso("Pruebas: ${modulo}", comando)
      }
    }
  }
  writeFile file: 'test-results/jenkins/modulos.txt', text: tabla.join('\n') + '\n'
  echo "Pruebas por módulo (${lista.size()} archivos, en paralelo):\n  " + tabla.join(' archivos\n  ') + ' archivos'
  parallel ramas
}
