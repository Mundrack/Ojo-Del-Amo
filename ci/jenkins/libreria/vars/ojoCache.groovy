// La caché del pipeline, medida en cada corrida (test-results/jenkins/cache-*.json):
// - npm: los paquetes salen de la caché del volumen de Jenkins; npm ci sigue
//   instalando exactamente lo del package-lock (reproducible);
// - Next.js: .next/cache se conserva en el espacio de trabajo entre builds.
// Con SIN_CACHE se mide en frío: una caché de npm vacía y sin .next/cache.

def npmCi(boolean sinCache) {
  def cache = sinCache ? "${env.WORKSPACE}@tmp/npm-frio" : '/var/jenkins_home/cache/npm'
  withEnv(["npm_config_cache=${cache}", "SIN_CACHE=${sinCache}"]) {
    ojoPaso('Dependencias', '''#!/bin/bash
set -euo pipefail
R=test-results/jenkins
mkdir -p "$R"
if [ "$SIN_CACHE" = "true" ]; then rm -rf "$npm_config_cache"; fi
antes=$(du -sm "$npm_config_cache" 2>/dev/null | cut -f1 || true)
inicio=$(date +%s)
if ! npm ci --prefer-offline --no-audit --no-fund --no-update-notifier --loglevel=http > "$R/npm-ci.log" 2>&1; then
  tail -40 "$R/npm-ci.log"
  exit 1
fi
seg=$(( $(date +%s) - inicio ))
despues=$(du -sm "$npm_config_cache" | cut -f1)
paquetes=$(grep -oE "added [0-9]+ packages" "$R/npm-ci.log" | grep -oE "[0-9]+" | tail -1 || true)
descargas=$(grep -c "(cache miss)" "$R/npm-ci.log" || true)
printf '{"paquetes":%s,"descargas":%s,"segundos":%s,"antesMB":%s,"despuesMB":%s,"frio":%s}\\n' \\
  "${paquetes:-0}" "${descargas:-0}" "$seg" "${antes:-0}" "${despues:-0}" "$SIN_CACHE" > "$R/cache-npm.json"
echo "Caché de npm: ${paquetes:-0} paquetes instalados, ${descargas:-0} descargados de internet, ${seg} s (caché ${antes:-0} MB -> ${despues:-0} MB)"
''')
  }
}

def build(boolean sinCache) {
  withEnv(["SIN_CACHE=${sinCache}"]) {
    ojoPaso('Build', '''#!/bin/bash
set -euo pipefail
R=test-results/jenkins
mkdir -p "$R"
if [ "$SIN_CACHE" = "true" ]; then rm -rf .next/cache; fi
antes=$(du -sm .next/cache 2>/dev/null | cut -f1 || true)
inicio=$(date +%s)
npm run build 2>&1 | tee "$R/build.log"
seg=$(( $(date +%s) - inicio ))
despues=$(du -sm .next/cache 2>/dev/null | cut -f1 || true)
compilo=$(grep -oE "Compiled successfully in [0-9.]+m?s" "$R/build.log" | tail -1 | sed -E "s/.* in //" || true)
printf '{"segundos":%s,"antesMB":%s,"despuesMB":%s,"compilacion":"%s","frio":%s}\\n' \\
  "$seg" "${antes:-0}" "${despues:-0}" "${compilo:-}" "$SIN_CACHE" > "$R/cache-next.json"
echo "Caché de Next.js: build en ${seg} s, compilación ${compilo:-?} (caché ${antes:-0} MB -> ${despues:-0} MB)"
''')
  }
}
