// ESLint (el mismo `npm run lint` de package.json) con su resultado en JSON
// (test-results/jenkins/eslint.json) y un resumen legible en la consola.
def eslint() {
  def resumen = ojoRecurso('resumen-eslint.mjs')
  withEnv(["OJO_RESUMEN=${resumen}"]) {
    ojoPaso('ESLint', '''#!/bin/bash
set -uo pipefail
R=test-results/jenkins
mkdir -p "$R"
npm run lint -- -f json -o "$R/eslint.json"
rc=$?
node "$OJO_RESUMEN" "$R/eslint.json"
exit $rc
''')
  }
}
