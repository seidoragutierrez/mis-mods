#!/usr/bin/env bash
# Instala (o actualiza) los mods de mis-mods. macOS y Linux (y Git Bash).
# Uso, en una línea, sin descargar nada:
#   curl -fsSL https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/instalar.sh | bash
# Añade el marketplace mis-mods de GitHub,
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

# ── 2. Para editar settings.json: jq o python3 (statusline.sh no necesita nada)
paso 'Herramienta para editar settings.json'
JQ=''; PY=''
if [[ -n ${MIS_MODS_SIN_JQ:-} ]] && tiene python3; then PY=python3 # para probar la edición con python3
elif tiene jq; then JQ=jq
elif [[ -x $HOME/scoop/apps/jq/current/jq.exe ]]; then JQ=$HOME/scoop/apps/jq/current/jq.exe
elif tiene python3 && python3 -c '' 2>/dev/null; then PY=python3
elif tiene brew; then brew install jq && JQ=jq
elif tiene apt-get; then sudo apt-get install -y jq && JQ=jq
elif tiene dnf; then sudo dnf install -y jq && JQ=jq
else fallo 'Necesito jq o python3 para editar settings.json. Instala uno de los dos.'; fi
bien "${JQ:-$PY}"

# Lee .statusLine.command, o pone .statusLine = {command: $2, ...} en el archivo $1
json_leer() {
  if [[ -n $JQ ]]; then "$JQ" -r '.statusLine.command // ""' "$1" | tr -d '\r'
  else "$PY" -c 'import json,sys; print((json.load(open(sys.argv[1],encoding="utf-8")).get("statusLine") or {}).get("command",""))' "$1"; fi
}
json_poner() {
  if [[ -n $JQ ]]; then "$JQ" --arg c "$2" '.statusLine = {type: "command", command: $c, padding: 0}' "$1" | tr -d '\r'
  else "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")); d["statusLine"]={"type":"command","command":sys.argv[2],"padding":0}; print(json.dumps(d,indent=2,ensure_ascii=False))' "$1" "$2"; fi
}
json_lugar() {
  if [[ -n $JQ ]]; then "$JQ" -r '."mis-mods".installLocation // ""' "$1" | tr -d '\r'
  else "$PY" -c 'import json,sys; print((json.load(open(sys.argv[1],encoding="utf-8")).get("mis-mods") or {}).get("installLocation",""))' "$1"; fi
}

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
lugar=$(json_lugar "$claude_dir/plugins/known_marketplaces.json") || true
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
actual=$(json_leer "$settings") || fallo "$settings no es un JSON válido; no lo toco."
if [[ $actual == "$comando" ]]; then
  bien 'ya estaba puesta'
else
  copia="$settings.antes-mis-mods-$(date +%Y%m%d-%H%M%S)"
  cp "$settings" "$copia" && bien "copia de seguridad: $copia"
  tmp=$(mktemp)
  json_poner "$settings" "$comando" > "$tmp" || fallo 'jq no pudo modificar settings.json.'
  mv "$tmp" "$settings"
  bien "statusLine → $comando"
fi

printf '\n\033[32mListo. Reinicia Claude Code (o escribe /reload-plugins) para ver la status line.\033[0m\n'
