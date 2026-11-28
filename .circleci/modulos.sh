#!/usr/bin/env bash
# Reparte las pruebas unitarias en los 6 módulos del sistema con el mismo
# criterio que ojoPruebasPorModulo.groovy (librería compartida «ojo-ci» de
# Jenkins): gana el primer patrón que calce con el nombre del archivo y lo que
# no calce con ninguno va al último módulo, así ninguna prueba queda fuera.
#
# Es el equivalente de resources/ojo/ en la librería de Jenkins: config.yml lo
# llama desde el job «pruebas», uno por módulo.
#
# Uso:
#   bash .circleci/modulos.sh <módulo>   imprime los archivos de ese módulo
#   bash .circleci/modulos.sh --tabla    imprime cuántos archivos tiene cada uno
set -euo pipefail

# El orden importa: es el mismo de la librería de Jenkins.
MODULOS=(
  pedidos
  caja-y-facturacion
  inventario-y-finanzas
  ia-y-marketing
  idiomas-y-pantallas
  plataforma-y-seguridad
)

declare -A PATRON=(
  [pedidos]='^(pedidos|admin-orders|cart|clientes|customers|envios|mapa|menu|motivos|order|ordenes|personalizacion|sectores|seguimiento|sonidos|tarifa|ubicacion|visor|zones)'
  [caja-y-facturacion]='^(cobro|facturacion|formas-de-pago|modulos-y-comprobantes|payphone|sri|tarjeta|turnos-de-caja)'
  [inventario-y-finanzas]='^(activos|archivo-declaracion|contabilidad|declaraciones|documentos-empleado|finance|finanzas|gastos|inventario|mdt|rdep)'
  [ia-y-marketing]='^(ai-|contenido|explorer|fuentes|ia-|marketing)'
  [idiomas-y-pantallas]='^(celular|confirmaciones|i18n|marca|mensajes|pestanas|seo|theme|traducir|translate)'
)
ULTIMO=${MODULOS[${#MODULOS[@]} - 1]}

modulo_de() {
  local archivo=$1 m
  for m in "${MODULOS[@]}"; do
    if [ -n "${PATRON[$m]:-}" ] && [[ $archivo =~ ${PATRON[$m]} ]]; then
      echo "$m"
      return
    fi
  done
  echo "$ULTIMO"
}

# La misma lista que Jenkins: los *.test.ts(x) de tests/unit, en orden.
archivos() {
  ls tests/unit | grep -E '[.]test[.]tsx?$' | LC_ALL=C sort
}

pedido=${1:-}
if [ -z "$pedido" ]; then
  echo "Uso: bash .circleci/modulos.sh <módulo>|--tabla" >&2
  exit 2
fi

if [ "$pedido" = "--tabla" ]; then
  declare -A CUENTA=()
  total=0
  while IFS= read -r a; do
    m=$(modulo_de "$a")
    CUENTA[$m]=$((${CUENTA[$m]:-0} + 1))
    total=$((total + 1))
  done < <(archivos)
  echo "Pruebas por módulo ($total archivos):"
  for m in "${MODULOS[@]}"; do
    echo "  $m: ${CUENTA[$m]:-0} archivos"
  done
  exit 0
fi

conocido=false
for m in "${MODULOS[@]}"; do
  if [ "$m" = "$pedido" ]; then conocido=true; fi
done
if [ "$conocido" != true ]; then
  echo "Módulo desconocido: $pedido (válidos: ${MODULOS[*]})" >&2
  exit 2
fi

while IFS= read -r a; do
  if [ "$(modulo_de "$a")" = "$pedido" ]; then
    echo "tests/unit/$a"
  fi
done < <(archivos)
