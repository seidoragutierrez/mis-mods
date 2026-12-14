# Desinstala barra-uso y el marketplace mis-mods, y devuelve la status line a
# como estaba antes de instalarlo. Windows.
# Uso, en PowerShell, en una línea y sin descargar nada:
#   irm https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/desinstalar.ps1 | iex
$ErrorActionPreference = 'Stop'
# UTF-8 con jq y claude (Windows PowerShell 5.1 usa ASCII y rompería los acentos)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = New-Object Text.UTF8Encoding $false

function Paso($texto) { Write-Host "`n» $texto" -ForegroundColor Cyan }
function Bien($texto) { Write-Host "  ✔ $texto" -ForegroundColor Green }
function Pausa { if (-not $env:MIS_MODS_SIN_PAUSA) { Read-Host "`nPulsa Intro para salir" | Out-Null } }
# throw y no exit: con «irm … | iex», exit cerraría la terminal
function Fallo($texto) { Write-Host "  ✘ $texto" -ForegroundColor Red; Pausa; throw 'Desinstalación cancelada.' }
function Tiene($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }
function EsDelMod($cmd) { [bool]$cmd -and ($cmd -replace '\\', '/') -match 'barra-uso/statusline\.sh' }

$claude = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
$jq = @(
  (Get-Command jq -ErrorAction SilentlyContinue).Source,
  "$HOME\scoop\apps\jq\current\jq.exe",
  "$env:LOCALAPPDATA\Microsoft\WinGet\Links\jq.exe"
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if ($env:MIS_MODS_SIN_JQ) { $jq = $null } # para probar la edición con PowerShell

Paso 'Claude Code'
if (-not (Tiene 'claude')) { Fallo 'No encuentro el comando claude.' }
Bien (claude --version)

# ── 1. Mod y marketplace ───────────────────────────────────────
Paso 'Mod barra-uso y marketplace mis-mods'
$instalados = Join-Path $claude 'plugins\installed_plugins.json'
if ((Test-Path $instalados) -and (Select-String -Quiet -SimpleMatch '"barra-uso@mis-mods"' $instalados)) {
  claude plugin uninstall barra-uso@mis-mods | Out-Host
  if ($LASTEXITCODE -ne 0) { Fallo 'No se pudo desinstalar el mod.' }
} else { Bien 'el mod no estaba instalado' }
$conocidos = Join-Path $claude 'plugins\known_marketplaces.json'
if ((Test-Path $conocidos) -and (Select-String -Quiet -SimpleMatch '"mis-mods":' $conocidos)) {
  claude plugin marketplace remove mis-mods | Out-Host
  if ($LASTEXITCODE -ne 0) { Fallo 'No se pudo quitar el marketplace.' }
} else { Bien 'el marketplace no estaba' }

# ── 2. Status line ─────────────────────────────────────────────
Paso 'Status line en settings.json'
$settings = Join-Path $claude 'settings.json'
$texto = if (Test-Path $settings) { Get-Content -Raw -Encoding UTF8 $settings } else { '' }
if (-not $texto -or -not $texto.Trim()) { $texto = '{}' }
try { $actual = $texto | ConvertFrom-Json } catch { Fallo "$settings no es un JSON válido; no lo toco." }

if (-not (EsDelMod $actual.statusLine.command)) {
  Bien 'no es la del mod: no la toco'
} else {
  # La que había antes de instalar: en las copias que guarda el instalador, de
  # la más reciente a la más antigua, la primera que no sea la del mod (al
  # reinstalar, la copia ya lleva la del mod). Sin statusLine = no había.
  $previa = $null
  $copias = Get-ChildItem -Path $claude -Filter 'settings.json.antes-mis-mods-*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending
  foreach ($c in $copias) {
    try { $sl = (Get-Content -Raw -Encoding UTF8 $c.FullName | ConvertFrom-Json).statusLine } catch { continue }
    if ($sl -and (EsDelMod $sl.command)) { continue }
    $previa = $sl
    break
  }

  $copia = "$settings.antes-desinstalar-$(Get-Date -Format yyyyMMdd-HHmmss)"
  Copy-Item $settings $copia
  Bien "copia de seguridad: $copia"

  if ($jq) {
    # jq conserva el orden y el formato del resto del archivo
    if ($previa) {
      $env:MIS_MODS_PREVIA = $previa | ConvertTo-Json -Compress -Depth 20
      $nuevo = $texto | & $jq '.statusLine = (env.MIS_MODS_PREVIA | fromjson)'
    } else {
      $nuevo = $texto | & $jq 'del(.statusLine)'
    }
    if ($LASTEXITCODE -ne 0) { Fallo 'jq no pudo modificar settings.json.' }
    $nuevo = ($nuevo -join "`n") + "`n"
  } else {
    $actual.PSObject.Properties.Remove('statusLine')
    if ($previa) { $actual | Add-Member -NotePropertyName statusLine -NotePropertyValue $previa }
    $nuevo = ($actual | ConvertTo-Json -Depth 100) + "`n"
  }
  [IO.File]::WriteAllText($settings, $nuevo, (New-Object Text.UTF8Encoding $false))
  if ($previa) { Bien "vuelve la status line anterior: $($previa.command)" } else { Bien 'quitada (antes no había ninguna)' }
}

Write-Host "`nListo. Reinicia Claude Code (o escribe /reload-plugins)." -ForegroundColor Green
Pausa
