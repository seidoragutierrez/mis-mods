# Instala (o actualiza) los mods de mis-mods en este PC. Windows.
# Uso, en PowerShell, en una línea y sin descargar nada:
#   irm https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/instalar.ps1 | iex
# Instala Git si falta, añade el marketplace mis-mods de GitHub, instala
# barra-uso para todos los proyectos y pone la status line en settings.json.
$ErrorActionPreference = 'Stop'
# UTF-8 con jq y claude (Windows PowerShell 5.1 usa ASCII y rompería los acentos)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = New-Object Text.UTF8Encoding $false

# Repositorio del marketplace (usuario/repo de GitHub, una URL o una carpeta)
$Repo = if ($env:MIS_MODS_REPO) { $env:MIS_MODS_REPO } else { 'seidoragutierrez/mis-mods' }

function Paso($texto) { Write-Host "`n» $texto" -ForegroundColor Cyan }
function Bien($texto) { Write-Host "  ✔ $texto" -ForegroundColor Green }
function Pausa { if (-not $env:MIS_MODS_SIN_PAUSA) { Read-Host "`nPulsa Intro para salir" | Out-Null } }
# throw y no exit: con «irm … | iex», exit cerraría la terminal
function Fallo($texto) { Write-Host "  ✘ $texto" -ForegroundColor Red; Pausa; throw 'Instalación cancelada.' }
function Tiene($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

$claude = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }

# ── 1. Claude Code ─────────────────────────────────────────────
Paso 'Claude Code'
if (-not (Tiene 'claude')) { Fallo 'No encuentro el comando claude. Instala Claude Code y vuelve a ejecutar esto.' }
Bien (claude --version)

# ── 2. Git (Git Bash): lo usa statusline.sh ────────────────────
function Instala($nombre, $id) {
  if (-not (Tiene 'winget')) { Fallo "Falta $nombre y no hay winget para instalarlo. Instálalo a mano: winget install $id" }
  Write-Host "  Instalando $nombre con winget..."
  winget install --id $id -e --accept-source-agreements --accept-package-agreements --silent | Out-Host
  if ($LASTEXITCODE -ne 0) { Fallo "No se pudo instalar $nombre (winget install $id)." }
}

Paso 'Git Bash'
$gitBash = @("$env:ProgramFiles\Git\bin\bash.exe", "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $gitBash -and -not (Tiene 'git')) { Instala 'Git' 'Git.Git' } else { Bien 'instalado' }

# jq no hace falta: si está, se usa para editar settings.json conservando su
# formato; si no, lo edita PowerShell
$jq = @(
  (Get-Command jq -ErrorAction SilentlyContinue).Source,
  "$HOME\scoop\apps\jq\current\jq.exe",
  "$env:LOCALAPPDATA\Microsoft\WinGet\Links\jq.exe"
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if ($env:MIS_MODS_SIN_JQ) { $jq = $null } # para probar la edición con PowerShell

# ── 3. Marketplace mis-mods y mod barra-uso ────────────────────
Paso "Marketplace mis-mods ($Repo)"
claude plugin marketplace add $Repo | Out-Host
if ($LASTEXITCODE -ne 0) { Fallo "No se pudo añadir el marketplace $Repo." }
claude plugin marketplace update mis-mods | Out-Null

# Una instalación anterior desde una carpeta local pintaría la línea dos veces
$instalados = Join-Path $claude 'plugins\installed_plugins.json'
if ((Test-Path $instalados) -and (Select-String -Quiet -SimpleMatch '"barra-uso@barra-uso"' $instalados)) {
  claude plugin uninstall barra-uso@barra-uso | Out-Host
  Bien 'quitada la instalación anterior desde carpeta (barra-uso@barra-uso)'
}
$conocidosAntes = Join-Path $claude 'plugins\known_marketplaces.json'
if ((Test-Path $conocidosAntes) -and (Select-String -Quiet -SimpleMatch '"barra-uso":' $conocidosAntes)) {
  claude plugin marketplace remove barra-uso | Out-Null
  if ($LASTEXITCODE -eq 0) { Bien 'quitado el marketplace anterior desde carpeta (barra-uso); la carpeta no se toca' }
}

Paso 'Mod barra-uso (para todos los proyectos)'
claude plugin install barra-uso@mis-mods --scope user | Out-Host
if ($LASTEXITCODE -ne 0) { Fallo 'No se pudo instalar el mod.' }
claude plugin update barra-uso@mis-mods | Out-Null

# ── 4. Status line y actualización automática en settings.json ─
Paso 'Status line y actualización automática en settings.json'
# statusline.sh, en la copia del marketplace que guarda Claude Code (se
# actualiza con el marketplace y no cambia de ruta entre versiones)
$conocidos = Join-Path $claude 'plugins\known_marketplaces.json'
$lugar = try { (Get-Content -Raw -Encoding UTF8 $conocidos | ConvertFrom-Json).'mis-mods'.installLocation } catch { $null }
if (-not $lugar) { Fallo 'No encuentro dónde guardó Claude Code el marketplace mis-mods.' }
$script = Join-Path $lugar 'plugins\barra-uso\statusline.sh'
if (-not (Test-Path $script)) { Fallo "No encuentro $script." }
$porDefecto = Join-Path $HOME '.claude\plugins\marketplaces\mis-mods'
$comando = if ([IO.Path]::GetFullPath($lugar).TrimEnd('\') -ieq $porDefecto) { 'bash ~/.claude/plugins/marketplaces/mis-mods/plugins/barra-uso/statusline.sh' } else { 'bash "' + ($script -replace '\\', '/') + '"' }

$settings = Join-Path $claude 'settings.json'
$texto = if (Test-Path $settings) { Get-Content -Raw -Encoding UTF8 $settings } else { '' }
if (-not $texto -or -not $texto.Trim()) { $texto = '{}' }
try { $actual = $texto | ConvertFrom-Json } catch { Fallo "$settings no es un JSON válido; no lo toco. Corrígelo y vuelve a ejecutar esto." }

# Claude Code no actualiza solo los marketplaces de terceros: hay que pedirlo
# con autoUpdate en su declaración (extraKnownMarketplaces, la que escribe
# «claude plugin marketplace add»)
$yaLinea = $actual.statusLine -and $actual.statusLine.command -eq $comando
$yaAuto = $actual.extraKnownMarketplaces.'mis-mods'.autoUpdate -eq $true
if ($yaLinea -and $yaAuto) {
  Bien 'ya estaban puestas'
} else {
  if (Test-Path $settings) {
    $copia = "$settings.antes-mis-mods-$(Get-Date -Format yyyyMMdd-HHmmss)"
    Copy-Item $settings $copia
    Bien "copia de seguridad: $copia"
  }
  if ($jq) {
    # jq conserva el orden y el formato del resto del archivo. Sin comillas
    # dobles en los argumentos: Windows PowerShell 5.1 las quita al pasarlos.
    $env:MIS_MODS_COMANDO = $comando
    $nuevo = $texto | & $jq --arg t command --arg m mis-mods '.statusLine = {type: $t, command: env.MIS_MODS_COMANDO, padding: 0} | .extraKnownMarketplaces[$m].autoUpdate = true'
    if ($LASTEXITCODE -ne 0) { Fallo 'jq no pudo modificar settings.json.' }
    $nuevo = ($nuevo -join "`n") + "`n"
  } else {
    $actual | Add-Member -NotePropertyName statusLine -NotePropertyValue ([ordered]@{ type = 'command'; command = $comando; padding = 0 }) -Force
    $decl = $actual.extraKnownMarketplaces.'mis-mods'
    if (-not $decl) { Fallo 'settings.json no declara el marketplace mis-mods.' }
    $decl | Add-Member -NotePropertyName autoUpdate -NotePropertyValue $true -Force
    $nuevo = ($actual | ConvertTo-Json -Depth 100) + "`n"
  }
  [IO.File]::WriteAllText($settings, $nuevo, (New-Object Text.UTF8Encoding $false))
  Bien "statusLine → $comando"
  Bien 'mis-mods se actualizará solo al abrir Claude Code'
}

Write-Host "`nListo. Reinicia Claude Code (o escribe /reload-plugins) para ver la status line." -ForegroundColor Green
Pausa
