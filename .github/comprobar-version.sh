#!/usr/bin/env bash
# Falla si un mod cambia entre dos commits sin subir "version" en su plugin.json:
# sin versión nueva, Claude Code no lleva el cambio a los PC que ya lo tienen.
# No cuentan los tests ni los .md de la carpeta raíz del mod (README), que no cambian
# lo que hace; los .md de las subcarpetas (las reglas de seguridad) sí cuentan.
#
# Uso: comprobar-version.sh <commit de antes> [<commit de después>, HEAD]
set -euo pipefail

antes=${1:?falta el commit de antes}
despues=${2:-HEAD}

if [[ $antes =~ ^0+$ ]] || ! git cat-file -e "$antes^{commit}" 2>/dev/null; then
  echo "Sin commit anterior con el que comparar: no compruebo la versión."
  exit 0
fi

# "version" de plugins/<mod>/.claude-plugin/plugin.json en un commit; vacío si no está
# (con «|| true»: en un mod nuevo el commit de antes no tiene plugin.json, y con pipefail el
# fallo de git show pararía el script)
version() {
  { git show "$1:plugins/$2/.claude-plugin/plugin.json" 2>/dev/null || true; } |
    sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1
}

# ¿b es mayor que a? (1.4.10 > 1.4.9)
mayor() { [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1) == "$2" ]]; }

fallos=0
mods=$(git diff --name-only "$antes" "$despues" -- plugins/ |
  grep -v -E '^plugins/[^/]+/(tests/|[^/]+\.md$)' | cut -d/ -f2 | sort -u || true)

for mod in $mods; do
  va=$(version "$antes" "$mod"); vd=$(version "$despues" "$mod")
  if [[ -z $vd ]]; then
    echo "· $mod: sin plugin.json o sin versión ahora (¿borrado?): no lo compruebo."
  elif [[ -z $va ]]; then
    echo "✔ $mod: mod nuevo, versión $vd."
  elif mayor "$va" "$vd"; then
    echo "✔ $mod: $va → $vd."
  else
    echo "✘ $mod: hay cambios pero la versión no sube ($va → $vd). Súbela en plugins/$mod/.claude-plugin/plugin.json." >&2
    git diff --name-only "$antes" "$despues" -- "plugins/$mod/" | sed 's/^/    /' >&2
    fallos=1
  fi
done

[[ -n $mods ]] || echo "Ningún mod cambia: no hace falta versión nueva."
exit $fallos
