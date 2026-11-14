# Levanta Jenkins local (Docker) para la CI de El Ojo del Amo.
# Uso: powershell -ExecutionPolicy Bypass -File ci\jenkins\levantar.ps1 [-Recrear]
# - La clave del usuario admin se genera una vez y se guarda en el escritorio,
#   nunca en el repositorio.
# - La llave de GitHub (solo lectura) vive fuera del proyecto, en
#   herramientas-claude\jenkins\secretos, y entra montada en modo lectura.
# - Jenkins escucha solo en 127.0.0.1: no queda expuesto a la red.
param([switch]$Recrear)
$ErrorActionPreference = 'Stop'

$ci = $PSScriptRoot
$secretos = Join-Path (Split-Path (Split-Path (Split-Path $ci))) 'herramientas-claude\jenkins\secretos'
$acceso = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Jenkins local - acceso (no compartir).txt'

if (-not (Test-Path (Join-Path $secretos 'github_deploy_key'))) {
  throw "Falta la llave de GitHub en $secretos (ver ci\jenkins\README.md)."
}

if (-not (Test-Path $acceso)) {
  $bytes = New-Object byte[] 18
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  $clave = [Convert]::ToBase64String($bytes).Replace('+', 'x').Replace('/', 'y')
  # Solo ASCII: PowerShell 5.1 lee este archivo como ANSI y estropearía las tildes.
  @(
    'Jenkins local de El Ojo del Amo (no compartir)',
    'Direccion: http://localhost:8080',
    'Usuario:   admin',
    "Clave:     $clave"
  ) | Set-Content -Path $acceso -Encoding utf8
}
$clave = ((Get-Content $acceso -Encoding utf8) | Where-Object { $_ -like 'Clave:*' }) -replace '^Clave:\s*', ''

$existe = docker ps -a --filter 'name=^ojo-jenkins$' --format '{{.Names}}'
if ($existe -and $Recrear) { docker rm -f ojo-jenkins | Out-Null; $existe = $null }
if ($existe) {
  docker start ojo-jenkins | Out-Null
} else {
  docker run -d --name ojo-jenkins `
    -p 127.0.0.1:8080:8080 `
    -e "JENKINS_ADMIN_PASSWORD=$clave" `
    -v ojo-jenkins-home:/var/jenkins_home `
    -v "${ci}:/run/ojo-ci:ro" `
    -v "${ci}\init.groovy.d:/var/jenkins_home/init.groovy.d:ro" `
    -v "${secretos}:/run/ojo-secretos:ro" `
    ojo-jenkins:lts | Out-Null
}

$listo = $false
for ($i = 0; $i -lt 60; $i++) {
  Start-Sleep -Seconds 3
  # cmd junta stdout y stderr sin que PowerShell 5.1 lo tome como error.
  if ((cmd /c 'docker logs ojo-jenkins 2>&1' | Out-String) -match 'Jenkins is fully up and running') { $listo = $true; break }
}
if ($listo) { "Jenkins listo en http://localhost:8080 (usuario admin; la clave esta en: $acceso)" }
else { 'Jenkins todavia arranca: revisa con  docker logs -f ojo-jenkins' }
