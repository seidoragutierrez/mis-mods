#!/usr/bin/env bash
# Instala (o actualiza) los mods de mis-mods. macOS y Linux (y Git Bash).
# Uso, en una línea, sin descargar nada:
#   curl -fsSL https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/instalar.sh | bash
# Instala bash 4+ y jq si faltan, añade el marketplace mis-mods de GitHub,
# instala barra-uso para todos los proyectos y pone la status line en settings.json.
set -euo pipefail

REPO=${MIS_MODS_REPO:-seidoragutierrez/mis-mods} # usuario/repo de GitHub, una URL o una carpeta

paso() { printf '\n\033[36m» %s\033[0m\n' "$1"; }
bien() { printf '  \033[32m✔ %s\033[0m\n' "$1"; }
fallo() { printf '  \033[31m✘ %s\033[0m\n' "$1"; exit 1; }
tiene() { command -v "$1" >/dev/null 2>&1; }

claude_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}

# ── 1. Claude Code ─────────────────────────────────────────────
paso 'Claude Code'
tiene claude || fallo 'No encuentro el comando claude. Instala Claude Code y vuelve a ejecutar esto.'
bien "$(claude --version)"

# ── 2. bash 4+ y jq (los usa statusline.sh) ────────────────────
paso 'bash 4 o superior'
if (( $(bash -c 'echo ${BASH_VERSINFO[0]}') < 4 )); then
  if tiene brew; then brew install bash; else fallo 'El bash del sistema es anterior al 4. Instala uno nuevo (macOS: brew install bash).'; fi
fi
bien "$(bash -c 'echo $BASH_VERSION')"

paso 'jq'
if ! tiene jq && [[ ! -x $HOME/scoop/apps/jq/current/jq.exe ]]; then
  if tiene brew; then brew install jq
  elif tiene apt-get; then sudo apt-get install -y jq
  elif tiene dnf; then sudo dnf install -y jq
  elif tiene winget.exe; then winget.exe install --id jqlang.jq -e --accept-source-agreements --accept-package-agreements --silent
  else fallo 'Falta jq. Instálalo con el gestor de paquetes de tu sistema.'; fi
fi
JQ=jq; tiene jq || JQ=$HOME/scoop/apps/jq/current/jq.exe
bien "$("$JQ" --version)"

# ── 3. Marketplace mis-mods y mod barra-uso ────────────────────
paso "Marketplace mis-mods ($REPO)"
claude plugin marketplace add "$REPO" || fallo "No se pudo añadir el marketplace $REPO."
claude plugin marketplace update mis-mods >/dev/null 2>&1 || true

# Una instalación anterior desde una carpeta local pintaría la línea dos veces
if grep -qs '"barra-uso@barra-uso"' "$claude_dir/plugins/installed_plugins.json"; then
  claude plugin uninstall barra-uso@barra-uso && bien 'quitada la instalación anterior desde carpeta (barra-uso@barra-uso)'
fi
if grep -qs '"barra-uso":' "$claude_dir/plugins/known_marketplaces.json"; then
  claude plugin marketplace remove barra-uso >/dev/null 2>&1 && bien 'quitado el marketplace anterior desde carpeta (barra-uso); la carpeta no se toca'
fi

paso 'Mod barra-uso (para todos los proyectos)'
claude plugin install barra-uso@mis-mods --scope user || fallo 'No se pudo instalar el mod.'
claude plugin update barra-uso@mis-mods >/dev/null 2>&1 || true

# ── 4. Status line en settings.json ────────────────────────────
paso 'Status line en settings.json'
lugar=$("$JQ" -r '."mis-mods".installLocation // ""' "$claude_dir/plugins/known_marketplaces.json" | tr -d '\r') || true
[[ -n $lugar ]] || fallo 'No encuentro dónde guardó Claude Code el marketplace mis-mods.'
tiene cygpath && lugar=$(cygpath -u "$lugar")
script=$lugar/plugins/barra-uso/statusline.sh
[[ -f $script ]] || fallo "No encuentro $script."
if [[ $(cd "$lugar" && pwd) == "$(cd "$HOME/.claude/plugins/marketplaces/mis-mods" 2>/dev/null && pwd)" ]]; then
  comando='bash ~/.claude/plugins/marketplaces/mis-mods/plugins/barra-uso/statusline.sh'
else
  ruta=$script; tiene cygpath && ruta=$(cygpath -m "$ruta")
  comando="bash \"$ruta\""
fi

settings=$claude_dir/settings.json
[[ -s $settings ]] || echo '{}' > "$settings"
actual=$("$JQ" -r '.statusLine.command // ""' "$settings" | tr -d '\r') || fallo "$settings no es un JSON válido; no lo toco."
if [[ $actual == "$comando" ]]; then
  bien 'ya estaba puesta'
else
  copia="$settings.antes-mis-mods-$(date +%Y%m%d-%H%M%S)"
  cp "$settings" "$copia" && bien "copia de seguridad: $copia"
  tmp=$(mktemp)
  "$JQ" --arg c "$comando" '.statusLine = {type: "command", command: $c, padding: 0}' "$settings" | tr -d '\r' > "$tmp" || fallo 'jq no pudo modificar settings.json.'
  mv "$tmp" "$settings"
  bien "statusLine → $comando"
fi

printf '\n\033[32mListo. Reinicia Claude Code (o escribe /reload-plugins) para ver la status line.\033[0m\n'
