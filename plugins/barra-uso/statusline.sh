#!/usr/bin/env bash
# Comando statusLine del mod barra-uso. Lee el JSON que Claude Code le pasa por
# stdin y saca .model.display_name y .effort.level, sin jq ni subprocesos:
# solo bash (vale el 3.2 de macOS).
#
# Salida:
# 1. Para el mod, el modelo y el esfuerzo en una secuencia OSC que no se ve
#    (ESC ] 7701 ; barra-uso ; {"m":…,"e":…} ESC \). El mod la lee en cada
#    dibujado y pinta la línea completa.
# 2. Línea de reserva, por si el mod está desactivado: «[Opus high]» con los
#    colores del mod. Claude Code descarta la secuencia OSC al pintarla.

export LC_ALL=C.UTF-8 2>/dev/null
IFS= read -r -d '' json || true # todo stdin (JSON en una o varias líneas)

# VALOR = texto de "clave" dentro del objeto "objeto" (sin objetos anidados)
campo() {
  local re="\"$1\"[[:space:]]*:[[:space:]]*\\{[^{}]*\"$2\"[[:space:]]*:[[:space:]]*\"([^\"\\\\]*)\""
  VALOR=''
  [[ $json =~ $re ]] && VALOR=${BASH_REMATCH[1]}
}
campo model display_name; modelo=$VALOR
campo effort level; esfuerzo=$VALOR

E=$'\e'
m=null; [[ -n $modelo ]] && m="\"$modelo\""
e=null; [[ -n $esfuerzo ]] && e="\"$esfuerzo\""
salida="$E]7701;barra-uso;{\"m\":$m,\"e\":$e}$E\\"

# Línea de reserva: [Modelo esfuerzo] (nombre y versión, sin el paréntesis
# final si lo trae, en negrita)
if [[ -n $modelo ]]; then
  gris="$E[38;2;107;114;128m"
  salida+="$gris[$E[1m$E[38;2;216;220;240m${modelo%% (*}$E[22m"
  [[ -n $esfuerzo ]] && salida+=" $E[38;2;169;174;223m$esfuerzo"
  salida+="$gris]$E[0m"
fi

printf '%s\n' "$salida"
