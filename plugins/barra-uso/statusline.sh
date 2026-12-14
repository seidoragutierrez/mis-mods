#!/usr/bin/env bash
# Status line de Claude Code: bloques pegados, etiquetas en gris, modelo en azul.
# Lee el JSON de Claude Code por stdin. Requiere bash + jq. Sin red.
# Sin subshells salvo la única llamada a jq.

# ── Umbrales ───────────────────────────────────────────────────
# Ventanas 5h y 7d (%): amarillo ≥, naranja ≥, rojo ≥
VENT_AMARILLO=60
VENT_NARANJA=75
VENT_ROJO=85
# Contexto (tokens absolutos): amarillo ≥, naranja ≥, rojo ≥
CTX_AMARILLO=150000
CTX_NARANJA=250000
CTX_ROJO=400000
# Caché: se muestra si le quedan menos de estos segundos
CACHE_AVISO_S=300
# Reinicios: se muestran si faltan menos de estos segundos
RESET_5H_S=3600
RESET_7D_S=86400

# ── Colores truecolor (r;g;b) ──────────────────────────────────
BG_MODELO='12;68;124'      # #0C447C
FG_MODELO='230;241;251'    # #E6F1FB
declare -A FG_ESFUERZO=(
  [low]='135;135;135'      # #878787
  [medium]='206;203;246'   # #CECBF6
  [high]='175;169;236'     # #AFA9EC
  [xhigh]='175;169;236'    # #AFA9EC (sin color propio: como high)
  [max]='237;147;177'      # #ED93B1
)
BG_A='42;42;42'            # #2a2a2a
BG_B='53;53;53'            # #353535
FG_ETIQ='135;135;135'      # #878787
FG_VALOR='207;207;207'     # #cfcfcf
BG_AMARILLO='74;66;16'     # #4a4210
FG_AMARILLO='242;224;138'  # #F2E08A
BG_NARANJA='99;56;6'       # #633806
FG_NARANJA='250;199;117'   # #FAC775
BG_ROJO='121;31;31'        # #791F1F
FG_ROJO='247;193;193'      # #F7C1C1

export LC_ALL=C.UTF-8 # ${#var} cuenta caracteres, no bytes

# ── Lectura: una sola llamada a jq (lee el stdin del script) ───
# Un campo por línea, vacío si no existe. Si jq falla, todo queda vacío.
# jq.exe de scoop directamente: su shim lanza dos procesos y tarda el doble.
JQ=~/scoop/apps/jq/current/jq.exe
[[ -x $JQ ]] || JQ=jq
mapfile -t F < <("$JQ" -r '
  def pct: if type == "number" then (. + 0.5 | floor) else empty end;
  def num: if type == "number" then floor else empty end;
  def campo(f): ([f] | first // "") | tostring;
  campo(.model.display_name | strings),
  campo(.effort.level | strings),
  campo(.context_window.used_percentage | pct),
  campo(.context_window.total_input_tokens | num),
  campo(.rate_limits.five_hour.used_percentage | pct),
  campo(.rate_limits.five_hour.resets_at | num),
  campo(.rate_limits.seven_day.used_percentage | pct),
  campo(.rate_limits.seven_day.resets_at | num),
  campo(if .prompt_cache.warm == true then (.prompt_cache.expires_at | num) else empty end),
  campo(.cost.total_cost_usd | if type == "number" then
          ((. * 100 + 0.5) | floor) as $c
          | "\($c / 100 | floor).\($c % 100 | tostring | if length < 2 then "0" + . else . end)"
        else empty end),
  # Para el mod barra-uso: modelo y esfuerzo del JSON, en JSON compacto
  ({m: ((.model.display_name | strings) // null), e: ((.effort.level | strings) // null)} | tojson)
' 2>/dev/null)
CR=$'\r'; F=("${F[@]%"$CR"}") # jq de Windows escribe CRLF
modelo=${F[0]-} esfuerzo=${F[1]-} ctx_pct=${F[2]-} ctx_tok=${F[3]-}
p5=${F[4]-} r5=${F[5]-} p7=${F[6]-} r7=${F[7]-} cache_exp=${F[8]-} coste=${F[9]-}
para_mod=${F[10]-}

printf -v ahora '%(%s)T' -1
DIAS=(dom lun mar mié jue vie sáb)
es_num() { [[ $1 =~ ^[0-9]+$ ]]; }

# ── Ancho: JSON (no lo trae) → $COLUMNS → tput → 100 ───────────
ancho=${COLUMNS:-}
es_num "$ancho" || ancho=$(tput cols 2>/dev/null)
es_num "$ancho" || ancho=100

# ── Segmentos: id, nivel (modelo|normal|amarillo|naranja|rojo), etiqueta, valor
ids=() niveles=() etiquetas=() valores=()
anade() { ids+=("$1"); niveles+=("$2"); etiquetas+=("$3"); valores+=("$4"); }

nivel() { # $1 valor, $2 amarillo, $3 naranja, $4 rojo → NV
  if (( $1 >= $4 )); then NV=rojo
  elif (( $1 >= $3 )); then NV=naranja
  elif (( $1 >= $2 )); then NV=amarillo
  else NV=normal; fi
}

ventana() { # $1 id/etiqueta, $2 pct, $3 epoch de reinicio, $4 proximidad (s)
  es_num "$2" || return
  local valor="$2%" hm dia
  nivel "$2" "$VENT_AMARILLO" "$VENT_NARANJA" "$VENT_ROJO"
  if es_num "$3" && { [[ $NV == naranja || $NV == rojo ]] || (( $3 - ahora < $4 )); }; then
    if (( $3 - ahora < 86400 )); then printf -v hm '%(%H:%M)T' "$3"; valor+=" →$hm"
    else printf -v dia '%(%w)T' "$3"; valor+=" →${DIAS[dia]}"; fi
  fi
  anade "$1" "$NV" "$1" "$valor"
}

# 1. Modelo + esfuerzo
[[ -n $modelo ]] && anade modelo modelo "$modelo" "$esfuerzo"

# 2. Contexto: nivel por tokens; en alerta muestra tokens en vez de %
if es_num "$ctx_tok"; then
  nivel "$ctx_tok" "$CTX_AMARILLO" "$CTX_NARANJA" "$CTX_ROJO"
  if [[ $NV != normal ]] || ! es_num "$ctx_pct"; then
    anade ctx "$NV" ctx "$(( (ctx_tok + 500) / 1000 ))k"
  else
    anade ctx normal ctx "$ctx_pct%"
  fi
elif es_num "$ctx_pct"; then
  anade ctx normal ctx "$ctx_pct%"
fi

# 3-4. Ventanas
ventana 5h "$p5" "$r5" "$RESET_5H_S"
ventana 7d "$p7" "$r7" "$RESET_7D_S"

# 5. Caché (naranja), solo si quedan menos de 5 min
if es_num "$cache_exp"; then
  quedan=$(( cache_exp - ahora ))
  if (( quedan > 0 && quedan < CACHE_AVISO_S )); then
    anade cache naranja '◷' "$(( (quedan + 59) / 60 ))m"
  fi
fi

# 6. Coste
[[ -n $coste ]] && anade coste normal '' "\$$coste"

# ── Ajuste al ancho (sobre el texto visible, sin ANSI) ─────────
visible=()
for i in "${!ids[@]}"; do visible[i]=1; done

calcula_total() { # → TOTAL
  local i t
  TOTAL=0
  for i in "${!ids[@]}"; do
    (( visible[i] )) || continue
    t="${etiquetas[i]}${etiquetas[i]:+${valores[i]:+ }}${valores[i]}"
    (( TOTAL += ${#t} + 2 )) # 1 espacio de relleno a cada lado
  done
}

quita() { # oculta $1 salvo que esté en naranja o rojo
  local i
  for i in "${!ids[@]}"; do
    [[ ${ids[i]} == "$1" && ${niveles[i]} != naranja && ${niveles[i]} != rojo ]] && visible[i]=0
  done
}

calcula_total
for seg in coste 7d ctx; do
  (( TOTAL <= ancho )) && break
  quita "$seg"; calcula_total
done
if (( TOTAL > ancho )); then # abrevia el modelo: "Opus 5.5" → "O5.5"
  for i in "${!ids[@]}"; do
    [[ ${ids[i]} == modelo ]] || continue
    corto=${modelo:0:1}
    [[ $modelo =~ [0-9]+(\.[0-9]+)? ]] && corto+=${BASH_REMATCH[0]}
    etiquetas[i]=$corto
  done
fi

# ── Dibujo: grises alternos recalculados sobre los bloques visibles
E=$'\e'
salida='' fondo_prev=''
for i in "${!ids[@]}"; do
  (( visible[i] )) || continue
  et=${etiquetas[i]} va=${valores[i]}
  case ${niveles[i]} in
    modelo)
      bg=$BG_MODELO
      txt="$E[38;2;${FG_MODELO}m$et"
      [[ -n $va ]] && txt+=" $E[38;2;${FG_ESFUERZO[$va]:-$FG_VALOR}m$va" ;;
    amarillo|naranja|rojo)
      case ${niveles[i]} in
        amarillo) bg=$BG_AMARILLO fg=$FG_AMARILLO ;;
        naranja)  bg=$BG_NARANJA  fg=$FG_NARANJA ;;
        rojo)     bg=$BG_ROJO     fg=$FG_ROJO ;;
      esac
      txt="$E[38;2;${fg}m$et${et:+${va:+ }}$va" ;;
    *)
      if [[ $fondo_prev == "$BG_A" ]]; then bg=$BG_B; else bg=$BG_A; fi
      txt=''
      [[ -n $et ]] && txt+="$E[38;2;${FG_ETIQ}m$et${va:+ }"
      txt+="$E[38;2;${FG_VALOR}m$va" ;;
  esac
  salida+="$E[48;2;${bg}m $txt $E[0m"
  fondo_prev=$bg
done

# Modelo y esfuerzo del JSON para el mod barra-uso, en una secuencia OSC que
# no se ve: el mod la lee y, sin el mod, Claude Code la descarta al pintar.
[[ -n $para_mod ]] && salida="$E]7701;barra-uso;$para_mod$E\\$salida"

printf '%s\n' "$salida"
